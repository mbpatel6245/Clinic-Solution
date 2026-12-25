import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/design/app_theme.dart';
import '../../data/datasources/clinical_models.dart';
import '../../data/datasources/workflow_models.dart';
import '../../l10n/ui_text.dart';
import '../../services/clinical_ai_service.dart';
import '../../ui/views/home/revamp/lab_trend_chart.dart';
import '../../ui/widgets/app_design.dart';
import '../../ui/widgets/review_flow.dart';
import '../clinical/presentation/clinical_components.dart';
import 'ai_access.dart';
import 'ai_report_button.dart';
import 'ai_sharing_consent.dart';

String _n(num v) =>
    v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

/// The reviewed facts decision support may cite. Only recorded values are
/// used; missing information is never treated as absent.
List<AiFact> decisionSupportFacts({
  required PatientModel patient,
  required List<PrescriptionModel> visits,
  required List<LabObservation> labs,
}) {
  final facts = <AiFact>[];
  String day(DateTime? d) =>
      d == null ? '' : DateFormat('yyyy-MM-dd').format(d);
  for (final (i, a)
      in patient.allergies.where((a) => a.trim().isNotEmpty).indexed) {
    facts.add(AiFact(id: 'allergy-$i', kind: 'allergy', text: a.trim()));
  }
  final sorted = [...visits]
    ..sort((a, b) => b.visitTimestamp.compareTo(a.visitTimestamp));
  final seen = <String>{};
  for (final v in sorted) {
    for (final d in v.diagnoses.map((d) => d.trim())) {
      if (d.isEmpty || !seen.add(d.toLowerCase()) || seen.length > 15) continue;
      facts.add(
        AiFact(
          id: 'condition-${facts.length}',
          kind: 'condition',
          text: d,
          date: day(v.visitDate ?? v.createdAt),
        ),
      );
    }
  }
  final latest = sorted.firstOrNull;
  if (latest != null) {
    final date = day(latest.visitDate ?? latest.createdAt);
    for (final (i, m) in latest.medicines.where((m) => !m.isEmpty).indexed) {
      facts.add(
        AiFact(
          id: 'medication-$i',
          kind: 'medication',
          text: [
            m.name,
            m.dosage,
            m.frequency,
            m.duration,
          ].where((s) => s.trim().isNotEmpty).join(' · '),
          date: date,
        ),
      );
    }
    if (latest.vitals.trim().isNotEmpty) {
      facts.add(
        AiFact(
          id: 'vitals',
          kind: 'observation',
          text: 'Vitals: ${latest.vitals.trim()}',
          date: date,
        ),
      );
    }
    final plan = [
      if (latest.advice.trim().isNotEmpty) 'Advice: ${latest.advice.trim()}',
      if (latest.investigation.trim().isNotEmpty)
        'Investigations: ${latest.investigation.trim()}',
      if (latest.followUpDate != null)
        'Follow-up on ${day(latest.followUpDate)}',
    ].join('. ');
    if (plan.isNotEmpty) {
      facts.add(AiFact(id: 'plan', kind: 'plan', text: plan, date: date));
    }
  }
  final own = labs.where((l) => l.patientId == patient.id).toList()
    ..sort((a, b) => b.reportedAt.compareTo(a.reportedAt));
  for (final (i, l) in own.take(40).indexed) {
    final range = l.lower != null || l.upper != null
        ? ' (reference ${l.lower == null ? '' : _n(l.lower!)}–${l.upper == null ? '' : _n(l.upper!)})'
        : '';
    facts.add(
      AiFact(
        id: 'lab-$i',
        kind: 'observation',
        text: '${l.analyte} ${_n(l.value)} ${l.unit}$range',
        date: day(l.reportedAt),
      ),
    );
  }
  return facts.take(80).toList();
}

enum _Decision { pending, accepted, dismissed }

class _Item {
  _Item(this.title, String detail, this.sources)
    : detail = TextEditingController(text: detail);
  final String title;
  final TextEditingController detail;
  final List<String> sources;
  _Decision decision = _Decision.pending;
  bool editing = false;
}

