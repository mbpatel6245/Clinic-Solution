import 'package:clinic_solution/features/ai/ai_access.dart';
import 'package:clinic_solution/features/ai_credits/data/ai_credits_repository.dart';
import 'package:clinic_solution/features/ai_credits/presentation/ai_credits_card.dart';
import 'package:clinic_solution/features/owner/data/owner_dashboard_repository.dart';
import 'package:clinic_solution/features/owner/presentation/ai_credits_owner_section.dart';
import 'package:clinic_solution/features/payments/data/payments_repository.dart';
import 'package:clinic_solution/services/clinical_ai_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeCredits extends AiCreditsRepository {
  _FakeCredits({this.raw, this.monthDoc, this.walletDoc});
  final Map<String, dynamic>? raw, monthDoc, walletDoc;
  final saved = <AiCreditSettings>[];

  @override
  Stream<AiCreditSettings> settings() =>
      Stream.value(AiCreditSettings.fromMap(raw));
  @override
  Future<void> saveSettings(AiCreditSettings settings) async =>
      saved.add(settings);
  @override
  Stream<Map<String, dynamic>?> month(String clinicId, [DateTime? now]) =>
      Stream.value(monthDoc);
  @override
  Stream<Map<String, dynamic>?> wallet(String clinicId) =>
      Stream.value(walletDoc);
}

