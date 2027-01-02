import 'package:flutter/widgets.dart'
    show BuildContext, ValueChanged, ValueNotifier;

import '../../models/fx_basis.dart' show FxBasis;
import '../../models/key_side.dart' show KeySidesEdit;
import '../../models/layer.dart' show Layer;
import '../../models/layer_effect.dart' show EffectId;
import '../../models/layer_id.dart' show LayerId;
import '../../models/timeline_row_address.dart' show LaneRowAddress;
import '../../models/working_panel.dart' show WorkingPanel;
import '../brush/transform_tool_options.dart';
import '../editor_session_manager.dart';
import '../session/mask_drawing.dart' show MaskDrawing;
import 'effect_lane_policy.dart' show parseEffectLaneId;
import 'lane_group_reset.dart' show resetLaneGroupOf;
import 'number_lane.dart' show expressionLaneOf;
import 'rasterize_fx_group.dart' show rasterizeLaneGroupOf;
import 'property_lane_model.dart'
    show
        LaneCommand,
        LaneGroupPress,
        PropertyLaneEditCallbacks,
        PropertyLaneRow;

/// A rail's lane edits wired to [session] — the one wiring behind the
/// timeline's lanes and the storyboard's S rows (F-101). [frameIsGlobal] is
/// the rail's axis: a cut's rail hands cut frames, a track's rail global
/// ones, and the verbs put either on the row the project holds (F-102).
///
/// [transformOptions] is the transform tool's: a layer's Scale lane links
/// by its 「배율 연동」, read at the moment a value lands, and the chain on
/// the Scale row flips that same field — the ONE switch, shown in two
/// places (`transform-fx-scale-x-y-Q1`, 유저 2026-10-07: 「Scale 행에 사슬
/// 버튼 — 변형 도구의 「배율 연동」과 한 스위치」). A rail with no tool beside
/// it reads the tool's own defaults and has no chain to show.
PropertyLaneEditCallbacks sessionLaneEditCallbacks(
  EditorSessionManager session, {
  required bool frameIsGlobal,
  required ValueNotifier<TransformToolOptions>? transformOptions,
}) {
  bool scaleLinked() =>
      (transformOptions?.value ?? TransformToolOptions.defaults).scaleLinked;
  final motions = session.laneMotions;
  return PropertyLaneEditCallbacks(
    words: (
      changes: motions.drafts,
      said: (layer, lane) =>
          motions.said(layer.id, expressionLaneOf(lane.laneId)!),
      write: (layer, lane, text) => motions.write(
        layer.id,
        expressionLaneOf(lane.laneId)!,
        text,
        description: 'Set expression',
      ),
    ),
    command: _maskDrawCommand(
      session,
      panel: frameIsGlobal ? WorkingPanel.storyboard : WorkingPanel.timeline,
    ),
    valueLink: transformOptions == null
        ? null
        : (
            changes: transformOptions,
            isOn: scaleLinked,
            toggle: () => transformOptions.value = transformOptions.value
                .copyWith(scaleLinked: !scaleLinked()),
          ),
    onTellApart: (layer, {required apart}) =>
        session.laneVerbs.setPositionApart(layer.id, apart: apart),
    // The navigator toggles at the playhead, freezing the property's
    // CURRENT resolved value there (AE behavior).
    onToggleKeyAt: (layer, lane, frameIndex) =>
        session.laneVerbs.toggleLaneKeyAt(
          layer.id,
          lane.laneId,
          frameIndex,
          frameIsGlobal: frameIsGlobal,
          description: '${lane.label} keyframe at frame ${frameIndex + 1}',
        ),
    onSetValue: (layer, lane, frameIndex, input) =>
        session.laneVerbs.setLaneValueAt(
          layer.id,
          lane.laneId,
          frameIndex,
          input,
          frameIsGlobal: frameIsGlobal,
          description: 'Set ${lane.label} at frame ${frameIndex + 1}',
          scaleLinked: scaleLinked(),
        ),
    // F-195: the same edit, shown while a scrub lasts.
    onPreviewValue: (layer, lane, frameIndex, input) =>
        session.laneVerbs.previewLaneValueAt(
          layer.id,
          lane.laneId,
          frameIndex,
          input,
          frameIsGlobal: frameIsGlobal,
          scaleLinked: scaleLinked(),
        ),
    onEndPreview: session.laneVerbs.endLaneEditPreview,
    // I-89 ③: a header graph's handle — the key window's write of the type,
    // shown while the drag lasts.
    onSetKeySides: _atTheKey(
      session.laneVerbs.setLaneKeySidesAt,
      frameIsGlobal: frameIsGlobal,
    ),
    onPreviewKeySides: _atTheKey(
      session.laneVerbs.previewLaneKeySidesAt,
      frameIsGlobal: frameIsGlobal,
    ),
    // F-475: what the ◆ and a flag's ring show, read as the project stands
    // — the rail's bulk-drag spreads what a press just set.
    keyedNow: (layer, lane, frameIndex) => session.laneVerbs.isLaneKeyedAt(
      layer.id,
      lane.laneId,
      frameIndex,
      frameIsGlobal: frameIsGlobal,
    ),
    valueNow: (layer, lane, frameIndex) => session.laneVerbs.laneValueAt(
      layer.id,
      lane.laneId,
      frameIndex,
      frameIsGlobal: frameIsGlobal,
    ),
  );
}

