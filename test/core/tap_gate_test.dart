import 'package:clinic_solution/core/platform/tap_gate.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a second tap waits until the first one is on screen', () {
    final gate = TapGate();
    expect(gate.accepts(const PointerDownEvent(pointer: 1)), isTrue);
    expect(gate.accepts(const PointerUpEvent(pointer: 1)), isTrue);
    expect(gate.isBehind, isFalse);
    gate.screenChanged();
    expect(gate.isBehind, isTrue);
    // The whole second tap is dropped, also when its end comes after a frame.
    expect(gate.accepts(const PointerDownEvent(pointer: 2)), isFalse);
    gate.frameDrawn();
    expect(gate.accepts(const PointerMoveEvent(pointer: 2)), isFalse);
    expect(gate.accepts(const PointerUpEvent(pointer: 2)), isFalse);
    expect(gate.accepts(const PointerDownEvent(pointer: 3)), isTrue);
    expect(gate.accepts(const PointerUpEvent(pointer: 3)), isTrue);
  });

  test('fingers already down and hovering keep working', () {
    final gate = TapGate()..accepts(const PointerDownEvent(pointer: 1));
    gate.screenChanged();
    expect(gate.accepts(const PointerMoveEvent(pointer: 1)), isTrue);
    expect(gate.accepts(const PointerHoverEvent()), isTrue);
    expect(gate.accepts(const PointerScrollEvent()), isTrue);
    expect(gate.accepts(const PointerUpEvent(pointer: 1)), isTrue);
  });
}
