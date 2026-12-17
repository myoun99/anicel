import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/attached_layer_mount.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/media_asset.dart' show MediaFitMode;
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/services/brush_frame_store.dart'
    show CelUnreadableNow;
import 'package:anicel/src/services/import/media_import_planner.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/rasterize_reference_rows.dart';
import 'package:anicel/src/ui/timeline/reference_lane_policy.dart'
    show referencePositionLaneId;

import '../../helpers/a_canvas_standing_on_a_frame.dart'
    show opensTheEnginesScreens;
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';

/// 🚨Card an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read
/// ⑤ (공통's reading 12-17): a rasterize that bakes a reference where its
/// fx stands it read its cels as none where one would not read — that cel
/// left unmoved and the reference let go all the same, a picture standing
/// where the row never showed it, told to no one. 🗣️-Q3 a (유저 2026-12-17:
/// 「다시 읽기 = 마저 한다 · 버튼 둘(취소 · 다시 읽기)」): the press reads
/// every picture it draws of first — the row's cels, the cels of a row
/// riding it — and one that would not read asks before any row lets go.
void main() {
  opensTheEnginesScreens();

  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-unread-raster');
  });

  tearDown(() => deleteTempQuietly(tempDir));

  Layer current(EditorSessionManager s, LayerId id) =>
      s.requireActiveCut.layers.firstWhere((layer) => layer.id == id);

  /// [name], a 100×60 red picture, placed 1:1 as a reference.
  Future<LayerId> placedFile(EditorSessionManager s, String name) async {
    expect(
      await s.importDoors.importImageFile(
        path: await writeSolidPng(
          tempDir,
          name,
          width: 100,
          height: 60,
          rgba: 0xFF0000FF,
        ),
        destination: ImportDestination.activeCutLayer,
        copyIntoProject: false,
        fit: MediaFitMode.none,
      ),
      isTrue,
    );
    return s.requireActiveCut.layers
        .firstWhere((l) => l.mediaReference?.assetPath.endsWith(name) ?? false)
        .id;
  }

  /// A paper its reference fx moved and left standing — a rasterize bakes
  /// its cels where it stands it (H86) — with a sheet riding it, a drawing
  /// row of its own; and a still paper standing where it was laid, which a
  /// rasterize lets go by keys.
  Future<({EditorSessionManager s, LayerId paper, LayerId sheet, LayerId still})>
  placed(WidgetTester tester) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.playbackRig.prerenderScheduler.beginInputHold();
    late LayerId paper;
    late LayerId sheet;
    late LayerId still;
    await tester.runAsync(() async {
      paper = await placedFile(s, 'paper.png');
      sheet = await placedFile(s, 'sheet.png');
      still = await placedFile(s, 'still.png');
    });
    s.editingCanvas.rasterizeLayerReferences([sheet]);
    s.cutCommandCoordinator.setLayerAttachment(
      cutId: s.requireActiveCut.id,
      attach: LayerAttachDrop(
        mounts: [
          (layerId: sheet, baseId: paper, placement: AttachedPlacement.above),
        ],
      ),
    );
    s.laneVerbs.setLaneValueAt(
      paper,
      referencePositionLaneId,
      0,
      '1200, 827',
      frameIsGlobal: false,
      description: 'Edit Position',
      scaleLinked: false,
    );
    return (s: s, paper: paper, sheet: sheet, still: still);
  }

  /// Every cel of [s]'s cut parked cold as it is, and [row]'s first cel's
  /// park away a moment: how to bring it back, and its key.
  ({BrushFrameKey key, void Function() back}) away(
    EditorSessionManager s,
    LayerId row,
  ) {
    final store = s.renderCaches.brushFrameStore;
    final cut = s.requireActiveCut;
    final parked = <BrushFrameKey, BitmapSurface>{};
    for (final layer in cut.layers) {
      for (final frame in layer.frames) {
        final key = s.brushFrameKeyForCut(cut, layer.id, frame.id);
        if (store.bakedSurfaceOrNull(key) case final surface?) {
          parked[key] = surface;
        }
      }
    }
    final key = s.brushFrameKeyForCut(
      cut,
      row,
      current(s, row).frames.first.id,
    );
    expect(parked, contains(key), reason: '⛔premise: the row holds a cel');
    parkCold(store, parked);
    final path = store.bakedSnapshotForSave().cold[key]!.filePath;
    final gone = File(path).renameSync('$path.away');
    void back() {
      if (gone.existsSync()) {
        gone.renameSync(path);
      }
    }

    addTearDown(back);
    return (key: key, back: back);
  }

  /// A context under an app, for a press that puts a window up.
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

  Finder way(String key) => find.byKey(ValueKey<String>('unread-cel-$key'));

  /// RASTERIZE pressed on [rows], up to the window over a picture it would
  /// not read — nothing of the press let go while it asks.
  Future<Project> asked(
    WidgetTester tester,
    EditorSessionManager s,
    List<LayerId> rows,
  ) async {
    final context = await hostedContext(tester);
    final before = s.repository.requireProject();
    await tester.runAsync(() async {
      unawaited(
        rasterizeReferenceRows(context, s, [
          for (final row in rows) current(s, row),
        ]),
      );
    });
    expect(
      await settleAsync(
        tester,
        () => way('read-again').evaluate().isNotEmpty,
        step: const Duration(milliseconds: 20),
      ),
      isTrue,
      reason: 'the press asks of the picture',
    );
    expect(way('cancel'), findsOneWidget, reason: 'its two ways');
    expect(
      identical(s.repository.requireProject(), before),
      isTrue,
      reason: 'nothing of the press let go while it asks',
    );
    return before;
  }

  for (final (whose, of) in [
    ('the paper\'s own cel', (({LayerId paper, LayerId sheet}) r) => r.paper),
    ('the cel of the sheet riding it', (({LayerId paper, LayerId sheet}) r) =>
        r.sheet),
  ]) {
    testWidgets('🚨a paper baked where it stands, $whose away: the press '
        'asks, nothing lets go — and read again once it is back, it '
        'rasterizes', (tester) async {
      final (:s, :paper, :sheet, still: _) = await placed(tester);
      final missing = away(s, of((paper: paper, sheet: sheet)));
      await asked(tester, s, [paper]);
      expect(current(s, paper).mediaReference, isNotNull);

      missing.back();
      await tester.tap(way('read-again'));
      expect(
        await settleAsync(
          tester,
          () =>
              way('read-again').evaluate().isEmpty &&
              find
                  .byKey(const ValueKey<String>('reference-rasterize-progress'))
                  .evaluate()
                  .isEmpty &&
              current(s, paper).mediaReference == null,
          step: const Duration(milliseconds: 20),
        ),
        isTrue,
        reason: 'read, the press carried on to its end',
      );
      expect(
        s.renderCaches.brushFrameStore.readsAgainOf(missing.key),
        1,
        reason: 'read again where it is kept',
      );
    });

    testWidgets('a paper baked where it stands, $whose away, cancelled at the '
        'window: nothing of the press lets go', (tester) async {
      final (:s, :paper, :sheet, still: _) = await placed(tester);
      final missing = away(s, of((paper: paper, sheet: sheet)));
      final before = await asked(tester, s, [paper]);

      await tester.tap(way('cancel'));
      expect(
        await settleAsync(
          tester,
          () => way('cancel').evaluate().isEmpty,
          step: const Duration(milliseconds: 20),
        ),
        isTrue,
      );
      missing.back();
      expect(identical(s.repository.requireProject(), before), isTrue);
    });
  }

  testWidgets('🚨a still paper let go by keys in the same press waits for '
      'the paper whose cel would not read: neither lets go while it asks', (
    tester,
  ) async {
    final (:s, :paper, sheet: _, :still) = await placed(tester);
    away(s, paper);
    await asked(tester, s, [still, paper]);
    expect(
      current(s, still).mediaReference,
      isNotNull,
      reason: 'the keyed row waits too: the press reads first',
    );
    await tester.tap(way('cancel'));
    await settleAsync(
      tester,
      () => way('cancel').evaluate().isEmpty,
      step: const Duration(milliseconds: 20),
    );
  });

  // ↩️It read such a cel as none — the bake went on without it.
  testWidgets('🚨the bake itself reads its cels strictly: one that would not '
      'read stops it, the reference kept — whatever read before it', (
    tester,
  ) async {
    final (:s, :paper, sheet: _, still: _) = await placed(tester);
    away(s, paper);
    final before = s.repository.requireProject();
    Object? thrown;
    await tester.runAsync(() async {
      try {
        await s.importDoors.bakeReferenceAsSeen(
          cutId: s.requireActiveCut.id,
          layerId: paper,
        );
      } on CelUnreadableNow catch (unread) {
        thrown = unread;
      }
    });
    expect(thrown, isA<CelUnreadableNow>());
    expect(identical(s.repository.requireProject(), before), isTrue);
  });
}
