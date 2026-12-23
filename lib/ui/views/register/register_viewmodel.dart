import 'package:flutter/material.dart';

import '../../../services/firestore_services.dart';
import '../../../core/auth/app_role.dart';
import '../../../core/auth/clinic_auth.dart';
import '../../../services/auth_services.dart';

class RegisterViewModel with ChangeNotifier {
  // Text Editing Controllers
  final TextEditingController nameController = TextEditingController();
  final TextEditingController emailController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();
  final TextEditingController phoneController = TextEditingController();
  final TextEditingController clinicNameController = TextEditingController();

  // final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFireStore _fireStoreService = FirebaseFireStore();

  RegisterViewModel([String? kind])
    : role = kind == 'clinic' ? AppRole.clinicAdmin : AppRole.patient;

  AppRole role;
  bool busy = false, submitted = false;

  /// Catalog key of what went wrong, shown on the form.
  String? error;

  static const roles = [AppRole.patient, AppRole.clinicAdmin, AppRole.doctor];

  void onRoleChanged(AppRole value) {
    role = value;
    error = null;
    notifyListeners();
  }

  bool get isPatient => role == AppRole.patient;

  // Validate all fields
  bool validateForm(GlobalKey<FormState> formKey) {
    return formKey.currentState?.validate() ?? false;
  }

  /// Creates the account. Patients are signed in and can start at once; a
  /// clinic waits for approval. True when a patient is ready to continue.
  Future<bool> register({String locale = 'en'}) async {
    if (busy) return false;
    busy = true;
    error = null;
    notifyListeners();
    final email = emailController.text.trim();
    try {
      await _fireStoreService.registerUserData(
        email,
        passwordController.text,
        nameController.text.trim(),
        phoneController.text,
        role.storageValue,
        clinicNameController.text,
        locale: locale,
      );
      if (isPatient) {
        await AuthService().login(email, passwordController.text);
        return true;
      }
      submitted = true;
    } catch (e) {
      error = switch (e is AuthException ? e.code : '') {
        'email-already-in-use' => 'emailUsed',
        'weak-password' => 'weakPassword',
        'invalid-email' => 'badEmail',
        'network-request-failed' => 'offline',
        'too-many-requests' => 'tooMany',
        _ => 'failed',
      };
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
    return false;
  }

  bool _disposed = false;

  // Dispose controllers
  @override
  void dispose() {
    _disposed = true;
    nameController.dispose();
    emailController.dispose();
    passwordController.dispose();
    phoneController.dispose();
    clinicNameController.dispose();
    super.dispose();
  }
}
