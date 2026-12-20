import {readFile} from 'node:fs/promises';
import {before, after, test} from 'node:test';
import {initializeTestEnvironment, assertFails, assertSucceeds} from '@firebase/rules-unit-testing';
import {collection, doc, getDoc, getDocs, query, setDoc, updateDoc, where} from 'firebase/firestore';

let env;
before(async () => {
  const address = process.env.FIRESTORE_EMULATOR_HOST;
  if (!address) throw new Error('Run with the Firestore emulator; production tests are forbidden.');
  const [host, port] = address.split(':');
  env = await initializeTestEnvironment({projectId:'demo-clinic-branch-rules',firestore:{host,port:Number(port),rules:await readFile(new URL('../../firestore.rules',import.meta.url),'utf8')}});
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async context => {
    const s = context.firestore();
    await setDoc(doc(s,'clinics/main'),{name:'Maruti',active:true});
    await setDoc(doc(s,'clinics/b1'),{name:'Maruti Vesu',active:false,parent_clinic_id:'main'});
    await setDoc(doc(s,'clinics/other'),{name:'Shiv',active:true});
    await setDoc(doc(s,'users/admin'),{role:'clinic_admin',status:'approved',clinic_ids:['main'],clinic_roles:{main:'clinic_admin'}});
    await setDoc(doc(s,'users/doc'),{role:'doctor',status:'approved',clinic_ids:['main'],clinic_roles:{main:'doctor'}});
    await setDoc(doc(s,'users/badmin'),{role:'clinic_admin',status:'approved',clinic_ids:['b1'],clinic_roles:{b1:'clinic_admin'}});
  });
});
after(async () => env?.cleanup());
const as = uid => env.authenticatedContext(uid).firestore();

test('main clinic admins list their branches, archived ones too', async () => {
  await assertSucceeds(getDocs(query(collection(as('admin'),'clinics'),where('parent_clinic_id','==','main'))));
  await assertSucceeds(getDoc(doc(as('admin'),'clinics/b1')));
  await assertFails(getDocs(query(collection(as('doc'),'clinics'),where('parent_clinic_id','==','main'))));
  await assertFails(getDoc(doc(as('admin'),'clinics/other')));
});

test('nobody in a clinic can create a branch or move it to another clinic', async () => {
  await assertFails(setDoc(doc(as('admin'),'clinics/b2'),{name:'Sneaky',parent_clinic_id:'main',active:true}));
  await assertFails(updateDoc(doc(as('admin'),'clinics/main'),{parent_clinic_id:'other'}));
  await assertFails(updateDoc(doc(as('admin'),'clinics/b1'),{active:true}));
});
