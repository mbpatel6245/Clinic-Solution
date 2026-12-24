import 'package:clinic_solution/core/design/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

void main() {
  // printing 6.0.0 moved to widgets that cannot find our app's labels and
  // theme. Everything still compiled, but the preview failed when opened.
  testWidgets('the print preview toolbar works inside our app', (tester) async {
    final document = pw.Document()
      ..addPage(pw.Page(build: (_) => pw.Text('Rx')));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: PdfPreview(build: (_) => document.save())),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    expect(find.byType(DropdownButton<PdfPageFormat>), findsOneWidget);
  });
}
