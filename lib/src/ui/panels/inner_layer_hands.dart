import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../models/cel_layers.dart';
import '../../models/cel_layers_edited.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart'
    show Layer, celsFirstShownIn, layerAcceptsBrushInput;
import '../../models/layer_blend_mode.dart';
import '../../models/layer_color.dart';
import '../../models/layer_color_settings.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart' show LayerKind;
import '../../models/timeline_row_address.dart'
    show CelNodeHeld, CelNodeRowAddress;
import '../../services/cut_frame_composite_plan.dart' show exposedCelIdAt;
import '../../services/project_lookup.dart' show celBankLanesOfRow;
import '../canvas/flip_hud_model.dart' show FlipHudRow, FlipHudRun, FlipHudStack;
import '../dialogs/dialog_verb.dart' show askThenCommit;
import '../dialogs/inner_layer_preset_window.dart';
import '../dialogs/rename_layer_dialog.dart';
import '../editor_session_manager.dart';
import '../input/held_press.dart';
import '../session/cel_layer_verbs.dart' show CelLayerVerbs;
import '../shortcuts/editor_action_icons.dart' show editorActionIcon;
import '../shortcuts/editor_action_registry.dart' show EditorActionIds;
import '../shortcuts/editor_shortcut_scope.dart' show editorActionLabel;
import '../text/app_strings.dart' show AppText;
import '../text/model_vocabulary.dart' show CelLayerNodeWords;
import '../timeline/instance_editor_commands.dart' show editOnPanel;
import '../timeline/layer_color_rows.dart';
import '../timeline/layer_color_window.dart' show LayerColorHand;
import '../timeline/layer_name_commands.dart' show deleteRowSelectionWithDialog;
import '../timeline/merge_layer_rows.dart' show mergeInnerLayerDown;
import '../timeline/pill_button.dart';
import '../timeline/rasterize_reference_rows.dart' show askThenRasterize;
import '../timeline/timeline_cell_exposure_state.dart' show timelineOwnCelAt;
import '../timeline/toolbar_panel_context.dart' show TimelineToolbarPanelContext;
import '../widgets/command_pill.dart' show CommandPill;
import '../widgets/panel_flyout.dart';
import 'layer_panel_lines.dart' show celPlacesListed;

/// The cel a new inner layer goes into and the layer inside it stood on: the
/// row stood on's at the playhead — null where it shows none, or no brush draws
/// on it.
({LayerId row, Frame cel})? innerLayersStoodIn(EditorSessionManager session) {
  final row = session.activeLayer;
  if (row == null || !row.kind.acceptsBrushInput) return null;
  // The row's own cel, and not the one its name is of: ↩️on a synced attach
  // row the ＋ stood lit over its base's, and put a layer in nothing
  // (검증/서피스 2026-12-31).
  final cel = timelineOwnCelAt(row, session.playheadCursors.cutFrame.value);
  return cel == null ? null : (row: row.id, cel: cel);
}

/// The layers inside the cel stood on as the layer panel lists them
/// ([celPlacesListed]), and the line of the one stood on [at] among them — the
/// shut folder it lies in, where it lies in one. Null where none is.
({LayerId row, Frame cel, List<CelNodePlace> lines, int at})?
_innerLayersListed(EditorSessionManager session) {
  final stood = innerLayersStoodIn(session);
  if (stood == null) return null;
  final (:row, :cel) = stood;
  final place = cel.layers.placeOf(session.standingCelLayers.numberIn(row, cel));
  final lines = celPlacesListed(cel.layers);
  final at = place == null
      ? -1
      : lines.lastIndexWhere((line) => celPlaceIsIn(place, line));
  return at < 0 ? null : (row: row, cel: cel, lines: lines, at: at);
}

