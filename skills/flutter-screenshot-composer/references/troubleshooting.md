# Troubleshooting

## In the render

**Text is drawn as boxes.** Fonts are not loaded. In `setUpApp`, when
`env.headless`: `ComposerFonts.loadAppFonts()` for the pubspec's fonts
and `ComposerFonts.loadSystemFonts()` for text that asks for no font. On
Linux, pass `loadSystemFonts(font: ...)`. A family the app names that is
neither declared in the pubspec nor a system name must be loaded with
`ComposerFonts.load`.

**Only the first shot's headline is boxes, or runs off the artboard.**
A google_fonts face loaded while that shot was drawn. Create the style
and `await GoogleFonts.pendingFonts()` in `setUpApp` (fakes.md, Fonts).
No warning reports this; only looking at the PNG catches it.

**Icons are boxes.** `uses-material-design: true` is missing from the
pubspec, or the icon font comes from a package that is not a dependency
of the app.

**google_fonts errors fail the shot.** It tried the network. Bundle the
font files as assets and set `GoogleFonts.config.allowRuntimeFetching =
false` (fakes.md, Fonts).

**`MissingPluginException`, or the shot never settles.** The screen calls
a plugin, or awaits something that never answers in the render. Fake the
service behind it (fakes.md). A `MissingPluginException` reported to
`FlutterError` is ignored; one thrown into an awaiting app function is
not.

**"A Timer is still pending" or a leak at the end.** Something the shot
started is still running after it was unmounted. Dispose it in the shot's
`dispose`, or cancel it in the fixture.

**A red error screen or overflow stripes in the PNG.** The app threw
while building. The test output above the summary has the error. Usually
a fake returns data in a shape the screen does not expect.

**Network images are missing.** The render answers every request with a
400. Serve them from assets or bytes (fakes.md, Network).

## Warnings in manifest.json

- **"matched nothing"**: the widget is not on the screen when the frame
  is taken: wrong state, another tab, still loading, or the pick is
  wrong. Render with `--tree` and look. If it appears late, `waitFor` it
  in `act`.
- **"matched more than one widget"**: narrow the pick (`.containing`,
  `.at`, a key).
- **"outside the picture"**: the piece's place or a layout adjustment
  moved it off the artboard.
- **"the layout file adjusts X, but the shot has no such piece"**: a piece
  was renamed or removed. Rename the entry in `shots/<id>.layout.json` to
  keep the person's adjustment; delete it only if the piece is gone for
  good.
- **"did not appear on screen"** (from `act`): the tap before it did not
  lead where expected, or the screen was still loading. Look at the PNG
  and the `--tree` outline. If the widget is in the PNG but not in the
  outline, its text is not a `Text`: a custom painter draws it, or it is
  an image. Pick it by type or key instead.

## In the studio

**"Waiting for the project files."** It was started with `flutter run` instead
of `dart run flutter_screenshot_composer studio`, which serves it the files.

**It does not build for macOS.** The app has no `macos/` folder, or a plugin
does not support macOS. Run it on an iOS simulator instead: `dart run
flutter_screenshot_composer studio -d <simulator id>`. Adding a platform to the
app is the owner's decision.

**An edit does not show.** Saving a Dart file under `lib/` or the
composer folder hot-reloads it; other folders need
`--watch <folder>`. Changes to `setUpApp` or a fixture need a hot restart
(`R` in the terminal).

**A moved piece snaps back.** Someone else (an agent, git) rewrote the
layout file while it was open; the studio takes the file on disk.
