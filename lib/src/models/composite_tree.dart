import '../core/frozen_collections.dart';
import '../core/tree_nodes.dart';
import 'cel_number_letters.dart';
import 'guide_transform.dart';
import 'layer_blend_mode.dart';
import 'layer_effect.dart';
import 'layer_id.dart';
import 'track_matte.dart';

/// One node of a composite TREE, bottom → top: something that PAINTS
/// (whatever [L] is on this route), a FOLDER's group buffer, an
/// ADJUSTMENT row's scope, or a row composed over its BACKDROP.
///
/// ⛔THE STRUCTURE IS THE SAME ON EVERY ROUTE; ONLY THE PAINTED THING
/// DIFFERS. The plan resolves entries, then surfaces; the editing canvas
/// resolves stack requests, then paint records. Those are four payloads,
/// not four trees: when each route restated Group and Adjustment for
/// itself, a new structural node kind had to be added four times and the
/// fold below had to be written four times to match. With one structural
/// set, a new kind is added once and every switch over
/// [CompositeNode] fails to compile until it answers.
sealed class CompositeNode<L> implements TreeNode<CompositeNode<L>> {
  const CompositeNode();
}

/// The thing that paints: [payload] is this route's answer to "what draws
/// here" — an entry, a surface, an image request, a paint record.
final class CompositeLeaf<L> extends CompositeNode<L> {
  const CompositeLeaf(this.payload);

  final L payload;

  @override
  List<CompositeNode<L>> get children => const [];
}

/// A FOLDER's GROUP BUFFER (R27 #29, 유저 확정: "그룹 한번합쳐서 한번
/// 블렌드"). [children] compose into one buffer, and only then does the
/// folder's [opacity] and [blendMode] apply — once, to that buffer. So
/// overlapping members inside a multiply folder read as one picture
/// instead of darkening where they cross.
///
/// Only a folder that is a picture of its own becomes one of these
/// ([folderIsolates]); a plain pass-through folder leaves no node at all and
/// its members sit directly in the parent's list, and one at less than its
/// whole strength is mixed ([CompositePassing]).
final class CompositeGroup<L> extends CompositeNode<L> {
  const CompositeGroup({
    required this.children,
    required this.opacity,
    required this.blendMode,
    this.effects = const [],
    this.tint,
    this.placement,
  });

  /// Bottom → top; may hold nested groups.
  @override
  final List<CompositeNode<L>> children;

  /// The FOLDER's effective opacity (static × animated sample).
  final double opacity;

  /// The FOLDER's blend against everything below the group.
  final LayerBlendMode blendMode;

  /// The FOLDER's effect chain sampled at this frame (R6), applied ONCE to
  /// the composed buffer — which is the whole reason effects force a folder
  /// to buffer ([folderIsolates]): a blur over the group is not
  /// the same picture as a blur over each member.
  final List<ResolvedLayerEffect> effects;

  /// An onion ghost's tint over the finished picture, after [effects] — a
  /// numbered row's ghost, its letters and the links after its number one
  /// picture under it, as a ghost row's own tint is taken last
  /// (`celNumberedRow`, `onionTintColorMatrix`). Null for every other
  /// group.
  final int? tint;

  /// Where a ROW's picture made of several lies, a cel's of its layers
  /// (`CelLaid`): [children] each lie there, and are one picture in the
  /// cel's own space first, where the chain spreads — as a row's of one
  /// picture does.
  /// Null for a folder: its members lie on the canvas each by its own pose,
  /// and its chain spreads in the canvas's pixels.
  final GuideTransform? placement;

  /// This one of [children] as they are now, at [opacity] in [blendMode].
  CompositeGroup<L> over(
    List<CompositeNode<L>> children, {
    double? opacity,
    LayerBlendMode? blendMode,
  }) => CompositeGroup<L>(
    children: children,
    opacity: opacity ?? this.opacity,
    blendMode: blendMode ?? this.blendMode,
    effects: effects,
    tint: tint,
    placement: placement,
  );
}

/// A PASS-THROUGH FOLDER AT LESS THAN ITS WHOLE STRENGTH: [members] laid
/// over what lies below the folder, each by its own blend, as if there were
/// no folder — and that MIXED at [opacity] with what lay there before, as an
/// adjustment is with its scope ([CompositeAdjustment.mix]).
///
/// 📐PDF 32000-1 11.4's non-isolated group in Normal, Photoshop's and Clip
/// Studio's pass-through. 🔬Clip Studio's own (검증/서피스, 2026-12-31): a
/// blue in multiply over a grey of 180 in such a folder at 100, 85 and 50 is
/// 42, 62 and 111, by this 42, 63 and 111. ↩️It was one picture first, laid
/// in normal ([CompositeGroup]): 42, 78 and 120, the blue as if nothing lay
/// below it, so at 99 of 100 the colour jumped.
///
/// Whatever passes several pictures through is this ([passedThrough]): a
/// folder of rows, a cel's folder, a cel, and a row whose cel has layers.
final class CompositePassing<L> extends CompositeNode<L> {
  const CompositePassing({
    required this.members,
    required this.opacity,
    this.without,
  });

  /// Bottom → top, over what the list this stands in holds before it — or,
  /// where [without] is named, that among them already.
  final List<CompositeNode<L>> members;

