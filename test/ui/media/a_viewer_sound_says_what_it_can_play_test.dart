import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/qa_audio_device.dart';
import 'package:anicel/src/services/audio/audio_conform_pipeline.dart';
import 'package:anicel/src/services/audio/conform_pcm_stream.dart';
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/ui/audio/audio_conform_store.dart';
import 'package:anicel/src/ui/media/viewer_sound.dart';
import 'package:anicel/src/ui/playback/audio_windowed_upload.dart';

import '../../helpers/poll_until.dart';
import '../../helpers/temp_dir.dart';

/// playback-waits-for-its-sound (유저 2026-10-16, se-fallback-opens-the-
/// original-path-Q2: 「소리가 준비될 때까지 기다린다」 · 「재생못하거나 하는
/// 상황에선 제대로 메시지라던가 뭔가 표시」): what the media viewer's sound
/// answers a press — on the output, on its way (and the run waits for it,
/// `MediaRun`), or never (and the run goes on without it). ↩️A sound not
/// ready stood down silently, and a sound alone did not play at all.
void main() {

  late Directory directory;

  setUp(() async {
    QaAudioDevice.debugResetForTests();
    directory = await Directory.systemTemp.createTemp('qa-viewer-answers');
  });

  tearDown(() {
    try {
      QaAudioDevice.instance?.close();
    } on Object {
      // A device that never opened is fine to "close".
    }
    QaAudioDevice.debugResetForTests();
    deleteTempQuietly(directory);
  });

  test('🚨a sound whose conform is under way is on its way — and once it '
      'lands as one that will never play, it is refused', () async {
    final conform = Completer<ConformResult>();
    final store = AudioConformStore(
      resolveConformPath: (_) => null,
      runner: (request) => conform.future,
      log: (_) {},
    );
    addTearDown(store.dispose);
    final sound = ViewerSound(
      conformStore: store,
      resolveDevice: () => QaAudioDevice.instance,
    );

    expect(sound.play('voice.wav'), isA<OutputComing>());
    expect(sound.isCarrying, isFalse);

    conform.complete(
      const ConformResult(
        outcome: ConformOutcome.undecodable,
        error: 'fixture',
      ),
    );
    await pumpEventQueue();
    expect(sound.play('voice.wav'), isA<OutputRefused>());
    expect(sound.isCarrying, isFalse);
  });

  test('🚨a sound whose output stands is carried no more, and one whose '
      'output went away says so', () async {
    final device = QaAudioDevice.instance!
      ..debugNullHeadset(connected: true, still: true);
    addTearDown(() => device.debugNullHeadset(connected: false));
    const headset = QaAudioDevice.debugNullHeadsetName;
    device.open(useNullBackend: true, deviceName: headset);
    final store = AudioConformStore(
      resolveConformPath: (_) => null,
      runner: (request) async => ConformResult(
        outcome: ConformOutcome.built,
        samples: Float32List(48000)..fillRange(0, 48000, 0.05),
        channels: 1,
        sampleRate: 48000,
        frames: 48000,
      ),
      log: (_) {},
    );
    addTearDown(store.dispose);
    store.resultFor('voice.wav');
    await pumpEventQueue();
    final sound = ViewerSound(
      conformStore: store,
      resolveDevice: () => QaAudioDevice.instance,
      resolveOutputDeviceName: () => headset,
    );
    addTearDown(sound.stop);

    expect(sound.lostItsOutput, isFalse, reason: 'it plays on none');
    expect(sound.play('voice.wav'), isA<OutputArmed>());
    expect(sound.heardAt()?.seconds, 0);
    expect(sound.lostItsOutput, isFalse);
    expect(
      await pollUntil(() => sound.heardAt() == null),
      isTrue,
      reason: 'a run that follows it is held by nothing',
    );
    expect(sound.isCarrying, isFalse);
    await pollUntil(() => !device.isOpening);

    expect(sound.play('voice.wav'), isA<OutputArmed>());
    device.close();
    expect(sound.lostItsOutput, isTrue);
  });

  test('🚨a sound whose stream will not open is refused — not carried as '
      'silence', () async {
    const rate = 8000;
    const frames = rate * (conformStreamingThresholdSeconds + 1);
    final device = QaAudioDevice.instance!;
    expect(
      device.open(sampleRate: rate, channels: 2, useNullBackend: true),
      rate,
    );
    final conformPath = '${directory.path}/broken.wav.wav';
    File(conformPath).writeAsBytesSync(const [1, 2, 3, 4]);
    final store = AudioConformStore(
      resolveConformPath: (_) => conformPath,
      projectSampleRate: rate,
      runner: (request) async => ConformResult(
        outcome: ConformOutcome.built,
        conformBytes: mediaAppFileSource(conformPath),
        channels: 1,
        sampleRate: rate,
        frames: frames,
      ),
      log: (_) {},
    );
    addTearDown(store.dispose);
    store.resultFor('broken.wav');
    await pumpEventQueue();
    expect(store.isStreaming('broken.wav'), isTrue, reason: 'fixture');
    final sound = ViewerSound(
      conformStore: store,
      resolveDevice: () => QaAudioDevice.instance,
    );
    addTearDown(sound.stop);

    expect(sound.play('broken.wav'), isA<OutputRefused>());
    expect(sound.isCarrying, isFalse);
  });
}
