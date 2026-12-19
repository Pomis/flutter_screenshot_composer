import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../actor.dart';
import '../bridge.dart';
import '../files.dart';
import '../layout.dart';
import '../manifest.dart';
import '../model.dart';
import '../piece.dart';
import '../scope.dart';
import 'chrome.dart';

/// Opens the studio: every shot of [project] on one board, as live
/// widgets.
///
/// [project] is a function so a hot reload picks up edited effect files:
/// the studio calls it again and keeps each shot's state.
///
/// Start it with `dart run flutter_screenshot_composer studio`. The
/// command tells the studio where the app is and serves it the project's
/// files, so it works in a sandboxed macOS app and on a simulator too.
///
/// Started by hand (`flutter run -t screenshot_composer/studio.dart`), the
/// studio reads the files itself: pass [appRoot] or
/// `--dart-define=SCREENSHOT_COMPOSER_APP_ROOT=$PWD`, and run it where it
/// can reach that folder.
Future<void> runStudio(
  ScreenshotComposer Function() project, {
  String? appRoot,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  // The shots run phone screens on the desktop, so a plugin that exists
  // only on the phone is missing here. That is not a fault of the shot.
  final reportError = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exception is MissingPluginException) return;
    reportError?.call(details);
  };
  const bridged = bool.fromEnvironment('SCREENSHOT_COMPOSER_BRIDGE');
  runApp(
    Studio(
      project: project,
      appRoot:
          appRoot ??
          const String.fromEnvironment('SCREENSHOT_COMPOSER_APP_ROOT'),
      files: bridged ? BridgeFiles() : ComposerFiles.local,
    ),
  );
}

class _Session {
  _Session(this.shot, this.controller);

  Shot<Object?> shot;
  final ShotController controller;

  String get key => shot.id;
  Object? data;
  Object? error;
  bool ready = false;
  bool frozen = false;

  /// What the board shows: a picture of the artboard, taken once the shot
  /// has settled and again after every change. The live widgets stay under
  /// it, so pieces can be found and moved, but nothing on the board moves
  /// on its own.
  ui.Image? still;

  /// [still] is from an earlier run or the last render, shown dimmed until
  /// the shot is ready again.
  bool stillIsOld = false;
  bool capturePending = false;

  /// Bumped to remount the shot from scratch.
  int generation = 0;
}

class _Undo {
  const _Undo(this.session, this.before, this.after);

  final _Session session;
  final Map<String, PieceDelta> before;
  final Map<String, PieceDelta> after;
}

enum _DragKind { pan, move, scale, rotate, time }

class _Drag {
  _Drag(this.kind, this.start);

  final _DragKind kind;
  final Offset start;
  Offset panStart = Offset.zero;
  PieceDelta deltaStart = PieceDelta.none;
  Map<String, PieceDelta> layoutStart = const {};
  Offset centre = Offset.zero;
  double homeRotation = 0;

  /// For a time drag: the time at the start, and how many window pixels
  /// make one whole loop.
  double timeStart = 0;
  double loopWidth = 1;
  Matrix4? toParent;
  bool moved = false;
}

/// The studio's root widget. Tests can pump it directly.
class Studio extends StatefulWidget {
  const Studio({
    super.key,
    required this.project,
    required this.appRoot,
    this.files = ComposerFiles.local,
    this.fontFamily,
  });

  final ScreenshotComposer Function() project;
  final String appRoot;

  /// Where layout files, `set.json` and renders are read and written.
  final ComposerFiles files;

  /// Font of the studio's own labels. Null uses the system font.
  final String? fontFamily;

  @override
  State<Studio> createState() => StudioState();
}

class StudioState extends State<Studio> {
  static const double _gap = 220;
  static const double _handleReach = 12;
  static const double _rotateStem = 34;

  late ScreenshotComposer _project;
  late ComposerEnv _env;

  /// What the whole set is drawn on, from the picker in the top bar.
  late Backdrop _backdrop;
  final List<_Session> _sessions = [];
  String? _problem;
  bool _setUpDone = false;

  /// The project's files have been read and the shots exist.
  bool _opened = false;

  /// Says what is wrong if the project's files never come.
  Timer? _waitHint;

  Offset _pan = Offset.zero;
  double _zoom = 0.2;
  bool _fitted = false;
  Size _viewport = Size.zero;

  _Session? _selectedSession;
  String? _selectedPiece;
  _Drag? _drag;
  Map<String, PieceDelta>? _sliderBefore;
  double _lastPinch = 1;

  /// Double-clicking a piece with time-driven drawings in it: dragging
  /// then picks the moment they show instead of moving the piece.
  bool _timeMode = false;
  Duration? _lastClickAt;
  Offset _lastClickPoint = Offset.zero;
  String? _lastClickPiece;

  /// The shot under the pointer, whose components get outlined.
  _Session? _hoverSession;
  final List<_Undo> _undo = [];
  final List<_Undo> _redo = [];
  String? _notice;
  Timer? _noticeTimer;

  final FocusNode _focus = FocusNode(debugLabel: 'screenshot_composer studio');
  final ValueNotifier<int> _overlayTick = ValueNotifier(0);
  StreamSubscription<String>? _watcher;
  TargetPlatform? _platformBefore;

  @override
  void initState() {
    super.initState();
    _project = widget.project();
    _env = ComposerEnv(
      headless: false,
      appRoot: widget.appRoot,
      directory: _project.directory,
      files: widget.files,
    );
    _platformBefore = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = _project.platform;
    _backdrop = _project.backdrops.first;
    if (widget.appRoot.isEmpty) {
      _problem =
          'The studio does not know where the app is. Start it with '
          '`dart run flutter_screenshot_composer studio` from the app folder.';
      return;
    }
    unawaited(_open());
  }

