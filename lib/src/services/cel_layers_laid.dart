import '../core/frozen_collections.dart';
import '../core/tree_nodes.dart';
import '../models/cel_layers.dart';
import '../models/cel_layers_edited.dart';
import '../models/composite_tree.dart';
import '../models/layer_blend_mode.dart';
import '../models/layer_effect.dart';
import 'layer_pose_matrix.dart' show LayerPlacement;
import 'row_paint.dart';

/// One of a cel's layers as a route lays it: which it is
/// (`PictureId.number`), with its own [paint], lying at [placement].
typedef CelLayerLaying<P> =
    P Function(int number, RowPaint paint, LayerPlacement? placement);

/// Whether an eye over what stands [at] in a cel is shut: the cel's own, or a
/// folder's it is in. False for the cel itself, over which its row's is.
bool celEyeShutOver(CelLayers layers, CelNodePlace at) => [
  for (var depth = 0; depth < at.length; depth += 1)
    if (depth == 0)
      layers.laying
    else
      ?layers.nodeAt(at.sublist(0, depth))?.laying,
].any((laying) => !laying.isVisible);

/// What a cel of more than one plain layer shows ([Frame.layers]), laid as
/// nodes of a route's tree.
///
/// 🚨A CEL PASSES THROUGH: laid by a row with no blend or chain of its own,
/// its layers stand among the rows, and a multiply in it darkens what lies
/// below the cel (유저 2026-12-29, card a-cel-holds-layers-of-its-own) — at
/// the row's strength ([passedThrough]). By any other row they are one
/// picture first ([asOne]) — a pass-through folder's law (`folderIsolates`),
/// asked of the row.
final class CelLaid<P> {
  const CelLaid({
    required this.layers,
    required this.layerOf,
    required this.blendOf,
    required this.asClipBase,
  });

  final CelLayers layers;
  final CelLayerLaying<P> layerOf;

  /// As [clippedOnto] asks them of a route's own row.
  final LayerBlendMode Function(P payload) blendOf;
  final ({P base, double opacity, LayerBlendMode blendMode}) Function(P payload)
  asClipBase;

  /// Its layers lying at [placement], bottom → top — none where its eye or
  /// theirs are shut.
  List<CompositeNode<P>> at(LayerPlacement? placement) {
    final laying = layers.laying;
    return !_shows(laying)
        ? const []
        : _together(
            _stacked(layers.nodes, placement),
            laying,
            passes:
                laying.blendMode == LayerBlendMode.normal ||
                !laying.blendMode.isolatesGroup,
          );
  }

  /// They as the one picture of a row that lies at [placement], with
  /// [paint]: its chain runs on them in the cel's own space, before the
  /// pose, as it does on a cel of one.
  ///
  /// ⛔Not a folder's group, whose chain spreads in the canvas's pixels: on
  /// a row its transform scales, a blur would then change from a block of
  /// one layer to the next of two.
  ///
  /// Where one alone shows, and as it was drawn, that one is the picture:
  /// laid with [paint] itself, as the layer of a cel of one is — whatever
  /// else the cel holds shut, and whatever its layers are called. ↩️It was
  /// made one picture of itself first, a pass more for the same pixels.
  CompositeNode<P> asOne(RowPaint paint, LayerPlacement? placement) =>
      switch (_aloneAsDrawn) {
        final number? => CompositeLeaf<P>(layerOf(number, paint, placement)),
        null => CompositeGroup<P>(
          children: at(placement),
          opacity: paint.opacity,
          blendMode: paint.blendMode,
          effects: paint.effects,
          tint: paint.tint,
          placement: placement,
        ),
      };

  /// They laid by a row of [paint], which passes them through
  /// ([passesThrough]), lying at [placement]: each in its place, mixed at its
  /// strength — or the one that shows as it was drawn, at that strength
  /// itself, which is the same pixels and no buffer ([asOne]).
  List<CompositeNode<P>> passedBy(RowPaint paint, LayerPlacement? placement) =>
      _aloneAsDrawn == null
      ? passedThrough(at(placement), paint.opacity)
      : [asOne(paint, placement)];

  /// The number of the one layer that shows, where nothing it is laid by in
  /// the cel changes what was drawn.
  int? get _aloneAsDrawn => switch (_aloneOf(layers).at(null)) {
    [CompositeLeaf(payload: (:final number, :final paint))]
        when paintsEachAlike(paint) =>
      number,
    _ => null,
  };

  /// [nodes], each by itself or cut by what it clips to: the nearest one
  /// below in its list that clips to nothing — nowhere where there is none,
  /// or that one shows nothing (`clipTargetOf`).
  List<CompositeNode<P>> _stacked(
    List<CelLayerNode> nodes,
    LayerPlacement? placement,
  ) {
    final out = <CompositeNode<P>>[];
    int? base;
    for (var at = 0; at < nodes.length; at += 1) {
      final node = nodes[at];
      final clips = node.laying.clipsToBelow;
      final cuts =
          !clips &&
          at + 1 < nodes.length &&
          nodes[at + 1].laying.clipsToBelow;
      final laid = _laid(node, placement, asOnePicture: clips || cuts);
      if (!clips) {
        base = laid.isEmpty ? null : out.length;
        out.addAll(laid);
      } else if (base case final on? when laid.isNotEmpty) {
        out[on] = clippedOnto(
          out[on],
          laid.single,
          blendOf: blendOf,
          asClipBase: asClipBase,
        );
      }
    }
    return frozenList(out);
  }

