import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:anicel/src/native/app_file.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/a_slow_file.dart';

/// 🗣️Card the-app-halts-for-two-seconds-just-after-the-pen-is-down (유저
/// 2026-12-24 「펜다운하고 0.1초쯤 시점에서? 앱이 자주 멈칫해서 2초뒤쯤
/// 돌아오는데」): a worker waited for a file, the collector waited for the
/// worker, and the isolate the app is drawn on for the collector.
void main() {
  test('an isolate collects while a worker waits for a file', () async {
    final slow = SlowFile();
    addTearDown(slow.close);
    final begins = ReceivePort();
    // From before the worker is: whatever first needs the collector stands
    // this isolate, its own allocations or a message handed over.
    final stood = Stopwatch()..start();
    final read = _readOnAWorker(slow.path, begins.sendPort);
    await begins.first;
    // Into the OS: the worker says it begins just before the read.
    await Future<void>.delayed(const Duration(milliseconds: 300));

    // More than the young heap holds, many times over: each time it fills,
    // the collector asks every isolate to stand.
    var kept = <Uint8List>[];
    for (var round = 0; round < 40; round += 1) {
      kept = [for (var n = 0; n < 4096; n += 1) Uint8List(4096)];
    }
    stood.stop();
    slow.give();

    expect(kept, hasLength(4096));
    expect(
      stood.elapsed,
      lessThan(SlowFile.patience),
      reason: 'this isolate stood till the file answered the other one',
    );
    expect(await read, utf8.encode('late'));
  });
}

Future<List<int>> _readOnAWorker(String path, SendPort begins) =>
    Isolate.run(() {
      final file = AppFile.openSync(path);
      try {
        final into = Uint8List(4);
        begins.send(null);
        final read = file.readIntoSync(into);
        return Uint8List.sublistView(into, 0, read);
      } finally {
        file.closeSync();
      }
    });
