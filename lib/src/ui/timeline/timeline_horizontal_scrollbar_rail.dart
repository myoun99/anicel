import 'package:flutter/material.dart';

import '../widgets/app_scrollbar.dart';
import 'memo_token.dart' show KeptPiece;

/// The timeline's bottom scrollbar rail: the shared [AppControllerScrollbar]
/// under a top hairline, on the panel's own surface. The rail height is the
/// hit lane; the thumb inside stays visually thin.
class TimelineHorizontalScrollbarRail extends KeptPiece {
  const TimelineHorizontalScrollbarRail({
    super.key,
    required this.controller,
    required this.viewportWidth,
    required this.contentWidth,
    required this.height,
  });


  final ScrollController controller;
  final double viewportWidth;
  final double contentWidth;
  final double height;

  @override
  Object? get facts => (controller, viewportWidth, contentWidth, height);

  @override
  Widget buildKept(BuildContext context) {
    return SizedBox(
      key: const ValueKey<String>('timeline-bottom-scrollbar-rail'),
      height: height,
      // No fill (F-73 ②, 유저 2026-09-11: 「타임라인패널의 스크롤바도 배경이
      // 검정색이니까. 그냥 투명하게 할수는없나?」) — the lane is the panel's own
      // surface, and the thumb alone marks it. And no hairline over it
      // (F-409, 유저 2026-10-19: 「프레임 영역에만 가로스크롤바 위에 선 있는데
      // 삭제」) — the rail's own bar beside it never had one.
      child: AppControllerScrollbar(
        controller: controller,
        axis: Axis.horizontal,
        minThumbExtent: AppScrollbarThumb.minimum,
        fallbackViewportExtent: viewportWidth,
        fallbackContentExtent: contentWidth,
        laneKey: const ValueKey<String>('timeline-horizontal-scrollbar-track'),
        thumbKey: const ValueKey<String>('timeline-horizontal-scrollbar-thumb'),
        // 🗣️F-697 (유저 2026-12-12): 「타임라인/콘티패널의 스크롤바만 예외로
        // 안차도 항상 보이도록」 — the panel's three bars stand a thumb when
        // nothing scrolls; every other bar waits for something to (F-692).
        fitted: AppScrollbarFitted.filled,
      ),
    );
  }
}
