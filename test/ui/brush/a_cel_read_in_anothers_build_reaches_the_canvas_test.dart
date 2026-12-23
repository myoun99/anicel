import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';

import '../../helpers/brush_canvas_fixture.dart';
import '../../helpers/cels_kept_in_a_file.dart';

/// The canvas's panel hears a cel that reads again
/// (`BrushFrameStore.refusedThisMomentMoved`), and any widget may be the one
/// that reads it — in the middle of its own build, where the panel may not
/// be asked to build. ⛔Told there, it threw.
void main() {
  testWidgets('🚨a cel read again in another widget\'s build is told to the '
      'canvas\'s panel once the frame is done', (tester) async {
    final frameKeys = BrushCanvasFixture.createFrameKeys();
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: frameKeys,
    );
    final store = coordinator.frameStore;
    final cel = frameKeys.first;
    final path = keepInAFile(store, {
      cel: BitmapSurface(
        canvasSize: BrushCanvasFixture.canvasSize,
        tileSize: defaultCelTileSize,
        tiles: {
          TileCoord(x: 0, y: 0): BitmapTile(
            size: defaultCelTileSize,
            pixels: Uint8List(defaultCelTileSize * defaultCelTileSize * 4)
              ..fillRange(
                0,
                defaultCelTileSize * defaultCelTileSize * 4,
                0xFF,
              ),
          ),
        },
      ),
    })[cel]!.filePath;
    final away = File(path).renameSync('$path.away');
    final brush = ValueNotifier(BrushToolState.defaults);
    addTearDown(brush.dispose);
    late StateSetter buildAnother;
    var reads = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            Expanded(
              child: BrushCanvasPanel(
                coordinator: coordinator,
                canvasSize: BrushCanvasFixture.canvasSize,
                availableFrameKeys: frameKeys,
                cacheInvalidationSink: BrushEditCacheInvalidationSink(),
                historyManager: HistoryManager(),
                brushToolState: brush,
              ),
            ),
            StatefulBuilder(
              builder: (_, setState) {
                buildAnother = setState;
                if (reads) {
                  expect(store.bakedSurfaceOrNull(cel), isNotNull);
                }
                return const SizedBox();
              },
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(
      store.isRefusedThisMoment(cel),
      isTrue,
      reason: '⛔premise: the panel asked for it, and it would not read',
    );

    away.renameSync(path);
    buildAnother(() => reads = true);
    await tester.pump();

    expect(store.isRefusedThisMoment(cel), isFalse, reason: '⛔premise');
    expect(tester.takeException(), isNull);
    expect(
      tester.binding.hasScheduledFrame,
      isTrue,
      reason: 'the panel is to be built with what it holds',
    );
  });
}
