import {readFile} from 'node:fs/promises';
import {before, after, test} from 'node:test';
import {initializeTestEnvironment, assertFails, assertSucceeds} from '@firebase/rules-unit-testing';
import {doc, getDoc, setDoc, Timestamp} from 'firebase/firestore';

let env;
const booking = (createdBy) => ({
  patient_name: 'Synthetic', phone: '+919000000000', status: 'booked',
  scheduled_at: Timestamp.fromMillis(Date.now() + 86_400_000), created_by: createdBy,
});

before(async () => {
  const [host, port] = (process.env.FIRESTORE_EMULATOR_HOST ?? '127.0.0.1:8088').split(':');
  env = await initializeTestEnvironment({
    projectId: 'demo-public-booking',
    firestore: {host, port: Number(port), rules: await readFile(new URL('../../firestore.rules', import.meta.url), 'utf8')},
  });
  await env.withSecurityRulesDisabled(async (context) => {
    const store = context.firestore();
    await setDoc(doc(store, 'clinics/default-clinic'), {active: true});
    await setDoc(doc(store, 'users/member'), {role: 'receptionist', status: 'approved', clinic_ids: ['default-clinic']});
  });
});
after(() => env?.cleanup());

test('signed-out visitors can no longer write appointments directly', async () => {
  const visitor = env.unauthenticatedContext().firestore();
  await assertFails(setDoc(doc(visitor, 'clinics/default-clinic/appointments/spam'), booking('')));
  await assertFails(getDoc(doc(visitor, 'clinics/default-clinic/appointments/spam')));
});

test('clinic members still book for their clinic', async () => {
  const member = env.authenticatedContext('member').firestore();
  await assertSucceeds(setDoc(doc(member, 'clinics/default-clinic/appointments/ok'), booking('member')));
});

test('rate-limit counters are private to the server', async () => {
  const member = env.authenticatedContext('member').firestore();
  await assertFails(getDoc(doc(member, 'public_booking_limits/any')));
  await assertFails(setDoc(doc(member, 'public_booking_limits/any'), {count: 0}));
});
