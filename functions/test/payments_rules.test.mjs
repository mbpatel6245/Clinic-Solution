import {readFile} from 'node:fs/promises';
import {before, after, test} from 'node:test';
import {initializeTestEnvironment, assertFails, assertSucceeds} from '@firebase/rules-unit-testing';
import {doc, getDoc, setDoc, updateDoc} from 'firebase/firestore';

let env;
before(async () => {
  const address = process.env.FIRESTORE_EMULATOR_HOST;
  if (!address) throw new Error('Run with the Firestore emulator; production tests are forbidden.');
  const [host, port] = address.split(':');
  env = await initializeTestEnvironment({projectId:'demo-clinic-pay-rules',firestore:{host,port:Number(port),rules:await readFile(new URL('../../firestore.rules',import.meta.url),'utf8')}});
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async context => {
    const s = context.firestore();
    await setDoc(doc(s,'clinics/c1'),{name:'Maruti',active:true,operational_v2:false,clinical_v3:false});
    await setDoc(doc(s,'users/admin'),{role:'clinic_admin',status:'approved',clinic_ids:['c1'],clinic_roles:{c1:'clinic_admin'}});
    await setDoc(doc(s,'users/recep'),{role:'receptionist',status:'approved',clinic_ids:['c1'],clinic_roles:{c1:'receptionist'}});
    await setDoc(doc(s,'users/pat'),{role:'patient',status:'approved',clinic_ids:['c1']});
    await setDoc(doc(s,'users/pat2'),{role:'patient',status:'approved',clinic_ids:['c1']});
    await setDoc(doc(s,'clinics/c1/invoices/inv1'),{patient_id:'pat',lines:[{amount:100}],amount_paid:0});
    await setDoc(doc(s,'clinics/c1/invoices/inv1/payments/pay_1'),{amount_paise:100});
    await setDoc(doc(s,'clinics/c1/payment_links/plink_1'),{patient_id:'pat',invoice_id:'inv1',status:'created'});
    await setDoc(doc(s,'clinics/c1/billing/subscription'),{status:'active'});
  });
});
after(async () => env?.cleanup());
const as = uid => env.authenticatedContext(uid).firestore();

