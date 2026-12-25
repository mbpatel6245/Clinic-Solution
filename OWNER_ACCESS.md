# Product Owner access and account approval

## Recovery after deleting Firestore profiles
Deleting Firestore does not delete Firebase Authentication users. Do not re-register an existing sign-in account or make the first new registrant an owner.

A trusted Firebase project administrator must locate the intended account in Authentication, copy its UID, and recreate or update `users/{UID}` with `role: platform_owner`, `status: approved`, its existing Auth email and `email_normalized`. A new profile also needs `name`, `phone`, empty `clinic_ids`, `clinic_roles` and `clinic_role_lists`, empty `active_clinic_id`, and timestamp fields `createdAt`/`updated_at`. Preserve clinic memberships if the profile already exists. Use privileged Firebase administration; normal users must never be able to promote themselves through public registration.

Sign out and sign back in after restoring the profile. Product Owner opens the All clinics platform workspace: Overview, Clinics, Accounts, Plans & income, Paid services, Activity log and All data. Choose **Open workspace** on a clinic to work inside it, and the back button to return. Every opening is logged. See section 17 of `docs/release/deploy-checklist.md`.

## Approve new clinics
A clinic that registers itself waits on top of **All clinics > Clinics**, under **Waiting for approval**. **Approve** creates the clinic, gives the person access and emails them. **Reject** removes the registration.

Staff invited by a clinic admin need no approval: they get in when they accept the invitation. Patients who register get in straight away.

## Email verification
Owner approval and email verification are different. Firebase Authentication owns `emailVerified`; it is completed by the recipient redeeming the valid email link. Do not treat a clinic notification failure or an owner approval as proof that an email is verified. Check the Auth user in Firebase Console when diagnosing verification issues.

Clinic notification failures do not revoke an existing verified email or an approved account. See MESSAGING_CONFIGURATION.md for how emails are sent and section 21 of the deploy checklist if one does not arrive.
