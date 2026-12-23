import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Screens take text sizes, corners and colours from the shared design system
/// (lib/core/design/app_theme.dart), so one change reaches the whole app.
void main() {
  // Files with a good reason to differ.
  const exempt = [
    // The design system itself.
    'lib/core/design/',
    // Printed page, measured in points.
    'lib/services/prescription_document.dart',
    // Waiting-room TV, read from across a room on a dark background.
    'lib/features/waiting_room/presentation/token_display_screen.dart',
    // Old stock screens that nothing opens, and the parts only they use.
    'lib/ui/views/home/stock_inward/list_of_stock_view.dart',
    'lib/ui/views/home/stock_inward/manage_stock_item.dart',
    'lib/ui/widgets/common_',
    'lib/core/utils/toast_utils.dart',
  ];
  final rules = {
    'text size: use AppFontSize': RegExp(
      r'fontSize: [^,)]*(?<![\w.])\d+(?![\w.])(?<!\* \d)',
    ),
    'corner: use AppRadius': RegExp(r'Radius\.circular\(\d'),
    'colour: use AppColors': RegExp(
      r'(?<!\w)Color\(0x|(?<!\w)Colors\.(?!white|transparent|black)\w+',
    ),
  };

  test('screens use the shared text sizes, corners and colours', () {
    final problems = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      final path = file.path.replaceAll(r'\', '/');
      if (file is! File || !path.endsWith('.dart')) continue;
      if (exempt.any(path.startsWith)) continue;
      for (final (i, line) in file.readAsLinesSync().indexed) {
        if (line.trimLeft().startsWith('//') || line.contains('pw.')) continue;
        for (final MapEntry(:key, :value) in rules.entries) {
          if (value.hasMatch(line)) problems.add('$path:${i + 1} $key');
        }
      }
    }
    expect(problems, isEmpty, reason: problems.join('\n'));
  });
}
