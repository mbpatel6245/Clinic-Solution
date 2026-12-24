import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/design/app_theme.dart';
import '../../../core/design/clinic_brand.dart';
import '../../../l10n/ui_text.dart';
import '../../../shared/presentation/adaptive_workspace.dart';
import '../../../ui/widgets/app_design.dart';
import '../../account/presentation/email_action_screen.dart';
import '../../account/presentation/privacy_screen.dart';

/// Figma public system pages: 53 contact and support, 56 page not found,
/// and the frame shared with 57 legal pages.

String systemText(BuildContext context, String key) =>
    context.tr('system', key);

BoxDecoration _panel({Color color = AppColors.surface}) => BoxDecoration(
  color: color,
  borderRadius: BorderRadius.circular(AppRadius.lg),
  border: Border.all(color: AppColors.line),
);

/// Brand bar, centred content and the legal footer.
class PublicShell extends StatelessWidget {
  const PublicShell({super.key, required this.child, this.maxWidth = 1100});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final narrow = MediaQuery.sizeOf(context).width < 600;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: AppColors.line)),
              ),
              child: Row(
                children: [
                  if (GoRouter.maybeOf(context)?.canPop() ?? false)
                    IconButton(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).backButtonTooltip,
                      onPressed: () => context.pop(),
                      icon: const Icon(Icons.arrow_back),
                    ),
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: InkWell(
                        onTap: () => context.go('/find'),
                        child: const UviloIdentity(),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  if (!narrow) ...[
                    TextButton(
                      onPressed: () => context.go('/about'),
                      child: Text(brandText(context, 'aboutSupport')),
                    ),
                    TextButton(
                      onPressed: () => context.go('/find'),
                      child: Text(systemText(context, 'findDoctor')),
                    ),
                  ],
                  const SizedBox(width: AppSpacing.xs),
                  OutlinedButton(
                    onPressed: () => context.go('/login'),
                    child: Text(systemText(context, 'signIn')),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxWidth),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        child,
                        const SizedBox(height: AppSpacing.xl),
                        Wrap(
                          spacing: AppSpacing.sm,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            for (final (path, label) in [
                              (
                                '/privacy',
                                accountText(context, 'privacyPolicy'),
                              ),
                              (
                                '/terms',
                                accountText(context, 'termsOfService'),
                              ),
                              (
                                '/refunds',
                                accountText(context, 'refundPolicy'),
                              ),
                              ('/contact', systemText(context, 'contact')),
                              ('/about', brandText(context, 'aboutSupport')),
                            ])
                              TextButton(
                                style: TextButton.styleFrom(
                                  foregroundColor: AppColors.inkMuted,
                                  textStyle: text.bodySmall,
                                ),
                                onPressed: () => context.go(path),
                                child: Text(label),
                              ),
                            const OrbytezaByline(
                              fontSize: AppFontSize.label,
                              prefixKey: 'uviloBy',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.title,
    required this.body,
    this.action,
    this.color = AppColors.surface,
  });
  final String title, body;
  final Widget? action;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: _panel(color: color),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(body, style: text.bodySmall),
          if (action != null) ...[
            const SizedBox(height: AppSpacing.sm),
            action!,
          ],
        ],
      ),
    );
  }
}

