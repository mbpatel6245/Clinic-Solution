import 'dart:async';
import 'package:clinic_solution/features/patients/presentation/patient_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/features/appointments/data/operational_repository.dart';
import 'package:clinic_solution/features/appointments/presentation/operational_schedule.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:clinic_solution/services/auth_services.dart';
import 'package:clinic_solution/services/firestore_services.dart';
import 'package:clinic_solution/shared/presentation/guarded_dialog_content.dart';

class _Repository implements OperationalRepository {
  _Repository([this.visits = const []]);
  final List<AppointmentModel> visits;
  final calls = <Map<String, Object?>>[];
  @override
  Future<List<Practitioner>> practitioners() async => const [
    Practitioner('doctor', 'Synthetic Doctor'),
  ];
  @override
  Stream<List<AppointmentModel>> appointments({String? doctorId}) =>
      Stream.value(visits);
  @override
  Future<void> command(Map<String, Object?> input) async {
    calls.add(Map.of(input));
    if (calls.length == 1) {
      throw const OperationalFailure('unknown', unknown: true);
    }
  }

  @override
  String newOperationId() => 'stable-request';
}

class _NoAuth extends Fake implements ClinicAuth {}

class _NoStore extends Fake implements ClinicStore {}

class _Service extends FirebaseFireStore {
  _Service()
    : super(
        firestore: _NoStore(),
        authService: AuthService(auth: _NoAuth()),
      );
  final changes = <String>[];
  @override
  Future<void> updateAppointmentStatus(String id, String status) async =>
      changes.add('$id $status');
  @override
  Future<void> recordAppointmentNoShow(String id, String reason) async =>
      changes.add('$id no_show $reason');
}

