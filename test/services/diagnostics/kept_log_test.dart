import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/build_stamp.dart';
import 'package:anicel/src/services/diagnostics/kept_log.dart';

/// The log a diagnostic keeps across runs: [KeptLog.write] is pinned by the
/// losses' (gpu_loss_log_test.dart), so what is here is the write no one
/// waits for.
void main() {
  const log = KeptLog('kept-log-test.txt');
  File file() => File(log.path);

  setUp(() {
    if (file().existsSync()) {
      file().deleteSync();
    }
  });
  tearDown(() {
    if (file().existsSync()) {
      file().deleteSync();
    }
  });

  List<String> titles() => [
    for (final line in file().readAsLinesSync())
      if (line.startsWith(KeptLog.opening)) line.split(') ').last,
  ];

  test('a write behind leaves what a write does, and waits for no disk '
      'here', () async {
    log.writeBehind('first', ['a', 'b']);
    expect(file().existsSync(), isFalse, reason: 'written on this thread');
    await KeptLog.debugLanded;

    final lines = file().readAsLinesSync();
    expect(lines, hasLength(4));
    expect(lines.first, endsWith('first'));
    expect(lines[1], 'build $buildStamp');
    expect(lines.sublist(2), ['a', 'b']);
  });

  test('writes asked at once each land, in the order asked, the oldest let '
      'go', () async {
    const more = KeptLog.kept + 2;
    for (var n = 0; n < more; n += 1) {
      log.writeBehind('no. $n', ['of $n']);
    }
    await KeptLog.debugLanded;

    expect(titles(), [for (var n = 2; n < more; n += 1) 'no. $n']);
    expect(file().readAsLinesSync().last, 'of ${more - 1}');
  });
}
