import 'package:flutter/foundation.dart' show visibleForTesting;

import '../core/collection_equality.dart' show listEquals, listsMatch;
import '../core/tree_nodes.dart' show preorderNodes;
import '../models/attached_layer_resolve.dart';
import '../models/bitmap_surface.dart';
import '../models/canvas_point.dart';
import '../models/canvas_size.dart';
import '../models/cel_number_letters.dart';
import '../models/composite_tree.dart';
import '../models/cut.dart';
import '../models/cut_id.dart';
import '../models/frame.dart';
import '../models/frame_id.dart';
import '../models/layer.dart';
import '../models/layer_blend_mode.dart';
import '../models/layer_color.dart';
import '../models/layer_effect.dart';
import '../models/layer_folder.dart';
import '../models/layer_id.dart';
import '../models/movie_cel.dart';
import '../models/property_track.dart';
import '../models/timeline_coverage.dart';
import '../models/track_matte.dart';
import '../models/track_matte_resolve.dart';
import '../models/transform_track.dart';
import 'layer_pose_matrix.dart' show canvasToArtwork, pictureMoved;
import 'layer_pose_paint.dart';
import 'mask_cut.dart' show withMasksLaid;
import 'cel_layers_laid.dart';
import 'cel_numbered_row.dart';
import 'row_paint.dart';
import 'cel_text_laying.dart';

/// One paintable layer of a composited cut frame, bottom → top order.
class CutFrameCompositeLayer {
  /// 🚨THE CEL'S TEXTS ARE LAID HERE, IN THE CONSTRUCTOR, and that
  /// placement is the point: they are part of the picture the row's chain
  /// runs over ([celSurfaceWithTextsLaid]). Every route builds its layers
  /// through this one constructor — the shared plan, the tree plan, the
  /// cel-group export — so doing it here means no route can be the one that
  /// forgot. The laying returns the surface itself for a cel with no texts,
  /// so the overwhelmingly common layer pays one field read.
  ///
  /// ↩️The CPU half of the chain ran here too — every leading colour key
  /// until the engine keyed a row, and a plugin at the head after them
  /// until it was a step of the row's chain (float-warp-resamples-in-the-c-
  /// engine (1)(2), 2026-11-11) — so [surface] and [effects] could not
  /// disagree about whether it had run ([[make-the-invariant-
  /// unrepresentable]]). [effects] is the whole chain now.
  CutFrameCompositeLayer({
    required BitmapSurface surface,
    required this.opacity,
    this.blendMode = LayerBlendMode.normal,
    this.placement,
    this.effects = const [],
    this.tint,
  }) : surface = celSurfaceWithTextsLaid(surface);

  CutFrameCompositeLayer._paintedNormal(CutFrameCompositeLayer row)
    : surface = row.surface,
      opacity = row.opacity,
      blendMode = LayerBlendMode.normal,
      placement = row.placement,
      effects = row.effects,
      tint = row.tint;

  /// The same row painting normal — what a row in an advanced blend
  /// is, composed over its backdrop ([CompositeBackdropBlend]).
  ///
  /// Not through the constructor: [surface] already has its texts laid.
  CutFrameCompositeLayer paintedNormal() =>
      CutFrameCompositeLayer._paintedNormal(this);

  /// The pixels this layer draws — the cel's own surface, or the one its
  /// texts make of it.
  final BitmapSurface surface;

  /// The layer's composite blend against everything below (R26 #30).
  final LayerBlendMode blendMode;

  /// The layer's EFFECTIVE opacity: static layer opacity × animated
  /// Opacity sample × every enclosing folder's effective opacity (folded
  /// per member; overlapping members inside one translucent folder
  /// double-blend — see [resolveFolderChainAt] for why the exact buffered
  /// group is still a later slice).
  final double opacity;

  /// Where the layer lies at this frame — its own pose under every
  /// enclosing folder's (폴더째 이동); null = identity (no transform work —
  /// the overwhelmingly common case skips the canvas save/restore).
  final LayerPlacement? placement;

  /// The layer's EFFECT CHAIN sampled at this frame (R6), applied over the
  /// row's own picture before its opacity/blend meet the stack. Empty for
  /// every layer that carries no effects — the common case, which costs no
  /// filter at all.
  final List<ResolvedLayerEffect> effects;

  /// The side's tint an onion ghost wears ([CutFrameCompositeGhost.tint]);
  /// null for every other row.
  final int? tint;
}

/// The layer's resolved GEOMETRIC pose at [frameIndex]; null while the
/// geometric tracks (anchor/position/scale/rotation) are empty — an
/// animated Opacity alone never forces the transform path. Shared by the
/// composite plan, the composite cache signature and the editing canvas's
/// layer stack so every route agrees.
TransformPose? resolveLayerPoseAt({
  required Layer layer,
  required CanvasSize canvasSize,
  required int frameIndex,
}) {
  final track = layer.transformTrack;
  if (!track.poses) {
    return null;
  }
  return track.resolveAt(
    frameIndex: layer.transformReadFrame(frameIndex),
    orElse: () => layerIdentityPose(canvasSize),
  );
}

/// The layer's resolved anchor point at [frameIndex]; null = canvas center
/// (the anchor-point lane's empty-track default).
CanvasPoint? resolveLayerAnchorPointAt({
  required Layer layer,
  required int frameIndex,
}) {
  return resolveAnchorTrackAt(
    layer.transformTrack.anchorPoint,
    layer.transformReadFrame(frameIndex),
  );
}

/// The layer's effective opacity at [frameIndex]: static layer opacity ×
/// the animated Opacity sample (1 while unkeyed), clamped to 0..1 — the
/// sample only while its fx is on: the Opacity lane is the TRANSFORM
/// group's, and the switch bypasses it as the composite does (R8).
///
/// ↩️The switch was read beside this by the caller that knew of it, and
/// the SE name tag did not (F-387: 「같은 fx인데 다른건 말이안됨」).
double resolveLayerEffectiveOpacityAt({
  required Layer layer,
  required int frameIndex,
}) => _ownStrengthAt(layer, layer, frameIndex).clamp(0.0, 1.0).toDouble();

/// [layer]'s OWN strength at [frameIndex], before any folder's: its static
/// opacity × its fx [carrier]'s animated Opacity sample — the sample only
/// while the carrier's fx is on (R8). Unclamped: the composite folds the
/// folders' strength in before it clamps ([_resolveLayerNode]).
double _ownStrengthAt(Layer layer, Layer carrier, int frameIndex) =>
    layer.opacity * resolveAnimatedOpacityAt(carrier, frameIndex);

/// [carrier]'s animated Opacity sample at [frameIndex] — 1 while its
/// TRANSFORM switch is off: an animated opacity is transform FX, where the
/// STATIC one is a display property and stays.
///
/// What a file lays a row by whose picture holds the static one already:
/// After Effects' layer of a row's cels (`aeCompsOf`).
double resolveAnimatedOpacityAt(Layer carrier, int frameIndex) =>
    carrier.transformEnabled
    ? resolveOpacityTrackAt(
        carrier.transformTrack.opacity,
        carrier.transformReadFrame(frameIndex),
      )
    : 1.0;

/// One ROW that paints in a cut frame's composite tree, bottom → top: an
/// entry resolved from stored pixels, or the row being DRAWN ON with none
/// exposed here.
///
/// Built by [resolveCutFrameCompositeTree] and mapped — never rebuilt —
/// into the shapes the routes need: the rows a frame stacks
/// (`EditingStackMap`) and identities for the playback cache
/// ([computeCutFrameCompositeSignature]). One structure, so playback,
/// export and the editing canvas cannot drift.
sealed class CutFrameCompositeRow {
  const CutFrameCompositeRow();

  /// The blend the row composites with against everything below it.
  LayerBlendMode get blendMode;

  /// The row's strength, folded.
  double get opacity;

  /// The row's effect chain sampled at this frame.
  List<ResolvedLayerEffect> get effects;

  /// The same row painting with [paint] — the row's picture under part of
  /// its chain, where a cel number splits it ([celNumberedRow]).
  CutFrameCompositeRow withPaint(RowPaint paint);

  /// The same row painting normal — what a row in an advanced blend
  /// is, composed over its backdrop ([CompositeBackdropBlend]).
  CutFrameCompositeRow paintedNormal();

  /// The same row painting normal at full strength — what the base of a
  /// clipping group is ([CompositeClip]), whose strength and blend are the
  /// group's.
  CutFrameCompositeRow paintedAsClipBase();
}

/// One resolved contributor to the cut's picture at a frame — the SHARED
/// visit both the composite plan and the composite cache signature consume,
/// so every route (playback, export, thumbnails, editing stack) agrees on
/// skip rules, exposure resolution AND the attach-layer expansion by
/// construction.
class CutFrameCompositeEntry extends CutFrameCompositeRow {
  const CutFrameCompositeEntry({
    required this.layer,
    required this.frame,
    required this.opacity,
    this.blendMode = LayerBlendMode.normal,
    this.placement,
    this.effects = const [],
    this.celLayer = 1,
  });

  final Layer layer;
  final Frame frame;

  /// Which of [frame]'s layers it paints ([Frame.layers]), by its number.
  final int celLayer;

  /// The picture it paints.
  PictureId get picture => PictureId.at(frame.id, celLayer);

  @override
  final double opacity;

  /// The layer's composite blend against everything below (R26 #30).
  @override
  final LayerBlendMode blendMode;

  /// Where the layer lies at this frame — its own pose under every
  /// enclosing folder's (L3); null = identity.
  final LayerPlacement? placement;

  /// The row's effect chain sampled at this frame (R6) — from the FX
  /// CARRIER, so an attach row wears its base's effects exactly as it wears
  /// its base's pose, and the carrier's fx switch bypasses both.
  @override
  final List<ResolvedLayerEffect> effects;

  @override
  CutFrameCompositeEntry withPaint(RowPaint paint) => CutFrameCompositeEntry(
    layer: layer,
    frame: frame,
    celLayer: celLayer,
    opacity: paint.opacity,
    blendMode: paint.blendMode,
    placement: placement,
    effects: paint.effects,
  );

  /// The same row lying at [placement].
  CutFrameCompositeEntry lyingAt(LayerPlacement? placement) =>
      CutFrameCompositeEntry(
        layer: layer,
        frame: frame,
        celLayer: celLayer,
        opacity: opacity,
        blendMode: blendMode,
        placement: placement,
        effects: effects,
      );

  @override
  CutFrameCompositeEntry paintedNormal() => CutFrameCompositeEntry(
    layer: layer,
    frame: frame,
    celLayer: celLayer,
    opacity: opacity,
    placement: placement,
    effects: effects,
  );

  @override
  CutFrameCompositeEntry paintedAsClipBase() => CutFrameCompositeEntry(
    layer: layer,
    frame: frame,
    celLayer: celLayer,
    opacity: 1,
    placement: placement,
    effects: effects,
  );
}

/// What the plan resolved about HOW a row draws, apart from its pixels —
/// the folded opacity, the blend it composites with, the pose the folder
/// chain composed outside it, and the effect chain from its fx carrier.
typedef ResolvedRowRender = ({
  double opacity,
  LayerBlendMode blendMode,

  /// Where the row lies: its own pose under the folder chain's; null =
  /// identity.
  LayerPlacement? placement,
  List<ResolvedLayerEffect> effects,
});

/// The row being DRAWN ON, standing in the tree at its own place with no
/// stored frame behind it — its pixels come from the live surface the
/// editing canvas owns.
///
/// ⛔THE PLAN PLACES IT; THE CANVAS ONLY FILLS IT. A row with nothing
/// exposed at this frame resolves no entry, and the editing stack used to
/// append its node at the TOP LEVEL by hand — losing the folder chain, the
/// group buffer and its z-position. So a stroke inside a 20% folder drew
/// at full strength on the canvas and at 20% in playback, and a stroke
/// inside a folder the user had switched off went on being drawn on the
/// canvas and nowhere else (유저 확정 2026-09-04, ARCH-active-node: 재생과
/// 똑같이).
///
/// ⚠️ONLY THE EDITING STACK ASKS FOR ONE. Playback, export and the cache
/// signature pass no live row, so they never see this node — but they
/// switch over it, because a route that started drawing live pixels would
/// otherwise do it silently.
final class CutFrameCompositeLiveRow extends CutFrameCompositeRow {
  const CutFrameCompositeLiveRow({required this.layer, required this.render});

  final Layer layer;

  /// Resolved exactly as an entry's is — same gates, same folds.
  final ResolvedRowRender render;

  @override
  LayerBlendMode get blendMode => render.blendMode;

  @override
  double get opacity => render.opacity;

  @override
  List<ResolvedLayerEffect> get effects => render.effects;

