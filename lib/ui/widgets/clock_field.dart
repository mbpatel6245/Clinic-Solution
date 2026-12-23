import 'package:flutter/material.dart';

import '../../l10n/ui_text.dart';

/// A time kept as "09:30". Pick it on the clock, or type it.
class ClockField extends StatelessWidget {
  const ClockField({
    super.key,
    required this.controller,
    required this.label,
    this.floating = false,
  });
  final TextEditingController controller;
  final String label;
  final bool floating;

  Future<void> _pick(BuildContext context) async {
    final parts = controller.text.split(':').map(int.tryParse).toList();
    final picked = await showTimePicker(
      context: context,
      initialTime: parts.length == 2 && !parts.contains(null)
          ? TimeOfDay(hour: parts[0]! % 24, minute: parts[1]! % 60)
          : const TimeOfDay(hour: 9, minute: 0),
    );
    if (picked != null) {
      controller.text =
          '${picked.hour.toString().padLeft(2, '0')}:'
          '${picked.minute.toString().padLeft(2, '0')}';
    }
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    keyboardType: TextInputType.datetime,
    decoration: InputDecoration(
      labelText: label,
      floatingLabelBehavior: floating ? FloatingLabelBehavior.always : null,
      suffixIcon: IconButton(
        tooltip: context.tr('onboard', 'chooseTime'),
        onPressed: () => _pick(context),
        icon: const Icon(Icons.schedule),
      ),
    ),
  );
}
