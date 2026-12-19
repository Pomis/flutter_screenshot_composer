// `dart run flutter_screenshot_composer <command>`: init, render, studio.
import 'dart:io';

import 'package:flutter_screenshot_composer/src/cli/cli.dart';

Future<void> main(List<String> arguments) async {
  exitCode = await runCli(arguments);
}
