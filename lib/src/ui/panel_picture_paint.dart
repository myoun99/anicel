import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../core/contain_rect.dart';
import 'layout/device_grid.dart';
import 'theme/app_theme.dart' show AppColors;
import 'timeline/axis_turn.dart'
    show endAcross, endAlong, rectAlong, startAcross, startAlong;

/// A block's two thin bands' extent across it — at every row height: they
/// never fold. A cut block's (`StoryboardCutBlockVisual.topBand`) and a
/// frame block's in thumbnail mode (I-187), which writes in them.
const double panelBandHeight = 13;

/// The STRIP's slot across a block this [extent] across, block-local — what
/// its two bands leave, where the pictures are drawn ([panelBandHeight]).
/// Both blocks stand where their painter begins across, and that is on the
/// grid: a cut block's row and a big row's paper alike.
///
/// 🚨Its two edges on [grid] ([DeviceGrid.nearest]), as a block's edges
/// along its frames are ([panelSlotIn]). 🗣️F-639 ④ (유저 2026-12-03):
/// 「썸네일이 블록의 위아래 띠보다 미묘하게 삐져나오는데 딱딱 안삐져나오게
/// 근본/구조적으로 해결. 딱딱맞도록」 — a band 13px thick ends a quarter, a
/// half or three quarters into a device pixel at 1.25, 1.5 and 1.75, and the
/// picture drawn after it leaned that pixel its way: one device row of
/// picture in each band (measured 12-03). So a band is as thick as the
/// grid makes 13px, give or take a part of one device pixel.
({double top, double height}) panelStripBandOf(
  double extent, {
  required DeviceGrid grid,
}) {
  final top = grid.nearest(panelBandHeight);
  final bottom = grid.nearest(extent - panelBandHeight);
  return (top: top, height: math.max(0.0, bottom - top));
}

/// How far a strip's matter — its plate and its pictures — stands in from
/// each end of its block and from the start of each of its panels, the
/// band's ground showing there ([panelSlotIn]): a cut block's
/// (`StoryboardCutBlocksPainter`) and a frame block's in thumbnail mode
/// (`TimelineRowBlockPicturesPainter`, I-187 — 「컷 블록과 같은 코드」), by
/// this one law.
///
/// 🗣️cut-blocks-need-a-line-between-them-Q1 (유저 2026-12-02): 「둘 다
/// 1px」 — 「블록 사이에 선을 그리는게 아니라 컷블록의 양 끝, 안의 패널사이에
/// 그린단거임. 하나의 블록으로서 그렇게 완결되도록. 간단하게 말하자면
/// 양끝의 그림소재를 옆으로 1px 이동해서 그 사이로 띠 바탕색이 보이는거마냥」,
/// in the band's own colour (「세로선은 띠랑 동일한 색으로 하면 될거같아.
/// 라벨없음이나 LO나 이런 색라벨 띠」). Two cuts that touch part by 1 + 1
/// = 2px (「어차피 컷은 컷끼리 겹치면 2px될거임」). It is the block's own,
/// inside its plate's clip, so it never runs past the rounded corner
/// (I-187-Q8: 「제대로 그 전까지만 오는 결과가 되도록. 마치 하나의 알약처럼」).
/// ↩️Nothing parted two touching cuts but their bands' colour and corner,
/// nor two panels but the plate a picture left beside it — 「너무 구분
/// 안가는데」.
const double panelPartingWidth = 1;

/// A panel's slot in a block's [strip], whose frames run along [axis]: the
/// stretch [span] covers of it, less a parting at the panel's start and,
/// where the strip ends, one at its end ([panelPartingWidth]) — where its
/// picture is drawn, and where the partings stand. Each panel of a cut
/// block; the one panel of a frame block, which is the whole block (I-187),
/// down an X-sheet's column as across a row (I-187-Q14). No room left is
/// no extent.
///
/// 🚨Its two edges on [grid] ([DeviceGrid.nearest]), each read from the
/// one number the parting beside it is read from ([panelPartingBefore],
/// [panelPartingAtEnd]): a parting and the picture beside it, like two
/// blocks that touch, meet on one device column, or the plate under them
/// shows between them (cut-blocks-need-a-line-between-them, 12-03).
/// ↩️The parting before a panel was the slot's start less a parting,
/// rounded again, and the slot before it ended on its own frames' end:
/// two roundings of one place, a device pixel apart at 1.5 — 101010
/// between a picture and the next parting.
Rect panelSlotIn(
  Rect strip,
  ({double from, double to}) span, {
  required Axis axis,
  required DeviceGrid grid,
}) => _stretchOf(
  strip,
  axis,
  from: grid.nearest(_panelStartIn(strip, span, axis) + panelPartingWidth),
  to: grid.nearest(math.min(span.to, _matterEndIn(strip, axis))),
);

