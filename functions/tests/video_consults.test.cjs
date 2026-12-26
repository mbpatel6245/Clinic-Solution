const {test,after}=require('node:test');
const assert=require('node:assert/strict');
const {createHmac}=require('node:crypto');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore,Timestamp}=require('firebase-admin/firestore');
const {createVideoHandler,createVideoRoomCloser,signJwt,hmsApi}=require('../lib/video_consults.js');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-clinic-video'},'video'),db=getFirestore(app);
after(()=>deleteApp(app));
const runId=require('node:crypto').randomUUID();
let sequence=0;
const NOW=new Date('2026-12-20T05:00:00Z');
function fakeApi(){
  const calls=[];
  return {calls,api:()=>({
    async createRoom(name){calls.push(['create',name]);return 'room-1';},
    async roomCodes(){calls.push(['codes']);return {host:'aaa-bbb-ccc',guest:'ddd-eee-fff'};},
    async disableRoom(id){calls.push(['disable',id]);},
    async endCall(id){calls.push(['end',id]);},
    authToken(room,user,role){return `token:${room}:${user}:${role}`;},
    meetingUrl(code){return `https://demo.app.100ms.live/meeting/${code}`;},
  })};
}
async function setup(minutesFromNow=5,extra={}){
  const n=++sequence,clinicId=`clinic-${runId}-${n}`;
  const ids={doctor:`doctor-${n}`,other:`otherdoc-${n}`,desk:`desk-${n}`,patient:`patient-${n}`,stranger:`stranger-${n}`};
  await Promise.all([
    db.doc(`clinics/${clinicId}`).set({active:true}),
    db.doc(`users/${ids.doctor}`).set({status:'approved',role:'doctor',display_name:'Dr Rao',clinic_ids:[clinicId]}),
    db.doc(`users/${ids.other}`).set({status:'approved',role:'doctor',clinic_ids:[clinicId]}),
    db.doc(`users/${ids.desk}`).set({status:'approved',role:'receptionist',clinic_ids:[clinicId]}),
    db.doc(`users/${ids.patient}`).set({status:'approved',role:'patient',clinic_ids:[clinicId]}),
    db.doc(`users/${ids.stranger}`).set({status:'approved',role:'patient',clinic_ids:[clinicId]}),
    db.doc(`clinics/${clinicId}/appointments/a1`).set({status:'booked',created_by:ids.patient,practitioner_id:ids.doctor,
      scheduled_at:Timestamp.fromDate(new Date(NOW.getTime()+minutesFromNow*60000)),duration_minutes:15,...extra}),
  ]);
  const fake=fakeApi();
  const run=createVideoHandler(db,fake.api,()=>NOW);
  const as=(uid)=>(data)=>run({auth:{uid},data:{clinicId,appointmentId:'a1',...data}});
  return {clinicId,ids,as,fake};
}

test('staff set up a video visit once; patients cannot',async()=>{
  const f=await setup();
  await assert.rejects(f.as(f.ids.patient)({action:'enable'}),e=>e.code==='permission-denied');
  assert.deepEqual(await f.as(f.ids.desk)({action:'enable'}),{status:'ready'});
  assert.deepEqual(await f.as(f.ids.desk)({action:'enable'}),{status:'ready'});
  assert.equal(f.fake.calls.filter(c=>c[0]==='create').length,1,'one room per visit');
  const a=(await db.doc(`clinics/${f.clinicId}/appointments/a1`).get()).data();
  assert.equal(a.visit_mode,'video');assert.equal(a.video_ready,true);
  assert.equal(a.room_id,undefined,'room details stay server-side');
  const room=(await db.doc(`clinics/${f.clinicId}/video_rooms/a1`).get()).data();
  assert.equal(room.room_id,'room-1');
});

test('only the visit doctor and its patient join, the patient after consent',async()=>{
  const f=await setup();
  await assert.rejects(f.as(f.ids.doctor)({action:'join'}),e=>e.code==='failed-precondition','not a video visit yet');
  await f.as(f.ids.desk)({action:'enable'});
  const host=await f.as(f.ids.doctor)({action:'join'});
  assert.equal(host.role,'host');
  assert.equal(host.authToken,`token:room-1:${f.ids.doctor}:host`);
  assert.equal(host.meetingUrl,'https://demo.app.100ms.live/meeting/aaa-bbb-ccc');
  await assert.rejects(f.as(f.ids.patient)({action:'join'}),e=>e.message==='consent-required');
  const guest=await f.as(f.ids.patient)({action:'join',consent:true});
  assert.equal(guest.role,'guest');
  assert.equal(guest.meetingUrl,'https://demo.app.100ms.live/meeting/ddd-eee-fff');
  const a=(await db.doc(`clinics/${f.clinicId}/appointments/a1`).get()).data();
  assert.equal(a.video_consent.given_by,f.ids.patient);
  for(const who of ['other','desk','stranger']){
    await assert.rejects(f.as(f.ids[who])({action:'join',consent:true}),e=>e.code==='permission-denied',who);
  }
  const audits=await db.collection(`clinics/${f.clinicId}/audit_logs`).where('action','==','video_visit_joined').get();
  assert.equal(audits.size,2);
});

