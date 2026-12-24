import {createHash} from "node:crypto";
import {FieldValue, Timestamp, getFirestore, type Firestore, type DocumentData} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";

const norm=(v:unknown)=>String(v??"").toLowerCase().replace(/[\s_-]/g,"");
const clinical=["doctor","physician"], administrators=["platformowner","superadmin","owner","admin","administrator","clinicadmin","branchmanager"];
const id=(value:unknown):string=>{
  if(typeof value!=="string"||!/^[A-Za-z0-9_-]{1,128}$/.test(value)) throw new HttpsError("invalid-argument","Invalid identifier");
  return value;
};
const roles=(user:DocumentData,clinicId:string):string[]=>
  (user.clinic_role_lists?.[clinicId]??[user.clinic_roles?.[clinicId]??user.role]).map(norm);

export function localParts(instant:Date,zone:string):{day:string;minute:number;weekday:number}{
  const parts=Object.fromEntries(new Intl.DateTimeFormat("en-GB",{timeZone:zone,year:"numeric",month:"2-digit",day:"2-digit",hour:"2-digit",minute:"2-digit",hourCycle:"h23",weekday:"short"}).formatToParts(instant).map(p=>[p.type,p.value]));
  return {day:`${parts.year}-${parts.month}-${parts.day}`,minute:Number(parts.hour)*60+Number(parts.minute),weekday:["Mon","Tue","Wed","Thu","Fri","Sat","Sun"].indexOf(parts.weekday)+1};
}
export function overlaps(aStart:number,aEnd:number,bStart:number,bEnd:number):boolean{
  return aStart<bEnd&&bStart<aEnd;
}
function clock(value:unknown):number{
  if(typeof value!=="string"||!/^([01]\d|2[0-3]):[0-5]\d$/.test(value)) throw new HttpsError("failed-precondition","Clinic hours need review");
  const [h,m]=value.split(":").map(Number);return h*60+m;
}
function sessions(value:unknown,open:number,close:number):number[][]{
  if(!Array.isArray(value)||!value.length||value.length>6) throw new HttpsError("invalid-argument","Choose one to six working sessions");
  const sorted=value.map(v=>{
    if(!Array.isArray(v)||v.length!==2||!v.every(Number.isInteger)||v[0]<open||v[1]>close||v[1]<=v[0]) throw new HttpsError("invalid-argument","Sessions must be within clinic hours");
    return v as number[];
  }).sort((a,b)=>a[0]-b[0]);
  if(sorted.some((v,i)=>i>0&&v[0]<sorted[i-1][1])) throw new HttpsError("invalid-argument","Sessions overlap");
  return sorted;
}
function access(user:DocumentData,clinic:DocumentData,clinicId:string,modules:DocumentData,viewers:string[]=[]):string[]{
  const r=roles(user,clinicId), owner=administrators.slice(0,3).includes(norm(user.role));
  const member=(user.clinic_ids??[]).includes(clinicId)||(clinicId==="default-clinic"&&!(user.clinic_ids??[]).length);
  if(user.status!=="approved"||clinic.active===false||(!owner&&!member)||
    (!owner&&!r.some(v=>[...administrators,...clinical,"reception","receptionist",...viewers].includes(v)))||
    (modules.disabled_modules??[]).includes("appointments")||
    (clinic.enabled_modules?.length&&!clinic.enabled_modules.includes("appointments"))) {
    throw new HttpsError("permission-denied","Appointment access is unavailable");
  }
  return owner?[...r,"platformowner"]:r;
}

/** Reception registers a patient who is already at the desk. The visit starts
 * now and is checked in at once, so clinic hours and free slots do not apply.
 * A booking the patient already has today is checked in instead of a new visit.
 * Without a chosen doctor the visit goes to the only doctor, or stays open for
 * the first doctor who starts the consultation.
 */
