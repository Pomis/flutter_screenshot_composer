# Screenshot Composer contract

Screenshot Composer makes store screenshots from an app's real widgets. This
file is the whole agreement between the tool, a person and a coding agent. Read
it before writing a shot. To add Screenshot Composer to an app, follow the skill
in `skills/flutter-screenshot-composer/`.

## Who does what

- **An agent writes Dart.** What a shot shows, and every effect in it, is
  code in `shots/<id>.dart`.
- **A person moves things on the canvas.** A drag, turn or resize in the
  studio is saved to `shots/<id>.layout.json`. Agents may read and edit
  that file too.
- **The tool draws.** The same shot code runs in two hosts and gives the same
  picture: the headless render (PNG files, `dart run flutter_screenshot_composer
  render`) and the live studio (`dart run flutter_screenshot_composer studio`).

## Files

```
<app>/screenshot_composer/
  project.dart          the list of shots and one-time setup
  render_test.dart      void main() => renderScreenshots(project);
  studio.dart           Future<void> main() => runStudio(() => project);
  kit/                  the app's own helpers: fixtures, brand, headline type
  shots/<id>.dart       one effect file per screenshot
  shots/<id>.layout.json  hand adjustments, only if there are any
  set.json              the backdrop picked in the studio
  out/<id>.png          renders (not committed)
  out/manifest.json     where every piece ended up, and warnings
  AGENTS.md             notes on this app's set, for the next agent
```

`dart run flutter_screenshot_composer init` writes all but the outputs.

One id names everything about a shot: the Dart file, the layout file, the
PNG and the manifest entry. Keep them equal. To rename a shot, rename its
Dart file, layout file and id together; the next render deletes the old
id's PNG and trees from `out/`.

## A shot

```dart
Shot<MyFixture> get pricingShot => Shot<MyFixture>(
  id: '03_pricing',
  load: MyFixture.load,                 // slow, real-async setup
  dispose: (fixture) => fixture.dispose(),
  act: (actor, fixture) async {         // optional: drive the app
    await actor.tap(Pick.text('Yearly'));
    await actor.waitFor(Pick.text('Save 40%'));
  },
  settle: const Duration(seconds: 3),   // animation time before the frame
  size: ShotSize.iphone69,              // the default: 1290 x 2796
  build: (context, fixture) => Artboard(
    background: const ColoredBox(color: Color(0xFF00293C)),
    children: [
      Piece(id: 'phone', left: 92, top: 757, child: MyPhone(...)),
      Lift(id: 'plan', pick: Pick.text('Yearly').ancestor<PlanCard>(), ...),
      Headline('Pay once', id: 'pay_once', left: 66, baseline: 240, ...),
    ],
  ),
);
```

Rules:

- Declare shots and the project as **getters** (`get x => ...`), never
  `final`. Hot reload re-reads getters, so an edit shows in the studio at
  once.
- The artboard is in output pixels (1290 x 2796 for `ShotSize.iphone69`).
  Later children draw on top.
- `load` runs outside the widget tree, in real time on both hosts. Open
  stores, read files and seed data there, never in `build`. It may await
  real work, including a future the app starts without awaiting (poll a
  loading flag with `Future.delayed`).
- `build` and `act` run in fake time in the render: its clock moves only
  when the actor waits. In the studio they run in real time. `act` must
  work in both, so use only the actor's own waits.
- Read the app's files with `env.readBytes` or `env.readText`, not
  `dart:io`: the studio may run in a macOS sandbox or on a simulator,
  where only the studio command can reach the project.
- `ScreenshotComposer(platform:)`, `TargetPlatform.iOS` by default, is the
  platform the app believes it runs on, in both hosts. The studio runs as
  a macOS app but lays out as an iPhone. Use `TargetPlatform.android`
  for Play shots.
- Sizes: `ShotSize.iphone69` (the default), `iphone65`, `ipad13`,
  `playPhone`, `playFeature`, or any `ShotSize(width, height)`.

## Pieces

Everything a person can move is a piece with an id, lower snake case and
unique in the shot.

| Widget | What it is |
| --- | --- |
| `Piece` | Any widget, placed with `left/top/right/bottom/width/height`, plus `scale`, `rotation`, `tiltX`, `tiltY` (degrees), `perspective`, `pivot`. |
| `Lift` | A copy of one widget inside a `DeviceScreen`, taken out of the phone. |
| `Headline` | One line of type, placed by the left end of its baseline. `halo` outlines the letters in the ground colour so lines behind stop short of them. |
| `Connector` | A thin line through points, with optional end dots. |

A phone is `PhoneFrame(width:, depth:, screen: DeviceScreen(id: 'phone',
child: <the app's real screen>))` inside a `Piece`. `depth` (screen
points, negative shows the left side) draws the side of a leaning phone.
`DeviceScreen` gives the app a real phone `MediaQuery` (402 x 874 points
at 3x, safe areas), so the screen lays out as on a device.