/// A mask's 「作成」 wired to [session] — the one command a lane has: the
/// canvas waits for the mask's shape, standing on its lane in [panel] — or
/// lets go of it, pressed while it waits ([MaskDrawing]).
LaneCommand _maskDrawCommand(
  EditorSessionManager session, {
  required WorkingPanel panel,
}) {
  final drawing = session.maskDrawing;
  EffectId? maskOf(PropertyLaneRow lane) =>
      parseEffectLaneId(lane.laneId)?.effectId;
  bool isOn(Layer layer, PropertyLaneRow lane) {
    final mask = maskOf(lane);
    return mask != null && drawing.isOn(layer.id, mask);
  }

  return (
    changes: drawing,
    isOn: isOn,
    toggle: (layer, lane) {
      final mask = maskOf(lane);
      if (mask == null) {
        return;
      }
      if (isOn(layer, lane)) {
        drawing.letGo();
        return;
      }
      session.standOnRow(LaneRowAddress(layer.id, lane.laneId), panel: panel);
      drawing.waitFor(layer.id, mask);
    },
  );
}

/// A press that lands on a CUT's frame [session] — the timeline's ruler and
/// its lanes' key steps, and the effects panel's (I-199). Ruler presses
/// during playback SEEK the playback clock instead of moving the (hidden)
/// editing playhead.
ValueChanged<int> sessionCutFramePress(EditorSessionManager session) =>
    (frameIndex) {
      if (session.playbackRig.playback.isActive) {
        session.playbackRig.playback.seekToLocalFrame(frameIndex);
      } else {
        session.selectFrameIndex(frameIndex);
      }
    };

/// [sessionCutFramePress], of a press on a CELL: it names its row next, and
/// stands there (`timelineRowCellsPaintArea`).
///
/// 🚨The frame is gone to on the WAY ([StandingCelLayers.passing]): the cel
/// the row being left shows there is not come to. ↩️It was, and the next
/// one stood on the layer named as that one's: from 2 in a cel of A, a
/// press on B's cel of two stood on 1 where A's at that frame held but one
/// (검증/서피스 2027-01-01).
ValueChanged<int> sessionCellFramePress(EditorSessionManager session) {
  final press = sessionCutFramePress(session);
  return (frameIndex) =>
      session.standingCelLayers.passing(() => press(frameIndex));
}

/// The buttons of a lane GROUP's header — its switch, its basis chip, its
/// rasterize and its reset.
typedef LaneGroupVerbs = ({
  void Function(Layer layer, PropertyLaneRow lane) toggleEnabled,
  void Function(Layer layer, PropertyLaneRow lane, FxBasis basis) setBasis,
  LaneGroupPress rasterize,
  LaneGroupPress reset,
});

/// A lane group header's buttons wired to [session] — the timeline's, the
/// storyboard's S rows' (F-101) and the effects panel's (I-199). ↩️The two
/// hosts each wrote these four; the panel made it three.
LaneGroupVerbs sessionLaneGroupVerbs(
  BuildContext context,
  EditorSessionManager session,
) => (
  // R6: the per-effect eyeball on an effect's header row. One undo step
  // through the ordinary effect-chain commit.
  // ↩️R8's transform switch and this eyeball are one verb since F-101.
  // On every selected header, pressed inside the selection
  // ([RowSelection.pressAcross]'s law).
  toggleEnabled: (layer, lane) => session.rowSelectionVerbs.pressLanesAcross(
    LaneRowAddress(layer.id, lane.laneId),
    valueOf: (row) => session.laneVerbs.isLaneGroupOn(row.layerId, row.laneId),
    flip: (row) => session.laneVerbs.toggleLaneGroupEnabled(
      row.layerId,
      row.laneId,
      description: 'Toggle ${lane.label}',
    ),
    description: 'Toggle ${lane.label}',
  ),
  // I-120-Q10: the header's basis chip, dispatched as its switch.
  setBasis: (layer, lane, basis) => session.laneVerbs.setLaneGroupBasis(
    layer.id,
    lane.laneId,
    basis,
    description: 'Set ${lane.label} basis',
  ),
  rasterize: (layer, lane) =>
      rasterizeLaneGroupOf(context, session, layer, lane),
  // R5: AE's group Reset. The session owns the scope rule (the playhead, or
  // a live lane range's keys) so every panel asks the same question.
  reset: (layer, lane) => resetLaneGroupOf(session, layer, lane),
);

/// [verb] of a key's sides, handed the key as a lane edit names it — its
/// row's layer, its lane and its frame on [frameIsGlobal]'s axis.
void Function(Layer layer, PropertyLaneRow lane, int frameIndex, KeySidesEdit)
_atTheKey(
  void Function(
    LaneRowAddress lane,
    int frameIndex,
    KeySidesEdit sides, {
    required bool frameIsGlobal,
  })
  verb, {
  required bool frameIsGlobal,
}) => (layer, lane, frameIndex, sides) => verb(
  LaneRowAddress(layer.id, lane.laneId),
  frameIndex,
  sides,
  frameIsGlobal: frameIsGlobal,
);

/// A media-browser sound dropped on an SE block, linked to that block by
/// [session] — the one wiring the timeline's rows and the storyboard's S rows
/// hand over (F-101). ↩️It rode in the SE audio lane's callbacks with the
/// lane's offset and fade drags, until the lane went (I-140).
void Function(LayerId layerId, int blockStartFrame, String path)
sessionSeBlockDrop(EditorSessionManager session) =>
    (layerId, blockStartFrame, path) =>
        session.mediaPool.linkMediaAssetToSeBlock(
          layerId: layerId,
          blockStartFrame: blockStartFrame,
          path: path,
        );
