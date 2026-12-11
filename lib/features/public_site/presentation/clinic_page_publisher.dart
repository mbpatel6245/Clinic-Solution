import 'package:barcode/barcode.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/design/app_theme.dart';
import '../../../services/prescription_document.dart';
import '../../../ui/widgets/app_design.dart';
import '../data/public_clinic_repository.dart';
import 'public_clinic_screens.dart';

String publishProblemLabel(BuildContext context, String code) =>
    publicText(context, switch (code) {
      'name' => 'problemName',
      'address' => 'problemAddress',
      'phone' => 'problemPhone',
      'hours' => 'problemHours',
      'days' => 'problemDays',
      'code' => 'problemCode',
      'codeTaken' => 'problemCodeTaken',
      'doctors' => 'problemDoctors',
      'inactive' => 'problemInactive',
      _ => 'problemOther',
    });

/// A printable A4 poster with the clinic's booking QR code.
Future<Uint8List> bookingPosterPdf({
  required String clinicName,
  required String url,
  required String headline,
  required String instruction,
  required String language,
}) async {
  const width = 440.0;
  Future<List<pw.Widget>> line(
    String text,
    double size, {
    bool heading = false,
  }) => PrescriptionDocument.shapedText(
    text,
    width: width,
    size: size,
    language: language,
    heading: heading,
  );
  final name = await line(clinicName, 28, heading: true);
  final head = await line(headline, 20);
  final help = await line(instruction, 14);
  final doc = pw.Document(title: clinicName);
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      build: (_) => pw.Center(
        child: pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          children: [
            ...name,
            pw.SizedBox(height: 12),
            ...head,
            pw.SizedBox(height: 28),
            pw.BarcodeWidget(
              barcode: Barcode.qrCode(),
              data: url,
              width: 300,
              height: 300,
            ),
            pw.SizedBox(height: 20),
            ...help,
            pw.SizedBox(height: 6),
            pw.Text(url, style: const pw.TextStyle(fontSize: 12)),
          ],
        ),
      ),
    ),
  );
  return doc.save();
}

/// Clinic setup: review, publish and share the public clinic page.
class ClinicPagePublisherSection extends StatefulWidget {
  const ClinicPagePublisherSection({
    super.key,
    required this.clinicId,
    required this.defaultCode,
    this.publisher,
    this.repository,
  });
  final String clinicId, defaultCode;
  final ClinicPagePublisher? publisher;
  final PublicClinicRepository? repository;
  @override
  State<ClinicPagePublisherSection> createState() =>
      _ClinicPagePublisherSectionState();
}

