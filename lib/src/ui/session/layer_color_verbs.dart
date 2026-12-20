import 'package:flutter/foundation.dart' show ValueNotifier;

import '../../models/layer.dart';
import '../../models/layer_color.dart';
import '../../models/layer_color_settings.dart';
import '../../models/layer_id.dart';
import '../../models/layer_kind.dart';
import '../../services/cut_frame_composite_plan.dart' show layerColorShownBy;
import '../../services/project_lookup.dart' show requireLayerAnywhere;
import '../timeline/timeline_drag_preview.dart'
    show LayerColorPreview, TimelineDragPreview;
import 'active_cut_controllers.dart';
import 'session_roles.dart';

/// THE ONE COLOUR A ROW SHOWS IN (a-row-shows-in-one-colour): its switch,
/// its two colours, and the rows shown in one a window's wheel passes before
/// it is written.
///
/// Apart from the row's other switches (`LayerSwitchVerbs`): what is picked
/// here is shown while it is picked, and they know of no preview.
class LayerColorVerbs {
  LayerColorVerbs({
    required ProjectAccess project,
    required ChangeSink changes,
    required ActiveCutControllers controllers,
    required ValueNotifier<TimelineDragPreview?> dragPreview,
  }) : _project = project,
       _changes = changes,
       _controllers = controllers,
       _dragPreview = dragPreview;

  final ProjectAccess _project;
  final ChangeSink _changes;
  final ActiveCutControllers _controllers;

  /// The session's preview channel, where a colour window's rows ride while
  /// it is open ([LayerColorPreview]).
  final ValueNotifier<TimelineDragPreview?> _dragPreview;

  /// Whether [layerId]'s row shows in one colour RIGHT NOW — a LIVE read,
  /// for `LayerSwitchVerbs.isLayerOnTimesheet`'s reason.
  bool isLayerInItsColor(LayerId layerId) =>
      layerColorShownBy(_rowAnywhere(layerId)) != null;

  /// Shows [layerId]'s row in its one colour, or as drawn again — one undo
  /// step. The colours it was given are kept while it is off; a row never
  /// given any takes the first ones ([LayerColorSettings.first]). Passed by
  /// for a row that takes none ([LayerKind.takesLayerColor]).
  void toggleLayerColor(LayerId layerId) {
    final row = _rowAnywhere(layerId);
    if (!row.kind.takesLayerColor) {
      return;
    }
    final color = row.layerColor;
    _writeLayerColor(
      layerId,
      color?.copyWith(isOn: !color.isOn) ??
          LayerColorSettings.settings.value.first,
    );
  }

  /// Gives [layerId]'s row a colour to show in — black's [main], white's
  /// [sub], each kept where none is picked — and shows it in it: a colour
  /// picked for a row that shows as drawn would change nothing to look at.
  /// Passed by for a row that takes none ([LayerKind.takesLayerColor]).
  void pickLayerColor(LayerId layerId, {int? main, int? sub}) {
    final row = _rowAnywhere(layerId);
    final picked = _colorPickedFor(row, main: main, sub: sub);
    if (picked != null && picked != row.layerColor) {
      _writeLayerColor(layerId, picked);
    }
  }

  /// [layerIds]' rows SHOWN as [pickLayerColor] would leave them, writing
  /// nothing — a colour the window's wheel passes ([LayerColorPreview]). Let
  /// go by [endLayerColorPreview].
  void previewLayersColor(Iterable<LayerId> layerIds, {int? main, int? sub}) {
    final rows = layerIds.map(_rowAnywhere);
    _dragPreview.value = LayerColorPreview(
      rows: {
        for (final row in rows)
          if (_colorPickedFor(row, main: main, sub: sub) case final picked?)
            row.id: row.copyWith(layerColor: picked),
      },
    );
  }

  void endLayerColorPreview() {
    if (_dragPreview.value is LayerColorPreview) {
      _dragPreview.value = null;
    }
  }

  /// What [row] shows in with [main] or [sub] picked for it; null for a row
  /// that takes no colour.
  LayerColor? _colorPickedFor(Layer row, {int? main, int? sub}) =>
      row.kind.takesLayerColor
      ? (row.layerColor ?? LayerColorSettings.settings.value.first).copyWith(
          main: main,
          sub: sub,
          isOn: true,
        )
      : null;

  void _writeLayerColor(LayerId layerId, LayerColor color) {
    _controllers.layerController.setLayerColor(
      layerId: layerId,
      layerColor: color,
    );
    _changes.notifyChanged();
  }

  /// The row as the project holds it THIS instant, a cut's or a track's.
  Layer _rowAnywhere(LayerId layerId) =>
      requireLayerAnywhere(_project.repository.requireProject(), layerId);
}
