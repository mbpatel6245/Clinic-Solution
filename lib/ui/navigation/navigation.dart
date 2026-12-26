import '../../features/account/presentation/invitation_screen.dart';
import '../../features/account/presentation/account_security_screen.dart';
import '../../features/access_requests/presentation/access_request_pages.dart';
import '../../core/auth/app_role.dart';
import '../../features/account/presentation/privacy_screen.dart';
import '../../features/tutorial/app_tour.dart';
import '../../features/tutorial/tour_screen.dart';
import '../../services/session_controller.dart';
import 'package:provider/provider.dart';
import '../../features/account/presentation/email_action_screen.dart';
import '../../features/public_site/presentation/public_clinic_screens.dart';
import '../../features/public_site/presentation/about_screen.dart';
import '../../features/public_site/presentation/system_pages.dart';
import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/locale_key.dart';
import '../../main.dart';
import '../views/forgot/forgot_password_screen.dart';
import '../views/home/home_screen.dart';
import '../views/login/login_screen.dart';
import '../views/register/register_screen.dart';
import '../widgets/sign_out.dart';
import 'initial_location.dart';
import 'page_titles.dart';

NoTransitionPage<void> _page(GoRouterState state, Widget child) {
  return NoTransitionPage<void>(
    key: state.pageKey,
    child: PageMetaScope(location: state.uri.path, child: child),
  );
}

final _knownTopLevel = <String>{
  '',
  Constants.navLogin,
  'staff',
  Constants.navRegister,
  Constants.navForgot,
  Constants.navHome,
  Constants.navAppointment,
  'account-security',
  'tour',
};

final GoRouter router = GoRouter(
  navigatorKey: navigatorKey,
  initialLocation: initialClinicLocation(
    web: kIsWeb,
    uri: launchUri,
    showTour: AppTour.due,
  ),
  overridePlatformDefaultLocation: kIsWeb,
  errorPageBuilder: (context, state) => _page(state, const NotFoundScreen()),
  redirect: (context, state) {
    final isLoggedIn = ClinicAuth.instance.currentUser != null;
    final isAuthenticationRoute = <String>{
      '/${Constants.navLogin}',
      '/staff',
      '/tour',
      '/${Constants.navRegister}',
      '/${Constants.navForgot}',
      '/${Constants.navAppointment}',
    }.contains(state.matchedLocation);
    // Public clinic pages and the directory are open to everyone.
    final isPublicRoute =
        state.matchedLocation == '/find' ||
        state.matchedLocation == '/auth-action' ||
        state.matchedLocation == '/invite' ||
        state.matchedLocation == '/privacy' ||
        state.matchedLocation == '/terms' ||
        state.matchedLocation == '/refunds' ||
        state.matchedLocation == '/delete-account' ||
        state.matchedLocation == '/contact' ||
        state.matchedLocation == '/about' ||
        state.matchedLocation == '/session-expired' ||
        state.matchedLocation.startsWith('/c/');
    if (isPublicRoute) return null;
    // An unknown address shows the public "page not found" page to
    // everyone; it never reveals anything private.
    if (!_knownTopLevel.contains(state.uri.pathSegments.firstOrNull ?? '')) {
      return null;
    }

    if (!isLoggedIn && !isAuthenticationRoute) {
      return '/${Constants.navLogin}';
    }

    if (isLoggedIn &&
        [
          '/${Constants.navLogin}',
          '/staff',
          '/tour',
        ].contains(state.matchedLocation)) {
      return '/${Constants.navHome}';
    }

    return null;
  },
  routes: <RouteBase>[
    GoRoute(
      // One sign-in for everyone; old links and bookmarks still work.
      path: '/staff',
      redirect: (context, state) => '/${Constants.navLogin}',
    ),
    GoRoute(
      path: '/${Constants.navLogin}',
      pageBuilder: (context, state) => _page(state, LoginScreen()),
    ),
    GoRoute(
      path: '/tour',
      pageBuilder: (context, state) => _page(state, const TourScreen()),
    ),
    GoRoute(
      path: '/${Constants.navRegister}',
      pageBuilder: (context, state) =>
          _page(state, RegisterScreen(kind: state.uri.queryParameters['for'])),
    ),
    GoRoute(
      path: '/${Constants.navForgot}',
      pageBuilder: (context, state) => _page(state, ForgotPasswordScreen()),
    ),
    GoRoute(
      path: '/${Constants.navHome}',
      pageBuilder: (context, state) => _page(
        state,
        HomeScreen(open: state.uri.queryParameters['open'], opened: state.uri),
      ),
    ),
    GoRoute(
      path: '/auth-action',
      pageBuilder: (context, state) => _page(
        state,
        EmailActionScreen(
          code: state.uri.queryParameters['oobCode'] ?? '',
          mode: state.uri.queryParameters['mode'] ?? '',
        ),
      ),
    ),
    GoRoute(
      path: '/invite',
      pageBuilder: (context, state) =>
          _page(state, const InvitationScreen(onSignOut: signOutToLogin)),
    ),
    GoRoute(
      path: '/privacy',
      pageBuilder: (context, state) => _page(state, const PrivacyScreen()),
    ),
    GoRoute(
      path: '/terms',
      pageBuilder: (context, state) => _page(state, const TermsScreen()),
    ),
    GoRoute(
      path: '/refunds',
      pageBuilder: (context, state) => _page(state, const RefundScreen()),
    ),
    GoRoute(
      path: '/delete-account',
      pageBuilder: (context, state) =>
          _page(state, const DeleteAccountInfoScreen()),
    ),
    GoRoute(
      path: '/account-security',
      pageBuilder: (context, state) => _page(
        state,
        AccountSecurityScreen(
          extraSide: _accessCard(context),
          onSignedOut: signOutToLogin,
        ),
      ),
    ),
    GoRoute(
      path: '/contact',
      pageBuilder: (context, state) => _page(state, const ContactScreen()),
    ),
    GoRoute(
      path: '/session-expired',
      pageBuilder: (context, state) => _page(
        state,
        SessionExpiredScreen(
          onLeave: () => context.read<SessionController>().acknowledgeExpiry(),
        ),
      ),
    ),
    GoRoute(
      path: '/about',
      pageBuilder: (context, state) => _page(state, const AboutScreen()),
    ),
    GoRoute(
      path: '/find',
      pageBuilder: (context, state) => _page(state, const FindClinicScreen()),
    ),
    GoRoute(
      path: '/c/:code',
      pageBuilder: (context, state) => _page(
        state,
        PublicClinicScreen(code: state.pathParameters['code'] ?? ''),
      ),
      routes: [
        GoRoute(
          path: 'book',
          pageBuilder: (context, state) => _page(
            state,
            PublicBookingScreen(code: state.pathParameters['code'] ?? ''),
          ),
        ),
      ],
    ),
    GoRoute(
      path: '/${Constants.navAppointment}',
      // Patients choose the clinic (and optionally the doctor) first.
      redirect: (context, state) => '/find',
    ),
  ],
);

/// Staff in one clinic can ask for more access from their preferences page.
List<Widget> _accessCard(BuildContext context) {
  final session = context.read<SessionController>();
  final uid = ClinicAuth.instance.currentUser?.uid ?? '';
  if (uid.isEmpty ||
      session.isAllClinics ||
      session.activeClinicId.isEmpty ||
      session.roles.isEmpty ||
      session.roles.contains(AppRole.patient)) {
    return const [];
  }
  return [
    MyAccessRequestsCard(
      key: ValueKey('my-access-${session.activeClinicId}'),
      clinicId: session.activeClinicId,
      uid: uid,
    ),
  ];
}
