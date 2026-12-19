import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/models/brush_shape.dart';
import 'package:anicel/src/ui/brush/brush_stroke_preview_cache.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';

/// 🚨THE FINEST SPACING IS 0.1% OF THE TIP (F-725, 유저 2026-12-19:
/// 「도구설정의 간격 기본값 최소로 내리고 1% 밑으로 설정가능하게?
/// 0.1%만큼?」), and a brush is made at 1% (the same card: 「최소 기본값만
/// 지금이면 0.1일텐데 그거말고 1이 좋을까하는데」). ↩️1% was the finest from
/// 2026-09-24, 5% before it, and each raised every finer brush to it on the
/// way into the tool.
void main() {
  test('a brush keeps a spacing down to 0.1%, and no finer', () {
    expect(BrushShape.minSpacing, 0.001);
    expect(BrushToolState().spacing, 0.01);
    expect(BrushToolState(spacing: 0.02).spacing, 0.02);
    expect(BrushToolState(spacing: 0.004).spacing, 0.004);
    expect(BrushToolState(spacing: 0.0004).spacing, BrushShape.minSpacing);
    expect(
      BrushToolState.fromBrushSettings(
        BrushSettings(size: 60, spacing: 0.02),
      ).spacing,
      0.02,
      reason: 'an imported 2% brush arrives at 2%',
    );
  });

  test('the preview steps where the canvas steps — a fifth of 1% of a large '
      'tip is five steps for one', () {
    // A 140 px row: the preview's tip is about 87 px, so 1% steps 0.9 px
    // and 0.2% about 0.17. A preview that floored spacing at 2% of its own
    // laid the two alike.
    int stepsAt(double spacing) => brushStrokeSampleDabs(
      BrushSettings(size: 40, hardness: 1, flow: 0.2, spacing: spacing),
      400,
      140,
    ).dabs.fold(0, (steps, dab) => steps + (dab.sweep?.stamps ?? 1));
    expect(stepsAt(0.002) / stepsAt(0.01), closeTo(5, 0.5));
  });
}
