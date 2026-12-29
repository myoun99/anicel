import 'package:flutter/material.dart';

import '../../models/cut.dart';
import '../../models/timeline_coverage.dart' show drawingBlocks;
import '../editor_session_manager.dart';
import '../shortcuts/editor_action_icons.dart' show editorActionIcon;
import '../shortcuts/editor_action_registry.dart' show EditorActionIds;
import '../storyboard_layer_policy.dart'
    show conteOwnFrameAt, storyboardLayerForCut;
import '../text/app_strings.dart';
import 'frame_count_window.dart' show askFrameCount;

/// [cut]'s length asked for — where its end line stands — and set there by
/// the line's own drag (`EdgeDragVerbs.setCutLength`), [through] what goes
/// with it.
Future<void> askCutLength(
  BuildContext context,
  EditorSessionManager session,
  Cut cut, {
  void Function(VoidCallback set) through = _alone,
}) async {
  final end = await askFrameCount(
    context,
    session,
    keyPrefix: 'cut-end-line',
    title: AppText.strings.cutEndLine,
    titleIcon: editorActionIcon(EditorActionIds.cutEndLine)!,
    initialCount: cut.duration,
  );
  if (end != null) {
    through(() => session.edgeDrag.setCutLength(cut, end));
  }
}

/// The length of the conte panel [cut] shows at [frame] of the sheet — the
/// frames its cells count, 0 at the cut's start on the track — asked for and
/// set by the comma buttons' retime (`EdgeDragVerbs.setBlockLength`).
Future<void> askContePanelLength(
  BuildContext context,
  EditorSessionManager session,
  Cut cut,
  int frame, {
  void Function(VoidCallback set) through = _alone,
}) async {
  final row = storyboardLayerForCut(cut);
  final own = conteOwnFrameAt(cut, frame);
  if (row == null || own == null) {
    return;
  }
  final panel = drawingBlocks(row.timeline)
      .where(
        (block) => block.startIndex <= own && own < block.endIndexExclusive,
      )
      .firstOrNull;
  if (panel == null) {
    return;
  }
  final length = await askFrameCount(
    context,
    session,
    keyPrefix: 'conte-panel-length',
    title: AppText.strings.contePanelLength,
    titleIcon: editorActionIcon(EditorActionIds.cutEndLine)!,
    initialCount: panel.length,
  );
  if (length != null && length > 0 && length != panel.length) {
    through(
      () => session.edgeDrag.setBlockLength(
        row.id,
        start: panel.startIndex,
        length: length,
      ),
    );
  }
}

void _alone(VoidCallback set) => set();