async function walkIn(db:Firestore,uid:string,input:Record<string,unknown>,now:Date):Promise<Record<string,unknown>>{
  const clinicId=id(input.clinicId),operationId=id(input.operationId),patientId=id(input.patientId);
  const clinicRef=db.doc(`clinics/${clinicId}`),visitRef=clinicRef.collection("appointments").doc(operationId);
  return db.runTransaction(async tx=>{
    const [actor,clinicDoc,platform,patient,prior]=await tx.getAll(db.doc(`users/${uid}`),clinicRef,db.doc("platform_settings/modules"),clinicRef.collection("patients").doc(patientId),visitRef);
    if(!actor.exists||!clinicDoc.exists) throw new HttpsError("permission-denied","Clinic access is unavailable");
    const clinic=clinicDoc.data()!,r=access(actor.data()!,clinic,clinicId,platform.data()??{});
    if(!r.some(v=>[...administrators,"reception","receptionist"].includes(v))) throw new HttpsError("permission-denied","Only reception can add a walk-in patient");
    if(clinic.operational_v2===false) throw new HttpsError("failed-precondition","This clinic has not migrated scheduling yet");
    if(prior.exists){
      if(prior.data()?.patient_id!==patientId) throw new HttpsError("already-exists","Appointment ID is already in use");
      return {status:"confirmed",appointmentId:operationId};
    }
    if(!patient.exists) throw new HttpsError("not-found","Register the patient first");
    const zone=String(clinic.timezone??"Asia/Kolkata"),today=localParts(now,zone).day;
    const [visits,members]=await Promise.all([
      tx.get(clinicRef.collection("appointments").where("patient_id","==",patientId)),
      tx.get(db.collection("users").where("clinic_ids","array-contains",clinicId)),
    ]);
    const doctors=members.docs.filter(u=>u.data().status==="approved"&&roles(u.data(),clinicId).some(v=>clinical.includes(v)));
    const doctor=doctors.length===1?{practitioner_id:doctors[0].id,practitioner_name:doctors[0].data().display_name??doctors[0].data().name??doctors[0].id}:{};
    const arrival={status:"confirmed",arrival_at:FieldValue.serverTimestamp(),arrival_by:uid,updated_at:FieldValue.serverTimestamp()};
    const booked=visits.docs.filter(d=>["booked","pending","confirmed"].includes(d.data().status)&&localParts(d.data().scheduled_at.toDate(),zone).day===today)
      .sort((a,b)=>a.data().scheduled_at.toMillis()-b.data().scheduled_at.toMillis())[0];
    if(booked){
      if(!booked.data().arrival_at) tx.update(booked.ref,{...(booked.data().practitioner_id?{}:doctor),...arrival});
    }else{
      const p=patient.data()!;
      tx.create(visitRef,{patient_id:patientId,patient_name:[p.first_name,p.middle_name,p.last_name].filter(Boolean).join(" "),phone:p.phone??"",email:p.email??"",locale:p.locale??"en",notification_consent:false,
        scheduled_at:Timestamp.fromDate(now),duration_minutes:15,...doctor,reason:"",source:"walk_in",created_by:uid,
        doctor_fee:0,clinic_fee:0,amount_paid:0,created_at:FieldValue.serverTimestamp(),...arrival});
    }
    const appointmentId=booked?.id??operationId;
    tx.set(clinicRef.collection("audit_logs").doc(`${uid}_${operationId}`),{action:"operational_walkIn",actor_id:uid,appointment_id:appointmentId,operation_id:operationId,created_at:FieldValue.serverTimestamp()});
    return {status:"confirmed",appointmentId};
  });
}

/** Server-only writer for clinics on operational_v2 (on unless set to false).
 * A shared day guard serializes booking and availability even for empty queries.
 */
