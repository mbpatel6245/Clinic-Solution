const {test,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore,Timestamp}=require('firebase-admin/firestore');
const {createReminderRuleHandler,planClinicReminders,reminderMessage}=require('../lib/appointment_reminders.js');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-clinic-reminders'},'reminders'),db=getFirestore(app);
after(()=>deleteApp(app));
const runId=require('node:crypto').randomUUID();
let sequence=0;
const NOW=new Date('2026-11-01T04:00:00Z');
const at=(h)=>Timestamp.fromMillis(NOW.getTime()+h*3600000);
async function setup(){
  const n=++sequence,clinicId=`clinic-${runId}-${n}`;
  const c=(p)=>db.doc(`clinics/${clinicId}/${p}`);
  await Promise.all([
    db.doc(`clinics/${clinicId}`).set({active:true,name:'Aarogya Clinic',timezone:'Asia/Kolkata'}),
    db.doc(`users/admin-${n}`).set({status:'approved',role:'clinic_admin',clinic_ids:[clinicId]}),
    db.doc(`users/doc-${n}`).set({status:'approved',role:'doctor',clinic_ids:[clinicId]}),
    c('patients/p-portal').set({first_name:'Asha',user_id:`portal-${n}`}),
    c(`patient_consents/portal-${n}`).set({sms:true,email:false}),
    c('appointments/ok').set({patient_id:'p-portal',patient_name:'Asha',phone:'+91 90000 00001',status:'booked',scheduled_at:at(20)}),
    c('appointments/desk').set({patient_name:'Ravi',phone:'+919000000002',status:'confirmed',notification_consent:true,scheduled_at:at(10)}),
    c('appointments/noconsent').set({patient_name:'Meena',phone:'+919000000003',status:'booked',scheduled_at:at(12)}),
    c('appointments/nophone').set({patient_name:'Kiran',phone:'',notification_consent:true,status:'booked',scheduled_at:at(13)}),
    c('appointments/cancelled').set({patient_name:'Old',phone:'+919000000004',notification_consent:true,status:'cancelled',scheduled_at:at(14)}),
    c('appointments/later').set({patient_name:'Later',phone:'+919000000005',notification_consent:true,status:'booked',scheduled_at:at(40)}),
    c('appointments/soon').set({patient_name:'Soon',phone:'+919000000006',notification_consent:true,status:'booked',scheduled_at:at(0.2)}),
  ]);
  const run=createReminderRuleHandler(db,()=>NOW);
  const as=(uid)=>(data)=>run({auth:{uid},data:{clinicId,...data}});
  return {clinicId,c,admin:as(`admin-${n}`),doctor:as(`doc-${n}`)};
}
const config={hoursBefore:24,channel:'sms'};
const allChecks={channel:true,timing:true,cost:true,checks:true};

test('only administrators change the rule, and activation needs every check',async()=>{
  const f=await setup();
  await assert.rejects(f.doctor({action:'save',...config}),e=>e.code==='permission-denied');
  await assert.rejects(f.admin({action:'save',hoursBefore:5,channel:'sms'}),e=>e.code==='invalid-argument');
  assert.equal((await f.admin({action:'save',...config,checklist:{channel:true}})).status,'draft');
  await assert.rejects(f.admin({action:'activate',...config,checklist:{...allChecks,cost:false}}),e=>e.code==='failed-precondition');
  await assert.rejects(f.admin({action:'activate',...config,checklist:allChecks,version:0}),e=>e.code==='aborted');
  assert.equal((await f.admin({action:'activate',...config,checklist:allChecks,version:1})).status,'active');
  assert.equal((await f.admin({action:'pause'})).status,'paused');
});

test('a draft rule queues nothing',async()=>{
  const f=await setup();
  await f.admin({action:'save',...config});
  assert.deepEqual(await planClinicReminders(db,f.clinicId,NOW),{queued:0,skipped:0,cancelled:0});
});