  /// Reads the set and the layout files, then starts every shot.
  Future<void> _open() async {
    _waitHint = Timer(const Duration(seconds: 20), () {
      if (!mounted) return;
      setState(
        () => _problem =
            'Waiting for the project files. Start the studio with '
            '`dart run flutter_screenshot_composer studio` from the app folder.',
      );
    });
    await widget.files.ready;
    _waitHint?.cancel();
    if (!mounted) return;
    setState(() {
      _problem = null;
      _backdrop = _project.backdropIn(_env);
      _opened = true;
      _syncSessions();
    });
    unawaited(_boot());
    _watch();
  }

  @override
  void reassemble() {
    super.reassemble();
    // Hot reload: the effect files may have changed.
    _project = widget.project();
    if (!_project.backdrops.contains(_backdrop)) {
      _backdrop = _project.backdrops.first;
    }
    if (!_opened) return;
    _syncSessions();
    for (final session in _sessions) {
      _captureSoon(session, frames: 2);
    }
  }

  @override
  void dispose() {
    unawaited(_watcher?.cancel());
    _noticeTimer?.cancel();
    _waitHint?.cancel();
    for (final session in _sessions) {
      session.still?.dispose();
      session.shot.runDispose(session.data);
      session.controller.dispose();
    }
    _focus.dispose();
    _overlayTick.dispose();
    debugDefaultTargetPlatformOverride = _platformBefore;
    super.dispose();
  }

  // ── Shots ────────────────────────────────────────────────────────────────

  /// Keeps one session per shot, in project order.
  void _syncSessions() {
    final byKey = {for (final session in _sessions) session.key: session};
    final next = <_Session>[];
    for (final shot in _project.shots) {
      final existing = byKey.remove(shot.id);
      if (existing != null) {
        existing.shot = shot;
        existing.controller
          ..timepieces = _project.timepieces
          ..componentRule = _project.components
          ..backdrop = _backdrop;
        next.add(existing);
        continue;
      }
      final layout = ShotLayout(
        path: _env.layoutPath(shot.id),
        files: _env.files,
      );
      final session = _Session(
        shot,
        ShotController(
          shot: shot,
          env: _env,
          layout: layout,
          timepieces: _project.timepieces,
          componentRule: _project.components,
          backdrop: _backdrop,
        ),
      );
      final problem = layout.read();
      if (problem != null) session.controller.warn(problem);
      session.controller.frame.addListener(_onShotFrame);
      // A time change takes a frame to reach the drawing and one more to
      // reach a lift's picture of the screen.
      layout.addListener(() => _captureSoon(session, frames: 3));
      session.controller.screenPictures.addListener(
        () => _captureSoon(session, frames: 2),
      );
      unawaited(_loadLastRender(session));
      next.add(session);
      if (_setUpDone) unawaited(_start(session));
    }
    for (final removed in byKey.values) {
      removed.still?.dispose();
      removed.shot.runDispose(removed.data);
      removed.controller.dispose();
      if (identical(removed, _selectedSession)) _select(null, null);
    }
    _sessions
      ..clear()
      ..addAll(next);
  }

  /// Draws the whole set on [backdrop] and saves the pick for the render
  /// command. The shots keep their state: only what reads the backdrop is
  /// built again.
  void _pickBackdrop(Backdrop backdrop) {
    if (backdrop == _backdrop) return;
    try {
      _project.saveBackdrop(_env, backdrop);
    } on FileSystemException catch (error) {
      _say('Could not save the background: ${error.message}');
    }
    setState(() {
      _backdrop = backdrop;
      for (final session in _sessions) {
        session.controller.backdrop = backdrop;
      }
    });
    for (final session in _sessions) {
      _captureSoon(session, frames: 3);
    }
  }

  Future<void> _boot() async {
    try {
      await _project.setUp?.call(_env);
    } catch (error, stack) {
      debugPrintStack(
        stackTrace: stack,
        label: 'screenshot_composer setUp: $error',
      );
      if (mounted) setState(() => _problem = 'Set-up failed: $error');
      return;
    }
    if (!mounted) return;
    setState(() => _setUpDone = true);
    // One at a time: a shot's load may lean on process-wide fakes.
    for (final session in List.of(_sessions)) {
      await _load(session);
      unawaited(_play(session));
    }
  }

  Future<void> _start(_Session session) async {
    await _load(session);
    await _play(session);
  }

  Future<void> _load(_Session session) async {
    try {
      session.data = await session.shot.runLoad(_env);
      session.error = null;
    } catch (error, stack) {
      debugPrintStack(
        stackTrace: stack,
        label: 'screenshot_composer load: $error',
      );
      session.error = error;
    }
    if (!mounted) return;
    setState(() {
      session.ready = true;
      session.frozen = false;
    });
  }

  /// Runs the shot's script, lets it settle, then stops its animations on
  /// the frame the render command would save.
  Future<void> _play(_Session session) async {
    if (session.error != null) return;
    final generation = session.generation;
    bool stale() => !mounted || session.generation != generation;
    final actor = _LiveActor(session.controller);
    await actor.wait(const Duration(milliseconds: 300));
    if (stale()) return;
    try {
      await session.shot.runAct(actor, session.data);
    } catch (error, stack) {
      debugPrintStack(
        stackTrace: stack,
        label: 'screenshot_composer act: $error',
      );
      session.controller.warn('The shot\'s act script failed: $error');
    }
    if (stale()) return;
    await actor.wait(session.shot.settle);
    if (stale()) return;
    setState(() => session.frozen = true);
    // Lifts draw from a picture of the screen: retake it on this frame.
    session.controller.refreshSnapshots();
    _captureSoon(session, frames: 2);
  }

