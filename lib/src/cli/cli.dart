import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:args/args.dart';

import 'app_project.dart';
import 'studio_command.dart';
import 'templates.dart';

const _usage = '''
Store screenshots built from a Flutter app's real widgets.

Usage: dart run flutter_screenshot_composer <command> [options]

Commands:
  init      Add a screenshot_composer/ folder to this app: a project, a
            kit and a first shot that renders.
  render    Draw shots off screen into screenshot_composer/out/ (a PNG
            per shot and manifest.json). Runs `flutter test` on
            screenshot_composer/render_test.dart.
  studio    Open the live board: every shot as live widgets, with pieces a
            person can move. Saves moves to shots/<id>.layout.json.
  skill     Copy the agent skill that adds store screenshots to an app
            into its skills folder (.agents/skills or .claude/skills).

Options:
  --flutter The flutter command to run, e.g. "fvm flutter". It goes
            before the command:
            dart run flutter_screenshot_composer --flutter "fvm flutter" render

Run `dart run flutter_screenshot_composer <command> --help` for a
command's options.''';

/// Runs the `flutter_screenshot_composer` command and returns its exit
/// code. It works on the app at or above [workingDirectory] (the current
/// folder by default).
Future<int> runCli(List<String> arguments, {String? workingDirectory}) async {
  final parser = ArgParser()
    ..addFlag('help', abbr: 'h', negatable: false)
    ..addOption(
      'flutter',
      help: 'The flutter command to run, e.g. "fvm flutter".',
      defaultsTo: 'flutter',
    )
    ..addCommand('init', _initParser())
    ..addCommand('render', _renderParser())
    ..addCommand('studio', _studioParser())
    ..addCommand('skill', _skillParser());
  final ArgResults args;
  try {
    args = parser.parse(arguments);
  } on FormatException catch (error) {
    stderr.writeln('${error.message}\n\n$_usage');
    return 64;
  }
  final command = args.command;
  if (command == null || args.flag('help')) {
    stdout.writeln(_usage);
    return command == null && !args.flag('help') ? 64 : 0;
  }
  if (command.flag('help')) {
    stdout.writeln(
      'Usage: dart run flutter_screenshot_composer ${command.name} [options]\n\n'
      '${_parsers[command.name]!().usage}',
    );
    return 0;
  }
  final project = AppProject.find(workingDirectory);
  if (project == null) {
    stderr.writeln('No pubspec.yaml here or above. Run it in a Flutter app.');
    return 66;
  }
  final flutter = (args.option('flutter') ?? 'flutter')
      .split(' ')
      .where((part) => part.isNotEmpty)
      .toList();
  return switch (command.name) {
    'init' => _init(project, command),
    'render' => _render(project, command, flutter),
    'studio' => runStudioCommand(project, command, flutter),
    'skill' => _skill(project, command),
    _ => 64,
  };
}

final _parsers = <String, ArgParser Function()>{
  'init': _initParser,
  'render': _renderParser,
  'studio': _studioParser,
  'skill': _skillParser,
};

ArgParser _skillParser() => ArgParser()
  ..addFlag('help', abbr: 'h', negatable: false)
  ..addOption(
    'into',
    help:
        'The skills folder, relative to the app. Defaults to the first of '
        '.agents/skills and .claude/skills that exists, else .claude/skills.',
  );

ArgParser _common() => ArgParser()
  ..addFlag('help', abbr: 'h', negatable: false)
  ..addOption(
    'dir',
    help: 'The composer folder, relative to the app.',
    defaultsTo: 'screenshot_composer',
  );

ArgParser _initParser() => _common()
  ..addOption('name', help: "The app's name. Defaults to the package name.");

ArgParser _renderParser() => _common()
  ..addOption(
    'backdrop',
    help: 'Draw on this backdrop instead of the one saved in set.json.',
  )
  ..addOption('out', help: 'Write here instead of <dir>/out.')
  ..addFlag(
    'tree',
    negatable: false,
    help: 'Also write <id>.<screen>.tree.txt: the widgets on each screen.',
  )
  ..addFlag(
    'no-layout',
    negatable: false,
    help: 'Ignore the layout files: pieces stay where the code puts them.',
  )
  ..addOption(
    'layout-dir',
    help: 'Read <layout-dir>/<id>.layout.json instead, to try a layout out.',
  );

ArgParser _studioParser() => _common()
  ..addOption(
    'device',
    abbr: 'd',
    help: 'The device to run the studio on.',
    defaultsTo: 'macos',
  )
  ..addFlag(
    'verbose',
    abbr: 'v',
    negatable: false,
    help: 'Log every file the studio reads or writes through the command.',
  )
  ..addMultiOption(
    'watch',
    help:
        'More folders whose Dart files hot-reload the studio, besides lib/ '
        'and <dir>/.',
  );

String _absolute(String path) =>
    File(path).isAbsolute ? path : '${Directory.current.path}/$path';

