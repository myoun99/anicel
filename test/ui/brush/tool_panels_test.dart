import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_preset.dart';
import 'package:anicel/src/models/brush_preset_id.dart';
import 'package:anicel/src/models/brush_shape.dart' show BrushMaskSlot;
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/shape_tool_options.dart';
import 'package:anicel/src/services/canvas_flood_fill.dart';
import 'package:anicel/src/services/fill_gradient.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/brush/canvas_traces.dart';
import 'package:anicel/src/ui/brush/paint_tool_state_notifier.dart';
import 'package:anicel/src/ui/brush/tool_library_panel.dart';
import 'package:anicel/src/ui/brush/tool_press.dart';
import 'package:anicel/src/ui/brush/tool_setting_rows.dart'
    show ToolSettingAction, ToolSettingActions;
import 'package:anicel/src/ui/brush/tool_settings_panel.dart';
import 'package:anicel/src/ui/brush/transform_tool_options.dart';
import 'package:anicel/src/ui/widgets/content_scrollbar.dart';
import 'package:anicel/src/ui/widgets/ellipsis_text.dart';

import '../../helpers/boolean_dot_probe.dart';
import '../../helpers/tool_setting_action_probe.dart';

/// R11-④: the Tool Library / Tool Settings panels follow the active tool.
void main() {
  Widget app(Widget child) => MaterialApp(home: Scaffold(body: child));

  group('ToolLibraryPanel', () {
    testWidgets('painting tools show the brush library', (tester) async {
      await tester.pumpWidget(
        app(
          const ToolLibraryPanel(
            tool: CanvasTool.eraser,
            brushLibrary: Text('library-content'),
          ),
        ),
      );
      expect(find.text('library-content'), findsOneWidget);
    });

    testWidgets('🚨H36: a tool with sub-tools opens with exactly ONE of them '
        'selected — the one in hand', (tester) async {
      // 유저 2026-09-11: 「다른 툴도 확인해서 기본값 선택된 상태를 제대로
      // 하도록 법 통일」. The brush and the eraser answer through the preset
      // they hold (a_brush_and_its_preset_are_one_fact_test); every other
      // tool answers through the state it is built from — measured here,
      // for each, from a fresh state.
      for (final tool in [
        CanvasTool.select,
        CanvasTool.cut,
        CanvasTool.cutStamp,
        CanvasTool.fill,
        CanvasTool.fillShape,
        CanvasTool.move,
      ]) {
        final fresh = BrushToolState.defaults.copyWith(tool: tool);
        await tester.pumpWidget(
          app(
            ToolLibraryPanel(
              key: ValueKey<CanvasTool>(tool),
              tool: tool,
              onPress: (_) {},
              shapeKind: fresh.activeShapeKind ?? CanvasShapeKind.rect,
              brushLibrary: const SizedBox.shrink(),
            ),
          ),
        );
        final selected = tester
            .widgetList<ListTile>(find.byType(ListTile))
            .where((tile) => tile.selected);
        expect(selected, hasLength(1), reason: '$tool');
      }
    });

    testWidgets('the select tool lists its shapes and picks one on tap', (
      tester,
    ) async {
      final pressed = <ToolPress>[];
      await tester.pumpWidget(
        app(
          ToolLibraryPanel(
            tool: CanvasTool.select,
            onPress: pressed.add,
            brushLibrary: const SizedBox.shrink(),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey<String>('sub-tool-select-rect')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('sub-tool-select-lasso')),
      );
      expect(pressed, [
        const ShapeTilePress(CanvasTool.select, CanvasShapeKind.lasso),
      ]);
    });

    testWidgets('every shape a drag-out verb speaks gets a tile under it, '
        'and no other shape does', (tester) async {
      // The point of the shared vocabulary: adding a CanvasShapeKind must
      // not need a hand-written tile per verb. If this fails after a shape
      // is added, some verb was left behind.
      // ↩️It read 「every shape under every verb」 until the shape tool
      // (I-69) brought the line, which only a verb that DRAWS speaks.
      for (final (verb, prefix) in const [
        (CanvasTool.select, 'sub-tool-select'),
        (CanvasTool.cut, 'sub-tool-cut'),
        (CanvasTool.shape, 'sub-tool-shape'),
      ]) {
        await tester.pumpWidget(
          app(
            ToolLibraryPanel(
              tool: verb,
              onPress: (_) {},
              brushLibrary: const SizedBox.shrink(),
            ),
          ),
        );
        expect(canvasToolShapes(verb), isNotEmpty, reason: '$verb');
        for (final kind in CanvasShapeKind.values) {
          expect(
            find.byKey(ValueKey<String>('$prefix-${kind.name}')),
            canvasToolShapes(verb).contains(kind)
                ? findsOneWidget
                : findsNothing,
            reason: '$verb / $kind',
          );
        }
      }
    });

    testWidgets('the shape tool lists the four shapes it draws and picks one '
        'on tap', (tester) async {
      final pressed = <ToolPress>[];
      await tester.pumpWidget(
        app(
          ToolLibraryPanel(
            tool: CanvasTool.shape,
            onPress: pressed.add,
            brushLibrary: const SizedBox.shrink(),
          ),
        ),
      );
      expect(
        tester.widgetList<ListTile>(find.byType(ListTile)),
        hasLength(4),
        reason: 'a rectangle, an ellipse, a regular polygon and a line',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('sub-tool-shape-line')),
      );
      expect(pressed, [
        const ShapeTilePress(CanvasTool.shape, CanvasShapeKind.line),
      ]);
    });

    /// 🗣️유저 2026-11-20 「한 줄 + 넘치면 …」 (card
    /// a-long-word-breaks-mid-word-in-the-tool-list-at-the-floor-width,
    /// Q1): the guide rows' and the settings names' rule. ↩️A name wrapped,
    /// and a word longer than the row broke in its middle.
    testWidgets('a sub-tool\'s name stands on one line — a name longer than '
        'its room ends in … rather than breaking a word', (tester) async {
      var cut = 0;
      for (final tool in [
        CanvasTool.select,
        CanvasTool.cut,
        CanvasTool.fill,
        CanvasTool.move,
      ]) {
        await tester.pumpWidget(
          app(
            Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 160,
                child: ToolLibraryPanel(
                  key: ValueKey<String>('narrow-$tool'),
                  tool: tool,
                  brushLibrary: const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        );
        final tiles = find.byWidgetPredicate(
          (widget) =>
              widget is ListTile &&
              '${widget.key}'.contains('sub-tool-'),
        );
        expect(tiles, findsWidgets, reason: '⛔premise: $tool has sub-tools');
        for (final tile in tiles.evaluate()) {
          final name = find.descendant(
            of: find.byKey(tile.widget.key!),
            matching: find.byType(EllipsisText),
          );
          expect(name, findsOneWidget, reason: '${tile.widget.key}');
          final paragraph = tester.renderObject<RenderParagraph>(name);
          expect(
            paragraph.size.height,
            lessThanOrEqualTo(
              paragraph.getMinIntrinsicHeight(double.infinity) + 0.5,
            ),
            reason: '${tile.widget.key} stands on one line',
          );
          if (paragraph.didExceedMaxLines) cut++;
        }
      }
      expect(cut, greaterThan(0), reason: '⛔LIVENESS: a name was cut');
    });
  });

  group('the fill tool lists a bucket and the shapes', () {
    testWidgets('both fill tiles show the same list', (tester) async {
      for (final verb in [CanvasTool.fill, CanvasTool.fillShape]) {
        await tester.pumpWidget(
          app(
            ToolLibraryPanel(
              tool: verb,
              onPress: (_) {},
              brushLibrary: const SizedBox.shrink(),
            ),
          ),
        );
        expect(
          find.byKey(const ValueKey<String>('sub-tool-fill-bucket')),
          findsOneWidget,
          reason: '$verb',
        );
        for (final kind in CanvasShapeKind.values) {
          expect(
            find.byKey(ValueKey<String>('sub-tool-fill-${kind.name}')),
            // A line has no inside to fill.
            canvasShapeEncloses(kind) ? findsOneWidget : findsNothing,
            reason: '$verb / $kind',
          );
        }
      }
    });

    testWidgets('a fill shape tile enters the shape-fill verb', (tester) async {
      final picked = <ToolPress>[];
      await tester.pumpWidget(
        app(
          ToolLibraryPanel(
            tool: CanvasTool.fill,
            onPress: picked.add,
            brushLibrary: const SizedBox.shrink(),
          ),
        ),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('sub-tool-fill-ellipse')),
      );
      expect(picked, [
        const ShapeTilePress(CanvasTool.fillShape, CanvasShapeKind.ellipse),
      ]);
    });

    testWidgets('the shape tile settings drop the knobs that read the '
        'picture', (tester) async {
      // 유저 확정 ⑥: 타일별 패널, 해당하는 설정이 보이도록. Tolerance and
      // gap close are questions about where a flood may go, and a drawn
      // outline never asks one.
      await tester.pumpWidget(
        app(
          ToolSettingsPanel(
            state: BrushToolState.defaults.copyWith(
              tool: CanvasTool.fillShape,
            ),
            onChanged: (_) {},
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey<String>('tool-settings-fill-shape')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('fill-tolerance-slider')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('fill-gap-close-slider')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('fill-shape-anti-alias-switch')),
        findsOneWidget,
        reason: 'the edge IS shared — both tiles end in a coverage mask',
      );
    });
  });

  group('blend modes live on the tool (유저 확정)', () {
    test('the fill and the brush keep separate blends', () {
      // Otherwise painting shadows on multiply and then reaching for the
      // bucket fills on multiply too — a setting arriving from another
      // tool unannounced.
      final state = BrushToolState.defaults
          .copyWith(tool: CanvasTool.brush)
          .withActiveBlendMode(BrushBlendMode.multiply)
          .copyWith(tool: CanvasTool.fill)
          .withActiveBlendMode(BrushBlendMode.behind);
      expect(state.blendMode, BrushBlendMode.multiply);
      expect(state.fillBlendMode, BrushBlendMode.behind);
      expect(state.activeBlendMode, BrushBlendMode.behind);
      expect(
        state.copyWith(tool: CanvasTool.brush).activeBlendMode,
        BrushBlendMode.multiply,
      );
    });

    test('each fill tile keeps its own blend', () {
      // 🗣️I-190-Q8 (유저 2026-12-04): 「타일(서브도구)마다 전부 따로」.
      // ↩️유저 확정 08-13 「채우기 툴 하나로 공유」 — the bucket and the
      // shapes were one tool wearing two ways of choosing an area.
      final state = BrushToolState.defaults
          .copyWith(tool: CanvasTool.fillShape)
          .withActiveBlendMode(BrushBlendMode.behind);
      expect(state.activeBlendMode, BrushBlendMode.behind);
      expect(
        state.copyWith(tool: CanvasTool.fill).activeBlendMode,
        BrushBlendMode.color,
        reason: 'the bucket, fresh',
      );
      expect(
        state
            .withShapeKind(CanvasShapeKind.lasso, forTool: CanvasTool.fillShape)
            .activeBlendMode,
        BrushBlendMode.color,
        reason: 'the lasso fill, fresh',
      );
    });

    test('⛔THE PADLOCK IS GONE — there is nothing left to pin', () {
      // 유저 2026-09-08: 「사실상 이제와서 자물쇠 의미가 없어진거같은데 …
      // 3번으로 자물쇠 삭제 가자」. A brush's blend used to need a PIN to
      // survive a brush swap; now it survives because it IS the brush's,
      // and the fill's survives because the fill is a different drawer.
      // Both promises the padlock made are structural, so it made none.
      final fill = BrushToolState.defaults
          .copyWith(tool: CanvasTool.fill)
          .withActiveBlendMode(BrushBlendMode.behind);
      expect(fill.activeBlendMode, BrushBlendMode.behind);

      final brush = fill
          .copyWith(tool: CanvasTool.brush)
          .withActiveBlendMode(BrushBlendMode.multiply);
      expect(brush.activeBlendMode, BrushBlendMode.multiply);
      expect(
        brush.copyWith(tool: CanvasTool.fill).activeBlendMode,
        BrushBlendMode.behind,
        reason: 'the fill kept its own without anyone locking it',
      );
    });

    test('the eraser IS the erase blend and outranks everything', () {
      final state = BrushToolState.defaults
          .copyWith(tool: CanvasTool.eraser)
          .copyWith(blendMode: BrushBlendMode.multiply);
      expect(state.activeBlendMode, BrushBlendMode.erase);
      expect(state.toInputSettings().erase, isTrue);
    });

    test('the fill carries its blend into the commit', () {
      // The regression this whole thread exists to prevent: the fill used
      // to hardcode srcOver and ignore the control the strip was showing.
      final state = BrushToolState.defaults
          .copyWith(tool: CanvasTool.fill)
          .withActiveBlendMode(BrushBlendMode.behind);
      expect(state.toInputSettings().blendMode, BrushBlendMode.behind);
      final erasing = state.withActiveBlendMode(BrushBlendMode.erase);
      expect(erasing.toInputSettings().erase, isTrue, reason: '도형 지우기');
    });

    // TP2: the whole table, spelled out by hand — which is what makes it a
    // contract. A tool added later lands here as a row of falses and has to
    // be argued into each column.
    test('every tool declares which strip parameters it honours', () {
      const table = <CanvasTool, Set<ToolParameter>>{
        CanvasTool.brush: {...ToolParameter.values},
        CanvasTool.eraser: {...ToolParameter.values},
        // The fills and the stamp composite and take an opacity; their AREA
        // comes from the flood, the drawn outline or the held piece, never
        // from the tip width, and one tap is not a stroke.
        CanvasTool.fill: {ToolParameter.blend, ToolParameter.opacity},
        CanvasTool.fillShape: {ToolParameter.blend, ToolParameter.opacity},
        CanvasTool.cutStamp: {ToolParameter.blend, ToolParameter.opacity},
        CanvasTool.cut: {},
        // I-163: it runs from its settings' 「실행」 — nothing is drawn.
        CanvasTool.cutWhole: {},
        CanvasTool.select: {},
        CanvasTool.move: {},
        CanvasTool.guide: {},
        CanvasTool.eyedropper: {},
        // The text's size and colour are its own, in the tool settings.
        CanvasTool.text: {},
        // The shape tool draws with the brush in hand: its size and its
        // opacity, under a blend of its own. No pen is read.
        CanvasTool.shape: {
          ToolParameter.blend,
          ToolParameter.size,
          ToolParameter.opacity,
        },
      };
      expect(
        table.keys.toSet(),
        CanvasTool.values.toSet(),
        reason: 'a new tool must answer this table',
      );
      for (final entry in table.entries) {
        final state = BrushToolState.defaults.copyWith(tool: entry.key);
        for (final parameter in ToolParameter.values) {
          expect(
            state.supports(parameter),
            entry.value.contains(parameter),
            reason: '${entry.key} / $parameter',
          );
        }
        expect(
          state.toolHasBlendMode,
          entry.value.contains(ToolParameter.blend),
          reason: 'the blend getter reads the same table (${entry.key})',
        );
      }
    });

    // The rail's group table, by hand for the same reason as the one above:
    // a tool added later has to declare which BUTTON it answers to instead
    // of quietly becoming a button of its own.
    test('every tool declares which rail button it lives under', () {
      const groups = <CanvasTool, CanvasTool>{
        CanvasTool.brush: CanvasTool.brush,
        CanvasTool.eraser: CanvasTool.eraser,
        CanvasTool.eyedropper: CanvasTool.eyedropper,
        // The two groups with more than one tile.
        CanvasTool.fill: CanvasTool.fill,
        CanvasTool.fillShape: CanvasTool.fill,
        CanvasTool.cut: CanvasTool.cut,
        CanvasTool.cutStamp: CanvasTool.cut,
        CanvasTool.cutWhole: CanvasTool.cut,
        CanvasTool.guide: CanvasTool.guide,
        CanvasTool.select: CanvasTool.select,
        CanvasTool.move: CanvasTool.move,
        CanvasTool.text: CanvasTool.text,
        CanvasTool.shape: CanvasTool.shape,
      };
      expect(
        groups.keys.toSet(),
        CanvasTool.values.toSet(),
        reason: 'a new tool must answer this table',
      );
      for (final entry in groups.entries) {
        expect(
          canvasToolRailGroup(entry.key),
          entry.value,
          reason: '${entry.key}',
        );
      }
      for (final tool in CanvasTool.values) {
        final group = canvasToolRailGroup(tool);
        expect(
          canvasToolRailGroup(group),
          group,
          reason: 'a group is named by one of its own members ($tool)',
        );
        // The predicates that LIGHT the two shared buttons have to agree
        // with the table that RE-ENTERS them, or a tile could highlight one
        // button and be restored by another.
        expect(
          canvasToolFills(tool),
          group == CanvasTool.fill,
          reason: '$tool',
        );
        expect(
          canvasToolUsesCutPiece(tool),
          group == CanvasTool.cut,
          reason: '$tool',
        );
      }
    });

    test('TP1: opacity is remembered per tool — and per fill tile', () {
      // 유저: "필 툴도 불투명도 설정하면 그거대로 채워지게. 그렇다고 거기서
      // 브러시툴로 바꾼다고해서 필 툴의 불투명도 남는다거나."
      final state = BrushToolState.defaults
          .copyWith(tool: CanvasTool.brush)
          .withActiveOpacity(0.4)
          .copyWith(tool: CanvasTool.fill)
          .withActiveOpacity(0.8)
          .copyWith(tool: CanvasTool.cutStamp)
          .withActiveOpacity(0.25);

      expect(state.activeOpacity, 0.25);
      expect(
        state.copyWith(tool: CanvasTool.brush).activeOpacity,
        0.4,
        reason: 'the brush kept its own',
      );
      expect(
        state.copyWith(tool: CanvasTool.fill).activeOpacity,
        0.8,
        reason: 'and the fill kept its own',
      );
      expect(
        state.copyWith(tool: CanvasTool.fillShape).activeOpacity,
        1.0,
        reason: 'the shape fill keeps its own (I-190-Q8 — ↩️one for both)',
      );
      expect(
        state.opacity,
        0.4,
        reason: "the brush's opacity is still the shape's, so presets carry it",
      );
    });

    test('the stamp keeps its own blend, and its own pin', () {
      // Sharing the brush's field would mean painting shadows on multiply
      // and then dropping a stamp on multiply — the leak the fill's own
      // field was split off to stop, one tool over.
      final stamp = BrushToolState.defaults
          .copyWith(tool: CanvasTool.cutStamp)
          .withActiveBlendMode(BrushBlendMode.behind);
      expect(stamp.activeBlendMode, BrushBlendMode.behind);
      expect(
        stamp.copyWith(tool: CanvasTool.brush).activeBlendMode,
        BrushBlendMode.color,
        reason: 'the brush never hears about it',
      );

      expect(
        stamp
            .copyWith(tool: CanvasTool.brush)
            .withActiveBlendMode(BrushBlendMode.multiply)
            .copyWith(tool: CanvasTool.cutStamp)
            .activeBlendMode,
        BrushBlendMode.behind,
        reason: 'and it never hears about the brush either',
      );
    });

    test('picking a tip keeps every hand setting', () {
      // `withMask` rebuilds the state through the raw constructor, which
      // DEFAULTS whatever it is not handed — so this used to snap the three
      // remembered outlines back to the rectangle and both blends back to
      // Color every time a tip was chosen.
      final before = BrushToolState.defaults
          .withShapeKind(CanvasShapeKind.lasso, forTool: CanvasTool.select)
          .withShapeKind(CanvasShapeKind.polygon, forTool: CanvasTool.cut)
          .copyWith(tool: CanvasTool.fill)
          .withActiveBlendMode(BrushBlendMode.multiply)
          .copyWith(tool: CanvasTool.cutStamp)
          .withActiveBlendMode(BrushBlendMode.behind);
      // ↩️A tip went through `withMask` too; the tips are a list written
      // with `copyWith` now (F-176-Q3), and a mask still takes `withMask` —
      // both are a pick, so both are held to it.
      for (final after in [
        before.withMask(BrushMaskSlot.dual, null),
        before.copyWith(tips: const []),
      ]) {
        expect(after.selectShape, CanvasShapeKind.lasso);
        expect(after.cutShape, CanvasShapeKind.polygon);
        expect(after.fillBlendMode, BrushBlendMode.multiply);
        expect(after.cutStampBlendMode, BrushBlendMode.behind);
        expect(after.tool, CanvasTool.cutStamp);
      }
    });
  });

  group('the polygon confirm button', () {
    const buttonKey = ValueKey<String>('selection-close-polygon-button');

    Future<void> pumpSettings(
      WidgetTester tester, {
      required CanvasShapeKind shape,
      required int points,
      CanvasSelectionCommands? commands,
      CanvasTool tool = CanvasTool.select,
    }) async {
      final channel = commands ?? CanvasSelectionCommands();
      for (var i = 0; i < points; i += 1) {
        channel.addPolygonPoint(CanvasPoint(x: i * 10, y: i * 10));
      }
      await tester.pumpWidget(
        app(
          ToolSettingsPanel(
            state: BrushToolState.defaults.withShapeKind(shape, forTool: tool),
            onChanged: (_) {},
            selectionCommands: channel,
            canvasTraces: CanvasTraces([channel]),
          ),
        ),
      );
      await tester.pump();
    }

    // 🗣️F-478-Q1 (유저 2026-10-27): 「없앤다 — 그 모양 · 모드에 필요할 때만
    // 있다」 — 「도형닫기가 필요없는 사각형 타원 올가미 전체등은 해당 버튼
    // 삭제」. Every shape but the polygon finishes on the release of one
    // drag. ↩️It kept its place, dead, for them (tool-settings-panel-tidy,
    // 유저 2026-10-10: 「자리를 늘 두고 아닐 때는 흐리게」), and before that
    // was absent for them.
    for (final tool in const [
      CanvasTool.select,
      CanvasTool.cut,
      CanvasTool.fillShape,
    ]) {
      testWidgets('stands for the polygon alone — under ${tool.name}', (
        tester,
      ) async {
        for (final shape in canvasToolShapes(tool)) {
          await pumpSettings(tester, shape: shape, points: 0, tool: tool);
          final polygon = shape == CanvasShapeKind.polygon;
          expect(
            find.byKey(buttonKey),
            polygon ? findsOneWidget : findsNothing,
            reason: '$shape',
          );
          if (!polygon && tool != CanvasTool.select) {
            expect(
              tester.getSize(find.byType(ToolSettingActions)).height,
              0,
              reason: '$shape: nothing else stands on the line, and an '
                  'empty block takes no room',
            );
          }
        }
      });
    }

    testWidgets('is dead until three vertices are down', (tester) async {
      await pumpSettings(
        tester,
        shape: CanvasShapeKind.polygon,
        points: 2,
      );
      expect(
        tester.toolSettingAction(find.byKey(buttonKey)).onPressed,
        isNull,
      );
    });

    testWidgets('comes alive as the third goes down', (tester) async {
      final commands = CanvasSelectionCommands();
      await pumpSettings(
        tester,
        shape: CanvasShapeKind.polygon,
        points: 2,
        commands: commands,
      );

      commands.addPolygonPoint(CanvasPoint(x: 40, y: 0));
      // The channel tells of it on a microtask; the frame comes after.
      await tester.pump(Duration.zero);

      expect(
        tester.toolSettingAction(find.byKey(buttonKey)).onPressed,
        isNotNull,
      );
    });

    // Every tool that traces a polygon closes it from its own settings.
    for (final tool in const [
      CanvasTool.select,
      CanvasTool.cut,
      CanvasTool.fillShape,
    ]) {
      testWidgets('closes the trace when pressed — under ${tool.name}', (
        tester,
      ) async {
        final commands = CanvasSelectionCommands();
        await pumpSettings(
          tester,
          shape: CanvasShapeKind.polygon,
          points: 3,
          commands: commands,
          tool: tool,
        );
        await tester.tap(find.byKey(buttonKey));
        await tester.pump();
        expect(commands.hasOpenPolygon, isFalse);
      });
    }
  });

  // 🚨I-23 — 유저 2026-09-12: 「선택반전기능. 내용은 선택되지 않은 부분을
  // 선택함. 위치는 선택툴일때의 툴설정. 버튼.」 Two walls, two buttons
  // (I-108, 유저 2026-10-18: 「버튼 나눠서 용지 내 선택 반전, 용지 밖까지?
  // 선택 반전 이렇게 버튼 두개로」).
  group('선택 반전 in the selection tool\'s settings', () {
    const canvas = CanvasSize(width: 20, height: 15);
    final walls = {
      'selection-invert-in-canvas-button': canvas.canvasRect,
      'selection-invert-button': canvas
          .pasteboardAt(PasteboardReach.whole)
          .rect,
    };

    CanvasSelectionRegion selected() => CanvasSelectionRegion.shape(
      CanvasSelectionShape.rect(left: 2, top: 3, right: 12, bottom: 9),
    );

    Future<void> pumpSelectSettings(
      WidgetTester tester, {
      required CanvasSelectionCommands commands,
      CanvasSize? canvasSize = canvas,
    }) async {
      await tester.pumpWidget(
        app(
          ToolSettingsPanel(
            state: BrushToolState.defaults.copyWith(tool: CanvasTool.select),
            onChanged: (_) {},
            selectionCommands: commands,
            pasteboard: canvasSize?.pasteboardAt(PasteboardReach.whole),
          ),
        ),
      );
      await tester.pump();
    }

    for (final MapEntry(key: keyValue, value: wall) in walls.entries) {
      final buttonKey = ValueKey<String>(keyValue);
      ToolSettingAction button(WidgetTester tester) =>
          tester.toolSettingAction(find.byKey(buttonKey));

      group(keyValue, () {
        testWidgets('stands in one place, live, with a selection and '
            'without', (tester) async {
          final commands = CanvasSelectionCommands();
          await pumpSelectSettings(tester, commands: commands);
          final without = tester.getRect(find.byKey(buttonKey));
          expect(
            button(tester).onPressed,
            isNotNull,
            reason: 'nothing selected still inverts — to the whole wall',
          );

          commands.setRegion(selected());
          await tester.pump();

          expect(tester.getRect(find.byKey(buttonKey)), without);
          expect(button(tester).onPressed, isNotNull);
        });

        testWidgets('a tap inverts the selection within its wall', (
          tester,
        ) async {
          final commands = CanvasSelectionCommands()..setRegion(selected());
          await pumpSelectSettings(tester, commands: commands);

          await tester.tap(find.byKey(buttonKey));
          await tester.pump();

          expect(
            commands.region,
            CanvasSelectionRegion.invertedWithin(selected(), wall),
          );
        });

        testWidgets('is greyed, never gone, with no canvas to take a wall '
            'from', (tester) async {
          await pumpSelectSettings(
            tester,
            commands: CanvasSelectionCommands(),
            canvasSize: null,
          );

          expect(find.byKey(buttonKey), findsOneWidget);
          expect(button(tester).onPressed, isNull);
        });
      });
    }
  });

  group('shape memory (유저 확정: 도형은 동사별로 기억)', () {
    test('picking a shape for one verb leaves the other verb alone', () {
      final state = BrushToolState.defaults
          .withShapeKind(CanvasShapeKind.lasso, forTool: CanvasTool.select)
          .withShapeKind(CanvasShapeKind.rect, forTool: CanvasTool.cut);
      expect(state.selectShape, CanvasShapeKind.lasso);
      expect(state.cutShape, CanvasShapeKind.rect);
    });

    test('a shape tile also enters its verb', () {
      final state = BrushToolState.defaults
          .copyWith(tool: CanvasTool.cutStamp)
          .withShapeKind(CanvasShapeKind.lasso, forTool: CanvasTool.cut);
      expect(state.tool, CanvasTool.cut);
      expect(state.cutShape, CanvasShapeKind.lasso);
    });

    test('leaving the tool and coming back restores the outline', () {
      // What the rail's single Select button used to need a remembered
      // variant for: the memory is the state now, so a round trip through
      // another tool cannot lose it.
      final armed = BrushToolState.defaults.withShapeKind(
        CanvasShapeKind.lasso,
        forTool: CanvasTool.select,
      );
      final roundTrip = armed
          .copyWith(tool: CanvasTool.brush)
          .copyWith(tool: CanvasTool.select);
      expect(roundTrip.activeShapeKind, CanvasShapeKind.lasso);
    });

    test('applying a brush preset does not reset the outlines', () {
      // A preset is a brush; which outline the select and cut tools drag is
      // not part of one.
      final armed = BrushToolState.defaults
          .withShapeKind(CanvasShapeKind.lasso, forTool: CanvasTool.select)
          .withShapeKind(CanvasShapeKind.lasso, forTool: CanvasTool.cut);
      final applied = armed.withPreset(
        BrushPreset(
          id: const BrushPresetId('defaults'),
          name: 'defaults',
          settings: BrushToolState.defaults.toBrushSettings(),
        ),
        tool: CanvasTool.brush,
      );
      expect(applied.selectShape, CanvasShapeKind.lasso);
      expect(applied.cutShape, CanvasShapeKind.lasso);
    });

    test('verbs that trace nothing store no outline', () {
      final state = BrushToolState.defaults.withShapeKind(
        CanvasShapeKind.lasso,
        forTool: CanvasTool.move,
      );
      expect(state, BrushToolState.defaults);
      expect(state.activeShapeKind, isNull);
    });

    test('the outline is part of state identity', () {
      // Otherwise a listener can skip the rebuild that repaints the tiles.
      final rect = BrushToolState.defaults.withShapeKind(
        CanvasShapeKind.rect,
        forTool: CanvasTool.select,
      );
      final lasso = BrushToolState.defaults.withShapeKind(
        CanvasShapeKind.lasso,
        forTool: CanvasTool.select,
      );
      expect(rect == lasso, isFalse);
      expect(rect.hashCode == lasso.hashCode, isFalse);
    });

    testWidgets('the transform tool lists 일반/자유/메쉬 and picking one '
        'writes the MODE, not the tool', (tester) async {
      final options = ValueNotifier(TransformToolOptions.defaults);
      addTearDown(options.dispose);
      final tool = PaintToolStateNotifier(
        BrushToolState.defaults.copyWith(tool: CanvasTool.move),
      );
      addTearDown(tool.dispose);
      var toolAnnouncements = 0;
      tool.addListener(() => toolAnnouncements++);
      await tester.pumpWidget(
        app(
          ToolLibraryPanel(
            tool: CanvasTool.move,
            onPress: (press) =>
                pressTool(press, tool: tool, transform: options),
            brushLibrary: const SizedBox.shrink(),
            transformOptions: options,
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey<String>('sub-tool-transform-normal')),
        findsOneWidget,
      );

      // The mesh's only entrance. It used to be a button in Tool Settings
      // that needed no selection to work; the tile inherits that — nothing
      // here knows or cares whether anything is selected.
      await tester.tap(
        find.byKey(const ValueKey<String>('sub-tool-transform-mesh')),
      );
      await tester.pump();
      expect(options.value.mode, TransformMode.mesh);
      expect(
        toolAnnouncements,
        0,
        reason:
            'a mode is a setting — a tool change announced on the way past '
            'would confirm the open box',
      );
    });
  });

  group('ToolSettingsPanel', () {
    testWidgets('🚨H35: the tool panels\' lists keep their bar in view — '
        'the library\'s tiles and every tool\'s settings', (tester) async {
      // 유저 2026-09-11: 「내용물에 공통적으로 스크롤바 넣자. 항상 보이도록
      // … 일단 툴설정패널에도 넣고싶거든. 당장은 그 두개만」.
      for (final tool in [
        CanvasTool.select,
        CanvasTool.cut,
        CanvasTool.fill,
        CanvasTool.move,
      ]) {
        await tester.pumpWidget(
          app(
            ToolLibraryPanel(
              key: ValueKey<String>('library-$tool'),
              tool: tool,
              brushLibrary: const SizedBox.shrink(),
            ),
          ),
        );
        expect(find.byType(ContentScrollbar), findsOneWidget, reason: '$tool');
      }
      for (final tool in [
        CanvasTool.brush,
        CanvasTool.fill,
        CanvasTool.select,
        CanvasTool.eyedropper,
      ]) {
        await tester.pumpWidget(
          app(
            ToolSettingsPanel(
              key: ValueKey<String>('settings-$tool'),
              state: BrushToolState.defaults.copyWith(tool: tool),
              onChanged: (_) {},
            ),
          ),
        );
        expect(find.byType(ContentScrollbar), findsOneWidget, reason: '$tool');
      }
    });

    testWidgets('fill shows the flood knobs and reports edits', (tester) async {
      final changes = <FloodFillOptions>[];
      await tester.pumpWidget(
        app(
          ToolSettingsPanel(
            state: BrushToolState.defaults.copyWith(tool: CanvasTool.fill),
            onChanged: (state) => changes.add(state.fillOptions),
          ),
        ),
      );
      expect(
        find.byKey(const ValueKey<String>('fill-tolerance-slider')),
        findsOneWidget,
      );

      await tester.pressRingIn(
        find.byKey(const ValueKey<String>('fill-anti-alias-switch')),
      );
      await tester.pump();
      expect(changes, hasLength(1));
      expect(
        changes.single.antiAlias,
        isTrue,
        reason: 'turned on from F-687\'s 「기본값 없음」',
      );
      expect(changes.single.tolerance, 32, reason: 'other knobs untouched');

      // I-160 「연속 채우기」.
      final continuous = find.byKey(
        const ValueKey<String>('fill-continuous-switch'),
      );
      await tester.ensureVisible(continuous);
      await tester.pump();
      await tester.pressRingIn(continuous);
      await tester.pump();
      expect(changes, hasLength(2));
      expect(changes.last.continuous, isTrue);
      expect(changes.last.antiAlias, isFalse, reason: 'other knobs untouched');
    });

    testWidgets('I-160: the gradient\'s knobs stand under it while it is on, '
        'and each reports its own edit', (tester) async {
      final changes = <FloodFillOptions>[];
      Future<void> pumpWith(FillGradientOptions gradient) =>
          tester.pumpWidget(
            app(
              ToolSettingsPanel(
                state: BrushToolState.defaults.copyWith(
                  tool: CanvasTool.fill,
                  fillOptions: FloodFillOptions(gradient: gradient),
                ),
                onChanged: (state) => changes.add(state.fillOptions),
              ),
            ),
          );
      Future<void> press(String key, {bool ring = false}) async {
        final target = find.byKey(ValueKey<String>(key));
        await tester.ensureVisible(target);
        await tester.pump();
        await (ring ? tester.pressRingIn(target) : tester.tap(target));
        await tester.pump();
      }

      await pumpWith(const FillGradientOptions());
      for (final key in [
        'fill-gradient-end-segments',
        'fill-gradient-reverse-switch',
        'fill-gradient-shape-segments',
      ]) {
        expect(find.byKey(ValueKey<String>(key)), findsNothing, reason: key);
      }
      await press('fill-gradient-switch', ring: true);
      expect(changes.last.gradient, const FillGradientOptions(enabled: true));

      const on = FillGradientOptions(enabled: true);
      await pumpWith(on);
      await press('fill-gradient-end-transparent');
      expect(
        changes.last.gradient,
        on.copyWith(end: FillGradientEnd.transparent),
      );
      await press('fill-gradient-reverse-switch', ring: true);
      expect(changes.last.gradient, on.copyWith(reversed: true));
      await press('fill-gradient-shape-radial');
      expect(
        changes.last.gradient,
        on.copyWith(shape: FillGradientShape.radial),
      );
      expect(changes.last.tolerance, 32, reason: 'other knobs untouched');
    });

    testWidgets('I-160: the shape fill has the same gradient knobs, on its own '
        'tile\'s setting (「올가미같은것도 올가미로 범위고르고 그 다음 드래그」)', (
      tester,
    ) async {
      final changes = <FloodFillOptions>[];
      const on = FillGradientOptions(enabled: true);
      await tester.pumpWidget(
        app(
          ToolSettingsPanel(
            state: BrushToolState.defaults.copyWith(
              tool: CanvasTool.fillShape,
              fillOptions: const FloodFillOptions(gradient: on),
            ),
            onChanged: (state) => changes.add(state.fillOptions),
          ),
        ),
      );
      final shape = find.byKey(
        const ValueKey<String>('fill-gradient-shape-radial'),
      );
      await tester.ensureVisible(shape);
      await tester.pump();
      await tester.tap(shape);
      await tester.pump();
      expect(
        changes.last.gradient,
        on.copyWith(shape: FillGradientShape.radial),
      );
      final gradient = find.byKey(
        const ValueKey<String>('fill-gradient-switch'),
      );
      await tester.ensureVisible(gradient);
      await tester.pump();
      await tester.pressRingIn(gradient);
      await tester.pump();
      expect(changes.last.gradient, const FillGradientOptions());
    });

    // 🗣️I-190-Q6 (유저 2026-12-04): 「같은 코드를 쓰는건 이해하지만
    // 설정자체를 같이쓰는건 별로」 — the same knobs, the shape tool's own value.
    testWidgets('I-190-Q6: the shape tool has the same gradient knobs where '
        'it lays an inside, on its own value — the fill tile\'s untouched', (
      tester,
    ) async {
      final changes = <BrushToolState>[];
      Future<void> pumpWith(ShapePart part) => tester.pumpWidget(
        app(
          ToolSettingsPanel(
            state: BrushToolState.defaults.copyWith(
              tool: CanvasTool.shape,
              drawShape: CanvasShapeKind.rect,
              shapeOptions: ShapeToolOptions(part: part),
            ),
            onChanged: changes.add,
          ),
        ),
      );
      final gradient = find.byKey(
        const ValueKey<String>('fill-gradient-switch'),
      );

      await pumpWith(ShapePart.line);
      expect(gradient, findsNothing, reason: 'no inside, no gradient');

      for (final part in [ShapePart.fill, ShapePart.lineAndFill]) {
        await pumpWith(part);
        await tester.ensureVisible(gradient);
        await tester.pump();
        await tester.pressRingIn(gradient);
        await tester.pump();
        expect(
          changes.last.shapeOptions.gradient,
          const FillGradientOptions(enabled: true),
          reason: part.name,
        );
        expect(
          changes.last.fillOptions.gradient,
          const FillGradientOptions(),
          reason: '${part.name}: ⛔the fill tile\'s',
        );
      }
    });

    testWidgets('painting tools keep the brush settings panel', (tester) async {
      await tester.pumpWidget(
        app(
          ToolSettingsPanel(
            state: BrushToolState.defaults,
            onChanged: (_) {},
          ),
        ),
      );
      // The panel itself: which of its rows stand is the brush's to say
      // (I-141). ↩️The flow bar stood for it, as the first knob a preset
      // carries once size left for the top strip.
      expect(
        find.byKey(const ValueKey<String>('brush-settings-panel')),
        findsOneWidget,
      );
    });
  });
}
