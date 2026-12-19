import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'pick.dart';
import 'scope.dart';

/// Drives the app inside a [DeviceScreen] before the frame is taken:
/// "tap the second answer, wait for the card to turn".
///
/// It works the same on both hosts. Touches go straight to the screen's
/// own widgets, so the board's zoom and the studio's controls never get
/// in the way.
abstract class ShotActor {
  ShotActor(this.controller);

  final ShotController controller;

  /// Shared by every actor: the studio plays many shots at once through
  /// one gesture arena, and two touches with the same pointer number tangle
  /// there (a flood of arena assertions, then a lagging board).
  static int _pointer = 9000;

  /// Lets [duration] pass, drawing frames.
  Future<void> wait(Duration duration);

  /// Runs real asynchronous work (file or database access).
  Future<R> runAsync<R>(Future<R> Function() work);

  /// Where the widgets [pick] finds are, in screen points. Empty when it
  /// finds none.
  List<Rect> rects(Pick pick, {String screen = 'phone'}) =>
      controller.screens[screen]?.rectsOf(pick) ?? const [];

  /// Whether [pick] finds a widget that is on screen now.
  bool sees(Pick pick, {String screen = 'phone'}) =>
      rects(pick, screen: screen).isNotEmpty;

  /// Waits until [pick] is on screen and has stopped moving. Returns false,
  /// with a warning, when [timeout] passes first.
  Future<bool> waitFor(
    Pick pick, {
    String screen = 'phone',
    Duration timeout = const Duration(seconds: 5),
  }) async {
    const step = Duration(milliseconds: 100);
    Rect? last;
    for (var waited = Duration.zero; waited < timeout; waited += step) {
      final found = rects(pick, screen: screen);
      final now = found.isEmpty ? null : found.first;
      if (now != null && now == last) return true;
      last = now;
      await wait(step);
    }
    controller.warn(
      'Actor: ${pick.description} did not appear on screen "$screen" '
      'within ${timeout.inMilliseconds} ms.',
    );
    return false;
  }

  /// Taps the centre of the widget [pick] finds.
  Future<void> tap(Pick pick, {String screen = 'phone'}) async {
    final point = _centreOf(pick, screen);
    if (point == null) return;
    await tapAt(point, screen: screen);
  }

  /// Taps [point], in screen points. For things that are painted and have
  /// no widget of their own.
  Future<void> tapAt(Offset point, {String screen = 'phone'}) async {
    final pointer = _pointer++;
    _send(screen, PointerDownEvent(pointer: pointer, position: point));
    await wait(const Duration(milliseconds: 60));
    _send(screen, PointerUpEvent(pointer: pointer, position: point));
    await wait(const Duration(milliseconds: 60));
  }

  /// Drags from the centre of [pick] by [offset] screen points.
  Future<void> drag(Pick pick, Offset offset, {String screen = 'phone'}) async {
    final start = _centreOf(pick, screen);
    if (start == null) return;
    await dragFrom(start, offset, screen: screen);
  }

  /// Drags from [start] by [offset], both in screen points.
  Future<void> dragFrom(
    Offset start,
    Offset offset, {
    String screen = 'phone',
  }) async {
    final pointer = _pointer++;
    _send(screen, PointerDownEvent(pointer: pointer, position: start));
    const steps = 8;
    for (var i = 1; i <= steps; i++) {
      await wait(const Duration(milliseconds: 16));
      _send(
        screen,
        PointerMoveEvent(
          pointer: pointer,
          position: start + offset * (i / steps),
          delta: offset / steps.toDouble(),
        ),
      );
    }
    _send(screen, PointerUpEvent(pointer: pointer, position: start + offset));
    await wait(const Duration(milliseconds: 60));
  }

  /// Types [text] into the text field [pick] finds (the field itself or a
  /// widget round it), as a keyboard would: the field's listeners run and
  /// the app answers as it does on a phone.
  Future<void> enterText(
    Pick pick,
    String text, {
    String screen = 'phone',
  }) async {
    final matches = controller.screens[screen]?.matchesOf(pick) ?? const [];
    EditableTextState? field;
    void find(Element element) {
      if (field != null) return;
      if (element is StatefulElement && element.state is EditableTextState) {
        field = element.state as EditableTextState;
        return;
      }
      element.visitChildElements(find);
    }

    for (final (element, _) in matches) {
      find(element);
    }
    if (field == null) {
      controller.warn(
        'Actor: ${pick.description} found no text field on screen "$screen".',
      );
      return;
    }
    field!.userUpdateTextEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      ),
      SelectionChangedCause.keyboard,
    );
    await wait(const Duration(milliseconds: 60));
  }

  Offset? _centreOf(Pick pick, String screen) {
    final state = controller.screens[screen];
    if (state == null) {
      controller.warn('Actor: no DeviceScreen with id "$screen".');
      return null;
    }
    final rects = state.rectsOf(pick);
    if (rects.isEmpty) {
      controller.warn(
        'Actor: ${pick.description} matched nothing on screen "$screen".',
      );
      return null;
    }
    return rects.first.center;
  }

  final Map<int, HitTestResult> _hits = {};

  /// Sends [event], whose position is in screen points, to the widgets of
  /// the device screen under that point.
  void _send(String screen, PointerEvent event) {
    final box = controller.screens[screen]?.contentBox;
    if (box == null) return;
    final binding = GestureBinding.instance;
    HitTestResult? hits;
    if (event is PointerDownEvent) {
      final result = BoxHitTestResult();
      box.hitTest(result, position: event.position);
      result.add(HitTestEntry(binding));
      hits = _hits[event.pointer] = result;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      hits = _hits.remove(event.pointer);
    } else {
      hits = _hits[event.pointer];
    }
    if (hits == null) return;
    binding.dispatchEvent(event, hits);
  }
}
