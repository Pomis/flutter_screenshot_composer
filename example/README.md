# Habit Jar

A small habit tracker, and its App Store screenshots built with
[flutter_screenshot_composer](../). The app is `lib/main.dart`; the screenshots
are in `screenshot_composer/`:

- `kit/app.dart` loads fonts for the render and seeds a store per shot.
- `kit/slide.dart` is what every slide shares: two backdrops, the
  headline and the phone.
- `shots/` has three shots: the home screen, a leaning phone with a card
  lifted out as glass, and a habit's screen reached by tapping it.

```sh
flutter pub get
dart run flutter_screenshot_composer render                  # screenshot_composer/out/*.png
dart run flutter_screenshot_composer render --backdrop sky   # the light backdrop
dart run flutter_screenshot_composer studio                  # the live board
```
