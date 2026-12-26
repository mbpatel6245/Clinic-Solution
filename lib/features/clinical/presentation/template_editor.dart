import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/design/app_theme.dart';
import '../../../core/design/revamp_labels.dart';
import '../../../data/datasources/workflow_models.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../l10n/ui_text.dart';
import '../../../services/firestore_services.dart';
import '../../../services/session_controller.dart';
import '../data/starter_templates.dart';
import '../domain/prescription_suggestions.dart';
import 'medicine_lines.dart';
import 'quick_pick.dart';

/// What a template holds and whose wording it is, in one line.
String templateSummary(BuildContext context, PrescriptionTemplate item) => [
  if (item.readyMade)
    context.tr('consult', 'fromUvilo')
  else if (startedFromUvilo(item))
    context.tr('consult', 'clinicVersion'),
  if (item.diagnoses.isNotEmpty) item.diagnoses.join(', '),
  if (item.medicines.isNotEmpty) item.medicines.map((m) => m.name).join(', '),
].join(' · ');

/// Makes a template, or changes one. Changing a ready-made one saves the
/// clinic's own copy, which then replaces ours in this clinic only.
class TemplateEditor extends StatefulWidget {
  const TemplateEditor({super.key, this.template});
  final PrescriptionTemplate? template;
  @override
  State<TemplateEditor> createState() => _TemplateEditorState();
}

class _TemplateEditorState extends State<TemplateEditor> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _diagnosis = TextEditingController();
  final _complaints = TextEditingController();
  final _investigation = TextEditingController();
  final _advice = TextEditingController();
  final _medicines = <MedicineControllers>[];
  final _suggestions = PrescriptionSuggestions.from(const []);
  late final String _clinic = context.read<SessionController>().activeClinicId;
  bool _saving = false, _failed = false;

  @override
  void initState() {
    super.initState();
    _clinic;
    _show(widget.template ?? const PrescriptionTemplate(name: ''));
  }

  void _show(PrescriptionTemplate value) {
    _name.text = value.name;
    _diagnosis.text = value.diagnoses.join(', ');
    _complaints.text = value.complaints;
    _investigation.text = value.investigation;
    _advice.text = value.advice;
    final old = [..._medicines];
    _medicines
      ..clear()
      ..addAll(value.medicines.map(MedicineControllers.fromModel));
    if (_medicines.isEmpty) _medicines.add(MedicineControllers());
    // The fields still use the old controllers in this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final line in old) {
        line.dispose();
      }
    });
  }

  @override
  void dispose() {
    for (final c in [_name, _diagnosis, _complaints, _investigation, _advice]) {
      c.dispose();
    }
    for (final line in _medicines) {
      line.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    if (context.read<SessionController>().activeClinicId != _clinic) {
      return Navigator.pop(context);
    }
    setState(() {
      _saving = true;
      _failed = false;
    });
    try {
      await context.read<FirebaseFireStore>().savePrescriptionTemplate(
        PrescriptionTemplate(
          id: widget.template?.id ?? '',
          name: _name.text,
          diagnoses: [
            for (final d in _diagnosis.text.split(','))
              if (d.trim().isNotEmpty) d.trim(),
          ],
          complaints: _complaints.text,
          investigation: _investigation.text,
          advice: _advice.text,
          medicines: [for (final m in _medicines) m.toModel()],
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    final l = RevampLabels.of(context);
    final template = widget.template;
    final original = template == null || template.readyMade
        ? null
        : starterTemplate(template.id);
    const gap = SizedBox(height: AppSpacing.md);
    return AlertDialog(
      title: Text(
        context.tr(
          'consult',
          template == null ? 'newTemplate' : 'editTemplate',
        ),
      ),
      content: SizedBox(
        width: 720,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(l.text('templateHint')),
                gap,
                TextFormField(
                  controller: _name,
                  maxLength: 120,
                  decoration: InputDecoration(
                    labelText: l.text('templateName'),
                  ),
                  validator: (v) =>
                      v?.trim().isNotEmpty == true ? null : s.requiredField,
                ),
                gap,
                SuggestedTextField(
                  controller: _complaints,
                  label: s.chiefComplaints,
                  suggestions: _suggestions.complaints,
                  maxLines: 3,
                ),
                gap,
                SuggestedTextField(
                  controller: _investigation,
                  label: s.investigation,
                  suggestions: _suggestions.investigations,
                  maxLines: 3,
                ),
                gap,
                SuggestedTextField(
                  controller: _diagnosis,
                  label: s.diagnosis,
                  suggestions: _suggestions.diagnoses,
                ),
                gap,
                SuggestedTextField(
                  controller: _advice,
                  label: s.advice,
                  suggestions: _suggestions.advice,
                  separator: '\n',
                  maxLines: 5,
                ),
                gap,
                MedicineLines(
                  lines: _medicines,
                  onChanged: () => setState(() {}),
                ),
                if (_failed) ...[
                  gap,
                  Text(
                    l.text('saveError'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (original != null)
          TextButton(
            onPressed: _saving ? null : () => setState(() => _show(original)),
            child: Text(context.tr('consult', 'restoreTemplate')),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s.cancel),
        ),
        FilledButton(onPressed: _saving ? null : _save, child: Text(s.save)),
      ],
    );
  }
}
