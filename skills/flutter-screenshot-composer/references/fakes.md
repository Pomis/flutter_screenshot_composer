# Fakes

A shot runs the app's real widgets in two hosts:

- **The render** (`dart run flutter_screenshot_composer render`) is a `flutter
  test` run. It has no plugins, no network (every `HttpClient` request gets a
  400), a fake clock that only moves when the shot waits, and draws letters as
  boxes until fonts are loaded.
- **The studio** is a debug build of the app on the owner's machine. It
  has the plugins that support that platform and a real network. A call
  that is not faked reaches the owner's real data.

So fake at the app's own seams, the way its tests do, and the fake works
in both. A summary per kind of dependency follows; prefer what the app
already has.

## Fakes the app already has

They come in three kinds, and only the first is ready to use:

- **Public fakes under `lib/`** (a `FakeRepository`, an in-memory
  service, a `forTesting` constructor): import them.
- **Private classes in other entry points** (`_PreviewViewModel` in a
  `main_preview.dart`): copy them into `kit/`. Note where each copy came
  from in `screenshot_composer/AGENTS.md`, and tell the owner that moving the
  original into `lib/` would let both share it.
- **Mocks under `test/`** (mocktail, mockito): they are stubbed call by
  call inside one test and need test-only packages. Write a plain fake
  class in `kit/` instead.

A demo entry point that builds its own copy of a screen
(`main_mock.dart` with hand-made widgets) is not the app. Never use it as
a shot.

## Where fakes go

- Process-wide (fonts, a global HTTP override, a service locator):
  `setUpApp(env)` in the kit. It runs once, before any shot loads.
- Per shot (a store with data, a signed-in user, a feature flag):
  `Fixture.load(env)`. The studio shows every shot at once, so a fake
  held in a global is shared by all of them, and the last shot to load
  wins. Pass per-shot state down through the app's dependency injection.
  A global gets set once, in `setUpApp`, with values every shot agrees
  on.
- Headless only (a mocked platform channel): `render_test.dart`, before
  `renderScreenshots(project)`. It is the only file that may use
  `flutter_test` APIs; the kit is also compiled into the studio.

## Dependency injection

- **Provider**: build the same `MultiProvider` as `main.dart`, with the
  fixture's fakes as `.value` providers.
- **Riverpod**: `ProviderScope(overrides:
  [repoProvider.overrideWithValue(fake)])`.
- **Bloc**: `BlocProvider(create: (_) => MyCubit(fakeRepo))`, or a cubit
  seeded with the state to show.
- **GetIt and other globals**: register fakes in `setUpApp`. Shots on the
  studio board share them (see above).

## Storage

- **shared_preferences**: call `SharedPreferences.setMockInitialValues`
  once, in `setUpApp`. It swaps the store for an in-memory one in both
  hosts, so the owner's real preferences are never read or written. It
  is marked for tests, so put
  `// ignore: invalid_use_of_visible_for_testing_member` above it. The
  store is one global, shared by every shot on the studio board: give it
  only values every shot agrees on. Calling it again in `load` resets the
  store under the shots already on the board. A shot that needs its own
  value gets it through the app's preferences wrapper, faked in the
  fixture. `SharedPreferencesAsync` has an in-memory platform in
  `shared_preferences_platform_interface`.
- **Databases**: open them in memory (drift `NativeDatabase.memory()`,
  sqflite through `sqflite_common_ffi` with `inMemoryDatabasePath`) and
  seed them in `load`.
- **path_provider**: fake the app's own wrapper, or set
  `PathProviderPlatform.instance` to a fake that returns a temp folder.
- **Secure storage, keychain**: fake the app's wrapper; never read the
  real one.

## Network and backends

- **package:http**: inject `MockClient` from `package:http/testing.dart`
  that answers each path with fixture JSON.
- **Dio**: an interceptor that resolves requests with fixture responses.
- **Firebase, Supabase, other SDKs**: do not initialize them. Fake the
  repositories the screens read from. An auth state comes from a fake
  auth service that reports a signed-in user.
- **Images from the network** fail in the render. Show bundled assets,
  `MemoryImage` from `env.readBytes`, or let the fake API return asset
  URLs the app can load.

## Purchases, analytics, notifications

- Purchases (RevenueCat, in_app_purchase): a fake service that reports
  the entitlement the shot needs (often: subscribed, so no paywall
  covers the screen; or not, for a paywall shot).
- Analytics and crash reporting: no-op implementations.
- Notifications, permissions: a fake that reports them granted or off,
  whichever the screen should show.

## Time and chance

- The clock: inject `now` (the `clock` package, or the app's own). A
  screen that shows dates should show a fixed, plausible day.
- Randomness: seed it in the fixture. When the app's randomness cannot be
  seeded, deal again in `act` until the wanted outcome shows.
- Animations run for `settle` (3 s by default) before the frame. A looping
  animation can be held at a moment with a `Timepiece` (CONTRACT.md).
- `load` runs in real time in both hosts; `build` and `act` run on the
  render's fake clock. Work the app starts without awaiting (a view
  model's `onScreenVisible` that loads data) finishes only in real time,
  so wait for it in `load`: poll the model's loading flag with
  `Future.delayed`, with a limit.
- The platform: the app sees `ScreenshotComposer.platform` (iOS by default) in
  both hosts, even when the studio runs as a macOS app. Code that
  branches on it ("swipe up" on phones, "press Space" on desktop) shows
  the phone text.

## Fonts

The render needs fonts loaded by hand:

```dart
if (env.headless) {
  await ComposerFonts.loadAppFonts();    // fonts in the pubspec, icons
  await ComposerFonts.loadSystemFonts(); // the platform font, from macOS
}
```

- `loadSystemFonts` reads San Francisco from the host when the render
  runs on macOS. On Linux (CI) pass `font:` (Inter is close) or the text
  that uses the system font falls back to boxes.
- **google_fonts**: it fetches fonts over the network, which the render
  does not have, and the failure fails the shot. Bundle the TTFs as
  assets under their Google Fonts file names (`Inter-Regular.ttf`,
  `Inter-Bold.ttf`; the package finds them in the asset manifest) and set
  `GoogleFonts.config.allowRuntimeFetching = false` in `setUpApp`.
  Adding assets changes the app, so ask the owner first. Even bundled, a
  face loads the first time a style asks for it, after the first frame.
  So in `setUpApp`, in both hosts, create every google_fonts style the
  shots use (the headline style too) and wait for them:

  ```dart
  GoogleFonts.config.allowRuntimeFetching = false;
  headlineStyle;                    // a getter that calls GoogleFonts.outfit(...)
  await GoogleFonts.pendingFonts();
  ```
- A font that is not in the pubspec (a headline face only the shots use): keep
  the file in `screenshot_composer/fonts/` and load it in both hosts with
  `ComposerFonts.load('Display', [await
  env.readBytes('screenshot_composer/fonts/Display.ttf')])`.

## Files

Read the app's files (fixtures, fonts) with `env.readBytes(relative)` or
`env.readText(relative)`, never `dart:io`. The studio may run in a macOS
sandbox or on a simulator, where it cannot open the project folder; the
studio command serves the files to it.

## Platform channels (last resort)

When a plugin call cannot be faked behind the app's own seam, mock its
channel for the render only, in `render_test.dart`:

```dart
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('vendor/plugin'),
          (call) async => null);
  renderScreenshots(project);
}
```

The studio still calls the real plugin, so make sure that is harmless.
