import 'dart:ffi';
import 'dart:io' show Platform;

import 'package:anicel/src/native/windows_input_waits.dart';
import 'package:flutter_test/flutter_test.dart';

/// `windowsInputWaits` asks Windows of INPUT alone: a message posted to the
/// thread — which is what the engine wakes itself with, every turn of a walk
/// — is none, or a walk would give each of its turns a length
/// (`theScreensTurn`).
void main() {
  test('no input waits here — nor does a message posted to this thread '
      'make any', () {
    expect(windowsInputWaits(), isFalse);
    expect(windowsKeyOrButtonWaits(), isFalse);
    if (!Platform.isWindows) {
      return;
    }
    final user32 = DynamicLibrary.open('user32.dll');
    final post = user32
        .lookupFunction<
          Int32 Function(Uint32, Uint32, IntPtr, IntPtr),
          int Function(int, int, int, int)
        >('PostThreadMessageW');
    final threadId = DynamicLibrary.open('kernel32.dll')
        .lookupFunction<Uint32 Function(), int Function()>(
          'GetCurrentThreadId',
        );
    // `GetQueueStatus(QS_POSTMESSAGE)`: what the queue holds of those.
    final status = user32
        .lookupFunction<Uint32 Function(Uint32), int Function(int)>(
          'GetQueueStatus',
        );
    const postedMessage = 0x0008;
    post(threadId(), 0, 0, 0);
    expect(
      (status(postedMessage) >> 16) & postedMessage,
      isNonZero,
      reason: 'premise: the message waits',
    );
    expect(windowsInputWaits(), isFalse);
    expect(windowsKeyOrButtonWaits(), isFalse);
  });
}
