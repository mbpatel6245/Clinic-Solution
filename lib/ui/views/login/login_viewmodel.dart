import 'dart:async';

import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:clinic_solution/core/auth/unlock_verifier.dart';
import 'package:clinic_solution/core/store/store.dart';
import 'package:flutter/material.dart';
import 'package:clinic_solution/l10n/generated/app_localizations.dart';

import '../../../main.dart';
import '../../../services/auth_services.dart';
import '../../../l10n/ui_text.dart';
import '../../../core/design/revamp_labels.dart';
import '../../../services/local/secure_data_viewmodel.dart';

class LoginViewModel with ChangeNotifier {
  final emailController = TextEditingController();
  final passwordController = TextEditingController();

  final AuthService _authService = AuthService();
  final SecureDataViewModel _secureDataViewModel;

  LoginViewModel(this._secureDataViewModel);

  bool _signingIn = false;
  bool _disposed = false;
  bool get signingIn => _signingIn;

  /// Shown on the form, where the person is looking.
  String? _error;
  String? get error => _error;

  /// [onInvited] runs instead of [signInCallback] for someone a clinic
  /// invited who has not accepted yet: accepting is what opens their access.
  Future<void> signIn(
    Function(User?) signInCallback, {
    required VoidCallback onInvited,
  }) async {
    if (_signingIn) return;
    _signingIn = true;
    _error = null;
    notifyListeners();
    try {
      UserCredential userCredential = await _authService.login(
        emailController.text.trim(),
        passwordController.text,
      );
      // await _secureDataViewModel.saveData(jsonEncode(userCredential.user));
      // signInCallback(userCredential.user);

      // Extract necessary fields from the user object
      final user = userCredential.user;
      if (user != null) {
        final profile = await ClinicStore.instance
            .collection('users')
            .doc(user.uid)
            .get();
        if (!profile.exists) {
          await ClinicAuth.instance.signOut();
          throw AuthException(
            code: 'profile-missing',
            message:
                'Your sign-in account exists, but its clinic profile is missing. Contact the Product Owner to restore access.',
          );
        }
        final status = profile.data()?['status'] ?? 'approved';
        if (status == 'pending' && profile.data()?['invited_account'] == true) {
          onInvited();
          return;
        }
        if (status != 'approved') {
          await ClinicAuth.instance.signOut();
          throw AuthException(
            code: 'approval-pending',
            message: 'Your account is waiting for approval by Uvilo.',
          );
        }
        if (user.email != null && profile.data()?['email'] != user.email) {
          await profile.reference.update({
            'email': user.email,
            'email_normalized': user.email!.trim().toLowerCase(),
            'updated_at': FieldValue.serverTimestamp(),
          });
        }
        // Save user data securely
        await _secureDataViewModel.saveData(
          user.uid,
          user.email ?? '',
          user.displayName ?? '',
          user.photoURL ?? '',
          user.phoneNumber ?? '',
        );

        // Lets this person unlock the screen later without internet.
        unawaited(
          UnlockVerifier.instance.remember(user.uid, passwordController.text),
        );

        // Notify UI of successful login
        signInCallback(user);
      }
    } catch (e, stacktrace) {
      debugPrint(stacktrace.toString());
      await ClinicAuth.instance.signOut();
      await _secureDataViewModel.clearData();
      if (_disposed || navigatorKey.currentContext?.mounted != true) return;

      final context = navigatorKey.currentContext!;
      final strings = AppLocalizations.of(context)!;
      _error = switch (e is AuthException ? e.code : '') {
        'approval-pending' => RevampLabels.of(context).text('approvalPending'),
        'profile-missing' => RevampLabels.of(context).text('profileMissing'),
        'network-request-failed' => context.tr('signin', 'offline'),
        'too-many-requests' => context.tr('signin', 'tooMany'),
        'user-disabled' => context.tr('signin', 'disabled'),
        _ when e is AuthException => strings.userAuthenticationFailed,
        // Signed in, but the profile could not be read.
        _ => context.tr('signin', 'offline'),
      };
    } finally {
      _signingIn = false;
      if (!_disposed) notifyListeners();
    }
  }

  bool validateForm(GlobalKey<FormState> formKey) {
    return formKey.currentState?.validate() ?? false;
  }

  @override
  void dispose() {
    _disposed = true;
    emailController.dispose();
    passwordController.dispose();
    //_errorController.close();
    super.dispose();
  }
}
