import 'cel_layers.dart';
import 'layer_blend_mode.dart';

/// Where a node stands in a cel ([CelLayers]): its place among the cel's,
/// the lowest 0, then among the folder's standing there, and so on in.
///
/// ⛔Good for the one tree it was read of: every edit moves what stands past
/// it. What a hand holds on to is a layer's number ([CelLayersEdited.placeOf]).
typedef CelNodePlace = List<int>;

/// What a hand makes of a cel's layers, each a cel of its own: no picture is
/// touched, and what numbers a new one takes the numbers never used
/// ([CelLayers.made]).
extension CelLayersEdited on CelLayers {
  /// What stands at [place] — null where nothing does.
  CelLayerNode? nodeAt(CelNodePlace place) {
    CelLayerNode? node;
    var among = nodes;
    for (final at in place) {
      if (at < 0 || at >= among.length) {
        return null;
      }
      node = among[at];
      among = switch (node) {
        CelFolder(:final nodes) => nodes,
        CelLayer() => const [],
      };
    }
    return node;
  }

  /// Where the layer [number] stands — null where the cel holds none such.
  CelNodePlace? placeOf(int number) => _placeOf(nodes, number);

  /// These with a new layer directly over what stands at [place], laid as
  /// drawn: numbered [made] of what is returned.
  CelLayers withLayerOver(CelNodePlace place, {String? name}) {
    final number = made + 1;
    return _with(
      _put(nodes, place, (node) => [
        node,
        CelLayer(number: number, name: name),
      ]),
      made: number,
    );
  }

  /// These without what stands at [place], a folder with all it holds — null
  /// where the cel would hold no layer: it is born with one and keeps one.
  CelLayers? without(CelNodePlace place) {
    final left = _with(_put(nodes, place, (_) => const []));
    return left.layers.isEmpty ? null : left;
  }

  /// These with what stands at [place] once more, directly over it, its
  /// layers under numbers of their own: which number each copy's picture is
  /// a copy of, by the copy's.
  ({CelLayers layers, Map<int, int> copyOf}) duplicated(
    CelNodePlace place, {
    required String? Function(CelLayerNode node) nameOf,
  }) {
    var number = made;
    final copyOf = <int, int>{};
    CelLayerNode copied(CelLayerNode node, String? name) => switch (node) {
      CelLayer(number: final from, :final laying) => () {
        copyOf[number += 1] = from;
        return CelLayer(number: number, name: name, laying: laying);
      }(),
      CelFolder(:final nodes, :final laying, :final collapsed) => CelFolder(
        nodes: [for (final node in nodes) copied(node, node.name)],
        name: name,
        laying: laying,
        collapsed: collapsed,
      ),
    };
    final twice = _put(
      nodes,
      place,
      (node) => [node, copied(node, nameOf(node))],
    );
    return (layers: _with(twice, made: number), copyOf: copyOf);
  }

  /// These with what stands at [from] standing at [to] instead — a place of
  /// the tree WITHOUT it. These themselves where that is no other place.
  CelLayers moved(CelNodePlace from, CelNodePlace to) {
    final node = nodeAt(from);
    if (node == null) {
      return this;
    }
    final out = _with(_put(nodes, from, (_) => const []));
    final landed = _with(_inserted(out.nodes, to, node));
    return landed == this ? this : landed;
  }

  /// These with what stands at [place] laid by [laying].
  CelLayers relaid(CelNodePlace place, CelLaying laying) => _with(
    _put(nodes, place, (node) => [_copied(node, laying: laying)]),
  );

  /// These with what stands at [place] named [name] — null, by its number.
  CelLayers renamed(CelNodePlace place, String? name) => _with(
    _put(nodes, place, (node) => [_copied(node, name: () => name)]),
  );

  /// These with the folder at [place] shut or open.
  CelLayers turned(CelNodePlace place, {required bool collapsed}) => _with(
    _put(nodes, place, (node) => [
      switch (node) {
        CelFolder() => _copied(node, collapsed: collapsed),
        CelLayer() => node,
      },
    ]),
  );

  /// These with what stands at [place] in a folder named [name], laid by
  /// [laying].
  CelLayers foldered(
    CelNodePlace place, {
    required String? name,
    required CelLaying laying,
  }) => _with(
    _put(nodes, place, (node) => [
      CelFolder(nodes: [node], name: name, laying: laying),
    ]),
  );

  /// These with what the folder at [place] holds standing in its place.
  CelLayers unfoldered(CelNodePlace place) => _with(
    _put(
      nodes,
      place,
      (node) => switch (node) {
        CelFolder(:final nodes) => nodes,
        CelLayer() => [node],
      },
    ),
  );

