import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../data/datasources/clinical_models.dart';
import '../../../data/datasources/enterprise_models.dart';
import '../../../data/datasources/patient_intake.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/idle_lock.dart';
import '../domain/token_board.dart';

const _night = Color(0xFF0E2A2D);
const _panel = Color(0xFF153B3F);
const _accent = Color(0xFF5FD4DA);
const _soft = Color(0xFFB9DDE0);

/// Full-screen waiting-room display for a TV or a second monitor.
///
/// Shows token numbers only by default. Staff may show first names
/// (first name and last initial); phone numbers, ids and visit reasons are
/// never shown.
class TokenDisplayScreen extends StatefulWidget {
  const TokenDisplayScreen({
    super.key,
    required this.clinic,
    required this.appointments,
  });
  final ClinicProfile clinic;
  final Stream<List<AppointmentModel>> appointments;

  @override
  State<TokenDisplayScreen> createState() => _TokenDisplayScreenState();
}

class _TokenDisplayScreenState extends State<TokenDisplayScreen> {
  late final Stream<List<AppointmentModel>> _stream = widget.appointments;
  bool _names = false;
  Timer? _clock;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _clock = Timer.periodic(
      const Duration(seconds: 20),
      (_) => setState(() => _now = DateTime.now()),
    );
  }

  @override
  void dispose() {
    _clock?.cancel();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IdleLockPause(
    child: StreamBuilder<List<AppointmentModel>>(
      stream: _stream,
      builder: (context, snapshot) => TokenDisplayView(
        clinic: widget.clinic,
        appointments: snapshot.data ?? const [],
        now: _now,
        showNames: _names,
        loading: !snapshot.hasData && !snapshot.hasError,
        hasError: snapshot.hasError,
        onToggleNames: () => setState(() => _names = !_names),
        onClose: () => Navigator.of(context).maybePop(),
      ),
    ),
  );
}

/// The screen itself, without streams, so tests and reviews can render it.
class TokenDisplayView extends StatefulWidget {
  const TokenDisplayView({
    super.key,
    required this.clinic,
    required this.appointments,
    required this.now,
    this.showNames = false,
    this.loading = false,
    this.hasError = false,
    this.onToggleNames,
    this.onClose,
  });
  final ClinicProfile clinic;
  final List<AppointmentModel> appointments;
  final DateTime now;
  final bool showNames, loading, hasError;
  final VoidCallback? onToggleNames, onClose;

  @override
  State<TokenDisplayView> createState() => _TokenDisplayViewState();
}

class _TokenDisplayViewState extends State<TokenDisplayView> {
  Set<String> _announced = {};

  @override
  void didUpdateWidget(TokenDisplayView old) {
    super.didUpdateWidget(old);
    final serving = _servingKeys(_board());
    // A soft alert when a new token is called, so people look up.
    if (_announced.isNotEmpty && serving.difference(_announced).isNotEmpty) {
      SystemSound.play(SystemSoundType.alert);
    }
    _announced = serving;
  }

  @override
  void initState() {
    super.initState();
    _announced = _servingKeys(_board());
  }

  TokenBoard _board() =>
      TokenBoard.from(widget.appointments, widget.clinic, widget.now);
  Set<String> _servingKeys(TokenBoard board) => {
    for (final e in board.nowServing)
      '${e.appointment.id}:${e.appointment.calledAt?.millisecondsSinceEpoch}',
  };

  @override
  Widget build(BuildContext context) {
    String t(String key) => context.tr('tokens', key);
    final board = _board();
    final locale = Localizations.localeOf(context).toString();
    final local = ClinicSchedule.local(widget.clinic, widget.now);
    String label(TokenEntry e) =>
        widget.showNames ? waitingRoomName(e.appointment.patientName) : '';

    Widget servingCard(TokenEntry e, {bool large = false}) => Container(
      padding: EdgeInsets.all(large ? 32 : 20),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _accent, width: 2),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            child: Text(
              '${e.token}',
              style: TextStyle(
                color: Colors.white,
                fontSize: large ? 160 : 96,
                fontWeight: FontWeight.w700,
                height: 1,
              ),
            ),
          ),
          if (label(e).isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              label(e),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 28),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            e.doctor.isEmpty ? t('pleaseProceed') : '${t('goTo')} ${e.doctor}',
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: _accent, fontSize: 24),
          ),
        ],
      ),
    );

    final serving = board.nowServing.take(4).toList();
    final servingArea = serving.isEmpty
        ? Center(
            child: Text(
              widget.loading ? '…' : t('noneCalled'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: _soft, fontSize: 32),
            ),
          )
        : LayoutBuilder(
            builder: (context, box) {
              if (serving.length == 1) {
                return Center(
                  child: SizedBox(
                    width: box.maxWidth.clamp(0, 640),
                    child: servingCard(serving.first, large: true),
                  ),
                );
              }
              final columns = box.maxWidth > 900 ? 2 : 1;
              return GridView.count(
                crossAxisCount: columns,
                mainAxisSpacing: 16,
                crossAxisSpacing: 16,
                childAspectRatio: columns == 2 ? 1.5 : 2.2,
                children: [for (final e in serving) servingCard(e)],
              );
            },
          );

    final next = board.waiting.take(12).toList();
    final nextList = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t('next'),
          style: const TextStyle(
            color: _soft,
            fontSize: 28,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        if (next.isEmpty)
          Text(t('noneWaiting'), style: const TextStyle(color: _soft))
        else
          Expanded(
            child: ListView(
              children: [
                for (final e in next)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: _panel,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 90,
                          child: Text(
                            '${e.token}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 36,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            [
                              if (label(e).isNotEmpty) label(e),
                              if (e.doctor.isNotEmpty) e.doctor,
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: _soft, fontSize: 20),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );

    return Scaffold(
      backgroundColor: _night,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.clinic.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    DateFormat.jm(locale).format(local),
                    style: const TextStyle(color: _soft, fontSize: 28),
                  ),
                  if (widget.onToggleNames != null)
                    IconButton(
                      key: const ValueKey('token-names'),
                      tooltip: t(widget.showNames ? 'hideNames' : 'showNames'),
                      color: _soft,
                      onPressed: widget.onToggleNames,
                      icon: Icon(
                        widget.showNames
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
                    ),
                  if (widget.onClose != null)
                    IconButton(
                      key: const ValueKey('token-close'),
                      tooltip: t('close'),
                      color: _soft,
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              if (widget.hasError)
                Text(t('loadError'), style: const TextStyle(color: _soft)),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final title = Text(
                      t('nowServing'),
                      style: const TextStyle(
                        color: _accent,
                        fontSize: 36,
                        fontWeight: FontWeight.w700,
                      ),
                    );
                    if (box.maxWidth >= 900) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            flex: 3,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                title,
                                const SizedBox(height: 16),
                                Expanded(child: servingArea),
                              ],
                            ),
                          ),
                          const SizedBox(width: 28),
                          Expanded(flex: 2, child: nextList),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        title,
                        const SizedBox(height: 12),
                        Expanded(flex: 3, child: servingArea),
                        const SizedBox(height: 20),
                        Expanded(flex: 2, child: nextList),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
              Text(
                t('footer'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: _soft, fontSize: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
