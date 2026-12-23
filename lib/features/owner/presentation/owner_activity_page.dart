import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../l10n/ui_text.dart';
import '../../../ui/widgets/app_design.dart';
import 'owner_console.dart';

/// Every change made with owner access, newest first.
class OwnerActivityPage extends StatefulWidget {
  const OwnerActivityPage({super.key, required this.console});
  final OwnerConsole console;
  @override
  State<OwnerActivityPage> createState() => _OwnerActivityPageState();
}

class _OwnerActivityPageState extends State<OwnerActivityPage> {
  final _items = <Map>[];
  bool _more = true, _busy = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    widget.console.addListener(_reload);
    _load();
  }

  @override
  void dispose() {
    widget.console.removeListener(_reload);
    super.dispose();
  }

  void _reload() {
    _items.clear();
    _load();
  }

  Future<void> _load() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await widget.console.repository.run('activity', {
        if (_items.isNotEmpty) 'before': _items.last['at'],
      });
      if (!mounted) return;
      _items.addAll((r['items'] as List? ?? const []).cast<Map>());
      _more = r['more'] == true;
    } catch (error) {
      _error = error;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _detail(Map item) {
    final details = item['details'];
    if (details is! Map) return '';
    final reason = '${details['reason'] ?? details['message'] ?? ''}';
    if (reason.isNotEmpty) return reason;
    final changed = details['changed'];
    if (changed is List) return changed.join(', ');
    return '${details['plan_code'] ?? ''}';
  }

  @override
  Widget build(BuildContext context) => OwnerPage(
    console: widget.console,
    title: ownerText(context, 'activityTitle'),
    intro: ownerText(context, 'activityIntro'),
    builder: (context) => AppSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final item in _items)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                [
                  context.tr('console', 'act_${item['action']}'),
                  if ('${item['target_name']}'.isNotEmpty)
                    '${item['target_name']}'
                  else if ('${item['target_id']}'.isNotEmpty)
                    '${item['target_id']}',
                ].join(' · '),
              ),
              subtitle: _detail(item).isEmpty ? null : Text(_detail(item)),
              trailing: Text(switch (DateTime.tryParse('${item['at']}')) {
                final at? => DateFormat.MMMd().add_jm().format(at.toLocal()),
                null => '',
              }, style: Theme.of(context).textTheme.bodySmall),
            ),
          if (_error != null) Text(ownerError(context, _error!)),
          if (_busy)
            const Center(child: CircularProgressIndicator())
          else if (_items.isEmpty && _error == null)
            Text(ownerText(context, 'activityNone'))
          else if (_more || _error != null)
            TextButton(
              onPressed: _load,
              child: Text(
                ownerText(context, _error == null ? 'showMore' : 'retry'),
              ),
            ),
        ],
      ),
    ),
  );
}
