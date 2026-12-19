import 'package:flutter/widgets.dart';

import 'device.dart';
import 'pick.dart';
import 'piece.dart';
import 'scope.dart';

num _round(double value) => double.parse(value.toStringAsFixed(1));

/// Where everything in a mounted shot ended up, as plain JSON.
///
/// The render command writes it to `out/manifest.json` so an agent can
/// check a layout without reading pixels: every piece's corners, every
/// screen's place, and what needs fixing.
Map<String, Object?> describeShot(ShotController controller) {
  final artboard = controller.artboardBoundary;
  final size = controller.shot.size;
  final warnings = <String>[...controller.warnings.value];
  final pieces = <Map<String, Object?>>[];
  final seen = <String>{};

  if (artboard != null) {
    final canvas = Offset.zero & size.size;
    for (final piece in piecesUnder(artboard)) {
      if (!seen.add(piece.id)) {
        warnings.add('Two pieces share the id "${piece.id}".');
      }
      final quad = piece.quadIn(artboard);
      final bounds = _boundsOf(quad);
      // A component nobody moved is only a handle on the screen; a card
      // scrolled below the picture is not a mistake.
      if (!bounds.overlaps(canvas) && piece.kind != 'component') {
        warnings.add('Piece "${piece.id}" is outside the picture.');
      }
      final delta = controller.layout.of(piece.id);
      pieces.add({
        'id': piece.id,
        'kind': piece.kind,
        'bounds': _rect(bounds),
        'corners': [
          for (final corner in quad) [_round(corner.dx), _round(corner.dy)],
        ],
        if (!delta.isNone) 'adjusted': delta.toJson(),
      });
    }
  }
  for (final id in controller.layout.deltas.keys) {
    if (!seen.contains(id)) {
      warnings.add(
        'The layout file adjusts "$id", but the shot has no such piece.',
      );
    }
  }

  return {
    'size': [size.width.round(), size.height.round()],
    'backdrop': controller.backdrop.id,
    'pieces': pieces,
    'screens': {
      for (final entry in controller.screens.entries)
        entry.key: {
          'device': entry.value.spec.name,
          'points': [entry.value.spec.size.width, entry.value.spec.size.height],
          if (artboard != null && entry.value.contentBox != null)
            'bounds': _rect(
              MatrixUtils.transformRect(
                entry.value.contentBox!.getTransformTo(artboard),
                Offset.zero & entry.value.spec.size,
              ),
            ),
        },
    },
    'warnings': warnings,
  };
}

Rect _boundsOf(List<Offset> points) {
  var rect = Rect.fromPoints(points.first, points.first);
  for (final point in points.skip(1)) {
    rect = rect.expandToInclude(Rect.fromPoints(point, point));
  }
  return rect;
}

List<num> _rect(Rect rect) => [
  _round(rect.left),
  _round(rect.top),
  _round(rect.width),
  _round(rect.height),
];

