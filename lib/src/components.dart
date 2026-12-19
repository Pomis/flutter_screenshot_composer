import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'cards.dart';
import 'device.dart';
import 'glass.dart';
import 'lift.dart';
import 'pick.dart';
import 'scope.dart';

/// One part of a screen that reads as its own thing.
@immutable
class FoundComponent {
  const FoundComponent({
    required this.element,
    required this.id,
    this.corners = BorderRadius.zero,
  });

  final Element element;

  /// The id before repeats get `_2`, `_3`. Lower snake case.
  final String id;

  /// Its own corners in screen points.
  final BorderRadius corners;
}

/// Decides what on a screen is a component.
///
/// The project's rule ([ScreenshotComposer.components]) runs on every device
/// screen of every shot. The default, [CardRule], takes anything that
/// draws like a card. An app with its own idea of a block subclasses this.
abstract class ComponentRule {
  const ComponentRule();

  /// No components at all.
  static const ComponentRule none = _NoComponents();

  /// The components on [screen], in tree order.
  List<FoundComponent> find(DeviceScreenState screen);
}

class _NoComponents extends ComponentRule {
  const _NoComponents();

  @override
  List<FoundComponent> find(DeviceScreenState screen) => const [];
}

/// The matches of a [Pick], named by [id].
class PickRule extends ComponentRule {
  const PickRule({required this.pick, required this.id, this.corners});

  final Pick pick;
  final String? Function(Element element) id;
  final BorderRadius Function(Element element)? corners;

  @override
  List<FoundComponent> find(DeviceScreenState screen) => [
    for (final (element, _) in screen.matchesOf(pick))
      if (id(element) case final String name)
        FoundComponent(
          element: element,
          id: name,
          corners: corners?.call(element) ?? BorderRadius.zero,
        ),
  ];
}

/// Marks the parts of a device screen that read as separate things: each
/// card of a grid, a button, a bar.
///
/// Every shot gets these on its own: an [Artboard] runs the project's
/// [ComponentRule] on each device screen. Use this widget for parts the
/// rule does not see.
///
/// A component that nobody moved changes nothing in the picture: it is a
/// handle the studio can grab. Once the layout file moves it, it is a
/// [Lift]: it leaves the page behind it and floats on [surface].
///
/// A widget that one of the shot's own [Lift]s takes, or a part inside
/// it, is skipped, so an effect file can lift one card by hand.
/// Must be a child of an [Artboard], after the piece that holds the screen.
class Components extends StatefulWidget {
  Components({
    super.key,
    required Pick pick,
    required String? Function(Element element) id,
    BorderRadius Function(Element element)? corners,
    this.screen = 'phone',
    this.surface = const GlassSurface.clear(),
    this.leave = const LiftLeave.background(),
  }) : rule = PickRule(pick: pick, id: id, corners: corners);

  const Components.rule(
    this.rule, {
    super.key,
    this.screen = 'phone',
    this.surface = const GlassSurface.clear(),
    this.leave = const LiftLeave.background(),
  });

  final ComponentRule rule;

  /// The [DeviceScreen.id] the components are on.
  final String screen;

  final LiftSurface surface;
  final LiftLeave leave;

  /// Ids from the first text inside a match, after [prefix]: a card that
  /// says "Weekly plan" becomes `card_weekly_plan`. At most the first
  /// three words.
  static String? Function(Element element) textId(String prefix) => (element) {
    // A card's text can sit beside its box in a stack, and its label on a
    // wrapper: look in everything that has the same box.
    final roots = sameBoxAround(element);
    final text =
        roots.map(firstTextUnder).nonNulls.firstOrNull ??
        roots.map(labelUnder).nonNulls.firstOrNull;
    if (text == null) return null;
    final slug = slugOf(text);
    if (slug.isEmpty) return null;
    return prefix.isEmpty ? slug : '${prefix}_$slug';
  };

  /// `"(Pro) Weekly plan, billed yearly"` becomes `pro_weekly_plan`.
  static String slugOf(String text) => text
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), ' ')
      .trim()
      .split(' ')
      .where((word) => word.isNotEmpty)
      .take(3)
      .join('_');

  /// [element] and the wrappers around it that take up the same box.
  static List<Element> sameBoxAround(Element element) {
    final box = element.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return [element];
    final roots = [element];
    var steps = 0;
    element.visitAncestorElements((ancestor) {
      final around = ancestor.renderObject;
      if (around is! RenderBox || !around.hasSize) return false;
      if ((around.size.width - box.size.width).abs() > 1 ||
          (around.size.height - box.size.height).abs() > 1) {
        return false;
      }
      roots.add(ancestor);
      return ++steps < 30;
    });
    return roots;
  }

  /// The first screen reader label inside [root].
  static String? labelUnder(Element root) {
    String? found;
    void visit(Element element) {
      if (found != null) return;
      final widget = element.widget;
      if (widget is Semantics && (widget.properties.label ?? '').isNotEmpty) {
        found = widget.properties.label;
        return;
      }
      element.visitChildren(visit);
    }

    visit(root);
    return found;
  }

  /// The first non-empty text inside [root], in reading order of the tree.
  static String? firstTextUnder(Element root) {
    String? found;
    void visit(Element element) {
      if (found != null) return;
      final widget = element.widget;
      if (widget is RichText) {
        final text = widget.text.toPlainText().trim();
        if (text.isNotEmpty) {
          found = text;
          return;
        }
      }
      element.visitChildren(visit);
    }

    visit(root);
    return found;
  }

  @override
  State<Components> createState() => _ComponentsState();
}

