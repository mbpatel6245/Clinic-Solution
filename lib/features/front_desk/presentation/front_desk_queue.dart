import 'package:flutter/material.dart';
import '../../../core/design/app_theme.dart';
import '../../../l10n/ui_text.dart';
import '../../../core/design/uvilo_theme.dart';
import '../../../core/design/revamp_labels.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../data/datasources/enterprise_models.dart';
import '../../../ui/widgets/app_design.dart';
import '../../patients/presentation/patient_labels.dart';
import '../../video_consult/presentation/video_buttons.dart';
import '../../waiting_room/domain/token_board.dart';
import 'complete_booking_dialog.dart';
import 'front_desk_components.dart';

class FrontDeskQueue extends StatefulWidget {
  const FrontDeskQueue({
    super.key,
    required this.items,
    required this.onAction,
    this.onReviewedArrival,
    this.onRegister,
    this.onAppointments,
    this.onTokenScreen,
    this.onCallToken,
    this.canPrescribe = false,
    this.loading = false,
    this.hasError = false,
    this.now,
    this.clinic = const ClinicProfile(id: '', name: ''),
  });
  final List<AppointmentModel> items;
  final Future<void> Function(AppointmentModel, String) onAction;
  final Future<void> Function(AppointmentModel)? onReviewedArrival;

  /// Calls a checked-in patient's token on the waiting-room screen.
  final Future<void> Function(AppointmentModel)? onCallToken;
  final VoidCallback? onRegister, onAppointments, onTokenScreen;
  final bool canPrescribe, loading, hasError;
  final DateTime? now;
  final ClinicProfile clinic;
  @override
  State<FrontDeskQueue> createState() => _FrontDeskQueueState();
}

