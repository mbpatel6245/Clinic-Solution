import 'package:clinic_solution/shared/presentation/adaptive_workspace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('sidebar tiles paint on their own Material inside the list', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: AdaptiveWorkspace(
          figmaNavigation: true,
          clinicLabel: 'Maruti Clinic',
          footer: const Text('Footer'),
          destinations: [
            for (var i = 0; i < 18; i++)
              WorkspaceDestination(
                id: 'd$i',
                label: 'Destination $i',
                icon: Icons.circle_outlined,
              ),
          ],
          selectedId: 'd1',
          onSelect: (_) {},
          title: 'Dashboard',
          child: const SizedBox(),
        ),
      ),
    );
    final tile = find.ancestor(
      of: find.text('Destination 1'),
      matching: find.byType(ListTile),
    );
    // Ink (tile colours) is drawn on the nearest Material. If that Material
    // sits outside the scrolling list, coloured tiles paint over the clinic
    // label and footer while scrolling.
    final material = find.ancestor(of: tile, matching: find.byType(Material));
    final list = find.ancestor(of: tile, matching: find.byType(ListView));
    final nearest = tester.element(material.first);
    final listElement = tester.element(list.first);
    var insideList = false;
    nearest.visitAncestorElements((e) {
      if (e == listElement) {
        insideList = true;
        return false;
      }
      return true;
    });
    expect(insideList, isTrue);
  });
}
