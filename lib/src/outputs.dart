import 'dart:io';

/// Deletes the pictures and trees in [outPath] of shots the last render
/// listed ([previousIds]) that the project no longer has ([currentIds]):
/// a shot that was renamed or removed. Files of other ids are left alone,
/// so a folder shared with other output is safe.
void deleteRemovedShotFiles(
  String outPath, {
  required Iterable<String> previousIds,
  required Set<String> currentIds,
}) {
  final removed = [
    for (final id in previousIds)
      if (!currentIds.contains(id)) id,
  ];
  final folder = Directory(outPath);
  if (removed.isEmpty || !folder.existsSync()) return;
  for (final entity in folder.listSync()) {
    if (entity is! File) continue;
    final name = entity.uri.pathSegments.last;
    if (removed.any((id) => name == '$id.png' || _isTreeOf(id, name))) {
      entity.deleteSync();
    }
  }
}

/// Whether [name] is `<id>.<screen>.tree.txt`.
bool _isTreeOf(String id, String name) {
  const suffix = '.tree.txt';
  if (!name.startsWith('$id.') || !name.endsWith(suffix)) return false;
  final screen = name.substring(id.length + 1, name.length - suffix.length);
  return screen.isNotEmpty && !screen.contains('.');
}
