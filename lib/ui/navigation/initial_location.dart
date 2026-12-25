/// Native applications start on login, or on the guide the first time a phone
/// opens the app. Web startup honors the URL selected
/// before Flutter was loaded by the public marketing page.
String initialClinicLocation({
  required bool web,
  required Uri uri,
  bool showTour = false,
}) {
  if (!web) return showTour ? '/tour' : '/login';
  // Firebase email links (custom action URL) arrive as ?mode=...&oobCode=...
  final code = uri.queryParameters['oobCode'];
  if (uri.queryParameters.containsKey('mode') && code != null) {
    return Uri(
      path: '/auth-action',
      queryParameters: {'mode': uri.queryParameters['mode'], 'oobCode': code},
    ).toString();
  }
  if (uri.fragment.startsWith('/') && !uri.fragment.startsWith('//')) {
    return uri.fragment;
  }
  if (uri.path == '/' || uri.path.isEmpty || uri.path.endsWith('/index.html')) {
    return '/login';
  }
  return Uri(path: uri.path, query: uri.hasQuery ? uri.query : null).toString();
}

/// The address the browser opened, read before any widget runs. The
/// start-up screen is a plain MaterialApp that rewrites the address bar to
/// "/", so reading [Uri.base] later would lose the page that was asked for.
final Uri launchUri = Uri.base;
