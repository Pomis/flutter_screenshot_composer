import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'files.dart';

/// A hand adjustment of one piece, on top of the placement its effect file
/// gives it. Every field is "no change" by default.
@immutable
class PieceDelta {
  const PieceDelta({
    this.dx = 0,
    this.dy = 0,
    this.scale = 1,
    this.rotation = 0,
    this.tiltX = 0,
    this.tiltY = 0,
    this.phoneTilt,
    this.time,
  });

  static const none = PieceDelta();

  /// Shift in artboard pixels.
  final double dx;
  final double dy;

  /// Multiplies the piece's own scale.
  final double scale;

  /// Degrees, clockwise, added to the piece's own rotation.
  final double rotation;

  /// Degrees of 3D lean added to the piece's own tilt.
  final double tiltX;
  final double tiltY;

  /// How much of the device screen's matrix tilt a lifted element keeps,
  /// from 0 (flat) to 1 (the full device transform). Null leaves the
  /// effect file's value (1 by default).
  final double? phoneTilt;

  /// Where the piece's time-driven drawings stand, 0 to 1 of their loop.
  /// Null leaves them where the shot stopped them. See `Timepiece`.
  final double? time;

  bool get isNone => isUnmoved && phoneTilt == null && time == null;

  /// True when only [time] is set, or nothing: the piece sits where its
  /// effect file puts it. Changing [phoneTilt] away from 1 lifts a
  /// component out of the screen.
  bool get isUnmoved =>
      dx == 0 &&
      dy == 0 &&
      scale == 1 &&
      rotation == 0 &&
      tiltX == 0 &&
      tiltY == 0 &&
      (phoneTilt == null || phoneTilt == 1);

  PieceDelta copyWith({
    double? dx,
    double? dy,
    double? scale,
    double? rotation,
    double? tiltX,
    double? tiltY,
    double? phoneTilt,
    double? time,
  }) => PieceDelta(
    dx: dx ?? this.dx,
    dy: dy ?? this.dy,
    scale: scale ?? this.scale,
    rotation: rotation ?? this.rotation,
    tiltX: tiltX ?? this.tiltX,
    tiltY: tiltY ?? this.tiltY,
    phoneTilt: phoneTilt ?? this.phoneTilt,
    time: time ?? this.time,
  );

  /// The same placement with no [phoneTilt] override.
  PieceDelta withoutPhoneTilt() => PieceDelta(
    dx: dx,
    dy: dy,
    scale: scale,
    rotation: rotation,
    tiltX: tiltX,
    tiltY: tiltY,
    time: time,
  );

  /// The same placement with no [time].
  PieceDelta withoutTime() => PieceDelta(
    dx: dx,
    dy: dy,
    scale: scale,
    rotation: rotation,
    tiltX: tiltX,
    tiltY: tiltY,
    phoneTilt: phoneTilt,
  );

  /// The same [time] with no placement.
  PieceDelta get onlyTime => PieceDelta(time: time);

  static PieceDelta fromJson(Map<String, dynamic> json) {
    double read(String key, double fallback) =>
        (json[key] as num?)?.toDouble() ?? fallback;
    return PieceDelta(
      dx: read('dx', 0),
      dy: read('dy', 0),
      scale: read('scale', 1),
      rotation: read('rotation', 0),
      tiltX: read('tiltX', 0),
      tiltY: read('tiltY', 0),
      phoneTilt: (json['phoneTilt'] as num?)?.toDouble().clamp(0.0, 1.0),
      time: (json['time'] as num?)?.toDouble().clamp(0.0, 1.0),
    );
  }