/// The layers inside the cel stood on as the flip window stacks them, a cell
/// each at [frameIndex] — the very lines [stepInnerLayer] walks, so that the
/// two cannot disagree about which there are. A folder is passed by, and has
/// no cell.
FlipHudStack? flipHudLayersInside(
  EditorSessionManager session, {
  required int frameIndex,
}) {
  final listed = _innerLayersListed(session);
  if (listed == null) return null;
  final (row: _, :cel, :lines, :at) = listed;
  FlipHudRow rowOf(CelLayerNode node) => FlipHudRow(
    name: node.labelIn(AppText.strings),
    kind: node is CelFolder ? LayerKind.folder : LayerKind.animation,
    showsKindIcon: node is CelFolder,
    holdsDrawings: node is CelLayer,
    runs: [
      if (node is CelLayer)
        FlipHudRun(
          startIndex: frameIndex,
          length: 1,
          label: cel.name ?? '',
          headMark: cel.headMark,
        ),
    ],
  );
  return (
    rows: [for (final line in lines) rowOf(cel.layers.nodeAt(line)!)],
    rowIndex: at,
  );
}

/// Stands on the layer inside the cel stood on listed over the one stood on —
/// under it, where not [up] — and on none past the cel's own: F-761, as the
/// layer panel lists them ([_innerLayersListed]), a folder passed by, which is
/// stood on by none.
void stepInnerLayer(EditorSessionManager session, {required bool up}) {
  final stood = _innerLayersListed(session);
  if (stood == null) return;
  final (row: _, :cel, :lines, at: from) = stood;
  final layers = cel.layers;
  final way = up ? lines.take(from).toList().reversed : lines.skip(from + 1);
  final next = [
    for (final line in way)
      if (layers.nodeAt(line) case CelLayer(:final number)) number,
  ].firstOrNull;
  if (next != null) {
    // A walk lets the selection go, inside it too (F-664).
    session.clearTimelineSelections();
    session.celLayers.standOn(stood.row, stood.cel.id, next);
  }
}

/// The layer panel's ＋ and × on its sill: a layer inside the cel stood on,
/// and the one stood on in it taken out — dead where the cel would hold
/// none, or there is no cel (⛔없다가 생기는 UI). The ＋'s ▾ lists the
/// presets ([innerLayerPresetEntries]), over no cel too: one put on there
/// makes it.
Widget innerLayerPill(EditorSessionManager session) => ListenableBuilder(
  listenable: Listenable.merge([
    session,
    session.playheadCursors.cutFrame,
    session.standing.activeLayerListenable,
    session.rowSelection,
  ]),
  builder: (context, _) {
    final stood = innerLayersStoodIn(session);
    final held = stood == null ? null : _stoodOn(session, stood);
    // What is selected goes, and with nothing selected the one stood on
    // (F-765-Q2, 유저 2027-01-01: 「고른 것이라는 선택상태는 기존 규칙대로
    // 드래그로 통일하고」).
    final selected = session.rowSelectionVerbs.selectedCelNodes.isNotEmpty;
    final strings = AppText.strings;
    return CommandPill(
      children: [
        // As the timeline's layer ＋ ([TimelinePillButtons.addLayerButton]):
        // it opens the list of what can be made — 🗣️F-762 (유저 2027-01-01):
        // 「레이어패널의 +버튼에 타임라인패널의 레이어 + 버튼처럼
        // 이너레이어추가, 폴더추가 이렇게 뜨게 하면 폴더도 바로 만들수있어서
        // 좋다고 생각해」. ↩️It made a layer on the press.
        Builder(
          builder: (button) => PillButton(
            accent: true,
            PanelFlyoutItem(
              keyValue: 'layers-inner-add',
              label: strings.innerLayerAdd,
              icon: Icons.add,
              enabled: stood != null,
              onSelected: () => showPanelFlyout(
                button,
                entries: _addEntries(context, session, stood!.row),
              ),
              submenuBuilder: () => innerLayerPresetEntries(context, session),
            ),
          ).strap(menuKey: 'layers-inner-add-menu', opensAlone: true),
        ),
        PillButton(
          PanelFlyoutItem(
            keyValue: 'layers-inner-delete',
            label: strings.innerLayerDelete,
            icon: editorActionIcon(EditorActionIds.editDelete),
            danger: true,
            enabled: selected
                ? session.rowsHoldWhatDeleteTakes
                : held != null && session.celLayers.deletes([held]),
            onSelected: () => selected
                ? unawaited(deleteRowSelectionWithDialog(context, session))
                : session.celLayers.delete([held!]),
          ),
        ).strap(),
      ],
    );
  },
);