/// Framework widgets that say nothing about the app. Left out of
/// [describeScreen] so the app's own widgets stand out.
const _plumbing = {
  'Padding',
  'Align',
  'Center',
  'Container',
  'SizedBox',
  'ConstrainedBox',
  'DecoratedBox',
  'ColoredBox',
  'Column',
  'Row',
  'Flex',
  'Expanded',
  'Flexible',
  'Stack',
  'Positioned',
  'Builder',
  'StatefulBuilder',
  'LayoutBuilder',
  'RepaintBoundary',
  'Semantics',
  'MergeSemantics',
  'ExcludeSemantics',
  'KeyedSubtree',
  'Listener',
  'MouseRegion',
  'GestureDetector',
  'RawGestureDetector',
  'IgnorePointer',
  'AbsorbPointer',
  'Opacity',
  'AnimatedOpacity',
  'FadeTransition',
  'SlideTransition',
  'ScaleTransition',
  'Transform',
  'ClipRect',
  'ClipRRect',
  'ClipPath',
  'CustomPaint',
  'AnimatedBuilder',
  'ListenableBuilder',
  'ValueListenableBuilder',
  'Material',
  'InkWell',
  'Ink',
  'DefaultTextStyle',
  'AnimatedDefaultTextStyle',
  'IconTheme',
  'Theme',
  'MediaQuery',
  'Focus',
  'FocusScope',
  'Actions',
  'Shortcuts',
  'Directionality',
  'Offstage',
  'TickerMode',
  'Visibility',
  'SafeArea',
  'Scrollable',
  'Viewport',
  'SliverPadding',
  'SliverToBoxAdapter',
  'SliverList',
  'SliverGrid',
  'CustomScrollView',
  'SingleChildScrollView',
  'ListView',
  'GridView',
  'ScrollConfiguration',
  'NotificationListener',
  'RawImage',
  'Spacer',
  'AnimatedContainer',
  'AnimatedSwitcher',
  'AnimatedSize',
  'FittedBox',
  'AspectRatio',
  'FractionallySizedBox',
  'IntrinsicHeight',
  'IntrinsicWidth',
  'LimitedBox',
  'OverflowBox',
  'Wrap',
  'Text',
  'Navigator',
  'Overlay',
  'Scaffold',
  'PrimaryScrollController',
  'PageStorage',
  'HeroControllerScope',
  'Localizations',
  'Title',
  'CheckedModeBanner',
  'Banner',
  'MaterialApp',
  'WidgetsApp',
  'ScaffoldMessenger',
  'DefaultSelectionStyle',
  'AnimatedTheme',
  'CupertinoTheme',
  'IconButtonTheme',
  'RestorationScope',
  'SharedAppData',
  'UnmanagedRestorationScope',
  'RootRestorationScope',
  'ShortcutRegistrar',
  'TapRegionSurface',
  'DefaultTextEditingShortcuts',
  'ScrollNotificationObserver',
  'NavigationToolbar',
  'PhysicalModel',
  'PhysicalShape',
  'AnimatedPhysicalModel',
  'CustomMultiChildLayout',
  'CustomSingleChildLayout',
  'Icon',
  'TextButton',
  'BackdropFilter',
  'ShaderMask',
  'ColorFiltered',
  'ImageFiltered',
  'TweenAnimationBuilder',
  'Positioned.fill',
  'PositionedDirectional',
  'AnimatedPositioned',
  'AnimatedAlign',
  'AnimatedPadding',
  'RotatedBox',
  'SizeTransition',
  'DecoratedBoxTransition',
  'AnimatedCrossFade',
  'ScrollView',
  'BoxScrollView',
  'SliverFillRemaining',
  'ClipOval',
  'AutomaticKeepAlive',
  'KeepAlive',
  'IndexedSemantics',
  'SliverMainAxisGroup',
  'BlockSemantics',
  'ModalBarrier',
  'AnimatedModalBarrier',
  'PopScope',
  'FocusTraversalGroup',
  'RichText',
};

/// The app's own widgets on a device screen, as an indented outline with
/// each one's box in screen points. This is how an agent finds what a
/// [Pick] can point at.
///
/// Hidden widgets are left out. A widget that fills the same box as the
/// line above it is left out too, unless it has a key: lifting either one
/// gives the same picture.
String describeScreen(DeviceScreenState screen, {int maxLines = 600}) {
  final root = screen.contentElement;
  final box = screen.contentBox;
  if (root == null || box == null) return '(screen not mounted)\n';
  final visible = Offset.zero & screen.spec.size;
  final shown = shownRenderObjects(box);
  final lines = <String>[];

  String boxText(Rect rect) =>
      '${rect.left.round()},${rect.top.round()} '
      '${rect.width.round()}x${rect.height.round()}';

  void visit(Element element, int depth, Rect? above) {
    if (lines.length >= maxLines) return;
    final widget = element.widget;
    final renderObject = element.renderObject;
    if (renderObject != null && !shown.contains(renderObject)) return;
    final name = widget.runtimeType.toString();
    final rect = rectOfElement(element, box);
    if (renderObject is RenderBox && rect != null) {
      if (rect.isEmpty || !rect.overlaps(visible)) return;
    }
    var nextDepth = depth;
    var nextAbove = above;
    if (rect != null) {
      final key = widget.key;
      final keyText = key is ValueKey ? ' key=${key.value}' : '';
      if (widget is RichText) {
        final text = widget.text.toPlainText().replaceAll('\n', ' ');
        if (text.trim().isNotEmpty) {
          final short = text.length > 60 ? '${text.substring(0, 57)}...' : text;
          lines.add('${'  ' * depth}"$short"  ${boxText(rect)}');
        }
      } else if (!name.startsWith('_') &&
          (keyText.isNotEmpty ||
              (!_plumbing.contains(name.split('<').first) &&
                  !_sameBox(rect, above)))) {
        lines.add('${'  ' * depth}$name$keyText  ${boxText(rect)}');
        nextDepth = depth + 1;
        nextAbove = rect;
      }
    }
    element.visitChildren((child) => visit(child, nextDepth, nextAbove));
  }

  root.visitChildren((child) => visit(child, 0, null));
  if (lines.length >= maxLines) lines.add('... (cut at $maxLines lines)');
  return '${lines.join('\n')}\n';
}

bool _sameBox(Rect rect, Rect? other) =>
    other != null &&
    (rect.topLeft - other.topLeft).distance < 0.5 &&
    (rect.bottomRight - other.bottomRight).distance < 0.5;
