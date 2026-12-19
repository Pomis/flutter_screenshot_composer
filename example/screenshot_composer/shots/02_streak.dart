import 'package:flutter/material.dart';
import 'package:flutter_screenshot_composer/flutter_screenshot_composer.dart';
import 'package:flutter_screenshot_composer_example/main.dart';

import '../kit/app.dart';
import '../kit/slide.dart';

/// The phone leans, and the summary card comes out of it as glass.
Shot<Fixture> get streakShot => Shot<Fixture>(
  id: '02_streak',
  load: (env) => Fixture.load(
    env,
    doneToday: {'Read 20 pages', 'Drink water', 'Walk 8,000 steps'},
  ),
  dispose: (fixture) => fixture.dispose(),
  build: (context, fixture) => slide(
    context,
    line1: 'Watch the jar',
    line2: 'fill up.',
    phone: Piece(
      id: 'phone',
      left: 210,
      top: 620,
      rotation: 4,
      tiltY: -14,
      child: phone(HabitApp(store: fixture.store), depth: 9),
    ),
    over: [
      Lift(
        id: 'summary',
        pick: Pick.type<SummaryCard>(),
        dx: -150,
        dy: -40,
        scale: 1.22,
        phoneTilt: 0,
        corners: BorderRadius.circular(24),
        surface: const GlassSurface.clear(),
      ),
    ],
  ),
);
