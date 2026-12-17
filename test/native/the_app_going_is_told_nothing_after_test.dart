// A NUMBER THE ENGINE TELLS AFTER THE APP WENT IS TOLD TO NO ONE — card
// a-closing-app-waits-out-the-kernels-it-compiles-ahead (관제 12-13 23:31,
// ③: 「재현 시험이 고친 뒤 초록, 고침을 끄면 다시 빨강」).
//
// 🔬A listener called once the isolate that made it has gone ends the
// process: 「Callback invoked after it has been deleted.」 (공통 12-13, SDK
// 3.13.3, an OS timer 300 ms after the isolate exited, 3 of 3). The app's
// isolate goes as it closes, and a kernel it had the engine compile tells
// it seconds after — so each platform's plugin passes 「the app goes」 to
// the engine's one door first (rust/src/told.rs), as the isolate here does.
//
// ⚠️Red is the test process ending, not a failed expect.
import 'dart:ffi';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/poll_until.dart';

typedef _Told = Void Function(Uint64, Bool);

/// Has the engine tell [number] to a listener of its own 300 ms on, then —
/// where [goes] — passes 「the app goes」 to the door and exits at once;
/// else stays till the number comes, and hands it to [said].
void _anApp((SendPort said, int number, bool goes) handed) {
  final (said, number, goes) = handed;
  final heard = NativeCallable<_Told>.listener((int told, bool _) {
    Isolate.exit(said, told);
  });
  if (!GpuEngine.debugToldAfter(heard.nativeFunction, number, millis: 300)) {
    Isolate.exit(said, 'no thread to tell from');
  }
  if (goes) {
    GpuEngine.theAppGoes();
    Isolate.exit(said, 'gone');
  }
}

Future<Object?> _ran(int number, {required bool goes}) async {
  final said = ReceivePort();
  await Isolate.spawn(_anApp, (said.sendPort, number, goes));
  final first = await patiently(said.first);
  said.close();
  return first;
}

void main() {
  test('an app that stays hears what the engine tells it', () async {
    expect(await _ran(11, goes: false), 11);
  });

  test('an app that went is told nothing after — the process stays', () async {
    expect(await _ran(12, goes: true), 'gone');
    // Past the 300 ms the number comes at: told to the gone isolate, the
    // VM would have ended this process here.
    await Future<void>.delayed(const Duration(milliseconds: 900));
    expect(await _ran(13, goes: false), 13, reason: 'the app after it');
  });
}
