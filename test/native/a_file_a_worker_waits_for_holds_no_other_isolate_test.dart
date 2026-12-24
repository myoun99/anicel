import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:anicel/src/native/app_file.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/temp_dir.dart';

/// 🗣️Card the-app-halts-for-two-seconds-just-after-the-pen-is-down (유저
/// 2026-12-24 「펜다운하고 0.1초쯤 시점에서? 앱이 자주 멈칫해서 2초뒤쯤
/// 돌아오는데」): a worker waited for a file, the collector waited for the
/// worker, and the isolate the app is drawn on for the collector.
///
/// A file that gives nothing till it is told to is what a slow disk is
/// made of here: a pipe whose other end is another program's.
void main() {
  test('an isolate collects while a worker waits for a file', () async {
    final slow = await _SlowFile.made();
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
      lessThan(_patience),
      reason: 'this isolate stood till the file answered the other one',
    );
    expect(await read, utf8.encode('late'));
  });
}

/// How long [_SlowFile] gives nothing where nobody tells it to: an isolate
/// that stands for the read could never tell it.
const Duration _patience = Duration(seconds: 15);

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

final class _SlowFile {
  _SlowFile._(this._room, this.path, this._other);

  static Future<_SlowFile> made() async {
    final room = Directory.systemTemp.createTempSync('anicel-slow-');
    final told = _toldIn(room);
    // Looks for the word twenty times a second.
    final looks = (_patience.inSeconds + 5) * 20;
    final name = room.path.split(Platform.pathSeparator).last;
    final path = Platform.isWindows
        ? '\\\\.\\pipe\\$name'
        : '${room.path}/pipe';
    final other = Platform.isWindows
        ? await Process.start('powershell', [
            '-NoProfile',
            '-NonInteractive',
            '-Command',
            '''
\$pipe = New-Object System.IO.Pipes.NamedPipeServerStream('$name')
'made'
\$pipe.WaitForConnection()
for (\$n = 0; \$n -lt $looks -and !(Test-Path -LiteralPath '$told'); \$n++) {
  Start-Sleep -Milliseconds 50
}
\$pipe.Write([Text.Encoding]::ASCII.GetBytes('late'), 0, 4)
\$pipe.WaitForPipeDrain()
''',
          ])
        : await Process.start('sh', [
            '-c',
            '''
mkfifo '$path' && echo made && exec 3>'$path'
n=0
while [ \$n -lt $looks ] && [ ! -e '$told' ]; do sleep 0.05; n=\$((n + 1)); done
printf late >&3
''',
          ]);
    await other.stdout.first;
    return _SlowFile._(room, path, other);
  }

  final Directory _room;
  final String path;
  final Process _other;

  static String _toldIn(Directory room) =>
      '${room.path}${Platform.pathSeparator}told';

  /// Has it answer who reads it now.
  void give() => File(_toldIn(_room)).createSync();

  Future<void> close() async {
    _other.kill();
    await _other.exitCode;
    deleteTempQuietly(_room);
  }
}