  /// What stands at [place] and what it stands directly on, made one layer:
  /// these with it where the two stood, under a number of its own ([made] of
  /// what is returned), and the two [pair], whose picture together is its —
  /// null where nothing stands under it in the cel, or in the folder it is
  /// in.
  ///
  /// Laid as drawn and named as the lower was: its picture is what the two
  /// show, every eye in them open, as a merge of rows makes one (I-78-Q7) —
  /// but where the lower clips, which the one layer does still.
  ({CelLayers layers, CelLayers pair})? mergedDown(CelNodePlace place) {
    if (place.isEmpty || place.last == 0) {
      return null;
    }
    final under = [...place.take(place.length - 1), place.last - 1];
    final (above, below) = (nodeAt(place), nodeAt(under));
    if (above == null || below == null) {
      return null;
    }
    final pair = CelLayers(
      nodes: [
        _shown(_copied(below, laying: below.laying.withClip(clips: false))),
        _shown(above),
      ],
    );
    final number = made + 1;
    final one = CelLayer(
      number: number,
      name: below.name,
      laying: laidPlain.withClip(clips: below.laying.clipsToBelow),
    );
    return (
      layers: _with(
        _put(_put(nodes, place, (_) => const []), under, (_) => [one]),
        made: number,
      ),
      pair: pair,
    );
  }

  /// These, the next of them numbered past [number] at least.
  CelLayers madePast(int number) =>
      number <= made ? this : _with(nodes, made: number);

  /// These, the cel itself laid by [laying].
  CelLayers laidBy(CelLaying laying) =>
      CelLayers(nodes: nodes, laying: laying, made: made);

  CelLayers _with(List<CelLayerNode> nodes, {int? made}) => CelLayers(
    nodes: nodes,
    laying: laying,
    made: made ?? this.made,
  );
}

/// How a thing in a cel is laid, one word of it said anew.
extension CelLayingEdited on CelLaying {
  CelLaying withOpacity(double opacity) => (
    opacity: opacity,
    blendMode: blendMode,
    isVisible: isVisible,
    clipsToBelow: clipsToBelow,
    layerColor: layerColor,
  );

  CelLaying withBlend(LayerBlendMode blendMode) => (
    opacity: opacity,
    blendMode: blendMode,
    isVisible: isVisible,
    clipsToBelow: clipsToBelow,
    layerColor: layerColor,
  );

  CelLaying withEye({required bool isVisible}) => (
    opacity: opacity,
    blendMode: blendMode,
    isVisible: isVisible,
    clipsToBelow: clipsToBelow,
    layerColor: layerColor,
  );

  CelLaying withClip({required bool clips}) => (
    opacity: opacity,
    blendMode: blendMode,
    isVisible: isVisible,
    clipsToBelow: clips,
    layerColor: layerColor,
  );
}

/// [node] and all it holds, every eye open.
CelLayerNode _shown(CelLayerNode node) => _copied(
  node,
  laying: node.laying.withEye(isVisible: true),
  nodes: switch (node) {
    CelFolder(:final nodes) => [for (final held in nodes) _shown(held)],
    CelLayer() => null,
  },
);

CelNodePlace? _placeOf(List<CelLayerNode> nodes, int number) {
  for (final (at, node) in nodes.indexed) {
    switch (node) {
      case CelLayer(number: final its):
        if (its == number) {
          return [at];
        }
      case CelFolder(:final nodes):
        if (_placeOf(nodes, number) case final inside?) {
          return [at, ...inside];
        }
    }
  }
  return null;
}

CelLayerNode _copied(
  CelLayerNode node, {
  CelLaying? laying,
  String? Function()? name,
  List<CelLayerNode>? nodes,
  bool? collapsed,
}) => switch (node) {
  CelLayer(:final number) => CelLayer(
    number: number,
    name: name == null ? node.name : name(),
    laying: laying ?? node.laying,
  ),
  CelFolder() => CelFolder(
    nodes: nodes ?? node.nodes,
    name: name == null ? node.name : name(),
    laying: laying ?? node.laying,
    collapsed: collapsed ?? node.collapsed,
  ),
};

/// [nodes] with [put] of what stands at [place] standing there in its stead.
List<CelLayerNode> _put(
  List<CelLayerNode> nodes,
  CelNodePlace place,
  List<CelLayerNode> Function(CelLayerNode node) put,
) => [
  for (final (at, node) in nodes.indexed)
    if (at != place.first)
      node
    else if (place.length == 1)
      ...put(node)
    else if (node case CelFolder(:final nodes))
      _copied(node, nodes: _put(nodes, place.sublist(1), put))
    else
      node,
];

/// [nodes] with [node] standing at [place], what stood there over it.
List<CelLayerNode> _inserted(
  List<CelLayerNode> nodes,
  CelNodePlace place,
  CelLayerNode node,
) {
  if (place.length == 1) {
    final at = place.single.clamp(0, nodes.length);
    return [...nodes.take(at), node, ...nodes.skip(at)];
  }
  return _put(nodes, [place.first], (folder) => [
    if (folder case CelFolder(:final nodes))
      _copied(folder, nodes: _inserted(nodes, place.sublist(1), node))
    else
      folder,
  ]);
}
