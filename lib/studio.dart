/// The live canvas: every shot on one board, with pieces that can be
/// moved, turned and scaled by hand.
///
/// ```dart
/// // screenshot_composer/studio.dart
/// Future<void> main() => runStudio(() => project);
/// ```
library;

export 'src/studio/studio.dart' show Studio, StudioState, runStudio;