class _ClinicPagePublisherSectionState
    extends State<ClinicPagePublisherSection> {
  late final _publisher =
      widget.publisher ?? ClinicPagePublisher(widget.clinicId);
  late final _live = (widget.repository ?? PublicClinicRepository()).forClinic(
    widget.clinicId,
  );
  late final _code = TextEditingController(
    text: widget.defaultCode.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9-]'),
      '-',
    ),
  );
  final _city = TextEditingController(),
      _about = TextEditingController(),
      _specialties = TextEditingController();
  bool _accepting = true, _busy = false, _loaded = false;
  List<String> _problems = const [];
  String _status = '';

  @override
  void dispose() {
    for (final c in [_code, _city, _about, _specialties]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(PublicClinic page) {
    if (_loaded) return;
    _loaded = true;
    _code.text = page.code;
    _city.text = page.city;
    _about.text = page.about;
    _specialties.text = page.specialties.join(', ');
    _accepting = page.acceptingBookings;
  }

  Future<void> _run(String action) async {
    setState(() => _busy = true);
    final outcome = await _publisher.run(
      action,
      code: _code.text,
      city: _city.text,
      about: _about.text,
      specialties: _specialties.text
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .take(8)
          .toList(),
      acceptingBookings: _accepting,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problems = outcome.problems;
      _status = outcome.status;
    });
  }

  String _statusText(BuildContext context) =>
      publicText(context, switch (_status) {
        'preview' => _problems.isEmpty ? 'readyToPublish' : 'fixBeforePublish',
        'published' => 'publishedNow',
        'unpublished' => 'unpublishedNow',
        'offline' => 'offlineRetry',
        'permission-denied' => 'adminsOnly',
        'failed-precondition' || 'already-exists' => 'fixBeforePublish',
        _ => 'genericError',
      });

  @override
  Widget build(BuildContext context) => StreamBuilder<PublicClinic?>(
    stream: _live,
    builder: (context, snapshot) {
      final live = snapshot.data;
      if (live != null) _fill(live);
      final url = live == null ? null : publicClinicUrl(live.code);
      return AppSection(
        title: publicText(context, 'publicPageTitle'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(publicText(context, 'publicPageHint')),
            const SizedBox(height: AppSpacing.sm),
            Chip(
              avatar: Icon(live == null ? Icons.visibility_off : Icons.public),
              label: Text(
                publicText(
                  context,
                  live == null ? 'notPublished' : 'published',
                ),
              ),
            ),
            TextField(
              controller: _code,
              decoration: InputDecoration(
                labelText: publicText(context, 'pageAddress'),
                helperText: publicClinicUrl(
                  _code.text.isEmpty ? 'your-clinic' : _code.text,
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
            TextField(
              controller: _city,
              decoration: InputDecoration(
                labelText: publicText(context, 'city'),
              ),
            ),
            TextField(
              controller: _specialties,
              decoration: InputDecoration(
                labelText: publicText(context, 'specialtiesLabel'),
              ),
            ),
            TextField(
              controller: _about,
              maxLength: 600,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: publicText(context, 'aboutClinic'),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(publicText(context, 'acceptOnlineBookings')),
              value: _accepting,
              onChanged: _busy ? null : (v) => setState(() => _accepting = v),
            ),
            Text(
              publicText(context, 'publicFieldsNote'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                OutlinedButton(
                  onPressed: _busy ? null : () => _run('preview'),
                  child: Text(publicText(context, 'checkReadiness')),
                ),
                FilledButton(
                  onPressed: _busy ? null : () => _run('publish'),
                  child: Text(
                    publicText(
                      context,
                      live == null ? 'publish' : 'updatePage',
                    ),
                  ),
                ),
                if (live != null)
                  TextButton(
                    onPressed: _busy ? null : () => _run('unpublish'),
                    child: Text(publicText(context, 'unpublish')),
                  ),
              ],
            ),
            if (_status.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Text(_statusText(context)),
              for (final p in _problems)
                Text('• ${publishProblemLabel(context, p)}'),
            ],
            if (url != null) ...[
              const Divider(height: AppSpacing.xl),
              Text(
                publicText(context, 'bookingQr'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: AppSpacing.sm),
              Center(
                child: Container(
                  color: Colors.white,
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  child: SvgPicture.string(
                    Barcode.qrCode().toSvg(url, width: 180, height: 180),
                    width: 180,
                    height: 180,
                    semanticsLabel: url,
                  ),
                ),
              ),
              SelectableText(url, textAlign: TextAlign.center),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: AppSpacing.sm,
                children: [
                  TextButton.icon(
                    onPressed: () =>
                        Clipboard.setData(ClipboardData(text: url)),
                    icon: const Icon(Icons.copy),
                    label: Text(publicText(context, 'copyLink')),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      final headline = publicText(context, 'posterHeadline');
                      final instruction = publicText(
                        context,
                        'posterInstruction',
                      );
                      final language = Localizations.localeOf(
                        context,
                      ).languageCode;
                      await Printing.layoutPdf(
                        name: 'booking-qr-${live!.code}.pdf',
                        onLayout: (_) => bookingPosterPdf(
                          clinicName: live.name,
                          url: url,
                          headline: headline,
                          instruction: instruction,
                          language: language,
                        ),
                      );
                    },
                    icon: const Icon(Icons.print_outlined),
                    label: Text(publicText(context, 'printPoster')),
                  ),
                ],
              ),
            ],
          ],
        ),
      );
    },
  );
}
