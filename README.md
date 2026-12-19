# flutter_screenshot_composer

Store screenshots built from your Flutter app's real widgets.

![Three App Store screenshots of a small habit app, drawn by flutter_screenshot_composer](https://raw.githubusercontent.com/Pomis/flutter_screenshot_composer/main/doc/images/example_ink.png)

Each screenshot is a Dart file: a phone running a real screen of your app,
headlines, and effects like a card lifted out of the phone as a sheet of
glass. One command draws them all, off screen, in seconds. A live studio
lets a person nudge, turn and scale anything by hand, and their moves are
saved next to the code.

- **No captures to keep up to date.** The shots run your app's widgets
  with fake data, so a redesign shows up on the next render.
- **Effects are code.** Lean the phone, lift a card out of it, set a
  headline, draw the whole set on another background.
- **People and agents share the work.** A coding agent writes the shots
  and checks them through a manifest of where every piece landed. A
  person moves things in the studio. Neither overwrites the other.
- **Headless.** The render is a `flutter test` run, so it works in CI and
  needs no simulator.

## Quick start

```sh
flutter pub add dev:flutter_screenshot_composer

# Add screenshot_composer/ with a first shot.
dart run flutter_screenshot_composer init

# Draw it: screenshot_composer/out/01_home.png.
dart run flutter_screenshot_composer render

# The live board, in a macOS window.
dart run flutter_screenshot_composer studio
```

`init` writes a small project you then point at your app:

```
screenshot_composer/
  project.dart        the shots, in store order
  kit/app.dart        your app with fakes: theme, providers, seeded data
  shots/01_home.dart  one file per screenshot
  render_test.dart    entry point of the render
  studio.dart         entry point of the studio
  AGENTS.md           notes for the next person or agent
```

## A shot

```dart
Shot<Fixture> get streakShot => Shot<Fixture>(
  id: '02_streak',
  load: Fixture.load,                       // seed this shot's own data
  dispose: (fixture) => fixture.dispose(),
  act: (actor, fixture) async {             // optional: drive the app
    await actor.tap(Pick.text('Read 20 pages'));
    await actor.waitFor(Pick.text('days in a row'));
  },
  build: (context, fixture) => Artboard(
    background: const ColoredBox(color: Color(0xFF17193B)),
    children: [
      const Headline('Watch the jar', id: 'line_1', left: 110, baseline: 290,
          style: headline),
      Piece(
        id: 'phone',
        left: 210, top: 620, rotation: 4, tiltY: -14,
        child: PhoneFrame(
          width: 1000,
          depth: 9,
          screen: DeviceScreen(child: HabitApp(store: fixture.store)),
        ),
      ),
      Lift(
        id: 'summary',
        pick: Pick.type<SummaryCard>(),     // the app's own widget
        dx: -150, dy: -40, scale: 1.22,
        corners: BorderRadius.circular(24),
        surface: const GlassSurface.clear(),
      ),
    ],
  ),
);
```

The artboard is in output pixels (1290 x 2796, the App Store's 6.9"
iPhone slot, by default). `DeviceScreen` gives the app a real iPhone
`MediaQuery`, so it lays out exactly as on the device.

## What it can do

| | |
| --- | --- |
| `Piece` | Place, scale, turn and tilt anything in 3D. Every piece has an id a person can grab in the studio. |
| `PhoneFrame`, `DeviceScreen` | A phone body around your app at a real device's size, with a status bar. Leaning phones show their side. |
| `Lift` | Take a widget out of the phone: plain, as clear glass, or as frosted glass. The page behind it is rebuilt as if it had never been there. |
| `Headline`, `Connector` | Display type placed by its baseline, and lines between things. |
| `Pick` | Find a widget the way a person points at it: by text, type, or key. |
| `act` | Tap, drag and type to reach a state, the way a user would. |
| Components | Anything that looks like a card can be dragged out of the phone in the studio, with no code. |
| Backdrops | Draw the whole set on another background from a picker. |
| Timepieces | Hold a looping animation at a chosen moment. |
| Sizes | iPhone 6.9" and 6.5", iPad 13", Google Play phone and feature graphic, or any size. |

![The same set on a second backdrop](https://raw.githubusercontent.com/Pomis/flutter_screenshot_composer/main/doc/images/example_sky.png)

The full reference, written so a coding agent can follow it too, is
[CONTRACT.md](CONTRACT.md).

## The render

`dart run flutter_screenshot_composer render [ids]` runs `flutter test
screenshot_composer/render_test.dart` and writes
`screenshot_composer/out/<id>.png` and `screenshot_composer/out/manifest.json`.
The manifest lists every piece's corners, every device screen, and warnings: a
pick that found nothing, a piece outside the picture, a layout entry for a piece
that no longer exists.

`flutter test` has no plugins, no network, and draws letters as boxes
until fonts are loaded. So the kit gives the app fakes, and loads fonts
in the render:

```dart
Future<void> setUpApp(ComposerEnv env) async {
  if (env.headless) {
    await ComposerFonts.loadAppFonts();    // every font in the pubspec
    await ComposerFonts.loadSystemFonts(); // San Francisco, from macOS
  }
}
```

`loadSystemFonts` reads the system font from the Mac the render runs on,
without copying it anywhere. On Linux, pass it a font file instead.

## The studio

`dart run flutter_screenshot_composer studio` shows every shot on one board as
live widgets. Drag to move, corner handles to scale, the top handle to turn,
arrows to nudge, Cmd+Z to undo. Moves are saved to `shots/<id>.layout.json`, a
few lines a person can read and git can diff:

```json
{
  "phone": {"dx": 12, "rotation": -2},
  "summary": {"dy": -40, "scale": 1.1}
}
```

The studio runs as a debug build of your app. The command serves it the
project's files over the Dart VM service, so it works in the sandboxed
macOS app `flutter create` makes, and on an iOS simulator
(`-d <device>`). Saving a Dart file hot-reloads the board; editing a
layout file updates it at once.

## Working with a coding agent

The package ships an [agent skill](skills/flutter-screenshot-composer/SKILL.md)
that knows how to add Screenshot Composer to an app: how to read the app's
start-up, fake its services, write the kit and the shots, and check its own
work. Copy it into your app:

```sh
# Into .agents/skills or .claude/skills.
dart run flutter_screenshot_composer skill
```

Then ask your agent to "set up store screenshots" or to "add a screenshot of the
settings screen". [CONTRACT.md](CONTRACT.md) is the agreement it works
to: code is the agent's, layout files are the person's, and the manifest
is how the agent checks a render without guessing from pixels.

## Requirements

- Flutter 3.35 or newer.
- The render runs anywhere `flutter test` does.
- The studio needs a device the app builds for: macOS by default, or a
  simulator. Hot reload uses `flutter run`'s signals, so the studio
  command runs on macOS and Linux.

## Limits

- Stills only, one size per shot.
- A lift copies pixels, so it can only show what the screen shows.
- The built-in phone frame and status bar are an iPhone's. Other devices
  take a `DeviceSpec` of your own.

## Example

[example/](example/) is a small habit app with the three shots above.
From that folder: `dart run flutter_screenshot_composer render`.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

MIT. See [LICENSE](LICENSE).
