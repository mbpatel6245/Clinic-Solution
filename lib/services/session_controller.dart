import 'dart:async';

import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/text/doctor_title.dart';
import '../core/auth/app_role.dart';
import '../core/auth/login_portal.dart';
import '../data/datasources/enterprise_models.dart';
import 'local_clinic_data.dart';

class SessionController extends ChangeNotifier {
  SessionController({ClinicAuth? auth, ClinicStore? firestore})
    : _auth = auth ?? ClinicAuth.instance,
      _firestore = firestore ?? ClinicStore.instance {
    _authSubscription = _auth.authStateChanges().listen(_onUser);
  }

  static const _roleKey = 'SESSION_ROLE';
  static const _nameKey = 'SESSION_NAME';
  static const _clinicKey = 'SESSION_CLINIC';
  static const _legacyKeys = [_roleKey, _nameKey, _clinicKey];

  /// Cached workspace hints are stored per account so a shared device never
  /// shows one user's role, name or clinic to the next person who signs in.
  @visibleForTesting
  static String scopedKey(String key, String uid) => '$key:$uid';
  static const allClinicsId = '__all__';

  final ClinicAuth _auth;
  final ClinicStore _firestore;
  StreamSubscription<User?>? _authSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _profileSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _clinicSubscription;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>?
  _platformModulesSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _ownerClinicsSubscription;

  AppRole _role = AppRole.doctor;
  Set<AppRole> _roles = {AppRole.doctor};
  String _displayName = '';
  String _activeClinicId = 'default-clinic';
  String _clinicName = 'Clinic';
  String _clinicTimezone = 'Asia/Kolkata';
  Set<ClinicModule> _enabledModules = ClinicProfile.defaultModules;
  Set<ClinicModule> _clinicEnabledModules = ClinicProfile.defaultModules;
  Set<ClinicModule> _platformEnabledModules = ClinicModule.values.toSet();
  List<String> _clinicIds = const ['default-clinic'];
  Map<String, String> _clinicNames = const {};
  bool _loading = true;
  bool _mustChangePassword = false;
  bool _sharePrescriptionsWithPatients = false;
  bool _clinicalV3 = false;
  bool _clinicalArtifactsV1 = false;
  bool _shareClinicalArtifactsWithPatients = false;
  bool _aiEnabled = false;
  bool _doctorsCollectPayment = false;
  bool _clinicSuspended = false, _accountSuspended = false;
  Timer? _reopenTimer;
  bool _profileLoaded = false;
  bool _hadUser = false, _signingOut = false, _sessionExpired = false;

  AppRole get role => _role;
  Set<AppRole> get roles => Set.unmodifiable(_roles);
  String get displayName => _displayName;

  /// [displayName] as shown to other people: doctors get "Dr.".
  String get professionalName => _roles.contains(AppRole.doctor)
      ? doctorTitle(_displayName)
      : _displayName;

  /// Who the access rules let delete clinic records, such as an expense or a
  /// stock item.
  bool get canDeleteRecords => _roles.any(
    const {
      AppRole.platformOwner,
      AppRole.clinicAdmin,
      AppRole.branchManager,
    }.contains,
  );
  String get activeClinicId => _activeClinicId;
  String get clinicName => _clinicName;
  String get clinicTimezone => _clinicTimezone;
  Set<ClinicModule> get enabledModules => Set.unmodifiable(_enabledModules);
  Set<ClinicModule> get platformEnabledModules =>
      Set.unmodifiable(_platformEnabledModules);
  List<String> get clinicIds => List.unmodifiable(_clinicIds);
  String clinicNameFor(String clinicId) =>
      _clinicNames[clinicId] ??
      (clinicId == allClinicsId ? 'All clinics' : clinicId);
  bool get isAllClinics =>
      _role == AppRole.platformOwner && _activeClinicId == allClinicsId;
  bool get isLoading => _loading;
  bool get mustChangePassword => _mustChangePassword;
  bool get sharePrescriptionsWithPatients => _sharePrescriptionsWithPatients;
  bool get clinicalV3 => _clinicalV3;
  bool get clinicalArtifactsV1 => _clinicalArtifactsV1;
  bool get shareClinicalArtifactsWithPatients =>
      _shareClinicalArtifactsWithPatients;

