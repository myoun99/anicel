import '../../models/track_matte.dart';
import 'layer_field_command.dart';

/// Sets what a row is shown through ([Layer.matte]), or null for none — one
/// undo step.
class UpdateLayerMatteCommand extends LayerFieldCommand<TrackMatte?> {
  UpdateLayerMatteCommand({
    required super.repository,
    required super.layerId,
    required TrackMatte? matte,
  }) : super(
         value: matte,
         field: (
           name: 'track matte',
           label: null,
           read: (layer) => layer.matte,
           write: (value) => repository.updateLayer(
             layerId: layerId,
             update: (layer) => layer.copyWith(matte: value),
           ),
         ),
       );
}
