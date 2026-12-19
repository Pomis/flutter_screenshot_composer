## 0.1.0

First public release.

- Shots as Dart code: `Shot`, `Artboard`, `Piece`, `Headline`,
  `Connector`.
- `PhoneFrame` and `DeviceScreen` run the app's real widgets at an
  iPhone's size, with a status bar and a leaning body.
- `Lift` takes a widget out of the phone, as it is or as glass
  (`GlassSurface`, `GlassSurface.clear`), and rebuilds the page behind it.
- `Pick` and `ShotActor` find widgets and drive the app before the frame.
  A pick sees what is painted, including text hidden only from screen
  readers.
- Components: anything that looks like a card can be dragged out of the
  phone in the studio.
- Backdrops, timepieces, and layout files for hand adjustments.
- The `flutter_screenshot_composer` command: `init`, `render`, `studio`,
  `skill`. The render removes the outputs of shots that were renamed or removed.
- The studio reaches the project's files through the command over the
  Dart VM service, so it runs in a sandboxed macOS app and on simulators.
- `ComposerFonts` loads the app's fonts and the system font for the
  headless render. A `Headline` measures itself again when a font
  arrives late.
- Store sizes: iPhone 6.9" and 6.5", iPad 13", Google Play phone and
  feature graphic.
- An agent skill that integrates Screenshot Composer into an app.
