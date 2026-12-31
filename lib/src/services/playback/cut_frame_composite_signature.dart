import '../../core/collection_equality.dart';
import '../../core/tree_nodes.dart';
import '../../models/canvas_size.dart';
import '../../models/cel_number_letters.dart';
import '../../models/composite_tree.dart';
import '../../models/cut.dart';
import '../../models/frame_id.dart';
import '../../models/layer_blend_mode.dart';
import '../../models/layer_effect.dart';
import '../../models/layer_id.dart';
import '../../models/track_matte.dart' show MatteReading;
import '../cut_frame_composite_plan.dart';
import '../layer_pose_matrix.dart' show LayerPlacement;
import '../se_name_tag_plan.dart' show ResolvedSeNameTag;

/// Resolves the brush store's current source revision for a layer frame
/// (0 when nothing has been drawn on it yet).
typedef BrushFrameRevisionResolver =
    int Function(LayerId layerId, PictureId pictureId);

/// One ROW of a composited frame, reduced to exactly the inputs that
/// change its pixels: a layer's cel ([CompositeLayerSignature]), or an SE
/// row's name tag ([SeNameTagRowSignature]) where a screen stacks one.
sealed class CompositeRowSignature {
  const CompositeRowSignature();
}

/// One layer's contribution to a composited cut frame, reduced to exactly
/// the inputs that change its pixels.
class CompositeLayerSignature extends CompositeRowSignature {
  const CompositeLayerSignature({
    required this.layerId,
    required this.pictureId,
    required this.opacity,
    required this.sourceRevision,
    this.blendMode = LayerBlendMode.normal,
    this.placement,
    this.effects = const [],
    this.tint,
  });

  final LayerId layerId;
  final PictureId pictureId;

  /// The layer's composite blend (R26 #30) — a blend change must change
  /// the composite's identity, and the cache paints with exactly this.
  final LayerBlendMode blendMode;

  /// The layer's EFFECTIVE opacity (static × animated Opacity sample ×
  /// enclosing folders' opacity, L3) — an opacity-lane edit must change
  /// the composite's identity.
  final double opacity;

  final int sourceRevision;

  /// Where the layer lies at the frame (null = identity): a transform edit
  /// — or a pose that varies across a held exposure — must change the
  /// composite's identity, and the compose loop draws with exactly this
  /// placement (the signature IS the compose input). Folder FX (L3) arrives
  /// already folded into it by the shared visit, so a folder FX edit
  /// changes the identity through it.
  final LayerPlacement? placement;

  /// The row's effect chain SAMPLED at the frame (R6) — an effect edit, or
  /// a parameter that varies across a held exposure, must change the
  /// composite's identity, and the compose loop filters with exactly this.
  final List<ResolvedLayerEffect> effects;

  /// The ARGB tint an onion ghost wears over its cel (the onion's Colors
  /// mode) — a picture of the ghosts is another picture in another colour.
  /// Null on every row of a cut's own frame.
  final int? tint;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CompositeLayerSignature &&
          other.layerId == layerId &&
          other.pictureId == pictureId &&
          other.opacity == opacity &&
          other.sourceRevision == sourceRevision &&
          other.blendMode == blendMode &&
          other.placement == placement &&
          other.tint == tint &&
          listEquals(other.effects, effects);

  @override
  int get hashCode => Object.hash(
    layerId,
    pictureId,
    opacity,
    sourceRevision,
    blendMode,
    placement,
    tint,
    Object.hashAll(effects),
  );

  @override
  String toString() =>
      'CompositeLayerSignature(layerId: $layerId, pictureId: $pictureId, '
      'opacity: $opacity, sourceRevision: $sourceRevision, '
      'placement: $placement)';
}

/// An SE row's name tag as a frame's picture lays it (card
/// the-flutter-fx-chain-is-a-second-chain, 🗣️-Q1 유저 2026-11-12
/// 「이름표를 엔진 그림 안으로」): the tag itself, what it writes and where,
/// how strong and through what — it is drawn from nothing stored.
final class SeNameTagRowSignature extends CompositeRowSignature {
  const SeNameTagRowSignature(this.tag);

  final ResolvedSeNameTag tag;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SeNameTagRowSignature && other.tag == tag;

  @override
  int get hashCode => tag.hashCode;

