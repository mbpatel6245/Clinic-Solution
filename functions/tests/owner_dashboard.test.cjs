const {test,after,before}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore,Timestamp}=require('firebase-admin/firestore');
const {createOwnerHandler}=require('../lib/owner_dashboard.js');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-owner-dashboard'},'owner'),db=getFirestore(app);
after(()=>deleteApp(app));
const handler=createOwnerHandler(()=>db);
const now=Date.now(),day=86_400_000,ts=ms=>Timestamp.fromMillis(ms);
const month=(d=>d.getUTCFullYear()*100+d.getUTCMonth()+1)(new Date());

before(async()=>{
  await db.doc('users/owner').set({role:'platform_owner',status:'approved'});
  await db.doc('users/admin').set({role:'clinic_admin',status:'approved',clinic_ids:['c1']});
  await db.doc('users/doc').set({role:'doctor',status:'approved',clinic_ids:['c1']});
  await db.doc('users/new').set({role:'doctor',status:'pending',clinic_ids:[]});
  await db.doc('platform_settings/billing').set({enforce_plans:true,plans:{free:{code:'free',name:'Free',limits:{clinical_records_per_month:100}},solo_monthly:{code:'solo_monthly',name:'Solo',limits:{}}}});
  await db.doc('clinics/c1').set({name:'Maruti Clinic',code:'maruti',active:true});
  await db.doc('clinics/c2').set({name:'Shanti Clinic',code:'shanti',active:false});
  await db.doc('clinics/c1/patients/p1').set({first_name:'Asha'});
  await db.doc('clinics/c1/patients/p2').set({first_name:'Ravi'});
  await db.doc('clinics/c1/appointments/a1').set({scheduled_at:ts(now-2*day),status:'completed'});
  await db.doc('clinics/c1/appointments/a2').set({scheduled_at:ts(now+day),status:'booked',source:'public_web'});
  await db.doc('clinics/c1/appointments/a3').set({scheduled_at:ts(now-40*day),status:'completed'});
  await db.doc('clinics/c1/invoices/i1').set({issued_at:ts(now-day),total:500,amount_paid:300});
  await db.doc('clinics/c1/invoices/i2').set({issued_at:ts(now-60*day),total:900,amount_paid:900});
  await db.doc(`clinics/c1/usage/${month}`).set({clinical_records:7});
  await db.doc('clinics/c2/billing/subscription').set({status:'active',plan_code:'solo_monthly'});
  await db.doc('public_clinics/c1').set({published:true});
  await db.doc('account_deletion_requests/gone').set({uid:'gone',status:'pending'});
});

test('only the product owner can open the dashboard',async()=>{
  await assert.rejects(handler({auth:null,data:{}}),e=>e.code==='unauthenticated');
  await assert.rejects(handler({auth:{uid:'admin'},data:{}}),e=>e.code==='permission-denied');
});

test('stats count each clinic and the platform without personal data',async()=>{
  const r=await handler({auth:{uid:'owner'},data:{action:'stats'}});
  const c1=r.clinics.find(c=>c.id==='c1'),c2=r.clinics.find(c=>c.id==='c2');
  assert.deepEqual({p:c1.patients,s:c1.staff,a:c1.appointments_30d,u:c1.upcoming,w:c1.web_requests_open,i:c1.invoiced_30d,col:c1.collected_30d,rec:c1.records_this_month,lim:c1.record_limit,plan:c1.plan,pub:c1.published},
    {p:2,s:2,a:1,u:1,w:1,i:500,col:300,rec:7,lim:100,plan:'Free',pub:true});
  assert.equal(c2.plan,'Solo');assert.equal(c2.active,false);assert.equal(c2.record_limit,null);
  assert.equal(r.totals.clinics,2);assert.equal(r.totals.active_clinics,1);
  assert.equal(r.totals.pending_signups,1);assert.equal(r.totals.deletion_requests,1);
  assert.ok(!JSON.stringify(r).includes('Asha'));
});

test('the owner closes a deletion request',async()=>{
  assert.deepEqual(await handler({auth:{uid:'owner'},data:{action:'closeDeletion',uid:'gone'}}),{status:'done'});
  assert.equal((await db.doc('account_deletion_requests/gone').get()).data().status,'done');
  await assert.rejects(handler({auth:{uid:'owner'},data:{action:'closeDeletion',uid:'nobody'}}),e=>e.code==='not-found');
});
