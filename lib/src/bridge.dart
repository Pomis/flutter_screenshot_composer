import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

import 'files.dart';

/// The project's files, served by the studio command over the
/// Dart VM service.
///
/// The studio runs as a debug build of the app. On macOS that build is
/// sandboxed by default, and on a simulator or an emulator the project
/// folder is on another file system, so the studio cannot open the files
/// itself. The command it was started with can, and it is connected to
/// the app's VM service anyway. So:
///
/// - The command pushes the project's text files (layout files and
///   `set.json`) through the `ext.screenshot_composer.push` extension when it
///   connects, and again whenever one changes on disk.
/// - The studio posts what it writes as `screenshot_composer` events on the
///   Extension stream, and the command writes them to disk.
/// - Bytes (a render, a font) are asked for with a `read` event and
///   answered through `ext.screenshot_composer.reply`.
///
/// Debug builds only, like the VM service itself.
class BridgeFiles extends ComposerFiles {
  /// Registers the extensions, once per isolate, and makes this the
  /// files they serve. [post] sends an event to the command; tests replace
  /// it.
  BridgeFiles({@visibleForTesting void Function(Map<String, Object?>)? post})
    : _postEvent = post ?? _postToVm {
    _current = this;
    if (_registered) return;
    _registered = true;
    developer.registerExtension(
      pushExtension,
      (method, parameters) => _current!.onPush(parameters),
    );
    developer.registerExtension(
      replyExtension,
      (method, parameters) => _current!.onReply(parameters),
    );
  }

  static bool _registered = false;
  static BridgeFiles? _current;

  static void _postToVm(Map<String, Object?> event) =>
      developer.postEvent(eventKind, event);

  final void Function(Map<String, Object?>) _postEvent;

  /// Called by the command with `files`: a JSON object of absolute paths
  /// to their text, or to null for a deleted file.
  static const pushExtension = 'ext.screenshot_composer.push';

  /// Called by the command with `id` and either `data` (base64) or
  /// `missing`.
  static const replyExtension = 'ext.screenshot_composer.reply';

  /// The kind of every event the studio posts.
  static const eventKind = 'screenshot_composer';

  final Map<String, String> _texts = {};
  final Completer<void> _ready = Completer<void>();
  final StreamController<String> _changes = StreamController.broadcast();
  final Map<int, Completer<Uint8List?>> _pending = {};
  int _nextId = 0;

  @override
  Future<void> get ready => _ready.future;

  /// What `ext.screenshot_composer.push` does.
  @visibleForTesting
  Future<developer.ServiceExtensionResponse> onPush(
    Map<String, String> parameters,
  ) async {
    final Object? files;
    try {
      files = jsonDecode(parameters['files'] ?? '{}');
    } on FormatException catch (error) {
      return developer.ServiceExtensionResponse.error(
        developer.ServiceExtensionResponse.invalidParams,
        'files is not JSON: ${error.message}',
      );
    }
    if (files is! Map<String, Object?>) {
      return developer.ServiceExtensionResponse.error(
        developer.ServiceExtensionResponse.invalidParams,
        'files must be an object of paths',
      );
    }
    final first = !_ready.isCompleted;
    for (final MapEntry(key: path, value: text) in files.entries) {
      final before = _texts[path];
      if (text is String) {
        _texts[path] = text;
      } else {
        _texts.remove(path);
      }
      if (!first && before != text) _changes.add(path);
    }
    if (first) _ready.complete();
    return developer.ServiceExtensionResponse.result('{}');
  }

  /// What `ext.screenshot_composer.reply` does.
  @visibleForTesting
  Future<developer.ServiceExtensionResponse> onReply(
    Map<String, String> parameters,
  ) async {
    final id = int.tryParse(parameters['id'] ?? '');
    final waiting = id == null ? null : _pending.remove(id);
    if (waiting != null) {
      final data = parameters['data'];
      waiting.complete(data == null ? null : base64Decode(data));
    }
    return developer.ServiceExtensionResponse.result('{}');
  }

  void _post(Map<String, Object?> event) => _postEvent(event);

  @override
  String? readText(String path) => _texts[path];

  @override
  void writeText(String path, String text) {
    _texts[path] = text;
    _post({'op': 'write', 'path': path, 'text': text});
  }

  @override
  void delete(String path) {
    _texts.remove(path);
    _post({'op': 'delete', 'path': path});
  }

  @override
  Future<Uint8List?> readBytes(String path) {
    final id = _nextId++;
    final answer = _pending[id] = Completer<Uint8List?>();
    _post({'op': 'read', 'id': id, 'path': path});
    return answer.future.timeout(
      const Duration(seconds: 30),
      onTimeout: () {
        _pending.remove(id);
        return null;
      },
    );
  }

  @override
  Future<void> writeBytes(String path, Uint8List bytes) async {
    _post({'op': 'writeBytes', 'path': path, 'data': base64Encode(bytes)});
  }

  @override
  Stream<String> changes(String directory) {
    final prefix = directory.endsWith('/') ? directory : '$directory/';
    return _changes.stream.where((path) => path.startsWith(prefix));
  }
}