  @override
  String toString() => 'SeNameTagRowSignature(${tag.layerId})';
}

/// One node of a composited cut frame's identity: a layer's contribution,
/// or a FOLDER's group buffer around the ones inside it.
///
/// The playback cache paints straight off these — the signature IS the
/// compose input — so the group buffer has to live here or playback would
/// disagree with every other route.
sealed class CompositeNodeSignature
    implements TreeNode<CompositeNodeSignature> {
  const CompositeNodeSignature();

  /// What this node's own picture holds: the node at full strength.
  ///
  /// 🚨THE STRENGTH A NODE IS LAID AT IS NOT IN ITS PICTURE (card
  /// a-dragged-opacity-slider-lags-at-rest): a folder's or a clipping group's,
  /// and an adjustment's mix, go on as the picture is laid (the engine's
  /// `close`, composite_tree_plan.dart), over the same picture and the same
  /// steps at every value. 🔬Signed into what the picture is held by, a
  /// blurred folder's own slider ran its chain at each value: S5_BA cut 353,
  /// in turn with it out, let go to its picture 1.3–1.9 s → 0.22–0.40 s, the
  /// longest a frame waited 1.3–2.1 s → 0.29–0.52 s.
  ///
  /// ⛔Only for a node's own picture: a frame's holds each node at the
  /// strength it is laid at, and so does what lies below a pen.
  CompositeNodeSignature get asItsPicture => this;
}

final class CompositeLeafSignature extends CompositeNodeSignature {
  const CompositeLeafSignature(this.row);

  final CompositeRowSignature row;

  @override
  List<CompositeNodeSignature> get children => const [];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CompositeLeafSignature && other.row == row;

  @override
  int get hashCode => row.hashCode;

  @override
  String toString() => 'CompositeLeafSignature($row)';
}

/// A group buffer's identity: what the folder applies to the composed
/// children, plus the children themselves. A blend/opacity change on the
/// FOLDER must invalidate the composite exactly as a layer's does.
final class CompositeGroupSignature extends CompositeNodeSignature {
  CompositeGroupSignature({
    required List<CompositeNodeSignature> children,
    required this.opacity,
    required this.blendMode,
    List<ResolvedLayerEffect> effects = const [],
    this.tint,
    this.placement,
  }) : children = List.unmodifiable(children),
       effects = List.unmodifiable(effects);

  @override
  final List<CompositeNodeSignature> children;
  final double opacity;
  final LayerBlendMode blendMode;

  /// The group's effect chain sampled at the frame (R6) — a folder-effect
  /// edit invalidates the composite exactly as its blend/opacity does.
  final List<ResolvedLayerEffect> effects;

  /// A numbered ghost's tint over the group ([CompositeGroup.tint]) — the
  /// picture of a frame with its ghosts is keyed by it as by a ghost row's
  /// own ([CompositeLayerSignature.tint]).
  final int? tint;

  /// Where a cel of several layers lies ([CompositeGroup.placement]) — as a
  /// row's own ([CompositeLayerSignature.placement]).
  final LayerPlacement? placement;

  @override
  CompositeNodeSignature get asItsPicture => CompositeGroupSignature(
    children: children,
    opacity: 1,
    blendMode: blendMode,
    effects: effects,
    tint: tint,
    placement: placement,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CompositeGroupSignature &&
          other.opacity == opacity &&
          other.blendMode == blendMode &&
          other.tint == tint &&
          other.placement == placement &&
          listEquals(other.effects, effects) &&
          listEquals(other.children, children);

  @override
  int get hashCode => Object.hash(
    opacity,
    blendMode,
    tint,
    placement,
    Object.hashAll(effects),
    Object.hashAll(children),
  );

  @override
  String toString() =>
      'CompositeGroupSignature(opacity: $opacity, blendMode: $blendMode, '
      'effects: $effects, tint: $tint, children: $children)';
}

/// The identity of a folder mixed with what lies below it
/// ([CompositePassing]): what it holds, its strength, and what lay there
/// where that is named beside them.
final class CompositePassingSignature extends CompositeNodeSignature {
  CompositePassingSignature({
    required List<CompositeNodeSignature> members,
    required this.opacity,
    required List<CompositeNodeSignature>? without,
  }) : members = List.unmodifiable(members),
       without = without == null ? null : List.unmodifiable(without);

