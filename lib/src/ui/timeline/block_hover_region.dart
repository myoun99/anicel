import 'package:flutter/widgets.dart';

/// THE BLOCK UNDER THE POINTER, on a row whose blocks show their pictures
/// on a plate — the storyboard's cut row (`StoryboardCutBlocksPainter`) and
/// a big row in thumbnail mode, the timeline's and the conte's
/// (`TimelineRowBlockPicturesPainter`): [hovered] is the block [blockAt]
/// names where the pointer hovers, and none once it leaves. The plate of
/// the block it names turns grey (`storyboardCutBlockBackgroundColor`).
///
/// 🗣️F-667 (유저 2026-12-08): 「레이어 펼친 블록의 썸네일모드 대체 왜 멋대로
/// 만든건지? 컷블록이랑 법 최대한 통일할거 통일하라하지않았나? … 호버하면
/// 배경인 검정색부분 회색인가 된다던가 없는거보니 사본 멋대로 만들어낸거
/// 같은데」 — ↩️only the cut row followed the pointer; a big row's plate was
/// the cut's resting one, hovered or not.
///
/// It decides nothing of where a press lands: [hitTestBehavior] is its
/// host's, as a `MouseRegion`'s is.
///
/// ⛔No `opaque: false`. A `MouseRegion` that is not opaque tells the render
/// objects ABOVE it that nothing was hit, whatever its child took — so
/// every listener over the rows that defers to its child misses the press.
/// 🔬F-667's big rows wore it, and the rows' count of the hands in them
/// (`RowBerths.counting`) stopped hearing a press on the cells: a cut
/// switch with a hand on a row's cells kept the rows' elements (master red,
/// 2026-12-08). A host that should not stand over its whole box defers to
/// its child instead.
class BlockHoverRegion<K extends Object> extends StatelessWidget {
  const BlockHoverRegion({
    super.key,
    required this.hovered,
    required this.blockAt,
    this.hitTestBehavior,
    required this.child,
  });

  final ValueNotifier<K?> hovered;

  /// The block at a point of the row, row-local — null where there is
  /// none. Null on a row whose blocks show no plate, which follows nothing.
  final K? Function(Offset local)? blockAt;

  final HitTestBehavior? hitTestBehavior;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final at = blockAt;
    return MouseRegion(
      hitTestBehavior: hitTestBehavior,
      onHover: at == null
          ? null
          : (event) => hovered.value = at(event.localPosition),
      onExit: at == null ? null : (_) => hovered.value = null,
      child: child,
    );
  }
}
