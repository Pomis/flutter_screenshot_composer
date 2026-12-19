import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'components.dart';
import 'device.dart';
import 'pick.dart';

/// Anything that looks like a card is a component: a box that fills or
/// outlines its own bounds, such as a rounded panel, a chip, a pill
/// button or a tab bar.
///
/// It looks at what widgets draw, not at their types, so it works on any
/// app:
/// - a decoration with a fill, a border or a shadow, and round corners or
///   a border or a shadow (a flat block of colour alone is not a card);
/// - a Material surface with a colour and a shape or an elevation;
/// - a custom painter whose first strokes fill or outline its whole box.
///
/// Boxes about the size of the whole screen are the page, not a card.
/// Tiny ones (a dot, a hairline) are left out.
class CardRule extends ComponentRule {
  const CardRule({
    this.prefix = 'card',
    this.minSide = 12,
    this.minArea = 240,
    this.maxWidthShare = 0.97,
    this.maxHeightShare = 0.6,
  });

  /// Before each id: `card_weekly_plan`.
  final String prefix;

  /// Smallest card, in screen points.
  final double minSide;
  final double minArea;

  /// A box at least this wide and this tall, as shares of the screen, is
  /// the page.
  final double maxWidthShare;
  final double maxHeightShare;

  @override
  List<FoundComponent> find(DeviceScreenState screen) {
    final root = screen.contentElement;
    final box = screen.contentBox;
    if (root == null || box == null || !box.hasSize) return const [];
    final shown = shownRenderObjects(box);
    final screenSize = box.size;
    final name = Components.textId(prefix);
    final found = <FoundComponent>[];
    final takenRects = <Rect>[];

    void visit(Element element) {
      if (element is RenderObjectElement) {
        final object = element.renderObject;
        if (object is RenderBox &&
            object.hasSize &&
            shown.contains(object) &&
            _sizeFits(object.size, screenSize)) {
          final corners = cardShapeOf(object);
          if (corners != null) {
            final rect = rectOfElement(element, box);
            // A card's own clip, tap target or painter has the same box
            // as the card: keep the outermost.
            if (rect != null && !takenRects.any((r) => _same(r, rect))) {
              takenRects.add(rect);
              found.add(
                FoundComponent(
                  element: element,
                  id: name(element) ?? prefix,
                  corners: corners,
                ),
              );
            }
          }
        }
      }
      element.visitChildren(visit);
    }

    root.visitChildren(visit);
    return found;
  }

  bool _sizeFits(Size size, Size screen) {
    if (size.shortestSide < minSide || size.width * size.height < minArea) {
      return false;
    }
    return !(size.width >= screen.width * maxWidthShare &&
        size.height >= screen.height * maxHeightShare);
  }

  static bool _same(Rect a, Rect b) =>
      (a.topLeft - b.topLeft).distance < 1 &&
      (a.bottomRight - b.bottomRight).distance < 1;
}

/// The corners of [object] when it draws like a card, else null.
BorderRadius? cardShapeOf(RenderBox object) {
  final size = object.size;
  if (object is RenderDecoratedBox) {
    return _decorationShape(object.decoration, size);
  }
  if (object is RenderPhysicalModel) {
    if (object.color.a == 0) return null;
    final corners = object.shape == BoxShape.circle
        ? BorderRadius.circular(size.shortestSide / 2)
        : object.borderRadius?.resolve(TextDirection.ltr) ?? BorderRadius.zero;
    if (corners == BorderRadius.zero && object.elevation == 0) return null;
    return corners;
  }
  if (object is RenderPhysicalShape) {
    if (object.color.a == 0) return null;
    final clipper = object.clipper;
    if (clipper is ShapeBorderClipper) {
      final corners = _borderShape(clipper.shape, size);
      if (corners == null) return null;
      if (corners == BorderRadius.zero && object.elevation == 0) return null;
      return corners;
    }
    return null;
  }
  if (object is RenderCustomPaint) {
    return _paintedShape(object.painter, size) ??
        _paintedShape(object.foregroundPainter, size);
  }
  return null;
}

BorderRadius? _decorationShape(Decoration decoration, Size size) {
  if (decoration is BoxDecoration) {
    final filled =
        (decoration.color?.a ?? 0) > 0 || decoration.gradient != null;
    final border = decoration.border;
    final outlined = border != null && border.isUniform
        ? border.top.style != BorderStyle.none && border.top.width > 0
        : border != null;
    final shadowed = decoration.boxShadow?.isNotEmpty ?? false;
    if (!filled && !outlined && !shadowed) return null;
    final corners = decoration.shape == BoxShape.circle
        ? BorderRadius.circular(size.shortestSide / 2)
        : decoration.borderRadius?.resolve(TextDirection.ltr) ??
              BorderRadius.zero;
    // A plain block of colour is a band of the page, not a card.
    if (corners == BorderRadius.zero && !outlined && !shadowed) return null;
    return corners;
  }
  if (decoration is ShapeDecoration) {
    final filled =
        (decoration.color?.a ?? 0) > 0 || decoration.gradient != null;
    final shadowed = decoration.shadows?.isNotEmpty ?? false;
    final corners = _borderShape(decoration.shape, size);
    if (corners == null) return null;
    final outlined =
        decoration.shape is OutlinedBorder &&
        (decoration.shape as OutlinedBorder).side.style != BorderStyle.none;
    if (!filled && !outlined && !shadowed) return null;
    if (corners == BorderRadius.zero && !outlined && !shadowed) return null;
    return corners;
  }
  return null;
}