  final List<CompositeNodeSignature> members;
  final double opacity;
  final List<CompositeNodeSignature>? without;

  @override
  List<CompositeNodeSignature> get children => members;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CompositePassingSignature &&
          other.opacity == opacity &&
          listEquals(other.members, members) &&
          listEquals(other.without ?? const [], without ?? const []);

  @override
  int get hashCode => Object.hash(
    opacity,
    Object.hashAll(members),
    Object.hashAll(without ?? const []),
  );

  @override
  String toString() =>
      'CompositePassingSignature(opacity: $opacity, members: $members, '
      'without: $without)';
}

/// An ADJUSTMENT scope's identity (R6b): what the row filters, plus the
/// filter itself. A scope change — the row moving, its effects edited, its
/// mix dragged — must change the composite's identity exactly as a
/// folder's does, and the cache is content-addressed, so an unrepresented
/// input would MERGE two different pictures onto one image.
final class CompositeAdjustmentSignature extends CompositeNodeSignature {
  CompositeAdjustmentSignature({
    required List<CompositeNodeSignature> children,
    required List<ResolvedLayerEffect> effects,
    required this.mix,
  }) : children = List.unmodifiable(children),
       effects = List.unmodifiable(effects);

  @override
  final List<CompositeNodeSignature> children;
  final List<ResolvedLayerEffect> effects;
  final double mix;

  @override
  CompositeNodeSignature get asItsPicture =>
      CompositeAdjustmentSignature(children: children, effects: effects, mix: 1);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CompositeAdjustmentSignature &&
          other.mix == mix &&
          listEquals(other.effects, effects) &&
          listEquals(other.children, children);

  @override
  int get hashCode =>
      Object.hash(mix, Object.hashAll(effects), Object.hashAll(children));

  @override
  String toString() =>
      'CompositeAdjustmentSignature(mix: $mix, effects: $effects, '
      'children: $children)';
}

/// A row composed over its BACKDROP's identity (brush-fidelity-Q4): the
/// blend, the backdrop it reads and the row itself. The row's own leaf
/// paints normal inside the node, so the blend lives here or nowhere — and
/// the cache is content-addressed: a subtract row and the same row in
/// divide must not be one picture.
final class CompositeBackdropBlendSignature extends CompositeNodeSignature {
  CompositeBackdropBlendSignature({
    required List<CompositeNodeSignature> backdrop,
    required this.source,
    required this.blendMode,
  }) : backdrop = List.unmodifiable(backdrop);

  final List<CompositeNodeSignature> backdrop;
  final CompositeNodeSignature source;
  final LayerBlendMode blendMode;

  @override
  List<CompositeNodeSignature> get children => [...backdrop, source];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CompositeBackdropBlendSignature &&
          other.blendMode == blendMode &&
          other.source == source &&
          listEquals(other.backdrop, backdrop);

  @override
  int get hashCode =>
      Object.hash(blendMode, source, Object.hashAll(backdrop));

  @override
  String toString() =>
      'CompositeBackdropBlendSignature(blendMode: $blendMode, '
      'backdrop: $backdrop, source: $source)';
}

/// A clipping group's identity (I-92): the base, what its alpha cuts, and
/// the base's strength and blend the group carries — a row switching its
/// clip on is a different picture, as one changing its blend is.
final class CompositeClipSignature extends CompositeNodeSignature {
  CompositeClipSignature({
    required this.base,
    required List<CompositeNodeSignature> scope,
    required this.opacity,
    required this.blendMode,
  }) : scope = List.unmodifiable(scope);

  final CompositeNodeSignature base;
  final List<CompositeNodeSignature> scope;
  final double opacity;
  final LayerBlendMode blendMode;

  @override
  List<CompositeNodeSignature> get children => [base, ...scope];

