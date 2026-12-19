import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'lift.dart';

/// Lifted widget as a sheet of glass: what is behind it shows through,
/// blurred, tinted and a little richer in colour, and the widget's own
/// drawing sits on top. Light falls from [light], so the rim, the inner
/// edge and the sheen are brightest on that side.
///
/// The defaults suit a dark app: the widget's light parts stay and its
/// dark fill becomes the glass. For a light app use
/// `bodyBlend: BlendMode.multiply` and a light [tint].
class GlassSurface extends LiftSurface {
  const GlassSurface({
    this.blur = 14,
    this.tint = const Color(0x700B0D12),
    this.saturation = 1.5,
    this.bodyBlend = BlendMode.screen,
    this.light = const Alignment(-0.7, -1),
    this.rim = const Color(0xB3FFFFFF),
    this.rimWidth = 1.1,
    this.edge = const Color(0x2EFFFFFF),
    this.edgeWidth = 7,
    this.sheen = const Color(0x1FFFFFFF),
    this.keepEdge = 0,
    this.shadows = const [
      BoxShadow(
        color: Color(0x66000000),
        blurRadius: 46,
        spreadRadius: -6,
        offset: Offset(0, 30),
      ),
      BoxShadow(color: Color(0x40000000), blurRadius: 12, offset: Offset(0, 6)),
    ],
  });

  /// The widget looks exactly as it does in the app; only where what is
  /// behind it is brighter than the glass, it shows through, blurred and
  /// tinted. A dark card stays itself over the dark screen and turns to
  /// frosted glass where it hangs over a light background. No rim, sheen
  /// or edge is added.
  ///
  /// The defaults are a navigation bar's glass: blur 7, a dark tint at 55%.
  const GlassSurface.clear({
    this.blur = 7,
    this.tint = const Color(0x8C17181A),
    this.saturation = 1,
    this.keepEdge = 1.5,
    this.shadows = const [
      BoxShadow(
        color: Color(0x59000000),
        blurRadius: 36,
        spreadRadius: -6,
        offset: Offset(0, 22),
      ),
    ],
  }) : bodyBlend = BlendMode.lighten,
       light = Alignment.topLeft,
       rim = const Color(0x00000000),
       rimWidth = 0,
       edge = const Color(0x00000000),
       edgeWidth = 0,
       sheen = const Color(0x00000000);

  /// Blur radius (sigma) in screen points.
  final double blur;

  /// Laid over the blur. Its alpha sets how much shows through.
  final Color tint;

  /// Colour saturation of what shows through. 1 leaves it as it is.
  final double saturation;

  /// How the widget's drawing mixes with the glass under it.
  final BlendMode bodyBlend;

  /// Where the light comes from, as a point on the glass.
  final Alignment light;

  /// The thin bright line along the edge, at its brightest.
  final Color rim;
  final double rimWidth;

  /// A soft glow just inside the edge: the thickness of the glass.
  final Color edge;
  final double edgeWidth;

  /// A wash of light that fades away from [light].
  final Color sheen;

  /// A band this wide along the edge, in screen points, is drawn exactly
  /// as the widget draws it, so its own border stays visible over a light
  /// background. 0 leaves the edge to [bodyBlend] like the rest.
  final double keepEdge;

  final List<BoxShadow> shadows;

  @override
  Widget build(BuildContext context, LiftContent content) {
    final radius = content.corners;
    return CustomPaint(
      painter: _OuterShadowPainter(corners: radius, shadows: shadows),
      foregroundPainter: _LightPainter(
        corners: radius,
        light: light,
        rim: rim,
        rimWidth: rimWidth,
        edge: edge,
        edgeWidth: edgeWidth,
        sheen: sheen,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          fit: StackFit.expand,
          children: [
            BackdropFilter(
              filter: ui.ImageFilter.compose(
                outer: ColorFilter.matrix(_saturate(saturation)),
                inner: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              ),
              child: ColoredBox(color: tint),
            ),
            content.body(blend: bodyBlend),
            if (keepEdge > 0)
              ClipPath(
                clipper: _EdgeClipper(radius, keepEdge),
                child: content.body(),
              ),
          ],
        ),
      ),
    );
  }

  static List<double> _saturate(double s) {
    const r = 0.2126, g = 0.7152, b = 0.0722;
    final i = 1 - s;
    return [
      r * i + s, g * i, b * i, 0, 0, //
      r * i, g * i + s, b * i, 0, 0,
      r * i, g * i, b * i + s, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }
}

