import '../video_consult/data/video_consult_repository.dart';
import 'tour_scenes.dart';

/// A label in the text catalog: namespace and key.
typedef TourLabel = (String, String);

/// Who the guide is for.
enum TourAudience { clinic, patient }

class TourStep {
  const TourStep(this.scene, {required this.title, required this.body});

  /// The small app screen drawn above the text.
  final TourScene scene;
  final TourLabel title;
  final List<TourLabel> body;
}

/// The steps to show. Builds without video visits leave the video steps out.
List<TourStep> tourStepsFor(
  TourAudience audience, {
  bool video = clinicVideoEnabled,
}) => [
  for (final step in tourSteps[audience]!)
    if (video ||
        (step.scene != TourScene.video && step.scene != TourScene.videoFee))
      step,
];

/// What the guide teaches. Never mention Uvilo plan prices or credit packs
/// here: the store builds may not (lib/core/platform/store_policy.dart).
const tourSteps = <TourAudience, List<TourStep>>{
  TourAudience.clinic: [
    TourStep(
      TourScene.queue,
      title: ('tour', 'deskTitle'),
      body: [('tour', 'deskBody')],
    ),
    TourStep(
      TourScene.prescription,
      title: ('tour', 'rxTitle'),
      body: [('tour', 'rxBody')],
    ),
    TourStep(
      TourScene.ai,
      title: ('tour', 'aiTitle'),
      body: [('tour', 'aiBody')],
    ),
    TourStep(
      TourScene.video,
      title: ('tour', 'videoTitle'),
      body: [('tour', 'videoBody')],
    ),
    TourStep(
      TourScene.videoFee,
      title: ('tour', 'feeTitle'),
      body: [('tour', 'feeBody')],
    ),
    TourStep(
      TourScene.bill,
      title: ('tour', 'billTitle'),
      body: [('tour', 'billBody')],
    ),
    TourStep(
      TourScene.offline,
      title: ('tour', 'offlineTitle'),
      body: [('tour', 'offlineBody')],
    ),
  ],
  TourAudience.patient: [
    TourStep(
      TourScene.booking,
      title: ('tour', 'bookTitle'),
      body: [('tour', 'bookBody')],
    ),
    TourStep(
      TourScene.visits,
      title: ('portal', 'myAppointmentsTitle'),
      body: [('tour', 'visitsBody')],
    ),
    TourStep(
      TourScene.video,
      title: ('tour', 'videoPatientTitle'),
      body: [('tour', 'videoPatientBody')],
    ),
    TourStep(
      TourScene.records,
      title: ('tour', 'recordsTitle'),
      body: [('tour', 'recordsBody')],
    ),
    TourStep(
      TourScene.messages,
      title: ('portal', 'messageClinic'),
      body: [('portal', 'askYourClinic'), ('portal', 'notForEmergencies')],
    ),
  ],
};
