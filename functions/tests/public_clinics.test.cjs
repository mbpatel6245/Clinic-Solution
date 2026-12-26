const {test,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
const {createPublicClinicHandler,publishProblems,randomPageCode,refreshPublicPage,pagesToRefresh,clinicFactsChanged}=require('../lib/public_clinics.js');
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

test('a published page follows the doctor and the clinic, and keeps the admin\'s own text',async()=>{
  const f=await setup(),i=n;
  await run({auth:f.admin,data:{clinicId:f.id,action:'publish',code:`follow-${i}`,city:'Surat',about:'Our clinic',specialties:['Paediatrics'],acceptingBookings:true}});
  await db.doc(`users/doctor-${i}`).update({display_name:'Dr Renamed'});
  await db.doc(`clinics/${f.id}`).update({opening_time:'10:00'});
  assert.equal(await refreshPublicPage(db,f.id),true);
  const ref=db.doc(`public_clinics/${f.id}`),page=(await ref.get()).data();
  assert.equal(page.doctors[0].name,'Dr Renamed');
  assert.equal(page.opening_time,'10:00');
  assert.deepEqual([page.city,page.about,page.code,page.accepting_bookings],['Surat','Our clinic',`follow-${i}`,true]);
  assert.match(page.search,/dr renamed/);
  assert.equal(JSON.stringify(page).includes('private@example.com'),false);

  // A blank address would make the page incomplete, so it is left as it was.
  await db.doc(`clinics/${f.id}`).update({address:''});
  assert.equal(await refreshPublicPage(db,f.id),false);
  assert.equal((await ref.get()).data().address,'Ring Road, Surat');

  await run({auth:f.admin,data:{clinicId:f.id,action:'unpublish'}});
  await db.doc(`clinics/${f.id}`).update({address:'New Road, Surat'});
  assert.equal(await refreshPublicPage(db,f.id),false);
});

test('only changes that a page shows refresh it',()=>{
  const user={display_name:'A',clinic_ids:['one'],role:'doctor',last_seen:1};
  assert.deepEqual(pagesToRefresh(user,{...user,last_seen:2}),[]);
  assert.deepEqual(pagesToRefresh(user,{...user,display_name:'B',clinic_ids:['two']}),['one','two']);
  assert.equal(clinicFactsChanged({name:'A',theme:1},{name:'A',theme:2}),false);
  assert.equal(clinicFactsChanged({working_days:[1]},{working_days:[1,2]}),true);
});

const {storePublicBooking,validatePublicBooking}=require('../lib/public_booking.js');
const {createPatientPortalHandler}=require('../lib/patient_portal.js');
test('online booking refuses a time that is taken',async()=>{
  const f=await setup(),now=Date.now(),doctorId=`doctor-${n}`,run2=`${now}`.slice(-6);
  await run({auth:f.admin,data:{clinicId:f.id,action:'publish',code:`page-${n}`,acceptingBookings:true}});
  const at=(minutes)=>new Date(now+2*86400000+minutes*60000).toISOString();
  let p=0;
  const book=(minutes,extra={})=>storePublicBooking(db,validatePublicBooking({patientName:'Asha',phone:`+9190${run2}${String(++p).padStart(2,'0')}`,clinicId:f.id,scheduledAt:at(minutes),...extra},now),`ip-${f.id}-${p}`,now,false);
  const visits=()=>db.collection(`clinics/${f.id}/appointments`).get().then(s=>s.size);
  assert.equal((await book(0)).outcome,'booked');
  assert.equal((await book(0)).outcome,'taken');
  assert.equal((await book(10)).outcome,'taken','an overlapping time is taken too');
  assert.equal((await book(15)).outcome,'booked','the next time is free');
  assert.equal(await visits(),2,'a refused request stores nothing');
  // Two people sending the same time at once.
  const race=await Promise.all([book(60),book(60)]);
  assert.deepEqual(race.map(r=>r.outcome).sort(),['booked','taken']);

  // A second doctor makes room for one more, but not with a busy doctor.
  await db.doc(`users/second-${f.id}`).set({status:'approved',role:'doctor',display_name:'Dr Two',clinic_ids:[f.id]});
  assert.equal((await book(120,{doctorId})).outcome,'booked');
  assert.equal((await book(120,{doctorId})).outcome,'taken');
  assert.equal((await book(120)).outcome,'booked');
  assert.equal((await book(120)).outcome,'taken');

  // Cancelled visits free their time.
  const all=await db.collection(`clinics/${f.id}/appointments`).get();
  await Promise.all(all.docs.map(d=>d.ref.update({status:'cancelled'})));
  assert.equal((await book(0)).outcome,'booked');

  // A signed-in patient asks before sending. Nothing is written.
  const uid=`patient-${f.id}`,portal=createPatientPortalHandler(db);
  await db.doc(`users/${uid}`).set({status:'approved',role:'patient',clinic_ids:[f.id]});
  const ask=(minutes)=>portal({auth:{uid},data:{clinicId:f.id,operationId:'op',kind:'checkTime',start:at(minutes)}});
  assert.deepEqual(await ask(30),{status:'free'});
  assert.deepEqual(await ask(0),{status:'free'},'the second doctor is free');
  assert.equal((await book(0)).outcome,'booked');
  assert.deepEqual(await ask(0),{status:'taken'});
  assert.equal((await db.collection(`clinics/${f.id}/portal_receipts`).get()).size,0);
});