  @override
  CompositeNodeSignature get asItsPicture => CompositeClipSignature(
    base: base,
    scope: scope,
    opacity: 1,
    blendMode: blendMode,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CompositeClipSignature &&
          other.opacity == opacity &&
          other.blendMode == blendMode &&
          other.base == base &&
          listEquals(other.scope, scope);

  @override
  int get hashCode =>
      Object.hash(opacity, blendMode, base, Object.hashAll(scope));

  @override
  String toString() =>
      'CompositeClipSignature(opacity: $opacity, blendMode: $blendMode, '
      'base: $base, scope: $scope)';
}

/// A row shown through its matte, as its signature: the row, what its
/// matte's row draws there — a stroke on that is another picture — and what
/// of it cuts.
final class CompositeMatteSignature extends CompositeNodeSignature {
  CompositeMatteSignature({
    required this.node,
    required List<CompositeNodeSignature> matte,
    required this.by,
    required this.opacity,
    required this.blendMode,
  }) : matte = List.unmodifiable(matte);

  final CompositeNodeSignature node;
  final List<CompositeNodeSignature> matte;
  final MatteReading by;
  final double opacity;
  final LayerBlendMode blendMode;

  @override
  List<CompositeNodeSignature> get children => [node, ...matte];

  @override
  CompositeNodeSignature get asItsPicture => CompositeMatteSignature(
    node: node,
    matte: matte,
    by: by,
    opacity: 1,
    blendMode: blendMode,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CompositeMatteSignature &&
          other.opacity == opacity &&
          other.blendMode == blendMode &&
          other.by == by &&
          other.node == node &&
          listEquals(other.matte, matte);

  @override
  int get hashCode =>
      Object.hash(opacity, blendMode, by, node, Object.hashAll(matte));

  @override
  String toString() =>
      'CompositeMatteSignature(opacity: $opacity, blendMode: $blendMode, '
      'by: $by, node: $node, matte: $matte)';
}

/// A clip's base made opaque, as its signature: the base it paints again.
final class CompositeOpaqueSignature extends CompositeNodeSignature {
  const CompositeOpaqueSignature(this.of);

  final CompositeNodeSignature of;

  /// Empty, as [CompositeOpaque]'s: the base stands in the tree once.
  @override
  List<CompositeNodeSignature> get children => const [];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CompositeOpaqueSignature && other.of == of;

  @override
  int get hashCode => Object.hash(CompositeOpaqueSignature, of);

  @override
  String toString() => 'CompositeOpaqueSignature($of)';
}

/// A row's cel number as its signature (I-65): the letters, and the row
/// they are written on — whose signature says where it lies — so a renamed
/// drawing, a moved number and a row moved under it are other pictures.
final class CompositeCelNumberSignature extends CompositeNodeSignature {
  const CompositeCelNumberSignature({required this.on, required this.letters});

  final CompositeNodeSignature on;
  final CelNumberLetters letters;

  /// Empty, as [CompositeCelNumber]'s: the row stands in the tree once.
  @override
  List<CompositeNodeSignature> get children => const [];

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CompositeCelNumberSignature &&
          other.letters == letters &&
          other.on == on;

  @override
  int get hashCode => Object.hash(CompositeCelNumberSignature, on, letters);

  @override
  String toString() => 'CompositeCelNumberSignature($letters, on: $on)';
}

/// A node that reads rows' identity (🗣️I-132-Q16 a): the node, and each
/// row it reads as the nodes that draw it — a stroke on a blur map's row
/// is a different picture of the row it blurs.
final class CompositeReadsRowsSignature extends CompositeNodeSignature {
  CompositeReadsRowsSignature({
    required this.node,
    required Map<LayerId, List<CompositeNodeSignature>> rows,
  }) : rows = Map.unmodifiable({
         for (final MapEntry(key: row, value: drawn) in rows.entries)
           row: List<CompositeNodeSignature>.unmodifiable(drawn),
       });

  final CompositeNodeSignature node;
  final Map<LayerId, List<CompositeNodeSignature>> rows;

  /// As [CompositeReadsRows.children]: the rows read are rows of the frame.
  @override
  List<CompositeNodeSignature> get children => [
    node,
    for (final drawn in rows.values) ...drawn,
  ];

  @override
  CompositeNodeSignature get asItsPicture =>
      CompositeReadsRowsSignature(node: node.asItsPicture, rows: rows);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CompositeReadsRowsSignature &&
          other.node == node &&
          other.rows.length == rows.length &&
          rows.entries.every(
            (entry) => switch (other.rows[entry.key]) {
              final drawn? => listEquals(drawn, entry.value),
              null => false,
            },
          );

