import 'package:flutter/material.dart';

import '../../../core/auth/app_role.dart';
import '../../../core/design/clinic_brand.dart';
import '../../../core/design/app_theme.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../../../ui/widgets/review_flow.dart';
import 'access_request_pages.dart';

enum RestrictedReason {
  /// The account's active clinic is not one it is assigned to.
  wrongClinic,

  /// The account's roles open no page in this clinic.
  noAccess,

  /// The product owner suspended the clinic.
  clinicSuspended,

  /// The product owner suspended this account.
  accountSuspended,
}

/// Figma 55 "Restricted workspace". Explains what the account may do here
/// and lets staff ask an administrator for an access review. Asking never
/// changes permissions, and no clinical or patient data is shown.
class RestrictedWorkspaceScreen extends StatelessWidget {
  const RestrictedWorkspaceScreen({
    super.key,
    required this.reason,
    required this.name,
    required this.clinicName,
    required this.roles,
    this.clinicId = '',
    this.uid = '',
    this.onReturnToClinic,
    this.onSignOut,
    this.requestCard,
  });
  final RestrictedReason reason;
  final String name, clinicName, clinicId, uid;
  final Set<AppRole> roles;
  final VoidCallback? onReturnToClinic, onSignOut;

  /// Replaces the live access-request card in tests and previews.
  final Widget? requestCard;

  @override
  Widget build(BuildContext context) {
    String t(String key) => context.tr('restricted', key);
    final text = Theme.of(context).textTheme;
    final roleNames = roles.map((r) => r.displayName).toSet().join(', ');
    final wrongClinic = reason == RestrictedReason.wrongClinic;
    if (reason == RestrictedReason.clinicSuspended ||
        reason == RestrictedReason.accountSuspended) {
      final key = reason.name;
      return Scaffold(
        key: ValueKey('restricted-$key'),
        backgroundColor: AppColors.canvas,
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: AppSection(
                title: t('${key}Title'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(t('${key}Body')),
                    const SizedBox(height: AppSpacing.sm),
                    const SelectionArea(child: Text(ClinicBrand.supportEmail)),
                    const SizedBox(height: AppSpacing.lg),
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.sm,
                      children: [
                        if (onReturnToClinic != null)
                          FilledButton(
                            onPressed: onReturnToClinic,
                            child: Text(t('openOtherClinic')),
                          ),
                        if (onSignOut != null)
                          OutlinedButton(
                            onPressed: onSignOut,
                            child: Text(t('signOut')),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    final canRequest =
        !wrongClinic &&
        clinicId.isNotEmpty &&
        uid.isNotEmpty &&
        !roles.contains(AppRole.patient);
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: ReviewFlowPage(
          eyebrow: t('eyebrow'),
          title: t('title'),
          subtitle: [
            if (name.isNotEmpty) name,
            if (clinicName.isNotEmpty) clinicName,
            t(wrongClinic ? 'subtitleClinic' : 'subtitleAction'),
          ].join(' · '),
          bannerTitle: t('notByTab'),
          bannerText: t('notByTabText'),
          mainTitle: t(wrongClinic ? 'wrongClinicTitle' : 'noAccessTitle'),
          main: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.soft,
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
                child: const Icon(
                  Icons.shield_outlined,
                  color: AppColors.primary,
                ),
              ),
            ),
            AppHeading(
              level: 1,
              child: Text(
                t(wrongClinic ? 'wrongClinicLead' : 'noAccessLead'),
                style: text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              t(wrongClinic ? 'wrongClinicBody' : 'noAccessBody'),
              style: text.bodyMedium?.copyWith(color: AppColors.inkMuted),
            ),
            ReviewField(
              label: t('currentScope'),
              value: roleNames.isEmpty ? '-' : roleNames,
            ),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (wrongClinic && onReturnToClinic != null)
                  FilledButton(
                    key: const ValueKey('restricted-return'),
                    onPressed: onReturnToClinic,
                    child: Text(t('returnToClinic')),
                  ),
                if (onSignOut != null)
                  OutlinedButton(
                    onPressed: onSignOut,
                    child: Text(t('signOut')),
                  ),
              ],
            ),
            Text(t('noDataNote'), style: text.bodySmall),
          ],
          sideTitle: t(canRequest ? 'requestTitle' : 'nextTitle'),
          side: [
            if (canRequest)
              requestCard ??
                  MyAccessRequestsCard(
                    key: ValueKey('restricted-access-$clinicId'),
                    clinicId: clinicId,
                    uid: uid,
                  )
            else
              Text(t('askAdmin'), style: text.bodySmall),
            Text(t('requestNote'), style: text.bodySmall),
          ],
        ),
      ),
    );
  }
}
