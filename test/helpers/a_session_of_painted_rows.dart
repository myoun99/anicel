import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/app_clipboard.dart';

import 'a_cel_of_one_tile.dart';

// A session of rows whose every cel is painted its own red, the verbs a
// hand drives on them (a sweep, a drag) and the reds read back — the
// synced-row trade's (F-546) and the conte family's matrix (H75).

/// A drawing row added over the active one: a new row's cel on frame 0,
/// and one on each of [frames].
LayerId drawingRow(EditorSessionManager s, List<int> frames) {
  s.layerStack.addLayerOfKind(LayerKind.animation);
  final row = s.activeLayer!.id;
  for (final frame in frames) {
    s.selectFrameIndex(frame);
    s.createDrawingAtCurrentFrame();
  }
  s.selectFrameIndex(0);
  return row;
}

/// [count] synced rows on [row], [placement] it.
List<LayerId> mirrorsOn(
  EditorSessionManager s,
  LayerId row,
  int count, {
  AttachedPlacement placement = AttachedPlacement.above,
}) {
  final mirrors = <LayerId>[];
  for (var n = 0; n < count; n += 1) {
    s.selectLayer(row);
    s.folders.addAttachedLayer(placement);
    mirrors.add(s.activeLayer!.id);
  }
  return mirrors;
}

/// Lets go of every picture [s] holds in memory but the one its canvas
/// stands on, as a budget that has no room for them does: each is read back
/// by its next use.
///
/// ⚠️Not `respondToMemoryPressure`: that one lowers the budget to 256 MB,
/// and no picture of a test is past it (2026-12-31: four tests said they let
/// go so, and let go of nothing).
Future<void> letGoOfMemory(EditorSessionManager s) async {
  final store = s.renderCaches.brushFrameStore;
  final roomFor = store.hotCelByteBudget;
  store
    ..hotCelByteBudget = 0
    ..coolToBudget();
  await store.drainCooling();
  store.hotCelByteBudget = roomFor;
}

/// A session over rows built by [build], every cel of every row painted
/// its own red, the coordinator the canvas would hand the pixel verbs set
/// up.
EditorSessionManager sessionOf(
  void Function(EditorSessionManager) build, {
  AppClipboard? board,
}) {
  final s = EditorSessionManager(
    initialProject: createDefaultProject(),
    appClipboard: board,
  );
  addTearDown(s.dispose);
  build(s);
  final first = s.layers.firstWhere((row) => row.frames.isNotEmpty);
  standUpTheCanvasOn(
    s,
    s.brushFrameKeyForCut(
      s.requireActiveCut,
      first.id,
      PictureId.first(first.frames.first.id),
    ),
  );
  var red = 10;
  for (final row in s.layers) {
    for (final frame in row.frames) {
      paint(s, row.id, frame.id, red);
      red += 5;
    }
  }
  return s;
}

/// The editing stack the canvas hands the pixel verbs (`PixelEditing`),
/// stood up on [key] — for a host that draws no canvas to hand it (F-545 ·
/// F-593: with none, no pixel verb is lit).
void standUpTheCanvasOn(EditorSessionManager s, BrushFrameKey key) {
  s.pixelEditing.coordinator = BrushFrameEditingCoordinator(
    initialFrameKey: key,
    frameStore: s.renderCaches.brushFrameStore,
    sessionStore: BrushFrameEditSessionStore(
      canvasSize: s.requireActiveCut.canvasSize,
    ),
    historyPolicy: const BrushHistoryPolicy(),
  );
}

void sweep(
  EditorSessionManager s,
  LayerId row, {
  required int from,
  required int to,
  LayerId? over,
}) {
  s.selectLayer(row);
  s.updateFrameRangeSelectionDrag(
    layerId: row,
    anchorIndex: from,
    headIndex: to,
    headLayerId: over,
  );
}

void drag(
  EditorSessionManager s,
  LayerId from, {
  required LayerId onto,
  int frames = 0,
}) {
  expect(s.rangeMove.beginFrameRangeMoveDrag(from), isTrue, reason: '전제');
  s.rangeMove.updateFrameRangeMoveDrag(
    frameDelta: frames,
    targetLayerId: onto,
  );
}

/// The cut's conte (`LayerKind.storyboard`), made where the cut has none,
/// with a cel on frame 0 and on each of [frames].
LayerId conteRow(EditorSessionManager s, List<int> frames) {
  if (!s.layers.any((row) => row.kind == LayerKind.storyboard)) {
    s.layerStack.addLayerOfKind(LayerKind.storyboard);
  }
  final conte = s.layers.firstWhere(
    (row) => row.kind == LayerKind.storyboard,
  );
  s.selectLayer(conte.id);
  for (final frame in [0, ...frames]) {
    s.selectFrameIndex(frame);
    s.createDrawingAtCurrentFrame();
  }
  s.selectFrameIndex(0);
  return conte.id;
}

/// [row] as the rail shows it.
Layer shownRow(EditorSessionManager s, LayerId row) =>
    s.layers.firstWhere((layer) => layer.id == row);

/// Paints [red] over the first tile of [row]'s cel [cel].
void paint(EditorSessionManager s, LayerId row, FrameId cel, int red) {
  final cut = s.requireActiveCut;
  s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
    s.brushFrameKeyForCut(cut, row, PictureId.first(cel)),
    // Its last pixel black: a tile of one colour keeps no bytes to let go
    // of ([letGoOfMemory]).
    aCelOfOneTile(cut.canvasSize, (bytes) {
      for (var at = 0; at < bytes.length; at += 4) {
        bytes[at] = at + 4 < bytes.length ? red : 0;
        bytes[at + 3] = 255;
      }
    }),
  );
}

/// The red of what [row] shows at [frame], 0 for an empty cel.
int redAt(EditorSessionManager s, LayerId row, int frame) =>
    redOfCel(s, row, shownRow(s, row).timeline[frame]!.frameId!);

/// The red of [row]'s cel [cel], 0 for an empty one.
int redOfCel(EditorSessionManager s, LayerId row, FrameId cel) =>
    redOf(s, s.brushFrameKeyForCut(
      s.requireActiveCut,
      row,
      PictureId.first(cel),
    ));

/// The red of the cel [key] names, 0 for an empty one.
int redOf(EditorSessionManager s, BrushFrameKey key) {
  final tile = s.pixelEditing.coordinator!
      .currentSurfaceOf(key)
      .tileAt(TileCoord(x: 0, y: 0));
  return tile == null ? 0 : tile.readPixels((_, view) => view[0]);
}