  /// Shows the PNG the render command last wrote while the shot loads, so
  /// the board is never empty or moving.
  Future<void> _loadLastRender(_Session session) async {
    try {
      final bytes = await _env.files.readBytes(_outPathOf(session));
      if (bytes == null || !mounted) return;
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      if (!mounted || session.still != null) {
        frame.image.dispose();
        return;
      }
      setState(() {
        session.still = frame.image;
        session.stillIsOld = true;
      });
    } catch (error, stack) {
      debugPrintStack(
        stackTrace: stack,
        label: 'screenshot_composer last render: $error',
      );
    }
  }

  /// Takes a new [_Session.still] after [frames] more frames, once the shot
  /// has settled.
  void _captureSoon(_Session session, {int frames = 1}) {
    if (!session.frozen || session.capturePending) return;
    session.capturePending = true;
    final generation = session.generation;
    var left = frames;
    void afterFrame(Duration _) {
      if (!mounted ||
          !_sessions.contains(session) ||
          session.generation != generation ||
          !session.frozen) {
        session.capturePending = false;
        return;
      }
      final boundary = session.controller.artboardBoundary;
      // A lift may have asked to repaint in an earlier post-frame callback
      // of this same frame; take the picture on a clean frame.
      var dirty = false;
      assert(() {
        dirty = boundary?.debugNeedsPaint ?? false;
        return true;
      }());
      if (--left > 0 || boundary == null || dirty) {
        SchedulerBinding.instance
          ..addPostFrameCallback(afterFrame)
          ..scheduleFrame();
        return;
      }
      session.capturePending = false;
      final image = boundary.toImageSync();
      setState(() {
        session.still?.dispose();
        session.still = image;
        session.stillIsOld = false;
      });
    }

    SchedulerBinding.instance
      ..addPostFrameCallback(afterFrame)
      ..scheduleFrame();
  }

  /// The layout file of [session], from the app root.
  String _layoutName(_Session session) =>
      '${_env.directory}/shots/${session.shot.id}.layout.json';

  /// Where the render command writes [session]'s PNG.
  String _outPathOf(_Session session) =>
      '${_env.outDirectory}/${session.shot.id}.png';

  /// Loads the shot again and replays it from the start.
  Future<void> restart(String shotId) async {
    await Future.wait([
      for (final session in _sessions)
        if (session.shot.id == shotId) _restartSession(session),
    ]);
  }

  Future<void> _restartSession(_Session session) async {
    setState(() {
      session.generation++;
      session.ready = false;
      session.frozen = false;
      session.stillIsOld = true;
    });
    session.shot.runDispose(session.data);
    session.data = null;
    await _start(session);
  }

  _Session? _sessionWithLayout(String fileName) {
    for (final session in _sessions) {
      final path = session.controller.layout.path;
      if (path != null && path.split('/').last == fileName) return session;
    }
    return null;
  }

  /// Another program changed a layout file: an agent, or git.
  void _watch() {
    _watcher = _env.files.changes('${_env.root}/shots').listen((path) {
      final name = path.split('/').last;
      if (!name.endsWith('.layout.json')) return;
      final session = _sessionWithLayout(name);
      if (session == null || _drag != null || _sliderBefore != null) return;
      final problem = session.controller.layout.read();
      if (problem != null) _say(problem);
    }, onError: (Object _) {});
  }

  // ── Board geometry ───────────────────────────────────────────────────────

  /// The shots side by side in one row.
  Offset _originOf(_Session session) {
    var x = 0.0;
    for (final other in _sessions) {
      if (identical(other, session)) break;
      x += other.shot.size.width + _gap;
    }
    return Offset(x, 0);
  }

  Size get _boardSize {
    var width = -_gap;
    var height = 0.0;
    for (final session in _sessions) {
      width += session.shot.size.width + _gap;
      height = math.max(height, session.shot.size.height);
    }
    return Size(math.max(0, width), height);
  }

  Offset _toBoard(Offset window) => (window - _pan) / _zoom;
  Offset _toWindow(Offset board) => board * _zoom + _pan;

  void _fit() {
    final board = _boardSize;
    if (board.isEmpty || _viewport.isEmpty) return;
    const margin = 80.0;
    final zoom = math.min(
      (_viewport.width - margin * 2) / board.width,
      (_viewport.height - margin * 2 - 40) / board.height,
    );
    setState(() {
      _zoom = zoom.clamp(0.02, 4);
      _pan = Offset(
        (_viewport.width - board.width * _zoom) / 2,
        (_viewport.height - board.height * _zoom) / 2 + 20,
      );
    });
  }

  void _zoomAt(Offset window, double factor) {
    final next = (_zoom * factor).clamp(0.02, 8.0);
    final anchor = _toBoard(window);
    setState(() {
      _zoom = next;
      _pan = window - anchor * next;
    });
  }

  void _focusOn(_Session session) {
    final size = session.shot.size.size;
    final origin = _originOf(session);
    const margin = 60.0;
    final zoom = math.min(
      (_viewport.width - margin * 2) / size.width,
      (_viewport.height - margin * 2 - 40) / size.height,
    );
    setState(() {
      _zoom = zoom.clamp(0.02, 4);
      _pan = Offset(
        (_viewport.width - size.width * _zoom) / 2 - origin.dx * _zoom,
        (_viewport.height - size.height * _zoom) / 2 + 20 - origin.dy * _zoom,
      );
    });
  }

