// THE REFERENCE POPOVER (유저 2026-09-11, 미디어 배치 라운드 3~6): the file
// button does not bake — it opens this. Its first line is the file beside
// its POOL state, or 「선택한 레이어」 when the press acts on several rows;
// its one button bakes 「래스터라이즈 · N장」 — the whole selection when the
// pressed row is in it, that row alone when it is not — as ONE undo, the
// reference header's RASTERIZE the other door to the same rasterize
// (I-205, 유저 2026-12-09 「전처럼 래스터라이즈버튼 되돌리고」): a movie
// decoded behind the wait window, one bar for the batch.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/movie_cel.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/commands/update_layer_timeline_command.dart';
import 'package:anicel/src/services/import/media_import_planner.dart';
import 'package:anicel/src/services/media/video_decode_worker.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart';
import 'package:anicel/src/ui/media/media_asset_pool_state.dart';
import 'package:anicel/src/ui/timeline/layer_reference_popover.dart';
import 'package:anicel/src/ui/timeline/rasterize_reference_rows.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';

import '../../helpers/fake_video_backend.dart';
import '../../helpers/placed_sound_conform.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/stand_in_movie.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/wait_window.dart';
import '../../helpers/text_finders.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-reference-pop');
  });

  tearDown(() => deleteTempQuietly(tempDir));

  /// A session with one linked reference row per file, by file name.
  Future<(EditorSessionManager, Map<String, LayerId>)> sessionWith(
    WidgetTester tester,
    List<String> files,
  ) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final rows = <String, LayerId>{};
    await tester.runAsync(() async {
      for (final name in files) {
        await s.importDoors.importImageFile(
          path: await writeSolidPng(tempDir, name),
          destination: ImportDestination.activeCutLayer,
          copyIntoProject: false,
        );
        rows[name] = s.requireActiveCut.layers
            .firstWhere(
              (layer) =>
                  layer.mediaReference != null &&
                  !rows.containsValue(layer.id),
            )
            .id;
      }
    });
    return (s, rows);
  }

  Layer current(EditorSessionManager s, LayerId id) =>
      s.requireActiveCut.layers.firstWhere((layer) => layer.id == id);

  Future<void> openOn(
    WidgetTester tester,
    EditorSessionManager s,
    LayerId pressed,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showLayerReferencePopover(
                context,
                session: s,
                layerId: pressed,
              ),
              child: const Text('file button'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('file button'));
    await tester.pumpAndSettle();
    expect(popover, findsOneWidget, reason: 'the premise: it opened');
  }

  String sourceLine(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey<String>('layer-reference-source')))
      .data!;

  final rasterize = find.byKey(
    const ValueKey<String>('layer-reference-rasterize'),
  );

  final readAgain = find.byKey(
    const ValueKey<String>('layer-reference-read-again'),
  );

  String buttonLabel(WidgetTester tester) => tester
      .widget<Text>(find.descendant(of: rasterize, matching: find.anyText()))
      .data!;

  /// A session with a [frameCount]-frame take placed as a reference from
  /// [inFrame] — its block is what is left of the file — and the playback
  /// warmer held, so the only decoding is the bake's own.
  Future<(EditorSessionManager, LayerId)> movieSession(
    WidgetTester tester, {
    int frameCount = 24,
    int inFrame = 4,
  }) async {
    debugVideoDecodeBackend = FakeVideoBackend(frameCount: frameCount);
    addTearDown(() => debugVideoDecodeBackend = null);
    final s = EditorSessionManager(
      initialProject: createDefaultProject(),
      audioConformStore: soundConformStore(),
    );
    addTearDown(s.dispose);
    await tester.runAsync(() async {
      final path = '${tempDir.path}${Platform.pathSeparator}take.mov';
      await File(path).writeAsBytes(standInMovieBytes);
      await s.importDoors.importVideoFile(
        path: path,
        settings: ImportFileSettings(
          mode: ImportFileMode.reference,
          movieParts: MovieParts.picture,
          inFrame: inFrame,
        ),
      );
    });
    return (s, s.requireActiveCut.layers.firstWhere(isMovieReference).id);
  }

  final shortLine = find.byKey(
    const ValueKey<String>('layer-reference-source-short'),
  );

  /// Lets the hydrator OPEN the cut's movie rows and answer what they are —
  /// the decoder's frame count is what the warning line counts against, and
  /// it lands asynchronously.
  Future<void> learnTheFile(WidgetTester tester, EditorSessionManager s) async {
    await tester.runAsync(() => s.movieCels.hydrate(s.requireActiveCut, 0));
    await tester.pump();
  }

  testWidgets('⛔a row its file can cover says nothing, and the window is '
      'the plain one — the premise', (tester) async {
    final (s, rowId) = await movieSession(tester, frameCount: 24, inFrame: 4);
    await learnTheFile(tester, s);

    await openOn(tester, s, rowId);
    expect(shortLine, findsNothing);
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(popover).height + 12,
      layerReferencePopoverHeight,
      reason: 'the window placed for the body it lays, the 12 around it',
    );
  });

  testWidgets('🚨a row dragged PAST the end of its file says by how much, as '
      'one more item of the popover the red button opens (유저 2026-09-12: '
      '「팝오버 항목중 하나로 내용 띄우도록」)', (tester) async {
    final (s, rowId) = await movieSession(tester, frameCount: 24, inFrame: 4);
    // The TAIL edge is deliberately uncapped where the head is capped by the
    // in point ([clampExposureEdgeDelta]), so this is how a row comes to ask
    // for film its file does not hold — a placed take that was 20 frames
    // becomes 26, and the last 6 have nothing behind them.
    s.activeCutControllers.timelineController.shiftExposureEdge(
      layerId: rowId,
      blockStartIndex: 0,
      edge: TimelineBlockEdge.end,
      delta: 6,
    );
    await learnTheFile(tester, s);

    await openOn(tester, s, rowId);
    expect(shortLine, findsOneWidget);
    expect(
      tester.widget<Text>(shortLine).data,
      'Runs 6 frames past the source',
      reason: 'the number is project frames, the unit the row is drawn in',
    );
    // 🚨THE PIN IS OVERFLOW, NOT A NUMBER. What can actually go wrong is a
    // window sized without the line and then asked to draw it; a hand-copied
    // pixel count would only ever re-state the constant back to itself.
    expect(
      tester.takeException(),
      isNull,
      reason: '자리는 예약하고 내용만 바꾼다 — the window made room for it',
    );
    expect(
      tester.getSize(popover).height + 12,
      layerReferencePopoverShortHeight,
      reason: 'placed for the body with its line',
    );
    expect(
      buttonLabel(tester),
      startsWith('Rasterize Reference'),
      reason: 'the bake is still the popover\'s own action',
    );
  });

  /// The decode runs in `runAsync`; its answers land on the pumps after —
  /// which carry the clock too, so the window's own timers run out.
  Future<void> settle(WidgetTester tester, bool Function() done) =>
      settleAsync(tester, done, step: const Duration(milliseconds: 20));

  testWidgets('one row: its file beside its POOL state, and the one cel it '
      'bakes (「bg_street.png · 참조」 · 「래스터라이즈 · 1장」)', (tester) async {
    final (s, rows) = await sessionWith(tester, ['bg_street.png']);
    await openOn(tester, s, rows['bg_street.png']!);

    final asset = s.mediaPool.mediaAssets.single;
    expect(asset.name, contains('bg_street'), reason: 'the premise');
    expect(
      sourceLine(tester),
      '${asset.name} · Linked',
      reason: 'linked, not carried — the file stayed where it was',
    );
    expect(
      buttonLabel(tester),
      'Rasterize Reference · 1 cel',
      reason: 'the reference header\'s word for the same verb',
    );
  });

  testWidgets('pressed INSIDE the selection it bakes every selected '
      'reference row — and one undo puts them all back', (tester) async {
    final (s, rows) = await sessionWith(tester, [
      'bg_street.png',
      'bg_night.png',
    ]);
    final street = rows['bg_street.png']!;
    final night = rows['bg_night.png']!;
    s.rowSelection.value = [LayerRowAddress(street), LayerRowAddress(night)];
    await openOn(tester, s, street);

    expect(sourceLine(tester), 'Selected layers');
    expect(buttonLabel(tester), 'Rasterize Reference · 2 cels');

    await tester.tap(rasterize);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('layer-reference-dismiss-field')),
      findsNothing,
      reason: 'the bake closes the popover',
    );
    expect(current(s, street).mediaReference, isNull);
    expect(current(s, night).mediaReference, isNull);

    s.undo();
    expect(current(s, street).mediaReference, isNotNull);
    expect(
      current(s, night).mediaReference,
      isNotNull,
      reason: 'one gesture, one undo',
    );
  });

  testWidgets('a selected row that points at NO file is not one of them — '
      'one file, so the line names it', (tester) async {
    final (s, rows) = await sessionWith(tester, ['bg_street.png']);
    final street = rows['bg_street.png']!;
    final plain = s.requireActiveCut.layers.firstWhere(
      (layer) => layer.mediaReference == null,
    );
    s.rowSelection.value = [LayerRowAddress(street), LayerRowAddress(plain.id)];
    await openOn(tester, s, street);

    expect(sourceLine(tester), endsWith(' · Linked'));
    expect(buttonLabel(tester), 'Rasterize Reference · 1 cel');
  });

  testWidgets('pressed OUTSIDE the selection it bakes that row alone, and '
      'the selection is left as it was', (tester) async {
    final (s, rows) = await sessionWith(tester, [
      'bg_street.png',
      'bg_night.png',
    ]);
    final street = rows['bg_street.png']!;
    final night = rows['bg_night.png']!;
    s.rowSelection.value = [LayerRowAddress(night)];
    await openOn(tester, s, street);

    expect(sourceLine(tester), contains('bg_street'));
    expect(buttonLabel(tester), 'Rasterize Reference · 1 cel');

    await tester.tap(rasterize);
    await tester.pumpAndSettle();
    expect(current(s, street).mediaReference, isNull);
    expect(
      current(s, night).mediaReference,
      isNotNull,
      reason: 'the selection was not what was pressed',
    );
    expect(
      [
        for (final row in s.rowSelection.value)
          if (row is LayerRowAddress) row.layerId,
      ],
      [night],
      reason:
          'what a press does to the selection itself is not the rule\'s to '
          'say (the user did not), so the bake leaves it alone',
    );
  });

  testWidgets('🗣️I-205 the refresh beside the rasterize reads the rows\' '
      'files again — the pool\'s own press: behind the wait window, every '
      'row drawn from its file as it is now, ONE undo step', (tester) async {
    final (s, rows) = await sessionWith(tester, [
      'bg_street.png',
      'bg_night.png',
    ]);
    final street = rows['bg_street.png']!;
    final night = rows['bg_night.png']!;
    s.rowSelection.value = [LayerRowAddress(street), LayerRowAddress(night)];
    await tester.runAsync(() async {
      for (final name in ['bg_street.png', 'bg_night.png']) {
        await writeSolidPng(tempDir, name, width: 16, height: 16);
      }
    });
    await openOn(tester, s, street);
    final steps = s.historyManager.undoCount;

    await tester.tap(readAgain);
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('layer-reference-dismiss-field')),
      findsNothing,
      reason: 'the press closes the popover',
    );
    expect(
      find.byKey(const ValueKey<String>('media-read-again-progress')),
      findsOneWidget,
    );
    int widthOf(LayerId row) =>
        current(s, row).mediaReference!.pictureSize.width;
    await settleAsync(
      tester,
      () =>
          find
              .byKey(const ValueKey<String>('media-read-again-progress'))
              .evaluate()
              .isEmpty &&
          widthOf(street) == 16 &&
          widthOf(night) == 16,
    );

    expect((widthOf(street), widthOf(night)), (16, 16));
    expect(s.historyManager.undoCount, steps + 1);
    s.historyManager.undo();
    expect((widthOf(street), widthOf(night)), (8, 8));
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('the refresh is dark where no row\'s file is there to be read', (
    tester,
  ) async {
    final (s, rows) = await sessionWith(tester, ['bg_street.png']);
    await tester.runAsync(
      () => File(s.mediaPool.mediaAssets.single.path).delete(),
    );
    await openOn(tester, s, rows['bg_street.png']!);

    expect(
      tester
          .widget<AppIconButton>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is AppIconButton &&
                  widget.keyValue == 'layer-reference-read-again',
            ),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('a MOVIE row counts what the bake would LEAVE — a cel per '
      'position of its block, not the one held cel it shows them with', (
    tester,
  ) async {
    final (s, movie) = await movieSession(tester);
    await openOn(tester, s, movie);

    expect(current(s, movie).frames, hasLength(1), reason: 'the premise');
    expect(buttonLabel(tester), 'Rasterize Reference · 20 cels');
  });

  /// The movie's cut linked beside itself, stood on: a cut new to the
  /// group, which shows none of its cels yet.
  Layer linkedBeside(EditorSessionManager s) {
    s.cutVerbs.createLinkedCutFromActiveCut();
    return s.requireActiveCut.layers.firstWhere(isMovieReference);
  }

  // ↩️It counted the blocks of the cut stood on: none in a linked cut that
  // shows the row nowhere yet, and the press made every picture its twin
  // shows (2027-01-02, 검증/서피스).
  testWidgets('🎯…wherever it is pressed: in a linked cut that shows none of '
      'them, as in the one that shows them all', (tester) async {
    final (s, movie) = await movieSession(tester);
    final twin = linkedBeside(s);
    expect(twin.id, isNot(movie), reason: '⛔전제');
    expect(twin.timeline, isEmpty, reason: '⛔전제');
    await openOn(tester, s, twin.id);

    expect(buttonLabel(tester), 'Rasterize Reference · 20 cels');
  });

  testWidgets('🎯…and a picture both cuts show, or two blocks of one, is one '
      'cel', (tester) async {
    final (s, _) = await movieSession(tester);
    final twin = linkedBeside(s);
    final cel = twin.frames.single.id;
    UpdateLayerTimelineCommand(
      repository: s.repository,
      before: twin,
      after: twin.copyWith(
        timeline: {
          0: TimelineExposure.drawing(cel, length: 6),
          10: TimelineExposure.drawing(cel, length: 8),
        },
      ),
    ).execute();
    await openOn(tester, s, twin.id);

    expect(buttonLabel(tester), 'Rasterize Reference · 20 cels');
  });

  /// A context under an app, for a verb that puts a window up.
  Future<BuildContext> hostedContext(WidgetTester tester) async {
    late BuildContext hosted;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              hosted = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    return hosted;
  }

  testWidgets('rasterizing a movie puts the decode behind the WAIT WINDOW, '
      'and the row comes back as cels', (tester) async {
    final (s, movie) = await movieSession(tester, frameCount: 6, inFrame: 0);
    final menuContext = await hostedContext(tester);

    // ⛔Not awaited HERE: the decode needs the pumps below to run, and a
    // test body waiting on it is a test body not pumping.
    unawaited(rasterizeReferenceRows(menuContext, s, [current(s, movie)]));
    await tester.pump();
    expect(
      waitWindow,
      findsOneWidget,
      reason: 'the one window heavy work waits behind',
    );

    await settle(
      tester,
      () =>
          waitWindow.evaluate().isEmpty &&
          current(s, movie).mediaReference == null,
    );
    expect(current(s, movie).frames, hasLength(6));
    await tester.pumpAndSettle();
  });

  testWidgets('🚨a press whose rows go behind the wait window closes the '
      'popover first — none is left standing under the window, nor after '
      'it (I-205: the navigator forgot a pop the window came up inside)', (
    tester,
  ) async {
    final (s, movie) = await movieSession(tester, frameCount: 6, inFrame: 0);
    await openOn(tester, s, movie);

    await tester.tap(rasterize);
    await tester.pump();
    expect(waitWindow, findsOneWidget, reason: 'the premise: it bakes');
    final dismissField = find.byKey(
      const ValueKey<String>('layer-reference-dismiss-field'),
    );
    expect(dismissField, findsNothing);

    await settle(
      tester,
      () =>
          waitWindow.evaluate().isEmpty &&
          current(s, movie).mediaReference == null,
    );
    expect(dismissField, findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets('two rows baked in one press fill ONE bar — each its own half, '
      'the second from where the first ends', (tester) async {
    final (s, _) = await movieSession(tester, frameCount: 6, inFrame: 0);
    await tester.runAsync(() async {
      final path = '${tempDir.path}${Platform.pathSeparator}second.mov';
      await File(path).writeAsBytes(standInMovieBytes);
      await s.importDoors.importVideoFile(
        path: path,
        settings: const ImportFileSettings(
          mode: ImportFileMode.reference,
          movieParts: MovieParts.picture,
        ),
      );
    });
    final rows = [
      for (final layer in s.requireActiveCut.layers)
        if (isMovieReference(layer)) layer.id,
    ];
    expect(rows, hasLength(2), reason: 'the premise: two takes placed');
    final menuContext = await hostedContext(tester);

    final told = watchTheBar(tester);
    unawaited(
      rasterizeReferenceRows(menuContext, s, [
        for (final row in rows) current(s, row),
      ]),
    );
    await settle(
      tester,
      () =>
          waitWindow.evaluate().isEmpty &&
          rows.every((row) => current(s, row).mediaReference == null),
    );

    // Six cels a row: the first row's third is a quarter of the bar.
    expectOneBar(told, [0.25, 0.5, 0.75, 1]);
    await tester.pumpAndSettle();
  });

  /// [rowId]'s paper squashed by its own transform under a [turn] of its
  /// fx's — a move the row's transform cannot carry (F-374-Q7 ③).
  void sheared(
    EditorSessionManager s,
    LayerId rowId,
    PropertyTrack<double> turn,
  ) => s.cutCommandCoordinator
    ..updateLayerTransformTrack(
      cutId: s.requireActiveCut.id,
      layerId: rowId,
      transformTrack: TransformTrack.empty().copyWith(
        scale: PropertyTrack<CanvasPoint>().withKey(
          0,
          CanvasPoint(x: 1, y: 0.5),
        ),
      ),
    )
    ..updateLayerReferenceFx(
      layerId: rowId,
      fx: TransformTrack.empty().copyWith(rotation: turn),
    );

  testWidgets('a still its transform cannot carry the move of goes behind '
      'the window too, and comes back baked in its own cel (F-374-Q7)', (
    tester,
  ) async {
    final (s, rows) = await sessionWith(tester, ['bg_street.png']);
    final street = rows['bg_street.png']!;
    sheared(s, street, PropertyTrack<double>().withKey(0, 30));
    final cel = current(s, street).frames.single.id;
    final menuContext = await hostedContext(tester);

    unawaited(rasterizeReferenceRows(menuContext, s, [current(s, street)]));
    await tester.pump();
    expect(waitWindow, findsOneWidget);

    await settle(
      tester,
      () =>
          waitWindow.evaluate().isEmpty &&
          current(s, street).mediaReference == null,
    );
    expect(current(s, street).mediaReference, isNull);
    expect(current(s, street).frames.single.id, cel, reason: 'in place');
    await tester.pumpAndSettle();
  });

  // ↩️A cel a position of its block, the ones after the last key with them:
  // the press made thirteen, as the test under this one has it.
  testWidgets('a still its fx MOVES counts what its bake leaves: a cel at '
      'each place it stands', (tester) async {
    final (s, rows) = await sessionWith(tester, ['bg_street.png']);
    final street = rows['bg_street.png']!;
    sheared(
      s,
      street,
      PropertyTrack<double>().withKey(0, 30).withKey(12, 60),
    );
    await openOn(tester, s, street);

    expect(current(s, street).frames, hasLength(1), reason: 'the premise');
    expect(buttonLabel(tester), 'Rasterize Reference · 13 cels');
  });

  testWidgets('🎯a still its fx MOVES where its transform cannot carry it '
      'goes behind the window and comes back an animation layer — a cel '
      'wherever the move changes, the first with its cel\'s name — as ONE '
      'undo (I-120-Q5: 「애니메이션 레이어로, 움직이는 프레임마다 한 장」)', (
    tester,
  ) async {
    final (s, rows) = await sessionWith(tester, ['bg_street.png']);
    final street = rows['bg_street.png']!;
    sheared(
      s,
      street,
      PropertyTrack<double>().withKey(0, 30).withKey(12, 60),
    );
    final before = current(s, street);
    final length = drawingBlocks(
      before.timeline,
    ).fold(0, (sum, block) => sum + block.length);
    expect(length, greaterThan(13), reason: 'the premise');
    final menuContext = await hostedContext(tester);

    unawaited(rasterizeReferenceRows(menuContext, s, [before]));
    await tester.pump();
    expect(waitWindow, findsOneWidget);

    await settle(
      tester,
      () =>
          waitWindow.evaluate().isEmpty &&
          current(s, street).mediaReference == null,
    );
    final baked = current(s, street);
    expect(baked.kind, LayerKind.animation);
    // A turn a frame over 0..12, then held: thirteen pictures.
    expect(baked.frames, hasLength(13));
    expect(baked.frames.first.name, before.frames.single.name);
    expect(
      [
        for (var frame = 0; frame < length; frame += 1)
          exposedFrameIdAt(baked.timeline, frame),
      ],
      [
        for (final cel in baked.frames) cel.id,
        for (var at = 13; at < length; at += 1) baked.frames.last.id,
      ],
    );

    s.undo();
    expect(current(s, street), before);
    await tester.pumpAndSettle();
  });

  testWidgets('🚨a bake its file refuses leaves the row the reference it is, '
      'and says so, naming it (🗣️F-374-Q11 「막고 경고」 — ↩️it said nothing, '
      'card a-linked-still-reference-bake-does-nothing-when-its-cuts-show-'
      'it-apart)', (tester) async {
    final (s, rows) = await sessionWith(tester, ['bg_street.png']);
    final street = rows['bg_street.png']!;
    sheared(
      s,
      street,
      PropertyTrack<double>().withKey(0, 30).withKey(12, 60),
    );
    final before = current(s, street);
    await tester.runAsync(
      () => File(before.mediaReference!.assetPath).delete(),
    );
    final menuContext = await hostedContext(tester);

    unawaited(rasterizeReferenceRows(menuContext, s, [before]));
    await settle(tester, () => leftNotice.evaluate().isNotEmpty);
    expect(current(s, street), before, reason: 'left as it was');
    expect(
      find.descendant(of: leftNotice, matching: find.text(before.name)),
      findsOneWidget,
    );
    await tester.pumpAndSettle();
  });

  testWidgets('🎯a 겸용 copy no key carries the move of, showing the picture '
      'elsewhere, goes behind the window with its row — each use its own '
      'cel, still an image layer — as ONE undo (🗣️I-120-Q22 「링크를 둔 채 '
      '셀을 나눠 굽는다」 · F-572-Q2 「셋 다 행마다 센다」 — ↩️I-120-Q22\'s '
      'option, more than one cel an animation, changed by F-572-Q2 (유저 '
      '11-11) · ↩️F-374-Q11 left it a reference and said why)', (
    tester,
  ) async {
    final (s, rows) = await sessionWith(tester, ['bg_street.png']);
    final street = rows['bg_street.png']!;
    final copy = s.cutCommandCoordinator.linkDuplicateLayer(
      cutId: s.requireActiveCut.id,
      layerId: street,
      insertionIndex: 0,
    );
    sheared(s, copy, PropertyTrack<double>().withKey(0, 30));
    final before = [current(s, street), current(s, copy)];
    final menuContext = await hostedContext(tester);

    unawaited(rasterizeReferenceRows(menuContext, s, [before.first]));
    await tester.pump();
    expect(waitWindow, findsOneWidget);

    await settle(
      tester,
      () =>
          waitWindow.evaluate().isEmpty &&
          current(s, street).mediaReference == null,
    );
    final baked = current(s, street);
    final bakedCopy = current(s, copy);
    expect(bakedCopy.mediaReference, isNull);
    expect([baked.kind, bakedCopy.kind], [
      LayerKind.image,
      LayerKind.image,
    ]);
    expect(baked.frames, hasLength(2));
    expect(
      exposedFrameIdAt(baked.timeline, 0),
      isNot(exposedFrameIdAt(bakedCopy.timeline, 0)),
    );

    s.undo();
    expect([current(s, street), current(s, copy)], before);
    await tester.pumpAndSettle();
  });

  testWidgets('🎯rows of one press — one its transform carries, two baked '
      'behind the window — come back with ONE undo (I-120 ⑥-③: two rows '
      'baked, three undos)', (tester) async {
    final (s, rows) = await sessionWith(tester, [
      'bg_street.png',
      'bg_night.png',
      'bg_park.png',
    ]);
    final pressed = [
      rows['bg_street.png']!,
      rows['bg_night.png']!,
      rows['bg_park.png']!,
    ];
    for (final row in pressed.skip(1)) {
      sheared(s, row, PropertyTrack<double>().withKey(0, 30).withKey(4, 60));
    }
    final before = [for (final row in pressed) current(s, row)];
    final menuContext = await hostedContext(tester);
    final depth = s.historyManager.undoCount;

    unawaited(rasterizeReferenceRows(menuContext, s, before));
    await settle(
      tester,
      () =>
          waitWindow.evaluate().isEmpty &&
          pressed.every((row) => current(s, row).mediaReference == null),
    );
    await tester.pumpAndSettle();
    expect(
      current(s, pressed.last).kind,
      LayerKind.animation,
      reason: '⛔premise: a moving row was baked a cel a frame',
    );
    expect(
      (s.historyManager.undoCount, s.historyManager.gestures.heldSteps),
      (depth + 1, 0),
      reason: 'the press\'s line is up once the press is over',
    );

    s.undo();
    expect([for (final row in pressed) current(s, row)], before);
    await tester.pumpAndSettle();
  });

  test('the pool state is where the file\'s bytes live — carried or linked',
      () {
    final linked = MediaAsset(
      path: 'bg.png',
      name: 'bg.png',
      kind: MediaAssetKind.image,
    );
    expect(mediaAssetPoolState(linked), 'Linked');
    expect(
      mediaAssetPoolState(
        linked.copyWith(
          carriedAs: (
            token: mediaCarryNamed(linked.path, 'c1'),
            modified: null,
          ),
        ),
      ),
      'In the project',
    );
  });
}

final popover = find.byKey(const ValueKey<String>('layer-reference-popover'));

/// The notice over a rasterize that left rows the references they are.
final leftNotice = find.byKey(
  const ValueKey<String>('reference-rasterize-left'),
);

/// The one window heavy work waits behind, as a rasterize puts it up.
final waitWindow = find.byKey(
  const ValueKey<String>('reference-rasterize-progress'),
);
