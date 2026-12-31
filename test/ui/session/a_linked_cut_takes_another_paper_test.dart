import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_resize_anchor.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// A cut made a 겸용 one of another takes another canvas size as any cut
/// does, and the cels that gave way to their namesakes are what they were
/// once both are undone (2026-12-31, found by verbs in any order: the resize
/// threw — `BrushFrameStore._celsShownIn`).
void main() {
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
      final copy = s.layers.firstWhere((layer) => layer.name == 'B');
      for (final cel in copy.frames) {
        expect(
          s.renderCaches.brushFrameStore
              .bakedSurfaceOrNull(
                s.brushFrameKeyForCut(
                  s.requireActiveCut,
                  copy.id,
                  PictureId.first(cel.id),
                ),
              )!
              .canvasSize,
          paperWas,
        );
      }
    });
  }
}
