import 'dart:async';

import 'package:clinic_solution/services/firestore_services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:provider/provider.dart';

import 'core/platform/app_check_setup.dart';
import 'core/platform/app_backend.dart';
import 'core/platform/app_insights.dart';
import 'core/platform/push_notifications.dart';
import 'core/platform/firebase_runtime.dart';
import 'core/platform/linux_backend.dart';
import 'core/platform/open_login_page.dart';
import 'core/platform/tap_gate.dart';
import 'core/platform/third_party_licences.dart';
import 'core/auth/clinic_auth.dart' show ClinicAuth;
import 'core/auth/firebase_clinic_auth.dart';
import 'core/store/firestore_store.dart';
import 'core/store/renewable_firestore.dart';
import 'core/store/store.dart' show ClinicStore;
import 'core/design/app_theme.dart';
import 'core/design/clinic_brand.dart';
import 'core/utils/locale_provider.dart';
import 'features/tutorial/app_tour.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'firebase_options.dart';
import 'l10n/app_languages.dart';
import 'l10n/generated/app_localizations.dart';
import 'ui/navigation/initial_location.dart';
import 'ui/navigation/navigation.dart';
import 'services/end_session.dart';
import 'services/local_clinic_data.dart';
import 'services/session_controller.dart';
import 'services/sync_status_service.dart';
import 'ui/widgets/idle_lock.dart';
import 'ui/widgets/sign_out.dart';
import 'ui/widgets/starting_screen.dart';

void main() {
  ClinicWidgetsBinding.ensureInitialized();
  // Clean web addresses (/home, not /login#/home). The server and the
  // service worker already send every unknown path to index.html, and old
  // #/ links still open the right page (see initialClinicLocation).
  usePathUrlStrategy();
  launchUri; // Remember the requested page before start-up changes it.
  registerThirdPartyLicences();
  runApp(const ClinicBootstrap());
}

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

class ClinicBootstrap extends StatefulWidget {
  const ClinicBootstrap({super.key});

  @override
  State<ClinicBootstrap> createState() => _ClinicBootstrapState();
}

class _ClinicBootstrapState extends State<ClinicBootstrap> {
  late Future<void> _initialization = _initializeServices();
  bool _listening = false;

  /// Erases the saved clinic data after a sign-out. Firestore only allows it
  /// while nothing uses it, so every screen closes and opens again.
  Future<void> _eraseAndRestart() async {
    if (!mounted) return;
    final restarted = _restartStore();
    setState(() => _initialization = restarted);
    try {
      await restarted;
    } catch (_) {
      // The start-up screen shows it, with a Retry button.
    }
  }

  Future<void> _restartStore() async {
    // Let the screens and their listeners close first.
    await WidgetsBinding.instance.endOfFrame;
    try {
      await FirebaseFirestore.instance.terminate();
    } catch (error) {
      debugPrint('Saved data could not be closed: $error');
      // The page still holds the data; loading it afresh lets go of it.
      if (kIsWeb) return openLoginPage();
    }
    if (kIsWeb) RenewableFirestore.renewAll();
    await _openStore();
  }

  /// Runs before anything reads the store. A failure (another browser tab
  /// still has it open) leaves the request for the next start.
  Future<void> _eraseIfDue(FirebaseFirestore firestore) async {
    if (!await LocalClinicData.eraseDue) return;
    if (ClinicAuth.instance.currentUser != null) return;
    try {
      // Another tab can hold the data open; do not keep the app waiting.
      await firestore.clearPersistence().timeout(const Duration(seconds: 5));
      await LocalClinicData.erased();
    } catch (error) {
      debugPrint('Saved data could not be erased yet: $error');
    }
  }

