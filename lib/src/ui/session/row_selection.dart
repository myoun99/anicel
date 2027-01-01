import 'package:flutter/foundation.dart';

import '../../models/cut_id.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../models/project.dart' show Project;
import '../../models/timeline_selection_kind.dart';
import '../../models/timeline_row_address.dart';
import '../../models/track_projection_row.dart' show projectionRowInHand;
import '../../services/editing/layer_standing_after_change.dart'
    show celNodeAfterChange, conteRowAfterChange;
import '../../services/history_manager.dart';
import '../../services/project_lookup.dart' show layerAnywhereOrNull;
import '../../services/project_repository.dart';
import '../timeline/property_lane_model.dart' show TimelineDisplayRow;
import 'session_roles.dart';
import 'range_selections.dart';
import 'row_span_selection.dart';

/// The ROW SELECTION — the rows the user swept in the rail, the anchor the
/// sweep started from, and what folding a group does to it — as its own
/// object — the NOTIFIER included: it owns the selection now, and the
/// session plays [SelectionAccess.rowSelection] by handing this one out.
///
/// 🚨A collaborator carved out of `EditorSessionManager` (the audit's SRP cut,
/// 2026-09-02). Measured before cutting: one field of its own and two
/// session members touched. It names the roles it needs in its constructor.
class RowSelection {
  RowSelection({
    required RangeSelections rangeSelections,
    required HistoryManager history,
    required ProjectRepository repository,
    required CutId? Function() standingIn,
  }) : _rangeSelections = rangeSelections,
       _history = history,
       _repository = repository,
       _standingIn = standingIn {
    rowSelection.addListener(_noteSelectedIn);
  }

  /// The cut the session stands in — where a projection row's verbs land
  /// ([layerActedOn]).
  final CutId? Function() _standingIn;

  final RangeSelections _rangeSelections;

  /// The project the selection is counted in ([followConteSeats]).
  final ProjectRepository _repository;

  /// The project [rowSelection] was written in — the one whose seats its
  /// conte rows' addresses count. Noted by the notifier's own listener, so
  /// every write notes it, whoever makes it.
  Project? _selectedIn;

  void _noteSelectedIn() => _selectedIn = _repository.currentProject;

  /// Where a press spread over the selection lands as one step
  /// ([pressAcross], [pickAcross]).
  final HistoryManager _history;


  /// ⑨ (user, 2026-08-12): 「레이어에도 선택 시스템 — 첫 드래그가 선택
  /// (1개/여러 개), 그 다음이 드래그. 타임라인 프레임과 **완전히 같은 순서**」.
  ///
  /// The rail's ROW selection: what the row verbs act on. Separate from
  /// `Standing.currentRow` on purpose — standing is where the frame
  /// verbs aim, this is a set the row verbs sweep — and separate from the
  /// frame range, whose rows are the cells the selection covers rather than
  /// the rows themselves.
  ///
  /// Addresses, not layers, so every drawn row kind can be in it (뿌리 A):
  /// what a row IS never decides whether it can be selected, only what the
  /// edit then does to it.
  final ValueNotifier<List<SelectableRowAddress>> rowSelection =
      ValueNotifier<List<SelectableRowAddress>>(const []);

  /// The sweep that grows [rowSelection] — the one the import window's
  /// file rows are swept by too (H91).
  late final RowSpanSelection<SelectableRowAddress> _sweep =
      RowSpanSelection<SelectableRowAddress>(rowSelection);

  bool _disposed = false;

  void dispose() {
    _disposed = true;
    rowSelection.dispose();
  }

  /// Whether [row] is selected — by its own address, or a lane by the layer
  /// every door acts on for it ([layerActedOn]): a storyboard projection
  /// row's lane and its row in hand's are ONE lane, and the selection holds
  /// whichever name its press gave. 🗣️F-476: the conte rail stands on a
  /// conte row's seat (F-322) while an fx header's sweep names the chain's
  /// layer, so a press standing there read as one outside the selection,
  /// and the stand that moved to the press let go of what the next drag
  /// was to move.
  bool rowIsSelected(SelectableRowAddress row) {
    final selection = rowSelection.value;
    if (selection.contains(row)) {
      return true;
    }
    final inHand = _laneInHand(row);
    return selection.any((selected) => _laneInHand(selected) == inHand);
  }

