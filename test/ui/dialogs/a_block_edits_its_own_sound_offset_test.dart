import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_frame_count_settings.dart';
import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/layer.dart' show Layer;
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/services/audio/wav16_header.dart';
import 'package:anicel/src/ui/dialogs/se_instance_dialog.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/instance_editor_commands.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart'
    show timelineDragPreviewGlobalLayerFor, timelineDragPreviewLayerFor;
import 'package:anicel/src/ui/widgets/field_slider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/number_pad_keyboard.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/text_finders.dart';

/// A placed sound's start offset is the BLOCK's — edited in the block's
/// own edit window, as a count of frames.
///
/// 🗣️유저 2026-09-27: 「이거 블록별로 오프셋이 맞지않나? 그래서 블록
/// 편집창에서 하는게 맞을듯」 · 🗣️F-710 (유저 2026-12-15): 「링크된 오디오
/// 미리보기는 타이밍 조절에 큰 의미 없으니 삭제. 오프셋만 숫자 드래그 버튼
/// 둠」 — the window's own count field, named 오프셋.
void main() {
  /// The number the count field [key] shows (`WindowNumber`).
  String shownIn(WidgetTester tester, String key) => tester
      .widget<Text>(
        find.descendant(
          of: find.byKey(ValueKey<String>(key)),
          matching: find.anyText(),
        ),
      )
      .data!;

  test('an offset stays inside its file — never before its start, never '
      'past its last frame — and past nothing while its length is unknown', () {
    expect(audioOffsetInFile(8, fileFrames: 48), 8);
    expect(audioOffsetInFile(-3, fileFrames: 48), 0);
    expect(audioOffsetInFile(200, fileFrames: 48), 47);
    expect(audioOffsetInFile(200, fileFrames: null), 200);
    expect(audioOffsetInFile(-3, fileFrames: null), 0);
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
      fileFrames: 48,
    );

    Future<ValueNotifier<SeInstanceDialogResult?>> open(
      WidgetTester tester,
      List<SeInstanceAudioLink> links,
      {ProjectFrameRate rate = ProjectFrameRate.fps24}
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
                      builder: (_) => SeInstanceDialog(
                        linkedAudio: links,
                        frameRate: rate,
                      ),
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

    testWidgets('🎯every linked sound has its offset field, named 오프셋 and '
        'no waveform; OK hands back the offsets moved — of the sounds that '
        'stay', (tester) async {
      final result = await open(tester, [link(0), link(1, offsetFrames: 2)]);

      expect(shownIn(tester, 'se-offset-1-field'), '2');
      expect(
        find.text(AppText.strings.seAudioOffsetLabel),
        findsNWidgets(2),
      );
      await typeOnThePadInSight(tester, 'se-offset-1-field', '6');
      expect(
        shownIn(tester, 'se-offset-1-field'),
        '6',
        reason: 'the field keeps what it was moved to until OK',
      );
      await typeOnThePadInSight(tester, 'se-offset-0-field', '3');
      await tester.tap(find.byKey(const ValueKey<String>('se-unlink-audio-0')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('instance-edit-ok-button')),
      );
      await tester.pumpAndSettle();

      expect(result.value?.audioOffsets, {1: 6});
      expect(result.value?.unlinkedAudioTokens, {0});
    });

    testWidgets('a count typed past the file stops at its last frame', (
      tester,
    ) async {
      await open(tester, [link(0)]);

      await typeOnThePadInSight(tester, 'se-offset-0-field', '200');

      expect(shownIn(tester, 'se-offset-0-field'), '47');
    });

    // 🗣️R27 #3 (유저): 「프레임이라고 해서 뒤에 f붙이지마. 그냥 숫자만」 —
    // and in a window a length is given the way its counts are given there
    // (I-24-open-entry): its seconds and its koma when they are.
    testWidgets('the offset is given as every count of the window is: the '
        'bare count, or seconds and koma', (tester) async {
      addTearDown(
        () => AppFrameCountSettings.settings.value =
            const AppFrameCountSettings(),
      );
      AppFrameCountSettings.settings.value = const AppFrameCountSettings(
        lastEntry: FrameCountEntry.secondsPlusFrames,
      );
      await open(tester, [link(0, offsetFrames: 30)]);

      expect(
        (
          shownIn(tester, 'se-offset-0-seconds-field'),
          shownIn(tester, 'se-offset-0-koma-field'),
        ),
        ('1', '6'),
      );
    });

    testWidgets('…counted at the PROJECT\'s rate: thirty frames at 30 fps are '
        'one second and no koma', (tester) async {
      addTearDown(
        () => AppFrameCountSettings.settings.value =
            const AppFrameCountSettings(),
      );
      AppFrameCountSettings.settings.value = const AppFrameCountSettings(
        lastEntry: FrameCountEntry.secondsPlusFrames,
      );
      await open(tester, [
        link(0, offsetFrames: 30),
      ], rate: const ProjectFrameRate.integer(30));

      expect(
        (
          shownIn(tester, 'se-offset-0-seconds-field'),
          shownIn(tester, 'se-offset-0-koma-field'),
        ),
        ('1', '0'),
      );
    });

    // 🗣️I-140 (유저): 「블록마다의 게인(한 값)은 남겨 블록 편집창에」.
    testWidgets('every linked sound has its gain beside its offset, from its '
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

      await typeOnThePadInSight(tester, 'se-offset-0-field', '3');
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
    /// [sounds], each conformed so its length is known.
    Future<EditorSessionManager> standingOnSounds(
      WidgetTester tester,
      List<({String path, int offsetFrames})> sounds, {
      int fps = 24,
      bool onCut2 = false,
    }) async {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      s.projectSettings.setProjectFps(fps);
      if (onCut2) {
        s.cutVerbs.createCut();
        expect(
          s.activeCutGlobalStartFrame,
          greaterThan(0),
          reason: 'CONTROL: the cut the block stands in starts past 0',
        );
      }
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
        reason: 'CONTROL: the file\'s length is known',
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

    Future<void> pressOk(WidgetTester tester) async {
      await tester.tap(
        find.byKey(const ValueKey<String>('instance-edit-ok-button')),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('🚨the STORYBOARD door: the field starts at the sound\'s own '
        'offset — and OK moves the sound it names even when a sound before '
        'it is taken off in the same sitting (the offsets land before the '
        'unlink shifts the indexes)', (tester) async {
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
      expect(shownIn(tester, 'se-offset-1-field'), '3');
      await typeOnThePadInSight(tester, 'se-offset-1-field', '7');
      await tester.tap(find.byKey(const ValueKey<String>('se-unlink-audio-0')));
      await tester.pumpAndSettle();
      await pressOk(tester);
      await editing;

      final clips = s.activeTrack.seLayers.first.audioClips;
      expect(clips.map((clip) => clip.filePath), [second]);
      expect(clips.single.offsetFrames, 7);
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

    testWidgets('🎯the TIMELINE door: the same field in the block the '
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
      await typeOnThePadInSight(tester, 'se-offset-0-field', '200');
      await pressOk(tester);
      await editing;

      expect(
        s.activeTrack.seLayers.first.audioClips.single.offsetFrames,
        59,
        reason: 'two seconds at 30 fps, less one',
      );
    });

    // 🗣️F-710 (유저 2026-12-15): 「se블록의 링크된오디오 오프셋 움직이는거
    // 라이브로 타임라인쪽 블록에서 보이도록」.
    group('🎯while the window is open the block shows the offset its field '
        'stands at — the track holding the one it had until OK writes it', () {
      /// The sound's offset as the open cut's row shows it, and as the
      /// storyboard's (the track's own axis) does — the forms every row
      /// gate reads off the preview channel.
      ({int? cut, int? track}) shownOffsets(EditorSessionManager s) {
        final row = s.activeTrack.seLayers.first.id;
        final preview = s.dragPreview.value;
        return (
          cut: timelineDragPreviewLayerFor(preview, row)
              ?.audioClips
              .single
              .offsetFrames,
          track: timelineDragPreviewGlobalLayerFor(preview, row)
              ?.audioClips
              .single
              .offsetFrames,
        );
      }

      int heldOffset(EditorSessionManager s) =>
          s.activeTrack.seLayers.first.audioClips.single.offsetFrames;

      final doors = <String, Future<void> Function(
        BuildContext context,
        EditorSessionManager s,
      )>{
        'timeline': (context, s) => activateCellEditor(
          context,
          s,
          layerId: s.activeTrack.seLayers.first.id,
          frameIndex: 0,
        ),
        'storyboard': (context, s) => editSeEntryInstance(
          context,
          s,
          layerId: s.activeTrack.seLayers.first.id,
          globalFrame: s.activeCutGlobalStartFrame,
        ),
      };

      for (final MapEntry(key: name, value: door) in doors.entries) {
        testWidgets('the $name door: OK writes what was shown', (
          tester,
        ) async {
          final s = await standingOnSounds(tester, [
            (path: take('only.wav'), offsetFrames: 2),
          ]);
          final context = await contextFrom(tester);

          final editing = door(context, s);
          await tester.pumpAndSettle();
          await typeOnThePadInSight(tester, 'se-offset-0-field', '7');

          expect(shownOffsets(s), (cut: 7, track: 7));
          expect(heldOffset(s), 2, reason: 'shown, not written');

          await pressOk(tester);
          await editing;

          expect(heldOffset(s), 7);
          expect(s.dragPreview.value, isNull, reason: 'let go with the window');
        });

        testWidgets('the $name door: Cancel lets the showing go and '
            'writes nothing', (tester) async {
          final s = await standingOnSounds(tester, [
            (path: take('only.wav'), offsetFrames: 2),
          ]);
          final context = await contextFrom(tester);

          final editing = door(context, s);
          await tester.pumpAndSettle();
          await typeOnThePadInSight(tester, 'se-offset-0-field', '7');
          expect(shownOffsets(s), (cut: 7, track: 7));
          await tester.tap(
            find.byKey(const ValueKey<String>('instance-edit-cancel-button')),
          );
          await tester.pumpAndSettle();
          await editing;

          expect(heldOffset(s), 2);
          expect(s.dragPreview.value, isNull);
        });
      }

      // 검증/메인PC 12-15 (card F-710): every pin above held one sound,
      // and showing the first sound's offset whichever field moved stayed
      // green under them.
      testWidgets('🚨two sounds: the field moved shows its own sound, and '
          'the other stands', (tester) async {
        final s = await standingOnSounds(tester, [
          (path: take('first.wav'), offsetFrames: 2),
          (path: take('second.wav'), offsetFrames: 4),
        ]);
        final row = s.activeTrack.seLayers.first.id;
        final context = await contextFrom(tester);

        final editing = doors['timeline']!(context, s);
        await tester.pumpAndSettle();
        await typeOnThePadInSight(tester, 'se-offset-1-field', '9');

        final preview = s.dragPreview.value;
        List<int>? offsets(Layer? row) =>
            row?.audioClips.map((clip) => clip.offsetFrames).toList();
        expect(offsets(timelineDragPreviewLayerFor(preview, row)), [2, 9]);
        expect(offsets(timelineDragPreviewGlobalLayerFor(preview, row)), [
          2,
          9,
        ]);
        await pressOk(tester);
        await editing;
      });

      // 검증/메인PC 12-15 (card F-710): each sound's offset was a step of
      // its own, so an OK that moved two took two undos and more. And 12-16
      // (card an-se-window-s-ok-takes-one-undo): the gain and the sound
      // taken off are writes of the same OK — a pin that moved offsets
      // alone stayed green with them out of the step.
      testWidgets('🚨one OK is one undo: two sounds moved, a gain set and a '
          'sound taken off come back together', (tester) async {
        final first = take('first.wav');
        final second = take('second.wav');
        final third = take('third.wav');
        final s = await standingOnSounds(tester, [
          (path: first, offsetFrames: 2),
          (path: second, offsetFrames: 4),
          (path: third, offsetFrames: 6),
        ]);
        List<(String, int, double)> held() => [
          for (final clip in s.activeTrack.seLayers.first.audioClips)
            (clip.filePath, clip.offsetFrames, clip.gain),
        ];
        final before = held();
        final gain = before[1].$3;
        expect(gain, isNot(0.25), reason: '⛔premise: the gain moves');
        final context = await contextFrom(tester);

        final editing = doors['timeline']!(context, s);
        await tester.pumpAndSettle();
        await typeOnThePadInSight(tester, 'se-offset-0-field', '7');
        await typeOnThePadInSight(tester, 'se-offset-1-field', '9');
        tester
            .widget<FieldSlider>(
              find.byKey(const ValueKey<String>('se-gain-1')),
            )
            .onChanged!(0.25);
        await tester.pumpAndSettle();
        final unlink = find.byKey(const ValueKey<String>('se-unlink-audio-2'));
        await tester.ensureVisible(unlink);
        await tester.pumpAndSettle();
        await tester.tap(unlink);
        await tester.pumpAndSettle();
        await pressOk(tester);
        await editing;
        expect(held(), [
          (first, 7, before[0].$3),
          (second, 9, 0.25),
        ], reason: '⛔premise: all three written');

        s.undo();
        expect(held(), before);
      });

      testWidgets('🚨on a cut past the first the block is shown where it '
          'stands: the cut\'s row on the cut\'s frames, the storyboard\'s on '
          'the track\'s', (tester) async {
        final s = await standingOnSounds(tester, [
          (path: take('only.wav'), offsetFrames: 0),
        ], onCut2: true);
        final start = s.activeCutGlobalStartFrame;
        final row = s.activeTrack.seLayers.first.id;
        final context = await contextFrom(tester);

        final editing = doors['timeline']!(context, s);
        await tester.pumpAndSettle();
        await typeOnThePadInSight(tester, 'se-offset-0-field', '5');

        final preview = s.dragPreview.value;
        final cutRow = timelineDragPreviewLayerFor(preview, row);
        final trackRow = timelineDragPreviewGlobalLayerFor(preview, row);
        expect(
          cutRow?.timeline.keys.toList(),
          [0],
          reason: 'the cut\'s row starts the block at its own frame 0',
        );
        expect(cutRow?.audioClips.single.offsetFrames, 5);
        expect(trackRow?.timeline.keys.toList(), [start]);
        await pressOk(tester);
        await editing;
      });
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