test('patients read only their own invoices and links',async()=>{
  await assertSucceeds(getDoc(doc(as('pat'),'clinics/c1/invoices/inv1')));
  await assertSucceeds(getDoc(doc(as('pat'),'clinics/c1/payment_links/plink_1')));
  await assertFails(getDoc(doc(as('pat2'),'clinics/c1/invoices/inv1')));
  await assertFails(getDoc(doc(as('pat2'),'clinics/c1/payment_links/plink_1')));
  await assertFails(updateDoc(doc(as('pat'),'clinics/c1/invoices/inv1'),{amount_paid:100}));
  await assertFails(getDoc(doc(as('pat'),'clinics/c1/billing/subscription')));
});
test('nobody writes payments, links or the plan directly',async()=>{
  await assertSucceeds(getDoc(doc(as('recep'),'clinics/c1/invoices/inv1/payments/pay_1')));
  await assertFails(setDoc(doc(as('admin'),'clinics/c1/invoices/inv1/payments/pay_2'),{amount_paise:100}));
  await assertFails(setDoc(doc(as('admin'),'clinics/c1/payment_links/plink_2'),{status:'paid'}));
  await assertSucceeds(getDoc(doc(as('admin'),'clinics/c1/billing/subscription')));
  await assertFails(getDoc(doc(as('recep'),'clinics/c1/billing/subscription')));
  await assertFails(setDoc(doc(as('admin'),'clinics/c1/billing/subscription'),{status:'active'}));
  await assertFails(getDoc(doc(as('admin'),'razorpay_events/x')));
});
test('a clinic over its monthly record limit cannot add prescriptions, and usage is read-only',async()=>{
  const now = new Date();
  const month = now.getUTCFullYear() * 100 + now.getUTCMonth() + 1;
  await env.withSecurityRulesDisabled(async context => {
    const s = context.firestore();
    await setDoc(doc(s,'users/doc'),{role:'doctor',status:'approved',clinic_ids:['c1'],clinic_roles:{c1:'doctor'}});
    await setDoc(doc(s,'clinics/c1/usage/'+month),{clinical_records:100});
  });
  const rx = {patient_id:'p1',medicines:[],shared_with_patient:false};
  await assertSucceeds(setDoc(doc(as('doc'),'clinics/c1/prescriptions/rx1'),rx));
  await env.withSecurityRulesDisabled(async context => {
    await updateDoc(doc(context.firestore(),'clinics/c1'),{record_quota_blocked_month:month});
  });
  await assertFails(setDoc(doc(as('doc'),'clinics/c1/prescriptions/rx2'),rx));
  await assertFails(updateDoc(doc(as('admin'),'clinics/c1'),{record_quota_blocked_month:0}));
  await assertSucceeds(getDoc(doc(as('admin'),'clinics/c1/usage/'+month)));
  await assertFails(getDoc(doc(as('recep'),'clinics/c1/usage/'+month)));
  await assertFails(setDoc(doc(as('admin'),'clinics/c1/usage/'+month),{clinical_records:0}));
});
test('doctors bill only where the clinic allows it',async()=>{
  await env.withSecurityRulesDisabled(c=>Promise.all(['doc','nurse'].map(u=>setDoc(doc(c.firestore(),`users/${u}`),{role:u==='doc'?'doctor':'nurse',status:'approved',clinic_ids:['c1'],clinic_roles:{c1:u==='doc'?'doctor':'nurse'}}))));
  const inv='clinics/c1/invoices/inv1',bill={patient_id:'pat',lines:[{amount:50}],amount_paid:0};
  await assertFails(getDoc(doc(as('doc'),inv)));
  await assertFails(setDoc(doc(as('doc'),'clinics/c1/invoices/byDoc'),bill));
  // Only an administrator turns it on.
  for(const uid of ['doc','recep','pat']) await assertFails(updateDoc(doc(as(uid),'clinics/c1'),{doctors_collect_payment:true}));
  await assertFails(updateDoc(doc(as('admin'),'clinics/c1'),{doctors_collect_payment:'yes'}));
  await assertSucceeds(updateDoc(doc(as('admin'),'clinics/c1'),{doctors_collect_payment:true}));
  await assertSucceeds(getDoc(doc(as('doc'),inv)));
  await assertSucceeds(setDoc(doc(as('doc'),'clinics/c1/invoices/byDoc'),bill));
  await assertSucceeds(getDoc(doc(as('doc'),'clinics/c1/payment_links/plink_1')));
  await assertFails(getDoc(doc(as('doc'),'clinics/c1/billing/subscription')));
  await assertFails(getDoc(doc(as('doc'),'clinics/c1/finance_entries/x')));
  await assertFails(getDoc(doc(as('nurse'),inv)));
  await assertSucceeds(updateDoc(doc(as('admin'),'clinics/c1'),{doctors_collect_payment:false}));
  await assertFails(getDoc(doc(as('doc'),inv)));
});
test('only an administrator sets the UPI ID, and it must be one',async()=>{
  const clinic=uid=>doc(as(uid),'clinics/c1');
  for(const uid of ['doc','recep','pat']) await assertFails(updateDoc(clinic(uid),{upi_id:'thief@upi'}));
  for(const bad of ['clinic','a@b c','x@y&am=1',5]) await assertFails(updateDoc(clinic('admin'),{upi_id:bad}));
  await assertSucceeds(updateDoc(clinic('admin'),{upi_id:'maruti.clinic@okaxis'}));
  await assertSucceeds(updateDoc(clinic('admin'),{upi_id:''}));
  // The whole settings form in one save, with a new name.
  await assertSucceeds(updateDoc(clinic('admin'),{name:'Maruti Care',name_normalized:'maruti care',code:'M1',phone:'+919000000001',address:'Surat',currency:'INR',timezone:'Asia/Kolkata',opening_time:'08:00',closing_time:'17:00',working_days:[1,2],share_prescriptions_with_patients:true,share_clinical_artifacts_with_patients:true,ai_enabled:true,upi_id:'maruti@okaxis',doctors_collect_payment:true,updated_at:new Date()}));
});
test('billing roles keep their access, others stay out',async()=>{
  const people={pharm:'pharmacy_operator',acc:'accountant',mgr:'branch_manager',vac:'vaccinator',owner:'platform_owner'};
  await env.withSecurityRulesDisabled(async c=>{
    for(const [u,r] of Object.entries(people)) await setDoc(doc(c.firestore(),`users/${u}`),{role:r,status:'approved',clinic_ids:u==='owner'?[]:['c1'],...(u==='owner'?{}:{clinic_roles:{c1:r}})});
    await setDoc(doc(c.firestore(),'users/other'),{role:'accountant',status:'approved',clinic_ids:['c2'],clinic_roles:{c2:'accountant'}});
    await setDoc(doc(c.firestore(),'users/both'),{role:'doctor',status:'approved',clinic_ids:['c1'],clinic_role_lists:{c1:['doctor','receptionist']}});
  });
  const inv='clinics/c1/invoices/inv1',link='clinics/c1/payment_links/plink_1',pay=`${inv}/payments/pay_1`;
  for(const u of ['pharm','acc','mgr','owner','both','admin','recep']){
    await assertSucceeds(getDoc(doc(as(u),inv)));
    await assertSucceeds(getDoc(doc(as(u),pay)));
    await assertSucceeds(updateDoc(doc(as(u),inv),{notes:u}));
  }
  for(const u of ['vac','other']) for(const path of [inv,pay,link]) await assertFails(getDoc(doc(as(u),path)));
  await assertFails(getDoc(doc(as('pharm'),link)));
  await assertSucceeds(getDoc(doc(as('acc'),link)));
});
test('staff see the video visits left, patients do not, and nobody writes them',async()=>{
  await env.withSecurityRulesDisabled(async context => {
    await setDoc(doc(context.firestore(),'clinics/c1/video_credits/wallet'),{balance:25});
  });
  await assertSucceeds(getDoc(doc(as('recep'),'clinics/c1/video_credits/wallet')));
  await assertSucceeds(getDoc(doc(as('admin'),'clinics/c1/video_credits/wallet')));
  await assertFails(getDoc(doc(as('pat'),'clinics/c1/video_credits/wallet')));
  await assertFails(setDoc(doc(as('admin'),'clinics/c1/video_credits/wallet'),{balance:1000}));
});
