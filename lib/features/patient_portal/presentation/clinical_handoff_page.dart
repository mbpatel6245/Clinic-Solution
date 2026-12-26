import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/text/doctor_title.dart';
import '../../../core/design/app_theme.dart';
import '../../../ui/widgets/review_flow.dart';
import '../data/patient_portal_repository.dart';
import 'portal_chat.dart';
import '../../../ui/widgets/app_design.dart';

/// Figma 61 "Clinic inbox and clinical hand-off". Front-desk staff send a
/// clinical question that arrived in a logistics thread to the clinicians,
/// with a short note. Staff never answer it; once routed, the message moves
/// to the doctors' inbox and leaves the front desk's view.
class ClinicalHandoffPage extends StatefulWidget {
  const ClinicalHandoffPage({
    super.key,
    required this.repository,
    required this.patientId,
    required this.patientName,
    required this.message,
  });
  final PatientPortalRepository repository;
  final String patientId, patientName;
  final PortalMessage message;

  @override
  State<ClinicalHandoffPage> createState() => _ClinicalHandoffPageState();
}

enum _State { draft, routed, unassigned, failed }

class _ClinicalHandoffPageState extends State<ClinicalHandoffPage> {
  late final _note = TextEditingController(
    text: portalText(context, 'handoffDefaultNote'),
  );
  // One ID for this hand-off, kept across retries so it never routes twice.
  late final String _operationId = widget.repository.newOperationId();
  _State _state = _State.draft;
  String? _clinician;
  DateTime? _nextVisit;
  String _error = '';
  bool _busy = false;

  String _t(String key) => portalText(context, key);

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _route() async {
    if (_busy || _note.text.trim().length < 3) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final result = await widget.repository.routeToClinician(
        operationId: _operationId,
        patientId: widget.patientId,
        messageId: widget.message.id,
        note: _note.text,
      );
      if (!mounted) return;
      setState(() {
        _clinician = result.clinician;
        _nextVisit = result.nextVisit;
        _state = result.clinician == null ? _State.unassigned : _State.routed;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _state = _State.failed;
          _error = portalError(context, error);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final locale = Localizations.localeOf(context).toString();
    final text = Theme.of(context).textTheme;
    final received = widget.message.sentAt == null
        ? ''
        : DateFormat('d MMM y · h:mm a', locale).format(widget.message.sentAt!);
    final done = _state == _State.routed || _state == _State.unassigned;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(title: Text(_t('handoffTitle'))),
      body: ReviewFlowPage(
        eyebrow: _t('handoffEyebrow'),
        title: _t('handoffTitle'),
        subtitle: '${widget.patientName} · ${_t('handoffSubtitle')}',
        bannerTitle: _t('handoffBanner'),
        bannerText: _t('handoffBannerText'),
        mainTitle: '${widget.patientName} · ${_t('handoffMain')}',
        main: [
          ReviewField(
            label:
                '${_t('handoffReceived')}${received.isEmpty ? '' : ' · $received'}',
            value: widget.message.text,
          ),
          ReviewField(
            label: _t('handoffCategory'),
            value:
                '${portalTopicLabel(context, widget.message.topic)} → ${_t('handoffCategoryValue')}',
          ),
          ReviewField(
            label: _t('handoffRecipient'),
            value: _t('handoffRecipientValue'),
          ),
          ReviewField(
            label: _t('handoffNote'),
            child: LabelledField(
              label: _t('handoffNote'),
              child: TextField(
                key: const ValueKey('handoff-note'),
                controller: _note,
                enabled: !done && !_busy,
                minLines: 2,
                maxLines: 4,
                maxLength: 500,
                onChanged: (_) => setState(() {}),
              ),
            ),
          ),
          if (!done)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton(
                key: const ValueKey('handoff-route'),
                onPressed: _busy || _note.text.trim().length < 3
                    ? null
                    : _route,
                child: Text(
                  _state == _State.failed
                      ? _t('handoffRetry')
                      : _t('handoffRoute'),
                ),
              ),
            ),
          if (_busy) const AppLoadingBar(),
          if (_state == _State.routed)
            ReviewBanner(
              title: _t('handoffRouted'),
              text: _t('handoffRoutedText')
                  .replaceAll('{doctor}', doctorTitle(_clinician ?? ''))
                  .replaceAll(
                    '{date}',
                    _nextVisit == null
                        ? '-'
                        : DateFormat(
                            'd MMM y',
                            locale,
                          ).format(_nextVisit!.toLocal()),
                  ),
              tone: ReviewTone.positive,
            ),
          if (_state == _State.unassigned)
            ReviewBanner(
              title: _t('handoffUnassigned'),
              text: _t('handoffUnassignedText'),
              tone: ReviewTone.warning,
            ),
          if (_state == _State.failed)
            ReviewBanner(
              title: _t('handoffFailed'),
              text: '$_error ${_t('handoffFailedText')}',
              tone: ReviewTone.danger,
            ),
          if (done)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(_t('handoffBack')),
              ),
            ),
        ],
        sideTitle: _t('handoffSide'),
        side: [
          ReviewField(label: _t('handoffScope'), value: _t('handoffScopeText')),
          ReviewField(
            label: _t('handoffUrgent'),
            value: _t('handoffUrgentText'),
          ),
          ReviewField(
            label: _t('handoffPrivacy'),
            value: _t('handoffPrivacyText'),
          ),
          if (!done)
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(_t('handoffKeep')),
            ),
        ],
        below: [
          ReviewBanner(title: _t('handoffAudit'), text: _t('handoffAuditText')),
          Text(_t('handoffNoAdvice'), style: text.bodySmall),
        ],
      ),
    );
  }
}
