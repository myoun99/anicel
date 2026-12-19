import '../../models/layer.dart';
import '../../models/layer_color.dart';
import 'link_mirrored_layer_field_command.dart';

/// Sets the colour a layer shows in ([Layer.layerColor]) — its colours, and
/// whether it is on. One undo step.
///
/// Mirrored across its link group and its conte's head, as its blend is
/// (`UpdateLayerBlendModeCommand`): how a layer is laid is what the layer
/// IS in the composite; whether a cut shows it is that cut's own.
class UpdateLayerColorCommand
    extends LinkMirroredLayerFieldCommand<LayerColor?> {
  UpdateLayerColorCommand({
    required super.repository,
    required super.cutId,
    required super.layerId,
    required LayerColor? layerColor,
  }) : super(
         value: layerColor,
         fieldName: 'layer color',
         read: (layer) => layer.layerColor,
         write: _writeLayerColor,
       );

  static Layer _writeLayerColor(Layer layer, LayerColor? value) =>
      layer.copyWith(layerColor: value);
}
