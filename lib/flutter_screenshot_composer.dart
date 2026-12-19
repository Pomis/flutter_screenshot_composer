/// Store screenshots built from a Flutter app's real widgets.
///
/// Read CONTRACT.md in this package before writing a shot.
library;

export 'src/actor.dart' show ShotActor;
export 'src/cards.dart' show CardRule, cardShapeOf;
export 'src/components.dart'
    show ComponentRule, Components, FoundComponent, PickRule;
export 'src/device.dart' show DeviceScreen, DeviceSpec, StatusBar;
export 'src/files.dart' show LocalFiles, ComposerFiles;
export 'src/fonts.dart' show ComposerFonts;
export 'src/glass.dart' show GlassSurface;
export 'src/layout.dart' show PieceDelta, ShotLayout;
export 'src/lift.dart'
    show Lift, LiftContent, LiftLeave, LiftSurface, PlainSurface;
export 'src/model.dart'
    show Backdrop, Shot, ShotSize, ScreenshotComposer, ComposerEnv;
export 'src/phone_frame.dart' show PhoneFrame, PhoneFrameStyle;
export 'src/pick.dart' show Pick;
export 'src/piece.dart' show Artboard, Piece;
export 'src/scope.dart' show ShotController, ShotScope, ShotView;
export 'src/time.dart' show Timepiece, WidgetTimepiece;
export 'src/type.dart' show Connector, Headline;
