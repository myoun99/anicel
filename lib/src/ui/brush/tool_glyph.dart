import 'package:flutter/material.dart';

import '../../models/app_input_settings.dart';
import '../sliced_value_listenable_builder.dart';

/// A glyph of a tool held in the hand where an icon stands — [glyph], an
/// [Icon] or a [FillGlyphIcon], mirrored for the hand that holds it
/// ([CursorHand.mirrors]): the canvas tools' buttons, as their cursors are
/// (`ToolCursorLook.heldBy`), and wherever else a held tool's glyph stands
/// for that tool — the colour edit's 색 변환 and 색 유지, the sheet's brush
/// switch, an empty brush list's mark.
///
/// 🗣️I-192 (유저 2026-12-03): 「적용하면 브러시도구같은게 지금 왼쪽방향인데
/// 좌우반전되서 오른쪽방향됨. 실제 보이는 커서도 물론 반전. 이는 알아서 통일.」
/// ⛔A glyph that shows no tool in the hand — a letter, a marquee, the
/// shapes — is not one, nor a brush group's label: an icon the user picks
/// to name a group, not the tool.
class HeldToolGlyph extends StatelessWidget {
  const HeldToolGlyph(this.glyph, {super.key});

  final Widget glyph;

  @override
  Widget build(BuildContext context) =>
      SlicedValueListenableBuilder<AppInputSettings, CursorHand>(
        valueListenable: AppInput.settings,
        slice: (settings) => settings.cursorHand,
        builder: (context, settings) => Transform.flip(
          flipX: settings.cursorHand.mirrors,
          child: glyph,
        ),
      );
}

/// The fill's bucket as every place that shows the fill draws it — POURING
/// LEFT: the tool's cursor (`BucketCursorPainter`), the rail's fill button,
/// the tool library's fill tile, and the colour edit's colour convert.
///
/// 🗣️F-645 (유저 2026-12-03): 「지금의 아래에 막대 없는 채우기 아이콘(현
/// 채우기도구 커서 아이콘)을 채우기도구로서 두고, 방향도 커서랑 똑같이
/// 왼쪽되도록. 그러고 색 편집의 색변환은 아래에 막대가 있는 버전의 채우기
/// 아이콘을 쓰도록. 방향도 왼쪽으로」. ↩️The cursor alone poured left
/// (F-441); the rail and the library wore the glyph as the font draws it,
/// pouring right, and so did the colour convert.
///
/// 🚨ONE POSE, READ BY ALL OF THEM ([turnIn], [keptTo]) — the icons and
/// the cursor read the same geometry, so turning it turns every one. The
/// pose is the right hand's; the left's mirrors it as every held tool's
/// glyph is ([HeldToolGlyph], `ToolCursorLook.heldBy`).
enum FillGlyph {
  /// The fill TOOL: the colour bar cut away and the drop lowered to the
  /// box's foot — the drop is where the fill lands, and it lands at the
  /// bottom-left, where every other tool's point is.
  ///
  /// 🗣️F-441 (유저 2026-10-23): 「채우기도구, 커서가 정확히 어느 포인트가
  /// 채워지는 포인트인지 모르겟음. 액체 떨어지는곳인지 뭔지. 그러니
  /// 알기쉽게 도구 아이콘 변경하고 좌우반전 가능한가. 다른 도구 다
  /// 왼쪽아래가 포인트니까」. ↩️It was the glyph as it is — the drop at the
  /// right, a bar along the foot — with the hot spot at the bar's left end,
  /// a point nothing in the picture marked.
  tool,

  /// The colour convert: the whole glyph, its bar along the foot.
  withBar;

  /// The glyph every pose turns.
  static const IconData icon = Icons.format_color_fill;

  /// What the cursor's box measures (`ToolIconCursorPainter.boxSide`) —
  /// the box the cut and the lowering were set in (F-441), and the unit
  /// every other size scales them by.
  static const double _setIn = 22;

  /// How far the tool's glyph is lowered: the drop's foot to the box's.
  static const double _lowered = 4;

  /// Where the glyph's colour bar begins, in the glyph's own box.
  static const double _barTop = 16.5;

  /// The glyph's square of [side], from the font's upright glyph: mirrored
  /// so the drop falls at the left, and the tool's lowered.
  Matrix4 turnIn(double side) {
    final lowered = switch (this) {
      tool => _lowered * side / _setIn,
      withBar => 0.0,
    };
    return Matrix4.identity()
      ..translateByDouble(side, lowered, 0, 1)
      ..scaleByDouble(-1, 1, 1, 1);
  }

  /// How far down the upright glyph's square of [side] the glyph is kept —
  /// the tool's cuts its bar away; null keeps it all.
  double? keptTo(double side) => switch (this) {
    tool => _barTop * side / _setIn,
    withBar => null,
  };
}

/// [glyph] where an icon stands — an [Icon] in the [IconTheme] it stands
/// in, turned and cut by [FillGlyph]'s pose.
class FillGlyphIcon extends StatelessWidget {
  const FillGlyphIcon(this.glyph, {super.key});

  final FillGlyph glyph;

  @override
  Widget build(BuildContext context) {
    final side = IconTheme.of(context).size!;
    const upright = Icon(FillGlyph.icon);
    return SizedBox.square(
      dimension: side,
      child: Transform(
        transform: glyph.turnIn(side),
        child: switch (glyph.keptTo(side)) {
          null => upright,
          final kept => Align(
            alignment: Alignment.topCenter,
            child: ClipRect(
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: kept / side,
                child: upright,
              ),
            ),
          ),
        },
      ),
    );
  }
}