Future<int> _render(
  AppProject project,
  ArgResults args,
  List<String> flutter,
) async {
  final dir = args.option('dir')!;
  final entry = '$dir/render_test.dart';
  if (!project.has(entry)) {
    stderr.writeln(
      'No $entry. Run `dart run flutter_screenshot_composer init` first, or pass --dir.',
    );
    return 66;
  }
  final out = args.option('out');
  final layoutDir = args.option('layout-dir');
  final environment = {
    'SCREENSHOT_COMPOSER_SHOTS': args.rest
        .where((a) => !a.startsWith('-'))
        .join(','),
    if (args.option('backdrop') case final String backdrop)
      'SCREENSHOT_COMPOSER_BACKDROP': backdrop,
    if (out != null) 'SCREENSHOT_COMPOSER_OUT': _absolute(out),
    if (args.flag('tree')) 'SCREENSHOT_COMPOSER_TREE': '1',
    if (args.flag('no-layout')) 'SCREENSHOT_COMPOSER_NO_LAYOUT': '1',
    if (layoutDir != null)
      'SCREENSHOT_COMPOSER_LAYOUT_DIR': _absolute(layoutDir),
  };
  final process = await Process.start(
    flutter.first,
    [
      ...flutter.skip(1),
      'test',
      entry,
      '--reporter',
      'expanded',
      ...args.rest.where((a) => a.startsWith('-')),
    ],
    workingDirectory: project.root,
    environment: environment,
    mode: ProcessStartMode.inheritStdio,
  );
  final code = await process.exitCode;
  final outPath = out == null ? project.path('$dir/out') : _absolute(out);
  final manifest = File('$outPath/manifest.json');
  if (manifest.existsSync()) {
    try {
      final shots = jsonDecode(manifest.readAsStringSync()) as Map;
      final warnings = shots.values
          .map((shot) => ((shot as Map)['warnings'] as List?)?.length ?? 0)
          .fold(0, (a, b) => a + b);
      stdout.writeln(
        '\n${shots.length} shot(s) in $outPath, '
        '$warnings warning(s) in manifest.json.',
      );
    } on Object {
      // The test output already says what went wrong.
    }
  }
  return code;
}

Future<int> _init(AppProject project, ArgResults args) async {
  if (!project.usesFlutter) {
    stderr.writeln('${project.root} is not a Flutter app.');
    return 65;
  }
  final dir = args.option('dir')!;
  final name = args.option('name') ?? project.displayName;
  String fill(String text) => text
      .replaceAll('{{name}}', name)
      .replaceAll('{{package}}', project.name)
      .replaceAll('{{dir}}', dir);
  final files = {
    for (final MapEntry(:key, :value) in scaffold.entries) key: fill(value),
    if (project.has('analysis_options.yaml'))
      'analysis_options.yaml': analysisOptions,
  };
  for (final MapEntry(key: relative, value: text) in files.entries) {
    final path = '$dir/$relative';
    if (project.has(path)) {
      stdout.writeln('  kept   $path');
      continue;
    }
    final file = File(project.path(path));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(text.trimLeft());
    stdout.writeln('  wrote  $path');
  }
  stdout.writeln('''

Next:
${project.dependsOnComposer ? '' : '  flutter pub add dev:flutter_screenshot_composer\n'}  dart run flutter_screenshot_composer render
    draws $dir/out/01_home.png.
  Then make $dir/kit/app.dart build the app with fakes,
  and point $dir/shots/01_home.dart at a real screen.
  CONTRACT.md in the package says how shots, pieces and lifts work.''');
  return 0;
}

/// Copies `skills/flutter-screenshot-composer` from this package into the app.
Future<int> _skill(AppProject project, ArgResults args) async {
  final library = await Isolate.resolvePackageUri(
    Uri.parse(
      'package:flutter_screenshot_composer/flutter_screenshot_composer.dart',
    ),
  );
  final source = library == null
      ? null
      : Directory.fromUri(
          library.resolve('../skills/flutter-screenshot-composer/'),
        );
  if (source == null || !source.existsSync()) {
    stderr.writeln(
      'This copy of flutter_screenshot_composer has no skills/flutter-screenshot-composer folder.',
    );
    return 70;
  }
  final into =
      args.option('into') ??
      [
        '.agents/skills',
        '.claude/skills',
      ].firstWhere(project.has, orElse: () => '.claude/skills');
  final target = Directory(project.path('$into/flutter-screenshot-composer'));
  if (target.existsSync()) target.deleteSync(recursive: true);
  for (final entity in source.listSync(recursive: true)) {
    if (entity is! File) continue;
    final relative = entity.path.substring(source.path.length);
    final copy = File('${target.path}/$relative');
    copy.parent.createSync(recursive: true);
    entity.copySync(copy.path);
  }
  stdout.writeln(
    'Copied the skill to $into/flutter-screenshot-composer. Ask your agent to '
    'add store screenshots with flutter_screenshot_composer.',
  );
  return 0;
}
