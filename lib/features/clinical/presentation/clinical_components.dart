import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../../core/design/app_theme.dart';
import '../../../ui/widgets/app_design.dart';
import '../../../core/design/revamp_labels.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../l10n/catalog/label_catalog.dart';
import '../domain/allergy_check.dart';
import '../../../l10n/ui_text.dart';

class ClinicalLabels {
  ClinicalLabels(this.language);
  final String language;
  factory ClinicalLabels.of(BuildContext context) =>
      ClinicalLabels(Localizations.localeOf(context).languageCode);
  String call(String key) => LabelCatalog.text('clinical', key, language);
}

class ClinicalEditorColumns extends StatelessWidget {
  const ClinicalEditorColumns({
    super.key,
    required this.sidebar,
    required this.content,
  });
  final Widget sidebar, content;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => constraints.maxWidth >= 1000
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 290, child: sidebar),
              const SizedBox(width: 20),
              Expanded(child: content),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [sidebar, const SizedBox(height: 16), content],
          ),
  );
}

/// Figma panel: white, line border, radius 12, 16/600 title with an
/// optional note or link on the right.
class ClinicalCard extends StatelessWidget {
  const ClinicalCard({
    super.key,
    required this.title,
    required this.child,
    this.icon,
    this.trailing,
  });
  final String title;
  final Widget child;
  final String? icon;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: AppColors.line),
      borderRadius: BorderRadius.circular(AppRadius.lg),
    ),
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                SvgPicture.asset(
                  'assets/figma/phase3/$icon',
                  width: icon == '4_18896_imgCircleCheck.svg' ? 16 : 18,
                  height: icon == '4_18896_imgCircleCheck.svg' ? 16 : 18,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: AppHeading(
                  level: 2,
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: AppFontSize.title,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink,
                    ),
                  ),
                ),
              ),
              if (trailing != null)
                Flexible(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: trailing!,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    ),
  );
}

/// Figma consultation banner: initials, identity, practitioner
/// and the visit status.
class ClinicalPatientBanner extends StatelessWidget {
  const ClinicalPatientBanner({
    super.key,
    required this.patient,
    this.practitioner = '',
    this.status,
  });
  final PatientModel patient;
  final String practitioner;
  final String? status;
  @override
  Widget build(BuildContext context) {
    final l = RevampLabels.of(context);
    String c(String key) => LabelCatalog.text(
      'consult',
      key,
      Localizations.localeOf(context).languageCode,
    );
    final initials = patient.fullName
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .map((p) => p.characters.first.toUpperCase())
        .join();
    Widget detail(String label, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(
            color: AppColors.inkMuted,
            fontSize: AppFontSize.micro,
            fontWeight: FontWeight.w500,
            letterSpacing: 0.3,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          value,
          style: const TextStyle(
            color: AppColors.ink,
            fontSize: AppFontSize.label,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.line),
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Wrap(
        spacing: 48,
        runSpacing: 14,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  color: AppColors.soft,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  initials.isEmpty ? '?' : initials,
                  style: const TextStyle(
                    color: AppColors.primary,
                    fontSize: AppFontSize.title,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppHeading(
                      level: 2,
                      child: Text(
                        patient.fullName,
                        style: const TextStyle(
                          color: AppColors.ink,
                          fontSize: AppFontSize.titleLarge,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        if (patient.age != null)
                          '${patient.age} ${l.text(patient.ageUnit)}',
                        if (patient.gender.isNotEmpty) l.text(patient.gender),
                        patient.phone,
                      ].where((s) => s.isNotEmpty).join(' · '),
                      style: const TextStyle(
                        color: AppColors.inkMuted,
                        fontSize: AppFontSize.caption,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (practitioner.isNotEmpty) detail(c('practitioner'), practitioner),
          if (status != null) AppStatusPill(status!, tone: AppStatusTone.info),
        ],
      ),
    );
  }
}

/// Figma allergy alert, shown above the consultation.
class ClinicalAllergyBanner extends StatelessWidget {
  const ClinicalAllergyBanner({super.key, required this.allergies});
  final List<String> allergies;
  static const _ink = AppColors.allergy;
  @override
  Widget build(BuildContext context) {
    final l = ClinicalLabels.of(context);
    String c(String key) => LabelCatalog.text(
      'consult',
      key,
      Localizations.localeOf(context).languageCode,
    );
    final names = knownAllergies(allergies);
    final known = names.isNotEmpty;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: known ? AppColors.allergySoft : AppColors.infoSoft,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(
          color: known ? AppColors.allergyLine : AppColors.softLine,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.shield_outlined,
            size: 17,
            color: known ? _ink : AppColors.info,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  known
                      ? '${c('knownAllergy')} · ${names.join(', ')}'
                      : allergies.isNotEmpty
                      ? '${context.tr('revamp', 'allergies')}: '
                            '${context.tr('revamp', 'noneKnown')}'
                      : l('unknownAllergies'),
                  style: TextStyle(
                    color: known ? _ink : AppColors.info,
                    fontSize: AppFontSize.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (known) ...[
                  const SizedBox(height: 4),
                  Text(
                    c('reviewBeforePrescribing'),
                    style: const TextStyle(
                      color: AppColors.inkMuted,
                      fontSize: AppFontSize.micro,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Names the medicines that touch one of the patient's allergies. Shows
/// nothing when there is no match.
class ClinicalAllergyWarning extends StatelessWidget {
  const ClinicalAllergyWarning({super.key, required this.matches});
  final List<AllergyMatch> matches;

  @override
  Widget build(BuildContext context) {
    if (matches.isEmpty) return const SizedBox.shrink();
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.allergySoft,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: AppColors.allergyLine),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              size: 20,
              color: AppColors.allergy,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('allergy', 'title'),
                    style: const TextStyle(
                      color: AppColors.allergy,
                      fontSize: AppFontSize.label,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  for (final match in matches)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.xs),
                      child: Text(
                        context
                            .tr('allergy', match.related ? 'related' : 'match')
                            .replaceAll('{medicine}', match.medicine)
                            .replaceAll('{allergy}', match.allergy),
                        style: const TextStyle(
                          color: AppColors.ink,
                          fontSize: AppFontSize.label,
                        ),
                      ),
                    ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    context.tr('allergy', 'limits'),
                    style: const TextStyle(
                      color: AppColors.inkMuted,
                      fontSize: AppFontSize.caption,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