  /// [row], a lane, as its row in hand's lane ([layerActedOn]).
  SelectableRowAddress _laneInHand(SelectableRowAddress row) => switch (row) {
    LaneRowAddress(:final layerId, :final laneId) => LaneRowAddress(
      layerActedOn(layerId),
      laneId,
    ),
    _ => row,
  };

  /// A press that lands OUTSIDE the current selection starts a fresh one —
  /// the cells' rule, transposed (their range gesture's `isInSelection`).
  void beginRowSelection(SelectableRowAddress anchor) {
    _rangeSelections.claimSelection(TimelineSelectionKind.rows);
    _sweep.begin(anchor);
  }

  /// A SHIFT press on [pressed] begins the selection from [standing], the
  /// row its rail stands on (🗣️I-182, [RowSpanSelection.beginFrom]) —
  /// inside the selection or out of it: the press selects, it never moves.
  void beginRowSelectionFrom(
    SelectableRowAddress standing,
    SelectableRowAddress pressed,
  ) {
    _rangeSelections.claimSelection(TimelineSelectionKind.rows);
    _sweep.beginFrom(standing, pressed);
  }

  /// Grows the live selection to [rowDelta] rows from its anchor, through
  /// the SAME law the cell span uses — the rail's own drawn row list, so a
  /// row that is visible is selectable and a new row kind needs no wiring.
  void updateRowSelection(List<TimelineDisplayRow> rows, int rowDelta) =>
      updateRowSelectionOver([for (final row in rows) row.address], rowDelta);

  /// [updateRowSelection] over a rail's rows by their addresses — the
  /// storyboard's, which are no one stack's display rows (F-322).
  void updateRowSelectionOver(List<SelectableRowAddress> rows, int rowDelta) =>
      _sweep.over(rows, rowDelta);

  void endRowSelection() => _sweep.end();

  /// 🗣️F-322: the selected conte rows follow their rows to the seats an
  /// edit moved them to — a drag, a delete, an undo — and a row the edit
  /// took leaves the selection ([conteRowAfterChange]): what disappears
  /// never keeps it. The session asks it with every change it announces.
  void followConteSeats() {
    final before = _selectedIn;
    final after = _repository.currentProject;
    if (before == null || after == null || identical(before, after)) {
      return;
    }
    _selectedIn = after;
    final selection = rowSelection.value;
    final next = [
      for (final row in selection)
        ?switch (row) {
          final CelNodeRowAddress node => celNodeAfterChange(
            node,
            before: before,
            after: after,
          ),
          final TimelineRowAddress row => conteRowAfterChange(
            row,
            before: before,
            after: after,
          ),
        },
    ];
    if (!listEquals(next, selection)) {
      rowSelection.value = next;
    }
  }

  void clearRowSelection() => _sweep.clear();

  /// The cels and what is inside them, of the lines selected
  /// ([CelNodeRowAddress]).
  List<CelNodeHeld> get selectedCelNodes => [
    for (final row in rowSelection.value)
      if (row is CelNodeRowAddress) row.held,
  ];

  /// What a press on [pressed]'s own button reaches: every line of its kind
  /// selected where it is one of them, and it alone where it is not — a
  /// row's ([rowsActedOnBy]).
  List<CelNodeHeld> celNodesActedOnBy(CelNodeHeld pressed) =>
      rowSelection.value.contains(CelNodeRowAddress(pressed))
      ? selectedCelNodes
      : [pressed];

  /// Lets go of the lines the layer panel shows no more, [shown] being those
  /// it does: a cel's lines go with the playhead, and a hand that cannot see
  /// one holds it no longer.
  void letGoOfCelNodesBut(Set<SelectableRowAddress> shown) {
    if (_disposed) {
      return;
    }
    final kept = [
      for (final row in rowSelection.value)
        if (row is! CelNodeRowAddress || shown.contains(row)) row,
    ];
    if (kept.length != rowSelection.value.length) {
      rowSelection.value = kept;
    }
  }

