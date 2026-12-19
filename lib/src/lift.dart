import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'device.dart';
import 'pick.dart';
import 'piece.dart';
import 'scope.dart';

/// What stays on the device where the lifted widget was.
@immutable
class LiftLeave {
  /// The widget is gone and the page shows through where it was, as if it
  /// had never been there. The default.
  const LiftLeave.background({this.grow = 2})
    : color = null,
      border = null,
      background = true;

  /// The widget stays where it is; the lift is a second copy.
  const LiftLeave.copy()
    : color = null,
      border = null,
      grow = 0,
      background = false;

  /// An empty slot in [color] takes its place.
  const LiftLeave.slot({
    Color this.color = const Color(0xFF050608),
    this.border,
    this.grow = 0,
  }) : background = false;

  final Color? color;
  final Color? border;
  final bool background;

  /// Makes the slot larger than the widget, in screen points.
  final double grow;
}

/// What a [LiftSurface] gets to draw with.
class LiftContent {
  const LiftContent({
    required this.size,
    required this.corners,
    required Widget Function(BlendMode blend) body,
  }) : _body = body;

  /// The lifted widget's size in screen points. The surface is laid out
  /// at this size and scaled up with the device.
  final Size size;

  /// The lifted widget's corners in screen points.
  final BorderRadius corners;

  final Widget Function(BlendMode blend) _body;

  /// The lifted widget itself. [blend] decides how it mixes with what the
  /// surface drew under it: `srcOver` keeps it solid, `screen` keeps only
  /// its light parts, which turns a dark card into ink on glass.
  Widget body({BlendMode blend = BlendMode.srcOver}) => _body(blend);
}

/// Draws a lifted widget: what is behind it, around it and over it.
///
/// This is the extension point for an app's own look. Units are screen
/// points; the result is scaled with the device and the lift.
abstract class LiftSurface {
  const LiftSurface();

  Widget build(BuildContext context, LiftContent content);
}

/// The widget as it looks in the app, with an optional edge and shadow.
class PlainSurface extends LiftSurface {
  const PlainSurface({this.border, this.shadows = const []});

  final BorderSide? border;
  final List<BoxShadow> shadows;

  @override
  Widget build(BuildContext context, LiftContent content) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: content.corners,
        boxShadow: shadows,
      ),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: content.corners,
          border: switch (border) {
            final BorderSide side => Border.fromBorderSide(side),
            null => null,
          },
        ),
        child: ClipRRect(borderRadius: content.corners, child: content.body()),
      ),
    );
  }
}

/// Lifts a widget out of a [DeviceScreen] so it can leave the frame.
///
/// The lift starts exactly over the widget [pick] finds, then moves by
/// [dx], [dy], [scale] and [rotation]. The layout file adds a person's
/// adjustment under [id], like any piece. It follows the device when the
/// device moves or leans. Must be a child of an [Artboard], after the
/// piece that holds the screen.
class Lift extends StatefulWidget {
  const Lift({
    super.key,
    required this.id,
    required this.pick,
    this.screen = 'phone',
    this.dx = 0,
    this.dy = 0,
    this.scale = 1,
    this.rotation = 0,
    this.tiltX = 0,
    this.tiltY = 0,
    this.perspective = 3600,
    this.phoneTilt = 1,
    this.corners = BorderRadius.zero,
    this.grow = EdgeInsets.zero,
    this.surface = const PlainSurface(),
    this.leave = const LiftLeave.background(),
    this.onlyWhenMoved = false,
    this.child,
  });

  final String id;

  /// The [DeviceScreen.id] to lift from.
  final String screen;
  final Pick pick;

  /// Shift in artboard pixels from the widget's own place.
  final double dx;
  final double dy;
  final double scale;

  /// Degrees, clockwise.
  final double rotation;

  /// Degrees of 3D lean about the horizontal and vertical axis, so the
  /// lifted widget can face the viewer at an angle.
  final double tiltX;
  final double tiltY;
  final double perspective;

