import 'package:flutter/widgets.dart';

import 'field_slider.dart';

/// NUMBER BOXES SIDE BY SIDE, each with its hands after it, a gap between
/// two: a lane's value in the fx rail (`TimelineLaneControlsRow`) and a
/// setting's X and Y in a tool's settings where they have the room
/// (`ToolSettingValuePair`).
///
/// 🗣️F-668 (유저 2026-12-08): 「x랑 y값 조절하는곳 fx같은거 그대로 법
/// 통일해서 사용 — 예를들어 변형도구의 x랑 y 바꾸는거, 해당 영역에서
/// 좌우공간 있으면 fx처럼 X Y 같은열에 표시한다던가. 없으면 지금처럼
/// 한줄마다」 — ↩️the fx rail laid its pair in a row of its own, and the
/// tools' settings put every pair a line a box.
class ValueBoxRow extends StatelessWidget {
  const ValueBoxRow({super.key, required this.boxes});

  /// Each box with its hands ([FieldSlider.handsReach]), in the order they
  /// stand.
  final List<Widget> boxes;

  /// Between two boxes: the tool settings' gap between two cells.
  static const double gap = 6;

  /// One box at 1×, before its hands: its name and its widest number
  /// ([widest]) with room to spare (tool-settings-panel-tidy, 유저
  /// 2026-10-10: 「좀 더 여유롭게 크게하자」).
  static const double boxWidth = 91;

  /// What one box says at its widest: its name and a four-digit coordinate
  /// with its sign.
  static const String widest = 'X -0000.00';

  /// Two boxes at 1×, their hands and the gap — the fx rail's value column.
  static const double pairExtent =
      2 * boxWidth + gap + 2 * FieldSlider.handsReach;

  /// [pairExtent] where [context] lays its text out: each box as much wider
  /// as [widest] grew (text-scale-rail-columns, 유저 2026-09-25: 「칸도 글자
  /// 따라 넓어진다」).
  static double pairExtentIn(BuildContext context) =>
      pairExtent + 2 * FieldSlider.widthGrowthIn(context, const [widest]);

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final (index, box) in boxes.indexed) ...[
        if (index > 0) const SizedBox(width: gap),
        Flexible(child: box),
      ],
    ],
  );
}
