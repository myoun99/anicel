import 'dart:ui' show Offset;

import '../widgets/handle_mark.dart';
import 'box_chrome.dart' show SelectionTransformChrome, boxCrossFootprint;

/// What a press on a transform box takes hold of.
enum BoxPress {
  /// A cross — the centre a turn and a scale keep still, or a point of an
  /// effect's own ([BoxPressHit.handle] says which).
  anchor,

  /// One of an effect's marks ([BoxPressHit.handle] says which).
  mark,

  /// One of the box's handles ([BoxPressHit.handle] says which).
  handle,

  /// The end of a path's handle at a key — its tangent (I-89 ④;
  /// [BoxPressHit.handle] says which).
  tangent,

  /// Inside the box: the move.
  inside,

  /// Outside the box, on stage: the turn.
  turn,
}

/// Where a press landed on a box, and which handle or cross when it is one
/// — -1 where it is neither.
typedef BoxPressHit = ({BoxPress press, int handle});

/// Where [press] lands on a box — the ONE order every box on the canvas
/// keeps (F-222, 「조작마저도 통일」): the cross, then a handle, then a
/// path's tangent, then the inside, and outside is the turn. Null when it
/// lands on none of them.
///
/// [crosses] is empty for a box that wears no cross, [handles] for one
/// that does not scale, [tangents] empty for one whose path is not bent at
/// hand (I-89 ④ — a row's position keys), and [turns] false for one that
/// does not turn — a box offers what its value can take (R5 #10). The
/// tangents are drawn under the handles and the cross, so they are taken
/// after them; the last drawn of two that overlap, first — as of two
/// crosses, an effect's points'.
///
/// ⚠️THE CROSS IS ON TOP, SO IT IS GRABBED FIRST. It is painted over
/// everything else, and 「what you see is what you grab」 is the only rule
/// that survives the user dragging it onto a scale handle — which nothing
/// stops them doing, because nothing clamps it.
///
/// 🚨★★★**AND WHAT YOU DO NOT SEE, YOU DO NOT GRAB** (F-262, 유저
/// 2026-10-02: 「보이는 만큼 존재하도록」). The cross is taken on what the
/// chrome draws of it ([boxCrossFootprint]), a handle and a knob in the box
/// the hand turns them as big as (H79, [handleMarkTakes]) — and nowhere
/// round them: a press beside one is the move or the turn that lives there.
///
/// 🚨★★★**OUTSIDE THE BOX IS THE ROTATION.** 유저 2026-09-22: 「우선
/// **사각형 밖 조작은 회전으로 통하도록**. 지금 있는 **회전 꼭짓점은
/// 잔재 싹 삭제**하고. 사각형 내부 조작은 지금처럼 위치이동」.
///
/// ↩️A knob stuck out of the top edge and was hit-tested first. It is gone
/// with everything that drew it — the lever, the circle, the offsets that
/// placed it — because a whole half-plane is a bigger target than a 5px
/// circle and needs no aiming.
///
/// ⚠️On stage only ([onStage]). Off the pasteboard the press is not the
/// box's at all — for every box, a row's as much as the transform tool's
/// (F-222-box-Q6 「페이스트보드 안 — 변형 도구와 같게」).
BoxPressHit? boxPressAt(
  Offset press, {
  required List<Offset> crosses,
  required List<Offset> handles,
  List<({HandleMarkShape shape, Offset at})> marks = const [],
  required bool Function(Offset press) inside,
  required bool Function(Offset press) onStage,
  List<Offset> tangents = const [],
  bool turns = true,
}) {
  for (var index = crosses.length - 1; index >= 0; index -= 1) {
    if (boxCrossFootprint(crosses[index]).contains(press)) {
      return (press: BoxPress.anchor, handle: index);
    }
  }
  for (final (index, (:shape, :at)) in marks.indexed) {
    if (handleMarkTakes(shape, at, press)) {
      return (press: BoxPress.mark, handle: index);
    }
  }
  for (var index = 0; index < handles.length; index += 1) {
    if (handleMarkTakes(HandleMarkShape.square, handles[index], press)) {
      return (press: BoxPress.handle, handle: index);
    }
  }
  for (var index = tangents.length - 1; index >= 0; index -= 1) {
    if (handleMarkTakes(HandleMarkShape.disc, tangents[index], press)) {
      return (press: BoxPress.tangent, handle: index);
    }
  }
  if (inside(press)) {
    return (press: BoxPress.inside, handle: -1);
  }
  return turns && onStage(press) ? (press: BoxPress.turn, handle: -1) : null;
}

/// The handle of [chrome] a press at [press] would take — by its place
/// among [SelectionTransformChrome.handles] — through the one order
/// ([boxPressAt]): null where it takes none, the cross drawn over them
/// included.
int? boxHandleAt(SelectionTransformChrome chrome, Offset press) {
  final hit = boxPressAt(
    press,
    crosses: [?chrome.anchor],
    handles: chrome.handles,
    inside: (_) => false,
    onStage: (_) => false,
    turns: false,
  );
  return hit?.press == BoxPress.handle ? hit!.handle : null;
}
