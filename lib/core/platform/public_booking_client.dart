import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../data/datasources/clinical_models.dart';
import 'app_backend.dart';

class PublicBookingFailure implements Exception {
  const PublicBookingFailure(this.code, this.message);
  final String code;
  final String message;

  @override
  String toString() => message;
}

/// Sends a signed-out visitor's appointment request to the
/// `submitPublicBooking` function. Direct Firestore writes are no longer
/// allowed for visitors, so the server can validate and rate limit requests.
class PublicBookingClient {
  PublicBookingClient({
    http.Client? client,
    String? projectId,
    Future<String?> Function()? appCheckToken,
  }) : _client = client ?? http.Client(),
       _projectId = projectId,
       _appCheckToken = appCheckToken;

  final http.Client _client;
  final String? _projectId;
  final Future<String?> Function()? _appCheckToken;

  static Map<String, Object?> payload(
    AppointmentModel appointment, {
    String clinicId = '',
    String doctorId = '',
  }) => {
    'patientName': appointment.patientName.trim(),
    'phone': appointment.phone.trim(),
    'email': appointment.email.trim(),
    'notificationConsent': appointment.notificationConsent,
    'locale': appointment.locale,
    'scheduledAt': appointment.scheduledAt.toUtc().toIso8601String(),
    'reason': appointment.reason.trim(),
    'notes': appointment.notes.trim(),
    if (clinicId.isNotEmpty) 'clinicId': clinicId,
    if (clinicId.isNotEmpty && doctorId.isNotEmpty) 'doctorId': doctorId,
  };

  Future<String> submit(
    AppointmentModel appointment, {
    String clinicId = '',
    String doctorId = '',
  }) async {
    final project = _projectId ?? AppBackend.projectId;
    String? appCheck;
    try {
      appCheck = await _appCheckToken?.call();
    } catch (_) {
      appCheck = null;
    }
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.https(
              'asia-south1-$project.cloudfunctions.net',
              '/submitPublicBooking',
            ),
            headers: {
              'Content-Type': 'application/json',
              if (appCheck != null && appCheck.isNotEmpty)
                'X-Firebase-AppCheck': appCheck,
            },
            body: jsonEncode({
              'data': payload(
                appointment,
                clinicId: clinicId,
                doctorId: doctorId,
              ),
            }),
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw const PublicBookingFailure(
        'unavailable',
        'Could not reach the clinic. Check your connection and try again.',
      );
    }
    Map<String, dynamic>? body;
    try {
      body = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      body = null;
    }
    final error = body?['error'];
    if (error is Map) {
      throw PublicBookingFailure(
        error['status']?.toString().toLowerCase().replaceAll('_', '-') ??
            'rejected',
        error['message']?.toString() ?? 'The booking was not accepted.',
      );
    }
    final result = body?['result'];
    if (response.statusCode != 200 || result is! Map) {
      throw const PublicBookingFailure(
        'unknown',
        'The booking could not be confirmed. Please try again.',
      );
    }
    return result['appointmentId']?.toString() ?? '';
  }

  void close() => _client.close();
}
