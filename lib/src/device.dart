import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'pick.dart';
import 'piece.dart';
import 'scope.dart';

/// The screen of a device, in points.
@immutable
class DeviceSpec {
  const DeviceSpec({
    required this.name,
    required this.size,
    required this.pixelRatio,
    required this.safeArea,
    required this.screenRadius,
    this.island,
  });

  /// iPhone 17 Pro: 402 x 874 pt at 3x.
  static const iphone17Pro = DeviceSpec(
    name: 'iPhone 17 Pro',
    size: Size(402, 874),
    pixelRatio: 3,
    safeArea: EdgeInsets.only(top: 62, bottom: 34),
    screenRadius: 62,
    island: Rect.fromLTWH(138.5, 13, 125, 36),
  );

  final String name;
  final Size size;
  final double pixelRatio;
  final EdgeInsets safeArea;
  final double screenRadius;

  /// The camera cut-out, drawn over the app.
  final Rect? island;
}

/// Something drawn over the app where a lifted widget used to be.
@immutable
class ScreenCover {
  const ScreenCover({
    required this.rect,
    required this.corners,
    required this.color,
    this.border,
    this.background = false,
  });

  final Rect rect;
  final BorderRadius corners;
  final Color color;
  final Color? border;

  /// Fills [rect] with the page background instead of [color]: each row is
  /// rebuilt from the screen's left and right edges on that row, blended
  /// across. Right for any background that changes smoothly, which is
  /// what sits behind cards in most apps.
  final bool background;

  @override
  bool operator ==(Object other) =>
      other is ScreenCover &&
      other.rect == rect &&
      other.corners == corners &&
      other.color == color &&
      other.border == border &&
      other.background == background;

  @override
  int get hashCode => Object.hash(rect, corners, color, border, background);
}

/// Runs the app's real widgets at a device's size.
///
/// [child] sees the device through `MediaQuery`: its size, pixel ratio and
/// safe areas. The widget itself is [DeviceSpec.size] points large; a
/// frame around it scales it up to artboard pixels.
class DeviceScreen extends StatefulWidget {
  const DeviceScreen({
    super.key,
    this.id = 'phone',
    this.spec = DeviceSpec.iphone17Pro,
    this.overlay,
    this.background = const Color(0xFF000000),
    required this.child,
  });

  /// Names this screen for [Lift.screen] and [ShotActor]. Unique in a shot.
  final String id;
  final DeviceSpec spec;

  /// Drawn over the app and never part of a lift: the status bar.
  final Widget? overlay;
  final Color background;
  final Widget child;

  @override
  State<DeviceScreen> createState() => DeviceScreenState();
}

class DeviceScreenState extends State<DeviceScreen> {
  final GlobalKey _contentKey = GlobalKey(debugLabel: 'device content');
  final Map<Object, ScreenCover> _covers = {};
  final ValueNotifier<int> _coverVersion = ValueNotifier(0);

  /// The latest picture of the app, without overlays or covers.
  final ValueNotifier<ui.Image?> snapshot = ValueNotifier(null);

  ShotController? _controller;
  int _snapshotUsers = 0;
  Duration _lastSnapshot = Duration.zero;
  bool _snapshotDue = true;
  Timer? _trailing;

  static const _snapshotEvery = Duration(milliseconds: 250);

  DeviceSpec get spec => widget.spec;

  RenderRepaintBoundary? get contentBox =>
      _contentKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;

