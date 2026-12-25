import 'dart:async';

import 'package:clinic_solution/core/auth/app_role.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/features/owner/presentation/owner_clinics_page.dart';
import 'package:clinic_solution/services/firestore_services.dart';
import 'package:clinic_solution/services/session_controller.dart';
import 'package:clinic_solution/ui/views/home/enterprise/enterprise_screens.dart';
import 'package:clinic_solution/ui/widgets/app_design.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import '../support/accessibility.dart';
import 'owner_fixtures.dart';

class _Session extends ChangeNotifier implements SessionController {
  _Session(this.role);
  @override
  final AppRole role;
  @override
  Set<AppRole> get roles => {role};
  @override
  String get activeClinicId => 'c1';
  @override
  Set<ClinicModule> get platformEnabledModules => ClinicModule.values.toSet();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Clinics extends ChangeNotifier implements FirebaseFireStore {
  final stored = StreamController<List<ClinicProfile>>.broadcast();
  final saved = <Set<ClinicModule>>[];
  @override
  Stream<List<ClinicProfile>> streamClinics(List<String> clinicIds) =>
      stored.stream;
  @override
  Stream<List<ClinicProfile>> streamAllClinics() => stored.stream;
  @override
  Future<void> saveClinicModules(
    String clinicId,
    Set<ClinicModule> modules,
  ) async {
    saved.add(modules);
    stored.add([_clinic.copyWith(enabledModules: modules)]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _clinic = ClinicProfile(
  id: 'c1',
  name: 'Maruti Clinic',
  enabledModules: {ClinicModule.appointments},
);

Future<void> _pump(
  WidgetTester tester,
  Widget page,
  _Clinics clinics, {
  AppRole role = AppRole.platformOwner,
}) async {
  tester.view.physicalSize = const Size(1400, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<FirebaseFireStore>.value(value: clinics),
        ChangeNotifierProvider<SessionController>.value(value: _Session(role)),
      ],
      child: MaterialApp(home: Scaffold(body: page)),
    ),
  );
  await tester.pump();
}

void main() {
  final pharmacy = find.byKey(const ValueKey('module-pharmacy'));

  testWidgets('the owner turns features on from the clinic page', (
    tester,
  ) async {
    final server = FakeOwnerServer();
    server.console.openClinic('c1');
    final clinics = _Clinics();
    await _pump(
      tester,
      OwnerClinicsPage(
        console: server.console,
        onEnter: (_) {},
        onCreate: () {},
        onApprove: (_, _) async => true,
        features: (id) => ClinicFeaturesLoader(clinicId: id),
      ),
      clinics,
    );
    await tester.pump();
    await tester.pump();
    expect(pharmacy, findsNothing);
    clinics.stored.add([_clinic]);
    await tester.pumpAndSettle();
    expect(find.text('Features'), findsOneWidget);
    await expectAccessible(tester);
    await tester.tap(pharmacy);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('module-laboratory')));
    await tester.pumpAndSettle();
    expect(clinics.saved.last, {
      ClinicModule.appointments,
      ClinicModule.pharmacy,
      ClinicModule.laboratory,
    });
  });

  testWidgets('a clinic admin sees the features but cannot change them', (
    tester,
  ) async {
    await _pump(
      tester,
      const SingleChildScrollView(
        child: ClinicFeaturesSection(clinic: _clinic),
      ),
      _Clinics(),
      role: AppRole.clinicAdmin,
    );
    expect(tester.widget<SwitchListTile>(pharmacy).onChanged, isNull);
  });

  testWidgets('clinic settings show that they are loading', (tester) async {
    final clinics = _Clinics();
    await _pump(tester, const ClinicSetupScreen(), clinics);
    expect(find.byType(AppSpinner), findsOneWidget);
    expect(find.textContaining('Select a clinic'), findsNothing);
    clinics.stored.add(const []);
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Select a clinic'), findsOneWidget);
  });
}
