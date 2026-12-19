import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// The command's half of the studio's file bridge (the app's half is
/// `BridgeFiles` in `lib/src/bridge.dart`).
///
/// It answers what the studio posts (writes, deletes, reads) on the local
/// disk, and tells the studio when a text file it cares about changed on
/// disk. It only writes inside the composer folder and only reads inside
/// the app.
///
/// The transport is two callbacks, so tests can drive it without a VM.
class BridgeHost {
  BridgeHost({
    required this.appRoot,
    required this.directory,
    required this.push,
    required this.reply,
    this.log = _quiet,
  });

  /// Absolute path of the app's package root.
  final String appRoot;

  /// The composer folder, relative to [appRoot].
  final String directory;

  /// Sends text files to the studio: absolute path to text, or to null for
  /// a deleted file.
  final Future<void> Function(Map<String, String?> files) push;

  /// Answers a read: the bytes as base64, or null when there is no file.
  final Future<void> Function(int id, String? base64) reply;

  final void Function(String message) log;

  static void _quiet(String message) {}

  String get root => '$appRoot/$directory';

  /// What the studio last wrote to each path, so the change the write
  /// causes on disk is not sent back to it.
  final Map<String, String?> _written = {};

  /// What the studio was last told each path holds.
  final Map<String, String?> _pushed = {};

  /// Whether the studio keeps [path] in memory: layout files and
  /// `set.json`.
  bool isTracked(String path) =>
      path == '$root/set.json' ||
      (path.startsWith('$root/shots/') && path.endsWith('.layout.json'));

  /// Every tracked text file, for a studio that just started.
  Map<String, String?> snapshot() {
    final files = <String, String?>{};
    final set = File('$root/set.json');
    if (set.existsSync()) files[set.path] = set.readAsStringSync();
    final shots = Directory('$root/shots');
    if (shots.existsSync()) {
      for (final entity in shots.listSync(recursive: true)) {
        if (entity is File && isTracked(entity.path)) {
          files[entity.path] = entity.readAsStringSync();
        }
      }
    }
    _pushed
      ..clear()
      ..addAll(files);
    return files;
  }

  /// Sends the snapshot to a studio that just registered.
  Future<void> greet() => push(snapshot());

  /// Handles one event the studio posted.
  Future<void> handle(Map<String, Object?> event) async {
    final op = event['op'];
    final path = event['path'];
    if (path is! String) return;
    switch (op) {
      case 'write':
        final text = event['text'];
        if (text is! String || !_mayWrite(path)) return;
        _written[path] = text;
        _pushed[path] = text;
        final file = File(path);
        file.parent.createSync(recursive: true);
        file.writeAsStringSync(text);
      case 'delete':
        if (!_mayWrite(path)) return;
        _written[path] = null;
        _pushed[path] = null;
        final file = File(path);
        if (file.existsSync()) file.deleteSync();
      case 'writeBytes':
        final data = event['data'];
        if (data is! String || !_mayWrite(path)) return;
        final file = File(path);
        file.parent.createSync(recursive: true);
        file.writeAsBytesSync(base64Decode(data));
        log('Saved ${_relative(path)}');
      case 'read':
        final id = event['id'];
        if (id is! int) return;
        final file = File(path);
        if (!_mayRead(path) || !file.existsSync()) {
          return reply(id, null);
        }
        return reply(id, base64Encode(file.readAsBytesSync()));
    }
  }

  /// A file under the composer folder changed on disk. Tells the studio
  /// if it is tracked and the change did not come from the studio.
  Future<void> changed(String path) async {
    if (!isTracked(path)) return;
    final file = File(path);
    final text = file.existsSync() ? file.readAsStringSync() : null;
    if (_written.containsKey(path) && _written[path] == text) return;
    if (_pushed.containsKey(path) && _pushed[path] == text) return;
    if (!_pushed.containsKey(path) && text == null) return;
    _written.remove(path);
    _pushed[path] = text;
    await push({path: text});
  }

  bool _inside(String path, String folder) {
    if (path.split('/').contains('..')) return false;
    return path.startsWith('$folder/');
  }

  bool _mayWrite(String path) {
    if (_inside(path, root)) return true;
    log('Refused to write outside $directory/: $path');
    return false;
  }

  bool _mayRead(String path) {
    if (_inside(path, appRoot)) return true;
    log('Refused to read outside the app: $path');
    return false;
  }

  String _relative(String path) =>
      path.startsWith('$appRoot/') ? path.substring(appRoot.length + 1) : path;
}
