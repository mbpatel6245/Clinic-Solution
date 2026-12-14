import 'package:clinic_solution/shared/presentation/adaptive_workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'visual_harness.dart';

void main() {
  testWidgets('sidebar scrolled under header and footer', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    final destinations = [
      for (var i = 0; i < 18; i++)
        WorkspaceDestination(
          id: 'd$i',
          label: 'Destination $i',
          icon: Icons.circle_outlined,
        ),
    ];
    await captureScreen(
      tester,
      'sidebar-scrolled',
      reviewApp(
        AdaptiveWorkspace(
          figmaNavigation: true,
          clinicLabel: 'Maruti Clinic',
          workspaceLabel: 'Clinic admin',
          footer: const ListTile(title: Text('Footer user')),
          destinations: destinations,
          selectedId: 'd3',
          onSelect: (_) {},
          title: 'Dashboard',
          child: const SizedBox(),
        ),
      ),
      width: 1280,
      height: 600,
      beforeCapture: (tester) async {
        await tester.drag(find.text('Destination 5'), const Offset(0, -120));
      },
    );
  });
}