  /// [node] by itself: nothing where its eye is shut, a folder's members in
  /// its place where it passes them through.
  List<CompositeNode<P>> _laid(
    CelLayerNode node,
    LayerPlacement? placement, {
    required bool asOnePicture,
  }) {
    final laying = node.laying;
    if (!_shows(laying)) {
      return const [];
    }
    return switch (node) {
      CelLayer(:final number) => [
        CompositeLeaf<P>(
          layerOf(number, (
            opacity: laying.opacity,
            blendMode: laying.blendMode,
            effects: _inItsColor(laying),
            tint: null,
          ), placement),
        ),
      ],
      CelFolder(:final nodes) => _together(
        _stacked(nodes, placement),
        laying,
        passes: !laying.blendMode.isolatesGroup && !asOnePicture,
      ),
    };
  }

  static bool _shows(CelLaying laying) =>
      laying.isVisible && laying.opacity > 0;

  /// [laid] as what holds them lays them by [laying]: at its strength where
  /// it [passes] them through and has no colour of its own
  /// ([passedThrough]); in its place where they are one picture as it is, at
  /// full strength and in no colour; one picture otherwise.
  List<CompositeNode<P>> _together(
    List<CompositeNode<P>> laid,
    CelLaying laying, {
    required bool passes,
  }) {
    final color = _inItsColor(laying);
    if (laid.isEmpty ||
        color.isEmpty &&
            (passes || _isOneIn(laying, laid) && laying.opacity >= 1)) {
      return passedThrough(laid, laying.opacity);
    }
    return [
      CompositeGroup<P>(
        children: laid,
        opacity: laying.opacity,
        blendMode: laying.blendMode.isolatesGroup
            ? laying.blendMode
            : LayerBlendMode.normal,
        effects: color,
      ),
    ];
  }

  /// Whether [laid] is one layer's picture, which one more made of it in
  /// [laying]'s blend would show as it is: neither reads what lies below.
  bool _isOneIn(CelLaying laying, List<CompositeNode<P>> laid) =>
      laying.blendMode == LayerBlendMode.normal &&
      switch (laid) {
        [CompositeLeaf(:final payload)] =>
          blendOf(payload) == LayerBlendMode.normal,
        _ => false,
      };

  /// The colour what is laid by [laying] shows in, as the chain a row's is
  /// ([layerColorStep]) — a folder's and the cel's over what they hold made
  /// one picture, as a folder of rows' is; none where it shows as drawn.
  static List<ResolvedLayerEffect> _inItsColor(CelLaying laying) =>
      switch (laying.layerColor) {
        final color? when color.isOn => [layerColorStep(color)],
        _ => const [],
      };
}

/// A layer of a cel laid by no row: which it is, and its paint.
typedef CelLayerAlone = ({int number, RowPaint paint});

/// The layers of a cel holding [layers] that show, by their numbers, bottom →
/// top: none its eye, a folder's or its own shuts, or that clips to nothing.
List<int> celLayersShown(CelLayers layers) => layers.isPlain
    ? [CelLayer.first.number]
    : [
        for (final node in preorderNodes(_aloneOf(layers).at(null)))
          if (node case CompositeLeaf(:final payload)) payload.number,
      ];

CelLaid<CelLayerAlone> _aloneOf(CelLayers layers) => CelLaid(
  layers: layers,
  layerOf: (number, paint, _) => (number: number, paint: paint),
  blendOf: (layer) => layer.paint.blendMode,
  asClipBase: (layer) => (
    base: (number: layer.number, paint: paintedThrough(layer.paint.effects)),
    opacity: layer.paint.opacity,
    blendMode: layer.paint.blendMode,
  ),
);

/// A cel holding [layers] laid by no row but through [paint], bottom → top:
/// a cel's thumbnail, and one of the cels a block merge makes one of.
List<CompositeNode<CelLayerAlone>> celLaidAlone(
  CelLayers layers,
  RowPaint paint,
) {
  if (layers.isPlain) {
    return [CompositeLeaf((number: CelLayer.first.number, paint: paint))];
  }
  final cel = _aloneOf(layers);
  return composeOverTheirBackdrops(
    passesThrough(paint)
        ? cel.passedBy(paint, null)
        : [cel.asOne(paint, null)],
    blendOf: (layer) => layer.paint.blendMode,
    paintedNormal: (layer) => (
      number: layer.number,
      paint: (
        opacity: layer.paint.opacity,
        blendMode: LayerBlendMode.normal,
        effects: layer.paint.effects,
        tint: layer.paint.tint,
      ),
    ),
  );
}
