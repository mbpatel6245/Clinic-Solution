import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/design/app_theme.dart';
import '../../../core/platform/scoped_clinic_callable.dart';
import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import '../data/owner_dashboard_repository.dart';

/// What the owner pages share: one load of the platform statistics, and the
/// clinic whose details are open.
class OwnerConsole extends ChangeNotifier {
  OwnerConsole({OwnerDashboardRepository? repository})
    : repository = repository ?? OwnerDashboardRepository();

  final OwnerDashboardRepository repository;
  Future<OwnerStats>? _stats;
  Future<OwnerStats> get stats => _stats ??= repository.stats();

  String _clinicId = '';
  String get clinicId => _clinicId;

  void refresh() {
    _stats = repository.stats();
    notifyListeners();
  }

  /// The pages stay alive while hidden, so opening one loads what changed
  /// since, such as a sign-up approved on the Team page.
  void pageOpened() {
    if (_stats != null) refresh();
  }

  /// Which clinics the Clinics page lists.
  String clinicFilter = 'all';

  /// The list of clinics, filtered.
  void showClinics(String filter) {
    clinicFilter = filter;
    openClinic('');
  }

  void openClinic(String id) {
    _clinicId = id;
    notifyListeners();
  }
}

String ownerText(BuildContext context, String key) =>
    context.tr('console', key);

/// Reasons the server gives for refusing, each with its own explanation.
const _reasons = {
  'subscription-active',
  'main-clinic-deleted',
  'main-clinic-suspended',
  'branch-not-in-trash',
  'name-mismatch',
  'price-needs-new-razorpay-plan',
  'owner-account',
  'branch-uses-main-plan',
  'clinic-exists',
};

String ownerError(BuildContext context, Object error) {
  final reason = error is ClinicCallableFailure ? error.message : '';
  return ownerText(
    context,
    _reasons.contains(reason)
        ? 'err_$reason'
        : error is ClinicCallableFailure && error.code == 'permission-denied'
        ? 'err_notOwner'
        : 'err_generic',
  );
}

String ownerRupees(num paise) => NumberFormat.simpleCurrency(
  name: 'INR',
  decimalDigits: 0,
).format(paise / 100);

String ownerDate(DateTime? value) =>
    value == null ? '—' : DateFormat.yMMMd().format(value.toLocal());

/// Runs an owner action and says how it went. True when it worked.
Future<bool> runOwnerAction(
  BuildContext context,
  Future<void> Function() action, {
  String done = 'saved',
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final success = ownerText(context, done);
  try {
    await action();
    messenger.showSnackBar(SnackBar(content: Text(success)));
    return true;
  } catch (error) {
    if (!context.mounted) return false;
    final reason = ownerError(context, error);
    // A refusal needs reading, so it stays until closed.
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(ownerText(context, 'notDone')),
        content: Text(reason),
        actions: [
          TextButton(
            key: const Key('owner-refused-close'),
            onPressed: () => Navigator.pop(context),
            child: Text(ownerText(context, 'close')),
          ),
        ],
      ),
    );
    return false;
  }
}

/// What the confirm dialog returned; null when it was closed.
class OwnerConfirmation {
  const OwnerConfirmation(this.text);
  final String text;
}

/// Confirms an action, with an optional text box: a reason, or a name the
/// owner must type exactly ([mustMatch]).
Future<OwnerConfirmation?> confirmOwnerAction(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  String? field,
  String? mustMatch,
  bool danger = false,
}) => showDialog<OwnerConfirmation>(
  context: context,
  builder: (_) => _ConfirmDialog(
    title: title,
    body: body,
    action: action,
    field: field,
    mustMatch: mustMatch,
    danger: danger,
  ),
);

class _ConfirmDialog extends StatefulWidget {
  const _ConfirmDialog({
    required this.title,
    required this.body,
    required this.action,
    this.field,
    this.mustMatch,
    this.danger = false,
  });
  final String title, body, action;
  final String? field, mustMatch;
  final bool danger;

  @override
  State<_ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends State<_ConfirmDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _ready =>
      widget.mustMatch == null ||
      _text.text.trim().toLowerCase() == widget.mustMatch!.trim().toLowerCase();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 440,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.body),
            if (widget.field != null) ...[
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('owner-confirm-field'),
                controller: _text,
                maxLength: 200,
                decoration: InputDecoration(labelText: widget.field),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(ownerText(context, 'cancel')),
      ),
      FilledButton(
        key: const Key('owner-confirm'),
        style: widget.danger
            ? FilledButton.styleFrom(backgroundColor: AppColors.danger)
            : null,
        onPressed: _ready
            ? () => Navigator.pop(context, OwnerConfirmation(_text.text.trim()))
            : null,
        child: Text(widget.action),
      ),
    ],
  );
}

/// Moves a clinic to the trash after asking. True when it was deleted.
Future<bool> deleteClinicFlow(
  BuildContext context,
  OwnerDashboardRepository repository,
  String clinicId,
  String name,
) async {
  final sure = await confirmOwnerAction(
    context,
    title: ownerText(context, 'deleteTitle').replaceAll('{name}', name),
    body: ownerText(context, 'deleteBody'),
    action: ownerText(context, 'delete'),
    danger: true,
  );
  if (sure == null || !context.mounted) return false;
  return runOwnerAction(
    context,
    () => repository.run('trashClinic', {'clinicId': clinicId}),
    done: 'deleted',
  );
}

/// Loads something from the server, with a retry when it fails.
class OwnerLoader<T> extends StatelessWidget {
  const OwnerLoader({
    super.key,
    required this.future,
    required this.onRetry,
    required this.builder,
  });
  final Future<T> future;
  final VoidCallback onRetry;
  final Widget Function(BuildContext context, T value) builder;

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: future,
    builder: (context, snap) {
      final loading = snap.connectionState != ConnectionState.done;
      // While it reloads, the last answer stays on screen.
      if (loading && snap.hasData) return builder(context, snap.data as T);
      if (loading) {
        return const Padding(
          padding: EdgeInsets.all(AppSpacing.lg),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      if (snap.hasError) {
        return AppSection(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(ownerError(context, snap.error!)),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton(
                onPressed: onRetry,
                child: Text(ownerText(context, 'retry')),
              ),
            ],
          ),
        );
      }
      return builder(context, snap.data as T);
    },
  );
}

/// The frame of every owner page: heading, refresh and the page itself,
/// rebuilt when the shared statistics change.
class OwnerPage extends StatelessWidget {
  const OwnerPage({
    super.key,
    required this.console,
    required this.title,
    required this.intro,
    required this.builder,
    this.actions = const [],
  });
  final OwnerConsole console;
  final String title, intro;
  final List<Widget> actions;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: console,
    builder: (context, _) => AppPage(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppPageHeading(
            title: title,
            introduction: intro,
            actions: [
              ...actions,
              IconButton(
                key: const Key('owner-refresh'),
                tooltip: ownerText(context, 'refresh'),
                onPressed: console.refresh,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          builder(context),
        ],
      ),
    ),
  );
}