/// What the ＋ makes in the cel of [row] stood on.
List<PanelFlyoutEntry> _addEntries(
  BuildContext context,
  EditorSessionManager session,
  LayerId row,
) {
  PanelFlyoutItem entry(
    String keyValue,
    String label,
    IconData icon,
    void Function(LayerId row, FrameId cel) make,
  ) => PanelFlyoutItem(
    keyValue: keyValue,
    label: label,
    icon: icon,
    onSelected: () => unawaited(
      _onceDrawnOn(context, session, {row}, () {
        if (innerLayersStoodIn(session) case (:final row, :final cel)) {
          make(row, cel.id);
        }
      }),
    ),
  );
  final strings = AppText.strings;
  final verbs = session.celLayers;
  return [
    entry(
      'layers-inner-add-layer',
      strings.innerLayerAdd,
      Icons.add,
      verbs.add,
    ),
    entry(
      'layers-inner-add-folder',
      strings.innerFolderAdd,
      Icons.create_new_folder_outlined,
      (row, cel) => verbs.addFolder(row, cel, laying: _folderLaying),
    ),
  ];
}

/// A folder of the rows is born passing through; so is one inside a cel.
final CelLaying _folderLaying = laidPlain.withBlend(LayerBlendMode.passThrough);

/// [act], which puts another layer in a cel of each of [rows] — once they are
/// rows a hand draws on: one that shows a file is rasterized first, asked, as
/// a stroke on it asks ([askThenRasterize]), and a no to one is a no.
///
/// 🚨What a file shows is laid in the layer a cel is born with
/// (`SwapLayerReferenceCommand`): a cel that held others, and that one
/// merged away, went on showing what was drawn of the file before.
Future<void> _onceDrawnOn(
  BuildContext context,
  EditorSessionManager session,
  Set<LayerId> rows,
  VoidCallback act,
) async {
  final showing = <Layer>[];
  // Rows linked let go of their file together, and are asked of once.
  final spokenFor = <LayerId>{};
  for (final row in rows) {
    final layer = session.layerById(row);
    if (layer == null) {
      return;
    }
    if (!layerAcceptsBrushInput(layer) && !spokenFor.contains(row)) {
      showing.add(layer);
      spokenFor.addAll(
        celBankLanesOfRow(
          session.repository.requireProject(),
          row,
          standing: session.activeCutOrNull?.id,
        ).rows,
      );
    }
  }
  if (showing.isEmpty || await askThenRasterize(context, session, showing)) {
    act();
  }
}

/// [held], carried and let go at [to], a gap of its own cel or of another
/// ([CelLayerVerbs.carry]) — of which one that shows a file is rasterized
/// first, asked, on either side: what a file shows is in no layer to be
/// carried off, and stays under one carried in.
void carryInnerLayers(
  BuildContext context,
  EditorSessionManager session, {
  required List<CelNodeHeld> held,
  required CelNodeHeld to,
}) {
  final verbs = session.celLayers;
  if (verbs.staysInItsCel(held, to)) {
    verbs.carry(held, to, nameOf: innerLayerWords);
    return;
  }
  final here = session.playheadCursors.cutFrame.value;
  final now = [
    for (final it in held) verbs.heldPastItsFile(it, here: here),
  ];
  final into = verbs.heldPastItsFile(to, here: here);
  unawaited(
    _onceDrawnOn(context, session, {for (final it in held) it.row, to.row}, () {
      if (into() case final gap?) {
        final landed = verbs.carry(
          [for (final it in now) ?it()],
          // Over what the file showed, where it is a cel of its own now.
          gap == to ? to : (row: gap.row, cel: gap.cel, at: const [1]),
          nameOf: innerLayerWords,
        );
        _standOnTheLanded(session, landed);
      }
    }),
  );
}

