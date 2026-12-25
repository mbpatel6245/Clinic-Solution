const {test,after,beforeEach}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore,Timestamp}=require('firebase-admin/firestore');
const {createOwnerHandler}=require('../lib/owner_dashboard.js');
const {logOwnerOpening,eraseDepartedClinics}=require('../lib/owner_admin.js');
const {clinicNameKey}=require('../lib/branches.js');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-owner-admin'},'owner-admin'),db=getFirestore(app);
after(()=>deleteApp(app));
let authLog=[];
const auth={revoke:async u=>{authLog.push(['revoke',u])},setDisabled:async(u,d)=>{authLog.push(['disabled',u,d])},
  lookup:async uids=>Object.fromEntries(uids.map(u=>[u,{lastSignIn:null,emailVerified:true}]))};
const handler=createOwnerHandler(()=>db,auth);
const call=(action,data={},uid='owner')=>handler({auth:{uid},data:{action,...data}});
const get=async p=>(await db.doc(p).get()).data();
const fails=(p,message)=>assert.rejects(p,e=>e.message===message);
const month=(d=>d.getUTCFullYear()*100+d.getUTCMonth()+1)(new Date());
const audits=async()=>(await db.collection('platform_audit').get()).docs.map(d=>d.data().action);

beforeEach(async()=>{
  await Promise.all((await db.listCollections()).map(c=>db.recursiveDelete(c)));
  authLog=[];
  const w=(p,d)=>db.doc(p).set(d);
  await Promise.all([
    w('users/owner',{name:'Zara Owner',role:'platform_owner',status:'approved'}),
    w('users/admin',{name:'Asha Admin',email:'asha@example.com',role:'clinic_admin',status:'approved',clinic_ids:['c1'],clinic_roles:{c1:'clinic_admin'}}),
    w('users/new',{name:'New Doctor',email:'new@example.com',role:'doctor',status:'pending',clinic_ids:[]}),
    w('users/pat',{name:'Pat Patient',email:'pat@example.com',role:'patient',status:'approved',clinic_ids:['c1']}),
    w('platform_settings/billing',{enforce_plans:true,plans:{
      free:{name:'Free',amount_paise:0,limits:{doctors:1,clinical_records_per_month:10},features:{ai_drafts:true}},
      solo_monthly:{name:'Solo',amount_paise:149900,interval:'monthly',razorpay_plan_id:'plan_A',limits:{doctors:1},features:{ai_drafts:true}},
      clinic_yearly:{name:'Clinic',amount_paise:3499000,interval:'yearly',razorpay_plan_id:'plan_B',limits:{doctors:5},features:{ai_drafts:true}}}}),
    w('clinics/c1',{name:'Maruti Clinic',active:true}),
    w('clinics/b1',{name:'Maruti East',active:true,parent_clinic_id:'c1'}),
    w('clinics/b2',{name:'Maruti Old',active:false,parent_clinic_id:'c1'}),
    w(`clinic_name_keys/${clinicNameKey('Maruti Clinic')}`,{clinic_id:'c1'}),
    w('public_clinics/c1',{published:true}),
  ]);
});

test('only the owner can use the controls',async()=>{
  for(const action of ['trashClinic','purgeClinic','accounts','setPlanOverride','activity']){
    await assert.rejects(call(action,{clinicId:'c1'},'admin'),e=>e.code==='permission-denied');
  }
  await assert.rejects(call('constructor'),e=>e.code==='invalid-argument');
});

test('a deleted clinic is hidden with its branches, and comes back as it was',async()=>{
  await call('trashClinic',{clinicId:'c1'});
  for(const c of ['c1','b1','b2']){const d=await get(`clinics/${c}`);assert.equal(d.active,false);assert.ok(d.deleted_at)}
  assert.equal(await get('public_clinics/c1'),undefined);
  const stats=await call('stats');
  assert.equal(stats.totals.clinics,0);assert.equal(stats.trash.length,3);
  await fails(call('restoreClinic',{clinicId:'b1'}),'main-clinic-deleted');
  await fails(call('setClinicActive',{clinicId:'c1',active:true}),'clinic-deleted');
  await call('restoreClinic',{clinicId:'c1'});
  assert.deepEqual(await Promise.all(['c1','b1','b2'].map(async c=>(await get(`clinics/${c}`)).active)),[true,true,false]);
  assert.equal((await get('clinics/c1')).deleted_at,undefined);
});

