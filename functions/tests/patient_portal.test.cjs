const {test,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore,Timestamp}=require('firebase-admin/firestore');
const {createPatientPortalHandler,MESSAGE_LIMIT_PER_HOUR}=require('../lib/patient_portal.js');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-clinic-portal'}),db=getFirestore(app);
after(()=>deleteApp(app));
const runId=require('node:crypto').randomUUID();
let sequence=0;
const NOW=new Date('2026-11-01T00:00:00Z');
async function setup(){
  const n=++sequence,clinicId=`clinic-${runId}-${n}`;
  const ids={patient:`patient-${n}`,other:`other-${n}`,reception:`reception-${n}`,doctor:`doctor-${n}`,admin:`admin-${n}`,accounts:`accounts-${n}`};
  await Promise.all([
    db.doc(`clinics/${clinicId}`).set({active:true,timezone:'Asia/Kolkata',opening_time:'09:00',closing_time:'18:00',working_days:[1,2,3,4,5,6]}),
    db.doc(`users/${ids.patient}`).set({status:'approved',role:'patient',display_name:'Synthetic Patient',clinic_ids:[clinicId]}),
    db.doc(`users/${ids.other}`).set({status:'approved',role:'patient',display_name:'Other Patient',clinic_ids:[clinicId]}),
    db.doc(`users/${ids.reception}`).set({status:'approved',role:'receptionist',clinic_ids:[clinicId]}),
    db.doc(`users/${ids.doctor}`).set({status:'approved',role:'doctor',display_name:'Synthetic Doctor',clinic_ids:[clinicId]}),
    db.doc(`users/${ids.admin}`).set({status:'approved',role:'clinic_admin',clinic_ids:[clinicId]}),
    db.doc(`users/${ids.accounts}`).set({status:'approved',role:'accountant',clinic_ids:[clinicId]}),
    db.doc(`clinics/${clinicId}/invoices/inv1`).set({patient_id:ids.patient,patient_name:'Synthetic Patient',lines:[{label:'Consultation',amount:800},{label:'Review',amount:200}],amount_paid:900,status:'paid'}),
    db.doc(`clinics/${clinicId}/patients/record-${n}`).set({first_name:'Synthetic',phone:'+919000000001',user_id:ids.patient}),
    db.doc(`clinics/${clinicId}/appointments/visit`).set({patient_name:'Synthetic Patient',phone:'+919000000001',created_by:ids.patient,status:'booked',practitioner_id:ids.doctor,duration_minutes:15,scheduled_at:Timestamp.fromDate(new Date('2026-11-02T04:00:00Z'))}),
    db.doc(`clinics/${clinicId}/appointments/busy`).set({patient_name:'Someone',phone:'+919000000002',created_by:ids.reception,status:'booked',practitioner_id:ids.doctor,duration_minutes:15,scheduled_at:Timestamp.fromDate(new Date('2026-11-02T05:00:00Z'))}),
  ]);
  const run=createPatientPortalHandler(db,()=>NOW);
  const as=(uid)=>(data)=>run({auth:{uid},data:{clinicId,...data}});
  return {clinicId,ids,run,patient:as(ids.patient),other:as(ids.other),reception:as(ids.reception),doctor:as(ids.doctor),admin:as(ids.admin),accounts:as(ids.accounts)};
}

test('patient message is stored once and replays return the same result',async()=>{
  const f=await setup();
  const first=await f.patient({kind:'sendMessage',operationId:'m1',topic:'appointment',text:'Can I come earlier?'});
  assert.deepEqual(await f.patient({kind:'sendMessage',operationId:'m1',topic:'appointment',text:'Can I come earlier?'}),first);
  await assert.rejects(f.patient({kind:'sendMessage',operationId:'m1',topic:'appointment',text:'changed'}),e=>e.code==='already-exists');
  const messages=await db.collection(`clinics/${f.clinicId}/patient_conversations/${f.ids.patient}/messages`).get();
  assert.equal(messages.size,1);
  const summary=(await db.doc(`clinics/${f.clinicId}/patient_conversations/${f.ids.patient}`).get()).data();
  assert.equal(summary.unread_for_staff,1);assert.equal(summary.last_sender_role,'patient');
  assert.equal(summary.text,undefined,'summaries never copy message text');
});