test('joining opens 15 minutes before and closes an hour after the visit',async()=>{
  const early=await setup(20);
  await early.as(early.ids.desk)({action:'enable'});
  await assert.rejects(early.as(early.ids.doctor)({action:'join'}),e=>e.message==='outside-window');
  const late=await setup(-80,{visit_mode:'video'});
  await assert.rejects(late.as(late.ids.desk)({action:'enable'}),e=>e.code==='failed-precondition','too late to set up');
  await db.doc(`clinics/${late.clinicId}/video_rooms/a1`).set({room_id:'room-1',codes:{},enabled:true});
  await assert.rejects(late.as(late.ids.doctor)({action:'join'}),e=>e.message==='outside-window');
});

test('ending puts everyone out, disables the room and stops further joins',async()=>{
  const f=await setup();
  await f.as(f.ids.desk)({action:'enable'});
  await assert.rejects(f.as(f.ids.patient)({action:'end'}),e=>e.code==='permission-denied');
  await assert.rejects(f.as(f.ids.desk)({action:'end'}),e=>e.code==='permission-denied');
  assert.deepEqual(await f.as(f.ids.doctor)({action:'end'}),{status:'ended'});
  assert.deepEqual(f.fake.calls.slice(-2),[['disable','room-1'],['end','room-1']]);
  await assert.rejects(f.as(f.ids.doctor)({action:'join'}),e=>e.code==='failed-precondition');
});

test('a finished visit closes its room without cutting the call; a cancelled one ends it',async()=>{
  for(const [status,expected] of [['completed',[['disable','room-1']]],['cancelled',[['disable','room-1'],['end','room-1']]]]){
    const f=await setup(),ref=db.doc(`clinics/${f.clinicId}/appointments/a1`);
    const close=async()=>createVideoRoomCloser(db,f.fake.api)(f.clinicId,'a1',(await ref.get()).data());
    assert.equal(await close(),false,'not a video visit');
    await f.as(f.ids.desk)({action:'enable'});
    assert.equal(await close(),false,'the visit is still open');
    const before=f.fake.calls.length;
    await ref.update({status});
    assert.equal(await close(),true);
    assert.deepEqual(f.fake.calls.slice(before),expected,status);
    assert.equal((await db.doc(`clinics/${f.clinicId}/video_rooms/a1`).get()).data().enabled,false);
    assert.equal((await ref.get()).data().video_ready,false);
    assert.equal(await close(),false,'closed once');
  }
});

test('ending a call with nobody in it is not an error',async()=>{
  const sent=[];
  const answer=(status)=>hmsApi('key','secret','tmpl','demo',async(url,init)=>{sent.push([url,JSON.parse(init.body)]);return {ok:false,status};},()=>NOW);
  await answer(404).endCall('r9');
  assert.equal(sent[0][0],'https://api.100ms.live/v2/active-rooms/r9/end-room');
  assert.equal(sent[0][1].lock,true);
  await assert.rejects(answer(500).endCall('r9'),e=>e.message==='video-provider-500');
});

test('tokens are HS256 JWTs with the claims 100ms expects',async()=>{
  const sent=[];
  const fetcher=async(url,init)=>{sent.push([url,init]);return {ok:true,json:async()=>({id:'r9',data:[{role:'host',code:'h-c',enabled:true}]})};};
  const api=hmsApi('key','secret','tmpl','demo',fetcher,()=>NOW);
  const token=api.authToken('r9','u1','host');
  const [h,b,s]=token.split('.');
  assert.equal(s,createHmac('sha256','secret').update(`${h}.${b}`).digest('base64url'));
  const claims=JSON.parse(Buffer.from(b,'base64url').toString());
  assert.equal(claims.access_key,'key');assert.equal(claims.type,'app');assert.equal(claims.version,2);
  assert.equal(claims.room_id,'r9');assert.equal(claims.role,'host');assert.equal(claims.exp-claims.iat,3*3600);
  assert.equal(await api.createRoom('n','d'),'r9');
  assert.equal(sent[0][0],'https://api.100ms.live/v2/rooms');
  assert.equal(JSON.parse(sent[0][1].body).template_id,'tmpl');
  const mgmt=JSON.parse(Buffer.from(sent[0][1].headers.Authorization.split('.')[1],'base64url').toString());
  assert.equal(mgmt.type,'management');
  assert.deepEqual(await api.roomCodes('r9'),{host:'h-c'});
  assert.equal(api.meetingUrl('h-c'),'https://demo.app.100ms.live/meeting/h-c');
  assert.ok(signJwt({a:1},'x').split('.').length===3);
});
