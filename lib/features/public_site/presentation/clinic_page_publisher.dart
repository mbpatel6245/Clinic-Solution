import 'package:barcode/barcode.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/design/app_theme.dart';
import '../../../core/design/clinic_brand.dart';
import '../../../core/platform/app_store_links.dart';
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

/// What the poster says about the Uvilo app. The stores are named as the
/// place to get it only once the app is there.
({String title, String body}) posterAppInvite(
  BuildContext context, {
  List<String>? stores,
}) {
  final live = stores ?? liveStoreNames();
  return live.isEmpty
      ? (
          title: publicText(context, 'posterAppSoonTitle'),
          body: publicText(context, 'posterAppSoonBody'),
        )
      : (
          title: publicText(context, 'posterAppTitle'),
          body: publicText(
            context,
            'posterAppBody',
          ).replaceAll('{stores}', live.join(' · ')),
        );
}

/// A printable A4 poster with the clinic's booking QR code, the Uvilo brand
/// and an invitation to the Uvilo app.
Future<Uint8List> bookingPosterPdf({
  required String clinicName,
  required String url,
  required String headline,
  required String instruction,
  required String appTitle,
  required String appBody,
  required String poweredBy,
  required String language,
}) async {
  const pageWidth = 460.0, inviteWidth = 370.0;
  Future<List<pw.Widget>> line(
    String text,
    double size, {
    bool heading = false,
    double width = pageWidth,
    String? script,
  }) => PrescriptionDocument.shapedText(
    text,
    width: width,
    size: size,
    language: script ?? language,
    heading: heading,
    // Only the full-width lines; the brand and app rows start at the logo.
    centered: width == pageWidth,
  );
  final mark = await rootBundle.loadString('assets/brand/uvilo-mark.svg');
  final brand = await line(
    ClinicBrand.name,
    30,
    heading: true,
    width: 110,
    script: 'en',
  );
  final name = await line(clinicName, 28, heading: true);
  final head = await line(headline, 20);
  final help = await line(instruction, 14);
  final inviteTitle = await line(
    appTitle,
    17,
    heading: true,
    width: inviteWidth,
  );
  final inviteBody = await line(appBody, 12, width: inviteWidth);
  final footer = await line(poweredBy, 11);
  final doc = pw.Document(title: clinicName);
  final teal = PdfColor.fromInt(AppColors.primary.toARGB32());
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.symmetric(horizontal: 56, vertical: 40),
      build: (_) => pw.Column(
        children: [
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.start,
            children: [
              pw.SvgImage(svg: mark, width: 36, height: 37),
              pw.SizedBox(width: 12),
              ...brand,
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Container(height: 3, color: teal),
          pw.Spacer(),
          ...name,
          pw.SizedBox(height: 8),
          ...head,
          pw.SizedBox(height: 20),
          pw.BarcodeWidget(
            barcode: Barcode.qrCode(),
            data: url,
            width: 270,
            height: 270,
          ),
          pw.SizedBox(height: 16),
          ...help,
          pw.SizedBox(height: 4),
          pw.Text(url, style: const pw.TextStyle(fontSize: 12)),
          pw.Spacer(),
          pw.Container(
            padding: const pw.EdgeInsets.all(16),
            decoration: pw.BoxDecoration(
              color: PdfColor.fromInt(AppColors.soft.toARGB32()),
              borderRadius: pw.BorderRadius.circular(12),
            ),
            child: pw.Row(
              children: [
                pw.SvgImage(svg: mark, width: 44, height: 45),
                pw.SizedBox(width: 16),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [...inviteTitle, ...inviteBody],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 12),
          ...footer,
        ],
      ),
    ),
  );
  return doc.save();
}

bool get _appleApp =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.macOS);

/// Clinic setup: review, publish and share the public clinic page.
class ClinicPagePublisherSection extends StatefulWidget {
  const ClinicPagePublisherSection({
    super.key,
    required this.clinicId,
    this.clinicName,
    this.publisher,
    this.repository,
  });
  final String clinicId;
  final String? clinicName;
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
  // An unpublished page may not be read, which ends the stream, so listen
  // again after every publish or unpublish.
  late Stream<PublicClinic?> _live = _listen();
  Stream<PublicClinic?> _listen() =>
      (widget.repository ?? PublicClinicRepository()).forClinic(
        widget.clinicId,
      );
  final _code = TextEditingController();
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

  @override
  void initState() {
    super.initState();
    _suggestCode();
  }