  /// The folder's strength, 0…1.
  final double opacity;

  /// What lies below the folder in its scope, where [members] hold that
  /// too: an adjustment among them takes all below it, and a folder that
  /// passes its members through does not stop it. This then stands for the
  /// whole scope, as an adjustment does: at the bottom of its list. Null
  /// everywhere else.
  final List<CompositeNode<L>>? without;

  /// ⛔Not [without]: [members] hold what it lays, so a walk over every row
  /// ([preorderNodes]) meets each once.
  @override
  List<CompositeNode<L>> get children => members;
}

/// THE PASSING LAW: [laid] as what holds them passes them through at
/// [opacity] — themselves at its whole strength, one node that mixes them
/// with what lies below at any less ([CompositePassing]).
List<CompositeNode<L>> passedThrough<L>(
  List<CompositeNode<L>> laid,
  double opacity,
) => laid.isEmpty || opacity >= 1
    ? laid
    : [CompositePassing<L>(members: frozenList(laid), opacity: opacity)];

/// An ADJUSTMENT layer's SCOPE (R6b): everything composited below the row,
/// composed into one buffer so the row's [effects] can filter it as the
/// single picture it is.
///
/// The scope is decided by the folder rules Photoshop and CSP already
/// taught the stack (§6-z3): the walk collects every sibling below the
/// adjustment, keeps going OUT through pass-through folders (통과 — the
/// adjustment leaks past them, filtering what lies below the folder too, at
/// the folder's own strength: [CompositePassing.without]) and stops at the
/// first ISOLATING one, whose buffer is a picture of its own that nothing
/// inside it can reach past.
///
/// [mix] is the row's opacity, and it means MIX, not fade: 0.5 is a
/// half-strength grade, never a half-transparent stack. See
/// the engine's adjustment (composite_tree_plan.dart) for how it lays that.
final class CompositeAdjustment<L> extends CompositeNode<L> {
  const CompositeAdjustment({
    required this.children,
    required this.effects,
    required this.mix,
  });

  /// Everything in scope, bottom → top; may hold nested groups.
  @override
  final List<CompositeNode<L>> children;

  /// The row's chain sampled at this frame — never empty (an adjustment
  /// that resolves to nothing leaves no node at all).
  final List<ResolvedLayerEffect> effects;

  /// The effect MIX, 0…1 (the row's static opacity).
  final double mix;
}

/// A row in an advanced blend — multiply, linear burn, hue … every mode but
/// normal ([LayerBlendMode.needsItsBackdrop]) — with its [backdrop]:
/// everything composited below it in its scope, as one picture, which
/// [source] is composed over by the blend's own formula.
///
/// 🗣️brush-fidelity-Q4 (유저 2026-10-17 「레이어까지 같이」): a layer takes
/// every mode the brush does, and the ones the GPU had no blend for got a
/// road of their own; Q4 of a-blurred-folder-cut-by-the-view-moves-on-vulkan
/// (유저 2026-10-22) sent the GPU's own down it too. A GPU blend reads
/// whatever its render target holds below it as it draws; a shader cannot
/// read its target, so the tree hands it the backdrop as a picture instead
/// ([composeOverTheirBackdrops]).
///
/// [source] is the row itself — a leaf or a buffering folder — painting
/// NORMAL: its opacity and effects stay on it, and [blendMode] applies
/// once, between the two pictures.
final class CompositeBackdropBlend<L> extends CompositeNode<L> {
  const CompositeBackdropBlend({
    required this.backdrop,
    required this.source,
    required this.blendMode,
  });

  /// Everything below the row in its scope, bottom → top — empty when the
  /// row is the lowest thing there.
  final List<CompositeNode<L>> backdrop;

  /// The row itself, painting normal.
  final CompositeNode<L> source;

  /// The row's blend — an advanced one ([LayerBlendMode.needsItsBackdrop]).
  final LayerBlendMode blendMode;

  /// Bottom → top: the backdrop, then the row over it.
  @override
  List<CompositeNode<L>> get children => [...backdrop, source];
}

/// A CLIPPING GROUP (I-92 — Photoshop's clipping mask, Clip Studio's
/// 「下のレイヤーでクリッピング」): the rows that clip to the layer below,
/// and the row they clip to, the [base].
///
/// 🗣️유저 2026-10-24: I-92-Q1 a (clipping), Q2 a (a run of clipped rows
/// all clip to the first row under them that does not), Q3 a (a folder
/// clips, and is clipped to, as a row does).
///
/// ONE picture: [base], and [scope] laid over it by the base's alpha
/// (`srcATop` — what lands where the base is not, is not there). The
/// group's [opacity] and [blendMode] are the BASE's, and apply once, to
/// that picture — Photoshop: the clipped layers assume the base's opacity
/// and blend.
final class CompositeClip<L> extends CompositeNode<L> {
  const CompositeClip({
    required this.base,
    required this.scope,
    required this.opacity,
    required this.blendMode,
  });

  /// The row clipped to, painting normal at full strength — its strength
  /// and blend are the group's.
  final CompositeNode<L> base;

