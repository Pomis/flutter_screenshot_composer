import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'piece.dart';

/// One line of display type, placed the way a designer measures it: by the
/// left end of its baseline, in artboard pixels.
///
/// A [halo] is an outline in the ground colour drawn under the letters, so
/// a [Connector] behind the line stops short of them.
class Headline extends StatelessWidget {
  const Headline(
    this.text, {
    super.key,
    required this.id,
    required this.left,
    required this.baseline,
    required this.style,
    this.halo,
    this.haloWidth = 10,
    this.scale = 1,
    this.rotation = 0,
  });

  final String text;

  /// The piece id. Unique in the shot.
  final String id;
  final double left;
  final double baseline;

  /// Needs a font size. Letter spacing is in artboard pixels.
  final TextStyle style;
  final Color? halo;
  final double haloWidth;
  final double scale;
  final double rotation;

  @override
  Widget build(BuildContext context) {
    // The line is measured here, so it must be measured again when a font
    // arrives later (google_fonts, a face loaded after the first frame).
    return ListenableBuilder(
      listenable: PaintingBinding.instance.systemFonts,
      builder: (context, _) => _measured(),
    );
  }

  Widget _measured() {
    TextPainter painter(TextStyle style) => TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
      maxLines: 1,
    )..layout();

    final fill = painter(style);
    final haloColor = halo;
    final outline = haloColor == null || haloWidth <= 0
        ? null
        : painter(
            style.copyWith(
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = haloWidth * 2
                ..strokeJoin = StrokeJoin.round
                ..color = haloColor,
            ),
          );
    final ascent = fill.computeDistanceToActualBaseline(
      TextBaseline.alphabetic,
    );
    // Room for italic overhang, deep descenders and the halo.
    final pad = (style.fontSize ?? 14) * 0.3 + haloWidth;
    return Piece(
      id: id,
      left: left - pad,
      top: baseline - ascent - pad,
      width: fill.width + pad * 2,
      height: fill.height + pad * 2,
      scale: scale,
      rotation: rotation,
      child: CustomPaint(
        painter: _HeadlinePainter(fill, outline, Offset(pad, pad)),
      ),
    );
  }
}

class _HeadlinePainter extends CustomPainter {
  _HeadlinePainter(this.fill, this.outline, this.origin);

  final TextPainter fill;
  final TextPainter? outline;
  final Offset origin;

  @override
  void paint(Canvas canvas, Size size) {
    outline?.paint(canvas, origin);
    fill.paint(canvas, origin);
  }

  @override
  bool shouldRepaint(_HeadlinePainter old) =>
      // A new painter is a new measurement, even of the same text.
      !identical(old.fill, fill) ||
      !identical(old.outline, outline) ||
      old.origin != origin;
}

/// A thin line through [points], in artboard pixels, with square corners
/// and an optional dot on either end.
class Connector extends StatelessWidget {
  const Connector({
    super.key,
    required this.id,
    required this.points,
    required this.color,
    this.width = 8,
    this.startDot = 0,
    this.endDot = 0,
  });

  /// The piece id. Unique in the shot.
  final String id;
  final List<Offset> points;
  final Color color;
  final double width;

  /// Dot radius at the first and last point. 0 draws none.
  final double startDot;
  final double endDot;

  @override
  Widget build(BuildContext context) {
    final margin = math.max(width / 2, math.max(startDot, endDot));
    var bounds = Rect.fromPoints(points.first, points.first);
    for (final point in points) {
      bounds = bounds.expandToInclude(Rect.fromPoints(point, point));
    }
    bounds = bounds.inflate(margin);
    return Piece(
      id: id,
      left: bounds.left,
      top: bounds.top,
      width: bounds.width,
      height: bounds.height,
      child: CustomPaint(
        painter: _ConnectorPainter(
          [for (final point in points) point - bounds.topLeft],
          color,
          width,
          startDot,
          endDot,
        ),
      ),
    );
  }
}

class _ConnectorPainter extends CustomPainter {
  _ConnectorPainter(
    this.points,
    this.color,
    this.width,
    this.startDot,
    this.endDot,
  );

  final List<Offset> points;
  final Color color;
  final double width;
  final double startDot;
  final double endDot;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeJoin = StrokeJoin.miter
        ..color = color,
    );
    final dot = Paint()..color = color;
    if (startDot > 0) canvas.drawCircle(points.first, startDot, dot);
    if (endDot > 0) canvas.drawCircle(points.last, endDot, dot);
  }

  @override
  bool shouldRepaint(_ConnectorPainter old) =>
      old.color != color ||
      old.width != width ||
      old.startDot != startDot ||
      old.endDot != endDot ||
      old.points.length != points.length ||
      !_same(old.points, points);

  static bool _same(List<Offset> a, List<Offset> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
