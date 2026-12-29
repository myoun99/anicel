import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/widgets.dart';

/// 🚨★★★**THE ONE MARK A HANDLE WEARS, AND THE ONE BOX A PRESS TAKES IT IN**
/// — the transform box's corners and its path knobs, a lane graph's keys'
/// handles and its box's, the pressure curve's points, a guide's handles.
///
/// 🗣️유저 2026-11-24 (H79): 「변형도구 꼭짓점의 사각형, 일단 범위 더
/// 크게하고, **평소엔 작다가(인식박스크기는 동일) 호버되있거나 조작중에
/// 인식박스크기만큼 커지도록** 조작감 개선. 비슷한 ui다른곳에서도 쓸텐데
/// 겸사겸사 통일하면서 싹다적용」 · 2026-11-25 (H79-Q1 「동그란 점도 같이」 ·
/// H79-Q2 「16px」).
///
/// ↩️F-262 (유저 2026-10-02: 「변형도구의 사각형 공통ui, 꼭짓점이나 십자가
/// 등 작동박스가 보이는것보다 큰거같음. … **보이는 만큼 존재하도록.**
/// 십자가는 물론 복잡한 모양이니 **십자가크기의 박스**」) took a handle only
/// on what was drawn of it, 9px — where before it a disc 32px across had
/// taken it round a square drawn 9px wide — and the guide's and the curve's
/// were 14px 「the nearest within reach」 besides. The cross keeps F-262's
/// box (`boxCrossFootprint`). A press is now taken in
/// [handleGrabSide] whatever is drawn, and what is drawn under the hand IS
/// that box: the two sentences meet, because the moment the hand can take
/// the mark, the mark is as big as what it takes.
///
/// ⚠️What each host keeps is its colours — a guide wears its own, a point
/// in hand the accent — and the order its marks are taken in.
///
/// From the diamond on they are an effect's alone (`EffectMark`): 🗣️유저
/// 2026-12-29, 「손잡이는 최대한 다양하게」 — a mark says by its shape what it
/// carries.
enum HandleMarkShape {
  square,
  disc,

  /// How softly, how far past an edge.
  diamond,

  /// How strong, how high.
  pill,

  /// How many: a disc with a dot in it.
  dotted,

  /// How much of all there is: a strip filled so far.
  strip,

  /// A colour to take off the picture: a disc of the one it holds.
  pick;

  /// What it is drawn in, across and down, for a mark [side] wide.
  Size sizeOf(double side) => switch (this) {
    square || disc || dotted => Size.square(side),
    // Its corners reach as far as a square's sides, and it looks the smaller
    // for it: at rest it goes out to where the two look alike.
    diamond => Size.square(math.min(side * 1.4, handleGrabSide)),
    pill => Size(side * 1.75, side * 0.75),
    strip => Size(handleStripLong, side),
    pick => Size.square(side * 1.5),
  };
}

/// How long a strip is, at rest and under the hand.
const double handleStripLong = 46;

/// What a mark is drawn across at rest — its line on its edge.
const double handleMarkSide = 9;

/// 🗣️H79-Q2 「16px」: what a press takes a mark in, and what the mark is
/// drawn across — its line inside — while the hand is on it.
const double handleGrabSide = 16;

/// The box a press at a mark standing [at] takes it in: what it is drawn in
/// under the hand.
Rect handleGrabBox(
  Offset at, {
  HandleMarkShape shape = HandleMarkShape.square,
}) {
  final size = shape.sizeOf(handleGrabSide);
  return Rect.fromCenter(center: at, width: size.width, height: size.height);
}

/// Whether a press at [press] takes the mark of [shape] standing [at] — in
/// its box, or in the disc that box holds.
bool handleMarkTakes(HandleMarkShape shape, Offset at, Offset press) =>
    switch (shape) {
      HandleMarkShape.square ||
      HandleMarkShape.diamond ||
      HandleMarkShape.pill ||
      HandleMarkShape.strip =>
        handleGrabBox(at, shape: shape).contains(press),
      HandleMarkShape.disc ||
      HandleMarkShape.dotted ||
      HandleMarkShape.pick =>
        (press - at).distance <= shape.sizeOf(handleGrabSide).width / 2,
    };

/// Paints the mark of [shape] standing [at] — filled in [fill], its line in
/// [ink] [inkWidth] wide where there is one — at rest, or across
/// [handleGrabSide] where [underHand]; a strip full as far as [share].
void paintHandleMark(
  Canvas canvas,
  Offset at, {
  required HandleMarkShape shape,
  required bool underHand,
  required Color fill,
  Color? ink,
  double inkWidth = 1.5,
  double share = 0,
}) {
  final side = underHand
      ? handleGrabSide - (ink == null ? 0 : inkWidth)
      : handleMarkSide;
  final paints = [
    Paint()..color = fill,
    if (ink != null)
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = inkWidth
        ..color = ink,
  ];
  final size = shape.sizeOf(side);
  final box = Rect.fromCenter(
    center: at,
    width: size.width,
    height: size.height,
  );
  for (final paint in paints) {
    _drawShape(canvas, shape, box, paint);
  }
  if (ink == null) {
    return;
  }
  switch (shape) {
    case HandleMarkShape.dotted:
      canvas.drawCircle(at, side / 4, Paint()..color = ink);
    case HandleMarkShape.strip:
      _fillStrip(canvas, box.deflate(inkWidth), share, ink);
    case HandleMarkShape.pick:
      _paintPickOver(canvas, at, size.width / 2, inkWidth);
    case HandleMarkShape.square ||
        HandleMarkShape.disc ||
        HandleMarkShape.diamond ||
        HandleMarkShape.pill:
  }
}