  /// What the base's alpha cuts, bottom → top: the rows clipped to it, over
  /// the base made opaque ([CompositeOpaque]) where one of them blends in
  /// other than normal — a multiply reads the base it multiplies.
  final List<CompositeNode<L>> scope;

  /// The BASE's strength.
  final double opacity;

  /// The BASE's blend against everything below the group.
  final LayerBlendMode blendMode;

  @override
  List<CompositeNode<L>> get children => [base, ...scope];
}

/// A row — or a folder's buffer — SHOWN THROUGH ANOTHER ROW'S PICTURE, its
/// track matte ([TrackMatte]): [node], its alpha thinned at every pixel to
/// what [matte] leaves there ([by]), whole where [matte] is whole.
///
/// ONE picture: the [opacity] and [blendMode] are the ROW's, and apply once,
/// to that picture — so it stands where the row stood: alone, as a clip's
/// base ([CompositeClip]) or clipped to one, over its backdrop
/// ([CompositeBackdropBlend]).
///
/// ⛔On the composite and not in the row's chain, where a chain reads a row
/// (a blur map, [CompositeReadsRows]): a chain runs in the row's own space,
/// before its pose, so the matte would be carried back through the pose to
/// be read there and the cut edge through it once more with the row —
/// blurred twice, at a pass of its own. Here both lie where they are shown.
final class CompositeMatte<L> extends CompositeNode<L> {
  const CompositeMatte({
    required this.node,
    required this.matte,
    required this.by,
    required this.opacity,
    required this.blendMode,
  });

  /// The row cut, painting normal at full strength — its strength and blend
  /// are this node's.
  final CompositeNode<L> node;

  /// What the matte's row draws, bottom → top, as it is read: where it
  /// lies, its eye not asked, naming no row of its own. Empty where it
  /// draws nothing at this frame: a picture with nothing on it.
  final List<CompositeNode<L>> matte;

  /// What of [matte]'s picture cuts.
  final MatteReading by;

  /// The ROW's strength.
  final double opacity;

  /// The ROW's blend against everything below it.
  final LayerBlendMode blendMode;

  /// This one over [node] as it is now, at [opacity] in [blendMode].
  CompositeMatte<L> over(
    CompositeNode<L> node, {
    double? opacity,
    LayerBlendMode? blendMode,
  }) => CompositeMatte<L>(
    node: node,
    matte: matte,
    by: by,
    opacity: opacity ?? this.opacity,
    blendMode: blendMode ?? this.blendMode,
  );

  @override
  List<CompositeNode<L>> get children => [node, ...matte];
}

/// [of] with its alpha made 1 — a clip's base as the rows clipped to it
/// blend with it ([CompositeClip]). Where the base is half there, a row
/// over it composes with the base's whole colour, and the base's alpha
/// then cuts the two once: the clipping group's soft edge comes out as
/// Photoshop's `srcATop` does, never thinned twice.
final class CompositeOpaque<L> extends CompositeNode<L> {
  const CompositeOpaque(this.of);

  /// The clip's base — ⚠️THE SAME NODE as [CompositeClip.base], not a copy:
  /// a route that keeps one picture per row (the camera's) finds the base's
  /// here. The folds keep it so ([mapCompositeLeaves],
  /// [composeOverTheirBackdrops]).
  final CompositeNode<L> of;

  /// ⛔EMPTY: [of] already stands in the tree, as its clip's base — this
  /// paints it a second time, it is not a second place of it. A walk over
  /// every row ([preorderNodes]) meets the base once.
  @override
  List<CompositeNode<L>> get children => const [];
}

/// A row's CEL NUMBER (I-65): [letters] written over the row's picture, where
/// [on] — the row's own leaf, laid just before it, in their group where the
/// two are one picture — lies, so they move
/// with it. It paints nothing of [on]'s: the row's picture is that leaf's
/// (`celNumberedRow` makes the two).
final class CompositeCelNumber<L> extends CompositeNode<L> {
  const CompositeCelNumber({required this.on, required this.letters});

  /// The row the letters are written on — ⚠️THE SAME NODE as the leaf that
  /// paints it, as [CompositeOpaque.of] is its base: a route asks the row's
  /// payload where it lies. The folds keep it so ([mapCompositeLeaves]);
  /// where the row has no picture it is the row standing bare, in no other
  /// place in the tree (F-481).
  final CompositeLeaf<L> on;

  final CelNumberLetters letters;

  /// ⛔EMPTY: [on] stands in the tree as its own leaf, or nowhere.
  @override
  List<CompositeNode<L>> get children => const [];
}

/// [node], whose chain reads other rows' pictures — a camera lens blur's
/// blur map ([ResolvedLayerEffect.layers], 🗣️I-132-Q16 a): [rows] holds
/// each row of the cut its effects name, as the nodes that draw it.
///
/// A row is read as it shows by itself — 🗣️I-132-Q21 a where it lies,
/// 🗣️I-132-Q23 a with its eye not asked and 🗣️I-132-Q24 b at its own
/// strength — and 🗣️I-132-Q22 a reads no row of its own: what [rows] draw
/// holds no node of this kind. A row the effects name that [rows] does not
/// hold is no row of the cut, and reads as none.
///
/// Its [children] are [node] and every node [rows] draw: a walk over the
/// rows it paints ([preorderNodes]) meets them — what is drawn on, what is
/// read in and what is signed of a node that reads a row is that row too.
final class CompositeReadsRows<L> extends CompositeNode<L> {
  const CompositeReadsRows({required this.node, required this.rows});

