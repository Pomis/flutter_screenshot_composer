import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'device.dart';

/// The colours and proportions of a phone body. Lengths are in screen
/// points, so the frame scales with the screen.
@immutable
class PhoneFrameStyle {
  const PhoneFrameStyle({
    this.body = const Color(0xFF1F2021),
    this.bodyLight = const Color(0xFF2C2D2E),
    this.rim = const Color(0xFF484848),
    this.bezel = const Color(0xFF050505),
    this.button = const Color(0xFF232425),
    this.bodyWidth = 9,
    this.bezelWidth = 4,
    this.shadows = const [],
  });

  final Color body;
  final Color bodyLight;

  /// The thin light line on the body's outer edge.
  final Color rim;
  final Color bezel;
  final Color button;

  /// Thickness of the metal band and of the black border inside it.
  final double bodyWidth;
  final double bezelWidth;

  /// Shadows under the whole phone, in screen points.
  final List<BoxShadow> shadows;

  double get inset => bodyWidth + bezelWidth;
}

/// A phone body around a [DeviceScreen], [width] artboard pixels wide.
class PhoneFrame extends StatelessWidget {
  const PhoneFrame({
    super.key,
    required this.width,
    required this.screen,
    this.spec = DeviceSpec.iphone17Pro,
    this.style = const PhoneFrameStyle(),
    this.depth = 0,
  });

  /// Outer width of the body in artboard pixels.
  final double width;
  final DeviceSpec spec;
  final PhoneFrameStyle style;

  /// Thickness of the visible side in screen points, for a leaning phone.
  /// Negative shows the left side, positive the right side.
  final double depth;

  /// Normally a [DeviceScreen] with the same [spec].
  final Widget screen;

  /// Outer size in screen points.
  Size get pointSize => Size(
    spec.size.width + style.inset * 2,
    spec.size.height + style.inset * 2,
  );

  /// Artboard pixels per screen point.
  double get pixelsPerPoint => width / pointSize.width;

  double get height => pointSize.height * pixelsPerPoint;

  @override
  Widget build(BuildContext context) {
    final points = pointSize;
    return SizedBox(
      width: width,
      height: height,
      child: FittedBox(
        fit: BoxFit.fill,
        child: SizedBox.fromSize(
          size: points,
          child: CustomPaint(
            painter: _PhoneBodyPainter(spec: spec, style: style, depth: depth),
            child: Padding(padding: EdgeInsets.all(style.inset), child: screen),
          ),
        ),
      ),
    );
  }
}

class _PhoneBodyPainter extends CustomPainter {
  const _PhoneBodyPainter({
    required this.spec,
    required this.style,
    required this.depth,
  });

  final DeviceSpec spec;
  final PhoneFrameStyle style;
  final double depth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final outerRadius = spec.screenRadius + style.inset;
    final outer = RRect.fromRectAndRadius(rect, Radius.circular(outerRadius));

    for (final shadow in style.shadows) {
      canvas.drawRRect(
        outer.shift(shadow.offset).inflate(shadow.spreadRadius),
        shadow.toPaint(),
      );
    }

    // The side of a leaning phone: the same outline pushed sideways, with
    // the buttons on it.
    if (depth != 0) {
      final side = outer.shift(Offset(depth, depth.abs() * 0.12));
      final sideRect = side.outerRect;
      final near = depth < 0 ? sideRect.centerLeft : sideRect.centerRight;
      final far = depth < 0
          ? near.translate(depth.abs() * 2.2, 0)
          : near.translate(-depth.abs() * 2.2, 0);
      canvas.drawRRect(
        side,
        Paint()
          ..shader = ui.Gradient.linear(
            near,
            far,
            [
              style.body,
              style.rim,
              style.bodyLight,
              Color.lerp(style.body, const Color(0xFF000000), 0.35)!,
            ],
            [0, 0.12, 0.42, 1],
          ),
      );
      _buttons(canvas, size, onSide: true);
    } else {
      _buttons(canvas, size, onSide: false);
    }

    canvas.drawRRect(
      outer,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.topLeft,
          rect.bottomRight,
          [style.bodyLight, style.body, style.body, style.bodyLight],
          [0, 0.3, 0.75, 1],
        ),
    );
    canvas.drawRRect(
      outer.deflate(0.4),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = style.rim,
    );
    canvas.drawRRect(
      outer.deflate(style.bodyWidth),
      Paint()..color = style.bezel,
    );
  }

  void _buttons(Canvas canvas, Size size, {required bool onSide}) {
    final paint = Paint()..color = style.button;
    // Offsets from the top as a share of the body height, like the device.
    const left = [(0.200, 0.040), (0.270, 0.066), (0.350, 0.066)];
    const right = [(0.300, 0.105)];
    void tab(double x, (double, double) span, {required bool leftEdge}) {
      final top = size.height * span.$1;
      final height = size.height * span.$2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(leftEdge ? x - 2.2 : x - 0.8, top, 3, height),
          const Radius.circular(1.4),
        ),
        paint,
      );
    }

    final shift = onSide ? depth : 0.0;
    if (!onSide || depth < 0) {
      for (final span in left) {
        tab(shift, span, leftEdge: true);
      }
    }
    if (!onSide || depth > 0) {
      for (final span in right) {
        tab(size.width + shift, span, leftEdge: false);
      }
    }
  }

  @override
  bool shouldRepaint(_PhoneBodyPainter oldDelegate) =>
      oldDelegate.spec != spec ||
      oldDelegate.style != style ||
      oldDelegate.depth != depth;
}
