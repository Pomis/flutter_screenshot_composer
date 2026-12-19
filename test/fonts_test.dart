import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_screenshot_composer/flutter_screenshot_composer.dart';

/// An asset bundle with a font manifest and empty font files.
class _Bundle extends CachingAssetBundle {
  _Bundle(this.manifest);

  final List<Object?> manifest;
  final List<String> loaded = [];

  @override
  Future<ByteData> load(String key) async {
    if (key == 'FontManifest.json') {
      return ByteData.sublistView(utf8.encode(jsonEncode(manifest)));
    }
    loaded.add(key);
    // Not a real font: FontLoader skips what it cannot read.
    return ByteData(4);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('loadAppFonts loads every family, packages by both names', () async {
    final bundle = _Bundle([
      {
        'family': 'Brand',
        'fonts': [
          {'asset': 'fonts/Brand-Regular.ttf'},
          {'asset': 'fonts/Brand-Bold.ttf', 'weight': 700},
        ],
      },
      {
        'family': 'packages/icons_pkg/Glyphs',
        'fonts': [
          {'asset': 'packages/icons_pkg/fonts/Glyphs.ttf'},
        ],
      },
    ]);
    final families = await ComposerFonts.loadAppFonts(bundle: bundle);
    expect(families, ['Brand', 'packages/icons_pkg/Glyphs', 'Glyphs']);
    expect(
      bundle.loaded,
      containsAll([
        'fonts/Brand-Regular.ttf',
        'fonts/Brand-Bold.ttf',
        'packages/icons_pkg/fonts/Glyphs.ttf',
      ]),
    );
  });

  test('loadAppFonts is quiet when there is no manifest', () async {
    final families = await ComposerFonts.loadAppFonts(bundle: _Missing());
    expect(families, isEmpty);
  });
}

class _Missing extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) =>
      throw FlutterError('Unable to load asset: "$key".');
}
