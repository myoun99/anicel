import '../../core/signed_memo.dart';
import '../../models/cut.dart' show Cut;
import '../../models/cut_id.dart';
import '../../models/cut_position.dart' show cutPositionOf;
import '../../models/layer.dart';
import '../../models/layer_folder.dart';
import '../../models/layer_id.dart';
import '../../models/project.dart';
import '../../services/cut_frame_composite_plan.dart'
    show clipBaseOf, clipsToLayerBelow;
import '../../services/project_lookup.dart' show projectLayersAnywhere;
import '../../services/project_tree_editor.dart';
import 'row_selection.dart';
import 'session_roles.dart';

/// VISIBILITY SOLO — showing the layers selected, or the one stood on, alone
/// and remembering what the others
/// looked like so leaving solo restores them — as its own object: the
/// snapshot, the cut it was taken in, and the toggles that enter and leave.
///
/// 🚨A collaborator carved out of `EditorSessionManager` (the audit's SRP cut,
/// 2026-09-02). Measured before cutting: three fields of its own and eight
/// session members touched. It names the roles it needs in its constructor.
class VisibilitySolo {
  VisibilitySolo({required ProjectAccess project, required SelectionAccess selection, required ChangeSink changes, required TimelineAccess timeline, required RowSelection rowSelection}) : _project = project, _selection = selection, _changes = changes, _timeline = timeline, _rowSelection = rowSelection;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final ChangeSink _changes;
  final TimelineAccess _timeline;
  final RowSelection _rowSelection;

  // ↩️The SE solo set lived here with its toggle (AUDIO-PRO R1) — monitoring
  // state the S row's mixer set. F-577 (유저 2026-11-10: 「음소거나
  // 솔로버튼도 그냥 삭제」) took its one door away, and the set with it.

  /// The legend eye's SOLO MODE (R4 #7 rework — REAL eye flips, user rule):
  /// engaging it snapshots every row's eye (cut layers + track SE) but the
  /// camera's, the camera view (F-363-Q2), turns every other non-active eye
  /// OFF and the active one ON, with what it needs to show (its folders, the
  /// base it clips to) — the rows show it and playback/fill follow
  /// naturally, exactly like clicking the eyes by hand (view-ish controller
  /// writes, not undoable). Switching the active layer re-solos;
  /// disengaging restores each eye from the snapshot.
  ///
  /// 🚨THE MODE IS THE SESSION'S, THE SNAPSHOT A CUT'S (F-635, 유저
  /// 2026-12-01: 「콘티패널에서 콘티레이어의 활성레이어 솔로가 다른컷
  /// 콘티레이어 넘어가면 풀림」): leaving a cut puts its eyes back
  /// ([_leaveCut]) and the mode stays up, soloing the row you stand on in
  /// the cut you come to ([syncVisibilitySolo]) — by every door that
  /// changes the cut, a press, a step, a scrub, a command's. A gap has no
  /// row to solo: the mode waits there for the next cut. ↩️Leaving the cut
  /// exited the mode; I-57-Q1 (10월) let it — 「솔로도 일단 풀려도 됨.
  /// 솔로만 상태 기억할지 나중에 판단하고싶음」 — and this card is that
  /// 「나중에」.
  ///
  /// 🚨★★NO PART OF IT IS AN UNDO STEP (F-125, 유저 2026-09-15: 「비지블
  /// 솔로모드 전환은 언두에 기록안되게. 스트로크하고 솔로모드하고 언두했는데
  /// 솔로모드가 언두 되고싶지않아」 · 「캔버스 관련 확대나 축소가 언두에
  /// 기록안되는거랑 같은 느낌 … 진짜 표시용만 바꿀뿐인거거든」).
  ///
  /// ↩️The 2026-08-29 round (#1345, 「눈을 껏다키든 뭐든 다 언두」) had put the
  /// solo's flips into history as batches while the MODE stayed outside it.
  /// Undoing those eyes moved the document, the tidy-up after the step
  /// re-soloed for the mode that was still on, and the re-solo wrote a fresh
  /// entry — so each press undid the entry the press before it had made, and
  /// nothing from before the solo could be reached. Entering, leaving and
  /// following the active row all write the eyes straight through the
  /// repository now ([_writeEyes]); an eye clicked by hand still undoes.
  bool _layerVisibilitySoloEnabled = false;

