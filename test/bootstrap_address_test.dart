import 'package:clinic_solution/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('starting up leaves the browser address alone', (tester) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.navigation,
      (call) async {
        calls.add(call.method);
        return null;
      },
    );

    await tester.pumpWidget(const ClinicBootstrap());
    await tester.pump();

    // A Navigator here would report "/" and replace the requested address.
    expect(find.byType(Navigator), findsNothing);
    expect(calls, isNot(contains('routeInformationUpdated')));
  });
}