test('reception replies on logistics but not clinical topics; doctor can',async()=>{
  const f=await setup();
  await f.patient({kind:'sendMessage',operationId:'m1',topic:'clinical',text:'Is the rash normal?'});
  await assert.rejects(f.reception({kind:'sendMessage',operationId:'r1',patientId:f.ids.patient,topic:'clinical',text:'Reply'}),e=>e.code==='permission-denied');
  await f.reception({kind:'sendMessage',operationId:'r2',patientId:f.ids.patient,topic:'appointment',text:'Please book a visit'});
  await f.doctor({kind:'sendMessage',operationId:'d1',patientId:f.ids.patient,topic:'clinical',text:'Please come in'});
  const summary=(await db.doc(`clinics/${f.clinicId}/patient_conversations/${f.ids.patient}`).get()).data();
  assert.equal(summary.unread_for_patient,2);assert.equal(summary.unread_for_staff,0);
  await assert.rejects(f.reception({kind:'sendMessage',operationId:'r3',patientId:f.ids.other,topic:'general',text:'Hello'}),e=>e.code==='failed-precondition');
});

test('patients are rate limited',async()=>{
  const f=await setup();
  for(let i=0;i<MESSAGE_LIMIT_PER_HOUR;i++) await f.patient({kind:'sendMessage',operationId:`m${i}`,topic:'general',text:`hi ${i}`});
  await assert.rejects(f.patient({kind:'sendMessage',operationId:'over',topic:'general',text:'one more'}),e=>e.code==='resource-exhausted');
});

test('reschedule keeps the original booking until approved and rejects clashes',async()=>{
  const f=await setup();
  await assert.rejects(f.other({kind:'requestChange',operationId:'x',appointmentId:'visit',change:'cancel',reason:'not mine'}),e=>e.code==='not-found');
  await f.patient({kind:'requestChange',operationId:'q1',appointmentId:'visit',change:'reschedule',start:'2026-11-02T05:05:00Z',reason:'Work meeting'});
  await assert.rejects(f.patient({kind:'requestChange',operationId:'q2',appointmentId:'visit',change:'cancel',reason:'again'}),e=>e.code==='already-exists');
  const visit=db.doc(`clinics/${f.clinicId}/appointments/visit`);
  assert.equal((await visit.get()).data().scheduled_at.toDate().toISOString(),'2026-11-02T04:00:00.000Z');
  await assert.rejects(f.reception({kind:'reviewRequest',operationId:'a1',requestId:'q1',decision:'approve'}),e=>e.code==='already-exists');
  assert.equal((await visit.get()).data().scheduled_at.toDate().toISOString(),'2026-11-02T04:00:00.000Z');
  await f.reception({kind:'reviewRequest',operationId:'a2',requestId:'q1',decision:'decline',note:'That slot is taken'});
  await f.patient({kind:'requestChange',operationId:'q3',appointmentId:'visit',change:'reschedule',start:'2026-11-02T06:00:00Z',reason:'Work meeting'});
  await f.reception({kind:'reviewRequest',operationId:'a3',requestId:'q3',decision:'approve'});
  const moved=(await visit.get()).data();
  assert.equal(moved.scheduled_at.toDate().toISOString(),'2026-11-02T06:00:00.000Z');
  assert.equal(moved.rescheduled_from.toDate().toISOString(),'2026-11-02T04:00:00.000Z');
  await assert.rejects(f.reception({kind:'reviewRequest',operationId:'a4',requestId:'q3',decision:'approve'}),e=>e.code==='failed-precondition');
});

