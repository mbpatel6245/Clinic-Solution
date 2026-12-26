import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../../data/datasources/clinical_models.dart';
import '../../../../data/datasources/enterprise_models.dart';
import '../../../../services/session_controller.dart';
import '../../../../l10n/generated/app_localizations.dart';
import '../../../../services/firestore_services.dart';
import '../../../../core/platform/app_check_setup.dart';
import '../../../../core/platform/public_booking_client.dart';
import '../../../../core/platform/tab_storage.dart';
import '../../../../features/public_site/data/public_clinic_repository.dart';
import '../../../../l10n/ui_text.dart';
import '../../../../features/patient_portal/data/patient_portal_repository.dart';
import '../../../../features/patient_portal/presentation/patient_portal_pages.dart';
import '../revamp/appointment_booking.dart';
import '../../../../core/design/app_theme.dart';
import '../../../../core/utils/form_checks.dart';
import '../../../widgets/app_design.dart';

class TabAppointments extends StatefulWidget {
  const TabAppointments({
    super.key,
    this.patientOnly = false,
    this.showList = false,
    this.onOpenPatient,
    this.onManageSchedule,
    this.initialPatient,
    this.onOpenMessages,
    this.bookRequests = 0,
  });

  /// Opens the booking form each time this number grows.
  final int bookRequests;

  final bool patientOnly;

  /// Patients: opens the portal messages page.
  final VoidCallback? onOpenMessages;
  final bool showList;
  final ValueChanged<PatientModel>? onOpenPatient;
  final VoidCallback? onManageSchedule;
  final PatientModel? initialPatient;

  @override
  State<TabAppointments> createState() => _TabAppointmentsState();
}

class _TabAppointmentsState extends State<TabAppointments> {
  String _filter = 'upcoming';

  @override
  void initState() {
    super.initState();
    if (widget.bookRequests > 0) _bookSoon();
  }

  @override
  void didUpdateWidget(TabAppointments old) {
    super.didUpdateWidget(old);
    if (widget.bookRequests > old.bookRequests) _bookSoon();
  }

