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
    await setDoc(doc(store, 'clinics/default-clinic'), {active: true, operational_v2: false});
    await setDoc(doc(store, 'users/member'), {role: 'receptionist', status: 'approved', clinic_ids: ['default-clinic']});
    // A clinic with no flags uses the Figma flows: bookings go through the server.
    await setDoc(doc(store, 'clinics/figma'), {active: true});
    await setDoc(doc(store, 'users/figma-staff'), {role: 'receptionist', status: 'approved', clinic_ids: ['figma']});
    await setDoc(doc(store, 'users/figma-patient'), {role: 'patient', status: 'approved', clinic_ids: ['figma']});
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

test('clinics without flags use the new flows; patients may still request a visit', async () => {
  const staff = env.authenticatedContext('figma-staff').firestore();
  await assertFails(setDoc(doc(staff, 'clinics/figma/appointments/direct'), booking('figma-staff')));
  const patient = env.authenticatedContext('figma-patient').firestore();
  const own = {...booking('figma-patient'), patient_id: 'figma-patient'};
  await assertSucceeds(setDoc(doc(patient, 'clinics/figma/appointments/mine'), own));
  await assertFails(setDoc(doc(patient, 'clinics/figma/appointments/doctor'), {...own, practitioner_id: 'doc'}));
  await assertFails(setDoc(doc(patient, 'clinics/figma/appointments/other'), {...own, patient_id: 'someone'}));
  await assertFails(setDoc(doc(patient, 'clinics/figma/appointments/confirmed'), {...own, status: 'confirmed'}));
});

test('rate-limit counters are private to the server', async () => {
  const member = env.authenticatedContext('member').firestore();
  await assertFails(getDoc(doc(member, 'public_booking_limits/any')));
  await assertFails(setDoc(doc(member, 'public_booking_limits/any'), {count: 0}));
});
