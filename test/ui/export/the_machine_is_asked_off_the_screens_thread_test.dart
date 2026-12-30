import 'dart:async';

import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/os_video_codec.dart';

/// What the export window asks of the machine as it opens, and what the
/// machine takes its time to answer: whether ffmpeg is there (a program is
/// started to see — the user's app stood 1.18 s in it, 2026-12-26; card
/// the-export-window-starts-a-program-on-the-screens-thread) and whether
/// there is an H.265 encoder (a tenth of a second, the first time; card
/// the-export-window-asks-the-codecs-on-the-screens-thread). A worker asks
/// both, whatever the answer.
void main() {
  /// The corpus runs every worker's job here; the road production takes is
  /// the one under test.
  void workersRunApart() {
    final corpus = debugWorkersRunHere;
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = corpus);
  }

  Future<void> theNextAnswerOf(ExportFormatAvailability machine) {
    final answered = Completer<void>();
    void heard() {
      machine.removeListener(heard);
      answered.complete();
    }

    machine.addListener(heard);
    return answered.future;
  }

  test('ffmpeg is asked after without this isolate starting it', () async {
    workersRunApart();
    final asked = ExportFormatAvailability.debugAskedHere;

    final machine = ExportFormatAvailability(encoderResolver: () => null);
    addTearDown(machine.dispose);
    await theNextAnswerOf(machine);

    expect(
      machine.videoAnswer(ExportVideoContainer.mov, ExportVideoCodec.prores422),
      isNotNull,
    );
    expect(ExportFormatAvailability.debugAskedHere, asked);
  });

  test('an H.265 encoder is looked for without this isolate waiting: till it '
      'is known the pair is neither on nor off, and H.264 is on at '
      'once', () async {
    final encoder = osVideoEncoderOrSkip();
    if (encoder == null) {
      return;
    }
    workersRunApart();
    final asked = ExportFormatAvailability.debugAskedHere;
    final ffmpeg = Completer<bool>();
    final machine = ExportFormatAvailability(
      encoderResolver: () => encoder,
      ffmpegCheck: () => ffmpeg.future,
    );
    addTearDown(machine.dispose);
    const mp4 = ExportVideoContainer.mp4;
    const h265 = ExportVideoCodec.h265;

    expect(machine.videoAnswer(mp4, ExportVideoCodec.h264), isTrue);
    expect(machine.videoAnswer(mp4, h265), isNull);
    expect(
      machine.videoBlockedReason(mp4, h265),
      AppText.strings.exCheckingEncoders,
    );

    await theNextAnswerOf(machine);
    expect(ExportFormatAvailability.debugAskedHere, asked);
    final has = encoder.probe(container: 0, codec: 1);
    expect(
      machine.videoAnswer(mp4, h265),
      has ? isTrue : isNull,
      reason: 'where the OS has none, ffmpeg may still say yes',
    );

    ffmpeg.complete(false);
    await pumpEventQueue();
    expect(machine.videoAnswer(mp4, h265), has);
    expect(
      machine.videoBlockedReason(mp4, h265),
      has ? isNull : AppText.strings.exNeedsFfmpeg,
    );
  });

  test('a window shut before the machine has answered hears nothing of '
      'it', () async {
    final encoder = osVideoEncoderOrSkip();
    if (encoder == null) {
      return;
    }
    var heard = 0;
    ExportFormatAvailability(
        encoderResolver: () => encoder,
        ffmpegCheck: () async => true,
      )
      ..addListener(() => heard += 1)
      ..dispose();
    await pumpEventQueue();
    expect(heard, 0);
  });
}
