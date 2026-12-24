import 'package:flutter/material.dart';
import 'app_design.dart';

import '../../core/design/app_theme.dart';

/// The shared layout of the Figma review flows (58–71): a heading, a status
/// banner, the main card of labelled facts with its action, and a side card
/// of short notes. Wide screens put the side card beside the main card.
class ReviewFlowPage extends StatelessWidget {
  const ReviewFlowPage({
    super.key,
    required this.eyebrow,
    required this.title,
    this.subtitle = '',
    required this.bannerTitle,
    this.bannerText = '',
    this.bannerTone = ReviewTone.info,
    required this.mainTitle,
    required this.main,
    required this.sideTitle,
    required this.side,
    this.below = const [],
  });

  final String eyebrow, title, subtitle;
  final String bannerTitle, bannerText;
  final ReviewTone bannerTone;
  final String mainTitle, sideTitle;
  final List<Widget> main, side, below;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        final narrow = constraints.maxWidth < 600;
        final mainCard = ReviewCard(title: mainTitle, children: main);
        final sideCard = ReviewCard(title: sideTitle, children: side);
        return SingleChildScrollView(
          padding: EdgeInsets.all(narrow ? AppSpacing.md : AppSpacing.xl),
          child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1180),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    eyebrow.toUpperCase(),
                    style: text.labelSmall?.copyWith(
                      color: AppColors.primary,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  AppHeading(
                    level: 1,
                    child: Text(
                      title,
                      style: text.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      subtitle,
                      style: text.bodyMedium?.copyWith(
                        color: AppColors.inkMuted,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  ReviewBanner(
                    title: bannerTitle,
                    text: bannerText,
                    tone: bannerTone,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  if (wide)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              mainCard,
                              for (final w in below) ...[
                                const SizedBox(height: AppSpacing.md),
                                w,
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.lg),
                        SizedBox(width: 340, child: sideCard),
                      ],
                    )
                  else ...[
                    mainCard,
                    for (final w in below) ...[
                      const SizedBox(height: AppSpacing.md),
                      w,
                    ],
                    const SizedBox(height: AppSpacing.md),
                    sideCard,
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

enum ReviewTone { info, warning, danger, positive }

/// The soft status banner at the top of a review flow.
class ReviewBanner extends StatelessWidget {
  const ReviewBanner({
    super.key,
    required this.title,
    this.text = '',
    this.tone = ReviewTone.info,
  });
  final String title, text;
  final ReviewTone tone;

  @override
  Widget build(BuildContext context) {
    final (background, border, ink) = switch (tone) {
      ReviewTone.warning => (
        AppColors.warningSoft,
        AppColors.warning,
        AppColors.ink,
      ),
      ReviewTone.danger => (
        AppColors.danger.withValues(alpha: 0.08),
        AppColors.danger,
        AppColors.danger,
      ),
      _ => (AppColors.soft, AppColors.softLine, AppColors.primary),
    };
    final style = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: border.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: style.titleSmall?.copyWith(
              color: ink,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (text.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              text,
              style: style.bodySmall?.copyWith(color: AppColors.inkMuted),
            ),
          ],
        ],
      ),
    );
  }
}

/// A white card with a title, used for the main and side columns.
class ReviewCard extends StatelessWidget {
  const ReviewCard({super.key, required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: appPanelPadding(context),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      border: Border.all(color: AppColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppHeading(
          level: 2,
          child: Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) const SizedBox(height: AppSpacing.sm),
          children[i],
        ],
      ],
    ),
  );
}

/// One labelled fact: a small uppercase label over its value. A [child]
/// replaces the value text for inputs such as a note or a time picker.
class ReviewField extends StatelessWidget {
  const ReviewField({
    super.key,
    required this.label,
    this.value = '',
    this.child,
  });
  final String label, value;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: AppColors.canvas,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.softLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: text.labelSmall?.copyWith(
              color: AppColors.inkMuted,
              fontSize: AppFontSize.micro,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 4),
          child ?? Text(value.isEmpty ? '—' : value, style: text.bodyMedium),
        ],
      ),
    );
  }
}