  Element? get contentElement => _contentKey.currentContext as Element?;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = ShotScope.of(context);
    if (identical(controller, _controller)) return;
    _unregister();
    _controller = controller;
    controller.screens[widget.id] = this;
    controller.frame.addListener(_onFrame);
  }

  @override
  void didUpdateWidget(DeviceScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) {
      _controller?.screens.remove(oldWidget.id);
      _controller?.screens[widget.id] = this;
    }
  }

  @override
  void reassemble() {
    super.reassemble();
    _snapshotDue = true;
  }

  @override
  void dispose() {
    _unregister();
    _trailing?.cancel();
    snapshot.value?.dispose();
    snapshot.dispose();
    _coverVersion.dispose();
    super.dispose();
  }

  void _unregister() {
    final controller = _controller;
    if (controller == null) return;
    controller.frame.removeListener(_onFrame);
    if (identical(controller.screens[widget.id], this)) {
      controller.screens.remove(widget.id);
    }
  }

  /// The shown matches of [pick] with the box each one draws in, in
  /// screen points.
  List<Rect> rectsOf(Pick pick) => [
    for (final (_, rect) in matchesOf(pick)) rect,
  ];

  /// The shown matches of [pick], each with the box it draws in, in
  /// screen points.
  List<(Element, Rect)> matchesOf(Pick pick) {
    final root = contentElement;
    final box = contentBox;
    if (root == null || box == null) return const [];
    final shown = shownRenderObjects(box);
    return [
      for (final element in pick.resolve(root))
        if (shown.contains(element.findRenderObject()))
          if (rectOfElement(element, box) case final Rect rect)
            if (!rect.isEmpty) (element, rect),
    ];
  }

  void setCover(Object owner, ScreenCover? cover) {
    if (_covers[owner] == cover) return;
    if (cover == null) {
      _covers.remove(owner);
    } else {
      _covers[owner] = cover;
    }
    _coverVersion.value++;
  }

  /// A lift keeps the snapshot fresh for as long as it is mounted.
  void addSnapshotUser() {
    _snapshotUsers++;
    _snapshotDue = true;
  }

  void removeSnapshotUser() => _snapshotUsers--;

  void _onFrame() {
    if (_snapshotUsers <= 0) return;
    refreshSnapshot(force: _snapshotDue);
  }

  /// Retakes the picture of the app. Without [force] it does so at most a
  /// few times a second, and once more after the last frame.
  void refreshSnapshot({bool force = false}) {
    final box = contentBox;
    if (box == null || !box.attached || !box.hasSize) return;
    final now = SchedulerBinding.instance.currentSystemFrameTimeStamp;
    if (!force && now - _lastSnapshot < _snapshotEvery) {
      _trailing ??= Timer(_snapshotEvery, () {
        _trailing = null;
        if (!mounted) return;
        _snapshotDue = true;
        SchedulerBinding.instance.scheduleFrame();
      });
      return;
    }
    var needsPaint = false;
    assert(() {
      needsPaint = box.debugNeedsPaint;
      return true;
    }());
    if (needsPaint) return;
    _lastSnapshot = now;
    _snapshotDue = false;
    final previous = snapshot.value;
    snapshot.value = box.toImageSync(pixelRatio: spec.pixelRatio);
    previous?.dispose();
    _controller?.screenPictures.fire();
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    final media = MediaQuery.maybeOf(context) ?? const MediaQueryData();
    return SizedBox.fromSize(
      size: spec.size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(spec.screenRadius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: widget.background),
            PieceBarrier(
              child: RepaintBoundary(
                key: _contentKey,
                child: MediaQuery(
                  data: media.copyWith(
                    size: spec.size,
                    devicePixelRatio: spec.pixelRatio,
                    padding: spec.safeArea,
                    viewPadding: spec.safeArea,
                    viewInsets: EdgeInsets.zero,
                    textScaler: TextScaler.noScaling,
                  ),
                  child: widget.child,
                ),
              ),
            ),
            IgnorePointer(
              child: CustomPaint(
                painter: _CoverPainter(
                  _covers,
                  snapshot,
                  spec.pixelRatio,
                  Listenable.merge([_coverVersion, snapshot]),
                ),
              ),
            ),
            if (widget.overlay case final Widget overlay)
              IgnorePointer(child: overlay),
            if (spec.island case final Rect island)
              Positioned.fromRect(
                rect: island,
                child: const DecoratedBox(
                  decoration: ShapeDecoration(
                    color: Color(0xFF000000),
                    shape: StadiumBorder(),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CoverPainter extends CustomPainter {
  _CoverPainter(this.covers, this.snapshot, this.pixelRatio, Listenable repaint)
    : super(repaint: repaint);

  final Map<Object, ScreenCover> covers;
  final ValueListenable<ui.Image?> snapshot;
  final double pixelRatio;

  @override
  void paint(Canvas canvas, Size size) {
    for (final cover in covers.values) {
      final shape = cover.corners.toRRect(cover.rect);
      final image = snapshot.value;
      if (cover.background && image != null) {
        _paintBackground(canvas, size, cover.rect, image);
      } else {
        canvas.drawRRect(shape, Paint()..color = cover.color);
      }
      if (cover.border case final Color border) {
        canvas.drawRRect(
          shape.deflate(0.5),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = border,
        );
      }
    }
  }

  /// Rebuilds the page under [rect] from the line of pixels just outside
  /// each of its four sides: left and right blended across, top and bottom
  /// blended down, the two averaged. Close to exact for a background that
  /// changes smoothly, such as a glow or a gradient.
  void _paintBackground(Canvas canvas, Size size, Rect rect, ui.Image image) {
    final screen = Offset.zero & size;
    final target = rect.intersect(screen);
    if (target.isEmpty) return;
    double clampX(double x) => x.clamp(0.0, size.width - 1);
    double clampY(double y) => y.clamp(0.0, size.height - 1);
    Rect source(Rect points) => Rect.fromLTRB(
      points.left * pixelRatio,
      points.top * pixelRatio,
      points.right * pixelRatio,
      points.bottom * pixelRatio,
    );
    Rect column(double x) =>
        source(Rect.fromLTWH(clampX(x), target.top, 1, target.height));
    Rect row(double y) =>
        source(Rect.fromLTWH(target.left, clampY(y), target.width, 1));
    final paint = Paint()..filterQuality = FilterQuality.medium;

    // Draws [first] across the whole target, then [second] fading in from
    // [from] to [to].
    void blend(Rect first, Rect second, Offset from, Offset to) {
      canvas.drawImageRect(image, first, target, paint);
      canvas.saveLayer(target, Paint());
      canvas.drawImageRect(image, second, target, paint);
      canvas.drawRect(
        target,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(from, to, const [
            Color(0x00000000),
            Color(0xFF000000),
          ]),
      );
      canvas.restore();
    }

    canvas.save();
    canvas.clipRect(target);
    blend(
      column(target.left - 1),
      column(target.right),
      target.centerLeft,
      target.centerRight,
    );
    canvas.saveLayer(target, Paint()..color = const Color(0x80000000));
    blend(
      row(target.top - 1),
      row(target.bottom),
      target.topCenter,
      target.bottomCenter,
    );
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CoverPainter oldDelegate) => true;
}

/// An iOS-style status bar: the time on the left, signal, Wi-Fi and a full
/// battery on the right.
class StatusBar extends StatelessWidget {
  const StatusBar({
    super.key,
    this.time = '9:41',
    this.color = const Color(0xFFFFFFFF),
    this.fontFamily = 'CupertinoSystemText',
    this.spec = DeviceSpec.iphone17Pro,
  });

  final String time;

  /// The clock and the icons. White suits a dark app; use black over a
  /// light one.
  final Color color;

  /// The clock's font. The default is the iOS system font: on an Apple
  /// host it is San Francisco, and the render command has it once
  /// `ComposerFonts.loadSystemFonts` has run.
  final String? fontFamily;
  final DeviceSpec spec;

  @override
  Widget build(BuildContext context) {
    final island = spec.island;
    final centreY = island?.center.dy ?? spec.safeArea.top / 2;
    final sideWidth = island?.left ?? spec.size.width / 3;
    return Align(
      alignment: Alignment.topCenter,
      child: SizedBox(
        height: centreY * 2,
        child: Row(
          children: [
            SizedBox(
              width: sideWidth,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(left: 14),
                  child: Text(
                    time,
                    style: TextStyle(
                      fontFamily: fontFamily,
                      fontSize: 17,
                      height: 1,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.3,
                      color: color,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
              ),
            ),
            const Spacer(),
            SizedBox(
              width: sideWidth,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: CustomPaint(
                    size: const Size(78, 13),
                    painter: _StatusIconsPainter(color),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusIconsPainter extends CustomPainter {
  const _StatusIconsPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = color;
    // Signal: four bars, each taller than the last.
    for (var i = 0; i < 4; i++) {
      final height = 4.5 + i * 2.6;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * 4.8, size.height - height, 3.2, height),
          const Radius.circular(1),
        ),
        fill,
      );
    }
    // Wi-Fi: three arcs over a dot, as one fan clipped to a wedge.
    const wifiCentre = Offset(34.5, 12.2);
    canvas.save();
    canvas.clipPath(
      Path()
        ..moveTo(wifiCentre.dx, wifiCentre.dy + 0.6)
        ..lineTo(wifiCentre.dx - 9.6, wifiCentre.dy - 8.4)
        ..lineTo(wifiCentre.dx - 9.6, wifiCentre.dy - 14)
        ..lineTo(wifiCentre.dx + 9.6, wifiCentre.dy - 14)
        ..lineTo(wifiCentre.dx + 9.6, wifiCentre.dy - 8.4)
        ..close(),
    );
    final arc = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2;
    canvas.drawCircle(wifiCentre, 10.2, arc);
    canvas.drawCircle(wifiCentre, 6.4, arc);
    canvas.drawCircle(wifiCentre, 2.6, fill);
    canvas.restore();
    // Battery: outline, full charge, cap.
    const body = Rect.fromLTWH(50, 0.5, 24.5, 12);
    canvas.drawRRect(
      RRect.fromRectAndRadius(body, const Radius.circular(3.6)),
      Paint()
        ..color = color.withValues(alpha: 0.4)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(body.deflate(2), const Radius.circular(2)),
      fill,
    );
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        const Rect.fromLTWH(75.6, 4.4, 1.6, 4.2),
        topRight: const Radius.circular(1.4),
        bottomRight: const Radius.circular(1.4),
      ),
      Paint()..color = color.withValues(alpha: 0.4),
    );
  }

  @override
  bool shouldRepaint(_StatusIconsPainter oldDelegate) =>
      oldDelegate.color != color;
}
