import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_screenshot_composer/flutter_screenshot_composer.dart';
import 'package:flutter_screenshot_composer/src/manifest.dart';
import 'package:flutter_screenshot_composer/src/piece.dart';
import 'package:flutter_screenshot_composer/studio.dart';

const _cardKey = ValueKey('card');
const _cardRect = Rect.fromLTWH(20, 100, 200, 120);
const _phoneWidth = 800.0;

/// A stand-in app: one keyed card on a dark screen.
class _DemoApp extends StatelessWidget {
  const _DemoApp();

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      const Positioned.fill(child: ColoredBox(color: Color(0xFF101014))),
      Positioned.fromRect(
        rect: _cardRect,
        child: const ColoredBox(key: _cardKey, color: Color(0xFF2A2D36)),
      ),
    ],
  );
}

Shot<void> _demoShot({double liftDx = 0, double liftScale = 1}) => Shot<void>(
  id: 'demo',
  settle: Duration.zero,
  build: (context, _) => Artboard(
    background: const ColoredBox(color: Color(0xFF7799FF)),
    children: [
      const Piece(
        id: 'phone',
        left: 200,
        top: 400,
        child: PhoneFrame(
          width: _phoneWidth,
          screen: DeviceScreen(child: _DemoApp()),
        ),
      ),
      Lift(
        id: 'card',
        pick: Pick.key(_cardKey),
        dx: liftDx,
        scale: liftScale,
        corners: BorderRadius.circular(12),
        surface: const GlassSurface(),
      ),
    ],
  ),
);

/// Artboard pixels per screen point of the demo phone.
double get _pixelsPerPoint => _phoneWidth / (402 + 13 * 2);

Rect _cardOnArtboard({Offset phoneShift = Offset.zero}) {
  final screenOrigin =
      const Offset(200, 400) +
      Offset(13 * _pixelsPerPoint, 13 * _pixelsPerPoint) +
      phoneShift;
  return Rect.fromLTWH(
    screenOrigin.dx + _cardRect.left * _pixelsPerPoint,
    screenOrigin.dy + _cardRect.top * _pixelsPerPoint,
    _cardRect.width * _pixelsPerPoint,
    _cardRect.height * _pixelsPerPoint,
  );
}

Rect _boundsOf(ShotController controller, String pieceId) {
  final pieces = describeShot(controller)['pieces']! as List<Object?>;
  final piece =
      pieces.firstWhere((piece) => (piece! as Map)['id'] == pieceId)! as Map;
  final bounds = (piece['bounds'] as List).cast<num>();
  return Rect.fromLTWH(
    bounds[0].toDouble(),
    bounds[1].toDouble(),
    bounds[2].toDouble(),
    bounds[3].toDouble(),
  );
}

Future<ShotController> _mount(
  WidgetTester tester,
  Shot<Object?> shot, {
  Map<String, PieceDelta> layout = const {},
  List<Timepiece> timepieces = const [],
}) async {
  tester.view.physicalSize = shot.size.size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final controller = ShotController(
    shot: shot,
    env: const ComposerEnv(headless: true, appRoot: '/', directory: 'sp'),
    layout: ShotLayout()..replaceAll(layout),
    timepieces: timepieces,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: ShotView(controller: controller, data: null),
      ),
    ),
  );
  // A lift measures after a frame and draws on the next one.
  await tester.pump();
  await tester.pump();
  return controller;
}

void _expectRect(Rect actual, Rect expected) {
  expect(actual.left, moreOrLessEquals(expected.left, epsilon: 0.6));
  expect(actual.top, moreOrLessEquals(expected.top, epsilon: 0.6));
  expect(actual.width, moreOrLessEquals(expected.width, epsilon: 0.6));
  expect(actual.height, moreOrLessEquals(expected.height, epsilon: 0.6));
}

/// A card with a name and a clock, like a grid card with an animation.
class _Tile extends StatelessWidget {
  const _Tile(this.name);

  final String name;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: const Color(0xFF2A2D36),
    child: Column(children: [Text(name), const _Clock()]),
  );
}

class _Clock extends StatefulWidget {
  const _Clock();

  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  double time = 0.5;

