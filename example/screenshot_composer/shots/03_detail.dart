import 'package:flutter_screenshot_composer/flutter_screenshot_composer.dart';
import 'package:flutter_screenshot_composer_example/main.dart';

import '../kit/app.dart';
import '../kit/slide.dart';

/// A habit's own screen, reached the way a person would: by tapping it.
Shot<Fixture> get detailShot => Shot<Fixture>(
  id: '03_detail',
  load: Fixture.load,
  dispose: (fixture) => fixture.dispose(),
  act: (actor, fixture) async {
    await actor.tap(Pick.text('Read 20 pages'));
    await actor.waitFor(Pick.text('days in a row'));
  },
  build: (context, fixture) => slide(
    context,
    line1: 'Every day',
    line2: 'counts.',
    phone: Piece(
      id: 'phone',
      left: 145,
      top: 560,
      child: phone(HabitApp(store: fixture.store)),
    ),
  ),
);
