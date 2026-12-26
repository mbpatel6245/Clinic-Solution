const {test,beforeEach,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore,Timestamp}=require('firebase-admin/firestore');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-clinic-staff-alerts'}),db=getFirestore();
const {createNotificationHandlers}=require('../lib/event_notifications.js');
after(()=>deleteApp(app));
const sent=[];
const handlers=createNotificationHandlers(async(job)=>{sent.push(job);return{provider:'fcm',messageId:'m',acceptedStatus:'accepted'};},[]);
const at=Timestamp.fromDate(new Date('2026-12-28T05:00:00Z'));
const outbox=()=>db.collection('notification_outbox').get().then(s=>s.docs.map(d=>d.data().job));
const who=async()=>(await outbox()).filter(j=>j.event.startsWith('staff_')).map(j=>j.recipient).sort();
const user=async(id,role,{device=true,status='approved',clinic='c1'}={})=>{
  await db.doc(`users/${id}`).set({status,role,clinic_ids:[clinic],clinic_roles:{[clinic]:role}});
  if(device)await db.doc(`users/${id}/push_tokens/t`).set({token:`t-${id}`,platform:'web',updated_at:Timestamp.now()});
};
let n=0;
const visit=(after,before,id=`e${++n}`)=>handlers.notifyAppointmentChanged.run({id,params:{clinicId:'c1',appointmentId:'a1'},
  data:{before:{data:()=>before},after:{data:()=>after}}});
beforeEach(async()=>{
  sent.length=0;
  for(const c of await db.listCollections())await db.recursiveDelete(c);
  await db.doc('clinics/c1').set({name:'Maruti Clinic',timezone:'Asia/Kolkata'});
  await user('doc1','doctor');await user('doc2','Doctor');await user('desk','receptionist');await user('boss','clinic_admin');
  await user('nurse','nurse');await user('quiet','receptionist',{device:false});await user('gone','receptionist',{status:'suspended'});
  await user('other','receptionist',{clinic:'c2'});await user('pat','patient');
});

test('an online booking reaches the visit\'s doctor, reception and admins, once each',async()=>{
  const booking={status:'booked',source:'public_web',created_by:'',practitioner_id:'doc1',patient_name:'Asha',scheduled_at:at};
  await visit(booking,undefined,'same');await visit(booking,undefined,'same');
  assert.deepEqual(await who(),['boss','desk','doc1']);
  const [job]=await outbox();
  assert.equal(job.message,'New online booking for 28 Dec 2026, 10:30 am. Open Uvilo to see it.');
  assert.equal(JSON.stringify(job).includes('Asha'),false,'no patient name on a lock screen');
  await handlers.dispatchEventNotifications.run({scheduleTime:new Date().toISOString()});
  assert.equal(sent.length,3);
});

test('a booking without a doctor reaches every doctor, and the patient hears without email consent',async()=>{
  await visit({status:'booked',created_by:'pat',email:'p@example.com',scheduled_at:at});
  assert.deepEqual(await who(),['boss','desk','doc1','doc2']);
  assert.deepEqual((await outbox()).filter(j=>j.event==='appointment_booked').map(j=>[j.channel,j.recipient]),[['push','pat']]);
});

test('a booking by staff, and later changes, send no staff alert',async()=>{
  const booking={status:'booked',created_by:'desk',patient_id:'p1',scheduled_at:at};
  await visit(booking);
  await visit({...booking,source:'public_web',status:'confirmed'},{...booking,source:'public_web'});
  assert.deepEqual(await outbox(),[]);
});

test('a patient who said no to app notifications gets none; email still follows consent',async()=>{
  await db.doc('clinics/c1/patient_consents/pat').set({push:false});
  await visit({status:'booked',created_by:'pat',email:'p@example.com',notification_consent:true,scheduled_at:at});
  assert.deepEqual((await outbox()).filter(j=>!j.event.startsWith('staff_')).map(j=>j.channel),['email']);
});

test('a request to cancel or move a visit reaches staff; other requests do not',async()=>{
  await db.doc('clinics/c1/appointments/a1').set({practitioner_id:'doc2',scheduled_at:at});
  const ask=(kind)=>handlers.notifyPatientRequest.run({id:`r${++n}`,params:{clinicId:'c1',requestId:'r'},
    data:{data:()=>({kind,appointment_id:'a1',original_start:at,patient_name:'Asha'})}});
  await ask('correction');
  assert.deepEqual(await outbox(),[]);
  await ask('reschedule');
  assert.deepEqual(await who(),['boss','desk','doc2']);
  assert.equal((await outbox())[0].message,'A patient asks to move the visit on 28 Dec 2026, 10:30 am. Open Uvilo to answer.');
});
