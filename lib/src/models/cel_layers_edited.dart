import '../core/collection_equality.dart';
import 'cel_layers.dart';
import 'layer_blend_mode.dart';
import 'layer_color.dart';

/// Where a node stands in a cel ([CelLayers]): its place among the cel's,
/// the lowest 0, then among the folder's standing there, and so on in.
///
/// ⛔Good for the one tree it was read of: every edit moves what stands past
/// it. What a hand holds on to is a layer's number ([CelLayersEdited.placeOf]).
typedef CelNodePlace = List<int>;

/// Whether [place] is [node]'s, or in what stands there.
bool celPlaceIsIn(CelNodePlace place, CelNodePlace node) =>
    place.length >= node.length &&
    listEquals(place.sublist(0, node.length), node);

/// [places] as a hand takes them all at once: from the lowest up, and none
/// that goes along with a folder among them.
List<CelNodePlace> celPlacesTaken(Iterable<CelNodePlace> places) {
  final taken = <CelNodePlace>[];
  for (final place in places.toList()..sort(_lowerFirst)) {
    if (taken.isEmpty || !celPlaceIsIn(place, taken.last)) {
      taken.add(place);
    }
  }
  return taken;
}

int _lowerFirst(CelNodePlace a, CelNodePlace b) {
  for (var depth = 0; depth < a.length && depth < b.length; depth += 1) {
    if (a[depth] != b[depth]) {
      return a[depth].compareTo(b[depth]);
    }
  }
  return a.length.compareTo(b.length);
}

/// The gap [gap] of a cel as it stands, in the cel without what stands at
/// [taken] ([celPlacesTaken]'s): one lower wherever one of those stood under
/// it.
CelNodePlace celGapWithout(List<CelNodePlace> taken, CelNodePlace gap) {
  var left = gap;
  // From the top: one gone moves none that stands under it.
  for (final place in taken.reversed) {
    final last = place.length - 1;
    if (left.length > last &&
        listEquals(left.sublist(0, last), place.sublist(0, last)) &&
        left[last] > place[last]) {
      left = [...left]..[last] -= 1;
    }
  }
  return left;
}

