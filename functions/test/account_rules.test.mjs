import {readFile} from 'node:fs/promises';
import {before, after, test} from 'node:test';
import {initializeTestEnvironment, assertFails, assertSucceeds} from '@firebase/rules-unit-testing';
import {arrayRemove, collection, deleteField, doc, getDoc, getDocs, query, serverTimestamp, setDoc, updateDoc, where} from 'firebase/firestore';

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

test('a clinic admin manages colleagues of the open clinic only',async()=>{
  await env.withSecurityRulesDisabled(async context=>{
    const s=context.firestore();
    for(const id of ['here','there'])await setDoc(doc(s,`clinics/${id}`),{active:true});
    // Runs "here", and is only a doctor "there".
    await setDoc(doc(s,'users/both'),{role:'clinic_admin',status:'approved',active_clinic_id:'here',clinic_ids:['here','there'],clinic_roles:{here:'clinic_admin',there:'doctor'},clinic_role_lists:{here:['clinic_admin'],there:['doctor']}});
    await setDoc(doc(s,'users/mate'),{name:'Mate',email:'mate@example.test',role:'doctor',status:'approved',active_clinic_id:'here',clinic_ids:['here','there'],clinic_roles:{here:'doctor',there:'nurse'},clinic_role_lists:{here:['doctor'],there:['nurse']}});
    await setDoc(doc(s,'users/stopped'),{name:'Stopped',role:'doctor',status:'suspended',active_clinic_id:'here',clinic_ids:['here'],clinic_roles:{here:'doctor'},clinic_role_lists:{here:['doctor']}});
    await setDoc(doc(s,'users/far'),{name:'Far',role:'doctor',status:'approved',active_clinic_id:'there',clinic_ids:['there'],clinic_roles:{there:'doctor'}});
  });
  const admin=env.authenticatedContext('both').firestore(),at=()=>({updated_at:serverTimestamp()});
  const change=(id,data)=>updateDoc(doc(admin,`users/${id}`),{...data,...at()});
  // No promotion in the other clinic, for themselves or anybody else.
  await assertFails(change('both',{'clinic_roles.there':'clinic_admin','clinic_role_lists.there':['clinic_admin']}));
  await assertFails(change('mate',{'clinic_roles.there':'clinic_admin'}));
  await assertFails(change('mate',{clinic_ids:arrayRemove('there')}));
  await assertFails(change('far',{'clinic_roles.there':'nurse'}));
  await assertFails(getDoc(doc(admin,'users/far')));
  await assertFails(getDocs(query(collection(admin,'users'),where('clinic_ids','array-contains','there'))));
  await assertSucceeds(getDocs(query(collection(admin,'users'),where('clinic_ids','array-contains','here'))));
  // The platform owner's suspension and the sign-in email stay as they are.
  await assertFails(change('stopped',{status:'approved'}));
  await assertFails(change('mate',{email:'other@example.test'}));
  await assertFails(change('mate',{role:'platform_owner'}));
  await assertFails(change('mate',{active_clinic_id:'there'}));
  // What the Team page does.
  await assertSucceeds(change('mate',{'clinic_roles.here':'nurse','clinic_role_lists.here':['nurse']}));
  await assertSucceeds(change('mate',{name:'New name',phone:'+919000000000'}));
  await assertSucceeds(change('mate',{clinic_ids:arrayRemove('here'),'clinic_roles.here':deleteField(),'clinic_role_lists.here':deleteField(),active_clinic_id:'there'}));
  await assertFails(change('mate',{name:'Too late'}));
});

test('an audit entry names its real author and time',async()=>{
  await env.withSecurityRulesDisabled(async context=>{
    const s=context.firestore();
    await setDoc(doc(s,'clinics/log'),{active:true});
    await setDoc(doc(s,'users/writer'),{role:'receptionist',status:'approved',active_clinic_id:'log',clinic_ids:['log']});
  });
  const s=env.authenticatedContext('writer').firestore(),entry={action:'reminder.saved',record_id:'r1',actor_id:'writer',created_at:serverTimestamp()};
  const add=(id,data)=>setDoc(doc(s,`clinics/log/audit_logs/${id}`),data);
  await assertSucceeds(add('ok',entry));
  await assertSucceeds(add('review',{action:'patient_contact_review',patient_id:'p',actor_id:'writer',reason:'New number',before:{phone:'1'},after:{phone:'2'},created_at:serverTimestamp()}));
  await assertFails(add('forged',{...entry,actor_id:'doctor'}));
  await assertFails(add('old',{...entry,created_at:new Date('2020-01-01')}));
  await assertFails(add('extra',{...entry,note:'x'}));
  await assertFails(updateDoc(doc(s,'clinics/log/audit_logs/ok'),{action:'changed'}));
});
