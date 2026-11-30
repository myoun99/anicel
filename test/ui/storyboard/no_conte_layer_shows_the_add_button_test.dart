import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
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
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import '../storyboard_conte_row_probe.dart';
import '../../helpers/storyboard_host.dart';

/// 🗣️H76 (유저 2026-11-24): 「콘티에서 콘티레이어 삭제하면 콘티행 +버튼말고
/// 그냥 빈공간되는데 로직 그냥 콘티레이어가 없으면 +버튼이도록 구조적으로
/// 심플하게 설정」 — a cut with no conte layer wears the button, however it
/// came to have none.
const _trackId = TrackId('add-track');

Layer _conte(String cut) => Layer(
  id: LayerId('$cut-conte'),
  name: 'Conte',
  kind: LayerKind.storyboard,
  frames: [Frame(id: FrameId('$cut-panel'), duration: 1, strokes: const [])],
  timeline: {0: TimelineExposure.drawing(FrameId('$cut-panel'), length: 10)},
);

Layer _rider(String cut) => Layer(
  id: LayerId('$cut-over'),
  name: 'Conte+1',
  kind: LayerKind.storyboard,
  attachedToLayerId: LayerId('$cut-conte'),
  attachedPlacement: AttachedPlacement.above,
  attachedMode: AttachedMode.free,
  frames: [Frame(id: FrameId('$cut-ride'), duration: 1, strokes: const [])],
  timeline: {0: TimelineExposure.drawing(FrameId('$cut-ride'), length: 10)},
);

Cut _cut(String id, List<Layer> rows) => Cut(
  id: CutId(id),
  name: id,
  duration: 10,
  canvasSize: const CanvasSize(width: 640, height: 360),
  layers: [
    Layer(id: LayerId('$id-cel'), name: 'A', frames: const [], timeline: const {}),
    ...rows,
  ],
);

Project _project({required bool rider}) => Project(
  id: const ProjectId('add-project'),
  name: 'Add',
  createdAt: DateTime.utc(2026, 11, 24),
  tracks: [
    Track(
      id: _trackId,
      name: 'Video',
      cuts: [
        _cut('cut-1', [_conte('cut-1'), if (rider) _rider('cut-1')]),
        _cut('cut-2', [_conte('cut-2')]),
      ],
    ),
  ],
);

void main() {
  for (final rider in [false, true]) {
    testWidgets('a cut whose conte layer is deleted wears the add button '
        '${rider ? 'with a row riding it' : 'alone'}', (tester) async {
      final s = await pumpStoryboardHost(tester, _project(rider: rider));
      expect(
        conteCreatePlates(tester, _trackId.value),
        isEmpty,
        reason: 'fixture: every cut has a conte',
      );

      s.selectCut(const CutId('cut-1'));
      s.selectLayer(const LayerId('cut-1-conte'));
      s.layerVerbs.deleteActiveLayer();
      await tester.pumpAndSettle();

      expect(
        s.requireActiveCut.layers.where((row) => row.kind == LayerKind.storyboard),
        isEmpty,
        reason: 'the conte is gone',
      );
      expect(
        conteCreatePlates(tester, _trackId.value),
        hasLength(1),
        reason: 'cut 1 has no conte layer: its stretch is the button',
      );
    });
  }

  testWidgets('every cut whose conte layer is deleted wears the add button — '
      'the last conte of the track gone too', (tester) async {
    final s = await pumpStoryboardHost(tester, _project(rider: true));
    for (final cut in ['cut-1', 'cut-2']) {
      s.selectCut(CutId(cut));
      s.layerVerbs.deleteLayers([LayerId('$cut-conte')], step: 'Delete rows');
      await tester.pumpAndSettle();
    }

    expect(
      conteCreatePlates(tester, _trackId.value),
      hasLength(2),
      reason: 'no cut has a conte layer: every stretch is the button',
    );
  });

  testWidgets('🗣️H76-Q1: a cut whose conte BLOCKS are all selected and '
      'deleted wears the add button', (tester) async {
    final s = await pumpStoryboardHost(tester, _project(rider: false));
    s.standOnRow(
      LayerRowAddress(trackConteRowId(_trackId, seat: 0)),
      panel: WorkingPanel.storyboard,
      globalFrameIndex: 2,
    );
    final panel = StoryboardToolbarPanelContext(s)..selectRowSpan();
    panel.deleteSelectionSubject();
    await tester.pumpAndSettle();

    List<Layer> conte() => s.requireActiveCut.layers
        .where((row) => row.kind == LayerKind.storyboard)
        .toList();
    expect(
      conte().single.timeline,
      isEmpty,
      reason: '⛔전제: the row stays, with no panel on it (F-98)',
    );
    final plates = conteCreatePlates(tester, _trackId.value);
    expect(
      plates,
      hasLength(1),
      reason: 'cut 1 has no conte block: its stretch is the button',
    );

    await tester.tapAt(
      tester.getTopLeft(conteCreateFinder(_trackId.value)) +
          plates.single.center,
    );
    await tester.pumpAndSettle();

    expect(
      conte().single.id,
      const LayerId('cut-1-conte'),
      reason: 'the + lays its panel on the row that stood empty — no second',
    );
    expect(
      [
        for (final exposure in conte().single.timeline.entries)
          (exposure.key, exposure.value.length),
      ],
      [(0, 10)],
      reason: 'one panel covering the cut, as a conte is born with',
    );
    expect(conteCreatePlates(tester, _trackId.value), isEmpty);

    s.historyManager.undo();
    await tester.pumpAndSettle();
    expect(conte().single.timeline, isEmpty, reason: 'one undo takes it');
  });

  testWidgets('🗣️H76-Q1: the conte\'s blocks all deleted on the TIMELINE '
      'show the same button — one answer, whichever panel deleted them', (
    tester,
  ) async {
    final s = await pumpStoryboardHost(tester, _project(rider: false));
    s.selectCut(const CutId('cut-1'));
    s.standOnRow(const LayerRowAddress(LayerId('cut-1-conte')));
    final panel = TimelineToolbarPanelContext(s)..selectRowSpan();
    panel.deleteSelectionSubject();
    await tester.pumpAndSettle();

    expect(
      s.requireActiveCut.layers.byId(const LayerId('cut-1-conte'))?.timeline,
      isEmpty,
      reason: '⛔전제: the timeline took every block and left the row',
    );
    expect(conteCreatePlates(tester, _trackId.value), hasLength(1));
  });
}
