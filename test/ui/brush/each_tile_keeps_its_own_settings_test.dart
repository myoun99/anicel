import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/per_tile.dart';
import 'package:anicel/src/models/shape_tool_options.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';
import 'package:anicel/src/services/canvas_read_source.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/paint_tool_state_notifier.dart';
import 'package:anicel/src/ui/brush/tool_choice.dart';

/// 🗣️I-190-Q8 (유저 2026-12-04): 「타일(서브도구)마다 전부 따로 — 클립
/// 스튜디오식」 — each tile under a rail button keeps its own settings, so
/// what is set on the rectangle is not what the ellipse or the line draws
/// by. ↩️The settings were the TOOL's, one set for every tile under it
/// (유저 08-13 「채우기 툴 하나로 공유」).
///
/// What is pinned: the value kept by tile ([PerTile]), and the tool state
/// reading and writing the tile in hand through it — every door a value
/// comes in by (the settings, the strip, the constructors) and the project
/// that carries them.
void main() {
  group('a value kept by tile', () {
    const fresh = PerTile<String, int>(0);

    test('a tile nobody set holds the fresh value', () {
      expect(fresh.of('a'), 0);
      expect(fresh.kept, isEmpty);
    });

    test('a tile set holds its own, every other as it was', () {
      final set = fresh.withTile('a', 3).withTile('b', 4).withTile('a', 5);
      expect(set.of('a'), 5);
      expect(set.of('b'), 4);
      expect(set.of('c'), 0);
    });

    test('a tile set back to the fresh value is not written down', () {
      final back = fresh.withTile('a', 3).withTile('a', 0);
      expect(back.kept, isEmpty);
      expect(back, fresh);
    });

    test('what was kept lays over the tiles, each as it says', () {
      final laid = fresh.withTile('a', 1).withTile('b', 2).keeping({
        'b': 0,
        'c': 3,
      });
      expect(laid.kept, {'a': 1, 'c': 3});
    });

    test('the order the tiles were set in says nothing', () {
      final ab = fresh.withTile('a', 1).withTile('b', 2);
      final ba = fresh.withTile('b', 2).withTile('a', 1);
      expect(ab, ba);
      expect(ab.hashCode, ba.hashCode);
      expect(ab, isNot(fresh.withTile('a', 1)));
      expect(ab.hashCode, isNot(fresh.withTile('a', 1).hashCode));
    });
  });

  group('the shape tool', () {
    const plain = ShapeToolOptions(type: ShapeLineType.plain);
    final onTheRect = BrushToolState.defaults.copyWith(
      tool: CanvasTool.shape,
    );

    test('what is set on the rectangle stays there — the ellipse and the '
        'line start fresh', () {
      final set = onTheRect.copyWith(shapeOptions: plain);
      expect(set.shapeOptions, plain);

      final ellipse = set.withShapeKind(
        CanvasShapeKind.ellipse,
        forTool: CanvasTool.shape,
      );
      expect(ellipse.shapeOptions, const ShapeToolOptions());
      expect(
        set.copyWith(drawShape: CanvasShapeKind.line).shapeOptions,
        const ShapeToolOptions(),
      );

      expect(
        ellipse.copyWith(drawShape: CanvasShapeKind.rect).shapeOptions,
        plain,
        reason: 'back on the rectangle, its own',
      );
    });

    test('the blend the strip sets is the tile\'s', () {
      final set = onTheRect.withActiveBlendMode(BrushBlendMode.multiply);
      final ellipse = set.copyWith(drawShape: CanvasShapeKind.ellipse);
      expect(ellipse.activeBlendMode, BrushBlendMode.color);

      final both = ellipse.withActiveBlendMode(BrushBlendMode.screen);
      expect(both.activeBlendMode, BrushBlendMode.screen);
      expect(
        both.copyWith(drawShape: CanvasShapeKind.rect).activeBlendMode,
        BrushBlendMode.multiply,
      );
    });

    test('the strip\'s size is the tile\'s', () {
      final line = onTheRect
          .copyWith(shapeOptions: plain)
          .copyWith(drawShape: CanvasShapeKind.line, shapeOptions: plain)
          .withActiveSize(12);
      expect(line.shapeOptions.size, 12);
      expect(
        line.copyWith(drawShape: CanvasShapeKind.rect).shapeOptions.size,
        ShapeToolOptions.defaultSize,
      );
    });

    test('a value handed with a tile lands on that tile, by every door', () {
      const line = CanvasShapeKind.line;
      expect(
        onTheRect.copyWith(drawShape: line, shapeOptions: plain).shapeOptions,
        plain,
      );
      expect(
        BrushToolState.clamped(drawShape: line, shapeOptions: plain)
            .copyWith(drawShape: CanvasShapeKind.rect)
            .shapeOptions,
        const ShapeToolOptions(),
        reason: 'the line\'s, not the rectangle\'s',
      );
      expect(
        BrushToolState(drawShape: line, shapeOptions: plain).shapeOptions,
        plain,
      );
    });

    test('a state that differs on a tile it is not on is another state', () {
      final set = onTheRect
          .copyWith(shapeOptions: plain)
          .copyWith(drawShape: CanvasShapeKind.ellipse);
      final untouched = onTheRect.copyWith(drawShape: CanvasShapeKind.ellipse);
      expect(set.shapeOptions, untouched.shapeOptions);
      expect(set, isNot(untouched));
      expect(set.hashCode, isNot(untouched.hashCode));
    });

    test('a project carries every tile, and resuming puts each back', () {
      final left = PaintToolStateNotifier(
        onTheRect
            .copyWith(shapeOptions: plain)
            .withActiveBlendMode(BrushBlendMode.multiply)
            .copyWith(
              drawShape: CanvasShapeKind.line,
              shapeOptions: plain.copyWith(size: 6),
            ),
      );
      addTearDown(left.dispose);
      final choice = ToolChoice.fromJson(toolChoiceOf(left).toJson());

      final resumed = PaintToolStateNotifier(BrushToolState.defaults);
      addTearDown(resumed.dispose);
      resumeToolChoice(resumed, choice, brushFor: (_, _, _) => null);

      final tools = resumed.value;
      expect(tools.drawShape, CanvasShapeKind.line);
      expect(tools.shapeOptions, plain.copyWith(size: 6));
      expect(tools.shapeBlendMode, BrushBlendMode.color);
      final rect = tools.copyWith(drawShape: CanvasShapeKind.rect);
      expect(rect.shapeOptions, plain);
      expect(rect.shapeBlendMode, BrushBlendMode.multiply);
    });
  });

  group('the cut', () {
    final onTheRect = BrushToolState.defaults.copyWith(tool: CanvasTool.cut);

    test('what is set on the rectangle cut stays there — the lasso cut and '
        '전체 잘라내기 start fresh', () {
      final set = onTheRect.copyWith(
        cutDeletesSource: true,
        cutSource: CanvasReadSource.display,
      );
      expect(set.cutDeletesSource, isTrue);
      expect(set.cutSource, CanvasReadSource.display);

      final lasso = set.withShapeKind(
        CanvasShapeKind.lasso,
        forTool: CanvasTool.cut,
      );
      expect(lasso.cutDeletesSource, isFalse);
      expect(lasso.cutSource, CanvasReadSource.layer);

      final whole = set.copyWith(tool: CanvasTool.cutWhole);
      expect(whole.cutDeletesSource, isFalse);
      expect(whole.cutSource, CanvasReadSource.layer);

      expect(
        whole.copyWith(tool: CanvasTool.cut).cutDeletesSource,
        isTrue,
        reason: 'back on the rectangle cut, its own',
      );
    });

    test('전체 잘라내기 keeps its own, whatever outline the cut drags', () {
      final whole = onTheRect
          .copyWith(tool: CanvasTool.cutWhole, cutDeletesSource: true)
          .copyWith(cutShape: CanvasShapeKind.lasso);
      expect(whole.cutDeletesSource, isTrue);
      expect(
        whole.copyWith(tool: CanvasTool.cut).cutDeletesSource,
        isFalse,
        reason: 'the lasso cut, fresh',
      );
    });

    test('a value handed with a tile lands on that tile, by every door', () {
      expect(
        BrushToolState.clamped(
          tool: CanvasTool.cutWhole,
          cutDeletesSource: true,
        ).copyWith(tool: CanvasTool.cut).cutDeletesSource,
        isFalse,
        reason: '전체 잘라내기\'s, not the rectangle cut\'s',
      );
      expect(
        BrushToolState(
          tool: CanvasTool.cut,
          cutShape: CanvasShapeKind.ellipse,
          cutSource: CanvasReadSource.display,
        ).copyWith(cutShape: CanvasShapeKind.rect).cutSource,
        CanvasReadSource.layer,
        reason: 'the ellipse cut\'s',
      );
    });

    test('a state that differs on a tile it is not on is another state', () {
      final set = onTheRect
          .copyWith(cutDeletesSource: true)
          .copyWith(tool: CanvasTool.cutWhole);
      final untouched = onTheRect.copyWith(tool: CanvasTool.cutWhole);
      expect(set.cutDeletesSource, untouched.cutDeletesSource);
      expect(set, isNot(untouched));
      expect(set.hashCode, isNot(untouched.hashCode));
    });

    test('a project carries every tile, and resuming puts each back', () {
      final left = PaintToolStateNotifier(
        onTheRect
            .copyWith(cutSource: CanvasReadSource.display)
            .copyWith(tool: CanvasTool.cutWhole, cutDeletesSource: true),
      );
      addTearDown(left.dispose);
      final choice = ToolChoice.fromJson(toolChoiceOf(left).toJson());

      final resumed = PaintToolStateNotifier(BrushToolState.defaults);
      addTearDown(resumed.dispose);
      resumeToolChoice(resumed, choice, brushFor: (_, _, _) => null);

      final whole = resumed.value.copyWith(tool: CanvasTool.cutWhole);
      expect(whole.cutDeletesSource, isTrue);
      expect(whole.cutSource, CanvasReadSource.layer);
      final rect = resumed.value.copyWith(tool: CanvasTool.cut);
      expect(rect.cutDeletesSource, isFalse);
      expect(rect.cutSource, CanvasReadSource.display);
    });
  });

  group('the fill', () {
    final onTheBucket = BrushToolState.defaults.copyWith(
      tool: CanvasTool.fill,
    );
    const reaching = FloodFillOptions(tolerance: 80);
    const softEdged = FloodFillOptions(antiAlias: true);

    test('what is set on the bucket stays there — each shape fill starts '
        'fresh, and keeps its own', () {
      final set = onTheBucket.copyWith(fillOptions: reaching);
      expect(set.fillOptions, reaching);

      final rect = set.copyWith(tool: CanvasTool.fillShape);
      expect(rect.fillOptions, const FloodFillOptions());

      final ellipse = rect
          .copyWith(fillOptions: softEdged)
          .withShapeKind(
            CanvasShapeKind.ellipse,
            forTool: CanvasTool.fillShape,
          );
      expect(ellipse.fillOptions, const FloodFillOptions());
      expect(
        ellipse.copyWith(fillShape: CanvasShapeKind.rect).fillOptions,
        softEdged,
        reason: 'the rectangle fill, its own',
      );
      expect(
        ellipse.copyWith(tool: CanvasTool.fill).fillOptions,
        reaching,
        reason: 'the bucket, its own',
      );
    });

    test('a value handed with a tile lands on that tile, by every door', () {
      final shapeFill = BrushToolState.clamped(
        tool: CanvasTool.fillShape,
        fillShape: CanvasShapeKind.ellipse,
        fillOpacity: 0.5,
        fillBlendMode: BrushBlendMode.multiply,
      );
      expect(shapeFill.activeOpacity, 0.5);
      expect(shapeFill.activeBlendMode, BrushBlendMode.multiply);
      final bucket = shapeFill.copyWith(tool: CanvasTool.fill);
      expect(bucket.activeOpacity, 1.0, reason: 'the bucket\'s, fresh');
      expect(bucket.activeBlendMode, BrushBlendMode.color);
      expect(
        onTheBucket
            .copyWith(tool: CanvasTool.fillShape, fillOptions: softEdged)
            .copyWith(tool: CanvasTool.fill)
            .fillOptions,
        const FloodFillOptions(),
        reason: 'handed with the shape fill, it is the shape fill\'s',
      );
    });

    test('a state that differs on a tile it is not on is another state', () {
      final set = onTheBucket
          .copyWith(fillOptions: reaching)
          .copyWith(tool: CanvasTool.fillShape);
      final untouched = onTheBucket.copyWith(tool: CanvasTool.fillShape);
      expect(set.fillOptions, untouched.fillOptions);
      expect(set, isNot(untouched));
      expect(set.hashCode, isNot(untouched.hashCode));
    });

    test('a project carries each tile\'s blend and opacity, and resuming '
        'puts each back', () {
      final left = PaintToolStateNotifier(
        onTheBucket
            .withActiveOpacity(0.5)
            .copyWith(tool: CanvasTool.fillShape)
            .withActiveBlendMode(BrushBlendMode.multiply),
      );
      addTearDown(left.dispose);
      final choice = ToolChoice.fromJson(toolChoiceOf(left).toJson());

      final resumed = PaintToolStateNotifier(BrushToolState.defaults);
      addTearDown(resumed.dispose);
      resumeToolChoice(resumed, choice, brushFor: (_, _, _) => null);

      final shapeFill = resumed.value.copyWith(tool: CanvasTool.fillShape);
      expect(shapeFill.activeBlendMode, BrushBlendMode.multiply);
      expect(shapeFill.activeOpacity, 1.0);
      final bucket = resumed.value.copyWith(tool: CanvasTool.fill);
      expect(bucket.activeBlendMode, BrushBlendMode.color);
      expect(bucket.activeOpacity, 0.5);
    });
  });

  group('the selection', () {
    final onTheRect = BrushToolState.defaults.copyWith(
      tool: CanvasTool.select,
    );
    const soft = SelectionMaskOptions(featherPx: 8);

    test('what is set on the rectangle selection stays there — the lasso '
        'selection starts fresh, and keeps its own', () {
      final set = onTheRect.copyWith(
        selectionCombineMode: SelectionCombineMode.subtract,
        selectionMaskOptions: soft,
      );
      expect(set.selectionCombineMode, SelectionCombineMode.subtract);
      expect(set.selectionMaskOptions, soft);

      final lasso = set.withShapeKind(
        CanvasShapeKind.lasso,
        forTool: CanvasTool.select,
      );
      expect(lasso.selectionCombineMode, SelectionCombineMode.defaultMode);
      expect(lasso.selectionMaskOptions, SelectionMaskOptions.none);

      final back = lasso
          .copyWith(selectionCombineMode: SelectionCombineMode.replace)
          .withShapeKind(CanvasShapeKind.rect, forTool: CanvasTool.select);
      expect(back.selectionCombineMode, SelectionCombineMode.subtract);
      expect(back.selectionMaskOptions, soft);
      expect(
        back
            .withShapeKind(CanvasShapeKind.lasso, forTool: CanvasTool.select)
            .selectionCombineMode,
        SelectionCombineMode.replace,
        reason: 'the lasso selection, its own',
      );
    });

    test('a value handed with a tile lands on that tile', () {
      final lasso = onTheRect.copyWith(
        selectShape: CanvasShapeKind.lasso,
        selectionCombineMode: SelectionCombineMode.subtract,
        selectionMaskOptions: soft,
      );
      expect(lasso.selectionCombineMode, SelectionCombineMode.subtract);
      expect(lasso.selectionMaskOptions, soft);
      final rect = lasso.copyWith(selectShape: CanvasShapeKind.rect);
      expect(
        rect.selectionCombineMode,
        SelectionCombineMode.defaultMode,
        reason: 'the rectangle selection\'s, fresh',
      );
      expect(rect.selectionMaskOptions, SelectionMaskOptions.none);
    });

    test('a tool drawing in the selection reads what the selection\'s tile '
        'holds', () {
      final brush = onTheRect
          .copyWith(selectionMaskOptions: soft)
          .copyWith(tool: CanvasTool.brush);
      expect(brush.selectionMaskOptions, soft);
      expect(
        brush.copyWith(cutShape: CanvasShapeKind.lasso).selectionMaskOptions,
        soft,
        reason: 'the cut\'s outline is not the selection\'s',
      );
    });

    test('a state that differs on a tile it is not on is another state', () {
      final set = onTheRect
          .copyWith(selectionMaskOptions: soft)
          .withShapeKind(CanvasShapeKind.lasso, forTool: CanvasTool.select);
      final untouched = onTheRect.withShapeKind(
        CanvasShapeKind.lasso,
        forTool: CanvasTool.select,
      );
      expect(set.selectionMaskOptions, untouched.selectionMaskOptions);
      expect(set, isNot(untouched));
      expect(set.hashCode, isNot(untouched.hashCode));
    });
  });
  // 🗣️F-687 (유저 2026-12-10): 「채우기 도구들이나 선택도구의 안티앨리어스
  // 기본값 없음으로」 — every tile of both, the bucket's too.
  test('every fill tile and every selection tile starts aliased', () {
    const fresh = BrushToolState.defaults;
    expect(
      fresh.copyWith(tool: CanvasTool.fill).fillOptions.antiAlias,
      isFalse,
      reason: 'the bucket',
    );
    for (final kind in CanvasShapeKind.values) {
      final fill = fresh.copyWith(tool: CanvasTool.fillShape, fillShape: kind);
      expect(fill.fillOptions.antiAlias, isFalse, reason: 'fill ${kind.name}');
      final select = fresh.copyWith(tool: CanvasTool.select, selectShape: kind);
      expect(
        select.selectionMaskOptions.antiAlias,
        isFalse,
        reason: 'select ${kind.name}',
      );
    }
  });
}