  /// The signed-in account was signed out without the user asking (token
  /// revoked by "sign out everywhere", account disabled, refresh failed).
  /// The workspace shows Figma 54 instead of clinic data.
  bool get sessionExpired => _sessionExpired;
  void acknowledgeExpiry() {
    if (!_sessionExpired) return;
    _sessionExpired = false;
    notifyListeners();
  }

  /// The product owner suspended (or deleted) the active clinic. Staff see
  /// why instead of pages that cannot load; the owner can still open it.
  bool get clinicSuspended =>
      _clinicSuspended && _role != AppRole.platformOwner;

  /// The product owner suspended this account.
  bool get accountSuspended => _accountSuspended;

  /// The clinic opted in to AI drafts. The server decides each request.
  bool get aiEnabled => _aiEnabled;
  bool can(AppFeature feature) {
    if (_role == AppRole.patient && _activeClinicId.isEmpty) {
      return feature == AppFeature.dashboard;
    }
    if (isAllClinics) {
      return feature == AppFeature.dashboard ||
          feature == AppFeature.team ||
          feature == AppFeature.clinicSetup ||
          ownerFeatures.contains(feature);
    }
    if (ownerFeatures.contains(feature)) return false;
    if (!_roles.any((role) => role.can(feature)) &&
        !(feature == AppFeature.billing && _collectingDoctor)) {
      return false;
    }
    if (feature == AppFeature.createPrescription &&
        !mayPrescribe(_roles, signedRecords: _clinicalV3)) {
      return false;
    }
    final module = moduleForFeature(feature);
    return module == null || _enabledModules.contains(module);
  }

  /// The clinic lets its doctors collect payment, and this is one.
  bool get _collectingDoctor =>
      _doctorsCollectPayment && _roles.contains(AppRole.doctor);

  /// Bills of today only, without the clinic's totals: for the front desk,
  /// and for doctors who may collect but have no other billing role.
  bool get billsTodayOnly =>
      isFrontDeskOnly(_roles) ||
      !_roles.any((role) => role.can(AppFeature.billing));

  bool isAllowed(AppPermission permission) =>
      _roles.any((role) => role.isAllowed(permission));

  Future<void> refresh() => _loadUser(_auth.currentUser);

  String? _loadedUid;

  /// Confirming the password signs the same person in again. Loading their
  /// workspace afresh would close what they have open.
  void _onUser(User? user) {
    if (user != null && user.uid == _loadedUid) return;
    unawaited(_loadUser(user));
  }

