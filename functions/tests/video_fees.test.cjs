const {test,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore,Timestamp}=require('firebase-admin/firestore');
const {createPaymentHandler,createRazorpayEventHandler,sendVideoTransfer}=require('../lib/payments.js');
const {createVideoHandler}=require('../lib/video_consults.js');
const {createOwnerHandler}=require('../lib/owner_dashboard.js');
const {splitFee,commissionPercent}=require('../lib/video_fees.js');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-video-fees'},'fees'),db=getFirestore(app);
after(()=>deleteApp(app));
const NOW=new Date('2026-12-20T05:00:00Z');
const calls=[];let n=0;
const pay={
  createPaymentLink:async b=>{calls.push(['link',b]);n++;return{id:`plink_v${n}`,short_url:`https://rzp.io/l/v${n}`,status:'created'};},
  cancelPaymentLink:async id=>{calls.push(['cancelLink',id]);},
  transferPayment:async(id,b)=>{calls.push(['transfer',id,b]);return{items:[{id:'trf_1'}]};},
  refundPayment:async(id,b)=>{calls.push(['refund',id,b]);return{id:'rfnd_1',status:'processed'};},
};
const video={
  async createRoom(){return 'room-1';},async roomCodes(){return {host:'h',guest:'g'};},async disableRoom(){},async endCall(){},
  authToken(r,u,role){return `t:${role}`;},meetingUrl(c){return `https://x.app.100ms.live/meeting/${c}`;},
};
const payments=createPaymentHandler(db,()=>pay,()=>NOW);
const events=createRazorpayEventHandler(db);
const owner=createOwnerHandler(()=>db);
const videoRun=createVideoHandler(db,()=>video,()=>NOW);
const P=uid=>data=>payments({auth:{uid},data:{clinicId:'vc',...data}});
const V=uid=>data=>videoRun({auth:{uid},data:{clinicId:'vc',appointmentId:'a1',...data}});

test('commission maths',()=>{
  assert.deepEqual(splitFee(50000,5),{commission_paise:2500,payout_paise:47500});
  assert.deepEqual(splitFee(33300,5),{commission_paise:1665,payout_paise:31635});
  assert.equal(commissionPercent(undefined),5);
  assert.equal(commissionPercent(80),30);
  assert.equal(commissionPercent(-1),0);
});

