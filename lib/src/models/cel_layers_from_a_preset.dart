import 'cel_layers.dart';

/// What a cel's layers and a preset of them have to do with each other
/// (🗣️유저 2026-12-30, card a-cel-holds-layers-of-its-own-Q9:
/// 「같은레이어 종류 사용하기위해 프리셋기능 있으면 좋을듯」).
///
/// `nameOf` is what a node READS as: a layer nobody named reads as its
/// number, and that is its name to who looks at it.
extension CelLayersFromAPreset on CelLayers {
  /// These as a preset keeps them: every node named as it reads and laid as
  /// it is, and none of how the cel itself is laid — a preset says what
  /// stands in a cel, not how the cel stands among others.
  CelLayers keptBy(String Function(CelLayerNode node) nameOf) {
    var number = 0;
    CelLayerNode kept(CelLayerNode node) => switch (node) {
      CelLayer(:final laying) => CelLayer(
        number: number += 1,
        name: nameOf(node),
        laying: laying,
      ),
      CelFolder(:final nodes, :final laying, :final collapsed) => CelFolder(
        nodes: [for (final node in nodes) kept(node)],
        name: nameOf(node),
        laying: laying,
        collapsed: collapsed,
      ),
    };
    return CelLayers(nodes: [for (final node in nodes) kept(node)]);
  }

  /// These with what [preset] holds and they do not, by name — 🗣️유저
  /// 2026-12-31: 「없는 이름만 더한다」. The k-th of a name in the preset is
  /// the k-th of it here, so a preset put on twice adds nothing the second
  /// time.
  ///
  /// Each new one stands where the preset has it: over what it stands over
  /// there, else under what it stands under, else on top. What stands here
  /// already is left where it is and as it is laid, and the cel itself too.
  ///
  /// [asBorn]: these are the one layer a cel is born with and nothing is
  /// drawn on it — the preset's stand in its stead, the lowest under the
  /// picture the cel was born with. Every other new one is [numbered], a
  /// number never used in the cel (`Frame.nextLayerNumber`).
  CelLayers withThoseOf(
    CelLayers preset, {
    required bool asBorn,
    required int Function() numbered,
    required String Function(CelLayerNode node) nameOf,
  }) {
    final joining = _Joining(
      born: asBorn ? CelLayer.first.number : null,
      numbered: numbered,
      nameOf: nameOf,
    );
    final here = [
      if (!asBorn)
        for (final node in nodes) joining.standing(node),
    ];
    joining
      ..match(preset.nodes)
      ..join(preset.nodes, here);
    return CelLayers(
      nodes: [for (final held in here) held.node],
      laying: laying,
    );
  }
}

/// A node as [_Joining] moves it about: a folder's own are in [inside].
final class _Held {
  _Held(this._node, this.inside);

  final CelLayerNode _node;
  final List<_Held>? inside;

  CelLayerNode get node => switch (_node) {
    CelLayer() => _node,
    CelFolder(:final name, :final laying, :final collapsed) => CelFolder(
      nodes: [for (final held in inside!) held.node],
      name: name,
      laying: laying,
      collapsed: collapsed,
    ),
  };
}

final class _Joining {
  _Joining({
    required int? born,
    required this.numbered,
    required this.nameOf,
  }) : _born = born;

  final int Function() numbered;
  final String Function(CelLayerNode node) nameOf;

  /// The number the first new layer takes — null where it takes one of its
  /// own, as the rest do.
  int? _born;

  int _next() {
    final born = _born;
    _born = null;
    return born ?? numbered();
  }

  /// What stands in the cel and no node of the preset is yet, by its name:
  /// the lowest of a name first.
  final Map<(bool folder, String name), List<_Held>> _unmatched = {};

  /// What of the cel each node of the preset is — none where it is new.
  final Map<CelLayerNode, _Held> _here = Map.identity();

  (bool, String) _called(CelLayerNode node) =>
      (node is CelFolder, nameOf(node));

  _Held standing(CelLayerNode node) {
    final held = _Held(node, switch (node) {
      CelLayer() => null,
      CelFolder(:final nodes) => [for (final node in nodes) standing(node)],
    });
    (_unmatched[_called(node)] ??= []).add(held);
    return held;
  }

  void match(List<CelLayerNode> preset) {
    for (final node in preset) {
      final called = _unmatched[_called(node)];
      if (called != null && called.isNotEmpty) {
        _here[node] = called.removeAt(0);
      }
      if (node case CelFolder(:final nodes)) {
        match(nodes);
      }
    }
  }

  /// [preset]'s missing nodes put into [into], where its others stand.
  void join(List<CelLayerNode> preset, List<_Held> into) {
    _Held? under;
    for (final (at, node) in preset.indexed) {
      final here = _here[node];
      if (here != null) {
        if (node case CelFolder(:final nodes)) {
          join(nodes, here.inside!);
        }
        under = into.contains(here) ? here : under;
        continue;
      }
      final made = _made(node);
      if (made == null) {
        continue;
      }
      final over = under == null
          ? into.indexWhere(
              {for (final above in preset.skip(at + 1)) ?_here[above]}.contains,
            )
          : into.indexOf(under) + 1;
      into.insert(over < 0 ? into.length : over, made);
      under = made;
    }
  }

  /// [node] new to the cel, a folder with what of its own is — null for one
  /// whose own all stand in the cel elsewhere.
  _Held? _made(CelLayerNode node) {
    switch (node) {
      case CelLayer(:final name, :final laying):
        return _Held(
          CelLayer(number: _next(), name: name, laying: laying),
          null,
        );
      case CelFolder(:final nodes):
        final inside = <_Held>[];
        join(nodes, inside);
        return inside.isEmpty && nodes.isNotEmpty ? null : _Held(node, inside);
    }
  }
}
