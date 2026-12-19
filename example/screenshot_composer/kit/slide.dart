// What every slide shares: the ground, the headline and the phone's place.
import 'package:flutter/material.dart';
import 'package:flutter_screenshot_composer/flutter_screenshot_composer.dart';

/// The backgrounds the set can be drawn on. The studio's picker switches
/// between them; the render draws the one picked there.
const backdrops = [Backdrop('ink', name: 'Ink'), Backdrop('sky', name: 'Sky')];

/// What a backdrop means for this app: its ground and the colour of the
/// words over it.
({Widget ground, Color words, Color emphasis}) groundOf(Backdrop backdrop) =>
    switch (backdrop.id) {
      'sky' => (
        ground: const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFBFD8FF), Color(0xFFF3E9FF)],
            ),
          ),
        ),
        words: const Color(0xFF14163A),
        emphasis: const Color(0xFF4B47D6),
      ),
      _ => (
        ground: const DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.4),
              radius: 1.1,
              colors: [Color(0xFF2B2A6B), Color(0xFF0C0C1A)],
            ),
          ),
        ),
        words: const Color(0xFFFFFFFF),
        emphasis: const Color(0xFFFFB454),
      ),
    };

TextStyle headlineStyle(Color color) => TextStyle(
  fontFamily: 'CupertinoSystemDisplay',
  fontSize: 132,
  height: 1,
  fontWeight: FontWeight.w800,
  letterSpacing: -3,
  color: color,
);

/// A slide: two headline lines over the phone. Each line is its own piece,
/// so a person can move it in the studio.
Widget slide(
  BuildContext context, {
  required String line1,
  required String line2,
  required Widget phone,
  List<Widget> over = const [],
}) {
  final ground = groundOf(Backdrop.of(context));
  return Artboard(
    background: ground.ground,
    children: [
      Headline(
        line1,
        id: 'line_1',
        left: 110,
        baseline: 290,
        style: headlineStyle(ground.words),
      ),
      Headline(
        line2,
        id: 'line_2',
        left: 110,
        baseline: 430,
        style: headlineStyle(ground.emphasis),
      ),
      phone,
      ...over,
    ],
  );
}
