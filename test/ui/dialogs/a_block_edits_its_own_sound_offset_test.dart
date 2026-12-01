import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui show PictureRecorder;

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_frame_count_settings.dart';
import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/services/audio/audio_peaks_extractor.dart';
import 'package:anicel/src/services/audio/wav16_header.dart';
import 'package:anicel/src/ui/audio/audio_slide.dart';
import 'package:anicel/src/ui/dialogs/se_instance_dialog.dart';
import 'package:anicel/src/ui/dialogs/se_offset_strip.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/instance_editor_commands.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_screen.dart'
    show TimelineGridScreenTile;
import 'package:anicel/src/ui/timeline/timeline_se_row_visual.dart'
    show SePaperSpan;
import 'package:anicel/src/ui/widgets/field_slider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/temp_dir.dart';
import '../../helpers/tiles_laid.dart';

/// A placed sound's start offset is the BLOCK's — edited in the block's
/// own edit window, where the waveform slides as it is dragged.
///
/// 🗣️유저 2026-09-27: 「오디오 배치된거 시작 오프셋 움직이는거 드래그중
/// 라이브로 파형움직이게 가볍게하고, 이거 블록별로 오프셋이 맞지않나?
/// 그래서 블록 편집창에서 하는게 맞을듯」.
void main() {
  const rate = ProjectFrameRate.fps24;
  // Two seconds of waveform: 48 frames at 24 fps.
  final peaks = AudioPeaks(bucketsPerSecond: 80, peaks: Float32List(160));

  group('the slide law', () {
    test('dragging toward the block\'s start plays a LATER part of the '
        'file; the offset stays inside the file', () {
      int slid(int base, double pixels) => slidAudioOffset(
        base: base,
        dragPixels: pixels,
        pixelsPerFrame: 10,
        fileFrames: 48,
      );
      expect(slid(5, -30), 8);
      expect(slid(5, 30), 2);
      expect(slid(5, 200), 0, reason: 'never before the file starts');
      expect(slid(5, -1000), 47, reason: 'never past its last frame');
    });
  });

  group('the strip', () {
    Future<List<int>> pumpStrip(
      WidgetTester tester, {
      int offsetFrames = 2,
      AudioPeaks? withPeaks,
    }) async {
      final heard = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 400,
                child: SeOffsetStrip(
                  offsetFrames: offsetFrames,
                  blockFrames: 12,
                  frameRate: rate,
                  peaks: withPeaks,
                  onChanged: heard.add,
                ),
              ),
            ),
          ),
        ),
      );
      return heard;
    }

    /// What the strip reads its offset as.
    String? offsetRead(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const ValueKey<String>('se-offset-value')))
        .data;

    SeOffsetBandsPainter plays(WidgetTester tester) =>
        tester
                .widget<CustomPaint>(
                  find.byKey(const ValueKey<String>('se-offset-bands')),
                )
                .painter!
            as SeOffsetBandsPainter;

    testWidgets('🎯the waveform slides WHILE the finger moves, and the window '
        'hears the offset only when it lets go — nothing else is written '
        'on the way', (tester) async {
      final heard = await pumpStrip(tester, withPeaks: peaks);
      // Twelve frames in four fifths of 400px, capped at the timeline's
      // 24px cell: 24px a frame.
      const pixelsPerFrame = 24.0;
      expect(plays(tester).leadingFrames, 2, reason: 'CONTROL');

      final finger = await tester.startGesture(
        tester.getCenter(find.byType(SeOffsetStrip)),
      );
      await finger.moveBy(const Offset(-3 * pixelsPerFrame, 0));
      await tester.pump();

      expect(plays(tester).leadingFrames, 5, reason: 'live, mid-drag');
      expect(offsetRead(tester), '5');
      expect(heard, isEmpty, reason: 'nothing leaves the strip mid-drag');

      await finger.up();
      await tester.pump();
      expect(heard, [5]);
    });

    testWidgets('a sound whose waveform is not known yet shows its offset '
        'and cannot be dragged', (tester) async {
      final heard = await pumpStrip(tester, offsetFrames: 4);

      await tester.drag(find.byType(SeOffsetStrip), const Offset(-100, 0));
      await tester.pump();

      expect(offsetRead(tester), '4');
      expect(heard, isEmpty);
    });

    // 🗣️R27 #3 (유저): 「프레임이라고 해서 뒤에 f붙이지마. 그냥 숫자만」 —
    // and in a window a length reads the way its counts are given there
    // (I-24-open-entry): its seconds and its koma when they are.
    testWidgets('the offset reads as the bare count, or as seconds+koma when '
        'the window\'s counts are given that way', (tester) async {
      addTearDown(
        () => AppFrameCountSettings.settings.value =
            const AppFrameCountSettings(),
      );
      await pumpStrip(tester, offsetFrames: 30);
      expect(offsetRead(tester), '30');

      AppFrameCountSettings.settings.value = const AppFrameCountSettings(
        lastEntry: FrameCountEntry.secondsPlusFrames,
      );
      await tester.pump();
      expect(offsetRead(tester), '1+6');
    });

    /// 🗣️the-waveform-is-drawn-on-the-cpu-beside-its-kernel ③ (가) (관제
    /// 2026-11-15 09:21): the strip's bands are the timeline's own wave,
    /// baked on the engine and laid on the grid's screen over its paper.
    group('on the engine', () {
      setUpAll(() async {
        await openAppGpuEngine();
        await appGpuGridKernels.ready;
      });

      final loud = AudioPeaks(
        bucketsPerSecond: 80,
        peaks: Float32List.fromList(List.filled(160, 0.8)),
      );

      final bands = find.byKey(const ValueKey<String>('se-offset-bands'));

      /// The one tile the strip's bands lay, painted through a slot of
      /// their own as a screen would paint them.
      TimelineGridScreenTile laid(WidgetTester tester) {
        final recorder = ui.PictureRecorder();
        final tile = rowSlot()
            .paintThrough(
              () => tester
                  .widget<CustomPaint>(bands)
                  .painter!
                  .paint(Canvas(recorder), tester.getSize(bands)),
            )
            .single;
        recorder.endRecording().dispose();
        return tile;
      }

      testWidgets('both bands are baked into one picture laid across the '
          'strip — the block\'s ink over the faint where it plays', (
        tester,
      ) async {
        await pumpStrip(tester, withPeaks: loud);
        final size = tester.getSize(bands);
        final tile = laid(tester);

        expect(tile.onto, Offset.zero & size);
        final width = tile.from.width.toInt();
        final ratio = width / size.width;
        final bytes = tile.picture.picture.read();
        int alphaAt(double x) =>
            bytes[((20 * ratio).round() * width + (x * ratio).round()) * 4 +
                3];
        // Twelve frames at 24px: the block plays the first 288.
        final cutOff = alphaAt(300);
        expect(cutOff, isPositive, reason: 'what the block cuts off');
        expect(
          alphaAt(100),
          greaterThan(cutOff),
          reason: 'the block\'s ink over the faint',
        );
      });

      testWidgets('a strip that goes lets go of what its bands keep', (
        tester,
      ) async {
        await pumpStrip(tester, withPeaks: loud);
        final tile = laid(tester);
        expect(tile.picture.debugHolds, 2, reason: '⛔전제: the band, the slot');

        await tester.pumpWidget(const SizedBox());

        expect(tile.picture.debugHolds, 1, reason: 'the slot\'s alone');
      });
    });
  });

  group('the window', () {
    SeInstanceAudioLink link(
      int token, {
      int offsetFrames = 0,
      double gain = 1.0,
    }) => (
      label: 'take-$token.wav',
      token: token,
      offsetFrames: offsetFrames,
      gain: gain,
      blockFrames: 12,
      frameRate: rate,
      peaks: peaks,
    );

    Future<ValueNotifier<SeInstanceDialogResult?>> open(
      WidgetTester tester,
      List<SeInstanceAudioLink> links,
    ) async {
      final result = ValueNotifier<SeInstanceDialogResult?>(null);
      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => result.value =
                    await showDialog<SeInstanceDialogResult>(
                      context: context,
                      builder: (_) => SeInstanceDialog(linkedAudio: links),
                    ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      return result;
    }

    Future<void> slide(WidgetTester tester, int token, int frames) async {
      final strip = find.byKey(ValueKey<String>('se-offset-strip-$token'));
      final width = tester.getSize(strip).width;
      final pixelsPerFrame = (width * 0.8 / 12).clamp(0, 24).toDouble();
      await tester.drag(strip, Offset(-frames * pixelsPerFrame, 0));
      await tester.pumpAndSettle();
    }

    testWidgets('🎯every linked sound has its offset strip, and OK hands '
        'back the offsets moved — of the sounds that stay', (tester) async {
      final result = await open(tester, [link(0), link(1, offsetFrames: 2)]);

      await slide(tester, 1, 4);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('se-offset-strip-1')),
          matching: find.text('6'),
        ),
        findsOneWidget,
        reason: 'the strip keeps what it was moved to until OK',
      );
      await slide(tester, 0, 3);
      await tester.tap(find.byKey(const ValueKey<String>('se-unlink-audio-0')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('instance-edit-ok-button')),
      );
      await tester.pumpAndSettle();

      expect(result.value?.audioOffsets, {1: 6});
      expect(result.value?.unlinkedAudioTokens, {0});
    });

    // 🗣️I-140 (유저): 「블록마다의 게인(한 값)은 남겨 블록 편집창에」.
    testWidgets('every linked sound has its gain beside its strip, from its '
        'own; OK hands back the gains moved — of the sounds that stay', (
      tester,
    ) async {
      final result = await open(tester, [link(0), link(1, gain: 0.5)]);
      FieldSlider gainOf(int token) => tester.widget<FieldSlider>(
        find.byKey(ValueKey<String>('se-gain-$token')),
      );
      expect([gainOf(0).value, gainOf(1).value], [1.0, 0.5]);

      gainOf(1).onChanged!(1.5);
      gainOf(0).onChanged!(0.25);
      await tester.pumpAndSettle();
      expect(gainOf(1).value, 1.5, reason: 'held until OK');
      await tester.tap(find.byKey(const ValueKey<String>('se-unlink-audio-0')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('instance-edit-ok-button')),
      );
      await tester.pumpAndSettle();

      expect(result.value?.audioGains, {1: 1.5});
    });

    testWidgets('Cancel keeps every offset as it was', (tester) async {
      final result = await open(tester, [link(0)]);

      await slide(tester, 0, 3);
      await tester.tap(
        find.byKey(const ValueKey<String>('instance-edit-cancel-button')),
      );
      await tester.pumpAndSettle();

      expect(result.value, isNull);
    });
  });

  group('the host — both doors', () {
    late Directory folder;

    setUp(() {
      folder = Directory.systemTemp.createTempSync('anicel-se-offset');
    });
    tearDown(() => deleteTempQuietly(folder));

    /// A two-second mono take on disk.
    String take(String name) {
      final path = '${folder.path.replaceAll(r'\', '/')}/$name';
      File(path).writeAsBytesSync(
        wav16Bytes(Int16List(96000), sampleRate: 48000, channels: 1),
      );
      return path;
    }

    /// A session standing on a 12-frame S block at frame 0 that carries
    /// [sounds], each conformed so its strip can be dragged.
    Future<EditorSessionManager> standingOnSounds(
      WidgetTester tester,
      List<({String path, int offsetFrames})> sounds, {
      int fps = 24,
    }) async {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      s.projectSettings.setProjectFps(fps);
      final row = s.activeTrack.seLayers.first.id;
      s.selectLayer(row);
      s.selectFrameIndex(0);
      s.seEntries.createSeEntryAtCurrentFrame(name: '', lengthFrames: 12);
      final entry = s.selectedFrame!;
      s.cutCommandCoordinator.updateLayerAudioClips(
        cutId: s.activeCutId,
        layerId: row,
        audioClips: [
          for (final sound in sounds)
            AudioClip(
              filePath: sound.path,
              frameId: entry.id,
              offsetFrames: sound.offsetFrames,
            ),
        ],
      );
      await tester.runAsync(() async {
        for (final sound in sounds) {
          await s.audioConformStore.ensureFor(sound.path);
        }
      });
      expect(
        s.voiceRecording.audioPeaksForDisplay(sounds.last.path),
        isNotNull,
        reason: 'CONTROL: the strip can be dragged',
      );
      return s;
    }

    Future<BuildContext> contextFrom(WidgetTester tester) async {
      late BuildContext context;
      await tester.binding.setSurfaceSize(const Size(900, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (c) {
                context = c;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      return context;
    }

    /// Drags the strip of [token] by [frames] toward the block's start, and
    /// answers the block's window as the strip drew it, in frames.
    Future<double> slide(WidgetTester tester, int token, int frames) async {
      final strip = find.byKey(ValueKey<String>('se-offset-strip-$token'));
      final width = tester.getSize(strip).width;
      final pixelsPerFrame = (width * 0.8 / 12).clamp(0, 24).toDouble();
      final window = tester
          .getSize(find.descendant(of: strip, matching: find.byType(SePaperSpan)))
          .width;
      await tester.drag(strip, Offset(-frames * pixelsPerFrame, 0));
      await tester.pumpAndSettle();
      return window / pixelsPerFrame;
    }

    Future<void> pressOk(WidgetTester tester) async {
      await tester.tap(
        find.byKey(const ValueKey<String>('instance-edit-ok-button')),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('🚨the STORYBOARD door: the strip starts at the sound\'s own '
        'offset, in its block\'s window — and OK moves the sound it names '
        'even when a sound before it is taken off in the same sitting (the '
        'offsets land before the unlink shifts the indexes)', (tester) async {
      final first = take('first.wav');
      final second = take('second.wav');
      final s = await standingOnSounds(tester, [
        (path: first, offsetFrames: 0),
        (path: second, offsetFrames: 3),
      ]);
      final context = await contextFrom(tester);

      final editing = editSeEntryInstance(
        context,
        s,
        layerId: s.activeTrack.seLayers.first.id,
        globalFrame: 0,
      );
      await tester.pumpAndSettle();
      final window = await slide(tester, 1, 4);
      await tester.tap(find.byKey(const ValueKey<String>('se-unlink-audio-0')));
      await tester.pumpAndSettle();
      await pressOk(tester);
      await editing;

      expect(window, 12, reason: 'the block\'s own twelve frames');
      final clips = s.activeTrack.seLayers.first.audioClips;
      expect(clips.map((clip) => clip.filePath), [second]);
      expect(clips.single.offsetFrames, 7, reason: 'from its own 3, by 4');
    });

    testWidgets('🚨the gain set in the window lands on the sound it names, '
        'even when a sound before it is taken off in the same sitting', (
      tester,
    ) async {
      final first = take('first.wav');
      final second = take('second.wav');
      final s = await standingOnSounds(tester, [
        (path: first, offsetFrames: 0),
        (path: second, offsetFrames: 0),
      ]);
      final context = await contextFrom(tester);

      final editing = editSeEntryInstance(
        context,
        s,
        layerId: s.activeTrack.seLayers.first.id,
        globalFrame: 0,
      );
      await tester.pumpAndSettle();
      tester
          .widget<FieldSlider>(find.byKey(const ValueKey<String>('se-gain-1')))
          .onChanged!(0.25);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('se-unlink-audio-0')));
      await tester.pumpAndSettle();
      await pressOk(tester);
      await editing;

      final clips = s.activeTrack.seLayers.first.audioClips;
      expect(clips.map((clip) => clip.filePath), [second]);
      expect(clips.single.gain, 0.25);
    });

    testWidgets('🎯the TIMELINE door: the same strip in the block the '
        'playhead stands in — and the offset stops at the file\'s last frame '
        'at the PROJECT\'s rate', (tester) async {
      final only = take('only.wav');
      final s = await standingOnSounds(tester, [
        (path: only, offsetFrames: 0),
      ], fps: 30);
      final context = await contextFrom(tester);

      final editing = activateCellEditor(
        context,
        s,
        layerId: s.activeTrack.seLayers.first.id,
        frameIndex: 0,
      );
      await tester.pumpAndSettle();
      final window = await slide(tester, 0, 200);
      await pressOk(tester);
      await editing;

      expect(window, 12);
      expect(
        s.activeTrack.seLayers.first.audioClips.single.offsetFrames,
        59,
        reason: 'two seconds at 30 fps, less one',
      );
    });

    // 🗣️F-376 (유저 2026-10-17): 「미디어풀에서 이름바꾸고 … 파일이름
    // 표시되는게 다 바꾸기 전 이름임」.
    testWidgets('🚨both doors name a sound the pool renamed as the pool '
        'names it — and one it has not seen by its file name', (tester) async {
      final footsteps = take('footsteps.wav');
      final loose = take('loose.wav');
      final s = await standingOnSounds(tester, [
        (path: footsteps, offsetFrames: 0),
        (path: loose, offsetFrames: 0),
      ]);
      s.cutCommandCoordinator.updateMediaAssets([
        MediaAsset(
          path: normalizedMediaPath(footsteps),
          name: 'footsteps',
          kind: MediaAssetKind.audio,
        ),
      ], description: 'Pool the footsteps');
      s.mediaPool.renameMediaAsset(normalizedMediaPath(footsteps), '발소리');
      final context = await contextFrom(tester);
      final row = s.activeTrack.seLayers.first.id;

      for (final door in [
        () => editSeEntryInstance(context, s, layerId: row, globalFrame: 0),
        () => activateCellEditor(context, s, layerId: row, frameIndex: 0),
      ]) {
        final editing = door();
        await tester.pumpAndSettle();
        expect(find.text('발소리'), findsOneWidget);
        expect(find.text('footsteps.wav'), findsNothing);
        expect(find.text('loose.wav'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey<String>('instance-edit-cancel-button')),
        );
        await tester.pumpAndSettle();
        await editing;
      }
    });
  });
}
