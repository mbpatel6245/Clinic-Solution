import 'page_meta_io.dart'
    if (dart.library.js_interop) 'page_meta_web.dart'
    as impl;

/// What search engines and link previews read about the page on screen.
///
/// The website serves one Flutter shell for every address, so each page sets
/// its own browser title, description, canonical address and structured data
/// here once it is shown. On the web this updates the document head through
/// `uviloSetPageMeta` in web/marketing.js; on other platforms it does nothing.
class PageMeta {
  const PageMeta({
    required this.title,
    this.description,
    this.canonicalPath,
    this.structuredData,
    this.indexable = false,
  });

  /// Browser tab title, such as "Privacy policy | Uvilo".
  final String title;

  /// Search result snippet. Left unchanged when null.
  final String? description;

  /// Path of this page's one public address, such as "/privacy". Null removes
  /// the canonical link (private screens have none).
  final String? canonicalPath;

  /// schema.org JSON-LD for this page, or null for none.
  final Map<String, Object?>? structuredData;

  /// Whether search engines may list this page.
  final bool indexable;
}

/// Writes [meta] into the web page's head. No-op outside the web.
void applyPageMeta(PageMeta meta) => impl.applyPageMeta(
  title: meta.title,
  description: meta.description,
  canonicalPath: meta.canonicalPath,
  structuredData: meta.structuredData,
  indexable: meta.indexable,
);
