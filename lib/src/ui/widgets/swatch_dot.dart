import 'package:flutter/widgets.dart';

/// A COLOUR SHOWN — wherever the app shows one a user picked or may pick:
/// the colours' button and its slots, a swatch that opens the wheel, a
/// palette's place, the readout's chip, a flyout row's, a rail row's two.
///
/// 🚨F-23 (유저 2026-08-24): 「앞으로 그런 **색 보여주는건 싹 다 일반
/// 동그라미로 변경**」 — one shape for one meaning.
///
/// 🚨IT WEARS NO LINE ROUND IT (유저 2026-12-26): 「컬러 아이콘이 전체적으로
/// 테두리있는거 발견했거든? 이름표fx등 다른 모든 공통적인부분에서? 그래서
/// 그거도 테두리없이 심플하게」. ⛔Nor anything in a line's stead, a gap or a
/// shadow — of a colour lost on its ground, and of a pair of one colour that
/// reads as one shape: 「그 두 가지는 유저가 인지해야할 사항이야. 어차피
/// 같은색골랐단건 보면알고」. What is NO colour keeps its own mark: 「없음」's
/// ring and slash, a palette's empty place.
class SwatchDot extends StatelessWidget {
  const SwatchDot(this.color, {super.key, this.extent = listExtent});

  /// A list's, whose rows keep the place where they have no colour to show:
  /// 14 rather than a glyph's 16, the same circle the rail draws for the
  /// same mark, so a list and the row it was opened from show one size.
  static const double listExtent = 14;

  /// The gap between the two of a pair.
  static const double pairGap = 4;

  final Color color;
  final double extent;

  @override
  Widget build(BuildContext context) => Container(
    width: extent,
    height: extent,
    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
  );
}
