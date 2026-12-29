import 'dart:typed_data' show Float64List;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../core/contain_rect.dart';
import '../../models/layer_id.dart';
import '../canvas/paper_background.dart' show paintAbsentPlane;
import '../panel_picture_paint.dart';
import 'berth_row.dart';

/// What a big row shows of the cel it stands on at a frame: [image] where
/// a picture of it is in hand — null while one is still to come — on a
/// [canvas] of its cut's shape, and whether a cel with pixels stands there
/// at all ([drawn]); none, and the canvas shows the checker alone.
///
/// 🗣️I-187 (유저 2026-12-02): Q3 「R2 — R1 + 그 아래 이 행의 지금 프레임 그림
/// 한 장」 · Q7 「왼쪽에 한 장」 · Q11 E1 「캔버스 크기 체크무늬(TVP 처럼)」.
typedef RowPictureNow = ({ui.Size canvas, ui.Image? image, bool drawn});

/// How far a big row's picture stands clear of its room's edges: on the
/// three-row row, 48 of the 56 under the first line (I-187 card, 12-02 —
/// 「Q3 R2 의 그림은 48px 높이」, the height the answers were drawn at).
const double rowPictureInset = 4;

/// The pictures a big row shows — on its rail, and on its frame blocks
/// (I-187 걸음 3) — as their host wires them: one for the rail's life, as
/// its verbs are, so no row is kept by it.
///
/// [at] is [layer]'s row's picture at [frame], the cel its layer shows
/// there, for a box [shownHeight] device pixels tall — null for a row that
/// shows no cel (a camera, an SE, a transition, a folder). [standsAt] is
/// the frame its row stands on, whose picture its rail shows.
/// [noticesFor] says when a picture of any of [rows] may have changed: a
/// picture of its cut landed or was let go, a cel of it was drawn on, its
/// cut was left. [cursor] says when the frame a row stands on may have moved — what
/// a frame block's picture, which stands on its own frame, never waits on.
typedef RowPictures = ({
  int Function(LayerId layer) standsAt,
  RowPictureNow? Function(
    LayerId layer,
    int frame, {
    required double shownHeight,
  })
  at,
  Listenable Function(Iterable<LayerId> rows) noticesFor,
  Listenable cursor,
});

/// [now] in [room] as a big row shows it: its cut's canvas held to the
/// room's top left (Q7 「왼쪽에 한 장」 · 「프레임은 왼쪽에 딱붙게」), the
/// canvas an absent plane on screen — the app's checker
/// ([paintAbsentPlane]; [screen] is the canvas's transform at the top of
/// the painter's `paint`) — and the cel's picture over it, drawn on the
/// canvas's paper (`PanelPictures.cel`, Q12), so the checker shows through
/// it only where the paper is off. Its rail's picture and each of its frame
/// blocks' are this one draw.
///
/// The picture is drawn as a panel's is ([paintPanelPicture]); one in hand
/// at another width stands in until this one lands
/// (`StoryboardCutThumbnailStore.celPictureFor`), and one still to come
/// leaves the canvas as it stood before the cel was drawn — the checker.
///
/// 🗣️F-639 (유저 2026-12-03): 「빈 블록인상태에서 처음 그림 그리면 한번
/// 썸네일이 회색? 됫다가 흰색에 그림생기는데 회색? 버그인지 모르겟는데
/// 안생기도록」. ↩️A picture still to come showed the panels' wash: every
/// later stroke has the cel's last picture standing in, but the first has
/// none — an empty cel is never pictured — so the first stroke flashed the
/// wash. A cut block keeps the wash ([paintPanelPicture]): its cut's last
/// picture stands in on every edit, the first included.
void paintRowPicture(
  Canvas canvas,
  RowPictureNow now,
  Rect room, {
  required Float64List screen,
}) {
  final box = containRect(now.canvas, room, lead: 0);
  paintAbsentPlane(canvas, box, screen: screen, antiAlias: true);
  if (now.image case final image? when now.drawn) {
    paintPanelPicture(canvas, image, box);
  }
}

/// [layer]'s picture at the frame its row stands on
/// ([RowPictures.standsAt]), drawn as a big row shows one
/// ([paintRowPicture]).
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
  }) : super(
         repaint: Listenable.merge([
           pictures.noticesFor([layer]),
           pictures.cursor,
         ]),
       );

  final LayerId layer;
  final RowPictures pictures;
  final double devicePixelRatio;

  @override
  void paint(Canvas canvas, Size size) {
    final now = pictures.at(
      layer,
      pictures.standsAt(layer),
      shownHeight: size.height * devicePixelRatio,
    );
    if (now == null) {
      return;
    }
    paintRowPicture(
      canvas,
      now,
      Offset.zero & size,
      screen: canvas.getTransform(),
    );
  }

  @override
  bool shouldRepaint(_RowPicturePainter old) =>
      old.layer != layer ||
      old.pictures != pictures ||
      old.devicePixelRatio != devicePixelRatio;
}