  @override
  CutFrameCompositeLiveRow withPaint(RowPaint paint) =>
      CutFrameCompositeLiveRow(
        layer: layer,
        render: (
          opacity: paint.opacity,
          blendMode: paint.blendMode,
          placement: render.placement,
          effects: paint.effects,
        ),
      );

  @override
  CutFrameCompositeLiveRow paintedNormal() => CutFrameCompositeLiveRow(
    layer: layer,
    render: (
      opacity: render.opacity,
      blendMode: LayerBlendMode.normal,
      placement: render.placement,
      effects: render.effects,
    ),
  );

  @override
  CutFrameCompositeLiveRow paintedAsClipBase() => CutFrameCompositeLiveRow(
    layer: layer,
    render: (
      opacity: 1,
      blendMode: LayerBlendMode.normal,
      placement: render.placement,
      effects: render.effects,
    ),
  );
}

/// An onion GHOST of [layer]: its cel [frameId] of another frame, at a
/// peg's [opacity] and [tint] (`planOnionSkin`).
///
/// 🚨THE PLAN PLACES IT, as it places the live row: directly under the
/// row's own drawing, in its folder and cut by its clip, whether or not the
/// row shows a cel here (onion-ghosts-in-place-Q1 = a, 유저 2026-10-26 —
/// [resolveCutFrameCompositeTree]'s `ghostsOf`). ↩️The canvas slid the
/// ghosts in under the row a pen was on by hand (`stackNodesWithGhosts`,
/// retired 2026-10-25), so it had no place for a row that showed no cel.
///
/// ⚠️ONLY A PICTURE OF THE SCREEN ASKS FOR ONE: the editing canvas, and the
/// still that shows what it shows (F-547,
/// `ExportFrameRenderer.renderAsShown`). Playback, the film's exports and
/// the cache signature pass no ghosts, but they switch over it, as over a
/// live row.
final class CutFrameCompositeGhost extends CutFrameCompositeRow {
  const CutFrameCompositeGhost({
    required this.layer,
    required this.frameId,
    required this.frameIndex,
    required this.opacity,
    this.tint,
    this.blendMode = LayerBlendMode.normal,
    this.effects = const [],
    this.celLayer = 1,
  });

  /// The onion row the ghost is of.
  final Layer layer;

  /// The cel it shows, of the frame its peg reaches.
  final FrameId frameId;

  /// Which of its layers it paints, by its number
  /// ([CutFrameCompositeEntry.celLayer]).
  final int celLayer;

  /// The frame its peg reaches — where its chain is sampled, and the rows
  /// that chain reads are read ([readingTheirRows]).
  final int frameIndex;

  @override
  final double opacity;

  /// The side's tint (onion-skin Colors mode); null shows the artwork's own
  /// colours.
  final int? tint;

  @override
  final LayerBlendMode blendMode;

  /// The chain the row's pixels wear, sampled at the ghost's own frame.
  @override
  final List<ResolvedLayerEffect> effects;

  @override
  CutFrameCompositeGhost withPaint(RowPaint paint) => CutFrameCompositeGhost(
    layer: layer,
    frameId: frameId,
    celLayer: celLayer,
    frameIndex: frameIndex,
    opacity: paint.opacity,
    tint: paint.tint,
    blendMode: paint.blendMode,
    effects: paint.effects,
  );

  @override
  CutFrameCompositeGhost paintedNormal() => CutFrameCompositeGhost(
    layer: layer,
    frameId: frameId,
    celLayer: celLayer,
    frameIndex: frameIndex,
    opacity: opacity,
    tint: tint,
    effects: effects,
  );

  @override
  CutFrameCompositeGhost paintedAsClipBase() => CutFrameCompositeGhost(
    layer: layer,
    frameId: frameId,
    celLayer: celLayer,
    frameIndex: frameIndex,
    opacity: 1,
    tint: tint,
    effects: effects,
  );
}

/// Whether [folder] must compose into its own buffer at [frameIndex]: it is
/// a picture of its own ([folderIsolates]), or has an OPACITY below 1 —
/// `0.5·(A over B)` is not `(0.5·A) over (0.5·B)` where A and B overlap,
/// which is exactly the double-darkening the per-member fold produced. What
/// passes through at less than its whole strength still blends with what
/// lies below, and is mixed with that ([CompositePassing]).
bool folderNeedsCompositeBuffer({
  required Cut cut,
  required Layer folder,
  required int frameIndex,
}) =>
    folderIsolates(cut: cut, folder: folder, frameIndex: frameIndex) ||
    resolveFolderOpacityAt(folder: folder, frameIndex: frameIndex) < 1.0;

/// Whether what [folder] holds is a picture of its own at [frameIndex],
/// which nothing in it reaches past: no row's blend, nor an adjustment.
///
/// Two things fail to distribute over compositing whatever lies below:
/// - a BLEND other than pass-through (there is nothing to blend until the
///   group exists), and
/// - any EFFECT (R6): a filter reads the pixels it is given, so
///   `blur(A over B)` is not `blur(A) over blur(B)` and `bright(A over B)`
///   is not `bright(A) over bright(B)` wherever they overlap.
///
/// A POSE is deliberately NOT in the list: an affine transform DOES
/// distribute (`T(A over B) == T(A) over T(B)`), so folder FX keeps riding
/// each member's pose and costs no buffer. A plain organizing folder
/// therefore allocates nothing at all — the Photoshop/CSP 통과 default.
///
/// And a CLIP (I-92-Q3 a, 유저 2026-10-24 「클튜처럼 — 폴더도 켜고, 폴더도
/// 바탕이 된다」): a folder that clips to the layer below, or that one
/// clips to, is cut or cuts as ONE picture — its members as one — even a
/// pass-through one. Asked of the rows as they stand, never of what shows
/// at the frame: hiding a row clipped to the folder must not change how
/// the folder's members blend. And a MATTE, which cuts the same way: one
/// picture ([isOnePicture]).
bool folderIsolates({
  required Cut cut,
  required Layer folder,
  required int frameIndex,
}) =>
    folder.blendMode.isolatesGroup ||
    isOnePicture(cut, folder) ||
    resolveFolderEffectsAt(folder: folder, frameIndex: frameIndex).isNotEmpty;

/// Whether [layer] CLIPS TO THE LAYER BELOW (I-92): its own switch
/// ([Layer.clipsToBelow]), on a row that can clip ([LayerKind.takesClipping]).
bool clipsToLayerBelow(Layer layer) =>
    layer.clipsToBelow && layer.kind.takesClipping;

/// The colour [layer] shows in ([Layer.layerColor]): its own, switched on,
/// on a row that takes one ([LayerKind.takesLayerColor]) — null for a row
/// that shows as drawn.
LayerColor? layerColorShownBy(Layer layer) => switch (layer.layerColor) {
  final color? when color.isOn && layer.kind.takesLayerColor => color,
  _ => null,
};

/// [layerColorShownBy] for [row] of [cut] — none where [cut] has no such
/// row.
LayerColor? layerColorOfRow(Cut cut, LayerId row) =>
    switch (cut.layers.byId(row)) {
      final layer? => layerColorShownBy(layer),
      null => null,
    };

/// [chain] — all that is run over [layer]'s picture — and after it the
/// colour the row shows in ([layerColorShownBy], [layerColorStep]).
List<ResolvedLayerEffect> _inItsColor(
  Layer layer,
  List<ResolvedLayerEffect> chain,
) => switch (layerColorShownBy(layer)) {
  final color? => [...chain, layerColorStep(color)],
  null => chain,
};

/// What [row] clips to when it clips to the layer below — the BASE: the
/// first row under it in its own folder that does not clip itself
/// (I-92-Q2 a, 유저 2026-10-24 「프로툴과 같게 — 모두 그 아래 첫 바탕에
/// 잘린다」). Null at the bottom of its folder: there is nothing to clip to.
///
/// A row that takes no part in the picture — the camera, a transition
/// ([LayerKind.composites]) — is passed over: the composite never sees it.
Layer? clipBaseOf(Cut cut, Layer row) {
  final layers = cut.layers;
  for (var i = _rowIndexOf(cut, row) - 1; i >= 0; i -= 1) {
    final below = layers[i];
    // A folder's members are one run under it, so a row of this folder
    // lies under [row] only inside that run — anything else is a member of
    // a sibling folder.
    if (below.folderId == row.folderId &&
        below.kind.composites &&
        !clipsToLayerBelow(below)) {
      return below;
    }
  }
  return null;
}

/// Whether [row] is cut or cuts by the clip law (I-92) — it clips to the
/// layer below, or one clips to it — and so meets the clip as ONE picture:
/// [isOnePicture]. Asked of the rows as they stand, not of what shows at a
/// frame.
bool meetsAClip(Cut cut, Layer row) =>
    clipsToLayerBelow(row) || _isClipBase(cut, row);

/// Whether [row] goes into [cut]'s picture as ONE picture: where it meets a
/// clip ([meetsAClip]), and where a matte cuts it ([trackMatteOf]) — a
/// folder its members as one, a row with its cel number's letters.
bool isOnePicture(Cut cut, Layer row) =>
    meetsAClip(cut, row) || trackMatteOf(cut.layers, row) != null;

/// Whether a row clips to [row] ([clipBaseOf]): the nearest row of its
/// folder above it, of those in the picture, clips to the layer below.
bool _isClipBase(Cut cut, Layer row) {
  if (clipsToLayerBelow(row)) {
    return false; // It clips itself: the run's base is under it.
  }
  final layers = cut.layers;
  for (var i = _rowIndexOf(cut, row) + 1; i < layers.length; i += 1) {
    final above = layers[i];
    if (above.id == row.folderId) {
      return false; // The folder's own row: nothing of it lies above.
    }
    if (above.folderId == row.folderId && above.kind.composites) {
      return clipsToLayerBelow(above);
    }
  }
  return false;
}

/// The outermost folder around [row] that a row clips to ([_isClipBase]),
/// or null where none is.
Layer? _clipBaseAround(Cut cut, Layer row) {
  Layer? outermost;
  for (final folder in _stackOf(cut).folders.ancestryOf(row.folderId)) {
    if (_isClipBase(cut, folder)) {
      outermost = folder;
    }
  }
  return outermost;
}

/// [row]'s place in [cut]'s stack — by id, as a row's identity is.
int _rowIndexOf(Cut cut, Layer row) => _stackOf(cut).indexOf(row.id);

/// [cut]'s stack as the plan asks it — where each row stands, by id, and
/// its folders ([LayerFolderIndex]) — read once per stack.
///
/// 🚨The plan asks these of every row of every frame it lays: the clip
/// law places each row by its index ([meetsAClip]), every folder row's
/// chain is walked ([resolveFolderChainAt]) and an attach row's carrier and
/// base are looked up ([_paintingRowOf]). Asked of the list, each was a
/// scan of the stack — a frame of n rows cost n² id compares, for answers
/// that are the stack's, not the frame's (card
/// an-eye-toggle-holds-the-ui-thread).
///
/// Kept by the stack itself, weakly: a cut's rows are frozen
/// ([Cut.layers]), so an edit is a new list and the list is the whole
/// invalidation story, as [knownCompositeStructureSpansIn]'s tables are by
/// their cut.
_PlanStack _stackOf(Cut cut) =>
    _planStacks[cut.layers] ??= _PlanStack(cut.layers);

final Expando<_PlanStack> _planStacks = Expando('composite plan stack');

/// How many stacks the plan has read ([_stackOf]) — the work it keeps,
/// read by the test that pins it.
@visibleForTesting
int get debugPlanStacksRead => _planStacksRead;

int _planStacksRead = 0;

final class _PlanStack {
  _PlanStack(this._layers) : folders = LayerFolderIndex(_layers) {
    _planStacksRead += 1;
    for (var i = 0; i < _layers.length; i += 1) {
      // The first wins, as a scan from the bottom finds it.
      _index.putIfAbsent(_layers[i].id, () => i);
    }
  }

  final List<Layer> _layers;

  /// The stack's folder questions, each answered once.
  final LayerFolderIndex folders;

  final Map<LayerId, int> _index = {};

  /// Where the row [id] stands, or -1 where none does.
  int indexOf(LayerId id) => _index[id] ?? -1;

  final Map<Layer, ({Layer carrier, Layer? base})?> _painting =
      Map.identity();

  /// [read] of [row] in this stack, kept where [row] is the stack's own
  /// row — the very object: a row handed in from outside may share an id
  /// with one of its rows and not be it, and is read as it is asked.
  ({Layer carrier, Layer? base})? paintingRowOf(
    Layer row,
    ({Layer carrier, Layer? base})? Function(List<Layer> layers, Layer row)
    read,
  ) {
    final at = indexOf(row.id);
    if (at < 0 || !identical(_layers[at], row)) {
      return read(_layers, row);
    }
    if (_painting.containsKey(row)) {
      return _painting[row];
    }
    return _painting[row] = read(_layers, row);
  }
}