  Future<void> _loadUser(User? user) async {
    if (user == null) {
      _sessionExpired = _hadUser && !_signingOut;
      final expired = _loadedUid;
      if (_sessionExpired && _profileLoaded && expired != null) {
        unawaited(LocalClinicData.endedUnchecked(expired));
      }
      _hadUser = false;
      _signingOut = false;
    } else {
      _hadUser = true;
      _sessionExpired = false;
      _signingOut = false;
    }
    _loadedUid = user?.uid;
    _profileLoaded = false;
    await _profileSubscription?.cancel();
    await _clinicSubscription?.cancel();
    _reopenTimer?.cancel();
    await _platformModulesSubscription?.cancel();
    await _ownerClinicsSubscription?.cancel();
    _loading = true;
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    for (final key in _legacyKeys) {
      await preferences.remove(key);
    }
    final roleKey = user == null ? null : scopedKey(_roleKey, user.uid);
    final nameKey = user == null ? null : scopedKey(_nameKey, user.uid);
    final clinicKey = user == null ? null : scopedKey(_clinicKey, user.uid);
    _role = AppRole.fromValue(
      roleKey == null ? null : preferences.getString(roleKey),
    );
    _roles = {_role};
    _displayName =
        (nameKey == null ? null : preferences.getString(nameKey)) ??
        user?.displayName ??
        '';
    _activeClinicId =
        (clinicKey == null ? null : preferences.getString(clinicKey)) ??
        'default-clinic';

    if (user == null || roleKey == null) {
      _loading = false;
      notifyListeners();
      return;
    }

    // Render the last verified clinic workspace immediately on repeat visits;
    // the live profile listener below remains the source of truth.
    if (preferences.containsKey(roleKey)) {
      _loading = false;
      notifyListeners();
    }

    _profileSubscription = _firestore
        .collection('users')
        .doc(user.uid)
        .snapshots(includeMetadataChanges: true)
        .listen(
          (snapshot) async {
            final data = snapshot.data();
            if (data != null) {
              _profileLoaded = (data['status'] ?? 'approved') == 'approved';
              _displayName = data['name']?.toString().trim().isNotEmpty == true
                  ? data['name'].toString().trim()
                  : _displayName;
              final clinicId =
                  data['active_clinic_id']?.toString().trim() ?? '';
              final clinicIds = (data['clinic_ids'] as Iterable? ?? const [])
                  .map((value) => value.toString())
                  .where((value) => value.isNotEmpty)
                  .toList();
              _clinicIds = clinicIds.isEmpty
                  ? const ['default-clinic']
                  : clinicIds;
              _activeClinicId = clinicId.isNotEmpty
                  ? clinicId
                  : clinicIds.isNotEmpty
                  ? clinicIds.first
                  : 'default-clinic';
              final clinicRoles = data['clinic_roles'];
              final clinicRole = clinicRoles is Map
                  ? clinicRoles[_activeClinicId]?.toString()
                  : null;
              final clinicRoleLists = data['clinic_role_lists'];
              final storedRoles = clinicRoleLists is Map
                  ? clinicRoleLists[_activeClinicId]
                  : null;
              final globalRole = AppRole.fromValue(data['role']?.toString());
              _mustChangePassword = data['must_change_password'] == true;
              _accountSuspended = data['status'] == 'suspended';
              _role = globalRole == AppRole.platformOwner
                  ? globalRole
                  : AppRole.fromValue(clinicRole ?? data['role']?.toString());
              _roles = globalRole == AppRole.platformOwner
                  ? {AppRole.platformOwner}
                  : (storedRoles is Iterable
                        ? storedRoles
                              .map(
                                (value) => AppRole.fromValue(value.toString()),
                              )
                              .toSet()
                        : <AppRole>{_role});
              if (_roles.isEmpty) _roles = {_role};
              if (_role == AppRole.patient && clinicIds.isEmpty) {
                _clinicIds = const [];
                _activeClinicId = '';
              }
              if (_role == AppRole.platformOwner && clinicId.isEmpty) {
                _activeClinicId = allClinicsId;
              }
              _listenToPlatformModules();
              _listenToOwnerClinics();
              await preferences.setString(roleKey, _role.storageValue);
              await preferences.setString(nameKey!, _displayName);
              await preferences.setString(clinicKey!, _activeClinicId);
              _listenToClinic();
            }
            _loading = false;
            notifyListeners();
          },
          onError: (_) {
            // The last known role remains available when the clinic is offline.
            _loading = false;
            notifyListeners();
          },
        );
  }

  void _listenToClinic() {
    _clinicSubscription?.cancel();
    _reopenTimer?.cancel();
    _clinicSuspended = false;
    if (_activeClinicId.isEmpty) {
      _clinicName = 'Choose a clinic';
      _clinicEnabledModules = ClinicModule.values.toSet();
      _refreshEffectiveModules();
      notifyListeners();
      return;
    }
    if (_activeClinicId == allClinicsId) {
      _clinicName = 'All clinics';
      _sharePrescriptionsWithPatients = false;
      _clinicalV3 = false;
      _clinicalArtifactsV1 = false;
      _shareClinicalArtifactsWithPatients = false;
      _aiEnabled = false;
      _doctorsCollectPayment = false;
      _clinicEnabledModules = ClinicModule.values.toSet();
      _refreshEffectiveModules();
      notifyListeners();
      return;
    }
    _clinicSubscription = _firestore
        .collection('clinics')
        .doc(_activeClinicId)
        .snapshots(includeMetadataChanges: true)
        .listen((snapshot) {
          final data = snapshot.data();
          if (data == null) {
            _clinicName = 'Clinic';
            _clinicTimezone = 'Asia/Kolkata';
            _clinicEnabledModules = ClinicProfile.defaultModules;
            _sharePrescriptionsWithPatients = false;
            _clinicalV3 = false;
            _clinicalArtifactsV1 = false;
            _shareClinicalArtifactsWithPatients = false;
            _aiEnabled = false;
            _doctorsCollectPayment = false;
          } else {
            final clinic = ClinicProfile.fromMap(data, snapshot.id);
            _clinicalV3 = clinic.clinicalV3;
            _clinicalArtifactsV1 = clinic.clinicalArtifactsV1;
            _shareClinicalArtifactsWithPatients =
                clinic.shareClinicalArtifactsWithPatients;
            _aiEnabled = clinic.aiEnabled;
            _doctorsCollectPayment = clinic.doctorsCollectPayment;
            _clinicName = clinic.name;
            _clinicTimezone = clinic.timezone;
            _clinicNames = {..._clinicNames, snapshot.id: clinic.name};
            _clinicEnabledModules = clinic.enabledModules;
            _sharePrescriptionsWithPatients =
                clinic.sharePrescriptionsWithPatients;
          }
          _clinicSuspended = data != null && data['active'] == false;
          _refreshEffectiveModules();
          notifyListeners();
        }, onError: _clinicUnreadable);
  }