  Map<LayerId, bool>? _visibilitySoloSnapshot;

  CutId? _visibilitySoloCutId;

  bool get layerVisibilitySoloEnabled => _layerVisibilitySoloEnabled;

  void toggleLayerVisibilitySolo() {
    if (_layerVisibilitySoloEnabled) {
      _exitVisibilitySolo();
    } else {
      _layerVisibilitySoloEnabled = true;
      _rowSelection.rowSelection.addListener(_followWhatIsPicked);
      _upIn(_timeline.editingSession.activeCutId);
    }
    _changes.notifyChanged();
  }

  /// The solo up in [cut] — the cut it was up in left first, its eyes put
  /// back ([_leaveCut]); in none, standing in a gap.
  void _upIn(CutId? cut) {
    _leaveCut();
    if (cut == null) {
      return;
    }
    _visibilitySoloCutId = cut;
    // Filled by the solo's own pass ([_applyVisibilitySolo]).
    _visibilitySoloSnapshot = {};
    _applyVisibilitySolo();
  }

  void _followWhatIsPicked() {
    if (_applyVisibilitySolo()) {
      _changes.notifyChanged();
    }
  }

  /// The rows of [stack], [cut]'s, the solo is of: every layer selected, or
  /// [stoodOn] where none is.
  ///
  /// 🗣️places-that-act-on-one-of-several-picked-Q2 (유저 2027-01-01):
  /// 「모두보이게. 이는 솔로인 상태에서 선택풀면 서있는레이어만으로 바뀌고 다시
  /// 선택시작하면 모두보이게 되기시작하고 그렇게되도록」 — so it is what is
  /// selected NOW, asked as it changes ([_followWhatIsPicked]), and never
  /// what was as the solo began. Layers alone: a range of blocks, a lane or
  /// a cel selected is no layer selected ([RowSelection.selectedLayerIds]).
  /// ↩️The one stood on alone, whatever was selected with it.
  List<LayerId> _soloedIn(
    List<Layer> stack,
    Cut? cut, {
    required LayerId stoodOn,
  }) {
    final picked = [
      for (final id in _rowSelection.selectedLayerIdsIn(cut?.id))
        if (stack.byId(id) != null) id,
    ];
    return picked.isEmpty ? [stoodOn] : picked;
  }

  /// Re-solos to what is in hand NOW ([_soloedIn]), and says whether an eye
  /// was turned. Each row joins the snapshot with
  /// its eye from before the solo first flips it — the rows there when it
  /// began, and those born during it — so exiting restores them all.
  /// ⛔Not the camera's: its eye is the camera VIEW, which the legend's bulk
  /// switches leave alone ([LayerKind.hasPictureEye], F-363-Q2).
  bool _applyVisibilitySolo() {
    final activeId = _selection.activeLayerId;
    final snapshot = _visibilitySoloSnapshot;
    if (activeId == null || snapshot == null) {
      return false;
    }
    // ↩️Two history batches stood here (2026-08-29: 「Two batches, not one
    // per row: Solo hides most of the stack and shows a few, and each side
    // is one undo step rather than a screenful」). F-125 took the solo out of
    // history altogether — see [_layerVisibilitySoloEnabled].
    final (rows, cut) = (_project.layers, _project.activeCutOrNull);
    final flips = _flipsSoloing(
      rows,
      cut,
      _soloedIn(rows, cut, stoodOn: activeId),
      before: _eyeBeforeIn(snapshot),
    );
    if (flips.isEmpty) {
      return false;
    }
    _writeEyes(flips);
    return true;
  }

