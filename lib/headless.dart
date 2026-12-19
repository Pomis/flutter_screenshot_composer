/// The render command: draws every shot off screen and writes PNGs.
///
/// ```dart
/// // screenshot_composer/render_test.dart
/// void main() => renderScreenshots(project);
/// ```
///
/// Run it with `flutter test screenshot_composer/render_test.dart`.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'src/actor.dart';
import 'src/layout.dart';
import 'src/manifest.dart';
import 'src/model.dart';
import 'src/outputs.dart';
import 'src/scope.dart';

/// Declares one test per shot. Each test writes `out/<id>.png`; together
/// they write `out/manifest.json`.
///
/// Environment variables, all starting with `SCREENSHOT_COMPOSER_`:
/// - `_SHOTS=02_streak,03_detail` renders only those shots.
/// - `_BACKDROP=<id>` draws the set on that backdrop instead of the one
///   saved in `set.json`.
/// - `_OUT=/some/dir` writes there instead of `<directory>/out`.
/// - `_NO_LAYOUT=1` ignores the layout files: pieces stay where the effect
///   files put them.
/// - `_LAYOUT_DIR=/some/dir` reads `<dir>/<id>.layout.json` instead of the
///   real layout files, to try a layout out.
/// - `_TREE=1` also writes `out/<id>.<screen>.tree.txt`, an outline of the
///   app widgets on each device screen with their boxes.
void renderScreenshots(ScreenshotComposer project) {
  TestWidgetsFlutterBinding.ensureInitialized();
  final env = ComposerEnv(
    headless: true,
    appRoot: Directory.current.path,
    directory: project.directory,
  );
  final only = (Platform.environment['SCREENSHOT_COMPOSER_SHOTS'] ?? '')
      .split(',')
      .map((id) => id.trim())
      .where((id) => id.isNotEmpty)
      .toSet();
  final outPath =
      Platform.environment['SCREENSHOT_COMPOSER_OUT'] ?? env.outDirectory;
  final writeTrees =
      (Platform.environment['SCREENSHOT_COMPOSER_TREE'] ?? '').isNotEmpty;
  final manifest = <String, Object?>{};

  final unknown = only.difference({for (final shot in project.shots) shot.id});
  if (unknown.isNotEmpty) {
    test('SCREENSHOT_COMPOSER_SHOTS', () {
      fail(
        'No shot named ${unknown.join(', ')}. '
        'Shots: ${project.shots.map((shot) => shot.id).join(', ')}.',
      );
    });
  }
  final backdropId = Platform.environment['SCREENSHOT_COMPOSER_BACKDROP'] ?? '';
  final backdrop = backdropId.isEmpty
      ? project.backdropIn(env)
      : project.backdrops.where((b) => b.id == backdropId).firstOrNull;
  if (backdrop == null) {
    test('SCREENSHOT_COMPOSER_BACKDROP', () {
      fail(
        'No backdrop named $backdropId. '
        'Backdrops: ${project.backdrops.map((b) => b.id).join(', ')}.',
      );
    });
    return;
  }

  setUpAll(() async {
    await project.setUp?.call(env);
  });

  tearDownAll(() {
    final lines = _writeManifest(project, outPath, manifest, only);
    // ignore: avoid_print
    if (lines.isNotEmpty) print(lines.join('\n'));
  });

  for (final shot in project.shots) {
    if (only.isNotEmpty && !only.contains(shot.id)) continue;
    testWidgets(shot.id, (tester) async {
      await _renderShot(
        tester,
        project: project,
        env: env,
        shot: shot,
        backdrop: backdrop,
        outPath: outPath,
        manifest: manifest,
        writeTrees: writeTrees,
      );
    });
  }
}

/// Writes `manifest.json` in [outPath] and returns the lines to print.
List<String> _writeManifest(
  ScreenshotComposer project,
  String outPath,
  Map<String, Object?> manifest,
  Set<String> only,
) {
  if (manifest.isEmpty) return const [];
  final file = File('$outPath/manifest.json');
  var previous = <String, Object?>{};
  if (file.existsSync()) {
    try {
      previous = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
    } on FormatException {
      // A broken manifest is replaced.
    }
  }
  // A shot that was renamed or removed leaves its pictures behind.
  deleteRemovedShotFiles(
    outPath,
    previousIds: previous.keys,
    currentIds: {for (final shot in project.shots) shot.id},
  );
  // A partial run keeps the entries of the shots it did not render.
  final merged = <String, Object?>{if (only.isNotEmpty) ...previous};
  merged.addAll(manifest);
  final ordered = {
    for (final shot in project.shots)
      if (merged.containsKey(shot.id)) shot.id: merged[shot.id],
  };
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(ordered)}\n',
  );
  final problems = [
    for (final entry in manifest.entries)
      for (final warning
          in (entry.value! as Map<String, Object?>)['warnings']!
              as List<Object?>)
        '${entry.key}: $warning',
  ];
  return [
    'screenshot_composer: wrote ${manifest.length} shot(s) to $outPath',
    for (final problem in problems) 'screenshot_composer warning: $problem',
  ];
}

