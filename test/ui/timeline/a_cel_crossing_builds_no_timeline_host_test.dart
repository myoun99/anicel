import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/timeline/timeline_panel.dart';

/// 🚨A CEL CROSSING EMPTY↔DRAWN BUILDS NO TIMELINE HOST: its row's tint
/// hears its own crossing and the bar its gates, as on the storyboard's
/// host. ↩️The timeline's host was built again on every crossing — bar,
/// transport, labels and panel: 🔬a paste on an empty cel of a 5000² canvas
/// answered 25–60 ms later on the timeline's tab than on the conte's (the
/// Surface, card whole-canvas-pixel-verbs-are-slow-on-a-5000-canvas ④,
/// 2026-12-10).
void main() {
  Project oneBlankCel() {
    final base = createDefaultProject();
    final track = base.tracks.first;
    final cut = track.cuts.first;
    final row = cut.layers.firstWhere(layerAcceptsBrushInput);
    return base.copyWith(
      tracks: [
        track.copyWith(
          cuts: [
            cut.copyWith(
              layers: [
                for (final layer in cut.layers)
                  if (layer.id == row.id)
                    layer.copyWith(
                      frames: [Frame(id: const FrameId('c0'), duration: 1)],
                      timeline: {
                        0: const TimelineExposure.drawing(
                          FrameId('c0'),
                          length: 1,
                        ),
                      },
                    )
                  else
                    layer,
              ],
            ),
          ],
        ),
      ],
    );
  }

  testWidgets('a cel turning drawn builds the timeline\'s panel no more — '
      'and the store told the crossing', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: oneBlankCel())),
    );
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    final layer = session.layers.firstWhere((l) => l.frames.length == 1);
    session.selectLayer(layer.id);
    session.selectFrameIndex(0);
    await tester.pumpAndSettle();
    final key = session.brushFrameKeyForCut(
      session.requireActiveCut,
      layer.id,
      const PictureId.first(FrameId('c0')),
    );
    final store = session.renderCaches.brushFrameStore;
    expect(store.celHasRenderableContent(key), isFalse, reason: '⛔premise');
    final panel = tester.widget<TimelinePanel>(find.byType(TimelinePanel));
    final crossings = store.celContentRevision.value;

    final coordinator = session.pixelEditing.coordinator!;
    final base = coordinator.currentSurfaceOf(key);
    final size = base.tileSize;
    coordinator.restoreSurfaceSnapshot(
      key,
      base.putTiles([
        (
          coord: TileCoord(x: 0, y: 0),
          tile: BitmapTile(
            size: size,
            pixels: Uint8List(size * size * 4)..fillRange(0, 4, 255),
          ),
        ),
      ]),
    );
    await tester.pump();

    expect(store.celHasRenderableContent(key), isTrue, reason: '⛔premise');
    expect(
      store.celContentRevision.value,
      greaterThan(crossings),
      reason: '⛔premise: the store told the crossing',
    );
    expect(
      tester.widget<TimelinePanel>(find.byType(TimelinePanel)),
      same(panel),
      reason: 'the row repaints its tint; the host builds nothing again',
    );
  });
}
