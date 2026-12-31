import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../models/cut.dart';
import '../../models/layer.dart';
import '../../models/layer_effect.dart' show EffectId;
import '../../models/layer_id.dart';
import '../../services/project_lookup.dart' show layerAnywhereOrNull;
import '../dialogs/delete_layer_dialog.dart';
import '../dialogs/dialog_verb.dart';
import '../dialogs/rename_cut_dialog.dart';
import '../dialogs/rename_effect_dialog.dart';
import '../dialogs/rename_layer_dialog.dart';
import '../editor_session_manager.dart';
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart' show LayerEffectWords;
import '../text/place_lines.dart' show rowPlaceLinesElsewhere;

/// The two LAYER dialogs the command bar's layer pill opens.
///
/// Free functions because the pill is mounted on BOTH frame panels now
/// (유저: 스토리보드에서도 레이어를 만들고 지워야 한다) and these were
/// private methods of the timeline's host — the one panel that happened to
/// grow them first. Nothing in either flow is about the timeline; they take
/// a context to show a dialog in and a session to commit to.
///
/// ⚠️The heavier `Edit Instance` flow did NOT come with them. It is a
/// kind-dispatch across five dialogs plus the lane-key rename, ~300 lines
/// that still live in the timeline host, and moving them is its own change
/// rather than a passenger on this one. The frame pill's menu entry is
/// optional for exactly that reason: a panel that cannot serve it says so by
/// passing null, and the entry greys out instead of lying.
/// ⑰/F: the SHARED delete, when what is selected is ROWS.
///
/// ⚠️This exists so folding the layer delete into the shared pill does not
/// quietly drop its confirmation. The loose layer button asked before it
/// deleted; the shared pill's delete did not, because the rung it was folding
/// in (the frame block) is a smaller, cheaper thing to lose. Rows are not,
/// and a delete that used to ask must not stop asking just because the button
/// it lived on moved.
///
/// The dialog names what is going, so a multi-row delete cannot read as a
/// single-row one. ↩️「The names ARE the message」: they were joined into its
/// sentence until F-303, and are the window's list now ([_deleteWindowFor]).
Future<void> deleteRowSelectionWithDialog(
  BuildContext context,
  EditorSessionManager session,
) {
  final ids = session.layerVerbs.deletableSelectedLayerIds();
  final effects = session.effectsToDeleteOfRows();
  if (ids.isEmpty) {
    // Effects alone go unasked, as a range over their headers takes them
    // (F-87): the window asks before ROWS go. So do a cel and what is in it
    // (F-765-Q9, 유저 2027-01-01: 「추천대로」).
    if (session.rowsHoldWhatDeleteTakes) {
      session.deleteSelectionSubject();
    }
    return Future<void>.value();
  }
  return confirmThenCommit(
    context,
    dialog: (_) => _deleteWindowFor(session, ids, effects: effects),
    commit: session.deleteSelectionSubject,
  );
}

Future<void> deleteActiveLayerWithDialog(
  BuildContext context,
  EditorSessionManager session,
) {
  final activeLayer = session.activeLayer;
  if (activeLayer == null || !session.layerVerbs.canDeleteActiveLayer) {
    return Future<void>.value();
  }
  return confirmThenCommit(
    context,
    dialog: (_) => _deleteWindowFor(session, [activeLayer.id]),
    commit: session.layerVerbs.deleteActiveLayer,
  );
}

/// The delete window for [ids]: every row that goes, listed under its one
/// sentence — the delete's own answer ([LayerVerbs.rowsADeleteTakes]): this
/// cut's as the rail lists them, the rows named and what they take along (a
/// folder's, F-305; a base's attach rows; a row's link), then the rows it
/// takes from other cuts, each by its cut ([rowPlaceLinesElsewhere]). One
/// window for the selection's delete and the standing row's, for one row
/// and for many (F-303).
DeleteLayerDialog _deleteWindowFor(
  EditorSessionManager session,
  List<LayerId> ids, {
  List<({Layer row, List<EffectId> effects})> effects = const [],
}) {
  final going = session.layerVerbs.rowsADeleteTakes(ids);
  final language = AppText.language;
  return DeleteLayerDialog(
    rows: [
      for (final row in session.layers.reversed)
        if (going.contains(row.id)) row.name,
      ...rowPlaceLinesElsewhere(
        session.repository.requireProject(),
        going,
        cutId: session.requireActiveCut.id,
      ),
    ],
    // As the rail stacks them: the row, then its effect's header.
    effects: [
      for (final (:row, effects: named) in effects)
        for (final effect in row.effects)
          if (named.contains(effect.id))
            '${row.name} · ${effect.labelFor(language)}',
    ],
  );
}

/// ⑨: 「이름편집은 선택된 편집가능 레이어 전부를 같은 이름으로 일괄 변경」.
///
/// The verb ([EditorSessionManager.renameSelectedLayers]) landed with ⑨ and
/// had no door — this is the door. The dialog is the same one; only the
/// subject changed, and it changes the way every other row verb's does: ask
/// the selection, fall back to the row you are standing on.
///
/// 🗣️the-fx-system-grows-with-its-users-Q3 (유저 2026-12-29): the rows may
/// be effects' — their headers selected, or their rows stood on — and an
/// effect is called what it is given ([_askEffectsName]).
Future<void> renameActiveLayerWithDialog(
  BuildContext context,
  EditorSessionManager session,
) {
  final selected = session.layerVerbs.renameableSelectedLayerIds();
  final effects = [
    ...session.laneVerbs.effectsHeadedBySelectedRows,
    if (session.rowSelection.value.isEmpty)
      if (session.laneVerbs.effectStoodOn case (:final row, :final effect)?)
        (row: row, effects: [effect]),
  ];
  if (selected.isEmpty && effects.isNotEmpty) {
    return _askEffectsName(context, session, effects);
  }
  return _askRowsName(
    context,
    session,
    selected.isNotEmpty ? selected : [?session.activeLayer?.id],
    commit: (nextName) => selected.isEmpty
        ? session.layerVerbs.renameActiveLayer(nextName)
        : session.layerVerbs.renameSelectedLayers(nextName),
  );
}