  // ── Pieces ───────────────────────────────────────────────────────────────

  _Session? _sessionAt(Offset board) {
    for (final session in _sessions) {
      if ((_originOf(session) & session.shot.size.size).contains(board)) {
        return session;
      }
    }
    return null;
  }

  RenderPiece? _pieceOf(_Session session, String id) {
    final artboard = session.controller.artboardBoundary;
    if (artboard == null) return null;
    for (final piece in piecesUnder(artboard)) {
      if (piece.id == id) return piece;
    }
    return null;
  }

  /// The corners of a piece in window coordinates.
  List<Offset>? _quadOf(_Session session, String id) {
    final artboard = session.controller.artboardBoundary;
    final piece = _pieceOf(session, id);
    if (artboard == null || piece == null || !piece.attached) return null;
    final origin = _originOf(session);
    return [
      for (final corner in piece.quadIn(artboard)) _toWindow(origin + corner),
    ];
  }

  List<Offset>? get _selectedQuad {
    final session = _selectedSession;
    final id = _selectedPiece;
    if (session == null || id == null) return null;
    return _quadOf(session, id);
  }

  static Offset _centreOf(List<Offset> quad) =>
      quad.reduce((a, b) => a + b) / quad.length.toDouble();

  static bool _inside(List<Offset> quad, Offset point) =>
      (Path()..addPolygon(quad, true)).contains(point);

  /// The round handle that turns the piece, above its top edge.
  static Offset _rotateHandle(List<Offset> quad) {
    final top = (quad[0] + quad[1]) / 2;
    final centre = _centreOf(quad);
    final away = top - centre;
    final length = away.distance;
    if (length == 0) return top;
    return top + away / length * _rotateStem;
  }

  void _select(_Session? session, String? piece) {
    if (identical(session, _selectedSession) && piece == _selectedPiece) return;
    _selectedSession?.controller.selectedPiece.value = null;
    setState(() {
      _timeMode = false;
      _selectedSession = session;
      _selectedPiece = piece;
    });
    session?.controller.selectedPiece.value = piece;
  }

  void _onShotFrame() => _overlayTick.value++;

  // ── Pointer ──────────────────────────────────────────────────────────────

  void _onPointerDown(PointerDownEvent event) {
    _focus.requestFocus();
    final point = event.localPosition;
    final panning =
        event.buttons == kMiddleMouseButton ||
        HardwareKeyboard.instance.isLogicalKeyPressed(LogicalKeyboardKey.space);
    if (panning) {
      _drag = _Drag(_DragKind.pan, point)..panStart = _pan;
      return;
    }
    if (event.buttons != kPrimaryButton) return;

    // Handles of the selected piece win over whatever is under them.
    final quad = _selectedQuad;
    // In time mode a drag on the piece, or on its track, picks the moment.
    if (_timeMode && quad != null) {
      final track = [
        quad[0],
        quad[1],
        quad[2] + const Offset(0, 30),
        quad[3] + const Offset(0, 30),
      ];
      if (_inside(quad, point) || _inside(track, point)) {
        return _beginTimeDrag(point, quad);
      }
    }
    if (quad != null && !_timeMode) {
      if ((_rotateHandle(quad) - point).distance <= _handleReach) {
        return _beginPieceDrag(_DragKind.rotate, point, quad);
      }
      for (final corner in quad) {
        if ((corner - point).distance <= _handleReach) {
          return _beginPieceDrag(_DragKind.scale, point, quad);
        }
      }
    }

    final session = _sessionAt(_toBoard(point));
    final artboard = session?.controller.artboardBoundary;
    if (session != null && artboard != null) {
      // Topmost first. A component sits over the screen it marks, so a
      // click takes it; ⌥-click takes the piece under the selected one.
      final hits = [
        for (final piece in piecesUnder(artboard).reversed)
          if (_quadOf(session, piece.id) case final pieceQuad?)
            if (_inside(pieceQuad, point)) (piece.id, pieceQuad),
      ];
      if (hits.isNotEmpty) {
        var pick = 0;
        if (HardwareKeyboard.instance.isAltPressed &&
            identical(session, _selectedSession)) {
          final at = hits.indexWhere((hit) => hit.$1 == _selectedPiece);
          pick = (at + 1) % hits.length;
        }
        final (id, pieceQuad) = hits[pick];
        final twice = _isDoubleClick(event, id);
        _select(session, id);
        if (twice) return _enterTimeMode(session, id, point, pieceQuad);
        return _beginPieceDrag(_DragKind.move, point, pieceQuad);
      }
    }
    _lastClickAt = null;
    _select(session, null);
    _drag = _Drag(_DragKind.pan, point)..panStart = _pan;
  }

  bool _isDoubleClick(PointerDownEvent event, String piece) {
    final last = _lastClickAt;
    final twice =
        last != null &&
        event.timeStamp - last < const Duration(milliseconds: 400) &&
        (event.localPosition - _lastClickPoint).distance < 6 &&
        piece == _lastClickPiece;
    _lastClickAt = twice ? null : event.timeStamp;
    _lastClickPoint = event.localPosition;
    _lastClickPiece = piece;
    return twice;
  }

  void _enterTimeMode(
    _Session session,
    String id,
    Offset point,
    List<Offset> quad,
  ) {
    if (session.controller.timepiecesOf(id).isEmpty) {
      _say('Nothing in $id moves with time.');
      return _beginPieceDrag(_DragKind.move, point, quad);
    }
    setState(() => _timeMode = true);
    _say('Drag across $id to pick its moment. Esc when done.');
    _beginTimeDrag(point, quad);
  }