/// Where the clip law lays a row ([clipTargetOf]).
enum ClipPlaced {
  /// By itself: it clips to nothing, or to a row that does not cut it.
  alone,

  /// Into the clipping group of the row it clips to.
  clipped,

  /// Nowhere: it clips to what paints nothing.
  nowhere,
}

/// How [row] meets [cut]'s picture by the clip law (I-92), before what a
/// frame draws is asked: [ClipPlaced.clipped] to [base] ([clipBaseOf] —
/// null for the other two), by itself, or nowhere.
({ClipPlaced placed, Layer? base}) clipTargetOf(Cut cut, Layer row) {
  if (!clipsToLayerBelow(row)) {
    return (placed: ClipPlaced.alone, base: null);
  }
  final base = clipBaseOf(cut, row);
  if (base == null) {
    // Nothing under it to clip to.
    return (placed: ClipPlaced.nowhere, base: null);
  }
  if (base.kind.filtersBelow) {
    // 🗣️I-92-Q4 a: an adjustment row has no picture of its own to cut by
    // — what clips to it is not cut, until the row is hidden.
    return (
      placed: base.isVisible ? ClipPlaced.alone : ClipPlaced.nowhere,
      base: null,
    );
  }
  return (placed: ClipPlaced.clipped, base: base);
}

/// THE CLIP LAW's placing half (I-92): rows met bottom-up, each laid by
/// itself into the list it stands in, or joined to the node of the row it
/// clips to ([clipTargetOf], [clippedOnto]), or nowhere. The cut's tree
/// and a cel's stack place through this one.
final class ClipPlacing<P> {
  ClipPlacing({required this.blendOf, required this.asClipBase});

  /// The blend a route's own row composites with ([clippedOnto]).
  final LayerBlendMode Function(P payload) blendOf;

  /// The same row as a clipping group's base ([clippedOnto]).
  final ({P base, double opacity, LayerBlendMode blendMode}) Function(
    P payload,
  )
  asClipBase;

  // Where each row's node stands — the list and the place in it — for the
  // rows that clip to it to join; by its cut too, as a cel lays rows of
  // more cuts than one.
  final _placeOf =
      <(CutId, LayerId), ({List<CompositeNode<P>> bucket, int at})>{};

  /// Lays [node], [row]'s picture in [cut], into [into] — the list its
  /// folder's members gather in — or onto the node of the row it clips
  /// to, or nowhere.
  void place(
    Cut cut,
    Layer row,
    CompositeNode<P> node, {
    required List<CompositeNode<P>> into,
  }) {
    final (:placed, :base) = clipTargetOf(cut, row);
    if (base == null) {
      if (placed == ClipPlaced.alone) {
        _placeOf[(cut.id, row.id)] = (bucket: into, at: into.length);
        into.add(node);
      }
      return;
    }
    final standing = _placeOf[(cut.id, base.id)];
    if (standing == null) {
      return; // The base paints nothing here, so neither does this.
    }
    // ⚠️A base's list is never taken by an adjustment before what clips to
    // it joins: anything between the two clips too, and a folder among
    // them isolates ([folderIsolates]) — so no adjustment's scope reaches
    // out past it.
    assert(
      identical(into, standing.bucket),
      'the list ${base.id} stands in was taken before ${row.id} joined it',
    );
    standing.bucket[standing.at] = clippedOnto(
      standing.bucket[standing.at],
      node,
      blendOf: blendOf,
      asClipBase: asClipBase,
    );
  }
}

/// A folder's own effect chain at [frameIndex], and the colour it shows in
/// after it ([_inItsColor]).
///
/// R8: every effect carries its OWN switch ([LayerEffect.enabled]), so
/// there is nothing row-wide left to ask here. The layer-label master turns
/// those switches off, which is what makes "bypass this row" and "bypass
/// this one effect" the same mechanism instead of two that behave
/// differently.
List<ResolvedLayerEffect> resolveFolderEffectsAt({
  required Layer folder,
  required int frameIndex,
}) {
  return _inItsColor(
    folder,
    resolveLayerEffectsAt(
      effects: folder.effects,
      frameIndex: frameIndex,
      blocks: folder.fxBlocks,
      worn: (owner: folder.id, wearer: folder.id),
    ),
  );
}

/// The chain of [row] — a folder or an adjustment layer of [cut], whose
/// picture is the canvas's — at [frameIndex], its masks laid where the row
/// is ([layerPlacementAt]): they move with it, as its box shows them, and
/// the rest of its chain runs on the canvas.
List<ResolvedLayerEffect> effectsOnTheCanvas(
  Cut cut,
  Layer row,
  int frameIndex,
) {
  final effects = resolveFolderEffectsAt(folder: row, frameIndex: frameIndex);
  return effects.every((effect) => effect.drawn == null)
      ? effects
      : withMasksLaid(
          effects,
          layerPlacementAt(cut: cut, layer: row, frameIndex: frameIndex),
        );
}

/// A folder's own effective opacity at [frameIndex]: static × the animated
/// Opacity sample (1 while the row's TRANSFORM switch is off — an animated
/// opacity is transform FX; the STATIC one is a display property and stays).
double resolveFolderOpacityAt({
  required Layer folder,
  required int frameIndex,
}) {
  return (folder.opacity * resolveAnimatedOpacityAt(folder, frameIndex))
      .clamp(0.0, 1.0)
      .toDouble();
}

/// A folder chain's composite-relevant state at [frameIndex]: whether the
/// subtree shows at all, the folded opacity factor (each folder's static
/// opacity × its animated Opacity sample), and the folder poses to apply
/// outermost-first. Folder FX lanes are per-use ("레인만 각자") — this
/// resolves THIS cut's folder rows.
///
/// A folder row carries [Layer.transformEnabled] like any other row: the
/// folder fx switch IS the layer fx switch.
({
  bool visible,
  double opacityFactor,
  LayerBlendMode blendMode,
  List<LayerPoseSample> poses,
})
resolveFolderChainAt({
  required Cut cut,
  required Layer layer,
  required int frameIndex,
  /// When false, a BUFFERING folder's opacity and blend are left out —
  /// they belong to its [CompositeGroup] instead. Poses fold
  /// either way (see [folderNeedsCompositeBuffer] for why).
  bool foldBufferedFolders = true,
}) {
  final chain = _stackOf(cut).folders.ancestryOf(layer.folderId);
  if (chain.isEmpty) {
    return (
      visible: true,
      opacityFactor: 1.0,
      blendMode: LayerBlendMode.normal,
      poses: const [],
    );
  }
  var opacityFactor = 1.0;
  // R27 #29: the nearest ISOLATING folder wins for the members below it.
  // A pass-through folder contributes no blend at all — that is the whole
  // meaning of 통과. Flat-path limitation: an isolating folder's mode
  // rides each member's own composite draw rather than a folder-wide
  // buffer, so overlapping members blend individually.
  var chainBlend = LayerBlendMode.normal;
  final poses = <LayerPoseSample>[];
  // ancestryOf is nearest-first; walk reversed so poses apply outermost
  // first (the outer folder moves the inner one too).
  for (final folder in chain.reversed) {
    if (!folder.isVisible) {
      return (
        visible: false,
        opacityFactor: 0.0,
        blendMode: LayerBlendMode.normal,
        poses: const [],
      );
    }
    // A folder that owns a BUFFER carries its own opacity and blend on
    // that buffer; folding them here as well would apply them twice.
    final buffered =
        !foldBufferedFolders &&
        folderNeedsCompositeBuffer(
          cut: cut,
          folder: folder,
          frameIndex: frameIndex,
        );
    if (!buffered &&
        folder.blendMode.isolatesGroup &&
        folder.blendMode != LayerBlendMode.normal) {
      chainBlend = folder.blendMode;
    }
    // R28 #13: a BYPASSED folder contributes no FX — no pose, no animated
    // opacity — the layer fx switch's exact contract. Its static opacity
    // and blend are display properties, not FX, so they stay (matching a
    // bypassed layer, whose static opacity also survives).
    if (!buffered) {
      opacityFactor *= resolveFolderOpacityAt(
        folder: folder,
        frameIndex: frameIndex,
      );
    }
    if (_folderPoseAt(folder, frameIndex, cut.canvasSize) case final pose?) {
      poses.add(pose);
    }
  }
  return (
    visible: true,
    opacityFactor: opacityFactor,
    blendMode: chainBlend,
    poses: List.unmodifiable(poses),
  );
}

/// A folder's own contribution to where its members land: its pose while
/// its fx is on and its track carries geometry, else null.
LayerPoseSample? _folderPoseAt(
  Layer folder,
  int frameIndex,
  CanvasSize canvasSize,
) {
  final track = folder.transformTrack;
  if (!folder.transformEnabled || !track.poses) {
    return null;
  }
  final read = folder.transformReadFrame(frameIndex);
  return (
    pose: track.resolveAt(
      frameIndex: read,
      orElse: () => layerIdentityPose(canvasSize),
    ),
    anchorPoint: resolveAnchorTrackAt(track.anchorPoint, read),
  );
}

/// [carrier]'s own placement in [space] — the space its pose is keyed in:
/// its pose and anchor while its fx is on, null when the switch bypasses
/// them or the track carries no geometry.
///
/// ONE gate for every picture a row's transform lays: a layer's artwork on
/// the canvas, and an SE row's name tag in the shot (F-387: 「같은 fx인데
/// 다른건 말이안됨」). ↩️The tag read the transform track itself, so its
/// row's fx switch turned off nothing it drew.
LayerPoseSample? layerOwnPlacementAt({
  required Layer carrier,
  required CanvasSize space,
  required int frameIndex,
}) {
  final pose = carrier.transformEnabled
      ? resolveLayerPoseAt(
          layer: carrier,
          canvasSize: space,
          frameIndex: frameIndex,
        )
      : null;
  return pose == null
      ? null
      : (
          pose: pose,
          anchorPoint: resolveLayerAnchorPointAt(
            layer: carrier,
            frameIndex: frameIndex,
          ),
        );
}

/// Where [layer]'s pixels land on the canvas at [frameIndex] — THE placement
/// the composite paints it with: its FX carrier's own pose (the base's, for
/// an attach row) under every folder pose above it. Null = identity.
///
/// 🚨ONE answer for every trip between the canvas and a row's artwork: the
/// pen's draw-through, the fill's seed, the held pick, the pixel verbs'
/// marquee. The draw-through used to read the row's OWN pose, so inside a
/// posed folder a stroke landed where the folder then moved it — away from
/// the pen (measured 2026-09-25: a folder keyed to 2× gave the draw-through
/// identity while the stack painted the row at 2×). The pixel verbs read
/// the raw track value, which also ignored the anchor and the fx switch.
///
/// A hidden folder still places its members: what is drawn inside it lands
/// where it will show when the folder is shown again.
LayerPlacement? layerPlacementAt({
  required Cut cut,
  required Layer layer,
  required int frameIndex,
}) {
  final carrier = _fxCarrierOf(cut, layer);
  return placementUnderFolders(
    folderPoses: _folderPosesAbove(cut, layer, frameIndex),
    layerSample: layerOwnPlacementAt(
      carrier: carrier,
      space: cut.canvasSize,
      frameIndex: frameIndex,
    ),
    canvasSize: cut.canvasSize,
    within: _movedWithin(carrier, frameIndex),
  );
}

/// Where [layer]'s REFERENCE FX stands its file's picture from — the row's
/// own pose under every folder above it, short of the move the fx makes at
/// [frameIndex] ([referenceMoveAt]): what the reference's box frames the
/// fx's values in. Null = the canvas itself.
///
/// ↩️An attach row's own fx stood its file over the move it wore of its
/// base's — until it had no fx of its own to stand it with
/// (the -Q4 of [_movedWithin]).
LayerPlacement? layerReferenceSpaceAt({
  required Cut cut,
  required Layer layer,
  required int frameIndex,
}) => placementUnderFolders(
  folderPoses: _folderPosesAbove(cut, layer, frameIndex),
  layerSample: layerOwnPlacementAt(
    carrier: _fxCarrierOf(cut, layer),
    space: cut.canvasSize,
    frameIndex: frameIndex,
  ),
  canvasSize: cut.canvasSize,
);

/// The row whose transform places [layer] ([fxCarrierOf]) — the row itself
/// where its base is gone.
Layer _fxCarrierOf(Cut cut, Layer layer) =>
    fxCarrierOf(layer, cut.layers) ?? layer;