## Lift

```dart
Lift(
  id: 'plan_card',
  pick: Pick.text('Yearly').ancestor<PlanCard>(),
  dx: -70, dy: 6,          // artboard pixels from where the widget sits
  scale: 1.22, rotation: 0,
  tiltX: 0, tiltY: 0,      // degrees of 3D lean, with perspective:
  phoneTilt: 1,            // 0 = flat, 1 = inherits the phone's full matrix tilt
  corners: BorderRadius.circular(16),
  surface: const GlassSurface.clear(), // GlassSurface(), PlainSurface()
  leave: const LiftLeave.background(), // the default
)
```

- The lift starts exactly over the picked widget and follows the phone,
  also when the phone leans. `phoneTilt` (0 to 1, default 1) blends the
  device screen's matrix transform from none (0, flat facing the viewer)
  to the phone's full tilt (1).
- `GlassSurface.clear()` keeps the card exactly as it looks in the app
  and blurs whatever brighter ground shows through it, like a glass nav
  bar. `keepEdge` keeps the card's own border visible. `GlassSurface()`
  is frosted glass with a rim, sheen and light direction.
  `PlainSurface` draws the card as it is.
- `corners` must be the widget's own shape. A card that is half of a pair
  is round only on its outer side.
- A lift goes after the piece that holds its screen in the artboard's
  children.
- `LiftLeave.background()` (the default) rebuilds the page where the
  widget was from the pixels just around it, as if it had never been
  there. `LiftLeave.slot()` leaves a coloured hole; `LiftLeave.copy()`
  leaves the widget in place.
- A custom look is a `LiftSurface` subclass; it gets the card's size,
  corners and pixels.

## Backdrops

A set is one set: the same shots, pieces and layout files whatever it is
drawn on. Only its background can change, from a picker.

```dart
ScreenshotComposer(backdrops: const [Backdrop('doodles'), Backdrop('flat', name: 'Flat colour')])
```

- In `build`, `Backdrop.of(context)` says which backdrop is in force;
  keep what it means (the ground, the colour of the letters over it) in
  the app's own kit, keyed by its id. Everything else over the ground is
  defined once and is the same on every backdrop.
- The studio's top bar has a Background picker. It redraws the whole set
  at once, keeps each shot's state (only what reads the backdrop is built
  again), and saves the pick in `<directory>/set.json`.
- The render command draws the set on the backdrop saved there, or on the
  first one if none is. `--backdrop <id>` draws another without changing
  the pick. Every manifest entry names its backdrop.

## Components

Anything on a device screen that looks like a card is a component, in
every shot, with no code: a panel, a chip, a pill button, a tab bar. A
person can drag any of them out of the phone in the studio.

`CardRule` (the default `ScreenshotComposer.components`) decides by what a
widget draws, not by its type:

- a decoration with a fill, border or shadow, and round corners, a
  border or a shadow (a flat band of colour is not a card);
- a Material surface with a colour and a shape or an elevation;
- a custom painter whose first strokes fill or outline its whole box.

Boxes about the size of the screen are the page; dots and hairlines are
too small. A card's clip, tap target and painter share its box, so only
the outermost counts.

- A component nobody moved changes nothing in the picture. It is a
  handle, outlined with dashes in the studio.
- Once the layout file moves it, it becomes a lift: it leaves the page
  behind it and floats on `GlassSurface.clear()`, cut to the corners it
  drew.
- Its id is `card_` and the first three words of its text: `card_yearly`,
  `card_save_40`. With no text, its screen reader label; with neither,
  `card`. Repeats get `_2`, `_3`. A component on a screen other than
  `phone` gets the screen id in front: `tablet.card_yearly`.
- A widget one of the shot's own `Lift`s takes, and anything inside it,
  is skipped, so a shot can lift one card in code.
- Turn it off with `ScreenshotComposer(components: ComponentRule.none)` or
  `Artboard(components: false)`. An app with its own idea of a block
  subclasses `ComponentRule`. For parts the rule misses, add
  `Components(pick:, id:, corners:)` to the artboard after the phone.

## Time

A drawing that moves with time (a looping scene, a progress animation)
can be held at one moment. The app declares how once:

```dart
ScreenshotComposer(
  timepieces: const [
    WidgetTimepiece<LoopingScene>(
      readState: LoopingScene.progressOf, // 0..1 of its loop
      writeState: LoopingScene.holdAt,    // must do nothing if already there
    ),
  ],
)
```

`"time": 0.42` on a piece in the layout file holds every timepiece inside
it at that moment: under a lift or component, the picked widget; under a
piece, its whole child. A time alone does not move a component out of
the phone. In the studio, double-click a piece and drag across it.

## Pick