test('a clinic offer moves the visit only when the patient accepts a still-free slot',async()=>{
  const f=await setup();
  const visit=db.doc(`clinics/${f.clinicId}/appointments/visit`);
  const start=async()=>(await visit.get()).data().scheduled_at.toDate().toISOString();
  await f.patient({kind:'requestChange',operationId:'o1',appointmentId:'visit',change:'reschedule',start:'2026-11-02T05:05:00Z',reason:'Work meeting'});
  await assert.rejects(f.reception({kind:'reviewRequest',operationId:'r0',requestId:'o1',decision:'offer',start:'2026-11-02T06:00:00Z'}),e=>e.code==='invalid-argument');
  await assert.rejects(f.patient({kind:'respondOffer',operationId:'p0',requestId:'o1',accept:true}),e=>e.code==='failed-precondition');
  // An offer of a taken slot is refused when the patient accepts it.
  await f.reception({kind:'reviewRequest',operationId:'r1',requestId:'o1',decision:'offer',start:'2026-11-02T05:05:00Z',note:'Closest time we have'});
  assert.equal((await db.doc(`clinics/${f.clinicId}/patient_requests/o1`).get()).data().status,'offered');
  await assert.rejects(f.other({kind:'respondOffer',operationId:'p1',requestId:'o1',accept:true}),e=>e.code==='not-found');
  await assert.rejects(f.patient({kind:'respondOffer',operationId:'p2',requestId:'o1',accept:true}),e=>e.code==='already-exists');
  assert.equal(await start(),'2026-11-02T04:00:00.000Z');
  await f.patient({kind:'respondOffer',operationId:'p3',requestId:'o1',accept:false});
  assert.equal((await db.doc(`clinics/${f.clinicId}/patient_requests/o1`).get()).data().status,'offer_declined');
  assert.equal(await start(),'2026-11-02T04:00:00.000Z');
  // A free slot moves the visit once accepted.
  await f.patient({kind:'requestChange',operationId:'o2',appointmentId:'visit',change:'reschedule',start:'2026-11-02T05:05:00Z',reason:'Work meeting'});
  await f.reception({kind:'reviewRequest',operationId:'r2',requestId:'o2',decision:'offer',start:'2026-11-02T06:00:00Z',note:'Is this better?'});
  assert.equal(await start(),'2026-11-02T04:00:00.000Z');
  await f.patient({kind:'respondOffer',operationId:'p4',requestId:'o2',accept:true});
  assert.equal(await start(),'2026-11-02T06:00:00.000Z');
  assert.equal((await db.doc(`clinics/${f.clinicId}/patient_requests/o2`).get()).data().status,'approved');
});

test('cancel requests can be withdrawn only by their owner',async()=>{
  const f=await setup();
  await f.patient({kind:'requestChange',operationId:'c1',appointmentId:'visit',change:'cancel',reason:'Feeling better'});
  await assert.rejects(f.other({kind:'withdrawRequest',operationId:'w0',requestId:'c1'}),e=>e.code==='not-found');
  await f.patient({kind:'withdrawRequest',operationId:'w1',requestId:'c1'});
  assert.equal((await db.doc(`clinics/${f.clinicId}/appointments/visit`).get()).data().status,'booked');
  await f.patient({kind:'requestChange',operationId:'c2',appointmentId:'visit',change:'cancel',reason:'Feeling better'});
  await f.reception({kind:'reviewRequest',operationId:'a1',requestId:'c2',decision:'approve'});
  assert.equal((await db.doc(`clinics/${f.clinicId}/appointments/visit`).get()).data().status,'cancelled');
});

