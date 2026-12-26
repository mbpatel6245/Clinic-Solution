import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design/app_theme.dart';
import '../../../ui/widgets/app_design.dart';
import '../../public_site/presentation/system_pages.dart';
import 'email_action_screen.dart';

/// The company that provides Uvilo.
const companyLegalName = 'ORBYTEZA TECH LLP';

/// Where people send privacy questions, grievances and deletion requests.
/// Override with `--dart-define=PRIVACY_CONTACT_EMAIL=...`.
const privacyContactEmail = String.fromEnvironment(
  'PRIVACY_CONTACT_EMAIL',
  defaultValue: 'inquiry@orbyteza.com',
);

/// Date shown at the top of each legal page.
const legalUpdated = '25 December 2026';

typedef LegalSection = (String, String);

/// Privacy policy, written for India's Digital Personal Data Protection Act,
/// 2023 and the IT Act, 2000. English for now; have it reviewed by the
/// company's legal adviser before release.
const privacySections = <LegalSection>[
  (
    'Who we are',
    'Uvilo is clinic management software provided by $companyLegalName '
        '("Orbyteza", "we"). Clinics use Uvilo to run appointments, patient '
        'records, prescriptions, billing and patient communication. This '
        'policy explains what personal data Uvilo handles and how.',
  ),
  (
    'Our role',
    'For patient and clinical records, the clinic decides what is recorded '
        'and why. The clinic is the Data Fiduciary and Orbyteza processes the '
        'data on the clinic\'s behalf as its Data Processor. For clinic owners '
        'and staff accounts, subscriptions and support, Orbyteza is the Data '
        'Fiduciary.',
  ),
  (
    'What we collect',
    'Account details: name, email, phone number, role and the clinic you '
        'belong to. Clinic records entered by clinic staff: patient '
        'demographics, appointments, visit notes, diagnoses, prescriptions, '
        'lab results, vaccinations, treatment plans and bills. Patient portal '
        'messages, change requests and contact preferences. Subscription and '
        'payment status from Razorpay. Technical data needed for security: '
        'sign-in times, device type and audit logs of changes. If you allow '
        'app notifications, a notification token for your device. Card, UPI '
        'and bank details are entered on Razorpay\'s page and never reach '
        'Uvilo. The camera and microphone are used only during a video '
        'consultation you join; calls are not recorded by Uvilo.',
  ),
  (
    'Crash reports and usage counts',
    'The Android and iPhone apps send Google Firebase a report when the app '
        'fails, and count which pages are opened, so that we can fix problems '
        'and improve the app. These contain the kind of error and where in '
        'the app it happened, the name of the page (such as "Appointments"), '
        'the device model, system and app version, a random number for the '
        'installed app and an approximate location (such as the city) that '
        'Google works out from the internet address. We do not add your name, '
        'contact details, account, clinic or anything from a medical record, '
        'and the advertising ID is not used. The website and the desktop apps '
        'do not send these.',
  ),
  (
    'Why we use it',
    'To provide the service the clinic signed up for: booking, care records, '
        'reminders the patient agreed to, billing, support, keeping accounts '
        'secure and meeting legal duties. We do not sell personal data and we '
        'do not use it for advertising. The app has no advertising.',
  ),
  (
    'Consent',
    'Clinics collect patient consent at registration and record which '
        'messages a patient agreed to receive. A patient can withdraw consent '
        'for reminders at any time from the patient portal or by asking the '
        'clinic. Withdrawing consent does not affect care already given or '
        'records the law requires the clinic to keep.',
  ),
  (
    'Where it is stored',
    'In Google Cloud (Firebase Cloud Firestore and Cloud Functions) in the '
        'asia-south1 (Mumbai, India) region. Data is encrypted in transit and '
        'at rest. If a clinic turns on AI assistance, Google may process the '
        'text or lab report a doctor sends outside India, because the AI '
        'service runs worldwide. So that work can go on without internet, '
        'browsers and the apps keep a copy of recently used records on the '
        'device. The Linux app encrypts its copy. On other devices the copy '
        'is protected by the device\'s own screen lock and storage '
        'encryption, so keep both turned on. Bookings saved to be sent later '
        'are encrypted on every device.',
  ),
  (
    'Who we share it with',
    'Only the service providers that run Uvilo, under contracts that limit '
        'their use of the data: Google Cloud and Firebase for storage and '
        'sign-in; Razorpay for payments; the SMS, WhatsApp or email provider '
        'a clinic turns on for reminders (such as MSG91); Google Firebase '
        'Cloud Messaging for app notifications, delivered on Apple devices '
        'by Apple; Google Firebase Crashlytics and Google Analytics for the '
        'crash reports and usage counts described above; 100ms for video '
        'visits; and, only if a '
        'clinic turns on AI assistance, Google Vertex AI for the text or lab '
        'report a doctor chooses to send, which is processed to prepare a '
        'draft, not kept by Uvilo, and checked by the doctor before anything '
        'is saved. We disclose '
        'data to authorities only when Indian law requires it.',
  ),
  (
    'Who can see what',
    'Clinic staff see only what their role needs. Reception does not see '
        'clinical messages. Patients see only what the clinic releases to '
        'them. Every change to clinical records is logged. Orbyteza staff '
        'access clinic data only to give support the clinic asked for, and '
        'each time they open a clinic, that is logged too.',
  ),
  (
    'How long we keep it',
    'Clinic records are kept while the clinic uses Uvilo and for as long as '
        'medical record laws require the clinic to keep them. When a clinic '
        'leaves, it can export its data, after which we delete it within 90 '
        'days unless the law requires us to keep it. Security logs are kept '
        'for up to one year.',
  ),
  (
    'Your rights',
    'You may ask to access a summary of your personal data, correct or '
        'complete it, erase it where the law allows, withdraw consent, and '
        'name someone to act for you if you are unable to. Patients should '
        'first contact their clinic, which controls their records. You can '
        'also correct contact details, change reminder choices, sign out on '
        'all devices and ask to delete your account from "Sign-in and '
        'security". We reply within 30 days.',
  ),
  (
    'Children',
    'Records of children are created and managed by the clinic with a '
        'parent or guardian, who gives consent for the child. Uvilo does not '
        'track or target children.',
  ),
  (
    'Security incidents',
    'If a breach affects personal data, we inform the affected clinics and, '
        'as the law requires, the Data Protection Board of India and the '
        'people affected, with what happened and what to do.',
  ),
  (
    'Grievance officer',
    'Write to the Grievance Officer, $companyLegalName, at '
        '$privacyContactEmail. We acknowledge complaints within 48 hours and '
        'resolve them within 30 days. If you are not satisfied, you may '
        'approach the Data Protection Board of India.',
  ),
  (
    'Changes',
    'We will show the date of the latest version on this page and tell '
        'clinic owners in the app before a significant change takes effect.',
  ),
];

