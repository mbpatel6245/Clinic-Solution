import 'package:clinic_solution/features/clinical/domain/clinical_artifact.dart';
import 'package:clinic_solution/features/clinical/presentation/clinical_artifact_document.dart';
import 'package:clinic_solution/features/clinical/presentation/clinical_artifact_workspace.dart';
import 'package:clinic_solution/features/clinical/presentation/clinical_components.dart';
import 'package:clinic_solution/ui/widgets/app_design.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/clinical_artifacts_preview.dart';
import 'visual_harness.dart';

/// The selected-clinic layout of ClinicalArtifactWorkspace, without auth.
void main() {
  testWidgets('10 lab orders and results', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    final report = artifactFixture(
      ClinicalArtifactKind.labResult,
      issued: true,
    );
    final order = artifactFixture(ClinicalArtifactKind.labOrder);
    final items = [report, order];
    await captureScreen(
      tester,
      '10-labs-1512',
      reviewApp(
        Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppPageHeading(
                  title: 'Lab orders and results',
                  introduction:
                      'Order, track and review investigations without losing '
                      'the clinical context.',
                  actions: [
                    OutlinedButton.icon(
                      onPressed: () {},
                      icon: const Icon(Icons.science_outlined),
                      label: const Text('Review a lab report'),
                    ),
                    FilledButton.icon(
                      onPressed: () {},
                      icon: const Icon(Icons.add),
                      label: const Text('New lab order'),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                ClinicalPatientBanner(patient: report.patient),
                const SizedBox(height: 20),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 340,
                      child: ClinicalArtifactList(
                        items: items,
                        selectedId: report.id,
                        onOpen: (_) {},
                      ),
                    ),
                    const SizedBox(width: 20),
                    Expanded(child: ClinicalArtifactDocument(artifact: report)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      height: 1400,
    );
  });
}
