import 'package:clinic_solution/core/store/store.dart';
import 'package:clinic_solution/core/auth/clinic_auth.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../core/auth/app_role.dart';
import '../../../../data/datasources/notification_template.dart';
import '../../../../services/session_controller.dart';
import '../../../../l10n/app_languages.dart';
import '../../../../l10n/ui_text.dart';

class NotificationTemplatesScreen extends StatefulWidget {
  const NotificationTemplatesScreen({super.key});
  @override
  State<NotificationTemplatesScreen> createState() =>
      _NotificationTemplatesScreenState();
}

class _NotificationTemplatesScreenState
    extends State<NotificationTemplatesScreen> {
  final _catalog = NotificationTemplateDefinition.load();
  final _templates = ClinicStore.instance
      .collection('notification_templates')
      .snapshots();
  String _locale = 'en';

  @override
  Widget build(BuildContext context) {
    if (context.watch<SessionController>().role != AppRole.platformOwner) {
      return Scaffold(
        body: Center(
          child: Text(context.tr('admin', 'productOwnerAccessIsRequired')),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('admin', 'smsEmailTemplates'))),
      body: FutureBuilder<List<NotificationTemplateDefinition>>(
        future: _catalog,
        builder: (context, catalog) {
          if (catalog.hasError) {
            return Center(
              child: Text(context.tr('admin', 'unableToLoadTheTemplate')),
            );
          }
          if (!catalog.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _templates,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Text(
                    context.tr('admin', 'unableToReadTemplatesCheck'),
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final saved = {
                for (final doc in snapshot.data!.docs) doc.id: doc.data(),
              };
              return ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    context.tr('admin', 'messageLibrary'),
                    style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Text(context.tr('admin', 'editTheMessagesSentBy')),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: _locale,
                    decoration: InputDecoration(
                      labelText: context.tr('admin', 'messageLanguage'),
                    ),
                    items: [
                      for (final language in AppLanguages.all)
                        DropdownMenuItem(
                          value: language.code,
                          child: Text(language.nativeName),
                        ),
                    ],
                    onChanged: (value) => setState(() => _locale = value!),
                  ),
                  const SizedBox(height: 12),
                  Text(context.tr('admin', 'translationFallbackHint')),
                  const SizedBox(height: 20),
                  for (final item in catalog.data!.where(
                    (item) => !_accountEmails.contains(item.id),
                  ))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.category,
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                              Text(
                                item.label,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 12,
                                runSpacing: 8,
                                children: [
                                  for (final channel in ['sms', 'email'])
                                    OutlinedButton.icon(
                                      icon: Icon(
                                        channel == 'sms'
                                            ? Icons.sms_outlined
                                            : Icons.mail_outline,
                                      ),
                                      label: Text(
                                        '${channel.toUpperCase()} · ${saved['${item.id}_${channel}_$_locale']?['enabled'] == false ? context.tr('admin', 'off') : context.tr('admin', 'edit')}',
                                      ),
                                      onPressed: () async {
                                        final key =
                                            '${item.id}_${channel}_$_locale';
                                        final english =
                                            saved['${item.id}_${channel}_en'];
                                        await showDialog<void>(
                                          context: context,
                                          barrierDismissible: false,
                                          builder: (_) => _TemplateEditor(
                                            definition: item,
                                            channel: channel,
                                            locale: _locale,
                                            original: saved[key],
                                            initial:
                                                saved[key] ??
                                                english ??
                                                item.defaults(channel, _locale),
                                          ),
                                        );
                                      },
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _TemplateEditor extends StatefulWidget {
  const _TemplateEditor({
    required this.definition,
    required this.channel,
    required this.locale,
    required this.original,
    required this.initial,
  });
  final NotificationTemplateDefinition definition;
  final String channel;
  final String locale;
  final Map<String, dynamic>? original;
  final Map<String, dynamic> initial;
  @override
  State<_TemplateEditor> createState() => _TemplateEditorState();
}

class _TemplateEditorState extends State<_TemplateEditor> {
  final _form = GlobalKey<FormState>();
  late final _subject = TextEditingController(
    text: widget.initial['subject'] as String? ?? '',
  );
  late final _body = TextEditingController(
    text: widget.initial['body'] as String? ?? '',
  );
  late final _msg91 = TextEditingController(
    text: widget.initial['msg91_template_id'] as String? ?? '',
  );
  late final _twilio = TextEditingController(
    text: widget.initial['twilio_template_id'] as String? ?? '',
  );
  late bool _enabled = widget.initial['enabled'] != false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in [_subject, _body, _msg91, _twilio]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final conflictMessage = context.tr(
      'admin',
      'anotherOwnerUpdatedThisTemplate',
    );
    try {
      final db = ClinicStore.instance;
      final ref = db
          .collection('notification_templates')
          .doc('${widget.definition.id}_${widget.channel}_${widget.locale}');
      await db.runTransaction((transaction) async {
        final latest = await transaction.get(ref);
        if (latest.exists != (widget.original != null) ||
            latest.data()?['revision'] != widget.original?['revision']) {
          throw StateError(conflictMessage);
        }
        final revision =
            ((latest.data()?['revision'] as num?)?.toInt() ?? 0) + 1;
        final data = {
          'event': widget.definition.id,
          'channel': widget.channel,
          'locale': widget.locale,
          'enabled': _enabled,
          'subject': widget.channel == 'email' ? _subject.text.trim() : '',
          'body': _body.text.trim(),
          'msg91_template_id': _msg91.text.trim(),
          'twilio_template_id': _twilio.text.trim(),
          'revision': revision,
          'updated_at': FieldValue.serverTimestamp(),
          'updated_by': ClinicAuth.instance.currentUser!.uid,
        };
        transaction.set(ref, data);
        transaction.set(ref.collection('history').doc('$revision'), data);
      });
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is StateError
              ? error.message.toString()
              : context.tr('admin', 'couldNotSaveCheckYour'),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: AlertDialog(
      title: Text(
        '${widget.definition.label} · ${widget.channel.toUpperCase()} · ${widget.locale.toUpperCase()}',
      ),
      content: SizedBox(
        width: 680,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.tr('admin', 'sendThisNotification')),
                  value: _enabled,
                  onChanged:
                      _saving ||
                          (_accountEmails.contains(widget.definition.id) &&
                              widget.channel == 'email')
                      ? null
                      : (value) => setState(() => _enabled = value),
                ),
                if (widget.channel == 'email') ...[
                  TextFormField(
                    controller: _subject,
                    maxLength: 200,
                    decoration: InputDecoration(
                      labelText: context.tr('admin', 'emailSubject'),
                    ),
                    onChanged: (_) => setState(() {}),
                    validator: (value) =>
                        RegExp(r'[\r\n]').hasMatch(value ?? '')
                        ? context.tr('admin', 'useASingleLineSubject')
                        : widget.definition.validateContent(value ?? ''),
                  ),
                  const SizedBox(height: 12),
                ],
                TextFormField(
                  controller: _body,
                  minLines: 5,
                  maxLines: 12,
                  maxLength: widget.channel == 'sms' ? 1600 : 10000,
                  decoration: InputDecoration(
                    labelText: context.tr('admin', 'message'),
                  ),
                  onChanged: (_) => setState(() {}),
                  validator: (value) => widget.definition.validateContent(
                    value ?? '',
                    body: true,
                  ),
                ),
                const SizedBox(height: 8),
                Text(context.tr('admin', 'insertAPlaceholderNamesAnd')),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final variable in widget.definition.variables)
                      ActionChip(
                        label: Text('{{$variable}}'),
                        onPressed: () {
                          final selection = _body.selection;
                          final start = selection.isValid
                              ? selection.start
                              : _body.text.length;
                          final end = selection.isValid ? selection.end : start;
                          final token = '{{$variable}}';
                          _body.value = TextEditingValue(
                            text: _body.text.replaceRange(start, end, token),
                            selection: TextSelection.collapsed(
                              offset: start + token.length,
                            ),
                          );
                          setState(() {});
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  context.tr('admin', 'previewSampleDetails'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                if (widget.channel == 'email')
                  Text(
                    templatePreview(_subject.text),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                SelectableText(templatePreview(_body.text)),
                const SizedBox(height: 20),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text(context.tr('admin', 'providerTemplateMapping')),
                  children: [
                    Text(
                      context.tr('admin', 'msg91RequiresAnApprovedProvider'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _msg91,
                      maxLength: 200,
                      decoration: InputDecoration(
                        labelText: context.tr(
                          'admin',
                          'msg91TemplateIdBlankGlobal',
                        ),
                      ),
                    ),
                  ],
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving
              ? null
              : () {
                  final defaults = widget.definition.defaults(
                    widget.channel,
                    widget.locale,
                  );
                  setState(() {
                    _body.text = defaults['body'] as String;
                    _subject.text = defaults['subject'] as String;
                  });
                },
          child: Text(context.tr('admin', 'loadDefaultText')),
        ),
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: Text(context.tr('admin', 'cancel')),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(
            _saving
                ? context.tr('admin', 'saving')
                : context.tr('admin', 'saveTemplate'),
          ),
        ),
      ],
    ),
  );
}

const _accountEmails = {'password_reset', 'email_verification'};
