# Contributing

Thanks for helping. Issues and pull requests are welcome.

## Set up

```sh
flutter pub get
flutter test
cd example && flutter pub get && dart run flutter_screenshot_composer render
```

The example's renders land in `example/screenshot_composer/out/`. Look at them
after any change to drawing code.

## Before a pull request

- `dart format .` and `flutter analyze` are clean.
- `flutter test` passes, with a test for the change where one fits.
- The example renders with no warnings in its `manifest.json`.
- `CHANGELOG.md` has a line under the next version.
- Public API has doc comments. CONTRACT.md and the skill
  (`skills/flutter-screenshot-composer/`) still match what the code does.

## Layout

- `lib/src/` is the library. `lib/flutter_screenshot_composer.dart` exports what
  shots use, `lib/headless.dart` the render, `lib/studio.dart` the studio.
- `lib/src/cli/` is the `flutter_screenshot_composer` command. It must stay pure
  Dart: no Flutter imports, because `dart run` compiles it without the engine.
- `lib/src/bridge.dart` (in the app) and `lib/src/cli/bridge_host.dart`
  (in the command) are the two halves of the studio's file bridge.
- `skills/flutter-screenshot-composer/` is the agent skill that ships with the
  package.

## Checking the studio without a window

The studio opens a window. To check the command and its file bridge
end to end without one, run it on Flutter's headless test device:

```sh
cd example
dart run flutter_screenshot_composer \
  --flutter "flutter --show-test-device" \
  studio -d flutter-tester --verbose
```

The log shows the snapshot it sends and each file the studio reads.
Editing a file under `screenshot_composer/` hot-reloads it.
