import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/locale_key.dart';
import '../../core/design/app_theme.dart';
import '../../core/design/app_typography.dart';
import '../../core/design/clinic_brand.dart';
import '../../core/utils/locale_provider.dart';
import '../../l10n/app_languages.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../l10n/ui_text.dart';
import '../../ui/widgets/app_design.dart';
import '../../ui/widgets/auth_layout.dart';
import 'app_tour.dart';
import 'tour_steps.dart';

/// Short guide to Uvilo that needs no account: choose clinic or patient, go
/// through a few steps, then sign in, sign up or book.
class TourScreen extends StatefulWidget {
  const TourScreen({super.key});

  @override
  State<TourScreen> createState() => _TourScreenState();
}

class _TourScreenState extends State<TourScreen> {
  TourAudience? _audience;
  PageController? _pages;
  int _page = 0;

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  void _choose(TourAudience audience) {
    _pages?.dispose();
    setState(() {
      _audience = audience;
      _page = 0;
      _pages = PageController();
    });
  }

  void _show(int page) {
    final pages = _pages!;
    if (MediaQuery.disableAnimationsOf(context)) {
      pages.jumpToPage(page);
    } else {
      unawaited(
        pages.animateToPage(
          page,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        ),
      );
    }
  }

  void _back() =>
      _page == 0 ? setState(() => _audience = null) : _show(_page - 1);

  void _leave(String location) {
    unawaited(AppTour.finish());
    context.go(location);
  }

