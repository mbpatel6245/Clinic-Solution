import 'package:clinic_solution/core/auth/app_role.dart';
import 'package:clinic_solution/data/datasources/clinical_models.dart';
import 'package:clinic_solution/shared/presentation/adaptive_workspace.dart';
import 'package:clinic_solution/ui/views/home/revamp/practice_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'visual_harness.dart';

/// The signed-in shell (header, navigation, actions) with the dashboard, at
/// phone and tablet sizes, including the phone navigation drawer.
void main() {
  testWidgets('workspace shell on phone and tablet', (tester) async {
    if (!figmaReview) return;
    await loadReviewFonts(tester);
    final now = DateTime(2026, 10, 20, 10, 30);
    final patients = [
      for (final (i, n) in [
        'Kavita Rao',
        'Arjun Nair',
        'Meera Iyer',
        'Vikram Singh',
      ].indexed)
        PatientModel(
          id: 'p$i',
          firstName: n,
          age: 30 + i,
          gender: 'female',
          createdAt: now,
        ),
    ];
    final appts = [
      for (final (i, p) in patients.indexed)
        AppointmentModel(
          id: 'a$i',
          patientName: p.firstName,
          phone: '',
          patientId: p.id,
          patient: p,
          scheduledAt: DateTime(2026, 10, 20, 9 + i),
          status: i < 2 ? 'completed' : 'confirmed',
          practitionerName: 'Dr. Ananya Mehta',
        ),
    ];
    const destinations = [
      WorkspaceDestination(
        id: 'dashboard',
        label: 'Dashboard',
        icon: Icons.dashboard_outlined,
      ),
      WorkspaceDestination(
        id: 'reception',
        label: 'Reception',
        icon: Icons.format_list_numbered,
      ),
      WorkspaceDestination(
        id: 'appointments',
        label: 'Appointments',
        icon: Icons.calendar_month_outlined,
      ),
      WorkspaceDestination(
        id: 'patients',
        label: 'Patients',
        icon: Icons.people_outline,
      ),
      WorkspaceDestination(
        id: 'billing',
        label: 'Billing',
        icon: Icons.receipt_long_outlined,
      ),
      WorkspaceDestination(
        id: 'reminders',
        label: 'Reminders',
        icon: Icons.notifications_none,
      ),
      WorkspaceDestination(
        id: 'clinicSetup',
        label: 'Clinic settings',
        icon: Icons.settings_outlined,
      ),
    ];
    Widget shell() => reviewApp(
      AdaptiveWorkspace(
        figmaNavigation: true,
        workspaceLabel: 'Clinic admin',
        clinicLabel: 'Maruti Clinic',
        footer: const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(child: Icon(Icons.person_outline)),
          title: Text('Dr. Ananya Mehta'),
          subtitle: Text('Clinic admin'),
        ),
        destinations: destinations,
        selectedId: 'dashboard',
        onSelect: (_) {},
        title: 'Dashboard',
        actions: [
          IconButton(
            tooltip: 'Add patient',
            onPressed: () {},
            icon: const Icon(Icons.person_add_alt_outlined),
          ),
          IconButton(
            tooltip: 'Switch clinic',
            onPressed: () {},
            icon: const Icon(Icons.domain_outlined),
          ),
          IconButton(
            tooltip: 'Language',
            onPressed: () {},
            icon: const Icon(Icons.translate),
          ),
          IconButton(
            tooltip: 'My profile',
            onPressed: () {},
            icon: const Icon(Icons.account_circle_outlined),
          ),
          IconButton(
            tooltip: 'Log out',
            onPressed: () {},
            icon: const Icon(Icons.logout),
          ),
        ],
        compactActions: [
          IconButton(
            tooltip: 'Add patient',
            onPressed: () {},
            icon: const Icon(Icons.person_add_alt_outlined),
          ),
        ],
        compactMenu: [
          for (final (icon, label) in [
            (Icons.domain_outlined, 'Switch clinic'),
            (Icons.translate, 'Language'),
            (Icons.account_circle_outlined, 'My profile'),
            (Icons.logout, 'Log out'),
          ])
            WorkspaceMenuAction(icon: icon, label: label, onSelected: (_) {}),
        ],
        child: PracticeDashboardView(
          patients: patients,
          appointments: appts,
          available: AppFeature.values.toSet(),
          onOpen: (_) {},
          now: now,
          displayName: 'Dr. Ananya Mehta',
        ),
      ),
    );
    for (final (name, w, h) in [
      ('shell-phone', 390.0, 844.0),
      ('shell-tablet-portrait', 820.0, 1180.0),
      ('shell-tablet-landscape', 1180.0, 820.0),
      ('shell-tablet-small', 600.0, 960.0),
    ]) {
      await captureScreen(tester, name, shell(), width: w, height: h);
    }
    await captureScreen(
      tester,
      'shell-phone-drawer',
      shell(),
      width: 390,
      height: 844,
      beforeCapture: (tester) async {
        tester.state<ScaffoldState>(find.byType(Scaffold).first).openDrawer();
      },
    );
  });
}
