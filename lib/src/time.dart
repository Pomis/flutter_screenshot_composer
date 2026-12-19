import 'package:flutter/widgets.dart';

/// Something in an app that draws by time, such as a looping animation,
/// and can be held at one moment of it.
///
/// The app declares its timepieces once, in [ScreenshotComposer.timepieces]. A
/// person double-clicks a piece in the studio and drags to pick the
/// moment; the layout file keeps it as `"time": 0.42`, and both hosts hold
/// every timepiece inside that piece at that moment.
abstract class Timepiece {
  const Timepiece();

  /// Whether [element] is one of this timepiece's widgets.
  bool matches(Element element);

  /// Where [element] stands now, 0 to 1 of its loop.
  double read(Element element);

  /// Holds [element] at [time], 0 to 1 of its loop. Called after every
  /// frame while a time is set, so it must do nothing when [element] is
  /// already there: a repaint each frame would keep the shot from ever
  /// standing still.
  void write(Element element, double time);
}

/// A timepiece for a stateful widget [W] whose state can be read and set.
///
/// ```dart
/// WidgetTimepiece<LoopingScene>(
///   readState: (state) => (state as LoopingSceneState).progress,
///   writeState: (state, time) => (state as LoopingSceneState).holdAt(time),
/// )
/// ```
class WidgetTimepiece<W extends StatefulWidget> extends Timepiece {
  const WidgetTimepiece({required this.readState, required this.writeState});

  final double Function(State<W> state) readState;
  final void Function(State<W> state, double time) writeState;

  @override
  bool matches(Element element) =>
      element is StatefulElement && element.widget is W;

  @override
  double read(Element element) =>
      readState((element as StatefulElement).state as State<W>);

  @override
  void write(Element element, double time) =>
      writeState((element as StatefulElement).state as State<W>, time);
}

/// The timepieces under [root], [root] included, in tree order.
List<(Timepiece, Element)> timepiecesUnder(
  Element root,
  List<Timepiece> timepieces,
) {
  if (timepieces.isEmpty) return const [];
  final found = <(Timepiece, Element)>[];
  void visit(Element element) {
    for (final timepiece in timepieces) {
      if (timepiece.matches(element)) {
        found.add((timepiece, element));
        break;
      }
    }
    element.visitChildren(visit);
  }

  visit(root);
  return found;
}

/// Holds every timepiece under [root] at [time]. Returns how many there
/// were.
int holdTime(Element root, List<Timepiece> timepieces, double time) {
  final found = timepiecesUnder(root, timepieces);
  for (final (timepiece, element) in found) {
    timepiece.write(element, time.clamp(0.0, 1.0));
  }
  return found.length;
}