  /// The node — a row, a folder's buffer or an adjustment's scope — whose
  /// chain reads [rows].
  final CompositeNode<L> node;

  /// Row id → the nodes that draw it, bottom → top; empty where it draws
  /// nothing at this frame, which reads as a picture with nothing on it.
  final Map<LayerId, List<CompositeNode<L>>> rows;

  @override
  List<CompositeNode<L>> get children => [
    node,
    for (final drawn in rows.values) ...drawn,
  ];
}

/// THE CLIP LAW (I-92): [clipped] joined to the clipping group [standing]
/// is the base of, or that [standing] — a row, or a folder's buffer —
/// becomes the base of ([CompositeClip]).
///
/// [blendOf] asks a route's own row its blend; [asClipBase] for the same
/// row painting normal at full strength, with the strength and blend it
/// hands the group.
CompositeNode<L> clippedOnto<L>(
  CompositeNode<L> standing,
  CompositeNode<L> clipped, {
  required LayerBlendMode Function(L payload) blendOf,
  required ({L base, double opacity, LayerBlendMode blendMode}) Function(
    L payload,
  )
  asClipBase,
}) {
  // A row that blends with the base in other than normal reads the base's
  // whole colour ([CompositeOpaque]); in normal alone, the base's alpha
  // laid over it once is the same picture, and costs no second paint.
  final readsTheBase =
      switch (clipped) {
        CompositeLeaf<L>(:final payload) => blendOf(payload),
        CompositeGroup<L>(:final blendMode) ||
        CompositeMatte<L>(:final blendMode) => blendMode,
        CompositePassing<L>() ||
        CompositeAdjustment<L>() ||
        CompositeBackdropBlend<L>() ||
        CompositeClip<L>() ||
        CompositeOpaque<L>() ||
        CompositeCelNumber<L>() ||
        CompositeReadsRows<L>() => throw StateError(
          'only a row or a folder clips to the layer below, not $clipped',
        ),
      } !=
      LayerBlendMode.normal;
  if (standing case CompositeClip<L>(
    :final base,
    :final scope,
    :final opacity,
    :final blendMode,
  )) {
    return CompositeClip<L>(
      base: base,
      scope: frozenList([
        if (readsTheBase && scope.first is! CompositeOpaque<L>)
          CompositeOpaque<L>(base),
        ...scope,
        clipped,
      ]),
      opacity: opacity,
      blendMode: blendMode,
    );
  }
  final (:base, :opacity, :blendMode) = _asBase(
    standing,
    asClipBase: asClipBase,
  );
  return CompositeClip<L>(
    base: base,
    scope: frozenList([
      if (readsTheBase) CompositeOpaque<L>(base),
      clipped,
    ]),
    opacity: opacity,
    blendMode: blendMode,
  );
}

/// THE MATTE'S HALF of the same law: [row] — a row, or a folder's buffer —
/// shown through [matte] ([CompositeMatte]), its strength and blend handed
/// to the picture the two make.
CompositeNode<L> mattedBy<L>(
  CompositeNode<L> row, {
  required List<CompositeNode<L>> matte,
  required MatteReading by,
  required ({L base, double opacity, LayerBlendMode blendMode}) Function(
    L payload,
  )
  asClipBase,
}) {
  final (:base, :opacity, :blendMode) = _asBase(row, asClipBase: asClipBase);
  return CompositeMatte<L>(
    node: base,
    matte: frozenList(matte),
    by: by,
    opacity: opacity,
    blendMode: blendMode,
  );
}

/// [standing] painting normal at full strength, with the strength and the
/// blend it hands the picture it is the base of ([CompositeClip],
/// [CompositeMatte]).
({CompositeNode<L> base, double opacity, LayerBlendMode blendMode})
_asBase<L>(
  CompositeNode<L> standing, {
  required ({L base, double opacity, LayerBlendMode blendMode}) Function(
    L payload,
  )
  asClipBase,
}) => switch (standing) {
  CompositeLeaf<L>(:final payload) => switch (asClipBase(payload)) {
    (:final base, :final opacity, :final blendMode) => (
      base: CompositeLeaf<L>(base),
      opacity: opacity,
      blendMode: blendMode,
    ),
  },
  CompositeGroup<L>(:final children, :final opacity, :final blendMode) => (
    base: standing.over(
      children,
      opacity: 1,
      blendMode: LayerBlendMode.normal,
    ),
    opacity: opacity,
    blendMode: blendMode,
  ),
  CompositeMatte<L>(:final node, :final opacity, :final blendMode) => (
    base: standing.over(
      node,
      opacity: 1,
      blendMode: LayerBlendMode.normal,
    ),
    opacity: opacity,
    blendMode: blendMode,
  ),
  CompositePassing<L>() ||
  CompositeAdjustment<L>() ||
  CompositeBackdropBlend<L>() ||
  CompositeClip<L>() ||
  CompositeOpaque<L>() ||
  CompositeCelNumber<L>() ||
  CompositeReadsRows<L>() => throw StateError(
    'only a row or a folder cuts or is cut, not $standing',
  ),
};

