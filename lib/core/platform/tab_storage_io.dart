final _values = <String, String>{};

/// Text kept until the app closes. In a browser it belongs to one tab, so it
/// survives a reload and is gone once the tab is closed.
String? readTabValue(String key) => _values[key];

/// Saves [value], or removes it when null.
void writeTabValue(String key, String? value) =>
    value == null ? _values.remove(key) : _values[key] = value;
