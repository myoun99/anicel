import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused;
import 'package:anicel/src/ui/widgets/empty_state_text.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/services/audio/audio_conform_pipeline.dart';
import 'package:anicel/src/services/audio/audio_peaks_extractor.dart';
import 'package:anicel/src/ui/audio/audio_conform_store.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/media/audio_viewer_document.dart';
import 'package:anicel/src/ui/media/media_viewer_tab_host.dart';
import 'package:anicel/src/ui/media/sound_face.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

/// 🚨★★★**A SOUND HAS A PICTURE AND IT IS ITS WAVEFORM.**
///
/// 유저 2026-09-08: 「뷰어 소리 내는 범위는 싹 다야. **오디오파일도
/// 열려야하고.** 미디어풀에 들어가는건 전부. **통일적으로.** 오디오는 그래서
/// 파형을 보이게한다던가. **비디오 프로그램이랑 비슷한느낌으로**」.
///
/// The viewer used to answer 「이 종류의 미디어는 아직 표시할 수 없습니다」 for
/// every audio asset and stop there.
void main() {
  /// A two-second conform: 80 buckets a second is the store's own rate.
  AudioPeaks peaksOfSeconds(double seconds) => AudioPeaks(
    bucketsPerSecond: 80,
    peaks: Float32List.fromList([
      for (var bucket = 0; bucket < (80 * seconds).round(); bucket += 1)
        // A shape rather than a flat line, so a band that painted nothing
        // cannot be told apart from one that painted silence.
        if (bucket.isEven) 0.9 else 0.2,
    ]),
  );

  group('the document', () {
    setUpAll(openAppGpuEngine);

    test('its page is as wide as the sound is long', () {
      final short = AudioViewerDocument(
        peaks: peaksOfSeconds(2),
      );
      final long = AudioViewerDocument(
        peaks: peaksOfSeconds(4),
      );

      expect(short.pageCount, 1);
      expect(
        long.pageSize(0).width,
        closeTo(short.pageSize(0).width * 2, 0.01),
        reason: 'twice the sound is twice the page — the duration is the '
            'only thing that decides the width',
      );
      expect(long.pageSize(0).height, short.pageSize(0).height);
    });

    test('it is drawn at the size asked, as a PDF\'s page is: zoomed in, it '
        'is asked sharper', () {
      expect(
        AudioViewerDocument(
          peaks: peaksOfSeconds(2),
        ).drawnAtAnySize,
        isTrue,
      );
    });

    test('⛔the pages do not turn by themselves — a waveform is not a movie', () {
      expect(
        AudioViewerDocument(
          peaks: peaksOfSeconds(2),
        ).framesPerSecond,
        isNull,
      );
    });

    test('its page stands a pixel tall, so a Fit takes its LENGTH — the '
        'whole file across the face\'s lower row', () {
      final short = AudioViewerDocument(peaks: peaksOfSeconds(0.5));

      expect(short.pageSize(0), const Size(50, 1));
    });

    test('an empty conform is still a page the panel can lay out', () {
      final empty = AudioViewerDocument(
        peaks: AudioPeaks(bucketsPerSecond: 80, peaks: Float32List(0)),
      );

      expect(empty.pageSize(0).width, greaterThan(0));
      expect(empty.pageSize(0).height, greaterThan(0));
    });

    /// ⚠️A plain `test`, not `testWidgets`: `Picture.toImage` never
    /// completes inside the widget tester's fake-async zone (measured — it
    /// hung the whole file), and the band's own tests already know this.
    test('it renders at exactly the pixels it was asked for, and paints '
        'the band across all of them', () async {
      final document = AudioViewerDocument(
        peaks: peaksOfSeconds(2),
      );

      final image = await document.renderPage(0, width: 240, height: 64);
      addTearDown(image.dispose);

      expect(image.width, 240);
      expect(image.height, 64);
      final bytes = await image.toByteData();
      final drawn = bytes!.buffer.asUint8List().any((byte) => byte != 0);
      expect(
        drawn,
        isTrue,
        reason: 'an all-transparent page would mean the band never landed — '
            'the page IS the waveform, so nothing drawn is nothing shown',
      );
      // The whole file across the width: every bucket holds a peak, so the
      // band crosses the middle row from the first column to where the
      // last bucket stands — the envelope runs through the buckets' peaks,
      // and the last of 160 stands 159 ÷ 80 s in, 238.5 px of the 240.
      int alphaAt(int x) => bytes.getUint8((32 * 240 + x) * 4 + 3);
      expect(
        [alphaAt(0), alphaAt(120), alphaAt(237)].every((alpha) => alpha > 0),
        isTrue,
        reason: 'the band stopped short of the page',
      );
    });

    // 🚨A flush waits for no turn of the engine's thread (card a-grid-
    // screen-present-blocks-the-ui-thread; 브러시/렌더링 2026-12-08 19:02
    // ⓒ): a page read of a flush that drew nothing is a blank one.
    test('a page its flush drew nothing of is refused, not shown', () async {
      final batch = (await appGpuGridKernels.ready).batch;
      final refused = batch.picture(1, 1)!;
      addTearDown(refused.free);
      batch.draw(refused, Int32List.fromList([99]));

      await expectLater(
        AudioViewerDocument(
          peaks: peaksOfSeconds(2),
        ).renderPage(0, width: 240, height: 64),
        throwsA(
          isA<GpuRefused>().having(
            (refused) => refused.message,
            'why',
            contains('drew nothing'),
          ),
        ),
      );
      await expectLater(appGpuEngine.done(), throwsA(isA<GpuRefused>()));
    });
  });

  group('the viewer', () {
    late MediaViewerSlot slot;
    EditorSessionManager? session;

    setUp(() => slot = MediaViewerSlot());

    tearDown(() {
      slot.dispose();
      session?.dispose();
    });

    /// A session whose conform store answers with [result] for anything.
    Future<void> pumpViewer(
      WidgetTester tester, {
      required ConformResult result,
    }) async {
      session = EditorSessionManager(
        initialProject: createDefaultProject(),
        audioConformStore: AudioConformStore(
          resolveConformPath: (_) => null,
          runner: (request) async => result,
          log: (_) {},
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaViewerTabHost(
              viewerId: 'media-viewer',
              session: session!,
              request: slot.request,
              position: slot.position,
            ),
          ),
        ),
      );
      slot.request.value = const MediaViewerRequest(
        path: 'C:/work/line.wav',
        kind: MediaAssetKind.audio,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a readable sound stands as its face, and says nothing', (
      tester,
    ) async {
      await pumpViewer(
        tester,
        result: ConformResult(
          outcome: ConformOutcome.built,
          peaks: peaksOfSeconds(2),
          samples: Float32List(2 * 48000),
          channels: 1,
          sampleRate: 48000,
          frames: 2 * 48000,
        ),
      );

      expect(
        find.byKey(const ValueKey<String>('media-viewer-face')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('media-viewer-page')),
        findsNothing,
        reason: '🪦F-71: the sound was a page, rasterised onto paper',
      );
      expect(
        find.byKey(const ValueKey<String>('media-viewer-message')),
        findsNothing,
        reason: '🪦the viewer used to answer 「표시할 수 없습니다」 here',
      );
    });

    /// 🚨★★★**A WAVEFORM TURNS NO PAGES, AND STILL PLAYS.** 유저
    /// 2026-09-08: 「뷰어 소리 내는 범위는 싹 다야 … 비디오 프로그램이랑
    /// 비슷한느낌으로」. The button used to ask only whether the document
    /// advances by itself, which a sound never does.
    testWidgets('a sound gets the play button, and a playhead standing at '
        'the start — the face\'s, whose line stands while it does', (
      tester,
    ) async {
      await pumpViewer(
        tester,
        result: ConformResult(
          outcome: ConformOutcome.built,
          peaks: peaksOfSeconds(2),
          samples: Float32List(2 * 48000),
          channels: 1,
          sampleRate: 48000,
          frames: 2 * 48000,
        ),
      );

      expect(
        find.byKey(const ValueKey<String>('media-viewer-transport-play')),
        findsOneWidget,
      );
      expect(
        tester
            .widget<SoundFace>(find.byType(SoundFace))
            .currentFrame,
        0,
        reason: '⛔not only while it plays — a line that appears on the '
            'first press is UI popping into existence, and where the head '
            'STANDS is what says where a second press resumes from',
      );
    });

    /// 🚨★★★**A STAND-DOWN MUST NOT LIE TO THE GATE.** There is no audio
    /// device under `flutter_tester`, so this is the path the test machine
    /// always takes — and it is the one that matters: a viewer that
    /// started a timer anyway would answer 「재생 중」 to
    /// `PlaybackActuationGate` with nothing coming out, and the gate would
    /// then eat the user's next press on behalf of silence.
    testWidgets('with no sound coming out, pressing play starts NOTHING', (
      tester,
    ) async {
      await pumpViewer(
        tester,
        result: ConformResult(
          outcome: ConformOutcome.built,
          peaks: peaksOfSeconds(2),
          samples: Float32List(2 * 48000),
          channels: 1,
          sampleRate: 48000,
          frames: 2 * 48000,
        ),
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('media-viewer-transport-play')),
      );
      await tester.pump();

      expect(
        session!.playbackRig.transports.value,
        isFalse,
        reason: 'the app is not playing, because nothing is',
      );
      // And no timer is left behind for the teardown to trip over.
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('a sound this build cannot read says SO — and not the '
        'generic 「this kind cannot be shown」', (tester) async {
      await pumpViewer(
        tester,
        result: const ConformResult(
          outcome: ConformOutcome.undecodable,
          error: 'no decoder',
        ),
      );

      final strings = AppText.strings;
      expect(
        tester
            .widget<EmptyStateText>(
              find.byKey(const ValueKey<String>('media-viewer-message')),
            )
            .text,
        strings.mediaViewerNoAudioDecoder,
        reason: 'audio has a picture now, so an absence here is a conform '
            'that could not be built — the same shape the video arm has',
      );
    });
  });
}
