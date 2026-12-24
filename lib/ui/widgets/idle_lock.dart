import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/auth/clinic_auth.dart';
import '../../core/auth/unlock_verifier.dart';
import '../../core/design/app_theme.dart';
import '../../l10n/ui_text.dart';
import 'auth_layout.dart';

/// Keeps the screen from locking while [child] is shown, for displays that
/// nobody touches, such as the waiting-room board. If the time ran out
/// meanwhile, the app locks as soon as the display closes.
class IdleLockPause extends StatefulWidget {
  const IdleLockPause({super.key, required this.child});
  final Widget child;

  static final ValueNotifier<int> active = ValueNotifier(0);

  @override
  State<IdleLockPause> createState() => _IdleLockPauseState();
}

class _IdleLockPauseState extends State<IdleLockPause> {
  @override
  void initState() {
    super.initState();
    IdleLockPause.active.value++;
  }

  @override
  void dispose() {
    // Listeners may rebuild, which is not allowed while the tree is changing.
    scheduleMicrotask(() => IdleLockPause.active.value--);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Locks an unattended computer (OWASP ASVS 5.0, V7.3.1).
///
/// After [limit] without a click or key press the app is covered and asks for
/// the password. The page underneath stays as it was, so a half-written note
/// is not lost. Phones and tablets rely on the device's own lock instead,
/// except in a browser.
class IdleLock extends StatefulWidget {
  const IdleLock({
    super.key,
    required this.child,
    required this.onSignOut,
    this.auth,
    this.enabled,
    this.limit = const Duration(minutes: 30),
    this.now = DateTime.now,
  });

  final Widget child;
  final Future<void> Function() onSignOut;
  final ClinicAuth? auth;
  final bool? enabled;
  final Duration limit;
  final DateTime Function() now;

  static const warning = Duration(minutes: 1);
  static const checkEvery = Duration(seconds: 10);

  static bool get supportedHere =>
      kIsWeb ||
      switch (defaultTargetPlatform) {
        TargetPlatform.windows ||
        TargetPlatform.macOS ||
        TargetPlatform.linux => true,
        _ => false,
      };

  @visibleForTesting
  static String storageKey(String uid) => 'IDLE_LAST_ACTIVE:$uid';

  @override
  State<IdleLock> createState() => _IdleLockState();
}

enum _Lock { open, warning, checking, locked }

class _IdleLockState extends State<IdleLock> {
  late final bool _enabled = widget.enabled ?? IdleLock.supportedHere;
  late final ClinicAuth _auth = widget.auth ?? ClinicAuth.instance;
  StreamSubscription<User?>? _users;
  AppLifecycleListener? _lifecycle;
  Timer? _timer;
  String? _uid;
  late DateTime _last = widget.now();
  DateTime? _savedAt, _lockedAt;
  _Lock _state = _Lock.open;
  bool _evaluating = false;

  @override
  void initState() {
    super.initState();
    if (!_enabled) return;
    _uid = _auth.currentUser?.uid;
    if (_uid != null) {
      // Opened again with a saved sign-in: show nothing until we know how
      // long ago it was last used.
      _state = _Lock.checking;
      unawaited(_restore(_uid!));
    }
    _users = _auth.authStateChanges().listen(_onUser);
    _timer = Timer.periodic(IdleLock.checkEvery, (_) => _evaluate());
    _lifecycle = AppLifecycleListener(onResume: _evaluate, onShow: _evaluate);
    HardwareKeyboard.instance.addHandler(_onKey);
    IdleLockPause.active.addListener(_evaluate);
  }

  @override
  void dispose() {
    if (_enabled) {
      _users?.cancel();
      _timer?.cancel();
      _lifecycle?.dispose();
      HardwareKeyboard.instance.removeHandler(_onKey);
      IdleLockPause.active.removeListener(_evaluate);
    }
    super.dispose();
  }

  void _set(_Lock value) {
    if (!mounted || value == _state) return;
    setState(() => _state = value);
  }

  void _onUser(User? user) {
    if (user?.uid == _uid) return;
    _uid = user?.uid;
    if (user != null) _touch(force: true);
    _set(_Lock.open);
  }

  /// Last use on this device, including other tabs of the same browser.
  Future<DateTime?> _stored(String uid) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.reload();
    final millis = preferences.getInt(IdleLock.storageKey(uid));
    return millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis);
  }

  Future<void> _restore(String uid) async {
    DateTime? stored;
    try {
      stored = await _stored(uid);
    } catch (_) {
      // Unreadable storage: count from now.
    }
    if (!mounted || uid != _uid || _state != _Lock.checking) return;
    if (stored != null && widget.now().difference(stored) >= widget.limit) {
      _last = stored;
      _lock();
    } else {
      _touch(force: true);
      _set(_Lock.open);
    }
  }

  void _touch({bool force = false}) {
    final now = _last = widget.now();
    final uid = _uid;
    if (uid == null) return;
    final saved = _savedAt;
    if (!force &&
        saved != null &&
        now.difference(saved) < const Duration(seconds: 20)) {
      return;
    }
    _savedAt = now;
    unawaited(
      SharedPreferences.getInstance()
          .then(
            (preferences) => preferences.setInt(
              IdleLock.storageKey(uid),
              now.millisecondsSinceEpoch,
            ),
          )
          .catchError((Object _) => false),
    );
  }

  void _lock() {
    _lockedAt = widget.now();
    FocusManager.instance.primaryFocus?.unfocus();
    _set(_Lock.locked);
  }