test('a clinic that Razorpay still charges cannot be deleted until its plan is cancelled',async()=>{
  const sub=db.doc('clinics/c1/billing/subscription');
  await sub.set({subscription_id:'sub_1',status:'active',plan_code:'solo_monthly'});
  await fails(call('trashClinic',{clinicId:'c1'}),'subscription-active');
  await sub.update({cancel_at_cycle_end:true});
  assert.deepEqual(await call('trashClinic',{clinicId:'c1'}),{status:'deleted'});
});

test('removing a clinic for good needs the trash first and its exact name',async()=>{
  await fails(call('purgeClinic',{clinicId:'c1',confirmName:'Maruti Clinic'}),'not-in-trash');
  await call('trashClinic',{clinicId:'c1'});
  await fails(call('purgeClinic',{clinicId:'c1',confirmName:'Maruti'}),'name-mismatch');
  await call('purgeClinic',{clinicId:'c1',confirmName:' maruti clinic '});
  for(const p of ['clinics/c1','clinics/b1','clinics/b2',`clinic_name_keys/${clinicNameKey('Maruti Clinic')}`])assert.equal(await get(p),undefined,p);
  assert.ok((await audits()).includes('clinic_purged'));
});

test('suspending a main clinic suspends its branches, and only those come back',async()=>{
  await call('setClinicActive',{clinicId:'c1',active:false,reason:'Unpaid'});
  assert.equal((await get('clinics/b1')).active,false);
  await fails(call('setClinicActive',{clinicId:'b1',active:true}),'main-clinic-suspended');
  await call('setClinicActive',{clinicId:'c1',active:true});
  assert.equal((await get('clinics/b1')).active,true);assert.equal((await get('clinics/b2')).active,false);
  assert.equal((await get('clinics/c1')).suspend_reason,undefined);
});

test('a granted plan applies at once, lifts the record block and ends on its date',async()=>{
  await db.doc('clinics/c1').update({record_quota_blocked_month:month});
  await db.doc(`clinics/c1/usage/${month}`).set({clinical_records:10});
  const until=Math.floor(Date.now()/1000)+86400;
  await fails(call('setPlanOverride',{clinicId:'c1',planCode:'solo_monthly',until:5}),'invalid-until');
  await fails(call('setPlanOverride',{clinicId:'b1',planCode:'solo_monthly'}),'branch-uses-main-plan');
  await call('setPlanOverride',{clinicId:'c1',planCode:'solo_monthly',until,limits:{doctors:3,staff:null}});
  assert.equal((await get('clinics/c1')).record_quota_blocked_month,undefined);
  const d=await call('clinicDetail',{clinicId:'c1'});
  assert.equal(d.plan.name,'Solo');assert.deepEqual(d.plan.limits,{doctors:3,staff:null});assert.equal(d.subscription,null);
  const c1=(await call('stats')).clinics.find(c=>c.id==='c1');
  assert.equal(c1.plan,'Solo');assert.equal(c1.grant_until,until);assert.equal(c1.mrr_paise,0);
  await call('setPlanOverride',{clinicId:'c1',planCode:'solo_monthly',limits:{staff:9}});
  assert.deepEqual((await get('clinics/c1/billing/subscription')).override.limits,{staff:9});
  await call('setPlanOverride',{clinicId:'c1'});
  assert.equal((await call('clinicDetail',{clinicId:'c1'})).plan.name,'Free');
});

test('clinic details list staff, never patients',async()=>{
  const d=await call('clinicDetail',{clinicId:'c1'});
  assert.deepEqual(d.team.map(m=>m.uid),['admin']);assert.equal(d.branches.length,2);
  assert.ok(!JSON.stringify(d).includes('pat@example.com'));
});