export function createOperationalHandler(db:Firestore,now:()=>Date=()=>new Date()){
  return async(request:{auth?:{uid:string}|null;data:Record<string,unknown>})=>{
    if(!request.auth) throw new HttpsError("unauthenticated","Sign in first");
    const uid=request.auth.uid, input=request.data??{};
    if(input.kind==="walkIn") return walkIn(db,uid,input,now());
    const clinicId=id(input.clinicId), doctorId=id(input.doctorId), operationId=id(input.operationId);
    const kind=String(input.kind);
    if(!["book","availability","checkIn","assign"].includes(kind)) throw new HttpsError("invalid-argument","Unsupported operation");
    const instant=new Date(String(input.start));
    if(!Number.isFinite(instant.getTime())) throw new HttpsError("invalid-argument","Invalid appointment date");
    const digest=createHash("sha256").update(JSON.stringify({kind,doctorId,patientId:input.patientId,start:instant.toISOString(),duration:input.duration,reason:input.reason,sessions:input.sessions,appointmentId:input.appointmentId,newStart:input.newStart,identityChecked:input.identityChecked,arrivalConsent:input.arrivalConsent})).digest("hex");
    const clinicRef=db.doc(`clinics/${clinicId}`), actorRef=db.doc(`users/${uid}`), doctorRef=db.doc(`users/${doctorId}`);
    const receiptRef=clinicRef.collection("operational_receipts").doc(`${uid}_${operationId}`);
    return db.runTransaction(async tx=>{
      const [actor,clinicDoc,doctor,platform,receipt]=await tx.getAll(actorRef,clinicRef,doctorRef,db.doc("platform_settings/modules"),receiptRef);
      const clinic=clinicDoc.data()??{};
      if(!actor.exists||!clinicDoc.exists) throw new HttpsError("permission-denied","Clinic access is unavailable");
      const r=access(actor.data()!,clinic,clinicId,platform.data()??{});
      if(clinic.operational_v2===false) throw new HttpsError("failed-precondition","This clinic has not migrated scheduling yet");
      if(!doctor.exists||doctor.data()?.status!=="approved"||!(doctor.data()?.clinic_ids??[]).includes(clinicId)||
        !roles(doctor.data()!,clinicId).some(v=>clinical.includes(v))) throw new HttpsError("failed-precondition","Practitioner is unavailable");
      if(!r.some(v=>[...administrators,"reception","receptionist"].includes(v))&&uid!==doctorId) throw new HttpsError("permission-denied","Only your own schedule is available");
      if(receipt.exists){
        if(receipt.data()?.digest!==digest) throw new HttpsError("already-exists","Operation ID was used with different details");
        return receipt.data()!.result;
      }
      const zone=String(clinic.timezone??"Asia/Kolkata"), local=localParts(instant,zone);
      if(!((clinic.working_days??[1,2,3,4,5,6]) as number[]).includes(local.weekday)) throw new HttpsError("failed-precondition","Clinic is closed on this day");
      const open=clock(clinic.opening_time??"09:00"), close=clock(clinic.closing_time??"18:00");
      if(close<=open) throw new HttpsError("failed-precondition","Clinic hours need review");
      const guardRef=clinicRef.collection("operational_day_guards").doc(local.day);
      const availabilityRef=clinicRef.collection("practitioner_availability").doc(`${doctorId}_${local.day}`);
      const [guard,availability]=await tx.getAll(guardRef,availabilityRef);
      // The bounded query also includes legacy unassigned bookings, which block
      // every practitioner until explicitly assigned during migration.
      const existing=await tx.get(clinicRef.collection("appointments")
        .where("scheduled_at",">=",Timestamp.fromMillis(instant.getTime()-36*3600000))
        .where("scheduled_at","<=",Timestamp.fromMillis(instant.getTime()+36*3600000)));
      const appointments=existing.docs.filter(doc=>{
        const a=doc.data();return !["cancelled","no_show"].includes(a.status)&&
          // A walk-in waits its turn; it never holds a slot for every doctor.
          (a.practitioner_id===doctorId||(!a.practitioner_id&&a.source!=="walk_in"))&&localParts(a.scheduled_at.toDate(),zone).day===local.day;
      });
      let result:Record<string,unknown>;
      if(kind==="availability"){
        if(uid!==doctorId) throw new HttpsError("permission-denied","Change only your own availability");
        const proposed=sessions(input.sessions,open,close);
        if(appointments.some(doc=>{
          const a=doc.data(), start=localParts(a.scheduled_at.toDate(),zone).minute,end=start+Number(a.duration_minutes??15);
          return !proposed.some(s=>s[0]<=start&&s[1]>=end);
        })) throw new HttpsError("failed-precondition","Availability would invalidate an existing appointment");
        tx.set(availabilityRef,{practitioner_id:doctorId,day:local.day,sessions:proposed,updated_by:uid,updated_at:FieldValue.serverTimestamp()});
        result={status:"saved",day:local.day};
      }else if(kind==="checkIn"){
        if(input.identityChecked!==true||input.arrivalConsent!==true) throw new HttpsError("failed-precondition","Confirm identity and arrival consent");
        const appointmentId=id(input.appointmentId),doc=existing.docs.find(d=>d.id===appointmentId),a=doc?.data();
        if(!doc||a?.practitioner_id!==doctorId||!["booked","confirmed"].includes(a.status)) throw new HttpsError("failed-precondition","Review the current appointment state");
        if(localParts(a.scheduled_at.toDate(),zone).day!==localParts(now(),zone).day) throw new HttpsError("failed-precondition","Check-in is available on the appointment day");
        tx.update(doc.ref,{status:"confirmed",arrival_at:a.arrival_at??FieldValue.serverTimestamp(),arrival_by:a.arrival_by??uid,identity_checked:true,updated_at:FieldValue.serverTimestamp()});
        result={status:"confirmed",appointmentId};
      }else if(kind==="assign"){
        // An online request arrives without a registered patient, and often
        // without a doctor. Reception completes it before check-in.
        const appointmentId=id(input.appointmentId),patientId=id(input.patientId);
        const doc=existing.docs.find(d=>d.id===appointmentId),a=doc?.data();
        if(!doc||!a||!["booked","pending"].includes(a.status)) throw new HttpsError("failed-precondition","Review the current appointment state");
        if((a.patient_id&&a.patient_id!==patientId)||(a.practitioner_id&&a.patient_id)) throw new HttpsError("failed-precondition","This booking is already complete");
        // The patient agreed on another time the same day.
        const moved=input.newStart===undefined?null:new Date(String(input.newStart));
        if(moved&&(!Number.isFinite(moved.getTime())||moved<=now()||localParts(moved,zone).day!==local.day)) throw new HttpsError("invalid-argument","Choose a later time on the same day");
        const at=moved??a.scheduled_at.toDate() as Date;
        const start=at.getTime(),length=Number(a.duration_minutes??15),end=start+length*60000,minute=localParts(at,zone).minute;
        const active=sessions(availability.data()?.sessions??[[open,close]],open,close);
        if(!active.some(s=>s[0]<=minute&&s[1]>=minute+length)) throw new HttpsError("out-of-range","The doctor is not available at this time");
        if(appointments.some(other=>{const b=other.data(),from=b.scheduled_at.toMillis();return other.id!==appointmentId&&b.practitioner_id===doctorId&&overlaps(start,end,from,from+Number(b.duration_minutes??15)*60000);})) throw new HttpsError("already-exists","This doctor already has a visit at this time");
        const patient=await tx.get(clinicRef.collection("patients").doc(patientId));
        if(!patient.exists) throw new HttpsError("not-found","Register the patient first");
        const p=patient.data()!;
        tx.update(doc.ref,{patient_id:patientId,patient_name:[p.first_name,p.middle_name,p.last_name].filter(Boolean).join(" "),
          practitioner_id:doctorId,practitioner_name:doctor.data()?.display_name??doctor.data()?.name??doctorId,
          ...(moved?{scheduled_at:Timestamp.fromDate(moved)}:{}),updated_at:FieldValue.serverTimestamp()});
        result={status:"assigned",appointmentId};
      }else{
        const patientId=id(input.patientId),duration=Number(input.duration),patientRef=clinicRef.collection("patients").doc(patientId);
        if(!Number.isInteger(duration)||duration<5||duration>120||duration%5!==0||local.minute%5!==0||instant.getUTCSeconds()!==0||instant.getUTCMilliseconds()!==0||instant<=now()||instant.getTime()>now().getTime()+366*86400000) throw new HttpsError("invalid-argument","Choose a future five-minute-aligned interval up to two hours");
        const reason=String(input.reason??"").trim();
        if(reason.length>500) throw new HttpsError("invalid-argument","Reason is too long");
        const endLocal=localParts(new Date(instant.getTime()+duration*60000),zone);
        if(endLocal.day!==local.day||endLocal.minute!==local.minute+duration) throw new HttpsError("failed-precondition","Choose an interval that does not cross a timezone transition");
        const active=sessions(availability.data()?.sessions??[[open,close]],open,close);
        if(!active.some(s=>s[0]<=local.minute&&s[1]>=local.minute+duration)||local.minute+duration>1440) throw new HttpsError("failed-precondition","The complete visit must fit a working session");
        if(appointments.some(doc=>{const a=doc.data(),start=a.scheduled_at.toMillis();return overlaps(instant.getTime(),instant.getTime()+duration*60000,start,start+Number(a.duration_minutes??15)*60000);})) throw new HttpsError("already-exists","This interval is no longer available");
        const patient=await tx.get(patientRef);
        if(!patient.exists) throw new HttpsError("not-found","Register the patient first");
        const p=patient.data()!,appointmentRef=clinicRef.collection("appointments").doc(operationId);
        const prior=await tx.get(appointmentRef);
        if(prior.exists) throw new HttpsError("already-exists","Appointment ID is already in use");
        tx.set(appointmentRef,{patient_id:patientId,patient_name:[p.first_name,p.middle_name,p.last_name].filter(Boolean).join(" "),phone:p.phone??"",email:p.email??"",locale:p.locale??"en",notification_consent:false,
          scheduled_at:Timestamp.fromDate(instant),duration_minutes:duration,practitioner_id:doctorId,
          practitioner_name:doctor.data()?.display_name??doctor.data()?.name??doctorId,reason,status:"booked",created_by:uid,
          doctor_fee:0,clinic_fee:0,amount_paid:0,created_at:FieldValue.serverTimestamp(),updated_at:FieldValue.serverTimestamp()});
        result={status:"booked",appointmentId:operationId};
      }
      tx.set(guardRef,{revision:Number(guard.data()?.revision??0)+1,updated_at:FieldValue.serverTimestamp()});
      tx.set(receiptRef,{digest,result,actor_id:uid,created_at:FieldValue.serverTimestamp()});
      tx.set(clinicRef.collection("audit_logs").doc(`${uid}_${operationId}`),{action:`operational_${kind}`,actor_id:uid,practitioner_id:doctorId,operation_id:operationId,created_at:FieldValue.serverTimestamp()});
      return result;
    });
  };
}