/// THE BACKDROP LAW: [nodes] with every row in an advanced blend
/// ([LayerBlendMode.needsItsBackdrop]) composed over everything below it in
/// its scope ([CompositeBackdropBlend]), at every depth.
///
/// ★A LIST IS A SCOPE — the one an adjustment row reads
/// ([CompositeAdjustment]): a pass-through folder leaves no node, so its
/// members already stand among what lies below the folder, and an
/// isolating folder's members are a list of their own that nothing inside
/// reaches past. So "below it in its scope" is "before it in its list" —
/// and before that, for a member of a folder that is mixed, what that lies
/// over, which its members are laid on ([CompositePassing]).
///
/// [blendOf] and [paintedNormal] ask a route's own row its blend and for
/// the same row painting normal — what a [CompositeBackdropBlend]'s source
/// is.
List<CompositeNode<L>> composeOverTheirBackdrops<L>(
  List<CompositeNode<L>> nodes, {
  required LayerBlendMode Function(L payload) blendOf,
  required L Function(L payload) paintedNormal,
}) => _composeOverTheirBackdrops<L>(
  nodes,
  blendOf: blendOf,
  paintedNormal: paintedNormal,
  bases: Map.identity(),
);

/// [composeOverTheirBackdrops], with [bases] the clip bases composed so far
/// — each source base to what it became, for its [CompositeOpaque].
List<CompositeNode<L>> _composeOverTheirBackdrops<L>(
  List<CompositeNode<L>> nodes, {
  required LayerBlendMode Function(L payload) blendOf,
  required L Function(L payload) paintedNormal,
  required Map<CompositeNode<L>, CompositeNode<L>> bases,
}) {
  List<CompositeNode<L>> scopeOf(List<CompositeNode<L>> list) =>
      _composeOverTheirBackdrops(
        list,
        blendOf: blendOf,
        paintedNormal: paintedNormal,
        bases: bases,
      );
  final out = <CompositeNode<L>>[];
  for (final node in nodes) {
    final (CompositeNode<L> composed, LayerBlendMode? blend) = switch (node) {
      CompositeLeaf<L>(:final payload) => (node, blendOf(payload)),
      CompositeGroup<L>(:final children, :final blendMode) => (
        node.over(frozenList(scopeOf(children))),
        blendMode,
      ),
      CompositePassing<L>(:final members, :final opacity, :final without) => (
        CompositePassing<L>(
          members: frozenList(scopeOf(members)),
          opacity: opacity,
          without: switch (without) {
            final below? => frozenList(scopeOf(below)),
            null => null,
          },
        ),
        null,
      ),
      CompositeAdjustment<L>(:final children, :final effects, :final mix) => (
        CompositeAdjustment<L>(
          children: frozenList(scopeOf(children)),
          effects: effects,
          mix: mix,
        ),
        null,
      ),
      CompositeBackdropBlend<L>() => (node, null),
      // ★The scope is a list like any other: a clipped row in an advanced
      // blend composes over the opaque base and the rows clipped under it.
      CompositeClip<L>(
        :final base,
        :final scope,
        :final opacity,
        :final blendMode,
      ) =>
        (
          CompositeClip<L>(
            base: bases[base] = scopeOf([base]).single,
            scope: frozenList(scopeOf(scope)),
            opacity: opacity,
            blendMode: blendMode,
          ),
          blendMode,
        ),
      CompositeOpaque<L>(:final of) => (
        CompositeOpaque<L>(bases[of] ?? scopeOf([of]).single),
        null,
      ),
      // ⛔The matte's rows as they stand: each is read on nothing, in no
      // blend.
      CompositeMatte<L>(node: final row, :final blendMode) => (
        node.over(scopeOf([row]).single),
        blendMode,
      ),
      // ⛔As it stands: its row is a leaf painting normal (`celNumberedRow`
      // gives any other blend to their group), which this fold hands on as
      // the very node it was — the one [CompositeCelNumber.on] names.
      CompositeCelNumber<L>() => (node, null),
      // ⛔Rows are read once every other law has laid the tree
      // (`resolveCutFrameCompositeTree`): a blend never meets one.
      CompositeReadsRows<L>() => throw StateError(
        'the rows a chain reads are laid after its blend, not before: $node',
      ),
    };
    if (blend == null || !blend.needsItsBackdrop) {
      out.add(composed);
      continue;
    }
    final source = switch (composed) {
      CompositeLeaf<L>(:final payload) => CompositeLeaf<L>(
        paintedNormal(payload),
      ),
      CompositeGroup<L>(:final children) => composed.over(
        children,
        blendMode: LayerBlendMode.normal,
      ),
      CompositeClip<L>(:final base, :final scope, :final opacity) =>
        CompositeClip<L>(
          base: base,
          scope: scope,
          opacity: opacity,
          blendMode: LayerBlendMode.normal,
        ),
      CompositeMatte<L>(node: final row) => composed.over(
        row,
        blendMode: LayerBlendMode.normal,
      ),
      _ => composed,
    };
    final below = frozenList<CompositeNode<L>>(out);
    out
      ..clear()
      ..add(
        CompositeBackdropBlend<L>(
          backdrop: below,
          source: source,
          blendMode: blend,
        ),
      );
  }
  return out;
}