/// Figma 56 "Page not found".
class NotFoundScreen extends StatelessWidget {
  const NotFoundScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    String t(String key) => systemText(context, key);
    final lead = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '404',
          style: text.displayLarge?.copyWith(
            fontSize: AppFontSize.display * 3,
            color: AppColors.primary,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppHeading(
          level: 1,
          child: Text(
            t('notFoundLead'),
            style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(t('notFoundBody'), style: text.bodySmall),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            OutlinedButton(
              onPressed: () => context.go('/find'),
              child: Text(t('findDoctor')),
            ),
            FilledButton(
              onPressed: () => context.go('/login'),
              child: Text(t('goHome')),
            ),
          ],
        ),
      ],
    );
    final cards = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _InfoCard(
          title: t('lookingForCare'),
          body: t('lookingForCareBody'),
          action: FilledButton(
            onPressed: () => context.go('/find'),
            child: Text(t('findDoctor')),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        ResponsiveGrid(
          minimumItemWidth: 240,
          children: [
            _InfoCard(
              title: t('yourWorkspace'),
              body: t('yourWorkspaceBody'),
              action: OutlinedButton(
                onPressed: () => context.go('/login'),
                child: Text(t('signIn')),
              ),
            ),
            _InfoCard(
              title: t('needHand'),
              body: t('needHandBody'),
              action: OutlinedButton(
                onPressed: () => context.go('/contact'),
                child: Text(t('contact')),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _InfoCard(
          title: t('privateStaysPrivate'),
          body: t('privateStaysPrivateBody'),
          color: AppColors.soft,
        ),
      ],
    );
    return PublicShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPageHeading(
            title: t('notFoundTitle'),
            introduction: t('notFoundIntro'),
          ),
          const SizedBox(height: AppSpacing.lg),
          LayoutBuilder(
            builder: (context, c) => c.maxWidth < 800
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      lead,
                      const SizedBox(height: AppSpacing.lg),
                      cards,
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: lead),
                      const SizedBox(width: AppSpacing.lg),
                      Expanded(flex: 2, child: cards),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

/// Figma 54 "Session expired". Shown when an account is signed out without
/// asking (signed out everywhere, disabled, or its sign-in could not be
/// renewed). It shows no patient or clinic data, and the address alone
/// grants nothing: every route checks sign-in again.
class SessionExpiredScreen extends StatelessWidget {
  const SessionExpiredScreen({super.key, this.onLeave});

  /// Clears the expired flag before moving on.
  final VoidCallback? onLeave;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    String t(String key) => systemText(context, key);
    void go(String path) {
      onLeave?.call();
      context.go(path);
    }

    final lead = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            color: AppColors.soft,
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          child: const Icon(Icons.lock_outline, color: AppColors.primary),
        ),
        const SizedBox(height: AppSpacing.lg),
        AppHeading(
          level: 1,
          child: Text(
            t('expiredLead'),
            style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(t('expiredLeadBody'), style: text.bodySmall),
        const SizedBox(height: AppSpacing.md),
        _InfoCard(
          title: t('expiredDraft'),
          body: t('expiredDraftBody'),
          color: AppColors.soft,
        ),
        const SizedBox(height: AppSpacing.sm),
        _InfoCard(
          title: t('expiredShared'),
          body: t('expiredSharedBody'),
          color: AppColors.soft,
        ),
      ],
    );
    final cards = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _InfoCard(
          title: t('expiredWork'),
          body: t('expiredWorkBody'),
          action: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              OutlinedButton(
                onPressed: () => go('/forgot'),
                child: Text(t('expiredRecover')),
              ),
              FilledButton(
                key: const ValueKey('expired-work-sign-in'),
                onPressed: () => go('/login'),
                child: Text(t('expiredWorkSignIn')),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        _InfoCard(
          title: t('expiredPatient'),
          body: t('expiredPatientBody'),
          action: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              OutlinedButton(
                onPressed: () => go('/find'),
                child: Text(t('expiredContactClinic')),
              ),
              FilledButton(
                onPressed: () => go('/login'),
                child: Text(t('expiredPatientSignIn')),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        _InfoCard(
          title: t('expiredFailed'),
          body: t('expiredFailedBody'),
          action: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              OutlinedButton(
                onPressed: () => go('/contact'),
                child: Text(t('expiredHelp')),
              ),
              FilledButton(
                onPressed: () => go('/login'),
                child: Text(t('expiredTryAgain')),
              ),
            ],
          ),
        ),
      ],
    );
    return PublicShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPageHeading(
            title: t('expiredTitle'),
            introduction: t('expiredIntro'),
          ),
          const SizedBox(height: AppSpacing.lg),
          LayoutBuilder(
            builder: (context, c) => c.maxWidth < 800
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      lead,
                      const SizedBox(height: AppSpacing.lg),
                      cards,
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: lead),
                      const SizedBox(width: AppSpacing.lg),
                      Expanded(child: cards),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

typedef MailOpener = Future<bool> Function(Uri uri);

Future<bool> _openMail(Uri uri) => launchUrl(uri);

/// Figma 53 "Contact, support and Network enquiry". The enquiry opens the
/// person's own email app addressed to Uvilo; nothing is stored here.
class ContactScreen extends StatefulWidget {
  const ContactScreen({super.key, this.opener = _openMail});
  final MailOpener opener;

  @override
  State<ContactScreen> createState() => _ContactScreenState();
}

class _ContactScreenState extends State<ContactScreen> {
  static const topics = ['topicSupport', 'topicNetwork', 'topicPrivacy'];
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _organisation = TextEditingController();
  final _message = TextEditingController();
  String _topic = topics.first;
  bool _confirmed = false;
  bool _opened = false;

  @override
  void dispose() {
    for (final c in [_name, _email, _organisation, _message]) {
      c.dispose();
    }
    super.dispose();
  }

  void _clear() {
    for (final c in [_name, _email, _organisation, _message]) {
      c.clear();
    }
    setState(() {
      _topic = topics.first;
      _confirmed = false;
      _opened = false;
    });
  }

  Future<void> _send() async {
    if (!_form.currentState!.validate()) return;
    if (!_confirmed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(systemText(context, 'confirmFirst'))),
      );
      return;
    }
    final topic = systemText(context, _topic);
    final body = [
      '${systemText(context, 'yourName')}: ${_name.text.trim()}',
      '${systemText(context, 'email')}: ${_email.text.trim()}',
      if (_organisation.text.trim().isNotEmpty)
        '${systemText(context, 'organisation')}: ${_organisation.text.trim()}',
      '',
      _message.text.trim(),
    ].join('\n');
    final recipient = _recipient;
    final uri = Uri(
      scheme: 'mailto',
      path: recipient,
      query: _encode({'subject': 'Uvilo: $topic', 'body': body}),
    );
    final ok = await widget.opener(uri);
    if (!mounted) return;
    setState(() => _opened = ok);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            systemText(context, 'noMailApp').replaceAll('{email}', recipient),
          ),
        ),
      );
    }
  }

  /// Product questions go to support; the rest to the business inbox.
  String get _recipient => switch (_topic) {
    'topicSupport' => ClinicBrand.supportEmail,
    'topicNetwork' => ClinicBrand.inquiryEmail,
    _ => privacyContactEmail,
  };

  static String _encode(Map<String, String> params) => params.entries
      .map(
        (e) => '${Uri.encodeComponent(e.key)}=${Uri.encodeComponent(e.value)}',
      )
      .join('&');

  @override
  Widget build(BuildContext context) {
    String t(String key) => systemText(context, key);
    final text = Theme.of(context).textTheme;
    String? required(String? v) =>
        (v ?? '').trim().isEmpty ? t('required') : null;
    final emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    final form = Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: _panel(),
      child: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppHeading(
              level: 2,
              child: Text(
                t('sendEnquiry'),
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<String>(
              initialValue: _topic,
              decoration: InputDecoration(labelText: t('topic')),
              items: [
                for (final k in topics)
                  DropdownMenuItem(value: k, child: Text(t(k))),
              ],
              onChanged: (v) => setState(() => _topic = v ?? _topic),
            ),
            const SizedBox(height: AppSpacing.sm),
            ResponsiveGrid(
              minimumItemWidth: 240,
              children: [
                TextFormField(
                  controller: _name,
                  decoration: InputDecoration(labelText: t('yourName')),
                  validator: required,
                ),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(labelText: t('email')),
                  validator: (v) => emailPattern.hasMatch((v ?? '').trim())
                      ? null
                      : t('validEmail'),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              controller: _organisation,
              decoration: InputDecoration(labelText: t('organisation')),
              validator: _topic == 'topicNetwork' ? required : null,
            ),
            const SizedBox(height: AppSpacing.sm),
            TextFormField(
              controller: _message,
              minLines: 4,
              maxLines: 8,
              maxLength: 2000,
              decoration: InputDecoration(
                labelText: t('message'),
                hintText: t('messageHint'),
                alignLabelWithHint: true,
              ),
              validator: required,
            ),
            Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.soft,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t('noRecordsTitle'),
                    style: text.labelLarge?.copyWith(color: AppColors.primary),
                  ),
                  Text(t('noRecordsBody'), style: text.bodySmall),
                ],
              ),
            ),
            Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                dense: true,
                value: _confirmed,
                onChanged: (v) => setState(() => _confirmed = v ?? false),
                title: Text(t('confirmReviewed'), style: text.bodySmall),
              ),
            ),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                OutlinedButton(onPressed: _clear, child: Text(t('clear'))),
                FilledButton(onPressed: _send, child: Text(t('openEmail'))),
              ],
            ),
            if (_opened) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(
                t('emailOpened'),
                style: text.bodySmall?.copyWith(color: AppColors.primary),
              ),
            ],
          ],
        ),
      ),
    );
    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: _panel(color: AppColors.soft),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppHeading(
                level: 2,
                child: Text(
                  t('howHelp'),
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              for (final (label, body) in const [
                ('topicSupport', 'supportBody'),
                ('topicNetwork', 'networkBody'),
                ('topicPrivacy', 'privacyBody'),
              ]) ...[
                const SizedBox(height: AppSpacing.sm),
                AppDetail(label: t(label), value: t(body)),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        _InfoCard(
          title: t('patientsTitle'),
          body: t('patientsBody'),
          action: OutlinedButton(
            onPressed: () => context.go('/find'),
            child: Text(t('findDoctor')),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: AppColors.danger.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(AppRadius.md),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t('emergencyTitle'),
                style: text.labelLarge?.copyWith(color: AppColors.danger),
              ),
              Text(t('emergencyBody'), style: text.bodySmall),
            ],
          ),
        ),
      ],
    );
    return PublicShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPageHeading(
            title: t('contactTitle'),
            introduction: t('contactIntro'),
          ),
          const SizedBox(height: AppSpacing.lg),
          LayoutBuilder(
            builder: (context, c) => c.maxWidth < 800
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      form,
                      const SizedBox(height: AppSpacing.md),
                      side,
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 320, child: side),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(child: form),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
