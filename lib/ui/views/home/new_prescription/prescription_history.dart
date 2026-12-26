import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../data/datasources/clinical_models.dart';
import '../../../../services/firestore_services.dart';

/// The earlier visits of [patientId], newest first.
List<PrescriptionModel> visitsOf(
  String patientId,
  List<PrescriptionModel> visits,
) {
  DateTime at(PrescriptionModel v) =>
      v.visitDate ?? v.createdAt ?? DateTime(1970);
  return [
    for (final v in visits)
      if (patientId.isNotEmpty && v.patient.id == patientId) v,
  ]..sort((a, b) => at(b).compareTo(at(a)));
}

/// Loads a patient's earlier visits for the prescription form. The history is
/// null until it has loaded, so "nothing recorded" is only said when true.
class PrescriptionHistory extends StatefulWidget {
  const PrescriptionHistory({
    super.key,
    required this.patientId,
    required this.builder,
  });
  final String patientId;

  /// [clinicVisits] is every visit of the clinic, newest first.
  final Widget Function(
    BuildContext,
    List<PrescriptionModel>? history,
    List<PrescriptionModel> clinicVisits,
  )
  builder;

  @override
  State<PrescriptionHistory> createState() => _PrescriptionHistoryState();
}

class _PrescriptionHistoryState extends State<PrescriptionHistory> {
  late final Stream<List<PrescriptionModel>> _visits = context
      .read<FirebaseFireStore>()
      .streamPrescriptions();

  @override
  Widget build(BuildContext context) => StreamBuilder<List<PrescriptionModel>>(
    stream: _visits,
    builder: (context, snapshot) {
      final visits = snapshot.hasError ? null : snapshot.data;
      return widget.builder(
        context,
        visits == null ? null : visitsOf(widget.patientId, visits),
        visits ?? const [],
      );
    },
  );
}
