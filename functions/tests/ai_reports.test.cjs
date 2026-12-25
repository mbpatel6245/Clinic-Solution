const {test,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
const {createAiReportHandler}=require('../lib/ai_reports.js');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-ai-reports'},'ai-reports'),db=getFirestore(app);
after(()=>deleteApp(app));
const run=createAiReportHandler(db);
const id=require('node:crypto').randomUUID().slice(0,8);

test('clinic members report AI output; outsiders and the unsigned cannot',async()=>{
  const clinic=`c${id}`;
  await db.doc(`users/doc${id}`).set({status:'approved',role:'doctor',clinic_ids:[clinic]});
  await db.doc(`users/out${id}`).set({status:'approved',role:'doctor',clinic_ids:['elsewhere']});
  await db.doc(`users/new${id}`).set({status:'pending',role:'doctor',clinic_ids:[clinic]});
  const data={clinicId:clinic,task:'decision_support',reason:'offensive',note:'Wording was rude'};
  assert.deepEqual(await run({auth:{uid:`doc${id}`},data}),{ok:true});
  const saved=(await db.collection('ai_output_reports').where('clinic_id','==',clinic).get()).docs.map(d=>d.data());
  assert.equal(saved.length,1);
  assert.equal(saved[0].reason,'offensive');assert.equal(saved[0].reported_by,`doc${id}`);assert.equal(saved[0].status,'open');
  await assert.rejects(run({auth:{uid:`out${id}`},data}),e=>e.code==='permission-denied');
  await assert.rejects(run({auth:{uid:`new${id}`},data}),e=>e.code==='permission-denied');
  await assert.rejects(run({auth:null,data}),e=>e.code==='unauthenticated');
  await assert.rejects(run({auth:{uid:`doc${id}`},data:{...data,task:'chat'}}),e=>e.code==='invalid-argument');
});

test('one person sends at most 20 reports a day',async()=>{
  const clinic=`d${id}`;
  await db.doc(`users/busy${id}`).set({status:'approved',role:'doctor',clinic_ids:[clinic]});
  const data={clinicId:clinic,task:'lab_text',reason:'incorrect',note:''};
  for(let i=0;i<20;i++)await run({auth:{uid:`busy${id}`},data});
  await assert.rejects(run({auth:{uid:`busy${id}`},data}),e=>e.code==='resource-exhausted');
});