/// Stands on what [landed] in another cel, all of it selected there.
///
/// 🗣️F-766, as a block carried to another row on the timeline: the hand goes
/// with what it carried, which stays selected. ↩️It was left on the cel it
/// took it off, on an empty layer where that was all there was, and drew
/// there (검증/메인PC 2027-01-02).
void _standOnTheLanded(EditorSessionManager session, List<CelNodeHeld> landed) {
  final cut = session.activeCutOrNull;
  final held = landed.lastOrNull;
  final row = held == null ? null : session.layerById(held.row);
  if (cut == null || held == null || row == null) {
    return;
  }
  final here = session.currentFrameIndex;
  final shown =
      exposedCelIdAt(cut: cut, layerId: held.row, frameIndex: here) == held.cel
      ? here
      : celsFirstShownIn(
          row,
        ).where((it) => it.cel == held.cel).firstOrNull?.at;
  if (shown == null) {
    return;
  }
  final step = session.historyManager.lastStep;
  session.goToCut(
    cut.id,
    shown,
    stand: () {
      session.rowSelection.value = [
        for (final it in landed) CelNodeRowAddress(it),
      ];
      session.standOnRow(
        CelNodeRowAddress(held),
        frameIndex: shown == here ? null : shown,
      );
      // The move is the edit's own: one undo takes it back from there.
      if (step != null) {
        session.historyManager.leftTheUserHere(step);
      }
    },
  );
}

/// The presets of inner layers this device keeps, each put on every cel the
/// timeline's band covers or the one stood on, and the one window they are
/// kept in.
///
/// 🗣️유저 2026-12-31: 「애초에 레이어패널에서만 보이는 기능임」 — ⛔no other
/// panel, menu or shortcut list has them.
List<PanelFlyoutEntry> innerLayerPresetEntries(
  BuildContext context,
  EditorSessionManager session,
) {
  final kept = session.celLayerPresets.presets;
  final verbs = session.celLayerPresetVerbs;
  final file = verbs.fileRowStoodOn;
  final takes = file != null || verbs.canPutOn;
  return [
    for (final preset in kept)
      PanelFlyoutItem(
        keyValue: 'inner-layer-preset-${preset.id}',
        label: preset.name,
        enabled: takes,
        onSelected: () {
          void put() => verbs.putOn(preset, nameOf: innerLayerWords);
          file == null
              ? put()
              : unawaited(_onceDrawnOn(context, session, {file.id}, put));
        },
      ),
    if (kept.isNotEmpty) const PanelFlyoutDivider(),
    PanelFlyoutItem(
      keyValue: 'inner-layer-preset-manage',
      label: AppText.strings.innerLayerPresetsManage,
      icon: Icons.settings_outlined,
      onSelected: () => unawaited(
        showInnerLayerPresetWindow(
          context,
          presets: session.celLayerPresets,
          stoodIn: innerLayersStoodIn(session)?.cel.layers,
        ),
      ),
    ),
  ];
}

CelNodeHeld? _stoodOn(
  EditorSessionManager session,
  ({LayerId row, Frame cel}) stood,
) => switch (stood.cel.layers.placeOf(
  session.standingCelLayers.numberIn(stood.row, stood.cel),
)) {
  null => null,
  final at => (row: stood.row, cel: stood.cel.id, at: at),
};

