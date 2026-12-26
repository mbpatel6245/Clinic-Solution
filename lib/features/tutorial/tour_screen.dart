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
import '../video_consult/data/video_consult_repository.dart';
import 'app_tour.dart';
import 'tour_scenes.dart';
import 'tour_steps.dart';

/// Short guide to Uvilo that needs no account: choose clinic or patient, go
/// through a few steps, then sign in, sign up or book.
class TourScreen extends StatefulWidget {
  const TourScreen({super.key, this.video = clinicVideoEnabled});

  /// Whether this build has video visits.
  final bool video;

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
                        ? _Welcome(onChoose: _choose, video: widget.video)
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
    final steps = tourStepsFor(audience, video: widget.video);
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
                child: _Progress(page: _page, total: total),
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

/// One short bar for each page; the ones already read are filled.
class _Progress extends StatelessWidget {
  const _Progress({required this.page, required this.total});
  final int page;
  final int total;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var i = 0; i < total; i++)
        Expanded(
          child: Container(
            height: 5,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              color: i <= page ? AppColors.primary : AppColors.softLine,
              borderRadius: BorderRadius.circular(AppRadius.pill),
            ),
          ),
        ),
    ],
  );
}

/// A picture above its text. The picture keeps its
/// place from page to page; the page scrolls when text is large.
class _TourPage extends StatelessWidget {
  const _TourPage({
    required this.picture,
    required this.children,
    this.share = 0.55,
  });

  /// How much of the height the picture takes.
  final double share;
  final Widget picture;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: (constraints.maxHeight * share).clamp(140, 360),
            child: TourHero(child: picture),
          ),
          const SizedBox(height: AppSpacing.lg),
          ...children,
        ],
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
  const _Welcome({required this.onChoose, required this.video});
  final bool video;
  final ValueChanged<TourAudience> onChoose;

  @override
  Widget build(BuildContext context) => _TourPage(
    picture: _WelcomePicture(video: video),
    share: 0.42,
    children: [
      _TourText(
        title: context.tr('tour', 'welcome'),
        body: [context.tr('tour', 'welcomeBody')],
      ),
      const SizedBox(height: AppSpacing.lg),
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

/// The people and tools Uvilo brings together, around its logo.
class _WelcomePicture extends StatelessWidget {
  const _WelcomePicture({required this.video});
  final bool video;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 300,
    height: 200,
    child: Stack(
      alignment: Alignment.center,
      children: [
        const CircleAvatar(
          radius: 62,
          backgroundColor: AppColors.surface,
          child: ClinicLogo(size: 84),
        ),
        for (final (icon, x, y) in [
          (Icons.calendar_month_outlined, -0.85, -0.9),
          (Icons.medication_outlined, -1.0, 0.6),
          (Icons.auto_awesome, 0.85, -0.9),
          (
            video ? Icons.videocam_outlined : Icons.receipt_long_outlined,
            1.0,
            0.6,
          ),
        ])
          Align(
            alignment: Alignment(x, y),
            child: CircleAvatar(
              radius: 27,
              backgroundColor: AppColors.softLine,
              child: Icon(icon, size: 28, color: AppColors.primaryDark),
            ),
          ),
      ],
    ),
  );
}

class _StepPage extends StatelessWidget {
  const _StepPage(this.step);
  final TourStep step;

  @override
  Widget build(BuildContext context) => _TourPage(
    picture: TourPicture(step.scene),
    children: [
      _TourText(
        title: context.tr(step.title.$1, step.title.$2),
        body: [for (final (space, key) in step.body) context.tr(space, key)],
      ),
    ],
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
      share: 0.32,
      picture: const Icon(
        Icons.check_circle,
        size: 130,
        color: AppColors.inverse,
      ),
      children: [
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
