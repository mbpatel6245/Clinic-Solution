const {test,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
const {createBranchHandler}=require('../lib/branches.js');
const {recordClinicalUsage,recordQuotaBlocked,seatLimitError}=require('../lib/plan_usage.js');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-clinic-branches'},'branches'),db=getFirestore(app);
after(()=>deleteApp(app));
const run=createBranchHandler(db);
const runId=require('node:crypto').randomUUID().slice(0,8);
let n=0;
const plans={
  free:{name:'Free',amount_paise:0,limits:{doctors:1,staff:2,locations:1,clinical_records_per_month:3}},
  clinic_monthly:{name:'Clinic',razorpay_plan_id:'plan_C',limits:{doctors:2,staff:10,locations:2,clinical_records_per_month:3}},
};
async function setup(plan='clinic_monthly'){
  const k=++n,main=`m${runId}${k}`,admin=`adm${runId}${k}`,doc=`doc${runId}${k}`;
  await db.doc('platform_settings/billing').set({enforce_plans:true,plans});
  await Promise.all([
    db.doc(`clinics/${main}`).set({name:`Maruti ${runId} ${k}`,name_normalized:`maruti ${runId} ${k}`,active:true,opening_time:'08:00',enabled_modules:['patients','clinical']}),
    db.doc(`users/${admin}`).set({status:'approved',role:'clinic_admin',clinic_ids:[main],clinic_role_lists:{[main]:['clinic_admin']}}),
    db.doc(`users/${doc}`).set({status:'approved',role:'doctor',clinic_ids:[main],clinic_role_lists:{[main]:['doctor']}}),
    plan?db.doc(`clinics/${main}/billing/subscription`).set({status:'active',plan_code:plan}):null,
  ]);
  const as=(uid,clinicId=main)=>(data)=>run({auth:{uid},data:{clinicId,...data}});
  return {main,admin,doc,asAdmin:as(admin),asDoctor:as(doc),as};
}

test('the Clinic plan allows one branch beside the main clinic',async()=>{
  const f=await setup();
  assert.deepEqual(await f.asAdmin({action:'status'}),{used:1,limit:2,canAdd:true,overLimit:false});
  await assert.rejects(f.asDoctor({action:'create',operationId:'o1',name:`Vesu ${runId}`}),e=>e.code==='permission-denied');
  await assert.rejects(f.asAdmin({action:'create',operationId:'o0',name:`Maruti ${runId} ${n}`}),e=>e.code==='already-exists','names stay unique');
  const made=await f.asAdmin({action:'create',operationId:'o1',name:`Vesu ${runId} ${n}`,address:'Vesu, Surat'});
  assert.equal(made.used,2);assert.equal(made.canAdd,false);
  assert.equal((await f.asAdmin({action:'create',operationId:'o1',name:'ignored'})).branchId,made.branchId,'replays return the same branch');
  const branch=(await db.doc(`clinics/${made.branchId}`).get()).data();
  assert.equal(branch.parent_clinic_id,f.main);assert.equal(branch.opening_time,'08:00');assert.equal(branch.active,true);
  const admin=(await db.doc(`users/${f.admin}`).get()).data();
  assert.ok(admin.clinic_ids.includes(made.branchId));
  assert.deepEqual(admin.clinic_role_lists[made.branchId],['clinic_admin']);
  await assert.rejects(f.asAdmin({action:'create',operationId:'o2',name:`Adajan ${runId} ${n}`}),e=>e.code==='failed-precondition'&&/plan-limit-locations/.test(e.message));
  await assert.rejects(f.as(f.admin,made.branchId)({action:'create',operationId:'o3',name:`Sub ${runId} ${n}`}),e=>/branch-of-branch/.test(e.message));
  // Archiving frees the location; restoring needs room again.
  assert.equal((await f.asAdmin({action:'archive',branchId:made.branchId})).used,1);
  const second=await f.asAdmin({action:'create',operationId:'o4',name:`Adajan ${runId} ${n}`});
  await assert.rejects(f.asAdmin({action:'restore',branchId:made.branchId}),e=>/plan-limit-locations/.test(e.message));
  await f.asAdmin({action:'archive',branchId:second.branchId});
  assert.equal((await f.asAdmin({action:'restore',branchId:made.branchId})).used,2);
});

test('Free and Solo clinics cannot open a branch',async()=>{
  const f=await setup(null);
  assert.deepEqual(await f.asAdmin({action:'status'}),{used:1,limit:1,canAdd:false,overLimit:false});
  await assert.rejects(f.asAdmin({action:'create',operationId:'o1',name:`Extra ${runId} ${n}`}),e=>/plan-limit-locations/.test(e.message));
});

test('branches share the main clinic\'s records and seats',async()=>{
  const f=await setup();
  const {branchId}=await f.asAdmin({action:'create',operationId:'b1',name:`Shared ${runId} ${n}`});
  const now=new Date(Date.UTC(2026,11,18));
  await recordClinicalUsage(db,f.main,now);
  await recordClinicalUsage(db,branchId,now);
  assert.equal(await recordClinicalUsage(db,branchId,now),3);
  assert.equal((await db.doc(`clinics/${f.main}/usage/202612`).get()).data().clinical_records,3);
  for(const id of [f.main,branchId])assert.equal(recordQuotaBlocked((await db.doc(`clinics/${id}`).get()).data(),now),true);
  // Two doctor seats across both locations: one at main, one more anywhere.
  assert.equal(await seatLimitError(db,branchId,['doctor']),null);
  await db.doc(`users/d2${runId}${n}`).set({status:'approved',clinic_ids:[branchId],clinic_role_lists:{[branchId]:['doctor']}});
  assert.match(await seatLimitError(db,f.main,['doctor']),/plan-limit-doctors/);
  assert.match(await seatLimitError(db,branchId,['doctor']),/plan-limit-doctors/);
});