Future<void> _renderShot(
  WidgetTester tester, {
  required ScreenshotComposer project,
  required ComposerEnv env,
  required Shot<Object?> shot,
  required Backdrop backdrop,
  required String outPath,
  required Map<String, Object?> manifest,
  required bool writeTrees,
}) async {
  tester.view.physicalSize = shot.size.size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  debugDefaultTargetPlatformOverride = project.platform;
  // Tests draw shadows as solid slabs unless this is off.
  debugDisableShadows = false;

  // A headless run has no plugins at all, so a missing one is not a
  // fault of the shot. Everything else still fails the render.
  final reportError = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exception is MissingPluginException) return;
    reportError?.call(details);
  };

  // SCREENSHOT_COMPOSER_LAYOUT_DIR reads `<dir>/<id>.layout.json` instead, so
  // an agent can try a layout without touching the real one.
  final layoutDir = Platform.environment['SCREENSHOT_COMPOSER_LAYOUT_DIR'];
  final layout = ShotLayout(
    path: layoutDir == null
        ? env.layoutPath(shot.id)
        : '$layoutDir/${shot.id}.layout.json',
  );
  // SCREENSHOT_COMPOSER_NO_LAYOUT=1 draws the effect file's own positions.
  final layoutError =
      Platform.environment['SCREENSHOT_COMPOSER_NO_LAYOUT'] == '1'
      ? null
      : layout.read();
  final controller = ShotController(
    shot: shot,
    env: env,
    layout: layout,
    timepieces: project.timepieces,
    componentRule: project.components,
    backdrop: backdrop,
  );
  Object? data;
  try {
    data = await tester.runAsync<Object?>(() => shot.runLoad(env));
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: ShotView(controller: controller, data: data),
        ),
      ),
    );
    final actor = _HeadlessActor(controller, tester);
    await actor.wait(const Duration(milliseconds: 300));
    await shot.runAct(actor, data);
    await actor.wait(shot.settle);
    // Pictures that came in late still get their fade-in.
    if (await actor.finishImages()) {
      await actor.wait(const Duration(milliseconds: 400));
    }

    // Lifts draw from a picture of the screen: retake it on the final
    // frame, then let the lifts draw it.
    controller.refreshSnapshots();
    await tester.pump();
    await tester.pump();

    final boundary = controller.artboardBoundary!;
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      Directory(outPath).createSync(recursive: true);
      File(
        '$outPath/${shot.id}.png',
      ).writeAsBytesSync(bytes!.buffer.asUint8List());
    });

    final entry = describeShot(controller);
    if (layoutError != null) {
      (entry['warnings']! as List<String>).add(layoutError);
    }
    manifest[shot.id] = {'png': '${shot.id}.png', ...entry};
    if (writeTrees) {
      for (final screen in controller.screens.entries) {
        File(
          '$outPath/${shot.id}.${screen.key}.tree.txt',
        ).writeAsStringSync(describeScreen(screen.value));
      }
    }
  } finally {
    // Unmount, then let the app's pending timers run out.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
    shot.runDispose(data);
    controller.dispose();
    debugDisableShadows = true;
    debugDefaultTargetPlatformOverride = null;
    FlutterError.onError = reportError;
  }
}

class _HeadlessActor extends ShotActor {
  _HeadlessActor(super.controller, this.tester);

  final WidgetTester tester;

  @override
  Future<void> wait(Duration duration) async {
    // Steps, not one jump: animations need their frames in between.
    const step = Duration(milliseconds: 50);
    var left = duration;
    while (left > Duration.zero) {
      final next = left < step ? left : step;
      await tester.pump(next);
      left -= next;
    }
    await finishImages();
  }

  /// A test's clock is fake, but pictures are read and decoded in real
  /// time. This gives the ones still loading that time. Returns whether
  /// there were any.
  Future<bool> finishImages() async {
    final cache = PaintingBinding.instance.imageCache;
    if (cache.pendingImageCount == 0) return false;
    for (var round = 0; round < 60 && cache.pendingImageCount > 0; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    return true;
  }

  @override
  Future<R> runAsync<R>(Future<R> Function() work) async =>
      (await tester.runAsync(work)) as R;
}
