import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'components.dart';
import 'layout.dart';
import 'scope.dart';

/// Fills the shot. Its children are [Piece]s and [Lift]s, drawn in order.
///
/// Every device screen on it gets its components (see [ComponentRule])
/// over everything else, unless [components] is false.
class Artboard extends StatelessWidget {
  const Artboard({
    super.key,
    this.background = const SizedBox.shrink(),
    this.components = true,
    required this.children,
  });

  final bool components;

  /// Drawn first, edge to edge. Not a piece: it cannot be moved by hand.
  final Widget background;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Positioned.fill(child: background),
      ...children,
      if (components) const ScreenComponents(),
    ],
  );
}

/// How a piece is placed: the effect file's own values with the layout
/// file's adjustment already added.
@immutable
class PiecePose {
  const PiecePose({
    this.shift = Offset.zero,
    this.scale = 1,
    this.rotation = 0,
    this.tiltX = 0,
    this.tiltY = 0,
    this.perspective = 3600,
    this.pivot = Alignment.center,
    this.base,
    this.phoneTilt = 1,
  });

  final Offset shift;
  final double scale;
  final double rotation;
  final double tiltX;
  final double tiltY;

  /// Viewer distance in artboard pixels. Smaller leans harder.
  final double perspective;
  final Alignment pivot;

  /// Maps the child's box into the parent before anything else. A lift
  /// uses it to start exactly where the widget sits on the device.
  final Matrix4? base;

  /// How much of [base]'s orientation, 3D tilt, skew and perspective this
  /// piece keeps, from 0 (flat, upright at the device's scale) to 1 (the
  /// full [base] matrix). Ignored when [base] is null.
  final double phoneTilt;

  PiecePose plus(PieceDelta delta) => PiecePose(
    shift: shift + Offset(delta.dx, delta.dy),
    scale: scale * delta.scale,
    rotation: rotation + delta.rotation,
    tiltX: tiltX + delta.tiltX,
    tiltY: tiltY + delta.tiltY,
    perspective: perspective,
    pivot: pivot,
    base: base,
    phoneTilt: (delta.phoneTilt ?? phoneTilt).clamp(0.0, 1.0),
  );

  Matrix4 matrixFor(Size size) {
    final rawBase = this.base ?? Matrix4.identity();
    final pivotLocal = pivot.alongSize(size);
    final centre = MatrixUtils.transformPoint(rawBase, pivotLocal);
    final base = this.base == null || phoneTilt >= 1
        ? rawBase
        : _blendBaseMatrix(
            rawBase,
            pivotLocal,
            centre,
            phoneTilt.clamp(0.0, 1.0),
          );
    const toRadians = math.pi / 180;
    final spin = Matrix4.identity();
    if (tiltX != 0 || tiltY != 0) spin.setEntry(3, 2, -1 / perspective);
    if (tiltY != 0) spin.rotateY(tiltY * toRadians);
    if (tiltX != 0) spin.rotateX(tiltX * toRadians);
    if (rotation != 0) spin.rotateZ(rotation * toRadians);
    if (scale != 1) spin.scaleByDouble(scale, scale, 1, 1);
    return Matrix4.translationValues(
        centre.dx + shift.dx,
        centre.dy + shift.dy,
        0,
      )
      ..multiply(spin)
      ..translateByDouble(-centre.dx, -centre.dy, 0, 1)
      ..multiply(base);
  }