  /// 🚨H6 (유저 2026-08-21) — THE FOLD LAW'S OTHER HALF.
  ///
  /// > 「이 앱의 특징은 **행이 보이는 곳만 조작**한다는 점임. 지금 레이어의
  /// > 프레임블록+fx행 선택범위하고 레이어 접고 펼치면 **fx행까지 선택한 게
  /// > 남아있는데**, 접을 때 **선택범위 바꿔서 사라진 건 선택 안 하게**
  /// > 되도록. 접고나서 이동할 때 fx행 반영 안 되는거 보니 **로직적으론 잘
  /// > 되있는거같고 선택범위 UI만** 그에 맞춰 제대로」
  ///
  /// ⛔The law above already SAID this — 「what disappears never keeps the
  /// selection」 — and only ever did it for the ONE standing row. The
  /// selection BAND kept its folded rows, so the band drew over rows that
  /// were no longer on screen while the verbs (correctly) ignored them:
  /// the user's own reading, that the logic was right and the UI was not.
  ///
  /// The swallower takes their place rather than the selection emptying —
  /// the same answer the standing row gets, for the same reason. A user
  /// who had rows selected still has rows selected after a fold.
  void foldRowSelection({
    required bool Function(SelectableRowAddress address) vanished,
    required SelectableRowAddress swallower,
  }) {
    final selection = rowSelection.value;
    if (selection.isEmpty) {
      return;
    }
    final kept = [
      for (final address in selection)
        if (!vanished(address)) address,
    ];
    if (kept.length == selection.length) {
      return;
    }
    rowSelection.value = kept.isEmpty
        ? [swallower]
        : (kept.contains(swallower) ? kept : [...kept, swallower]);
  }

  /// ㊵: the rows a drag on [movingId] carries because they are SELECTED.
  ///
  /// Empty unless the pressed row is itself in the selection — a drag that
  /// starts outside one is an ordinary single-row move, and ⑨ already made
  /// that press a fresh SELECT rather than a move. Only layer rows count:
  /// lanes and headers ride their layer, they do not re-order.
  Set<LayerId> rowSelectionCarriedBy(LayerId movingId) =>
      _selectedLayerRows.contains(movingId)
      ? rowsActedOnBy(movingId)
      : const <LayerId>{};

  /// The selected rows that are layer rows.
  Set<LayerId> get _selectedLayerRows => {
    for (final row in rowSelection.value)
      if (row is LayerRowAddress) row.layerId,
  };

  /// The rows a press on [pressedId] acts on: the whole selection when the
  /// pressed row is in it, that row alone when it is not.
  ///
  /// 🚨THE DEFAULT FOR EVERY SELECTION-BOUND ACTION (유저 2026-09-11, the
  /// reference button's rasterize: 「선택상태 안의 레이어를 래스터라이즈버튼
  /// 누르면 선택한것들 래스터라이즈하고, 밖의 레이어를 래스터라이즈버튼누르면
  /// 그 밖에있는것만 래스터라이즈. 앞으로 비슷한 상황에서 선택관련해서
  /// 동작할거있으면 이걸 기본으로」). It is the answer the row drag already
  /// gives ([rowSelectionCarriedBy]) and the import window's cells give
  /// (H91), so every one of them asks [rowsActedOnWithin]. ⚠️What a press
  /// does to the selection ITSELF is not part of the rule — the user did not
  /// say — so nothing here touches [rowSelection].
  Set<LayerId> rowsActedOnBy(LayerId pressedId) =>
      rowsActedOnWithin(_selectedLayerRows, pressedId);

  /// The layer a verb on the row [rowId] acts on: a storyboard projection
  /// row's row in hand ([projectionRowInHand]) — the row the selection and
  /// the press name it by is ONE row over every cut, and the verb lands in
  /// one of them — and every other row's own layer.
  LayerId layerActedOn(LayerId rowId) =>
      _layerActedOnIn(_standingIn(), rowId);

  LayerId _layerActedOnIn(CutId? cut, LayerId rowId) {
    final project = _repository.currentProject;
    return project == null
        ? rowId
        : projectionRowInHand(
                project,
                rowId,
                standingIn: cut,
              )?.row.id ??
              rowId;
  }

  /// [rowsActedOnBy] as the layers its verbs act on ([layerActedOn]).
  Set<LayerId> layersActedOnBy(LayerId pressedId) => {
    for (final id in rowsActedOnBy(pressedId)) layerActedOn(id),
  };

  /// The selected rows as the layers a verb on the selection acts on, in
  /// selection order ([layerActedOn]); only layer rows count.
  List<LayerId> get selectedLayerIds => selectedLayerIdsIn(_standingIn());

  /// [selectedLayerIds], standing in [cut].
  List<LayerId> selectedLayerIdsIn(CutId? cut) => [
    for (final row in rowSelection.value)
      if (row is LayerRowAddress) _layerActedOnIn(cut, row.layerId),
  ];

