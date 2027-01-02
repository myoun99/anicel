import 'package:flutter/widgets.dart' show MatrixUtils, Rect;

import '../../models/composite_tree.dart';
import '../../models/layer_effect.dart' show ResolvedLayerEffect;
import '../../services/composite_effect_paint.dart'
    show resolveCompositeEffectPlan;
import '../../services/layer_pose_matrix.dart'
    show LayerPlacement, placementMatrix;
import '../text/cel_number_paint.dart' show celNumberExtent;

/// The CANVAS-SPACE rect a buffer for [node] covers: what of it lies
/// [within] what reads the buffer — the rect each of its rows stands for
/// ([extentOf]) under the row's own placement ([placementOf]), a folder's
/// or an adjustment's the union of its children's, grown by how far its own
/// chain paints past them on [paper] (`extentWithItsReach`, a row's law).
///
/// 🗣️pasteboard-blur-cut-at-row-extent-Q1 (유저 2026-11-08): 「행 범위에 그
/// 행의 번짐을 넣는다」 — of a folder and an adjustment too. ↩️Theirs was
/// the union alone till 2026-12-19, and only what drew the folder itself
/// grew it: a folder's blur was cut on the pasteboard at the paper's edge,
/// and in another folder's chain at its rows' edge — within the paper, where
/// they lay smaller than it (a-folders-blur-is-cut-at-the-papers-edge).
///
/// [within] is the view at the top, and under a folder that folder's own
/// buffer: a blur on the folder reads its buffer past the view, so what
/// lies inside it has to be there too. 🔬A blurred folder holding a
/// buffered one, cut to the view at every depth, put the frame's edge 56
/// levels off (2026-10-13, measured against the camera's old bound).
///
/// 🚨★★★ONE LAW FOR EVERY WALK (card export-folders-and-rows-at-their-extent,
/// 2026-10-13). ↩️The camera bounded a folder by the square that covers its
/// frame at any turn — 2.1× a 2340×1654 canvas, 8.2 Mpx a folder, a
/// convenience of R6a (07-30), nobody's decision — where the editing stack
/// bounded the same folder by what of it is in view. 🔬On the user's film,
/// with a kit that bounded it by the frame alone: a folder cut's picture
/// 129 → 79 ms of GPU, the run 151 → 124 s, the video's bytes the same.
///
/// [extentOf] is the rect a row STANDS FOR, not the part of it that holds
/// the ink ([subtreeCovered] says both): a folder's buffer reaches as far
/// as it did when every image was whole.
///
/// ⛔RECOMPUTED, NEVER ACCUMULATED. A rect that only ever grew would be the
/// high-water mark of everything you had done — the "sticky / containment
/// 매칭 버퍼 rect" the composite plan rejects by name.
Rect subtreeBufferBounds<T>(
  CompositeNode<T> node, {
  required Rect within,
  required Rect Function(T row) extentOf,
  required LayerPlacement? Function(T row) placementOf,
  required Rect paper,
}) => within.intersect(
  subtreeCovered(
    node,
    rowOf: (row) => (
      covered: _whole(extentOf(row)),
      placement: placementOf(row),
    ),
    paper: paper,
  ).stands,
);

/// What a row, a folder or an adjustment covers: the rect it `stands` for,
/// and where of that what it draws lies, its `ink` — past it all is clear.
typedef Covered = ({Rect stands, Rect ink});

/// What a row covers on its own paper, and where it lies.
typedef RowCovered = ({Covered covered, LayerPlacement? placement});

/// What [node] covers, its own chain run: the rect it stands for, as
/// [subtreeBufferBounds] has it, and its ink — each row's as [rowOf] has
/// them, under its own placement, a folder's and an adjustment's of its
/// children's, as far past them as its own chain paints on [paper]
/// ([coveredPastItsChain]). [inSpace] is where what lies at a placement lies
/// in the space [node] is laid in, where that is no canvas.
Covered subtreeCovered<T>(
  CompositeNode<T> node, {
  required RowCovered Function(T row) rowOf,
  required Rect paper,
  LayerPlacement? Function(LayerPlacement? placement) inSpace = _asPlaced,
}) {
  Covered past(Iterable<Covered> held, List<ResolvedLayerEffect> effects) =>
      coveredPastItsChain(_union(held), effects, paper: paper);
  Covered covers(CompositeNode<T> node) => switch (node) {
    CompositeLeaf(:final payload) => switch (rowOf(payload)) {
      (:final covered, :final placement) => _placed(
        covered,
        inSpace(placement),
      ),
    },
    // The letters where they stand on their row's paper, laid as it lies.
    CompositeCelNumber(:final on, :final letters) => _placed(
      _whole(celNumberExtent(letters)),
      inSpace(rowOf(on.payload).placement),
    ),
    // What clips is cut to the base: the base's rect is all of it. And a
    // row its matte cuts shows nowhere past the row.
    CompositeClip(base: final of) ||
    CompositeMatte(node: final of) ||
    // What it reads of a row is read, not drawn: its own rect is all.
    CompositeReadsRows(node: final of) => covers(of),
    // Made opaque, it is there where it was clear.
    CompositeOpaque(:final of) => _whole(covers(of).stands),
    CompositePassing(:final children) ||
    CompositeBackdropBlend(:final children) => _union(children.map(covers)),
    // A cel of several layers, whole in its own space, lying as a row does.
    CompositeGroup(
      :final children,
      :final effects,
      placement: final placement?,
    ) =>
      _placed(
        past([
          for (final child in children)
            subtreeCovered(
              child,
              rowOf: rowOf,
              paper: paper,
              inSpace: (_) => null,
            ),
        ], effects),
        inSpace(placement),
      ),
    CompositeGroup(:final children, :final effects) ||
    CompositeAdjustment(:final children, :final effects) =>
      past(children.map(covers), effects),
  };
  return covers(node);
}

LayerPlacement? _asPlaced(LayerPlacement? placement) => placement;

/// What a row, a folder or an adjustment covers whose own chain is
/// [effects], [held] what it holds covers.
Covered coveredPastItsChain(
  Covered held,
  List<ResolvedLayerEffect> effects, {
  required Rect paper,
}) {
  final chain = resolveCompositeEffectPlan(effects, paper: paper);
  final stands = chain.grown(held.stands);
  return (stands: stands, ink: chain.inkPast(held.ink, stands: stands));
}

Covered _whole(Rect rect) => (stands: rect, ink: rect);

/// [covered] in one, an empty rect adding nothing.
Covered _union(Iterable<Covered> covered) => covered.fold(
  _whole(Rect.zero),
  (union, each) => (
    stands: _both(union.stands, each.stands),
    ink: _both(union.ink, each.ink),
  ),
);

Rect _both(Rect one, Rect other) => other.isEmpty
    ? one
    : one.isEmpty
    ? other
    : one.expandToInclude(other);

/// What is [covered] on a row's paper as the canvas holds it, the row lying
/// at [placement].
Covered _placed(Covered covered, LayerPlacement? placement) {
  if (placement == null) {
    return covered;
  }
  final matrix = placementMatrix(placement);
  return (
    stands: MatrixUtils.transformRect(matrix, covered.stands),
    ink: MatrixUtils.transformRect(matrix, covered.ink),
  );
}
