const {test,after}=require('node:test');
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
const {createPaymentHandler,createRazorpayEventHandler}=require('../lib/payments.js');
if(!/^(localhost|127\.0\.0\.1):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Local Firestore emulator required');
const app=initializeApp({projectId:'demo-clinic-pay'}),db=getFirestore(app);
after(()=>deleteApp(app));
const calls=[];let n=0;
const api={
  createPaymentLink:async b=>{calls.push(['link',b]);n++;return{id:`plink_${n}`,short_url:`https://rzp.io/l/${n}`,status:'created'};},
  cancelPaymentLink:async id=>{calls.push(['cancelLink',id]);},
  createSubscription:async b=>{calls.push(['sub',b]);n++;return{id:`sub_${n}`,short_url:`https://rzp.io/s/${n}`,status:'created'};},
  cancelSubscription:async(id,end)=>{calls.push(['cancelSub',id,end]);return{status:'active'};},
  fetchSubscription:async id=>{calls.push(['fetchSub',id]);return remote[id]??{id:'sub_other',status:'active'};},
  subscriptionInvoices:async id=>{calls.push(['invoices',id]);return remoteInvoices[id]??[];},
};
const remote={},remoteInvoices={};
const run=createPaymentHandler(db,()=>api);
const events=createRazorpayEventHandler(db);
const as=uid=>data=>run({auth:{uid},data:{clinicId:'c1',...data}});

async function seed(){
  await db.doc('clinics/c1').set({name:'Maruti Clinic'});
  await db.doc('users/admin').set({role:'clinic_admin',status:'approved',clinic_ids:['c1'],clinic_roles:{c1:'clinic_admin'}});
  await db.doc('users/recep').set({role:'receptionist',status:'approved',clinic_ids:['c1'],clinic_roles:{c1:'receptionist'}});
  await db.doc('users/doc').set({role:'doctor',status:'approved',clinic_ids:['c1'],clinic_roles:{c1:'doctor'}});
  await db.doc('users/pat').set({role:'patient',status:'approved',clinic_ids:['c1']});
  await db.doc('users/pat2').set({role:'patient',status:'approved',clinic_ids:['c1']});
  await db.doc('clinics/c1/invoices/inv1').set({patient_id:'pat',patient_name:'A',lines:[{amount:300},{amount:200}],amount_paid:100,status:'partiallyPaid'});
  await db.doc('platform_settings/billing').set({plans:{clinic:{name:'Clinic',razorpay_plan_id:'plan_X',amount_paise:99900,interval:'monthly'},old:{name:'Old',razorpay_plan_id:'plan_O',active:false}}});
}

test('payment links charge the stored balance and are reused while valid',async()=>{
  await seed();
  const first=await as('recep')({action:'invoiceLink',invoiceId:'inv1'});
  assert.equal(first.amountPaise,40000);
  const body=calls.find(c=>c[0]==='link')[1];
  assert.equal(body.amount,40000);assert.deepEqual(body.notify,{sms:false,email:false});
  assert.equal(body.customer,undefined);assert.ok(body.reference_id.length<=40);
  const again=await as('pat')({action:'invoiceLink',invoiceId:'inv1'});
  assert.equal(again.url,first.url);assert.equal(again.reused,true);
  await assert.rejects(as('pat2')({action:'invoiceLink',invoiceId:'inv1'}),e=>e.code==='not-found');
  await assert.rejects(as('doc')({action:'invoiceLink',invoiceId:'inv1'}),e=>e.code==='not-found');
  await db.doc('clinics/c1').update({doctors_collect_payment:true});
  assert.equal((await as('doc')({action:'invoiceLink',invoiceId:'inv1'})).url,first.url);
  await assert.rejects(as('doc')({action:'cancelInvoice',invoiceId:'inv1',reason:'mistake'}),e=>e.code==='permission-denied');
  await db.doc('clinics/c1').update({doctors_collect_payment:false});
  await assert.rejects(as('recep')({action:'invoiceLink',invoiceId:'nope'}),e=>e.code==='not-found');
});

test('a paid webhook records the payment once and supersedes other links',async()=>{
  const first=(await db.collection('clinics/c1/payment_links').get()).docs[0].id;
  // A second open link for the same invoice (e.g. created on another device).
  await db.doc('clinics/c1/payment_links/plink_other').set({link_id:'plink_other',invoice_id:'inv1',status:'created',amount_paise:40000,paid_before_paise:10000});
  const event={event:'payment_link.paid',created_at:100,payload:{
    payment_link:{entity:{id:first,amount_paid:40000,status:'paid',notes:{clinic_id:'c1',invoice_id:'WRONG'}}},
    payment:{entity:{id:'pay_1',amount:40000,method:'upi'}}}};
  const r1=await events('evt_1',event);
  assert.equal(r1.applied,true);assert.deepEqual(r1.cancelLinks,['plink_other']);
  const r2=await events('evt_1',event);assert.equal(r2.applied,false);
  // Same payment under a different event id is still counted once.
  await events('evt_2',event);
  const inv=(await db.doc('clinics/c1/invoices/inv1').get()).data();
  assert.equal(inv.amount_paid,500);assert.equal(inv.status,'paid');assert.equal(inv.payment_method,'online');
  assert.equal((await db.doc('clinics/c1/invoices/inv1/payments/pay_1').get()).data().verified,true);
  assert.equal((await db.doc('clinics/c1/payment_links/plink_other').get()).data().status,'superseded');
  await assert.rejects(as('recep')({action:'invoiceLink',invoiceId:'inv1'}),e=>e.code==='failed-precondition');
});

test('an unpaid bill can be cancelled with a reason, and stays on record',async()=>{
  await db.doc('clinics/c1/invoices/inv3').set({patient_id:'pat',lines:[{amount:300}],amount_paid:0,total:300,balance:300,status:'unpaid'});
  const link=await as('recep')({action:'invoiceLink',invoiceId:'inv3'});
  const cancel={action:'cancelInvoice',invoiceId:'inv3',reason:'Wrong patient'};
  for(const who of['pat','doc'])await assert.rejects(as(who)(cancel),e=>e.code==='permission-denied');
  await assert.rejects(as('recep')({...cancel,reason:' '}),e=>e.code==='invalid-argument');
  await assert.rejects(as('recep')({...cancel,invoiceId:'inv1'}),e=>e.message==='bill-has-payment');
  assert.deepEqual(await as('recep')(cancel),{status:'cancelled'});
  assert.deepEqual(await as('recep')(cancel),{status:'cancelled'});
  const saved=(await db.doc('clinics/c1/invoices/inv3').get()).data();
  assert.equal(saved.status,'cancelled');assert.equal(saved.total,0);assert.equal(saved.lines[0].amount,300);
  assert.equal(saved.cancel_reason,'Wrong patient');assert.equal(saved.cancelled_by,'recep');
  assert.deepEqual(calls.filter(c=>c[0]==='cancelLink').at(-1),['cancelLink',link.linkId]);
  assert.equal((await db.collection('clinics/c1/audit_logs').where('action','==','invoice_cancelled').get()).size,1);
  await assert.rejects(as('pat')({action:'invoiceLink',invoiceId:'inv3'}),e=>e.message==='bill-cancelled');
  // Paid in the moment before the link closed: the money shows, the bill stays cancelled.
  await events('evt_late',{event:'payment_link.paid',created_at:200,payload:{
    payment_link:{entity:{id:link.linkId,amount_paid:30000,status:'paid',notes:{clinic_id:'c1'}}},payment:{entity:{id:'pay_late',amount:30000,method:'upi'}}}});
  const late=(await db.doc('clinics/c1/invoices/inv3').get()).data();
  assert.equal(late.status,'cancelled');assert.equal(late.amount_paid,300);assert.equal(late.overpaid_paise,30000);
});

test('links the app did not create are ignored',async()=>{
  await db.doc('clinics/c1/invoices/inv2').set({patient_id:'pat',lines:[{amount:100}],amount_paid:0});
  await events('evt_forged',{event:'payment_link.paid',payload:{payment_link:{entity:{id:'plink_fake',notes:{clinic_id:'c1',invoice_id:'inv2'}}},payment:{entity:{id:'pay_x',amount:10000}}}});
  assert.equal((await db.doc('clinics/c1/invoices/inv2').get()).data().amount_paid,0);
});

test('only admins start a plan; webhook events move it forward in order',async()=>{
  await assert.rejects(as('recep')({action:'startSubscription',planCode:'clinic'}),e=>e.code==='permission-denied');
  await assert.rejects(as('admin')({action:'startSubscription',planCode:'old'}),e=>e.code==='not-found');
  const s=await as('admin')({action:'startSubscription',planCode:'clinic'});
  assert.match(s.url,/rzp\.io/);
  assert.equal((await as('admin')({action:'startSubscription',planCode:'clinic'})).reused,true);
  const sub=(id,status,at)=>({event:`subscription.${status}`,created_at:at,payload:{subscription:{entity:{id,status,notes:{clinic_id:'c1'},current_start:at,current_end:at+30}},payment:{entity:{id:`pay_s${at}`,amount:99900,method:'card'}}}});
  await events('e_act',sub(s.subscriptionId,'active',200));
  await events('e_late',sub(s.subscriptionId,'authenticated',150));
  await events('e_other',sub('sub_unknown','cancelled',300));
  let saved=(await db.doc('clinics/c1/billing/subscription').get()).data();
  assert.equal(saved.status,'active');
  await events('e_chg',{...sub(s.subscriptionId,'active',250),event:'subscription.charged'});
  assert.equal((await db.doc('clinics/c1/billing_payments/pay_s250').get()).data().amount_paise,99900);
  await assert.rejects(as('admin')({action:'startSubscription',planCode:'clinic'}),e=>e.code==='failed-precondition');
  assert.equal((await as('admin')({action:'cancelSubscription'})).status,'cancelRequested');
  assert.deepEqual(calls.at(-1),['cancelSub',s.subscriptionId,true]);
});

test('sync reads a missed payment from Razorpay without a webhook',async()=>{
  await db.doc('clinics/c2').set({name:'Sync Clinic',record_quota_blocked_month:202612});
  await db.doc('users/admin2').set({role:'clinic_admin',status:'approved',clinic_ids:['c2'],clinic_roles:{c2:'clinic_admin'}});
  await db.doc('users/recep2').set({role:'receptionist',status:'approved',clinic_ids:['c2'],clinic_roles:{c2:'receptionist'}});
  const as2=uid=>data=>run({auth:{uid},data:{clinicId:'c2',...data}});
  assert.equal((await as2('admin2')({action:'syncSubscription'})).status,'none');
  await db.doc('clinics/c2/billing/subscription').set({subscription_id:'sub_sync',plan_code:'clinic',status:'created',last_event_at:0});
  await assert.rejects(as2('recep2')({action:'syncSubscription'}),e=>e.code==='permission-denied');
  remote.sub_sync={id:'sub_sync',status:'active',current_start:1000,current_end:2000};
  remoteInvoices.sub_sync=[
    {id:'inv_a',status:'paid',subscription_id:'sub_sync',payment_id:'pay_sync1',amount_paid:100,paid_at:1000},
    {id:'inv_b',status:'issued',subscription_id:'sub_sync',payment_id:null,amount_paid:0},
    {id:'inv_c',status:'paid',subscription_id:'sub_elsewhere',payment_id:'pay_bad',amount_paid:100},
  ];
  assert.equal((await as2('admin2')({action:'syncSubscription'})).status,'active');
  const saved=(await db.doc('clinics/c2/billing/subscription').get()).data();
  assert.equal(saved.status,'active');assert.equal(saved.current_end,2000);
  assert.equal((await db.doc('clinics/c2').get()).data().record_quota_blocked_month,undefined);
  const paid=await db.collection('clinics/c2/billing_payments').get();
  assert.deepEqual(paid.docs.map(d=>d.id),['pay_sync1']);
  assert.equal(paid.docs[0].data().amount_paise,100);
  // Running it again records nothing twice.
  await as2('admin2')({action:'syncSubscription'});
  assert.equal((await db.collection('clinics/c2/billing_payments').get()).size,1);
  // A mismatched subscription from the provider changes nothing.
  remote.sub_sync={id:'sub_other',status:'cancelled'};
  await as2('admin2')({action:'syncSubscription'});
  assert.equal((await db.doc('clinics/c2/billing/subscription').get()).data().status,'active');
});
