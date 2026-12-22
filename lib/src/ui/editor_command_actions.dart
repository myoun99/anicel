/// Editor commands that are more than one session call — a dialog to
/// answer, a clipboard to fill, a switch over the active row's kind.
///
/// A plain session verb can be handed to any surface as a tear-off, so two
/// surfaces offer the same command by naming the same method. These could
/// not: their flow lived as private methods inside whichever widget got
/// there first, and offering them anywhere else meant writing the flow
/// again. They live here instead, so a second entrance costs one call and
/// the flow keeps one author.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../models/cut.dart';
import '../models/cut_id.dart';
import '../models/layer_kind.dart';
import 'dialogs/app_confirm_dialog.dart';
import 'dialogs/behind_the_wait_window.dart';
import 'dialogs/convert_to_linked_cut_dialog.dart';
import 'dialogs/dialog_verb.dart';
import 'editor_session_manager.dart';
import 'text/app_strings.dart';

/// The kind-dispatched "make one here" verb: a drawing cel, a camera key,
/// an SE entry or an instruction event, whichever the active row holds. A
/// live selection wins — every selected cell gets one.
///
/// NO dialogs anywhere (UI-R25 #2, 조작 통일화): SE/instruction create a
/// DEFAULT instance directly — the Edit Instance button / double-tap edits
/// it after. A live selection fills the WHOLE selection instead (UI-R25
/// #3): anywhere selectable creates — drawing gaps, SE gaps, instruction
/// gaps, camera keys, lane keys.
///
/// Shared rather than private to the timeline host because the toolbar
/// button is no longer its only entrance: [EditorActionIds.frameNewDrawing]
/// dispatches here too, and a custom rail slot will.
void createActiveInstance(EditorSessionManager session) {
  if (session.cellInstances.createInstancesForSelection()) {
    return;
  }
  final layer = session.activeLayer;
  if (layer == null) {
    return;
  }
  switch (layer.kind) {
    case LayerKind.camera:
      session.camera.setCameraKeyframeAtCurrentFrame(session.camera.cameraPoseAtCurrentFrame);
    case LayerKind.se:
      session.seEntries.createSeEntryAtCurrentFrame(name: '', lengthFrames: 1);
    case LayerKind.folder:
    case LayerKind.adjustment:
    case LayerKind.unread:
      // Nothing to create on these rows — a folder holds rows, an
      // adjustment holds effects and an unread row is only deleted; none
      // holds cels.
      break;
    case LayerKind.transition:
      // F-180 (유저 2026-09-25): 「타임라인패널(로컬)에서도 가능하도록」 — the
      // span is written on the global row by the storyboard's own verb; the
      // cut view only refuses where its projection already shows a mark.
      session.transitions.createTransitionSpanInCut();
    // A direction row's block too (F-739): a new one says nothing till the
    // Edit Instance window tells it something (🗣️I-72-block-without-
    // instruction, 유저 2026-10-08: 「생성시 기본값 없음」).
    case LayerKind.animation ||
        LayerKind.storyboard ||
        LayerKind.image ||
        LayerKind.instruction:
      session.createDrawingAtCurrentFrame();
  }
}

// `showSeNameTagEditor` opened a window to place and style the tag. It is
// gone (R5 #7): every control it held is a LANE on the SE row's Name Tag
// group now, and the placement it also did is that row's Position lane,
// which the canvas gizmo drags. A window duplicating the rail is a second
// place to change one thing.

/// Tells why a 겸용, a copy or a duplicate of a cut stood down: a row of it
/// is of a kind this build has no word for ([CutVerbs.cutsHoldUnreadRows]
/// — 🗣️유저 12-10, card files-open-across-versions-from-the-public-release
/// -Q5 「막고 이유를 알린다」).
Future<void> refuseForUnreadRows(BuildContext context) => showAppNotice(
  context,
  windowKey: const ValueKey<String>('unread-rows-make-no-copy-notice'),
  title: AppText.strings.commonNotice,
  message: AppText.strings.unreadRowsMakeNoCopy,
);

/// Whether [showConvertActiveCutToLinked] has anywhere to go: a cut to
/// convert and at least one cut to borrow the pictures from.
bool canConvertActiveCutToLinked(EditorSessionManager session) =>
    session.activeCutOrNull != null &&
    session.cutVerbs.convertToLinkedCutCandidates.isNotEmpty;

/// Turns the active cut into a 겸용컷 of a chosen other cut — same
/// pictures, its own timing. Where it takes the other cut's canvas, it moves
/// every picture as a resize does, behind the same wait window.
Future<void> showConvertActiveCutToLinked(
  BuildContext context,
  EditorSessionManager session,
) => switch (session.activeCutOrNull) {
  final activeCut? when activeCut.holdsUnreadRows => refuseForUnreadRows(
    context,
  ),
  _ => _askConvertActiveCutToLinked(context, session),
};

Future<void> _askConvertActiveCutToLinked(
  BuildContext context,
  EditorSessionManager session,
) => askAboutThenCommit<Cut, CutId>(
  context,
  session.activeCutOrNull,
  dialog: (activeCut) => ConvertToLinkedCutDialog(
    activeCutName: activeCut.name,
    candidates: session.cutVerbs.convertToLinkedCutCandidates,
    previewOf: session.cutVerbs.convertToLinkedCutPreviewData,
  ),
  commit: (targetCutId) {
    if (session.cutVerbs.cutsHoldUnreadRows([targetCutId])) {
      return refuseForUnreadRows(context);
    }
    void convert() => session.cutVerbs.convertActiveCutToLinked(targetCutId);
    final ahead = session.cutVerbs.convertActiveCutToLinkedAhead(targetCutId);
    if (ahead == null) {
      convert();
      return null;
    }
    return resizeBehindTheWaitWindow(
      context,
      convert,
      title: AppText.strings.canvasSizeTitle,
      ahead: ahead,
    );
  },
);
