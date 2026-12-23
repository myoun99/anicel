import '../../models/layer.dart';
import 'link_mirrored_layer_field_command.dart';

/// Sets a layer's clip to the layer below (I-92) — mirrored across its link
/// group, as its blend is: how a layer is laid is what the layer IS in the
/// composite (`UpdateLayerBlendModeCommand`), and 겸용 rows stand in one
/// order. One undo step.
///
/// ↩️Each cut's own until F-743 (유저 2026-12-22) had every row button of a
/// linked cut read against F-278's 「보이기만 독립적으로 하고」.
class UpdateLayerClipCommand extends LinkMirroredLayerFieldCommand<bool> {
  UpdateLayerClipCommand({
    required super.repository,
    required super.cutId,
    required super.layerId,
    required bool clipsToBelow,
  }) : super(
         value: clipsToBelow,
         fieldName: 'clip to layer below',
         read: (layer) => layer.clipsToBelow,
         write: _writeClip,
         // A track's conte lays no clip on its rows ([ConteHead]).
         ofTheHead: false,
       );

  static Layer _writeClip(Layer layer, bool value) =>
      layer.clipsToBelow == value ? layer : layer.copyWith(clipsToBelow: value);
}
