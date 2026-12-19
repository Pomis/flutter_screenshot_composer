import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_screenshot_composer/flutter_screenshot_composer.dart';
import 'package:flutter_screenshot_composer/src/outputs.dart';
import 'package:flutter_screenshot_composer/src/pick.dart';

RenderObject _paragraphOf(WidgetTester tester, String text) =>
    tester.renderObject(find.text(text, skipOffstage: false));

void main() {
  testWidgets('a pick sees text hidden only from screen readers', (
    tester,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            const ExcludeSemantics(child: Text('excluded')),
            Semantics(excludeSemantics: true, child: const Text('annotated')),
            const IndexedStack(children: [Text('front'), Text('behind')]),
            const Offstage(child: Text('offstage')),
            const Opacity(opacity: 0, child: Text('clear')),
          ],
        ),
      ),
    );
    final shown = shownRenderObjects(tester.renderObject(find.byType(Column)));
    expect(shown, contains(_paragraphOf(tester, 'excluded')));
    expect(shown, contains(_paragraphOf(tester, 'annotated')));
    expect(shown, contains(_paragraphOf(tester, 'front')));
    // What is not painted stays out.
    expect(shown, isNot(contains(_paragraphOf(tester, 'behind'))));
    expect(shown, isNot(contains(_paragraphOf(tester, 'offstage'))));
    expect(shown, isNot(contains(_paragraphOf(tester, 'clear'))));
  });

  testWidgets('a headline is measured again when fonts change', (tester) async {
    final shot = Shot<void>(
      id: 'type',
      settle: Duration.zero,
      build: (context, _) => const Artboard(
        background: SizedBox(),
        children: [
          Headline(
            'Late font',
            id: 'line',
            left: 10,
            baseline: 100,
            style: TextStyle(fontSize: 60),
          ),
        ],
      ),
    );
    tester.view.physicalSize = shot.size.size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = ShotController(
      shot: shot,
      env: const ComposerEnv(headless: true, appRoot: '/', directory: 'sp'),
      layout: ShotLayout(),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ShotView(controller: controller, data: null),
      ),
    );
    CustomPainter? painter() => tester
        .widget<CustomPaint>(
          find.descendant(
            of: find.byType(Headline),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter;
    final before = painter();

    // What the engine sends when a font is registered.
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.system.name,
      SystemChannels.system.codec.encodeMessage({'type': 'fontsChange'}),
      (_) {},
    );
    await tester.pump();

    expect(painter(), isNot(same(before)));
    expect(painter()!.shouldRepaint(before!), isTrue);
  });

  group('deleteRemovedShotFiles', () {
    late Directory out;
    setUp(
      () =>
          out = Directory.systemTemp.createTempSync('screenshot_composer_out'),
    );
    tearDown(() => out.deleteSync(recursive: true));

    List<String> names() =>
        [for (final file in out.listSync()) file.uri.pathSegments.last]..sort();

    test('removes a renamed shot and keeps everything else', () {
      for (final name in [
        '01_home.png',
        '01_home.phone.tree.txt',
        '01_today.png',
        '02_streak.png',
        '02_streak.phone.tree.txt',
        '01_home.notes.md',
        'cover.png',
      ]) {
        File('${out.path}/$name').writeAsStringSync('x');
      }
      deleteRemovedShotFiles(
        out.path,
        previousIds: ['01_home', '02_streak'],
        currentIds: {'01_today', '02_streak'},
      );
      expect(names(), [
        '01_home.notes.md',
        '01_today.png',
        '02_streak.phone.tree.txt',
        '02_streak.png',
        'cover.png',
      ]);
    });

    test('does nothing to a missing folder', () {
      deleteRemovedShotFiles(
        '${out.path}/missing',
        previousIds: ['01_home'],
        currentIds: const {},
      );
      expect(names(), isEmpty);
    });
  });
}
