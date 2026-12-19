import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import 'actor.dart';
import 'cards.dart';
import 'components.dart';
import 'files.dart';
import 'scope.dart';
import 'time.dart';

/// Pixel size of one screenshot. One artboard unit is one output pixel.
///
/// The presets are the store slots most apps fill. Any other size works:
/// `ShotSize(1080, 1350)`.
@immutable
class ShotSize {
  const ShotSize(this.width, this.height);

  /// App Store, iPhone 6.9" display (portrait). The one size App Store
  /// Connect requires for iPhone apps.
  static const iphone69 = ShotSize(1290, 2796);

  /// App Store, iPhone 6.5" display (portrait).
  static const iphone65 = ShotSize(1242, 2688);

  /// App Store, iPad 13" display (portrait).
  static const ipad13 = ShotSize(2064, 2752);

  /// Google Play, phone (portrait, 9:16).
  static const playPhone = ShotSize(1080, 1920);

  /// Google Play, feature graphic.
  static const playFeature = ShotSize(1024, 500);

  final double width;
  final double height;

  Size get size => Size(width, height);

  @override
  bool operator ==(Object other) =>
      other is ShotSize && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(width, height);

  @override
  String toString() => 'ShotSize(${width.round()} x ${height.round()})';
}

/// Where the code runs, handed to [ScreenshotComposer.setUp] and [Shot.load].
class ComposerEnv {
  const ComposerEnv({
    required this.headless,
    required this.appRoot,
    required this.directory,
    this.files = ComposerFiles.local,
  });

  /// True under `flutter test` (the render command), false in the studio.
  /// Headless runs have no plugins and draw text in a test font until
  /// fonts are loaded (see `ComposerFonts`).
  final bool headless;

  /// Absolute path of the app's package root.
  final String appRoot;

  /// The composer folder, relative to [appRoot].
  final String directory;

  /// How the project's files are read and written. Local files, except in
  /// a studio started by the studio command, which reaches them through
  /// the command.
  final ComposerFiles files;

  String get root => '$appRoot/$directory';

  /// Absolute path of a file inside the app's package.
  String appPath(String relative) => '$appRoot/$relative';

  /// The hand adjustments of a shot: one file per shot, whatever the
  /// backdrop.
  String layoutPath(String shotId) => '$root/shots/$shotId.layout.json';
  String effectPath(String shotId) => '$root/shots/$shotId.dart';
  String get outDirectory => '$root/out';

  /// The choices made for the whole set: which [Backdrop] it is drawn on.
  String get setPath => '$root/set.json';

  /// A file of the app's package on the local disk. Only the render
  /// command is sure to reach it; a kit that runs in the studio too reads
  /// with [readBytes].
  File file(String relative) => File(appPath(relative));

  /// The bytes of a file of the app's package, such as a font or a
  /// fixture, on both hosts. Throws when there is no such file.
  Future<Uint8List> readBytes(String relative) async {
    final bytes = await files.readBytes(appPath(relative));
    if (bytes == null) {
      throw FileSystemException('No such file', appPath(relative));
    }
    return bytes;
  }

  /// The text of a file of the app's package, on both hosts.
  Future<String> readText(String relative) async =>
      utf8.decode(await readBytes(relative));
}

/// One screenshot.
///
/// The id is the file name: the effect file is `shots/<id>.dart`, hand
/// adjustments are `shots/<id>.layout.json`, the render is `out/<id>.png`.
class Shot<T> {
  const Shot({
    required this.id,
    required this.build,
    this.load,
    this.dispose,
    this.act,
    this.settle = const Duration(seconds: 3),
    this.size = ShotSize.iphone69,
  });

  final String id;

  /// Slow or real-async setup (a store, a decoded image). Runs before the
  /// first build, outside the widget tree, on both hosts.
  final Future<T> Function(ComposerEnv env)? load;

  final void Function(T data)? dispose;

  /// Returns the artboard content, normally an [Artboard].
  final Widget Function(BuildContext context, T data) build;

