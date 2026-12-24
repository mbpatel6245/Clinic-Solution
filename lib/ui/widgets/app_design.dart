import 'package:flutter/material.dart';

import '../../core/design/app_theme.dart';
import '../../l10n/ui_text.dart';

/// Page title size: Figma 30 on tablets and desktops, 22 on phones.
double appPageTitleSize(BuildContext context) =>
    AdaptiveTheme.isCompact(context) ? 22 : 30;

/// Panel padding: Figma 24 on tablets and desktops, Material 3 compact 16
/// on phones.
EdgeInsets appPanelPadding(BuildContext context) =>
    EdgeInsets.all(AdaptiveTheme.isCompact(context) ? 16 : 24);

/// Marks [child] as a heading, so screen readers can jump between the parts
/// of a page. Use level 1 for the page title and 2 for its sections.
class AppHeading extends StatelessWidget {
  const AppHeading({super.key, this.level = 2, required this.child});

  final int level;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    // On its own node: merged into the section, the whole section would be
    // read as one long heading.
    container: true,
    header: true,
    headingLevel: level,
    child: child,
  );
}

/// Names a control whose visible label sits beside or above it, so screen
/// readers say what it is for.
class LabelledField extends StatelessWidget {
  const LabelledField({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(label: label, child: child),
  );
}

/// A spinner that screen readers announce as loading.
class AppSpinner extends StatelessWidget {
  const AppSpinner({super.key, this.strokeWidth});

  final double? strokeWidth;

  @override
  Widget build(BuildContext context) => CircularProgressIndicator(
    strokeWidth: strokeWidth,
    semanticsLabel: context.tr('a11y', 'loading'),
  );
}

/// A loading bar that screen readers announce as loading.
class AppLoadingBar extends StatelessWidget {
  const AppLoadingBar({super.key});

  @override
  Widget build(BuildContext context) =>
      LinearProgressIndicator(semanticsLabel: context.tr('a11y', 'loading'));
}

/// A field that opens a picker instead of taking typing: a date, a time or a
/// patient. Looks like a text field, shows keyboard focus like one and is
/// announced as a button.
class AppPickerField extends StatefulWidget {
  const AppPickerField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.icon,
    this.suffix,
    this.errorText,
    this.maxLines,
  });

  final String label;

  /// Null while nothing is chosen: the label then fills the field.
  final String? value;

  /// Null locks the field.
  final VoidCallback? onTap;
  final IconData? icon;

  /// Replaces [icon], such as a button that clears the value.
  final Widget? suffix;
  final String? errorText;
  final int? maxLines;

  @override
  State<AppPickerField> createState() => _AppPickerFieldState();
}

class _AppPickerFieldState extends State<AppPickerField> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: widget.onTap != null,
    child: InkWell(
      onTap: widget.onTap,
      onFocusChange: (value) => setState(() => _focused = value),
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InputDecorator(
        isEmpty: widget.value == null,
        isFocused: _focused,
        decoration: InputDecoration(
          enabled: widget.onTap != null,
          labelText: widget.label,
          errorText: widget.errorText,
          suffixIcon:
              widget.suffix ?? (widget.icon == null ? null : Icon(widget.icon)),
        ),
        child: widget.value == null
            ? null
            : Text(
                widget.value!,
                maxLines: widget.maxLines,
                overflow: widget.maxLines == null
                    ? null
                    : TextOverflow.ellipsis,
              ),
      ),
    ),
  );
}

class AppPage extends StatelessWidget {
  const AppPage({
    super.key,
    required this.child,
    this.maxWidth = 1440,
    this.controller,
  });

  final Widget child;
  final double maxWidth;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        controller: controller,
        padding:
            AppBreakpoints.pagePadding(constraints.maxWidth) +
            EdgeInsets.only(
              bottom: constraints.maxWidth < AppBreakpoints.compact ? 24 : 96,
            ),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: child,
          ),
        ),
      ),
    ),
  );
}

