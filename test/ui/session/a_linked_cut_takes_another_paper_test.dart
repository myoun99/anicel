import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_resize_anchor.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// A cut made a 겸용 one of another takes another canvas size as any cut
/// does, and the cels that gave way to their namesakes are what they were
/// once both are undone (2026-12-31, found by verbs in any order: the resize
/// threw — `BrushFrameStore._celsShownIn`).
final _farOut = TileCoord(x: 8, y: 5);

/// The pictures of the row B of the cut stood on.
List<BrushFrameKey> _keysOfB(EditorSessionManager s) => [
  for (final row in s.layers)
    if (row.name == 'B')
      for (final cel in row.frames)
        s.brushFrameKeyForCut(
          s.requireActiveCut,
          row.id,
          PictureId.first(cel.id),
        ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Two cuts, the second a copy of the first drawn on apart since, made a
  /// 겸용 one of it — after [apart] steps of the undo.
  ({EditorSessionManager s, CutId first, CutId second, int apart}) linked() {
    final s = sessionOf((s) {
      drawingRow(s, [2]);
      for (final (frame, name) in [(0, '1'), (2, '2')]) {
        s.selectFrameIndex(frame);
        expect(s.frameVerbs.renameSelectedFrame(name), isNull);
      }
    });
    final first = s.requireActiveCut.id;
    s.cutVerbs.duplicateActiveCut();
    final second = s.requireActiveCut.id;
    final copy = s.layers.firstWhere((layer) => layer.name == 'B').id;
    for (final (frame, red) in [(0, 100), (2, 110)]) {
      paint(s, copy, shownRow(s, copy).timeline[frame]!.frameId!, red);
    }
    // And a line far out on its paper, past where a small one ends.
    for (final key in _keysOfB(s)) {
      final canvas = s.pixelEditing.coordinator!;
      final drawn = canvas.currentSurfaceOf(key);
      canvas.restoreSurfaceSnapshot(
        key,
        drawn.copyWith(
          tiles: {...drawn.tiles, _farOut: drawn.tiles.values.single},
        ),
      );
    }
    s.selectCut(first);
    final apart = s.historyManager.undoCount;
    s.cutVerbs.convertActiveCutToLinked(second);
    return (s: s, first: first, second: second, apart: apart);
  }

  /// The reds of the cut stood on, and the paper they lie on.
  Object held(EditorSessionManager s) => [
    s.requireActiveCut.canvasSize,
    for (final layer in s.layers)
      if (layer.name == 'B')
        for (final frame in layer.timeline.keys) redAt(s, layer.id, frame),
  ];

  /// The paper each picture of the row B of the cut stood on is on, and
  /// where on it there is anything.
  List<(CanvasSize, Set<TileCoord>)> drawnOfB(EditorSessionManager s) => [
    for (final key in _keysOfB(s))
      if (s.renderCaches.brushFrameStore.bakedSurfaceOrNull(key)! case final it)
        (it.canvasSize, {...it.tiles.keys}),
  ];

  void undoTo(EditorSessionManager s, int steps) {
    while (s.historyManager.undoCount > steps) {
      s.undo();
    }
  }

  for (final (cooled, anchor) in [
    for (final cooled in [false, true])
      for (final anchor in [
        CanvasResizeAnchor.topLeft,
        CanvasResizeAnchor.bottomRight,
      ])
        (cooled, anchor),
  ]) {
    test('🎯a linked cut takes another paper from its ${anchor.name}'
        '${cooled ? ', its cels let go of memory' : ''}, and is back after '
        'the undo', () async {
      final (:s, :first, :second, :apart) = linked();
      final was = held(s);
      final standing = s.historyManager.undoCount;
      if (cooled) {
        await letGoOfMemory(s);
        expect(
          s.renderCaches.brushFrameStore.coldBakedBytes,
          greaterThan(0),
          reason: '⛔전제',
        );
      }
      const paper = CanvasSize(width: 3000, height: 2000);

      s.cutVerbs.resizeActiveCutCanvas(paper, anchor: anchor);
      for (final cut in [first, second]) {
        s.selectCut(cut);
        expect(s.requireActiveCut.canvasSize, paper);
      }
      undoTo(s, standing);
      for (final cut in [first, second]) {
        s.selectCut(cut);
        expect(held(s), was);
      }

      undoTo(s, apart);
      expect(s.cutVerbs.cutIsLinked(second), isFalse, reason: '⛔전제');
      s.selectCut(second);
      final paperWas = s.requireActiveCut.canvasSize;
      expect(held(s), [paperWas, 100, 110]);
      expect(drawnOfB(s), hasLength(2));
      for (final (paper, tiles) in drawnOfB(s)) {
        expect(paper, paperWas);
        expect(tiles, {TileCoord(x: 0, y: 0), _farOut});
      }
    });
  }

  for (final cooled in [false, true]) {
    test('🎯the drawings that gave way are what they were though the cut was '
        'made smaller, unlinked, and come back to from another paper'
        '${cooled ? ', let go of memory' : ''}', () async {
      final (:s, first: _, :second, :apart) = linked();
      s.cutVerbs.duplicateActiveCut();
      final other = s.requireActiveCut.id;
      s.selectCut(second);
      final paperWas = s.requireActiveCut.canvasSize;
      if (cooled) {
        await letGoOfMemory(s);
      }

      /// [cut] stood on, and the one canvas gone along to it, as its host
      /// takes it there with the next frame.
      void goTo(CutId cut) {
        s.selectCut(cut);
        s.pixelEditing.coordinator!.adoptCanvasSize(
          s.requireActiveCut.canvasSize,
        );
      }

      s.cutVerbs.resizeActiveCutCanvas(const CanvasSize(width: 64, height: 64));
      goTo(second);
      s.cutVerbs.unlinkCuts([second]);
      goTo(other);
      expect(s.requireActiveCut.canvasSize, paperWas, reason: '⛔전제');
      goTo(second);

      undoTo(s, apart);
      goTo(second);
      expect(held(s), [paperWas, 100, 110]);
      expect(drawnOfB(s), hasLength(2));
      for (final (paper, tiles) in drawnOfB(s)) {
        expect(paper, paperWas);
        expect(tiles, {TileCoord(x: 0, y: 0), _farOut});
      }
    });
  }
}
