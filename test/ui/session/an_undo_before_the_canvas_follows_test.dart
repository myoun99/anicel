import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_resize_anchor.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/services/commands/brush_stroke_history_command.dart';
import 'package:anicel/src/services/project_lookup.dart' show requireCut;
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../../helpers/a_session_of_painted_rows.dart';

/// The canvas follows the cut with the frame its host is built in
/// (`MainCanvasBrushHost.didUpdateWidget`): undone and redone in one go, a
/// step of a cut of another paper gives back what it gives a frame later
/// (2026-12-31, found by verbs in any order —
/// `BrushFrameEditingCoordinator._sessionAfresh`).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LayerId other;
  late LayerId mirror;

  /// A stroke on the first cel of [other], as the canvas lands one.
  void stroke(EditorSessionManager s) {
    s
      ..selectLayer(other)
      ..selectFrameIndex(0);
    s.pixelEditing.coordinator!.selectFrame(
      s.editingCanvas.activeBrushEditorSelection!.toBrushFrameKey(),
    );
    s.historyManager.executeAsOneStep(BrushStrokeHistoryCommand.label, [
      ?BrushStrokeHistoryCommand.of(
        coordinator: s.pixelEditing.coordinator!,
        strokeData: BrushStrokeCommitData(
          sourceDabs: [
            BrushDab(
              center: CanvasPoint(x: 0, y: 0),
              color: 0xFFFF0000,
              size: 14,
              opacity: 1,
              flow: 1,
              hardness: 1,
              tipShape: BrushTipShape.round,
              pressure: 1,
              sequence: 0,
            ),
          ],
        ),
        cacheInvalidationSink: s.renderCaches.cacheInvalidationHub,
      ),
    ]);
  }

  void trade(EditorSessionManager s) {
    sweep(s, other, from: 0, to: 0);
    drag(s, other, onto: mirror);
    s.rangeMove.endFrameRangeMoveDrag();
  }

  for (final (name, press) in [
    ('two pictures traded', trade),
    ('a stroke', stroke),
  ]) {
    for (final cooled in [false, true]) {
      test('🎯$name on a cut, undone and redone while the canvas stands at '
          'another cut\'s paper'
          '${cooled ? ', let go of memory' : ''}', () async {
        final s = sessionOf((s) {
          mirror = mirrorsOn(s, drawingRow(s, [2]), 1).single;
          other = drawingRow(s, [2]);
        });
        final cut = s.requireActiveCut.id;
        void canvasFollows() => s.pixelEditing.coordinator!.resizeCanvas(
          s.requireActiveCut.canvasSize,
          cutId: s.requireActiveCut.id,
        );
        s.cutVerbs.duplicateActiveCut();
        final elsewhere = s.requireActiveCut.id;
        s.cutVerbs.resizeActiveCutCanvas(
          const CanvasSize(width: 3000, height: 2000),
          anchor: CanvasResizeAnchor.topLeft,
        );
        s.selectCut(cut);
        canvasFollows();

        /// What the cut's cels hold, whichever cut is stood on.
        List<Object?> held() {
          final stood = requireCut(s.repository.requireProject(), cut);
          return [
            for (final row in stood.layers)
              for (final cel in row.frames)
                s.renderCaches.brushFrameStore.bakedSurfaceOrNull(
                  s.brushFrameKeyForCut(
                    stood,
                    row.id,
                    PictureId.first(cel.id),
                  ),
                  read: CelRead.look,
                ),
          ];
        }

        final was = held();
        final from = s.historyManager.undoCount;
        press(s);
        final now = held();
        expect(now, isNot(was), reason: '⛔전제');
        final to = s.historyManager.undoCount;
        s.selectCut(elsewhere);
        canvasFollows();
        if (cooled) {
          await letGoOfMemory(s);
          expect(
            s.renderCaches.brushFrameStore.coldBakedBytes,
            greaterThan(0),
            reason: '⛔전제',
          );
        }

        while (s.historyManager.undoCount > from) {
          s.undo();
        }
        expect(held(), was);
        while (s.historyManager.undoCount < to) {
          s.redo();
        }
        expect(held(), now);
        canvasFollows();
        expect(held(), now);
      });
    }
  }
}