  /// 🗣️H98 (유저 2026-11-26: 「레이어이동도 재생헤드가 진짜 그림 준비되면
  /// 이동하는거랑 같은법 적용해서 준비되면 이동하도록? 레이어솔로하고
  /// 다른레이어 이동하는 상황이라던가」): [cut] as the canvas shows it standing
  /// on [row] — the eyes the solo gives its rows there, written nowhere —
  /// what a move to [row] waits for the picture of (`StandsWithItsPicture`).
  /// [cut] itself where no row is named, the solo is not up, or it would
  /// flip no eye there.
  ///
  /// A cut the solo is not up in yet is shown as it will be once the move
  /// comes to it (F-635, [syncVisibilitySolo]): each row's eye from before
  /// the solo as the snapshot keeps it — a track's row, which every cut
  /// shows — else the row's own.
  Cut cutStoodOn(Cut cut, LayerId? row) {
    if (row == null ||
        !_layerVisibilitySoloEnabled ||
        cut.layers.byId(row) == null) {
      return cut;
    }
    final flips = _flipsSoloing(
      cut.layers,
      cut,
      // A press outside what is selected has let go of it by now
      // ([Standing.standOnRow]).
      _soloedIn(cut.layers, cut, stoodOn: row),
      // A copy, so nothing is written down.
      before: _eyeBeforeIn({...?_visibilitySoloSnapshot}),
    );
    if (flips.isEmpty) {
      return cut;
    }
    return cut.copyWith(
      layers: [
        for (final layer in cut.layers)
          switch (flips[layer.id]) {
            final shown? => _eyeRestoredTo(shown)(layer),
            null => layer,
          },
      ],
    );
  }

  /// A row's eye from before the solo: [snapshot]'s, where it has one;
  /// else the row's own, which [snapshot] keeps from then on.
  bool Function(Layer layer) _eyeBeforeIn(Map<LayerId, bool> snapshot) =>
      (layer) => snapshot.putIfAbsent(layer.id, () => layer.isVisible);

  /// The eyes the solo of [rows] flips among [stack], the rows of [cut]:
  /// each row's eye from before the solo as [before] answers it.
  Map<LayerId, bool> _flipsSoloing(
    List<Layer> stack,
    Cut? cut,
    List<LayerId> rows, {
    required bool Function(Layer layer) before,
  }) {
    final (:keepShown, :heldByIt) = _rowsTheSoloShows(stack, cut, rows);
    // ⛔ONE pass, and the eye is read ONCE per row. Splitting the two
    // batches into two comprehensions read the row's own eye twice, and
    // `hidden_folder_is_hidden_test`'s downward ratchet caught it — that
    // count only goes down, because every extra place that re-derives
    // "is this row shown" is a place a hidden folder can be forgotten.
    final flips = <LayerId, bool>{};
    for (final layer in stack.where((row) => row.kind.hasPictureEye)) {
      final was = before(layer);
      // A row selected beside the folder it is in is one of the solo's own.
      final shouldShow =
          keepShown.contains(layer.id) || heldByIt.contains(layer.id) && was;
      if (layer.isVisible == shouldShow) {
        continue;
      }
      flips[layer.id] = shouldShow;
    }
    return flips;
  }

  /// The rows the solo of [rows] shows: those it turns on
  /// whatever their eyes ([keepShown]), and those that show the eyes they
  /// had before it ([heldByIt]).
  ({Set<LayerId> keepShown, Set<LayerId> heldByIt}) _rowsTheSoloShows(
    List<Layer> stack,
    Cut? cut,
    List<LayerId> rows,
  ) {
    // 🚨F-470 (유저 2026-10-25): 「클리핑 기능이 작동하는 레이어에 솔로시 지금
    // 한 행만 보여서 그림이 사라지는데, 클튜나 포토샵 확인한 바로는 보여야할것들이
    // 보임 … b를 솔로하면 b랑 a랑 남아서 보임. c를 솔로하면 a랑 c랑 남아서
    // 보임」. A row that clips to the layer below shows only where its base
    // has pixels, so the base is soloed with it — the composite's own base
    // ([clipBaseOf]), and none of the rows that clip to it besides.
    final soloed = {
      for (final id in rows) ...[
        id,
        if (stack.byId(id) case final row?
            when cut != null && clipsToLayerBelow(row))
          ?clipBaseOf(cut, row)?.id,
      ],
    };
    return (
      // 🚨THE ANCESTORS STAY ON. Solo means "show this row alone", and a row
      // inside a folder is not shown by its own eye — turning every OTHER
      // row off turned its folders off with them, so soloing a row inside a
      // folder hid the very thing it was soloing. On the editing canvas that
      // read as "nothing happened"; in playback and export the frame came
      // out EMPTY.
      keepShown: {
        for (final id in soloed) ...{
          id,
          for (final folder in stack.ancestryOf(stack.byId(id)?.folderId))
            folder.id,
        },
      },
      // 🚨AND STANDING ON A FOLDER SOLOS WHAT IT HOLDS (F-129, 유저
      // 2026-09-14: 「폴더에 서있으면 폴더 내용물 전부 on해서 보여주도록.
      // 중첩이 몇개있던 관계없이 내용물 전부」) — its whole subtree, the
      // folders nested in it and their rows too. A row that holds nothing has
      // an empty subtree, so every row asks this one way — a folder a row
      // clips to as well.
      //
      // ↩️F-324 (유저 2026-10-09): 「폴더 비지블솔로시, 내부 레이어 모든게
      // on되서 보이는데, 그게아니라 내부에서 off해둔 레이어는 그거 유지해서
      // 보여주도록」. The subtree was turned ON whatever its own eyes said, so
      // a row hidden inside the folder came up with it. Each row it holds
      // shows the eye it had BEFORE the solo — the snapshot's, not the one
      // the solo gave it while you stood somewhere else.
      heldByIt: {
        for (final id in soloed)
          for (final member in stack.subtreeMembersOf(id)) member.id,
      },
    );
  }

