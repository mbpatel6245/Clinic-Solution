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
