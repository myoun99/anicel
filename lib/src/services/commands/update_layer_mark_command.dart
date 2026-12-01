import '../../models/layer.dart';
import '../../models/layer_mark.dart';
import 'link_mirrored_layer_field_command.dart';

/// Updates a layer's mark — mirrored across its link group (the mark is
/// shared identity, like the name). One undo step.
class UpdateLayerMarkCommand extends LinkMirroredLayerFieldCommand<LayerMark> {
  UpdateLayerMarkCommand({
    required super.repository,
    required super.cutId,
    required super.layerId,
    required LayerMark mark,
  }) : super(
         value: mark,
         fieldName: 'mark',
         read: (layer) => layer.mark,
         write: _writeMark,
       );

  static Layer _writeMark(Layer layer, LayerMark value) =>
      layer.copyWith(mark: value);
}
