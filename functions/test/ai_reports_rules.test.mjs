import {readFile} from 'node:fs/promises';
import {before, after, test} from 'node:test';
import {initializeTestEnvironment, assertFails} from '@firebase/rules-unit-testing';
import {addDoc, collection, doc, getDoc, getDocs, setDoc} from 'firebase/firestore';

let env;
before(async () => {
  const address = process.env.FIRESTORE_EMULATOR_HOST;
  if (!address) throw new Error('Run with the Firestore emulator; production tests are forbidden.');
  const [host, port] = address.split(':');
  env = await initializeTestEnvironment({projectId:'demo-ai-report-rules',firestore:{host,port:Number(port),rules:await readFile(new URL('../../firestore.rules',import.meta.url),'utf8')}});
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async context => {
    const s = context.firestore();
    await setDoc(doc(s,'users/owner'),{role:'platform_owner',status:'approved'});
    await setDoc(doc(s,'users/doc'),{role:'doctor',status:'approved',clinic_ids:['c1']});
    await setDoc(doc(s,'ai_output_reports/r1'),{clinic_id:'c1',task:'lab_text',reason:'incorrect',reported_by:'doc'});
  });
});
after(async () => env?.cleanup());
const as = uid => env.authenticatedContext(uid).firestore();

test('AI output reports are written by the server only and never read by clients', async () => {
  for (const uid of ['doc', 'owner']) {
    await assertFails(getDoc(doc(as(uid),'ai_output_reports/r1')));
    await assertFails(getDocs(collection(as(uid),'ai_output_reports')));
    await assertFails(addDoc(collection(as(uid),'ai_output_reports'),{clinic_id:'c1',task:'lab_text',reason:'other'}));
    await assertFails(setDoc(doc(as(uid),'ai_output_report_limits/x'),{count:0}));
  }
});
