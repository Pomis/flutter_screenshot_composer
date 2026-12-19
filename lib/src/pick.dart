import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Finds a widget inside a device screen, the way a person would point at
/// it: by its text, its type or its key.
///
/// ```dart
/// Pick.text('Yearly').ancestor<PlanCard>()
/// Pick.type<AnswerRow>().at(1)
/// ```
///
/// A pick should match exactly one widget. When it matches several the
/// first one is used and the render reports a warning.
class Pick {
  const Pick._(this._steps, this.description);

  /// A text widget whose whole text is [text].
  factory Pick.text(String text) => Pick._([
    (elements, root) => _descendants(root).where((element) {
      final widget = element.widget;
      return widget is RichText && widget.text.toPlainText() == text;
    }),
  ], 'text "$text"');

  /// A text widget whose text contains [text].
  factory Pick.textContaining(String text) => Pick._([
    (elements, root) => _descendants(root).where((element) {
      final widget = element.widget;
      return widget is RichText && widget.text.toPlainText().contains(text);
    }),
  ], 'text containing "$text"');

  /// Widgets of type [T].
  static Pick type<T extends Widget>() => Pick._([
    (elements, root) =>
        _descendants(root).where((element) => element.widget is T),
  ], 'type $T');

  /// The widget with [key].
  factory Pick.key(Key key) => Pick._([
    (elements, root) =>
        _descendants(root).where((element) => element.widget.key == key),
  ], 'key $key');

  /// Widgets that pass [test]. [description] is what warnings call it.
  factory Pick.where(bool Function(Widget widget) test, String description) =>
      Pick._([
        (elements, root) =>
            _descendants(root).where((element) => test(element.widget)),
      ], description);

  /// Whatever [element] returns now, if it is still mounted. For tools
  /// that track a widget themselves.
  factory Pick.found(Element? Function() element, String description) =>
      Pick._([
        (elements, root) sync* {
          final found = element();
          if (found != null && found.mounted) yield found;
        },
      ], description);

  final List<Iterable<Element> Function(Iterable<Element>, Element root)>
  _steps;
  final String description;

  /// The nearest widget of type [T] around each match.
  Pick ancestor<T extends Widget>() => _then((elements, root) sync* {
    final seen = <Element>{};
    for (final element in elements) {
      Element? found;
      element.visitAncestorElements((ancestor) {
        if (identical(ancestor, root)) return false;
        if (ancestor.widget is T) {
          found = ancestor;
          return false;
        }
        return true;
      });
      final match = found;
      if (match != null && seen.add(match)) yield match;
    }
  }, 'ancestor $T');

  /// Matches of [inner] that sit inside a match of this pick.
  Pick containing(Pick inner) => _then((elements, root) sync* {
    for (final element in elements) {
      yield* inner.resolve(element);
    }
  }, 'then ${inner.description}');

  /// The matches that pass [test]. [what] is what warnings call it.
  Pick whereElement(bool Function(Element element) test, String what) =>
      _then((elements, root) => elements.where(test), what);

  /// The [index]th match, counting from 0 in reading order of the tree.
  Pick at(int index) => _then(
    (elements, root) => elements.skip(index).take(1),
    'number ${index + 1}',
  );

  Pick get first => at(0);

  Pick _then(
    Iterable<Element> Function(Iterable<Element>, Element root) step,
    String what,
  ) => Pick._([..._steps, step], '$description, $what');

  /// The matches under [root], in tree order.
  List<Element> resolve(Element root) {
    Iterable<Element> current = const [];
    for (final step in _steps) {
      current = step(current, root).toList();
    }
    return current.toList();
  }

  static Iterable<Element> _descendants(Element root) sync* {
    final stack = <Element>[];
    void pushChildren(Element element) {
      final children = <Element>[];
      element.visitChildren(children.add);
      stack.addAll(children.reversed);
    }

    pushChildren(root);
    while (stack.isNotEmpty) {
      final element = stack.removeLast();
      yield element;
      pushChildren(element);
    }
  }

  @override
  String toString() => 'Pick($description)';
}

/// The box an element draws in, in [ancestor]'s coordinates. Null when the
/// element has no laid-out box.
Rect? rectOfElement(Element element, RenderObject ancestor) {
  final box = element.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  return MatrixUtils.transformRect(
    box.getTransformTo(ancestor),
    Offset.zero & box.size,
  );
}

/// The render objects under [root] that are actually shown. A hidden tab
/// or an offstage route keeps its widgets alive, and a pick must not land
/// on them.
Set<RenderObject> shownRenderObjects(RenderObject root) {
  final shown = <RenderObject>{};
  void visit(RenderObject object) {
    shown.add(object);
    // The semantics walk skips what a render object does not paint: the
    // other children of an indexed stack, an offstage subtree. It also
    // skips subtrees that are painted but hidden from screen readers
    // (ExcludeSemantics, Semantics(excludeSemantics: true)); those are
    // shown, so walk into them.
    if (_hidesOnlySemantics(object)) {
      object.visitChildren(visit);
    } else {
      object.visitChildrenForSemantics(visit);
    }
  }

  visit(root);
  return shown;
}

bool _hidesOnlySemantics(RenderObject object) =>
    (object is RenderExcludeSemantics && object.excluding) ||
    (object is RenderSemanticsAnnotations && object.excludeSemantics);
