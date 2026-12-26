const {test,beforeEach,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore,Timestamp}=require('firebase-admin/firestore');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-clinic-push-events'}),db=getFirestore();
const {createPushEvents}=require('../lib/push_events.js');
const {forgetTeams}=require('../lib/push_audience.js');
after(()=>deleteApp(app));
let clock=new Date('2026-12-28T04:00:00Z'); // 9:30 am in India
const run=createPushEvents(db,()=>clock);
const jobs=()=>db.collection('notification_outbox').get().then(s=>s.docs.map(d=>d.data().job));
const got=async()=>Object.fromEntries((await jobs()).map(j=>[j.recipient,j.message]).sort());
const user=async(id,role,extra={})=>{
  await db.doc(`users/${id}`).set({status:'approved',role,clinic_ids:['c1'],clinic_roles:{c1:role},...extra});
  await db.doc(`users/${id}/push_tokens/t`).set({token:`t-${id}`,platform:'web',updated_at:Timestamp.fromDate(clock)});
};
const ts=(iso)=>Timestamp.fromDate(new Date(iso));
const visit=(id,data)=>db.doc(`clinics/c1/appointments/${id}`).set({status:'booked',patient_id:'p1',practitioner_id:'doc1',...data});
const change=(before,after,id='x')=>({clinicId:'c1',id,before,after,eventId:'e'});
beforeEach(async()=>{
  clock=new Date('2026-12-28T04:00:00Z');forgetTeams();
  for(const c of await db.listCollections())await db.recursiveDelete(c);
  await db.doc('clinics/c1').set({name:'Maruti Clinic',timezone:'Asia/Kolkata'});
  await db.doc('clinics/c1/patients/p1').set({user_id:'pat',first_name:'Asha'});
  await user('pat','patient');await user('doc1','doctor');await user('doc2','doctor');
  await user('desk','receptionist');await user('boss','clinic_admin');await user('acc','accountant');
});

test('one hour before: every open visit once, however often it runs',async()=>{
  await visit('in',{scheduled_at:ts('2026-12-28T05:00:00Z')});
  await visit('cancelled',{scheduled_at:ts('2026-12-28T05:00:00Z'),status:'cancelled'});
  await visit('later',{scheduled_at:ts('2026-12-28T06:00:00Z')});
  await run.visitReminders();clock=new Date(clock.getTime()+5*60000);await run.visitReminders();
  assert.deepEqual((await jobs()).map(j=>[j.recipient,j.message,j.open]),[['pat','Your visit is today at 10:30 am. See you soon.','appointments']]);
});

test('a video visit: 1 hour, 15 minutes for both sides, and once when the patient is missing',async()=>{
  const video={visit_mode:'video',video_ready:true,video_fee_status:'due',scheduled_at:ts('2026-12-28T05:00:00Z')};
  await visit('v',video);
  await run.visitReminders();
  assert.match((await got()).pat,/video visit is today at 10:30 am.*pay the fee/);
  await visit('v',{...video,video_fee_status:'paid'});
  clock=new Date('2026-12-28T04:45:00Z');await run.visitReminders();
  assert.deepEqual((await jobs()).map(j=>`${j.recipient}:${j.event}`).sort(),['doc1:staff_visit_quarter','pat:visit_hour','pat:visit_quarter']);
  clock=new Date('2026-12-28T05:05:00Z');await run.visitReminders();
  assert.equal((await jobs()).filter(j=>j.event==='visit_started').length,1);
  await visit('w',{...video,video_consent:{given_by:'pat'}});await run.visitReminders();
  assert.equal((await jobs()).filter(j=>j.event==='visit_started').length,1,'a patient who joined hears nothing');
});

test('missed, called in, and turned into a video visit',async()=>{
  const v={status:'booked',patient_id:'p1',scheduled_at:ts('2026-12-28T03:30:00Z')};
  await run.visitChanged(change(v,{...v,status:'no_show'}));
  assert.match((await got()).pat,/^We missed you at your visit on 28 Dec 2026, 9:00 am/);
  await db.recursiveDelete(db.collection('notification_outbox'));
  await run.visitChanged(change({...v,scheduled_at:ts('2026-12-01T03:30:00Z')},{...v,scheduled_at:ts('2026-12-01T03:30:00Z'),status:'no_show'}));
  assert.deepEqual(await got(),{},'closing old visits is silent');
  await run.visitChanged(change(v,{...v,status:'confirmed',called_at:ts('2026-12-28T04:00:00Z')}));
  assert.match((await got()).pat,/your turn/);
});

test('shared prescription and report reach the patient only when they become shared',async()=>{
  const rx={patient_user_id:'pat',shared_with_patient:false};
  await run.prescriptionShared(change(undefined,rx));
  await run.prescriptionShared(change({...rx,shared_with_patient:true},{...rx,shared_with_patient:true}));
  assert.deepEqual(await got(),{});
  await run.prescriptionShared(change(rx,{...rx,shared_with_patient:true}));
  await run.documentShared({...change({shared:false},{shared:true,kind:'labResult',patient_user_id:'pat'}),eventId:'e2'});
  assert.deepEqual((await jobs()).map(j=>[j.event,j.open]).sort(),[['document_shared','patientRecords'],['prescription_shared','patientRecords']]);
});