  void _bookSoon() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _openBooking();
  });

  Future<void> _openBooking([AppointmentModel? appointment]) async {
    final session = context.read<SessionController>();
    ClinicProfile? clinic;
    if (appointment == null) {
      // Without the hours the form still works, it only offers any time.
      clinic = await context
          .read<FirebaseFireStore>()
          .streamActiveClinic()
          .first
          .timeout(const Duration(seconds: 3))
          .then<ClinicProfile?>((c) => c)
          .catchError((Object _) => null);
      if (!mounted) return;
    }
    final saved = await showDialog<bool>(
      context: context,
      // A stray tap beside the form must not throw away what was typed.
      barrierDismissible: false,
      builder: (_) => _AppointmentForm(
        appointment: appointment,
        checkTime: widget.patientOnly && appointment == null
            ? PatientPortalRepository(session.activeClinicId).timeTaken
            : null,
        hours: clinic == null
            ? null
            : BookingHours(
                opens: clinic.openingTime,
                closes: clinic.closingTime,
                days: clinic.workingDays,
              ),
        name: widget.patientOnly ? session.displayName : '',
        email: widget.patientOnly
            ? ClinicAuth.instance.currentUser?.email ?? ''
            : '',
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.appointmentBooked),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    if (widget.patientOnly) {
      return PatientAppointmentsPage(
        onBook: _openBooking,
        onOpenMessages: widget.onOpenMessages,
      );
    }
    if (!widget.showList) {
      return AppointmentBooking(
        initialPatient: widget.initialPatient,
        onOpenPatient: widget.onOpenPatient,
        onManageSchedule: widget.onManageSchedule,
        onViewAppointments: () => Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => Scaffold(
              appBar: AppBar(title: Text(strings.appointments)),
              body: const TabAppointments(showList: true),
            ),
          ),
        ),
      );
    }
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                AppHeading(
                  level: 1,
                  child: Text(
                    strings.appointments,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                FilledButton.icon(
                  onPressed: widget.patientOnly
                      ? _openBooking
                      : () => Navigator.maybePop(context),
                  icon: const Icon(Icons.add),
                  label: Text(strings.bookAppointment),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                _FilterChip(
                  label: strings.upcoming,
                  value: 'upcoming',
                  selected: _filter,
                  onSelected: (value) => setState(() => _filter = value),
                ),
                _FilterChip(
                  label: strings.today,
                  value: 'today',
                  selected: _filter,
                  onSelected: (value) => setState(() => _filter = value),
                ),
                _FilterChip(
                  label: strings.allStatuses,
                  value: 'all',
                  selected: _filter,
                  onSelected: (value) => setState(() => _filter = value),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: StreamBuilder<List<AppointmentModel>>(
                stream: widget.patientOnly
                    ? context
                          .read<FirebaseFireStore>()
                          .streamAppointmentsForUser(
                            ClinicAuth.instance.currentUser?.uid ?? '',
                          )
                    : context.read<FirebaseFireStore>().streamAppointments(),
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return _EmptyAppointments(
                      message: '${strings.errorMessage}\n${snapshot.error}',
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: AppSpinner());
                  }
                  final now = DateTime.now();
                  final startToday = DateTime(now.year, now.month, now.day);
                  final endToday = startToday.add(const Duration(days: 1));
                  final appointments = snapshot.data!.where((item) {
                    if (_filter == 'today') {
                      return !item.scheduledAt.isBefore(startToday) &&
                          item.scheduledAt.isBefore(endToday);
                    }
                    if (_filter == 'upcoming') {
                      return item.scheduledAt.isAfter(now) &&
                          item.status != 'cancelled';
                    }
                    return true;
                  }).toList();
                  if (appointments.isEmpty) {
                    return _EmptyAppointments(message: strings.noAppointments);
                  }
                  return ListView.separated(
                    itemCount: appointments.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (context, index) => _AppointmentCard(
                      appointment: appointments[index],
                      patientOnly: widget.patientOnly,
                      onEdit: () => _openBooking(appointments[index]),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.value,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final String value;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected == value,
      onSelected: (_) => onSelected(value),
    );
  }
}

class _AppointmentCard extends StatelessWidget {
  const _AppointmentCard({
    required this.appointment,
    required this.onEdit,
    required this.patientOnly,
  });

  final AppointmentModel appointment;
  final VoidCallback onEdit;
  final bool patientOnly;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final locale = Localizations.localeOf(context).toString();
    final date = DateFormat.yMMMd(locale).format(appointment.scheduledAt);
    final time = DateFormat.jm(locale).format(appointment.scheduledAt);
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: Container(
          width: 58,
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${appointment.scheduledAt.day}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(DateFormat.MMM(locale).format(appointment.scheduledAt)),
            ],
          ),
        ),
        title: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(appointment.patientName),
            Chip(
              visualDensity: VisualDensity.compact,
              label: Text(_statusLabel(strings, appointment.status)),
            ),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Text(
            [
              '$date, $time',
              appointment.doctorName,
              appointment.phone,
              appointment.reason,
            ].where((value) => value.isNotEmpty).join(' • '),
          ),
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (action) => _handleAction(context, action),
          itemBuilder: (context) => [
            PopupMenuItem(value: 'edit', child: Text(strings.update)),
            if (!patientOnly) ...[
              PopupMenuItem(value: 'confirmed', child: Text(strings.confirmed)),
              PopupMenuItem(
                value: 'completed',
                child: Text(strings.markComplete),
              ),
            ],
            PopupMenuItem(value: 'cancelled', child: Text(strings.cancelled)),
            if (context.read<SessionController>().canDeleteRecords)
              PopupMenuItem(value: 'delete', child: Text(strings.delete)),
          ],
        ),
      ),
    );
  }

  Future<void> _handleAction(BuildContext context, String action) async {
    if (action == 'edit') {
      onEdit();
      return;
    }
    final service = context.read<FirebaseFireStore>();
    if (action != 'delete') {
      await service.updateAppointmentStatus(appointment.id, action);
      return;
    }
    final strings = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.delete),
        content: Text(strings.confirmDelete),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(strings.delete),
          ),
        ],
      ),
    );
    if (confirmed == true) await service.removeAppointment(appointment.id);
  }

  String _statusLabel(AppLocalizations strings, String value) =>
      switch (value) {
        'confirmed' => strings.confirmed,
        'completed' => strings.completed,
        'cancelled' => strings.cancelled,
        _ => strings.booked,
      };
}

