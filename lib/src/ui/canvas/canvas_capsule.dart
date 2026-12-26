import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../timeline/axis_turn.dart' show alongBox;
import '../widgets/live_sheet.dart';
import '../widgets/still_raster.dart';
import '../widgets/superellipse_clip.dart';

/// One floating control surface on the canvas: opaque, superellipse,
/// ringed in the backdrop — the view pill, the panbars, the transport (a
/// book's page turner in its place), and the pill a canvas verb wears
/// (`CanvasTargetPill`).
///
/// ↩️It was the canvas panel's own (`_capsule`) until the transform box's
/// 확정/취소 had to wear it too (I-79, 유저 2026-10-06: 「캔버스 내부 알약은
/// 다른곳에서도 쓰니 공용화. 예를들어 변형도구 체크버튼도 이 공용화된거
/// 쓰도록」).
///
/// ↩️Opaque on a docked panel too. Its capsules were see-through for a
/// day (F-209, 유저 2026-09-28), and the user took that back (09-30:
/// 「알약 반투명하지말자. 원복. 대신 판정을 알약까지 포함해서 판정」),
/// leaving a see-through pill to us only if it costs nothing
/// (「굽기가능하거나 성능변화없으면」). It does not: the pill faded WHOLE is
/// a group opacity, one more offscreen pass on every frame the canvas
/// under it moves (Impeller keeps no raster cache) — and with the framing
/// out from under the pill (`pillBandIn`) nothing framed lies under it.
///
/// 🚨IT WEARS NO LINE ROUND IT, NOR A SHADOW — it, a strip's pill, the
/// region, a panel and a docked lane alike. 🗣️F-750 (유저 2026-12-26):
/// 「테두리는 없음으로 가자. 평면적이고 깔끔/심플해서 좋네」, and of one that
/// lies on its own colour: 「배경이랑 색 겹쳐서 시인성 떨어져도되」. ↩️A ring
/// in the backdrop went round each, for the pasteboard beside it is a colour
/// the user chooses and no fill of ours is sure to contrast with it.
///
/// Each is a region of its own ([StillRaster]): the canvas under it may
/// never come from an image, so its dock holds none, but a capsule is
/// chrome lying on the canvas, and every frame of a stroke drew all of
/// them for nothing. [StillRaster]'s class doc has the run.
///
/// 🚨ITS GROUND IS PAINTED AROUND ITS REGION, AND A SHEET LIES ON IT
/// ([LiveSheet]) — the tool strips' law (card a-hover-in-a-capsule-or-a-
/// dock-takes-the-regions-image-again, 2026-11-23): what a pointer lights
/// on its faces is drawn live on the sheet, and the region keeps its one
/// image. ⛔Not the ground in the region with the sheet over it: the sheet
/// cuts the region's image into two parts, the ground's and the rows', and
/// every frame the canvas under it moves draws both — the ground's part a
/// draw of the image the capsule's whole size, where the ground painted
/// around it is two fills of one colour in the picture that holds the
/// capsule. One law with the strips, and no part of the image for what is
/// one colour. ↩️The ground was in the region, so a pointer passing over
/// the view pill took its image again at each face it lit.
///
/// 🗣️a-live-dock-frame-costs-a-whole-draw-Q10 (유저 2026-11-08, 2: 「그림 안의
/// 자르기를 『자르지 않고 그 모양으로 칠하는』 그리기로 다시 짠다」): so what it
/// holds is not clipped to its corner ([SuperellipseClip]) — the pills' rows
/// lie inside it, and a panbar's thumb is the capsule's own shape; a pointer
/// still meets its corner ([SuperellipseHit]). ⛔But [clipped]: the one
/// whose content reaches into the corner keeps the clip.
class CanvasCapsule extends StatelessWidget {
  const CanvasCapsule({
    super.key,
    required this.keyValue,
    required this.child,
    this.width,
    this.height,
    this.clipped = false,
  });

  /// A pill of bar buttons (`AppIconButtonSize.bar`): its height, and the
  /// room its row leaves at each end — the view pill's, and the one a
  /// canvas verb wears, so the two are one thing to the eye.
  static const double barPillHeight = 28;
  static const double barPillEnd = 4;

  /// How far a capsule floating on the canvas sits in from the window's
  /// edge, and from the capsule beside it.
  ///
  /// ONE number for the pill, both panbars and the brush's bar (유저, R4 #5:
  /// 그 패딩거리 다 통일되있는거 맞나? 통일하고, 지금보다 좀 더 가깝게). It
  /// already was one number — the three land within half a pixel of each
  /// other at every panel width, which is what `brush_canvas_panel_test`
  /// pins — so the horizontal bar reading as further out was the capsule
  /// around it being 14px tall against the pill's 52, not the gap. The gap
  /// itself moved 8 → 6.
  static const double margin = 6;

  final String keyValue;
  final Widget child;
  final double? width;
  final double? height;

  /// Whether what it holds reaches into its corner and is clipped there —
  /// the transport's: its playhead stands 3px past its track, and at the
  /// first and the last frame the tip of it lies in the corner of a
  /// transport tall enough to show the range (🔬11-08, the test raster:
  /// 150~187/255 past the corner at 1×, 1.5× and 2×; without the range
  /// row 0~1).
  final bool clipped;

  @override
  Widget build(BuildContext context) {
    // The corner follows the SHORT axis, the way every control's does. A
    // capsule with neither axis stated would ask for an infinite radius, so
    // the fallback is the app's smallest corner rather than a crash.
    //
    // 🗣️F-750 (유저 2026-12-25): a pill of bar buttons ends in half circles,
    // as a strip's does (`StripPill`) — its buttons are circles. What holds
    // bars and thumbs keeps the control's corner.
    final short = math.min(width ?? double.infinity, height ?? double.infinity);
    final shape = height == barPillHeight
        ? AppShapes.container(barPillHeight / 2)
        : short.isFinite
        ? AppShapes.control(short)
        : AppShapes.container(AppShapes.wellRadius);
    final held = SizedBox(width: width, height: height, child: child);
    return DecoratedBox(
      key: ValueKey<String>(keyValue),
      decoration: ShapeDecoration(
        color: Theme.of(context).colorScheme.surface,
        shape: shape,
      ),
      child: StillRaster(
        debugLabel: 'capsule:$keyValue',
        child: LiveSheet(
          child: clipped
              ? SuperellipseClip(shape: shape, child: held)
              : SuperellipseHit(shape: shape, child: held),
        ),
      ),
    );
  }
}

/// A pill of bar controls lying on the canvas: [children] side by side along
/// [axis] in a [CanvasCapsule], as long as they are — what a canvas verb
/// wears (`CanvasTargetPill`), the canvas's warning (`UnreadCelsPill`), and
/// the frame panels' shared verbs, stood up on a side edge (I-228).
class CanvasBarPill extends StatelessWidget {
  const CanvasBarPill({
    super.key,
    required this.keyValue,
    required this.children,
    this.axis = Axis.horizontal,
  });

  final String keyValue;
  final Axis axis;

  /// Bar buttons (`AppIconButtonSize.bar`), the view pill's.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => CanvasCapsule(
    keyValue: keyValue,
    width: axis == Axis.vertical ? CanvasCapsule.barPillHeight : null,
    height: axis == Axis.horizontal ? CanvasCapsule.barPillHeight : null,
    child: Flex(
      direction: axis,
      mainAxisSize: MainAxisSize.min,
      children: [
        alongBox(axis, CanvasCapsule.barPillEnd),
        ...children,
        alongBox(axis, CanvasCapsule.barPillEnd),
      ],
    ),
  );
}