/// What a hand on a line inside a cel is on: the [node] pressed, and what is
/// [held] with it — what is selected, where it is one of them
/// (`RowSelection.celNodesActedOnBy`).
typedef InnerLayerHeld = ({
  CelNodeHeld pressed,
  List<CelNodeHeld> held,
  CelLayerNode node,
});

/// Asks what the node pressed, and all held with it, is to be called.
Future<void> renameInnerLayer(
  BuildContext context,
  EditorSessionManager session, {
  required InnerLayerHeld on,
}) => askThenCommit<String>(
  context,
  dialog: (_) =>
      RenameLayerDialog(initialName: on.node.labelIn(AppText.strings)),
  commit: (name) => session.celLayers.rename(on.held, name),
);

/// The press menu of the cel stood on, opened by [press]: its colour, its
/// copy and its delete for it and all held with it, its name for it alone —
/// as a block's is the one's stood on, whatever is selected
/// (`FrameVerbs.renameSelectedFrame`).
///
/// 🗣️F-765-Q11 a (유저 2027-01-01): its name, its colour, a copy of it and
/// its delete, and no more. A cel's block has a menu of its own on the
/// timeline, whose other lines — its length, its marks, a new frame beside
/// it — are of one of the places the cel stands in. ↩️That menu opened here.
bool openCelMenu(
  BuildContext context,
  HeldPress press,
  EditorSessionManager session, {
  required ({CelLaying laying, List<CelNodeHeld> held}) on,
}) {
  final (:laying, :held) = on;
  unawaited(
    showPressMenu(
      context,
      held: press,
      entries: [
        PanelFlyoutItem(
          keyValue: 'layers-cel-name',
          label: AppText.strings.editNameAction,
          icon: editorActionIcon(EditorActionIds.editInstance),
          onSelected: () => unawaited(nameCelStoodOn(context, session)),
        ),
        LayerColorRows(
          session,
          innerLayerColorHand(session.celLayers, laying: laying, held: held),
        ).row(context),
        PanelFlyoutItem(
          keyValue: 'layers-cel-copy',
          label: editorActionLabel(EditorActionIds.editCopy),
          icon: editorActionIcon(EditorActionIds.editCopy),
          enabled: session.clipboard.canCopyCels(held),
          onSelected: () => session.clipboard.copyCels(held),
        ),
        const PanelFlyoutDivider(),
        PanelFlyoutItem(
          keyValue: 'layers-cel-delete',
          label: editorActionLabel(EditorActionIds.editDelete),
          icon: editorActionIcon(EditorActionIds.editDelete),
          danger: true,
          enabled: session.deletesCelNodes(held),
          onSelected: () => session.deleteCelNodes(held),
        ),
      ],
    ),
  );
  return true;
}

/// The window that names the cel stood on: its block's.
Future<void> nameCelStoodOn(
  BuildContext context,
  EditorSessionManager session,
) => editOnPanel(
  context,
  session,
  panel: TimelineToolbarPanelContext(session),
);

/// The press menu of a node inside a cel.
bool openInnerLayerMenu(
  BuildContext context,
  HeldPress press,
  EditorSessionManager session, {
  required InnerLayerHeld on,
}) {
  unawaited(
    showPressMenu(
      context,
      held: press,
      entries: innerLayerEntries(context, session, on),
    ),
  );
  return true;
}