  /// Drives the app after the first frames: taps, waits. Runs once. It
  /// gets what [load] returned.
  final Future<void> Function(ShotActor actor, T data)? act;

  /// How long animations run before the frame is taken. The studio stops
  /// the shot's tickers at the same moment, so both hosts show one frame.
  final Duration settle;

  final ShotSize size;

  Future<Object?> runLoad(ComposerEnv env) async => load?.call(env);
  Widget runBuild(BuildContext context, Object? data) =>
      build(context, data as T);
  Future<void> runAct(ShotActor actor, Object? data) async =>
      act?.call(actor, data as T);
  void runDispose(Object? data) => dispose?.call(data as T);
}

/// A background the whole set can be drawn on.
///
/// The set is one set: the same shots, pieces and layout files on every
/// backdrop, and only the background changes. The studio has a picker for
/// it; the pick is saved in `<directory>/set.json`, and the render command
/// draws the set on it. An app keeps what a backdrop means (its ground,
/// the colour of the letters over it) in its own code, keyed by [id], and
/// reads the one in force with [Backdrop.of].
@immutable
class Backdrop {
  const Backdrop(this.id, {String? name}) : _name = name;

  /// The backdrop of a project that declares none.
  static const plain = Backdrop('plain');

  /// Lower snake case: it is saved in `set.json`.
  final String id;
  final String? _name;

  /// What the studio's picker calls it.
  String get name => _name ?? id;

  /// The backdrop the surrounding shot is drawn on. A widget that asks is
  /// built again when the studio's picker changes it.
  static Backdrop of(BuildContext context) => ShotScope.backdropOf(context);

  @override
  bool operator ==(Object other) => other is Backdrop && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'Backdrop($id)';
}

/// What an app declares to use Screenshot Composer.
class ScreenshotComposer {
  const ScreenshotComposer({
    required this.name,
    required this.shots,
    this.directory = 'screenshot_composer',
    this.setUp,
    this.platform = TargetPlatform.iOS,
    this.timepieces = const [],
    this.components = const CardRule(),
    this.backdrops = const [Backdrop.plain],
  }) : assert(backdrops.length > 0, 'A project needs at least one backdrop.');

  final String name;
  final List<Shot<Object?>> shots;

  /// Folder that holds `shots/` and `out/`, relative to the app root.
  final String directory;

  /// Runs once per process before any shot loads: fonts, app-wide fakes.
  final Future<void> Function(ComposerEnv env)? setUp;

  /// The platform the app believes it runs on.
  final TargetPlatform platform;

  /// The app's time-driven widgets, so a piece can be held at a chosen
  /// moment of them. See [Timepiece].
  final List<Timepiece> timepieces;

  /// What counts as a component on every device screen: by default
  /// anything that looks like a card. [ComponentRule.none] turns it off.
  final ComponentRule components;

  /// The backgrounds the set can be drawn on. The first is the one in
  /// force until a person picks another in the studio.
  final List<Backdrop> backdrops;

  /// The backdrop saved in `set.json`, or the first one if none is saved
  /// or the saved one is not in [backdrops].
  Backdrop backdropIn(ComposerEnv env) {
    final id = _readSet(env)['backdrop'];
    return backdrops.firstWhere(
      (backdrop) => backdrop.id == id,
      orElse: () => backdrops.first,
    );
  }

  /// Saves [backdrop] in `set.json`, keeping anything else it holds.
  void saveBackdrop(ComposerEnv env, Backdrop backdrop) {
    final choices = _readSet(env)..['backdrop'] = backdrop.id;
    env.files.writeText(
      env.setPath,
      '${const JsonEncoder.withIndent('  ').convert(choices)}\n',
    );
  }

  static Map<String, Object?> _readSet(ComposerEnv env) {
    final text = env.files.readText(env.setPath);
    if (text == null) return {};
    try {
      final json = jsonDecode(text);
      return json is Map<String, Object?> ? json : {};
    } on FormatException {
      return {};
    }
  }
}