test('fee is set, paid through Razorpay, split to the clinic and refundable',async()=>{
  await Promise.all([
    db.doc('clinics/vc').set({name:'Maruti Clinic',active:true}),
    db.doc('users/owner').set({role:'platform_owner',status:'approved'}),
    db.doc('users/admin').set({role:'clinic_admin',status:'approved',clinic_ids:['vc'],clinic_roles:{vc:'clinic_admin'}}),
    db.doc('users/desk').set({role:'receptionist',status:'approved',clinic_ids:['vc'],clinic_roles:{vc:'receptionist'}}),
    db.doc('users/doc').set({role:'doctor',status:'approved',clinic_ids:['vc'],clinic_roles:{vc:'doctor'}}),
    db.doc('users/pat').set({role:'patient',status:'approved',clinic_ids:['vc']}),
    db.doc('users/pat2').set({role:'patient',status:'approved',clinic_ids:['vc']}),
    db.doc('platform_settings/video_fees').set({route_enabled:true,commission_percent:5}),
    db.doc('clinics/vc/appointments/a1').set({status:'booked',created_by:'pat',practitioner_id:'doc',
      scheduled_at:Timestamp.fromDate(new Date(NOW.getTime()+5*60000)),duration_minutes:15}),
  ]);
  // Fee rules: admins only, ₹100 to ₹3,000 or 0 for free.
  await assert.rejects(P('desk')({action:'setVideoFee',feeRupees:500}),e=>e.code==='permission-denied');
  await assert.rejects(P('admin')({action:'setVideoFee',feeRupees:50}),e=>e.message==='fee-out-of-range');
  await assert.rejects(P('admin')({action:'setVideoFee',feeRupees:5000}),e=>e.message==='fee-out-of-range');
  assert.deepEqual(await P('admin')({action:'setVideoFee',feeRupees:500}),{feePaise:50000});
  // Only the owner links the clinic's Route account.
  await assert.rejects(owner({auth:{uid:'admin'},data:{action:'setPayoutAccount',clinicId:'vc',accountId:'acc_ABC123456'}}),e=>e.code==='permission-denied');
  await assert.rejects(owner({auth:{uid:'owner'},data:{action:'setPayoutAccount',clinicId:'vc',accountId:'bank-123'}}),e=>e.message==='invalid-account');
  await owner({auth:{uid:'owner'},data:{action:'setPayoutAccount',clinicId:'vc',accountId:'acc_ABC123456'}});

  await V('desk')({action:'enable'});
  let a=(await db.doc('clinics/vc/appointments/a1').get()).data();
  assert.equal(a.video_fee_paise,50000);assert.equal(a.video_fee_status,'due');
  // Price changes later do not touch this visit.
  await P('admin')({action:'setVideoFee',feeRupees:900});

  await assert.rejects(V('pat')({action:'join',consent:true}),e=>e.message==='payment-required');
  assert.equal((await V('doc')({action:'join'})).role,'host','the doctor is never blocked');
  // Patients can't forge payment on the appointment.
  await db.doc('clinics/vc/appointments/a1').update({video_fee_status:'paid'});
  await assert.rejects(V('pat')({action:'join',consent:true}),e=>e.message==='payment-required');

  await assert.rejects(P('pat2')({action:'videoFeeLink',appointmentId:'a1'}),e=>e.code==='not-found');
  const link=await P('pat')({action:'videoFeeLink',appointmentId:'a1'});
  assert.equal(link.amountPaise,50000);
  assert.equal((await P('pat')({action:'videoFeeLink',appointmentId:'a1'})).reused,true);
  const body=calls.find(c=>c[0]==='link')[1];
  assert.equal(body.notes.kind,'video_fee');assert.equal(body.amount,50000);

  const event={event:'payment_link.paid',created_at:100,payload:{
    payment_link:{entity:{id:link.linkId,amount_paid:50000,status:'paid',notes:{clinic_id:'vc'}}},
    payment:{entity:{id:'pay_v1',amount:50000,method:'upi'}}}};
  const r=await events('evt_v1',event);
  assert.equal(r.transfers.length,1);
  const t=r.transfers[0];
  assert.equal(t.account,'acc_ABC123456');assert.equal(t.amountPaise,47500);
  assert.equal(t.holdUntil,Math.floor((NOW.getTime()+20*60000+86400000)/1000),'held a day after the visit ends');
  assert.equal((await events('evt_v1',event)).applied,false);
  await sendVideoTransfer(db,pay,t,NOW.getTime());
  const sent=calls.find(c=>c[0]==='transfer');
  assert.equal(sent[1],'pay_v1');assert.equal(sent[2].transfers[0].amount,47500);assert.equal(sent[2].transfers[0].on_hold,true);

  let vp=(await db.doc('clinics/vc/video_payments/a1').get()).data();
  assert.equal(vp.status,'paid');assert.equal(vp.commission_paise,2500);assert.equal(vp.transfer_id,'trf_1');
  a=(await db.doc('clinics/vc/appointments/a1').get()).data();
  assert.equal(a.video_fee_status,'paid');
  assert.equal((await V('pat')({action:'join',consent:true})).role,'guest');
  assert.deepEqual(await P('pat')({action:'videoFeeLink',appointmentId:'a1'}),{paid:true});

  const stats=await owner({auth:{uid:'owner'},data:{action:'stats'}});
  const row=stats.clinics.find(c=>c.id==='vc');
  assert.equal(row.video_commission_30d,2500);assert.equal(row.route_account_id,'acc_ABC123456');

  await assert.rejects(P('desk')({action:'videoFeeRefund',appointmentId:'a1'}),e=>e.code==='permission-denied');
  assert.deepEqual(await P('admin')({action:'videoFeeRefund',appointmentId:'a1'}),{status:'refunded'});
  assert.equal(calls.find(c=>c[0]==='refund')[2].reverse_all,1);
  vp=(await db.doc('clinics/vc/video_payments/a1').get()).data();
  assert.equal(vp.status,'refunded');
  await assert.rejects(P('admin')({action:'videoFeeRefund',appointmentId:'a1'}),e=>e.message==='nothing-to-refund');
});

