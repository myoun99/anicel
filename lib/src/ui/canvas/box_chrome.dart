import 'package:flutter/material.dart';

import '../dashed_path.dart';
import '../theme/app_theme.dart';
import '../widgets/handle_mark.dart';

/// The Ctrl+T box chrome in viewport space: the transformed box outline,
/// the scale handles, and the anchor cross.
///
/// ↩️A rotate KNOB used to hang off the top edge on a lever, and both are
/// gone — 유저 2026-09-22: 「**사각형 밖 조작은 회전으로 통하도록.** 지금
/// 있는 **회전 꼭짓점은 잔재 싹 삭제**하고」. A whole half-plane is a
/// bigger target than a five-pixel circle and needs no aiming.
///
/// ⚠️[anchor] is its own field and not a ninth handle: it is drawn as a
/// CROSS and the handles are drawn as squares, so folding it into that
/// list would only make the painter ask which index it was.
typedef SelectionTransformChrome = ({
  List<Offset> box,
  List<Offset> handles,
  Offset? anchor,
});

const double _chromeStroke = 1.5;

/// The cross's arm, from its centre to a tip.
const double _crossArm = 7;

/// What the cross at [at] covers: the box its two arms span — 「십자가크기의
/// 박스」. A cross is too thin a shape to be the target itself.
Rect boxCrossFootprint(Offset at) =>
    Rect.fromCenter(center: at, width: _crossArm * 2, height: _crossArm * 2);

/// A path's handle at a key on screen (I-89 ④, the mock's 5판): the key
/// [at], its knob [ahead] of it and its knob [behind] it — the hand takes
/// either (②), and an end key has the one its segment leaves by. ↩️The
/// end behind was a smaller dot that only followed, while the handle was
/// one tangent and its mirror.
typedef BoxTangentChrome = ({Offset at, Offset? ahead, Offset? behind});

/// Paints [tangents] — each its line through the key ([_paintLineOnAny])
/// and its two knobs in [color], the one ahead over the one behind — in
/// order, the last over the first. The knob [underHand] names — by its
/// place among the knobs so painted — is drawn as big as it is taken
/// ([paintHandleMark]).
void paintBoxTangents(
  Canvas canvas,
  List<BoxTangentChrome> tangents, {
  required Color color,
  int? underHand,
}) {
  var knob = 0;
  for (final (:at, :ahead, :behind) in tangents) {
    final ends = [?behind, ?ahead];
    _paintLineOnAny(canvas, [for (final end in ends) (at, end)], color);
    for (final end in ends) {
      paintHandleMark(
        canvas,
        end,
        shape: HandleMarkShape.disc,
        underHand: knob == underHand,
        fill: Colors.white,
        ink: color,
        inkWidth: 2,
      );
      knob += 1;
    }
  }
}

/// Paints [chrome] in [color] — the ONE look every transform box on the
/// canvas wears.
///
/// 🗣️F-222 (유저 2026-09-28): 「변형툴,카메라레이어,트랜스폼등fx … 변형
/// 사각형 ui? 이거 전부 다 다르니까, 싹 하나로 통일하면서 ui개선. 포인트
/// ui는 변형툴의 십자가? 해당 ui나 로직 그대로 사용하면서」. The colour is
/// the box's own question: the transform tool's says whether its session
/// has changed anything, a row's box wears the accent (F-222-box-Q5 「지금의
/// 강조색」). An empty [SelectionTransformChrome.box] draws no outline — the
/// camera's frame is its own line.
///
/// The handles [inHand] names — by their place among [chrome]'s — are
/// filled in the accent where the rest are white: the transform tool's warp
/// point last pressed or written (F-586). Colour alone tells it, as every
/// selection is told. The handle [underHand] names is drawn as big as it is
/// taken ([paintHandleMark]).
void paintBoxChrome(
  Canvas canvas,
  SelectionTransformChrome chrome, {
  required Color color,
  List<int> inHand = const [],
  int? underHand,
}) {
  final stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = _chromeStroke
    ..color = color;

  if (chrome.box.isNotEmpty) {
    canvas.drawPath(Path()..addPolygon(chrome.box, true), stroke);
  }
  for (final (at, handle) in chrome.handles.indexed) {
    paintHandleMark(
      canvas,
      handle,
      shape: HandleMarkShape.square,
      underHand: at == underHand,
      fill: inHand.contains(at) ? AppColors.accent : Colors.white,
      ink: color,
      inkWidth: _chromeStroke,
    );
  }
  final anchor = chrome.anchor;
  if (anchor != null) {
    _paintAnchorCross(canvas, anchor, color);
  }
}

/// A line beside an effect's marks, on screen: closed or open, and how it is
/// dashed — whole, where null.
typedef BoxGuideChrome = ({
  List<Offset> line,
  bool closed,
  DashPattern? dashes,
});

/// The lines beside an effect's marks, each in [color] over white as a
/// path's handle is ([_paintOnAny]).
void paintBoxGuides(
  Canvas canvas,
  List<BoxGuideChrome> guides, {
  required Color color,
}) {
  for (final (:line, :closed, :dashes) in guides) {
    final whole = Path()..addPolygon(line, closed);
    final drawn = dashes == null ? [whole] : dashesAlong(whole, dashes);
    _paintOnAny(color, (paint) {
      for (final path in drawn) {
        canvas.drawPath(path, paint);
      }
    });
  }
}

/// The rotation centre: a cross, drawn LAST so it reads over the box.
///
/// 🗣️유저 2026-09-20 handed CLIP's own as the reference — 「디자인은 별도
/// 스샷 확인해줘. **중앙에 십자가**가 있어」.
///
/// ⛔A cross rather than a dot, and the reason is the job: the user is
/// placing a CENTRE, so the thing has to say exactly which pixel it is
/// on. A filled dot hides that pixel under itself.
void _paintAnchorCross(Canvas canvas, Offset at, Color color) {
  const across = Offset(_crossArm, 0);
  const down = Offset(0, _crossArm);
  _paintLineOnAny(canvas, [
    (at - across, at + across),
    (at - down, at + down),
  ], color);
}

/// [lines] in [color] over white: the artwork beneath can be any colour,
/// and only the pair reads on all of them — what the ants carry it for.
///
/// 🗣️F-738 (유저 2026-12-20): 「핸들 직선이 카메라 오버레이랑 색이
/// 같은경우등이 있어서 핸들 선이 하나도안보임 … 통일하면서 해결」. ↩️A path
/// handle's line was one fixed grey, within four of the grey round the
/// canvas, while the cross at its key was drawn as this.
void _paintLineOnAny(
  Canvas canvas,
  List<(Offset, Offset)> lines,
  Color color,
) => _paintOnAny(color, (paint) {
  for (final (from, to) in lines) {
    canvas.drawLine(from, to, paint);
  }
});

/// What [draw] strokes, in white and in [color] over it.
void _paintOnAny(Color color, void Function(Paint paint) draw) {
  final white = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3
    ..color = Colors.white;
  final ink = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = _chromeStroke
    ..color = color;
  [white, ink].forEach(draw);
}
