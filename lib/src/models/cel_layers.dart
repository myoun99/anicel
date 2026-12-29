import '../core/collection_equality.dart';
import '../core/frozen_collections.dart';
import 'frame_id.dart' show PictureId;
import 'layer_blend_mode.dart';
import 'layer_color.dart';

/// How a cel's layer, a folder of them or the cel itself is laid: what the
/// timeline's rows are laid by too, and named as they are.
///
/// `layerColor`: the colour it shows in (`Layer.layerColor`), a folder's
/// over every one it holds. A CLIP STUDIO file wears one on the layers
/// inside its cels: red, blue and green over its roughs and corrections.
typedef CelLaying = ({
  double opacity,
  LayerBlendMode blendMode,
  bool isVisible,
  bool clipsToBelow,
  LayerColor? layerColor,
});

/// Laid as drawn: whole, normal, shown, cut by nothing, in its own colours.
const CelLaying laidPlain = (
  opacity: 1.0,
  blendMode: LayerBlendMode.normal,
  isVisible: true,
  clipsToBelow: false,
  layerColor: null,
);

/// One thing standing in a cel ([CelLayers]): a layer with a picture, or a
/// folder of them.
sealed class CelLayerNode {
  const CelLayerNode({required this.name, required this.laying});

  /// The name a hand gave it — null where none did, and it reads as its
  /// number in the app's language (「레이어 1」, 유저 2026-12-29).
  final String? name;
  final CelLaying laying;
}

/// A layer inside a cel: one picture.
///
/// 🚨[number] IS WHICH ONE OF THE CEL'S IT IS, in the order they were made,
/// and all there is of its picture's name: with the cel's own it makes the
/// picture's ([PictureId.at]). ⛔Never an id of its own — a cel copied under
/// a new name would go on pointing at the first one's pictures, and a
/// stroke on either would draw on both.
final class CelLayer extends CelLayerNode {
  const CelLayer({
    required this.number,
    super.name,
    super.laying = laidPlain,
  });

  /// The layer every cel is born with.
  static const CelLayer first = CelLayer(number: 1);

  final int number;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CelLayer &&
          other.number == number &&
          other.name == name &&
          other.laying == laying;

  @override
  int get hashCode => Object.hash(number, name, laying);

  @override
  String toString() => 'CelLayer($number, name: $name, laying: $laying)';
}

/// A folder of a cel's layers, the lowest first.
final class CelFolder extends CelLayerNode {
  CelFolder({
    required Iterable<CelLayerNode> nodes,
    super.name,
    super.laying = laidPlain,
    this.collapsed = false,
  }) : nodes = frozenList(nodes);

  final List<CelLayerNode> nodes;

  /// Whether the layer panel shows it shut.
  final bool collapsed;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CelFolder &&
          other.name == name &&
          other.laying == laying &&
          other.collapsed == collapsed &&
          listEquals(other.nodes, nodes);

  @override
  int get hashCode =>
      Object.hash(name, laying, collapsed, Object.hashAll(nodes));

  @override
  String toString() => 'CelFolder(name: $name, laying: $laying, $nodes)';
}

/// The layers a cel holds inside it, the lowest first, and how the cel lays
/// what they make together — 🗣️유저 2026-12-29: 「셀안에 별개로 레이어
/// 두자는것도 직관적이고 마음에들어」 (card a-cel-holds-layers-of-its-own).
///
/// A cel of one plain layer holds none of this (`Frame.layers`): every cel
/// of every file made before is one, as it stands.
final class CelLayers {
  CelLayers({
    required Iterable<CelLayerNode> nodes,
    this.laying = laidPlain,
    int made = 1,
  }) : nodes = frozenList(nodes),
       made = _mostOf(nodes, made);

  /// What a cel is born with.
  static final CelLayers plain = CelLayers(nodes: const [CelLayer.first]);

  final List<CelLayerNode> nodes;

  /// The cel's own opacity, blend and eye, laid over all of them.
  final CelLaying laying;

  /// How many layers were ever made in it: the next is numbered past it, so
  /// a deleted one's number is no one else's while an undo may bring it
  /// back. The run's alone — a file is opened with nothing to undo, and
  /// what it holds says the most of them.
  final int made;

  bool get isPlain => made == 1 && laying == laidPlain && _isTheFirstAlone;

  bool get _isTheFirstAlone =>
      nodes.length == 1 && nodes.single == CelLayer.first;

  /// These, the next of them numbered past [held]'s too.
  CelLayers numberedPast(CelLayers held) => held.made <= made
      ? this
      : CelLayers(nodes: nodes, laying: laying, made: held.made);

  /// Its layers, the lowest first, out of whatever folders they stand in.
  Iterable<CelLayer> get layers => _layersIn(nodes);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CelLayers &&
          other.made == made &&
          other.laying == laying &&
          listEquals(other.nodes, nodes);

  @override
  int get hashCode => Object.hash(made, laying, Object.hashAll(nodes));

  @override
  String toString() => 'CelLayers($nodes, laying: $laying, made: $made)';
}

Iterable<CelLayer> _layersIn(Iterable<CelLayerNode> nodes) sync* {
  for (final node in nodes) {
    switch (node) {
      case CelLayer():
        yield node;
      case CelFolder(:final nodes):
        yield* _layersIn(nodes);
    }
  }
}

int _mostOf(Iterable<CelLayerNode> nodes, int made) => _layersIn(
  nodes,
).fold(made, (most, layer) => layer.number > most ? layer.number : most);
