import 'dart:async';

import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:flutter_test/flutter_test.dart';

/// Card the-export-window-starts-a-program-on-the-screens-thread: the
/// export window asks whether ffmpeg is on this machine by starting it, and
/// a program is started by the thread that asks — the user's app stood
/// 1.18 s in it (2026-12-26). A worker starts it, whether it is there or
/// not.
void main() {
  test('ffmpeg is asked after without this isolate starting it', () async {
    final corpus = debugWorkersRunHere;
    // The corpus runs every worker's job here; the road production takes is
    // the one under test.
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = corpus);
    final started = ExportFormatAvailability.debugStartedHere;

    final machine = ExportFormatAvailability(encoderResolver: () => null);
    addTearDown(machine.dispose);
    final answered = Completer<void>();
    machine.addListener(answered.complete);
    await answered.future;

    expect(machine.ffmpegKnown, isTrue);
    expect(ExportFormatAvailability.debugStartedHere, started);
  });
}