test('active rule queues consenting visits, records exceptions and stays idempotent',async()=>{
  const f=await setup();
  await f.admin({action:'activate',...config,checklist:allChecks});
  assert.deepEqual(await planClinicReminders(db,f.clinicId,NOW),{queued:2,skipped:2,cancelled:0});
  assert.deepEqual(await planClinicReminders(db,f.clinicId,NOW),{queued:0,skipped:0,cancelled:0});
  const docs=(await db.collection(`clinics/${f.clinicId}/reminders`).get()).docs.map(d=>d.data());
  const by=Object.fromEntries(docs.map(d=>[d.appointment_id,d]));
  assert.equal(by.ok.status,'scheduled');assert.equal(by.ok.consent,true);
  assert.equal(by.ok.scheduled_at.toMillis(),NOW.getTime(),'already inside the window: send now');
  assert.equal(by.desk.status,'scheduled');
  assert.equal(by.noconsent.status,'skipped');assert.equal(by.noconsent.skip_reason,'consent_missing');assert.equal(by.noconsent.consent,false);
  assert.equal(by.nophone.skip_reason,'destination_missing');
  assert.equal(by.cancelled,undefined);assert.equal(by.later,undefined);assert.equal(by.soon,undefined);
  assert.match(by.ok.message,/^Reminder from Aarogya Clinic: you have an appointment on /);
});

test('a moved or cancelled visit cancels its queued reminder',async()=>{
  const f=await setup();
  await f.admin({action:'activate',...config,checklist:allChecks});
  await planClinicReminders(db,f.clinicId,NOW);
  await f.c('appointments/ok').update({scheduled_at:at(22)});
  await f.c('appointments/desk').update({status:'cancelled'});
  const counts=await planClinicReminders(db,f.clinicId,NOW);
  assert.equal(counts.cancelled,2);assert.equal(counts.queued,1,'the moved visit gets a fresh reminder');
});

test('reminder text carries no clinical details',()=>{
  const m=reminderMessage('Aarogya Clinic',new Date('2026-11-02T04:30:00Z'),'Asia/Kolkata');
  assert.match(m,/10:00/);assert.doesNotMatch(m,/diagnos|prescri|lab/i);
});

test('push rule reaches patients with the app; push_too adds an app notice to another channel',async()=>{
  const f=await setup();
  const n=f.clinicId.split('-').pop();
  const portal=`portal-${n}`;
  await db.doc(`users/${portal}/push_tokens/t`).set({token:'tok',platform:'android',updated_at:NOW});
  await f.admin({action:'activate',hoursBefore:24,channel:'push',checklist:allChecks});
  const counts=await planClinicReminders(db,f.clinicId,NOW);
  const docs=Object.fromEntries((await db.collection(`clinics/${f.clinicId}/reminders`).get()).docs.map(d=>[d.data().appointment_id,d.data()]));
  assert.equal(docs.ok.channel,'push');assert.equal(docs.ok.recipient,portal);assert.equal(docs.ok.status,'scheduled');
  assert.equal(docs.desk.skip_reason,'destination_missing','no app account: nothing to push to');
  assert.equal(counts.queued,1);

  const g=await setup();
  const m=g.clinicId.split('-').pop();
  await db.doc(`users/portal-${m}/push_tokens/t`).set({token:'tok2',platform:'ios',updated_at:NOW});
  await g.admin({action:'activate',hoursBefore:24,channel:'sms',pushToo:true,checklist:allChecks});
  assert.deepEqual(await planClinicReminders(db,g.clinicId,NOW),{queued:3,skipped:2,cancelled:0});
  const all=(await db.collection(`clinics/${g.clinicId}/reminders`).get()).docs.map(d=>d.data());
  const pushes=all.filter(d=>d.channel==='push');
  assert.equal(pushes.length,1);assert.equal(pushes[0].appointment_id,'ok');assert.equal(pushes[0].recipient,`portal-${m}`);
});

test('a WhatsApp number that replied STOP is skipped',async()=>{
  const f=await setup();
  await db.doc('whatsapp_opt_outs/919000000002').set({phone:'919000000002'});
  await f.admin({action:'activate',hoursBefore:24,channel:'whatsapp',checklist:allChecks});
  await planClinicReminders(db,f.clinicId,NOW);
  const desk=(await db.collection(`clinics/${f.clinicId}/reminders`).where('appointment_id','==','desk').get()).docs[0].data();
  assert.equal(desk.status,'skipped');assert.equal(desk.skip_reason,'opted_out');
});
