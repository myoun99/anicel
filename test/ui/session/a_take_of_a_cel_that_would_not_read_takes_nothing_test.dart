import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart'
    show CelUnreadableNow;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import '../../helpers/cels_parked_cold.dart';

/// 🚨Card an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read
/// (12-16, 검증/메인PC's reading — 관제: 「③에서 잘라내기를 맨 앞에」): a copy
/// read a cel whose picture would not read as none, and its clip carried
/// the cel empty; a 잘라내기 then lifted the original — the picture nowhere
/// but in the undo. A take of such a cel takes nothing now, from any
/// board: the project as it was, every picture where it was.
const _v = TrackId('v');
const _a = LayerId('unread-a');
const _b = LayerId('unread-b');
const _canvas = CanvasSize(
  width: defaultCelTileSize,
  height: defaultCelTileSize,
);

/// [id] holding [cels] one after another, two frames each.
Layer _row(LayerId id, List<String> cels) => Layer(
  id: id,
  name: id.value,
  frames: [
    for (final cel in cels)
      Frame(id: FrameId(cel), duration: 2, name: cel),
  ],
  timeline: {
    for (final (index, cel) in cels.indexed)
      index * 2: TimelineExposure.drawing(FrameId(cel), length: 2),
  },
);

/// Cut 1 — row A drawing a1 then a2, row B b1 — and cut 2 after it, bare.
EditorSessionManager _session() {
  Cut cut(String id, List<Layer> layers) => Cut(
    id: CutId(id),
    name: id,
    duration: 4,
    canvasSize: _canvas,
    layers: layers,
  );
  final session = EditorSessionManager(
    initialProject: Project(
      id: const ProjectId('unread-take'),
      name: 'Unread take',
      createdAt: DateTime.utc(2026, 12, 16),
      tracks: [
        Track(
          id: _v,
          name: 'V',
          cuts: [
            cut('unread-cut-1', [
              _row(_a, ['a1', 'a2']),
              _row(_b, ['b1']),
            ]),
            cut('unread-cut-2', [_row(const LayerId('unread-c'), const [])]),
          ],
        ),
      ],
    ),
  );
  addTearDown(session.dispose);
  return session;
}

/// A picture of one tile, its bytes salted by [seed].
BitmapSurface _ink(int seed) {
  final pixels = Uint8List(defaultCelTileSize * defaultCelTileSize * 4);
  for (var i = 0; i < pixels.length; i += 1) {
    pixels[i] = (i * 31 + seed) & 0xFF;
  }
  return BitmapSurface(
    canvasSize: _canvas,
    tileSize: defaultCelTileSize,
    tiles: {
      TileCoord(x: 0, y: 0): BitmapTile(
        size: defaultCelTileSize,
        pixels: pixels,
      ),
    },
  );
}

/// Every drawing of cut 1 parked cold, and a1's park away a moment — a
/// volume that blinked: how to bring it back, and a1's key.
({BrushFrameKey a1, void Function() back}) _a1Away(EditorSessionManager s) {
  final cut = s.repository.requireProject().tracks.single.cuts.first;
  final store = s.renderCaches.brushFrameStore;
  final keys = [
    for (final (row, cel) in [(_a, 'a1'), (_a, 'a2'), (_b, 'b1')])
      s.brushFrameKeyForCut(cut, row, FrameId(cel)),
  ];
  parkCold(store, {
    for (final (index, key) in keys.indexed) key: _ink(index + 1),
  });
  final path = store.bakedSnapshotForSave().cold[keys.first]!.filePath;
  final away = File(path).renameSync('$path.away');
  return (a1: keys.first, back: () => away.renameSync(path));
}

void main() {
  for (final lifted in [false, true]) {
    final verb = lifted ? '잘라내기' : 'copy';

    /// The take off [board] refused by a1's miss, and — a1 back — the
    /// project as it was and a1's picture whole.
    void takesNothing(
      EditorSessionManager s,
      ToolbarPanelContext board,
    ) {
      final (:a1, :back) = _a1Away(s);
      final before = s.repository.requireProject();
      expect(
        () => lifted ? board.cutRun() : board.copyFrame(),
        throwsA(isA<CelUnreadableNow>()),
      );
      back();
      expect(
        identical(s.repository.requireProject(), before),
        isTrue,
        reason: 'nothing lifted, nothing written',
      );
      expect(
        s.renderCaches.brushFrameStore
            .bakedSurfaceOrNull(a1)!
            .tiles[TileCoord(x: 0, y: 0)]!
            .pixels,
        _ink(1).tiles[TileCoord(x: 0, y: 0)]!.pixels,
        reason: 'a1\'s picture, every byte',
      );
    }

    test('🚨the frame board: a $verb of a band holding a cel that would not '
        'read takes nothing', () {
      final s = _session();
      s.standOnRow(const LayerRowAddress(_a), frameIndex: 0);
      s.updateFrameRangeSelectionDrag(
        layerId: _a,
        anchorIndex: 0,
        headIndex: 3,
        spanRows: const [LayerRowAddress(_a)],
      );
      takesNothing(s, TimelineToolbarPanelContext(s));
    });

    test('🚨the row board: a $verb of a row holding a cel that would not '
        'read takes nothing', () {
      final s = _session();
      s.rowSelectionVerbs.beginRowSelection(const LayerRowAddress(_a));
      takesNothing(s, TimelineToolbarPanelContext(s));
      expect(s.layerClipboard.hasLayerClipboard, isFalse);
    });

    test('🚨the cut board: a $verb of a cut holding a cel that would not '
        'read takes nothing', () {
      final s = _session();
      s.selectGlobalFrame(1);
      s.selectTrackRow(_v);
      takesNothing(s, StoryboardToolbarPanelContext(s));
      expect(s.cutClipboard.holdsCuts, isFalse);
    });
  }
}
