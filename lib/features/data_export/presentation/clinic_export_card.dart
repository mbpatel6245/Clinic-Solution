import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/auth/app_role.dart';
import '../../../core/design/app_theme.dart';
import '../../../core/platform/scoped_clinic_callable.dart';
import '../../../l10n/ui_text.dart';
import '../../../services/session_controller.dart';
import '../../../ui/widgets/app_design.dart';
import '../data/clinic_export.dart';

/// Whether this person may download the whole clinic. The server checks
/// again; branch managers are left out on purpose.
bool canExportClinic(SessionController session) =>
    !session.isAllClinics &&
    session.activeClinicId.isNotEmpty &&
    (session.roles.contains(AppRole.clinicAdmin) ||
        session.roles.contains(AppRole.platformOwner) ||
        session.role == AppRole.clinicAdmin ||
        session.role == AppRole.platformOwner);

/// "Export all clinic data": one ZIP with every record, for backup or for
/// moving to another system.
class ClinicExportCard extends StatefulWidget {
  const ClinicExportCard({super.key, this.exporter, this.save});

  /// Test seams.
  final ClinicExporter? exporter;
  final Future<void> Function(ClinicExportResult)? save;

  @override
  State<ClinicExportCard> createState() => _ClinicExportCardState();
}

class _ClinicExportCardState extends State<ClinicExportCard> {
  bool _busy = false, _confirmed = false;
  ClinicExportProgress? _progress;
  ClinicExportResult? _done;
  String? _error;

  Future<void> _saveFile(ClinicExportResult result) async {
    await FileSaver.instance.saveAs(
      name: result.fileName,
      bytes: result.bytes,
      fileExtension: 'zip',
      mimeType: MimeType.zip,
    );
  }

  Future<void> _run() async {
    final clinicId = context.read<SessionController>().activeClinicId;
    setState(() {
      _busy = true;
      _done = null;
      _error = null;
      _progress = null;
    });
    try {
      final exporter = widget.exporter ?? ClinicExporter.forClinic(clinicId);
      final result = await exporter.run(
        clinicId: clinicId,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      await (widget.save ?? _saveFile)(result);
      if (mounted) setState(() => _done = result);
    } on ClinicCallableFailure catch (e) {
      if (mounted) {
        setState(
          () =>
              _error = e.code == 'permission-denied' ? 'notAllowed' : 'failed',
        );
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'failed');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => context.tr('export', key);
    return AppSection(
      title: t('title'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(t('intro')),
          const SizedBox(height: AppSpacing.sm),
          CheckboxListTile(
            key: const ValueKey('export-confirm'),
            contentPadding: EdgeInsets.zero,
            value: _confirmed,
            onChanged: _busy
                ? null
                : (v) => setState(() => _confirmed = v ?? false),
            title: Text(t('confirm')),
          ),
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              key: const ValueKey('export-run'),
              onPressed: _busy || !_confirmed ? null : _run,
              icon: const Icon(Icons.archive_outlined),
              label: Text(t('download')),
            ),
          ),
          if (_busy) ...[
            const SizedBox(height: AppSpacing.md),
            const LinearProgressIndicator(),
            const SizedBox(height: AppSpacing.xs),
            Text(
              _progress == null
                  ? t('starting')
                  : '${t('fetched')}: ${_progress!.records}'
                        '${_progress!.collection.isEmpty ? '' : ' · ${_progress!.collection}'}',
              style: const TextStyle(
                color: AppColors.inkMuted,
                fontSize: AppFontSize.label,
              ),
            ),
          ],
          if (_done != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              '${t('done')} ${_done!.total} · ${_done!.counts.length} ${t('parts')}',
              key: const ValueKey('export-done'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(t(_error!), style: const TextStyle(color: AppColors.danger)),
          ],
        ],
      ),
    );
  }
}
