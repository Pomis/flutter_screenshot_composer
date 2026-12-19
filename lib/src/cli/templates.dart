/// The files `init` writes. `{{name}}` is the app's display
/// name, `{{package}}` its package name, `{{dir}}` the composer folder.
const scaffold = <String, String>{
  'project.dart': r'''
import 'package:flutter_screenshot_composer/flutter_screenshot_composer.dart';

import 'kit/app.dart';
import 'shots/01_home.dart';

/// {{name}}'s store screenshots, in store order.
///
/// A getter, not a final: a hot reload in the studio reads it again.
ScreenshotComposer get project => ScreenshotComposer(
  name: '{{name}}',
  setUp: setUpApp,
  shots: [homeShot],
);
''',
  'render_test.dart': r'''
// Draws every shot off screen into {{dir}}/out/:
// `dart run flutter_screenshot_composer render`.
import 'package:flutter_screenshot_composer/headless.dart';

import 'project.dart';

void main() => renderScreenshots(project);
''',
  'studio.dart': r'''
// The live canvas: `dart run flutter_screenshot_composer studio`.
import 'package:flutter_screenshot_composer/studio.dart';

import 'project.dart';

Future<void> main() => runStudio(() => project);
''',
  'kit/app.dart': r'''
// {{name}} as the shots see it: the real theme and screens, with fake
// services in place of the network, the store and the account.
import 'package:flutter/material.dart';
import 'package:flutter_screenshot_composer/flutter_screenshot_composer.dart';

/// Runs once per process, before any shot loads.
Future<void> setUpApp(ComposerEnv env) async {
  if (env.headless) {
    // `flutter test` draws text as boxes until fonts are loaded by hand.
    await ComposerFonts.loadAppFonts();
    await ComposerFonts.loadSystemFonts();
  }
  // App-wide fakes go here: in-memory preferences, a mock HTTP client, a
  // signed-in account. Never the real ones: the studio is a debug build of
  // the app on this machine.
}

/// One shot's own copy of the app's state. `load` makes it before the
/// shot is built; seed it there with what the screen should show.
class Fixture {
  Fixture._();

  static Future<Fixture> load(ComposerEnv env) async => Fixture._();

  void dispose() {}
}

/// The app's theme and services around [home], the way `main.dart` builds
/// them, but with the fixture's fakes.
class AppUnderTest extends StatelessWidget {
  const AppUnderTest({super.key, required this.fixture, required this.home});

  final Fixture fixture;
  final Widget home;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    // The app's own theme goes here.
    home: home,
  );
}

/// The phone every shot shows, [width] artboard pixels wide.
Widget phone(Widget app, {double width = 1050}) => PhoneFrame(
  width: width,
  screen: DeviceScreen(
    // Black over a light app, white over a dark one.
    overlay: const StatusBar(color: Color(0xFF000000)),
    child: app,
  ),
);

/// The headline type of every shot.
const headlineStyle = TextStyle(
  fontFamily: 'CupertinoSystemDisplay',
  fontSize: 120,
  height: 1.05,
  fontWeight: FontWeight.w700,
  letterSpacing: -2,
  color: Color(0xFFFFFFFF),
);
''',
  'shots/01_home.dart': r'''
import 'package:flutter/material.dart';
import 'package:flutter_screenshot_composer/flutter_screenshot_composer.dart';

import '../kit/app.dart';

/// The first screenshot. Replace the placeholder with a real screen of
/// {{name}}, reached through the fixture or `act`.
Shot<Fixture> get homeShot => Shot<Fixture>(
  id: '01_home',
  load: Fixture.load,
  dispose: (fixture) => fixture.dispose(),
  build: (context, fixture) => Artboard(
    background: const ColoredBox(color: Color(0xFF17193B)),
    children: [
      const Headline(
        'Say what it does',
        id: 'headline',
        left: 120,
        baseline: 330,
        style: headlineStyle,
      ),
      Piece(
        id: 'phone',
        left: 120,
        top: 500,
        child: phone(
          AppUnderTest(
            fixture: fixture,
            home: const Scaffold(
              body: Center(child: Text('A screen of {{name}}')),
            ),
          ),
        ),
      ),
    ],
  ),
);
''',
  '.gitignore': r'''
# Renders are rebuilt by `dart run flutter_screenshot_composer render`.
out/
''',
  'AGENTS.md': r'''
# {{name}} store screenshots

Built from the app's real widgets with
[flutter_screenshot_composer](https://pub.dev/packages/flutter_screenshot_composer).
Read the package's CONTRACT.md before changing a shot: it says how shots,
pieces, lifts and layout files work.

## Run

- `dart run flutter_screenshot_composer render [ids]` draws shots off
  screen into `{{dir}}/out/`. Read `out/manifest.json` for warnings, then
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
''',
};

/// `analysis_options.yaml` for the folder, when the app has one.
const analysisOptions = r'''
include: ../analysis_options.yaml

linter:
  rules:
    # A shot's file is named after its id, and ids start with their place
    # in the store so the renders sort in order: 01_home.dart.
    file_names: false
''';