/// What a hand does to what it is [on] inside a cel.
List<PanelFlyoutEntry> innerLayerEntries(
  BuildContext context,
  EditorSessionManager session,
  InnerLayerHeld on,
) {
  final (:pressed, :held, node: _) = on;
  final strings = AppText.strings;
  final verbs = session.celLayers;
  final inside = [
    for (final it in held)
      if (it.at.isNotEmpty) it,
  ];
  return [
    PanelFlyoutItem(
      keyValue: 'inner-layer-rename',
      label: editorActionLabel(EditorActionIds.layerRename),
      icon: editorActionIcon(EditorActionIds.editInstance),
      onSelected: () => unawaited(
        renameInnerLayer(context, session, on: on),
      ),
    ),
    PanelFlyoutItem(
      keyValue: 'inner-layer-duplicate',
      label: editorActionLabel(EditorActionIds.editDuplicate),
      icon: editorActionIcon(EditorActionIds.editDuplicate),
      onSelected: () => _duplicate(context, session, inside),
    ),
    PanelFlyoutItem(
      keyValue: 'inner-layer-merge-down',
      label: strings.innerLayerMergeDown,
      icon: editorActionIcon(EditorActionIds.editMerge),
      enabled: held.length == 1 && verbs.mergesDown(pressed),
      onSelected: () => unawaited(mergeInnerLayerDown(context, session, pressed)),
    ),
    LayerColorRows(
      session,
      innerLayerColorHand(verbs, laying: on.node.laying, held: held),
    ).row(context),
    const PanelFlyoutDivider(),
    _folderEntry(verbs, on, several: inside.length > 1),
    const PanelFlyoutDivider(),
    PanelFlyoutItem(
      keyValue: 'inner-layer-delete',
      label: strings.innerLayerDelete,
      icon: editorActionIcon(EditorActionIds.editDelete),
      danger: true,
      enabled: session.deletesCelNodes(held),
      onSelected: () => session.deleteCelNodes(held),
    ),
  ];
}

/// Copies [inside], once their rows may be drawn on.
void _duplicate(
  BuildContext context,
  EditorSessionManager session,
  List<CelNodeHeld> inside,
) {
  final verbs = session.celLayers;
  final now = [
    for (final it in inside)
      verbs.heldPastItsFile(
        it,
        here: session.playheadCursors.cutFrame.value,
      ),
  ];
  unawaited(
    _onceDrawnOn(context, session, {for (final it in inside) it.row}, () {
      verbs.duplicate(
        [for (final held in now) ?held()],
        // Named as it is; one nobody named is by its new number.
        nameOf: (node) => node.name,
      );
    }),
  );
}

/// The hand on the one colour what is laid by [laying] shows in, and all
/// [held] with it, as on a row's ([layerColorHandOnRow]).
LayerColorHand innerLayerColorHand(
  CelLayerVerbs verbs, {
  required CelLaying laying,
  required List<CelNodeHeld> held,
}) {
  LayerColor colorOf(CelLaying now) =>
      now.layerColor ?? LayerColorSettings.settings.value.first;
  final color = colorOf(laying);
  final isOn = laying.layerColor?.isOn ?? false;
  CelLaying Function(CelLaying now) picked({int? main, int? sub}) =>
      (now) => now.withColor(
        colorOf(now).copyWith(main: main, sub: sub, isOn: true),
      );
  return (
    color: color,
    isOn: isOn,
    toggle: () => verbs.lay(
      held,
      (now) => now.withColor(colorOf(now).copyWith(isOn: !isOn)),
    ),
    preview: ({main, sub}) =>
        verbs.showLaid(held, picked(main: main, sub: sub)),
    pick: ({main, sub}) => verbs.lay(held, picked(main: main, sub: sub)),
  );
}

/// Into a folder of its own, or a folder gone from round what it holds.
PanelFlyoutItem _folderEntry(
  CelLayerVerbs verbs,
  InnerLayerHeld on, {
  required bool several,
}) => switch (on.node) {
  _ when several || on.node is CelLayer => PanelFlyoutItem(
    keyValue: 'inner-layer-into-folder',
    label: AppText.strings.innerLayerIntoFolder,
    icon: Icons.create_new_folder_outlined,
    onSelected: () => verbs.folder(on.held, laying: _folderLaying),
  ),
  _ => PanelFlyoutItem(
    keyValue: 'inner-folder-dissolve',
    label: AppText.strings.innerFolderDissolve,
    icon: Icons.folder_off_outlined,
    onSelected: () => verbs.unfolder(on.pressed),
  ),
};