/// The move inside a row's own space at [frameIndex], before its pose:
/// where the reference fx of the row whose fx it wears ([carrier],
/// [fxCarrierOf]) stands its pixels ([referenceMoveAt]) — a reference fx
/// is worn as the transform is.
///
/// 🗣️F-578 ⑨ (유저 2026-11-10): 「용지lo레이어에 작감이 다음에 수정넣으면
/// 용지-작감 이런식으로 어태치레이어만들어서 작감용지 얹는다거나. 물론
/// 참조fx같은거 생각해서 어태치에도 참조fx에서 옮긴거 적용되게」. ↩️An attach
/// row moved by its own fx alone, so a sheet laid on a 용지 the fx had moved
/// stood where the paper was laid.
///
/// 🗣️attach-rows-lose-the-base-move-when-it-bakes-Q4 (유저 2026-11-11
/// 「기준만 따른다 — 어태치 줄의 참조 fx 이동은 없앤다」 · 「참조라고 법
/// 다른거 두지않고 법 통일. 어태치줄의 참조fx는없앰.」): a row that wears
/// its base's fx wears none of its own reference fx, as it wears none of
/// its own transform — a row riding the conte wears its own of both (I-99).
/// ↩️A file of the row's own moved by its own fx on top of its base's move.
LayerPlacement? _movedWithin(Layer carrier, int frameIndex) =>
    referenceMoveAt(carrier, frameIndex);

/// [layer] as [cut] shows its file: a row that wears another's fx wears
/// none of its own reference fx ([_movedWithin]), so its file stands where
/// its pixels are laid ([MediaReference.standingWhereLaid]) — what a door
/// that lays the file as it shows reads.
Layer rowAsItWearsItsFile(Cut cut, Layer layer) {
  final reference = layer.mediaReference;
  return reference == null || _fxCarrierOf(cut, layer).id == layer.id
      ? layer
      : layer.copyWith(mediaReference: reference.standingWhereLaid);
}

/// The move [layer]'s REFERENCE FX makes at [frameIndex]: the file's
/// picture from where its pixels are laid ([MediaReference.laid]) to where
/// the fx stands it then ([MediaReference.poseAt]), in the row's own space
/// — under its transform, which still moves it. Null while the two agree:
/// every row that shows no file, and a reference laid where it stands.
///
/// 🗣️F-374 (유저 2026-10-17): 「참조fx도 똑같이 fx로서 법 통일. 지금 움직여도
/// 키 안생긴다거나」 — the fx keys, and a picture laid once stands at each
/// frame where its keys say. No switch of the row reaches it, as none
/// reaches where the file was laid (I-68-Q1: 「레이어의 fx버튼 꺼도 그 자리
/// 유지되고 출력시에도 fx 적용 해제되있어도 유지됨」) — an output's 끔 does,
/// handing the plan a reference that stands where it is laid (I-65-Q6
/// 「참조 fx 도 끈다(정말 날 것)」, `layerAsOutput`). ↩️None reached it.
LayerPlacement? referenceMoveAt(Layer layer, int frameIndex) {
  final reference = layer.mediaReference;
  if (reference == null) {
    return null;
  }
  final to = reference.poseAt(frameIndex);
  return to == reference.laid
      ? null
      : pictureMoved(
          from: reference.laid,
          to: to,
          picture: reference.pictureSize,
        );
}

/// Where [layer]'s OWN pose lives on the canvas at [frameIndex] — its
/// PARENT's placement: every folder pose above it and nothing of its own.
/// Null = the canvas itself (no posed folder above the row).
///
/// 🚨The gizmos edit the row's own pose, which is stated in THIS space: its
/// position crosshair, its anchor and its box stand where this placement
/// shows the value, and a drag comes back through it. Drawn as if the
/// canvas were the row's parent, the crosshair of a row in a folder moved
/// right by 200 stood 200 to the left of the picture it moves, and under a
/// 2× folder a drag moved the picture twice as far as the pointer
/// (measured 2026-09-25).
LayerPlacement? layerParentPlacementAt({
  required Cut cut,
  required Layer layer,
  required int frameIndex,
}) => placementUnderFolders(
  folderPoses: _folderPosesAbove(cut, layer, frameIndex),
  layerSample: null,
  canvasSize: cut.canvasSize,
);

/// The posed folders above [layer] at [frameIndex], outermost first — the
/// part of [layerPlacementAt] that is the row's parent.
List<LayerPoseSample> _folderPosesAbove(
  Cut cut,
  Layer layer,
  int frameIndex,
) => [
  for (final folder
      in _stackOf(cut).folders.ancestryOf(layer.folderId).reversed)
    ?_folderPoseAt(folder, frameIndex, cut.canvasSize),
];

/// [layerSample] under the folder chain's poses — ONE placement per entry,
/// so every consumer (composite cache, camera renders, editing stack,
/// signatures) applies folder FX with zero changes. Null when neither the
/// folders nor the layer carry geometry.
///
/// The fold is the PRODUCT, and nothing else: a placement is an affine and
/// affines are closed under it ([LayerPlacement] says what that replaced).
///
/// [within] is a move inside the row's own space, before its pose: where
/// reference fx stand its pixels at this frame ([_movedWithin]).
LayerPlacement? placementUnderFolders({
  required List<LayerPoseSample> folderPoses,
  required LayerPoseSample? layerSample,
  required CanvasSize canvasSize,
  LayerPlacement? within,
}) {
  final own = layerSample == null ? null : placementOf(layerSample, canvasSize);
  var combined = own == null || within == null
      ? own ?? within
      : own.compose(within);
  // Fold innermost-outward: outer ∘ (… ∘ (inner ∘ layer)).
  for (final folderPose in folderPoses.reversed) {
    final outer = placementOf(folderPose, canvasSize);
    combined = combined == null ? outer : outer.compose(combined);
  }
  return combined;
}

/// The visible contributors at [frameIndex], bottom → top.
///
/// Layers are visited in list order (first = bottom, later layers draw on
/// top, matching "add layer above"). The camera layer, hidden layers and
/// fully transparent layers are skipped. Exposure resolution matches the
/// timeline: the drawing block covering [frameIndex] shows; uncovered
/// cells contribute nothing.
///
/// ATTACH LAYERS (W5) ride their base: the cel resolves through the base's
/// exposure + the cell link, the POSE and the animated-opacity sample come
/// from the BASE's transform track (fx shared — the base's fx switch
/// governs both; a row riding the conte wears its own, [fxCarrierOf]),
/// while the eye, static opacity and cels stay the attach layer's own.
/// VISIBILITY is fully independent (UI-R24 #5): hiding the
/// base hides ONLY the base's own picture — its attach rows keep
/// compositing under their own eyes. Dangling links contribute nothing.
/// The layer list keeps attach layers adjacent to their base, so plain
/// list order already yields [below…, base, above…].
///
/// A row whose [Layer.transformEnabled] is false composes with its
/// TRANSFORM ignored — identity pose, no animated opacity. Its effects are
/// gated one level down, by each [LayerEffect.enabled]; the layer-label fx
/// button is the MASTER that writes both (R8).
///
/// Enclosing FOLDERS fold into the entry: a folder's opacity multiplies
/// into the member's, its blend substitutes for a member that sets none,
/// and its FX poses compose outside the member's. That is a flat
/// APPROXIMATION of the group buffer R27 #29 asks for — see
/// [resolveFolderChainAt].
///
/// ⚠️A row's entry is its own pixels: what a row that clips to the layer
/// below shows of them is [flatClipOf]'s, asked by a read of the whole
/// picture — a read of one row reads that row as drawn.
List<CutFrameCompositeEntry> resolveCutFrameCompositeEntries({
  required Cut cut,
  required int frameIndex,
  bool foldBufferedFolders = true,
}) => [
  for (final layer in cut.layers)
    if (_resolveLayerNode(cut, layer, (
          frameIndex: frameIndex,
          foldBufferedFolders: foldBufferedFolders,
          liveLayerId: null,
        ))
        case final CutFrameCompositeEntry entry)
      entry,
];

/// How a FLAT read ([resolveCutFrameCompositeEntries] — the eyedropper,
/// the fill) cuts [layer]'s pixels when it clips to the layer below
/// (I-92): null when nothing cuts it. Otherwise [cutBy] — its base's
/// entries among [entries], whose pixels laid together are where it shows
/// (none: nowhere) — and [strength], the base's own, which a clipping
/// group takes on (Photoshop).
///
/// The tree's law ([clipTargetOf], [CompositeClip]) read by pixels: the
/// base's pixels' alpha cuts, its strength and blend go to the group. A
/// folder's base is every entry inside it — the folder's picture, flat.
({List<CutFrameCompositeEntry> cutBy, double strength})? flatClipOf({
  required Cut cut,
  required Layer layer,
  required int frameIndex,
  required List<CutFrameCompositeEntry> entries,
}) {
  final (:placed, :base) = clipTargetOf(cut, layer);
  if (base == null) {
    return placed == ClipPlaced.alone ? null : (cutBy: const [], strength: 0);
  }
  if (base.kind.groupsLayers) {
    return (
      cutBy: [
        for (final entry in entries)
          if (_stackOf(cut).folders
              .ancestryOf(entry.layer.folderId)
              .any((folder) => folder.id == base.id))
            entry,
      ],
      strength: resolveFolderOpacityAt(folder: base, frameIndex: frameIndex),
    );
  }
  return (
    cutBy: [
      for (final entry in entries)
        if (entry.layer.id == base.id) entry,
    ],
    strength:
        layerDrawingAt(
          cut: cut,
          layer: base,
          frameIndex: frameIndex,
        )?.render.opacity ??
        0,
  );
}

/// The mattes that cut [layer]'s pixels at [frameIndex], as a FLAT read
/// takes them (beside [flatClipOf]): its own and those of the folders it
/// stands in ([trackMatteOf]) — each as the entries its row draws there,
/// bottom → top, and what of their picture cuts. ⚠️A folder that lends its
/// shape is its members alone: its own strength and chain are a buffer's,
/// which no flat read knows.
List<({List<CutFrameCompositeEntry> drawn, MatteReading by})> flatMattesOf({
  required Cut cut,
  required Layer layer,
  required int frameIndex,
}) => [
  for (final row in [
    layer,
    ..._stackOf(cut).folders.ancestryOf(layer.folderId),
  ])
    if (trackMatteOf(cut.layers, row) case final matte?)
      (
        drawn: [
          for (final node in preorderNodes(
            rowAsRead(cut: cut, row: matte.row, frameIndex: frameIndex) ??
                const <CompositeNode<CutFrameCompositeRow>>[],
          ))
            if (node case CompositeLeaf<CutFrameCompositeRow>(
              payload: final CutFrameCompositeEntry entry,
            ))
              entry,
        ],
        by: matte.by,
      ),
];

/// The cel [layerId] exposes at [frameIndex] in [cut] — the one this plan
/// composites for that row, asked before any gate (eye, opacity, folder), so
/// it names what the row SHOWS there rather than whether it is drawn. Null
/// when the row exposes nothing there or is not in [cut].
///
/// The editing canvas asks it of the row being drawn on, twice: of the cut
/// as committed — the cel the brush holds — and of the cut as a drag shows
/// it (`EditingStackMap`).
FrameId? exposedCelIdAt({
  required Cut cut,
  required LayerId layerId,
  required int frameIndex,
}) {
  final layer = cut.layers.byId(layerId);
  if (layer == null) {
    return null;
  }
  final base = isAttachedLayer(layer)
      ? attachedBaseOf(layer, cut.layers)
      : null;
  return _celOf(layer, base, frameIndex)?.id;
}

/// [layer]'s cel at [frameIndex]: a SYNCED attach row's through its [base]'s
/// exposure and the cell links; a FREE attach row (UI-R21 #3) exposes its OWN
/// timeline like a normal layer — the base still carries eye cascade and FX
/// above.
Frame? _celOf(Layer layer, Layer? base, int frameIndex) =>
    base == null || !isSyncedAttachedLayer(layer)
    ? resolveExposedFrameAt(layer, frameIndex)
    : resolveAttachedFrameAt(
        attached: layer,
        base: base,
        frameIndex: frameIndex,
      );

/// [layer] as a row that paints a picture of its own: the row whose fx it
/// wears ([fxCarrierOf]), and the base an attach row's cels ride. Null for
/// a row that paints nothing of its own: a folder composites its MEMBERS,
/// whose picture its eye, opacity, blend and FX reach through
/// [resolveFolderChainAt] (flat) or a [CompositeGroup] (tree); an
/// adjustment filters what is under it. And null for an attach row whose
/// base is gone — a dangling link contributes nothing.
///
/// Read once per row of a stack ([_PlanStack.paintingRowOf]): the carrier
/// and the base are the stack's, and each was a walk of it, every frame.
({Layer carrier, Layer? base})? _paintingRowOf(Cut cut, Layer layer) =>
    _stackOf(cut).paintingRowOf(layer, _paintingRowIn);