test('stats report plan income by month',async()=>{
  await db.doc('clinics/c1/billing/subscription').set({subscription_id:'s',status:'active',plan_code:'clinic_yearly',amount_paise:3499000,interval:'yearly'});
  await db.doc('clinics/c1/billing_payments/p').set({amount_paise:3499000,received_at:Timestamp.now()});
  const t=(await call('stats')).totals;
  assert.equal(t.mrr_paise,291583);assert.equal(t.plan_paid_30d_paise,3499000);assert.equal(t.paying_clinics,1);
});

test('plan edits keep the shown price and the Razorpay price together',async()=>{
  const plan={code:'solo_monthly',name:'Solo Plus',amountPaise:199900,active:true,limits:{doctors:2,staff:null},features:{automation:true}};
  await fails(call('savePlan',{...plan,razorpayPlanId:'plan_A'}),'price-needs-new-razorpay-plan');
  await call('savePlan',{...plan,razorpayPlanId:'plan_C'});
  const p=(await get('platform_settings/billing')).plans;
  assert.deepEqual(p.solo_monthly,{name:'Solo Plus',amount_paise:199900,interval:'monthly',razorpay_plan_id:'plan_C',active:true,limits:{doctors:2},features:{ai_drafts:true,automation:true}});
  assert.equal(p.free.name,'Free');
  await fails(call('savePlan',{code:'free',name:'Free',amountPaise:100,razorpayPlanId:'plan_X'}),'invalid-amount');
  await fails(call('savePlan',{...plan,amountPaise:149900,razorpayPlanId:'plan_D',limits:{doctors:-1}}),'invalid-limits');
});

test('switching plan limits off lifts every record block',async()=>{
  await db.doc('clinics/c1').update({record_quota_blocked_month:month});
  await db.doc(`clinics/c1/usage/${month}`).set({clinical_records:50});
  await call('setEnforcePlans',{on:true});
  assert.equal((await get('clinics/c1')).record_quota_blocked_month,month);
  await call('setEnforcePlans',{on:false});
  assert.equal((await get('clinics/c1')).record_quota_blocked_month,undefined);
});

test('given AI credits are logged with the clinic name',async()=>{
  await call('grantAiCredits',{clinicId:'c1',credits:5});
  const entry=(await call('activity')).items.find(i=>i.action==='ai_credits_granted');
  assert.equal(entry.target_name,'Maruti Clinic');
});

test('accounts can be found, suspended and restored to what they were',async()=>{
  const all=await call('accounts');
  assert.deepEqual(all.accounts.map(a=>a.uid),['new','admin','owner']);
  assert.deepEqual((await call('accounts',{query:'ASHA'})).accounts.map(a=>a.uid),['admin']);
  assert.deepEqual((await call('accounts',{role:'patient'})).accounts.map(a=>a.uid),['pat']);
  // Someone who registered a clinic and now works in it as its doctor.
  await db.doc('users/admin').update({clinic_role_lists:{c1:['doctor']}});
  const roles=Object.fromEntries((await call('accounts')).accounts.map(a=>[a.uid,a.roles]));
  assert.deepEqual(roles,{new:['doctor'],admin:['doctor'],owner:['platform_owner']});
  await call('setAccountSuspended',{uid:'new',suspended:true,reason:'Spam'});
  assert.equal((await get('users/new')).status,'suspended');
  assert.deepEqual(authLog,[['disabled','new',true],['revoke','new']]);
  await call('setAccountSuspended',{uid:'new',suspended:false});
  assert.equal((await get('users/new')).status,'pending');
  await fails(call('setAccountSuspended',{uid:'owner',suspended:true}),'owner-account');
  await fails(call('deleteAccount',{uid:'owner'}),'owner-account');
});

