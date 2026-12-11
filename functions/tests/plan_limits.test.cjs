const {test,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
const {recordClinicalUsage,recordQuotaBlocked,seatLimitError}=require('../lib/plan_usage.js');
const {createRazorpayEventHandler}=require('../lib/payments.js');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-clinic-plans'}),db=getFirestore(app);
after(()=>deleteApp(app));
const free={name:'Free',amount_paise:0,limits:{doctors:1,staff:2,clinical_records_per_month:3}};
const solo={name:'Solo',razorpay_plan_id:'plan_S',limits:{doctors:1,staff:5}};

test('Free clinics are blocked after the monthly record limit until a paid plan starts',async()=>{
  await db.doc('platform_settings/billing').set({enforce_plans:true,plans:{free,solo_monthly:solo}});
  await db.doc('clinics/c1').set({name:'Maruti'});
  const now=new Date(Date.UTC(2026,11,11));
  for(let i=1;i<=2;i++)assert.equal(await recordClinicalUsage(db,'c1',now),i);
  assert.equal(recordQuotaBlocked((await db.doc('clinics/c1').get()).data(),now),false);
  assert.equal(await recordClinicalUsage(db,'c1',now),3);
  const clinic=(await db.doc('clinics/c1').get()).data();
  assert.equal(recordQuotaBlocked(clinic,now),true);
  assert.equal(recordQuotaBlocked(clinic,new Date(Date.UTC(2027,0,1))),false,'a new month starts fresh');
  assert.equal((await db.doc('clinics/c1/usage/202612').get()).data().clinical_records,3);
  // A paid plan lifts the block.
  await db.doc('clinics/c1/billing/subscription').set({subscription_id:'sub_1',plan_code:'solo_monthly',status:'created',last_event_at:0});
  await createRazorpayEventHandler(db)('evt_1',{event:'subscription.activated',created_at:10,payload:{subscription:{entity:{id:'sub_1',status:'active',notes:{clinic_id:'c1'}}}}});
  assert.equal((await db.doc('clinics/c1').get()).data().record_quota_blocked_month,undefined);
  assert.equal(await recordClinicalUsage(db,'c1',now),4);
  assert.equal((await db.doc('clinics/c1').get()).data().record_quota_blocked_month,undefined,'Solo has no record limit');
});

test('member seats follow the plan',async()=>{
  await db.doc('platform_settings/billing').set({enforce_plans:true,plans:{free,solo_monthly:solo}});
  await db.doc('clinics/c2').set({name:'Shiv'});
  await db.doc('users/o').set({clinic_ids:['c2'],clinic_role_lists:{c2:['clinic_admin']}});
  await db.doc('users/d1').set({clinic_ids:['c2'],clinic_role_lists:{c2:['doctor']}});
  await db.doc('users/s1').set({clinic_ids:['c2'],clinic_roles:{c2:'receptionist'}});
  assert.match(await seatLimitError(db,'c2',['doctor']),/plan-limit-doctors/);
  assert.equal(await seatLimitError(db,'c2',['pharmacist']),null);
  await db.doc('users/s2').set({clinic_ids:['c2'],clinic_role_lists:{c2:['pharmacist']}});
  assert.match(await seatLimitError(db,'c2',['receptionist']),/plan-limit-staff/);
  assert.equal(await seatLimitError(db,'c2',['clinic_admin']),null,'admins are not counted');
  await db.doc('clinics/c2/billing/subscription').set({plan_code:'solo_monthly',status:'active'});
  assert.equal(await seatLimitError(db,'c2',['receptionist']),null,'Solo allows 5 staff');
  await db.doc('platform_settings/billing').set({enforce_plans:false,plans:{free}});
  await db.doc('clinics/c2/billing/subscription').delete();
  assert.equal(await seatLimitError(db,'c2',['doctor']),null,'nothing is limited until plans are enforced');
});