  @override
  int get hashCode => Object.hash(
    CompositeReadsRowsSignature,
    node,
    Object.hashAll([
      for (final MapEntry(key: row, value: drawn) in rows.entries)
        Object.hash(row, Object.hashAll(drawn)),
    ]),
  );

  @override
  String toString() => 'CompositeReadsRowsSignature($node, rows: $rows)';
}

/// Identity of a composited cut frame's pixels.
///
/// A cached composite is valid iff its stored signature equals the freshly
/// recomputed one — this self-validates against timeline exposure edits,
/// layer visibility/opacity/reorder, canvas resizes, brush edits (via
/// sourceRevision) and undo/redo without hooking every command. Held
/// exposures produce equal signatures, so composites deduplicate across
/// held frames. Camera data is deliberately absent: composites are
/// canvas-space and camera changes must not invalidate them.
class CutFrameCompositeSignature {
  CutFrameCompositeSignature({
    required this.canvasSize,
    required List<CompositeNodeSignature> nodes,
  }) : nodes = List.unmodifiable(nodes);

  /// The signature of [tree], each of its rows already reduced to what
  /// changes its pixels — 🚨ONE WALK FOR EVERY TREE THAT IS SIGNED: the
  /// plan's ([computeCutFrameCompositeSignature]) and the one a screen
  /// stacks (a frame's one picture, `framePictureKeyOf`). The two trees
  /// differ only in what a row is, so they differ only in the leaf each
  /// maps first ([mapCompositeLeaves], whose folds of a row that maps to
  /// nothing are the same for both); a folder, an adjustment and a blend
  /// over its backdrop are signed here once.
  CutFrameCompositeSignature.of(
    List<CompositeNode<CompositeRowSignature>> tree, {
    required CanvasSize canvasSize,
  }) : this(canvasSize: canvasSize, nodes: _nodeSignaturesOf(tree));

  final CanvasSize canvasSize;

  /// The composite TREE, bottom → top, matching
  /// [resolveCutFrameCompositeTree] order.
  final List<CompositeNodeSignature> nodes;

