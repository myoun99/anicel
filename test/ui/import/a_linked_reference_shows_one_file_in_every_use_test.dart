import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart' show defaultCelTileSize;
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/import/import_destination.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/media_asset.dart' show normalizedMediaPath;
import 'package:anicel/src/models/media_reference.dart';
import 'package:anicel/src/models/reference_swap.dart';
import 'package:anicel/src/models/transform_pose.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/services/commands/brush_lift_move_history_command.dart';
import 'package:anicel/src/services/commands/brush_stroke_history_command.dart';
import 'package:anicel/src/services/commands/link_mirror.dart';
import 'package:anicel/src/services/project_lookup.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_cut_thumbnail_store.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️F-374-Q10 (유저 2026-10-17: 「같은 셀을 보는 쓰임을 전부 같이」 —
/// 「겸용컷이니까 다른컷이 바뀌는거는 인지하고있는게 사용자 기준」), asked of a
/// reference row on a 겸용 cut (card a-reference-row-s-swap-and-carry-seem-
/// dead-on-a-linked-cut, 2026-12-16): its uses show ONE cel, so the file
/// that cel is made from is every use's — a swap in one cut points the
/// other at the new file too, as ONE undo step, each use keeping the
/// reference fx it stands the picture at. And what shows a use — its panel
/// picture — hears every change to the cel, made in whichever cut (card
/// a-linked-cut-s-sibling-thumbnail-keeps-the-old-reference-picture).
/// A row's use: the cut it stands in and its id there.
typedef Use = ({CutId cutId, LayerId layerId});