/// [shape] itself, in its [box].
void _drawShape(Canvas canvas, HandleMarkShape shape, Rect box, Paint paint) {
  switch (shape) {
    case HandleMarkShape.square:
      canvas.drawRect(box, paint);
    case HandleMarkShape.disc ||
        HandleMarkShape.dotted ||
        HandleMarkShape.pick:
      canvas.drawCircle(box.center, box.width / 2, paint);
    case HandleMarkShape.diamond:
      canvas.drawPath(
        Path()..addPolygon([
          box.topCenter,
          box.centerRight,
          box.bottomCenter,
          box.centerLeft,
        ], true),
        paint,
      );
    case HandleMarkShape.pill || HandleMarkShape.strip:
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, Radius.circular(box.height / 2)),
        paint,
      );
  }
}

/// The strip whose room is [full], full as far as [share].
void _fillStrip(Canvas canvas, Rect full, double share, Color ink) =>
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(full.left, full.top, full.width * share, full.height),
        Radius.circular(full.height / 2),
      ),
      Paint()..color = ink,
    );

/// A white ring inside the line and a small cross on the pixel: whatever
/// colour the disc holds, it reads on it.
void _paintPickOver(Canvas canvas, Offset at, double radius, double inkWidth) {
  final white = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = inkWidth
    ..color = const Color(0xFFFFFFFF);
  const across = Offset(4, 0);
  const down = Offset(0, 4);
  canvas
    ..drawCircle(at, radius - inkWidth, white)
    ..drawLine(at - across, at + across, white)
    ..drawLine(at - down, at + down, white);
}

/// Which of a host's marks the hand is on — the one [takes] answers where a
/// pointer hovers, or the one it answered where the pointer went down,
/// held until the pointer lifts (「호버되있거나 조작중에」).
///
/// ⛔A notifier, not state: a hover is many events a second, and a host
/// that rebuilt for each would re-record what it stands over (the canvas's
/// R4 #3). The host's painter repaints from [builder]'s listenable.
///
/// ⚠️Held from the DOWN: a mark is moved by the drag it was pressed for,
/// and the hand may leave it on the way (a ratio kept, a clamp) — it is
/// still the one in hand. And it is the down's answer that is held: a drag
/// begun off every mark takes none it crosses.
class MarkUnderHand<K extends Object> extends StatefulWidget {
  const MarkUnderHand({required this.takes, required this.builder, super.key});

  /// The mark a press at a point in this widget would take — null for none.
  final K? Function(Offset local) takes;

  final Widget Function(BuildContext context, ValueListenable<K?> underHand)
  builder;

  @override
  State<MarkUnderHand<K>> createState() => _MarkUnderHandState<K>();
}

class _MarkUnderHandState<K extends Object> extends State<MarkUnderHand<K>> {
  final ValueNotifier<K?> _under = ValueNotifier<K?>(null);

  /// The pointer holding [_under] — from its down to its lift.
  int? _holding;

  @override
  void dispose() {
    _under.dispose();
    super.dispose();
  }

  /// What the hand is on now — where this is still in the tree. ⚠️A press
  /// that took this away (a tool switched by it) still has its lift
  /// delivered here: the pointer's path was drawn before.
  void _hear(K? Function() under) {
    if (mounted) {
      _under.value = under();
    }
  }

  void _lifted(int pointer, PointerDeviceKind kind, Offset at) {
    if (pointer != _holding) {
      return;
    }
    _holding = null;
    // A mouse is still over what it let go of; a pen or a finger is gone.
    _hear(() => kind == PointerDeviceKind.mouse ? widget.takes(at) : null);
  }

  /// Where a mouse leaves it: a region in the result wherever it stands —
  /// so a mouse is tracked over all of it — and hit as its child is
  /// (`opaque` with a translucent behavior: `RenderMouseRegion.hitTest`
  /// answers its child's hit, and adds itself all the same).
  ///
  /// ⛔Not `opaque: false`: that is hit NOWHERE, its child's hit included,
  /// so whatever stands under the host took the press as well — 🧪the lane
  /// graph's ground cleared the very key a press on it had picked, and a
  /// press a row's box claimed reached the tool beneath. ↩️A render box of
  /// its own answered so, until the clone ratchet named it beside the
  /// rail's filled slot (`RenderRowControlSurface.hitTest`): the
  /// framework's region says it already.
  @override
  Widget build(BuildContext context) => MouseRegion(
    hitTestBehavior: HitTestBehavior.translucent,
    onExit: (_) {
      if (_holding == null) {
        _hear(() => null);
      }
    },
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerHover: (event) {
        if (_holding == null) {
          _hear(() => widget.takes(event.localPosition));
        }
      },
      onPointerDown: (event) {
        if (_holding != null) {
          return;
        }
        _holding = event.pointer;
        _hear(() => widget.takes(event.localPosition));
      },
      onPointerUp: (event) =>
          _lifted(event.pointer, event.kind, event.localPosition),
      onPointerCancel: (event) =>
          _lifted(event.pointer, event.kind, event.localPosition),
      child: widget.builder(context, _under),
    ),
  );
}