class _FrontDeskQueueState extends State<FrontDeskQueue> {
  String _query = '', _stage = 'active';
  String? _selected;
  bool _name = false, _contact = false, _consent = false, _busy = false;
  String? _reviewId;
  String identity(AppointmentModel a) =>
      '${a.id}:${a.patientId}:${a.patientName}:${a.phone}';
  void check(AppointmentModel a, int field, bool value) => setState(() {
    if (_reviewId != identity(a)) {
      _name = false;
      _contact = false;
      _consent = false;
    }
    _reviewId = identity(a);
    if (field == 0) _name = value;
    if (field == 1) _contact = value;
    if (field == 2) _consent = value;
  });
  void select(AppointmentModel a) => setState(() {
    _selected = a.id;
    _name = false;
    _contact = false;
    _consent = false;
  });
  Future<void> action(
    AppointmentModel a,
    String value, {
    bool reviewed = false,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (value == 'call' && widget.onCallToken != null) {
        await widget.onCallToken!(a);
      } else if (reviewed && widget.onReviewedArrival != null) {
        await widget.onReviewedArrival!(a);
      } else {
        await widget.onAction(a, value);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(RevampLabels.of(context).text('saveError'))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = DeskLabels.of(context),
        l = RevampLabels.of(context),
        p = PatientLabels.of(context);
    final day = deskDay(
      widget.items,
      widget.clinic,
      widget.now ?? DateTime.now(),
    );
    final live = day.where((a) => a.status == 'confirmed').toList();
    final scheduled = day
        .where((a) => ['booked', 'pending'].contains(a.status))
        .toList();
    final done = day.where((a) => a.status == 'completed').length;
    final tokens = TokenBoard.tokensFor(
      day,
      widget.clinic,
      widget.now ?? DateTime.now(),
    );
    final rows = day.where((a) {
      final matches = switch (_stage) {
        'active' => ['booked', 'pending', 'confirmed'].contains(a.status),
        'completed' => a.status == 'completed',
        _ => a.status == _stage,
      };
      return matches &&
          '${a.patientName} ${a.patientId} ${a.phone}'.toLowerCase().contains(
            _query.toLowerCase().trim(),
          );
    }).toList();
    final selected =
        rows.where((a) => a.id == _selected).firstOrNull ?? rows.firstOrNull;
    Widget link(String label, VoidCallback? onPressed, {Widget? icon}) =>
        OutlinedButton.icon(
          onPressed: onPressed,
          icon:
              icon ?? const DeskIcon('imgCalendarDays', queue: true, size: 16),
          label: Text(label),
        );
    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeskPanel(
          title: d('todayArrivals'),
          trailing: widget.onAppointments == null
              ? null
              : TextButton(
                  onPressed: widget.onAppointments,
                  child: Text(d('calendar')),
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in [
                    ('active', '${l.text('live')} / ${l.text('scheduled')}'),
                    ('completed', d('completed')),
                    ('cancelled', l.text('cancelled')),
                    ('no_show', l.text('noShow')),
                  ])
                    ChoiceChip(
                      label: Text(entry.$2),
                      selected: _stage == entry.$1,
                      onSelected: _busy
                          ? null
                          : (_) => setState(() => _stage = entry.$1),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              if (widget.loading)
                const LinearProgressIndicator()
              else if (widget.hasError)
                Text(l.text('loadError'))
              else if (rows.isEmpty)
                Text(day.isEmpty ? d('noneToday') : l.text('noQueue'))
              else
                DeskAppointmentTable(
                  items: rows,
                  tokens: tokens,
                  clinic: widget.clinic,
                  selectedId: selected?.id,
                  onSelect: _busy ? null : select,
                  actions: (a) => TextButton(
                    onPressed: _busy ? null : () => select(a),
                    child: Text(
                      "${d('choose')} →",
                      style: const TextStyle(
                        fontSize: AppFontSize.caption,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        DeskPanel(
          title: d('arrival'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (selected != null) ...[
                Text(
                  [
                    selected.patientName,
                    selected.phone,
                  ].where((v) => v.isNotEmpty).join(' · '),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    const DeskIcon('imgCircleCheck', queue: true),
                    Text(
                      '${l.text('checkIn')}: ${selected.arrivalAt == null ? d('notRecorded') : deskTime(context, widget.clinic, selected.arrivalAt!)}',
                    ),
                    if (selected.isVideo) const VideoBadge(),
                    if (tokens[selected.id] != null)
                      Text(
                        '${context.tr('tokens', 'token')} ${tokens[selected.id]}',
                        key: const ValueKey('desk-token'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  selected.practitionerName.isEmpty
                      ? p('unassigned')
                      : selected.practitionerName,
                ),
                if (_busy)
                  const LinearProgressIndicator()
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (selected.status == 'confirmed' && widget.canPrescribe)
                        FilledButton(
                          onPressed: () => action(selected, 'prescribe'),
                          child: Text(l.text('startVisit')),
                        ),
                      if (selected.status == 'confirmed' &&
                          widget.onCallToken != null &&
                          tokens[selected.id] != null)
                        OutlinedButton.icon(
                          key: const ValueKey('desk-call-token'),
                          onPressed: () => action(selected, 'call'),
                          icon: const Icon(Icons.campaign_outlined, size: 18),
                          label: Text(
                            selected.calledAt == null
                                ? context.tr('tokens', 'callToken')
                                : context.tr('tokens', 'callAgain'),
                          ),
                        ),
                      if (widget.clinic.id.isNotEmpty &&
                          VideoSetupButton.shows(selected))
                        VideoSetupButton(
                          visit: selected,
                          clinicId: widget.clinic.id,
                        ),
                      if (widget.clinic.id.isNotEmpty &&
                          widget.canPrescribe &&
                          VideoJoinButton.shows(selected))
                        VideoJoinButton(
                          visit: selected,
                          clinicId: widget.clinic.id,
                          now: widget.now,
                        ),
                      if (selected.status == 'confirmed')
                        OutlinedButton(
                          onPressed: () => action(selected, 'completed'),
                          child: Text(d('markDone')),
                        ),
                      if ([
                        'booked',
                        'pending',
                        'confirmed',
                      ].contains(selected.status))
                        TextButton(
                          onPressed: () => action(selected, 'cancelled'),
                          child: Text(d('cancelVisit')),
                        ),
                    ],
                  ),
              ] else
                Text(d('select')),
            ],
          ),
        ),
        if (selected != null &&
            selected.arrivalAt == null &&
            ['booked', 'pending'].contains(selected.status)) ...[
          const SizedBox(height: 20),
          DeskPanel(
            title: d('noShow'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(d('noShowHint')),
                TextButton(
                  onPressed: _busy ? null : () => action(selected, 'no_show'),
                  child: Text(d('markNoShow')),
                ),
              ],
            ),
          ),
        ],
      ],
    );
    final side = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DeskPanel(
          title: d('find'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                decoration: InputDecoration(hintText: d('search')),
                onChanged: _busy
                    ? null
                    : (v) => setState(() {
                        _query = v;
                        _reviewId = null;
                      }),
              ),
              const SizedBox(height: 16),
              if (selected == null)
                Text(d('select'))
              else ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: UviloTheme.canvas,
                    border: Border.all(color: UviloTheme.border),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        selected.patientName,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(selected.phone),
                      Text(
                        deskTime(context, widget.clinic, selected.scheduledAt),
                      ),
                    ],
                  ),
                ),
                if (widget.clinic.operationalV2 &&
                    bookingIncomplete(selected)) ...[
                  const SizedBox(height: 12),
                  Text(context.tr('desk', 'completeNeeded')),
                  const SizedBox(height: 12),
                  FilledButton(
                    key: const ValueKey('desk-complete-booking'),
                    onPressed: _busy
                        ? null
                        : () => action(selected, 'complete'),
                    child: Text(context.tr('desk', 'completeTitle')),
                  ),
                ] else if (['booked', 'pending'].contains(selected.status)) ...[
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _reviewId == identity(selected) && _name,
                    onChanged: _busy
                        ? null
                        : (v) => check(selected, 0, v ?? false),
                    title: Text(p('nameChecked')),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _reviewId == identity(selected) && _contact,
                    onChanged: _busy
                        ? null
                        : (v) => check(selected, 1, v ?? false),
                    title: Text(p('contactChecked')),
                  ),
                  const Divider(),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _reviewId == identity(selected) && _consent,
                    onChanged: _busy
                        ? null
                        : (v) => check(selected, 2, v ?? false),
                    title: Text(p('arrivalConsent')),
                  ),
                  Text(p('arrivalHint')),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    key: const ValueKey('desk-confirm-arrival'),
                    onPressed:
                        _busy ||
                            _reviewId != identity(selected) ||
                            !_name ||
                            !_contact ||
                            !_consent
                        ? null
                        : () => action(selected, 'confirmed', reviewed: true),
                    icon: const DeskIcon('imgCheck', queue: true, size: 16),
                    label: Text(p('checkIn')),
                  ),
                ],
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: UviloTheme.soft,
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const DeskIcon('imgShieldCheck', queue: true, size: 16),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  d('scope'),
                  style: const TextStyle(fontSize: AppFontSize.label),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    return Theme(
      data: Theme.of(context),
      child: AppPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 16,
              runSpacing: 12,
              children: [
                Text(
                  d('arrivalHeading'),
                  style: TextStyle(
                    fontSize: appPageTitleSize(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    if (widget.onTokenScreen != null)
                      link(
                        context.tr('tokens', 'openScreen'),
                        widget.onTokenScreen,
                        icon: const Icon(Icons.tv_outlined, size: 16),
                      ),
                    if (widget.onRegister != null)
                      link(
                        l.text('walkIn'),
                        widget.onRegister,
                        icon: const Icon(
                          Icons.person_add_alt_1_outlined,
                          size: 16,
                        ),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${widget.clinic.name} · ${widget.clinic.timezone}',
              style: const TextStyle(color: UviloTheme.muted),
            ),
            const SizedBox(height: 24),
            DeskMetrics(
              values: [
                (
                  d('today'),
                  widget.hasError || widget.loading ? '—' : '${day.length}',
                ),
                (
                  d('waiting'),
                  widget.hasError || widget.loading ? '—' : '${live.length}',
                ),
                (
                  d('upcoming'),
                  widget.hasError || widget.loading
                      ? '—'
                      : '${scheduled.length}',
                ),
                (
                  d('completed'),
                  widget.hasError || widget.loading ? '—' : '$done',
                ),
              ],
            ),
            const SizedBox(height: 24),
            DeskColumns(main: main, side: side),
            const SizedBox(height: 24),
            Text(
              d('footer'),
              style: const TextStyle(
                fontSize: AppFontSize.micro,
                color: UviloTheme.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