Widget _app(Widget child, {double scale = 1}) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: Scaffold(body: child),
);
Widget _schedule(_Repository repository) => OperationalScheduleView(
  clinic: const ClinicProfile(id: 'demo', name: 'Synthetic Clinic'),
  repository: repository,
  patients: Stream.value(const [
    PatientModel(id: 'patient', firstName: 'Synthetic Patient'),
  ]),
);
void main() {
  testWidgets(
    'removing a selected patient disables new booking without breaking the form',
    (tester) async {
      tester.view.physicalSize = const Size(1512, 1244);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final patients = StreamController<List<PatientModel>>();
      addTearDown(patients.close);
      final repository = _Repository();
      await tester.pumpWidget(
        _app(
          OperationalScheduleView(
            clinic: const ClinicProfile(id: 'demo', name: 'Synthetic Clinic'),
            repository: repository,
            patients: patients.stream,
          ),
        ),
      );
      patients.add(const [
        PatientModel(id: 'patient', firstName: 'Synthetic Patient'),
      ]);
      await tester.pumpAndSettle();
      final picker = find.byKey(const ValueKey('operational-patient'));
      await tester.ensureVisible(picker);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Synthetic Patient').last);
      await tester.pumpAndSettle();
      patients.add(const []);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('operational-confirm')),
            )
            .onPressed,
        isNull,
      );
      expect(repository.calls, isEmpty);
    },
  );
  for (final width in [320.0, 768.0, 1512.0]) {
    testWidgets('calendar adapts at $width and 200% text', (tester) async {
      tester.view.physicalSize = Size(width, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(_app(_schedule(_Repository()), scale: 2));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'uncertain confirmation freezes details and retries the same command',
    (tester) async {
      tester.view.physicalSize = const Size(1512, 1244);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _Repository();
      await tester.pumpWidget(_app(_schedule(repository)));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('operational-patient')),
      );
      await tester.tap(find.byKey(const ValueKey('operational-patient')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Synthetic Patient').last);
      await tester.pumpAndSettle();
      final confirm = find.byKey(const ValueKey('operational-confirm'));
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(repository.calls.length, 1);
      expect(find.text('Try the same booking again'), findsOneWidget);
      expect(
        tester
            .widget<PatientPickerField>(
              find.byKey(const ValueKey('operational-patient')),
            )
            .enabled,
        isFalse,
      );
      await tester.ensureVisible(confirm);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(repository.calls.length, 2);
      expect(repository.calls[1], repository.calls[0]);
      expect(find.text('Appointment booked.'), findsOneWidget);
    },
  );
  testWidgets(
    'a dialog hides private contents when its captured scope changes',
    (tester) async {
      final authorized = ValueNotifier(true);
      addTearDown(authorized.dispose);
      await tester.pumpWidget(
        _app(
          GuardedDialogContent(
            changes: authorized,
            isAuthorized: () => authorized.value,
            message: 'Workspace changed',
            child: const Text('SYNTHETIC PRIVATE CONTENT'),
          ),
        ),
      );
      expect(find.text('SYNTHETIC PRIVATE CONTENT'), findsOneWidget);
      authorized.value = false;
      await tester.pumpAndSettle();
      expect(find.text('SYNTHETIC PRIVATE CONTENT'), findsNothing);
      expect(find.text('Workspace changed'), findsOneWidget);
    },
  );

  testWidgets('staff cancel a future visit after confirming', (tester) async {
    tester.view.physicalSize = const Size(1512, 1244);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = _Service();
    // The schedule skips Sunday, when the clinic is closed.
    var day = DateTime.now().add(const Duration(days: 1));
    if (day.weekday == DateTime.sunday) day = day.add(const Duration(days: 1));
    AppointmentModel visit(String id, String status) => AppointmentModel(
      id: id,
      patientId: id,
      patientName: 'Patient $id',
      phone: '',
      practitionerId: 'doctor',
      scheduledAt: DateTime.utc(day.year, day.month, day.day, 5),
      status: status,
    );
    await tester.pumpWidget(
      ChangeNotifierProvider<FirebaseFireStore>.value(
        value: service,
        child: _app(
          _schedule(
            _Repository([visit('a', 'booked'), visit('b', 'cancelled')]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (
      var page = 0;
      page < 2 && find.byTooltip('Cancel appointment').evaluate().isEmpty;
      page++
    ) {
      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
    }
    // A cancelled visit offers nothing more to cancel.
    expect(find.byTooltip('Cancel appointment'), findsOneWidget);
    await tester.tap(find.byTooltip('Cancel appointment'));
    await tester.pumpAndSettle();
    expect(service.changes, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel appointment'));
    await tester.pumpAndSettle();
    expect(service.changes, ['a cancelled']);
  });

  testWidgets('staff close a visit left open on an earlier day', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1512, 1244);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final service = _Service();
    final day = DateTime.now().subtract(const Duration(days: 3));
    AppointmentModel visit(String id, {DateTime? arrivedAt}) =>
        AppointmentModel(
          id: id,
          patientId: id,
          patientName: 'Patient $id',
          phone: '',
          practitionerId: 'doctor',
          scheduledAt: DateTime.utc(day.year, day.month, day.day, 5),
          status: arrivedAt == null ? 'booked' : 'confirmed',
          arrivalAt: arrivedAt,
        );
    await tester.pumpWidget(
      ChangeNotifierProvider<FirebaseFireStore>.value(
        value: service,
        child: _app(
          _schedule(_Repository([visit('a'), visit('b', arrivedAt: day)])),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final menuA = find.byKey(const ValueKey('close-visit-a'));
    for (var i = 0; i < 10 && menuA.evaluate().isEmpty; i++) {
      await tester.tap(find.byTooltip('Previous page'));
      await tester.pumpAndSettle();
    }
    // The calendar's own cancel button is for visits still to come.
    expect(find.byTooltip('Cancel appointment'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('close-visit-b')));
    await tester.pumpAndSettle();
    // This patient did come, so "missed" is not offered.
    expect(find.text('Mark as missed'), findsNothing);
    await tester.tap(find.text('Visit finished'));
    await tester.pumpAndSettle();
    expect(service.changes, ['b completed']);
    await tester.tap(menuA);
    await tester.pumpAndSettle();
    expect(find.text('Mark as missed'), findsOneWidget);
  });
}
