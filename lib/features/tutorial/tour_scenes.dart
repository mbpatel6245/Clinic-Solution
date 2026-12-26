import 'package:flutter/material.dart';

import '../../core/design/app_theme.dart';
import '../../l10n/ui_text.dart';
import '../../ui/widgets/app_design.dart';

/// The small app screens the guide draws.
enum TourScene {
  queue,
  prescription,
  ai,
  video,
  videoFee,
  bill,
  offline,
  booking,
  visits,
  records,
  messages,
}

/// Every catalog label a scene draws, so a test can check that each language
/// has them. Scenes read their labels from here by position.
const tourSceneLabels = <TourScene, List<(String, String)>>{
  TourScene.queue: [
    ('desk', 'arrivalHeading'),
    ('tokens', 'token'),
    ('desk', 'completed'),
    ('tokens', 'nowServing'),
    ('desk', 'notArrived'),
  ],
  TourScene.prescription: [
    ('rx', 'title'),
    ('rx', 'diagnoses'),
    ('rx', 'medicines'),
    ('rx', 'followUp'),
    ('rx', 'signedStatus'),
  ],
  TourScene.ai: [
    ('aiScan', 'openScan'),
    ('aiScan', 'draftEditable'),
    ('aiScan', 'reviewed'),
    ('aiScan', 'needsReview'),
  ],
  TourScene.video: [('video', 'badge'), ('portal', 'bookDoctor')],
  TourScene.videoFee: [('videoFee', 'clinicTitle'), ('video', 'feeReceived')],
  TourScene.bill: [
    ('desk', 'invoice'),
    ('revamp', 'consultationTab'),
    ('rx', 'medicines'),
    ('revamp', 'collected'),
    ('videoFee', 'status_paid'),
  ],
  TourScene.offline: [
    ('desk', 'todayAppointments'),
    ('revamp', 'patients'),
    ('revamp', 'history'),
    ('rx', 'title'),
  ],
  TourScene.booking: [
    ('revamp', 'bookAnAppointment'),
    ('portal', 'bookDoctor'),
    ('portal', 'bookConfirm'),
  ],
  TourScene.visits: [
    ('portal', 'upcomingVisit'),
    ('portal', 'reschedule'),
    ('portal', 'cancelVisit'),
  ],
  TourScene.records: [
    ('portal', 'recordsTitle'),
    ('rx', 'title'),
    ('portal', 'currentMedications'),
    ('portal', 'billingTitle'),
  ],
  TourScene.messages: [
    ('portal', 'messagesTitle'),
    ('portal', 'bookBefore1Hint'),
    ('portal', 'replied'),
  ],
};

/// The coloured panel behind every picture in the guide.
class TourHero extends StatelessWidget {
  const TourHero({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primaryDark, AppColors.primary],
        ),
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      // A picture keeps its proportions, whatever the text size.
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: MediaQuery.withNoTextScaling(
          child: FittedBox(fit: BoxFit.scaleDown, child: child),
        ),
      ),
    ),
  );
}

/// Draws [scene] as a phone screen whose parts appear one after another.
class TourPicture extends StatefulWidget {
  const TourPicture(this.scene, {super.key});
  final TourScene scene;

  @override
  State<TourPicture> createState() => _TourPictureState();
}

