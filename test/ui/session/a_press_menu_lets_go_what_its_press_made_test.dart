import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

/// 🗣️F-676 (유저 2026-12-09): 「우클릭 시 앱이 만든 선택범위만 지우도록.
/// 즉 유저가 레이어 여러개 선택하고 우클릭하고 끝나면 선택범위
/// 안사라지게. 규칙만 단순하게 법 단순하게해서 해결」 — what a press menu
/// lets go as it closes, by the marks it took round its press
/// (`RangeSelections.letGoWhatThePressMade`). The panels' own presses are
/// in a_held_or_right_clicked_row_opens_its_press_menu_test.
void main() {
  late EditorSessionManager session;
  late List<LayerRowAddress> rows;

  setUp(() {
    session = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(session.dispose);
    session.layerStack.addLayerOfKind(LayerKind.animation);
    rows = [
      for (final layer in session.requireActiveCut.layers)
        LayerRowAddress(layer.id),
    ];
  });

  void select(LayerRowAddress row) => session.rowSelectionVerbs
    ..beginRowSelection(row)
    ..endRowSelection();

  test('the selection the press made goes', () {
    final selections = session.rangeSelections;
    final before = selections.holdSelections();
    select(rows.first);
    final made = selections.holdSelections();

    selections.letGoWhatThePressMade(before: before, made: made);

    expect(session.rowSelection.value, isEmpty);
  });

  test('one the press was made inside stays — the hand\'s', () {
    select(rows.first);
    final selections = session.rangeSelections;
    final before = selections.holdSelections();

    selections.letGoWhatThePressMade(before: before, made: before);

    expect(session.rowSelection.value, [rows.first]);
  });

  test('🗣️F-649: one a row of the menu began after the press\'s stays — '
      'the row\'s', () {
    final selections = session.rangeSelections;
    final before = selections.holdSelections();
    select(rows.first);
    final made = selections.holdSelections();
    select(rows.last);

    selections.letGoWhatThePressMade(before: before, made: made);

    expect(session.rowSelection.value, [rows.last]);
  });

  // 🗣️F-676 「유저가 레이어 여러개 선택하고 우클릭하고 끝나면 선택범위
  // 안사라지게」 — the first words were 「레이어나 블록 우클릭」 (검증/서피스
  // 12-15: a block pressed inside picked rows left none).
  test('🗣️F-676: the one a press let go comes back — rows picked, a band '
      'begun on one of them', () {
    final drawing = session.activeLayerId!;
    session
      ..selectFrameIndex(0)
      ..createDrawingAtCurrentFrame();
    session.rowSelectionVerbs
      ..beginRowSelection(rows.first)
      ..updateRowSelectionOver(rows, rows.length - 1)
      ..endRowSelection();
    expect(session.rowSelection.value, rows, reason: '⛔premise');
    final selections = session.rangeSelections;
    final before = selections.holdSelections();
    selections.updateFrameRangeSelectionDrag(
      layerId: drawing,
      anchorIndex: 0,
      headIndex: 0,
    );
    expect(session.frameRangeSelection.value, isNotNull, reason: '⛔premise');
    expect(session.rowSelection.value, isEmpty, reason: '⛔premise');
    final made = selections.holdSelections();

    selections.letGoWhatThePressMade(before: before, made: made);

    expect(session.frameRangeSelection.value, isNull);
    expect(session.rowSelection.value, rows);
  });
}
