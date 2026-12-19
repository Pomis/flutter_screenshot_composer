import 'package:flutter_screenshot_composer/flutter_screenshot_composer.dart';
import 'package:flutter_screenshot_composer_example/main.dart';

import '../kit/app.dart';
import '../kit/slide.dart';

/// The home screen, straight on.
Shot<Fixture> get todayShot => Shot<Fixture>(
  id: '01_today',
  load: Fixture.load,
  dispose: (fixture) => fixture.dispose(),
  build: (context, fixture) => slide(
    context,
    line1: 'Small steps,',
    line2: 'every day.',
    phone: Piece(
      id: 'phone',
      left: 145,
      top: 560,
      child: phone(HabitApp(store: fixture.store)),
    ),
  ),
);