  @override
  Widget build(BuildContext context) {
    final audience = _audience;
    return PopScope(
      // The phone's back button goes one step back inside the guide.
      canPop: audience == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: Scaffold(
        backgroundColor: AppColors.canvas,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                children: [
                  _TopBar(onSkip: () => _leave('/${Constants.navLogin}')),
                  Expanded(
                    child: audience == null
                        ? _Welcome(onChoose: _choose)
                        : _steps(audience),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _steps(TourAudience audience) {
    final steps = tourSteps[audience]!;
    final total = steps.length + 1;
    return Column(
      children: [
        Expanded(
          child: PageView(
            key: ValueKey(audience),
            controller: _pages,
            onPageChanged: (page) => setState(() => _page = page),
            children: [
              for (final step in steps) _StepPage(step),
              _ReadyPage(audience: audience, onLeave: _leave),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(
                child: LinearProgressIndicator(
                  value: (_page + 1) / total,
                  backgroundColor: AppColors.softLine,
                  borderRadius: BorderRadius.circular(AppRadius.pill),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                liveRegion: true,
                child: Text(
                  context
                      .tr('onboard', 'stepOf')
                      .replaceAll('{n}', '${_page + 1}')
                      .replaceAll('{total}', '$total'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.inkMuted,
                    fontSize: AppFontSize.body,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _back,
                      child: Text(context.tr('onboard', 'back')),
                    ),
                  ),
                  // The last page has its own buttons for what comes next.
                  if (_page < total - 1) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => _show(_page + 1),
                        child: Text(context.tr('onboard', 'continue')),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onSkip});
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final locale = context.watch<LocaleProvider>();
    final language = AppLanguages.of(locale.locale.languageCode);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
      child: Row(
        children: [
          const ClinicLogo(size: 29),
          const SizedBox(width: 12),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: PopupMenuButton<String>(
                tooltip: context.tr('a11y', 'language'),
                onSelected: (code) => locale.setLocale(Locale(code)),
                itemBuilder: (context) => [
                  for (final option in AppLanguages.all)
                    CheckedPopupMenuItem(
                      value: option.code,
                      checked: option.code == language.code,
                      child: Text(
                        option.nativeName,
                        style: AppTypography.style(
                          Locale(option.code),
                          fontSize: AppFontSize.title,
                        ).copyWith(color: AppColors.ink),
                      ),
                    ),
                ],
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.translate,
                        size: 20,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Flexible(
                        child: Text(
                          language.nativeName,
                          style: const TextStyle(
                            color: AppColors.primary,
                            fontSize: AppFontSize.bodyLarge,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          TextButton(
            onPressed: onSkip,
            child: Text(context.tr('tour', 'skip')),
          ),
        ],
      ),
    );
  }
}

/// Fills the height and centres short content; scrolls when text is large.
class _TourPage extends StatelessWidget {
  const _TourPage({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: (constraints.maxHeight - 32).clamp(0, double.infinity),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}

class _TourText extends StatelessWidget {
  const _TourText({required this.title, required this.body});
  final String title;
  final List<String> body;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AppHeading(
        level: 1,
        child: Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppColors.ink,
            fontSize: AppFontSize.subheading,
            fontWeight: FontWeight.w600,
            height: 1.3,
          ),
        ),
      ),
      for (final paragraph in body) ...[
        const SizedBox(height: 12),
        Text(
          paragraph,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppColors.inkMuted,
            fontSize: AppFontSize.title,
            height: 1.5,
          ),
        ),
      ],
    ],
  );
}

class _Welcome extends StatelessWidget {
  const _Welcome({required this.onChoose});
  final ValueChanged<TourAudience> onChoose;

  @override
  Widget build(BuildContext context) => _TourPage(
    children: [
      const Center(child: ClinicLogo(size: 88)),
      const SizedBox(height: AppSpacing.lg),
      _TourText(
        title: context.tr('tour', 'welcome'),
        body: [context.tr('tour', 'welcomeBody')],
      ),
      const SizedBox(height: AppSpacing.xl),
      for (final (audience, icon, title, hint) in const [
        (
          TourAudience.clinic,
          Icons.local_hospital_outlined,
          'clinic',
          'clinicHint',
        ),
        (TourAudience.patient, Icons.person_outline, 'patient', 'patientHint'),
      ]) ...[
        Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            contentPadding: const EdgeInsets.all(AppSpacing.md),
            leading: Icon(icon, size: 32, color: AppColors.primary),
            title: Text(context.tr('tour', title)),
            subtitle: Text(context.tr('tour', hint)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => onChoose(audience),
          ),
        ),
        const SizedBox(height: 12),
      ],
    ],
  );
}

class _StepPage extends StatelessWidget {
  const _StepPage(this.step);
  final TourStep step;

  @override
  Widget build(BuildContext context) => _TourPage(
    children: [
      // A picture of the screen, not something to use or read out.
      ExcludeSemantics(child: _ExampleScreen(step)),
      const SizedBox(height: AppSpacing.lg),
      _TourText(
        title: context.tr(step.title.$1, step.title.$2),
        body: [for (final (space, key) in step.body) context.tr(space, key)],
      ),
    ],
  );
}

class _ExampleScreen extends StatelessWidget {
  const _ExampleScreen(this.step);
  final TourStep step;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppSpacing.lg),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [AppColors.soft, AppColors.softLine],
      ),
      borderRadius: BorderRadius.circular(AppRadius.xl),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: CircleAvatar(
            radius: 32,
            backgroundColor: AppColors.primary,
            child: Icon(step.icon, size: 32, color: AppColors.inverse),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        for (final example in step.examples)
          Container(
            margin: const EdgeInsets.only(top: AppSpacing.sm),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              children: [
                Icon(example.icon, size: 20, color: AppColors.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${context.tr(example.label.$1, example.label.$2)} '
                            '${example.value}'
                        .trim(),
                    style: const TextStyle(
                      color: AppColors.ink,
                      fontSize: AppFontSize.bodyLarge,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (example.status case (final space, final key)?) ...[
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: AppStatusPill(
                        context.tr(space, key),
                        tone: example.tone,
                      ),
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

/// Last page: the ways to begin for this person.
class _ReadyPage extends StatelessWidget {
  const _ReadyPage({required this.audience, required this.onLeave});
  final TourAudience audience;
  final ValueChanged<String> onLeave;

  @override
  Widget build(BuildContext context) {
    final patient = audience == TourAudience.patient;
    return _TourPage(
      children: [
        const Center(
          child: Icon(
            Icons.check_circle_outline,
            size: 72,
            color: AppColors.primary,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        _TourText(
          title: context.tr('tour', 'readyTitle'),
          body: [context.tr('tour', patient ? 'readyPatient' : 'readyClinic')],
        ),
        const SizedBox(height: AppSpacing.xl),
        AuthButton(
          text: context.tr(
            'signin',
            patient ? 'createPatient' : 'registerClinic',
          ),
          onPressed: () => onLeave(
            '/${Constants.navRegister}?for=${patient ? 'patient' : 'clinic'}',
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => onLeave(patient ? '/find' : '/invite'),
          icon: Icon(patient ? Icons.search : Icons.mark_email_unread_outlined),
          label: Text(
            context.tr('signin', patient ? 'findOrBook' : 'haveInvite'),
          ),
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: () => onLeave('/${Constants.navLogin}'),
          child: Text(AppLocalizations.of(context)!.login),
        ),
      ],
    );
  }
}
