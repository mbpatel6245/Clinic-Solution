import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';
import 'package:clinic_solution/services/firestore_services.dart';
import 'package:clinic_solution/services/session_controller.dart';
import 'package:clinic_solution/ui/views/home/dashboard/clinic_overview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

class _Clinic extends ChangeNotifier implements FirebaseFireStore {
  final removed = <String>[];
  @override
  Stream<List<FinanceEntry>> streamFinanceEntries() => Stream.value([
    FinanceEntry(
      id: 'e',
      type: FinanceEntryType.income,
      amount: 75.5,
      category: 'Rent',
      occurredAt: DateTime(2026, 3, 4),
    ),
  ]);
  @override
  Future<void> removeFinanceEntry(String id) async => removed.add(id);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Session extends ChangeNotifier implements SessionController {
  _Session(this.canDeleteRecords);
  @override
  final bool canDeleteRecords;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<_Clinic> open(WidgetTester tester, {required bool admin}) async {
    final clinic = _Clinic();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<FirebaseFireStore>.value(value: clinic),
          ChangeNotifierProvider<SessionController>.value(
            value: _Session(admin),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(body: FinanceLedgerScreen()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return clinic;
  }

  testWidgets('accounts staff see the exact amount and no Delete', (
    tester,
  ) async {
    await open(tester, admin: false);
    expect(find.textContaining('+₹75.50'), findsOneWidget);
    expect(find.byTooltip('Delete'), findsNothing);
  });

  testWidgets('an administrator confirms before an entry is deleted', (
    tester,
  ) async {
    final clinic = await open(tester, admin: true);
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(clinic.removed, isEmpty);
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(clinic.removed, ['e']);
  });
}
