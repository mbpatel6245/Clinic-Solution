import 'dart:io';
import 'dart:ui' as ui;

import 'package:clinic_solution/core/auth/app_role.dart';
import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/features/doctor/presentation/doctor_my_day.dart';
import 'package:clinic_solution/features/front_desk/presentation/front_desk_queue.dart';
import 'package:clinic_solution/features/patient_portal/data/patient_portal_repository.dart';
import 'package:clinic_solution/features/patient_portal/presentation/patient_portal_pages.dart';
import 'package:clinic_solution/features/payments/presentation/payment_widgets.dart';
import 'package:clinic_solution/services/auth_services.dart';
import 'package:clinic_solution/services/firestore_services.dart';
import 'package:clinic_solution/services/session_controller.dart';
import 'package:clinic_solution/shared/presentation/adaptive_workspace.dart';
import 'package:clinic_solution/ui/views/home/new_prescription/tab_new_prescription.dart';
import 'package:clinic_solution/ui/views/home/revamp/patient_workspace.dart';
import 'package:clinic_solution/ui/widgets/app_design.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'review_fixtures.dart';
import 'visual_harness.dart';

/// App Store and Google Play screenshots of the real screens with fictional
/// sample data. Off unless STORE_SCREENSHOTS=true:
///
///   flutter test test/visual/store_screenshots_test.dart \
///     --dart-define=STORE_SCREENSHOTS=true
///   python3 tool/store/frame_screenshots.py
///
/// Raw captures land in build/store-screens/<device>/ at the exact pixel
/// sizes each store asks for; the Python step adds captions into
/// docs/store/screenshots/.
const storeScreenshots = bool.fromEnvironment('STORE_SCREENSHOTS');

/// Logical size and pixel ratio for each store slot.
const storeDevices = <String, (double, double, double)>{
  'iphone-6.9': (440, 956, 3), // 1320 x 2868
  'ipad-13': (1032, 1376, 2), // 2064 x 2752
  'android-phone': (432, 768, 2.5), // 1080 x 1920
  // Play wants 9:16 or 16:9 tablet shots.
  'android-tablet-7': (612, 1088, 2), // 1224 x 2176, portrait
  'android-tablet-10': (1280, 720, 2), // 2560 x 1440, landscape
};

