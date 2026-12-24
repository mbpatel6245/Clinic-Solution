import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Checks what is on screen against the parts of WCAG 2.2 AA a machine can
/// see: text contrast (1.4.3), a name on everything that can be pressed
/// (4.1.2) and targets of at least 24 by 24 (2.5.8).
Future<void> expectAccessible(WidgetTester tester) async {
  final semantics = tester.ensureSemantics();
  await tester.pump();
  await expectLater(tester, meetsGuideline(textContrastGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(
    tester,
    meetsGuideline(
      const MinimumTapTargetGuideline(
        size: Size(24, 24),
        link: 'https://www.w3.org/TR/WCAG22/#target-size-minimum',
      ),
    ),
  );
  semantics.dispose();
}
