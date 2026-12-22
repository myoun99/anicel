import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/project.dart';
import '../../models/track_matte.dart';
import '../project_lookup.dart' show cutWritingRow;
import 'link_mirror.dart' show linkCounterpartIn, linkMirrorTargets;
import 'link_mirrored_layer_field_command.dart';

/// Sets what a row is shown through ([Layer.matte]), or null for none —
/// mirrored across its link group, as its clip is
/// (`UpdateLayerClipCommand`). One undo step.
///
/// 🚨A matte names a ROW, and each cut has its own: a linked row is shown
/// through its own cut's counterpart of the row lent ([valueAt]). A cut the
/// row lent does not reach is left as it was — the mirrors' rule, to stand
/// down rather than guess (`linkedCutSiblings`).
class UpdateLayerMatteCommand
    extends LinkMirroredLayerFieldCommand<TrackMatte?> {
  UpdateLayerMatteCommand({
    required super.repository,
    required super.cutId,
    required super.layerId,
    required TrackMatte? matte,
  }) : super(
         value: matte,
         fieldName: 'track matte',
         read: (layer) => layer.matte,
         write: _writeMatte,
         ofTheHead: false,
       );

  static Layer _writeMatte(Layer layer, TrackMatte? value) =>
      layer.matte == value ? layer : layer.copyWith(matte: value);

  @override
  List<LayerId> membersOf(Project project) => [
    for (final row in super.membersOf(project))
      if (value == null || valueAt(project, row) != null) row,
  ];

  @override
  TrackMatte? valueAt(Project project, LayerId member) {
    final from = cutWritingRow(project, layerId, standing: cutId);
    final matte = value;
    if (matte == null || from == null) {
      return matte;
    }
    for (final (cutId: to, layerId: row) in linkMirrorTargets(
      project,
      cutId: from,
      layerId: layerId,
    )) {
      if (row == member) {
        final lent = to == from
            ? matte.row
            : linkCounterpartIn(
                project,
                cutId: from,
                layerId: matte.row,
                targetCutId: to,
              );
        return lent == null ? null : matte.copyWith(row: lent);
      }
    }
    return null;
  }
}
