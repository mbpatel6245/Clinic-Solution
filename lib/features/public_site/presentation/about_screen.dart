import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/design/app_theme.dart';
import '../../../core/design/clinic_brand.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../../account/presentation/privacy_screen.dart';
import 'system_pages.dart';

String aboutText(BuildContext context, String key) => context.tr('about', key);

Future<bool> _launch(Uri uri) => launchUrl(uri);

/// About Orbyteza Tech LLP and how to reach Uvilo support. Public, so
/// signed-in staff, patients and visitors all reach it from the footer.
class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key, this.opener = _launch});
  final MailOpener opener;

  @override
  Widget build(BuildContext context) {
    String t(String key) => aboutText(context, key);
    final text = Theme.of(context).textTheme;
    return PublicShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Hero(),
          const SizedBox(height: AppSpacing.lg),
          _Section(
            title: t('companyTitle'),
            child: Text(
              t('companyBody'),
              style: text.bodyMedium?.copyWith(
                color: AppColors.ink,
                height: 1.6,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          ResponsiveGrid(
            minimumItemWidth: 240,
            children: [
              for (final (icon, key) in const [
                (Icons.lock_outline, 'private'),
                (Icons.devices_outlined, 'devices'),
                (Icons.translate_outlined, 'languages'),
              ])
                _ValueTile(
                  icon: icon,
                  title: t('${key}Title'),
                  body: t('${key}Body'),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xl),
          AppHeading(
            level: 2,
            child: Text(
              t('supportTitle'),
              style: const TextStyle(
                color: AppColors.ink,
                fontSize: AppFontSize.pageCompact,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            t('supportIntro'),
            style: text.bodySmall?.copyWith(color: AppColors.inkMuted),
          ),
          const SizedBox(height: AppSpacing.md),
          ResponsiveGrid(
            minimumItemWidth: 260,
            children: [
              _ContactCard(
                icon: Icons.support_agent_outlined,
                title: t('productSupport'),
                body: t('productSupportBody'),
                email: ClinicBrand.supportEmail,
                subject: 'Uvilo support',
                opener: opener,
                highlight: true,
              ),
              _ContactCard(
                icon: Icons.handshake_outlined,
                title: t('business'),
                body: t('businessBody'),
                email: ClinicBrand.inquiryEmail,
                subject: 'Uvilo enquiry',
                opener: opener,
              ),
              _ContactCard(
                icon: Icons.privacy_tip_outlined,
                title: t('privacyGrievance'),
                body: t('privacyGrievanceBody'),
                email: privacyContactEmail,
                subject: 'Uvilo privacy',
                opener: opener,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.soft,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Wrap(
              spacing: AppSpacing.md,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        systemText(context, 'patientsTitle'),
                        style: text.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        systemText(context, 'patientsBody'),
                        style: text.bodySmall,
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => context.go('/contact'),
                  icon: const Icon(Icons.edit_note_outlined, size: 18),
                  label: Text(t('writeToUs')),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),
          _Section(
            title: t('detailsTitle'),
            child: ResponsiveGrid(
              minimumItemWidth: 200,
              children: [
                AppDetail(label: t('company'), value: ClinicBrand.legalName),
                AppDetail(label: t('product'), value: ClinicBrand.name),
                AppDetail(label: t('webApp'), value: ClinicBrand.webApp),
                AppDetail(
                  label: t('supportEmail'),
                  value: ClinicBrand.supportEmail,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => showLicensePage(
                context: context,
                applicationName: ClinicBrand.name,
                applicationLegalese: ClinicBrand.copyright,
              ),
              icon: const Icon(Icons.description_outlined, size: 18),
              label: Text(t('licences')),
            ),
          ),
        ],
      ),
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) {
    String t(String key) => aboutText(context, key);
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.compact;
    final mark = Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: ClinicLogo(size: compact ? 48 : 72, inverse: true),
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          t('eyebrow').toUpperCase(),
          style: const TextStyle(
            color: Colors.white,
            fontSize: AppFontSize.caption,
            letterSpacing: 1.2,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          ClinicBrand.company,
          style: TextStyle(
            color: Colors.white,
            fontSize: compact ? AppFontSize.headline : AppFontSize.display,
            height: 1.15,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          t('maker'),
          style: TextStyle(
            color: Colors.white,
            fontSize: compact ? AppFontSize.title : AppFontSize.titleLarge,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Text(
            t('tagline'),
            style: const TextStyle(
              color: Colors.white,
              fontSize: AppFontSize.bodyLarge,
              height: 1.6,
            ),
          ),
        ),
      ],
    );
    return Container(
      padding: EdgeInsets.all(compact ? AppSpacing.lg : 40),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primaryDark, AppColors.primary],
        ),
      ),
      child: compact
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                mark,
                const SizedBox(height: AppSpacing.md),
                words,
              ],
            )
          : Row(
              children: [
                mark,
                const SizedBox(width: AppSpacing.lg),
                Expanded(child: words),
              ],
            ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppSpacing.lg),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      border: Border.all(color: AppColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppHeading(
          level: 2,
          child: Text(
            title,
            style: const TextStyle(
              color: AppColors.ink,
              fontSize: AppFontSize.titleLarge,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        child,
      ],
    ),
  );
}

class _ValueTile extends StatelessWidget {
  const _ValueTile({
    required this.icon,
    required this.title,
    required this.body,
  });
  final IconData icon;
  final String title, body;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 150),
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      border: Border.all(color: AppColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: AppColors.soft,
          child: Icon(icon, size: 18, color: AppColors.primary),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          title,
          style: const TextStyle(
            color: AppColors.ink,
            fontSize: AppFontSize.bodyLarge,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          body,
          style: const TextStyle(
            color: AppColors.inkMuted,
            fontSize: AppFontSize.label,
            height: 1.5,
          ),
        ),
      ],
    ),
  );
}

class _ContactCard extends StatelessWidget {
  const _ContactCard({
    required this.icon,
    required this.title,
    required this.body,
    required this.email,
    required this.subject,
    required this.opener,
    this.highlight = false,
  });
  final IconData icon;
  final String title, body, email, subject;
  final MailOpener opener;
  final bool highlight;

  Future<void> _mail(BuildContext context) async {
    final uri = Uri(
      scheme: 'mailto',
      path: email,
      query: 'subject=${Uri.encodeComponent(subject)}',
    );
    final ok = await opener(uri);
    if (ok || !context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          systemText(context, 'noMailApp').replaceAll('{email}', email),
        ),
      ),
    );
  }

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: email));
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(aboutText(context, 'copied'))));
  }

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 210),
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: BoxDecoration(
      color: highlight ? AppColors.navigation : AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      border: Border.all(
        color: highlight ? AppColors.primary : AppColors.line,
        width: highlight ? 1.5 : 1,
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, color: AppColors.primary),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: AppHeading(
                level: 3,
                child: Text(
                  title,
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontSize: AppFontSize.title,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          body,
          style: const TextStyle(
            color: AppColors.inkMuted,
            fontSize: AppFontSize.label,
            height: 1.5,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        SelectionArea(
          child: Text(
            email,
            style: const TextStyle(
              color: AppColors.primary,
              fontSize: AppFontSize.bodyLarge,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            if (highlight)
              FilledButton.icon(
                onPressed: () => _mail(context),
                icon: const Icon(Icons.mail_outline, size: 18),
                label: Text(aboutText(context, 'sendEmail')),
              )
            else
              OutlinedButton.icon(
                onPressed: () => _mail(context),
                icon: const Icon(Icons.mail_outline, size: 18),
                label: Text(aboutText(context, 'sendEmail')),
              ),
            IconButton(
              tooltip: aboutText(context, 'copyEmail'),
              onPressed: () => _copy(context),
              icon: const Icon(Icons.copy_outlined, size: 18),
            ),
          ],
        ),
      ],
    ),
  );
}