/// THE UNDERLAY LAW: [nodes] laid on [underlay] — what a route lays under
/// its rows at the root: the editing canvas's paper, the camera's ground and
/// paper — as the bottom row of their scope.
///
/// 🚨IT GOES IN ONCE, WHERE THE ROWS READ IT. A GPU blend at the root reads
/// the underlay off the target it draws on; a [CompositeBackdropBlend] at
/// the bottom of the list reads its backdrop instead, so the underlay goes
/// to the bottom of that backdrop, at every depth a blend sits at the
/// bottom, and nowhere else. Laid under the list too, it would lie twice:
/// the blend's picture already holds it, and that picture over a second
/// copy doubles every pixel of its edge that is not opaque.
///
/// A blend only ever sits at the bottom of its list
/// ([composeOverTheirBackdrops] gathers everything below it into it), so
/// the bottom is the only place this looks. So does a folder that is mixed
/// with what it stands for ([CompositePassing.without]), whose two pictures
/// both lie on it.
List<CompositeNode<L>> onUnderlay<L>(
  List<CompositeNode<L>> nodes,
  L underlay,
) => switch (nodes.firstOrNull) {
  CompositeBackdropBlend<L>(
    :final backdrop,
    :final source,
    :final blendMode,
  ) =>
    [
      CompositeBackdropBlend<L>(
        backdrop: frozenList(onUnderlay(backdrop, underlay)),
        source: source,
        blendMode: blendMode,
      ),
      ...nodes.skip(1),
    ],
  CompositePassing<L>(
    :final members,
    :final opacity,
    without: final below?,
  ) =>
    [
      CompositePassing<L>(
        members: frozenList(onUnderlay(members, underlay)),
        opacity: opacity,
        without: frozenList(onUnderlay(below, underlay)),
      ),
      ...nodes.skip(1),
    ],
  _ => [CompositeLeaf<L>(underlay), ...nodes],
};

/// [nodes] with each node whose own chain reads rows — a row's
/// ([effectsOf]), a folder's or an adjustment's — standing in a
/// [CompositeReadsRows] with each row its chain names as [drawnOf] draws
/// it: asked with the row whose chain reads it, null for a folder's or an
/// adjustment's, and answering null for no row there, which reads as none.
///
/// Laid once every other law has laid the tree: the node that reads stands
/// where it stood — in its clip, over its backdrop — and what points back
/// at it ([CompositeOpaque.of]) points at it still. A cel number's row
/// ([CompositeCelNumber.on]) stays the leaf: the letters lie where it does.
///
/// A node that reads nothing, and all of whose parts come back as they
/// were, comes back itself: a tree no chain of which reads a row is the
/// tree it was handed. 🔬Laid afresh node by node, every frame of a cut a
/// ruler's bar finds its spans in copied its whole tree after each edit —
/// the copies about a quarter of laying the trees, on the Surface (F-620,
/// S5_BA cut 352 · 68 rows, a cel number's size changed 40 times).
List<CompositeNode<L>> withTheRowsTheyRead<L>(
  List<CompositeNode<L>> nodes, {
  required List<ResolvedLayerEffect> Function(L row) effectsOf,
  required List<CompositeNode<L>>? Function(LayerId row, L? by) drawnOf,
}) {
  final laid = Map<CompositeNode<L>, CompositeNode<L>>.identity();
  CompositeNode<L> reading(
    CompositeNode<L> node,
    List<ResolvedLayerEffect> effects,
    L? by,
  ) {
    final named = {
      for (final effect in effects) ...effect.layers.values.nonNulls,
    };
    final rows = <LayerId, List<CompositeNode<L>>>{
      for (final row in named)
        if (drawnOf(row, by) case final drawn?) row: frozenList(drawn),
    };
    return rows.isEmpty
        ? node
        : CompositeReadsRows<L>(node: node, rows: frozenMap(rows));
  }

  late final CompositeNode<L> Function(CompositeNode<L> node) lay;

  // [nodes] laid, given back themselves where each comes back so.
  List<CompositeNode<L>> layEach(List<CompositeNode<L>> nodes) {
    List<CompositeNode<L>>? changed;
    for (var at = 0; at < nodes.length; at += 1) {
      final node = nodes[at];
      final laidNode = lay(node);
      if (changed == null && !identical(laidNode, node)) {
        changed = [...nodes.take(at)];
      }
      changed?.add(laidNode);
    }
    return changed == null ? nodes : frozenList(changed);
  }

  lay = (node) => laid[node] ??= switch (node) {
    CompositeLeaf<L>(:final payload) => reading(
      node,
      effectsOf(payload),
      payload,
    ),
    CompositeGroup<L>(:final children, :final effects) => reading(
        switch (layEach(children)) {
          final same when identical(same, children) => node,
          final laidChildren => node.over(laidChildren),
        },
        effects,
        null,
      ),
    CompositePassing<L>(:final members, :final opacity, :final without) =>
      switch ((layEach(members), without == null ? null : layEach(without))) {
        (final held, final below)
            when identical(held, members) && identical(below, without) =>
          node,
        (final held, final below) => CompositePassing<L>(
          members: held,
          opacity: opacity,
          without: below,
        ),
      },
    CompositeAdjustment<L>(:final children, :final effects, :final mix) =>
      reading(
        switch (layEach(children)) {
          final same when identical(same, children) => node,
          final laidChildren => CompositeAdjustment<L>(
            children: laidChildren,
            effects: effects,
            mix: mix,
          ),
        },
        effects,
        null,
      ),
    CompositeBackdropBlend<L>(:final backdrop, :final source, :final blendMode) =>
      switch ((layEach(backdrop), lay(source))) {
        (final under, final over)
            when identical(under, backdrop) && identical(over, source) =>
          node,
        (final under, final over) => CompositeBackdropBlend<L>(
          backdrop: under,
          source: over,
          blendMode: blendMode,
        ),
      },
    CompositeClip<L>(:final base, :final scope, :final opacity, :final blendMode) =>
      switch ((lay(base), layEach(scope))) {
        (final laidBase, final laidScope)
            when identical(laidBase, base) && identical(laidScope, scope) =>
          node,
        (final laidBase, final laidScope) => CompositeClip<L>(
          base: laidBase,
          scope: laidScope,
          opacity: opacity,
          blendMode: blendMode,
        ),
      },
    CompositeOpaque<L>(:final of) => switch (lay(of)) {
      final same when identical(same, of) => node,
      final laidOf => CompositeOpaque<L>(laidOf),
    },
    // ⛔What its matte draws reads no row (one level).
    CompositeMatte<L>(node: final row) => switch (lay(row)) {
      final same when identical(same, row) => node,
      final laidRow => node.over(laidRow),
    },
    // Already laid: what it reads is beside it.
    CompositeCelNumber<L>() || CompositeReadsRows<L>() => node,
  };
  return frozenList(layEach(nodes));
}

