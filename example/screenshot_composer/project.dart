import 'package:flutter_screenshot_composer/flutter_screenshot_composer.dart';

import 'kit/app.dart';
import 'kit/slide.dart';
import 'shots/01_today.dart';
import 'shots/02_streak.dart';
import 'shots/03_detail.dart';

/// Habit Jar's store screenshots, in store order.
///
/// A getter, not a final: a hot reload in the studio reads it again.
ScreenshotComposer get project => ScreenshotComposer(
  name: 'Habit Jar',
  setUp: setUpApp,
  backdrops: backdrops,
  shots: [todayShot, streakShot, detailShot],
);
