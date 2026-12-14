const {test,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
const {createAccessRequestHandler}=require('../lib/access_requests.js');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-clinic-access'},'access'),db=getFirestore(app);
after(()=>deleteApp(app));
const runId=require('node:crypto').randomUUID();
let sequence=0;
async function setup(){
  const n=++sequence,clinicId=`clinic-${runId}-${n}`;
  const ids={reception:`reception-${n}`,admin:`admin-${n}`,admin2:`admin2-${n}`,patient:`patient-${n}`};
  await Promise.all([
    db.doc(`clinics/${clinicId}`).set({active:true}),
    db.doc(`users/${ids.reception}`).set({status:'approved',role:'receptionist',display_name:'Priya Nair',clinic_ids:[clinicId]}),
    db.doc(`users/${ids.admin}`).set({status:'approved',role:'clinic_admin',clinic_ids:[clinicId]}),
    db.doc(`users/${ids.admin2}`).set({status:'approved',role:'clinic_admin',clinic_ids:[clinicId]}),
    db.doc(`users/${ids.patient}`).set({status:'approved',role:'patient',clinic_ids:[clinicId]}),
  ]);
  const run=createAccessRequestHandler(db,()=>new Date('2026-11-01T00:00:00Z'));
  const as=(uid)=>(data)=>run({auth:{uid},data:{clinicId,...data}});
  return {clinicId,ids,reception:as(ids.reception),admin:as(ids.admin),admin2:as(ids.admin2),patient:as(ids.patient)};
}
const request=(f,op='a1')=>f.reception({action:'request',operationId:op,task:'billing',detail:'I take payments at the front desk every evening'});

test('staff ask once; patients cannot ask',async()=>{
  const f=await setup();
  const first=await request(f);
  assert.deepEqual(await request(f),first,'replay returns the same request');
  await assert.rejects(request(f,'a2'),e=>e.code==='already-exists');
  await assert.rejects(f.patient({action:'request',operationId:'p1',task:'billing',detail:'Please give me billing access'}),e=>e.code==='permission-denied');
  const doc=(await db.doc(`clinics/${f.clinicId}/access_requests/${first.requestId}`).get()).data();
  assert.deepEqual(doc.requester_roles,['receptionist']);assert.equal(doc.status,'pending');
});

test('only another administrator decides, and roles never change',async()=>{
  const f=await setup();
  const {requestId}=await request(f);
  await assert.rejects(f.reception({action:'decide',operationId:'d0',requestId,decision:'approve',note:'ok'}),e=>e.code==='permission-denied');
  await assert.rejects(f.admin({action:'decide',operationId:'d1',requestId,decision:'approve',note:''}),e=>e.code==='invalid-argument');
  await f.admin({action:'decide',operationId:'d2',requestId,decision:'more_info',note:'Which payments, cash or online?',version:1});
  await f.reception({action:'reply',operationId:'r1',requestId,detail:'Cash and UPI at the desk'});
  await assert.rejects(f.admin2({action:'decide',operationId:'d3',requestId,decision:'decline',note:'Stale screen',version:2}),e=>e.code==='aborted');
  const out=await f.admin2({action:'decide',operationId:'d4',requestId,decision:'approve',note:'Approved for desk payments',version:3});
  assert.equal(out.status,'approved');
  assert.equal((await db.doc(`users/${f.ids.reception}`).get()).data().role,'receptionist','approval never grants roles');
  await assert.rejects(f.admin({action:'decide',operationId:'d5',requestId,decision:'decline',note:'late'}),e=>e.code==='failed-precondition');
  const audit=await db.collection(`clinics/${f.clinicId}/audit_logs`).where('action','==','access_reviewed').get();
  assert.equal(audit.size,2);
  assert.ok(audit.docs.every((d)=>d.data().roles_before.includes('receptionist')));
});

test('an administrator cannot approve their own request',async()=>{
  const f=await setup();
  const {requestId}=await f.admin({action:'request',operationId:'x1',task:'reports',detail:'Need reports for the monthly review'});
  await assert.rejects(f.admin({action:'decide',operationId:'x2',requestId,decision:'approve',note:'self'}),e=>e.code==='permission-denied');
  await f.admin({action:'withdraw',operationId:'x3',requestId});
  assert.equal((await db.doc(`clinics/${f.clinicId}/access_requests/${requestId}`).get()).data().status,'withdrawn');
});