({Layer carrier, Layer? base})? _paintingRowIn(
  List<Layer> layers,
  Layer layer,
) {
  if (!layer.kind.paintsArtwork) {
    return null;
  }
  final carrier = fxCarrierOf(layer, layers);
  if (carrier == null) {
    return null;
  }
  return (carrier: carrier, base: attachedBaseOf(layer, layers));
}

/// The effect chain [layer] wears in [cut]: its own — or, for an attach
/// row, its base's short of the links only their own row wears
/// ([EffectKind.staysOnItsRow]: the cel number). Empty for a row that paints
/// nothing of its own ([_paintingRowOf]).
///
/// ⛔ONE answer for every route that lays a row's picture — the composite,
/// a file that keeps the rows apart, the delivery cel (I-65-Q4).
List<LayerEffect> chainWornBy(Cut cut, Layer layer) {
  final painting = _paintingRowOf(cut, layer);
  return painting == null ? const [] : _wornChain(layer, painting.carrier);
}

/// All that is run over [layer]'s picture in [cut] at [frameIndex]: the
/// chain it wears ([chainWornBy]) — of it, the links an output keeps
/// ([kept]) — and the colour it shows in. Empty for a row that paints
/// nothing of its own.
///
/// ⛔ONE answer for a route that lays a row apart from its cut's picture —
/// a delivery cel, a ghost: ↩️each put the chain, its blocks and how it is
/// worn together by itself, and what is laid after the chain would have had
/// to be told to each.
List<ResolvedLayerEffect> rowEffectsAt(
  Cut cut,
  Layer layer,
  int frameIndex, {
  List<LayerEffect> Function(List<LayerEffect> chain)? kept,
}) => switch (_paintingRowOf(cut, layer)) {
  (:final carrier, base: _) => _rowEffects(
    layer,
    carrier,
    frameIndex,
    kept: kept,
  ),
  null => const [],
};

/// [rowEffectsAt], of a row whose [carrier] is known.
///
/// A chain read by the block steps on its OWNER's blocks — the base's, for
/// an attach row that wears it (I-120): the fx are the base's, over the
/// row's own picture. The colour is the ROW's, as its blend and its static
/// opacity are: an attach row is drawn over its base in one of its own.
List<ResolvedLayerEffect> _rowEffects(
  Layer layer,
  Layer carrier,
  int frameIndex, {
  List<LayerEffect> Function(List<LayerEffect> chain)? kept,
}) {
  final worn = _wornChain(layer, carrier);
  return _inItsColor(
    layer,
    resolveLayerEffectsAt(
      effects: kept == null ? worn : kept(worn),
      frameIndex: frameIndex,
      blocks: carrier.fxBlocks,
      worn: (owner: carrier.id, wearer: layer.id),
    ),
  );
}

List<LayerEffect> _wornChain(Layer layer, Layer carrier) =>
    carrier.id == layer.id
    ? carrier.effects
    : [
        for (final effect in carrier.effects)
          if (!effect.kind.staysOnItsRow) effect,
      ];

/// What [layer] draws at [frameIndex] in [cut], shown or not: the cel it
/// exposes there — none where it exposes none — and how: its OWN strength,
/// its own blend, where it lies under every folder above it, and the chain
/// of the row whose fx it wears. Null for a row that paints nothing of its
/// own ([_paintingRowOf]).
///
/// The composite's answer for a row short of its gates — the eye, the
/// static opacity, a hidden folder — and of what it folds in from the
/// folders above, their strength and blend ([_resolveLayerNode]): what a
/// file that keeps every row apart lays each row by, a hidden one hidden
/// and each folder's strength and blend on the folder (I-117-Q2, 유저
/// 2026-10-22: 「층을 지키고 그 효과는 뺀다」).
({Frame? frame, ResolvedRowRender render})? layerDrawingAt({
  required Cut cut,
  required Layer layer,
  required int frameIndex,
}) {
  final painting = _paintingRowOf(cut, layer);
  if (painting == null) {
    return null;
  }
  return (
    frame: _celOf(layer, painting.base, frameIndex),
    render: (
      opacity: _ownStrengthAt(
        layer,
        painting.carrier,
        frameIndex,
      ).clamp(0.0, 1.0).toDouble(),
      blendMode: layer.blendMode,
      placement: layerPlacementAt(
        cut: cut,
        layer: layer,
        frameIndex: frameIndex,
      ),
      effects: _rowEffects(layer, painting.carrier, frameIndex),
    ),
  );
}

/// What one layer contributes at a frame: its resolved
/// [CutFrameCompositeEntry], a [CutFrameCompositeLiveRow] when it is the
/// LIVE row and has no cel exposed here, or null when it contributes
/// nothing.
///
/// ⛔EVERY GATE IS IN THIS ONE FUNCTION — the eye, the static opacity, the
/// folder chain's visibility and its opacity factor, the dangling attach
/// link. The editing stack used to place the live row by hand instead, and
/// so it skipped every one of them: a stroke inside a folder the user had
/// switched off went on being drawn on the canvas and nowhere else, and a
/// stroke inside a 20% folder drew at full strength while playback showed
/// it at 20%.
CutFrameCompositeRow? _resolveLayerNode(
  Cut cut,
  Layer layer,
  ({int frameIndex, bool foldBufferedFolders, LayerId? liveLayerId}) at,
) {
  final frameIndex = at.frameIndex;
  final painting = _paintingRowOf(cut, layer);
  if (painting == null) {
    return null;
  }
  // Each row's OWN eye and static opacity gate it — the base's eye
  // never cascades (UI-R24 #5: hiding the base hides only the base's
  // own picture; its attach rows stay independent).
  if (!layer.isVisible || layer.opacity <= 0) {
    return null;
  }
  // Folder gates: a hidden ancestor hides the subtree; folder opacity
  // folds into the member's, folder poses ride the entry.
  final folderChain = resolveFolderChainAt(
    cut: cut,
    layer: layer,
    frameIndex: frameIndex,
    foldBufferedFolders: at.foldBufferedFolders,
  );
  if (!folderChain.visible) {
    return null;
  }
  final fxCarrier = painting.carrier;
  final opacity =
      (_ownStrengthAt(layer, fxCarrier, frameIndex) *
              folderChain.opacityFactor)
          .clamp(0.0, 1.0)
          .toDouble();
  if (opacity <= 0) {
    return null;
  }

  final frame = _celOf(layer, painting.base, frameIndex);

  // R6: effects ride the FX carrier exactly like the pose and the
  // animated opacity — an attach row wears its base's chain, short of its
  // cel number ([chainWornBy]), and the carrier's fx switch bypasses it.
  // R8: NOT gated on fxEnabled — that switch is the TRANSFORM group's.
  // Each effect carries its own ([LayerEffect.enabled]) and the master
  // writes them all, so gating here too would make the row switch reach
  // effects it had not turned off.
  final effects = _rowEffects(layer, fxCarrier, frameIndex);
  // The placement is [layerPlacementAt]'s: the same own part, under the
  // folder poses this walk already gathered with the chain's gates.
  final combined = placementUnderFolders(
    folderPoses: folderChain.poses,
    layerSample: layerOwnPlacementAt(
      carrier: fxCarrier,
      space: cut.canvasSize,
      frameIndex: frameIndex,
    ),
    canvasSize: cut.canvasSize,
    within: _movedWithin(fxCarrier, frameIndex),
  );
  // The blend is the ROW's own (attach rows keep theirs — their pixels
  // are independent even when timing rides the base); a member that sets
  // none inherits its folder's (R27 #29).
  final blendMode = layer.blendMode == LayerBlendMode.normal
      ? folderChain.blendMode
      : layer.blendMode;

  if (frame == null) {
    if (layer.id != at.liveLayerId) {
      return null;
    }
    return CutFrameCompositeLiveRow(
      layer: layer,
      render: (
        opacity: opacity,
        blendMode: blendMode,
        placement: combined,
        effects: effects,
      ),
    );
  }
  return CutFrameCompositeEntry(
    layer: layer,
    frame: frame,
    opacity: opacity,
    blendMode: blendMode,
    placement: combined,
    effects: effects,
  );
}

/// The nodes a walk over a cut's rows gathers, bottom → top, in a list for
/// each folder till the walk reaches the folder ([_layTree]) — null the
/// cut's own.
///
/// ★ The one-pass trick. A pass-through folder's members are re-parented
/// only when the walk REACHES the folder row, which sits ABOVE them — so at
/// the moment an adjustment inside that folder is visited, its siblings are
/// still in the folder's own list while the rows below the folder sit in
/// the parent's. Both are "below" in the flattened stack the user sees, and
/// [folderIsolates] is a pure function of the folder (it needs no children),
/// so the walk can decide RIGHT THERE how far the scope reaches and take
/// those lists ([takeBelow]). They are emptied as they are taken, so the
/// rows that arrive after the adjustment land on top of the wrap,
/// unfiltered — exactly the picture the stack shows.
///
/// ⚠️A folder that is MIXED with what lies below it needs that as it was
/// too ([CompositePassing.without]): what is taken in it from past it stays
/// there, and the folder is one whose list holds what lies below it
/// ([close]).
class _Gathered {
  _Gathered(this.cut, this.frameIndex);

  final Cut cut;
  final int frameIndex;
  final Map<LayerId?, List<CompositeNode<CutFrameCompositeRow>>> _lists = {};

  /// The mixed folders whose lists hold what lies below them.
  final Set<LayerId> _holdBelow = {};

  /// [folderId]'s list.
  List<CompositeNode<CutFrameCompositeRow>> of(LayerId? folderId) =>
      _lists[folderId] ??= [];

  /// What [folder] holds, the walk come to it, and whether what lies below
  /// it is among that.
  ({List<CompositeNode<CutFrameCompositeRow>> nodes, bool holdBelow}) close(
    LayerId folder,
  ) => (
    nodes: _lists.remove(folder) ?? const [],
    holdBelow: _holdBelow.contains(folder),
  );

  /// Everything below [row] in its scope, bottom → top, for the one node
  /// that is to stand for it all in [row]'s own list: what the folders
  /// between pass out of theirs comes to lie where it did. Taken out of the
  /// lists it lay in — but of none past a folder that is mixed, which is
  /// mixed with it.
  List<CompositeNode<CutFrameCompositeRow>> takeBelow(Layer row) {
    // The lists in scope, INNERMOST first: this row's own, then outward
    // through every pass-through ancestor, stopping at (and including) the
    // first that isolates — its buffer is a picture of its own and nothing
    // inside it reaches past. Reaching the top level with none isolating
    // adds the top-level list.
    final scope = <LayerId?>[];
    // The innermost mixed folder among them.
    LayerId? mixed;
    var ends = false;
    for (final folder in _stackOf(cut).folders.ancestryOf(row.folderId)) {
      scope.add(folder.id);
      if (folderIsolates(cut: cut, folder: folder, frameIndex: frameIndex)) {
        ends = true;
      } else if (folderNeedsCompositeBuffer(
        cut: cut,
        folder: folder,
        frameIndex: frameIndex,
      )) {
        mixed ??= folder.id;
        // Nothing past it is asked for where its list holds that.
        ends = _holdBelow.contains(folder.id);
      }
      if (ends) {
        break;
      }
    }
    if (!ends) {
      scope.add(null);
    }
    final taken = mixed == null ? scope.length : scope.indexOf(mixed) + 1;
    // Outermost list first: a folder's members are one contiguous run, so
    // everything already gathered in an OUTER list sits below that run.
    final nodes = [
      for (final list in scope.skip(taken).toList().reversed)
        ...?_lists[list],
      for (final list in scope.take(taken).toList().reversed)
        ...?_lists.remove(list),
    ];
    if (mixed != null && nodes.isNotEmpty) {
      _holdBelow.add(mixed);
    }
    return nodes;
  }
}

/// Lowers an ADJUSTMENT row into the tree being built (R6b): the node that
/// wraps everything in its scope ([_Gathered.takeBelow]). Null when the row
/// filters nothing — hidden, bypassed, no effects, mix 0, or simply nothing
/// below it yet.
CompositeNode<CutFrameCompositeRow>? _adjustmentScopeNode({
  required Layer adjustment,
  required Cut cut,
  required int frameIndex,
  required _Gathered gathered,
}) {
  if (!adjustment.isVisible) {
    return null;
  }
  // A hidden ancestor hides this row with everything else in its subtree.
  if (!resolveFolderChainAt(
    cut: cut,
    layer: adjustment,
    frameIndex: frameIndex,
  ).visible) {
    return null;
  }
  final mix = adjustment.opacity.clamp(0.0, 1.0).toDouble();
  if (mix <= 0) {
    return null;
  }
  // R8: per-effect switches gate this, like every other row's chain.
  final effects = effectsOnTheCanvas(cut, adjustment, frameIndex);
  if (effects.isEmpty) {
    return null;
  }

  final below = gathered.takeBelow(adjustment);
  if (below.isEmpty) {
    return null; // Nothing below to filter.
  }
  return CompositeAdjustment<CutFrameCompositeRow>(
    children: List.unmodifiable(below),
    effects: effects,
    mix: mix,
  );
}

