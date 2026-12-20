/// The in-app call on Android and iOS; a stub on web, where the 100ms
/// library cannot be compiled.
library;

export 'video_call_stub.dart' if (dart.library.io) 'video_call_native.dart';
