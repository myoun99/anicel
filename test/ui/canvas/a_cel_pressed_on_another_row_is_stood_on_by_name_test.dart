import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_move_lands.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/panel_sill.dart';
import '../../helpers/test_window.dart';
import '../../helpers/the_layer_panel.dart';
import '../../helpers/the_tree_goes_first.dart';

/// 상담 2026-12-31 (card a-stroke-goes-to-the-layer-that-is-stood-on-
/// everywhere): a press on another row's cel at another frame seats the row
/// and then the playhead. The cel that row shows under the old frame lies
/// between the two: come to on the way, it named the layer the pressed cel
/// was then stood on by.
void main() {
  opensTheEnginesScreens();
  const rowA = LayerId('A');
  const rowB = LayerId('B');
  const left = FrameId('a-0');
  const passed = FrameId('b-0');
  const pressed = FrameId('b-3');

  Frame cel(FrameId id, List<String> names) => Frame(
    id: id,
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

  // Under a solo the row waits for its picture, and is seated as the move
  // lands (`StandsWithItsPicture`); else at the press.
  for (final solo in [false, true]) {
    testWidgets('🎯the cel pressed is stood on in the layer named as the one '
        'left, whatever its row shows on the way'
        '${solo ? ' — its row waited for under a solo' : ''}', (tester) async {
      openTestWindow(tester, const Size(1600, 1000));
      theTreesScreensGo(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            initialProject: Project(
              id: const ProjectId('p'),
              name: 'Rows',
              createdAt: DateTime.utc(2026, 12, 31),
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
                        row(rowA, {0: cel(left, ['lines', 'paint'])}),
                        row(rowB, {
                          0: cel(passed, ['sky']),
                          3: cel(pressed, ['lines', 'paint']),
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
      await openTheLayerPanel(tester);
      await pickPanelSetting(tester, 'layers', 'layers-view');
      final session = tester
          .widget<EditorWorkspace>(find.byType(EditorWorkspace))
          .session;
      Future<void> press(String line) async {
        final found = find.named(line);
        await tester.ensureVisible(found);
        await tester.pumpAndSettle();
        await tester.tap(found);
        await theMoveLands(tester, session);
        await tester.pumpAndSettle();
      }

      PictureId drawnInto() =>
          session.pixelEditing.coordinator!.activeFrameKey.pictureId;

      session.selectLayer(rowA);
      if (solo) {
        session.visibilitySolo.toggleLayerVisibilitySolo();
      }
      await theMoveLands(tester, session);
      await tester.pumpAndSettle();
      await press('layers-cel-row-$rowA-$left-0');
      expect(drawnInto(), PictureId.at(left, 1), reason: '⛔premise: the lines');

      await press('layers-cel-row-$rowB-$pressed');
      expect(session.currentFrameIndex, 3);
      expect(drawnInto(), PictureId.at(pressed, 1), reason: 'the lines still');
    });
  }
}
