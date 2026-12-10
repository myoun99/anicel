import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart' show trackConteRowId;
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';

import '../../helpers/conte_track_fixture.dart';
import '../../helpers/home_page_probes.dart';
import '../../helpers/until_the_panel_pictures_land.dart';

/// 🗣️F-664 (유저 2026-12-07): 「프레임 선택범위하고 플립하면 풀리게하는거
/// 레이어에도 똑같이 적용하라하지않았나? … 레이어 선택범위 내에서 이동해도
/// 풀리게 하라하지않았나?」 — the conte panel's rail walks through the
/// timeline's door (`EditorSessionManager.walkToRow`): a walk to a row
/// inside the selection lets it go there too. The timeline's walks are
/// held in `one_law_both_entrances_test`.
void main() {
  testWidgets('a walk on the conte rail to a row inside the row selection '
      'lets it go', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: conteTrackProject())),
    );
    await tester.pumpAndSettle();
    await showStoryboardPanel(tester);
    final workspace = tester.widget<EditorWorkspace>(
      find.byType(EditorWorkspace),
    );
    final session = workspace.session;
    final conte = LayerRowAddress(trackConteRowId(conteTrackId));
    session.standOnRow(conte, panel: WorkingPanel.storyboard);
    session.claimStoryboardRow();
    await tester.pumpAndSettle();
    final held = <TimelineRowAddress>[
      const TrackRowAddress(conteTrackId),
      conte,
    ];
    session.rowSelection.value = held;
    await tester.pump();

    // The layer keys' own entrance (`EditorActionIds.layerUp`): a synthetic
    // key reaches no one in this harness (`one_law_both_entrances_test`).
    final before = session.currentRow;
    workspace.layerNav!.step(-1);
    await tester.pumpAndSettle();
    expect(session.currentRow, isNot(before), reason: 'premise: it walked');
    expect(
      held,
      contains(session.currentRow),
      reason: 'premise: the walk landed inside the selection',
    );
    expect(session.rowSelection.value, isEmpty);

    await untilThePanelPicturesLand(
      tester,
      tester.widget<StoryboardPanel>(find.byType(StoryboardPanel)).thumbnails!,
    );
  });
}
