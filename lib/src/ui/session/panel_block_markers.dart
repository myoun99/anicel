import 'package:flutter/foundation.dart' show ValueNotifier;

import '../../controllers/timeline_controller.dart';
import '../../models/block_marker.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../timeline/timeline_drag_preview.dart' show TimelineDragPreview;
import 'active_cut_controllers.dart';
import 'drags/block_marker_drag.dart';
import 'session_roles.dart';

/// THE BLOCK-MARKER VERBS OF ONE PANEL — its window's read and write, its
/// menu's Delete (I-202) and the drag by whole frames (I-186-Q3) — on the
/// cell its press stands on ([_cellOf]): the timeline's read on the cut's
/// axis, the conte panel's on the track's (block-markers-5). The writes
/// are the rows' own, on their own axes ([TimelineController]).
class PanelBlockMarkers {
  PanelBlockMarkers({
    required RowCell? Function(LayerId layerId, int frame) cellOf,
    required ActiveCutControllers controllers,
    required ChangeSink changes,
    required ValueNotifier<TimelineDragPreview?> dragPreview,
    required ({Layer shown, Layer? global}) Function(Layer row) previewFormsOf,
  }) : _cellOf = cellOf,
       _controllers = controllers,
       _changes = changes,
       _dragPreview = dragPreview,
       _previewFormsOf = previewFormsOf;

  /// Where the panel's press on a row at a frame stands: the row and its
  /// own frame — null where it stands on no cell a marker can be on.
  final RowCell? Function(LayerId layerId, int frame) _cellOf;
  final ActiveCutControllers _controllers;
  final ChangeSink _changes;
  final ValueNotifier<TimelineDragPreview?> _dragPreview;

  /// A row's two preview forms (`TrackSeDisplay.previewFormsOf`, the
  /// transition row's `Transitions.previewFormsOf`).
  final ({Layer shown, Layer? global}) Function(Layer row) _previewFormsOf;

  TimelineController get _timeline => _controllers.timelineController;

  /// The marker on [layerId]'s cell at [frame] — the panel's, as a press
  /// finds it — or null: what the marker's own window opens on (🗣️I-202).
  BlockMarker? markerAt(LayerId layerId, int frame) =>
      switch (_cellOf(layerId, frame)) {
        (:final row, :final frame) => _timeline.markerOnRowAt(row, frame),
        null => null,
      };

  /// [marker] in place of the one on [layerId]'s cell at [frame] (the
  /// panel's, as [markerAt]'s), or no marker there where it is null — the
  /// marker window's OK and Delete, and its menu's Delete (🗣️I-202). One
  /// undo step; nothing where the cell holds none or already holds it.
  void setMarkerAt(LayerId layerId, int frame, BlockMarker? marker) {
    final cell = _cellOf(layerId, frame);
    if (cell == null) {
      return;
    }
    _timeline.replaceMarkerOnRowAt(cell.row, cell.frame, marker: marker);
    _changes.notifyChanged();
  }

  /// The in-flight marker drag ([BlockMarkerDrag]), or null.
  BlockMarkerDrag? _drag;

  /// Starts a drag of the marker on [layerId]'s cell at [frame] — the
  /// panel's, as the press found it (I-186-Q3) — and refuses one where that
  /// cell holds none.
  bool beginDrag(LayerId layerId, int frame) {
    final from = _cellOf(layerId, frame);
    if (from == null) {
      return false;
    }
    final timeline = _timeline;
    // Each cell the hand reaches along the row it pressed, as the panel
    // reads it — another cut's row, on the conte panel's conte row.
    Map<LayerId, Layer>? movedTo(int to) => switch (_cellOf(layerId, to)) {
      final cell? => timeline.rowsWithMarkerMoved(from: from, to: cell),
      null => null,
    };
    if (movedTo(frame) == null) {
      return false;
    }
    _drag = BlockMarkerDrag(
      from: frame,
      movedTo: movedTo,
      formsOf: _previewFormsOf,
      preview: _dragPreview,
      commit: (to) {
        timeline.moveMarker(from: from, to: _cellOf(layerId, to)!);
        _changes.notifyChanged();
      },
    );
    return true;
  }

  void updateDrag(int cumulativeDelta) => _drag?.update(cumulativeDelta);

  void endDrag() {
    _drag?.commit();
    _drag = null;
  }

  void cancelDrag() {
    _drag?.cancel();
    _drag = null;
  }
}