test('deleting an account removes the profile and closes its request',async()=>{
  await db.doc('account_deletion_requests/admin').set({status:'pending'});
  await db.doc('users/admin/push_tokens/t').set({token:'x'});
  await call('deleteAccount',{uid:'admin'});
  assert.equal(await get('users/admin'),undefined);assert.equal(await get('users/admin/push_tokens/t'),undefined);
  assert.equal((await get('account_deletion_requests/admin')).status,'done');
});

test('announcements and notes are saved and everything is in the activity log',async()=>{
  await call('setAnnouncement',{message:'Maintenance tonight',important:true});
  assert.equal((await get('platform_settings/announcement')).active,true);
  await call('setAnnouncement',{message:''});
  assert.equal((await get('platform_settings/announcement')).active,false);
  await call('saveClinicNote',{clinicId:'c1',note:'Call on Monday'});
  assert.equal((await call('clinicDetail',{clinicId:'c1'})).note,'Call on Monday');
  await call('openAllData');
  const log=await call('activity');
  assert.deepEqual(log.items.map(i=>i.action),['all_data_opened','clinic_note_saved','announcement_removed','announcement_published']);
  assert.equal(log.items[1].target_name,'Maruti Clinic');assert.equal(log.more,false);
});

test('every opening of a clinic by an owner is logged, and nobody else\'s',async()=>{
  const open=(role,from,to)=>logOwnerOpening(db,'owner',{role,active_clinic_id:from},{role,active_clinic_id:to});
  assert.equal(await open('platform_owner','__all__','c1'),true);
  assert.equal(await open('platform_owner','c1','c1'),false);
  assert.equal(await open('platform_owner','c1','__all__'),false);
  assert.equal(await open('clinic_admin','','c1'),false);
  const items=(await call('activity')).items;
  assert.deepEqual(items.map(i=>[i.action,i.target_name]),[['clinic_opened','Maruti Clinic']]);
});

test('records left by a removed clinic are listed and can be erased',async()=>{
  // As the Firebase console leaves it: the clinic is gone, its records are not.
  await db.doc('clinics/ghost/patients/p1').set({name:'Left Over'});
  await db.doc('clinics/ghost/prescriptions/r1/history/h1').set({v:1});
  await db.doc('users/admin').update({clinic_ids:['c1','ghost'],'clinic_roles.ghost':'clinic_admin'});
  assert.deepEqual((await call('stats')).leftovers,[{id:'ghost',name:'ghost'}]);
  await fails(call('eraseLeftovers',{clinicId:'c1',confirmName:'Maruti Clinic'}),'clinic-exists');
  await fails(call('eraseLeftovers',{clinicId:'ghost',confirmName:'x'}),'name-mismatch');
  await call('eraseLeftovers',{clinicId:'ghost',confirmName:'ghost'});
  assert.deepEqual((await call('stats')).leftovers,[]);
  assert.equal((await db.collectionGroup('history').get()).size,0);
  assert.deepEqual((await get('users/admin')).clinic_ids,['c1']);
  assert.ok(await get('clinics/c1'));
  assert.ok((await audits()).includes('clinic_leftovers_erased'));
});

const DAY=86400000,NOW=new Date('2027-06-01T00:00:00Z');
const deletedDaysAgo=(d,p='clinics/c1')=>db.doc(p).update({deleted_at:Timestamp.fromMillis(NOW.getTime()-d*DAY),active:false});
const trashGroup=async days=>{
  await call('trashClinic',{clinicId:'c1'});
  for(const id of ['c1','b1','b2']) await deletedDaysAgo(days,`clinics/${id}`);
};

