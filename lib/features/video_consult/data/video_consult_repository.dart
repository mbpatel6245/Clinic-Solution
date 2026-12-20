import '../../../core/platform/scoped_clinic_callable.dart';

/// Built with `--dart-define=CLINIC_VIDEO_ENABLED=true` once the server side
/// (CLINIC_VIDEO_ENABLED, the 100ms keys and template) is set up.
const clinicVideoEnabled = bool.fromEnvironment('CLINIC_VIDEO_ENABLED');

/// How long before and after a visit people may join, matching the server.
const videoJoinEarly = Duration(minutes: 15);
const videoJoinLate = Duration(minutes: 60);

/// What the server hands back for one person joining one visit.
class VideoJoin {
  const VideoJoin({
    required this.role,
    required this.authToken,
    this.meetingUrl,
    this.name = '',
  });
  factory VideoJoin.fromMap(Map<String, dynamic> d) => VideoJoin(
    role: '${d['role'] ?? ''}',
    authToken: '${d['authToken'] ?? ''}',
    meetingUrl: d['meetingUrl'] is String ? d['meetingUrl'] as String : null,
    name: '${d['name'] ?? ''}',
  );

  /// 'host' for the doctor, 'guest' for the patient.
  final String role;
  final String authToken;

  /// The 100ms meeting page, used on web and desktop.
  final String? meetingUrl;
  final String name;
  bool get isHost => role == 'host';
}

typedef VideoCommand =
    Future<Map<String, dynamic>> Function(Map<String, Object?> input);

class VideoConsultRepository {
  VideoConsultRepository(this._command);

  factory VideoConsultRepository.forClinic(String clinicId) {
    ScopedClinicCallable? transport;
    return VideoConsultRepository((input) {
      transport ??= ScopedClinicCallable(clinicId);
      return transport!.call('videoConsultCommand', input);
    });
  }

  final VideoCommand _command;

  /// Turns a booked visit into a video visit. Staff only.
  Future<void> enable(String appointmentId) =>
      _command({'action': 'enable', 'appointmentId': appointmentId});

  /// Join credentials. A patient must pass [consent].
  Future<VideoJoin> join(String appointmentId, {bool consent = false}) async =>
      VideoJoin.fromMap(
        await _command({
          'action': 'join',
          'appointmentId': appointmentId,
          if (consent) 'consent': true,
        }),
      );

  /// Closes the room for everyone. The doctor or an administrator.
  Future<void> end(String appointmentId) =>
      _command({'action': 'end', 'appointmentId': appointmentId});
}

/// Whether joining is open for a visit at [now].
bool videoJoinOpen(DateTime scheduledAt, int durationMinutes, DateTime now) {
  final start = scheduledAt.subtract(videoJoinEarly);
  final end = scheduledAt
      .add(Duration(minutes: durationMinutes))
      .add(videoJoinLate);
  return !now.isBefore(start) && !now.isAfter(end);
}
