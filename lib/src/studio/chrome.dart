import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The studio's own look: quiet and dark, so the shots carry the colour.
abstract final class StudioColors {
  static const board = Color(0xFF1B1C1F);
  static const artboard = Color(0xFF101113);
  static const panel = Color(0xFF232429);
  static const rule = Color(0xFF34363C);
  static const text = Color(0xFFE6E7EA);
  static const textDim = Color(0xFF9A9DA6);
  static const accent = Color(0xFF4C9BFF);
  static const warn = Color(0xFFFFB454);
  static const button = Color(0xFF30323A);
}

class StudioBar extends StatelessWidget {
  const StudioBar({
    super.key,
    required this.title,
    required this.zoom,
    required this.actions,
    this.status,
    this.setting,
  });

  final String title;
  final double zoom;
  final List<Widget> actions;
  final String? status;

  /// A choice for the whole set, after the title: the backdrop picker.
  final Widget? setting;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: const BoxDecoration(
        color: StudioColors.panel,
        border: Border(bottom: BorderSide(color: StudioColors.rule)),
      ),
      child: Row(
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 10),
          const Text(
            'Screenshot Composer',
            style: TextStyle(color: StudioColors.textDim),
          ),
          if (setting case final setting?) ...[
            const SizedBox(width: 28),
            setting,
          ],
          const SizedBox(width: 20),
          Expanded(
            child: Text(
              status ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: StudioColors.textDim),
            ),
          ),
          Text(
            '${(zoom * 100).round()}%',
            style: const TextStyle(
              color: StudioColors.textDim,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(width: 14),
          for (final action in actions)
            Padding(padding: const EdgeInsets.only(left: 8), child: action),
        ],
      ),
    );
  }
}

class StudioButton extends StatefulWidget {
  const StudioButton({
    super.key,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String label;

  /// Null draws the button as unavailable.
  final VoidCallback? onTap;
  final bool primary;

  @override
  State<StudioButton> createState() => _StudioButtonState();
}

class _StudioButtonState extends State<StudioButton> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final base = widget.primary ? StudioColors.accent : StudioColors.button;
    final fill = !enabled
        ? StudioColors.button.withValues(alpha: 0.45)
        : _down
        ? Color.lerp(base, const Color(0xFF000000), 0.18)!
        : _hover
        ? Color.lerp(base, const Color(0xFFFFFFFF), 0.10)!
        : base;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() {
        _hover = false;
        _down = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: enabled ? () => setState(() => _down = false) : null,
        onTapUp: enabled ? (_) => setState(() => _down = false) : null,
        onTap: widget.onTap,
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              fontWeight: FontWeight.w500,
              color: !enabled
                  ? StudioColors.textDim
                  : widget.primary
                  ? const Color(0xFF06121F)
                  : StudioColors.text,
            ),
          ),
        ),
      ),
    );
  }
}

/// One choice among a few, as a row of segments with a [label] before it.
class StudioPicker<T> extends StatelessWidget {
  const StudioPicker({
    super.key,
    required this.label,
    required this.options,
    required this.value,
    required this.onPick,
  });

  final String label;

  /// Each option and what the picker calls it.
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onPick;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: const TextStyle(color: StudioColors.textDim)),
        const SizedBox(width: 10),
        Container(
          height: 28,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: StudioColors.artboard,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: StudioColors.rule),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (option, name) in options)
                _Segment(
                  label: name,
                  picked: option == value,
                  onTap: () => onPick(option),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Segment extends StatefulWidget {
  const _Segment({
    required this.label,
    required this.picked,
    required this.onTap,
  });

  final String label;
  final bool picked;
  final VoidCallback onTap;

  @override
  State<_Segment> createState() => _SegmentState();
}

class _SegmentState extends State<_Segment> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final picked = widget.picked;
    return MouseRegion(
      cursor: picked ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: picked ? null : widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: picked
                ? StudioColors.accent
                : _hover
                ? StudioColors.button
                : null,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              fontWeight: FontWeight.w500,
              color: picked
                  ? const Color(0xFF06121F)
                  : _hover
                  ? StudioColors.text
                  : StudioColors.textDim,
            ),
          ),
        ),
      ),
    );
  }
}

/// The inspector on the right.
class StudioPanel extends StatelessWidget {
  const StudioPanel({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 280,
      decoration: const BoxDecoration(
        color: StudioColors.panel,
        border: Border(left: BorderSide(color: StudioColors.rule)),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    );
  }
}

class PanelHeading extends StatelessWidget {
  const PanelHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      text,
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    ),
  );
}

class PanelText extends StatelessWidget {
  const PanelText(this.text, {super.key, this.warn = false});

  final String text;
  final bool warn;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: TextStyle(
        color: warn ? StudioColors.warn : StudioColors.textDim,
        height: 1.5,
      ),
    ),
  );
}

