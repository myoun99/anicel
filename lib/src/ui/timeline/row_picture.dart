import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../core/contain_rect.dart';
import '../../models/layer_id.dart';
import '../canvas/paper_background.dart' show paintAlphaCheckerboard;
import '../theme/app_theme.dart' show AppColors;
import 'berth_row.dart';

/// What a big row shows of the cel it stands on at the cursor: [image]
/// where a picture of it is in hand — null while one is still to come — on
/// a [canvas] of its cut's shape, and whether a cel with pixels stands
/// there at all ([drawn]); none, and the canvas shows the checker alone.
///
/// 🗣️I-187 (유저 2026-12-02): Q3 「R2 — R1 + 그 아래 이 행의 지금 프레임 그림
/// 한 장」 · Q7 「왼쪽에 한 장」 · Q11 E1 「캔버스 크기 체크무늬(TVP 처럼)」.
typedef RowPictureNow = ({ui.Size canvas, ui.Image? image, bool drawn});

/// How far a big row's picture stands clear of its room's edges: on the
/// three-row row, 48 of the 56 under the first line (I-187 card, 12-02 —
/// 「Q3 R2 의 그림은 48px 높이」, the height the answers were drawn at).
const double rowPictureInset = 4;

/// The pictures a rail's big rows show, as its host wires them — one for
/// the rail's life, as its verbs are, so no row is kept by it.
///
/// [at] is [layer]'s row's picture now, for a box [shownHeight] device
/// pixels tall — null for a row that shows no cel (a camera, an SE, a
/// transition, a folder). [noticesFor] says when it may have changed: the
/// cursor moved, a picture of its cut landed or was let go, a cel of it
/// was drawn on.
typedef RowPictures = ({
  RowPictureNow? Function(LayerId layer, {required double shownHeight}) at,
  Listenable Function(LayerId layer) noticesFor,
});

/// [layer]'s picture as its big row shows it ([RowPictures]): its cut's
/// canvas held to the box's top left (Q7 「왼쪽에 한 장」), the app's
/// transparency checker under the cel's pixels, the cel over it.
///
/// A picture still to come shows the wash a panel's does while it waits
/// (`StoryboardCutBlocksPainter`); one in hand at another width stands in
/// until this one lands (`StoryboardCutThumbnailStore.celPictureFor`).
///
/// Of the layer its kept row stands for NOW ([BerthRow.of]) — [layer] is
/// the one it was built for (I-57 ㉣).
class RowPicture extends StatelessWidget {
  const RowPicture({super.key, required this.layer, required this.pictures});

  final LayerId layer;
  final RowPictures pictures;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _RowPicturePainter(
      layer: BerthRow.of(context)?.id ?? layer,
      pictures: pictures,
      devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
    ),
  );
}

class _RowPicturePainter extends CustomPainter {
  _RowPicturePainter({
    required this.layer,
    required this.pictures,
    required this.devicePixelRatio,
  }) : super(repaint: pictures.noticesFor(layer));

  final LayerId layer;
  final RowPictures pictures;
  final double devicePixelRatio;

  @override
  void paint(Canvas canvas, Size size) {
    final now = pictures.at(
      layer,
      shownHeight: size.height * devicePixelRatio,
    );
    if (now == null) {
      return;
    }
    final box = containRect(now.canvas, Offset.zero & size, lead: 0);
    paintAlphaCheckerboard(canvas, box);
    if (!now.drawn) {
      return;
    }
    final image = now.image;
    if (image == null) {
      canvas.drawRect(box, Paint()..color = AppColors.washUp);
      return;
    }
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      box,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_RowPicturePainter old) =>
      old.layer != layer ||
      old.pictures != pictures ||
      old.devicePixelRatio != devicePixelRatio;
}