/// Terms of service between Orbyteza and the clinic that subscribes.
const termsSections = <LegalSection>[
  (
    'Agreement',
    'These terms are an agreement between $companyLegalName ("Orbyteza") and '
        'the clinic or person that creates a Uvilo workspace ("you"). By '
        'creating a workspace or using Uvilo you accept these terms and the '
        'privacy policy.',
  ),
  (
    'The service',
    'Uvilo provides clinic management software on web, Android, iOS, Windows, '
        'macOS and Linux: appointments and queues, patient records, '
        'prescriptions, treatment plans, billing, stock, patient portal and '
        'reminders. Features depend on your plan. We may improve or change '
        'features and will tell you before removing one you pay for.',
  ),
  (
    'Accounts',
    'You must give accurate details and keep passwords private. The clinic '
        'owner decides who joins the workspace and what role they have, and '
        'is responsible for what staff do in it. Tell us at once at '
        '$privacyContactEmail if you suspect misuse.',
  ),
  (
    'Clinical responsibility',
    'Uvilo is a record-keeping and workflow tool. It does not give medical '
        'advice. Diagnoses, prescriptions and treatment decisions are made '
        'by registered practitioners, who remain responsible for them. AI '
        'drafts, when turned on, are suggestions that a clinician must check '
        'before saving.',
  ),
  (
    'Your data',
    'Your clinic owns the records it enters. You give us permission to store '
        'and process them only to provide Uvilo. You are responsible for '
        'having a lawful basis, such as patient consent, for the records you '
        'keep, and for meeting medical record and prescription rules that '
        'apply to you. You can export your data at any time.',
  ),
  (
    'Plans and payment',
    'Free includes up to 100 clinical records a month, 1 doctor and 2 staff '
        'accounts. Paid plans (Solo, Clinic and Network) are billed monthly '
        'or yearly in advance through Razorpay. Prices are shown before GST, '
        'which is added at the applicable rate. If a payment fails, we retry '
        'and remind you. We give at least 30 days\' notice of any price '
        'change.',
  ),
  (
    'Acceptable use',
    'Do not use Uvilo to break the law, store records without a lawful '
        'basis, send unsolicited messages, try to access other clinics\' '
        'data, probe or overload the service, or copy or resell the software.',
  ),
  (
    'Availability and support',
    'We aim to keep Uvilo available at all times and plan maintenance '
        'outside clinic hours where we can. On the web, Android, iOS, macOS '
        'and Linux, much of the work continues without internet and syncs '
        'when the connection returns. Windows needs a connection. Support is '
        'by email at support@uvilo.in.',
  ),
  (
    'Ending the service',
    'You can cancel at any time; access continues until the end of the paid '
        'period. We may suspend a workspace that breaks these terms, after '
        'notice where possible. After the workspace closes you have 30 days '
        'to export your data, after which it is deleted as the privacy '
        'policy describes.',
  ),
  (
    'Liability',
    'Uvilo is provided with reasonable skill and care. To the extent the law '
        'allows, Orbyteza is not liable for indirect or consequential loss, '
        'and its total liability in any year is limited to the fees you paid '
        'in the 12 months before the claim.',
  ),
  (
    'Law and disputes',
    'These terms are governed by the laws of India. We will first try to '
        'settle a dispute by talking to you. Otherwise the courts with '
        'jurisdiction over the registered office of $companyLegalName decide '
        'it.',
  ),
];