  /// The rules stop members reading a clinic that is not active.
  void _clinicUnreadable(Object error) {
    if (error is! StoreException || error.code != 'permission-denied') return;
    _clinicSuspended = _clinicIds.contains(_activeClinicId);
    notifyListeners();
    if (!_clinicSuspended) return;
    // A refused listener never recovers, so ask again until the clinic opens.
    final clinicId = _activeClinicId;
    _reopenTimer?.cancel();
    _reopenTimer = Timer.periodic(const Duration(seconds: 30), (timer) async {
      try {
        await _firestore
            .collection('clinics')
            .doc(clinicId)
            .get(const GetOptions(source: Source.server));
      } catch (_) {
        return;
      }
      if (timer.isActive && clinicId == _activeClinicId) _listenToClinic();
    });
  }

  void _listenToPlatformModules() {
    _platformModulesSubscription?.cancel();
    _platformModulesSubscription = _firestore
        .collection('platform_settings')
        .doc('modules')
        .snapshots(includeMetadataChanges: true)
        .listen((snapshot) {
          _platformEnabledModules = PlatformModuleSettings.fromMap(
            snapshot.data() ?? const {},
          ).enabledModules;
          _refreshEffectiveModules();
          notifyListeners();
        });
  }

  void _listenToOwnerClinics() {
    _ownerClinicsSubscription?.cancel();
    if (_role != AppRole.platformOwner) return;
    _ownerClinicsSubscription = _firestore
        .collection('clinics')
        .snapshots()
        .listen((snapshot) {
          // Deleted clinics stay in the owner's trash until removed for good.
          final kept = snapshot.docs.where(
            (doc) => doc.data()['deleted_at'] == null,
          );
          _clinicIds = kept.map((doc) => doc.id).toList()..sort();
          _clinicNames = {
            for (final doc in kept)
              doc.id: doc.data()['name']?.toString() ?? doc.id,
          };
          if (_activeClinicId != allClinicsId &&
              !_clinicIds.contains(_activeClinicId)) {
            unawaited(showAllClinics());
          }
          notifyListeners();
        });
  }

  void _refreshEffectiveModules() {
    _enabledModules = _clinicEnabledModules.intersection(
      _platformEnabledModules,
    );
  }

  Future<void> selectClinic(String clinicId) async {
    if (clinicId.trim().isEmpty || _auth.currentUser == null) return;
    await _firestore.collection('users').doc(_auth.currentUser!.uid).update({
      'active_clinic_id': clinicId,
      'updated_at': FieldValue.serverTimestamp(),
    });
  }

  Future<void> showAllClinics() async {
    if (_role != AppRole.platformOwner || _auth.currentUser == null) return;
    await _firestore.collection('users').doc(_auth.currentUser!.uid).update({
      'active_clinic_id': allClinicsId,
      'updated_at': FieldValue.serverTimestamp(),
    });
  }

  /// Called before a sign-out the user asked for, so it is not mistaken
  /// for an expired session.
  Future<void> clear() async {
    _signingOut = true;
    final preferences = await SharedPreferences.getInstance();
    final uid = _auth.currentUser?.uid;
    for (final key in _legacyKeys) {
      await preferences.remove(key);
      if (uid != null) await preferences.remove(scopedKey(key, uid));
    }
  }

  Future<void> markPasswordChanged() async {
    final user = _auth.currentUser;
    if (user == null) return;
    await _firestore.collection('users').doc(user.uid).update({
      'must_change_password': false,
      'updated_at': FieldValue.serverTimestamp(),
    });
    _mustChangePassword = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    _profileSubscription?.cancel();
    _clinicSubscription?.cancel();
    _reopenTimer?.cancel();
    _platformModulesSubscription?.cancel();
    _ownerClinicsSubscription?.cancel();
    super.dispose();
  }
}
