import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A box a press belongs to: a control's (`PressClaim`) or one its drag
/// moves (`HoldsDragVerb`) — what a [PressStrip] shares its room among.
abstract interface class PressedBox implements RenderBox {}

/// A bar of controls whose WHOLE HEIGHT is theirs: a press above, below or
/// between them goes to the one it is nearest, half way to its neighbour.
///
/// 🗣️F-748 (유저 2026-12-23, on an iPad): 「캔버스 알약 줌 확대/축소를
/// 연타하면 제대로 바로바로 반응안하고 씹히거나 느리게 반응할때가있음」. 🔬A
/// pill's button took every press within its own box and none a hair past
/// it (검증/서피스 12-24: twenty of twenty 9 px off the middle, three of
/// twenty at 12), and the bar's ground round it swallowed them, saying
/// nothing. ⇒ 관제 12-24: 「눌리는 자리를 줄 높이만큼 … 보이는 크기와 자리는
/// 그대로이고, 이웃한 버튼끼리는 겹치지 않게 사이를 반씩 … 늘, 한 법으로」.
///
/// Nothing it draws or lays out changes, and what it gives a control is the
/// control's in every way: the press, the hover and its tooltip, and the
/// lift that makes the press a click (`pointerIsStillOnBox`).
///
/// ⛔For a bar that holds controls and inert ground alone. On a row that is
/// itself pressed — a rail's, a list's — the ground between its buttons is
/// the ROW's, and a strip there would take the row's presses from it.
class PressStrip extends SingleChildRenderObjectWidget {
  const PressStrip({super.key, required Widget super.child});

  @override
  RenderPressStrip createRenderObject(BuildContext context) =>
      RenderPressStrip();
}

/// [PressStrip]'s box.
class RenderPressStrip extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      size.contains(position) &&
      super.hitTest(result, position: _given(position) ?? position);

  /// Whether a press at [globalPosition], off [box] itself, is [box]'s: a
  /// strip round it gives it to a point of it.
  static bool gives(RenderBox box, Offset globalPosition) {
    for (var at = box.parent; at != null; at = at.parent) {
      if (at is RenderPressStrip) {
        final position = at.globalToLocal(globalPosition);
        final given = at.size.contains(position) ? at._given(position) : null;
        return given != null &&
            box.size.contains(box.globalToLocal(at.localToGlobal(given)));
      }
    }
    return false;
  }

  /// Where a press at [position] lands: the point nearest there of the
  /// control nearest there, its own place on one — null where none is near.
  ///
  /// Near is within half the strip's height to the side, so the wide end of
  /// a bar is nobody's.
  Offset? _given(Offset position) {
    Offset? nearest;
    var least = Offset(size.height / 2, double.infinity);
    void ask(RenderObject child) {
      if (child is PressedBox && child.hasSize && !child.size.isEmpty) {
        final box = MatrixUtils.transformRect(
          child.getTransformTo(this),
          Offset.zero & child.size,
        );
        final inside = box.deflate(
          box.shortestSide < 2 * _edge ? box.shortestSide / 2 : _edge,
        );
        final at = Offset(
          position.dx.clamp(inside.left, inside.right),
          position.dy.clamp(inside.top, inside.bottom),
        );
        final off = Offset(
          (position.dx - at.dx).abs(),
          (position.dy - at.dy).abs(),
        );
        if (off.dx < least.dx || off.dx == least.dx && off.dy < least.dy) {
          least = off;
          nearest = at;
        }
      }
      child.visitChildren(ask);
    }

    visitChildren(ask);
    return nearest;
  }

  /// How far inside a control's edge the press it is given lands: on the
  /// edge itself is off the box, to its right and at its foot.
  static const double _edge = 0.5;
}
