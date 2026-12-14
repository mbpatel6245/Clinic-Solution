import {readFile} from 'node:fs/promises';
import {before, after, test} from 'node:test';
import {initializeTestEnvironment, assertFails, assertSucceeds} from '@firebase/rules-unit-testing';
import {doc, getDoc, getDocs, collection, query, where, setDoc, updateDoc} from 'firebase/firestore';

let env;
const db = uid => env.authenticatedContext(uid).firestore();
before(async () => {
  const address = process.env.FIRESTORE_EMULATOR_HOST;
  if (!address) throw new Error('Run with the Firestore emulator; production tests are forbidden.');
  const [host, port] = address.split(':');
  env = await initializeTestEnvironment({projectId:'demo-clinic-portal-rules',firestore:{host,port:Number(port),rules:await readFile(new URL('../../firestore.rules',import.meta.url),'utf8')}});
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async context => {
    const store = context.firestore();
    for (const id of ['a','b']) await setDoc(doc(store,`clinics/${id}`),{active:true});
    for (const [uid,role,clinic] of [['doctor','doctor','a'],['staff','receptionist','a'],['patient','patient','a'],['other','patient','a'],['pharmacy','pharmacist','a'],['accounts','accountant','a'],['admin','clinic_admin','a'],['outsider','doctor','b']]) {
      await setDoc(doc(store,`users/${uid}`),{role,status:'approved',active_clinic_id:clinic,clinic_ids:[clinic],clinic_roles:{[clinic]:role}});
    }
    await setDoc(doc(store,'clinics/a/patient_conversations/patient'),{patient_id:'patient',unread_for_staff:1});
    await setDoc(doc(store,'clinics/a/patient_conversations/patient/messages/logistics'),{topic:'appointment',text:'Time?'});
    await setDoc(doc(store,'clinics/a/patient_conversations/patient/messages/clinical'),{topic:'clinical',text:'Rash'});
    await setDoc(doc(store,'clinics/a/patient_requests/visit'),{patient_id:'patient',scope:'logistics',kind:'cancel',status:'pending'});
    await setDoc(doc(store,'clinics/a/patient_requests/chart'),{patient_id:'patient',scope:'clinical',kind:'correction',status:'pending'});
    await setDoc(doc(store,'clinics/a/patient_requests/bill'),{patient_id:'patient',scope:'billing',kind:'billing_review',status:'pending'});
    await setDoc(doc(store,'clinics/a/patient_consents/patient'),{patient_id:'patient',sms:true});
    await setDoc(doc(store,'clinics/a/reminder_rules/appointment'),{status:'draft'});
    await setDoc(doc(store,'clinics/a/access_requests/ask'),{requester_uid:'staff',task:'billing',status:'pending'});
    await setDoc(doc(store,'clinics/a/portal_receipts/patient_op'),{digest:'x'});
  });
});
after(async () => env?.cleanup());

