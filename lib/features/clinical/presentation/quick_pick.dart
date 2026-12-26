import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/design/app_theme.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../l10n/ui_text.dart';
import '../domain/prescription_suggestions.dart';

/// A free-text field with suggestions to tap underneath. While the doctor
/// types, the suggestions narrow to what matches, and a tap completes the word.
class SuggestedTextField extends StatefulWidget {
  const SuggestedTextField({
    super.key,
    required this.controller,
    required this.label,
    required this.suggestions,
    this.followOns = const [],
    this.separator = ', ',
    this.fillIn = false,
    this.helperText,
    this.maxLines = 1,
  });

  final TextEditingController controller;
  final String label;
  final List<String> suggestions;

  /// Offered after a complete entry, such as how long a symptom has lasted.
  final List<String> followOns;
  final String separator;

  /// The suggestions are labels to write a value after, such as "BP".
  final bool fillIn;
  final String? helperText;
  final int maxLines;

  @override
  State<SuggestedTextField> createState() => _SuggestedTextFieldState();
}

class _SuggestedTextFieldState extends State<SuggestedTextField> {
  final _focus = FocusNode();

  Pattern get _breaks => widget.separator == '\n' ? '\n' : RegExp(r'[,\n]');

  List<String> _entries(String text) => [
    for (final part in text.split(_breaks))
      if (part.trim().isNotEmpty) suggestionKey(part),
  ];

  bool _written(String suggestion, List<String> entries) {
    final key = suggestionKey(suggestion);
    return entries.any(
      (e) =>
          e == key ||
          ((widget.fillIn || widget.followOns.isNotEmpty) &&
              e.startsWith('$key ')),
    );
  }

  /// What is being typed after the last separator.
  String _typing(String text) => suggestionKey(text.split(_breaks).last);

  List<String> _matches(String text) {
    final typing = _typing(text);
    if (widget.fillIn || typing.length < 2) return const [];
    final entries = _entries(text);
    return [
      for (final s in widget.suggestions)
        if (!_written(s, entries) &&
            (suggestionKey(s).startsWith(typing) ||
                suggestionKey(s).contains(' $typing')))
          s,
    ];
  }

  void _write(String text, {bool focus = false}) {
    widget.controller.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    if (focus) _focus.requestFocus();
  }

  void _add(Iterable<String> values) {
    var text = widget.controller.text.trimRight();
    for (final value in values) {
      if (text.isNotEmpty) {
        text =
            text.endsWith(widget.separator.trim()) && widget.separator != '\n'
            ? '$text '
            : '$text${widget.separator}';
      }
      text = '$text$value';
    }
    _write(widget.fillIn ? '$text ' : text, focus: widget.fillIn);
  }

  void _complete(String value) {
    final text = widget.controller.text;
    final start = text.lastIndexOf(_breaks) + 1;
    final gap = start > 0 && text[start - 1] != '\n' ? ' ' : '';
    _write('${text.substring(0, start)}$gap$value');
  }

