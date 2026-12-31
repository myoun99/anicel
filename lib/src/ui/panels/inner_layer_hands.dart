import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../models/cel_layers.dart';
import '../../models/cel_layers_edited.dart';
import '../../models/frame.dart';
import '../../models/layer.dart' show layerAcceptsBrushInput;
import '../../models/layer_blend_mode.dart';
import '../../models/layer_id.dart';
import '../dialogs/dialog_verb.dart' show askThenCommit;
import '../dialogs/inner_layer_preset_window.dart';
import '../dialogs/rename_layer_dialog.dart';
import '../editor_session_manager.dart';
import '../input/held_press.dart';
import '../session/cel_layer_verbs.dart' show CelLayerVerbs, CelNodeHeld;
import '../shortcuts/editor_action_icons.dart' show editorActionIcon;
import '../shortcuts/editor_action_registry.dart' show EditorActionIds;
import '../shortcuts/editor_shortcut_scope.dart' show editorActionLabel;
import '../text/app_strings.dart' show AppText;
import '../text/model_vocabulary.dart' show CelLayerNodeWords;
import '../timeline/merge_layer_rows.dart' show mergeInnerLayerDown;
import '../timeline/pill_button.dart';
import '../timeline/rasterize_reference_rows.dart' show askThenRasterize;
import '../timeline/timeline_cell_exposure_state.dart' show timelineOwnCelAt;
import '../widgets/command_pill.dart' show CommandPill;
import '../widgets/panel_flyout.dart';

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
  ]),
  builder: (context, _) {
    final stood = innerLayersStoodIn(session);
    final held = stood == null ? null : _stoodOn(session, stood);
    final strings = AppText.strings;
    return CommandPill(
      children: [
        PillButton(
          PanelFlyoutItem(
            keyValue: 'layers-inner-add',
            label: strings.innerLayerAdd,
            icon: Icons.add,
            enabled: stood != null,
            onSelected: () =>
                unawaited(_addAnother(context, session, stood!.row)),
            submenuBuilder: () => innerLayerPresetEntries(context, session),
          ),
          accent: true,
        ).strap(menuKey: 'layers-inner-add-menu', opensAlone: true),
        PillButton(
          PanelFlyoutItem(
            keyValue: 'layers-inner-delete',
            label: strings.innerLayerDelete,
            icon: editorActionIcon(EditorActionIds.editDelete),
            danger: true,
            enabled: held != null && session.celLayers.deletes(held),
            onSelected: () => session.celLayers.delete(held!),
          ),
        ).strap(),
      ],
    );
  },
);

/// Another layer in the cel of [row] stood on.
Future<void> _addAnother(
  BuildContext context,
  EditorSessionManager session,
  LayerId row,
) => _onceDrawnOn(context, session, row, () {
  if (innerLayersStoodIn(session) case (:final row, :final cel)) {
    session.celLayers.add(row, cel.id);
  }
});

/// [act], which puts another layer in a cel of [row] — once the row is one a
/// hand draws on: one that shows a file is rasterized first, asked, as a
/// stroke on it asks ([askThenRasterize]).
///
/// 🚨What a file shows is laid in the layer a cel is born with
/// (`SwapLayerReferenceCommand`): a cel that held others, and that one
/// merged away, went on showing what was drawn of the file before.
Future<void> _onceDrawnOn(
  BuildContext context,
  EditorSessionManager session,
  LayerId row,
  VoidCallback act,
) async {
  final layer = session.layerById(row);
  if (layer != null &&
      (layerAcceptsBrushInput(layer) ||
          await askThenRasterize(context, session, layer))) {
    act();
  }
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
              : unawaited(_onceDrawnOn(context, session, file.id, put));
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
  session.standingCelLayers.numberIn(stood.cel),
)) {
  null => null,
  final at => (row: stood.row, cel: stood.cel.id, at: at),
};

/// The press menu of [node], held in the hand as [held].
bool openInnerLayerMenu(
  BuildContext context,
  HeldPress press,
  EditorSessionManager session, {
  required ({CelNodeHeld held, CelLayerNode node}) on,
}) {
  unawaited(
    showPressMenu(
      context,
      held: press,
      entries: innerLayerEntries(context, session, on.held, on.node),
    ),
  );
  return true;
}

/// What a hand does to [node], held as [held] in its cel.
List<PanelFlyoutEntry> innerLayerEntries(
  BuildContext context,
  EditorSessionManager session,
  CelNodeHeld held,
  CelLayerNode node,
) {
  final strings = AppText.strings;
  final verbs = session.celLayers;
  return [
    PanelFlyoutItem(
      keyValue: 'inner-layer-rename',
      label: editorActionLabel(EditorActionIds.layerRename),
      icon: editorActionIcon(EditorActionIds.editInstance),
      onSelected: () => unawaited(
        askThenCommit<String>(
          context,
          dialog: (_) => RenameLayerDialog(initialName: node.labelIn(strings)),
          commit: (name) => verbs.rename(held, name),
        ),
      ),
    ),
    PanelFlyoutItem(
      keyValue: 'inner-layer-duplicate',
      label: editorActionLabel(EditorActionIds.editDuplicate),
      icon: editorActionIcon(EditorActionIds.editDuplicate),
      onSelected: () {
        final now = verbs.heldPastItsFile(
          held,
          here: session.playheadCursors.cutFrame.value,
        );
        unawaited(
          _onceDrawnOn(context, session, held.row, () {
            if (now() case final held?) {
              // Named as it is; one nobody named is by its new number.
              verbs.duplicate(held, nameOf: (node) => node.name);
            }
          }),
        );
      },
    ),
    PanelFlyoutItem(
      keyValue: 'inner-layer-merge-down',
      label: strings.innerLayerMergeDown,
      icon: editorActionIcon(EditorActionIds.editMerge),
      enabled: verbs.mergesDown(held),
      onSelected: () => unawaited(mergeInnerLayerDown(context, session, held)),
    ),
    const PanelFlyoutDivider(),
    _folderEntry(verbs, held, node),
    const PanelFlyoutDivider(),
    PanelFlyoutItem(
      keyValue: 'inner-layer-delete',
      label: strings.innerLayerDelete,
      icon: editorActionIcon(EditorActionIds.editDelete),
      danger: true,
      enabled: verbs.deletes(held),
      onSelected: () => verbs.delete(held),
    ),
  ];
}

/// Into a folder of its own, or a folder gone from round what it holds.
PanelFlyoutItem _folderEntry(
  CelLayerVerbs verbs,
  CelNodeHeld held,
  CelLayerNode node,
) => switch (node) {
  CelLayer() => PanelFlyoutItem(
    keyValue: 'inner-layer-into-folder',
    label: AppText.strings.innerLayerIntoFolder,
    icon: Icons.create_new_folder_outlined,
    onSelected: () => verbs.folder(
      held,
      // A folder of the rows is born passing through; so is one here.
      laying: laidPlain.withBlend(LayerBlendMode.passThrough),
    ),
  ),
  CelFolder() => PanelFlyoutItem(
    keyValue: 'inner-folder-dissolve',
    label: AppText.strings.innerFolderDissolve,
    icon: Icons.folder_off_outlined,
    onSelected: () => verbs.unfolder(held),
  ),
};
