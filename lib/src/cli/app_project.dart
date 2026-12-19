import 'dart:io';

/// The Flutter app the command runs in: the nearest folder with a
/// `pubspec.yaml`, from the working folder up.
class AppProject {
  AppProject._(this.root, this.pubspec);

  /// Absolute path, without a trailing slash.
  final String root;
  final String pubspec;

  static AppProject? find([String? from]) {
    var directory = Directory(from ?? Directory.current.path).absolute;
    while (true) {
      final pubspec = File('${directory.path}/pubspec.yaml');
      if (pubspec.existsSync()) {
        return AppProject._(directory.path, pubspec.readAsStringSync());
      }
      final parent = directory.parent;
      if (parent.path == directory.path) return null;
      directory = parent;
    }
  }

  /// The package name from `pubspec.yaml`.
  String get name =>
      RegExp(
        r'^name:\s*([A-Za-z0-9_]+)',
        multiLine: true,
      ).firstMatch(pubspec)?.group(1) ??
      'app';

  /// `my_app` as a person would write it: `My App`.
  String get displayName => name
      .split('_')
      .where((word) => word.isNotEmpty)
      .map((word) => word[0].toUpperCase() + word.substring(1))
      .join(' ');

  /// Whether the pubspec lists flutter_screenshot_composer as a dependency
  /// of any kind.
  bool get dependsOnComposer => RegExp(
    r'^\s+flutter_screenshot_composer:',
    multiLine: true,
  ).hasMatch(pubspec);

  bool get usesFlutter => RegExp(
    r'^\s+flutter:\s*\n\s+sdk:\s*flutter',
    multiLine: true,
  ).hasMatch(pubspec);

  String path(String relative) => '$root/$relative';

  bool has(String relative) =>
      FileSystemEntity.typeSync(path(relative)) !=
      FileSystemEntityType.notFound;
}