/// I-48 (유저 2026-09-26): 「레이어 라벨 더블클릭시 해당 레이어 이름변경 로직
/// 발동. 버튼이랑 마찬가지로 여러레이어 선택한채로 해당 레이어 발동했을때
/// 선택범위 안이면 다른레이어도 변경, 아니면 해당레이어만」.
///
/// The rows are the buttons' ([RowSelectionVerbs.rowsActedOnBy]), read NOW —
/// this is asked at the double click's FIRST press
/// ([TimelineLabelDoubleClick] says why) — and what it returns is the rename
/// the second press opens.
VoidCallback renameOnLabelDoubleClick(
  BuildContext context,
  EditorSessionManager session,
  LayerId pressed,
) {
  final rows = session.layerVerbs.renameableOf(
    session.rowSelectionVerbs.layersActedOnBy(pressed),
  );
  return () => unawaited(
    _askRowsName(
      context,
      session,
      rows,
      commit: (nextName) => session.layerVerbs.renameRows(rows, nextName),
    ),
  );
}

/// The rename dialog for [rows], nothing when there are none.
///
/// The seed name is honest about the subject: one row (selected, active or
/// pressed) seeds its own name; SEVERAL seed nothing, because there is no
/// single name they currently share and offering one of them would quietly
/// propose renaming the rest to it.
Future<void> _askRowsName(
  BuildContext context,
  EditorSessionManager session,
  List<LayerId> rows, {
  required void Function(String nextName) commit,
}) {
  if (rows.isEmpty) {
    return Future<void>.value();
  }
  // Wherever it lives: a row the storyboard names may stand in another cut
  // than the active one, or in none (F-322).
  final sole = rows.length == 1
      ? layerAnywhereOrNull(session.repository.requireProject(), rows.single)
      : null;
  return askThenCommit<String>(
    context,
    dialog: (_) => RenameLayerDialog(initialName: sole?.name ?? ''),
    commit: commit,
  );
}

/// The rename dialog for [named], seeded as the rows' is: one effect's own
/// name, several with none.
Future<void> _askEffectsName(
  BuildContext context,
  EditorSessionManager session,
  List<({Layer row, List<EffectId> effects})> named,
) {
  final all = [
    for (final (:row, :effects) in named)
      ...row.effects.where((effect) => effects.contains(effect.id)),
  ];
  final sole = all.length == 1 ? all.single : null;
  return askThenCommit<String>(
    context,
    dialog: (_) => RenameEffectDialog(
      initialName: sole?.labelFor(AppText.language) ?? '',
    ),
    // Left as its kind's own name, it goes on being called by its kind.
    commit: (name) => session.laneVerbs.renameEffects(
      named,
      name == sole?.kindWords(AppText.language) ? '' : name,
    ),
  );
}

/// The CUT rename, lifted out of `CutCommandGroup` so the shared pill's
/// Edit Instance can reach its top rung (T25).
///
/// ⛔A free function for the reason the two above are: the pill is mounted
/// on both frame panels, and a private `State` method is reachable from
/// exactly one of them. That is the trap the layer dialogs were already in
/// before they moved here.
///
/// ⚠️No empty-name check here. [RenameCutDialog] pops the TRIMMED text and
/// refuses an empty one inline — deciding that is what the prompt window
/// is for — so a caller-side re-check was a second copy of the dialog's
/// own law, and the copy is the thing that drifts.
///
/// The window's scene (F-291) is held here as it is typed, and lands with
/// the name, ONE undo step.
Future<void> renameActiveCutWithDialog(
  BuildContext context,
  EditorSessionManager session,
) => renameCutWithDialog(
  context,
  session,
  session.activeCutOrNull, // Gap state: no cut to rename.
);

/// The same window for [cut] — the active one's ([renameActiveCutWithDialog])
/// or a row's of the timeline panel's cut list, which names a cut that may
/// not be it (I-154).
///
/// With [cut] one of several picked, a scene typed here is every one's
/// ([CutVerbs.cutsActedOnBy]), and the name [cut]'s alone — cuts are
/// numbered apart by 자동 이름 지정. A scene nobody typed is given to none:
/// the cuts picked may be of several. ↩️It was [cut]'s alone, and a scene
/// of many cuts was typed one window at a time.
Future<void> renameCutWithDialog(
  BuildContext context,
  EditorSessionManager session,
  Cut? cut,
) {
  String? scene;
  return askAboutThenCommit<Cut, String>(
    context,
    cut,
    dialog: (cut) => RenameCutDialog(
      initialName: cut.name,
      initialScene: cut.metadata.scene,
      onSceneChanged: (typed) => scene = typed,
    ),
    // Asked of a cut only: the helper stands down where there is none.
    commit: (name) => session.cutVerbs.renameCut(
      cut!.id,
      name,
      scene: scene?.trim(),
      withIt: session.cutVerbs.cutsActedOnBy(cut.id),
    ),
  );
}