/// Figma 26 "Clinical decision support": AI points to things in the
/// patient's reviewed records worth a second look. Every prompt cites its
/// source; the doctor accepts, edits or dismisses each one. Nothing is
/// written to the record, prescribed or shared from this page.
class DecisionSupportScreen extends StatefulWidget {
  const DecisionSupportScreen({
    super.key,
    required this.patient,
    required this.visits,
    required this.labs,
    required this.prepare,
    this.clinician = '',
  });
  final PatientModel patient;
  final List<PrescriptionModel> visits;
  final Stream<List<LabObservation>> labs;
  final DecisionSupportPreparer prepare;
  final String clinician;

  @override
  State<DecisionSupportScreen> createState() => _DecisionSupportScreenState();
}

class _DecisionSupportScreenState extends State<DecisionSupportScreen> {
  late final Stream<List<LabObservation>> _labs = widget.labs;
  final _note = TextEditingController();
  final List<_Item> _items = [];
  List<AiFact> _facts = const [];
  bool _busy = false, _ran = false;
  int _dropped = 0;
  String _error = '';

  String _t(String key) => context.tr('aiSupport', key);

  @override
  void dispose() {
    _note.dispose();
    for (final i in _items) {
      i.detail.dispose();
    }
    super.dispose();
  }

  Future<void> _run(List<LabObservation> labs) async {
    final facts = decisionSupportFacts(
      patient: widget.patient,
      visits: widget.visits,
      labs: labs,
    );
    if (facts.isEmpty) {
      setState(() => _error = _t('noFacts'));
      return;
    }
    if (!await ensureAiSharingConsent(context) || !mounted) return;
    setState(() {
      _busy = true;
      _error = '';
      _facts = facts;
    });
    try {
      final draft = await widget.prepare(facts);
      if (!mounted) return;
      for (final i in _items) {
        i.detail.dispose();
      }
      setState(() {
        _items
          ..clear()
          ..addAll([
            for (final raw in draft['considerations'] as List? ?? const [])
              if (raw is Map &&
                  raw['title'] is String &&
                  raw['detail'] is String)
                _Item(raw['title'] as String, raw['detail'] as String, [
                  for (final s in raw['source_ids'] as List? ?? const []) '$s',
                ]),
          ]);
        _dropped = (draft['dropped'] as num?)?.toInt() ?? 0;
        _ran = true;
        if (_items.isEmpty) _error = _t('noConsiderations');
      });
    } catch (error) {
      if (mounted) {
        setState(() => _error = context.tr('aiAssist', aiFailureKey(error)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _decide(_Item item, _Decision decision) {
    setState(() {
      item.decision = decision;
      item.editing = false;
      final accepted = _items
          .where((i) => i.decision == _Decision.accepted)
          .map((i) => '${i.title}: ${i.detail.text.trim()}');
      _note.text = accepted.join('\n');
    });
  }

  String _source(String id) {
    final f = _facts.where((f) => f.id == id).firstOrNull;
    if (f == null) return id;
    return [
      context.tr('aiSupport', 'kind_${f.kind}'),
      f.text,
      if (f.date?.isNotEmpty == true) f.date!,
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(title: Text(_t('title'))),
      body: StreamBuilder<List<LabObservation>>(
        stream: _labs,
        builder: (context, snapshot) {
          final labs = snapshot.data ?? const <LabObservation>[];
          return LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 1000;
              final side = _context(labs);
              final main = _considerations(labs, snapshot.hasData);
              return SingleChildScrollView(
                padding: EdgeInsets.all(
                  constraints.maxWidth < 600 ? AppSpacing.md : AppSpacing.lg,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1400),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppPageHeading(
                          title: _t('title'),
                          introduction: _t('intro').replaceAll(
                            '{clinician}',
                            widget.clinician.isEmpty
                                ? _t('theDoctor')
                                : widget.clinician,
                          ),
                          actions: [
                            FilledButton.icon(
                              key: const ValueKey('ai-support-run'),
                              onPressed: _busy || !snapshot.hasData
                                  ? null
                                  : () => _run(labs),
                              icon: const Icon(Icons.auto_awesome_outlined),
                              label: Text(_ran ? _t('runAgain') : _t('run')),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.sm,
                          children: [
                            AppStatusPill(
                              context.tr('aiAssist', 'planBadge'),
                              tone: AppStatusTone.info,
                            ),
                            AppStatusPill(
                              _t('clinicianOnly'),
                              tone: AppStatusTone.warning,
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.md),
                        ClinicalPatientBanner(
                          patient: widget.patient,
                          practitioner: widget.clinician,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        ReviewBanner(
                          title: _t('notAutomated'),
                          text: _t('notAutomatedText'),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        if (wide)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(width: 380, child: side),
                              const SizedBox(width: AppSpacing.lg),
                              Expanded(child: main),
                            ],
                          )
                        else ...[
                          main,
                          const SizedBox(height: AppSpacing.md),
                          side,
                        ],
                        const SizedBox(height: AppSpacing.md),
                        _audit(text),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _context(List<LabObservation> labs) {
    final text = Theme.of(context).textTheme;
    final visits = [...widget.visits]
      ..sort((a, b) => b.visitTimestamp.compareTo(a.visitTimestamp));
    final conditions = {
      for (final v in visits)
        for (final d in v.diagnoses)
          if (d.trim().isNotEmpty) d.trim(),
    };
    final medicines =
        visits.firstOrNull?.medicines
            .where((m) => !m.isEmpty)
            .map((m) => m.name)
            .toList() ??
        const <String>[];
    final own = labs.where((l) => l.patientId == widget.patient.id).toList();
    final series = <String, List<LabObservation>>{};
    for (final l in own) {
      (series[l.seriesKey] ??= []).add(l);
    }
    final trend = series.values.isEmpty
        ? const <LabObservation>[]
        : (series.values.toList()..sort((a, b) => b.length.compareTo(a.length)))
              .first;
    String list(Iterable<String> v) =>
        v.isEmpty ? _t('notRecorded') : v.join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClinicalCard(
          title: _t('contextTitle'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppDetail(label: _t('conditions'), value: list(conditions)),
              const SizedBox(height: AppSpacing.sm),
              AppDetail(
                label: _t('allergies'),
                value: list(widget.patient.allergies),
              ),
              const SizedBox(height: AppSpacing.sm),
              AppDetail(label: _t('medications'), value: list(medicines)),
              const SizedBox(height: AppSpacing.sm),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: AppStatusPill(_t('assignedOnly')),
              ),
            ],
          ),
        ),
        if (trend.length > 1) ...[
          const SizedBox(height: AppSpacing.md),
          ClinicalCard(
            title: _t('observationsTitle'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${trend.first.analyte} (${trend.first.unit})',
                  style: text.titleSmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                LabTrendChart(observations: trend),
              ],
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        ClinicalCard(
          title: _t('privacyTitle'),
          child: Text(_t('privacyText'), style: text.bodySmall),
        ),
      ],
    );
  }

  Widget _considerations(List<LabObservation> labs, bool ready) {
    final text = Theme.of(context).textTheme;
    final accepted = _items.where((i) => i.decision == _Decision.accepted);
    final open = _items.where((i) => i.decision == _Decision.pending);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            AppHeading(
              level: 2,
              child: Text(
                _t('draftTitle'),
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            if (_ran)
              Text(
                _t('countNote').replaceAll('{count}', '${_items.length}'),
                style: text.bodySmall,
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        if (_busy) const AppLoadingBar(),
        if (!_ran && !_busy)
          ClinicalCard(
            title: _t('startTitle'),
            child: Text(
              ready ? _t('startText') : _t('loading'),
              style: text.bodySmall,
            ),
          ),
        if (_error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: ReviewBanner(title: _error, tone: ReviewTone.warning),
          ),
        if (_dropped > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Text(
              _t('dropped').replaceAll('{count}', '$_dropped'),
              style: text.bodySmall?.copyWith(color: AppColors.warning),
            ),
          ),
        for (final (i, item) in _items.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: _consideration(i, item),
          ),
        if (_ran && _items.isNotEmpty)
          ClinicalCard(
            title: _t('noteTitle'),
            trailing: AppStatusPill(_t('draftOnly')),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const ValueKey('ai-support-note'),
                  controller: _note,
                  minLines: 3,
                  maxLines: 8,
                  decoration: InputDecoration(labelText: _t('editableNote')),
                ),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.lg,
                  runSpacing: AppSpacing.sm,
                  children: [
                    SizedBox(
                      width: 260,
                      child: AppDetail(
                        label: _t('acceptedLabel'),
                        value: accepted.isEmpty
                            ? '-'
                            : accepted.map((i) => i.title).join(' · '),
                      ),
                    ),
                    SizedBox(
                      width: 260,
                      child: AppDetail(
                        label: _t('unresolvedLabel'),
                        value: open.isEmpty
                            ? '-'
                            : open.map((i) => i.title).join(' · '),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(_t('noteHint'), style: text.bodySmall),
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    FilledButton.icon(
                      key: const ValueKey('ai-support-copy'),
                      onPressed: _note.text.trim().isEmpty
                          ? null
                          : () async {
                              await Clipboard.setData(
                                ClipboardData(text: _note.text.trim()),
                              );
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(_t('copied'))),
                                );
                              }
                            },
                      icon: const Icon(Icons.copy_outlined),
                      label: Text(_t('copyNote')),
                    ),
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text(_t('discard')),
                    ),
                    const AiReportButton(task: 'decision_support'),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _consideration(int index, _Item item) {
    final text = Theme.of(context).textTheme;
    final status = switch (item.decision) {
      _Decision.accepted => _t('statusAccepted'),
      _Decision.dismissed => _t('statusDismissed'),
      _Decision.pending => _t('statusPending'),
    };
    return ClinicalCard(
      key: ValueKey('ai-support-item-$index'),
      title: item.title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            item.sources.map(_source).join('\n'),
            style: text.bodySmall?.copyWith(color: AppColors.inkMuted),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (item.editing)
            TextField(
              controller: item.detail,
              minLines: 2,
              maxLines: 5,
              decoration: InputDecoration(labelText: _t('editWording')),
            )
          else
            Text(item.detail.text),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton(
                key: ValueKey('ai-support-accept-$index'),
                onPressed: () => _decide(item, _Decision.accepted),
                child: Text(
                  item.decision == _Decision.accepted
                      ? '${_t('accepted')} ✓'
                      : _t('accept'),
                ),
              ),
              OutlinedButton(
                onPressed: () => item.editing
                    ? _decide(item, item.decision)
                    : setState(() => item.editing = true),
                child: Text(item.editing ? _t('done') : _t('edit')),
              ),
              OutlinedButton(
                key: ValueKey('ai-support-dismiss-$index'),
                onPressed: () => _decide(item, _Decision.dismissed),
                child: Text(_t('dismiss')),
              ),
              Text(
                status,
                style: text.bodySmall?.copyWith(color: AppColors.inkMuted),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _audit(TextTheme text) {
    final accepted = _items
        .where((i) => i.decision == _Decision.accepted)
        .length;
    final open = _items.where((i) => i.decision == _Decision.pending).length;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.line),
      ),
      child: Wrap(
        spacing: AppSpacing.xl,
        runSpacing: AppSpacing.sm,
        children: [
          SizedBox(
            width: 240,
            child: AppDetail(
              label: _t('reviewOwner'),
              value: widget.clinician.isEmpty ? '-' : widget.clinician,
            ),
          ),
          SizedBox(
            width: 240,
            child: AppDetail(
              label: _t('auditState'),
              value: _t('auditValue')
                  .replaceAll('{accepted}', '$accepted')
                  .replaceAll('{open}', '$open'),
            ),
          ),
          SizedBox(
            width: 280,
            child: AppDetail(label: _t('writeState'), value: _t('writeValue')),
          ),
        ],
      ),
    );
  }
}
