import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_frame_store.dart';

import '../helpers/cels_parked_cold.dart';

/// 🚨Card an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read
/// (12-16, read in the code — 관제: 「빈 셀로 시작하지 않고, 편집을 거절하고
/// 알립니다」): a cel parked in the run's room whose file would not read the
/// moment its edit began was seeded blank, and the first stroke on it was
/// committed over nothing — the picture written away. The edit refuses
/// instead, and the next one, once the file reads, lands on the picture.
void main() {
  const canvasSize = CanvasSize(width: 8, height: 8);
  const tileSize = 128;
  const cel = BrushFrameKey(
    projectId: ProjectId('project'),
    trackId: TrackId('track'),
    cutId: CutId('cut'),
    layerId: LayerId('layer'),
    pictureId: PictureId.first(FrameId('frame')),
  );

  /// The cel's picture: one colour over the whole canvas.
  BitmapSurface inked() => BitmapSurface(
    canvasSize: canvasSize,
    tileSize: tileSize,
    tiles: {
      TileCoord(x: 0, y: 0): BitmapTile(
        size: tileSize,
        pixels: Uint8List.fromList([
          for (var at = 0; at < tileSize * tileSize; at += 1)
            ...const [0x30, 0x60, 0x90, 0xFF],
        ]),
      ),
    },
  );

  /// The cel parked in the run's room, its file away a moment — a volume
  /// that blinked — and how to bring it back.
  ({BrushFrameStore store, void Function() back}) parkedAway() {
    final store = BrushFrameStore();
    parkCold(store, {cel: inked()});
    final park = File(store.bakedSnapshotForSave().cold[cel]!.filePath);
    final away = park.renameSync('${park.path}.away');
    return (store: store, back: () => away.renameSync(park.path));
  }

  BrushFrameEditingCoordinator over(BrushFrameStore store) =>
      BrushFrameEditingCoordinator(
        initialFrameKey: cel,
        frameStore: store,
        sessionStore: BrushFrameEditSessionStore(
          canvasSize: canvasSize,
          tileSize: tileSize,
        ),
        historyPolicy: const BrushHistoryPolicy(),
      );

  BrushDab dab({required int x, required int y}) => BrushDab(
    center: CanvasPoint(x: x.toDouble(), y: y.toDouble()),
    color: 0xFF000000,
    size: 2,
    opacity: 1,
    flow: 1,
    hardness: 1,
    tipShape: BrushTipShape.round,
    pressure: 1,
    sequence: 0,
  );

  /// The red byte of the cel's stored picture at ([x], [y]).
  int redAt(BrushFrameStore store, {required int x, required int y}) {
    final tile = store.bakedSurfaceOrNull(cel)!.tiles[TileCoord(x: 0, y: 0)]!;
    return tile.pixels[tile.byteOffsetForPixel(x: x, y: y)];
  }

  test('🚨a stroke on a cel whose picture would not read is refused, and the '
      'picture is there once it reads — the next stroke lands on it', () {
    final (:store, :back) = parkedAway();
    final coordinator = over(store);

    expect(
      () => coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]),
      throwsA(isA<CelUnreadableNow>()),
    );
    back();

    expect(redAt(store, x: 6, y: 6), 0x30, reason: 'the picture is kept');
    coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]);
    expect(redAt(store, x: 1, y: 1), lessThan(0x30), reason: 'it landed');
    expect(redAt(store, x: 6, y: 6), 0x30, reason: 'on the picture');
  });

  test('🚨a picture worked out of what such a cel is shown as meanwhile is '
      'written to it by no restore', () {
    final (:store, :back) = parkedAway();
    final coordinator = over(store);
    final shown = coordinator.activeSessionState.canvasState.currentSurface;
    expect(shown.holdsNothing, isTrue, reason: 'shown as nothing meanwhile');

    expect(
      () => coordinator.restoreSurfaceSnapshot(cel, shown),
      throwsA(isA<CelUnreadableNow>()),
    );
    back();

    expect(redAt(store, x: 6, y: 6), 0x30, reason: 'the picture is kept');
  });

  test('a frame chosen and a canvas adopted go on while its picture would not '
      'read — the cel stood on, seeded by its next asking', () {
    final (:store, :back) = parkedAway();
    final coordinator = over(store)..selectFrame(cel);
    coordinator.adoptCanvasSize(const CanvasSize(width: 16, height: 16));
    coordinator.adoptCanvasSize(canvasSize);
    expect(coordinator.activeFrameKey, cel);
    back();

    expect(
      coordinator.activeSessionState.canvasState.currentSurface.holdsNothing,
      isFalse,
      reason: 'seeded of the picture once it reads',
    );
  });
}