  /// Every painted layer under [nodes], depth-first bottom → top — for
  /// the readers that only need "which cels does this frame use".
  Iterable<CompositeLayerSignature> get layers sync* {
    for (final node in preorderNodes(nodes)) {
      // Still exhaustive: a new leaf kind fails to compile until it says
      // whether it yields a painted layer.
      switch (node) {
        case CompositeLeafSignature(row: final CompositeLayerSignature layer):
          yield layer;
        case CompositeLeafSignature(row: SeNameTagRowSignature()):
        case CompositeGroupSignature():
        case CompositePassingSignature():
        case CompositeAdjustmentSignature():
        case CompositeBackdropBlendSignature():
        case CompositeClipSignature():
        case CompositeMatteSignature():
        case CompositeOpaqueSignature():
        case CompositeCelNumberSignature():
        case CompositeReadsRowsSignature():
          break;
      }
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CutFrameCompositeSignature &&
          // Hashed once (below): two different pictures part here, before
          // any walk over the layer nodes.
          other.hashCode == hashCode &&
          other.canvasSize == canvasSize &&
          listEquals(other.nodes, nodes);

  /// Hashed once: a signature never changes, and the readiness bar looks
  /// the same held ones up on every signal.
  @override
  late final int hashCode = Object.hash(canvasSize, Object.hashAll(nodes));

  @override
  String toString() =>
      'CutFrameCompositeSignature(canvasSize: $canvasSize, nodes: $nodes)';
}

/// Computes the signature of the cut's picture at [frameIndex] from the
/// SAME shared visit the composite plan consumes
/// ([resolveCutFrameCompositeTree] — skip rules, exposure resolution,
/// fx-bypass view state, the attach-layer expansion AND the group buffers
/// agree by construction, so composites self-invalidate on any of those
/// changing).
CutFrameCompositeSignature computeCutFrameCompositeSignature({
  required Cut cut,
  required int frameIndex,
  required BrushFrameRevisionResolver revisionOf,
}) => signatureOfTree(
  filmTreeOf(cut, frameIndex),
  canvasSize: cut.canvasSize,
  revisionOf: revisionOf,
);

/// The signature of [tree] — a film's, or a picture's drawn apart from its
/// cut ([treeDrawnApart]).
CutFrameCompositeSignature signatureOfTree(
  List<CompositeNode<CutFrameCompositeRow>> tree, {
  required CanvasSize canvasSize,
  required BrushFrameRevisionResolver revisionOf,
}) => CutFrameCompositeSignature.of(
  mapCompositeLeaves(
    tree,
    (row) => switch (row) {
      // R28 #13: the folder bypass rides the ENTRIES (poses and opacity
      // resolve through it), so the signature self-invalidates on a
      // folder fx toggle exactly as it does on a layer's.
      // ⛔A LIVE ROW HAS NO SIGNATURE. The cache keys STORED pixels;
      // the live surface is not stored, and only the editing stack asks
      // the tree for one — so a signature built over a live row would be
      // a cache key for something about to change under it. If this route
      // ever starts passing one, the throw says so rather than banking a
      // composite that is already wrong.
      CutFrameCompositeLiveRow() => throw StateError(
        'The composite signature has no key for a live row.',
      ),
      // Nor for a ghost: the film has none, and only the editing canvas
      // lays one.
      CutFrameCompositeGhost() => throw StateError(
        'The composite signature has no key for an onion ghost.',
      ),
      final CutFrameCompositeEntry entry => CompositeLayerSignature(
        layerId: entry.layer.id,
        pictureId: entry.picture,
        opacity: entry.opacity,
        sourceRevision: revisionOf(entry.layer.id, entry.picture),
        blendMode: entry.blendMode,
        placement: entry.placement,
        effects: entry.effects,
      ),
    },
  ),
  canvasSize: canvasSize,
);

/// [CutFrameCompositeSignature.of]'s walk: [tree]'s nodes as the
/// signature's, a row's own signature at each leaf.
List<CompositeNodeSignature> _nodeSignaturesOf(
  List<CompositeNode<CompositeRowSignature>> tree,
) => [
  for (final node in tree)
    switch (node) {
      CompositeLeaf(:final payload) => CompositeLeafSignature(payload),
      CompositeGroup(
        :final children,
        :final opacity,
        :final blendMode,
        :final effects,
        :final tint,
        :final placement,
      ) =>
        CompositeGroupSignature(
          children: _nodeSignaturesOf(children),
          opacity: opacity,
          blendMode: blendMode,
          effects: effects,
          tint: tint,
          placement: placement,
        ),
      CompositePassing(:final members, :final opacity, :final without) =>
        CompositePassingSignature(
          members: _nodeSignaturesOf(members),
          opacity: opacity,
          without: without == null ? null : _nodeSignaturesOf(without),
        ),
      CompositeAdjustment(:final children, :final effects, :final mix) =>
        CompositeAdjustmentSignature(
          children: _nodeSignaturesOf(children),
          effects: effects,
          mix: mix,
        ),
      CompositeBackdropBlend(
        :final backdrop,
        :final source,
        :final blendMode,
      ) =>
        CompositeBackdropBlendSignature(
          backdrop: _nodeSignaturesOf(backdrop),
          source: _nodeSignaturesOf([source]).single,
          blendMode: blendMode,
        ),
      CompositeClip(
        :final base,
        :final scope,
        :final opacity,
        :final blendMode,
      ) =>
        CompositeClipSignature(
          base: _nodeSignaturesOf([base]).single,
          scope: _nodeSignaturesOf(scope),
          opacity: opacity,
          blendMode: blendMode,
        ),
      CompositeOpaque(:final of) => CompositeOpaqueSignature(
        _nodeSignaturesOf([of]).single,
      ),
      CompositeMatte(
        node: final row,
        :final matte,
        :final by,
        :final opacity,
        :final blendMode,
      ) =>
        CompositeMatteSignature(
          node: _nodeSignaturesOf([row]).single,
          matte: _nodeSignaturesOf(matte),
          by: by,
          opacity: opacity,
          blendMode: blendMode,
        ),
      CompositeCelNumber(:final on, :final letters) =>
        CompositeCelNumberSignature(
          on: _nodeSignaturesOf([on]).single,
          letters: letters,
        ),
      CompositeReadsRows(node: final reader, :final rows) =>
        CompositeReadsRowsSignature(
          node: _nodeSignaturesOf([reader]).single,
          rows: {
            for (final MapEntry(key: row, value: drawn) in rows.entries)
              row: _nodeSignaturesOf(drawn),
          },
        ),
    },
];