  /// The time piece [id] shows: the layout file's, or where its first
  /// timepiece stands.
  double? _timeOf(_Session session, String id) {
    final set = session.controller.layout.of(id).time;
    if (set != null) return set;
    final found = session.controller.timepiecesOf(id);
    if (found.isEmpty) return null;
    final (timepiece, element) = found.first;
    return timepiece.read(element);
  }

  void _onHover(PointerHoverEvent event) {
    final session = _sessionAt(_toBoard(event.localPosition));
    if (identical(session, _hoverSession)) return;
    _hoverSession = session;
    _overlayTick.value++;
  }

  /// The outlines of the components of the shot under the pointer and of
  /// the selected one, in window coordinates.
  List<List<Offset>> get _componentQuads {
    final quads = <List<Offset>>[];
    for (final session in {_hoverSession, _selectedSession}) {
      final artboard = session?.controller.artboardBoundary;
      if (session == null || artboard == null) continue;
      for (final piece in piecesUnder(artboard)) {
        if (piece.kind != 'component' || piece.id == _selectedPiece) continue;
        final quad = _quadOf(session, piece.id);
        if (quad != null) quads.add(quad);
      }
    }
    return quads;
  }

  void _beginTimeDrag(Offset point, List<Offset> quad) {
    final session = _selectedSession!;
    final id = _selectedPiece!;
    _drag = _Drag(_DragKind.time, point)
      ..deltaStart = session.controller.layout.of(id)
      ..layoutStart = session.controller.layout.deltas
      ..timeStart = _timeOf(session, id) ?? 0
      ..loopWidth = math.max(160, (quad[1] - quad[0]).distance);
  }

  void _setTime(double time) {
    final session = _selectedSession;
    final id = _selectedPiece;
    if (session == null || id == null) return;
    final before = session.controller.layout.deltas;
    final delta = session.controller.layout.of(id);
    _apply(delta.copyWith(time: time % 1.0));
    _commit(before);
  }

  void _beginPieceDrag(_DragKind kind, Offset point, List<Offset> quad) {
    final session = _selectedSession!;
    final piece = _pieceOf(session, _selectedPiece!)!;
    final artboard = session.controller.artboardBoundary!;
    final start = session.controller.layout.of(piece.id);
    final toParent = Matrix4.tryInvert(piece.getTransformTo(artboard));
    _drag = _Drag(kind, point)
      ..deltaStart = start
      ..layoutStart = session.controller.layout.deltas
      ..centre = _centreOf(quad)
      ..homeRotation = piece.pose.rotation - start.rotation
      ..toParent = toParent;
  }

  void _onPointerMove(PointerMoveEvent event) {
    final drag = _drag;
    if (drag == null) return;
    final point = event.localPosition;
    if ((point - drag.start).distance > 1) drag.moved = true;
    switch (drag.kind) {
      case _DragKind.pan:
        setState(() => _pan = drag.panStart + (point - drag.start));
      case _DragKind.move:
        // Window pixels to artboard pixels, then into the space the piece
        // is placed in.
        var shift = (point - drag.start) / _zoom;
        final toParent = drag.toParent;
        if (toParent != null) {
          shift =
              MatrixUtils.transformPoint(toParent, shift) -
              MatrixUtils.transformPoint(toParent, Offset.zero);
        }
        _apply(
          drag.deltaStart.copyWith(
            dx: drag.deltaStart.dx + shift.dx,
            dy: drag.deltaStart.dy + shift.dy,
          ),
        );
      case _DragKind.scale:
        final from = (drag.start - drag.centre).distance;
        if (from < 1) return;
        final factor = (point - drag.centre).distance / from;
        _apply(
          drag.deltaStart.copyWith(
            scale: (drag.deltaStart.scale * factor).clamp(0.05, 20),
          ),
        );
      case _DragKind.rotate:
        final from = (drag.start - drag.centre).direction;
        final to = (point - drag.centre).direction;
        var rotation = drag.deltaStart.rotation + (to - from) * 180 / math.pi;
        if (HardwareKeyboard.instance.isShiftPressed) {
          // Snap what the piece shows, not only what was added by hand.
          final total = drag.homeRotation + rotation;
          rotation = (total / 15).round() * 15 - drag.homeRotation;
        }
        _apply(drag.deltaStart.copyWith(rotation: _wrapDegrees(rotation)));
      case _DragKind.time:
        // Across the piece is one whole loop. Shift is five times finer.
        final fine = HardwareKeyboard.instance.isShiftPressed ? 0.2 : 1.0;
        final along = (point.dx - drag.start.dx) / drag.loopWidth * fine;
        final time = (drag.timeStart + along) % 1.0;
        _apply(drag.deltaStart.copyWith(time: time));
    }
  }

  static double _wrapDegrees(double degrees) {
    var value = degrees % 360;
    if (value > 180) value -= 360;
    return value;
  }

