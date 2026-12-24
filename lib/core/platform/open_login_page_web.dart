import 'dart:js_interop';

@JS('location.replace')
external void _replace(String url);

/// Loads the sign-in page afresh, so nothing of the last session is left in
/// memory and Firestore lets go of its saved data.
void openLoginPage() => _replace('login');