  /// How much of the device screen's matrix tilt this lift inherits:
  /// 0 stands flat facing the viewer, 1 follows the device's full tilt.
  final double phoneTilt;

  /// The widget's own corners in screen points, so the lift is cut to
  /// the same shape.
  final BorderRadius corners;

  /// Takes more than the widget's own box, in screen points.
  final EdgeInsets grow;

  final LiftSurface surface;
  final LiftLeave leave;

  /// Leaves the screen alone and draws nothing until the layout file moves
  /// it. Until then it is only a handle the studio can grab. [Components]
  /// uses this.
  final bool onlyWhenMoved;

  /// Replaces the picture of the widget with a widget built here, laid
  /// out at the same size. Use it to rebuild the app's widget with a
  /// different look.
  final Widget? child;

  @override
  State<Lift> createState() => _LiftState();
}

class _LiftState extends State<Lift> {
  ShotController? _controller;
  DeviceScreenState? _screen;
  Rect? _rect;
  Matrix4? _base;

  String get _missingScreen =>
      'Lift "${widget.id}": no DeviceScreen with id "${widget.screen}".';
  String get _missingPick =>
      'Lift "${widget.id}": ${widget.pick.description} matched nothing on '
      'screen "${widget.screen}".';
  String get _ambiguousPick =>
      'Lift "${widget.id}": ${widget.pick.description} matched more than '
      'one widget. The first is used; narrow the pick.';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = ShotScope.of(context);
    if (identical(controller, _controller)) return;
    _controller?.frame.removeListener(_measure);
    _controller = controller;
    controller.frame.addListener(_measure);
  }

  @override
  void didUpdateWidget(Lift oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.screen != widget.screen) _attach(null);
  }

  @override
  void dispose() {
    final controller = _controller;
    if (controller != null) {
      controller.frame.removeListener(_measure);
      _forget(controller);
    }
    _attach(null);
    super.dispose();
  }

  Element? _element;

  void _forget(ShotController controller) {
    final element = _element;
    if (element == null) return;
    if (identical(controller.pieceRoots[widget.id], element)) {
      controller.pieceRoots.remove(widget.id);
    }
    if (identical(controller.lifted[widget.id], element)) {
      controller.lifted.remove(widget.id);
    }
    _element = null;
  }

  bool get _moved =>
      !widget.onlyWhenMoved ||
      !(_controller?.layout.of(widget.id).isUnmoved ?? true);

  void _attach(DeviceScreenState? screen) {
    if (identical(screen, _screen)) return;
    final previous = _screen;
    if (previous != null && previous.mounted) {
      previous.setCover(this, null);
      previous.removeSnapshotUser();
    }
    _screen = screen;
    screen?.addSnapshotUser();
  }

  /// Runs after every frame: finds where the widget is now and where the
  /// device put it on the artboard.
  void _measure() {
    if (!mounted) return;
    final controller = _controller!;
    final screen = controller.screens[widget.screen];
    _attach(screen);
    final artboard = controller.artboardBoundary;
    final content = screen?.contentBox;
    if (screen == null) {
      controller.warn(_missingScreen);
      return _update(null, null);
    }
    controller.clearWarning(_missingScreen);
    if (artboard == null || content == null || !content.attached) return;

    final matches = screen.matchesOf(widget.pick);
    // A component comes and goes with the screen; nobody wrote its pick.
    final quiet = widget.onlyWhenMoved;
    if (matches.isEmpty) {
      if (!quiet) controller.warn(_missingPick);
      screen.setCover(this, null);
      _forget(controller);
      return _update(null, null);
    }
    controller.clearWarning(_missingPick);
    if (matches.length > 1 && !quiet) {
      controller.warn(_ambiguousPick);
    } else {
      controller.clearWarning(_ambiguousPick);
    }
    final (element, found) = matches.first;
    if (!identical(element, _element)) _forget(controller);
    _element = element;
    if (!widget.onlyWhenMoved) controller.lifted[widget.id] = element;
    controller.holdTimeOf(widget.id, element);
    final rect = widget.grow.inflateRect(found);
    final base = content.getTransformTo(artboard)
      ..translateByDouble(rect.left, rect.top, 0, 1);

    final leave = widget.leave;
    screen.setCover(
      this,
      !_moved || (leave.color == null && !leave.background)
          ? null
          : ScreenCover(
              rect: rect.inflate(leave.grow),
              corners: widget.corners,
              color: leave.color ?? const Color(0x00000000),
              border: leave.border,
              background: leave.background,
            ),
    );
    _update(rect, base);
  }

  void _update(Rect? rect, Matrix4? base) {
    final sameRect =
        rect == _rect ||
        (rect != null &&
            _rect != null &&
            (rect.topLeft - _rect!.topLeft).distance < 0.01 &&
            (rect.bottomRight - _rect!.bottomRight).distance < 0.01);
    final sameBase =
        base == _base ||
        (base != null && _base != null && _close(base, _base!));
    if (sameRect && sameBase) return;
    setState(() {
      _rect = rect;
      _base = base;
    });
  }

  static bool _close(Matrix4 a, Matrix4 b) {
    for (var i = 0; i < 16; i++) {
      if ((a.storage[i] - b.storage[i]).abs() > 1e-4) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final delta = layoutDeltaOf(context, widget.id);
    final rect = _rect;
    final base = _base;
    final screen = _screen;
    if (rect == null || base == null || screen == null) {
      return const Positioned(left: 0, top: 0, child: SizedBox.shrink());
    }
    final pose = PiecePose(
      shift: Offset(widget.dx, widget.dy),
      scale: widget.scale,
      rotation: widget.rotation,
      tiltX: widget.tiltX,
      tiltY: widget.tiltY,
      perspective: widget.perspective,
      base: base,
      phoneTilt: widget.phoneTilt,
    ).plus(delta);
    if (!_moved) {
      // A component nobody moved: only a handle over the widget.
      return Positioned(
        left: 0,
        top: 0,
        width: rect.width,
        height: rect.height,
        child: PieceTransform(
          id: widget.id,
          kind: 'component',
          homePhoneTilt: widget.phoneTilt,
          pose: pose,
          child: SizedBox.fromSize(size: rect.size),
        ),
      );
    }
    final content = LiftContent(
      size: rect.size,
      corners: widget.corners,
      body: (blend) =>
          widget.child ??
          CustomPaint(
            size: rect.size,
            painter: _CropPainter(
              image: screen.snapshot,
              source: rect,
              pixelRatio: screen.spec.pixelRatio,
              blend: blend,
            ),
          ),
    );
    return Positioned(
      left: 0,
      top: 0,
      width: rect.width,
      height: rect.height,
      child: PieceTransform(
        id: widget.id,
        kind: 'lift',
        homePhoneTilt: widget.phoneTilt,
        pose: pose,
        child: widget.surface.build(context, content),
      ),
    );
  }
}

class _CropPainter extends CustomPainter {
  _CropPainter({
    required this.image,
    required this.source,
    required this.pixelRatio,
    required this.blend,
  }) : super(repaint: image);

  final ValueListenable<ui.Image?> image;
  final Rect source;
  final double pixelRatio;
  final BlendMode blend;

  @override
  void paint(Canvas canvas, Size size) {
    final picture = image.value;
    if (picture == null) return;
    canvas.drawImageRect(
      picture,
      Rect.fromLTRB(
        source.left * pixelRatio,
        source.top * pixelRatio,
        source.right * pixelRatio,
        source.bottom * pixelRatio,
      ),
      Offset.zero & size,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..blendMode = blend,
    );
  }

  @override
  bool shouldRepaint(_CropPainter oldDelegate) =>
      oldDelegate.source != source ||
      oldDelegate.blend != blend ||
      oldDelegate.pixelRatio != pixelRatio ||
      !identical(oldDelegate.image, image);
}