  /// Blends any projective 4x4 matrix [base] around [pivotLocal] -> [centre]
  /// from an upright uniform-scale flat frame at [t] = 0 to [base] at [t] = 1.
  ///
  /// Uses a general 3D polar/QR + perspective decomposition with quaternion
  /// slerp, so arbitrary matrix transforms on the device (3D tilt, rotation,
  /// perspective, skew) flatten smoothly around the element's centre without
  /// shrinking or collapsing mid-way.
  static Matrix4 _blendBaseMatrix(
    Matrix4 base,
    Offset pivotLocal,
    Offset centre,
    double t,
  ) {
    // Centre the matrix at pivotLocal -> (0, 0) in artboard space.
    final local = Matrix4.translationValues(-centre.dx, -centre.dy, 0)
      ..multiply(base)
      ..translateByDouble(pivotLocal.dx, pivotLocal.dy, 0, 1);
    final w3 = local.entry(3, 3);
    if (w3.abs() < 1e-12) return base;
    final invW = 1.0 / w3;
    double m(int row, int col) => local.entry(row, col) * invW;

    // Exact identity for any matrix with m(3,3) == 1:
    //   [[A, tv], [rv^T, 1]] == [[I, tv], [0, 1]] * [[A - tv*rv^T, 0], [rv^T, 1]]
    final tx = m(0, 3);
    final ty = m(1, 3);
    final tz = m(2, 3);
    final rx = m(3, 0);
    final ry = m(3, 1);
    final rz = m(3, 2);

    // Linear 3x3 part B = A - tv * rv^T, stored as columns c0, c1, c2.
    var c0x = m(0, 0) - tx * rx;
    var c0y = m(1, 0) - ty * rx;
    var c0z = m(2, 0) - tz * rx;

    var c1x = m(0, 1) - tx * ry;
    var c1y = m(1, 1) - ty * ry;
    var c1z = m(2, 1) - tz * ry;

    var c2x = m(0, 2) - tx * rz;
    var c2y = m(1, 2) - ty * rz;
    var c2z = m(2, 2) - tz * rz;

    // Gram-Schmidt decomposition: B = R * Skew * Diag(sx, sy, sz).
    var sx = math.sqrt(c0x * c0x + c0y * c0y + c0z * c0z);
    if (sx < 1e-9) return base;
    c0x /= sx;
    c0y /= sx;
    c0z /= sx;

    var skewXY = c0x * c1x + c0y * c1y + c0z * c1z;
    c1x -= c0x * skewXY;
    c1y -= c0y * skewXY;
    c1z -= c0z * skewXY;

    var sy = math.sqrt(c1x * c1x + c1y * c1y + c1z * c1z);
    if (sy < 1e-9) return base;
    c1x /= sy;
    c1y /= sy;
    c1z /= sy;
    skewXY /= sy;

    var skewXZ = c0x * c2x + c0y * c2y + c0z * c2z;
    c2x -= c0x * skewXZ;
    c2y -= c0y * skewXZ;
    c2z -= c0z * skewXZ;

    var skewYZ = c1x * c2x + c1y * c2y + c1z * c2z;
    c2x -= c1x * skewYZ;
    c2y -= c1y * skewYZ;
    c2z -= c1z * skewYZ;

    var sz = math.sqrt(c2x * c2x + c2y * c2y + c2z * c2z);
    if (sz < 1e-9) {
      // Degenerate Z column (e.g. a 2D-projected matrix): complete the basis.
      c2x = c0y * c1z - c0z * c1y;
      c2y = c0z * c1x - c0x * c1z;
      c2z = c0x * c1y - c0y * c1x;
      sz = 1;
      skewXZ = 0;
      skewYZ = 0;
    } else {
      c2x /= sz;
      c2y /= sz;
      c2z /= sz;
      skewXZ /= sz;
      skewYZ /= sz;
    }

    // Ensure right-handed rotation matrix (det(R) == +1).
    final crossX = c1y * c2z - c1z * c2y;
    final crossY = c1z * c2x - c1x * c2z;
    final crossZ = c1x * c2y - c1y * c2x;
    if (c0x * crossX + c0y * crossY + c0z * crossZ < 0) {
      sx = -sx;
      sy = -sy;
      sz = -sz;
      c0x = -c0x;
      c0y = -c0y;
      c0z = -c0z;
      c1x = -c1x;
      c1y = -c1y;
      c1z = -c1z;
      c2x = -c2x;
      c2y = -c2y;
      c2z = -c2z;
    }

    final sFlat = math.sqrt((sx * sy).abs());
    if (t <= 0) {
      return Matrix4.translationValues(centre.dx, centre.dy, 0)
        ..scaleByDouble(sFlat, sFlat, 1, 1)
        ..translateByDouble(-pivotLocal.dx, -pivotLocal.dy, 0, 1);
    }

    // Rotation matrix R = [c0, c1, c2] -> unit quaternion -> slerp(I, q, t).
    final (qx, qy, qz, qw) = _rotationToQuaternion(
      c0x,
      c1x,
      c2x,
      c0y,
      c1y,
      c2y,
      c0z,
      c1z,
      c2z,
    );
    final (ix, iy, iz, iw) = _slerpFromIdentity(qx, qy, qz, qw, t);

    final r00 = 1 - 2 * (iy * iy + iz * iz);
    final r01 = 2 * (ix * iy - iz * iw);
    final r02 = 2 * (ix * iz + iy * iw);
    final r10 = 2 * (ix * iy + iz * iw);
    final r11 = 1 - 2 * (ix * ix + iz * iz);
    final r12 = 2 * (iy * iz - ix * iw);
    final r20 = 2 * (ix * iz - iy * iw);
    final r21 = 2 * (iy * iz + ix * iw);
    final r22 = 1 - 2 * (ix * ix + iy * iy);

    final sxT = sFlat + (sx - sFlat) * t;
    final syT = sFlat + (sy - sFlat) * t;
    final szT = 1.0 + (sz - 1.0) * t;
    final sxyT = skewXY * t;
    final sxzT = skewXZ * t;
    final syzT = skewYZ * t;

    // Skew * Diag(sxT, syT, szT):
    //   [ sxT,  sxyT * syT,  sxzT * szT ]
    //   [   0,         syT,  syzT * szT ]
    //   [   0,           0,         szT ]
    final k00 = sxT;
    final k01 = sxyT * syT;
    final k02 = sxzT * szT;
    final k11 = syT;
    final k12 = syzT * szT;
    final k22 = szT;

    // Bt = Rt * (Skew * Scale).
    final b00 = r00 * k00;
    final b01 = r00 * k01 + r01 * k11;
    final b02 = r00 * k02 + r01 * k12 + r02 * k22;
    final b10 = r10 * k00;
    final b11 = r10 * k01 + r11 * k11;
    final b12 = r10 * k02 + r11 * k12 + r12 * k22;
    final b20 = r20 * k00;
    final b21 = r20 * k01 + r21 * k11;
    final b22 = r20 * k02 + r21 * k12 + r22 * k22;

    final txT = tx * t;
    final tyT = ty * t;
    final tzT = tz * t;
    final rxT = rx * t;
    final ryT = ry * t;
    final rzT = rz * t;

    // Reassemble Lt = [[I, tvT], [0, 1]] * [[Bt, 0], [rvT^T, 1]] (column-major).
    final blended = Matrix4(
      b00 + txT * rxT,
      b10 + tyT * rxT,
      b20 + tzT * rxT,
      rxT,
      b01 + txT * ryT,
      b11 + tyT * ryT,
      b21 + tzT * ryT,
      ryT,
      b02 + txT * rzT,
      b12 + tyT * rzT,
      b22 + tzT * rzT,
      rzT,
      txT,
      tyT,
      tzT,
      1,
    );

    return Matrix4.translationValues(centre.dx, centre.dy, 0)
      ..multiply(blended)
      ..translateByDouble(-pivotLocal.dx, -pivotLocal.dy, 0, 1);
  }