  /// A clinic without a page starts with a random address it may change.
  Future<void> _suggestCode() async {
    final code = await _publisher.suggestCode();
    if (!mounted || _loaded || code == null || _code.text.isNotEmpty) return;
    setState(() => _code.text = code);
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
      final code = outcome.page?.code ?? '';
      if (_code.text.trim().isEmpty) {
        // The server picked the address: show it.
        if (code.isNotEmpty) _code.text = code;
        if (action == 'publish') _loaded = false;
      }
      if (action != 'preview') _live = _listen();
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
      final form = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            publicText(context, 'publicPageHint'),
            style: const TextStyle(
              color: AppColors.inkMuted,
              fontSize: AppFontSize.label,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppStatusPill(
              publicText(context, live == null ? 'notPublished' : 'published'),
              tone: live == null
                  ? AppStatusTone.warning
                  : AppStatusTone.positive,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _code,
            decoration: InputDecoration(
              labelText: publicText(context, 'pageAddress'),
              floatingLabelBehavior: FloatingLabelBehavior.always,
              helperText: publicClinicUrl(
                _code.text.isEmpty ? 'your-clinic' : _code.text,
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            publicText(context, 'pageAddressHint'),
            style: const TextStyle(
              color: AppColors.inkMuted,
              fontSize: AppFontSize.caption,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _city,
            decoration: InputDecoration(
              labelText: publicText(context, 'city'),
              floatingLabelBehavior: FloatingLabelBehavior.always,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _specialties,
            decoration: InputDecoration(
              labelText: publicText(context, 'specialtiesLabel'),
              floatingLabelBehavior: FloatingLabelBehavior.always,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            controller: _about,
            maxLength: 600,
            maxLines: 3,
            decoration: InputDecoration(
              labelText: publicText(context, 'aboutClinic'),
              floatingLabelBehavior: FloatingLabelBehavior.always,
            ),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              publicText(context, 'acceptOnlineBookings'),
              style: const TextStyle(fontSize: AppFontSize.body),
            ),
            value: _accepting,
            onChanged: _busy ? null : (v) => setState(() => _accepting = v),
          ),
          Text(
            publicText(context, 'publicFieldsNote'),
            style: const TextStyle(
              color: AppColors.inkMuted,
              fontSize: AppFontSize.caption,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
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
                  publicText(context, live == null ? 'publish' : 'updatePage'),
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
        ],
      );
      final invite = posterAppInvite(context);
      final poster = Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.soft,
          border: Border.all(color: AppColors.softLine),
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              publicText(context, 'bookingQr'),
              style: const TextStyle(
                color: AppColors.ink,
                fontSize: AppFontSize.label,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            Center(
              child: Container(
                constraints: const BoxConstraints(maxWidth: 340),
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 28,
                ),
                color: Colors.white,
                child: Column(
                  children: [
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ClinicLogo(size: 28),
                        SizedBox(width: AppSpacing.sm),
                        Text(
                          ClinicBrand.name,
                          style: TextStyle(
                            color: AppColors.primary,
                            fontSize: AppFontSize.section,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 28),
                    Text(
                      live?.name ?? widget.clinicName ?? '',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.ink,
                        fontSize: AppFontSize.section,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      publicText(context, 'posterHeadline'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.primaryDark,
                        fontSize: AppFontSize.pageCompact,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (url != null)
                      SvgPicture.string(
                        Barcode.qrCode().toSvg(url, width: 160, height: 160),
                        width: 160,
                        height: 160,
                        semanticsLabel: url,
                      )
                    else
                      Container(
                        width: 160,
                        height: 160,
                        alignment: Alignment.center,
                        color: AppColors.canvas,
                        child: Text(
                          publicText(context, 'notPublished'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppColors.inkMuted,
                            fontSize: AppFontSize.caption,
                          ),
                        ),
                      ),
                    const SizedBox(height: 14),
                    if (url != null)
                      SelectionArea(
                        child: Text(
                          url,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppColors.primary,
                            fontSize: AppFontSize.caption,
                          ),
                        ),
                      ),
                    const Divider(height: 28),
                    Text(
                      publicText(context, 'posterInstruction'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppColors.inkMuted,
                        fontSize: AppFontSize.micro,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppColors.soft,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      child: Column(
                        children: [
                          Text(
                            invite.title,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: AppColors.primaryDark,
                              fontSize: AppFontSize.label,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          // Apple does not allow its apps to name Google
                          // Play, so there only the printed page does.
                          if (!_appleApp)
                            Text(
                              invite.body,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: AppColors.inkMuted,
                                fontSize: AppFontSize.caption,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (url != null) ...[
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  OutlinedButton.icon(
                    onPressed: () =>
                        Clipboard.setData(ClipboardData(text: url)),
                    icon: const Icon(Icons.copy, size: 16),
                    label: Text(publicText(context, 'copyLink')),
                  ),
                  FilledButton.icon(
                    onPressed: () async {
                      final headline = publicText(context, 'posterHeadline');
                      final instruction = publicText(
                        context,
                        'posterInstruction',
                      );
                      final poweredBy = publicText(context, 'posterPoweredBy');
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
                          appTitle: invite.title,
                          appBody: invite.body,
                          poweredBy: poweredBy,
                          language: language,
                        ),
                      );
                    },
                    icon: const Icon(Icons.print_outlined, size: 16),
                    label: Text(publicText(context, 'printPoster')),
                  ),
                ],
              ),
            ],
          ],
        ),
      );
      return AppSection(
        title: publicText(context, 'publicPageTitle'),
        child: LayoutBuilder(
          builder: (context, box) => box.maxWidth >= 860
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: poster),
                    const SizedBox(width: 24),
                    SizedBox(width: 340, child: form),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [form, const SizedBox(height: 20), poster],
                ),
        ),
      );
    },
  );
}
