import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../models/block_marker.dart';
import '../../models/layer_id.dart';
import '../../models/ruler_marker.dart';
import '../../models/working_panel.dart';
import '../dialogs/dialog_verb.dart';
import '../dialogs/marker_dialog.dart';
import '../editor_session_manager.dart';
import '../session/panel_block_markers.dart';
import 'ruler_marker_layer.dart' show RulerMarkerHooks;
import 'timeline_block_markers.dart' show BlockMarkerVerbs;

/// A ruler's marker hooks over the session (I-169) — ONE builder for the
/// timeline's ruler and the sheet's rail (a cut's) and the conte panel's
/// ruler (the open timeline's), so no ruler is handed a verb another is
/// not.
RulerMarkerHooks rulerMarkerHooksOf(
  BuildContext context,
  EditorSessionManager session,
  RulerMarkerHolder holder,
) => RulerMarkerHooks(
  holder: holder,
  markers: session.rulerMarkers.markersOn(holder),
  dragPreview: session.rulerMarkers.dragPreview,
  onBeginDrag: (index, frame) =>
      session.rulerMarkers.beginDrag(holder, index, frame),
  onUpdateDrag: session.rulerMarkers.updateDrag,
  onEndDrag: session.rulerMarkers.endDrag,
  onCancelDrag: session.rulerMarkers.cancelDrag,
  onOpen: (frame) => editRulerMarkerAt(context, session, holder, frame),
  onDelete: (index) => session.rulerMarkers.setMarkers(
    holder,
    session.rulerMarkers.markersOn(holder).without(index),
  ),
);

/// A panel's block-marker verbs over the session (I-186-Q3, I-202) — ONE
/// builder for the timeline's rows and the conte panel's
/// (block-markers-5), as [rulerMarkerHooksOf] is the rulers': [marks] says
/// where the panel's press stands on a row.
BlockMarkerVerbs blockMarkerVerbsOf(
  BuildContext context,
  PanelBlockMarkers marks,
) => (
  onBegin: marks.beginDrag,
  onUpdate: marks.updateDrag,
  onEnd: marks.endDrag,
  onCancel: marks.cancelDrag,
  onOpen: (layerId, frame) =>
      unawaited(editBlockMarkerAt(context, marks, layerId, frame)),
  onDelete: (layerId, frame) => marks.setMarkerAt(layerId, frame, null),
);

/// The marker window on the block marker on [layerId]'s cell at [frame] —
/// the panel's, as the press on its ribbon found it ([marks]) — its words
/// and its colour, and Delete. One step either way; nothing where the cell
/// holds none.
///
/// 🗣️I-202 (유저 2026-12-08): 「블록의 마커를 더블클릭하면 블록 이름편집말고
/// 마커 편집창 열리게. 마커 이름이랑 색만 있도록」 — the ruler marker's
/// window ([MarkerDialog]), with no length: a block marker stands on one
/// cell (I-186: 「블록마커는 범위기능은 없음. 항상 1코마만」).
Future<void> editBlockMarkerAt(
  BuildContext context,
  PanelBlockMarkers marks,
  LayerId layerId,
  int frame,
) async {
  final held = marks.markerAt(layerId, frame);
  if (held == null) {
    return;
  }
  final result = await showDialogVerb<MarkerDialogResult>(
    context,
    (_) => MarkerDialog(
      keyPrefix: 'block-marker',
      note: (text: held.text, color: held.color),
      editing: true,
    ),
  );
  if (result == null) {
    return;
  }
  marks.setMarkerAt(layerId, frame, switch (result.note) {
    final note? => BlockMarker(text: note.text, color: note.color),
    null => null,
  });
}

/// The marker window on [holder]'s ruler at [frame]: the marker standing
/// over that frame opens, and where none does a new one is made there.
///
/// 🗣️I-169-Q1 (유저 2026-11-13): 「룰러 칸 자체 더블클릭하면 편집페이지
/// 열리고 … 마커가 생기고 나서라도 더블클릭은 룰러 칸 자체 더블클릭해서
/// 대응하도록」 — ↩️the double click makes none since F-670 (유저 2026-12-09:
/// 「룰러 더블클릭으로 열리는거 없애고, 우클릭통해서 마커 추가하는 버튼
/// 두도록」); the ruler's press menu does. One step either way — the
/// window's answer is the set as it then stands, so a span made longer pushes what follows it in that same
/// step ([RulerMarkers.withMarker]).
Future<void> editRulerMarkerAt(
  BuildContext context,
  EditorSessionManager session,
  RulerMarkerHolder holder,
  int frame,
) async {
  final markers = session.rulerMarkers.markersOn(holder);
  final index = markers.indexAt(frame);
  final marker = index == null
      ? RulerMarker(start: frame)
      : markers.inOrder[index];
  final result = await showDialogVerb<MarkerDialogResult>(
    context,
    (_) => MarkerDialog(
      keyPrefix: 'ruler-marker',
      note: (text: marker.text, color: marker.color),
      length: marker.length,
      editing: index != null,
      frameRate: session.projectSettings.projectFrameRate,
      onCountEntryChanged: session.appSettings.rememberFrameCountEntry,
    ),
  );
  if (result == null) {
    return;
  }
  session.rulerMarkers.setMarkers(holder, switch (result.note) {
    final note? => markers.withMarker(
      marker.copyWith(
        text: note.text,
        color: note.color,
        length: result.length,
      ),
      replacing: index,
    ),
    // Delete is offered only on a marker that stands (`editing`).
    null => index == null ? markers : markers.without(index),
  });
}

/// The marker window of the panel being worked in, at its playhead — the
/// bound key's (`EditorActionIds.rulerMarkerEdit`): the cut's ruler on the
/// timeline and the sheet, the open timeline's on the conte panel
/// (I-169-Q2: 「컷(로컬)이랑 콘티(글로벌)이랑 마커 독립적으로」). Nothing
/// where that panel has no frame to stand on.
Future<void> editRulerMarkerAtPlayhead(
  BuildContext context,
  EditorSessionManager session,
) {
  final (holder, frame) = switch (session.workingPanel) {
    WorkingPanel.timeline => (
      switch (session.activeCutId) {
        null => null,
        final cutId => RulerMarkerHolder.cut(cutId),
      },
      session.currentFrameIndex,
    ),
    WorkingPanel.storyboard => (
      const RulerMarkerHolder.timeline(),
      session.playheadCursors.trackFrameNow(),
    ),
  };
  if (holder == null || frame == null) {
    return Future<void>.value();
  }
  return editRulerMarkerAt(context, session, holder, frame);
}
