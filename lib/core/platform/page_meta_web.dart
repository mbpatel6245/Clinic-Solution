import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('uviloSetPageMeta')
external void _uviloSetPageMeta(JSObject meta);

/// Web: hands the page's metadata to `uviloSetPageMeta` in web/marketing.js.
void applyPageMeta({
  required String title,
  String? description,
  String? canonicalPath,
  Map<String, Object?>? structuredData,
  bool indexable = false,
}) {
  if (!globalContext.has('uviloSetPageMeta')) return;
  final meta =
      <String, Object?>{
            'title': title,
            'description': description,
            'canonicalPath': canonicalPath,
            'structuredData': structuredData == null
                ? null
                : jsonEncode(structuredData),
            'indexable': indexable,
          }.jsify()!
          as JSObject;
  try {
    _uviloSetPageMeta(meta);
  } catch (_) {
    // Metadata is a nicety; never let it break the page.
  }
}
