import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Fonts for the render command.
///
/// `flutter test`, which the render command runs, draws every letter as a
/// box until fonts are loaded by hand, even the fonts the app's pubspec
/// declares. Call these from `ScreenshotComposer.setUp` when `env.headless` is
/// true. The studio runs the real app, so it has the app's fonts already.
///
/// ```dart
/// Future<void> setUp(ComposerEnv env) async {
///   if (env.headless) {
///     await ComposerFonts.loadAppFonts();
///     await ComposerFonts.loadSystemFonts();
///   }
/// }
/// ```
abstract final class ComposerFonts {
  /// The names an app's text gets when it asks for no font: the iOS
  /// system font that Cupertino and Material use on iOS, and Roboto,
  /// which Material uses everywhere else.
  static const systemFamilies = [
    'CupertinoSystemText',
    'CupertinoSystemDisplay',
    '.SF Pro Text',
    '.SF Pro Display',
    '.SF UI Text',
    '.SF UI Display',
    '.AppleSystemUIFont',
    'Roboto',
  ];

  /// Where macOS keeps its system font, San Francisco.
  static const macSystemFont = '/System/Library/Fonts/SFNS.ttf';

  /// Loads every family in the app's `FontManifest.json`: the fonts its
  /// pubspec declares, those of its packages (as `packages/<name>/<family>`
  /// and by the bare family name), and MaterialIcons when
  /// `uses-material-design` is on. Returns the families it loaded.
  static Future<List<String>> loadAppFonts({AssetBundle? bundle}) async {
    final assets = bundle ?? rootBundle;
    final String text;
    try {
      text = await assets.loadString('FontManifest.json', cache: false);
    } on FlutterError {
      return const [];
    }
    final manifest = jsonDecode(text);
    if (manifest is! List) return const [];
    final loaded = <String>[];
    for (final entry in manifest) {
      if (entry is! Map) continue;
      final family = entry['family'];
      final fonts = entry['fonts'];
      if (family is! String || fonts is! List) continue;
      final files = [
        for (final font in fonts)
          if (font is Map && font['asset'] is String) font['asset'] as String,
      ];
      if (files.isEmpty) continue;
      final names = {
        family,
        // A package's widgets may ask for the family without the package.
        if (family.startsWith('packages/')) family.split('/').last,
      };
      for (final name in names) {
        final loader = FontLoader(name);
        for (final file in files) {
          loader.addFont(assets.load(file));
        }
        await loader.load();
        loaded.add(name);
      }
    }
    return loaded;
  }

  /// Loads [fonts] (the bytes of `.ttf` or `.otf` files, one per weight
  /// or style) as [family].
  static Future<void> load(String family, Iterable<Uint8List> fonts) async {
    final loader = FontLoader(family);
    for (final font in fonts) {
      loader.addFont(Future.value(ByteData.sublistView(font)));
    }
    await loader.load();
  }

  /// Gives the [families] an app uses when it asks for no font a real
  /// typeface: [font] if given, else the host's system font when the
  /// render runs on macOS. Returns false when there was no font to load,
  /// as on a Linux CI machine; pass [font] there (Inter is close).
  ///
  /// A font the kit loads under one of these names afterwards wins, so an
  /// Android set can load Roboto itself.
  static Future<bool> loadSystemFonts({
    Uint8List? font,
    List<String> families = systemFamilies,
  }) async {
    final bytes = font ?? _hostSystemFont();
    if (bytes == null) return false;
    for (final family in families) {
      await load(family, [bytes]);
    }
    return true;
  }

  static Uint8List? _hostSystemFont() {
    if (!Platform.isMacOS) return null;
    final file = File(macSystemFont);
    return file.existsSync() ? file.readAsBytesSync() : null;
  }
}
