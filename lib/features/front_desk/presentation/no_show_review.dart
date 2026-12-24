import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../data/datasources/clinical_models.dart';
import '../../../l10n/ui_text.dart';
import '../../../shared/presentation/guarded_dialog_content.dart';
import '../../../ui/widgets/review_flow.dart';
import '../../patients/presentation/patient_labels.dart';
import 'front_desk_components.dart';
import '../../../ui/widgets/app_design.dart';

/// Figma 60: review a late arrival before recording a no-show. Returns the
/// reason to store, or null when staff leave the visit as it is.
Future<String?> reviewNoShow(
  BuildContext context, {
  required Listenable changes,
  required bool Function() authorized,
  AppointmentModel? appointment,
  DateTime Function() now = DateTime.now,
}) {
  final l = PatientLabels.of(context);
  return showDialog<String>(
    context: context,
    builder: (dialog) => GuardedDialogContent(
      changes: changes,
      isAuthorized: authorized,
      message: l('scopeChanged'),
      child: _NoShowReview(appointment: appointment, now: now()),
    ),
  );
}

class _NoShowReview extends StatefulWidget {
  const _NoShowReview({required this.appointment, required this.now});
  final AppointmentModel? appointment;
  final DateTime now;

  @override
  State<_NoShowReview> createState() => _NoShowReviewState();
}

class _NoShowReviewState extends State<_NoShowReview> {
  final _reason = TextEditingController();
  final _contact = TextEditingController();
  bool _checked = false;

  @override
  void dispose() {
    _reason.dispose();
    _contact.dispose();
    super.dispose();
  }

  String _t(String key) => context.tr('review', key);

  /// The stored reason keeps the contact attempt with it.
  String get _result {
    final contact = _contact.text.trim();
    return [
      _reason.text.trim(),
      if (contact.isNotEmpty) '${_t('contactAttempt')}: $contact',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final l = PatientLabels.of(context), d = DeskLabels.of(context);
    final locale = Localizations.localeOf(context).toString();
    final format = DateFormat.yMMMEd(locale).add_jm();
    final visit = widget.appointment;
    final ready = _checked && _reason.text.trim().length >= 5;
    return Dialog(
      backgroundColor: AppColors.canvas,
      insetPadding: const EdgeInsets.all(AppSpacing.md),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1080),
        child: ReviewFlowPage(
          eyebrow: _t('eyebrowStaff'),
          title: _t('noShowTitle'),
          subtitle: visit?.patientName ?? '',
          bannerTitle: _t('noShowBanner'),
          bannerText: _t('noShowBannerText'),
          bannerTone: ReviewTone.warning,
          mainTitle: _t('noShowMain'),
          main: [
            if (visit != null)
              ReviewField(
                label: _t('scheduledVisit'),
                value: [
                  format.format(visit.scheduledAt),
                  if (visit.practitionerName.isNotEmpty) visit.practitionerName,
                ].join(' · '),
              ),
            ReviewField(
              label: _t('currentState'),
              value: _t('currentStateValue'),
            ),
            ReviewField(
              label: _t('reviewTime'),
              value: format.format(widget.now),
            ),
            ReviewField(
              label: _t('contactAttempt'),
              child: LabelledField(
                label: _t('contactAttempt'),
                child: TextField(
                  key: const ValueKey('no-show-contact'),
                  controller: _contact,
                  maxLength: 160,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: _t('contactAttemptHint'),
                  ),
                ),
              ),
            ),
            ReviewField(
              label: _t('reason'),
              child: LabelledField(
                label: _t('reason'),
                child: TextField(
                  key: const ValueKey('no-show-reason'),
                  controller: _reason,
                  maxLength: 500,
                  minLines: 1,
                  maxLines: 3,
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: d('noShowHint'),
                    hintMaxLines: 3,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ),
            Material(
              type: MaterialType.transparency,
              child: CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _checked,
                onChanged: (v) => setState(() => _checked = v ?? false),
                title: Text(d('noShowConfirmed')),
              ),
            ),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                FilledButton(
                  onPressed: ready
                      ? () => Navigator.pop(context, _result)
                      : null,
                  child: Text(_t('recordNoShow')),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(l('cancel')),
                ),
              ],
            ),
          ],
          sideTitle: _t('ifArrived'),
          side: [
            ReviewField(label: _t('lateArrival'), value: _t('lateArrivalText')),
            ReviewField(
              label: _t('statusConflict'),
              value: _t('statusConflictText'),
            ),
            ReviewField(label: _t('noClinical'), value: _t('noClinicalText')),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: Text(_t('backToQueue')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
