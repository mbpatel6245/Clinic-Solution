import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../core/platform/page_meta.dart';

/// Search titles and descriptions of the public pages. Keep in step with
/// PAGES in tool/seo/build_pages.cjs, which writes the same text into the
/// HTML each page is served with before the app starts.
const Map<String, PageMeta> publicPageMeta = {
  '/about': PageMeta(
    title: 'About Uvilo and support | Orbyteza Tech LLP',
    description:
        'Uvilo is clinic management software made in India by Orbyteza Tech '
        'LLP. Product support, privacy grievance contact, supported devices '
        'and languages.',
    canonicalPath: '/about',
    indexable: true,
  ),
  '/contact': PageMeta(
    title: 'Contact Uvilo sales and support',
    description:
        'Talk to the Uvilo team about plans for your clinic, the Network plan, '
        'onboarding, moving existing patient records, or product support.',
    canonicalPath: '/contact',
    indexable: true,
  ),
  '/find': PageMeta(
    title: 'Find a doctor or clinic near you | Uvilo',
    description:
        'Search clinics and doctors that use Uvilo, see their timings and '
        'services, and book an appointment online.',
    canonicalPath: '/find',
    indexable: true,
  ),
  '/privacy': PageMeta(
    title: 'Privacy policy | Uvilo',
    description:
        'How Uvilo and Orbyteza Tech LLP collect, use, store and protect '
        'clinic and patient information, and how to exercise your privacy '
        'rights.',
    canonicalPath: '/privacy',
    indexable: true,
  ),
  '/terms': PageMeta(
    title: 'Terms of service | Uvilo',
    description:
        'The terms that apply when clinics, staff and patients use Uvilo '
        'clinic management software and the patient portal.',
    canonicalPath: '/terms',
    indexable: true,
  ),
  '/refunds': PageMeta(
    title: 'Cancellation and refund policy | Uvilo',
    description:
        'How Uvilo subscription plans renew, how to cancel, and when payments '
        'for Uvilo plans are refunded.',
    canonicalPath: '/refunds',
    indexable: true,
  ),
  '/delete-account': PageMeta(
    title: 'Delete your Uvilo account and data',
    description:
        'How patients and clinic staff can ask Uvilo to delete their account '
        'and personal data, and what is kept to meet legal record-keeping '
        'rules.',
    canonicalPath: '/delete-account',
    indexable: true,
  ),
};

const _appTitles = <String, String>{
  '/login': 'Sign in | Uvilo',
  '/staff': 'Staff sign in | Uvilo',
  '/tour': 'How Uvilo works | Uvilo',
  '/register': 'Create your clinic | Uvilo',
  '/forgot': 'Reset your password | Uvilo',
  '/home': 'Uvilo',
  '/account-security': 'Sign-in and security | Uvilo',
  '/invite': 'Clinic invitation | Uvilo',
  '/auth-action': 'Uvilo',
  '/session-expired': 'Signed out | Uvilo',
};

/// The metadata for the screen at [location] (a router path).
PageMeta pageMetaFor(String location) {
  final public = publicPageMeta[location];
  if (public != null) return public;
  if (location.startsWith('/c/')) {
    // The clinic page replaces this with the clinic's own details.
    return PageMeta(
      title: 'Clinic on Uvilo',
      // The booking form is part of the clinic's page for search engines.
      canonicalPath: location.replaceFirst(RegExp(r'/book$'), ''),
      indexable: true,
    );
  }
  return PageMeta(title: _appTitles[location] ?? 'Uvilo');
}

/// Whether [location] is a public page whose text search engines should read.
bool isPublicContentPage(String location) =>
    publicPageMeta.containsKey(location) || location.startsWith('/c/');

/// Sets the web page's title, description and canonical address for the
/// screen it wraps. It also turns on Flutter's accessibility tree, which puts
/// the page's text in the HTML for screen readers and search engines (Flutter
/// otherwise only paints it until someone finds its hidden "Enable
/// accessibility" button). Does nothing to native apps.
class PageMetaScope extends StatefulWidget {
  const PageMetaScope({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  @override
  State<PageMetaScope> createState() => _PageMetaScopeState();
}

class _PageMetaScopeState extends State<PageMetaScope> {
  SemanticsHandle? _semantics;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _semantics = SemanticsBinding.instance.ensureSemantics();
    }
  }

  @override
  void dispose() {
    _semantics?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      // Depend on the locale: MaterialApp resets the title when it changes.
      Localizations.maybeLocaleOf(context);
      final meta = pageMetaFor(widget.location);
      // After the frame, so this wins over MaterialApp's own title.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_overridden) applyPageMeta(meta);
      });
    }
    return _PageMetaOverride(state: this, child: widget.child);
  }

  /// Set once a page supplies richer metadata (a clinic's own name).
  bool _overridden = false;
}

class _PageMetaOverride extends InheritedWidget {
  const _PageMetaOverride({required this.state, required super.child});
  final _PageMetaScopeState state;
  @override
  bool updateShouldNotify(_PageMetaOverride oldWidget) => false;
}

/// Lets a page replace its route's default metadata with its own, such as a
/// clinic page naming the clinic once it has loaded.
void overridePageMeta(BuildContext context, PageMeta meta) {
  if (!kIsWeb) return;
  final scope = context
      .getInheritedWidgetOfExactType<_PageMetaOverride>()
      ?.state;
  scope?._overridden = true;
  WidgetsBinding.instance.addPostFrameCallback((_) => applyPageMeta(meta));
}
