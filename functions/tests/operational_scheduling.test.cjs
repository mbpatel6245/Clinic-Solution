const {test,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore,Timestamp}=require('firebase-admin/firestore');
const {createOperationalHandler,createPractitionersHandler}=require('../lib/operational_scheduling.js');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-clinic-operations'}),db=getFirestore(app);
after(()=>deleteApp(app));
const runId=require('node:crypto').randomUUID();
let sequence=0;
async function setup(){
  const clinicId=`clinic-${runId}-${++sequence}`,uid=`staff-${runId}-${sequence}`,doctorId=`doctor-${runId}-${sequence}`;
  await Promise.all([
    db.doc(`clinics/${clinicId}`).set({active:true,operational_v2:true,timezone:'Asia/Kolkata',opening_time:'09:00',closing_time:'18:00',working_days:[1,2,3,4,5,6],enabled_modules:['appointments','patients']}),
    db.doc(`users/${uid}`).set({status:'approved',role:'receptionist',clinic_ids:[clinicId]}),
    db.doc(`users/${doctorId}`).set({status:'approved',role:'doctor',display_name:'Synthetic Doctor',clinic_ids:[clinicId]}),
    db.doc(`clinics/${clinicId}/patients/patient`).set({first_name:'Synthetic',last_name:'Patient',phone:'+919000000123'}),
  ]);
  const run=createOperationalHandler(db,()=>new Date('2026-11-01T00:00:00Z'));
  const input={clinicId,doctorId,kind:'book',operationId:'booking',patientId:'patient',start:'2026-11-02T03:30:00Z',duration:20,reason:'Synthetic review'};
  return {clinicId,uid,doctorId,input,run,call:data=>run({auth:{uid},data:{...input,...data}})};
}
test('racing overlapping bookings accept exactly one complete interval',async()=>{
  const f=await setup();
  const results=await Promise.allSettled([f.call({}),f.call({operationId:'racer',start:'2026-11-02T03:40:00Z'})]);
  assert.equal(results.filter(r=>r.status==='fulfilled').length,1);
  assert.equal((await db.collection(`clinics/${f.clinicId}/appointments`).get()).size,1);
});
test('lost acknowledgement replay keeps one appointment and rejects changed ID reuse',async()=>{
  const f=await setup(),first=await f.call({});
  assert.deepEqual(await f.call({}),first);
  await assert.rejects(f.call({duration:30}),e=>e.code==='already-exists');
  await f.call({operationId:'adjacent',start:'2026-11-02T03:50:00Z'});
  assert.equal((await db.collection(`clinics/${f.clinicId}/appointments`).get()).size,2);
});

