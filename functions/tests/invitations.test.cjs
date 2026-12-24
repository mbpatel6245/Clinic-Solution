const {test,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
const {createInvitationHandler}=require('../lib/invitations.js');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-clinic-invites'}),db=getFirestore(app);
after(()=>deleteApp(app));
const unverified=new Set();
const run=createInvitationHandler(db,async uid=>!unverified.has(uid));
const as=(uid,email)=>data=>run({auth:{uid,token:{email}},data});

test('invitees see only their own invitations and can answer them',async()=>{
  await db.doc('clinics/c1').set({name:'Maruti Clinic'});
  await db.doc('clinics/c2').set({name:'Other Clinic'});
  await db.doc('users/u1').set({role:'doctor',status:'pending',invited_account:true,clinic_ids:[],active_clinic_id:'c1'});
  await db.doc('clinics/c1/team_invites/i1').set({email:'dr@example.com',role:'doctor',roles:['doctor'],status:'pending'});
  await db.doc('clinics/c2/team_invites/i2').set({email:'someone@example.com',role:'receptionist',status:'pending'});
  const me=as('u1','Dr@Example.com');
  const list=await me({action:'list'});
  assert.deepEqual(list.invitations.map(i=>[i.clinicName,i.roles]),[['Maruti Clinic',['doctor']]]);
  await assert.rejects(me({action:'accept',clinicId:'c2',inviteId:'i2'}),e=>e.code==='not-found');
  assert.equal((await me({action:'accept',clinicId:'c1',inviteId:'i1'})).status,'approved');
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

const reason=r=>e=>e.code==='failed-precondition'&&e.details?.reason===r;
const setup=async(clinic,uid,{invite={},user={},clinicData={}}={})=>{
  const email=`${uid}@example.com`;
  await db.doc(`clinics/${clinic}`).set({name:clinic,...clinicData});
  await db.doc(`users/${uid}`).set({email_normalized:email,role:'doctor',status:'pending',invited_account:true,clinic_ids:[],clinic_roles:{},clinic_role_lists:{},active_clinic_id:clinic,...user});
  await db.doc(`clinics/${clinic}/team_invites/i`).set({email,role:'doctor',roles:['doctor'],status:'pending',invited_by:'boss',...invite});
  return {
    accept:()=>as(uid,email)({action:'accept',clinicId:clinic,inviteId:'i'}),
    user:async()=>(await db.doc(`users/${uid}`).get()).data(),
    invite:async()=>(await db.doc(`clinics/${clinic}/team_invites/i`).get()).data(),
  };
};

test('accepting opens only that clinic, in the invited roles, without an approval',async()=>{
  const t=await setup('g1','g',{invite:{role:'receptionist',roles:['receptionist','accountant']}});
  assert.deepEqual(await t.accept(),{status:'approved'});
  const user=await t.user(),invite=await t.invite();
  assert.equal(user.status,'approved');assert.deepEqual(user.clinic_ids,['g1']);
  assert.deepEqual(user.clinic_roles,{g1:'receptionist'});
  assert.deepEqual(user.clinic_role_lists,{g1:['receptionist','accountant']});
  assert.equal(invite.status,'approved');assert.equal(invite.approved_by,'boss');
  // A second tap changes nothing, and does not bring back removed access.
  await db.doc('users/g').update({clinic_ids:[]});
  assert.deepEqual(await t.accept(),{status:'approved'});
  assert.deepEqual((await t.user()).clinic_ids,[]);
});

test('someone who works elsewhere keeps that clinic and its role',async()=>{
  const t=await setup('h1','h',{user:{status:'approved',clinic_ids:['old'],clinic_roles:{old:'clinic_admin'},active_clinic_id:'old'}});
  await t.accept();
  const user=await t.user();
  assert.deepEqual(user.clinic_ids,['old','h1']);
  assert.deepEqual(user.clinic_roles,{old:'clinic_admin',h1:'doctor'});
  assert.equal(user.active_clinic_id,'old');
});

test('access stays closed when it should',async()=>{
  const closed=async(t,r)=>{
    await assert.rejects(t.accept(),reason(r));
    assert.deepEqual((await t.user()).clinic_ids,[]);assert.equal((await t.invite()).status,'pending');
  };
  unverified.add('v');
  await closed(await setup('k1','v'),'verify-email');
  await closed(await setup('k2','w',{invite:{roles:['platform_owner']}}),'role');
  await closed(await setup('k3','x',{invite:{roles:['doctor','patient']}}),'role');
  await closed(await setup('k4','y',{user:{status:'suspended'}}),'account');
  await closed(await setup('k5','z',{clinicData:{active:false}}),'clinic-closed');
});

test('a full plan keeps the answer and lets them try again',async()=>{
  const t=await setup('p1','p');
  await db.doc('platform_settings/billing').set({enforce_plans:true});
  assert.deepEqual(await t.accept(),{status:'waiting',reason:'plan-limit'});
  assert.deepEqual((await t.user()).clinic_ids,[]);
  const invite=await t.invite();
  assert.equal(invite.status,'pending');assert.equal(invite.invitee_response,'accepted');assert.match(invite.approval_error,/^plan-limit/);
  await db.doc('platform_settings/billing').set({enforce_plans:false});
  assert.deepEqual(await t.accept(),{status:'approved'});
  assert.equal((await t.invite()).approval_error,undefined);
});