/// The cut's picture at [frameIndex] as a TREE, bottom → top: every
/// visible entry, with each ISOLATING folder's members wrapped in a
/// [CompositeGroup] so the folder's opacity and blend apply
/// ONCE to their composed buffer (R27 #29), those of one that passes them
/// through at less than its whole strength in a [CompositePassing], each
/// ADJUSTMENT row's
/// scope wrapped in a [CompositeAdjustment] (R6b), each row that clips to
/// the layer below gathered with what it clips to into a [CompositeClip]
/// (I-92), and each row in an advanced blend composed over its scope
/// ([CompositeBackdropBlend], brush-fidelity-Q4).
///
/// The stack list IS the structure: a folder's members occupy a
/// contiguous run with the folder row directly above it, so this single
/// bottom-to-top pass has already collected every child by the time it
/// reaches the folder. A plain pass-through folder leaves no node — its
/// members simply belong to the parent, which is what makes an organizing
/// folder cost exactly nothing.
List<CompositeNode<CutFrameCompositeRow>> resolveCutFrameCompositeTree({
  required Cut cut,
  required int frameIndex,
  /// The row being DRAWN ON, when there is one. It stands in the tree even
  /// with no cel exposed at [frameIndex], as a [CutFrameCompositeLiveRow]
  /// — see that class for why the plan and not the canvas places it. Null
  /// for every route that composites stored pixels only.
  LayerId? liveLayerId,

  /// Each row's onion ghosts where a picture of the screen lays them IN
  /// PLACE ([CutFrameCompositeGhost]), bottom → top. Null for every route
  /// that composites the film.
  List<CutFrameCompositeGhost> Function(Layer row)? ghostsOf,
}) => _layTree(
  cut: cut,
  frameIndex: frameIndex,
  besides: (live: liveLayerId, ghostsOf: ghostsOf, apartFrom: null),
  ownNodesOf: (layer) => _ownNodesAt(cut, layer, (
    frameIndex: frameIndex,
    foldBufferedFolders: false,
    liveLayerId: liveLayerId,
  )),
);

/// What a tree is laid of besides its cut as the film holds it
/// ([_layTree]): the row drawn on and each row's ghosts, for a picture of
/// the screen ([resolveCutFrameCompositeTree]), and the cut a picture
/// drawn apart reads ([treeDrawnApart]) — none of them, for the film.
typedef _Besides = ({
  LayerId? live,
  List<CutFrameCompositeGhost> Function(Layer row)? ghostsOf,
  CutApart? apartFrom,
});

/// A cut made to draw some of the rows of another by themselves — a
/// merge's, a RASTERIZE's: the [cut] that holds them as they are drawn, and
/// the one it is made [of], where the rows their pictures read stand — and
/// the [space] they are drawn in: where that lies on the canvas at a frame
/// of it, null where it is the canvas.
///
/// 🚨WHAT A PICTURE READS IT READS WHERE THAT IS (card an-fx-rasterized-
/// loses-a-map-that-is-a-folder, 캔버스 베이스 2026-12-20): in the cut as it
/// stands, as the canvas reads it ([rowAsRead]), and seen from where the
/// picture is drawn. ↩️The cut that drew it took the rows it read along,
/// each by itself, and a merge what those were drawn of: a blur map that is
/// a folder was baked without what it holds, an attach row's without its
/// base, one in a moved folder without the move — and where the row blurred
/// was moved itself, which stays on the row and off its cels, the map lay
/// where the canvas has it, beside the picture.
typedef CutApart = ({
  Cut cut,
  Cut of,
  LayerPlacement? Function(int frameIndex) space,
});

/// [apart]'s rows at [frameIndex] as the film composites them, what their
/// chains and mattes read of the cut they are from ([CutApart]).
List<CompositeNode<CutFrameCompositeRow>> treeDrawnApart(
  CutApart apart,
  int frameIndex,
) => _layTree(
  cut: apart.cut,
  frameIndex: frameIndex,
  besides: (live: null, ghostsOf: null, apartFrom: apart),
  ownNodesOf: (layer) => _ownNodesAt(apart.cut, layer, (
    frameIndex: frameIndex,
    foldBufferedFolders: false,
    liveLayerId: null,
  )),
);

/// [row] at [frameIndex] as a picture drawn [apart] reads it: as the cut it
/// is from draws it ([_rowAsRead]), each row where it lies seen from the
/// space the picture is drawn in — a row that lies just there, at no
/// placement at all. As the canvas has it where that space has collapsed:
/// the picture shows nothing there.
// ⏳Where what is read is a folder that wears masks or a chain of its own,
// those stay the canvas's: no tree lays a folder's chain in another space
// (composite_tree_plan's `_bufferOf` says so of a posed row's on screen).
List<CompositeNode<CutFrameCompositeRow>>? _rowReadApart(
  CutApart apart,
  LayerId row,
  int frameIndex,
) {
  final read = rowAsRead(cut: apart.of, row: row, frameIndex: frameIndex);
  final space = apart.space(frameIndex);
  final back = space == null ? null : canvasToArtwork(space);
  if (read == null || back == null) {
    return read;
  }
  return mapCompositeLeaves<CutFrameCompositeRow, CutFrameCompositeRow>(
    read,
    (row) => switch (row) {
      CutFrameCompositeEntry(placement: null) => row.lyingAt(back),
      CutFrameCompositeEntry(:final placement?) => row.lyingAt(
        placement == space ? null : back.compose(placement),
      ),
      // None is of a row that is read, and drawn on by no hand.
      CutFrameCompositeLiveRow() || CutFrameCompositeGhost() => row,
    },
  );
}

/// [resolveCutFrameCompositeTree], each row's own nodes as [ownNodesOf]
/// hands them ([_ownNodesAt]) — the film's kept across an edit where the
/// row reads all it read ([filmTreeOf]).
List<CompositeNode<CutFrameCompositeRow>> _layTree({
  required Cut cut,
  required int frameIndex,
  required _Besides besides,
  required List<CompositeNode<CutFrameCompositeRow>> Function(Layer layer)
  ownNodesOf,
}) {
  _compositeTreesLaid += 1;
  List<CompositeNode<CutFrameCompositeRow>>? drawnAsRead(LayerId row) =>
      switch (besides.apartFrom) {
        final apart? => _rowReadApart(apart, row, frameIndex),
        null => _rowAsRead(
          cut,
          row,
          frameIndex: frameIndex,
          liveLayerId: besides.live,
        ),
      };
  final gathered = _Gathered(cut, frameIndex);
  void addTo(LayerId? folderId, CompositeNode<CutFrameCompositeRow> node) =>
      gathered.of(folderId).add(node);
  final clips = ClipPlacing<CutFrameCompositeRow>(
    blendOf: (row) => row.blendMode,
    asClipBase: _asClipBase,
  );
  void place(Layer row, CompositeNode<CutFrameCompositeRow> node) =>
      clips.place(cut, row, node, into: gathered.of(row.folderId));
  // Cut by its matte before the clip law places it, so what clips to it is
  // cut by what is left of it.
  void placeCut(Layer row, CompositeNode<CutFrameCompositeRow> node) => place(
    row,
    _cutByItsMatte(cut, row, node, drawnAsRead),
  );

  for (final layer in cut.layers) {
    if (!layer.kind.composites) {
      continue; // Not in the picture: no node, and no base for a clip.
    }
    if (layer.kind.filtersBelow) {
      final wrapped = _adjustmentScopeNode(
        adjustment: layer,
        cut: cut,
        frameIndex: frameIndex,
        gathered: gathered,
      );
      if (wrapped != null) {
        addTo(layer.folderId, wrapped);
      }
      continue;
    }
    if (layer.kind.groupsLayers) {
      final (nodes: children, :holdBelow) = gathered.close(layer.id);
      if (children.isEmpty) {
        continue;
      }
      if (!layer.isVisible) {
        continue; // A hidden folder drops its whole subtree.
      }
      final opacity = resolveFolderOpacityAt(
        folder: layer,
        frameIndex: frameIndex,
      );
      if (opacity <= 0) {
        continue;
      }
      if (!folderIsolates(
        cut: cut,
        folder: layer,
        frameIndex: frameIndex,
      )) {
        // 통과: fully opaque, the folder is pure structure. Its members
        // belong to the parent exactly as if it were not there — no
        // buffer, no node, no cost. At any less they are mixed with what
        // lies below. (Nothing clips to it, nor does it clip: either would
        // have isolated it.)
        if (holdBelow) {
          final below = gathered.takeBelow(layer);
          addTo(
            layer.folderId,
            CompositePassing<CutFrameCompositeRow>(
              members: List.unmodifiable(children),
              opacity: opacity,
              without: List.unmodifiable(below),
            ),
          );
        } else {
          passedThrough(
            children,
            opacity,
          ).forEach(gathered.of(layer.folderId).add);
        }
        continue;
      }
      placeCut(
        layer,
        CompositeGroup<CutFrameCompositeRow>(
          children: List.unmodifiable(children),
          opacity: opacity,
          // A PASS-THROUGH folder that isolates for its chain, or a clip,
          // blends plainly.
          blendMode: layer.blendMode.isolatesGroup
              ? layer.blendMode
              : LayerBlendMode.normal,
          effects: effectsOnTheCanvas(cut, layer, frameIndex),
        ),
      );
      continue;
    }
    // A row's ghosts go first, so its drawing lies over them — never in what
    // a clip cuts by, which they would widen: under the outermost folder
    // around the row that is a clip base, else by themselves where the row
    // stands alone (under a clip it is the base of), or onto the base it
    // clips to, cut as it is. ↩️As I-92 had `stackNodesWithGhosts` place
    // them.
    final ghosts =
        besides.ghostsOf?.call(layer) ?? const <CutFrameCompositeGhost>[];
    final baseAround = ghosts.isEmpty ? null : _clipBaseAround(cut, layer);
    for (final ghost in ghosts) {
      // Each as its row is laid ([_rowNodes]): a cel number split out of
      // its chain, as the screen shows the row — and cut by its row's matte
      // as that stands at the frame it ghosts.
      List<CompositeNode<CutFrameCompositeRow>> laid({
        required bool asOnePicture,
      }) => [
        for (final node in _rowNodes(
          cut,
          layer,
          ghost,
          asOnePicture: asOnePicture || trackMatteOf(cut.layers, layer) != null,
        ))
          cutByItsMatte(
            cut,
            layer,
            node,
            frameIndex: ghost.frameIndex,
            liveLayerId: null,
          ),
      ];
      if (baseAround != null) {
        for (final node in laid(asOnePicture: false)) {
          addTo(baseAround.folderId, node);
        }
        continue;
      }
      switch (clipTargetOf(cut, layer).placed) {
        case ClipPlaced.alone:
          for (final node in laid(asOnePicture: false)) {
            addTo(layer.folderId, node);
          }
        case ClipPlaced.clipped:
          // Cut by the base it clips to: one picture, or nothing.
          if (laid(asOnePicture: true) case [final node]) {
            place(layer, node);
          }
        case ClipPlaced.nowhere:
          break;
      }
    }
    if (ownNodesOf(layer) case [final standing, ...final over]) {
      placeCut(layer, standing);
      // The letters over a row that is no one picture ([isOnePicture]) — so
      // [placeCut] laid it last in its list.
      for (final letters in over) {
        addTo(layer.folderId, letters);
      }
    }
  }
  // A row in an advanced blend goes over a picture of its scope — once
  // the tree is whole, because a scope is then simply a list (the law's own
  // doc says why) — and the rows a chain reads beside it, once that is.
  return _readingTheirRows(
    composeOverTheirBackdrops(
      gathered.of(null),
      blendOf: (row) => row.blendMode,
      paintedNormal: (row) => row.paintedNormal(),
    ),
    cut,
    drawnAsRead,
  );
}

