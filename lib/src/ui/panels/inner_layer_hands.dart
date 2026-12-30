import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../models/cel_layers.dart';
import '../../models/cel_layers_edited.dart';
import '../../models/frame.dart';
import '../../models/layer_blend_mode.dart';
import '../../models/layer_id.dart';
import '../dialogs/dialog_verb.dart' show askThenCommit;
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
import '../widgets/command_pill.dart' show CommandPill;
import '../widgets/panel_flyout.dart';

/// The cel a new inner layer goes into and the layer inside it stood on: the
/// row stood on's at the playhead — null where it shows none, or no brush draws
/// on it.
({LayerId row, Frame cel})? innerLayersStoodIn(EditorSessionManager session) {
  final row = session.activeLayer;
  if (row == null || !row.kind.acceptsBrushInput) return null;
  final cel = session.frameVerbs.celForLayer(
    row,
    session.playheadCursors.cutFrame.value,
  );
  return cel == null ? null : (row: row.id, cel: cel);
}

/// The layer panel's ＋ and × on its sill: a layer inside the cel stood on,
/// and the one stood on in it taken out — dead where the cel would hold
/// none, or there is no cel (⛔없다가 생기는 UI).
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
            onSelected: () => session.celLayers.add(stood!.row, stood.cel.id),
          ),
          accent: true,
        ).strap(),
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
      onSelected: () => verbs.duplicate(
        held,
        // Named as it is; one nobody named is by its new number.
        nameOf: (node) => node.name,
      ),
    ),
    PanelFlyoutItem(
      keyValue: 'inner-layer-merge-down',
      label: strings.innerLayerMergeDown,
      icon: editorActionIcon(EditorActionIds.editMerge),
      enabled: verbs.mergeDownOf(held) != null,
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
