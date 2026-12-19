import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_screenshot_composer/src/cli/cli.dart';

void main() {
  late Directory app;

  setUp(() {
    app = Directory.systemTemp.createTempSync('screenshot_composer_cli');
    File('${app.path}/pubspec.yaml').writeAsStringSync('''
name: habit_jar
dependencies:
  flutter:
    sdk: flutter
dev_dependencies:
  flutter_screenshot_composer: any
''');
    File('${app.path}/analysis_options.yaml').writeAsStringSync('');
  });
  tearDown(() => app.deleteSync(recursive: true));

  test('init writes a project that names the app', () async {
    expect(await runCli(['init'], workingDirectory: app.path), 0);
    for (final file in [
      'project.dart',
      'render_test.dart',
      'studio.dart',
      'kit/app.dart',
      'shots/01_home.dart',
      '.gitignore',
      'AGENTS.md',
      'analysis_options.yaml',
    ]) {
      expect(
        File('${app.path}/screenshot_composer/$file').existsSync(),
        isTrue,
        reason: file,
      );
    }
    expect(
      File('${app.path}/screenshot_composer/project.dart').readAsStringSync(),
      contains("name: 'Habit Jar'"),
    );
  });

  test('init never overwrites a file', () async {
    final shot = File('${app.path}/screenshot_composer/shots/01_home.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('// mine');
    expect(await runCli(['init'], workingDirectory: app.path), 0);
    expect(shot.readAsStringSync(), '// mine');
  });

  test('init works from a folder inside the app, with another dir', () async {
    final lib = Directory('${app.path}/lib')..createSync();
    expect(
      await runCli([
        'init',
        '--dir',
        'store/shots',
        '--name',
        'Jar',
      ], workingDirectory: lib.path),
      0,
    );
    expect(
      File('${app.path}/store/shots/project.dart').readAsStringSync(),
      contains("name: 'Jar'"),
    );
  });

  test('render without a project says how to start', () async {
    expect(await runCli(['render'], workingDirectory: app.path), 66);
  });

  test('an unknown command is a usage error', () async {
    expect(await runCli(['paint'], workingDirectory: app.path), 64);
  });
}
