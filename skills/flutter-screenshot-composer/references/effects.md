# Effects

What a shot can do. Units are artboard pixels (1290 x 2796 for
`ShotSize.iphone69`) unless said otherwise. CONTRACT.md has every field.

## A phone, straight on

```dart
Piece(
  id: 'phone',
  left: 145,
  top: 560,
  child: PhoneFrame(
    width: 1000,
    screen: DeviceScreen(
      overlay: const StatusBar(color: Color(0xFFFFFFFF)),
      child: MyApp(store: fixture.store),
    ),
  ),
)
```

`DeviceScreen` gives the app an iPhone's `MediaQuery` (402 x 874 points
at 3x, safe areas), so it lays out as on the device. The frame is drawn
around it; `PhoneFrame.height` tells how tall it comes out.

## A leaning phone

```dart
Piece(
  id: 'phone',
  left: 210,
  top: 620,
  rotation: 4,      // degrees, clockwise
  tiltY: -14,       // degrees of 3D lean
  child: PhoneFrame(width: 1000, depth: 9, screen: ...),
)
```

`depth` (screen points) draws the phone's side; its sign picks the side
that shows. Lean every phone of a set by a few chosen angles rather than
a different one per shot.

## A card out of the phone

```dart
Lift(
  id: 'summary',
  pick: Pick.type<SummaryCard>(),
  dx: -150, dy: -40, scale: 1.22,
  phoneTilt: 0,                         // 0 flat to the viewer, 1 leans with the phone
  corners: BorderRadius.circular(24),   // the widget's own corners
  surface: const GlassSurface.clear(),  // or PlainSurface(), GlassSurface()
)
```

A lift goes after the phone piece in the artboard. It starts exactly over
the widget and copies its pixels, so it can only show what the screen
shows. `leave` says what stays behind: `LiftLeave.background()` (the
default: the page as if the card were never there), `LiftLeave.slot()`
(a coloured hole) or `LiftLeave.copy()` (the card stays too). The
corners must be the widget's own, or the cut shows.

## Headlines

```dart
Headline('Every day', id: 'line_1', left: 110, baseline: 290, style: style),
Headline('counts.', id: 'line_2', left: 110, baseline: 430, style: accent),
```

Placed by the left end of the baseline, the way a designer measures
type. One piece per line, so a person can move each. Store screenshots
are read at search-result size: keep headlines to a few large words.
Load the headline font in both hosts (see fakes.md, Fonts).

## Backdrops

A set can be drawn on more than one background; the studio has a picker
and the render draws the picked one (`--backdrop <id>` for another).

```dart
ScreenshotComposer(backdrops: const [Backdrop('ink'), Backdrop('sky', name: 'Sky')], ...)
```

In `build`, `Backdrop.of(context)` says which is in force. Keep what a
backdrop means (its ground, the colour of the words over it) in the kit,
keyed by its id. Everything else is the same on every backdrop.

## Driving the app

```dart
act: (actor, fixture) async {
  await actor.tap(Pick.text('Read 20 pages'));
  await actor.waitFor(Pick.text('days in a row'));
  await actor.drag(Pick.type<ListView>(), const Offset(0, -300));
  await actor.enterText(Pick.type<TextField>(), 'pizza');
},
```

Points are the phone's screen points. Use only the actor's waits: `act`
runs in real time in the studio and fake time in the render.

## Picks

`Pick.text('Yearly')`, `Pick.textContaining('trial')`, `Pick.type<PlanCard>()`,
`Pick.key(const ValueKey('cta'))`, `Pick.where((w) => ..., 'description')`, then
`.ancestor<T>()`, `.containing(pick)`, `.at(1)`, `.first`. A pick must find
exactly one widget that is shown; hidden tabs and routes never match. Run `dart
run flutter_screenshot_composer render --tree <id>` to see what a screen holds.

## Two phones, or a tablet

Give each `DeviceScreen` its own `id` (`'phone'`, `'second'`) and pass
`screen: 'second'` to lifts and actor calls. Another device is a
`DeviceSpec(name:, size:, pixelRatio:, safeArea:, screenRadius:, island:)`
passed to both `DeviceScreen` and `PhoneFrame`, with the shot's `size`.

## Components

Anything on a phone screen that looks like a card (a decorated box with a fill
or border and round corners, a Material surface, a painted card) is a component:
a person can drag it out of the phone in the studio with no code. Its id is
`card_` and its first words (`card_weekly_plan`). A component nobody moved
changes nothing. Turn them off with `ScreenshotComposer(components:
ComponentRule.none)`, or add parts the rule misses with `Components(pick:, id:,
corners:)` after the phone.

## A moving drawing held still

A looping animation can be held at a chosen moment. Declare its widget
once:

```dart
ScreenshotComposer(timepieces: [
  WidgetTimepiece<LoopingScene>(
    readState: (state) => (state as LoopingSceneState).progress,
    writeState: (state, time) => (state as LoopingSceneState).holdAt(time),
  ),
], ...)
```

Then `"time": 0.42` on a piece in its layout file holds every timepiece
inside it. A person picks the moment in the studio by double-clicking
the piece and dragging.

## Other stores

`ShotSize.iphone65`, `ShotSize.ipad13`, `ShotSize.playPhone`,
`ShotSize.playFeature`, or `ShotSize(w, h)`. For an Android set use
`ScreenshotComposer(platform: TargetPlatform.android)` and an Android
`DeviceSpec`; the built-in frame and status bar are iPhone-like.