  @override
  Widget build(BuildContext context) => const SizedBox(width: 10, height: 10);
}

const _clockTimepiece = WidgetTimepiece<_Clock>(
  readState: _readClock,
  writeState: _writeClock,
);

double _readClock(State<_Clock> state) => (state as _ClockState).time;

void _writeClock(State<_Clock> state, double time) =>
    (state as _ClockState).time = time;

Shot<void> _tilesShot() => Shot<void>(
  id: 'tiles',
  settle: Duration.zero,
  build: (context, _) => Artboard(
    children: [
      const Piece(
        id: 'phone',
        left: 200,
        top: 400,
        child: PhoneFrame(
          width: _phoneWidth,
          screen: DeviceScreen(
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Stack(
                children: [
                  Positioned(
                    left: 20,
                    top: 100,
                    width: 150,
                    height: 100,
                    child: _Tile('Alpha'),
                  ),
                  Positioned(
                    left: 200,
                    top: 100,
                    width: 150,
                    height: 100,
                    child: _Tile('Beta'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      Components(pick: Pick.type<_Tile>(), id: Components.textId('tile')),
    ],
  ),
);

String? _kindOf(ShotController controller, String pieceId) {
  final pieces = describeShot(controller)['pieces']! as List<Object?>;
  for (final piece in pieces) {
    final map = piece! as Map;
    if (map['id'] == pieceId) return map['kind'] as String;
  }
  return null;
}

class _CardPainter extends CustomPainter {
  const _CardPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14)),
      Paint()..color = const Color(0xFF22252D),
    );
  }

  @override
  bool shouldRepaint(_CardPainter oldDelegate) => false;
}

/// A screen with three cards drawn three ways, and two things that are
/// not cards: a flat band of colour and a dot.
Shot<void> _cardsShot() => Shot<void>(
  id: 'cards',
  settle: Duration.zero,
  build: (context, _) => const Artboard(
    children: [
      Piece(
        id: 'phone',
        child: PhoneFrame(
          width: _phoneWidth,
          screen: DeviceScreen(
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Stack(
                children: [
                  Positioned(
                    left: 20,
                    top: 100,
                    width: 160,
                    height: 90,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color(0xFF22252D),
                        borderRadius: BorderRadius.all(Radius.circular(12)),
                      ),
                      child: Text('Decorated'),
                    ),
                  ),
                  Positioned(
                    left: 200,
                    top: 100,
                    width: 160,
                    height: 90,
                    child: CustomPaint(
                      painter: _CardPainter(),
                      child: Text('Painted'),
                    ),
                  ),
                  Positioned(
                    left: 20,
                    top: 220,
                    width: 100,
                    height: 40,
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: Color(0xFF22252D),
                        shape: StadiumBorder(),
                      ),
                      child: Text('Pill'),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    top: 300,
                    width: 402,
                    height: 60,
                    child: ColoredBox(
                      color: Color(0xFF30333A),
                      child: Text('Band'),
                    ),
                  ),
                  Positioned(
                    left: 20,
                    top: 400,
                    width: 6,
                    height: 6,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Color(0xFFFFFFFF),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  ),
);

void main() {
  testWidgets('anything that looks like a card is a component', (tester) async {
    final controller = await _mount(tester, _cardsShot());
    await tester.pump();

    final components = [
      for (final piece in describeShot(controller)['pieces']! as List<Object?>)
        if (piece case {'kind': 'component', 'id': final String id}) id,
    ];
    expect(
      components,
      unorderedEquals(['card_decorated', 'card_painted', 'card_pill']),
    );
  });

  testWidgets('components are handles until the layout moves them', (
    tester,
  ) async {
    final controller = await _mount(
      tester,
      _tilesShot(),
      layout: const {'tile_alpha': PieceDelta(dx: 40)},
    );
    await tester.pump();

    expect(_kindOf(controller, 'tile_alpha'), 'lift');
    expect(_kindOf(controller, 'tile_beta'), 'component');
    expect(controller.warnings.value, isEmpty);
  });

  testWidgets('a time in the layout holds the timepieces of that piece', (
    tester,
  ) async {
    final controller = await _mount(
      tester,
      _tilesShot(),
      layout: const {'tile_beta': PieceDelta(time: 0.25)},
      timepieces: const [_clockTimepiece],
    );
    await tester.pump();

    final clocks = tester
        .stateList<_ClockState>(find.byType(_Clock))
        .map((state) => state.time)
        .toList();
    expect(clocks, [0.5, 0.25]);
    // Time alone does not move a component out of the phone.
    expect(_kindOf(controller, 'tile_beta'), 'component');
  });

  test('a time survives the layout file', () {
    final text = ShotLayout.encode(const {
      'card': PieceDelta(dx: 4, time: 0.4251),
    });
    expect(text, contains('"time": 0.425'));
    expect(ShotLayout.decode(text)['card']!.time, 0.425);
  });

  testWidgets('a lift starts exactly over the widget it picks', (tester) async {
    final controller = await _mount(tester, _demoShot());

    _expectRect(_boundsOf(controller, 'card'), _cardOnArtboard());
    expect(controller.warnings.value, isEmpty);
  });

  testWidgets('a lift moves and scales about its own centre', (tester) async {
    final controller = await _mount(
      tester,
      _demoShot(liftDx: -60, liftScale: 1.5),
    );

    final home = _cardOnArtboard();
    _expectRect(
      _boundsOf(controller, 'card'),
      Rect.fromCenter(
        center: home.center.translate(-60, 0),
        width: home.width * 1.5,
        height: home.height * 1.5,
      ),
    );
  });

  testWidgets('the layout file moves a piece, and a lift follows its phone', (
    tester,
  ) async {
    final controller = await _mount(
      tester,
      _demoShot(),
      layout: const {'phone': PieceDelta(dx: 50, dy: -30)},
    );

    expect(_boundsOf(controller, 'phone').topLeft, const Offset(250, 370));
    _expectRect(
      _boundsOf(controller, 'card'),
      _cardOnArtboard(phoneShift: const Offset(50, -30)),
    );

    controller.layout.set('card', const PieceDelta(dx: 10, rotation: 90));
    await tester.pump();
    await tester.pump();
    final turned = _boundsOf(controller, 'card');
    final home = _cardOnArtboard(phoneShift: const Offset(50, -30));
    expect(turned.width, moreOrLessEquals(home.height, epsilon: 0.6));
    expect(turned.center.dx, moreOrLessEquals(home.center.dx + 10, epsilon: 1));
  });

  testWidgets('a pick that finds nothing is reported, not drawn', (
    tester,
  ) async {
    final shot = Shot<void>(
      id: 'demo',
      settle: Duration.zero,
      build: (context, _) => Artboard(
        children: [
          const Piece(
            id: 'phone',
            child: PhoneFrame(
              width: _phoneWidth,
              screen: DeviceScreen(child: _DemoApp()),
            ),
          ),
          Lift(id: 'ghost', pick: Pick.text('not here')),
        ],
      ),
    );
    final controller = await _mount(
      tester,
      shot,
      layout: const {'old_piece': PieceDelta(dx: 4)},
    );

    final warnings = describeShot(controller)['warnings']! as List<String>;
    expect(warnings, contains(contains('matched nothing')));
    expect(warnings, contains(contains('"old_piece"')));
  });

  test('a layout file keeps only what changed, in a stable order', () {
    final text = ShotLayout.encode(const {
      'phone': PieceDelta(dy: 12.04),
      'card': PieceDelta(dx: -40, scale: 1.25, rotation: -2.5),
      'same': PieceDelta(),
    });

    expect(
      text,
      '{\n'
      '  "card": {"dx": -40, "scale": 1.25, "rotation": -2.5},\n'
      '  "phone": {"dy": 12},\n'
      '  "same": {}\n'
      '}\n',
    );
    final decoded = ShotLayout.decode(text);
    expect(decoded.keys, ['card', 'phone']);
    expect(
      decoded['card'],
      const PieceDelta(dx: -40, scale: 1.25, rotation: -2.5),
    );
  });

  test('phoneTilt survives the layout file and marks a component moved', () {
    final text = ShotLayout.encode(const {
      'card': PieceDelta(phoneTilt: 0.35),
      'flat': PieceDelta(phoneTilt: 0),
    });
    expect(text, contains('"phoneTilt": 0.35'));
    expect(text, contains('"phoneTilt": 0'));
    final decoded = ShotLayout.decode(text);
    expect(decoded['card']!.phoneTilt, 0.35);
    expect(decoded['card']!.isUnmoved, isFalse);
    expect(decoded['flat']!.phoneTilt, 0);
    expect(decoded['flat']!.isUnmoved, isFalse);
    expect(const PieceDelta(phoneTilt: 1).isUnmoved, isTrue);
  });

  testWidgets(
    'phoneTilt blends any phone matrix from flat (0) to full phone tilt (1)',
    (tester) async {
      List<Offset> cornersOf(ShotController controller, String id) {
        final pieces = describeShot(controller)['pieces']! as List<Object?>;
        final piece = pieces.firstWhere((p) => (p! as Map)['id'] == id)! as Map;
        final raw = piece['corners']! as List<Object?>;
        return [
          for (final point in raw)
            Offset(
              ((point! as List)[0]! as num).toDouble(),
              ((point as List)[1]! as num).toDouble(),
            ),
        ];
      }

      // Tilt + rotate + perspective phone (matches slide 4's lean).
      Shot<void> tiltedShot({double phoneTilt = 1}) => Shot<void>(
        id: 'tilted',
        settle: Duration.zero,
        build: (context, _) => Artboard(
          children: [
            const Piece(
              id: 'phone',
              left: 200,
              top: 400,
              scale: 0.963,
              rotation: -6.01,
              tiltX: 6.86,
              tiltY: 18.85,
              perspective: 6800,
              child: PhoneFrame(
                width: _phoneWidth,
                screen: DeviceScreen(child: _DemoApp()),
              ),
            ),
            Lift(
              id: 'card',
              pick: Pick.key(_cardKey),
              phoneTilt: phoneTilt,
              corners: BorderRadius.circular(12),
            ),
          ],
        ),
      );

      final full = await _mount(tester, tiltedShot(phoneTilt: 1));
      final fullCorners = cornersOf(full, 'card');
      // Full tilt: top edge slopes up to the right (not axis-aligned).
      expect((fullCorners[0].dy - fullCorners[1].dy).abs(), greaterThan(10));

      // Dial to 0% (flat): corners form an axis-aligned rectangle with the
      // widget's exact aspect ratio and the same artboard centre.
      full.layout.set('card', const PieceDelta(phoneTilt: 0));
      await tester.pump();
      await tester.pump();
      final flatCorners = cornersOf(full, 'card');
      expect(
        flatCorners[0].dy,
        moreOrLessEquals(flatCorners[1].dy, epsilon: 0.2),
      );
      expect(
        flatCorners[2].dy,
        moreOrLessEquals(flatCorners[3].dy, epsilon: 0.2),
      );
      expect(
        flatCorners[0].dx,
        moreOrLessEquals(flatCorners[3].dx, epsilon: 0.2),
      );
      expect(
        flatCorners[1].dx,
        moreOrLessEquals(flatCorners[2].dx, epsilon: 0.2),
      );
      final flatWidth = flatCorners[1].dx - flatCorners[0].dx;
      final flatHeight = flatCorners[2].dy - flatCorners[1].dy;
      expect(
        flatWidth / flatHeight,
        moreOrLessEquals(_cardRect.width / _cardRect.height, epsilon: 0.01),
      );

      // Dial to 50%: top-edge slope sits strictly between flat (0) and full.
      full.layout.set('card', const PieceDelta(phoneTilt: 0.5));
      await tester.pump();
      await tester.pump();
      final halfCorners = cornersOf(full, 'card');
      final halfSlope = (halfCorners[0].dy - halfCorners[1].dy).abs();
      final fullSlope = (fullCorners[0].dy - fullCorners[1].dy).abs();
      expect(halfSlope, greaterThan(fullSlope * 0.3));
      expect(halfSlope, lessThan(fullSlope * 0.7));

      // Also verify an arbitrary custom Matrix4 (skew + perspective + rotation).
      final customMatrix = Matrix4.identity()
        ..setEntry(3, 2, -0.0004)
        ..rotateY(0.35)
        ..rotateZ(0.25)
        ..setEntry(0, 1, 0.22);
      final customShot = Shot<void>(
        id: 'custom_matrix',
        settle: Duration.zero,
        build: (context, _) => Artboard(
          children: [
            Positioned(
              left: 200,
              top: 400,
              child: Transform(
                alignment: Alignment.center,
                transform: customMatrix,
                child: const PhoneFrame(
                  width: _phoneWidth,
                  screen: DeviceScreen(child: _DemoApp()),
                ),
              ),
            ),
            Lift(id: 'card', pick: Pick.key(_cardKey)),
          ],
        ),
      );
      final custom = await _mount(tester, customShot);
      final customFull = cornersOf(custom, 'card');
      expect((customFull[0].dy - customFull[1].dy).abs(), greaterThan(10));
      custom.layout.set('card', const PieceDelta(phoneTilt: 0));
      await tester.pump();
      await tester.pump();
      final customFlat = cornersOf(custom, 'card');
      expect(
        customFlat[0].dy,
        moreOrLessEquals(customFlat[1].dy, epsilon: 0.3),
      );
      expect(
        customFlat[0].dx,
        moreOrLessEquals(customFlat[3].dx, epsilon: 0.3),
      );
    },
  );

  testWidgets('changing phoneTilt lifts an unmoved component cleanly', (
    tester,
  ) async {
    final controller = await _mount(
      tester,
      _tilesShot(),
      layout: const {'tile_alpha': PieceDelta(phoneTilt: 0.25)},
    );
    await tester.pump();
    expect(_kindOf(controller, 'tile_alpha'), 'lift');
    expect(_kindOf(controller, 'tile_beta'), 'component');
  });

  testWidgets('the picked backdrop is saved and redraws what reads it', (
    tester,
  ) async {
    final root = Directory.systemTemp.createTempSync(
      'screenshot_composer_backdrop',
    );
    addTearDown(() => root.deleteSync(recursive: true));
    final env = ComposerEnv(headless: true, appRoot: root.path, directory: '');
    const flat = Backdrop('flat');
    const doodles = Backdrop('doodles');
    final shot = Shot<void>(
      id: 'demo',
      build: (context, _) =>
          Text(Backdrop.of(context).id, textDirection: TextDirection.ltr),
    );
    final project = ScreenshotComposer(
      name: 'Demo',
      shots: [shot],
      backdrops: const [flat, doodles],
    );

    expect(project.backdropIn(env), flat);
    project.saveBackdrop(env, doodles);
    expect(project.backdropIn(env), doodles);

    final controller = ShotController(
      shot: shot,
      env: env,
      backdrop: project.backdropIn(env),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(ShotView(controller: controller, data: null));
    final before = tester.element(find.text('doodles'));

    // The studio builds the view again after a pick: the shot is updated
    // in place, so the app on its phone keeps its state.
    controller.backdrop = flat;
    await tester.pumpWidget(ShotView(controller: controller, data: null));
    expect(tester.element(find.text('flat')), same(before));
  });

  group('studio', () {
    late Directory root;

    setUp(
      () => root = Directory.systemTemp.createTempSync(
        'screenshot_composer_test',
      ),
    );
    tearDown(() => root.deleteSync(recursive: true));

    Future<RenderPiece> open(WidgetTester tester, String pieceId) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        Studio(
          project: () => ScreenshotComposer(name: 'Demo', shots: [_demoShot()]),
          appRoot: root.path,
        ),
      );
      // Load, mount, fit the board, play and freeze.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      return tester.renderObject<RenderPiece>(
        find.byWidgetPredicate(
          (widget) => widget is PieceTransform && widget.id == pieceId,
          skipOffstage: false,
        ),
      );
    }

    List<Offset> windowQuad(RenderPiece piece) {
      final transform = piece.contentTransformTo(piece.owner!.rootNode!);
      return [
        for (final corner in [
          Offset.zero,
          Offset(piece.size.width, 0),
          Offset(piece.size.width, piece.size.height),
          Offset(0, piece.size.height),
        ])
          MatrixUtils.transformPoint(transform, corner),
      ];
    }

    Map<String, dynamic> layoutFile() =>
        jsonDecode(
              File(
                '${root.path}/screenshot_composer/shots/demo.layout.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;

    testWidgets('dragging a piece writes its move to the layout file', (
      tester,
    ) async {
      final piece = await open(tester, 'phone');
      final quad = windowQuad(piece);
      final zoom = (quad[1] - quad[0]).distance / _phoneWidth;
      // Clear of the lifted card, which sits on top of the phone.
      final grab = Offset.lerp(quad[0], quad[2], 0.6)!;

      await tester.dragFrom(grab, const Offset(40, 20));
      await tester.pump();

      final phone = layoutFile()['phone'] as Map<String, dynamic>;
      expect(phone['dx'], moreOrLessEquals(40 / zoom, epsilon: 0.2));
      expect(phone['dy'], moreOrLessEquals(20 / zoom, epsilon: 0.2));
      expect(phone.containsKey('scale'), isFalse);

      if (Platform.environment['SCREENSHOT_COMPOSER_STUDIO_PNG']
          case final String out) {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byType(RepaintBoundary).first,
        );
        debugDisableShadows = false;
        await tester.runAsync(() async {
          final scene =
              tester.binding.renderViews.first.debugLayer! as OffsetLayer;
          final image = await scene.toImage(
            Offset.zero & tester.view.physicalSize,
          );
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File(out).writeAsBytesSync(bytes!.buffer.asUint8List());
        });
        debugDisableShadows = true;
        expect(boundary, isNotNull);
      }
    });

    testWidgets('the round handle turns a piece, and Delete puts it back', (
      tester,
    ) async {
      final piece = await open(tester, 'card');
      final quad = windowQuad(piece);
      final centre = quad.reduce((a, b) => a + b) / 4;

      // Select it, then drag the handle from above the piece to its right:
      // a quarter turn clockwise.
      await tester.tapAt(centre);
      await tester.pump();
      final top = (quad[0] + quad[1]) / 2;
      final handle = top + (top - centre) / (top - centre).distance * 34;
      final reach = (handle - centre).distance;
      final gesture = await tester.startGesture(handle);
      await gesture.moveTo(centre + Offset(reach, 0));
      await gesture.up();
      await tester.pump();

      final card = layoutFile()['card'] as Map<String, dynamic>;
      expect(card['rotation'], moreOrLessEquals(90, epsilon: 0.5));

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
      expect(
        File(
          '${root.path}/screenshot_composer/shots/demo.layout.json',
        ).existsSync(),
        isFalse,
        reason: 'An empty layout leaves no file behind.',
      );
    });

    testWidgets(
      'the Phone tilt slider adjusts a lifted element with the mouse and saves it',
      (tester) async {
        final piece = await open(tester, 'card');
        final quad = windowQuad(piece);
        final centre = quad.reduce((a, b) => a + b) / 4;

        await tester.tapAt(centre);
        await tester.pump();

        final slider = find.byKey(const ValueKey('studio_phone_tilt_slider'));
        expect(slider, findsOneWidget);
        expect(find.text('100%'), findsOneWidget);

        // Drag across the slider track to ~50%.
        final track = find.descendant(
          of: slider,
          matching: find.byType(CustomPaint),
        );
        final trackRect = tester.getRect(track);
        final gesture = await tester.startGesture(
          Offset(trackRect.right - 10, trackRect.center.dy),
        );
        await gesture.moveTo(trackRect.center);
        await gesture.up();
        await tester.pump();

        final card = layoutFile()['card'] as Map<String, dynamic>;
        expect(card['phoneTilt'], moreOrLessEquals(0.5, epsilon: 0.03));

        // Clicking "None (0%)" snaps straight to 0%, and "Phone (100%)" clears
        // the override when it matches the piece's home value.
        await tester.tap(find.text('None (0%)'));
        await tester.pump();
        expect((layoutFile()['card'] as Map)['phoneTilt'], 0);

        await tester.tap(find.text('Phone (100%)'));
        await tester.pump();
        expect(
          File(
            '${root.path}/screenshot_composer/shots/demo.layout.json',
          ).existsSync(),
          isFalse,
        );
      },
    );
  });
}