export const operationalCommand=onCall({region:"asia-south1"},request=>
  createOperationalHandler(getFirestore())({auth:request.auth,data:request.data}));

/** Who can be booked. Nurses may look at the calendar but never write to it. */
export const createPractitionersHandler=(db:Firestore)=>async(request:{auth?:{uid:string}|null;data?:Record<string,unknown>|null})=>{
  if(!request.auth) throw new HttpsError("unauthenticated","Sign in first");
  const viewers=["nurse","vaccinator","vaccination"],clinicId=id(request.data?.clinicId);
  const [actor,clinic,platform]=await db.getAll(db.doc(`users/${request.auth.uid}`),db.doc(`clinics/${clinicId}`),db.doc("platform_settings/modules"));
  const r=access(actor.data()??{},clinic.data()??{},clinicId,platform.data()??{},viewers);
  const broad=r.some(v=>[...administrators,"reception","receptionist",...viewers].includes(v));
  const users=await db.collection("users").where("clinic_ids","array-contains",clinicId).get();
  return {enabled:clinic.data()?.operational_v2!==false,doctors:users.docs.filter(u=>u.data().status==="approved"&&roles(u.data(),clinicId).some(v=>clinical.includes(v))&&(broad||u.id===request.auth!.uid))
    .map(u=>({id:u.id,name:u.data().display_name??u.data().name??u.id}))};
};

export const operationalPractitioners=onCall({region:"asia-south1"},request=>
  createPractitionersHandler(getFirestore())({auth:request.auth,data:request.data}));
