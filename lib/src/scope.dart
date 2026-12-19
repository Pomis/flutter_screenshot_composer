import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'device.dart';
import 'layout.dart';
import 'model.dart';
import 'cards.dart';
import 'components.dart';
import 'time.dart';

/// Fires after every frame the shot draws. Pieces that depend on where
/// another widget ended up (a [Lift]) listen here and catch up one frame
/// later.
class FrameSignal extends ChangeNotifier {
  void fire() => notifyListeners();
}

/// Everything one mounted shot shares between its pieces and its host.
class ShotController {
  ShotController({
    required this.shot,
    required this.env,
    ShotLayout? layout,
    this.timepieces = const [],
    this.componentRule = const CardRule(),
    this.backdrop = Backdrop.plain,
  }) : layout = layout ?? ShotLayout();

  final Shot<Object?> shot;
  final ComposerEnv env;
  final ShotLayout layout;

  /// From [ScreenshotComposer.timepieces]. The studio replaces it on hot
  /// reload.
  List<Timepiece> timepieces;

  /// From [ScreenshotComposer.components].
  ComponentRule componentRule;

  /// The background the shot is drawn on. See [Backdrop.of]. The studio's
  /// picker changes it, then builds the shot's [ShotView] again.
  Backdrop backdrop;

  /// Where each piece's own content lives in the element tree: a lift's
  /// picked widget, a piece's child. Time is held under it.
  final Map<String, Element> pieceRoots = {};

  /// The widgets the shot's own lifts took, by lift id. A component never
  /// lifts one of these a second time.
  final Map<String, Element> lifted = {};

  /// The timepieces inside piece [id].
  List<(Timepiece, Element)> timepiecesOf(String id) {
    final root = pieceRoots[id];
    if (root == null || !root.mounted) return const [];
    return timepiecesUnder(root, timepieces);
  }

  /// Holds the timepieces under [root] at the time piece [id] has in the
  /// layout file, if it has one.
  void holdTimeOf(String id, Element root) {
    pieceRoots[id] = root;
    final time = layout.of(id).time;
    if (time != null) holdTime(root, timepieces, time);
  }

  /// On the artboard's repaint boundary: the picture that gets exported.
  final GlobalKey artboardKey = GlobalKey(debugLabel: 'artboard');

  final Map<String, DeviceScreenState> screens = {};
  final FrameSignal frame = FrameSignal();

  /// Fires when a device screen takes a new picture of its app, which
  /// lifts draw from.
  final FrameSignal screenPictures = FrameSignal();

  /// Things an agent should fix: a pick that found nothing, an unknown
  /// screen id. Printed by the render command and shown in the studio.
  final ValueNotifier<Set<String>> warnings = ValueNotifier(const {});

  /// Set by the studio while a piece is selected.
  final ValueNotifier<String?> selectedPiece = ValueNotifier(null);

  RenderRepaintBoundary? get artboardBoundary =>
      artboardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;

  void warn(String message) {
    if (warnings.value.contains(message)) return;
    warnings.value = {...warnings.value, message};
  }

  void clearWarning(String message) {
    if (!warnings.value.contains(message)) return;
    warnings.value = {...warnings.value}..remove(message);
  }

  /// Retakes every screen snapshot now. The render command calls this just
  /// before it saves the picture.
  void refreshSnapshots() {
    for (final screen in screens.values) {
      screen.refreshSnapshot(force: true);
    }
  }

  void dispose() {
    frame.dispose();
    screenPictures.dispose();
    warnings.dispose();
    selectedPiece.dispose();
    layout.dispose();
  }
}

class ShotScope extends InheritedWidget {
  const ShotScope({
    super.key,
    required this.controller,
    required this.backdrop,
    required super.child,
  });

  final ShotController controller;

  /// The controller's backdrop when this scope was built.
  final Backdrop backdrop;

  static ShotController of(BuildContext context) => _of(context).controller;

  /// The backdrop in force, and a rebuild of [context] when it changes.
  static Backdrop backdropOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<ShotScope>();
    assert(scope != null, 'No shot above this widget. Build it inside a Shot.');
    return scope!.backdrop;
  }

  static ShotScope _of(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<ShotScope>();
    assert(scope != null, 'No shot above this widget. Build it inside a Shot.');
    return scope!;
  }

  @override
  bool updateShouldNotify(ShotScope oldWidget) =>
      oldWidget.controller != controller || oldWidget.backdrop != backdrop;
}

/// Mounts one shot's artboard at its exact pixel size.
///
/// Both hosts use this: the studio puts it on the board, the render command
/// puts it alone in the test view. [frozen] stops the shot's animations.
class ShotView extends StatefulWidget {
  const ShotView({
    super.key,
    required this.controller,
    required this.data,
    this.frozen = false,
  });

  final ShotController controller;
  final Object? data;
  final bool frozen;

  @override
  State<ShotView> createState() => _ShotViewState();
}

class _ShotViewState extends State<ShotView> {
  bool _armed = false;

  @override
  void initState() {
    super.initState();
    widget.controller.layout.addListener(_onLayout);
    _arm();
  }

  @override
  void didUpdateWidget(ShotView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.layout.removeListener(_onLayout);
      widget.controller.layout.addListener(_onLayout);
    }
  }

  @override
  void dispose() {
    widget.controller.layout.removeListener(_onLayout);
    super.dispose();
  }

  void _onLayout() => setState(() {});

  /// A post-frame callback fires once, so it re-arms itself. It never asks
  /// for a frame: a still shot stays still.
  void _arm() {
    if (_armed) return;
    _armed = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _armed = false;
      if (!mounted) return;
      widget.controller.frame.fire();
      _arm();
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.controller.shot.size.size;
    return SizedBox.fromSize(
      size: size,
      child: RepaintBoundary(
        key: widget.controller.artboardKey,
        child: ClipRect(
          child: ShotScope(
            controller: widget.controller,
            backdrop: widget.controller.backdrop,
            child: _LayoutVersion(
              deltas: widget.controller.layout.deltas,
              child: TickerMode(
                enabled: !widget.frozen,
                child: Builder(
                  builder: (context) =>
                      widget.controller.shot.runBuild(context, widget.data),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Rebuilds a piece when its own entry in the layout file changes.
class _LayoutVersion extends InheritedModel<String> {
  const _LayoutVersion({required this.deltas, required super.child});

  final Map<String, PieceDelta> deltas;

  @override
  bool updateShouldNotify(_LayoutVersion oldWidget) =>
      !identical(oldWidget.deltas, deltas);

  @override
  bool updateShouldNotifyDependent(
    _LayoutVersion oldWidget,
    Set<String> dependencies,
  ) => dependencies.any((id) => oldWidget.deltas[id] != deltas[id]);
}

/// The hand adjustment of piece [id], and a rebuild when it changes.
PieceDelta layoutDeltaOf(BuildContext context, String id) {
  final model = InheritedModel.inheritFrom<_LayoutVersion>(context, aspect: id);
  return model?.deltas[id] ?? PieceDelta.none;
}