  Future<void> _initializeServices() async {
    if (!FirebaseRuntime.isSupported) {
      // Linux: no Firebase plugins, so use the REST connection instead.
      await LinuxBackend.start();
      return;
    }

    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
    AppBackend.configure(projectId: Firebase.app().options.projectId);
    await AppInsights.start();
    await AppCheckSetup.activate();

    if (kIsWeb) RenewableFirestore.install();
    ClinicAuth.instance = FirebaseClinicAuth();
    await _openStore();
    await AppTour.load(signedIn: ClinicAuth.instance.currentUser != null);
    if (_listening) return;
    _listening = true;
    ClinicAuth.instance.authStateChanges().listen((user) {
      if (user != null) unawaited(LocalClinicData.cancelErase());
    });
    _startPushNotifications();
    _loadCommonFonts();
    // The route pattern ('/c/:code'), never the address with its values.
    router.routerDelegate.addListener(() {
      AppInsights.pageOpened(
        router.routerDelegate.currentConfiguration.fullPath,
      );
    });
  }

  /// Opens Firestore with offline data and finishes an erase that is due.
  Future<void> _openStore() async {
    final firestore = FirebaseFirestore.instance;
    ClinicStore.instance = FirestoreClinicStore(firestore);
    if (kIsWeb) {
      try {
        firestore.settings = const Settings(
          persistenceEnabled: true,
          cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
          webPersistentTabManager: WebPersistentMultipleTabManager(),
        );
      } on FirebaseException catch (error) {
        // Private browsing and competing tabs can reject IndexedDB access.
        // Firestore still remains available in online-only mode.
        debugPrint('Firestore web persistence unavailable: ${error.code}');
      }
    } else {
      firestore.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      );
    }
    await _eraseIfDue(firestore);
    eraseSavedClinicData = _eraseAndRestart;
  }

  /// Other scripts' fonts, once the first page has been drawn.
  void _loadCommonFonts() {
    Timer(const Duration(seconds: 2), () {
      AppLanguages.loadCommonFonts().catchError((Object error) {
        debugPrint('Fonts could not load: $error');
      });
    });
  }

  /// App notifications: handlers now, and a quiet re-registration after each
  /// sign-in for people who already turned them on. Never blocks start-up.
  void _startPushNotifications() {
    if (!PushNotifications.isSupported) return;
    final push = PushNotifications.instance;
    push.onOpenLink = router.go;
    unawaited(
      push.attachHandlers().catchError((Object e) {
        debugPrint('Push handlers unavailable: $e');
      }),
    );
    ClinicAuth.instance.authStateChanges().listen((user) {
      if (user != null) unawaited(push.syncForSignedInUser());
    });
  }

  void _retry() {
    setState(() {
      _initialization = _initializeServices();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _initialization,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const _BootstrapScreen();
        }

        if (snapshot.hasError) {
          return _BootstrapScreen(error: snapshot.error, onRetry: _retry);
        }

        return MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => LocaleProvider()),
            ChangeNotifierProvider(create: (_) => FirebaseFireStore()),
            ChangeNotifierProvider(create: (_) => SessionController()),
            ChangeNotifierProvider(create: (_) => SyncStatusService()),
          ],
          child: const MyApp(),
        );
      },
    );
  }
}

class _BootstrapScreen extends StatelessWidget {
  const _BootstrapScreen({this.error, this.onRetry});

  final Object? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      // Null keeps the page's own <title> on the web while the app starts
      // (MaterialApp's default '' would blank it for search engines).
      title: null,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      // No navigator: it would rewrite the address bar to "/", and after a
      // sign-out that is where a page refresh would land. The scope takes the
      // keyboard focus a navigator would hold.
      builder: (context, _) => FocusScope(
        autofocus: true,
        child: error == null
            ? StartingScreen(
                message: signingOut.value ?? 'Starting ${ClinicBrand.name}…',
              )
            : Scaffold(
                body: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.cloud_off, size: 64),
                      const SizedBox(height: 16),
                      const Text('Unable to initialize online services.'),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: onRetry,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final locale = context.select<LocaleProvider, Locale>(
      (value) => value.locale,
    );

    return MaterialApp.router(
      // On the web each page sets its own title (PageMetaScope).
      title: kIsWeb ? null : ClinicBrand.name,
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: PushNotifications.instance.messengerKey,
      builder: (context, child) => AdaptiveTheme(
        child: SignOutCover(
          signingOut: signingOut,
          child: IdleLock(
            onSignOut: () => signOutToLogin(context),
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      theme: AppTheme.forLocale(locale),
      routerConfig: router,
    );
  }
}