/// THE FOLD: [nodes] with every leaf run through [map], keeping the
/// structure around them.
///
/// A leaf that maps to null DROPS, and a group or adjustment that mapping
/// left empty drops with it — an empty buffer is a wasted `saveLayer`. A
/// clip whose base maps to nothing drops whole: what clips to nothing is
/// nowhere ([CompositeClip]).
///
/// ⛔EQUIVALENT ON THE EDITING ROUTE TODAY — the shared tree already drops
/// a folder whose members are all skipped, so an empty list never reaches
/// there, and mutating it away left the suite green (2026-09-05). Kept as
/// the statement of what a group node MEANS: a buffer around nothing is a
/// `saveLayer` for nothing. On the surface and paint routes it is load
/// bearing: a cel with no artwork and an image the cache has not decoded
/// yet both drop here.
///
/// 🚨A ROW A CEL NUMBER IS WRITTEN ON STANDS though it maps to null: the
/// number draws a picture of its own, and a block exposed with nothing
/// drawn on it is there all the same (F-481, 유저 2026-10-26 「빈블록이라도
/// 존재하면 보이도록 고정 … 이 규칙을 공용화해서 다른곳에서도 적용할예정」).
/// [bare] is the row as it stands with nothing drawn — the letters are
/// written on that, and it stands for the row there alone
/// ([CompositeCelNumber.on]), as nothing of it paints. A route whose [map]
/// drops no row that is there leaves [bare] out; where it answers null,
/// the letters go with the row.
///
/// [chains] is what a folder's or an adjustment's chain becomes on this
/// route, as [map] says what a row's does — its plugins bound to their runs
/// (🗣️I-132-Q34 a 「어디에 걸어도 돌고」); each as it stands where null.
///
/// [told] is told each node that stands and what it became: a route that
/// keeps what a node shows by what it was (the engine's holds of chains)
/// finds it there.
///
/// Perf: one pass per node per frame — tens of nodes, never per pixel.
List<CompositeNode<M>> mapCompositeLeaves<L, M>(
  List<CompositeNode<L>> nodes,
  M? Function(L payload) map, {
  M? Function(L payload)? bare,
  List<ResolvedLayerEffect> Function(List<ResolvedLayerEffect> chain)? chains,
  void Function(CompositeNode<L> node, CompositeNode<M> mapped)? told,
}) => _Fold<L, M>(
  map,
  bare: bare,
  chains: chains ?? _asItStands,
  told: told ?? _untold,
).fold(nodes);

List<ResolvedLayerEffect> _asItStands(List<ResolvedLayerEffect> chain) =>
    chain;

void _untold(Object node, Object mapped) {}

/// [mapCompositeLeaves] over one tree, with [_kept] the nodes a later node
/// points back at — a clip's base ([CompositeOpaque.of]), a row a cel number
/// is written on ([CompositeCelNumber.on]) — each to what it became, null
/// where it dropped.
class _Fold<L, M> {
  _Fold(
    this.map, {
    required this.bare,
    required this.chains,
    required this.told,
  });

  final M? Function(L payload) map;
  final M? Function(L payload)? bare;
  final List<ResolvedLayerEffect> Function(List<ResolvedLayerEffect>) chains;
  final void Function(CompositeNode<L> node, CompositeNode<M> mapped) told;
  final Map<CompositeNode<L>, CompositeNode<M>?> _kept = Map.identity();

