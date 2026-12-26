import 'package:clinic_solution/core/store/store.dart';

import '../../../core/text/doctor_title.dart';
import '../../../core/platform/scoped_clinic_callable.dart';

/// Where public pages live. Override per build with
/// `--dart-define=PUBLIC_SITE_URL=https://...`.
const publicSiteUrl = String.fromEnvironment(
  'PUBLIC_SITE_URL',
  defaultValue: 'https://uvilo.in',
);

/// Clean path; the host rewrites unknown paths to index.html. Older posters
/// with /#/c/ links still open the same page.
String publicClinicUrl(String code) => '$publicSiteUrl/c/$code';

class PublicDoctor {
  const PublicDoctor({
    required this.id,
    required this.name,
    this.specialty = '',
    this.qualifications = '',
  });
  final String id, name, specialty, qualifications;

  /// The name as shown to people, with "Dr.".
  String get title => doctorTitle(name);
}

class PublicClinic {
  const PublicClinic({
    required this.id,
    required this.code,
    required this.name,
    this.address = '',
    this.city = '',
    this.phone = '',
    this.about = '',
    this.openingTime = '',
    this.closingTime = '',
    this.workingDays = const [],
    this.specialties = const [],
    this.doctors = const [],
    this.acceptingBookings = false,
    this.search = '',
  });

  factory PublicClinic.fromMap(Map<String, dynamic> data, String id) =>
      PublicClinic(
        id: id,
        code: '${data['code'] ?? ''}',
        name: '${data['name'] ?? ''}',
        address: '${data['address'] ?? ''}',
        city: '${data['city'] ?? ''}',
        phone: '${data['phone'] ?? ''}',
        about: '${data['about'] ?? ''}',
        openingTime: '${data['opening_time'] ?? ''}',
        closingTime: '${data['closing_time'] ?? ''}',
        workingDays: [
          for (final d in data['working_days'] as List? ?? const [])
            if (d is num) d.toInt(),
        ],
        specialties: [
          for (final s in data['specialties'] as List? ?? const []) '$s',
        ],
        doctors: [
          for (final d in data['doctors'] as List? ?? const [])
            if (d is Map)
              PublicDoctor(
                id: '${d['id'] ?? ''}',
                name: '${d['name'] ?? ''}',
                specialty: '${d['specialty'] ?? ''}',
                qualifications: '${d['qualifications'] ?? ''}',
              ),
        ],
        acceptingBookings: data['accepting_bookings'] == true,
        search: '${data['search'] ?? ''}',
      );

  final String id, code, name, address, city, phone, about;
  final String openingTime, closingTime, search;
  final List<int> workingDays;
  final List<String> specialties;
  final List<PublicDoctor> doctors;
  final bool acceptingBookings;

  bool matches(String query) {
    final words = query.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    final haystack = search.isEmpty
        ? '$name $city ${specialties.join(' ')}'.toLowerCase()
        : search;
    return words.every(haystack.contains);
  }
}

class PublishOutcome {
  const PublishOutcome(this.status, {this.problems = const [], this.page});
  final String status;
  final List<String> problems;
  final PublicClinic? page;
}

typedef PublicClinicCommand =
    Future<Map<String, dynamic>> Function(Map<String, Object?> input);

class PublicClinicRepository {
  PublicClinicRepository({ClinicStore? store})
    : _db = store ?? ClinicStore.instance;
  final ClinicStore _db;

  CollectionReference<Map<String, dynamic>> get _pages =>
      _db.collection('public_clinics');

  /// Published pages only; the rules refuse any other query.
  Stream<List<PublicClinic>> published() => _pages
      .where('published', isEqualTo: true)
      .limit(300)
      .snapshots()
      .map(
        (s) =>
            s.docs.map((d) => PublicClinic.fromMap(d.data(), d.id)).toList()
              ..sort((a, b) => a.name.compareTo(b.name)),
      );

  /// The clinic at [code], also when it is an address the clinic used before:
  /// posters with the old address stay on the wall.
  Stream<PublicClinic?> byCode(String code) async* {
    final wanted = code.toLowerCase();
    final published = _pages.where('published', isEqualTo: true);
    await for (final now
        in published.where('code', isEqualTo: wanted).limit(1).snapshots()) {
      if (now.docs.isNotEmpty) {
        yield _page(now.docs.first);
        continue;
      }
      final before = await published
          .where('previous_codes', arrayContains: wanted)
          .limit(1)
          .get();
      yield before.docs.isEmpty ? null : _page(before.docs.first);
    }
  }

  static PublicClinic _page(QueryDocumentSnapshot<Map<String, dynamic>> doc) =>
      PublicClinic.fromMap(doc.data(), doc.id);

  Stream<PublicClinic?> forClinic(String clinicId) => _pages
      .doc(clinicId)
      .snapshots()
      .map(
        (d) => d.exists && d.data()?['published'] == true
            ? PublicClinic.fromMap(d.data()!, d.id)
            : null,
      );
}

/// Administrator actions on the clinic's public page.
class ClinicPagePublisher {
  ClinicPagePublisher(this.clinicId, {PublicClinicCommand? command})
    : _command = command ?? _callable(clinicId);

  static PublicClinicCommand _callable(String clinicId) {
    ScopedClinicCallable? transport;
    return (input) {
      transport ??= ScopedClinicCallable(clinicId);
      return transport!.call('publicClinicCommand', input);
    };
  }

  final String clinicId;
  final PublicClinicCommand _command;

  /// The clinic's address so far, or a new random one that is still free.
  /// Null when the server cannot be reached.
  Future<String?> suggestCode() async {
    try {
      final result = await _command({
        'clinicId': clinicId,
        'action': 'address',
      });
      final code = '${result['code'] ?? ''}';
      return code.isEmpty ? null : code;
    } on ClinicCallableFailure {
      return null;
    }
  }

  Future<PublishOutcome> run(
    String action, {
    String code = '',
    String city = '',
    String about = '',
    List<String> specialties = const [],
    bool acceptingBookings = false,
  }) async {
    try {
      final result = await _command({
        'clinicId': clinicId,
        'action': action,
        if (action != 'unpublish') ...{
          'code': code.trim().toLowerCase(),
          'city': city.trim(),
          'about': about.trim(),
          'specialties': specialties,
          'acceptingBookings': acceptingBookings,
        },
      });
      return PublishOutcome(
        '${result['status']}',
        problems: [for (final p in result['problems'] as List? ?? []) '$p'],
        page: result['page'] is Map
            ? PublicClinic.fromMap(
                Map<String, dynamic>.from(result['page'] as Map),
                clinicId,
              )
            : null,
      );
    } on ClinicCallableFailure catch (e) {
      final problems = e.details['problems'];
      return PublishOutcome(
        e.uncertain ? 'offline' : e.code,
        problems: [
          if (problems is List)
            for (final p in problems) '$p',
        ],
      );
    }
  }
}