test('a clinic that left is erased within 90 days with its branches, and nothing else is touched',async()=>{
  const w=(p,d)=>db.doc(p).set(d);
  await Promise.all([
    w('clinics/c1/patients/p1',{name:'Old'}),w('clinics/b1/prescriptions/r1/history/h1',{v:1}),
    w('clinics/open',{name:'Open Clinic',active:true}),w('clinics/open/patients/p1',{name:'Stays'}),
    w('clinics/paused',{name:'Paused',active:false,suspended_at:Timestamp.fromMillis(0)}),w('clinics/paused/patients/p1',{name:'Stays'}),
    w('clinics/recent',{name:'Recent',deleted_at:Timestamp.fromMillis(NOW.getTime()-84*DAY)}),w('clinics/recent/patients/p1',{name:'Stays'}),
    w('notification_outbox/mine',{job:{clinicId:'c1',recipient:'a@example.com'}}),w('notification_outbox/other',{job:{clinicId:'open'}}),
    w('ai_output_reports/mine',{clinic_id:'b1'}),w('ai_output_reports/other',{clinic_id:'open'}),
    w('platform_clinic_notes/c1',{note:'x'}),
  ]);
  await trashGroup(85);
  assert.deepEqual(await eraseDepartedClinics(db,NOW),{erased:1,failed:0});
  for(const id of ['c1','b1','b2']){
    assert.equal(await get(`clinics/${id}`),undefined);
    assert.equal((await db.doc(`clinics/${id}`).listCollections()).length,0);
  }
  for(const p of ['clinics/open','clinics/open/patients/p1','clinics/paused','clinics/paused/patients/p1','clinics/recent',
    'clinics/recent/patients/p1','notification_outbox/other','ai_output_reports/other','users/pat']) assert.ok(await get(p),p);
  for(const p of ['notification_outbox/mine','ai_output_reports/mine','platform_clinic_notes/c1','public_clinics/c1',
    `clinic_name_keys/${clinicNameKey('Maruti Clinic')}`]) assert.equal(await get(p),undefined,p);
  assert.deepEqual((await get('users/admin')).clinic_ids,[]);
  assert.equal((await db.collection('clinic_erasures').get()).size,0);
  assert.ok((await audits()).includes('clinic_auto_purged'));
  assert.deepEqual(await eraseDepartedClinics(db,NOW),{erased:0,failed:0});
});

test('a restored clinic, or one whose branch is open, is not erased',async()=>{
  await trashGroup(300);
  await call('restoreClinic',{clinicId:'c1'});
  await eraseDepartedClinics(db,NOW);
  assert.ok(await get('clinics/c1'));
  await deletedDaysAgo(300);
  await eraseDepartedClinics(db,NOW);
  assert.ok(await get('clinics/c1'));assert.ok(await get('clinics/b1'));
});

test('kept records stay until released, and then wait at least 7 days',async()=>{
  await fails(call('keepDeletedClinic',{clinicId:'c1',keep:true}),'not-in-trash');
  await trashGroup(400);
  await fails(call('keepDeletedClinic',{clinicId:'b1',keep:true}),'main-clinic-deleted');
  await call('keepDeletedClinic',{clinicId:'c1',keep:true});
  const listed=(await call('stats')).trash.find(t=>t.id==='c1');
  assert.equal(listed.kept,true);assert.equal(listed.erase_at,null);
  await eraseDepartedClinics(db,NOW);
  assert.ok(await get('clinics/c1'));
  await call('keepDeletedClinic',{clinicId:'c1',keep:false});
  const at=Date.parse((await call('stats')).trash.find(t=>t.id==='c1').erase_at);
  assert.ok(at>Date.now()+6*DAY);
  // The old deletion date is long past the limit; the release date is what counts.
  assert.equal((await eraseDepartedClinics(db,new Date(at-DAY))).erased,0);
  assert.equal((await eraseDepartedClinics(db,new Date(at+1000))).erased,1);
  assert.equal(await get('clinics/c1'),undefined);
});

test('a clinic Razorpay still charges is not erased, and a cut-short erase is finished later',async()=>{
  await trashGroup(100);
  await db.doc('clinics/c1/billing/subscription').set({status:'active'});
  assert.deepEqual(await eraseDepartedClinics(db,NOW),{erased:0,failed:1});
  assert.ok(await get('clinics/c1'));
  await db.doc('clinics/half/patients/p1').set({name:'Left Over'});
  await db.doc('clinic_erasures/half').set({});
  await eraseDepartedClinics(db,NOW);
  assert.equal(await get('clinics/half/patients/p1'),undefined);
  assert.equal(await get('clinic_erasures/half'),undefined);
});
