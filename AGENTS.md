# Agent notes for this repository

This is the `flutter_screenshot_composer` package itself. Apps use it through
the skill in `skills/flutter-screenshot-composer/`; read CONTRIBUTING.md for how
the code is laid out.

- Run `flutter analyze` and `flutter test` at the root after any change. For
  drawing changes, also render the example (`cd example && dart run
  flutter_screenshot_composer render`) and look at the PNGs in
  `example/screenshot_composer/out/`.
- `lib/src/cli/` must not import Flutter.
- The studio opens a window and takes the screen. Do not start it unless
  a person asks; check the command headless on `flutter-tester` instead
  (CONTRIBUTING.md).
- Keep CONTRACT.md, README.md and `skills/flutter-screenshot-composer/` in step
  with the code. They are the documentation agents in other apps read.
- Examples in docs are about a generic app (plans, habits, settings), not
  any one product.