  static (double, double, double, double) _rotationToQuaternion(
    double r00,
    double r01,
    double r02,
    double r10,
    double r11,
    double r12,
    double r20,
    double r21,
    double r22,
  ) {
    final trace = r00 + r11 + r22;
    if (trace > 0) {
      final s = math.sqrt(trace + 1.0) * 2;
      return ((r21 - r12) / s, (r02 - r20) / s, (r10 - r01) / s, 0.25 * s);
    }
    if (r00 > r11 && r00 > r22) {
      final s = math.sqrt(1.0 + r00 - r11 - r22) * 2;
      return (0.25 * s, (r01 + r10) / s, (r02 + r20) / s, (r21 - r12) / s);
    }
    if (r11 > r22) {
      final s = math.sqrt(1.0 + r11 - r00 - r22) * 2;
      return ((r01 + r10) / s, 0.25 * s, (r12 + r21) / s, (r02 - r20) / s);
    }
    final s = math.sqrt(1.0 + r22 - r00 - r11) * 2;
    return ((r02 + r20) / s, (r12 + r21) / s, 0.25 * s, (r10 - r01) / s);
  }

  static (double, double, double, double) _slerpFromIdentity(
    double x,
    double y,
    double z,
    double w,
    double t,
  ) {
    if (w < 0) {
      x = -x;
      y = -y;
      z = -z;
      w = -w;
    }
    final len = math.sqrt(x * x + y * y + z * z + w * w);
    if (len > 0) {
      x /= len;
      y /= len;
      z /= len;
      w /= len;
    }
    final clampedW = w.clamp(-1.0, 1.0);
    final theta = math.acos(clampedW);
    if (theta < 1e-6) {
      final nx = x * t;
      final ny = y * t;
      final nz = z * t;
      final nw = 1.0;
      final n = math.sqrt(nx * nx + ny * ny + nz * nz + nw * nw);
      return (nx / n, ny / n, nz / n, nw / n);
    }
    final s = math.sin(theta * t) / math.sin(theta);
    return (x * s, y * s, z * s, math.cos(theta * t));
  }