test('arrival requires separate acknowledgements and repeats without duplicate audit entries',async()=>{
  const f=await setup();await f.call({});
  const run=createOperationalHandler(db,()=>new Date('2026-11-02T03:00:00Z'));
  const data={...f.input,kind:'checkIn',operationId:'arrival',appointmentId:'booking',identityChecked:true,arrivalConsent:false};
  await assert.rejects(run({auth:{uid:f.uid},data}),e=>e.code==='failed-precondition');
  const ref=db.doc(`clinics/${f.clinicId}/appointments/booking`);
  assert.equal((await ref.get()).data().status,'booked');
  data.arrivalConsent=true;
  const first=await run({auth:{uid:f.uid},data});
  const arrived=(await ref.get()).data();
  assert.equal(arrived.status,'confirmed');assert.equal(arrived.identity_checked,true);
  assert.equal(arrived.arrival_by,f.uid);assert.ok(arrived.arrival_at);
  const count=(await db.collection(`clinics/${f.clinicId}/audit_logs`).get()).size;
  assert.deepEqual(await run({auth:{uid:f.uid},data}),first);
  assert.equal((await db.collection(`clinics/${f.clinicId}/audit_logs`).get()).size,count);
});
test('availability edits cannot invalidate any part of a booked visit',async()=>{
  const f=await setup();await f.call({});
  await assert.rejects(f.run({auth:{uid:f.doctorId},data:{...f.input,kind:'availability',operationId:'break-edit',sessions:[[550,1080]]}}),e=>e.code==='failed-precondition');
  assert.equal((await db.collection(`clinics/${f.clinicId}/practitioner_availability`).get()).size,0);
});
test('legacy unassigned intervals block reservations; closed and short sessions reject',async()=>{
  const f=await setup();
  await db.doc(`clinics/${f.clinicId}/appointments/legacy`).set({scheduled_at:Timestamp.fromDate(new Date('2026-11-02T03:40:00Z')),status:'booked'});
  await assert.rejects(f.call({}),e=>e.code==='already-exists');
  await assert.rejects(f.call({operationId:'closed',start:'2026-11-08T03:30:00Z'}),e=>e.code==='failed-precondition');
  await assert.rejects(f.call({operationId:'late',start:'2026-11-02T12:20:00Z',duration:20}),e=>e.code==='failed-precondition');
});
test('revoked membership and disabled migration fail closed before any write',async()=>{
  const f=await setup();
  await db.doc(`users/${f.uid}`).update({clinic_ids:[]});
  await assert.rejects(f.call({}),e=>e.code==='permission-denied');
  await db.doc(`users/${f.uid}`).update({clinic_ids:[f.clinicId]});
  await db.doc(`clinics/${f.clinicId}`).update({operational_v2:false});
  await assert.rejects(f.call({}),e=>e.code==='failed-precondition');
  assert.equal((await db.collection(`clinics/${f.clinicId}/appointments`).get()).size,0);
});
test('a clock transition cannot move a visit outside its working session',async()=>{
  const f=await setup();
  await db.doc(`clinics/${f.clinicId}`).update({timezone:'America/New_York',opening_time:'01:00',closing_time:'04:00',working_days:[7]});
  await assert.rejects(f.call({start:'2026-11-01T05:50:00Z'}),e=>e.code==='failed-precondition');
});
test('reception completes an online request before check-in',async()=>{
  const f=await setup(),ref=db.doc(`clinics/${f.clinicId}/appointments/web`);
  await ref.set({patient_id:'',patient_name:'Online Name',phone:'9811122233',scheduled_at:Timestamp.fromDate(new Date(f.input.start)),status:'booked',source:'public_web'});
  const assign=data=>f.call({kind:'assign',operationId:'assign',appointmentId:'web',...data});
  await assert.rejects(assign({patientId:'missing'}),e=>e.code==='not-found');
  const first=await assign({});
  assert.deepEqual(first,{status:'assigned',appointmentId:'web'});
  const saved=(await ref.get()).data();
  assert.equal(saved.patient_id,'patient');assert.equal(saved.practitioner_id,f.doctorId);
  assert.equal(saved.patient_name,'Synthetic Patient');assert.equal(saved.status,'booked');
  assert.deepEqual(await assign({}),first);
  await assert.rejects(assign({operationId:'again'}),e=>e.code==='failed-precondition');
});
test('an online request cannot overlap the doctor, but can move the same day',async()=>{
  const f=await setup(),ref=db.doc(`clinics/${f.clinicId}/appointments/web`);
  await f.call({});
  await ref.set({patient_id:'',patient_name:'Online',scheduled_at:Timestamp.fromDate(new Date('2026-11-02T03:40:00Z')),status:'booked'});
  const assign=data=>f.call({kind:'assign',appointmentId:'web',start:'2026-11-02T03:40:00Z',...data});
  await assert.rejects(assign({operationId:'a1'}),e=>e.code==='already-exists');
  await assert.rejects(assign({operationId:'a2',newStart:'2026-11-03T05:00:00Z'}),e=>e.code==='invalid-argument');
  await assert.rejects(assign({operationId:'a3',newStart:'2026-11-02T12:25:00Z'}),e=>e.code==='out-of-range');
  await assign({operationId:'a4',newStart:'2026-11-02T05:00:00Z'});
  assert.equal((await ref.get()).data().scheduled_at.toDate().toISOString(),'2026-11-02T05:00:00.000Z');
});

