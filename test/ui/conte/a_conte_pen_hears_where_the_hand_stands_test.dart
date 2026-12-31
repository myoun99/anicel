import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_layer.dart';
import 'package:anicel/src/ui/sheet/sheet_windows.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_move_lands.dart';
import '../../helpers/test_window.dart';
import '../../helpers/the_tree_goes_first.dart';

/// 상담 2026-12-31 (card a-stroke-goes-to-the-layer-that-is-stood-on-
/// everywhere): the conte's pen draws into cels the hand has not come to, in
/// the layer named as the one stood on last — and a seek, which is no news
/// of the session's, left its windows on the name before: the first stroke
/// went into one layer and the next into another.
void main() {
  opensTheEnginesScreens();
  const picture = FrameId('sb-0');

  Frame cel(String id, List<String> names) => Frame(
    id: FrameId(id),
    duration: 1,
    layers: CelLayers(
      nodes: [
        for (final (at, name) in names.indexed)
          CelLayer(number: at + 1, name: name),
      ],
      made: names.length,
    ),
  );

  Layer row(String id, LayerKind kind, Map<int, Frame> cels) => Layer(
    id: LayerId(id),
    name: id,
    kind: kind,
    frames: [...cels.values],
    timeline: {
      for (final MapEntry(key: at, value: cel) in cels.entries)
        at: TimelineExposure.drawing(cel.id, length: 1),
    },
  );

  testWidgets('🎯the pen over a picture not come to goes by the name stood on '
      'now, after a seek too', (tester) async {
    openTestWindow(tester, const Size(1600, 1000));
    theTreesScreensGo(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          initialProject: Project(
            id: const ProjectId('p'),
            name: 'Conte',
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
                      row('SB', LayerKind.storyboard, {
                        0: cel('sb-0', ['lines', 'paint']),
                      }),
                      row('A', LayerKind.animation, {
                        0: cel('a-0', ['paint']),
                        3: cel('a-3', ['lines']),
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
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-conte-button')),
    );
    await tester.pumpAndSettle();
    final conte = find.byType(ConteTabHost);
    final session = tester.widget<ConteTabHost>(conte).session;
    tester.widget<ConteTabHost>(conte).onBrushAllowedChanged!(true);
    session.selectLayer(const LayerId('A'));
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();

    PictureId drawnInto() => tester
        .widget<SheetInkLayer>(
          find.descendant(of: conte, matching: find.byType(SheetInkLayer)),
        )
        .windows
        .whereType<SheetPictureWindow>()
        .map((window) => window.key.pictureId)
        .singleWhere((shown) => shown.cel == picture);

    expect(session.selectedFrame?.id, const FrameId('a-0'));
    expect(drawnInto(), PictureId.at(picture, 2), reason: '⛔premise: paint');

    session.selectFrameIndex(3);
    await theMoveLands(tester, session);
    await tester.pump();
    expect(session.selectedFrame?.id, const FrameId('a-3'));
    expect(drawnInto(), PictureId.at(picture, 1), reason: 'the lines');
  });
}