class _Unused implements ClinicStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoAuth implements ClinicAuth {
  @override
  Stream<User?> authStateChanges() => const Stream.empty();
  @override
  User? get currentUser => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PortalRepo extends PatientPortalRepository {
  _PortalRepo() : super('c1', store: _Unused(), command: (_) async => const {});
  @override
  Stream<PortalConversation?> conversation(String patientId) =>
      Stream.value(null);
  @override
  Stream<List<PortalMessage>> messages(
    String patientId, {
    bool logisticsOnly = false,
  }) => Stream.value(const []);
  @override
  Future<void> markRead({String? patientId}) async {}
  @override
  Stream<List<PortalRequest>> requestsForPatient(String patientId) =>
      Stream.value(const []);
}

Widget _providers(Widget child) => MultiProvider(
  providers: [
    ChangeNotifierProvider<FirebaseFireStore>(
      create: (_) => FirebaseFireStore(
        firestore: _Unused(),
        authService: AuthService(auth: _NoAuth()),
      ),
    ),
    ChangeNotifierProvider<SessionController>(
      create: (_) => SessionController(auth: _NoAuth(), firestore: _Unused()),
    ),
  ],
  child: child,
);

typedef _Labels = Map<String, String>;

const _en = <String, String>{
  'dashboard': 'Dashboard',
  'myDay': 'My day',
  'reception': 'Reception',
  'appointments': 'Appointments',
  'patients': 'Patients',
  'billing': 'Billing',
  'reminders': 'Reminders',
  'clinicSetup': 'Clinic settings',
  'home': 'Home',
  'records': 'Records',
  'bills': 'Bills',
  'messages': 'Messages',
  'profile': 'Profile',
  'role': 'Doctor',
};

const _hi = <String, String>{
  'dashboard': 'डैशबोर्ड',
  'myDay': 'मेरा दिन',
  'reception': 'रिसेप्शन',
  'appointments': 'अपॉइंटमेंट',
  'patients': 'मरीज़',
  'billing': 'बिलिंग',
  'reminders': 'रिमाइंडर',
  'clinicSetup': 'क्लिनिक सेटिंग्स',
  'role': 'डॉक्टर',
};

Widget _staffShell(
  String selected,
  Widget child, {
  _Labels labels = _en,
  Locale locale = const Locale('en'),
}) {
  final destinations = [
    for (final (id, icon) in const [
      ('myDay', Icons.today_outlined),
      ('dashboard', Icons.dashboard_outlined),
      ('reception', Icons.format_list_numbered),
      ('patients', Icons.people_outline),
      ('appointments', Icons.calendar_month_outlined),
      ('billing', Icons.receipt_long_outlined),
      ('reminders', Icons.notifications_none),
      ('clinicSetup', Icons.settings_outlined),
    ])
      WorkspaceDestination(id: id, label: labels[id]!, icon: icon),
  ];
  return _providers(
    reviewApp(
      AdaptiveWorkspace(
        figmaNavigation: true,
        workspaceLabel: labels['role']!,
        clinicLabel: reviewClinic.name,
        destinations: destinations,
        selectedId: selected,
        onSelect: (_) {},
        title: labels[selected]!,
        footer: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const CircleAvatar(child: Icon(Icons.person_outline)),
          title: const Text('Dr. Ananya Mehta'),
          subtitle: Text(labels['role']!),
        ),
        actions: [
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.person_add_alt_outlined),
          ),
          IconButton(onPressed: () {}, icon: const Icon(Icons.translate)),
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.account_circle_outlined),
          ),
        ],
        compactActions: [
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.person_add_alt_outlined),
          ),
        ],
        compactMenu: [
          WorkspaceMenuAction(
            icon: Icons.translate,
            label: 'Language',
            onSelected: (_) {},
          ),
        ],
        child: child,
      ),
      locale: locale,
    ),
  );
}

Widget _patientShell(String selected, Widget child) {
  final destinations = [
    for (final (id, icon) in const [
      ('home', Icons.home_outlined),
      ('appointments', Icons.calendar_month_outlined),
      ('records', Icons.folder_shared_outlined),
      ('bills', Icons.receipt_long_outlined),
      ('messages', Icons.chat_bubble_outline),
      ('profile', Icons.account_circle_outlined),
    ])
      WorkspaceDestination(id: id, label: _en[id]!, icon: icon),
  ];
  return _providers(
    reviewApp(
      AdaptiveWorkspace(
        figmaNavigation: true,
        workspaceLabel: 'Patient',
        clinicLabel: reviewClinic.name,
        destinations: destinations,
        selectedId: selected,
        onSelect: (_) {},
        title: _en[selected]!,
        footer: const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(child: Icon(Icons.person_outline)),
          title: Text('Rajesh Kumar'),
          subtitle: Text('Patient'),
        ),
        child: child,
      ),
    ),
  );
}

List<ClinicInvoice> _invoices() => [
  ClinicInvoice(
    id: 'i1',
    patientName: 'Rajesh Kumar',
    issuedAt: DateTime(2026, 10, 12),
    lines: const [
      InvoiceLine(
        type: 'doctor',
        description: 'General physician consultation',
        amount: 800,
      ),
      InvoiceLine(type: 'other', description: 'Care-plan review', amount: 100),
    ],
  ),
  ClinicInvoice(
    id: 'i2',
    patientName: 'Rajesh Kumar',
    issuedAt: DateTime(2026, 9, 14),
    amountPaid: 800,
    lines: const [
      InvoiceLine(type: 'doctor', description: 'Visit', amount: 800),
    ],
  ),
];