  CompositeLeaf<M>? _bareOf(CompositeLeaf<L> row) =>
      switch (bare?.call(row.payload)) {
        final payload? => CompositeLeaf<M>(payload),
        null => null,
      };

  CompositeNode<M>? _keptOf(CompositeNode<L> node) =>
      _kept.containsKey(node) ? _kept[node] : fold([node]).singleOrNull;

  List<CompositeNode<M>> fold(List<CompositeNode<L>> nodes) {
    final out = <CompositeNode<M>>[];
    void stands(CompositeNode<L> node, CompositeNode<M> mapped) {
      told(node, mapped);
      out.add(mapped);
    }

    for (final node in nodes) {
      switch (node) {
        case CompositeLeaf<L>(:final payload):
          final mapped = map(payload);
          final leaf = mapped == null ? null : CompositeLeaf<M>(mapped);
          _kept[node] = leaf;
          if (leaf != null) {
            stands(node, leaf);
          }
        case CompositeGroup<L>(
          :final children,
          :final opacity,
          :final blendMode,
          :final effects,
          :final tint,
          :final placement,
        ):
          final mapped = fold(children);
          if (mapped.isEmpty) {
            continue;
          }
          stands(
            node,
            CompositeGroup<M>(
              children: frozenList(mapped),
              opacity: opacity,
              blendMode: blendMode,
              effects: chains(effects),
              tint: tint,
              placement: placement,
            ),
          );
        case CompositePassing<L>(
          :final members,
          :final opacity,
          :final without,
        ):
          final mapped = fold(members);
          if (mapped.isEmpty) {
            continue;
          }
          stands(
            node,
            CompositePassing<M>(
              members: frozenList(mapped),
              opacity: opacity,
              without: without == null ? null : frozenList(fold(without)),
            ),
          );
        case CompositeAdjustment<L>(
          :final children,
          :final effects,
          :final mix,
        ):
          final mapped = fold(children);
          if (mapped.isEmpty) {
            continue; // Every row in scope turned out to have no artwork.
          }
          stands(
            node,
            CompositeAdjustment<M>(
              children: frozenList(mapped),
              effects: chains(effects),
              mix: mix,
            ),
          );
        case CompositeBackdropBlend<L>(
          :final backdrop,
          :final source,
          :final blendMode,
        ):
          final below = fold(backdrop);
          final row = fold([source]);
          if (row.isEmpty) {
            // Nothing to compose: what lay below stays where it was.
            out.addAll(below);
            continue;
          }
          stands(
            node,
            CompositeBackdropBlend<M>(
              backdrop: frozenList(below),
              source: row.single,
              blendMode: blendMode,
            ),
          );
        case CompositeClip<L>(
          :final base,
          :final scope,
          :final opacity,
          :final blendMode,
        ):
          final mappedBase = fold([base]).singleOrNull;
          _kept[base] = mappedBase;
          if (mappedBase == null) {
            // Nothing to clip to: the rows clipped to it show nowhere.
            continue;
          }
          stands(
            node,
            CompositeClip<M>(
              base: mappedBase,
              scope: frozenList(fold(scope)),
              opacity: opacity,
              blendMode: blendMode,
            ),
          );
        case CompositeOpaque<L>(:final of):
          if (_keptOf(of) case final base?) {
            stands(node, CompositeOpaque<M>(base));
          }
        case CompositeMatte<L>(
          node: final row,
          :final matte,
          :final by,
          :final opacity,
          :final blendMode,
        ):
          // A matte that draws nothing here cuts all the same: nothing is
          // left, or everything where it is inverted.
          if (fold([row]).singleOrNull case final mapped?) {
            stands(
              node,
              CompositeMatte<M>(
                node: mapped,
                matte: frozenList(fold(matte)),
                by: by,
                opacity: opacity,
                blendMode: blendMode,
              ),
            );
          }
        case CompositeCelNumber<L>(:final on, :final letters):
          if (_keptOf(on) ?? _bareOf(on) case final CompositeLeaf<M> row) {
            stands(node, CompositeCelNumber<M>(on: row, letters: letters));
          }
        // A row read that draws nothing here is read as a picture with
        // nothing on it — still a row of the cut, not none.
        case CompositeReadsRows<L>(node: final reader, :final rows):
          if (fold([reader]).singleOrNull case final mapped?) {
            stands(
              node,
              CompositeReadsRows<M>(
                node: mapped,
                rows: {
                  for (final MapEntry(key: row, value: drawn) in rows.entries)
                    row: frozenList(fold(drawn)),
                },
              ),
            );
          }
      }
    }
    return out;
  }
}

/// Whether [node] holds a row [test] answers for — itself, or one anywhere
/// inside it, as a walk over every row meets it ([preorderNodes]: a clip's
/// base made opaque and the row a cel number is written on are not second
/// places of a row).
///
/// ⛔ONE SPELLING of "the node a row is in": the live row a stroke's step
/// is told by, the row a pen draws into, a row drawn afresh — each wrote
/// the walk out for itself.
///
/// Stops at the first it meets: asked of each node beside the row's own.
bool holdsRow<L>(CompositeNode<L> node, bool Function(L row) test) =>
    (node is CompositeLeaf<L> && test(node.payload)) ||
    node.children.any((child) => holdsRow(child, test));
