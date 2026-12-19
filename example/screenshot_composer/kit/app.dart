// Habit Jar as the shots see it: the real theme and screens, with a store
// seeded for each shot instead of the one on the phone.
import 'package:flutter/material.dart';
import 'package:flutter_screenshot_composer/flutter_screenshot_composer.dart';
import 'package:flutter_screenshot_composer_example/main.dart';

/// Runs once per process, before any shot loads.
Future<void> setUpApp(ComposerEnv env) async {
  if (env.headless) {
    // `flutter test` draws text as boxes until fonts are loaded by hand:
    // the pubspec's fonts (here Material's icons) and the system font.
    await ComposerFonts.loadAppFonts();
    await ComposerFonts.loadSystemFonts();
  }
}

/// One shot's own copy of the app's state.
class Fixture {
  Fixture._(this.store);

  final HabitStore store;

  /// A fresh store with the sample habits. [doneToday] marks which of them
  /// are already done, so each shot shows the day it needs.
  static Future<Fixture> load(
    ComposerEnv env, {
    Set<String> doneToday = const {'Read 20 pages', 'Drink water'},
  }) async {
    final store = HabitStore.sample();
    for (final habit in store.habits) {
      if (habit.doneToday != doneToday.contains(habit.name)) {
        store.toggleToday(habit);
      }
    }
    return Fixture._(store);
  }

  void dispose() => store.dispose();
}

/// The phone every shot shows, [width] artboard pixels wide. [depth]
/// draws the side of a leaning phone.
Widget phone(Widget app, {double width = 1000, double depth = 0}) => PhoneFrame(
  width: width,
  depth: depth,
  screen: DeviceScreen(
    overlay: const StatusBar(color: Color(0xFFFFFFFF)),
    child: app,
  ),
);
