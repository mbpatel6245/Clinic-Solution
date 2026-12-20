const {test,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore,Timestamp}=require('firebase-admin/firestore');
const {createClinicExportHandler,EXPORT_PAGE_SIZE}=require('../lib/clinic_export.js');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-clinic-export'},'export'),db=getFirestore(app);
after(()=>deleteApp(app));
const runId=require('node:crypto').randomUUID();
let sequence=0;
async function setup(){
  const n=++sequence,clinicId=`clinic-${runId}-${n}`;
  const ids={admin:`admin-${n}`,doctor:`doctor-${n}`,branch:`branch-${n}`,patient:`patient-${n}`,outsider:`outsider-${n}`};
  await Promise.all([
    db.doc(`clinics/${clinicId}`).set({active:true,name:'Maruti Clinic',webhook_secret:'hidden'}),
    db.doc(`users/${ids.admin}`).set({status:'approved',role:'clinic_admin',clinic_ids:[clinicId]}),
    db.doc(`users/${ids.doctor}`).set({status:'approved',role:'doctor',clinic_ids:[clinicId]}),
    db.doc(`users/${ids.branch}`).set({status:'approved',role:'branch_manager',clinic_ids:[clinicId]}),
    db.doc(`users/${ids.patient}`).set({status:'approved',role:'patient',clinic_ids:[clinicId]}),
    db.doc(`users/${ids.outsider}`).set({status:'approved',role:'clinic_admin',clinic_ids:['elsewhere']}),
    db.doc(`clinics/${clinicId}/patients/p1`).set({first_name:'Asha',created_at:Timestamp.fromDate(new Date('2026-12-01T10:00:00Z'))}),
    db.doc(`clinics/${clinicId}/clinical_artifacts/a1`).set({kind:'lab_order'}),
    db.doc(`clinics/${clinicId}/clinical_artifacts/a1/versions/1`).set({version:1}),
    db.doc(`clinics/${clinicId}/operational_receipts/r1`).set({actor_id:'x'}),
  ]);
  const run=createClinicExportHandler(db,()=>new Date('2026-12-18T00:00:00Z'));
  const as=(uid)=>(data)=>run({auth:{uid},data:{clinicId,...data}});
  return {clinicId,ids,as};
}

test('only clinic administrators export, and the export is audited',async()=>{
  const f=await setup();
  for(const who of ['doctor','branch','patient','outsider']){
    await assert.rejects(f.as(f.ids[who])({action:'start'}),e=>e.code==='permission-denied',who);
  }
  await assert.rejects(createClinicExportHandler(db)({auth:null,data:{clinicId:f.clinicId,action:'start'}}),e=>e.code==='unauthenticated');
  const start=await f.as(f.ids.admin)({action:'start'});
  assert.equal(start.clinic.name,'Maruti Clinic');
  assert.equal(start.clinic.webhook_secret,undefined,'secret-looking fields are left out');
  assert.ok(start.collections.includes('patients'));
  assert.ok(start.collections.includes('clinical_artifacts'));
  assert.ok(!start.collections.includes('operational_receipts'));
  const audit=await db.collection(`clinics/${f.clinicId}/audit_logs`).where('action','==','clinic_data_export').get();
  assert.equal(audit.size,1);
});

test('pages return JSON-safe records with nested collections',async()=>{
  const f=await setup();
  const admin=f.as(f.ids.admin);
  const page=await admin({action:'page',collection:'patients'});
  assert.equal(page.docs[0].id,'p1');
  assert.equal(page.docs[0].data.created_at,'2026-12-01T10:00:00.000Z');
  assert.equal(page.next,null);
  const artifacts=await admin({action:'page',collection:'clinical_artifacts'});
  assert.deepEqual(artifacts.docs[0].subcollections,['versions']);
  const versions=await admin({action:'page',collection:'clinical_artifacts/a1/versions'});
  assert.equal(versions.docs[0].data.version,1);
  await assert.rejects(admin({action:'page',collection:'operational_receipts'}),e=>e.code==='permission-denied');
  await assert.rejects(admin({action:'page',collection:'patients/p1'}),e=>e.code==='invalid-argument');
  await assert.rejects(admin({action:'page',collection:'../users'}),e=>e.code==='invalid-argument');
});

test('large collections page with a cursor',async()=>{
  const f=await setup();
  const batch=db.batch();
  for(let i=0;i<EXPORT_PAGE_SIZE+5;i++)batch.set(db.doc(`clinics/${f.clinicId}/appointments/a${String(i).padStart(4,'0')}`),{i});
  await batch.commit();
  const admin=f.as(f.ids.admin);
  const first=await admin({action:'page',collection:'appointments'});
  assert.equal(first.docs.length,EXPORT_PAGE_SIZE);
  assert.ok(first.next);
  const second=await admin({action:'page',collection:'appointments',after:first.next});
  assert.equal(second.docs.length,5);
  assert.equal(second.next,null);
});