  /// 🚨★★★**THE FILE NEVER SEES A VIEW STATE.**
  ///
  /// 🗣️유저 2026-09-18 (F-153): 「활성레이어 솔로는 **저장시 저장안되도록**.
  /// 지금 솔로 on한상태로 저장하고 열면 **적용된채로 모드는 off**되있는
  /// 상태」 — answered on `solo-and-the-saved-file` with 「**저장이 솔로
  /// 이전의 눈을 기록한다**」.
  ///
  /// ⛔**BOTH LAWS SURVIVE, and that is why it is here and not in the
  /// door.** The eyes really do flip — 유저's own rule (「REAL eye flips」,
  /// 08-29) — so a save cannot simply refuse to look at them; it has to
  /// know what they were BEFORE, and the only thing that knows is the
  /// snapshot this object is already holding for the exit.
  ///
  /// ⚠️Identity with no solo up: a caller never has to ask first, so no
  /// write path can be the one that forgot.
  ///
  /// 🚨**THE SAME SEAM THE EXIT USES** ([updateLayerAnywhere], which is
  /// what `repository.updateLayer` is). ⛔A walk of `tracks → cuts →
  /// layers` written here instead would be the same algorithm spelled
  /// twice — and the second spelling was already WRONG: the eye rows are
  /// not only a cut's layers. A track's SE rows and its transition row
  /// live BESIDE the cuts, reach the cut's row list as display clones,
  /// and the solo flips them like any other row. Only the anywhere seam
  /// knows all three places.
  ///
  /// 🚨**AND LAID AS THE WRITE LAYS IT** (`settledAsWritten`): a row of a
  /// track's conte wears its head — the eye one for every cut of the track
  /// (I-73 「눈이랑 불투명도조차 링크」) — so the exit's write of the row the
  /// snapshot names puts back the same row in every cut. ↩️Put back by id
  /// alone, a solo standing in one cut left the conte rows of every other
  /// cut hidden here: their pictures were drawn again in the solo, and the
  /// file kept it (🗣️a-solo-redraws-the-conte-panel-pictures-Q3, 유저
  /// 2026-12-05 「이번주에 고치자」).
  ///
  /// One project for the same [project] while the solo stands, so what a
  /// memo keeps on it holds — the export window's plans and pages are kept
  /// on the project they were read off ([projectAsSaved]).
  Project projectAsSavedWithoutSolo(Project project) {
    final snapshot = _visibilitySoloSnapshot;
    if (snapshot == null) {
      return project;
    }
    return _projectsWithoutSolo.resolve(
      project,
      snapshot,
      () => _project.repository.settledAsWritten(
        updateLayersAnywhere(project, _eyesOf(project, snapshot)) ?? project,
      ),
    );
  }

  /// [projectAsSavedWithoutSolo]'s project for each project, under the
  /// snapshot it was made with — as [_cutsWithoutSolo] keeps a cut's.
  final SignedMemo<Map<LayerId, bool>, Project> _projectsWithoutSolo =
      SignedMemo('projects without the solo', same: identical);

