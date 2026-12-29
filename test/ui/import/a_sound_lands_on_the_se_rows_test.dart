import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/camera_instruction.dart'
    show InstructionEvent;
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/audio/conform_pcm_codec.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart'
    show createDefaultCut;
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/services/import/import_layer_spot.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/transport_bar.dart';
import 'package:anicel/src/services/audio/audio_conform_runner.dart'
    show runConformHere;
import 'package:anicel/src/services/audio/wav16_header.dart';
import 'package:anicel/src/ui/audio/audio_conform_store.dart';

import '../../helpers/placed_sound_conform.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/wait_window.dart';
import '../../helpers/text_finders.dart';

/// 🚨A SOUND ON THE TIMELINE GOES TO THE SE ROWS (유저 2026-09-11, 미디어 배치
/// 라운드 6: 「SE1부터 시작해서 뒤든 앞이든 겹치지 않는, 공간이 존재하는
/// 기존 SE행에 넣으려 하고, 없으면 새 SE행 … 블록의 이름을 SE, 대사를 파일
/// 이름(확장자포함)으로」 — and 「소리파일: 추천대로 통일」: the import menu,
/// the canvas and the layer area all place a sound this way).
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-sound-rows');
  });

  tearDown(() => deleteTempQuietly(tempDir));

  /// [seconds] of a quiet tone as a plain 16-bit WAV — one the decoder
  /// reads, where [writeSound]'s only the conform store's stand-in does.
  Future<String> writeWav(String name, double seconds) async {
    const rate = 48000;
    final samples = Int16List((rate * seconds).round());
    for (var i = 0; i < samples.length; i += 1) {
      samples[i] = (6000 * math.sin(i / 20)).round();
    }
    final data = samples.buffer.asUint8List();
    final file = File('${tempDir.path}${Platform.pathSeparator}$name');
    await file.writeAsBytes([
      ...wav16HeaderBytes(dataBytes: data.length, sampleRate: rate, channels: 1),
      ...data,
    ]);
    return file.path;
  }

  /// [seconds] of a quiet tone, written as a conform — which is not a WAV
  /// since 08-30 and no decoder reads: only the conform store's stand-in
  /// ([soundConformStore]) answers for it, which is all these doors ask.
  Future<String> writeSound(String name, double seconds) async {
    const rate = 48000;
    final samples = Float32List((rate * seconds).round());
    for (var i = 0; i < samples.length; i += 1) {
      samples[i] = 0.2 * math.sin(i / 20);
    }
    final file = File('${tempDir.path}${Platform.pathSeparator}$name');
    await file.writeAsBytes(
      encodeConform(samples: samples, channels: 1, sampleRate: rate),
    );
    return file.path;
  }

  // A second of sound, answered without the isolate a widget test cannot
  // run.
  EditorSessionManager session({List<double> reads = const []}) {
    final s = EditorSessionManager(
      initialProject: createDefaultProject(),
      audioConformStore: soundConformStore(reads: reads),
    );
    addTearDown(s.dispose);
    return s;
  }

  /// [row] holding one block from [start] for [length] frames.
  void occupy(EditorSessionManager s, Layer row, int start, int length) {
    final id = FrameId('held-${row.id.value}');
    s.repository.replaceLayer(
      layer: row.copyWith(
        frames: [Frame(id: id, duration: 1)],
        timeline: {start: TimelineExposure.drawing(id, length: length)},
      ),
    );
  }

  Future<bool?> place(
    WidgetTester tester,
    EditorSessionManager s, {
    int inFrame = 0,
    int? outFrame,
  }) => tester.runAsync(() async {
    final path = await writeSound('door.wav', 1);
    return s.importDoors.importSoundFile(
      path: path,
      copyIntoProject: false,
      inFrame: inFrame,
      outFrame: outFrame,
    );
  });

  testWidgets('🗣️decoder-reads-skip-the-percent-Q2: a sound tells how far '
      'its conform has read the file (「디코더가 읽은 바이트를 센다」)', (
    tester,
  ) async {
    final s = session(reads: [0.25, 0.5, 1]);
    final heard = <double>[];

    await tester.runAsync(() async {
      final path = await writeSound('read.wav', 1);
      return s.importDoors.importSoundFile(
        path: path,
        copyIntoProject: false,
        onReading: heard.add,
      );
    });

    // The conform began before the door waited on it: the door hears the
    // last word at once (AudioConformStore.ensurePeaksFor).
    expect(heard, isNotEmpty);
    expect(heard.last, 1);
    await tester.pumpAndSettle();
  });

  testWidgets('a sound lands on S1 from the cut start, tagged 「SE」 with its '
      'name — the file\'s, without the extension — as the dialogue and its '
      'clip linked — and one undo takes block, clip and pool entry back', (
    tester,
  ) async {
    final s = session();
    final start = s.activeCutGlobalStartFrame;
    final fps = s.projectSettings.projectFps;

    expect(await place(tester, s), isTrue);

    final s1 = s.activeTrack.seLayers.first;
    final block = s1.timeline[start];
    expect(block?.length, fps, reason: 'a one-second sound, whole');
    final frame = s1.frameById(block!.frameId!)!;
    expect((frame.name, frame.seName), ('door', 'SE'));
    expect(s1.audioClips.single.frameId, frame.id);
    expect(s.mediaPool.mediaAssets.single.kind, MediaAssetKind.audio);

    s.undo();
    expect(s.activeTrack.seLayers.first.timeline[start], isNull);
    expect(s.mediaPool.mediaAssets, isEmpty);
    await tester.pumpAndSettle();
  });

  testWidgets('S1 taken where it would start: the sound goes to S2 — SE1 '
      'first, then in order', (tester) async {
    final s = session();
    final start = s.activeCutGlobalStartFrame;
    occupy(s, s.activeTrack.seLayers[0], start, 200);

    expect(await place(tester, s), isTrue);

    expect(s.activeTrack.seLayers[1].timeline[start], isNotNull);
    await tester.pumpAndSettle();
  });

  testWidgets('every row taken: a NEW row after the last, named by the '
      'S-rule — and undo takes the row away again', (tester) async {
    final s = session();
    final start = s.activeCutGlobalStartFrame;
    final rows = s.activeTrack.seLayers;
    for (final row in rows) {
      occupy(s, row, start, 200);
    }
    final names = [for (final row in rows) row.name];

    expect(await place(tester, s), isTrue);

    final after = s.activeTrack.seLayers;
    expect(after, hasLength(rows.length + 1));
    expect(names, isNot(contains(after.last.name)));
    expect(after.last.timeline[start], isNotNull);

    s.undo();
    expect(s.activeTrack.seLayers, hasLength(rows.length));
    await tester.pumpAndSettle();
  });

  testWidgets('the window\'s IN/OUT trims it: the in point is where in the '
      'file the sound starts, the span is the block', (tester) async {
    final s = session();
    final start = s.activeCutGlobalStartFrame;

    expect(await place(tester, s, inFrame: 2, outFrame: 5), isTrue);

    final s1 = s.activeTrack.seLayers.first;
    expect(s1.timeline[start]?.length, 4);
    expect(s1.audioClips.single.offsetFrames, 2);
    await tester.pumpAndSettle();
  });

  testWidgets('in the WINDOW the sound runs over its own frames, and '
      'shortening its IN/OUT there shortens the block (「거기서 가져올 구간을 '
      '줄이면 블록도 그만큼 줄어든다」) — the block IS the kept span, carried '
      'as its own piece', (tester) async {
    // A trimmed sound kept inside is carried as a WAV of only its span
    // (유저 2026-09-23: 자른 구간만 품는다), so this one has to be a sound
    // the decoder can cut — and a conform that measures the piece for
    // real, since the piece's own length is the block's.
    final path = await tester.runAsync(() => writeWav('door.wav', 1));
    final s = EditorSessionManager(
      initialProject: createDefaultProject(),
      audioConformStore: AudioConformStore(
        resolveConformPath: (_) => null,
        runner: (request) async => runConformHere(request),
      ),
    );
    addTearDown(s.dispose);
    final start = s.activeCutGlobalStartFrame;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ImportDialog(session: s, initialPaths: [path!])),
      ),
    );
    TransportBar bar() =>
        tester.widget<TransportBar>(find.byType(TransportBar));
    await settleAsync(tester, () => bar().frameCount != 1);
    final peaks = await tester.runAsync(
      () => s.audioConformStore.ensurePeaksFor(path),
    );
    expect(
      bar().frameCount,
      peaks!.durationFrames(s.projectSettings.projectFrameRate),
    );
    expect(bar().range!.onChanged, isNotNull, reason: 'the span can act');

    bar().range!.onChanged!(2, 5);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
    await pumpPastTheWaitWindow(tester);

    final s1 = s.activeTrack.seLayers.first;
    expect(s1.timeline[start]?.length, 4);
    final clip = s1.audioClips.single;
    expect(
      clip.offsetFrames,
      0,
      reason: 'the piece starts where IN was — it holds nothing before it',
    );
    final asset = s.repository.requireProject().mediaAssetByPath(
      clip.filePath,
    )!;
    expect(mediaFileName(asset.path), 'door_3-6.wav');
    expect(asset.sourcePath, path, reason: 'the original, as provenance');
    await tester.pumpAndSettle();
  });

  testWidgets('🚨a sound the POOL already holds is placed from as it is — its '
      'IN/OUT picks a stretch of the pooled file, and no piece is cut', (
    tester,
  ) async {
    final path = await tester.runAsync(() => writeSound('door.wav', 1));
    final s = session();
    await tester.runAsync(
      () => s.mediaPool.addMediaAssets([normalizedMediaPath(path!)], carried: true),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ImportDialog(session: s, initialPaths: [path!])),
      ),
    );
    TransportBar bar() =>
        tester.widget<TransportBar>(find.byType(TransportBar));
    await settleAsync(tester, () => bar().frameCount != 1);

    bar().range!.onChanged!(2, 5);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
    await pumpPastTheWaitWindow(tester);

    final clip = s.activeTrack.seLayers.first.audioClips.single;
    expect(clip.offsetFrames, 2, reason: 'a stretch of the pooled file');
    expect(
      [for (final asset in s.repository.requireProject().mediaAssets) asset.path],
      [clip.filePath],
      reason: 'its carrying was decided when it arrived — nothing new is '
          'carried, so nothing is cut',
    );
    await tester.pumpAndSettle();
  });

  testWidgets('with the SECOND cut open the sound starts at that cut\'s start '
      'on the track — the SE rows are the track\'s, not the cut\'s', (
    tester,
  ) async {
    final s = session();
    final first = s.requireActiveCut;
    final second = createDefaultCut(
      cutId: const CutId('sound-second-cut'),
      name: '2',
      layerId: const LayerId('sound-second-cut-layer'),
      canvasSize: first.canvasSize,
    );
    s.repository.addCut(trackId: s.activeTrack.id, cut: second);
    s.selectCut(second.id);
    final start = s.activeCutGlobalStartFrame;
    expect(start, first.duration, reason: 'the premise: it starts after cut 1');

    expect(await place(tester, s), isTrue);

    final s1 = s.activeTrack.seLayers.first;
    expect(s1.timeline[start], isNotNull);
    expect(s1.timeline[0], isNull, reason: 'not at the track\'s start');
    await tester.pumpAndSettle();
  });

  // A cut an O.L arrives into is drawn its のりしろ before its place on the
  // track, so its first frame — the timeline's first column, where a
  // picture that came in with the sound starts (「같은 시작」) — plays that
  // much early. ↩️The sound started at the cut's place, the のりしろ after
  // that picture (I-73-ol-index-space).
  testWidgets('🚨with an O.L arriving into the open cut the sound starts on '
      'the cut\'s OWN first frame — where its first column plays', (
    tester,
  ) async {
    final s = session();
    final first = s.requireActiveCut;
    final second = createDefaultCut(
      cutId: const CutId('sound-ol-cut'),
      name: '2',
      layerId: const LayerId('sound-ol-cut-layer'),
      canvasSize: first.canvasSize,
    );
    s.repository.addCut(trackId: s.activeTrack.id, cut: second);
    s.selectCut(second.id);
    final stands = s.activeCutGlobalStartFrame;
    s.transitions.updateTransitionInstructions({
      stands - 6: const InstructionEvent(instructionId: 'ol', length: 12),
    });
    expect(s.activeCutMediaStartFrame, stands - 6, reason: 'the premise');

    expect(await place(tester, s), isTrue);

    final s1 = s.activeTrack.seLayers.first;
    expect(s1.timeline[stands - 6], isNotNull);
    expect(s1.timeline[stands], isNull, reason: 'not at the cut\'s place');
    await tester.pumpAndSettle();
  });

  testWidgets('in the window a sound\'s Into is the SE rows — pressing Import '
      'lands it on S1', (tester) async {
    final path = await tester.runAsync(() => writeSound('door.wav', 1));
    final s = session();
    final start = s.activeCutGlobalStartFrame;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ImportDialog(session: s, initialPaths: [path!])),
      ),
    );
    await tester.pump();

    final into = find.byKey(ValueKey<String>('import-cell-into-$path'));
    expect(
      tester
          .widget<Text>(find.descendant(of: into, matching: find.anyText()))
          .data,
      AppText.strings.imIntoSeRow,
    );

    await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
    await pumpPastTheWaitWindow(tester);
    expect(s.activeTrack.seLayers.first.timeline[start], isNotNull);
    await tester.pumpAndSettle();
  });

  group('a sound let go on an SE row\'s EMPTY CELL (「SE 행의 빈 칸 → 새 '
      '블록」)', () {
    testWidgets('the drop names a sound\'s spot on an SE row and nothing else '
        'there — and a picture row keeps its own answer', (tester) async {
      final s = session();
      final se = s.activeTrack.seLayers.first;
      final picture = s.requireActiveCut.layers.firstWhere(
        (layer) => layer.kind == LayerKind.animation,
      );

      expect(
        s.dropSpotFor(se.id, 5, 'door.wav'),
        SeCellSpot(
          layerId: se.id,
          trackFrame: s.activeCutGlobalStartFrame + 5,
          shownCell: 5,
        ),
      );
      expect(s.dropSpotFor(se.id, 5, 'a.png'), isNull);
      expect(
        s.dropSpotFor(picture.id, 5, 'a.png'),
        RowFramesSpot(layerId: picture.id, frameIndex: 5),
      );
      expect(s.dropSpotFor(picture.id, 5, 'door.wav'), isNull);
    });

    testWidgets('it lands on THAT row from THAT cell, and the next block '
        'bounds its length', (tester) async {
      final s = session();
      final start = s.activeCutGlobalStartFrame;
      final s2 = s.activeTrack.seLayers[1];
      occupy(s, s2, start + 8, 4);

      final landed = await tester.runAsync(() async {
        final path = await writeSound('door.wav', 1);
        return s.importDoors.importSoundFile(
          path: path,
          copyIntoProject: false,
          spot: SeCellSpot(
            layerId: s2.id,
            trackFrame: start + 5,
            shownCell: 5,
          ),
        );
      });

      expect(landed, isTrue);
      expect(
        s.activeTrack.seLayers[1].timeline[start + 5]?.length,
        3,
        reason: 'up to the block at 8',
      );
      expect(s.activeTrack.seLayers.first.timeline[start + 5], isNull);
      await tester.pumpAndSettle();
    });

    testWidgets('a cell a block already covers takes no new block', (
      tester,
    ) async {
      final s = session();
      final start = s.activeCutGlobalStartFrame;
      final s1 = s.activeTrack.seLayers.first;
      occupy(s, s1, start + 2, 6);

      final landed = await tester.runAsync(() async {
        final path = await writeSound('door.wav', 1);
        return s.importDoors.importSoundFile(
          path: path,
          copyIntoProject: false,
          spot: SeCellSpot(
            layerId: s1.id,
            trackFrame: start + 4,
            shownCell: 4,
          ),
        );
      });

      expect(landed, isFalse);
      expect(s.mediaPool.mediaAssets, isEmpty);
    });

    testWidgets('with the SECOND cut open the cell is that cut\'s — the row '
        'is the track\'s', (tester) async {
      final s = session();
      final first = s.requireActiveCut;
      final second = createDefaultCut(
        cutId: const CutId('cell-second-cut'),
        name: '2',
        layerId: const LayerId('cell-second-cut-layer'),
        canvasSize: first.canvasSize,
      );
      s.repository.addCut(trackId: s.activeTrack.id, cut: second);
      s.selectCut(second.id);
      final start = s.activeCutGlobalStartFrame;
      expect(
        start,
        first.duration,
        reason: 'the premise: it starts after cut 1',
      );
      final s1 = s.activeTrack.seLayers.first;

      final landed = await tester.runAsync(() async {
        final path = await writeSound('door.wav', 1);
        return s.importDoors.importSoundFile(
          path: path,
          copyIntoProject: false,
          // The cut-local cell becomes a track frame where the spot is
          // made — the timeline's own drop verb, not a hand-built spot.
          spot: s.dropSpotFor(s1.id, 3, path),
        );
      });

      expect(landed, isTrue);
      expect(s.activeTrack.seLayers.first.timeline[start + 3], isNotNull);
      expect(
        s.activeTrack.seLayers.first.timeline[3],
        isNull,
        reason: 'not cell 3 of the track',
      );
      await tester.pumpAndSettle();
    });

    testWidgets('the window names the row and the cell, locked', (
      tester,
    ) async {
      final path = await tester.runAsync(() => writeSound('door.wav', 1));
      final s = session();
      // Not the first row: the label names THIS row.
      final s2 = s.activeTrack.seLayers[1];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ImportDialog(
              session: s,
              initialPaths: [path!],
              placeOnly: true,
              spot: SeCellSpot(layerId: s2.id, trackFrame: 5, shownCell: 5),
            ),
          ),
        ),
      );
      await tester.pump();

      final into = find.byKey(ValueKey<String>('import-cell-into-$path'));
      expect(
        tester
            .widget<Text>(
              find.descendant(of: into, matching: find.anyText()),
            )
            .data,
        AppText.strings.imIntoRowCell(s2.name, 6),
      );
    });

    testWidgets('a cell on a row this track does not have is refused before '
        'anything is read', (tester) async {
      final s = session();
      final s1 = s.activeTrack.seLayers.first;

      expect(
        s.importLanding.arriveOnSeRows(
          file: (path: 'door.wav', named: null),
          spot: const SeCellSpot(
            layerId: LayerId('elsewhere'),
            trackFrame: 0,
            shownCell: 0,
          ),
        ),
        isNull,
      );
      expect(
        s.importLanding.arriveOnSeRows(
          file: (path: 'door.wav', named: null),
          spot: SeCellSpot(layerId: s1.id, trackFrame: 0, shownCell: 0),
        ),
        isNotNull,
      );
    });
  });

  group('on the STORYBOARD an SE row\'s empty cell is the track\'s — between '
      'cuts too (유저 2026-09-12: 「타임라인이랑 같은 법으로」)', () {
    /// Two cuts with a 20-frame gap between them, the playhead parked in it.
    EditorSessionManager gapped() {
      final s = session();
      final first = s.requireActiveCut;
      s.repository.addCut(
        trackId: s.activeTrack.id,
        cut: createDefaultCut(
          cutId: const CutId('after-the-gap'),
          name: '2',
          layerId: const LayerId('after-the-gap-layer'),
          canvasSize: first.canvasSize,
        ).copyWith(leadingGapFrames: 20),
      );
      s.selectGlobalFrame(first.duration + 5);
      expect(
        s.activeCutOrNull,
        isNull,
        reason: 'fixture premise: parked in the gap',
      );
      return s;
    }

    int gapFrameOf(EditorSessionManager s) =>
        s.repository.requireProject().tracks.first.cuts.first.duration + 5;

    testWidgets('the storyboard names the cell by its track frame, and only a '
        'sound lands there', (tester) async {
      final s = gapped();
      final s1 = s.activeTrack.seLayers.first;
      final frame = gapFrameOf(s);

      expect(
        s.storyboardDropSpotFor(LayerRowAddress(s1.id), frame, 'door.wav'),
        SeCellSpot(layerId: s1.id, trackFrame: frame, shownCell: frame),
      );
      expect(
        s.storyboardDropSpotFor(LayerRowAddress(s1.id), frame, 'a.png'),
        isNull,
      );
    });

    testWidgets('a sound let go there lands with no cut in hand', (
      tester,
    ) async {
      final s = gapped();
      final s1 = s.activeTrack.seLayers.first;
      final frame = gapFrameOf(s);

      final landed = await tester.runAsync(() async {
        final path = await writeSound('door.wav', 1);
        return s.importDoors.importSoundFile(
          path: path,
          copyIntoProject: false,
          spot: s.storyboardDropSpotFor(LayerRowAddress(s1.id), frame, path),
        );
      });

      expect(landed, isTrue);
      expect(s.activeTrack.seLayers.first.timeline[frame], isNotNull);
      expect(s.activeCutOrNull, isNull, reason: 'nothing moved the playhead');
      await tester.pumpAndSettle();
    });
  });
}