void main() {
  test('settings and balances match the server rules', () {
    const defaults = AiCreditSettings();
    expect(defaults.allowanceFor('free'), 20);
    expect(defaults.allowanceFor('solo_yearly'), 200);
    expect(defaults.allowanceFor('clinic_monthly'), 600);
    expect(defaults.allowanceFor('network'), 0);

    final s = AiCreditSettings.fromMap({
      'enabled': false,
      'allowances': {'solo': 250, 'Bad': 3, 'clinic': -5},
      'costs': {'lab_document': 7, 'translation': 0},
      'packs': [
        {'id': 'p1', 'credits': 50, 'amount_paise': 9900},
        {'id': 'p2', 'credits': 5, 'amount_paise': 50},
      ],
    });
    expect(s.enabled, isFalse);
    expect(s.allowanceFor('solo_monthly'), 250);
    expect(s.allowanceFor('clinic_monthly'), 600);
    expect(s.costs['lab_document'], 7);
    expect(s.costs['translation'], 1);
    expect(s.packs, const [
      AiCreditPack(id: 'p1', credits: 50, amountPaise: 9900),
    ]);
    expect(AiCreditSettings.fromMap(s.toMap()).allowances, s.allowances);

    final b = aiCreditBalance(
      settings: defaults,
      planCode: 'solo_monthly',
      month: {'allowance': 200, 'from_allowance': 150},
      wallet: {'balance': 30},
    );
    expect(b.allowanceLeft, 50);
    expect(b.totalLeft, 80);
    final fresh = aiCreditBalance(settings: defaults, planCode: 'free');
    expect(fresh.allowanceLeft, 20);
  });

  test('used-up credits get their own AI message', () {
    expect(
      aiFailureKey(
        const ClinicalAiFailure(
          'RESOURCE_EXHAUSTED',
          message: 'ai-credits-exhausted',
        ),
      ),
      'errorCredits',
    );
    expect(
      aiFailureKey(const ClinicalAiFailure('RESOURCE_EXHAUSTED')),
      'errorQuota',
    );
  });

  testWidgets('the clinic sees what is left and buys a pack', (tester) async {
    final calls = <Map<String, Object?>>[];
    final opened = <String>[];
    final payments = PaymentsRepository(
      'c1',
      command: (input) async {
        calls.add(input);
        return {
          'linkId': 'plink_1',
          'url': 'https://rzp.io/x',
          'amountPaise': 14900,
        };
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AiCreditsCard(
            clinicId: 'c1',
            planCode: 'free',
            canBuy: true,
            payments: payments,
            repository: _FakeCredits(
              monthDoc: {'allowance': 20, 'from_allowance': 20},
              walletDoc: {'balance': 3},
            ),
            openPage: (url) async {
              opened.add(url);
              return true;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('3 left'), findsOneWidget);
    expect(find.text('This month: 0 of 20 plan credits left'), findsOneWidget);
    expect(find.text('Top-up credits: 3'), findsOneWidget);
    expect(find.text('100 credits · ₹149'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ai-pack-pack_100')));
    await tester.pumpAndSettle();
    expect(calls.single, {'action': 'aiCreditsLink', 'packId': 'pack_100'});
    expect(opened.single, 'https://rzp.io/x');
    expect(find.byKey(const Key('ai-credits-message')), findsOneWidget);
  });

  testWidgets('store builds show credits without packs; off shows nothing', (
    tester,
  ) async {
    Widget card(Map<String, dynamic>? raw) => MaterialApp(
      home: Scaffold(
        body: AiCreditsCard(
          key: UniqueKey(),
          clinicId: 'c1',
          planCode: 'clinic_yearly',
          canBuy: false,
          payments: PaymentsRepository('c1', command: (_) async => {}),
          repository: _FakeCredits(raw: raw),
          openPage: (_) async => true,
        ),
      ),
    );
    await tester.pumpWidget(card(null));
    await tester.pumpAndSettle();
    expect(find.text('600 left'), findsOneWidget);
    expect(find.text('Buy more credits'), findsNothing);
    await tester.pumpWidget(card({'enabled': false}));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ai-credits-card')), findsNothing);
  });

  testWidgets('the owner edits allowances, costs and packs and gives credits', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ownerCalls = <Map<String, Object?>>[];
    final owner = OwnerDashboardRepository(
      call: (input) async {
        ownerCalls.add(input);
        return {'status': 'saved', 'balance': 50};
      },
    );
    final repo = _FakeCredits();
    final stats = OwnerStats.fromMap({
      'totals': {},
      'clinics': [
        {
          'id': 'c1',
          'name': 'Maruti Clinic',
          'ai_credits_used': 12,
          'ai_credits_allowance': 200,
          'ai_topup_balance': 0,
        },
      ],
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: OwnerAiCreditsSection(
              stats: Future.value(stats),
              owner: owner,
              repository: repo,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('200 a month'), findsOneWidget);
    expect(find.text('Used 12 of 200 · Top-up credits: 0'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ai-allowance-solo')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('ai-number-field')), '-1');
    await tester.tap(find.byKey(const ValueKey('ai-number-save')));
    await tester.pumpAndSettle();
    expect(
      find.text('Enter a whole number in the allowed range.'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('ai-number-field')),
      '300',
    );
    await tester.tap(find.byKey(const ValueKey('ai-number-save')));
    await tester.pumpAndSettle();
    expect(repo.saved.last.allowances['solo'], 300);

    await tester.tap(find.byKey(const ValueKey('ai-cost-lab_document')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('ai-number-field')), '4');
    await tester.tap(find.byKey(const ValueKey('ai-number-save')));
    await tester.pumpAndSettle();
    expect(repo.saved.last.costs['lab_document'], 4);

    await tester.tap(find.byKey(const Key('ai-pack-add')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('ai-pack-credits')), '50');
    await tester.enterText(find.byKey(const ValueKey('ai-pack-price')), '79');
    await tester.tap(find.byKey(const ValueKey('ai-pack-save')));
    await tester.pumpAndSettle();
    expect(
      repo.saved.last.packs.last,
      const AiCreditPack(id: 'pack_4', credits: 50, amountPaise: 7900),
    );

    await tester.tap(find.byKey(const ValueKey('ai-pack-remove-pack_100')));
    await tester.pumpAndSettle();
    expect(repo.saved.last.packs.map((p) => p.id), isNot(contains('pack_100')));

    await tester.tap(find.byKey(const Key('ai-credits-switch')));
    await tester.pumpAndSettle();
    expect(repo.saved.last.enabled, isFalse);

    await tester.tap(find.byKey(const ValueKey('ai-grant-c1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('ai-number-field')), '50');
    await tester.tap(find.byKey(const ValueKey('ai-number-save')));
    await tester.pumpAndSettle();
    expect(ownerCalls.single, {
      'action': 'grantAiCredits',
      'clinicId': 'c1',
      'credits': 50,
    });
  });
}
