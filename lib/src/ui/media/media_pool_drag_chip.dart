import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../widgets/drag_chip.dart';
import 'media_asset_kind_icon.dart';
import 'media_pool_lines.dart';

/// The chips a drag from the pool hangs at the pointer — one for every
/// line it lifts ([items], each as [mediaPoolDragChipOf] names it: a
/// file's kind, a folder's folder, and its name) — and, over a place it
/// cannot land, the ban (유저 2026-09-11, 미디어 배치 라운드: 「불가능 = 칩의 금지
/// 표시(커서는 그대로)」, the mockup's drag chip). The chip is every drag's
/// ([DragChip], I-39); what is the pool's own is the answer it wears — a
/// file's and a folder's alike (I-221).
///
/// [verdict] is the entrance's answer ([MediaDropVerdictScope]); anything
/// but `true` rings the chip in danger and adds the ban after the name —
/// `null`, over no entrance at all, as much as `false`: let go there, the
/// line does nothing either way.
///
/// 🗣️F-372 (유저 2026-10-17): 「빈공간에 끌면 금지마크도 안떠서 가능한건가
/// 싶은데 … 드롭해도 아무 반응없음 … 금지마크가 제대로 금지인상황에 안뜬다
/// 는 사건이 있었으니 그 부분도 확인」. ↩️`null` was the plain chip — the
/// answer was only ever said when an entrance said no, so a place with no
/// entrance looked like a yes.
///
/// 🗣️F-706 (유저 2026-12-14): 「미디어풀, 리스트보기든 아이콘보기든
/// 여러개 선택하고 그랩하면 그랩ui에서 선택한것들 전부 보여야하는데 하나만
/// 보임」 — every pick the drag carries, in the order the pool draws them,
/// as a rail's rows are (`layerRowDragChips`). ↩️The pressed line's chip
/// alone stood for them all.
class MediaPoolDragChip extends StatelessWidget {
  const MediaPoolDragChip({super.key, required this.items, this.verdict});

  final List<DragChipItem> items;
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
      DragChip(items: items, refused: refused);
}

/// [line] as a drag's chip names it: what it is — a file's kind, a
/// folder's folder — and its name, as the pool draws them.
DragChipItem mediaPoolDragChipOf(MediaPoolLine line) => switch (line) {
  MediaPoolFileLine(:final asset) => (
    icon: mediaAssetKindIcon(asset.kind, path: asset.path),
    label: asset.name,
  ),
  MediaPoolFolderLine(:final folder) => (
    icon: mediaFolderIcon,
    label: folder.name,
  ),
};