class PanelValue extends StatelessWidget {
  const PanelValue(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 78,
          child: Text(
            label,
            style: const TextStyle(color: StudioColors.textDim),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    ),
  );
}

class PanelRule extends StatelessWidget {
  const PanelRule({super.key});

  @override
  Widget build(BuildContext context) => Container(
    height: 1,
    margin: const EdgeInsets.symmetric(vertical: 14),
    color: StudioColors.rule,
  );
}

/// A 0%–100% mouse slider for the inspector, with quick snap ends.
class StudioSlider extends StatefulWidget {
  const StudioSlider({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.onStart,
    this.onEnd,
    this.minLabel = 'None',
    this.maxLabel = 'Phone',
  });

  final String label;

  /// Normalized value from 0 to 1.
  final double value;
  final VoidCallback? onStart;
  final ValueChanged<double> onChanged;
  final VoidCallback? onEnd;
  final String minLabel;
  final String maxLabel;

  @override
  State<StudioSlider> createState() => _StudioSliderState();
}

class _StudioSliderState extends State<StudioSlider> {
  static const double _thumbRadius = 6.5;

  bool _dragging = false;
  bool _hover = false;

  double _valueFor(double dx, double width) {
    final usable = math.max(1.0, width - _thumbRadius * 2);
    final raw = ((dx - _thumbRadius) / usable).clamp(0.0, 1.0);
    final step = HardwareKeyboard.instance.isShiftPressed ? 0.05 : 0.01;
    return ((raw / step).round() * step).clamp(0.0, 1.0);
  }

  void _pickEnd(double target) {
    widget.onStart?.call();
    widget.onChanged(target);
    widget.onEnd?.call();
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.value.clamp(0.0, 1.0);
    final percent = '${(value * 100).round()}%';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.label,
                  style: const TextStyle(color: StudioColors.textDim),
                ),
              ),
              Text(
                percent,
                style: const TextStyle(
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              return MouseRegion(
                cursor: _dragging
                    ? SystemMouseCursors.grabbing
                    : SystemMouseCursors.click,
                onEnter: (_) => setState(() => _hover = true),
                onExit: (_) => setState(() => _hover = false),
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (event) {
                    if (event.buttons != kPrimaryButton) return;
                    setState(() => _dragging = true);
                    widget.onStart?.call();
                    widget.onChanged(_valueFor(event.localPosition.dx, width));
                  },
                  onPointerMove: (event) {
                    if (!_dragging) return;
                    widget.onChanged(_valueFor(event.localPosition.dx, width));
                  },
                  onPointerUp: (_) {
                    if (!_dragging) return;
                    setState(() => _dragging = false);
                    widget.onEnd?.call();
                  },
                  onPointerCancel: (_) {
                    if (!_dragging) return;
                    setState(() => _dragging = false);
                    widget.onEnd?.call();
                  },
                  child: SizedBox(
                    height: 22,
                    child: CustomPaint(
                      painter: _SliderPainter(
                        value: value,
                        thumbRadius: _thumbRadius,
                        active: _dragging || _hover,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _SliderEndLabel(
                label: '${widget.minLabel} (0%)',
                active: value <= 0.001,
                onTap: () => _pickEnd(0),
              ),
              _SliderEndLabel(
                label: '${widget.maxLabel} (100%)',
                active: value >= 0.999,
                onTap: () => _pickEnd(1),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SliderEndLabel extends StatefulWidget {
  const _SliderEndLabel({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  State<_SliderEndLabel> createState() => _SliderEndLabelState();
}

class _SliderEndLabelState extends State<_SliderEndLabel> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text(
            widget.label,
            style: TextStyle(
              fontSize: 10.5,
              color: widget.active || _hover
                  ? StudioColors.text
                  : StudioColors.textDim,
            ),
          ),
        ),
      ),
    );
  }
}

class _SliderPainter extends CustomPainter {
  const _SliderPainter({
    required this.value,
    required this.thumbRadius,
    required this.active,
  });

  final double value;
  final double thumbRadius;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final left = thumbRadius;
    final right = math.max(left, size.width - thumbRadius);
    final thumbX = left + (right - left) * value;

    const trackHeight = 5.0;
    final trackRect = RRect.fromRectAndRadius(
      Rect.fromLTRB(left, cy - trackHeight / 2, right, cy + trackHeight / 2),
      const Radius.circular(trackHeight / 2),
    );
    canvas.drawRRect(trackRect, Paint()..color = StudioColors.artboard);
    canvas.drawRRect(
      trackRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = StudioColors.rule,
    );

    if (thumbX > left) {
      final fillRect = RRect.fromRectAndRadius(
        Rect.fromLTRB(left, cy - trackHeight / 2, thumbX, cy + trackHeight / 2),
        const Radius.circular(trackHeight / 2),
      );
      canvas.drawRRect(fillRect, Paint()..color = StudioColors.accent);
    }

    final radius = active ? thumbRadius : thumbRadius - 0.5;
    canvas.drawCircle(
      Offset(thumbX, cy),
      radius,
      Paint()..color = const Color(0xFFFFFFFF),
    );
    canvas.drawCircle(
      Offset(thumbX, cy),
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = StudioColors.accent,
    );
  }

  @override
  bool shouldRepaint(_SliderPainter oldDelegate) =>
      oldDelegate.value != value || oldDelegate.active != active;
}

/// Shown on an artboard that has nothing to draw yet.
class ShotMessage extends StatelessWidget {
  const ShotMessage(this.text, {super.key, this.scale = 1});

  final String text;

  /// Keeps the text readable when the board is zoomed far out.
  final double scale;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: EdgeInsets.all(24 * scale),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 13 * scale, color: StudioColors.textDim),
      ),
    ),
  );
}

