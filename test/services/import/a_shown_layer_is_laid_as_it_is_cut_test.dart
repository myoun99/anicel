import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/import/media_import_planner.dart';
import 'package:anicel/src/services/import/psd_expand_import.dart';

import '../../helpers/psd_fixture.dart';
import '../../helpers/shells_with_no_bytes.dart';

/// Card a-layered-psds-layers-are-cut-one-after-another (검증/서피스
/// 2026-12-26): a stack's cels all come up in one frame, and that frame put
/// every tile of every layer on the engine at once — what asked the engine
/// anything next waited behind them all. Each the stack shows is handed over
/// as it is cut.
void main() {
  PsdTestLayer raster(String name, {bool hidden = false}) => PsdTestLayer(
    name: name,
    left: 0,
    top: 0,
    right: 8,
    bottom: 8,
    hidden: hidden,
    planes: psdSolidPlanes(8, 8, [10, 20, 30]),
  );
  PsdTestLayer bracket(int section, {bool hidden = false}) => PsdTestLayer(
    name: section == 3 ? '</Layer group>' : 'group',
    left: 0,
    top: 0,
    right: 0,
    bottom: 0,
    hidden: hidden,
    sectionType: section,
    planes: const [],
  );

  Future<PsdExpansion> expanded(
    List<PsdTestLayer> layers, {
    void Function(PsdExpandedCel cel)? onShown,
  }) async {
    var rows = 0;
    var frames = 0;
    final expansion = await readPsdExpansion(
      bytes: buildPsd(width: 8, height: 8, layers: layers),
      displayName: 'stack.psd',
      cutId: const CutId('c'),
      duration: 12,
      canvas: null,
      fit: MediaFitMode.none,
      mint: ImportIdMint(
        nextLayerId: () => LayerId('L${rows += 1}'),
        nextFrameId: (_) => FrameId('F${frames += 1}'),
        nextCutId: () => const CutId('C1'),
      ),
      newCut: true,
      onShown: onShown,
    );
    return expansion!;
  }

  testWidgets('🚨the cels the stack shows are handed over as they are, one '
      'whose eye is off or whose folder\'s is not', (tester) async {
    final shown = <PsdExpandedCel>[];
    final expansion = (await tester.runAsync(
      () => expanded([
        raster('under'),
        raster('off', hidden: true),
        bracket(3),
        raster('in a folder off'),
        bracket(1, hidden: true),
        bracket(3),
        raster('in a folder'),
        bracket(1),
      ], onShown: shown.add),
    ))!;

    String nameOf(LayerId id) =>
        expansion.layers.singleWhere((layer) => layer.id == id).name;
    expect(expansion.cels, hasLength(4), reason: '⛔premise: every row\'s');
    expect(
      {for (final cel in shown) nameOf(cel.layerId)},
      {'under', 'in a folder'},
    );
    for (final cel in shown) {
      final landed = expansion.cels.singleWhere(
        (landed) => landed.layerId == cel.layerId,
      );
      expect(cel.frameId, landed.frameId);
      expect(
        cel.surface,
        same(landed.surface),
        reason: 'the very tiles that land: laid ones are found there',
      );
    }
  });

  // Each worker answers by a message of its own, and this isolate goes on
  // between two of them. Handed over once all are cut, they come in one go.
  testWidgets('🚨each as it is cut, not once all are', (tester) async {
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = true);
    var goneOn = 0;
    final wentOnBefore = <int>[];

    await tester.runAsync(
      () => expanded(
        [for (var i = 0; i < 4; i += 1) raster('$i')],
        onShown: (_) {
          wentOnBefore.add(goneOn);
          scheduleMicrotask(() => goneOn += 1);
        },
      ),
    );

    expect(wentOnBefore, [0, 1, 2, 3]);
  });

  test('a cel laid ahead is laid as its row\'s and its frame\'s', () {
    final shells = ShellsWithNoBytes();
    final surface = BitmapSurface(
      canvasSize: const CanvasSize(width: 8, height: 8),
    );
    const cel = (LayerId('L'), PictureId.first(FrameId('F')));

    BrushFrameStore(shells: shells).layAhead(surface, cel: cel);

    expect(shells.laidAhead.single, (surface: surface, cel: cel));
    expect(shells.laid, isEmpty, reason: 'no rest\'s: room is made for it');
  });
}