test('contact corrections apply on approval; clinical ones need a clinician',async()=>{
  const f=await setup();
  await f.patient({kind:'requestCorrection',operationId:'k1',field:'phone',proposedValue:'+919000000009',reason:'New number'});
  await f.reception({kind:'reviewRequest',operationId:'a1',requestId:'k1',decision:'approve'});
  const record=(await db.collection(`clinics/${f.clinicId}/patients`).where('user_id','==',f.ids.patient).get()).docs[0].data();
  assert.equal(record.phone,'+919000000009');
  await f.patient({kind:'requestCorrection',operationId:'k2',field:'clinical_record',proposedValue:'Allergy is to penicillin, not sulfa'});
  await assert.rejects(f.reception({kind:'reviewRequest',operationId:'a2',requestId:'k2',decision:'approve'}),e=>e.code==='permission-denied');
  await f.doctor({kind:'reviewRequest',operationId:'a3',requestId:'k2',decision:'approve',note:'Amended in chart'});
  await assert.rejects(f.patient({kind:'requestCorrection',operationId:'k3',field:'role',proposedValue:'admin'}),e=>e.code==='invalid-argument');
});

test('consent needs every choice and only the patient can set it',async()=>{
  const f=await setup();
  await assert.rejects(f.patient({kind:'updateConsent',operationId:'c0',consents:{sms:true}}),e=>e.code==='invalid-argument');
  await f.patient({kind:'updateConsent',operationId:'c1',consents:{sms:true,whatsapp:false,email:true,share_records:false}});
  const saved=(await db.doc(`clinics/${f.clinicId}/patient_consents/${f.ids.patient}`).get()).data();
  assert.equal(saved.sms,true);assert.equal(saved.share_records,false);
  await assert.rejects(f.reception({kind:'updateConsent',operationId:'c2',consents:{sms:true,whatsapp:true,email:true,share_records:true}}),e=>e.code==='permission-denied');
});

test('outsiders and unapproved accounts are refused',async()=>{
  const f=await setup();
  await db.doc('users/stranger').set({status:'approved',role:'patient',clinic_ids:['elsewhere']});
  await assert.rejects(f.run({auth:{uid:'stranger'},data:{clinicId:f.clinicId,kind:'sendMessage',operationId:'s',topic:'general',text:'hi'}}),e=>e.code==='permission-denied');
  await db.doc(`users/${f.ids.other}`).update({status:'pending'});
  await assert.rejects(f.other({kind:'sendMessage',operationId:'s',topic:'general',text:'hi'}),e=>e.code==='permission-denied');
  await assert.rejects(f.run({auth:null,data:{}}),e=>e.code==='unauthenticated');
});

test('a records copy request is decided by a clinic admin with a reason',async()=>{
  const f=await setup();
  await assert.rejects(f.reception({kind:'requestDataCopy',operationId:'x',scope:'All my visit summaries'}),e=>e.code==='permission-denied');
  await f.patient({kind:'requestDataCopy',operationId:'d1',scope:'Released visit summaries from October'});
  await assert.rejects(f.patient({kind:'requestDataCopy',operationId:'d2',scope:'Again please'}),e=>e.code==='already-exists');
  const saved=(await db.doc(`clinics/${f.clinicId}/patient_requests/d1`).get()).data();
  assert.equal(saved.kind,'data_copy');assert.equal(saved.scope,'admin');
  await assert.rejects(f.reception({kind:'reviewRequest',operationId:'r1',requestId:'d1',decision:'approve',note:'Fine'}),e=>e.code==='permission-denied');
  await assert.rejects(f.doctor({kind:'reviewRequest',operationId:'r2',requestId:'d1',decision:'approve',note:'Fine'}),e=>e.code==='permission-denied');
  await assert.rejects(f.admin({kind:'reviewRequest',operationId:'r3',requestId:'d1',decision:'approve'}),e=>e.code==='invalid-argument');
  await f.admin({kind:'reviewRequest',operationId:'r4',requestId:'d1',decision:'approve',note:'Released to your portal'});
  assert.equal((await db.doc(`clinics/${f.clinicId}/patient_requests/d1`).get()).data().status,'approved');
});

