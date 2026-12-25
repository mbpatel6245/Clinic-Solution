import 'package:flutter/material.dart';

import '../../ui/widgets/app_design.dart';

/// A label in the text catalog: namespace and key.
typedef TourLabel = (String, String);

/// Who the guide is for.
enum TourAudience { clinic, patient }

/// One line of the small example screen above a step's text.
class TourExample {
  const TourExample(
    this.icon,
    this.label, {
    this.value = '',
    this.status,
    this.tone = AppStatusTone.positive,
  });

  final IconData icon;
  final TourLabel label;

  /// Shown after the label as it is, such as a token number.
  final String value;
  final TourLabel? status;
  final AppStatusTone tone;
}

class TourStep {
  const TourStep({
    required this.icon,
    required this.title,
    required this.body,
    required this.examples,
  });

  final IconData icon;
  final TourLabel title;
  final List<TourLabel> body;
  final List<TourExample> examples;
}

/// What the guide teaches. Never mention Uvilo plan prices here: the store
/// builds may not (lib/core/platform/store_policy.dart).
const tourSteps = <TourAudience, List<TourStep>>{
  TourAudience.clinic: [
    TourStep(
      icon: Icons.storefront_outlined,
      title: ('tour', 'setupTitle'),
      body: [('tour', 'setupBody')],
      examples: [
        TourExample(Icons.badge_outlined, ('onboard', 'step1')),
        TourExample(Icons.schedule, ('onboard', 'step2')),
        TourExample(Icons.group_add_outlined, ('onboard', 'step3')),
      ],
    ),
    TourStep(
      icon: Icons.event_available_outlined,
      title: ('tour', 'deskTitle'),
      body: [('tour', 'deskBody')],
      examples: [
        TourExample(
          Icons.confirmation_number_outlined,
          ('tokens', 'token'),
          value: '11',
          status: ('desk', 'completed'),
        ),
        TourExample(
          Icons.confirmation_number_outlined,
          ('tokens', 'token'),
          value: '12',
          status: ('tokens', 'nowServing'),
          tone: AppStatusTone.info,
        ),
        TourExample(
          Icons.confirmation_number_outlined,
          ('tokens', 'token'),
          value: '13',
          status: ('desk', 'notArrived'),
          tone: AppStatusTone.warning,
        ),
      ],
    ),
    TourStep(
      icon: Icons.edit_note,
      title: ('tour', 'rxTitle'),
      body: [('tour', 'rxBody')],
      examples: [
        TourExample(Icons.fact_check_outlined, ('rx', 'diagnoses')),
        TourExample(Icons.medication_outlined, ('rx', 'medicines')),
        TourExample(
          Icons.description_outlined,
          ('rx', 'title'),
          status: ('rx', 'signedStatus'),
        ),
      ],
    ),
    TourStep(
      icon: Icons.receipt_long_outlined,
      title: ('tour', 'billTitle'),
      body: [('tour', 'billBody')],
      examples: [
        TourExample(Icons.note_add_outlined, ('desk', 'invoice')),
        TourExample(Icons.payments_outlined, ('revamp', 'collected')),
        TourExample(Icons.pending_actions_outlined, ('revamp', 'outstanding')),
      ],
    ),
    TourStep(
      icon: Icons.cloud_sync_outlined,
      title: ('tour', 'offlineTitle'),
      body: [('tour', 'offlineBody')],
      examples: [
        TourExample(Icons.people_outline, ('revamp', 'patients')),
        TourExample(Icons.today_outlined, ('desk', 'todayAppointments')),
        TourExample(Icons.history, ('revamp', 'history')),
      ],
    ),
  ],
  TourAudience.patient: [
    TourStep(
      icon: Icons.search,
      title: ('tour', 'bookTitle'),
      body: [('tour', 'bookBody')],
      examples: [
        TourExample(Icons.medical_services_outlined, ('portal', 'bookDoctor')),
        TourExample(Icons.schedule, ('portal', 'bookWhen')),
        TourExample(Icons.notes, ('portal', 'bookReason')),
      ],
    ),
    TourStep(
      icon: Icons.event_outlined,
      title: ('portal', 'myAppointmentsTitle'),
      body: [('tour', 'visitsBody')],
      examples: [
        TourExample(Icons.event_available_outlined, (
          'portal',
          'upcomingVisit',
        )),
        TourExample(Icons.edit_calendar_outlined, ('portal', 'reschedule')),
        TourExample(Icons.event_busy_outlined, ('portal', 'cancelVisit')),
      ],
    ),
    TourStep(
      icon: Icons.folder_shared_outlined,
      title: ('tour', 'recordsTitle'),
      body: [('tour', 'recordsBody')],
      examples: [
        TourExample(Icons.description_outlined, ('rx', 'title')),
        TourExample(Icons.medication_outlined, (
          'portal',
          'currentMedications',
        )),
        TourExample(Icons.receipt_long_outlined, ('portal', 'billingTitle')),
      ],
    ),
    TourStep(
      icon: Icons.chat_bubble_outline,
      title: ('portal', 'messageClinic'),
      body: [('portal', 'askYourClinic'), ('portal', 'notForEmergencies')],
      examples: [
        TourExample(Icons.event_outlined, ('portal', 'topicAppointment')),
        TourExample(Icons.receipt_long_outlined, ('portal', 'topicBilling')),
        TourExample(Icons.health_and_safety_outlined, (
          'portal',
          'topicClinical',
        )),
      ],
    ),
  ],
};
