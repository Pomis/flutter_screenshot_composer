import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_screenshot_composer/flutter_screenshot_composer.dart';
import 'package:flutter_screenshot_composer/src/bridge.dart';
import 'package:flutter_screenshot_composer/src/cli/bridge_host.dart';

/// A studio's [BridgeFiles] wired to a command's [BridgeHost] in memory,
/// the way the VM service wires them in the studio command.
class _Wire {
  _Wire(String appRoot) {
    files = BridgeFiles(post: (event) => events.add(event));
    host = BridgeHost(
      appRoot: appRoot,
      directory: 'screenshot_composer',
      push: (pushed) async {
        await files.onPush({'files': jsonEncode(pushed)});
      },
      reply: (id, data) async {
        await files.onReply({'id': '$id', 'data': ?data});
      },
    );
  }

  late final BridgeFiles files;
  late final BridgeHost host;
  final List<Map<String, Object?>> events = [];

  /// Hands everything the studio posted to the command.
  Future<void> deliver() async {
    while (events.isNotEmpty) {
      await host.handle(events.removeAt(0));
    }
  }
}

void main() {
  late Directory app;
  late String shots;

  setUp(() {
    app = Directory.systemTemp.createTempSync('screenshot_composer_bridge');
    shots = '${app.path}/screenshot_composer/shots';
    Directory(shots).createSync(recursive: true);
    File('$shots/01_home.layout.json').writeAsStringSync('{"phone":{"dx":4}}');
    File('${app.path}/screenshot_composer/set.json').writeAsStringSync('{}');
  });
  tearDown(() => app.deleteSync(recursive: true));

  test('the studio is ready once the command sends the snapshot', () async {
    final wire = _Wire(app.path);
    var ready = false;
    unawaited(wire.files.ready.then((_) => ready = true));
    await pumpEventQueue();
    expect(ready, isFalse);

    await wire.host.greet();
    await pumpEventQueue();
    expect(ready, isTrue);
    expect(
      wire.files.readText('$shots/01_home.layout.json'),
      '{"phone":{"dx":4}}',
    );
    expect(
      wire.files.readText('${app.path}/screenshot_composer/set.json'),
      '{}',
    );
    expect(wire.files.readText('$shots/02_other.layout.json'), isNull);
  });

  test('a layout the studio writes lands on disk, without an echo', () async {
    final wire = _Wire(app.path);
    await wire.host.greet();
    final changes = <String>[];
    wire.files.changes(shots).listen(changes.add);

    final layout = ShotLayout(
      path: '$shots/01_home.layout.json',
      files: wire.files,
    )..read();
    expect(layout.of('phone').dx, 4);
    layout
      ..set('phone', const PieceDelta(dx: 10))
      ..write();
    await wire.deliver();
    expect(
      File('$shots/01_home.layout.json').readAsStringSync(),
      ShotLayout.encode({'phone': const PieceDelta(dx: 10)}),
    );

    // The watcher sees the command's own write: nothing goes back.
    await wire.host.changed('$shots/01_home.layout.json');
    await pumpEventQueue();
    expect(changes, isEmpty);
  });

  test('an edit on disk reaches the studio', () async {
    final wire = _Wire(app.path);
    await wire.host.greet();
    final changes = <String>[];
    wire.files.changes(shots).listen(changes.add);

    final path = '$shots/02_new.layout.json';
    File(path).writeAsStringSync('{"headline":{"dy":-20}}');
    await wire.host.changed(path);
    await pumpEventQueue();
    expect(changes, [path]);
    expect(wire.files.readText(path), '{"headline":{"dy":-20}}');

    File(path).deleteSync();
    await wire.host.changed(path);
    await pumpEventQueue();
    expect(changes, [path, path]);
    expect(wire.files.readText(path), isNull);
  });

  test('bytes are read inside the app and written inside the folder', () async {
    final wire = _Wire(app.path);
    await wire.host.greet();
    File('${app.path}/font.ttf').writeAsBytesSync([1, 2, 3]);

    final read = wire.files.readBytes('${app.path}/font.ttf');
    await wire.deliver();
    expect(await read, [1, 2, 3]);

    final outside = wire.files.readBytes('${app.path}/../secret');
    await wire.deliver();
    expect(await outside, isNull);

    await wire.files.writeBytes(
      '${app.path}/screenshot_composer/out/01_home.png',
      Uint8List.fromList([9]),
    );
    await wire.files.writeBytes('${app.path}/lib/main.dart', Uint8List(1));
    await wire.deliver();
    expect(
      File('${app.path}/screenshot_composer/out/01_home.png').readAsBytesSync(),
      [9],
    );
    expect(File('${app.path}/lib/main.dart').existsSync(), isFalse);
  });

  test('the env reads app files through the bridge', () async {
    final wire = _Wire(app.path);
    await wire.host.greet();
    File('${app.path}/fixture.json').writeAsStringSync('{"ok":true}');
    final env = ComposerEnv(
      headless: false,
      appRoot: app.path,
      directory: 'screenshot_composer',
      files: wire.files,
    );
    final text = env.readText('fixture.json');
    await wire.deliver();
    expect(await text, '{"ok":true}');

    final missing = expectLater(
      env.readBytes('nothing.json'),
      throwsA(isA<FileSystemException>()),
    );
    await wire.deliver();
    await missing;
  });
}
