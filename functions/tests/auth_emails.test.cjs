const {test,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
const {createAuthEmailHandlers}=require('../lib/auth_emails.js');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-auth-emails'}),db=getFirestore(app);
after(()=>deleteApp(app));
const sent=[];let t=1_800_000_000_000;let enabled=true,account={displayName:'Asha'};
const h=createAuthEmailHandlers({db,enabled:()=>enabled,appUrl:()=>'https://uvilo.in',
  resetLink:async e=>`https://p.firebaseapp.com/__/auth/action?mode=resetPassword&oobCode=R-${e}&apiKey=K`,
  verifyLink:async e=>`https://p.firebaseapp.com/__/auth/action?mode=verifyEmail&oobCode=V-${e}&apiKey=K`,
  userByEmail:async e=>{if(e==='ghost@x.in'){const err=new Error('no');err.code='auth/user-not-found';throw err;}return account;},
  enqueue:async(id,event,data)=>{sent.push({id,event,data});},now:()=>t});

test('password reset sends a Uvilo link and never reveals unknown addresses',async()=>{
  const r=await h.passwordReset({data:{email:'Asha@X.in',locale:'gu'},ip:'1.1.1.1'});
  assert.deepEqual(r,{ok:true,delivery:'uvilo'});
  assert.equal(sent.length,1);
  assert.equal(sent[0].event,'password_reset');
  assert.equal(sent[0].data.variables.action_url,'https://uvilo.in/auth-action?mode=resetPassword&oobCode=R-asha%40x.in');
  assert.equal(sent[0].data.locale,'gu');assert.equal(sent[0].data.phone,undefined);
  assert.deepEqual(await h.passwordReset({data:{email:'ghost@x.in'},ip:'1.1.1.1'}),{ok:true,delivery:'uvilo'});
  assert.equal(sent.length,1);
  // A second request within a minute is silently dropped.
  assert.deepEqual(await h.passwordReset({data:{email:'asha@x.in'},ip:'1.1.1.1'}),{ok:true,delivery:'uvilo'});
  assert.equal(sent.length,1);
  t+=61_000;
  await h.passwordReset({data:{email:'asha@x.in'},ip:'1.1.1.1'});
  assert.equal(sent.length,2);
  await assert.rejects(h.passwordReset({data:{email:'nope'}}),e=>e.code==='invalid-argument');
  enabled=false;
  assert.deepEqual(await h.passwordReset({data:{email:'asha@x.in'}}),{ok:true,delivery:'firebase'});
  enabled=true;
});

test('verification goes only to the signed-in account and is throttled',async()=>{
  sent.length=0;t+=3_700_000;
  await assert.rejects(h.emailVerification({auth:null,data:{}}),e=>e.code==='unauthenticated');
  assert.deepEqual(await h.emailVerification({auth:{uid:'u1',token:{email:'a@x.in',email_verified:true}},data:{}}),{ok:true,delivery:'none'});
  account={};await db.doc('users/u1').set({name:'Bharat'});
  const r=await h.emailVerification({auth:{uid:'u1',token:{email:'A@x.in'}},data:{email:'attacker@evil.in',locale:'hi'}});
  assert.deepEqual(r,{ok:true,delivery:'uvilo'});
  assert.equal(sent[0].data.email,'a@x.in');assert.equal(sent[0].data.name,'Bharat');
  assert.equal(sent[0].data.variables.action_url,'https://uvilo.in/auth-action?mode=verifyEmail&oobCode=V-a%40x.in');
  await assert.rejects(h.emailVerification({auth:{uid:'u1',token:{email:'a@x.in'}},data:{}}),e=>e.code==='resource-exhausted');
  enabled=false;
  assert.deepEqual(await h.emailVerification({auth:{uid:'u2',token:{email:'b@x.in'}},data:{}}),{ok:true,delivery:'firebase'});
});
