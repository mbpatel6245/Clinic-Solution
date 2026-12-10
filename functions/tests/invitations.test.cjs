const {test,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
const {createInvitationHandler}=require('../lib/invitations.js');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-clinic-invites'}),db=getFirestore(app);
after(()=>deleteApp(app));
const run=createInvitationHandler(db);
const as=(uid,email)=>data=>run({auth:{uid,token:{email}},data});

test('invitees see only their own invitations and can answer them',async()=>{
  await db.doc('clinics/c1').set({name:'Maruti Clinic'});
  await db.doc('clinics/c2').set({name:'Other Clinic'});
  await db.doc('clinics/c1/team_invites/i1').set({email:'dr@example.com',role:'doctor',roles:['doctor'],status:'pending'});
  await db.doc('clinics/c2/team_invites/i2').set({email:'someone@example.com',role:'receptionist',status:'pending'});
  const me=as('u1','Dr@Example.com');
  const list=await me({action:'list'});
  assert.deepEqual(list.invitations.map(i=>[i.clinicName,i.roles]),[['Maruti Clinic',['doctor']]]);
  await assert.rejects(me({action:'accept',clinicId:'c2',inviteId:'i2'}),e=>e.code==='not-found');
  assert.equal((await me({action:'accept',clinicId:'c1',inviteId:'i1'})).status,'accepted');
  const saved=(await db.doc('clinics/c1/team_invites/i1').get()).data();
  assert.equal(saved.invitee_response,'accepted');assert.equal(saved.invitee_uid,'u1');
});

test('granted access cannot be declined here and withdrawn invites cannot be answered',async()=>{
  await db.doc('clinics/c3').set({name:'Third'});
  await db.doc('clinics/c3/team_invites/a').set({email:'n@example.com',role:'nurse',status:'approved'});
  await db.doc('clinics/c3/team_invites/b').set({email:'n@example.com',role:'nurse',status:'revoked'});
  const me=as('u2','n@example.com');
  await assert.rejects(me({action:'decline',clinicId:'c3',inviteId:'a'}),e=>e.code==='failed-precondition');
  await assert.rejects(me({action:'accept',clinicId:'c3',inviteId:'b'}),e=>e.code==='failed-precondition');
  assert.deepEqual((await me({action:'list'})).invitations.map(i=>i.id),['a']);
  await assert.rejects(run({auth:{uid:'x',token:{}},data:{action:'list'}}),e=>e.code==='failed-precondition');
  await assert.rejects(run({auth:null,data:{}}),e=>e.code==='unauthenticated');
});