/// Cancellation and refund policy, as payment gateways require.
const refundSections = <LegalSection>[
  (
    'Subscriptions',
    'You can cancel a Solo or Clinic plan at any time in Clinic settings, under '
        'Plan and payments. The plan stays active until the end of the period already paid for and '
        'is not renewed after that.',
  ),
  (
    'Refunds',
    'Monthly plans are not refunded for part of a month. Yearly plans can be '
        'cancelled within 7 days of the first payment for a full refund. '
        'After that, yearly plans are not refunded for the unused period. If '
        'you were charged twice or charged after cancelling, we refund the '
        'extra amount in full.',
  ),
  (
    'AI credit top-ups and video visit packs',
    'AI credit top-ups and video visit packs are not refunded once bought, '
        'used or not. They do not expire, so your clinic can use them at any '
        'time. If you were charged twice for one top-up or pack, we refund the '
        'extra amount in full.',
  ),
  (
    'How refunds are paid',
    'Approved refunds go back to the original payment method through '
        'Razorpay within 5 to 7 working days. Your bank may take longer to '
        'show it.',
  ),
  (
    'Clinic bills to patients',
    'Payments patients make to a clinic for consultations, video '
        'consultations, procedures or medicines are between the patient and '
        'the clinic. Ask the clinic for any refund of those payments.',
  ),
  (
    'Contact',
    'Write to $privacyContactEmail with your clinic name and payment '
        'reference. We reply within 2 working days.',
  ),
];

/// One legal page: privacy, terms or refunds.
class LegalScreen extends StatelessWidget {
  const LegalScreen({
    super.key,
    required this.titleKey,
    required this.sections,
  });
  final String titleKey;
  final List<LegalSection> sections;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return PublicShell(
      maxWidth: 820,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPageHeading(
            title: accountText(context, titleKey),
            introduction:
                'Uvilo by $companyLegalName · Last updated $legalUpdated',
          ),
          const SizedBox(height: AppSpacing.lg),
          Container(
            padding: const EdgeInsets.all(AppSpacing.lg),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: AppColors.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, (title, body)) in sections.indexed) ...[
                  if (i > 0) const Divider(height: AppSpacing.xl),
                  AppHeading(
                    level: 2,
                    child: Text(
                      title,
                      style: theme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  SelectionArea(child: Text(body, style: theme.bodyMedium)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Links to the three legal pages, for sign-in and account screens.
class LegalLinks extends StatelessWidget {
  const LegalLinks({super.key});

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    children: [
      for (final (path, key) in const [
        ('/privacy', 'privacyPolicy'),
        ('/terms', 'termsOfService'),
        ('/refunds', 'refundPolicy'),
        ('/delete-account', 'deleteAccountPage'),
      ])
        TextButton(
          onPressed: () => context.push(path),
          child: Text(accountText(context, key)),
        ),
    ],
  );
}

/// Public page for the Google Play "delete account" web link
/// (uvilo.in/delete-account). It works without the app.
const deleteAccountSections = <LegalSection>[
  (
    'Delete your account in the app',
    'Sign in to Uvilo in the app or at uvilo.in. Open My profile, '
        'choose "Sign-in and security", then "Delete my account". Enter your '
        'current password to confirm. You are signed out on every device '
        'straight away.',
  ),
  (
    'Delete your account without the app',
    'Email $privacyContactEmail from the email address on your Uvilo '
        'account with the subject "Delete my Uvilo account". If you signed '
        'up with a phone number, include it. We confirm the request is '
        'yours, reply within 7 days and finish within 30 days.',
  ),
  (
    'What we delete',
    'Your sign-in, name, email address, phone number, profile, contact '
        'preferences and access to every clinic. This happens within 30 '
        'days of your request.',
  ),
  (
    'What is kept, and for how long',
    'Medical records, prescriptions and bills that a clinic created for '
        'you belong to that clinic, which must keep them for as long as '
        'Indian medical record and tax laws require. Ask the clinic about '
        'those records. Security logs are kept for up to one year and then '
        'deleted.',
  ),
  (
    'Clinic owners',
    'Deleting your own account does not delete your clinic. To close a '
        'clinic and delete its data, email $privacyContactEmail from the '
        'clinic owner account. We help you export the clinic\'s data first '
        'and delete it within 90 days unless the law requires us to keep it.',
  ),
];

class DeleteAccountInfoScreen extends StatelessWidget {
  const DeleteAccountInfoScreen({super.key});
  @override
  Widget build(BuildContext context) => const LegalScreen(
    titleKey: 'deleteAccountPage',
    sections: deleteAccountSections,
  );
}

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});
  @override
  Widget build(BuildContext context) =>
      const LegalScreen(titleKey: 'privacyPolicy', sections: privacySections);
}

class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});
  @override
  Widget build(BuildContext context) =>
      const LegalScreen(titleKey: 'termsOfService', sections: termsSections);
}

class RefundScreen extends StatelessWidget {
  const RefundScreen({super.key});
  @override
  Widget build(BuildContext context) =>
      const LegalScreen(titleKey: 'refundPolicy', sections: refundSections);
}
