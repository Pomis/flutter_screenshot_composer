import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:vm_service/vm_service.dart';
import 'package:vm_service/vm_service_io.dart';

import 'app_project.dart';
import 'bridge_host.dart';

/// The extensions `BridgeFiles` registers in the studio.
const _pushExtension = 'ext.screenshot_composer.push';
const _replyExtension = 'ext.screenshot_composer.reply';
const _eventKind = 'screenshot_composer';

/// The studio command: runs the studio with `flutter run`, serves it the
/// project's files over the VM service, and hot-reloads it when a Dart
/// file changes.
Future<int> runStudioCommand(
  AppProject project,
  ArgResults args,
  List<String> flutter,
) async {
  final dir = args.option('dir')!;
  final entry = '$dir/studio.dart';
  if (!project.has(entry)) {
    stderr.writeln(
      'No $entry. Run `dart run flutter_screenshot_composer init` first, or pass --dir.',
    );
    return 66;
  }
  final temp = Directory.systemTemp.createTempSync(
    'screenshot_composer_studio.',
  );
  final pidFile = File('${temp.path}/flutter.pid');
  final serviceFile = File('${temp.path}/vm_service.txt');
  final studio = _StudioSession(
    project: project,
    directory: dir,
    verbose: args.flag('verbose'),
  );

  final process = await Process.start(
    flutter.first,
    [
      ...flutter.skip(1),
      'run',
      '-d',
      args.option('device')!,
      '-t',
      entry,
      '--dart-define=SCREENSHOT_COMPOSER_APP_ROOT=${project.root}',
      '--dart-define=SCREENSHOT_COMPOSER_BRIDGE=true',
      '--pid-file',
      pidFile.path,
      '--vmservice-out-file',
      serviceFile.path,
      ...args.rest,
    ],
    workingDirectory: project.root,
    mode: ProcessStartMode.inheritStdio,
  );
  // Ctrl+C reaches `flutter run` too; wait for it to stop the app. A
  // SIGTERM or SIGHUP (a closed terminal, a process manager) reaches only
  // this process, so pass it on; otherwise `flutter run` and the app keep
  // running without it.
  final signals = [
    ProcessSignal.sigint.watch().listen((_) {}),
    if (!Platform.isWindows)
      for (final signal in [ProcessSignal.sigterm, ProcessSignal.sighup])
        signal.watch().listen((_) => process.kill(signal)),
  ];

  var running = true;
  unawaited(
    process.exitCode.then((_) {
      running = false;
    }),
  );
  unawaited(() async {
    while (running) {
      if (serviceFile.existsSync()) {
        final uri = serviceFile.readAsStringSync().trim();
        if (uri.isNotEmpty) {
          await studio.connect(uri);
          return;
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
  }());

  final watchers = [
    studio.watchProject(onDart: () => _reload(pidFile)),
    for (final folder in {'lib', ...args.multiOption('watch')})
      if (project.has(folder))
        _watchDart(project.path(folder), () => _reload(pidFile)),
  ];

  final code = await process.exitCode;
  for (final watcher in watchers) {
    await watcher.cancel();
  }
  for (final signal in signals) {
    await signal.cancel();
  }
  await studio.close();
  try {
    temp.deleteSync(recursive: true);
  } on FileSystemException {
    // A leftover temp folder is harmless.
  }
  return code;
}

Timer? _reloadTimer;

/// Asks `flutter run` for a hot reload, once the edits stop for a moment.
void _reload(File pidFile) {
  _reloadTimer?.cancel();
  _reloadTimer = Timer(const Duration(milliseconds: 300), () {
    if (!pidFile.existsSync()) return;
    final pid = int.tryParse(pidFile.readAsStringSync().trim());
    if (pid == null) return;
    // SIGUSR1 is `flutter run`'s hot reload. Windows has no such signal;
    // press r there.
    if (Platform.isWindows) return;
    Process.killPid(pid, ProcessSignal.sigusr1);
  });
}

StreamSubscription<FileSystemEvent> _watchDart(
  String folder,
  void Function() onDart,
) => Directory(folder)
    .watch(recursive: true)
    .where((event) => event.path.endsWith('.dart'))
    .listen((_) => onDart(), onError: (Object _) {});

void _say(String message) => stdout.writeln('screenshot_composer: $message');

class _StudioSession {
  _StudioSession({
    required this.project,
    required this.directory,
    this.verbose = false,
  }) {
    host = BridgeHost(
      appRoot: project.root,
      directory: directory,
      push: _push,
      reply: _reply,
      log: _say,
    );
  }

  final AppProject project;
  final String directory;
  final bool verbose;

  void _trace(String message) {
    if (verbose) _say(message);
  }

  String _short(String path) => path.startsWith('${project.root}/')
      ? path.substring(project.root.length + 1)
      : path;
  late final BridgeHost host;

  VmService? _service;
  String? _isolate;
  final Map<String, Timer> _pending = {};

  Future<void> connect(String serviceUri) async {
    var socket = Uri.parse(serviceUri);
    // `flutter run` writes the web socket address; older ones wrote the
    // http one.
    if (socket.scheme == 'http' || socket.scheme == 'https') {
      final path = socket.path.endsWith('/') ? socket.path : '${socket.path}/';
      socket = socket.replace(
        scheme: socket.scheme == 'https' ? 'wss' : 'ws',
        path: '${path}ws',
      );
    }
    final VmService service;
    try {
      service = await vmServiceConnectUri(socket.toString());
    } on Object catch (error) {
      _say('could not reach the studio ($error). Layouts will not save.');
      return;
    }
    _service = service;
    _trace('connected to $socket');
    service.onExtensionEvent.listen((event) {
      if (event.extensionKind != _eventKind) return;
      _isolate = event.isolate?.id ?? _isolate;
      final data = event.extensionData?.data;
      if (data == null) return;
      _trace('studio ${data['op']} ${_short('${data['path']}')}');
      unawaited(_guard(() => host.handle(Map<String, Object?>.from(data))));
    });
    service.onIsolateEvent.listen((event) {
      if (event.kind == EventKind.kServiceExtensionAdded &&
          event.extensionRPC == _pushExtension) {
        _isolate = event.isolate?.id;
        unawaited(_guard(host.greet));
      }
    });
    await service.streamListen(EventStreams.kExtension);
    await service.streamListen(EventStreams.kIsolate);
    // The studio may have registered before this listened.
    final vm = await service.getVM();
    for (final ref in vm.isolates ?? const <IsolateRef>[]) {
      final isolate = await service.getIsolate(ref.id!);
      if (isolate.extensionRPCs?.contains(_pushExtension) ?? false) {
        _isolate = ref.id;
        await _guard(host.greet);
      }
    }
  }

  /// Watches the composer folder: Dart files reload the studio, layout
  /// files and `set.json` go to it.
  StreamSubscription<FileSystemEvent> watchProject({
    required void Function() onDart,
  }) {
    final folder = Directory(host.root);
    return folder.watch(recursive: true).listen((event) {
      final path = event.path;
      if (path.endsWith('.dart')) return onDart();
      if (!host.isTracked(path)) return;
      // Editors and git write in bursts; send the file once it settles.
      _pending[path]?.cancel();
      _pending[path] = Timer(const Duration(milliseconds: 120), () {
        _pending.remove(path);
        unawaited(_guard(() => host.changed(path)));
      });
    }, onError: (Object _) {});
  }

  Future<void> _push(Map<String, String?> files) async {
    final service = _service;
    final isolate = _isolate;
    if (service == null || isolate == null) return;
    _trace(
      'sent ${files.length} file(s)'
      '${files.isEmpty ? '' : ': ${files.keys.map(_short).join(', ')}'}',
    );
    await service.callServiceExtension(
      _pushExtension,
      isolateId: isolate,
      args: {'files': jsonEncode(files)},
    );
  }

  Future<void> _reply(int id, String? data) async {
    final service = _service;
    final isolate = _isolate;
    if (service == null || isolate == null) return;
    _trace(data == null ? 'answered read $id: no file' : 'answered read $id');
    await service.callServiceExtension(
      _replyExtension,
      isolateId: isolate,
      args: {'id': '$id', 'data': ?data},
    );
  }

  Future<void> _guard(Future<void> Function() work) async {
    try {
      await work();
    } on SentinelException {
      // The isolate went away: a hot restart. Its successor registers again.
    } on RPCError catch (error) {
      _say('studio bridge: ${error.message}');
    } on FileSystemException catch (error) {
      _say('studio bridge: ${error.message} ${error.path ?? ''}');
    }
  }

  Future<void> close() async {
    for (final timer in _pending.values) {
      timer.cancel();
    }
    await _service?.dispose();
  }
}