/// The outline and handles of the selected piece, in window coordinates.
class SelectionPainter extends CustomPainter {
  const SelectionPainter({
    required this.quad,
    required this.rotateHandle,
    required this.frame,
    required this.components,
    required this.time,
  });

  /// The selected piece's corners, asked for at paint time.
  final List<Offset>? Function() quad;

  /// Where the turning handle sits for a given set of corners.
  final Offset Function(List<Offset> quad) rotateHandle;

  /// The selected shot's artboard.
  final Rect? frame;

  /// Outlines of the components on the shots in view.
  final List<List<Offset>> Function() components;

  /// The moment the selected piece shows, while it is being picked.
  final double? Function() time;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = this.frame;
    if (frame != null) {
      canvas.drawRect(
        frame.inflate(1),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = StudioColors.accent.withValues(alpha: 0.55),
      );
    }
    final dash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = StudioColors.accent.withValues(alpha: 0.7);
    for (final outline in components()) {
      _dashed(canvas, outline, dash);
    }
    final quad = this.quad();
    if (quad == null) return;
    final time = this.time();
    if (time != null) return _paintTime(canvas, quad, time);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = StudioColors.accent;
    canvas.drawPath(Path()..addPolygon(quad, true), line);

    final handle = rotateHandle(quad);
    canvas.drawLine((quad[0] + quad[1]) / 2, handle, line);
    canvas.drawCircle(handle, 6, Paint()..color = const Color(0xFFFFFFFF));
    canvas.drawCircle(handle, 6, line);
    for (final corner in quad) {
      final square = Rect.fromCenter(center: corner, width: 9, height: 9);
      canvas.drawRect(square, Paint()..color = const Color(0xFFFFFFFF));
      canvas.drawRect(square, line);
    }
  }

  /// The outline, and under it a track with the moment marked on it.
  void _paintTime(Canvas canvas, List<Offset> quad, double time) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = StudioColors.accent;
    canvas.drawPath(Path()..addPolygon(quad, true), line);
    final start = quad[3];
    final end = quad[2];
    final along = end - start;
    final length = along.distance;
    if (length < 1) return;
    final down = Offset(-along.dy, along.dx) / length * 16;
    final a = start + down;
    final b = end + down;
    canvas.drawLine(
      a,
      b,
      Paint()
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..color = const Color(0x66FFFFFF),
    );
    final knob = Offset.lerp(a, b, time)!;
    canvas.drawLine(
      a,
      knob,
      Paint()
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..color = StudioColors.accent,
    );
    canvas.drawCircle(knob, 7, Paint()..color = const Color(0xFFFFFFFF));
    canvas.drawCircle(knob, 7, line);
    final label = TextPainter(
      text: TextSpan(
        text: 'time ${time.toStringAsFixed(3)}',
        style: const TextStyle(
          color: Color(0xFFFFFFFF),
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final at = knob + down * 0.9 - Offset(label.width / 2, 0);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (at & label.size).inflate(5),
        const Radius.circular(5),
      ),
      Paint()..color = StudioColors.accent,
    );
    label.paint(canvas, at);
    label.dispose();
  }

  static void _dashed(Canvas canvas, List<Offset> quad, Paint paint) {
    const on = 5.0;
    const off = 4.0;
    for (var i = 0; i < quad.length; i++) {
      final a = quad[i];
      final b = quad[(i + 1) % quad.length];
      final length = (b - a).distance;
      if (length == 0) continue;
      final step = (b - a) / length;
      for (var d = 0.0; d < length; d += on + off) {
        canvas.drawLine(
          a + step * d,
          a + step * math.min(d + on, length),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(SelectionPainter oldDelegate) => true;
}