Map<String, Widget Function()> _screens() {
  final now = DateTime.now();
  return {
    '01-my-day': () => _staffShell(
      'myDay',
      DoctorMyDay(
        appointments: reviewAppointments(),
        clinic: reviewClinic,
        available: AppFeature.values.toSet(),
        onOpen: (_) {},
        onStartConsultation: (_) {},
        doctorId: 'dr-1',
        displayName: 'Dr. Ananya Mehta',
        now: reviewNow,
      ),
    ),
    '02-reception': () => _staffShell(
      'reception',
      FrontDeskQueue(
        items: reviewAppointments(),
        onAction: (_, _) async {},
        onRegister: () {},
        clinic: reviewClinic,
        now: reviewNow,
      ),
    ),
    '03-consultation': () => _staffShell(
      'myDay',
      TabNewPrescription(
        initialPatient: reviewPatients().first,
        history: reviewVisits(),
        practitionerName: 'Dr. Ananya Mehta',
        queueAppointmentId: 'ENC-261020-048',
      ),
    ),
    '04-patient-record': () => _staffShell(
      'patients',
      PatientWorkspaceView(
        patient: reviewPatients().first,
        visits: reviewVisits(),
        onPreview: (_) {},
        onBook: () {},
      ),
    ),
    '05-patient-appointments': () => _patientShell(
      'appointments',
      PatientAppointmentsPage(
        onBook: () {},
        onOpenMessages: () {},
        repository: _PortalRepo(),
        visits: Stream.value([
          AppointmentModel(
            id: 'a1',
            patientName: 'Rajesh Kumar',
            phone: '',
            scheduledAt: DateTime(now.year + 1, 1, 9, 10, 30),
            reason: 'Diabetes follow-up',
            status: 'confirmed',
            practitionerName: 'Dr. Ananya Mehta',
            durationMinutes: 20,
          ),
          AppointmentModel(
            id: 'a0',
            patientName: 'Rajesh Kumar',
            phone: '',
            scheduledAt: DateTime(now.year, 10, 12, 11),
            reason: 'Diabetes and hypertension follow-up',
            status: 'completed',
            practitionerName: 'Dr. Ananya Mehta',
          ),
        ]),
      ),
    ),
    '06-patient-bills': () => _patientShell(
      'bills',
      AppPage(
        child: PortalInvoicesSection(
          clinicId: 'c1',
          patientId: 'p1',
          invoices: Stream.value(_invoices()),
        ),
      ),
    ),
    '07-hindi': () => _staffShell(
      'myDay',
      DoctorMyDay(
        appointments: reviewAppointments(),
        clinic: reviewClinic,
        available: AppFeature.values.toSet(),
        onOpen: (_) {},
        onStartConsultation: (_) {},
        doctorId: 'dr-1',
        displayName: 'Dr. Ananya Mehta',
        now: reviewNow,
      ),
      labels: _hi,
      locale: const Locale('hi'),
    ),
  };
}

void main() {
  testWidgets('store screenshots', (tester) async {
    if (!storeScreenshots) return;
    ClinicAuth.instance = _NoAuth();
    addTearDown(ClinicAuth.resetForTesting);
    await loadReviewFonts(tester);
    final devanagari = FontLoader('Noto Sans Devanagari')
      ..addFont(rootBundle.load('assets/fonts/NotoSansDevanagari.ttf'));
    await tester.runAsync(devanagari.load);
    final only = const String.fromEnvironment('STORE_DEVICE');
    for (final MapEntry(key: device, value: (w, h, ratio))
        in storeDevices.entries) {
      if (only.isNotEmpty && only != device) continue;
      tester.view.physicalSize = Size(w * ratio, h * ratio);
      tester.view.devicePixelRatio = ratio;
      for (final MapEntry(key: name, value: build) in _screens().entries) {
        final key = GlobalKey();
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(RepaintBoundary(key: key, child: build()));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject() as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: ratio);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          final dir = Directory('build/store-screens/$device');
          await dir.create(recursive: true);
          await File(
            '${dir.path}/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }
    }
    tester.view.reset();
  });
}