  @override
  bool operator ==(Object other) =>
      other is PiecePose &&
      other.shift == shift &&
      other.scale == scale &&
      other.rotation == rotation &&
      other.tiltX == tiltX &&
      other.tiltY == tiltY &&
      other.perspective == perspective &&
      other.pivot == pivot &&
      other.base == base &&
      other.phoneTilt == phoneTilt;

  @override
  int get hashCode => Object.hash(
    shift,
    scale,
    rotation,
    tiltX,
    tiltY,
    perspective,
    pivot,
    phoneTilt,
  );
}

/// A named element of a shot that can be moved, turned and scaled by hand.
///
/// The effect file says where the piece belongs ([left], [top], [scale],
/// [rotation]). `shots/<id>.layout.json` holds what a person changed on
/// top of that, under this piece's [id]. Must be a child of an [Artboard].
class Piece extends StatelessWidget {
  const Piece({
    super.key,
    required this.id,
    this.left,
    this.top,
    this.right,
    this.bottom,
    this.width,
    this.height,
    this.scale = 1,
    this.rotation = 0,
    this.tiltX = 0,
    this.tiltY = 0,
    this.perspective = 3600,
    this.pivot = Alignment.center,
    required this.child,
  });

  /// Unique in the shot. Lower snake case, as it is a key in the layout file.
  final String id;

  final double? left;
  final double? top;
  final double? right;
  final double? bottom;
  final double? width;
  final double? height;

  final double scale;

  /// Degrees, clockwise.
  final double rotation;

  /// Degrees of 3D lean about the horizontal and vertical axis.
  final double tiltX;
  final double tiltY;
  final double perspective;

  /// The point that stays put when the piece turns or scales.
  final Alignment pivot;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final pose = PiecePose(
      scale: scale,
      rotation: rotation,
      tiltX: tiltX,
      tiltY: tiltY,
      perspective: perspective,
      pivot: pivot,
    ).plus(layoutDeltaOf(context, id));
    return Positioned(
      left: left ?? (right == null ? 0 : null),
      top: top ?? (bottom == null ? 0 : null),
      right: right,
      bottom: bottom,
      width: width,
      height: height,
      child: PieceTransform(
        id: id,
        pose: pose,
        child: _PieceRoot(id: id, child: child),
      ),
    );
  }
}