test('patients read only their own conversation and requests',async()=>{
  const p=db('patient'),o=db('other');
  await assertSucceeds(getDoc(doc(p,'clinics/a/patient_conversations/patient')));
  await assertSucceeds(getDocs(collection(p,'clinics/a/patient_conversations/patient/messages')));
  await assertSucceeds(getDocs(query(collection(p,'clinics/a/patient_requests'),where('patient_id','==','patient'))));
  await assertSucceeds(getDoc(doc(p,'clinics/a/patient_consents/patient')));
  await assertFails(getDoc(doc(o,'clinics/a/patient_conversations/patient')));
  await assertFails(getDocs(collection(o,'clinics/a/patient_conversations/patient/messages')));
  await assertFails(getDocs(collection(o,'clinics/a/patient_requests')));
  await assertFails(getDoc(doc(o,'clinics/a/patient_consents/patient')));
  await assertFails(getDocs(collection(p,'clinics/a/patient_conversations')));
});
test('reception sees logistics only; clinicians see everything; others nothing',async()=>{
  const s=db('staff'),d=db('doctor');
  await assertSucceeds(getDocs(collection(s,'clinics/a/patient_conversations')));
  await assertSucceeds(getDoc(doc(s,'clinics/a/patient_conversations/patient/messages/logistics')));
  await assertFails(getDoc(doc(s,'clinics/a/patient_conversations/patient/messages/clinical')));
  await assertFails(getDocs(collection(s,'clinics/a/patient_conversations/patient/messages')));
  await assertSucceeds(getDocs(query(collection(s,'clinics/a/patient_conversations/patient/messages'),where('topic','in',['appointment','billing','general']))));
  await assertSucceeds(getDocs(query(collection(s,'clinics/a/patient_requests'),where('scope','==','logistics'))));
  await assertFails(getDoc(doc(s,'clinics/a/patient_requests/chart')));
  await assertSucceeds(getDocs(collection(d,'clinics/a/patient_conversations/patient/messages')));
  await assertSucceeds(getDocs(collection(d,'clinics/a/patient_requests')));
  for (const uid of ['pharmacy','outsider']) {
    await assertFails(getDocs(collection(db(uid),'clinics/a/patient_conversations')));
    await assertFails(getDoc(doc(db(uid),'clinics/a/patient_requests/visit')));
  }
});
test('accounts read billing reviews only',async()=>{
  const a=db('accounts');
  await assertSucceeds(getDoc(doc(a,'clinics/a/patient_requests/bill')));
  await assertSucceeds(getDocs(query(collection(a,'clinics/a/patient_requests'),where('scope','==','billing'))));
  await assertFails(getDoc(doc(a,'clinics/a/patient_requests/visit')));
  await assertFails(getDoc(doc(db('staff'),'clinics/a/patient_requests/bill')));
});
test('access requests: requester and administrators read, nobody writes',async()=>{
  await assertSucceeds(getDoc(doc(db('staff'),'clinics/a/access_requests/ask')));
  await assertSucceeds(getDocs(query(collection(db('staff'),'clinics/a/access_requests'),where('requester_uid','==','staff'))));
  await assertSucceeds(getDocs(query(collection(db('admin'),'clinics/a/access_requests'),where('status','==','pending'))));
  await assertFails(getDoc(doc(db('doctor'),'clinics/a/access_requests/ask')));
  await assertFails(getDoc(doc(db('outsider'),'clinics/a/access_requests/ask')));
  await assertFails(setDoc(doc(db('admin'),'clinics/a/access_requests/new'),{requester_uid:'admin',status:'approved'}));
  await assertFails(updateDoc(doc(db('staff'),'clinics/a/access_requests/ask'),{status:'approved'}));
});
test('reminder rule: administrators read, nobody writes',async()=>{
  await assertSucceeds(getDoc(doc(db('admin'),'clinics/a/reminder_rules/appointment')));
  await assertFails(getDoc(doc(db('staff'),'clinics/a/reminder_rules/appointment')));
  await assertFails(setDoc(doc(db('admin'),'clinics/a/reminder_rules/appointment'),{status:'active'}));
});
test('nobody writes portal collections directly',async()=>{
  for (const uid of ['patient','staff','doctor']) {
    const store=db(uid);
    await assertFails(setDoc(doc(store,'clinics/a/patient_conversations/patient/messages/new'),{topic:'general',text:'x'}));
    await assertFails(updateDoc(doc(store,'clinics/a/patient_conversations/patient'),{unread_for_staff:0}));
    await assertFails(setDoc(doc(store,'clinics/a/patient_requests/new'),{patient_id:'patient',scope:'logistics'}));
    await assertFails(updateDoc(doc(store,'clinics/a/patient_requests/visit'),{status:'approved'}));
    await assertFails(setDoc(doc(store,'clinics/a/patient_consents/patient'),{sms:false}));
    await assertFails(getDoc(doc(store,'clinics/a/portal_receipts/patient_op')));
  }
});