  /// 🚨A PRESS INSIDE THE SELECTION IS A PRESS ON EVERY SELECTED ROW
  /// (row-buttons-act-on-the-selection, 유저 2026-09-25, answering
  /// clear-all-marks-meaning-Q1: 「선택범위 내부 레이어 조절하면 선택범위
  /// 레이어 모두 적용. 언두하나. 바깥 레이어 조절하면 바깥 그 레이어만
  /// 조절 … 그거 로직 발견해서 통합시켜서 적용」) — the rows are
  /// [rowsActedOnBy]'s, the rule the row drag and the reference button
  /// already answer by.
  ///
  /// A two-state button SETS the pressed row's new value on every row the
  /// press acts on: a row is flipped only when it still shows what the
  /// pressed row showed, and a row without the button ([valueOf] null) is
  /// passed by. That is the column swipe's rule (`RailColumnSwipe`: only the
  /// rows that disagree are touched), so a swipe that starts on a selected
  /// row paints on from what this press set, and a linked row a flip already
  /// mirrored is not flipped back. It lands as ONE undo step.
  void pressAcross(
    LayerId pressedId, {
    required bool? Function(LayerId id) valueOf,
    required void Function(LayerId id) flip,
    required String description,
  }) {
    final pressed = layerActedOn(pressedId);
    if (_takesNoPress(pressed)) {
      return;
    }
    _pressEach(
      (pressed: pressed, rows: layersActedOnBy(pressedId)),
      valueOf: (id) => _takesNoPress(id) ? null : valueOf(id),
      flip: flip,
      description: description,
    );
  }

  /// [pressAcross] of a lane row's button — an fx header's switch: every lane
  /// row selected is pressed when [pressed] is one of them, that one alone
  /// when it is not. 🗣️유저 2026-12-29, of effects: 「타임라인이랑 동작
  /// 다른게 또 버그네 … 다 기존재료 쓰면 되는것들인데」.
  void pressLanesAcross(
    LaneRowAddress pressed, {
    required bool? Function(LaneRowAddress lane) valueOf,
    required void Function(LaneRowAddress lane) flip,
    required String description,
  }) => _pressEach(
    (pressed: pressed, rows: lanesActedOnBy(pressed)),
    valueOf: valueOf,
    flip: flip,
    description: description,
  );

  /// The lane rows a press on [pressed] acts on ([rowsActedOnBy]'s rule).
  Set<LaneRowAddress> lanesActedOnBy(LaneRowAddress pressed) =>
      rowIsSelected(pressed)
      ? {
          for (final row in rowSelection.value)
            if (_laneInHand(row) case final LaneRowAddress lane) lane,
        }
      : {pressed};

  /// [flip] on `pressed` and on every one of `rows` that shows what it showed
  /// ([valueOf]) — none that shows nothing. One undo step.
  void _pressEach<T>(
    ({T pressed, Set<T> rows}) press, {
    required bool? Function(T row) valueOf,
    required void Function(T row) flip,
    required String description,
  }) {
    final (:pressed, :rows) = press;
    final shown = valueOf(pressed);
    if (shown == null) {
      flip(pressed);
      return;
    }
    _history.runAsOneStep(description, () {
      // Read live, row by row — the pressed row too: a flip that mirrored
      // into a row later in the list has already set it.
      for (final row in rows) {
        if (valueOf(row) == shown) {
          flip(row);
        }
      }
    });
  }

  /// A pick on [pressedId] — a label, a blend mode — made on every row the
  /// press acts on ([rowsActedOnBy]) as ONE undo step. [pick] is asked row
  /// by row, and a row without the control answers by doing nothing.
  void pickAcross(
    LayerId pressedId,
    void Function(LayerId id) pick, {
    required String description,
  }) {
    final rows = layersActedOnBy(pressedId);
    _history.runAsOneStep(description, () {
      for (final id in rows) {
        if (!_takesNoPress(id)) {
          pick(id);
        }
      }
    });
  }

  /// Whether [id] is a row of a kind this build has no word for, which
  /// takes no button's press, nor any pick — only its delete (🗣️유저 12-10,
  /// card files-open-across-versions-from-the-public-release -Q4 「제자리에
  /// 고정 — 지우기만 된다」): pressed, it does nothing; under a press on
  /// another row, it is passed by.
  bool _takesNoPress(LayerId id) =>
      layerAnywhereOrNull(_repository.requireProject(), id)?.kind ==
      LayerKind.unread;
}