test('a patient who said no at this clinic gets nothing',async()=>{
  await db.doc('clinics/c1/patient_consents/pat').set({push:false});
  await run.prescriptionShared(change({},{patient_user_id:'pat',shared_with_patient:true}));
  assert.deepEqual(await got(),{});
});

test('patient messages reach who may answer them; quick messages make one alert',async()=>{
  const m={sender_role:'patient',topic:'general',text:'SECRET rash',sender_name:'Asha'};
  await run.patientMessage(change(undefined,m,'pat'));await run.patientMessage(change(undefined,m,'pat'));
  assert.deepEqual(Object.keys(await got()),['boss','desk','doc1','doc2']);
  assert.equal(/SECRET|Asha/.test(JSON.stringify(await jobs())),false);
  await db.recursiveDelete(db.collection('notification_outbox'));
  await db.doc('clinics/c1/patient_conversations/pat').set({assigned_clinician_id:'doc2'});
  await run.patientMessage(change(undefined,{...m,topic:'clinical'},'pat'));
  assert.deepEqual(Object.keys(await got()),['boss','doc2'],'reception cannot read clinical messages');
  await db.recursiveDelete(db.collection('notification_outbox'));
  await run.patientMessage(change(m,{...m,topic:'clinical',routed_at:1,routed_by:'desk',assigned_clinician_id:'doc1'},'pat'));
  await run.patientMessage(change(undefined,{sender_role:'staff'},'pat'));
  assert.deepEqual(Object.keys(await got()),['doc1','pat']);
});

test('a team message reaches the team but not its sender or patients',async()=>{
  await run.teamMessage(change(undefined,{sender_id:'desk',sender_name:'Ravi',text:'SECRET'}));
  assert.deepEqual(Object.keys(await got()),['acc','boss','doc1','doc2']);
  assert.equal(JSON.stringify(await jobs()).includes('SECRET'),false);
});

test('requests go to who decides them, and the answer goes back',async()=>{
  await visit('a1',{scheduled_at:ts('2026-12-30T05:00:00Z'),practitioner_id:'doc2'});
  const r={kind:'reschedule',scope:'logistics',status:'pending',patient_id:'pat',appointment_id:'a1',original_start:ts('2026-12-30T05:00:00Z')};
  await run.patientRequest(change(undefined,r));
  assert.deepEqual(Object.keys(await got()),['boss','desk','doc2']);
  assert.equal((await got()).desk,'A patient asks to move the visit on 30 Dec 2026, 10:30 am. Open Uvilo to answer.');
  const clear=()=>db.recursiveDelete(db.collection('notification_outbox'));
  await clear();await run.patientRequest(change(undefined,{kind:'billing_review',scope:'billing',status:'pending'}));
  assert.deepEqual(Object.keys(await got()),['acc','boss']);
  await clear();await run.patientRequest(change(r,{...r,status:'approved'}));
  assert.deepEqual(await got(),{},'the moved visit sends its own news');
  await run.patientRequest(change(r,{...r,status:'offered'}));
  assert.deepEqual(Object.keys(await got()),['pat']);
  await clear();await run.patientRequest(change({...r,status:'offered'},{...r,status:'approved'}));
  assert.deepEqual(Object.keys(await got()),['boss','desk']);
});

test('bills, online payments, access requests, reminders and new clinics',async()=>{
  const clear=()=>db.recursiveDelete(db.collection('notification_outbox'));
  await run.paymentLink(change(undefined,{invoice_id:'i',patient_id:'pat',created_by:'pat'}));
  assert.deepEqual(await got(),{},'a patient paying needs no notification');
  await run.paymentLink(change(undefined,{invoice_id:'i',patient_id:'p1',created_by:'desk'}));
  assert.deepEqual(Object.keys(await got()),['pat']);
  await clear();await run.onlinePayment(change({amount_paid:0},{amount_paid:500,payment_method:'online'}));
  assert.deepEqual(await got(),{acc:'Online payment received: INR 500.00.',boss:'Online payment received: INR 500.00.'});
  await clear();await run.accessRequest(change(undefined,{status:'pending',requester_uid:'desk'}));
  await run.accessRequest(change({status:'pending'},{status:'approved',requester_uid:'desk'}));
  assert.deepEqual(Object.keys(await got()),['boss','desk']);
  await clear();const due={channel:'whatsapp',type:'vaccination',patient_id:'p1',status:'scheduled'};
  await run.staffReminder(change(due,{...due,status:'processing'}));
  await run.staffReminder(change({...due,status:'retry'},{...due,status:'processing'}));
  await run.staffReminder(change(due,{...due,source:'rule',status:'processing'},'y'));
  assert.deepEqual(await got(),{pat:'A vaccination is due. Contact the clinic if you need help.'});assert.equal((await jobs()).length,1);
  await clear();await user('me','platform_owner');
  await run.clinicSignUp({after:{status:'pending',requested_clinic_name:'New'},eventId:'e'});
  assert.deepEqual(Object.keys(await got()),['me']);
});

test('joining a video visit tells the side that is not there yet',async()=>{
  await run.videoWaiting('c1','v',{patient_id:'p1',practitioner_id:'doc1'},'doctor');
  await run.videoWaiting('c1','v',{patient_id:'p1',practitioner_id:'doc1'},'patient');
  assert.deepEqual(await got(),{doc1:'Your patient is waiting in the video visit. Join now.',pat:'Your doctor is waiting in the video visit. Join now.'});
});