/// The band between the outline and the outline drawn [width] further in.
class _EdgeClipper extends CustomClipper<Path> {
  const _EdgeClipper(this.corners, this.width);

  final BorderRadius corners;
  final double width;

  @override
  Path getClip(Size size) {
    final shape = corners.toRRect(Offset.zero & size);
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(shape)
      ..addRRect(shape.deflate(width));
  }

  @override
  bool shouldReclip(_EdgeClipper old) =>
      old.corners != corners || old.width != width;
}

/// Shadows that stop at the glass edge, so they do not darken what shows
/// through it.
class _OuterShadowPainter extends CustomPainter {
  const _OuterShadowPainter({required this.corners, required this.shadows});

  final BorderRadius corners;
  final List<BoxShadow> shadows;

  @override
  void paint(Canvas canvas, Size size) {
    if (shadows.isEmpty) return;
    final shape = corners.toRRect(Offset.zero & size);
    canvas.save();
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect((Offset.zero & size).inflate(400))
        ..addRRect(shape),
    );
    for (final shadow in shadows) {
      canvas.drawRRect(
        shape.shift(shadow.offset).inflate(shadow.spreadRadius),
        shadow.toPaint(),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OuterShadowPainter oldDelegate) =>
      oldDelegate.corners != corners || oldDelegate.shadows != shadows;
}

class _LightPainter extends CustomPainter {
  const _LightPainter({
    required this.corners,
    required this.light,
    required this.rim,
    required this.rimWidth,
    required this.edge,
    required this.edgeWidth,
    required this.sheen,
  });

  final BorderRadius corners;
  final Alignment light;
  final Color rim;
  final double rimWidth;
  final Color edge;
  final double edgeWidth;
  final Color sheen;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = corners.toRRect(rect);
    final from = light.withinRect(rect);
    final to = Alignment(-light.x, -light.y).withinRect(rect);
    Color dim(Color color, double factor) =>
        color.withValues(alpha: color.a * factor);

    canvas.save();
    canvas.clipRRect(shape);
    // The wash of light across the face.
    if (sheen.a > 0) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(
            from,
            to,
            [sheen, dim(sheen, 0)],
            [0, 0.55],
          ),
      );
    }
    // The thickness of the glass: a soft glow just inside the edge.
    if (edgeWidth > 0 && edge.a > 0) {
      canvas.drawRRect(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = edgeWidth
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, edgeWidth / 2)
          ..shader = ui.Gradient.linear(
            from,
            to,
            [edge, dim(edge, 0.25), dim(edge, 0.5)],
            [0, 0.6, 1],
          ),
      );
    }
    canvas.restore();
    // The rim: bright where the light hits, with a faint return opposite.
    if (rimWidth <= 0 || rim.a == 0) return;
    canvas.drawRRect(
      shape.deflate(rimWidth / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = rimWidth
        ..shader = ui.Gradient.linear(
          from,
          to,
          [rim, dim(rim, 0.3), dim(rim, 0.08), dim(rim, 0.35)],
          [0, 0.3, 0.75, 1],
        ),
    );
  }

  @override
  bool shouldRepaint(_LightPainter old) =>
      old.corners != corners ||
      old.light != light ||
      old.rim != rim ||
      old.rimWidth != rimWidth ||
      old.edge != edge ||
      old.edgeWidth != edgeWidth ||
      old.sheen != sheen;
}