/// [cut]'s tree at [frameIndex] as the film composites it — no row live,
/// no ghosts ([resolveCutFrameCompositeTree]) — laid once per frame of the
/// last cut it was asked of, for every route that asks it there.
///
/// 🔬A ruler's bar laid each frame's twice after every edit: once where
/// the cut's spans are found ([computeCutFrameCompositeSignature]) and
/// again where a span's picture is keyed (`EditingCanvas.stackAt`) — the
/// two layings 461 of the bar's 966 sampled ms (card
/// an-eye-toggle-holds-the-ui-thread, 11-18, S5_BA cut 352 · 68 rows, 40
/// eye toggles).
///
/// Kept by the cut's instance: a cut is frozen, so an edit is a new cut and
/// the instance is the whole invalidation story, as the structure tables'
/// is (`knownCompositeStructureSpansIn`). ⛔One cut, not one per cut held
/// weakly as those are: a tree for every frame of every cut the history
/// holds would be held as long as it holds them.
///
/// Each row's own nodes are kept with the trees ([_FilmRows]), and an edit
/// hands the next cut those of every row that reads all it read: an edit
/// is a new cut whose untouched rows are the very rows they were, so the
/// trees are laid anew around them and only the touched rows are resolved
/// anew. 🔬A ruler's bar recounts its spans after every edit, and resolving
/// each row of each frame was about 45% of laying the trees (F-620, the
/// Surface, S5_BA cut 352 · 68 rows, a cel number's size changed 20 times).
List<CompositeNode<CutFrameCompositeRow>> filmTreeOf(
  Cut cut,
  int frameIndex,
) {
  // What a row's cel number reads as it writes (F-735): picked anew, no row
  // laid with the old is carried.
  final reads = celNumberReadsNow();
  if (!identical(_filmTrees.cut, cut) || _filmTrees.reads != reads) {
    _filmTrees = (
      cut: cut,
      reads: reads,
      trees: {},
      rows: _FilmRows(
        cut,
        carried: _filmTrees.reads == reads ? _filmTrees.rows : null,
      ),
    );
  }
  final rows = _filmTrees.rows!;
  return _filmTrees.trees[frameIndex] ??= List.unmodifiable(
    _layTree(
      cut: cut,
      frameIndex: frameIndex,
      besides: (live: null, ghostsOf: null, apartFrom: null),
      ownNodesOf: (layer) => rows.ownNodesOf(layer, frameIndex),
    ),
  );
}

({
  Cut? cut,
  Object? reads,
  Map<int, List<CompositeNode<CutFrameCompositeRow>>> trees,
  _FilmRows? rows,
})
_filmTrees = (cut: null, reads: null, trees: {}, rows: null);

/// Every cel [tree] draws, what its chains and mattes read among them
/// ([preorderNodes]).
Iterable<CutFrameCompositeEntry> celsDrawnBy(
  List<CompositeNode<CutFrameCompositeRow>> tree,
) sync* {
  for (final node in preorderNodes(tree)) {
    if (node case CompositeLeaf(payload: final CutFrameCompositeEntry cel)) {
      yield cel;
    }
  }
}

/// [cut]'s tree at [frameIndex] with [liveLayerId] drawn on and no ghosts —
/// the editing canvas's at the playhead and a conte picture's while its
/// brush is on (`EditingCanvas.stackAt`): the film's ([filmTreeOf])
/// wherever the row drawn on exposes a cel there. A row drawn on stands in
/// the tree as itself ([CutFrameCompositeLiveRow]) only where it exposes
/// none ([_standsAsItself]); everywhere else the two trees are one.
///
/// 🔬F-657 ⓑ (12-11, 검증/메인PC on 7f07c3d1f, the AMMI OP's conte
/// scrubbed across cuts): the canvas's part of a cut step was laying the
/// tree at the playhead anew for its row drawn on, beside the film's the
/// warmer had laid of the same frame ahead of it.
List<CompositeNode<CutFrameCompositeRow>> treeDrawnOn(
  Cut cut,
  int frameIndex, {
  required LayerId? liveLayerId,
}) => liveLayerId != null && _standsAsItself(cut, liveLayerId, frameIndex)
    ? resolveCutFrameCompositeTree(
        cut: cut,
        frameIndex: frameIndex,
        liveLayerId: liveLayerId,
      )
    : filmTreeOf(cut, frameIndex);

/// Whether row [id] of [cut], drawn on, stands in the tree at [frameIndex]
/// as itself ([treeDrawnOn]): a row that paints, exposing no cel there —
/// the one case [_resolveLayerNode] and [_rowAsRead] read a row drawn on
/// apart from the film, each by [_celOf].
bool _standsAsItself(Cut cut, LayerId id, int frameIndex) {
  final layer = cut.layers.byId(id);
  final painting = layer == null ? null : _paintingRowOf(cut, layer);
  return painting != null &&
      _celOf(layer!, painting.base, frameIndex) == null;
}

/// Whether a row's own nodes [filmTreeOf] hands on from the cut before an
/// edit are resolved anew each time and held to the kept ones — set by the
/// test suite, so an input of a row that [_rowReads] does not name throws
/// in whichever test moves it, as [debugCheckFrameStanding] does for a
/// frame's key.
bool debugCheckFilmRowsKept = false;

/// How many rows' own nodes the film has resolved ([_FilmRows]) — the work
/// an edit hands on, read by the test that pins it.
@visibleForTesting
int get debugFilmRowsResolved => _filmRowsResolved;

int _filmRowsResolved = 0;

/// The film's rows of [_cut] ([filmTreeOf]): each row's own nodes by frame
/// ([_ownNodesAt]), and what they were resolved from ([_rowReads]).
final class _FilmRows {
  /// The rows of [_cut], with those [carried] — the cut's before an edit —
  /// holds of a row [_cut] holds still, reading all it read.
  _FilmRows(this._cut, {required _FilmRows? carried}) {
    if (carried == null) {
      return;
    }
    final stack = _stackOf(_cut);
    for (final MapEntry(key: layer, value: kept) in carried._rows.entries) {
      final at = stack.indexOf(layer.id);
      if (at >= 0 &&
          identical(_cut.layers[at], layer) &&
          _readAlike(kept.reads, _rowReads(_cut, layer))) {
        _rows[layer] = (reads: kept.reads, byFrame: kept.byFrame, handed: true);
      }
    }
  }

  final Cut _cut;

  final Map<
    Layer,
    ({
      List<Object?> reads,
      Map<int, List<CompositeNode<CutFrameCompositeRow>>> byFrame,
      bool handed,
    })
  >
  _rows = Map.identity();

  List<CompositeNode<CutFrameCompositeRow>> ownNodesOf(
    Layer layer,
    int frameIndex,
  ) {
    final row = _rows[layer] ??= (
      reads: _rowReads(_cut, layer),
      byFrame: {},
      handed: false,
    );
    final kept = row.byFrame[frameIndex];
    if (kept == null) {
      _filmRowsResolved += 1;
      return row.byFrame[frameIndex] = _ownNodesAt(_cut, layer, (
        frameIndex: frameIndex,
        foldBufferedFolders: false,
        liveLayerId: null,
      ));
    }
    assert(
      !debugCheckFilmRowsKept ||
          !row.handed ||
          _laidAlike(
            kept,
            _ownNodesAt(_cut, layer, (
              frameIndex: frameIndex,
              foldBufferedFolders: false,
              liveLayerId: null,
            )),
          ),
      'row ${layer.id} of ${_cut.id} at frame $frameIndex was handed on '
      'from the cut before an edit, and resolves otherwise now — an input '
      'of the row that _rowReads does not name moved',
    );
    return kept;
  }
}

/// What [layer]'s own nodes in [cut] are resolved from besides the row and
/// the frame ([_ownNodesAt]): the paper, whether it is one picture, the base
/// it rides ([_paintingRowOf]) and each folder above it. Every other input
/// is a field of one of these rows.
///
/// ⛔Not named, as neither can move while these stand (🔬each was a
/// mutant no test could tell, F-620): the row whose fx it wears — the row
/// itself or that base ([fxCarrierOf]), by the base's kind
/// (`ridesTheConte`); and whether a folder above it buffers — on this
/// route a folder that buffers folds nothing into its members
/// ([resolveFolderChainAt]), and one that does not has nothing to fold:
/// no isolating blend and its whole strength
/// ([folderNeedsCompositeBuffer]).
List<Object?> _rowReads(Cut cut, Layer layer) => [
  cut.canvasSize,
  isOnePicture(cut, layer),
  _paintingRowOf(cut, layer)?.base,
  ..._stackOf(cut).folders.ancestryOf(layer.folderId),
];

/// Whether [a] and [b] are what a row was resolved from both times: its
/// rows the very same, all else equal.
bool _readAlike(List<Object?> a, List<Object?> b) => listsMatch(
  a,
  b,
  (was, now) => identical(was, now) || (was is! Layer && was == now),
);

/// Whether [a] and [b], a row's own nodes ([_rowNodes]), lay alike.
bool _laidAlike(
  List<CompositeNode<CutFrameCompositeRow>> a,
  List<CompositeNode<CutFrameCompositeRow>> b,
) => listsMatch(
  a,
  b,
  (wasNode, nowNode) => switch ((wasNode, nowNode)) {
    (
      CompositeLeaf(payload: final CutFrameCompositeEntry was),
      CompositeLeaf(payload: final CutFrameCompositeEntry now),
    ) =>
      identical(was.layer, now.layer) &&
          // By its value: a movie's cel is the held cel copied anew at each
          // asking ([resolveExposedFrameAt]). Which layer of the cel it is
          // goes by it too: they stand in the cel's own order.
          was.frame == now.frame &&
          was.opacity == now.opacity &&
          was.blendMode == now.blendMode &&
          was.placement == now.placement &&
          listEquals(was.effects, now.effects),
    (
      CompositeCelNumber(on: final wasOn, letters: final wasLetters),
      CompositeCelNumber(on: final nowOn, letters: final nowLetters),
    ) =>
      wasLetters == nowLetters && _laidAlike([wasOn], [nowOn]),
    (
      final CompositeGroup<CutFrameCompositeRow> was,
      final CompositeGroup<CutFrameCompositeRow> now,
    ) =>
      was.opacity == now.opacity &&
          was.blendMode == now.blendMode &&
          was.tint == now.tint &&
          // A row's one picture lies where what it holds does.
          listEquals(was.effects, now.effects) &&
          _laidAlike(was.children, now.children),
    // A row's own nodes lie over the rows below it, never hold them
    // ([CompositePassing.without]).
    (
      final CompositePassing<CutFrameCompositeRow> was,
      final CompositePassing<CutFrameCompositeRow> now,
    ) =>
      was.opacity == now.opacity && _laidAlike(was.members, now.members),
    // A cel's layer clipped to the one under it.
    (
      final CompositeClip<CutFrameCompositeRow> was,
      final CompositeClip<CutFrameCompositeRow> now,
    ) =>
      was.opacity == now.opacity &&
          was.blendMode == now.blendMode &&
          _laidAlike([was.base], [now.base]) &&
          _laidAlike(was.scope, now.scope),
    (
      CompositeOpaque(of: final wasOf),
      CompositeOpaque(of: final nowOf),
    ) =>
      _laidAlike([wasOf], [nowOf]),
    _ => false,
  },
);

/// How many trees have been laid ([resolveCutFrameCompositeTree]) — the
/// work [filmTreeOf] keeps, read by the tests that pin it.
@visibleForTesting
int get debugCompositeTreesLaid => _compositeTreesLaid;

int _compositeTreesLaid = 0;

/// [layer]'s own nodes in [cut]'s tree at [at] ([_rowNodes]) — none where
/// it draws nothing there ([_resolveLayerNode]).
List<CompositeNode<CutFrameCompositeRow>> _ownNodesAt(
  Cut cut,
  Layer layer,
  ({int frameIndex, bool foldBufferedFolders, LayerId? liveLayerId}) at,
) => switch (_resolveLayerNode(cut, layer, at)) {
  final row? => _rowNodes(
    cut,
    layer,
    row,
    asOnePicture: isOnePicture(cut, layer),
  ),
  null => const [],
};

/// [row] — [layer]'s, at a frame, or a ghost of it — as its nodes in a
/// tree, bottom → top: its picture, and the letters of a cel number its
/// chain writes ([celNumberedRow]) — the picture of a cel of several layers
/// by them ([CelLaid]).
List<CompositeNode<CutFrameCompositeRow>> _rowNodes(
  Cut cut,
  Layer layer,
  CutFrameCompositeRow row, {
  required bool asOnePicture,
}) => celNumberedRow(
  paint: (
    opacity: row.opacity,
    blendMode: row.blendMode,
    effects: row.effects,
    tint: switch (row) {
      CutFrameCompositeGhost(:final tint) => tint,
      CutFrameCompositeEntry() || CutFrameCompositeLiveRow() => null,
    },
  ),
  rowOf: row.withPaint,
  writingOf: () => celNumberWriting(
    row: layer,
    drawing: switch (row) {
      CutFrameCompositeEntry(:final frame) => frame,
      // Drawn on where nothing is exposed yet: the drawing the pen
      // makes, which is born unnamed.
      CutFrameCompositeLiveRow() => null,
      // The drawing it ghosts, as the screen names it at its frame.
      CutFrameCompositeGhost(:final frameId) => layer.frameById(frameId),
    },
  ),
  paper: cut.canvasSize,
  asOnePicture: asOnePicture,
  cel: _celLaid(layer, row),
  placement: switch (row) {
    CutFrameCompositeEntry(:final placement) => placement,
    CutFrameCompositeGhost() || CutFrameCompositeLiveRow() => null,
  },
);