class _TourPictureState extends State<TourPicture>
    with SingleTickerProviderStateMixin {
  late final _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _entrance.value = 1;
    } else if (_entrance.isDismissed) {
      _entrance.forward();
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  String _label(int index) {
    final (space, key) = tourSceneLabels[widget.scene]![index];
    return context.tr(space, key);
  }

  /// Fades and lifts part number [place] of the picture into view.
  Widget _appear(int place, Widget child) {
    final start = (place * 0.17).clamp(0.0, 0.7);
    final part = CurvedAnimation(
      parent: _entrance,
      curve: Interval(start, start + 0.3, curve: Curves.easeOut),
    );
    return FadeTransition(
      opacity: part,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0, 0.3),
          end: Offset.zero,
        ).animate(part),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Container(
    width: 280,
    height: 300,
    padding: const EdgeInsets.all(6),
    decoration: BoxDecoration(
      color: AppColors.ink,
      borderRadius: BorderRadius.circular(AppRadius.xl),
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: ColoredBox(
        color: AppColors.canvas,
        child: widget.scene == TourScene.video ? _video() : _screen(),
      ),
    ),
  );

  Widget _screen() {
    final (icon, parts) = switch (widget.scene) {
      TourScene.queue => (Icons.groups_outlined, _queue()),
      TourScene.prescription => (Icons.edit_note, _prescription()),
      TourScene.ai => (Icons.auto_awesome, _ai()),
      TourScene.videoFee => (Icons.videocam_outlined, _videoFee()),
      TourScene.bill => (Icons.receipt_long_outlined, _bill()),
      TourScene.offline => (Icons.cloud_off, _offline()),
      TourScene.booking => (Icons.calendar_month_outlined, _booking()),
      TourScene.visits => (Icons.event_available_outlined, _visits()),
      TourScene.records => (Icons.folder_shared_outlined, _records()),
      TourScene.messages => (Icons.chat_bubble_outline, _messages()),
      TourScene.video => (Icons.videocam, const <Widget>[]),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: AppColors.softLine,
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(icon, size: 20, color: AppColors.primaryDark),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: _Line(_label(0), strong: true)),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (place, part) in parts.indexed) _appear(place, part),
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _queue() => [
    for (final (number, status, tone) in [
      ('11', 2, AppStatusTone.positive),
      ('12', 3, AppStatusTone.info),
      ('13', 4, AppStatusTone.warning),
    ])
      _Tile(
        leading: _Badge(number, active: status == 3),
        text: '${_label(1)} $number',
        trailing: AppStatusPill(_label(status), tone: tone),
      ),
  ];

  List<Widget> _prescription() => [
    _Tile(leading: const _Glyph(Icons.fact_check_outlined), text: _label(1)),
    _Tile(
      leading: const _Glyph(Icons.medication_outlined),
      text: _label(2),
      detail: '1 – 0 – 1',
    ),
    _Tile(leading: const _Glyph(Icons.event_repeat), text: _label(3)),
    _Action(Icons.draw_outlined, _label(4)),
  ];

  List<Widget> _ai() => [
    Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const _Glyph(Icons.document_scanner_outlined),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 6),
          child: Icon(Icons.arrow_forward, size: 18, color: AppColors.inkMuted),
        ),
        Flexible(child: AppStatusPill(_label(1), tone: AppStatusTone.info)),
      ],
    ),
    // Test names and units are written this way in every language.
    _Tile(text: 'Hb  13.2 g/dL', trailing: AppStatusPill(_label(2))),
    _Tile(text: 'TSH  2.1 mIU/L', trailing: AppStatusPill(_label(2))),
    _Tile(
      text: 'HbA1c  6.4 %',
      trailing: AppStatusPill(_label(3), tone: AppStatusTone.warning),
    ),
  ];

  List<Widget> _videoFee() => [
    const Center(
      child: Text(
        '₹300',
        style: TextStyle(
          color: AppColors.ink,
          fontSize: AppFontSize.subheading,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    Center(
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: AppColors.line),
        ),
        child: const Icon(Icons.qr_code_2, size: 88, color: AppColors.ink),
      ),
    ),
    _Action(Icons.check, _label(1)),
  ];

  List<Widget> _bill() => [
    _Tile(text: _label(1), trailing: const _Line('₹500', strong: true)),
    _Tile(text: _label(2), trailing: const _Line('₹240', strong: true)),
    _Tile(
      leading: const _Glyph(Icons.payments_outlined),
      text: _label(3),
      detail: '₹740',
      trailing: AppStatusPill(_label(4)),
    ),
  ];

  List<Widget> _offline() => [
    for (final (index, icon) in [
      (1, Icons.people_outline),
      (2, Icons.history),
      (3, Icons.description_outlined),
    ])
      _Tile(
        leading: _Glyph(icon),
        text: _label(index),
        trailing: const Icon(
          Icons.check_circle,
          size: 20,
          color: AppColors.primary,
        ),
      ),
  ];

  List<Widget> _booking() => [
    _Tile(
      leading: const _Glyph(Icons.medical_services_outlined),
      text: _label(1),
    ),
    Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (final day in ['12', '13', '14', '15'])
          _Badge(day, active: day == '13', size: 46),
      ],
    ),
    Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (final time in ['10:00', '10:30', '11:00'])
          _Badge(time, active: time == '10:30', size: 34, width: 72),
      ],
    ),
    _Action(Icons.check, _label(2)),
  ];

  List<Widget> _visits() => [
    const Row(
      children: [
        _Badge('13', active: true, size: 60),
        SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Line('10:30', strong: true),
              SizedBox(height: AppSpacing.sm),
              _Bar(110),
            ],
          ),
        ),
      ],
    ),
    _Tile(leading: const _Glyph(Icons.edit_calendar_outlined), text: _label(1)),
    _Tile(leading: const _Glyph(Icons.event_busy_outlined), text: _label(2)),
  ];

  List<Widget> _records() => [
    for (final (index, icon) in [
      (1, Icons.description_outlined),
      (2, Icons.medication_outlined),
      (3, Icons.receipt_long_outlined),
    ])
      _Tile(
        leading: _Glyph(icon),
        text: _label(index),
        trailing: const Icon(
          Icons.chevron_right,
          size: 20,
          color: AppColors.inkMuted,
        ),
      ),
  ];

  List<Widget> _messages() => [
    const Align(
      alignment: Alignment.centerRight,
      child: _Bubble(
        mine: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Bar(130, light: true),
            SizedBox(height: AppSpacing.sm),
            _Bar(80, light: true),
          ],
        ),
      ),
    ),
    Align(
      alignment: Alignment.centerLeft,
      child: _Bubble(child: _Line(_label(1), lines: 3)),
    ),
    Align(alignment: Alignment.centerLeft, child: AppStatusPill(_label(2))),
  ];

  Widget _video() => Stack(
    fit: StackFit.expand,
    children: [
      const ColoredBox(color: AppColors.softLine),
      const Align(
        alignment: Alignment(0, -0.25),
        child: CircleAvatar(
          radius: 58,
          backgroundColor: AppColors.surface,
          child: Icon(Icons.person, size: 88, color: AppColors.primary),
        ),
      ),
      Positioned(
        left: 12,
        top: 12,
        child: AppStatusPill('${_label(0)} · ${_label(1)}'),
      ),
      Positioned(
        right: 12,
        top: 12,
        child: _appear(
          1,
          Container(
            width: 62,
            height: 82,
            decoration: BoxDecoration(
              color: AppColors.primaryDark,
              borderRadius: BorderRadius.circular(AppRadius.lg),
              border: Border.all(color: AppColors.surface, width: 2),
            ),
            child: const Icon(
              Icons.person,
              size: 42,
              color: AppColors.softLine,
            ),
          ),
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        bottom: 16,
        child: _appear(
          2,
          const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _CallButton(Icons.mic, AppColors.primaryDark),
              SizedBox(width: AppSpacing.md),
              _CallButton(Icons.videocam, AppColors.primaryDark),
              SizedBox(width: AppSpacing.md),
              _CallButton(Icons.call_end, AppColors.danger),
            ],
          ),
        ),
      ),
    ],
  );
}

