import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// The draw-through wrap of a view a cel is drawn on in (R3 ⑩) — the canvas's,
/// posed as its row is, and a sheet's, laid as its window is
/// (`SheetWindow.viewLaidBy`): the view is painted posed by [transform], and
/// a press anywhere on the wrap's own box comes back through the same matrix
/// into the cel's own pixels.
///
/// 🚨A PRESS IS NOT BOUNDED BY THE VIEW'S OWN BOX, POSED (F-737, 유저
/// 2026-12-20: 「변형fx로 이동함 … 25%에서는 선 그려지는데 50%에서는
/// 안그려짐」 · 「기준점이랑 위치 꽤 크게 조절했는데, 그런게 이유일지도」).
/// A Flutter `Transform` hit-tests its child where the press lands in the
/// child's own space, and the child takes it only inside its box — the
/// screen, unposed. A row moved far shows its picture where its own place
/// is off that box: the press mapped back landed outside it and the pen
/// drew nothing. The move is a screen distance times the zoom, so it fit at
/// 25% and not at 50%. ↩️A test said a press outside the posed box starts
/// no stroke (R3, 2026-07-10) — Flutter's behaviour written down, never a
/// law anyone asked for. Here what holds the wrap bounds the press — its
/// box is the view's —, and the child is asked at the nearest point of its
/// own box: what it is handed is the press through the matrix as it is (a
/// pointer event reaches a target by the transform the hit test recorded,
/// never by where it was asked).
///
/// A matrix with no inverse — a row scaled to nothing — takes no press:
/// there is no pixel under the pen.
class DrawThroughTransform extends SingleChildRenderObjectWidget {
  const DrawThroughTransform({
    super.key,
    required this.transform,
    super.child,
  });

  final Matrix4 transform;

  @override
  RenderDrawThrough createRenderObject(BuildContext context) =>
      RenderDrawThrough(transform);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderDrawThrough renderObject,
  ) => renderObject.transform = transform;
}

/// [DrawThroughTransform]'s render object.
class RenderDrawThrough extends RenderTransform {
  RenderDrawThrough(Matrix4 transform)
    : _matrix = transform.clone(),
      super(transform: transform);

  Matrix4 _matrix;

  @override
  set transform(Matrix4 value) {
    _matrix = value.clone();
    super.transform = value;
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final child = this.child;
    if (child == null || child.size.isEmpty) {
      return false;
    }
    return result.addWithPaintTransform(
      transform: _matrix,
      position: position,
      hitTest: (result, at) =>
          child.hitTest(result, position: _within(at, child.size)),
    );
  }

  /// [at] moved as little as it takes to stand in a box of [size].
  static Offset _within(Offset at, Size size) => Offset(
    at.dx.clamp(0, math.max(0, size.width - _edge)).toDouble(),
    at.dy.clamp(0, math.max(0, size.height - _edge)).toDouble(),
  );

  /// Off the far edge by this much: a box holds its left and top, not its
  /// right and bottom.
  static const _edge = 1 / 1024;
}