void main() {
  opensTheEnginesScreens();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-linked-ref');
  });

  tearDown(() => deleteTempQuietly(tempDir));

  const red = 0xFF0000FF;
  const blue = 0x0000FFFF;
  const green = 0x00FF00FF;
  const redPixel = [255, 0, 0, 255];
  const bluePixel = [0, 0, 255, 255];
  const greenPixel = [0, 255, 0, 255];


  /// A session whose first cut shows `old.png` (red) through a reference
  /// row, made a 겸용 cut of by the app's verb — standing in the new cut —
  /// with `next.png` (blue, twice the size) on the disk.
  Future<
    ({
      EditorSessionManager s,
      Use source,
      Use copy,
      String old,
      String next,
    })
  >
  linked(WidgetTester tester) async {
    final paths = (await tester.runAsync(
      () async => (
        old: normalizedMediaPath(
          await writeSolidPng(tempDir, 'old.png', rgba: red),
        ),
        next: normalizedMediaPath(
          await writeSolidPng(
            tempDir,
            'next.png',
            width: 16,
            height: 16,
            rgba: blue,
          ),
        ),
      ),
    ))!;
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    await tester.runAsync(() async {
      expect(
        await s.importDoors.importImageFile(
          path: paths.old,
          destination: ImportDestination.activeCutLayer,
          copyIntoProject: false,
        ),
        isTrue,
        reason: '⛔premise: the reference row is placed',
      );
    });
    final sourceCut = s.requireActiveCut.id;
    final row = s.requireActiveCut.layers.firstWhere(
      (layer) => layer.mediaReference?.assetPath == paths.old,
    );
    s.cutVerbs.createLinkedCutFromActiveCut();
    await tester.pump();
    final uses = linkMirrorTargets(
      s.repository.requireProject(),
      cutId: sourceCut,
      layerId: row.id,
    );
    expect(uses, hasLength(2), reason: '⛔premise: the row is linked');
    expect(s.activeCutId, isNot(sourceCut), reason: '⛔premise');
    return (
      s: s,
      source: uses.firstWhere((use) => use.cutId == sourceCut),
      copy: uses.firstWhere((use) => use.cutId == s.activeCutId),
      old: paths.old,
      next: paths.next,
    );
  }

  Layer rowAt(EditorSessionManager s, Use use) =>
      layerAnywhereOrNull(s.repository.requireProject(), use.layerId)!;

  MediaReference referenceOf(EditorSessionManager s, Use use) =>
      rowAt(s, use).mediaReference!;

  /// The RGBA at the middle of each cel [use] shows — clear where no tile
  /// holds anything.
  List<List<int>> centres(EditorSessionManager s, Use use) {
    final project = s.repository.requireProject();
    final cut = cutPositionOf(project, use.cutId)!.cut;
    final row = rowAt(s, use);
    return [
      for (final frame in row.frames)
        () {
          final surface = s.renderCaches.brushFrameStore.bakedSurfaceOrNull(
            s.brushFrameKeyForCut(cut, row.id, PictureId.first(frame.id)),
          );
          final x = cut.canvasSize.width ~/ 2;
          final y = cut.canvasSize.height ~/ 2;
          final size = surface?.tileSize ?? 1;
          final tile = surface?.tiles.entries
              .where((e) => e.key.x == x ~/ size && e.key.y == y ~/ size)
              .firstOrNull
              ?.value;
          if (tile == null) {
            return const [0, 0, 0, 0];
          }
          final at = ((y % size) * size + (x % size)) * 4;
          return tile.pixels.sublist(at, at + 4);
        }(),
    ];
  }

  /// The reference fx of [use] standing the picture somewhere of its own —
  /// its pixels left where they are laid (F-374-Q1).
  void moveTheFxOf(EditorSessionManager s, Use use) {
    final reference = referenceOf(s, use);
    final pose = reference.pose;
    s.repository.updateLayers({
      use.layerId: (layer) => layer.copyWith(
        mediaReference: reference.copyWith(
          pose: TransformPose(
            center: CanvasPoint(
              x: pose.center.x + 30,
              y: pose.center.y + 20,
            ),
            scaleX: pose.scaleX,
            scaleY: pose.scaleY,
            rotationDegrees: pose.rotationDegrees,
          ),
          laid: reference.laid,
        ),
      ),
    });
  }

  testWidgets('🚨a swap in the 겸用 cut points EVERY use at the new file and '
      'its picture size — each keeping the fx it stands the picture at — '
      'and ONE undo puts every use back', (tester) async {
    final (:s, :source, :copy, :old, :next) = await linked(tester);
    moveTheFxOf(s, copy);
    final sourcePose = referenceOf(s, source).pose;
    final copyPose = referenceOf(s, copy).pose;
    expect(copyPose, isNot(sourcePose), reason: '⛔premise: apart');
    final oldSize = referenceOf(s, source).pictureSize;

    final answer = await tester.runAsync(
      () => s.importDoors.swapReference(layerIds: [copy.layerId], path: next),
    );
    expect(answer?.single, isA<ReferenceLaid>());

    for (final use in [source, copy]) {
      expect(referenceOf(s, use).assetPath, next, reason: '$use');
      expect(
        referenceOf(s, use).pictureSize,
        referenceOf(s, copy).pictureSize,
        reason: '$use: the size of the picture the cel shows',
      );
      expect(centres(s, use), everyElement(bluePixel), reason: '$use');
    }
    expect(referenceOf(s, copy).pictureSize, isNot(oldSize), reason: 'premise');
    expect(referenceOf(s, source).pose, sourcePose, reason: 'its own fx');
    expect(referenceOf(s, copy).pose, copyPose, reason: 'its own fx');

    s.undo();
    await tester.pump();
    for (final use in [source, copy]) {
      expect(referenceOf(s, use).assetPath, old, reason: '$use');
      expect(referenceOf(s, use).pictureSize, oldSize, reason: '$use');
      expect(centres(s, use), everyElement(redPixel), reason: '$use');
    }
    expect(referenceOf(s, source).pose, sourcePose);
    expect(referenceOf(s, copy).pose, copyPose);

    s.redo();
    await tester.pump();
    for (final use in [source, copy]) {
      expect(referenceOf(s, use).assetPath, next, reason: '$use');
    }
    // What the session's caches take up after it, on the test's clock.
    await tester.pump(Duration.zero);
  });

  testWidgets('🚨read again from the file the OTHER use names, the cel '
      'keeps the picture the swap gave it', (tester) async {
    final (:s, :source, :copy, old: _, :next) = await linked(tester);
    await tester.runAsync(
      () => s.importDoors.swapReference(layerIds: [copy.layerId], path: next),
    );
    s.selectCut(source.cutId);
    await tester.pump();

    // The refresh the source's reference window presses: the file it names.
    final named = referenceOf(s, source).assetPath;
    await tester.runAsync(() => s.importDoors.readAgainFrom({named}));

    for (final use in [source, copy]) {
      expect(centres(s, use), everyElement(bluePixel), reason: '$use');
    }
  });

  testWidgets('🚨a file read again draws the 겸용 cel ONCE — one undo takes '
      'the new picture away from every use', (tester) async {
    final (:s, :source, :copy, :old, next: _) = await linked(tester);
    await tester.runAsync(() => writeSolidPng(tempDir, 'old.png', rgba: green));

    await tester.runAsync(() => s.importDoors.readAgainFrom({old}));
    for (final use in [source, copy]) {
      expect(centres(s, use), everyElement(greenPixel), reason: '$use');
    }

    s.undo();
    await tester.pump();
    for (final use in [source, copy]) {
      expect(centres(s, use), everyElement(redPixel), reason: '$use');
    }
    // What the session's caches take up after it, on the test's clock.
    await tester.pump(Duration.zero);
  });

  group('🚨the panel picture of the OTHER use hears the cel change', () {
    StoryboardCutThumbnailStore storeOf(EditorSessionManager s) {
      final store = StoryboardCutThumbnailStore(
        originalSize: () => const ui.Size(1920, 1080),
        render: (_, _, _, _) async => throw UnimplementedError(),
        invalidationHub: s.renderCaches.cacheInvalidationHub,
      );
      addTearDown(store.dispose);
      return store;
    }

    Cut cutOf(EditorSessionManager s, Use use) =>
        cutPositionOf(s.repository.requireProject(), use.cutId)!.cut;

    testWidgets('a swap made in the 겸용 cut, and its undo', (tester) async {
      final (:s, :source, :copy, old: _, :next) = await linked(tester);
      final store = storeOf(s);
      // What the picture is made of, the cut's model aside: the cel's
      // edits alone ([StoryboardCutThumbnailStore] keys them by cut).
      Object madeOfSource() => store.thumbnails.madeOf(cutOf(s, source), 0);
      final before = madeOfSource();

      await tester.runAsync(
        () => s.importDoors.swapReference(layerIds: [copy.layerId], path: next),
      );
      final swapped = madeOfSource();
      expect(swapped, isNot(before));

      s.undo();
      await tester.pump();
      expect(madeOfSource(), isNot(swapped), reason: 'the undo too');
      // What the session's caches take up after it, on the test's clock.
      await tester.pump(Duration.zero);
    });

    // Every surface a pen, a move, an undo and a redo replace leaves the
    // canvas's coordinator through ONE door (`_invalidateBrushFrame`),
    // at the key of the cut it was made in.
    testWidgets('a stroke and a confirmed move made in the 겸용 cut, and '
        'the undo of each', (tester) async {
      final (:s, :source, :copy, old: _, next: _) = await linked(tester);
      final store = storeOf(s);
      final hub = s.renderCaches.cacheInvalidationHub;
      final drawnIn = cutOf(s, copy);
      final row = rowAt(s, copy);
      final key = s.brushFrameKeyForCut(
        drawnIn,
        row.id,
        PictureId.first(row.frames.first.id),
      );
      final coordinator = BrushFrameEditingCoordinator(
        initialFrameKey: key,
        frameStore: s.renderCaches.brushFrameStore,
        sessionStore: BrushFrameEditSessionStore(
          canvasSize: drawnIn.canvasSize,
          tileSize: defaultCelTileSize,
        ),
        historyPolicy: const BrushHistoryPolicy(),
      );
      s.pixelEditing.coordinator = coordinator;
      final dab = BrushDab(
        center: CanvasPoint(x: 2, y: 2),
        color: 0xFF2244CC,
        size: 3,
        opacity: 1,
        flow: 1,
        hardness: 1,
        tipShape: BrushTipShape.round,
        pressure: 1,
        sequence: 0,
      );

      Future<void> heardIn(String what, void Function() edit) async {
        final before = store.thumbnails.madeOf(cutOf(s, source), 0);
        edit();
        await tester.pump();
        expect(
          store.thumbnails.madeOf(cutOf(s, source), 0),
          isNot(before),
          reason: '$what: the source cut — not the one it was made in — '
              'shows the same cel',
        );
      }

      await heardIn(
        'a stroke',
        () => s.historyManager.execute(
          BrushStrokeHistoryCommand.of(
            coordinator: coordinator,
            strokeData: BrushStrokeCommitData(sourceDabs: [dab]),
            cacheInvalidationSink: hub,
          )!,
        ),
      );
      await heardIn('its undo', s.undo);
      await heardIn(
        'a confirmed move',
        () => s.historyManager.execute(
          BrushLiftMoveHistoryCommand(
            coordinator: coordinator,
            frameKey: key,
            landingDabs: [dab],
            cacheInvalidationSink: hub,
          ),
        ),
      );
      await heardIn('its undo', s.undo);
      // What the session's caches take up after it, on the test's clock.
      await tester.pump(Duration.zero);
    });
  });
}
