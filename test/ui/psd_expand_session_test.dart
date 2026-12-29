import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/services/import/import_layer_spot.dart';
import 'package:anicel/src/services/import/media_import_planner.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../helpers/psd_fixture.dart';
import '../helpers/temp_dir.dart';

/// EXPAND, end to end: a real `.psd` on disk becomes layers — in a folder of
/// its name where they join a cut — whose cels live in the brush-frame
/// store like drawn ones, and ONE undo takes the whole thing back out.
///
/// The real IO and codec work runs inside `tester.runAsync` — the fake-async
/// zone never completes a file future.
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-psd-expand');
  });

  tearDown(() => deleteTempQuietly(tempDir));

  /// A two-layer document with a group around the upper one.
  Future<String> writePsd({String name = 'BG_a12.psd'}) async {
    final bytes = buildPsd(
      width: 8,
      height: 8,
      layers: [
        PsdTestLayer(
          name: 'under',
          left: 0,
          top: 0,
          right: 8,
          bottom: 8,
          planes: psdSolidPlanes(8, 8, [10, 20, 30]),
        ),
        PsdTestLayer(
          name: '</Layer group>',
          left: 0,
          top: 0,
          right: 0,
          bottom: 0,
          sectionType: 3,
          planes: const [],
        ),
        PsdTestLayer(
          name: 'inside',
          left: 2,
          top: 2,
          right: 6,
          bottom: 6,
          opacity: 128,
          planes: psdSolidPlanes(4, 4, [200, 100, 50]),
        ),
        PsdTestLayer(
          name: 'BOOK',
          left: 0,
          top: 0,
          right: 0,
          bottom: 0,
          sectionType: 1,
          planes: const [],
        ),
      ],
      compositePlanes: [
        Uint8List(64),
        Uint8List(64),
        Uint8List(64),
      ],
    );
    final file = File('${tempDir.path}${Platform.pathSeparator}$name');
    await file.writeAsBytes(bytes);
    return file.path;
  }

  testWidgets('a PSD joining a cut expands into ONE folder of layers, cels '
      'baked, one undo takes it all back', (tester) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final cut = s.activeCutOrNull!;
    final layersBefore = cut.layers.length;

    final warnings = await tester.runAsync(() async {
      final path = await writePsd();
      return s.importDoors.importPsdExpanded(
        path: path,
        destination: ImportDestination.activeCutLayer,
      );
    });

    expect(warnings, isNotNull);
    expect(
      s.mediaPool.mediaAssets,
      isEmpty,
      reason: 'the stack is baked, so its file registers nothing (F-282-Q6, '
          '유저 2026-10-09: 구우면 풀에 안 남긴다 — ↩️「구워도 풀에 남음」)',
    );
    final after = s.activeCutOrNull!;
    final added = after.layers.where(
      (layer) => !cut.layers.any((before) => before.id == layer.id),
    );
    expect(added, hasLength(layersBefore == after.layers.length ? 0 : 4));

    final root = added.firstWhere((layer) => layer.name == 'BG_a12');
    expect(root.kind, LayerKind.folder);
    final book = added.firstWhere((layer) => layer.name == 'BOOK');
    expect(book.folderId, root.id);
    final inside = added.firstWhere((layer) => layer.name == 'inside');
    expect(inside.folderId, book.id);
    expect(inside.opacity, closeTo(128 / 255, 0.01));
    final under = added.firstWhere((layer) => layer.name == 'under');
    expect(under.folderId, root.id);
    expect(under.kind, LayerKind.image);

    // The pixels are in the store, which is what makes an imported cel
    // indistinguishable from a drawn one everywhere downstream.
    expect(
      s.renderCaches.brushFrameStore.bakedSurfaceOrNull(
        s.brushFrameKeyForCut(
          after,
          under.id,
          PictureId.first(under.frames.single.id),
        ),
      ),
      isNotNull,
    );

    s.undo();
    final undone = s.activeCutOrNull!;
    expect(undone.layers.length, layersBefore);
    expect(
      undone.layers.any((layer) => layer.name == 'BG_a12'),
      isFalse,
    );
    await tester.pumpAndSettle();
  });

  testWidgets('🚨its rows\' pictures are told of ONCE as they land, however '
      'many rows it has', (tester) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final store = s.renderCaches.brushFrameStore;
    final told = <String>[];
    store.celPixelRevision.addListener(() => told.add('pixels'));
    store.celContentRevision.addListener(
      () => told.add('${store.celsLastCrossed.length} drawn'),
    );
    await tester.runAsync(
      () async => s.importDoors.importPsdExpanded(
        path: await writePsd(),
        destination: ImportDestination.activeCutLayer,
      ),
    );
    expect(told, ['pixels', '2 drawn']);
    await tester.pumpAndSettle();
  });

  testWidgets('a flattened document has no stack to expand and says so',
      (tester) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);

    final warnings = await tester.runAsync(() async {
      final bytes = buildPsd(
        width: 4,
        height: 4,
        compositePlanes: [
          Uint8List(16),
          Uint8List(16),
          Uint8List(16),
        ],
      );
      final file = File('${tempDir.path}${Platform.pathSeparator}flat.psd');
      await file.writeAsBytes(bytes);
      return s.importDoors.importPsdExpanded(
        path: file.path,
        destination: ImportDestination.activeCutLayer,
      );
    });

    expect(warnings, isNull);
    await tester.pumpAndSettle();
  });

  testWidgets('expanding into a NEW CUT lands a cut holding the stack bare: '
      'the cut is the file, so no folder of its name (F-422)', (tester) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final cutsBefore = s.repository.requireProject().tracks.first.cuts.length;

    await tester.runAsync(() async {
      final path = await writePsd();
      return s.importDoors.importPsdExpanded(
        path: path,
        destination: ImportDestination.newCut,
      );
    });

    final cuts = s.repository.requireProject().tracks.first.cuts;
    expect(cuts.length, cutsBefore + 1);
    final cut = cuts.firstWhere((c) => c.name == 'BG_a12');
    expect(
      (cut.canvasSize.width, cut.canvasSize.height),
      (8, 8),
      reason: 'a NEW cut is made at the document\'s own size',
    );
    expect(
      [
        for (final layer in cut.layers)
          if (layer.kind == LayerKind.folder) layer.name,
      ],
      ['BOOK'],
      reason: 'the group the file has, and no folder it does not',
    );
    for (final name in ['under', 'BOOK']) {
      final row = cut.layers.firstWhere((layer) => layer.name == name);
      expect(row.folderId, isNull, reason: name);
    }
    await tester.pumpAndSettle();
  });

  testWidgets('a cut made for a bundle is of the size said of it, and not the '
      'document\'s — its stack bare in it all the same', (tester) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    const said = CanvasSize(width: 20, height: 12);
    await tester.runAsync(() async {
      final path = await writePsd();
      return s.importDoors.importPsdExpanded(
        path: path,
        destination: ImportDestination.newCut,
        spot: const NewCutOfASizeSpot(said),
      );
    });

    final cut = s.repository.requireProject().tracks.first.cuts.firstWhere(
      (cut) => cut.name == 'BG_a12',
    );
    expect(cut.canvasSize, said);
    final under = cut.layers.firstWhere((layer) => layer.name == 'under');
    expect(under.folderId, isNull);
    expect(
      s.renderCaches.brushFrameStore
          .bakedSurfaceOrNull(
            s.brushFrameKeyForCut(
              cut,
              under.id,
              PictureId.first(under.frames.single.id),
            ),
          )
          ?.canvasSize,
      said,
    );
    await tester.pumpAndSettle();
  });

  testWidgets('a PSD let go on the canvas standing on a folder goes INSIDE '
      'it, and you stand on what it made (F-492)', (tester) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.layerStack.addLayerOfKind(LayerKind.folder);
    final folder = s.activeLayer!;
    expect(folder.kind, LayerKind.folder, reason: 'the premise: on it');
    final before = {for (final layer in s.activeCutOrNull!.layers) layer.id};

    await tester.runAsync(() async {
      final path = await writePsd();
      return s.importDoors.importPsdExpanded(
        path: path,
        destination: ImportDestination.activeCutLayer,
        spot: const AboveActiveLayerSpot(),
      );
    });

    final layers = s.activeCutOrNull!.layers;
    final root = layers.firstWhere((layer) => layer.name == 'BG_a12');
    expect(root.folderId, folder.id);
    expect(folderStructureProblem(layers), isNull);
    expect(before, isNot(contains(s.activeLayerId)));
    expect(s.activeLayer!.kind, isNot(LayerKind.folder));
    await tester.pumpAndSettle();
  });
}
