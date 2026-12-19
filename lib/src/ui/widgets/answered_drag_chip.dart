import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'drag_chip.dart';

/// The chips a drag hangs at the pointer where the places it passes ANSWER
/// it — the media pool's lines, a row's matte button — one for every thing
/// it carries ([items]), wearing the ban over a place it cannot land (유저
/// 2026-09-11, 미디어 배치 라운드: 「불가능 = 칩의 금지 표시(커서는 그대로)」,
/// the mockup's drag chip). The chip is every drag's ([DragChip], I-39);
/// what is added is the answer it wears — a file's, a folder's (I-221) and
/// a matte's alike.
///
/// ↩️It was the pool's own (`MediaPoolDragChip`) until a matte was dragged
/// onto its row.
///
/// [verdict] is the place's answer (`DropVerdictScope`); anything but `true`
/// rings the chip in danger and adds the ban after the name — `null`, over
/// no entrance at all, as much as `false`: let go there, the drag does
/// nothing either way.
///
/// 🗣️F-372 (유저 2026-10-17): 「빈공간에 끌면 금지마크도 안떠서 가능한건가
/// 싶은데 … 드롭해도 아무 반응없음 … 금지마크가 제대로 금지인상황에 안뜬다
/// 는 사건이 있었으니 그 부분도 확인」. ↩️`null` was the plain chip — the
/// answer was only ever said when an entrance said no, so a place with no
/// entrance looked like a yes.
///
/// 🗣️F-706 (유저 2026-12-14): 「미디어풀, 리스트보기든 아이콘보기든
/// 여러개 선택하고 그랩하면 그랩ui에서 선택한것들 전부 보여야하는데 하나만
/// 보임」 — everything the drag carries, as a rail's rows are
/// (`layerRowDragChips`). ↩️The pressed line's chip alone stood for them
/// all.
class AnsweredDragChip extends StatelessWidget {
  const AnsweredDragChip({super.key, required this.items, this.verdict});

  /// What the drag carries, asked as the chips are drawn: a drag source
  /// built before the rows it carries were picked says the ones it lifted.
  final List<DragChipItem> Function() items;
  final ValueListenable<bool?>? verdict;

  @override
  Widget build(BuildContext context) {
    final channel = verdict;
    return channel == null
        ? _chip(refused: false)
        : ValueListenableBuilder<bool?>(
            valueListenable: channel,
            builder: (context, answer, _) => _chip(refused: answer != true),
          );
  }

  Widget _chip({required bool refused}) =>
      DragChip(items: items(), refused: refused);
}