/// Figma "Panel": white, 1px line border, 12 radius, 24 padding, 16/600 title.
class AppSection extends StatelessWidget {
  const AppSection({
    super.key,
    required this.child,
    this.title,
    this.trailing,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.tone = AppPanelTone.plain,
  });

  final String? title;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;
  final AppPanelTone tone;

  @override
  Widget build(BuildContext context) {
    final compact = AdaptiveTheme.isCompact(context);
    // Phones get the Material 3 compact 16 dp panel padding; a padding the
    // caller chose stays as it is.
    final inner = compact && padding == const EdgeInsets.all(AppSpacing.lg)
        ? const EdgeInsets.all(AppSpacing.md)
        : padding;
    return Card(
      color: tone == AppPanelTone.highlight ? AppColors.soft : null,
      shape: tone == AppPanelTone.highlight
          ? const RoundedRectangleBorder(
              side: BorderSide(color: AppColors.softLine),
              borderRadius: BorderRadius.all(Radius.circular(AppRadius.lg)),
            )
          : null,
      child: Padding(
        padding: inner,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null || trailing != null) ...[
              Row(
                children: [
                  if (title != null)
                    Expanded(
                      child: AppHeading(
                        level: 2,
                        child: Text(
                          title!,
                          style: const TextStyle(
                            color: AppColors.ink,
                            fontSize: AppFontSize.title,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ?trailing,
                ],
              ),
              SizedBox(height: compact ? 12 : 18),
            ],
            child,
          ],
        ),
      ),
    );
  }
}

enum AppPanelTone { plain, highlight }

/// Figma "Page heading": 30/600 title, 13 muted introduction, optional action.
class AppPageHeading extends StatelessWidget {
  const AppPageHeading({
    super.key,
    required this.title,
    this.introduction,
    this.actions = const [],
  });

  final String title;
  final String? introduction;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < AppBreakpoints.compact;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppHeading(
          level: 1,
          child: Text(
            title,
            style: TextStyle(
              color: AppColors.ink,
              fontSize: compact ? AppFontSize.pageCompact : AppFontSize.page,
              fontWeight: FontWeight.w600,
              height: 1.3,
            ),
          ),
        ),
        if (introduction != null && introduction!.isNotEmpty) ...[
          SizedBox(height: compact ? 4 : 8),
          Text(
            introduction!,
            style: TextStyle(
              color: AppColors.inkMuted,
              fontSize: compact ? AppFontSize.label : AppFontSize.body,
              height: compact ? 1.5 : 1.6,
            ),
          ),
        ],
      ],
    );
    if (actions.isEmpty) return text;
    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          text,
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: actions),
        ],
      );
    }
    return Wrap(
      spacing: AppSpacing.lg,
      runSpacing: AppSpacing.md,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: text,
        ),
        Wrap(spacing: 8, runSpacing: 8, children: actions),
      ],
    );
  }
}

enum AppStatusTone { positive, info, warning, danger, neutral }

/// Figma "Status" pill: 11/500 text, 5 radius, tinted background.
class AppStatusPill extends StatelessWidget {
  const AppStatusPill(
    this.label, {
    super.key,
    this.tone = AppStatusTone.positive,
  });