class _Line extends StatelessWidget {
  const _Line(this.text, {this.strong = false, this.lines = 1});
  final String text;
  final bool strong;
  final int lines;

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: lines,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: AppColors.ink,
      fontSize: AppFontSize.body,
      height: 1.4,
      fontWeight: strong ? FontWeight.w600 : FontWeight.w500,
    ),
  );
}

class _Tile extends StatelessWidget {
  const _Tile({this.leading, required this.text, this.detail, this.trailing});
  final Widget? leading;
  final String text;
  final String? detail;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppSpacing.sm),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadius.md),
      border: Border.all(color: AppColors.softLine),
    ),
    child: Row(
      children: [
        if (leading case final leading?) ...[
          leading,
          const SizedBox(width: AppSpacing.sm),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Line(text),
              if (detail case final detail?) _Line(detail, strong: true),
            ],
          ),
        ),
        if (trailing case final trailing?) ...[
          const SizedBox(width: AppSpacing.sm),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 110),
            child: trailing,
          ),
        ],
      ],
    ),
  );
}

class _Glyph extends StatelessWidget {
  const _Glyph(this.icon);
  final IconData icon;

  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: 16,
    backgroundColor: AppColors.soft,
    child: Icon(icon, size: 18, color: AppColors.primary),
  );
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, {this.active = false, this.size = 32, this.width})
    : large = size > 50;
  final String text;
  final bool active;
  final double size;
  final double? width;
  final bool large;

  @override
  Widget build(BuildContext context) => Container(
    width: width ?? size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: active ? AppColors.primary : AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadius.md),
      border: Border.all(color: AppColors.primary),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: active ? AppColors.inverse : AppColors.primary,
        fontSize: large ? AppFontSize.subheading : AppFontSize.bodyLarge,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _Action extends StatelessWidget {
  const _Action(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: AppColors.primary,
      borderRadius: BorderRadius.circular(AppRadius.md),
    ),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 18, color: AppColors.inverse),
        const SizedBox(width: AppSpacing.sm),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.inverse,
              fontSize: AppFontSize.body,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Stands for a line of writing.
class _Bar extends StatelessWidget {
  const _Bar(this.width, {this.light = false});
  final double width;
  final bool light;

  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: 8,
    decoration: BoxDecoration(
      color: light ? AppColors.softLine : AppColors.line,
      borderRadius: BorderRadius.circular(AppRadius.pill),
    ),
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.child, this.mine = false});
  final Widget child;
  final bool mine;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(maxWidth: 200),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: mine ? AppColors.primary : AppColors.surface,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      border: Border.all(color: mine ? AppColors.primary : AppColors.line),
    ),
    child: child,
  );
}

class _CallButton extends StatelessWidget {
  const _CallButton(this.icon, this.color);
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: 23,
    backgroundColor: color,
    child: Icon(icon, size: 24, color: AppColors.inverse),
  );
}