/// Signed-out booking for a published clinic page. It fills a page of its own
/// rather than a dialog, and remembers what was typed for this browser tab, so
/// a stray tap, the back button or a reload does not lose it.
class PublicBookingForm extends StatelessWidget {
  const PublicBookingForm({
    super.key,
    required this.clinicId,
    required this.onClose,
    this.doctors = const [],
    this.hours,
    this.submit,
  });

  final String clinicId;
  final VoidCallback onClose;
  final List<PublicDoctor> doctors;
  final BookingHours? hours;

  /// Tests replace the network with this.
  final Future<void> Function(AppointmentModel appointment)? submit;

  @override
  Widget build(BuildContext context) => _AppointmentForm(
    publicClinicId: clinicId,
    publicDoctors: doctors,
    hours: hours,
    onClose: onClose,
    submit: submit,
  );
}

/// When a clinic sees patients, so the form only offers times it is open.
class BookingHours {
  const BookingHours({
    required this.opens,
    required this.closes,
    required this.days,
  });
  final String opens, closes;
  final Iterable<int> days;

  /// How far ahead the clinic takes online bookings.
  static const daysAhead = 90;
  static const _step = 15;

  static int? _minutes(String time) {
    final parts = time.split(':').map(int.tryParse).toList();
    return parts.length == 2 && !parts.contains(null)
        ? parts[0]! * 60 + parts[1]!
        : null;
  }

  bool get usable {
    final from = _minutes(opens), to = _minutes(closes);
    return from != null && to != null && to - from >= _step && days.isNotEmpty;
  }

  /// The times a patient can still choose on [day].
  List<TimeOfDay> times(DateTime day, DateTime now) {
    if (!usable || !days.contains(day.weekday)) return const [];
    return [
      for (var m = _minutes(opens)!; m + _step <= _minutes(closes)!; m += _step)
        if (DateTime(day.year, day.month, day.day, 0, m).isAfter(now))
          TimeOfDay(hour: m ~/ 60, minute: m % 60),
    ];
  }

  /// The first day from [now] with a time left.
  DateTime? firstDay(DateTime now) {
    for (var i = 0; i < daysAhead; i++) {
      final day = DateTime(now.year, now.month, now.day + i);
      if (times(day, now).isNotEmpty) return day;
    }
    return null;
  }
}

/// The booking dialog (Figma 15 and 16) with a stand-in save, for tests.
@visibleForTesting
Widget bookingFormForTesting({
  required Future<void> Function(AppointmentModel appointment) submit,
  String clinicId = '',
  List<PublicDoctor> doctors = const [],
  BookingHours? hours,
}) => _AppointmentForm(
  publicClinicId: clinicId,
  publicDoctors: doctors,
  hours: hours,
  submit: submit,
);

class _AppointmentForm extends StatefulWidget {
  const _AppointmentForm({
    this.appointment,
    this.publicClinicId = '',
    this.publicDoctors = const [],
    this.submit,
    this.checkTime,
    this.onClose,
    this.hours,
    this.name = '',
    this.email = '',
  });

  final BookingHours? hours;

  /// What we already know about a signed-in patient.
  final String name, email;

  final AppointmentModel? appointment;

  /// Set when the form is a page instead of a dialog.
  final VoidCallback? onClose;

