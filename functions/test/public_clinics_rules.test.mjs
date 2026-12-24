import {readFile} from 'node:fs/promises';
import {before, after, test} from 'node:test';
import {initializeTestEnvironment, assertFails, assertSucceeds} from '@firebase/rules-unit-testing';
import {doc, getDoc, getDocs, collection, query, where, setDoc} from 'firebase/firestore';

let env;
before(async () => {
  const address = process.env.FIRESTORE_EMULATOR_HOST;
  if (!address) throw new Error('Run with the Firestore emulator; production tests are forbidden.');
  const [host, port] = address.split(':');
  env = await initializeTestEnvironment({projectId:'demo-clinic-public-rules',firestore:{host,port:Number(port),rules:await readFile(new URL('../../firestore.rules',import.meta.url),'utf8')}});
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async context => {
    const store = context.firestore();
    await setDoc(doc(store,'public_clinics/live'),{published:true,code:'maruti',name:'Maruti Clinic'});
    await setDoc(doc(store,'public_clinics/draft'),{published:false,code:'draft',name:'Draft Clinic'});
    await setDoc(doc(store,'users/admin'),{role:'clinic_admin',status:'approved',clinic_ids:['live'],clinic_roles:{live:'clinic_admin'}});
  });
});
after(async () => env?.cleanup());

test('visitors read published pages only',async()=>{
  const visitor=env.unauthenticatedContext().firestore();
  await assertSucceeds(getDoc(doc(visitor,'public_clinics/live')));
  await assertFails(getDoc(doc(visitor,'public_clinics/draft')));
  await assertSucceeds(getDocs(query(collection(visitor,'public_clinics'),where('published','==',true))));
  await assertSucceeds(getDocs(query(collection(visitor,'public_clinics'),where('published','==',true),where('code','==','maruti'))));
  await assertSucceeds(getDocs(query(collection(visitor,'public_clinics'),where('published','==',true),where('previous_codes','array-contains','maruti-old'))));
  await assertFails(getDocs(collection(visitor,'public_clinics')));
});
test('nobody writes pages directly, not even administrators',async()=>{
  const admin=env.authenticatedContext('admin').firestore();
  await assertFails(setDoc(doc(admin,'public_clinics/live'),{published:true,code:'maruti',name:'Changed'}));
  await assertFails(setDoc(doc(env.unauthenticatedContext().firestore(),'public_clinics/new'),{published:true}));
});