/// The parting before the panel [span] lays in [strip] ([panelSlotIn]):
/// from where the panel begins, where the slot before it ends, to where
/// its own slot begins.
Rect panelPartingBefore(
  Rect strip,
  ({double from, double to}) span, {
  required Axis axis,
  required DeviceGrid grid,
}) {
  final start = _panelStartIn(strip, span, axis);
  return _stretchOf(
    strip,
    axis,
    from: grid.nearest(start),
    to: grid.nearest(start + panelPartingWidth),
  );
}

/// The parting at [strip]'s far end: from where the last slot ends at the
/// latest ([panelSlotIn]) to the strip's end.
Rect panelPartingAtEnd(
  Rect strip, {
  required Axis axis,
  required DeviceGrid grid,
}) => _stretchOf(
  strip,
  axis,
  from: grid.nearest(_matterEndIn(strip, axis)),
  to: grid.nearest(endAlong(axis, strip)),
);

/// Where the panel [span] begins in [strip], along [axis].
double _panelStartIn(
  Rect strip,
  ({double from, double to}) span,
  Axis axis,
) => math.max(span.from, startAlong(axis, strip));

/// Where [strip]'s matter ends at the latest, along [axis]: a parting
/// short of its end.
double _matterEndIn(Rect strip, Axis axis) =>
    endAlong(axis, strip) - panelPartingWidth;

/// [strip]'s stretch [from] → [to] along [axis], all the way across it.
Rect _stretchOf(
  Rect strip,
  Axis axis, {
  required double from,
  required double to,
}) => rectAlong(
  axis,
  along: (from: from, to: to),
  across: (from: startAcross(axis, strip), to: endAcross(axis, strip)),
);

/// Where [image] lands in [slot]: the WHOLE picture, as large as the slot
/// holds it undistorted, in its middle ([containRect]).
///
/// 🗣️F-356 (유저 2026-10-14): 「스토리보드프로처럼 세로 가로 둘다 신경써서
/// 안에 들어가게 … 세로 유지하기 위해 가로 잘리는거 감수하는게아니라 그냥
/// 세로가로 유지하는 방향성으로 그림 자체가 작아지도록」. ↩️It was sized by
/// the ROW's height alone and LEFT-aligned, the slot's clip cutting what
/// ran past: 「a shorter comma shows LESS of it, never a smaller copy of
/// it」 (user, 2026-07-28).
Rect panelPictureIn(Rect slot, ui.Image image) => containRect(
  Size(image.width.toDouble(), image.height.toDouble()),
  slot,
);

/// A picture the panels' store holds, in its [slot] ([panelPictureIn]) —
/// or, while it is still to come ([image] null), the wash the slot waits
/// on: a conte panel's (`StoryboardCutBlocksPainter`) and a big row's cel
/// (`RowPicture`, I-187), by this one draw — a big row hands no picture
/// still to come (`paintRowPicture`, F-639).
///
/// A thumbnail owns its quality on its own paint
/// (`layer_image_draw_contract_test`): smoothed, as a picture shown smaller
/// than its pixels is.
void paintPanelPicture(Canvas canvas, ui.Image? image, Rect slot) {
  if (image == null) {
    // The pending placeholder the empty thumbnail slot used to be.
    canvas.drawRect(slot, Paint()..color = AppColors.washUp);
    return;
  }
  canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    panelPictureIn(slot, image),
    Paint()..filterQuality = FilterQuality.low,
  );
}