  /// Tests replace the network or Firestore save with this.
  final Future<void> Function(AppointmentModel appointment)? submit;

  /// Asks whether a signed-in patient's chosen time is already booked.
  final Future<bool> Function(DateTime start)? checkTime;
  final String publicClinicId;

  /// Doctors listed on the clinic's public page. The patient may pick one;
  /// "Any doctor" leaves the choice to reception.
  final List<PublicDoctor> publicDoctors;

  @override
  State<_AppointmentForm> createState() => _AppointmentFormState();
}

class _AppointmentFormState extends State<_AppointmentForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  bool _notificationConsent = false;
  late final TextEditingController _reason;
  late final TextEditingController _notes;
  late DateTime _date;
  late TimeOfDay _time;
  String _doctorId = '';
  bool _saving = false;
  String? _error;

  /// A new booking shows the Figma 16 confirmation before closing.
  bool _done = false;

  @override
  void initState() {
    super.initState();
    final item = widget.appointment;
    _name = TextEditingController(text: item?.patientName ?? widget.name);
    _phone = TextEditingController(text: item?.phone ?? '');
    _email = TextEditingController(text: item?.email ?? widget.email);
    _notificationConsent = item?.notificationConsent ?? false;
    _reason = TextEditingController(text: item?.reason ?? '');
    _notes = TextEditingController(text: item?.notes ?? '');
    final scheduled =
        item?.scheduledAt ?? DateTime.now().add(const Duration(hours: 1));
    _date = DateTime(scheduled.year, scheduled.month, scheduled.day);
    _time = TimeOfDay.fromDateTime(scheduled);
    final day = item == null ? _hours?.firstDay(DateTime.now()) : null;
    if (day != null) {
      _date = day;
      _time = _hours!.times(day, DateTime.now()).first;
    }
    if (_isPage) {
      _restoreDraft();
      for (final field in _fields.values) {
        field.addListener(_saveDraftSoon);
      }
      // Leaving the browser tab: it may be reloaded when they come back.
      _lifecycle = AppLifecycleListener(onInactive: _saveDraft);
    }
  }

  bool get _isPage => widget.onClose != null;

  void _close([bool? saved]) =>
      _isPage ? widget.onClose!() : Navigator.pop(context, saved);

  // ---- What a visitor typed, kept for this browser tab only.

  static const _draftLife = Duration(minutes: 30);
  Timer? _draftTimer;
  AppLifecycleListener? _lifecycle;

  String get _draftKey => 'booking-draft:${widget.publicClinicId}';

  Map<String, TextEditingController> get _fields => {
    'name': _name,
    'phone': _phone,
    'email': _email,
    'reason': _reason,
    'notes': _notes,
  };

  bool get _typed => _fields.values.any((f) => f.text.trim().isNotEmpty);

  void _saveDraftSoon() {
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 300), _saveDraft);
  }

  void _saveDraft() {
    _draftTimer?.cancel();
    if (_done) return;
    writeTabValue(
      _draftKey,
      !_typed
          ? null
          : jsonEncode({
              for (final MapEntry(:key, :value) in _fields.entries)
                key: value.text,
              'consent': _notificationConsent,
              'doctor': _doctorId,
              'at': DateTime(
                _date.year,
                _date.month,
                _date.day,
                _time.hour,
                _time.minute,
              ).toIso8601String(),
              'saved': DateTime.now().toIso8601String(),
            }),
    );
  }

  void _restoreDraft() {
    try {
      final draft =
          jsonDecode(readTabValue(_draftKey) ?? '') as Map<String, dynamic>;
      final now = DateTime.now();
      if (now.difference(DateTime.parse('${draft['saved']}')) > _draftLife) {
        writeTabValue(_draftKey, null);
        return;
      }
      for (final MapEntry(:key, :value) in _fields.entries) {
        value.text = '${draft[key] ?? ''}';
      }
      _notificationConsent = draft['consent'] == true;
      if (widget.publicDoctors.any((d) => d.id == draft['doctor'])) {
        _doctorId = '${draft['doctor']}';
      }
      final at = DateTime.parse('${draft['at']}');
      final time = TimeOfDay.fromDateTime(at);
      final offered = _hours?.times(at, now).contains(time);
      if (offered ?? at.isAfter(now)) {
        _date = DateTime(at.year, at.month, at.day);
        _time = time;
      }
    } catch (_) {
      // Nothing saved, or not readable: start with an empty form.
    }
  }

  /// Cancel and the close button. Asks first when something was typed.
  Future<void> _cancel() async {
    if (_saving) return;
    if (_isPage && _typed) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(_t('bookLeaveTitle')),
          content: Text(_t('bookLeaveBody')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(_t('bookLeave')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(_t('bookStay')),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
      for (final field in _fields.values) {
        field.clear();
      }
      _saveDraft();
    }
    _close();
  }

  BookingHours? get _hours =>
      widget.hours?.usable == true ? widget.hours : null;

  void _choose(VoidCallback change) {
    setState(change);
    if (_isPage) _saveDraftSoon();
  }

  void _setDate(DateTime day) => _choose(() {
    _date = day;
    final times = _hours?.times(day, DateTime.now()) ?? const [];
    if (times.isNotEmpty && !times.contains(_time)) _time = times.first;
  });

  /// The clinic's own times, or the clock when we do not know its hours.
  Widget _timeField(AppLocalizations strings) {
    final times = _hours?.times(_date, DateTime.now()) ?? const <TimeOfDay>[];
    if (times.isEmpty) {
      return _PickerField(
        label: strings.time,
        value: _time.format(context),
        onTap: () async {
          final value = await showTimePicker(
            context: context,
            initialTime: _time,
          );
          if (value != null && mounted) _choose(() => _time = value);
        },
      );
    }
    return DropdownButtonFormField<TimeOfDay>(
      key: ValueKey(('booking-time', _date)),
      initialValue: times.contains(_time) ? _time : times.first,
      isExpanded: true,
      menuMaxHeight: 320,
      decoration: InputDecoration(labelText: strings.time),
      items: [
        for (final time in times)
          DropdownMenuItem(value: time, child: Text(time.format(context))),
      ],
      onChanged: (value) => _choose(() => _time = value ?? _time),
    );
  }

  @override
  void dispose() {
    if (_isPage) _saveDraft();
    _lifecycle?.dispose();
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _reason.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      setState(() => _error = _t('bookMissing'));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final scheduled = DateTime(
      _date.year,
      _date.month,
      _date.day,
      _time.hour,
      _time.minute,
    );
    try {
      final appointment = AppointmentModel(
        id: widget.appointment?.id ?? '',
        patientId: widget.appointment?.patientId ?? '',
        patientName: _name.text,
        phone: _phone.text,
        email: _email.text,
        notificationConsent: _notificationConsent,
        locale: Localizations.localeOf(context).languageCode,
        scheduledAt: scheduled,
        reason: _reason.text,
        notes: _notes.text,
        status: widget.appointment?.status ?? 'booked',
        createdBy:
            widget.appointment?.createdBy ??
            ClinicAuth.instance.currentUser?.uid ??
            '',
        createdAt: widget.appointment?.createdAt,
        // Editing date, time or contact details must not drop what the
        // form does not show: fees, payments, the doctor and arrival.
        doctorFee: widget.appointment?.doctorFee ?? 0,
        clinicFee: widget.appointment?.clinicFee ?? 0,
        amountPaid: widget.appointment?.amountPaid ?? 0,
        practitionerId: widget.appointment?.practitionerId ?? '',
        practitionerName: widget.appointment?.practitionerName ?? '',
        durationMinutes: widget.appointment?.durationMinutes ?? 15,
        arrivalAt: widget.appointment?.arrivalAt,
        arrivalBy: widget.appointment?.arrivalBy ?? '',
      );
      if (widget.submit != null) {
        await widget.submit!(appointment);
      } else if (ClinicAuth.instance.currentUser == null ||
          widget.publicClinicId.isNotEmpty) {
        final client = PublicBookingClient(appCheckToken: AppCheckSetup.token);
        try {
          await client.submit(
            appointment,
            clinicId: widget.publicClinicId,
            doctorId: _doctorId,
          );
        } finally {
          client.close();
        }
      } else {
        final service = context.read<FirebaseFireStore>();
        if (widget.checkTime != null && await widget.checkTime!(scheduled)) {
          throw const PublicBookingFailure('already-exists', '');
        }
        await service.saveAppointment(appointment);
      }
      if (!mounted) return;
      if (_isPage) {
        _draftTimer?.cancel();
        writeTabValue(_draftKey, null);
      }
      if (widget.appointment == null) {
        setState(() {
          _saving = false;
          _done = true;
        });
      } else {
        Navigator.pop(context, true);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _t(switch (error) {
          PublicBookingFailure(code: 'already-exists') => 'bookTaken',
          PublicBookingFailure(code: 'resource-exhausted') => 'bookTooMany',
          PublicBookingFailure(code: 'failed-precondition') => 'bookClosed',
          PublicBookingFailure(code: 'invalid-argument') => 'bookCheck',
          _ => 'bookFailed',
        });
      });
    }
  }

  String _t(String key) => context.tr('portal', key);

  /// Someone booking from the clinic's public page, without an account.
  bool get _visitor => widget.publicClinicId.isNotEmpty;

  /// The quick visit-reason choices from Figma 15.
  static const _reasonKeys = [
    'bookReasonConsultation',
    'bookReasonFollowUp',
    'bookReasonCheckUp',
    'bookReasonVaccination',
  ];

  Widget _section(String number, String title, List<Widget> children) =>
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppSpacing.lg),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 12,
                  backgroundColor: AppColors.soft,
                  child: Text(
                    number,
                    style: const TextStyle(
                      fontSize: AppFontSize.label,
                      color: AppColors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                AppHeading(
                  level: 2,
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            ...children,
          ],
        ),
      );

  List<Widget> _formSections(AppLocalizations strings) {
    final locale = Localizations.localeOf(context).toString();
    final doctors = widget.publicClinicId.isNotEmpty
        ? widget.publicDoctors
        : const <PublicDoctor>[];
    return [
      _section('1', _t('bookYourDetails'), [
        TextFormField(
          controller: _name,
          decoration: InputDecoration(labelText: strings.patientName),
          validator: (value) => value == null || value.trim().isEmpty
              ? strings.requiredField
              : null,
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(labelText: strings.phone),
          validator: (value) => value == null || value.trim().isEmpty
              ? strings.requiredField
              : !isPhoneNumber(value)
              ? context.tr('revamp', 'invalidPhone')
              : null,
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          decoration: InputDecoration(labelText: _t('bookEmail')),
          validator: (value) =>
              value != null && value.trim().isNotEmpty && !isEmailAddress(value)
              ? _t('bookEmailInvalid')
              : null,
        ),
        Material(
          type: MaterialType.transparency,
          child: CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(_t('bookConsent')),
            subtitle: Text(_t('bookConsentHint')),
            value: _notificationConsent,
            onChanged: (value) =>
                _choose(() => _notificationConsent = value ?? false),
          ),
        ),
      ]),
      if (doctors.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.md),
        _section('2', _t('bookDoctor'), [
          DropdownButtonFormField<String>(
            key: const ValueKey('public-booking-doctor'),
            initialValue: _doctorId,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: context.tr('public', 'preferredDoctor'),
            ),
            items: [
              DropdownMenuItem(
                value: '',
                child: Text(context.tr('public', 'anyDoctor')),
              ),
              for (final d in doctors)
                DropdownMenuItem(
                  value: d.id,
                  child: Text(
                    d.specialty.isEmpty
                        ? d.title
                        : '${d.title} · ${d.specialty}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (value) => _choose(() => _doctorId = value ?? ''),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            _t('bookDoctorHint'),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppColors.inkMuted),
          ),
        ]),
      ],
      const SizedBox(height: AppSpacing.md),
      _section(doctors.isNotEmpty ? '3' : '2', _t('bookWhen'), [
        Row(
          children: [
            Expanded(
              child: _PickerField(
                label: strings.appointmentDate,
                value: DateFormat.yMMMEd(locale).format(_date),
                onTap: () async {
                  final value = await showDatePicker(
                    context: context,
                    initialDate: _date,
                    firstDate: DateTime.now().subtract(
                      Duration(days: _hours == null ? 1 : 0),
                    ),
                    lastDate: DateTime.now().add(
                      Duration(
                        days: _hours == null ? 730 : BookingHours.daysAhead - 1,
                      ),
                    ),
                    selectableDayPredicate: _hours == null
                        ? null
                        : (day) =>
                              _hours!.times(day, DateTime.now()).isNotEmpty,
                  );
                  if (value != null && mounted) _setDate(value);
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: _timeField(strings)),
          ],
        ),
      ]),
      const SizedBox(height: AppSpacing.md),
      _section(doctors.isNotEmpty ? '4' : '3', _t('bookReason'), [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final key in _reasonKeys)
              ChoiceChip(
                label: Text(_t(key)),
                selected: _reason.text == _t(key),
                onSelected: (_) => setState(() => _reason.text = _t(key)),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _reason,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: strings.reason),
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _notes,
          minLines: 2,
          maxLines: 4,
          decoration: InputDecoration(labelText: strings.notes),
        ),
      ]),
    ];
  }

  String _doctorName() {
    if (_doctorId.isEmpty) {
      return widget.appointment?.doctorName.isNotEmpty == true
          ? widget.appointment!.doctorName
          : context.tr('public', 'anyDoctor');
    }
    for (final d in widget.publicDoctors) {
      if (d.id == _doctorId) return d.title;
    }
    return context.tr('public', 'anyDoctor');
  }

  Widget _summaryRows({bool withWhen = true}) {
    final locale = Localizations.localeOf(context).toString();
    final strings = AppLocalizations.of(context)!;
    String orDash(TextEditingController c) =>
        c.text.trim().isEmpty ? '—' : c.text.trim();
    return Column(
      children: [
        _SummaryRow(label: _t('bookDoctor'), value: _doctorName()),
        if (withWhen) ...[
          _SummaryRow(
            label: strings.appointmentDate,
            value: DateFormat.yMMMEd(locale).format(_date),
          ),
          _SummaryRow(label: strings.time, value: _time.format(context)),
        ],
        _SummaryRow(label: strings.patientName, value: orDash(_name)),
        _SummaryRow(label: strings.reason, value: orDash(_reason)),
      ],
    );
  }

  Widget _summary(AppLocalizations strings) {
    final editing = widget.appointment != null;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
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
              _t('bookSummary'),
              style: Theme.of(
                context,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: AppColors.soft,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Row(
              children: [
                _BookingDate(date: _date),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        DateFormat.yMMMMEEEEd(
                          Localizations.localeOf(context).toString(),
                        ).format(_date),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        _time.format(context),
                        style: const TextStyle(color: AppColors.inkMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          _summaryRows(),
          const SizedBox(height: AppSpacing.md),
          Text(
            _t(_visitor ? 'bookVisitorNote' : 'bookSummaryNote'),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: AppColors.inkMuted),
          ),
          const SizedBox(height: AppSpacing.md),
          if (_error != null) ...[
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          FilledButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox.square(
                    dimension: 18,
                    child: AppSpinner(strokeWidth: 2),
                  )
                : Text(editing ? strings.save : _t('bookConfirm')),
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton(onPressed: _cancel, child: Text(strings.cancel)),
        ],
      ),
    );
  }

  /// Figma 16: what the patient sees once the booking is saved.
  Widget _confirmation(AppLocalizations strings) {
    final text = Theme.of(context).textTheme;
    final locale = Localizations.localeOf(context).toString();
    final steps = [
      ('bookBefore1', 'bookBefore1Hint'),
      ('bookBefore2', 'bookBefore2Hint'),
      ('bookBefore3', 'bookBefore3Hint'),
    ];
    return Column(
      key: const ValueKey('booking-confirmation'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppHeading(
          level: 1,
          child: Text(
            _t('bookDoneTitle'),
            style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          _t(_visitor ? 'bookRequestIntro' : 'bookDoneIntro')
              .replaceAll('{date}', DateFormat.yMMMMEEEEd(locale).format(_date))
              .replaceAll('{time}', _time.format(context)),
          style: text.bodyMedium?.copyWith(color: AppColors.inkMuted),
        ),
        const SizedBox(height: AppSpacing.lg),
        Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: AppColors.soft,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: AppColors.softLine),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _t(_visitor ? 'bookRequested' : 'bookDoneCard'),
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (!_visitor)
                    AppStatusPill(strings.booked, tone: AppStatusTone.info),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  _BookingDate(date: _date),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          DateFormat.yMMMMEEEEd(locale).format(_date),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          '${_time.format(context)} · ${_doctorName()}',
                          style: const TextStyle(color: AppColors.inkMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              _summaryRows(withWhen: false),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppHeading(
                level: 2,
                child: Text(
                  _t('bookBefore'),
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              for (final (title, hint) in steps)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.check_circle_outline,
                        size: 18,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _t(title),
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              _t(hint),
                              style: text.bodySmall?.copyWith(
                                color: AppColors.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            onPressed: () => _close(true),
            child: Text(_t('bookDone')),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final text = Theme.of(context).textTheme;
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final content = _done
        ? _confirmation(strings)
        : Form(
            key: _formKey,
            autovalidateMode: AutovalidateMode.onUserInteractionIfError,
            onChanged: () {
              if (_error != null) setState(() => _error = null);
            },
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 760;
                final form = Column(children: _formSections(strings));
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AppHeading(
                                level: 1,
                                child: Text(
                                  widget.appointment == null
                                      ? strings.bookAppointment
                                      : _t('bookEditTitle'),
                                  style: text.headlineSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                _t('bookIntro'),
                                style: text.bodyMedium?.copyWith(
                                  color: AppColors.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: strings.cancel,
                          onPressed: _cancel,
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: form),
                          const SizedBox(width: AppSpacing.lg),
                          SizedBox(width: 320, child: _summary(strings)),
                        ],
                      )
                    else ...[
                      form,
                      const SizedBox(height: AppSpacing.md),
                      _summary(strings),
                    ],
                  ],
                );
              },
            ),
          );
    if (_isPage) return content;
    return Dialog(
      backgroundColor: AppColors.canvas,
      insetPadding: EdgeInsets.all(narrow ? AppSpacing.sm : AppSpacing.lg),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 980),
        child: SingleChildScrollView(
          // The confirmation starts at its top, not where the form was left.
          key: ValueKey(_done),
          padding: EdgeInsets.all(narrow ? AppSpacing.md : AppSpacing.xl),
          child: content,
        ),
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              label,
              style: text.bodySmall?.copyWith(color: AppColors.inkMuted),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: text.bodySmall?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _BookingDate extends StatelessWidget {
  const _BookingDate({required this.date});
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final text = Theme.of(context).textTheme;
    return Container(
      width: 56,
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        children: [
          Text(
            DateFormat.MMM(locale).format(date).toUpperCase(),
            style: text.labelSmall?.copyWith(color: AppColors.primary),
          ),
          Text(
            '${date.day}',
            style: text.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
              color: AppColors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _PickerField extends StatelessWidget {
  const _PickerField({
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppPickerField(label: label, value: value, onTap: onTap);
  }
}

class _EmptyAppointments extends StatelessWidget {
  const _EmptyAppointments({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.event_busy_outlined,
            size: 56,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}