  /// The project as it stands, as the file has it
  /// ([projectAsSavedWithoutSolo]): what a save writes, and what every
  /// export draws.
  ///
  /// 🗣️a-solo-redraws-the-conte-panel-pictures-Q2 (유저 2026-12-02:
  /// 「내보내기는 솔로를 안 본다 (전부)」): a film, a conte PDF, a paper's
  /// image — every file the export window writes, and 「다른 이름으로 저장」's
  /// picture, which is its image tab's (backlog-21-Q7) — goes out with the
  /// eyes from before the solo, as the save does (F-153). ⛔Not what the
  /// screen is read for: the cut tool's 「표시」 cuts out of what is shown
  /// (I-163), the solo and all.
  Project get projectAsSaved =>
      projectAsSavedWithoutSolo(_project.repository.requireProject());

  /// [layers] with each eye as an EDIT sees it: on where the user switched
  /// it on, and on where the screen shows it. Identity with no solo up.
  ///
  /// 🚨F-399 (유저 2026-10-18): 「활성레이어 솔로 상태라도 여러 행의 블록
  /// 선택하고 변형작동시 가능하게하도록. 지금 현재 서있는 레이어만
  /// 적용되는듯」. A pixel verb acts on the rows that are switched on
  /// (유저 08-27), and the solo switched none of them off for an edit: it is
  /// display (F-125: 「진짜 표시용만 바꿀뿐」), and the file keeps the eyes
  /// from before it (F-153). So a row the solo hides is on where the file
  /// has it on.
  ///
  /// 🚨F-458 (유저 2026-10-23): 「비지블 off인 레이어에서 활성레이어솔로인
  /// 상태라도 색변환이나 그런 보여야만 할수있는 조작관련 가능하게. 왜냐면
  /// 보이고있는거니까」. Nor is a row the solo SHOWS off for an edit — the
  /// one you stand on, the folders above it and the base it clips to
  /// (F-470), whatever the user had left their eyes at: the screen shows
  /// it, so an edit reaches it.
  /// ↩️F-399 asked the file's eye there too — 「a row the solo shows only
  /// because you stand on it is not one an edit reaches」, the session's
  /// own call (10-21) — so the row you were looking at refused its colour
  /// edit.
  List<Layer> layersAsAnEditSees(List<Layer> layers) {
    final snapshot = _visibilitySoloSnapshot;
    if (snapshot == null) {
      return layers;
    }
    return [
      for (final layer in layers)
        switch (snapshot[layer.id]) {
          true => _eyeRestoredTo(true)(layer),
          _ => layer,
        },
    ];
  }

  /// [cut] as the file has it — the cut of its id in [projectAsSaved], each
  /// row's eye from before the solo — what a panel's picture of it is made
  /// of. [cut] itself with no solo up, or where the project has no cut of
  /// its id; and one cut for the same project while the solo stands, so
  /// what a memo keeps on it holds (the panel pictures' signatures, I-22).
  ///
  /// ⛔Not each row of [cut] put back by its id: a conte row's eye is its
  /// track's head, which another cut's solo turns
  /// ([projectAsSavedWithoutSolo]).
  ///
  /// 🗣️a-solo-redraws-the-conte-panel-pictures-Q1 (유저 2026-12-02: 「활성
  /// 레이어 솔로하고 시간지나면 콘티패널 그림들 솔로대로 다시만드는데, 솔로
  /// 상태일땐 안만드는거 어떻지?」 — 「1번대로」 = 「콘티 패널 그림은 솔로를 안
  /// 본다」): a panel's picture shows the cut as the solo found it, so
  /// engaging or leaving the solo draws none of them again, and a stroke
  /// drawn during it lands in them with the other rows showing.
  Cut cutAsWithoutSolo(Cut cut) => _visibilitySoloSnapshot == null
      ? cut
      : cutPositionOf(projectAsSaved, cut.id)?.cut ?? cut;

  /// What 「put this row's eye back to what the snapshot remembers」 MEANS,
  /// spelled once. [_leaveCut] writes it into the session,
  /// [projectAsSavedWithoutSolo] into the project being saved — the one a
  /// panel's picture is made of ([cutAsWithoutSolo]) — and
  /// [layersAsAnEditSees] into the rows an edit asks, where it remembers
  /// them on: three sinks, one law.
  Layer Function(Layer) _eyeRestoredTo(bool visible) => (layer) =>
      layer.isVisible == visible ? layer : layer.copyWith(isVisible: visible);

