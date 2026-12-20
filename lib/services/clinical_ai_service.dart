import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../l10n/app_languages.dart';

enum ClinicalAiTask { labText, translation, consultationSummary }

/// Largest report the server accepts for a scan (Figma 25).
const maxAiReportBytes = 4 * 1024 * 1024;

/// File types the server reads; it checks the file signature too.
const aiReportMimeTypes = {
  'pdf': 'application/pdf',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'webp': 'image/webp',
};

/// A reviewed record the clinician already holds. Decision support may only
/// cite these by [id] (Figma 26).
class AiFact {
  const AiFact({
    required this.id,
    required this.kind,
    required this.text,
    this.date,
  });
  final String id, kind, text;
  final String? date;
  Map<String, Object> toJson() => {
    'id': id,
    'kind': kind,
    'text': text.length > 500 ? text.substring(0, 500) : text,
    'date': ?date,
  };
}

/// Prepared for the existing Firebase project. No client API key is used.
/// App Check and ID tokens must come from their SDKs, never saved in settings.
/// The application must supply its review UI before enabling this adapter.
class ClinicalAiService {
  ClinicalAiService({
    required this.projectId,
    required this.idToken,
    required this.appCheckToken,
    this.enabled = false,
    http.Client? client,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  final String projectId;
  final bool enabled;
  final Future<String?> Function() idToken, appCheckToken;
  final http.Client _client;
  final bool _ownsClient;

  Future<Map<String, dynamic>> prepareDraft({
    required String clinicId,
    required ClinicalAiTask task,
    required String sourceText,
    String? language,
  }) async {
    if (!enabled) throw StateError('AI assistance is disabled.');
    if (!RegExp(r'^[a-z0-9-]+$').hasMatch(projectId) ||
        !RegExp(r'^[\w-]{1,128}$').hasMatch(clinicId) ||
        sourceText.trim().isEmpty ||
        sourceText.length > 20000 ||
        (task == ClinicalAiTask.translation &&
            !AppLanguages.supports(language ?? ''))) {
      throw ArgumentError('Invalid draft request.');
    }
    return _call({
      'clinicId': clinicId,
      'task': switch (task) {
        ClinicalAiTask.labText => 'lab_text',
        ClinicalAiTask.translation => 'translation',
        ClinicalAiTask.consultationSummary => 'consultation_summary',
      },
      'text': sourceText,
      'language': ?language,
    });
  }

  /// Sends a PDF or photo of a lab report. The draft lists report details
  /// and results for the clinician to check; nothing is saved.
  Future<Map<String, dynamic>> prepareReportScan({
    required String clinicId,
    required Uint8List bytes,
    required String mimeType,
  }) {
    if (!enabled) throw StateError('AI assistance is disabled.');
    if (!_validScope(clinicId) ||
        bytes.isEmpty ||
        bytes.length > maxAiReportBytes ||
        !aiReportMimeTypes.containsValue(mimeType)) {
      throw ArgumentError('Invalid report.');
    }
    return _call({
      'clinicId': clinicId,
      'task': 'lab_document',
      'document': {'mimeType': mimeType, 'data': base64Encode(bytes)},
    });
  }

  /// Asks for review prompts that cite only the supplied reviewed facts.
  Future<Map<String, dynamic>> prepareDecisionSupport({
    required String clinicId,
    required List<AiFact> facts,
  }) {
    if (!enabled) throw StateError('AI assistance is disabled.');
    if (!_validScope(clinicId) || facts.isEmpty || facts.length > 80) {
      throw ArgumentError('Invalid facts.');
    }
    return _call({
      'clinicId': clinicId,
      'task': 'decision_support',
      'facts': [for (final f in facts) f.toJson()],
    });
  }

  bool _validScope(String clinicId) =>
      RegExp(r'^[a-z0-9-]+$').hasMatch(projectId) &&
      RegExp(r'^[\w-]{1,128}$').hasMatch(clinicId);

  Future<Map<String, dynamic>> _call(Map<String, Object?> data) async {
    final auth = await idToken(), check = await appCheckToken();
    if (auth == null || auth.isEmpty || check == null || check.isEmpty) {
      throw StateError('Verified sign-in is required.');
    }
    final response = await _client
        .post(
          Uri.https(
            'asia-south1-$projectId.cloudfunctions.net',
            '/prepareClinicalAiDraft',
          ),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $auth',
            'X-Firebase-AppCheck': check,
          },
          body: jsonEncode({'data': data}),
        )
        .timeout(const Duration(seconds: 120));
    // Provider errors must never expose clinical input or credentials.
    if (response.statusCode != 200) {
      throw ClinicalAiFailure(_errorStatus(response.body));
    }
    final decoded = jsonDecode(response.body);
    final result = decoded is Map ? decoded['result'] : null;
    if (result is! Map || result['reviewRequired'] != true) {
      throw const FormatException('A reviewable draft was not returned.');
    }
    return Map<String, dynamic>.from(result);
  }

  static String _errorStatus(String body) {
    try {
      final decoded = jsonDecode(body);
      final status = decoded is Map && decoded['error'] is Map
          ? decoded['error']['status']
          : null;
      return status is String ? status : 'UNKNOWN';
    } catch (_) {
      return 'UNKNOWN';
    }
  }

  void dispose() {
    if (_ownsClient) _client.close();
  }
}

/// The callable's error status, such as `FAILED_PRECONDITION` (AI is off),
/// `PERMISSION_DENIED` (plan, role or clinic opt-in) or `RESOURCE_EXHAUSTED`
/// (daily allowance). Never carries clinical content.
class ClinicalAiFailure implements Exception {
  const ClinicalAiFailure(this.status);
  final String status;
  @override
  String toString() => 'ClinicalAiFailure($status)';
}
