import 'dart:typed_data';

import '../../core/auth/app_role.dart';
import '../../core/auth/clinic_auth.dart';
import '../../core/platform/app_backend.dart';
import '../../core/platform/app_check_setup.dart';
import '../../services/clinical_ai_service.dart';
import '../../services/session_controller.dart';

/// Turns a scanned report into a server-verified draft (Figma 25).
typedef LabReportScanner =
    Future<Map<String, dynamic>> Function(Uint8List bytes, String mimeType);

/// Asks for review prompts that cite only the given facts (Figma 26).
typedef DecisionSupportPreparer =
    Future<Map<String, dynamic>> Function(List<AiFact> facts);

/// AI buttons show only when the clinic opted in (Clinic profile > AI
/// assistance) and this device can send App Check tokens: web with a site
/// key, Android, iOS and macOS. Windows and Linux have no App Check.
///
/// Showing a button is not permission: the server checks its own switch,
/// the clinic's plan, the user's role and the daily allowance on every call.
bool aiAvailable(SessionController session) =>
    session.aiEnabled &&
    !session.isAllClinics &&
    AppCheckSetup.availableHere &&
    session.roles.any(
      (r) =>
          r == AppRole.doctor ||
          r == AppRole.clinicAdmin ||
          r == AppRole.branchManager ||
          r == AppRole.platformOwner,
    );

Future<T> _withService<T>(
  Future<T> Function(ClinicalAiService service) action,
) async {
  final service = ClinicalAiService(
    projectId: AppBackend.projectId,
    enabled: true,
    idToken: () async =>
        await ClinicAuth.instance.currentUser?.getIdToken() ?? '',
    appCheckToken: () async => await AppCheckSetup.token() ?? '',
  );
  try {
    return await action(service);
  } finally {
    service.dispose();
  }
}

LabReportScanner? defaultLabReportScanner(SessionController session) {
  if (!aiAvailable(session)) return null;
  final clinicId = session.activeClinicId;
  return (bytes, mimeType) => _withService(
    (s) => s.prepareReportScan(
      clinicId: clinicId,
      bytes: bytes,
      mimeType: mimeType,
    ),
  );
}

DecisionSupportPreparer? defaultDecisionSupport(SessionController session) {
  if (!aiAvailable(session)) return null;
  final clinicId = session.activeClinicId;
  return (facts) => _withService(
    (s) => s.prepareDecisionSupport(clinicId: clinicId, facts: facts),
  );
}

/// Label key (namespace `aiAssist`) for an AI failure. Never shows
/// provider text, which can contain clinical data.
String aiFailureKey(Object error) => switch (error) {
  ClinicalAiFailure(status: 'FAILED_PRECONDITION') => 'errorOff',
  ClinicalAiFailure(status: 'PERMISSION_DENIED') => 'errorNotAllowed',
  ClinicalAiFailure(
    status: 'RESOURCE_EXHAUSTED',
    message: 'ai-credits-exhausted',
  ) =>
    'errorCredits',
  ClinicalAiFailure(status: 'RESOURCE_EXHAUSTED') => 'errorQuota',
  ClinicalAiFailure(status: 'INVALID_ARGUMENT') => 'errorFile',
  ClinicalAiFailure(status: 'DATA_LOSS') => 'errorUnverified',
  _ => 'errorGeneric',
};
