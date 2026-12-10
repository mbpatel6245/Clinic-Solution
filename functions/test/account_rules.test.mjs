import {readFile} from 'node:fs/promises';
import {before, after, test} from 'node:test';
import {initializeTestEnvironment, assertFails, assertSucceeds} from '@firebase/rules-unit-testing';
import {doc, getDoc, setDoc} from 'firebase/firestore';

let env;
before(async () => {
  const address = process.env.FIRESTORE_EMULATOR_HOST;
  if (!address) throw new Error('Run with the Firestore emulator; production tests are forbidden.');
  const [host, port] = address.split(':');
  env = await initializeTestEnvironment({projectId:'demo-clinic-account-rules',firestore:{host,port:Number(port),rules:await readFile(new URL('../../firestore.rules',import.meta.url),'utf8')}});
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async context => {
    const s = context.firestore();
    await setDoc(doc(s,'users/u1'),{role:'patient',status:'approved'});
    await setDoc(doc(s,'users/u2'),{role:'patient',status:'approved'});
    await setDoc(doc(s,'account_deletion_requests/u1'),{status:'pending'});
  });
});
after(async () => env?.cleanup());

test('people see only their own deletion request and nobody writes one directly',async()=>{
  const me = env.authenticatedContext('u1').firestore();
  await assertSucceeds(getDoc(doc(me,'account_deletion_requests/u1')));
  await assertFails(getDoc(doc(env.authenticatedContext('u2').firestore(),'account_deletion_requests/u1')));
  await assertFails(setDoc(doc(me,'account_deletion_requests/u1'),{status:'done'}));
  await assertFails(setDoc(doc(env.authenticatedContext('u2').firestore(),'account_deletion_requests/u2'),{status:'pending'}));
});
