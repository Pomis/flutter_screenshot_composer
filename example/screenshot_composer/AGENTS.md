# Habit Jar store screenshots

Built from the app's real widgets with
[flutter_screenshot_composer](https://pub.dev/packages/flutter_screenshot_composer).
Read the package's CONTRACT.md before changing a shot: it says how shots,
pieces, lifts and layout files work.

## Run

- `dart run flutter_screenshot_composer render [ids]` draws shots off screen
  into `screenshot_composer/out/`. Read `out/manifest.json` for warnings, then
  look at the PNGs.
- `dart run flutter_screenshot_composer studio` opens the live board in a
  window. It takes the screen, so start it only when a person asks.

## Layout

- `project.dart` lists the shots in store order.
- `kit/app.dart` sets the app up with fakes. A shot's `load` gives it its
  own state.
- `shots/NN_name.dart` is one screenshot; `shots/NN_name.layout.json`
  holds what a person moved in the studio.

## Rules for this project

- A shot shows the app as it is. Reach a state through the fixture or
  `act`; never fake a screen with hand-built widgets.
- Never read or write the real preferences, keychain or network.