  void _onActivity() {
    if (_uid == null || _state == _Lock.locked || _state == _Lock.checking) {
      return;
    }
    // A computer waking from sleep: the first touch must not reset the clock.
    if (widget.now().difference(_last) >= widget.limit) {
      unawaited(_evaluate());
      return;
    }
    _touch();
    _set(_Lock.open);
  }

  bool _onKey(KeyEvent event) {
    _onActivity();
    return false;
  }

  Future<void> _evaluate() async {
    final uid = _uid;
    if (uid == null || _evaluating || _state == _Lock.checking) return;
    if (_state != _Lock.locked &&
        widget.now().difference(_last) < widget.limit - IdleLock.warning) {
      return;
    }
    _evaluating = true;
    try {
      DateTime? elsewhere;
      try {
        elsewhere = await _stored(uid);
      } catch (_) {
        // Decide from this window alone.
      }
      if (!mounted || uid != _uid) return;
      if (_state == _Lock.locked) {
        // Unlocked in another tab.
        if (elsewhere != null && elsewhere.isAfter(_lockedAt!)) {
          _last = elsewhere;
          _set(_Lock.open);
        }
        return;
      }
      if (elsewhere != null && elsewhere.isAfter(_last)) _last = elsewhere;
      final idle = widget.now().difference(_last);
      if (IdleLockPause.active.value > 0) {
        _set(_Lock.open);
      } else if (idle >= widget.limit) {
        _lock();
      } else if (idle >= widget.limit - IdleLock.warning) {
        _set(_Lock.warning);
      } else {
        _set(_Lock.open);
      }
    } finally {
      _evaluating = false;
    }
  }

  /// Null when unlocked, otherwise the label key of what went wrong.
  Future<(String, String)?> _unlock(String password) async {
    final user = _auth.currentUser;
    final email = user?.email;
    if (user == null || email == null) return ('signin', 'offline');
    try {
      await _auth.signInWithEmailAndPassword(email: email, password: password);
      unawaited(UnlockVerifier.instance.remember(user.uid, password));
    } on AuthException catch (error) {
      if (error.code == 'too-many-requests') return ('signin', 'tooMany');
      if (error.code == 'user-disabled') return ('signin', 'disabled');
      if (error.code != 'network-request-failed') {
        return ('account', 'securityWrongPassword');
      }
      final verifier = UnlockVerifier.instance;
      if (!verifier.canCheck(user.uid)) return ('lock', 'needInternet');
      if (!await verifier.matches(user.uid, password)) {
        return ('account', 'securityWrongPassword');
      }
    } catch (_) {
      return ('lock', 'needInternet');
    }
    if (!mounted) return null;
    _touch(force: true);
    _set(_Lock.open);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return widget.child;
    final covered = _state == _Lock.locked || _state == _Lock.checking;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _onActivity(),
      onPointerHover: (_) => _onActivity(),
      onPointerSignal: (_) => _onActivity(),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Offstage(
            offstage: covered,
            child: TickerMode(
              enabled: !covered,
              child: ExcludeFocus(excluding: covered, child: widget.child),
            ),
          ),
          if (_state == _Lock.checking)
            const ColoredBox(color: AppColors.canvas),
          if (_state == _Lock.warning)
            const Align(
              alignment: Alignment.bottomCenter,
              child: _LockWarning(),
            ),
          if (_state == _Lock.locked)
            // Text fields need an overlay, and the app's own is covered.
            Overlay(
              initialEntries: [
                OverlayEntry(
                  builder: (_) =>
                      _LockScreen(unlock: _unlock, signOut: widget.onSignOut),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _LockWarning extends StatelessWidget {
  const _LockWarning();

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Semantics(
        liveRegion: true,
        child: Material(
          color: AppColors.ink,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Text(
              context.tr('lock', 'warning'),
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: AppColors.surface),
            ),
          ),
        ),
      ),
    ),
  );
}

class _LockScreen extends StatefulWidget {
  const _LockScreen({required this.unlock, required this.signOut});
  final Future<(String, String)?> Function(String password) unlock;
  final Future<void> Function() signOut;

  @override
  State<_LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<_LockScreen> {
  final _password = TextEditingController();
  bool _busy = false;
  (String, String)? _problem;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _run(Future<(String, String)?> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    (String, String)? problem;
    try {
      problem = await action();
    } catch (_) {
      problem = const ('account', 'tryAgain');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = problem;
    });
  }

  void _submit() {
    if (_password.text.isEmpty) return;
    unawaited(_run(() => widget.unlock(_password.text)));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final problem = _problem;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.lock_outline, size: 40),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    context.tr('lock', 'title'),
                    textAlign: TextAlign.center,
                    style: text.headlineSmall,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    context.tr('lock', 'body'),
                    textAlign: TextAlign.center,
                    style: text.bodyMedium,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  TextField(
                    controller: _password,
                    autofocus: true,
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    decoration: InputDecoration(
                      labelText: context.tr('account', 'securityPassword'),
                    ),
                    onSubmitted: (_) => _submit(),
                  ),
                  if (problem != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    Semantics(
                      liveRegion: true,
                      child: AuthError(context.tr(problem.$1, problem.$2)),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.md),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: Text(context.tr('lock', 'unlock')),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => unawaited(
                            _run(() async {
                              await widget.signOut();
                              return null;
                            }),
                          ),
                    child: Text(context.tr('lock', 'signOut')),
                  ),
                  Text(
                    context.tr('lock', 'signOutWarning'),
                    textAlign: TextAlign.center,
                    style: text.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
