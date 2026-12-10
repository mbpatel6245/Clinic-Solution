import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/design/app_theme.dart';
import 'email_action_screen.dart';

/// Where people send privacy questions and deletion requests. Set with
/// `--dart-define=PRIVACY_CONTACT_EMAIL=...`; the line is hidden until then.
const privacyContactEmail = String.fromEnvironment('PRIVACY_CONTACT_EMAIL');

/// Plain-language privacy notice. The text is English for now and must be
/// reviewed by the company's legal adviser before release.
const privacySections = <(String, String)>[
  (
    'Who we are',
    'Uvilo is clinic software provided by ORBYTEZA TECH LLP. Each clinic '
        'decides what it records about its patients and is responsible for '
        'those records. We store and process them for the clinic.',
  ),
  (
    'What is stored',
    'Account details: name, email, phone number and role. Clinic records '
        'entered by clinic staff: patient details, appointments, visit notes, '
        'prescriptions, lab results, vaccinations and bills. Patient portal '
        'messages, change requests and contact preferences. Payment status '
        'from Razorpay. Card, UPI and bank details are entered on Razorpay\'s '
        'page and never reach Uvilo.',
  ),
  (
    'How it is used',
    'Only to run the clinic: booking, care records, reminders the patient '
        'agreed to, billing and support. We do not sell data or use it for '
        'advertising. The app has no advertising or analytics trackers.',
  ),
  (
    'Where it is kept',
    'In Google Firebase (Cloud Firestore and Cloud Functions) in the '
        'asia-south1 (Mumbai) region. Data is encrypted in transit and at '
        'rest. On desktop computers, the offline copy is encrypted and tied to '
        'the signed-in person.',
  ),
  (
    'Who it is shared with',
    'Only the services that run Uvilo: Google Firebase for storage and '
        'sign-in, Razorpay for payments, and the SMS or email provider the '
        'clinic switches on for reminders. If a clinic turns on AI drafts, '
        'the text a doctor pastes is sent to Google Vertex AI (India region '
        'by default) to prepare a draft, which the doctor checks before '
        'saving.',
  ),
  (
    'Who can see what',
    'Clinic staff see only what their role needs: reception does not see '
        'clinical messages, and patients see only what the clinic releases '
        'to them. Every change to clinical records is logged.',
  ),
  (
    'Your choices',
    'You can see and correct your contact details, change which reminders '
        'you receive, sign out on all devices and ask to delete your account '
        'from "Sign-in and security". Deleting an account removes your '
        'sign-in and personal profile. Medical records a clinic must keep by '
        'law stay with that clinic for the period the law requires.',
  ),
  (
    'Children',
    'Records of children are created and managed by the clinic with a '
        'parent or guardian.',
  ),
];

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(accountText(context, 'privacyPolicy')),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/login'),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                for (final (title, body) in privacySections) ...[
                  Text(title, style: theme.titleMedium),
                  const SizedBox(height: AppSpacing.xs),
                  Text(body),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (privacyContactEmail.isNotEmpty)
                  SelectableText(
                    'Questions or requests: $privacyContactEmail',
                    style: theme.bodyLarge,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
