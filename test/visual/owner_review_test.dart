import 'package:clinic_solution/features/owner/presentation/owner_accounts_page.dart';
import 'package:clinic_solution/features/owner/presentation/owner_clinics_page.dart';
import 'package:clinic_solution/features/owner/presentation/owner_overview_page.dart';
import 'package:clinic_solution/features/owner/presentation/owner_plans_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../owner/owner_fixtures.dart';
import 'visual_harness.dart';

void main() {
  final billing = Stream<Map<String, dynamic>>.value(
    billingFixture,
  ).asBroadcastStream();
  final pages = <String, Widget Function(FakeOwnerServer)>{
    'owner-overview': (s) => OwnerOverviewPage(
      console: s.console,
      onOpen: (_) {},
      announcement: Stream.value(null),
    ),
    'owner-clinics': (s) => OwnerClinicsPage(
      console: s.console,
      onEnter: (_) {},
      onCreate: () {},
      onApprove: (_, _) async => false,
    ),
    'owner-clinic': (s) => OwnerClinicsPage(
      console: s.console..openClinic('c1'),
      onEnter: (_) {},
      onCreate: () {},
      onApprove: (_, _) async => false,
      billing: billing,
    ),
    'owner-accounts': (s) =>
        OwnerAccountsPage(console: s.console, onApprove: () {}),
    'owner-plans': (s) => OwnerPlansPage(
      console: s.console,
      onShowPaying: () {},
      billing: Stream.value(billingFixture),
    ),
  };
  for (final e in pages.entries) {
    testWidgets(e.key, (tester) async {
      if (!figmaReview) return;
      await loadReviewFonts(tester);
      await captureScreen(
        tester,
        e.key,
        reviewApp(Scaffold(body: e.value(FakeOwnerServer()))),
        width: 1240,
        height: 1100,
      );
    });
  }
}