  /// 🗣️H114 (유저 2026-11-30: 「레이어 솔로인 상태로 다른레이어 비지블
  /// 바꾸거나 레전드헤더의 전부 표시 이런거 누르면 솔로 빠져나오게」, and on
  /// a-visibility-change-ends-the-solo-Q1: 「지금 보이는 그대로 두고 솔로
  /// 모드만 끈다」 · 「어차피 언두로 돌아갈수있으니 문제없음」): an eye set by
  /// hand ends the solo, the eyes it shows kept.
  ///
  /// 🚨THE KEPT EYES ARE AN EDIT, AND THE HAND'S STEP CARRIES THEM. The
  /// solo's eyes were never in history (F-125) nor in the file (F-153) —
  /// the document's eyes are still those from before it. So the file's eyes
  /// go back here ([_exitVisibilitySolo]) and the ones the solo showed
  /// otherwise are handed to the caller, to write inside the undo step of
  /// the hand's press: one undo then puts back the eyes from before the
  /// solo, which is what the user's 「언두로 돌아갈 수 있으니」 counts on.
  /// Empty with the solo up in no cut — off, or waiting in a gap.
  ///
  /// [eyeNow] is what each row's eye shows right now — the session's one
  /// live reader of it (`LayerSwitchVerbs.isLayerEyeOn`), null for a row
  /// deleted during the solo, which has no eye to keep.
  Map<LayerId, bool> endKeepingTheEyesItShows(
    bool? Function(LayerId id) eyeNow,
  ) {
    final shown = {
      for (final MapEntry(key: id, value: before)
          in (_visibilitySoloSnapshot ?? const <LayerId, bool>{}).entries)
        if (eyeNow(id) case final now? when now != before) id: now,
    };
    _exitVisibilitySolo();
    return shown;
  }

  void _exitVisibilitySolo() {
    _layerVisibilitySoloEnabled = false;
    _rowSelection.rowSelection.removeListener(_followWhatIsPicked);
    _leaveCut();
  }

  /// The cut the solo is up in is left: its eyes go back to the snapshot
  /// (the file and every other cut's picture never see the solo), and the
  /// mode stays as it is — the cut come to is soloed as the move lands
  /// ([syncVisibilitySolo]).
  void _leaveCut() {
    _visibilitySoloCutId = null;
    final snapshot = _visibilitySoloSnapshot;
    _visibilitySoloSnapshot = null;
    if (snapshot == null) {
      return;
    }
    _writeEyes(snapshot);
  }

  /// Writes each row's eye OUTSIDE history — the solo is display, not an
  /// edit (F-125). Through the repository's anywhere seam; rows deleted
  /// during the solo have nothing to restore (skip).
  ///
  /// ⚡ONE WRITE OF THE PROJECT, not one a row. 🗣️유저 2026-12-30 (card
  /// a-key-let-go-under-load-repeats-for-ever ④, 「레이어가 많은 그 파일에서
  /// 솔로 한 번」): ↩️each row's eye was a walk of every cut there is and a
  /// settling of them all, thirty times a press.
  void _writeEyes(Map<LayerId, bool> eyes) => _project.repository.updateLayers(
    _eyesOf(_project.repository.requireProject(), eyes),
  );

  /// The write of each of [eyes] whose row [project] still has — one deleted
  /// during the solo has nothing to put back.
  Map<LayerId, Layer Function(Layer layer)> _eyesOf(
    Project project,
    Map<LayerId, bool> eyes,
  ) => {
    for (final row in projectLayersAnywhere(project))
      if (eyes[row.id] case final visible?) row.id: _eyeRestoredTo(visible),
  };

  /// Keeps the solo mode consistent after active-layer/cut changes: same
  /// cut → re-solo to the new active row; different cut → that cut's eyes
  /// back, and the solo up in this one (F-635).
  ///
  /// 🚨THIS RUNS AFTER EVERY UNDO THAT MOVES THE DOCUMENT
  /// (`refreshAfterCutCommand`), so nothing it writes may be a step: a
  /// re-solo that wrote history is what kept undo walking in place (F-125).
  void syncVisibilitySolo() {
    if (!_layerVisibilitySoloEnabled) {
      return;
    }
    final cut = _timeline.editingSession.activeCutId;
    if (cut != _visibilitySoloCutId) {
      _upIn(cut);
    } else {
      _applyVisibilitySolo();
    }
  }
}