test('without Route, a linked account or a fee, video visits stay free',async()=>{
  await db.doc('platform_settings/video_fees').set({route_enabled:false,commission_percent:5});
  await db.doc('clinics/vc/appointments/a2').set({status:'booked',created_by:'pat',practitioner_id:'doc',
    scheduled_at:Timestamp.fromDate(new Date(NOW.getTime()+5*60000)),duration_minutes:15});
  await videoRun({auth:{uid:'desk'},data:{clinicId:'vc',appointmentId:'a2',action:'enable'}});
  const a=(await db.doc('clinics/vc/appointments/a2').get()).data();
  assert.equal(a.video_fee_paise,0);assert.equal(a.video_fee_status,'none');
  assert.equal((await videoRun({auth:{uid:'pat'},data:{clinicId:'vc',appointmentId:'a2',action:'join',consent:true}})).role,'guest');
  await assert.rejects(P('pat')({action:'videoFeeLink',appointmentId:'a2'}),e=>e.message==='nothing-to-pay');
});

test('without Route, a clinic with a UPI ID is paid there and staff confirm',async()=>{
  await db.doc('platform_settings/video_fees').set({route_enabled:false,commission_percent:5});
  await db.doc('clinics/vc').set({name:'Maruti Clinic',active:true,upi_id:'maruti@okaxis',currency:'INR'});
  await P('admin')({action:'setVideoFee',feeRupees:400});
  await db.doc('clinics/vc/appointments/a3').set({status:'booked',created_by:'pat',practitioner_id:'doc',patient_name:'Asha',
    scheduled_at:Timestamp.fromDate(new Date(NOW.getTime()+5*60000)),duration_minutes:15});
  const A3=uid=>data=>videoRun({auth:{uid},data:{clinicId:'vc',appointmentId:'a3',...data}});
  await A3('desk')({action:'enable'});
  let a=(await db.doc('clinics/vc/appointments/a3').get()).data();
  assert.equal(a.video_fee_status,'due');assert.equal(a.video_fee_mode,'upi');assert.equal(a.video_fee_paise,40000);
  assert.equal(a.video_fee_upi_link,'upi://pay?pa=maruti@okaxis&pn=Maruti%20Clinic&am=400.00&cu=INR&tn=Video%20visit%20A3');
  await assert.rejects(P('pat')({action:'videoFeeLink',appointmentId:'a3'}),e=>e.message==='pay-by-upi');
  await assert.rejects(A3('pat')({action:'join',consent:true}),e=>e.message==='payment-required');
  // Patients and doctors who don't collect cannot confirm their own fee.
  await assert.rejects(P('pat')({action:'videoFeeReceived',appointmentId:'a3'}),e=>e.code==='permission-denied');
  await assert.rejects(P('doc')({action:'videoFeeReceived',appointmentId:'a3'}),e=>e.code==='permission-denied');
  assert.deepEqual(await P('desk')({action:'videoFeeReceived',appointmentId:'a3'}),{status:'paid'});
  assert.deepEqual(await P('desk')({action:'videoFeeReceived',appointmentId:'a3'}),{status:'paid'},'twice is harmless');
  const vp=(await db.doc('clinics/vc/video_payments/a3').get()).data();
  assert.equal(vp.method,'upi_clinic');assert.equal(vp.commission_paise,0);assert.equal(vp.confirmed_by,'desk');
  a=(await db.doc('clinics/vc/appointments/a3').get()).data();
  assert.equal(a.video_fee_status,'paid');
  assert.equal((await A3('pat')({action:'join',consent:true})).role,'guest');
  // A refund is only recorded: the clinic returns the money itself.
  const before=calls.filter(c=>c[0]==='refund').length;
  assert.deepEqual(await P('admin')({action:'videoFeeRefund',appointmentId:'a3'}),{status:'refunded'});
  assert.equal(calls.filter(c=>c[0]==='refund').length,before,'no Razorpay refund');
  // A free visit has nothing to confirm; the owner can turn UPI fees off.
  await assert.rejects(P('desk')({action:'videoFeeReceived',appointmentId:'a2'}),e=>e.message==='nothing-to-confirm');
  await db.doc('platform_settings/video_fees').set({route_enabled:false,upi_enabled:false});
  await db.doc('clinics/vc/appointments/a4').set({status:'booked',created_by:'pat',practitioner_id:'doc',
    scheduled_at:Timestamp.fromDate(new Date(NOW.getTime()+5*60000)),duration_minutes:15});
  await videoRun({auth:{uid:'desk'},data:{clinicId:'vc',appointmentId:'a4',action:'enable'}});
  assert.equal((await db.doc('clinics/vc/appointments/a4').get()).data().video_fee_status,'none');
});