test('a walk-in is checked in once, outside clinic hours too, and goes to the only doctor',async()=>{
  const f=await setup(),at=new Date('2026-11-01T18:00:00Z');// Sunday night
  const run=createOperationalHandler(db,()=>at),data={clinicId:f.clinicId,kind:'walkIn',operationId:'walk',patientId:'patient'};
  const call=(extra={},uid=f.uid)=>run({auth:{uid},data:{...data,...extra}});
  await assert.rejects(call({},f.doctorId),e=>e.code==='permission-denied');
  await assert.rejects(call({patientId:'missing'}),e=>e.code==='not-found');
  const results=await Promise.all([call(),call()]);
  assert.deepEqual(results,[{status:'confirmed',appointmentId:'walk'},{status:'confirmed',appointmentId:'walk'}]);
  const visits=await db.collection(`clinics/${f.clinicId}/appointments`).get();
  assert.equal(visits.size,1);
  const visit=visits.docs[0].data();
  assert.equal(visit.status,'confirmed');assert.ok(visit.arrival_at);assert.equal(visit.practitioner_id,f.doctorId);
  assert.equal(visit.patient_name,'Synthetic Patient');assert.equal(visit.source,'walk_in');
  // Asking again the same day finds the visit that is already waiting.
  assert.deepEqual(await call({operationId:'walk-2'}),{status:'confirmed',appointmentId:'walk'});
});
test('a walk-in checks in the booking the patient has today and never blocks slots',async()=>{
  const f=await setup();
  await f.call({});
  const at=new Date('2026-11-02T03:00:00Z'),run=createOperationalHandler(db,()=>at);
  const walk=(operationId,patientId)=>run({auth:{uid:f.uid},data:{clinicId:f.clinicId,kind:'walkIn',operationId,patientId}});
  assert.deepEqual(await walk('walk','patient'),{status:'confirmed',appointmentId:'booking'});
  assert.ok((await db.doc(`clinics/${f.clinicId}/appointments/booking`).get()).data().arrival_at);
  // Two doctors: the visit stays open for either of them.
  await db.doc(`users/second-${f.uid}`).set({status:'approved',role:'doctor',clinic_ids:[f.clinicId]});
  await db.doc(`clinics/${f.clinicId}/patients/other`).set({first_name:'Other'});
  await run({auth:{uid:f.uid},data:{clinicId:f.clinicId,kind:'walkIn',operationId:'open',patientId:'other'}});
  assert.equal((await db.doc(`clinics/${f.clinicId}/appointments/open`).get()).data().practitioner_id,undefined);
  await db.doc(`clinics/${f.clinicId}/appointments/open`).update({scheduled_at:Timestamp.fromDate(new Date('2026-11-02T05:00:00Z'))});
  await run({auth:{uid:f.uid},data:{...f.input,operationId:'free',start:'2026-11-02T05:00:00Z'}});
});
test('a call without details is refused, not a server fault',async()=>{
  const f=await setup();
  await assert.rejects(f.run({auth:{uid:f.uid},data:null}),e=>e.code==='invalid-argument');
});
test('nurses read the doctors on the calendar and cannot book',async()=>{
  const f=await setup(),nurse=`nurse-${f.uid}`,list=createPractitionersHandler(db);
  await db.doc(`users/${nurse}`).set({status:'approved',role:'nurse',clinic_ids:[f.clinicId]});
  assert.deepEqual((await list({auth:{uid:nurse},data:{clinicId:f.clinicId}})).doctors,[{id:f.doctorId,name:'Synthetic Doctor'}]);
  await assert.rejects(f.run({auth:{uid:nurse},data:f.input}),e=>e.code==='permission-denied');
  await db.doc(`users/${nurse}`).update({role:'accountant'});
  await assert.rejects(list({auth:{uid:nurse},data:{clinicId:f.clinicId}}),e=>e.code==='permission-denied');
  await assert.rejects(list({auth:{uid:nurse},data:null}),e=>e.code==='invalid-argument');
});
