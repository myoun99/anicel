import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_coverage.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panel_signatures.dart'
    show debugCheckPanelSignatures;
import 'package:anicel/src/ui/storyboard_tab_host.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/until_the_panel_pictures_land.dart';

/// 🔬a-storyboard-drag-asks-every-cut-at-every-step (2026-12-28): with 1500
/// cuts a comma on the conte, and a cut's end, took the app 47 ms a step on
/// the Surface, where 6 cuts took 1–5. A step read each cut the drag leaves
/// alone 59 times over: the project it shows was made for every view that
/// shows it, the film laid ten times, its conte found in the cut's rows at
/// every ask. 6 since, and 2 of a cut far from the window: the cuts as they
/// will lie are walked twice, for what the release will write and for the
/// project the step shows.
///
/// ⚠️A count, not a clock, and of the whole workspace: a view added later
/// that walks the film at every step says so here, whichever it is.
void main() {
  const cuts = 60;
  // What a step may read of a cut it leaves alone, its rows and its length:
  // 4.0 at this count of cuts, the ones by the window among them. Walking
  // the film once more reads each once more.
  const readsACut = 4.5;

  Future<(EditorSessionManager, _Reads)> open(WidgetTester tester) async {
    // The suite reads every small picture's signature anew to check it
    // (flutter_test_config.dart), which would be counted here as read.
    final checked = debugCheckPanelSignatures;
    debugCheckPanelSignatures = false;
    addTearDown(() => debugCheckPanelSignatures = checked);
    await tester.binding.setSurfaceSize(const Size(1920, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final reads = _Reads();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: HomePage(
          initialProject: Project(
            id: const ProjectId('p'),
            name: 'p',
            createdAt: DateTime.utc(2026, 12, 28),
            tracks: [
              Track(
                id: const TrackId('t'),
                name: 'V1',
                cuts: [for (var i = 0; i < cuts; i += 1) _CountedCut(i, reads)],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    session.selectCut(const CutId('cut-30'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-storyboard-button')),
    );
    await tester.pumpAndSettle();
    expect(
      session.repository.requireProject().tracks.single.cuts
          .whereType<_CountedCut>(),
      hasLength(cuts),
      reason: '⛔전제: the open left the counting cuts in place',
    );
    return (session, reads);
  }

  for (final (name, begin) in <(String, bool Function(EditorSessionManager))>[
    (
      'a comma on the conte',
      (session) => session.edgeDrag.beginStoryboardCommaDrag(
        cutId: const CutId('cut-30'),
        blockStartIndex: 0,
      ),
    ),
    (
      'a cut\'s end',
      (session) => session.edgeDrag.beginCutEdgeDrag(
        cutId: const CutId('cut-30'),
        edge: TimelineBlockEdge.end,
      ),
    ),
  ]) {
    testWidgets('🚨$name: a step reads a cut it leaves alone few times', (
      tester,
    ) async {
      final (session, reads) = await open(tester);
      expect(begin(session), isTrue, reason: '⛔전제');
      for (final step in [1, 2]) {
        session.edgeDrag.updateCutEdgeDrag(step);
        await tester.pump();
      }

      reads.count = 0;
      session.edgeDrag.updateCutEdgeDrag(3);
      await tester.pump();

      expect(reads.count, greaterThan(cuts), reason: '⛔CONTROL: counted');
      expect(reads.count / cuts, lessThanOrEqualTo(readsACut));
      session.edgeDrag.cancelCutEdgeDrag();
      await untilThePanelPicturesLand(
        tester,
        tester
            .widget<StoryboardTabHost>(find.byType(StoryboardTabHost))
            .thumbnails!,
      );
    }, semanticsEnabled: false);
  }
}

final class _Reads {
  int count = 0;
}

/// A cut with a conte of two panels that counts each read of its rows and of
/// its length.
class _CountedCut extends Cut {
  _CountedCut(int at, this._reads)
    : super(
        id: CutId('cut-$at'),
        name: '${at + 1}',
        duration: 48,
        canvasSize: const CanvasSize(width: 640, height: 360),
        layers: [
          Layer(
            id: LayerId('conte-$at'),
            name: 'SB',
            kind: LayerKind.storyboard,
            frames: [
              for (final panel in [0, 1])
                Frame(id: FrameId('panel-$at-$panel'), duration: 1),
            ],
            timeline: {
              for (final panel in [0, 1])
                panel * 24: TimelineExposure.drawing(
                  FrameId('panel-$at-$panel'),
                  length: 24,
                ),
            },
          ),
        ],
      );

  final _Reads _reads;

  @override
  List<Layer> get layers {
    _reads.count += 1;
    return super.layers;
  }

  @override
  int get duration {
    _reads.count += 1;
    return super.duration;
  }
}