test('each plan includes video visits a month, then packs',async()=>{
  await Promise.all([
    db.doc('clinics/vq').set({name:'Quota Clinic',active:true}),
    db.doc('users/qdesk').set({role:'receptionist',status:'approved',clinic_ids:['vq'],clinic_roles:{vq:'receptionist'}}),
    db.doc('users/qadmin').set({role:'clinic_admin',status:'approved',clinic_ids:['vq'],clinic_roles:{vq:'clinic_admin'}}),
    db.doc('platform_settings/video_credits').set({allowances:{free:2}}),
  ]);
  const enable=async id=>{
    await db.doc(`clinics/vq/appointments/${id}`).set({status:'booked',created_by:'pat',
      scheduled_at:Timestamp.fromDate(new Date(NOW.getTime()+5*60000)),duration_minutes:15});
    return videoRun({auth:{uid:'qdesk'},data:{clinicId:'vq',appointmentId:id,action:'enable'}});
  };
  await enable('q1');await enable('q2');
  await assert.rejects(enable('q3'),e=>e.code==='resource-exhausted'&&e.message==='video-visits-exhausted');
  let m=(await db.doc('clinics/vq/video_credits/202612').get()).data();
  assert.equal(m.used,2);assert.equal(m.allowance,2);assert.equal(m.plan_code,'free');
  // A pack, bought on Razorpay, adds visits once the webhook says paid.
  await assert.rejects(P('qdesk')({action:'videoCreditsLink',packId:'video_25',clinicId:'vq'}),e=>e.code==='permission-denied');
  const link=await payments({auth:{uid:'qadmin'},data:{clinicId:'vq',action:'videoCreditsLink',packId:'video_25'}});
  assert.equal(link.amountPaise,49900);assert.equal(link.visits,25);
  const event={event:'payment_link.paid',created_at:200,payload:{
    payment_link:{entity:{id:link.linkId,amount_paid:49900,status:'paid',notes:{clinic_id:'vq'}}},
    payment:{entity:{id:'pay_q1',amount:49900,method:'upi'}}}};
  await events('evt_q1',event);
  assert.equal((await db.doc('clinics/vq/video_credits/wallet').get()).data().balance,25);
  await enable('q3');
  assert.equal((await db.doc('clinics/vq/video_credits/wallet').get()).data().balance,24);
  // The owner can give free visits; switching the allowance off means no limit.
  assert.equal((await owner({auth:{uid:'owner'},data:{action:'grantVideoVisits',clinicId:'vq',visits:10}})).balance,34);
  await db.doc('platform_settings/video_credits').set({enabled:false});
  await enable('q4');
  assert.equal((await db.doc('clinics/vq/video_credits/wallet').get()).data().balance,34);
  await db.doc('platform_settings/video_credits').delete();
});
