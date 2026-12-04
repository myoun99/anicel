import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/paint_tool_state_notifier.dart';
import 'package:anicel/src/ui/brush/tool_choice.dart';
import 'package:anicel/src/ui/brush/tool_settings_panel.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 「꼭짓점 수」 (🗣️I-190-Q3, 유저 2026-12-04: 「정다각형 타일 + 꼭짓점
/// 수(3 이상)」 — 「선택 · 자르기 · 채우기 타일 줄에도 같은 한 줄로
/// 나타납니다」): one row under every verb's regular polygon tile, each tile
/// keeping its own count (Q8 「타일마다 전부 따로」), written with the rest of
/// the tool choice.
void main() {
  const polygon = CanvasShapeKind.regularPolygon;

  /// Every verb that drags an outline, on its regular polygon tile.
  final verbs = [
    CanvasTool.select,
    CanvasTool.cut,
    CanvasTool.fillShape,
    CanvasTool.shape,
  ];

  BrushToolState on(CanvasTool verb, [CanvasShapeKind kind = polygon]) =>
      BrushToolState.defaults.withShapeKind(kind, forTool: verb);

  group('the count', () {
    test('a tile nobody has set has five, and every verb has the tile', () {
      for (final verb in verbs) {
        final state = on(verb);
        expect(state.activeShapeKind, polygon, reason: '$verb has the tile');
        expect(state.polygonCorners, RegularPolygonCorners.fresh);
      }
      expect(RegularPolygonCorners.fresh, 5);
    });

    test('each verb\'s tile keeps its own', () {
      var state = on(CanvasTool.select).copyWith(polygonCorners: 7);
      expect(state.polygonCorners, 7);
      state = state.withShapeKind(polygon, forTool: CanvasTool.cut);
      expect(state.polygonCorners, RegularPolygonCorners.fresh);
      state = state.copyWith(polygonCorners: 3);
      state = state.withShapeKind(polygon, forTool: CanvasTool.select);
      expect(state.polygonCorners, 7);
      state = state.withShapeKind(polygon, forTool: CanvasTool.cut);
      expect(state.polygonCorners, 3);
    });

    test('it is held from 3 to 100', () {
      final state = on(CanvasTool.shape);
      expect(state.copyWith(polygonCorners: 2).polygonCorners, 3);
      expect(state.copyWith(polygonCorners: 1000).polygonCorners, 100);
    });

    test('a tool that drags no outline neither reads nor writes one', () {
      final brush = BrushToolState.defaults.copyWith(tool: CanvasTool.brush);
      expect(brush.dragTile, isNull);
      expect(brush.polygonCorners, RegularPolygonCorners.fresh);
      final written = brush.copyWith(polygonCorners: 9);
      expect(written.polygonCornersByTile, brush.polygonCornersByTile);
    });
  });

  group('the tool choice', () {
    test('writes and reads back each tile\'s count', () {
      final tools = PaintToolStateNotifier(
        on(CanvasTool.fillShape).copyWith(polygonCorners: 8),
      );
      addTearDown(tools.dispose);
      final read = ToolChoice.fromJson(toolChoiceOf(tools).toJson());
      expect(read.polygonCornersByTile, {tools.value.dragTile!: 8});
    });

    test('a count it cannot read is none, and resuming puts back what the '
        'tool was left on', () {
      final tools = PaintToolStateNotifier(on(CanvasTool.cut));
      addTearDown(tools.dispose);
      final tile = tools.value.dragTile!;
      final json = ToolChoice(polygonCornersByTile: {tile: 6}).toJson();
      final written = json['polygonCornersByTile']! as Map<String, Object?>;
      final key = written.keys.single;
      for (final wrong in [2, 101, 'six', 6.5]) {
        expect(
          ToolChoice.fromJson({
            'polygonCornersByTile': {key: wrong},
          }).polygonCornersByTile,
          isEmpty,
          reason: '$wrong',
        );
      }
      resumeToolChoice(
        tools,
        ToolChoice(polygonCornersByTile: {tile: 6}),
        brushFor: (from, tool, preset) => null,
      );
      expect(tools.value.polygonCorners, 6);
    });
  });

  group('the settings', () {
    final row = find.byKey(const ValueKey<String>('polygon-corners'));

    Future<ValueNotifier<BrushToolState>> pump(
      WidgetTester tester,
      BrushToolState state,
    ) async {
      final tools = ValueNotifier<BrushToolState>(state);
      addTearDown(tools.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder<BrushToolState>(
              valueListenable: tools,
              builder: (context, state, _) => ToolSettingsPanel(
                state: state,
                onChanged: (next) => tools.value = next,
              ),
            ),
          ),
        ),
      );
      return tools;
    }

    testWidgets('🚨the one row stands under every verb\'s regular polygon '
        'tile, and under no other tile', (tester) async {
      for (final verb in verbs) {
        await pump(tester, on(verb));
        expect(row, findsOneWidget, reason: '$verb');
        await pump(tester, on(verb, CanvasShapeKind.rect));
        expect(row, findsNothing, reason: '$verb, the rectangle');
        await pump(tester, on(verb, CanvasShapeKind.ellipse));
        expect(row, findsNothing, reason: '$verb, the ellipse');
      }
      await pump(
        tester,
        BrushToolState.defaults.copyWith(tool: CanvasTool.cutWhole),
      );
      expect(row, findsNothing, reason: 'the whole cut drags no outline');
    });

    testWidgets('it shows the tile\'s count, whole corners from 3 to 100, '
        'and what is slid is the tile\'s', (tester) async {
      for (final verb in verbs) {
        final tools = await pump(tester, on(verb));
        final bar = tester.widget<FieldSlider>(row);
        expect(bar.value, RegularPolygonCorners.fresh, reason: '$verb');
        expect(bar.min, 3);
        expect(bar.max, 100);
        expect(bar.divisions, 97, reason: 'whole corners');
        bar.onChanged!(11.4);
        await tester.pump();
        expect(tools.value.polygonCorners, 11, reason: '$verb');
        expect(tester.widget<FieldSlider>(row).value, 11);
      }
    });

    testWidgets('the shape tool rounds the regular polygon\'s corners as '
        'the rectangle\'s', (tester) async {
      final roundness = find.byKey(
        const ValueKey<String>('shape-tool-roundness'),
      );
      await pump(tester, on(CanvasTool.shape));
      expect(roundness, findsOneWidget);
      await pump(tester, on(CanvasTool.shape, CanvasShapeKind.ellipse));
      expect(roundness, findsNothing);
    });
  });
}
