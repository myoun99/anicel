import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/media_folder.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/import/import_layer_spot.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/media/media_asset_drag_data.dart';
import 'package:anicel/src/ui/media/media_pool_panel.dart';
import 'package:anicel/src/ui/media/media_pool_picks.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:anicel/src/ui/widgets/owning_draggable.dart';

import '../../helpers/reference_to.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/three_frame_gif.dart';
import '../../helpers/wait_window.dart';

/// 🗣️F-702-Q3 (유저 2026-12-13): 「고른 것 전부를 풀의 순서대로 이어 놓기
/// (프리미어처럼)」 — the picks a drag lifts land one after another, each
/// where the last ended, and one undo takes them all. Q9: 「파일마다 하나씩
/// — 새 레이어 · 새 컷은 풀 순서대로 여럿, 참조 행은 잡은 파일 하나」. Q10:
/// 「받을 수 있는 파일만 이어 놓고 나머지는 건너뜀」.
void main() {
  group('what a drag of the picks carries', () {
    test('the files in the pool\'s order, the held one in its place, and '
        'no folder', () {
      const folder = MediaFolderId('f');
      const data = MediaAssetDragData(
        path: 'b.png',
        name: 'b',
        lifted: [
          MediaPoolFileItem('a.png'),
          MediaPoolFolderItem(folder),
          MediaPoolFileItem('b.png'),
          MediaPoolFileItem('c.png'),
        ],
      );
      expect(data.files, ['a.png', 'b.png', 'c.png']);
      expect(data.dropped.held, 'b.png');
      expect(data.dropped.files, ['a.png', 'b.png', 'c.png']);
      expect(data.withIt, {
        const MediaPoolFileItem('a.png'),
        const MediaPoolFolderItem(folder),
        const MediaPoolFileItem('c.png'),
      }, reason: 'the pool\'s own moves take the rest beside it');
    });

    test('a drag of one file carries that file', () {
      const data = MediaAssetDragData(path: 'a.png', name: 'a');
      expect(data.files, ['a.png']);
      expect(data.withIt, isEmpty);
    });

    testWidgets('picked the other way round, the pool lifts them in its own '
        'order (-Q3 「풀의 순서대로」)', (tester) async {
      final a = MediaAsset(path: 'C:/m/a.png', name: 'a');
      final b = MediaAsset(path: 'C:/m/b.png', name: 'b');
      final c = MediaAsset(path: 'C:/m/c.png', name: 'c');
      final picks = MediaPoolPicks(claim: () {});
      addTearDown(picks.dispose);
      picks.items.value = [
        MediaPoolFileItem(c.path),
        MediaPoolFileItem(a.path),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaPoolPanel(
              assets: [a, b, c],
              picks: picks,
              usesOf: (_) => const [],
              onRenameAsset: (_, _) {},
              onRelinkAsset: (_, _, _) {},
              onRemoveAsset: (_) {},
              onPromoteAsset: (_) async => false,
              onExportAssetWav: (_) async => false,
            ),
          ),
        ),
      );
      final data = tester
          .widget<OwningDraggable<MediaAssetDragData>>(
            find.byKey(ValueKey<String>('media-asset-row-${c.path}')),
          )
          .data!;
      expect(data.files, [a.path, c.path]);
      expect(data.dropped.held, c.path);
    });
  });

  group('where the next file goes', () {
    test('after a row\'s new frames, after an SE block, after a new cut — '
        'and a gap between rows is its own', () {
      const row = LayerId('row');
      expect(
        const RowFramesSpot(layerId: row, frameIndex: 6).following(3),
        const RowFramesSpot(layerId: row, frameIndex: 9),
      );
      expect(
        const SeCellSpot(
          layerId: row,
          trackFrame: 30,
          shownCell: 6,
        ).following(4),
        const SeCellSpot(layerId: row, trackFrame: 34, shownCell: 10),
      );
      expect(
        const NewCutSpot(index: 2, leadingGapFrames: 5).following(24),
        const NewCutSpot(index: 3, leadingGapFrames: 0),
        reason: 'right against the cut laid',
      );
      expect(const LayerSlotSpot(1).following(24), const LayerSlotSpot(1));
    });

    test('each file asked alone: the ones that land, in order, and the '
        'spot a row is made at over a sound\'s rule', () {
      const dropped = (held: 'b', files: ['s1', 'p1', 's2', 'p2', 'x']);
      final landing = landingOfEach(dropped, (path) => switch (path) {
        's1' || 's2' => const AboveActiveLayerSpot(),
        'p1' || 'p2' => const LayerSlotSpot(2),
        _ => null,
      });
      expect(landing?.files, ['s1', 'p1', 's2', 'p2']);
      expect(landing?.spot, const LayerSlotSpot(2));
      expect(
        landingOfEach(dropped, (_) => null),
        isNull,
        reason: 'none lands — the chip is refused',
      );
    });
  });

  group('the session', () {
    EditorSessionManager session(
      List<Layer> rows, {
      List<MediaAsset> pool = const [],
    }) {
      final project = createDefaultProject().copyWith(mediaAssets: pool);
      final s = EditorSessionManager(initialProject: project);
      addTearDown(s.dispose);
      for (final row in rows) {
        s.repository.insertLayer(cutId: s.requireActiveCut.id, layer: row);
      }
      return s;
    }

    Layer drawingRow(EditorSessionManager s) => s.requireActiveCut.layers
        .firstWhere((layer) => layer.kind == LayerKind.animation);

    test('a reference row takes the file held, and that one alone (-Q9)', () {
      const id = LayerId('ref');
      final s = session([
        Layer(
          id: id,
          name: 'BG',
          kind: LayerKind.image,
          mediaReference: referenceTo('/pool/bg.png'),
          frames: [
            Frame(id: const FrameId('bg'), duration: 1, filePicture: 0),
          ],
          timeline: {
            0: const TimelineExposure.drawing(FrameId('bg'), length: 24),
          },
        ),
      ]);
      final drop = s.mediaDropOf(id, 0, (
        held: '/pool/other.png',
        files: ['/pool/first.png', '/pool/other.png'],
      ));
      expect(drop?.spot, const ReferenceSwapSpot(id));
      expect(drop?.files, ['/pool/other.png']);
    });

    test('a picture row takes the pictures and leaves the sound (-Q10)', () {
      final s = session(const []);
      final row = drawingRow(s);
      final drop = s.mediaDropOf(row.id, 4, (
        held: '/pool/b.png',
        files: ['/pool/a.png', '/pool/tick.wav', '/pool/b.png'],
      ));
      expect(drop?.spot, RowFramesSpot(layerId: row.id, frameIndex: 4));
      expect(drop?.files, ['/pool/a.png', '/pool/b.png']);
    });

    test('held over a row, the silhouette is every file\'s cells one after '
        'another', () {
      final s = session(
        const [],
        pool: [
          MediaAsset(
            path: '/pool/walk.png',
            name: 'walk',
            kind: MediaAssetKind.image,
            frameCount: 4,
          ),
          MediaAsset(
            path: '/pool/run.png',
            name: 'run',
            kind: MediaAssetKind.image,
            frameCount: 2,
          ),
        ],
      );
      final row = drawingRow(s);
      s.showMediaPlacement(row.id, 3, (
        held: '/pool/walk.png',
        files: ['/pool/walk.png', '/pool/run.png'],
      ));
      final preview = s.dragPreview.value as MediaPlacementPreview?;
      expect(
        preview?.silhouette,
        (layerId: row.id, startIndex: 3, endIndexExclusive: 9),
        reason: 'four cells, then two',
      );
    });

    test('held over the layer area, a row a file, the first on top, each '
        'its own (-Q9)', () {
      final s = session(const []);
      s.showLayerPlacement(s.requireActiveCut.layers, 0, (
        held: '/pool/b.png',
        files: ['/pool/a.png', '/pool/tick.wav', '/pool/b.png'],
      ));
      final rows = (s.dragPreview.value as MediaPlacementPreview?)
          ?.silhouetteRows;
      expect([for (final row in rows ?? const <Layer>[]) row.name], [
        'a',
        'b',
      ], reason: 'the sound makes no row here');
      expect({for (final row in rows!) row.id}, hasLength(2));
    });
  });

  group('let go', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('anicel-many-drop');
    });

    tearDown(() => deleteTempQuietly(tempDir));

    EditorSessionManager session() {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      return s;
    }

    Future<void> place(
      WidgetTester tester,
      EditorSessionManager s,
      List<String> paths,
      ImportLayerSpot spot,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ImportDialog(
              session: s,
              initialPaths: paths,
              placeOnly: true,
              spot: spot,
            ),
          ),
        ),
      );
      await settleLoadedPages(tester);
      await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
      await pumpPastTheWaitWindow(tester);
    }

    testWidgets('on a row\'s frames, each file where the last ended, in the '
        'order given — and one undo takes them all', (tester) async {
      final s = session();
      final row = s.requireActiveCut.layers.firstWhere(
        (layer) => layer.kind == LayerKind.animation,
      );
      final before = s.layerById(row.id)!;
      final paths = await tester.runAsync(
        () async => [
          // Three equal frames fold into ONE cel held three cells.
          await writeThreeFrameGif(
            tempDir,
            'hold.gif',
            colours: const [0x000000, 0x000000],
          ),
          await writeSolidPng(tempDir, 'b.png'),
        ],
      );

      await place(
        tester,
        s,
        paths!,
        RowFramesSpot(layerId: row.id, frameIndex: 6),
      );

      final after = s.layerById(row.id)!;
      expect(after.timeline[6]?.length, 3, reason: 'the GIF first');
      expect(after.timeline[9]?.length, 1, reason: 'then the picture');
      s.undo();
      expect(s.layerById(row.id)!.timeline, before.timeline);
      await tester.pumpAndSettle();
    });

    testWidgets('on the layer area, a new row a file, the first on top '
        '(-Q9)', (tester) async {
      final s = session();
      final paths = await tester.runAsync(
        () async => [
          await writeSolidPng(tempDir, 'a.png'),
          await writeSolidPng(tempDir, 'b.png'),
        ],
      );
      final spot = s.layerSlotSpotFor(
        s.requireActiveCut.layers,
        0,
        paths!.first,
      )!;

      await place(tester, s, paths, spot);

      final names = [for (final layer in s.requireActiveCut.layers) layer.name];
      expect(names.indexOf('a'), names.indexOf('b') + 1, reason: 'a over b');
      await tester.pumpAndSettle();
    });

    testWidgets('on the storyboard\'s frames, a new cut a file, one after '
        'another (-Q9)', (tester) async {
      final s = session();
      final cuts = s.activeTrack.cuts.length;
      final paths = await tester.runAsync(
        () async => [
          await writeSolidPng(tempDir, 'a.png'),
          await writeSolidPng(tempDir, 'b.png'),
        ],
      );

      await place(
        tester,
        s,
        paths!,
        NewCutSpot(index: cuts, leadingGapFrames: 0),
      );

      expect([for (final cut in s.activeTrack.cuts.skip(cuts)) cut.name], [
        'a',
        'b',
      ]);
      await tester.pumpAndSettle();
    });
  });
}
