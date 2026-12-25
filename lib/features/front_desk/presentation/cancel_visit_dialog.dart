import 'package:flutter/material.dart';
import '../../../l10n/ui_text.dart';

/// Asks before a booked visit is cancelled. True when staff said yes.
Future<bool> confirmCancelVisit(
  BuildContext context,
  String patientName,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('desk', 'cancelVisit')),
        content: Text('$patientName\n\n${context.tr('desk', 'cancelAsk')}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('desk', 'keepVisit')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.tr('desk', 'cancelVisit')),
          ),
        ],
      ),
    ) ??
    false;
