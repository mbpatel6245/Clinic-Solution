const {test,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
const {createPushTokenHandler,sendPush,tokenId,hasPushDevice}=require('../lib/push.js');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-clinic-push'},'push'),db=getFirestore(app);
after(()=>deleteApp(app));
const run=createPushTokenHandler(db);
const uid=()=>`u-${require('node:crypto').randomUUID()}`;
const job=(recipient)=>({channel:'push',recipient,patientName:'Asha',clinicName:'Aarogya Clinic',message:'Reminder from Aarogya Clinic: you have an appointment.'});

test('a signed-in person registers and removes their own device token',async()=>{
  const u=uid();
  await assert.rejects(run({auth:null,data:{action:'register',token:'t1',platform:'android'}}),e=>e.code==='unauthenticated');
  await assert.rejects(run({auth:{uid:u},data:{action:'register',token:'t1',platform:'windows'}}),e=>e.code==='invalid-argument');
  await assert.rejects(run({auth:{uid:u},data:{action:'register',token:'',platform:'android'}}),e=>e.code==='invalid-argument');
  assert.equal((await run({auth:{uid:u},data:{action:'register',token:'t1',platform:'android',locale:'hi'}})).status,'registered');
  assert.equal((await run({auth:{uid:u},data:{action:'register',token:'t1',platform:'android'}})).status,'registered');
  const doc=(await db.doc(`users/${u}/push_tokens/${tokenId('t1')}`).get()).data();
  assert.equal(doc.token,'t1');assert.equal(doc.platform,'android');assert.ok(doc.created_at);
  assert.equal(await hasPushDevice(db,u),true);
  await run({auth:{uid:u},data:{action:'remove',token:'t1'}});
  assert.equal(await hasPushDevice(db,u),false);
});

test('push goes to every device, drops expired tokens and reports a receipt',async()=>{
  const u=uid();
  for(const t of ['good','gone'])await run({auth:{uid:u},data:{action:'register',token:t,platform:'ios'}});
  let sent;
  const messenger={sendEachForMulticast:async(m)=>{sent=m;return{successCount:1,failureCount:1,responses:m.tokens.map(t=>t==='good'?{success:true,messageId:'m-1'}:{success:false,error:{code:'messaging/registration-token-not-registered'}})};}};
  const result=await sendPush(db,messenger,job(u));
  assert.deepEqual(result,{provider:'fcm',messageId:'m-1',acceptedStatus:'accepted'});
  assert.deepEqual([...sent.tokens].sort(),['gone','good']);
  assert.equal(sent.notification.title,'Aarogya Clinic');
  assert.equal(sent.android.notification.channelId,'reminders');
  assert.equal(sent.data.link,'/home');
  await sendPush(db,messenger,{...job(u),open:'patientInbox'});
  assert.equal(sent.data.link,'/home?open=patientInbox');
  assert.equal(sent.webpush.fcmOptions.link,'https://uvilo.in/home?open=patientInbox');
  assert.equal((await db.doc(`users/${u}/push_tokens/${tokenId('gone')}`).get()).exists,false);
});

test('no device, or only expired devices, is a final failure; an outage retries',async()=>{
  const u=uid();
  await assert.rejects(sendPush(db,{sendEachForMulticast:async()=>assert.fail('not called')},job(u)),e=>e.retryable===false);
  await run({auth:{uid:u},data:{action:'register',token:'t',platform:'web'}});
  const fail=(code)=>({sendEachForMulticast:async(m)=>({successCount:0,failureCount:1,responses:m.tokens.map(()=>({success:false,error:{code}}))})});
  await assert.rejects(sendPush(db,fail('messaging/internal-error'),job(u)),e=>e.retryable===true);
  await assert.rejects(sendPush(db,fail('messaging/invalid-registration-token'),job(u)),e=>e.retryable===false);
  assert.equal(await hasPushDevice(db,u),false);
});

test('a test goes to this device only, after a pause, and not twice in a row',async()=>{
  const u=uid(),waits=[],sent=[];
  let at=new Date('2026-12-26T10:00:00Z'),code='';
  const messenger={sendEachForMulticast:async(m)=>{sent.push(m);return{responses:[code?{success:false,error:{code}}:{success:true,messageId:'m'}]};}};
  const go=createPushTokenHandler(db,()=>at,{messenger:()=>messenger,wait:async(ms)=>waits.push(ms),appUrl:()=>'https://uvilo.in'});
  const call=(action,token)=>go({auth:{uid:u},data:{action,token,platform:'web'}});
  await assert.rejects(call('test','a'),e=>e.code==='failed-precondition');
  await call('register','a');await call('register','b');
  assert.deepEqual(await call('test','a'),{status:'sent'});
  assert.deepEqual(sent[0].tokens,['a']);assert.equal(waits[0]>=5000,true);
  await assert.rejects(call('test','a'),e=>e.code==='resource-exhausted');
  at=new Date(at.getTime()+60000);code='messaging/registration-token-not-registered';
  await assert.rejects(call('test','a'),e=>e.code==='unavailable');
  assert.equal((await db.doc(`users/${u}/push_tokens/${tokenId('a')}`).get()).exists,false);
  await db.doc('platform_settings/notifications').set({channels:{push:false}});
  await assert.rejects(call('test','b'),e=>e.code==='failed-precondition');
  await db.doc('platform_settings/notifications').delete();
});