  Future<void> _more() async {
    final entries = _entries(widget.controller.text);
    final chosen = await showDialog<List<String>>(
      context: context,
      builder: (_) => _PickManyDialog(
        title: widget.label,
        options: [
          for (final s in widget.suggestions)
            if (!_written(s, entries)) s,
        ],
      ),
    );
    if (chosen != null && chosen.isNotEmpty && mounted) _add(chosen);
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.fillIn
        ? widget.suggestions.length
        : AdaptiveTheme.isCompact(context)
        ? 4
        : 8;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          controller: widget.controller,
          focusNode: _focus,
          decoration: InputDecoration(
            labelText: widget.label,
            helperText: widget.helperText,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            alignLabelWithHint: widget.maxLines > 1,
          ),
          minLines: widget.maxLines > 1 ? math.min(2, widget.maxLines) : null,
          maxLines: widget.maxLines,
        ),
        const SizedBox(height: AppSpacing.sm),
        ValueListenableBuilder(
          valueListenable: widget.controller,
          builder: (context, value, _) {
            final text = value.text;
            final entries = _entries(text);
            final matches = _matches(text);
            final last = _typing(text);
            final follow =
                matches.isEmpty &&
                    widget.suggestions.any((s) => suggestionKey(s) == last)
                ? widget.followOns
                : const <String>[];
            final next = matches.isNotEmpty
                ? matches
                : [
                    for (final s in widget.suggestions)
                      if (!_written(s, entries)) s,
                  ];
            return Wrap(
              spacing: AppSpacing.sm,
              children: [
                for (final f in follow.take(4))
                  ActionChip(
                    label: Text(f),
                    onPressed: () => _write('${text.trimRight()} $f'),
                  ),
                for (final s in next.take(count))
                  ActionChip(
                    avatar: const Icon(Icons.add),
                    label: Text(s),
                    onPressed: () => matches.isEmpty ? _add([s]) : _complete(s),
                  ),
                if (!widget.fillIn)
                  ActionChip(
                    avatar: const Icon(Icons.checklist),
                    label: Text(context.tr('consult', 'chooseFromList')),
                    tooltip:
                        '${context.tr('consult', 'chooseFromList')}: '
                        '${widget.label}',
                    onPressed: _more,
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _PickManyDialog extends StatefulWidget {
  const _PickManyDialog({required this.title, required this.options});
  final String title;
  final List<String> options;
  @override
  State<_PickManyDialog> createState() => _PickManyDialogState();
}

class _PickManyDialogState extends State<_PickManyDialog> {
  final _chosen = <String>[];
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final o in widget.options)
        if (suggestionKey(o).contains(suggestionKey(_search))) o,
    ];
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 480,
        height: 460,
        child: Column(
          children: [
            TextField(
              decoration: InputDecoration(
                labelText: context.tr('consult', 'searchList'),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _search = v),
            ),
            const SizedBox(height: AppSpacing.sm),
            Expanded(
              child: shown.isEmpty
                  ? Center(child: Text(context.tr('consult', 'notInList')))
                  : ListView(
                      children: [
                        for (final o in shown)
                          CheckboxListTile(
                            title: Text(o),
                            value: _chosen.contains(o),
                            controlAffinity: ListTileControlAffinity.leading,
                            onChanged: (on) => setState(
                              () => on == true
                                  ? _chosen.add(o)
                                  : _chosen.remove(o),
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(AppLocalizations.of(context)!.cancel),
        ),
        FilledButton(
          onPressed: _chosen.isEmpty
              ? null
              : () => Navigator.pop(context, _chosen),
          child: Text(context.tr('consult', 'addChosen')),
        ),
      ],
    );
  }
}

/// One line that opens a list on focus and still takes any typed text.
class PickOrTypeField<T extends Object> extends StatefulWidget {
  const PickOrTypeField({
    super.key,
    required this.controller,
    required this.label,
    required this.options,
    required this.textOf,
    this.detailOf,
    this.onPicked,
    this.onTyped,
    this.helperText,
  });

  final TextEditingController controller;
  final String label;
  final List<T> options;
  final String Function(T) textOf;
  final String Function(T)? detailOf;
  final ValueChanged<T>? onPicked;
  final ValueChanged<String>? onTyped;
  final String? helperText;

  @override
  State<PickOrTypeField<T>> createState() => _PickOrTypeFieldState<T>();
}

class _PickOrTypeFieldState<T extends Object>
    extends State<PickOrTypeField<T>> {
  final _focus = FocusNode();

  /// Enter takes an option only after the arrow keys moved through the list,
  /// so a typed dose is never replaced by one that looks like it.
  bool _browsing = false;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!_browsing &&
        event is KeyDownEvent &&
        (event.logicalKey == LogicalKeyboardKey.arrowDown ||
            event.logicalKey == LogicalKeyboardKey.arrowUp)) {
      setState(() => _browsing = true);
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => RawAutocomplete<T>(
      textEditingController: widget.controller,
      focusNode: _focus,
      displayStringForOption: widget.textOf,
      optionsBuilder: (value) {
        final query = suggestionKey(value.text);
        final chosen = widget.options.any(
          (o) => suggestionKey(widget.textOf(o)) == query,
        );
        return widget.options
            .where(
              (o) =>
                  query.isEmpty ||
                  chosen ||
                  suggestionKey(widget.textOf(o)).contains(query),
            )
            .take(12);
      },
      onSelected: (option) {
        _browsing = false;
        widget.onPicked?.call(option);
        // The list has done its job; on a phone this also frees the screen.
        _focus.unfocus();
      },
      fieldViewBuilder: (context, controller, focus, onSubmitted) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: TextFormField(
          controller: controller,
          focusNode: focus,
          onChanged: (value) {
            _browsing = false;
            widget.onTyped?.call(value);
          },
          onFieldSubmitted: (_) {
            if (_browsing) onSubmitted();
          },
          decoration: InputDecoration(
            labelText: widget.label,
            helperText: widget.helperText,
            helperMaxLines: 2,
            suffixIcon: const ExcludeSemantics(
              child: Icon(Icons.arrow_drop_down),
            ),
          ),
        ),
      ),
      optionsViewBuilder: (context, onSelected, options) => Align(
        alignment: AlignmentDirectional.topStart,
        child: Material(
          elevation: 6,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: 280,
              maxWidth: constraints.maxWidth,
            ),
            child: ListView(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              children: [
                for (final (index, option) in options.indexed)
                  Builder(
                    builder: (context) {
                      final marked =
                          _browsing &&
                          AutocompleteHighlightedOption.of(context) == index;
                      if (marked) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (context.mounted) {
                            Scrollable.ensureVisible(context, alignment: .5);
                          }
                        });
                      }
                      final detail = widget.detailOf?.call(option) ?? '';
                      return ListTile(
                        dense: true,
                        selected: marked,
                        selectedTileColor: AppColors.soft,
                        title: Text(widget.textOf(option)),
                        subtitle: detail.isEmpty ? null : Text(detail),
                        onTap: () => onSelected(option),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
