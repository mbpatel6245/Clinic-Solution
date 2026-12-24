import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

/// Decides which taps to ignore while the screen is behind.
///
/// On a slow phone the second tap of a double tap can arrive before the first
/// one has been drawn. The button is then still on screen and runs again: a
/// record is saved twice, or closing a dialog also closes the page under it.
/// After a tap that changes the screen, new taps wait for the next frame.
class TapGate {
  final _ignored = <int>{};
  bool _behind = false;

  /// True until the last tap's result is on the screen.
  bool get isBehind => _behind;

  /// Whether [event] should reach the app.
  bool accepts(PointerEvent event) {
    if (event is PointerDownEvent && _behind) {
      _ignored.add(event.pointer);
      return false;
    }
    if (!_ignored.contains(event.pointer)) return true;
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _ignored.remove(event.pointer);
    }
    return false;
  }

  /// A tap was handled and the app now has something new to draw.
  void screenChanged() => _behind = true;

  /// The new screen is visible.
  void frameDrawn() => _behind = false;
}

/// The app's binding, with [TapGate] in front of every tap.
class ClinicWidgetsBinding extends WidgetsFlutterBinding {
  ClinicWidgetsBinding._();

  static ClinicWidgetsBinding? _instance;
  static ClinicWidgetsBinding ensureInitialized() =>
      _instance ??= ClinicWidgetsBinding._();

  final _gate = TapGate();

  @override
  void handlePointerEvent(PointerEvent event) {
    if (!_gate.accepts(event)) return;
    super.handlePointerEvent(event);
    if (event is PointerUpEvent) _waitForScreen();
  }

  /// Taps made with a screen reader or voice control arrive here instead.
  @override
  void performSemanticsAction(SemanticsActionEvent action) {
    final tap = action.type == SemanticsAction.tap;
    if (tap && _gate.isBehind) return;
    super.performSemanticsAction(action);
    if (tap) _waitForScreen();
  }

  void _waitForScreen() {
    if (!hasScheduledFrame) return;
    _gate.screenChanged();
    addPostFrameCallback((_) => _gate.frameDrawn());
  }
}
