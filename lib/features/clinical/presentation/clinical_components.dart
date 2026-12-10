import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../../core/design/uvilo_theme.dart';
import '../../../core/design/revamp_labels.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../l10n/catalog/label_catalog.dart';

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

class ClinicalCard extends StatelessWidget {
  const ClinicalCard({
    super.key,
    required this.title,
    required this.child,
    this.icon,
  });
  final String title;
  final Widget child;
  final String? icon;
  @override
  Widget build(BuildContext context) => Card(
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
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: UviloTheme.ink,
                  ),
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

class ClinicalPatientBanner extends StatelessWidget {
  const ClinicalPatientBanner({
    super.key,
    required this.patient,
    this.encounter,
  });
  final PatientModel patient;
  final String? encounter;
  @override
  Widget build(BuildContext context) => ClinicalCard(
    title: ClinicalLabels.of(context)('record'),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 28,
          backgroundColor: UviloTheme.soft,
          child: Text(
            patient.firstName.isEmpty
                ? '?'
                : patient.firstName.characters.first.toUpperCase(),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                patient.fullName,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                [
                  patient.id,
                  if (patient.age != null)
                    '${patient.age} ${RevampLabels.of(context).text(patient.ageUnit)}',
                  if (patient.gender.isNotEmpty)
                    RevampLabels.of(context).text(patient.gender),
                  if (encounter?.isNotEmpty == true) encounter!,
                ].where((s) => s.isNotEmpty).join(' · '),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class ClinicalAllergyBanner extends StatelessWidget {
  const ClinicalAllergyBanner({super.key, required this.allergies});
  final List<String> allergies;
  @override
  Widget build(BuildContext context) {
    final l = ClinicalLabels.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF0E6),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFF1C5AA)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SvgPicture.asset(
            'assets/figma/phase3/4_18715_imgShieldAlert.svg',
            width: 18,
            height: 18,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              allergies.isEmpty
                  ? l('unknownAllergies')
                  : '${l('allergies')}: ${allergies.join(', ')}',
            ),
          ),
        ],
      ),
    );
  }
}
