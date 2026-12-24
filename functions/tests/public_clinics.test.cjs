const {test,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
const {createPublicClinicHandler,publishProblems,randomPageCode}=require('../lib/public_clinics.js');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-clinic-public'}),db=getFirestore(app);
after(()=>deleteApp(app));
const run=createPublicClinicHandler(db);
let n=0;
async function setup(extra={}){
  const id=`clinic-${++n}-${Date.now()}`;
  await Promise.all([
    db.doc(`clinics/${id}`).set({active:true,name:'Maruti Clinic',address:'Ring Road, Surat',phone:'+919000000001',opening_time:'09:00',closing_time:'18:00',working_days:[1,2,3,4,5,6],...extra}),
    db.doc(`users/admin-${n}`).set({status:'approved',role:'clinic_admin',clinic_ids:[id]}),
    db.doc(`users/reception-${n}`).set({status:'approved',role:'receptionist',clinic_ids:[id]}),
    db.doc(`users/doctor-${n}`).set({status:'approved',role:'doctor',display_name:'Dr Synthetic',specialty:'Paediatrics',phone:'+919999999999',email:'private@example.com',clinic_ids:[id]}),
    db.doc(`clinics/${id}/patients/p1`).set({first_name:'Private',phone:'+918888888888'}),
  ]);
  return {id,admin:{uid:`admin-${n}`},reception:{uid:`reception-${n}`}};
}

test('publishing needs complete details and a free page address',async()=>{
  assert.deepEqual(publishProblems({name:'',address:'',phone:'x',opening_time:'18:00',closing_time:'09:00',working_days:[]},'A',0),
    ['name','address','phone','hours','days','code','doctors']);
  const f=await setup({address:''});
  const preview=await run({auth:f.admin,data:{clinicId:f.id,action:'preview',code:'maruti-surat'}});
  assert.deepEqual(preview.problems,['address']);
  await assert.rejects(run({auth:f.admin,data:{clinicId:f.id,action:'publish',code:'maruti-surat'}}),e=>e.code==='failed-precondition');
  await db.doc(`clinics/${f.id}`).update({address:'Ring Road, Surat'});
  await run({auth:f.admin,data:{clinicId:f.id,action:'publish',code:'maruti-surat',city:'Surat',specialties:['Paediatrics'],acceptingBookings:true}});
  const g=await setup();
  await assert.rejects(run({auth:g.admin,data:{clinicId:g.id,action:'publish',code:'maruti-surat'}}),e=>e.code==='already-exists');
});

test('the public page holds no patient or staff contact data',async()=>{
  const f=await setup();
  await run({auth:f.admin,data:{clinicId:f.id,action:'publish',code:`page-${n}`,city:'Surat',acceptingBookings:true}});
  const page=(await db.doc(`public_clinics/${f.id}`).get()).data();
  assert.equal(page.published,true);
  assert.deepEqual(page.doctors.map(d=>Object.keys(d).sort()),[['id','name','qualifications','specialty']]);
  const text=JSON.stringify(page);
  for(const secret of ['+919999999999','private@example.com','+918888888888','Private']) assert.ok(!text.includes(secret),secret);
});

test('only clinic administrators publish or unpublish',async()=>{
  const f=await setup();
  await assert.rejects(run({auth:f.reception,data:{clinicId:f.id,action:'publish',code:`page-${n}`}}),e=>e.code==='permission-denied');
  await assert.rejects(run({auth:null,data:{clinicId:f.id,action:'preview'}}),e=>e.code==='unauthenticated');
  await run({auth:f.admin,data:{clinicId:f.id,action:'publish',code:`page-${n}`}});
  await run({auth:f.admin,data:{clinicId:f.id,action:'unpublish'}});
  assert.equal((await db.doc(`public_clinics/${f.id}`).get()).data().published,false);
});

const call=(f,action,extra={})=>run({auth:f.admin,data:{clinicId:f.id,action,...extra}});
const pageOf=async(f)=>(await db.doc(`public_clinics/${f.id}`).get()).data();

test('a new clinic gets a random valid address, a known clinic keeps its own',async()=>{
  const codes=Array.from({length:500},randomPageCode);
  assert.ok(codes.every(c=>/^[a-z][a-z2-9]{7}$/.test(c)));
  assert.equal(new Set(codes).size,500);
  const f=await setup({code:'MARUTI'});
  const {code}=await call(f,'address');
  assert.match(code,/^[a-z][a-z2-9]{7}$/);
  assert.equal(await pageOf(f),undefined,'suggesting an address stores nothing');
  const published=await call(f,'publish',{code});
  assert.equal(published.code,code);
  await call(f,'unpublish');
  assert.equal((await call(f,'address')).code,code);
  const g=await setup();
  assert.match((await call(g,'publish')).code,/^[a-z][a-z2-9]{7}$/);
  await assert.rejects(run({auth:f.reception,data:{clinicId:f.id,action:'address'}}),e=>e.code==='permission-denied');
});

test('changing the address keeps the old one for this clinic only',async()=>{
  const f=await setup(),g=await setup(),a=`old-${f.id}`.toLowerCase().slice(0,40),b=`new-${f.id}`.toLowerCase().slice(0,40);
  await call(f,'publish',{code:a});
  await call(f,'publish',{code:b});
  assert.deepEqual([(await pageOf(f)).code,(await pageOf(f)).previous_codes],[b,[a]]);
  await call(f,'publish',{code:b,city:'Surat'});
  assert.deepEqual((await pageOf(f)).previous_codes,[a]);
  for(const code of [a,b]){
    assert.deepEqual((await call(g,'preview',{code})).problems,['codeTaken']);
    await assert.rejects(call(g,'publish',{code}),e=>e.code==='already-exists');
  }
  await call(f,'publish',{code:a});
  assert.deepEqual([(await pageOf(f)).code,(await pageOf(f)).previous_codes],[a,[b]]);
});