/// What a hand makes of a cel's layers, each a cel of its own: no picture is
/// touched, and a new one is numbered by whoever has it made — by a number
/// never used in the cel (`Frame.nextLayerNumber`).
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
  CelNodePlace? placeOf(int number) =>
      _placeWhere(nodes, (it) => it is CelLayer && it.number == number);

  /// Where what stood at [place] of [before] stands in these, which an edit
  /// made of it — null where it is gone. A layer is its number, a folder its
  /// [CelFolder.self].
  CelNodePlace? placeSince(CelLayers before, CelNodePlace place) =>
      place.isEmpty
      ? place
      : switch (before.nodeAt(place)) {
          null => null,
          CelLayer(:final number) => placeOf(number),
          CelFolder(:final self) => _placeWhere(
            nodes,
            (it) => it is CelFolder && identical(it.self, self),
          ),
        };

  /// These with [made] directly over what stands at [place].
  CelLayers withOver(CelNodePlace place, CelLayerNode made) =>
      _with(_put(nodes, place, (node) => [node, made]));

  /// These without what stands at [taken] ([celPlacesTaken]), a folder with
  /// all it holds — null where the cel would hold no layer: it is born with
  /// one and keeps one.
  CelLayers? without(List<CelNodePlace> taken) {
    final left = _out(taken);
    return left.layers.isEmpty ? null : left;
  }

  /// [without], and nothing said of what is left.
  CelLayers _out(List<CelNodePlace> taken) {
    var left = nodes;
    // From the top: one gone moves none that stands under it.
    for (final place in taken.reversed) {
      left = _put(left, place, (_) => const []);
    }
    return _with(left);
  }

  /// These with what stands at [place] once more, directly over it, its
  /// layers under numbers of their own, a [numbered] each: which number each
  /// copy's picture is a copy of, by the copy's.
  ({CelLayers layers, Map<int, int> copyOf}) duplicated(
    CelNodePlace place, {
    required int Function() numbered,
    required String? Function(CelLayerNode node) nameOf,
  }) {
    final copyOf = <int, int>{};
    final twice = _put(
      nodes,
      place,
      (node) => [
        node,
        _numberedAnew(
          node,
          nameOf(node),
          numberFor: _toldOf(numbered, copyOf),
          nameInside: (node) => node.name,
        ),
      ],
    );
    return (layers: _with(twice), copyOf: copyOf);
  }

  /// These with [held], what another cel held, at the gap [to], each as it is
  /// laid and called by [nameOf], and its layers under numbers of this cel's:
  /// which number of the other's each one's picture is, by its own (F-766).
  ({CelLayers layers, Map<int, int> copyOf}) takingIn(
    List<CelLayerNode> held,
    CelNodePlace to, {
    required int Function() numbered,
    required String? Function(CelLayerNode node) nameOf,
  }) {
    final copyOf = <int, int>{};
    final landed = [
      for (final node in held)
        _numberedAnew(
          node,
          nameOf(node),
          numberFor: _toldOf(numbered, copyOf),
          nameInside: nameOf,
        ),
    ];
    return (layers: _with(_inserted(nodes, to, landed)), copyOf: copyOf);
  }

  /// These once what stands at [taken] ([celPlacesTaken]) went to another
  /// cel: a layer with nothing drawn, of the number [numbered] gives, stays
  /// where no other does — a cel keeps one (F-766).
  CelLayers leftBy(
    List<CelNodePlace> taken, {
    required int Function() numbered,
  }) {
    final left = _out(taken);
    return left.layers.isEmpty
        ? _with([...left.nodes, CelLayer(number: numbered())])
        : left;
  }

  /// These with what stands at [taken] ([celPlacesTaken]) standing at [to]
  /// instead, one over the other as they do — a place of the tree WITHOUT
  /// them ([celGapWithout]). These themselves where that is no other place.
  CelLayers moved(List<CelNodePlace> taken, CelNodePlace to) {
    final held = [for (final place in taken) ?nodeAt(place)];
    if (held.isEmpty) {
      return this;
    }
    final landed = _with(_inserted(_out(taken).nodes, to, held));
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

  /// These with what stands at [taken] ([celPlacesTaken]) in one folder named
  /// [name], laid by [laying], where the topmost of them stood.
  CelLayers foldered(
    List<CelNodePlace> taken, {
    required String? name,
    required CelLaying laying,
  }) {
    final held = [for (final place in taken) ?nodeAt(place)];
    return held.isEmpty
        ? this
        : _with(
            _inserted(_out(taken).nodes, celGapWithout(taken, taken.last), [
              CelFolder(nodes: held, name: name, laying: laying),
            ]),
          );
  }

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

  /// Whether what stands at [place] stands on something in the cel, or in
  /// the folder it is in, to be made one with ([mergedDown]).
  bool mergesDown(CelNodePlace place) =>
      place.isNotEmpty && place.last > 0 && nodeAt(place) != null;

  /// What stands at [place] and what it stands directly on, made one layer:
  /// these with it where the two stood, [number] its own, and the two
  /// [pair], whose picture together is its — null where it stands on nothing
  /// ([mergesDown]).
  ///
  /// Laid as drawn and named as the lower was: its picture is what the two
  /// show, every eye in them open, as a merge of rows makes one (I-78-Q7) —
  /// but where the lower clips, which the one layer does still.
  ({CelLayers layers, CelLayers pair})? mergedDown(
    CelNodePlace place, {
    required int number,
  }) {
    if (!mergesDown(place)) {
      return null;
    }
    final under = [...place.take(place.length - 1), place.last - 1];
    final (above, below) = (nodeAt(place)!, nodeAt(under)!);
    final pair = CelLayers(
      nodes: [
        _shown(_copied(below, laying: below.laying.withClip(clips: false))),
        _shown(above),
      ],
    );
    final one = CelLayer(
      number: number,
      name: below.name,
      laying: laidPlain.withClip(clips: below.laying.clipsToBelow),
    );
    return (
      layers: _with(
        _put(_put(nodes, place, (_) => const []), under, (_) => [one]),
      ),
      pair: pair,
    );
  }

  /// These, the cel itself laid by [laying].
  CelLayers laidBy(CelLaying laying) =>
      CelLayers(nodes: nodes, laying: laying);

  CelLayers _with(List<CelLayerNode> nodes) =>
      CelLayers(nodes: nodes, laying: laying);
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

  CelLaying withColor(LayerColor layerColor) => (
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

CelNodePlace? _placeWhere(
  List<CelLayerNode> nodes,
  bool Function(CelLayerNode node) isIt,
) {
  for (final (at, node) in nodes.indexed) {
    if (isIt(node)) {
      return [at];
    }
    if (node case CelFolder(:final nodes)) {
      if (_placeWhere(nodes, isIt) case final inside?) {
        return [at, ...inside];
      }
    }
  }
  return null;
}

/// The number a copy of the layer of a number goes by: one of [numbered]'s,
/// told [copyOf] whose copy it is.
int Function(int from) _toldOf(
  int Function() numbered,
  Map<int, int> copyOf,
) => (from) {
  final number = numbered();
  copyOf[number] = from;
  return number;
};

/// [node] named [name], its layers each under the number [numberFor] gives
/// for the one it was. What is in it is named by [nameInside].
CelLayerNode _numberedAnew(
  CelLayerNode node,
  String? name, {
  required int Function(int from) numberFor,
  required String? Function(CelLayerNode node) nameInside,
}) => switch (node) {
  CelLayer(:final number, :final laying) => CelLayer(
    number: numberFor(number),
    name: name,
    laying: laying,
  ),
  CelFolder(:final nodes, :final laying, :final collapsed) => CelFolder(
    nodes: [
      for (final node in nodes)
        _numberedAnew(
          node,
          nameInside(node),
          numberFor: numberFor,
          nameInside: nameInside,
        ),
    ],
    name: name,
    laying: laying,
    collapsed: collapsed,
  ),
};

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
    self: node.self,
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

/// [nodes] with [held] standing at [place], what stood there over them.
List<CelLayerNode> _inserted(
  List<CelLayerNode> nodes,
  CelNodePlace place,
  List<CelLayerNode> held,
) {
  final at = place.first.clamp(0, nodes.length);
  final into = place.length > 1 ? nodes.elementAtOrNull(at) : null;
  return [
    ...nodes.take(at),
    // 🚨A place inside what is no folder is that thing's own: what is put
    // down stands somewhere, wherever it is asked to. ↩️It stood nowhere —
    // the layer was gone from its cel (2026-12-31).
    if (into case CelFolder(nodes: final inside))
      _copied(into, nodes: _inserted(inside, place.sublist(1), held))
    else ...[...held, ?into],
    ...nodes.skip(into == null ? at : at + 1),
  ];
}