  /// Only the fields that differ from "no change", rounded so a drag does
  /// not write fifteen decimals.
  Map<String, num> toJson() {
    num round(double value, int digits) {
      final rounded = double.parse(value.toStringAsFixed(digits));
      return rounded == rounded.roundToDouble() ? rounded.round() : rounded;
    }

    return {
      if (dx != 0) 'dx': round(dx, 1),
      if (dy != 0) 'dy': round(dy, 1),
      if (scale != 1) 'scale': round(scale, 4),
      if (rotation != 0) 'rotation': round(rotation, 2),
      if (tiltX != 0) 'tiltX': round(tiltX, 2),
      if (tiltY != 0) 'tiltY': round(tiltY, 2),
      if (phoneTilt case final double phoneTilt)
        'phoneTilt': round(phoneTilt, 3),
      if (time case final double time) 'time': round(time, 3),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is PieceDelta &&
      other.dx == dx &&
      other.dy == dy &&
      other.scale == scale &&
      other.rotation == rotation &&
      other.tiltX == tiltX &&
      other.tiltY == tiltY &&
      other.phoneTilt == phoneTilt &&
      other.time == time;

  @override
  int get hashCode =>
      Object.hash(dx, dy, scale, rotation, tiltX, tiltY, phoneTilt, time);
}

/// The hand adjustments of one shot: `shots/<id>.layout.json`.
///
/// The file is a flat map from piece id to the fields that changed:
/// `{"up_card": {"dx": -40, "rotation": -2}}`. A piece with no entry sits
/// where its effect file puts it. The studio writes this file when a piece
/// is moved, and reads it again when something else changes it.
class ShotLayout extends ChangeNotifier {
  ShotLayout({this.path, this.files = ComposerFiles.local});

  /// Null keeps the layout in memory only.
  final String? path;

  /// Where [path] is read and written.
  final ComposerFiles files;

  Map<String, PieceDelta> _deltas = const {};
  String? _lastWritten;

  Map<String, PieceDelta> get deltas => _deltas;

  PieceDelta of(String pieceId) => _deltas[pieceId] ?? PieceDelta.none;

  /// Reads the file. A missing file is an empty layout. Returns a message
  /// when the file cannot be parsed, and keeps the last good layout.
  String? read() {
    final path = this.path;
    if (path == null) return null;
    final String? text;
    try {
      text = files.readText(path);
    } on FileSystemException catch (error) {
      return 'Cannot read $path: ${error.message}';
    }
    if (text == null) {
      _replace(const {});
      return null;
    }
    if (text == _lastWritten) return null;
    try {
      _replace(decode(text));
      return null;
    } on FormatException catch (error) {
      return 'Cannot parse $path: ${error.message}';
    }
  }

  void set(String pieceId, PieceDelta delta) {
    final next = Map<String, PieceDelta>.of(_deltas);
    if (delta.isNone) {
      next.remove(pieceId);
    } else {
      next[pieceId] = delta;
    }
    _replace(next);
  }

  void replaceAll(Map<String, PieceDelta> deltas) =>
      _replace(Map<String, PieceDelta>.of(deltas));

  /// Writes the file, or deletes it when nothing is adjusted.
  void write() {
    final path = this.path;
    if (path == null) return;
    if (_deltas.isEmpty) {
      _lastWritten = null;
      files.delete(path);
      return;
    }
    final text = encode(_deltas);
    _lastWritten = text;
    files.writeText(path, text);
  }

  void _replace(Map<String, PieceDelta> next) {
    if (mapEquals(next, _deltas)) return;
    _deltas = Map.unmodifiable(next);
    notifyListeners();
  }

  static Map<String, PieceDelta> decode(String text) {
    if (text.trim().isEmpty) return const {};
    final json = jsonDecode(text);
    if (json is! Map<String, dynamic>) {
      throw const FormatException('expected an object of piece ids');
    }
    final result = <String, PieceDelta>{};
    for (final entry in json.entries) {
      final value = entry.value;
      if (value is! Map<String, dynamic>) {
        throw FormatException('"${entry.key}" must be an object');
      }
      final delta = PieceDelta.fromJson(value);
      if (!delta.isNone) result[entry.key] = delta;
    }
    return result;
  }

  /// Sorted keys and one piece per line, so diffs stay small.
  static String encode(Map<String, PieceDelta> deltas) {
    final ids = deltas.keys.toList()..sort();
    final lines = [
      for (final id in ids)
        '  ${jsonEncode(id)}: ${jsonEncode(deltas[id]!.toJson()).replaceAll(',', ', ').replaceAll(':', ': ')}',
    ];
    return '{\n${lines.join(',\n')}\n}\n';
  }
}