@immutable
class _Entry {
  const _Entry(this.id, this.corners);

  final String id;
  final BorderRadius corners;

  @override
  bool operator ==(Object other) =>
      other is _Entry && other.id == id && other.corners == corners;

  @override
  int get hashCode => Object.hash(id, corners);
}

/// Where component [_Entry.id] is this frame. Its lift's pick reads it.
class _Holder {
  Element? element;
}

class _ComponentsState extends State<Components> {
  ShotController? _controller;
  List<_Entry> _entries = const [];
  final Map<String, _Holder> _holders = {};
  final Map<String, Pick> _picks = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = ShotScope.of(context);
    if (identical(controller, _controller)) return;
    _controller?.frame.removeListener(_measure);
    _controller = controller;
    // Added before the lifts below it, so it runs first in each frame and
    // they read where their widget is now.
    controller.frame.addListener(_measure);
  }

  @override
  void dispose() {
    _controller?.frame.removeListener(_measure);
    super.dispose();
  }

  /// Runs after every frame: which components the screen shows now.
  void _measure() {
    if (!mounted) return;
    final controller = _controller!;
    final screen = controller.screens[widget.screen];
    final box = screen?.contentBox;
    if (screen == null || box == null || !box.hasSize) return;
    final bounds = Offset.zero & box.size;
    final lifted = controller.lifted.values.where((e) => e.mounted).toList();
    final liftedRects = [
      for (final element in lifted)
        if (rectOfElement(element, box) case final Rect rect) rect,
    ];
    bool takenByLift(Element element, Rect rect) {
      if (liftedRects.any((taken) => _same(taken, rect))) return true;
      var inside = false;
      element.visitAncestorElements((ancestor) {
        inside = lifted.contains(ancestor);
        return !inside;
      });
      return inside || lifted.contains(element);
    }

    final found = <(FoundComponent, Rect)>[];
    for (final component in widget.rule.find(screen)) {
      final rect = rectOfElement(component.element, box);
      if (rect == null || !rect.overlaps(bounds)) continue;
      if (takenByLift(component.element, rect)) continue;
      found.add((component, rect));
    }
    // Small first, so a card is drawn and picked over the chips inside it.
    found.sort((a, b) => _area(a.$2).compareTo(_area(b.$2)));

    final prefix = widget.screen == 'phone' ? '' : '${widget.screen}.';
    final seen = <String, int>{};
    final next = <_Entry>[];
    final elements = <String, Element>{};
    for (final (component, _) in found) {
      final base = '$prefix${component.id}';
      final count = seen.update(base, (n) => n + 1, ifAbsent: () => 1);
      final id = count == 1 ? base : '${base}_$count';
      next.add(_Entry(id, component.corners));
      elements[id] = component.element;
    }
    for (final entry in elements.entries) {
      _holders.putIfAbsent(entry.key, _Holder.new).element = entry.value;
    }
    _holders.removeWhere((id, holder) => !elements.containsKey(id));
    _picks.removeWhere((id, pick) => !elements.containsKey(id));
    if (listEquals(next, _entries)) return;
    setState(() => _entries = next);
  }

  static double _area(Rect rect) => rect.width * rect.height;

  static bool _same(Rect a, Rect b) =>
      (a.topLeft - b.topLeft).distance < 1 &&
      (a.bottomRight - b.bottomRight).distance < 1;

  Pick _pickFor(String id) => _picks.putIfAbsent(id, () {
    final holder = _holders.putIfAbsent(id, _Holder.new);
    return Pick.found(() => holder.element, 'component $id');
  });

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final entry in _entries)
            Lift(
              key: ValueKey(entry.id),
              id: entry.id,
              screen: widget.screen,
              pick: _pickFor(entry.id),
              corners: entry.corners,
              surface: widget.surface,
              leave: widget.leave,
              onlyWhenMoved: true,
            ),
        ],
      ),
    );
  }
}

/// Runs the project's [ComponentRule] on every device screen of the shot.
/// [Artboard] adds it last.
class ScreenComponents extends StatefulWidget {
  const ScreenComponents({super.key});

  @override
  State<ScreenComponents> createState() => _ScreenComponentsState();
}

class _ScreenComponentsState extends State<ScreenComponents> {
  ShotController? _controller;
  List<String> _screens = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = ShotScope.of(context);
    if (identical(controller, _controller)) return;
    _controller?.frame.removeListener(_check);
    _controller = controller;
    controller.frame.addListener(_check);
  }

  @override
  void dispose() {
    _controller?.frame.removeListener(_check);
    super.dispose();
  }

  void _check() {
    if (!mounted) return;
    final screens = _controller!.screens.keys.toList()..sort();
    if (listEquals(screens, _screens)) return;
    setState(() => _screens = screens);
  }

  @override
  Widget build(BuildContext context) {
    final rule = _controller?.componentRule ?? const CardRule();
    return Positioned.fill(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final screen in _screens)
            Components.rule(rule, key: ValueKey(screen), screen: screen),
        ],
      ),
    );
  }
}
