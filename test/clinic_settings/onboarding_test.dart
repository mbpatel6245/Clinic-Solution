import 'package:clinic_solution/core/auth/app_role.dart';
import 'package:clinic_solution/data/datasources/enterprise_models.dart';
import 'package:clinic_solution/features/clinic_settings/presentation/clinic_onboarding.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/accessibility.dart';

const _clinic = ClinicProfile(id: 'c1', name: 'Maruti Clinic');

void main() {
  test('a clinic without address or phone still needs setup', () {
    expect(clinicSetupIncomplete(_clinic), isTrue);
    expect(
      clinicSetupIncomplete(
        _clinic.copyWith(address: 'MG Road', phone: '+91 98'),
      ),
      isFalse,
    );
  });

  testWidgets('nothing is saved or sent until launch', (tester) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final saved = <ClinicProfile>[];
    final invited = <(String, String, AppRole)>[];
    await tester.pumpWidget(
      MaterialApp(
        home: ClinicOnboardingScreen(
          clinic: _clinic,
          onSave: (c) async => saved.add(c),
          onInvite: (n, e, r) async => invited.add((n, e, r)),
        ),
      ),
    );
    Future<void> next() async {
      await tester.tap(find.byKey(const ValueKey('onboarding-next')));
      await tester.pumpAndSettle();
      await expectAccessible(tester);
    }

    // Step 1 needs address, phone and the authority confirmation.
    await next();
    expect(find.text('Step 1 of 4'.toUpperCase()), findsOneWidget);
    expect(
      find.text('Fill in the clinic name, address and phone.'),
      findsOneWidget,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Clinic address *'),
      'MG Road, Pune',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Clinic phone *'),
      '+91 20 1234 5678',
    );
    await tester.tap(find.byKey(const ValueKey('onboarding-confirm')));
    await next();

    // Step 2: bad hours are refused.
    await tester.enterText(
      find.widgetWithText(TextField, 'Opens at *'),
      '19:00',
    );
    await next();
    expect(find.textContaining('Opening must be before closing'), findsWidgets);
    await tester.enterText(
      find.widgetWithText(TextField, 'Opens at *'),
      '09:30',
    );
    await next();

    // Step 3: one invitation.
    await tester.enterText(
      find.byKey(const ValueKey('invite-email-0')),
      'doctor@example.com',
    );
    await next();
    expect(
      find.text('Enter a name for each person you invite.'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('invite-name-0')),
      ' Asha Rao ',
    );
    await next();
    expect(saved, isEmpty);
    expect(invited, isEmpty);

    // Step 4: launch saves and invites.
    expect(find.text('Asha Rao · doctor@example.com'), findsOneWidget);
    await next();
    expect(saved.single.address, 'MG Road, Pune');
    expect(saved.single.openingTime, '09:30');
    expect(invited, [('Asha Rao', 'doctor@example.com', AppRole.doctor)]);
  });
}
