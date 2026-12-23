import 'dart:async';

import 'clinical_models.dart';

/// One list from the visits a patient [booked] and those a clinic [added] for
/// them, each visit once and the newest first. A failure in [added] alone does
/// not hide the patient's own bookings.
Stream<List<AppointmentModel>> mergeVisits(
  Stream<List<AppointmentModel>> booked,
  Stream<List<AppointmentModel>> added,
) {
  late final StreamController<List<AppointmentModel>> output;
  final subscriptions = <StreamSubscription<List<AppointmentModel>>>[];
  List<AppointmentModel>? own;
  var others = const <AppointmentModel>[];
  void emit() {
    if (own == null) return;
    final byId = {
      for (final visit in [...others, ...own!])
        (visit.clinicId, visit.id): visit,
    };
    output.add(
      byId.values.toList()
        ..sort((a, b) => b.scheduledAt.compareTo(a.scheduledAt)),
    );
  }

  output = StreamController<List<AppointmentModel>>(
    onListen: () {
      subscriptions
        ..add(
          booked.listen((visits) {
            own = visits;
            emit();
          }, onError: output.addError),
        )
        ..add(
          added.listen((visits) {
            others = visits;
            emit();
          }, onError: (Object _) {}),
        );
    },
    onCancel: () async {
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
    },
  );
  return output.stream;
}
