import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/import/media_import_planner.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/project_scratch_folder.dart';
import '../../helpers/psd_fixture.dart';

/// Card a-layered-psds-layers-are-cut-one-after-another (검증/서피스
/// 2026-12-26): the rows of a stack come up in one frame, and the engine has
/// their tiles by then — with no screen here, so by the import alone.
void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    return openAppGpuEngine();
  });

  testWidgets('🚨a stack\'s rows land with their tiles on the engine, but one '
      'whose eye is off', (tester) async {
    final folder = Directory.systemTemp.createTempSync('stack-laid');
    deleteAfterSessionEnds(folder);
    final file = File('${folder.path}/stack.psd')
      ..writeAsBytesSync(
        buildPsd(
          width: 8,
          height: 8,
          layers: [
            for (final (name, hidden) in [
              ('under', false),
              ('off', true),
              ('over', false),
            ])
              PsdTestLayer(
                name: name,
                left: 0,
                top: 0,
                right: 8,
                bottom: 8,
                hidden: hidden,
                planes: psdSolidPlanes(8, 8, [10, 20, 30]),
              ),
          ],
        ),
      );
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final ledger = EngineTileLedger.instance;
    final before = ledger.slotCount;

    await tester.runAsync(
      () => session.importDoors.importPsdExpanded(
        path: file.path,
        destination: ImportDestination.newCut,
      ),
    );

    final cut = session.activeCutOrNull!;
    final tiles = {
      for (final layer in cut.layers)
        if (layer.frames.isNotEmpty)
          layer.name: session.renderCaches.brushFrameStore
              .bakedSurfaceOrNull(
                session.brushFrameKeyForCut(
                  cut,
                  layer.id,
                  PictureId.first(layer.frames.single.id),
                ),
              )!
              .tiles
              .values
              .single,
    };
    expect(tiles.keys, {'under', 'off', 'over'}, reason: '⛔premise');
    expect(ledger.slotCount - before, 2);
    void aFrameShows(String name) => ledger.held(
      (hold) => hold.slotsOf('a frame', [tiles[name]!]),
    );
    aFrameShows('under');
    aFrameShows('over');
    expect(ledger.slotCount - before, 2, reason: 'found there, none put');
    aFrameShows('off');
    expect(ledger.slotCount - before, 3);
  });
}
