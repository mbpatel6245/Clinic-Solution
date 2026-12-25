import 'dart:js_interop';

@JS('sessionStorage.getItem')
external String? _get(String key);

@JS('sessionStorage.setItem')
external void _set(String key, String value);

@JS('sessionStorage.removeItem')
external void _remove(String key);

/// Text kept for this browser tab: it survives a reload and is gone once the
/// tab is closed.
String? readTabValue(String key) {
  try {
    return _get(key);
  } catch (_) {
    return null; // The browser blocks storage.
  }
}

/// Saves [value], or removes it when null.
void writeTabValue(String key, String? value) {
  try {
    value == null ? _remove(key) : _set(key, value);
  } catch (_) {
    // The browser blocks storage: the page still works without it.
  }
}
