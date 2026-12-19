import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// How Screenshot Composer reads and writes the project's files: layout files,
/// `set.json`, renders, and anything a kit loads with
/// `ComposerEnv.readBytes`.
///
/// The render command and a studio that can reach the project folder use
/// the local disk ([ComposerFiles.local]). A studio that cannot, because
/// it runs in a sandboxed macOS app, a simulator or an emulator, goes
/// through the studio command instead (see `bridge.dart`).
///
/// Paths are absolute. Text reads are synchronous so a layout can be read
/// in the middle of a frame; an implementation that is not on local disk
/// keeps the project's text files in memory.
abstract class ComposerFiles {
  const ComposerFiles();

  /// The local file system.
  static const ComposerFiles local = LocalFiles();

  /// Completes when the files can be read. Local files are ready at once.
  Future<void> get ready => Future<void>.value();

  /// The text of [path], or null when there is no such file.
  String? readText(String path);

  /// Writes [text] to [path], making its folder if needed.
  void writeText(String path, String text);

  /// Deletes [path] if it exists.
  void delete(String path);

  /// The bytes of [path], or null when there is no such file.
  Future<Uint8List?> readBytes(String path);

  /// Writes [bytes] to [path], making its folder if needed.
  Future<void> writeBytes(String path, Uint8List bytes);

  /// Paths of text files under [directory] that something else changed:
  /// an agent, an editor, git.
  Stream<String> changes(String directory);
}

/// [ComposerFiles] on the local disk.
class LocalFiles extends ComposerFiles {
  const LocalFiles();

  @override
  String? readText(String path) {
    final file = File(path);
    if (!file.existsSync()) return null;
    return file.readAsStringSync();
  }

  @override
  void writeText(String path, String text) {
    final file = File(path);
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(text);
  }

  @override
  void delete(String path) {
    final file = File(path);
    if (file.existsSync()) file.deleteSync();
  }

  @override
  Future<Uint8List?> readBytes(String path) async {
    final file = File(path);
    if (!file.existsSync()) return null;
    return file.readAsBytes();
  }

  @override
  Future<void> writeBytes(String path, Uint8List bytes) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes);
  }

  @override
  Stream<String> changes(String directory) {
    final folder = Directory(directory);
    if (!folder.existsSync()) return const Stream.empty();
    try {
      return folder
          .watch(recursive: true)
          .map((event) => event.path)
          .handleError((Object _) {});
    } on FileSystemException {
      // No watching here; a restart of the studio still reads the files.
      return const Stream.empty();
    }
  }
}
