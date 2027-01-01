import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart'
    show defaultCutCanvasSize;
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';

import '../../helpers/a_move_lands.dart';
import '../../helpers/test_window.dart';
import '../../helpers/the_bottom_panel_up.dart';
import '../../helpers/the_tree_goes_first.dart';
import 'timeline_cell_probe.dart';

/// 검증/서피스 2027-01-01, by the pen in the app: from 2 in a cel of A, a
/// press on B's cel of two, at another frame, stood on 1 — where A held a cel
/// of one at that frame, which the press goes over on its way
/// (`sessionCellFramePress`). Pressed on each of the two sheets' own cells.
void main() {
  const rowA = LayerId('A');
  const rowB = LayerId('B');

  Frame cel(String id, List<String> names) => Frame(
    id: FrameId(id),
    duration: 1,
    layers: CelLayers(
      nodes: [
        for (final (at, name) in names.indexed)
          CelLayer(number: at + 1, name: name),
      ],
    ),
  );

  Layer row(LayerId id, Map<int, Frame> cels) => Layer(
    id: id,
    name: id.value,
    frames: [...cels.values],
    timeline: {
      for (final MapEntry(key: at, value: cel) in cels.entries)
        at: TimelineExposure.drawing(cel.id, length: 1),
    },
  );

  for (final sheet in [false, true]) {
    testWidgets('🎯on the ${sheet ? 'x-sheet' : 'timeline'}', (tester) async {
      openTestWindow(tester, const Size(1700, 1600));
      theTreesScreensGo(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            initialProject: Project(
              id: const ProjectId('p'),
              name: 'Rows',
              createdAt: DateTime.utc(2027),
              tracks: [
                Track(
                  id: const TrackId('t'),
                  name: 'Video',
                  cuts: [
                    Cut(
                      id: const CutId('c'),
                      name: '1',
                      duration: 6,
                      canvasSize: defaultCutCanvasSize,
                      layers: [
                        row(rowA, {
                          0: cel('a-0', ['paint', 'lines']),
                          2: cel('a-2', ['sky']),
                        }),
                        row(rowB, {
                          2: cel('b-2', ['lines', 'sky']),
                        }),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final s = tester
          .widget<EditorWorkspace>(find.byType(EditorWorkspace))
          .session;
      if (sheet) {
        await tester.tap(
          find.byKey(
            const ValueKey<String>('timeline-orientation-toggle-button'),
          ),
        );
        await tester.pumpAndSettle();
      }
      await pullTheBottomPanelUp(tester);
      s
        ..selectLayer(rowA)
        ..selectFrameIndex(0);
      await theMoveLands(tester, s);
      expect(
        s.editingCanvas.activeBrushEditorSelection?.pictureId,
        PictureId.at(const FrameId('a-0'), 2),
        reason: '⛔premise: on the lines',
      );

      await tapTimelineCell(
        tester,
        rowB.value,
        2,
        prefix: sheet ? 'xsheet' : 'timeline',
      );
      // The sheet's cell waits out a second tap, and its picture may be
      // there before that is over.
      await tester.pump(kDoubleTapTimeout);
      await theMoveLands(tester, s);
      // The cells wait for a second tap this long.
      await tester.pump(kDoubleTapTimeout);
      expect((s.activeLayerId, s.currentFrameIndex), (rowB, 2));
      expect(
        s.editingCanvas.activeBrushEditorSelection?.pictureId,
        PictureId.at(const FrameId('b-2'), 1),
        reason: 'the lines here too',
      );
    });
  }
}