`Pick` finds a widget on a device screen. Widgets that are not shown
(another tab, off stage, fully transparent) never match. Widgets hidden
only from screen readers (`ExcludeSemantics`) are shown, so they do.

- `Pick.text('up')`, `Pick.textContaining('friends')`
- `Pick.type<PlanCard>()`, `Pick.key(const ValueKey('cta'))`
- `Pick.where((widget) => ..., 'description')`
- then `.ancestor<T>()`, `.containing(otherPick)`, `.at(1)`, `.first`,
  `.whereElement((element) => ..., 'description')`

To find out what is on a screen, render with the outline:
`dart run flutter_screenshot_composer render --tree <id>` writes
`out/<id>.<screen>.tree.txt`.

## Actor

`tap(pick)`, `tapAt(point)`, `drag(pick, offset)`, `dragFrom(point,
offset)`, `enterText(pick, text)`, `wait(duration)`, `waitFor(pick)`,
`sees(pick)`, `rects(pick)`, `runAsync(work)`. Points are screen points
of the device. Touches go straight to the app's widgets. Each takes
`screen:` for a device screen other than `phone`.

## Layout file

```json
{
  "phone": {"dx": 12, "rotation": -2},
  "plan_card": {"dy": -40, "scale": 1.1}
}
```

Keys are piece ids. Fields: `dx`, `dy` (artboard pixels), `scale`
(multiplies), `rotation`, `tiltX`, `tiltY` (degrees, added), `phoneTilt`
(0 to 1, how much of the device's matrix tilt a lifted element keeps),
`time` (0 to 1, see Time). Left-out
fields mean no change. A file with no adjustments is deleted. The code's
values are the home position; the file only holds what a person changed.

To make a hand adjustment permanent, add it to the values in the Dart
file and delete the entry. The studio's "Copy for an agent" button copies
the selected piece's id, file and current adjustment as text.

## Commands

Every command is `dart run flutter_screenshot_composer <command>`:

```
init                     add screenshot_composer/ to the app
render                   every shot -> screenshot_composer/out/
render 02_system         only these
render --backdrop <id>   on another backdrop than the picked one
render --tree 02_system  also the widget outline
studio                   the live board (macOS window)
studio -d <device>       on a simulator or another device
skill                    copy the agent skill into the app
```

More render options: `--out <dir>`, `--no-layout` (ignore the layout files),
`--layout-dir <dir>` (read `<dir>/<id>.layout.json` instead). To try a layout,
write it to a scratch folder and render with `--layout-dir` and `--out`; never
overwrite the owner's layout file to experiment. Under the hood the render is
`flutter test screenshot_composer/render_test.dart` with `SCREENSHOT_COMPOSER_*`
environment variables, which CI can run directly.

## Checking your work

After every render read `out/manifest.json`. Each shot lists its pieces
with `bounds` and `corners` in artboard pixels, its device screens, and
`warnings`. A warning means the picture is wrong even if a PNG was
written:

- a pick matched nothing, or more than one widget
- two pieces share an id
- a piece is wholly outside the picture (unmoved components excepted)
- the layout file names a piece that no longer exists
- an `act` step did not find its widget

Then look at the PNG.

## Studio

`dart run flutter_screenshot_composer studio` runs
`screenshot_composer/studio.dart` as a debug build of the app (`flutter run`,
macOS unless `-d` says otherwise) and serves it the project's files over the
Dart VM service. So it works in a sandboxed macOS app and on a simulator; the
app needs no extra entitlement. Saving a Dart file under `lib/` or the composer
folder hot-reloads it (`--watch <folder>` for more); a layout file changed on
disk is picked up at once.

Scroll pans, Cmd+scroll or pinch zooms, Space or middle drag pans. Click selects
the topmost piece, so a component over the phone wins; Option+click takes the
piece under the selected one. Drag moves it; corner handles scale; the top
handle turns (Shift snaps to 15 degrees). Double-click a piece with a timepiece
in it to pick its moment: drag across it (Shift is finer), arrows step it,
Delete clears it, Esc ends. For any lifted element or component, drag the
inspector's **Phone tilt** slider (0% to 100%, Shift snaps to 5%) to blend its
tilt from flat to the phone's matrix transform. The board shows still pictures,
retaken after every change. Arrows nudge, Delete resets the piece, Esc clears
the selection, Cmd+Z and Shift+Cmd+Z undo and redo, Cmd+0 fits the board, Cmd+1
is full size. Export writes the same PNGs as the render.

## Limits

- Stills only. One size per shot.
- A lift copies pixels, so it cannot show a state the screen is not in.
- The headless render has no plugins and no network, and draws text as
  boxes until fonts are loaded (`ComposerFonts`). Give the app fakes in
  `setUp` and `load`.
- The built-in phone frame and status bar are an iPhone's.
- The app's own unseeded randomness stays random; a shot that needs one
  outcome must deal again in `act` until it gets it.
