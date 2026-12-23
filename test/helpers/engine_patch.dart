import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The lines of the engine's [file] that the patch at [patch] adds — or
/// takes out, where [sign] is '-' — each trimmed, its comments out: what a
/// test that pins a patch of `tool/flutter_engine` reads.
///
/// ⛔[patch] is written whole by the test that asks, as a literal: a change
/// to a patch is run against the tests that name it (`affected_tests`).
///
/// Call it inside a test: its premise is an expectation.
String patchedLines(String patch, String file, {String sign = '+'}) {
  final text = File(patch).readAsStringSync().replaceAll('\r\n', '\n');
  final at = text.indexOf('diff --git a/$file b/$file');
  expect(at, isNot(-1), reason: 'the patch changes $file');
  final end = text.indexOf('\ndiff --git ', at + 1);
  return text
      .substring(at, end == -1 ? text.length : end)
      .split('\n')
      .where((line) => line.startsWith(sign) && !line.startsWith(sign * 3))
      .map((line) => line.substring(1).trim())
      .where((line) => !line.startsWith('//'))
      .join('\n');
}