/// Tells the shot where a piece's content is, and holds its time.
class _PieceRoot extends StatefulWidget {
  const _PieceRoot({required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  State<_PieceRoot> createState() => _PieceRootState();
}

class _PieceRootState extends State<_PieceRoot> {
  ShotController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = ShotScope.of(context);
    if (identical(controller, _controller)) return;
    _leave();
    _controller = controller;
    controller.frame.addListener(_onFrame);
  }

  @override
  void didUpdateWidget(_PieceRoot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) _leave(id: oldWidget.id);
  }

  @override
  void dispose() {
    _leave();
    super.dispose();
  }

  void _leave({String? id}) {
    final controller = _controller;
    if (controller == null) return;
    if (id == null) controller.frame.removeListener(_onFrame);
    final key = id ?? widget.id;
    if (identical(controller.pieceRoots[key], context)) {
      controller.pieceRoots.remove(key);
    }
  }

  void _onFrame() {
    if (!mounted) return;
    _controller?.holdTimeOf(widget.id, context as Element);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Applies a [PiecePose] and marks the render tree so hosts can find the
/// piece, outline it and report where it ended up.
class PieceTransform extends SingleChildRenderObjectWidget {
  const PieceTransform({
    super.key,
    required this.id,
    required this.pose,
    this.kind = 'piece',
    this.homePhoneTilt = 1,
    super.child,
  });

  final String id;
  final PiecePose pose;
  final String kind;

  /// The effect file's own `phoneTilt` before any layout override.
  final double homePhoneTilt;

  @override
  RenderPiece createRenderObject(BuildContext context) =>
      RenderPiece(id: id, pose: pose, kind: kind, homePhoneTilt: homePhoneTilt);

  @override
  void updateRenderObject(BuildContext context, RenderPiece renderObject) {
    renderObject
      ..id = id
      ..kind = kind
      ..homePhoneTilt = homePhoneTilt
      ..pose = pose;
  }
}

class RenderPiece extends RenderProxyBox {
  RenderPiece({
    required this.id,
    required PiecePose pose,
    required this.kind,
    this.homePhoneTilt = 1,
  }) : _pose = pose;

  String id;
  String kind;
  double homePhoneTilt;

  PiecePose _pose;
  PiecePose get pose => _pose;
  set pose(PiecePose value) {
    if (value == _pose) return;
    _pose = value;
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  Matrix4 get matrix => _pose.matrixFor(size);

  /// Maps the piece's drawn content into [ancestor]'s coordinates.
  Matrix4 contentTransformTo(RenderObject ancestor) =>
      getTransformTo(ancestor)..multiply(matrix);

  /// The four corners of the drawn piece in [ancestor]'s coordinates.
  List<Offset> quadIn(RenderObject ancestor) {
    final transform = contentTransformTo(ancestor);
    return [
      for (final corner in [
        Offset.zero,
        Offset(size.width, 0),
        Offset(size.width, size.height),
        Offset(0, size.height),
      ])
        MatrixUtils.transformPoint(transform, corner),
    ];
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child == null) return;
    layer = context.pushTransform(
      needsCompositing,
      offset,
      matrix,
      super.paint,
      oldLayer: layer as TransformLayer?,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.multiply(matrix);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      hitTestChildren(result, position: position);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return result.addWithPaintTransform(
      transform: matrix,
      position: position,
      hitTest: (result, position) =>
          super.hitTestChildren(result, position: position),
    );
  }
}

/// Every piece under [root], in paint order (later is on top).
List<RenderPiece> piecesUnder(RenderObject root) {
  final found = <RenderPiece>[];
  void visit(RenderObject object) {
    if (object is RenderPiece) found.add(object);
    // A device screen holds the whole app. No piece lives inside one.
    if (object is RenderPieceBarrier) return;
    object.visitChildren(visit);
  }

  visit(root);
  return found;
}

/// Stops the piece search from walking a whole app's render tree.
class PieceBarrier extends SingleChildRenderObjectWidget {
  const PieceBarrier({super.key, super.child});

  @override
  RenderPieceBarrier createRenderObject(BuildContext context) =>
      RenderPieceBarrier();
}

class RenderPieceBarrier extends RenderProxyBox {}