BorderRadius? _borderShape(ShapeBorder shape, Size size) => switch (shape) {
  RoundedRectangleBorder(:final borderRadius) ||
  ContinuousRectangleBorder(:final borderRadius) ||
  RoundedSuperellipseBorder(
    :final borderRadius,
  ) => borderRadius.resolve(TextDirection.ltr),
  StadiumBorder() => BorderRadius.circular(size.shortestSide / 2),
  CircleBorder() => BorderRadius.circular(size.shortestSide / 2),
  _ => null,
};

/// Painters are asked once per instance and size; most are rebuilt only
/// when what they draw changes.
final Expando<_PaintedAnswer> _painted = Expando(
  'screenshot_composer card probe',
);

class _PaintedAnswer {
  const _PaintedAnswer(this.size, this.corners);

  final Size size;
  final BorderRadius? corners;
}

BorderRadius? _paintedShape(CustomPainter? painter, Size size) {
  if (painter == null) return null;
  final cached = _painted[painter];
  if (cached != null && cached.size == size) return cached.corners;
  final canvas = _ProbeCanvas();
  try {
    painter.paint(canvas, size);
  } on _Enough {
    // Seen what it starts with.
  } catch (_) {
    // A painter that needs a real canvas is not a card.
  }
  final corners = canvas.cardShape(size);
  _painted[painter] = _PaintedAnswer(size, corners);
  return corners;
}

class _Enough implements Exception {
  const _Enough();
}

/// Watches the first strokes of a painter. A card paints its own box
/// first: a filled or outlined rectangle the size of the widget.
class _ProbeCanvas implements ui.Canvas {
  static const _strokesToSee = 3;

  final List<(ui.RRect, ui.Paint)> _shapes = [];
  int _strokes = 0;
  bool _moved = false;

  BorderRadius? cardShape(Size size) {
    if (_moved) return null;
    final box = Offset.zero & size;
    for (final (shape, paint) in _shapes) {
      if (paint.color.a == 0 && paint.shader == null) continue;
      final outer = shape.outerRect;
      // Within a point and a half of the box on every side: a hairline
      // border is drawn half a point inside.
      if ((outer.left - box.left).abs() > 1.5 ||
          (outer.top - box.top).abs() > 1.5 ||
          (outer.right - box.right).abs() > 1.5 ||
          (outer.bottom - box.bottom).abs() > 1.5) {
        continue;
      }
      return BorderRadius.only(
        topLeft: shape.tlRadius,
        topRight: shape.trRadius,
        bottomRight: shape.brRadius,
        bottomLeft: shape.blRadius,
      );
    }
    return null;
  }

  void _stroke([ui.RRect? shape, ui.Paint? paint]) {
    if (shape != null && paint != null) _shapes.add((shape, paint));
    if (++_strokes >= _strokesToSee) throw const _Enough();
  }

  @override
  void drawRRect(ui.RRect rrect, ui.Paint paint) => _stroke(rrect, paint);

  @override
  void drawRect(ui.Rect rect, ui.Paint paint) =>
      _stroke(ui.RRect.fromRectAndRadius(rect, Radius.zero), paint);

  @override
  void drawDRRect(ui.RRect outer, ui.RRect inner, ui.Paint paint) =>
      _stroke(outer, paint);

  @override
  void drawRSuperellipse(ui.RSuperellipse rse, ui.Paint paint) => _stroke(
    ui.RRect.fromLTRBAndCorners(
      rse.left,
      rse.top,
      rse.right,
      rse.bottom,
      topLeft: rse.tlRadius,
      topRight: rse.trRadius,
      bottomRight: rse.brRadius,
      bottomLeft: rse.blRadius,
    ),
    paint,
  );

  @override
  void translate(double dx, double dy) {
    if (dx != 0 || dy != 0) _moved = true;
  }

  @override
  void scale(double sx, [double? sy]) => _moved = true;

  @override
  void rotate(double radians) => _moved = true;

  @override
  void skew(double sx, double sy) => _moved = true;

  @override
  void transform(Float64List matrix4) => _moved = true;

  @override
  void save() {}

  @override
  void restore() {}

  @override
  void saveLayer(ui.Rect? bounds, ui.Paint paint) {}

  @override
  int getSaveCount() => 1;

  @override
  void clipRect(
    ui.Rect rect, {
    ui.ClipOp clipOp = ui.ClipOp.intersect,
    bool doAntiAlias = true,
  }) {}

  @override
  void clipRRect(ui.RRect rrect, {bool doAntiAlias = true}) {}

  @override
  void clipPath(ui.Path path, {bool doAntiAlias = true}) {}

  /// Any other drawing counts as a stroke that is not a box.
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.isMethod &&
        invocation.memberName.toString().contains('draw')) {
      _stroke();
    }
    return null;
  }
}
