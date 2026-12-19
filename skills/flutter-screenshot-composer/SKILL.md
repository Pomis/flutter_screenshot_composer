---
name: flutter-screenshot-composer
description: Build App Store and Google Play screenshots from a Flutter app's real widgets with the flutter_screenshot_composer package. Use when asked to set up or integrate flutter_screenshot_composer, to make store or marketing screenshots of a Flutter app, or to add, change, reword, move, tilt or lift something in a shot of an app that already has a screenshot_composer/ folder.
---

# Screenshot Composer

Screenshot Composer draws store screenshots from the app's own widgets. Every
shot is a Dart file: a phone running a real screen of the app, headlines, and
effects such as a card lifted out of the phone. `dart run
flutter_screenshot_composer render` draws them off screen with `flutter test`
and writes PNGs and a `manifest.json` you can check. A person moves things by
hand in the studio (`dart run flutter_screenshot_composer studio`); their moves
land in small JSON files next to the shots.

The full agreement between the tool, a person and an agent is
`CONTRACT.md` in the package. Find the package folder with:

```sh
grep -A3 '"name": "flutter_screenshot_composer"' .dart_tool/package_config.json
```

(`rootUri` is the folder; a relative one is relative to `.dart_tool/`).
Read `CONTRACT.md` before you write a shot.

## Which job is this?

- **The app has no composer folder**: integrate it. Follow
  "Integrate" below, in order.
- **It has one** (usually `screenshot_composer/`, with `project.dart`): read its
  `AGENTS.md` and `CONTRACT.md`, then change what was asked and run the
  check loop. Hand adjustments live in `shots/<id>.layout.json`. Never
  delete or overwrite them to make your change easier; they are a
  person's work.

## Integrate

### 1. Agree on the set

Ask the owner only for what you cannot read from the code:

- which screens to show, in what order (3 to 6 is usual);
- the headline of each shot. Store copy and claims are the owner's.
  Propose short ones (about four words, one idea each) only when asked.
- the stores and sizes. Default: the App Store's 6.9" iPhone slot,
  `ShotSize.iphone69` (1290 x 2796), which is the one size it requires.

Brand colours and fonts usually come from the app's theme.

### 2. Add the package

```sh
flutter pub add dev:flutter_screenshot_composer
dart run flutter_screenshot_composer init
dart run flutter_screenshot_composer render
```

It is a dev dependency, and needs Flutter 3.35 or newer. `init` writes
`screenshot_composer/` (project, render and studio entry points, a kit, a first
shot, `AGENTS.md`) and never overwrites a file. It names the project
after the pubspec (`client` becomes "Client"); put the app's real name
in `project.dart`, or pass `--name`. The first render must write
`screenshot_composer/out/01_home.png` with no warnings before you go on. If it
does not, the problem is the environment, not your code: see
`references/troubleshooting.md`.

### 3. Learn how the app starts

Read `main.dart`, then follow the widget tree from `runApp` down to each
screen you will show. Dependencies are often made after `runApp`: in a
signed-in shell's `initState` or `didChangeDependencies`, a router's
builder, a provider scope around one route. Write down:

- how screens get their dependencies: Provider, Riverpod, Bloc, GetIt,
  an InheritedWidget, singletons;
- every service that reaches outside the process: network and backend
  SDKs, auth, local storage and databases, plugins (purchases,
  notifications, analytics, crash reporting, secure storage), the clock,
  randomness;
- fakes the app already has: test helpers, `mocks/`, preview or demo
  entry points, `forTesting` constructors, in-memory databases. Reuse
  them before you write new ones; they are kept up to date with the app.
  Not all of them can be reused: see "Fakes the app already has" in
  `references/fakes.md`.

### 4. Write the kit

`screenshot_composer/kit/app.dart` builds the app the way `main.dart` does, with
fakes in place of the outside world:

- `setUpApp(env)` runs once per process. In the headless render
  (`env.headless`) load fonts: `ComposerFonts.loadAppFonts()` and
  `ComposerFonts.loadSystemFonts()`. Install process-wide fakes here.
- `Fixture.load(env)` makes one shot's own state: an in-memory store
  seeded with what the screen should show. Shots never share state.