  void _onPointerUp(PointerEvent event) {
    final drag = _drag;
    _drag = null;
    if (drag == null || drag.kind == _DragKind.pan || !drag.moved) return;
    _commit(drag.layoutStart);
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      final keys = HardwareKeyboard.instance;
      if (keys.isMetaPressed || keys.isControlPressed) {
        _zoomAt(event.localPosition, math.exp(-event.scrollDelta.dy * 0.0025));
      } else {
        setState(() => _pan -= event.scrollDelta);
      }
    } else if (event is PointerScaleEvent) {
      _zoomAt(event.localPosition, event.scale);
    }
  }

  void _onPanZoomUpdate(PointerPanZoomUpdateEvent event) {
    if (event.scale != _lastPinch) {
      _zoomAt(event.localPosition, event.scale / _lastPinch);
      _lastPinch = event.scale;
    }
    if (event.panDelta != Offset.zero) {
      setState(() => _pan += event.panDelta);
    }
  }

  // ── Edits ────────────────────────────────────────────────────────────────

  void _apply(PieceDelta delta) {
    final session = _selectedSession;
    final id = _selectedPiece;
    if (session == null || id == null) return;
    session.controller.layout.set(id, delta);
    setState(() {});
  }

  /// Writes the layout file and remembers the step for undo.
  void _commit(Map<String, PieceDelta> before) {
    final session = _selectedSession;
    if (session == null) return;
    final after = session.controller.layout.deltas;
    if (mapEquals(before, after)) return;
    _undo.add(_Undo(session, before, after));
    _redo.clear();
    _save(session);
  }

  void _save(_Session session) {
    try {
      session.controller.layout.write();
    } on FileSystemException catch (error) {
      _say('Could not write the layout file: ${error.message}');
    }
  }

  void _stepBack() {
    if (_undo.isEmpty) return;
    final step = _undo.removeLast();
    _redo.add(step);
    step.session.controller.layout.replaceAll(step.before);
    _save(step.session);
    setState(() {});
  }

  void _stepForward() {
    if (_redo.isEmpty) return;
    final step = _redo.removeLast();
    _undo.add(step);
    step.session.controller.layout.replaceAll(step.after);
    _save(step.session);
    setState(() {});
  }

  void _resetSelected() {
    final session = _selectedSession;
    final id = _selectedPiece;
    if (session == null || id == null) return;
    final before = session.controller.layout.deltas;
    _apply(PieceDelta.none);
    _commit(before);
  }

  void _beginPhoneTiltDrag() {
    final session = _selectedSession;
    if (session == null) return;
    _sliderBefore = session.controller.layout.deltas;
  }

  void _setPhoneTilt(double value, {required double home}) {
    final session = _selectedSession;
    final id = _selectedPiece;
    if (session == null || id == null) return;
    final clamped = value.clamp(0.0, 1.0);
    final delta = session.controller.layout.of(id);
    if ((clamped - home).abs() < 0.001) {
      _apply(delta.withoutPhoneTilt());
    } else {
      _apply(delta.copyWith(phoneTilt: clamped));
    }
  }

  void _endPhoneTiltDrag() {
    final before = _sliderBefore;
    _sliderBefore = null;
    if (before == null) return;
    _commit(before);
  }

  void _nudge(Offset by) {
    final session = _selectedSession;
    final id = _selectedPiece;
    if (session == null || id == null) return;
    final before = session.controller.layout.deltas;
    final delta = session.controller.layout.of(id);
    _apply(delta.copyWith(dx: delta.dx + by.dx, dy: delta.dy + by.dy));
    _commit(before);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final command = keys.isMetaPressed || keys.isControlPressed;
    final step = keys.isShiftPressed ? 10.0 : 1.0;
    if (_timeMode) {
      final session = _selectedSession;
      final id = _selectedPiece;
      final now = session == null || id == null ? null : _timeOf(session, id);
      final by = keys.isShiftPressed ? 0.05 : 0.01;
      switch (event.logicalKey) {
        case LogicalKeyboardKey.arrowLeft when now != null:
          _setTime(now - by);
          return KeyEventResult.handled;
        case LogicalKeyboardKey.arrowRight when now != null:
          _setTime(now + by);
          return KeyEventResult.handled;
        case LogicalKeyboardKey.escape:
          setState(() => _timeMode = false);
          return KeyEventResult.handled;
        case LogicalKeyboardKey.backspace || LogicalKeyboardKey.delete:
          if (session != null && id != null) {
            final before = session.controller.layout.deltas;
            _apply(session.controller.layout.of(id).withoutTime());
            _commit(before);
          }
          return KeyEventResult.handled;
        default:
      }
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _nudge(Offset(-step, 0));
      case LogicalKeyboardKey.arrowRight:
        _nudge(Offset(step, 0));
      case LogicalKeyboardKey.arrowUp:
        _nudge(Offset(0, -step));
      case LogicalKeyboardKey.arrowDown:
        _nudge(Offset(0, step));
      case LogicalKeyboardKey.backspace || LogicalKeyboardKey.delete:
        _resetSelected();
      case LogicalKeyboardKey.escape:
        _select(_selectedSession, null);
      case LogicalKeyboardKey.keyZ when command && keys.isShiftPressed:
        _stepForward();
      case LogicalKeyboardKey.keyZ when command:
        _stepBack();
      case LogicalKeyboardKey.digit0 when command:
        _fit();
      case LogicalKeyboardKey.digit1 when command:
        final session = _selectedSession;
        if (session != null) _focusOn(session);
      case LogicalKeyboardKey.equal when command:
        _zoomAt(_viewport.center(Offset.zero), 1.25);
      case LogicalKeyboardKey.minus when command:
        _zoomAt(_viewport.center(Offset.zero), 0.8);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // ── Export ───────────────────────────────────────────────────────────────

  /// Saves the shots as they look on the board to `out/<id>.png`.
  Future<void> export({String? onlyShot}) async {
    final written = <String>[];
    for (final session in _sessions) {
      if (onlyShot != null && session.shot.id != onlyShot) continue;
      final boundary = session.controller.artboardBoundary;
      if (boundary == null || !session.ready) continue;
      // A live board repaints all the time; toImage needs a painted layer.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (bytes == null) continue;
      try {
        await _env.files.writeBytes(
          _outPathOf(session),
          bytes.buffer.asUint8List(),
        );
      } on FileSystemException catch (error) {
        _say('Could not save ${session.shot.id}.png: ${error.message}');
        return;
      }
      written.add(session.shot.id);
    }
    _say(
      written.isEmpty
          ? 'Nothing to export yet.'
          : 'Saved ${written.length} PNG to ${_env.directory}/out',
    );
  }

  void _say(String message) {
    _noticeTimer?.cancel();
    setState(() => _notice = message);
    _noticeTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _notice = null);
    });
  }

  /// What a person pastes to an agent to point at the selected piece.
  String _agentNote(_Session session, String? pieceId) {
    final id = session.shot.id;
    final directory = _env.directory;
    final buffer = StringBuffer('Screenshot Composer shot `$id`');
    if (_project.backdrops.length > 1) {
      buffer.write(' on the `${_backdrop.id}` backdrop');
    }
    if (pieceId != null) buffer.write(', piece `$pieceId`');
    buffer
      ..write('. Effect file: `$directory/shots/$id.dart`.')
      ..write(' Hand adjustments: `${_layoutName(session)}`');
    if (pieceId != null) {
      final delta = session.controller.layout.of(pieceId);
      buffer.write(
        delta.isNone ? ' (none for this piece).' : ' (${delta.toJson()}).',
      );
    } else {
      buffer.write('.');
    }
    return buffer.toString();
  }

  // ── Build ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: DefaultTextStyle(
        style: TextStyle(
          fontFamily: widget.fontFamily,
          fontSize: 12,
          height: 1.35,
          color: StudioColors.text,
          decoration: TextDecoration.none,
        ),
        child: ColoredBox(
          color: StudioColors.board,
          child: _problem != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(40),
                    child: Text(_problem!, textAlign: TextAlign.center),
                  ),
                )
              : Focus(
                  focusNode: _focus,
                  autofocus: true,
                  onKeyEvent: _onKey,
                  child: Column(
                    children: [
                      _buildTopBar(),
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: _buildBoard()),
                            _buildInspector(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return StudioBar(
      title: _project.name,
      status:
          _notice ??
          (_setUpDone
              ? null
              : _opened
              ? 'Loading the app…'
              : 'Reading the project…'),
      zoom: _zoom,
      setting: _project.backdrops.length < 2
          ? null
          : StudioPicker<Backdrop>(
              label: 'Background',
              options: [
                for (final backdrop in _project.backdrops)
                  (backdrop, backdrop.name),
              ],
              value: _backdrop,
              onPick: _pickBackdrop,
            ),
      actions: [
        StudioButton(label: 'Fit', onTap: _fit),
        StudioButton(label: 'Undo', onTap: _undo.isEmpty ? null : _stepBack),
        StudioButton(label: 'Redo', onTap: _redo.isEmpty ? null : _stepForward),
        StudioButton(
          label: 'Export all',
          primary: true,
          onTap: () => unawaited(export()),
        ),
      ],
    );
  }

  Widget _buildBoard() {
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewport = constraints.biggest;
        if (!_fitted && _sessions.isNotEmpty && !_viewport.isEmpty) {
          _fitted = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _fit();
          });
        }
        final board = _boardSize;
        return ClipRect(
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerHover: _onHover,
            onPointerDown: _onPointerDown,
            onPointerMove: _onPointerMove,
            onPointerUp: _onPointerUp,
            onPointerCancel: _onPointerUp,
            onPointerSignal: _onPointerSignal,
            onPointerPanZoomStart: (_) => _lastPinch = 1,
            onPointerPanZoomUpdate: _onPanZoomUpdate,
            child: Stack(
              fit: StackFit.expand,
              children: [
                // The shots never see the pointer: the board owns it.
                IgnorePointer(
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    minWidth: 0,
                    minHeight: 0,
                    maxWidth: double.infinity,
                    maxHeight: double.infinity,
                    child: Transform(
                      transform: Matrix4.translationValues(_pan.dx, _pan.dy, 0)
                        ..scaleByDouble(_zoom, _zoom, 1, 1),
                      child: SizedBox.fromSize(
                        size: board,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            for (final session in _sessions)
                              _buildShot(session),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: ValueListenableBuilder<int>(
                    valueListenable: _overlayTick,
                    builder: (context, _, _) => CustomPaint(
                      painter: SelectionPainter(
                        // Read while painting: by then this frame's layout
                        // has put the piece where it now is.
                        quad: () => _selectedQuad,
                        rotateHandle: _rotateHandle,
                        components: () => _componentQuads,
                        time: () =>
                            switch ((_selectedSession, _selectedPiece)) {
                              (final session?, final id?) when _timeMode =>
                                _timeOf(session, id),
                              _ => null,
                            },
                        frame: switch (_selectedSession) {
                          final _Session session =>
                            _toWindow(_originOf(session)) &
                                session.shot.size.size * _zoom,
                          null => null,
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildShot(_Session session) {
    final origin = _originOf(session);
    final size = session.shot.size;
    final labelScale = (1 / _zoom).clamp(1.0, 14.0);
    final still = session.still;
    final settled = session.frozen && still != null && !session.stillIsOld;
    // Over the live widgets until the shot has settled: the last picture,
    // dimmed, or a plain card.
    Widget waiting(String text) => Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: StudioColors.artboard),
        if (still != null)
          Opacity(
            opacity: 0.45,
            child: RawImage(image: still, fit: BoxFit.fill),
          ),
        ShotMessage(text, scale: labelScale),
      ],
    );
    final Widget content;
    if (session.error != null) {
      content = ShotMessage(
        'This shot could not load.\n\n${session.error}',
        scale: labelScale,
      );
    } else if (!session.ready) {
      content = waiting('Loading…');
    } else {
      content = Stack(
        fit: StackFit.expand,
        children: [
          ShotView(
            key: ValueKey('${session.key}/${session.generation}'),
            controller: session.controller,
            data: session.data,
            frozen: session.frozen,
          ),
          if (settled)
            RawImage(image: still, fit: BoxFit.fill)
          else
            waiting('Preparing…'),
        ],
      );
    }
    return Positioned(
      left: origin.dx,
      top: origin.dy,
      width: size.width,
      height: size.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: 0,
            bottom: size.height + 14 * labelScale,
            child: Text(
              '${session.shot.id}   '
              '${size.width.round()} × ${size.height.round()}',
              style: TextStyle(
                fontSize: 12 * labelScale,
                color: identical(session, _selectedSession)
                    ? StudioColors.accent
                    : StudioColors.textDim,
              ),
            ),
          ),
          Positioned.fill(
            child: ColoredBox(color: StudioColors.artboard, child: content),
          ),
        ],
      ),
    );
  }

  Widget _buildInspector() {
    final session = _selectedSession;
    final pieceId = _selectedPiece;
    if (session == null) {
      return const StudioPanel(
        children: [
          PanelHeading('Nothing selected'),
          PanelText(
            'Click a piece to select it.\n'
            'Drag it to move it.\n'
            'Drag a corner to scale it.\n'
            'Drag the round handle to turn it. Hold Shift for steps of 15°.\n'
            'Arrow keys move it by 1 pixel, with Shift by 10.\n'
            'Delete puts it back where the effect file has it.\n'
            '⌥-click takes the piece under the selected one, such as the '
            'phone under a card.\n'
            'Double-click a piece with an animation in it, then drag across '
            'it to pick the moment it shows. Arrow keys step it. Esc ends.\n'
            'Dashed outlines are components: parts of the screen that can '
            'be dragged out of the phone.\n'
            'Select a lifted element or component to adjust its Phone tilt '
            'from 0% (flat) to 100% (matching the phone).\n\n'
            'Scroll to move the board. Pinch, or hold ⌘ and scroll, to zoom. '
            '⌘0 shows every shot.',
          ),
        ],
      );
    }
    final directory = _env.directory;
    final id = session.shot.id;
    return ListenableBuilder(
      listenable: Listenable.merge([
        session.controller.layout,
        session.controller.warnings,
      ]),
      builder: (context, _) {
        final delta = pieceId == null
            ? PieceDelta.none
            : session.controller.layout.of(pieceId);
        final piece = pieceId == null ? null : _pieceOf(session, pieceId);
        final warnings =
            describeShot(session.controller)['warnings']! as List<String>;
        return StudioPanel(
          children: [
            const PanelHeading('Shot'),
            PanelValue('Name', id),
            PanelValue('Effect file', '$directory/shots/$id.dart'),
            PanelValue('Layout file', _layoutName(session)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StudioButton(
                  label: 'Restart',
                  onTap: () => unawaited(_restartSession(session)),
                ),
                StudioButton(
                  label: 'Export',
                  onTap: () => unawaited(export(onlyShot: id)),
                ),
                StudioButton(label: 'Zoom to', onTap: () => _focusOn(session)),
              ],
            ),
            const PanelRule(),
            PanelHeading(pieceId == null ? 'No piece selected' : 'Piece'),
            if (pieceId != null) ...[
              PanelValue('Name', pieceId),
              PanelValue('Kind', piece?.kind ?? 'not on the board'),
              const SizedBox(height: 10),
              const PanelText('Moved by hand'),
              PanelValue('Across', _number(delta.dx, ' px')),
              PanelValue('Down', _number(delta.dy, ' px')),
              PanelValue('Scale', '× ${delta.scale.toStringAsFixed(3)}'),
              PanelValue('Turn', _number(delta.rotation, '°')),
              PanelValue(
                'Time',
                delta.time == null
                    ? 'as the shot stops'
                    : delta.time!.toStringAsFixed(3),
              ),
              if (piece != null && piece.pose.base != null) ...[
                const SizedBox(height: 10),
                StudioSlider(
                  key: const ValueKey('studio_phone_tilt_slider'),
                  label: 'Phone tilt',
                  value: delta.phoneTilt ?? piece.homePhoneTilt,
                  onStart: _beginPhoneTiltDrag,
                  onChanged: (value) =>
                      _setPhoneTilt(value, home: piece.homePhoneTilt),
                  onEnd: _endPhoneTiltDrag,
                ),
              ],
              const SizedBox(height: 10),
              StudioButton(
                label: 'Put back',
                onTap: delta.isNone ? null : _resetSelected,
              ),
            ],
            const PanelRule(),
            StudioButton(
              label: 'Copy for an agent',
              onTap: () {
                unawaited(
                  Clipboard.setData(
                    ClipboardData(text: _agentNote(session, pieceId)),
                  ),
                );
                _say('Copied. Paste it into your agent.');
              },
            ),
            if (warnings.isNotEmpty) ...[
              const PanelRule(),
              const PanelHeading('Needs fixing'),
              for (final warning in warnings) PanelText(warning, warn: true),
            ],
          ],
        );
      },
    );
  }

  static String _number(double value, String unit) {
    final text = value.toStringAsFixed(1);
    return '${value > 0 ? '+' : ''}$text$unit';
  }
}

class _LiveActor extends ShotActor {
  _LiveActor(super.controller);

  @override
  Future<void> wait(Duration duration) => Future<void>.delayed(duration);

  @override
  Future<R> runAsync<R>(Future<R> Function() work) => work();
}