/// The layers of the cel [row] shows, [layer]'s — null where it is one of
/// one plain layer, as nearly every cel is, or none at all.
CelLaid<CutFrameCompositeRow>? _celLaid(
  Layer layer,
  CutFrameCompositeRow row,
) => switch (row) {
  CutFrameCompositeEntry(:final frame) => celLaid(layer: layer, frame: frame),
  CutFrameCompositeGhost(:final frameId, :final frameIndex) => switch (layer
      .frameById(frameId)) {
    final frame? when !frame.layers.isPlain => CelLaid(
      layers: frame.layers,
      layerOf: (number, paint, _) => CutFrameCompositeGhost(
        layer: layer,
        frameId: frameId,
        celLayer: number,
        frameIndex: frameIndex,
        opacity: paint.opacity,
        tint: paint.tint,
        blendMode: paint.blendMode,
        effects: paint.effects,
      ),
      blendOf: (row) => row.blendMode,
      asClipBase: _asClipBase,
    ),
    _ => null,
  },
  CutFrameCompositeLiveRow() => null,
};

/// Whether the layers of the cel [layer] shows in [cut] at [frameIndex] lie
/// among the rows, each by its own blend — nothing the row or the cel is
/// laid with makes one picture of them first ([passesThrough], [CelLaid]).
/// Their strengths do not: at any they are mixed with what lies below.
bool celPassesAt(Cut cut, Layer layer, int frameIndex) {
  final cel = resolveExposedFrameAt(layer, frameIndex);
  return cel != null &&
      !cel.layers.isPlain &&
      cel.layers.laying.blendMode == LayerBlendMode.normal &&
      cel.layers.laying.layerColor == null &&
      passesThrough((
        opacity: 1,
        blendMode: layer.blendMode,
        effects: rowEffectsAt(cut, layer, frameIndex),
        tint: null,
      ));
}

/// [frame]'s layers as [layer]'s entries lay them ([CelLaid]) — null for a
/// cel of one plain layer.
CelLaid<CutFrameCompositeRow>? celLaid({
  required Layer layer,
  required Frame frame,
}) => frame.layers.isPlain
    ? null
    : CelLaid(
        layers: frame.layers,
        layerOf: (number, paint, placement) => CutFrameCompositeEntry(
          layer: layer,
          frame: frame,
          celLayer: number,
          opacity: paint.opacity,
          blendMode: paint.blendMode,
          effects: paint.effects,
          placement: placement,
        ),
        blendOf: (row) => row.blendMode,
        asClipBase: _asClipBase,
      );

/// [nodes] of [cut]'s frame [frameIndex] with each whose own chain reads
/// rows of the cut — a camera lens blur's blur map (🗣️I-132-Q16 a) —
/// reading them ([withTheRowsTheyRead]): each as it draws there by itself
/// ([_rowAsRead]), a ghost's at the frame its peg reaches — a ghost shows
/// what the screen shows there (I-8-Q5). [liveLayerId] as
/// [resolveCutFrameCompositeTree]'s.
List<CompositeNode<CutFrameCompositeRow>> readingTheirRows(
  List<CompositeNode<CutFrameCompositeRow>> nodes, {
  required Cut cut,
  required int frameIndex,
  required LayerId? liveLayerId,
}) => _readingTheirRows(
  nodes,
  cut,
  (row) => _rowAsRead(
    cut,
    row,
    frameIndex: frameIndex,
    liveLayerId: liveLayerId,
  ),
);

/// [readingTheirRows], each row read as [drawnAsRead] draws it — but for a
/// ghost, which reads [cut]'s at its own frame.
List<CompositeNode<CutFrameCompositeRow>> _readingTheirRows(
  List<CompositeNode<CutFrameCompositeRow>> nodes,
  Cut cut,
  List<CompositeNode<CutFrameCompositeRow>>? Function(LayerId row) drawnAsRead,
) => withTheRowsTheyRead(
  nodes,
  effectsOf: (row) => row.effects,
  drawnOf: (row, by) => switch (by) {
    CutFrameCompositeGhost(frameIndex: final at) => _rowAsRead(
      cut,
      row,
      frameIndex: at,
      liveLayerId: null,
    ),
    _ => drawnAsRead(row),
  },
);

/// Row [id] of [cut] at [frameIndex] as a chain that reads it reads it: as
/// it draws there by itself ([layerDrawingAt]) — where it lies
/// (🗣️I-132-Q21 a), its eye not asked (🗣️I-132-Q23 a), at its own strength
/// (🗣️I-132-Q24 b), on nothing, so in no blend — and naming no row of its
/// own (🗣️I-132-Q22 a). Nothing where it exposes no cel, save the row
/// drawn on ([liveLayerId]); a folder as what it holds ([_folderAsRead]);
/// null for no row of the cut or one that paints nothing of its own, which
/// reads as none.
List<CompositeNode<CutFrameCompositeRow>>? _rowAsRead(
  Cut cut,
  LayerId id, {
  required int frameIndex,
  required LayerId? liveLayerId,
}) {
  final layer = cut.layers.byId(id);
  if (layer != null && layer.kind.groupsLayers) {
    return _folderAsRead(
      cut,
      layer,
      frameIndex: frameIndex,
      liveLayerId: liveLayerId,
    );
  }
  final drawing = layer == null
      ? null
      : layerDrawingAt(cut: cut, layer: layer, frameIndex: frameIndex);
  if (layer == null || drawing == null) {
    return null;
  }
  final (:frame, :render) = drawing;
  final effects = [for (final effect in render.effects) effect.namingNoRow];
  final row = switch (frame) {
    final frame? => CutFrameCompositeEntry(
      layer: layer,
      frame: frame,
      opacity: render.opacity,
      placement: render.placement,
      effects: effects,
    ),
    null when layer.id == liveLayerId => CutFrameCompositeLiveRow(
      layer: layer,
      render: (
        opacity: render.opacity,
        blendMode: LayerBlendMode.normal,
        placement: render.placement,
        effects: effects,
      ),
    ),
    null => null,
  };
  return row == null
      ? const []
      : _rowNodes(cut, layer, row, asOnePicture: false);
}

/// Folder [folder] of [cut] at [frameIndex] as a chain that reads it reads
/// it: what it holds composed as it composes it, its own strength and
/// chain on that (🗣️I-132-Q25 a 「폴더는 안의 행들을 합친 그림으로 읽는다」)
/// — and otherwise as a row is read ([_rowAsRead]): under the poses of the
/// folders above it and none of their strength, blend, colour, chain or
/// eye, its own eye not asked, on nothing, so in no blend, and naming no
/// row, it or any row it holds (one level).
///
/// The cut's one tree laid ([resolveCutFrameCompositeTree]) with every row
/// but the folder's hidden: the stack's structure as it stands, so a row it
/// holds that rides a base outside it rides it still (a base's eye never
/// reaches its attach rows). The folder and those above it pass through
/// and clip nowhere, nor does a row hidden, so none buffers but for what
/// the folder's own strength and chain ask ([folderNeedsCompositeBuffer]).
List<CompositeNode<CutFrameCompositeRow>> _folderAsRead(
  Cut cut,
  Layer folder, {
  required int frameIndex,
  required LayerId? liveLayerId,
}) {
  final above = {
    for (final layer in _stackOf(cut).folders.ancestryOf(folder.folderId))
      layer.id,
  };
  final held = {
    for (final layer in _stackOf(cut).folders.subtreeMembersOf(folder.id))
      layer.id,
  };
  Layer alone(Layer layer) {
    final namingNone = layer.namingRows((_) => null);
    if (layer.id == folder.id) {
      return namingNone.copyWith(
        isVisible: true,
        blendMode: LayerBlendMode.passThrough,
        clipsToBelow: false,
      );
    }
    if (above.contains(layer.id)) {
      return layer.copyWith(
        isVisible: true,
        opacity: 1,
        blendMode: LayerBlendMode.passThrough,
        clipsToBelow: false,
        matte: null,
        layerColor: null,
        effects: const [],
        transformTrack: layer.transformTrack.copyWith(
          opacity: PropertyTrack<double>(),
        ),
      );
    }
    return held.contains(layer.id)
        ? namingNone
        : namingNone.copyWith(isVisible: false, clipsToBelow: false);
  }

  return resolveCutFrameCompositeTree(
    cut: cut.copyWith(layers: [for (final layer in cut.layers) alone(layer)]),
    frameIndex: frameIndex,
    liveLayerId: liveLayerId,
  );
}

/// [ghosts] of [cut]'s frame [frameIndex] by themselves, each onion row's in
/// stack order: what a picture of the screen lays over its frame where they
/// lie on top — the tree `EditingCanvas.ghostsOverAt` stacks, and a file of
/// the frame as it is shown (`ExportFrameRenderer.renderAsShown`) — each
/// as it is laid in place ([_rowNodes]).
List<CompositeNode<CutFrameCompositeRow>> ghostsAlone({
  required Cut cut,
  required int frameIndex,
  required Iterable<CutFrameCompositeGhost> ghosts,
}) => readingTheirRows(
  [
    for (final ghost in ghosts)
      ..._rowNodes(cut, ghost.layer, ghost, asOnePicture: false),
  ],
  cut: cut,
  frameIndex: frameIndex,
  liveLayerId: null,
);

/// [row] as the base a clip or a matte makes one picture with.
({CutFrameCompositeRow base, double opacity, LayerBlendMode blendMode})
_asClipBase(CutFrameCompositeRow row) => (
  base: row.paintedAsClipBase(),
  opacity: row.opacity,
  blendMode: row.blendMode,
);

/// [node] — [row]'s picture in [cut] at [frameIndex], one picture
/// ([isOnePicture]) — cut by the matte it is shown through
/// ([trackMatteOf]): the matte's row as a chain that reads it reads it, the
/// row drawn on ([liveLayerId]) among them. [node] itself where none cuts
/// it.
CompositeNode<CutFrameCompositeRow> cutByItsMatte(
  Cut cut,
  Layer row,
  CompositeNode<CutFrameCompositeRow> node, {
  required int frameIndex,
  required LayerId? liveLayerId,
}) => _cutByItsMatte(
  cut,
  row,
  node,
  (matte) => _rowAsRead(
    cut,
    matte,
    frameIndex: frameIndex,
    liveLayerId: liveLayerId,
  ),
);

/// [cutByItsMatte], the matte's row read as [drawnAsRead] draws it.
CompositeNode<CutFrameCompositeRow> _cutByItsMatte(
  Cut cut,
  Layer row,
  CompositeNode<CutFrameCompositeRow> node,
  List<CompositeNode<CutFrameCompositeRow>>? Function(LayerId row) drawnAsRead,
) => switch (trackMatteOf(cut.layers, row)) {
  final matte? => mattedBy(
    node,
    matte: drawnAsRead(matte.row) ?? const [],
    by: matte.by,
    asClipBase: _asClipBase,
  ),
  null => node,
};

/// Row [row] of [cut] at [frameIndex] as a chain that reads it reads it
/// ([_rowAsRead]), no row live: what a route that lays a row by itself
/// hands [withTheRowsTheyRead]. Null for no row there.
List<CompositeNode<CutFrameCompositeRow>>? rowAsRead({
  required Cut cut,
  required LayerId row,
  required int frameIndex,
}) => _rowAsRead(cut, row, frameIndex: frameIndex, liveLayerId: null);

/// The frame exposed at [frameIndex]: the drawing block covering the index
/// (same semantics as TimelineController.resolveFrameForLayer — uncovered
/// cells and marks in empty space show nothing). Shared by the composite
/// plan and the composite cache signature so both always agree on what a
/// frame shows.
///
/// A MOVIE kept as a reference answers with the MOVIE CEL of the position
/// ([movieCelFrameId]): its one held cel shows a different picture at every
/// frame of the block. Here, in the visit the composite plan, its signature,
/// the editing stack and export all read — so no route can show a movie
/// another way.
Frame? resolveExposedFrameAt(Layer layer, int frameIndex) {
  final block = coveringDrawingBlockAt(layer.timeline, frameIndex);
  if (block == null) {
    return null;
  }
  final frame = layer.frameById(block.frameId);
  if (frame == null || !isMovieReference(layer)) {
    return frame;
  }
  return frame.copyWith(
    id: movieCelFrameId(
      frame.id,
      movieElapsedAt(layer.mediaReference!, frameIndex - block.startIndex),
    ),
  );
}