- `AppUnderTest` (rename it after the app) is the app's root widget with
  the same theme, localizations and router, and the fixture's fakes.

Rules:

- Never touch the real network, preferences, keychain, database or
  account. The studio is a debug build of the app on the owner's
  machine; a real call there changes their data.
- Fake at the app's own seams (a repository, a service interface, a
  provider override), not at the plugin. A fake there works in both
  hosts; a mocked platform channel works only headless.
- The headless render has no plugins and no network. Anything the
  screen awaits from either must be faked, or the shot hangs or shows an
  error.
- Slow or async work goes in `load`, never in `build`. `load` runs in
  real time; `build` and `act` run on the render's fake clock. Wait in
  `load` for anything the app starts without awaiting.
- The app sees `ScreenshotComposer.platform` (iOS unless you set it) in both
  hosts, also in the studio's macOS window.

**When the shell cannot be built with fakes.** Build the app's real root
and shell when you can. Some shells build every tab at once, each with
its own backend or purchase service. When faking all of that is out of
proportion to the shots, put the real screen inside a copy of the
shell's phone frame (its scaffold and nav bar) in `kit/`. The screen
inside stays the real widget; only the frame around it is copied. Name
the original file in the copy and in `screenshot_composer/AGENTS.md`, since the
copy must follow it. Tell the owner that a shell taking its view models
as parameters would remove the copy.

`references/fakes.md` has recipes for the usual services.

### 5. The first real shot

Replace the placeholder in `shots/01_home.dart` with a real screen.
Reach the state through the fixture (seeded data) or through `act` (taps,
drags, typing, the way a person gets there). Never build a fake screen
from widgets: a shot shows the app as it is. To give the shot a better
id, rename the file, the getter and the id together, and update
`project.dart`; the next render removes the old id's files from `out/`.
Then run the check loop.

### 6. The rest of the set

One file per shot in `shots/`, ids numbered in store order
(`02_progress`). List them in `project.dart`. Put what every shot shares
(ground, headline style, the phone's place) in the kit, so a shot file is
short. Make each headline line its own piece so a person can move it.
`references/effects.md` shows the effects: a leaning phone, a lifted
card, two phones, backdrops, held animations.

### 7. Leave notes

Fill in `screenshot_composer/AGENTS.md` for the next agent: how the kit fakes
this app, what each shot needs, and anything that surprised you.

## The check loop

Run it after every change:

1. `dart run flutter_screenshot_composer render [ids]`.
2. Read `screenshot_composer/out/manifest.json`. Every warning is a defect even
   when a PNG was written: a pick that found nothing, two pieces with one
   id, a piece outside the picture, a layout entry for a piece that no
   longer exists, an `act` step that did not find its widget.
3. Look at every PNG you changed, at full size and small. Check: text
   is letters, not boxes; icons are icons; images loaded; no red error
   screen or overflow stripes; the status bar reads against the app; the
   headline is legible at the size a store search result shows it.

`dart run flutter_screenshot_composer render --tree <id>` writes
`out/<id>.<screen>.tree.txt`, the widgets on each phone screen with their
boxes. Use it to write a `Pick`.

To try a layout without touching the owner's files, write
`<scratch>/<id>.layout.json` and run `dart run flutter_screenshot_composer
render --layout-dir <scratch> --out <scratch> <id>`.

## The studio

`dart run flutter_screenshot_composer studio` opens every shot on one board in a
window (macOS by default, `-d <device>` for another). It takes the screen, so
start it only when a person asks; otherwise tell them the command. It
hot-reloads when a Dart file changes, and picks up layout files you edit. A
person's moves are saved to `shots/<id>.layout.json`; their "Copy for an agent"
button gives you the piece id and its adjustment. To make an adjustment
permanent, add it to the values in the shot's Dart file and delete the entry
from the layout file.

## When you are done

Tell the owner which shots exist, where the PNGs are, the warnings left
if any, and what you could not check. Renders go to `screenshot_composer/out/`,
which is not committed; copying them to where the app keeps its store
assets is the owner's call.

## References

- `references/fakes.md`: faking services, storage, plugins and fonts.
- `references/effects.md`: what a shot can do, with code.
- `references/troubleshooting.md`: symptoms and their causes.