test('a billing review covers only own invoices and never moves money',async()=>{
  const f=await setup();
  await assert.rejects(f.other({kind:'requestBillingReview',operationId:'b0',invoiceId:'inv1',type:'refund',reason:'Not my bill'}),e=>e.code==='not-found');
  await assert.rejects(f.patient({kind:'requestBillingReview',operationId:'b1',invoiceId:'inv1',type:'cash',reason:'Refund please'}),e=>e.code==='invalid-argument');
  await f.patient({kind:'requestBillingReview',operationId:'b2',invoiceId:'inv1',type:'refund',reason:'Charged twice for review'});
  await assert.rejects(f.patient({kind:'requestBillingReview',operationId:'b3',invoiceId:'inv1',type:'question',reason:'Another question'}),e=>e.code==='already-exists');
  const saved=(await db.doc(`clinics/${f.clinicId}/patient_requests/b2`).get()).data();
  assert.equal(saved.scope,'billing');assert.equal(saved.invoice_total,1000);assert.equal(saved.invoice_paid,900);
  await assert.rejects(f.reception({kind:'reviewRequest',operationId:'r1',requestId:'b2',decision:'approve',note:'ok'}),e=>e.code==='permission-denied');
  await assert.rejects(f.accounts({kind:'reviewRequest',operationId:'r2',requestId:'b2',decision:'approve',note:'Too much',amount:950}),e=>e.code==='invalid-argument');
  await f.accounts({kind:'reviewRequest',operationId:'r3',requestId:'b2',decision:'approve',note:'Review fee refunded at the desk',amount:200});
  const decided=(await db.doc(`clinics/${f.clinicId}/patient_requests/b2`).get()).data();
  assert.equal(decided.status,'approved');assert.equal(decided.approved_amount,200);
  const invoice=(await db.doc(`clinics/${f.clinicId}/invoices/inv1`).get()).data();
  assert.equal(invoice.amount_paid,900);assert.equal(invoice.status,'paid');
});

test('front desk routes a clinical question to the next visit doctor; reception then loses it',async()=>{
  const f=await setup();
  await db.doc(`clinics/${f.clinicId}/appointments/visit`).update({practitioner_name:'Synthetic Doctor'});
  await f.patient({kind:'sendMessage',operationId:'m1',topic:'appointment',text:'Should I bring my glucose readings?'});
  await assert.rejects(f.patient({kind:'routeToClinician',operationId:'p1',patientId:f.ids.patient,messageId:'m1',note:'Asks what to bring'}),e=>e.code==='permission-denied');
  await assert.rejects(f.reception({kind:'routeToClinician',operationId:'r0',patientId:f.ids.patient,messageId:'m1',note:'x'}),e=>e.code==='invalid-argument');
  const result=await f.reception({kind:'routeToClinician',operationId:'r1',patientId:f.ids.patient,messageId:'m1',note:'Asks what to bring. Please confirm.'});
  assert.equal(result.status,'routed');assert.equal(result.assignedClinicianName,'Synthetic Doctor');
  const message=(await db.doc(`clinics/${f.clinicId}/patient_conversations/${f.ids.patient}/messages/m1`).get()).data();
  assert.equal(message.topic,'clinical');assert.equal(message.original_topic,'appointment');assert.equal(message.assigned_clinician_id,f.ids.doctor);
  const summary=(await db.doc(`clinics/${f.clinicId}/patient_conversations/${f.ids.patient}`).get()).data();
  assert.equal(summary.needs_clinical_reply,true);
  await assert.rejects(f.reception({kind:'routeToClinician',operationId:'r2',patientId:f.ids.patient,messageId:'m1',note:'Again please'}),e=>e.code==='failed-precondition');
  await assert.rejects(f.reception({kind:'routeToClinician',operationId:'r3',patientId:f.ids.patient,messageId:'none',note:'Missing one'}),e=>e.code==='not-found');
});
