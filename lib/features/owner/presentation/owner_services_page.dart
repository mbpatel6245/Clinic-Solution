import 'package:flutter/material.dart';

import '../../../core/design/app_theme.dart';
import '../../ai_credits/data/ai_credits_repository.dart';
import '../../video_consult/data/video_fee_repository.dart';
import '../../video_consult/data/video_credits_repository.dart';
import '../../video_consult/presentation/video_fee_owner.dart';
import '../../video_consult/presentation/video_visits_owner.dart';
import '../data/paid_services_repository.dart';
import 'ai_credits_owner_section.dart';
import 'owner_console.dart';
import 'paid_services_section.dart';

/// Everything that costs Uvilo money per use: AI credits, video visits and video fees.
class OwnerServicesPage extends StatelessWidget {
  const OwnerServicesPage({
    super.key,
    required this.console,
    this.paidServices,
    this.aiCredits,
    this.videoFees,
    this.videoVisits,
  });
  final OwnerConsole console;

  /// Test seams for the settings each section reads.
  final PaidServicesRepository? paidServices;
  final AiCreditsRepository? aiCredits;
  final Stream<VideoFeeSettings>? videoFees;
  final VideoCreditsRepository? videoVisits;

  @override
  Widget build(BuildContext context) => OwnerPage(
    console: console,
    title: ownerText(context, 'servicesTitle'),
    intro: ownerText(context, 'servicesIntro'),
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OwnerPaidServicesSection(
          stats: console.stats,
          repository: paidServices,
        ),
        const SizedBox(height: AppSpacing.lg),
        OwnerAiCreditsSection(
          stats: console.stats,
          owner: console.repository,
          repository: aiCredits,
          onChanged: console.refresh,
        ),
        const SizedBox(height: AppSpacing.lg),
        OwnerVideoVisitsSection(
          stats: console.stats,
          owner: console.repository,
          repository: videoVisits,
          onChanged: console.refresh,
        ),
        const SizedBox(height: AppSpacing.lg),
        OwnerVideoFeesSection(
          stats: console.stats,
          repository: console.repository,
          onChanged: console.refresh,
          settings: videoFees,
        ),
      ],
    ),
  );
}
