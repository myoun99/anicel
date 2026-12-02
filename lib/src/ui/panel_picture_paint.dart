import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../core/contain_rect.dart';
import 'theme/app_theme.dart' show AppColors;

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
/// (`RowPicture`, I-187), by this one draw.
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
