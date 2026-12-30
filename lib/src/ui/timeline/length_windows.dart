import 'package:flutter/material.dart';

import '../../models/cut.dart';
import '../../models/timeline_coverage.dart' show drawingBlocks;
import '../editor_session_manager.dart';
import '../shortcuts/editor_action_icons.dart' show editorActionIcon;
import '../shortcuts/editor_action_registry.dart' show EditorActionIds;
import '../storyboard_layer_policy.dart'
    show
        conteOwnFrameAt,
        cutFloorIn,
        shortestCutLengthFor,
        storyboardLayerForCut;
import '../text/app_strings.dart';
import 'frame_count_window.dart' show askFrameCount;

/// [cut]'s length asked for — where its end line stands — and set there by
/// the line's own drag (`EdgeDragVerbs.setCutLength`), [through] what goes
/// with it — no shorter than its end may leave it ([shortestCutLengthFor]).
Future<void> askCutLength(
  BuildContext context,
  EditorSessionManager session,
  Cut cut, {
  void Function(VoidCallback set) through = _alone,
}) async {
  final end = await _askLength(context, session, (
    keyPrefix: 'cut-end-line',
    title: AppText.strings.cutEndLine,
    now: cut.duration,
    least: cutFloorIn(
      session.repository.requireProject(),
      cut,
      shortestCutLengthFor,
    ),
  ));
  if (end != null) {
    through(() => session.edgeDrag.setCutLength(cut, end));
  }
}

/// The length of the conte panel a cut shows [at] a frame of the sheet — the
/// frames its cells count, 0 at the cut's start on the track — asked for and
/// set by the comma buttons' retime (`EdgeDragVerbs.setBlockLength`).
Future<void> askContePanelLength(
  BuildContext context,
  EditorSessionManager session,
  ({Cut cut, int frame}) at, {
  void Function(VoidCallback set) through = _alone,
}) async {
  final row = storyboardLayerForCut(at.cut);
  final own = conteOwnFrameAt(at.cut, at.frame);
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
  final length = await _askLength(context, session, (
    keyPrefix: 'conte-panel-length',
    title: AppText.strings.contePanelLength,
    now: panel.length,
    least: 1,
  ));
  if (length != null && length != panel.length) {
    through(
      () => session.edgeDrag.setBlockLength(
        row.id,
        start: panel.startIndex,
        length: length,
      ),
    );
  }
}

/// The count window of a length [of] something, over what it is [now] and
/// the [least] it may be.
Future<int?> _askLength(
  BuildContext context,
  EditorSessionManager session,
  ({String keyPrefix, String title, int now, int least}) of,
) => askFrameCount(
  context,
  session,
  keyPrefix: of.keyPrefix,
  title: of.title,
  titleIcon: editorActionIcon(EditorActionIds.cutEndLine)!,
  initialCount: of.now,
  least: of.least,
);

void _alone(VoidCallback set) => set();