  final String label;
  final AppStatusTone tone;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (tone) {
      AppStatusTone.positive => (AppColors.soft, AppColors.primary),
      AppStatusTone.info => (AppColors.infoSoft, AppColors.info),
      AppStatusTone.warning => (AppColors.warningSoft, AppColors.warning),
      AppStatusTone.danger => (AppColors.dangerSoft, AppColors.danger),
      AppStatusTone.neutral => (AppColors.canvas, AppColors.inkMuted),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppRadius.xs),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: Text(
          label,
          style: TextStyle(
            color: foreground,
            fontSize: AppFontSize.caption,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

/// Figma "Detail": 10 uppercase muted label above a 13/500 value.
class AppDetail extends StatelessWidget {
  const AppDetail({super.key, required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label.toUpperCase(),
        style: const TextStyle(
          color: AppColors.inkMuted,
          fontSize: AppFontSize.micro,
        ),
      ),
      const SizedBox(height: 5),
      Text(
        value,
        style: const TextStyle(
          color: AppColors.ink,
          fontSize: AppFontSize.body,
          fontWeight: FontWeight.w500,
          height: 1.5,
        ),
      ),
    ],
  );
}

/// Figma "Metric": 12 muted label, 30/600 value, 11 muted caption.
class AppMetricCard extends StatelessWidget {
  const AppMetricCard({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.caption,
  });

  final String label;
  final String value;
  final IconData? icon;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final compact = AdaptiveTheme.isCompact(context);
    return Card(
      child: Padding(
        padding: EdgeInsets.all(compact ? 12 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: compact ? 2 : null,
              overflow: compact ? TextOverflow.ellipsis : null,
              style: TextStyle(
                color: AppColors.inkMuted,
                fontSize: compact ? AppFontSize.caption : AppFontSize.label,
                height: compact ? 1.4 : 1.6,
              ),
            ),
            SizedBox(height: compact ? 4 : 12),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppColors.ink,
                fontSize: compact ? AppFontSize.pageCompact : AppFontSize.page,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (caption != null) ...[
              SizedBox(height: compact ? 2 : 12),
              Text(
                caption!,
                maxLines: compact ? 1 : null,
                overflow: compact ? TextOverflow.ellipsis : null,
                style: const TextStyle(
                  color: AppColors.inkMuted,
                  fontSize: AppFontSize.caption,
                  height: 1.6,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Two metric tiles per row on phones, as many as fit elsewhere; for KPI
/// rows that would otherwise stack one tall card per line.
class AppMetricGrid extends StatelessWidget {
  const AppMetricGrid({
    super.key,
    required this.children,
    this.minimumItemWidth = 200,
  });

  final List<Widget> children;
  final double minimumItemWidth;

  @override
  Widget build(BuildContext context) => ResponsiveGrid(
    minimumItemWidth: minimumItemWidth,
    compactMinimumItemWidth: 140,
    spacing: AdaptiveTheme.isCompact(context) ? AppSpacing.sm : AppSpacing.md,
    children: children,
  );
}

/// Horizontally scrollable sections retain their labels on small screens and
/// with large Hindi/Gujarati text instead of squeezing or clipping them.
class WorkspaceTabs extends StatelessWidget {
  const WorkspaceTabs({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.icons,
  });
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;
  final List<IconData>? icons;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: AppColors.line)),
    ),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (index, label) in labels.indexed)
            Semantics(
              selected: index == selected,
              button: true,
              child: InkWell(
                onTap: () => onSelected(index),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(2, 14, 2, 12),
                  margin: EdgeInsets.only(
                    right: AdaptiveTheme.isCompact(context) ? 18 : 26,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        width: 2,
                        color: index == selected
                            ? AppColors.primary
                            : Colors.transparent,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icons != null) ...[
                        Icon(
                          icons![index],
                          size: 16,
                          color: index == selected
                              ? AppColors.primary
                              : AppColors.inkMuted,
                        ),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: AppFontSize.label,
                          fontWeight: index == selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: index == selected
                              ? AppColors.primary
                              : AppColors.inkMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class ResponsiveGrid extends StatelessWidget {
  const ResponsiveGrid({
    super.key,
    required this.children,
    this.minimumItemWidth = 230,
    this.compactMinimumItemWidth,
    this.spacing = AppSpacing.md,
  });

  final List<Widget> children;
  final double minimumItemWidth;

  /// Used instead of [minimumItemWidth] on phones, e.g. to keep two short
  /// metric tiles side by side.
  final double? compactMinimumItemWidth;
  final double spacing;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final min = AdaptiveTheme.isCompact(context)
          ? compactMinimumItemWidth ?? minimumItemWidth
          : minimumItemWidth;
      final count = ((constraints.maxWidth + spacing) / (min + spacing))
          .floor()
          .clamp(1, children.length);
      final width = (constraints.maxWidth - spacing * (count - 1)) / count;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: children
            .map((child) => SizedBox(width: width, child: child))
            .toList(),
      );
    },
  );
}
