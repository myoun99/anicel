import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_shape.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/corner_roundness.dart';
import 'package:anicel/src/models/fill_gradient_options.dart';
import 'package:anicel/src/models/line_arrowheads.dart';
import 'package:anicel/src/models/shape_tool_options.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/paint_tool_state_notifier.dart';
import 'package:anicel/src/ui/brush/tool_choice.dart';
import 'package:anicel/src/ui/brush/tool_settings_panel.dart';
import 'package:anicel/src/ui/text/app_strings.dart' show AppText;
import 'package:anicel/src/ui/widgets/field_slider.dart';
import 'package:anicel/src/ui/widgets/pill_strip.dart';
import 'package:anicel/src/ui/widgets/settings_rows.dart';

import '../../helpers/boolean_dot_probe.dart';
import '../../helpers/number_pad_keyboard.dart';

/// I-69 — the shape tool's own settings, as 유저 answered them
/// (2026-10-08): Q1 「일반」 · Q5 「설정 스위치 + Shift」 · Q7 「새
/// 도형도구에서도 선/채움을 고르는 줄」 · Q8 「모서리: 각지게 | 둥글게」,
/// 「일반은 브러시랑 전혀 관계없는 독립적인것임」 · Q9 「채움은 타입과
/// 무관하다」.
///
/// What is pinned: the values are the TOOL'S (each of its tiles its own on
/// the tool state — 🗣️I-190-Q8, its own file pins that —
/// saved with the tools), the strip's size and opacity are the tool's own
/// wherever it does not draw with the brush, and every row of its settings
/// is always there — one that means nothing keeps its place and loses its
/// tap.
void main() {
  BrushToolState shapeTool({
    CanvasShapeKind shape = CanvasShapeKind.rect,
    ShapeToolOptions options = const ShapeToolOptions(),
  }) => BrushToolState.defaults.copyWith(
    tool: CanvasTool.shape,
    drawShape: shape,
    shapeOptions: options,
  );

  const plain = ShapeToolOptions(type: ShapeLineType.plain);
  const fill = ShapeToolOptions(part: ShapePart.fill);
  // 🗣️I-190-Q4 (유저 답 2026-12-04): 「선 + 채움 — 선은 주색, 채움은
  // 보조색」 — the third answer of 「그리기」.
  const both = ShapeToolOptions(part: ShapePart.lineAndFill);
  const bothPlain = ShapeToolOptions(
    part: ShapePart.lineAndFill,
    type: ShapeLineType.plain,
  );

  group('the options', () {
    test('a tool nobody has set lays a line, with the brush, unlocked', () {
      const fresh = ShapeToolOptions();
      expect(fresh.part, ShapePart.line);
      expect(fresh.type, ShapeLineType.brush);
      expect(fresh.corners, ShapeCorners.sharp);
      expect(fresh.antiAlias, isTrue);
      expect(fresh.ratioLock, isFalse);
      expect(fresh.fromCenter, isFalse, reason: 'from a corner');
      expect(fresh.turnsAfter, isFalse, reason: 'laid as it is let go');
      expect(fresh.opacity, 1);
      expect(fresh.size, ShapeToolOptions.defaultSize);
      expect(fresh.snapAngle, 45, reason: 'the eight ways');
      expect(fresh.roundness, CornerRoundness.sharp, reason: 'sharp corners');
      expect(fresh.arrowheads, LineArrowheads.none, reason: 'a line');
      expect(
        fresh.gradient,
        const FillGradientOptions(),
        reason: 'an inside in one colour',
      );
    });

    test('are written and read back whole', () {
      const set = ShapeToolOptions(
        part: ShapePart.fill,
        type: ShapeLineType.plain,
        size: 12.5,
        opacity: 0.4,
        antiAlias: false,
        corners: ShapeCorners.round,
        ratioLock: true,
        fromCenter: true,
        turnsAfter: true,
        snapAngle: 15,
        roundness: CornerRoundness(
          by: CornerRoundnessBy.ratio,
          ratio: 30,
          length: 12,
        ),
        arrowheads: LineArrowheads(ends: ArrowEnds.both, size: 32),
        gradient: FillGradientOptions(
          enabled: true,
          end: FillGradientEnd.transparent,
          reversed: true,
          shape: FillGradientShape.radial,
        ),
      );
      expect(ShapeToolOptions.fromJson(set.toJson()), set);
      expect(set, isNot(const ShapeToolOptions()));
      expect(set.hashCode, isNot(const ShapeToolOptions().hashCode));
      expect(ShapeToolOptions.fromJson(both.toJson()), both);
    });

    test('a line lays its line and a fill its inside; the line and fill '
        'lays both', () {
      expect(
        {
          for (final part in ShapePart.values)
            part: (part.laysLine, part.laysFill),
        },
        {
          ShapePart.line: (true, false),
          ShapePart.fill: (false, true),
          ShapePart.lineAndFill: (true, true),
        },
      );
    });

    test('each differs from the fresh ones by itself', () {
      const fresh = ShapeToolOptions();
      for (final other in [
        fresh.copyWith(part: ShapePart.fill),
        fresh.copyWith(type: ShapeLineType.plain),
        fresh.copyWith(size: 9),
        fresh.copyWith(opacity: 0.5),
        fresh.copyWith(antiAlias: false),
        fresh.copyWith(corners: ShapeCorners.round),
        fresh.copyWith(ratioLock: true),
        fresh.copyWith(snapAngle: 30),
        fresh.copyWith(fromCenter: true),
        fresh.copyWith(turnsAfter: true),
        fresh.copyWith(roundness: const CornerRoundness(length: 8)),
        fresh.copyWith(
          arrowheads: const LineArrowheads(ends: ArrowEnds.end),
        ),
        fresh.copyWith(arrowheads: const LineArrowheads(size: 9)),
        for (final gradient in const [
          FillGradientOptions(enabled: true),
          FillGradientOptions(end: FillGradientEnd.transparent),
          FillGradientOptions(reversed: true),
          FillGradientOptions(shape: FillGradientShape.radial),
        ])
          fresh.copyWith(gradient: gradient),
      ]) {
        expect(other, isNot(fresh));
        expect(ShapeToolOptions.fromJson(other.toJson()), other);
      }
    });

    test('🚨every part answers for itself: one this build cannot read keeps '
        'its default, and the rest still lands', () {
      final read = ShapeToolOptions.fromJson({
        'part': 'hatching',
        'type': 'plain',
        'size': -3,
        'opacity': 7,
        'antiAlias': 'yes',
        'corners': 'round',
        'ratioLock': true,
        'fromCenter': 1,
        'turnsAfter': 'on',
        'snapAngle': 91,
        'roundness': 'round',
        'arrowheads': 'up',
        'gradient': {'enabled': 'yes', 'end': 'sub', 'shape': 'spiral'},
      })!;
      expect(read.part, ShapePart.line, reason: 'a name nobody knows');
      expect(read.type, ShapeLineType.plain);
      expect(read.size, ShapeToolOptions.defaultSize, reason: 'no width');
      expect(read.opacity, 1, reason: 'out of range');
      expect(read.antiAlias, isTrue, reason: 'not a switch');
      expect(read.corners, ShapeCorners.round);
      expect(read.ratioLock, isTrue);
      expect(read.fromCenter, isFalse, reason: 'not a switch');
      expect(read.turnsAfter, isFalse, reason: 'not a switch');
      expect(read.snapAngle, 45, reason: 'past 90°');
      expect(read.roundness, CornerRoundness.sharp, reason: 'not a roundness');
      expect(read.arrowheads, LineArrowheads.none, reason: 'not heads');
      expect(
        read.gradient,
        const FillGradientOptions(),
        reason: 'not a switch, a known end, not a shape',
      );
    });

    test('what is not a set of options at all reads as none', () {
      expect(ShapeToolOptions.fromJson(null), isNull);
      expect(ShapeToolOptions.fromJson('plain'), isNull);
    });
  });

  group('the tool state', () {
    test('holds them, and a state that differs in them is another state', () {
      final a = shapeTool();
      final b = shapeTool(options: plain);
      expect(a.shapeOptions, const ShapeToolOptions());
      expect(a, isNot(b));
      expect(a.hashCode, isNot(b.hashCode));
      expect(b.copyWith(tool: CanvasTool.brush).shapeOptions, plain);
    });

    test('every way a state is made carries them', () {
      expect(BrushToolState(shapeOptions: plain).shapeOptions, plain);
      expect(BrushToolState.clamped(shapeOptions: plain).shapeOptions, plain);
      expect(
        BrushToolState.fromShape(
          BrushToolState.defaults.shape,
          shapeOptions: plain,
        ).shapeOptions,
        plain,
      );
      // A value of the brush set through the state rebuilds it.
      expect(shapeTool(options: plain).copyWith(size: 30).shapeOptions, plain);
      expect(
        shapeTool(options: plain)
            .withMask(BrushMaskSlot.values.first, null)
            .shapeOptions,
        plain,
      );
    });

    test('🚨a line has no inside: under the line tile the tool lays the '
        'line whatever was chosen — and what was chosen keeps', () {
      final onTheLine = shapeTool(shape: CanvasShapeKind.line, options: fill);
      expect(onTheLine.shapePart, ShapePart.line);
      expect(onTheLine.shapeOptions.part, ShapePart.fill, reason: 'kept');

      final backOnTheRect = onTheLine.withShapeKind(
        CanvasShapeKind.rect,
        forTool: CanvasTool.shape,
      );
      expect(
        backOnTheRect.shapePart,
        ShapePart.line,
        reason: 'the rectangle\'s own, fresh (I-190-Q8)',
      );
      expect(
        backOnTheRect
            .withShapeKind(CanvasShapeKind.line, forTool: CanvasTool.shape)
            .shapeOptions
            .part,
        ShapePart.fill,
        reason: 'the line keeps what was chosen on it',
      );
      expect(shapeTool(options: fill).shapePart, ShapePart.fill);
      expect(
        shapeTool(shape: CanvasShapeKind.ellipse, options: fill).shapePart,
        ShapePart.fill,
      );
    });

    test('it draws with the brush only where it lays a line of the brush '
        'type', () {
      expect(shapeTool().shapeDrawsWithTheBrush, isTrue);
      expect(shapeTool(options: plain).shapeDrawsWithTheBrush, isFalse);
      expect(shapeTool(options: fill).shapeDrawsWithTheBrush, isFalse);
      expect(shapeTool(options: both).shapeDrawsWithTheBrush, isTrue);
      expect(shapeTool(options: bothPlain).shapeDrawsWithTheBrush, isFalse);
      expect(
        shapeTool(
          shape: CanvasShapeKind.line,
          options: fill,
        ).shapeDrawsWithTheBrush,
        isTrue,
        reason: 'under the line tile the fill is a line, of the brush type',
      );
    });
  });

  // 유저 (TP1): 「툴마다 기억하게해서 … 거기서 브러시툴로 바꾼다고해서 필 툴의
  // 불투명도 남는다거나 없게」 — the same law, for the shape tool's own.
  group('the strip\'s size and opacity are the active tool\'s', () {
    final brush = BrushToolState.defaults.copyWith(size: 40, opacity: 0.8);

    test('a line of the brush type: the brush\'s', () {
      final tool = brush.copyWith(tool: CanvasTool.shape);
      expect(tool.activeSize, 40);
      expect(tool.activeOpacity, 0.8);

      final set = tool.withActiveSize(55).withActiveOpacity(0.3);
      expect(set.size, 55);
      expect(set.opacity, 0.3);
      expect(set.shapeOptions, const ShapeToolOptions(), reason: 'untouched');
    });

    test('🚨a plain line: the tool\'s own — the brush\'s are not read, and '
        'not written', () {
      final tool = brush.copyWith(
        tool: CanvasTool.shape,
        shapeOptions: plain.copyWith(size: 6, opacity: 0.5),
      );
      expect(tool.activeSize, 6);
      expect(tool.activeOpacity, 0.5);

      final set = tool.withActiveSize(9).withActiveOpacity(0.25);
      expect(set.shapeOptions.size, 9);
      expect(set.shapeOptions.opacity, 0.25);
      expect(set.size, 40, reason: 'the brush keeps its size');
      expect(set.opacity, 0.8, reason: 'and its opacity');
    });

    test('a fill: the tool\'s own opacity', () {
      final tool = brush.copyWith(
        tool: CanvasTool.shape,
        shapeOptions: fill.copyWith(opacity: 0.6),
      );
      expect(tool.activeOpacity, 0.6);
      expect(tool.withActiveOpacity(0.1).shapeOptions.opacity, 0.1);
      expect(tool.withActiveOpacity(0.1).opacity, 0.8);
    });

    test('what is set is held to the range the strip has', () {
      final tool = shapeTool(options: plain);
      expect(
        tool.withActiveSize(-5).shapeOptions.size,
        BrushToolState.clampSize(-5),
      );
      expect(
        tool.withActiveSize(1e9).shapeOptions.size,
        BrushToolState.clampSize(1e9),
      );
      expect(
        tool.withActiveSize(0.3).shapeOptions.size,
        0.3,
        reason: 'under a pixel, as the brush (size-rack-0-7-under-the-brush-'
            'floor)',
      );
      expect(tool.withActiveOpacity(3).shapeOptions.opacity, 1);
    });

    test('another tool in hand: the shape tool\'s own are nobody\'s', () {
      final tool = brush.copyWith(
        shapeOptions: plain.copyWith(size: 6, opacity: 0.5),
      );
      expect(tool.tool, CanvasTool.brush, reason: '⛔premise');
      expect(tool.activeSize, 40);
      expect(tool.activeOpacity, 0.8);
      expect(tool.withActiveSize(12).shapeOptions.size, 6);
    });

    test('what the strip offers: a fill has no width, and no tool of this '
        'kind reads the pen\'s pressure', () {
      for (final tool in [
        shapeTool(),
        shapeTool(options: plain),
        shapeTool(options: fill),
      ]) {
        expect(tool.supports(ToolParameter.blend), isTrue);
        expect(tool.supports(ToolParameter.opacity), isTrue);
        expect(tool.supports(ToolParameter.pressure), isFalse);
      }
      expect(shapeTool().supports(ToolParameter.size), isTrue);
      expect(shapeTool(options: plain).supports(ToolParameter.size), isTrue);
      expect(shapeTool(options: fill).supports(ToolParameter.size), isFalse);
      expect(shapeTool(options: both).supports(ToolParameter.size), isTrue);
      expect(
        shapeTool(
          shape: CanvasShapeKind.line,
          options: fill,
        ).supports(ToolParameter.size),
        isTrue,
        reason: 'under the line tile it is a line',
      );
    });
  });

  group('the tool choice', () {
    test('writes and reads back the shape tool\'s options', () {
      final tools = PaintToolStateNotifier(
        shapeTool(options: plain.copyWith(corners: ShapeCorners.round)),
      );
      addTearDown(tools.dispose);

      final read = ToolChoice.fromJson(toolChoiceOf(tools).toJson());
      expect(read.shapeOptionsByTile, {
        tools.value.shapeTile: plain.copyWith(corners: ShapeCorners.round),
      });
    });

    test('a file that says nothing of them reads none, and resuming it '
        'leaves what the tool holds', () {
      expect(ToolChoice.fromJson(const {}).shapeOptionsByTile, isEmpty);

      final tools = PaintToolStateNotifier(shapeTool(options: plain));
      addTearDown(tools.dispose);
      resumeToolChoice(
        tools,
        const ToolChoice(),
        brushFor: (from, tool, preset) => null,
      );
      expect(tools.value.shapeOptions, plain);
    });

    test('resuming puts back what the tool was left on', () {
      final tools = PaintToolStateNotifier(shapeTool());
      addTearDown(tools.dispose);
      resumeToolChoice(
        tools,
        ToolChoice(shapeOptionsByTile: {tools.value.shapeTile: fill}),
        brushFor: (from, tool, preset) => null,
      );
      expect(tools.value.shapeOptions, fill);
    });
  });

  group('the settings', () {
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

    Pill pill(WidgetTester tester, String key) =>
        tester.widget<Pill>(find.byKey(ValueKey<String>('shape-tool-$key')));

    SettingsSwitchRow row(WidgetTester tester, String key) =>
        tester.widget<SettingsSwitchRow>(
          find.byWidgetPredicate(
            (widget) =>
                widget is SettingsSwitchRow &&
                widget.tileKey == ValueKey<String>('shape-tool-$key-switch'),
          ),
        );

    // 🗣️F-478-Q2 (유저 2026-10-27): 「없앤다 — 패널 안 스위치도 같은 법」 —
    // a row is there only where what is chosen IN this panel leaves it
    // something to say, as 「그리기」 is only under a tile with an inside
    // (F-478-Q1). ↩️The rest kept their place whatever was chosen, and lost
    // their tap.
    testWidgets('🚨each row is there only where what is chosen leaves it '
        'something to say', (tester) async {
      // Each row by a key of its own: the part, the type, the corners, the
      // edge, the ratio lock, the start from the centre, the turn after the
      // lift and the rectangle's corners.
      const rows = [
        'part-line',
        'type-brush',
        'corners-sharp',
        'anti-alias-switch',
        'ratio-lock-switch',
        'from-center-switch',
        'turns-after-switch',
        'roundness-by-length',
        'roundness',
        'arrowheads-none',
      ];
      for (final (state, there) in [
        (
          shapeTool(),
          {
            'part-line',
            'type-brush',
            'ratio-lock-switch',
            'from-center-switch',
            'turns-after-switch',
            'roundness-by-length',
            'roundness',
          },
        ),
        (
          shapeTool(options: plain),
          {
            'part-line',
            'type-brush',
            'corners-sharp',
            'anti-alias-switch',
            'ratio-lock-switch',
            'from-center-switch',
            'turns-after-switch',
            'roundness-by-length',
            'roundness',
          },
        ),
        (
          shapeTool(options: fill),
          {
            'part-line',
            'anti-alias-switch',
            'ratio-lock-switch',
            'from-center-switch',
            'turns-after-switch',
            'roundness-by-length',
            'roundness',
          },
        ),
        // The line and its inside: the line's rows, and the inside's own
        // edge (I-190-Q4).
        (
          shapeTool(options: both),
          {
            'part-line',
            'type-brush',
            'anti-alias-switch',
            'ratio-lock-switch',
            'from-center-switch',
            'turns-after-switch',
            'roundness-by-length',
            'roundness',
          },
        ),
        (
          shapeTool(options: bothPlain),
          {
            'part-line',
            'type-brush',
            'corners-sharp',
            'anti-alias-switch',
            'ratio-lock-switch',
            'from-center-switch',
            'turns-after-switch',
            'roundness-by-length',
            'roundness',
          },
        ),
        (
          shapeTool(shape: CanvasShapeKind.ellipse),
          {
            'part-line',
            'type-brush',
            'ratio-lock-switch',
            'from-center-switch',
            'turns-after-switch',
          },
        ),
        // Rounded as the rectangle (I-190-Q3).
        (
          shapeTool(shape: CanvasShapeKind.regularPolygon),
          {
            'part-line',
            'type-brush',
            'ratio-lock-switch',
            'from-center-switch',
            'turns-after-switch',
            'roundness-by-length',
            'roundness',
          },
        ),
        // A line has two ends and no box, so no centre to start from
        // (I-190-Q2 asked it of the rectangle and the ellipse) — and two
        // ends to carry heads (I-190-Q7).
        (
          shapeTool(shape: CanvasShapeKind.line),
          {'type-brush', 'ratio-lock-switch', 'arrowheads-none'},
        ),
      ]) {
        await pump(tester, state);
        for (final key in rows) {
          expect(
            find.byKey(ValueKey<String>('shape-tool-$key')),
            there.contains(key) ? findsOneWidget : findsNothing,
            reason: '$key under ${state.drawShape} '
                '${state.shapeOptions.toJson()}',
          );
        }
      }
    });

    testWidgets('a line of the brush type is what is chosen first, and its '
        'type is to choose', (tester) async {
      await pump(tester, shapeTool());

      expect(pill(tester, 'part-line').selected, isTrue);
      expect(pill(tester, 'type-brush').selected, isTrue);
      expect(pill(tester, 'type-plain').onTap, isNotNull);
    });

    testWidgets('「일반」 is chosen by its pill, and then its corners and its '
        'edge are to set', (tester) async {
      final tools = await pump(tester, shapeTool());

      await tester.tap(find.byKey(const ValueKey('shape-tool-type-plain')));
      await tester.pump();
      expect(tools.value.shapeOptions.type, ShapeLineType.plain);
      expect(pill(tester, 'type-plain').selected, isTrue);

      await tester.tap(find.byKey(const ValueKey('shape-tool-corners-round')));
      await tester.pump();
      expect(tools.value.shapeOptions.corners, ShapeCorners.round);
      expect(pill(tester, 'corners-round').selected, isTrue);

      expect(row(tester, 'anti-alias').value, isTrue);
      await tester.pressRingIn(
        find.byKey(const ValueKey('shape-tool-anti-alias-switch')),
      );
      await tester.pump();
      expect(tools.value.shapeOptions.antiAlias, isFalse);
      expect(row(tester, 'anti-alias').value, isFalse);
    });

    // With 「채움」 there is no type and no corners — the table above.
    testWidgets('🚨「채움」 has no line, and the edge is the fill\'s to set — '
        'a line again brings back the line it was', (tester) async {
      final tools = await pump(tester, shapeTool(options: plain));

      await tester.tap(find.byKey(const ValueKey('shape-tool-part-fill')));
      await tester.pump();
      expect(tools.value.shapeOptions.part, ShapePart.fill);
      expect(pill(tester, 'part-fill').selected, isTrue);
      expect(
        tools.value.shapeOptions.type,
        ShapeLineType.plain,
        reason: 'what the line was is kept for when it is a line again',
      );
      expect(row(tester, 'anti-alias').onChanged, isNotNull);

      await tester.tap(find.byKey(const ValueKey('shape-tool-part-line')));
      await tester.pump();
      expect(tools.value.shapeOptions.part, ShapePart.line);
      expect(pill(tester, 'type-plain').selected, isTrue);
      expect(pill(tester, 'corners-sharp').onTap, isNotNull);
    });

    testWidgets('🗣️I-190-Q4 「선과 채움」 is chosen by its pill, the third '
        'answer: the line\'s type is kept to set', (tester) async {
      final tools = await pump(tester, shapeTool(options: plain));

      await tester.tap(
        find.byKey(const ValueKey('shape-tool-part-line-and-fill')),
      );
      await tester.pump();
      expect(tools.value.shapeOptions.part, ShapePart.lineAndFill);
      expect(pill(tester, 'part-line-and-fill').selected, isTrue);
      expect(pill(tester, 'type-plain').selected, isTrue);
    });

    // 🗣️F-478-Q1 (유저 2026-10-27): 「없앤다 — 그 모양 · 모드에 필요할 때만
    // 있다」. ↩️「그리기」 kept its place there with 「채움」 refused.
    testWidgets('🚨under the line tile there is no 「그리기」 to ask, and the '
        'line is what is laid — whatever was chosen for the other shapes', (
      tester,
    ) async {
      final tools = await pump(
        tester,
        shapeTool(shape: CanvasShapeKind.line, options: fill),
      );

      expect(find.byKey(const ValueKey('shape-tool-part')), findsNothing);
      expect(pill(tester, 'type-plain').onTap, isNotNull, reason: 'a line');
      expect(
        tools.value.shapeOptions.part,
        ShapePart.fill,
        reason: 'kept for the shapes with an inside',
      );

      await pump(tester, shapeTool(options: fill));
      expect(
        find.byKey(const ValueKey('shape-tool-part')),
        findsOneWidget,
        reason: 'premise: a tile with an inside asks',
      );
    });

    testWidgets('the ratio lock is a switch, whatever is chosen', (
      tester,
    ) async {
      for (final state in [shapeTool(), shapeTool(options: fill)]) {
        final tools = await pump(tester, state);
        expect(row(tester, 'ratio-lock').value, isFalse);

        await tester.pressRingIn(
          find.byKey(const ValueKey('shape-tool-ratio-lock-switch')),
        );
        await tester.pump();
        expect(tools.value.shapeOptions.ratioLock, isTrue);
        expect(row(tester, 'ratio-lock').value, isTrue);
      }
    });

    // 🗣️I-190-Q2 (유저 2026-12-04): 「설정 스위치 + Alt(누르는 동안
    // 반대로)」 — the switch is the tablet's way in.
    testWidgets('the start from the centre is a switch on the box tiles', (
      tester,
    ) async {
      for (final state in [
        shapeTool(),
        shapeTool(shape: CanvasShapeKind.ellipse),
      ]) {
        final tools = await pump(tester, state);
        expect(row(tester, 'from-center').value, isFalse);

        await tester.pressRingIn(
          find.byKey(const ValueKey('shape-tool-from-center-switch')),
        );
        await tester.pump();
        expect(tools.value.shapeOptions.fromCenter, isTrue);
        expect(row(tester, 'from-center').value, isTrue);
      }
    });

    // 🗣️I-190-Q5 (유저 2026-12-04): 「뗀 뒤 회전 한 번(클립 스튜디오식) —
    // 스위치로 켬」.
    testWidgets('the turn after the lift is a switch on the box tiles', (
      tester,
    ) async {
      for (final state in [
        shapeTool(),
        shapeTool(shape: CanvasShapeKind.ellipse),
      ]) {
        final tools = await pump(tester, state);
        expect(row(tester, 'turns-after').value, isFalse);

        await tester.pressRingIn(
          find.byKey(const ValueKey('shape-tool-turns-after-switch')),
        );
        await tester.pump();
        expect(tools.value.shapeOptions.turnsAfter, isTrue);
        expect(row(tester, 'turns-after').value, isTrue);
      }
    });

    // 🗣️H116 (유저 2026-11-30, 갤탭): 「직선그리기 비율고정 이거 텍스트
    // 잘못되지않았나? 각도 스냅 이런게 맞지않나?」 — a line's lock keeps its
    // angle (`ratioKeptEnd`), a box's or an ellipse's its sides.
    testWidgets('the ratio lock reads 「각도 스냅」 on the line tile and '
        '「비율 고정」 on a box\'s or an ellipse\'s', (tester) async {
      final strings = AppText.strings;
      for (final (shape, label) in [
        (CanvasShapeKind.line, strings.shapeToolAngleSnap),
        (CanvasShapeKind.rect, strings.shapeToolRatioLock),
        (CanvasShapeKind.ellipse, strings.shapeToolRatioLock),
      ]) {
        await pump(tester, shapeTool(shape: shape));
        expect(row(tester, 'ratio-lock').label, label, reason: '$shape');
      }
      expect(
        strings.shapeToolAngleSnap,
        isNot(strings.shapeToolRatioLock),
        reason: 'premise: two words',
      );
    });

    // 🗣️H118 (유저 2026-11-30): 「스냅 체크하면 각도 등장해서 각도 따로
    // 설정할수있게」 — Q1 「숫자 칸: 1°~90° 를 직접 적는다」 · Q2 「직선
    // 도형만」.
    testWidgets('the snap\'s angle stands under the switch while it is on, '
        'on the line tile alone — and what is typed in it is the tool\'s', (
      tester,
    ) async {
      final angle = find.byKey(const ValueKey<String>('shape-tool-snap-angle'));
      const locked = ShapeToolOptions(ratioLock: true);
      for (final (shape, options, stands) in [
        (CanvasShapeKind.line, const ShapeToolOptions(), false),
        (CanvasShapeKind.line, locked, true),
        (CanvasShapeKind.rect, locked, false),
        (CanvasShapeKind.ellipse, locked, false),
      ]) {
        await pump(tester, shapeTool(shape: shape, options: options));
        expect(
          angle,
          stands ? findsOneWidget : findsNothing,
          reason: '${shape.name}, the switch ${options.ratioLock}',
        );
      }

      final tools = await pump(
        tester,
        shapeTool(shape: CanvasShapeKind.line, options: locked),
      );
      expect(
        tester.widget<FieldSlider>(angle).value,
        ShapeToolOptions.defaultSnapAngle,
      );
      await tester.tap(
        find.descendant(
          of: angle,
          matching: find.byKey(const ValueKey<String>('field-slider-type')),
        ),
      );
      await tester.pump();
      await openThePadsKeyboard(tester);
      await tester.enterText(
        find.byKey(const ValueKey<String>('field-slider-type-input')),
        '30',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(tools.value.shapeOptions.snapAngle, 30);
      expect(tools.value.shapeOptions.ratioLock, isTrue, reason: 'kept');
    });

    // 🗣️I-190-Q1 (유저 2026-12-04): 「클립 스튜디오처럼 — 지정 방식(비율 |
    // 길이) + 값」.
    testWidgets('the corners\' roundness is told by its way, in that way\'s '
        'unit, each way keeping its own value', (tester) async {
      final value = find.byKey(const ValueKey<String>('shape-tool-roundness'));
      FieldSlider bar() => tester.widget<FieldSlider>(value);
      final tools = await pump(tester, shapeTool());
      expect(pill(tester, 'roundness-by-length').selected, isTrue);
      expect(bar().value, 0, reason: 'corners that are corners');
      expect(bar().unit, ' px');
      expect(bar().max, CornerRoundness.mostLength);

      await tester.tap(
        find.descendant(
          of: value,
          matching: find.byKey(const ValueKey<String>('field-slider-type')),
        ),
      );
      await tester.pump();
      await openThePadsKeyboard(tester);
      await tester.enterText(
        find.byKey(const ValueKey<String>('field-slider-type-input')),
        '20',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(tools.value.shapeOptions.roundness.length, 20);

      await tester.tap(
        find.byKey(const ValueKey('shape-tool-roundness-by-ratio')),
      );
      await tester.pump();
      expect(tools.value.shapeOptions.roundness.by, CornerRoundnessBy.ratio);
      expect(bar().value, 0, reason: 'the ratio\'s own, not 20 per cent');
      expect(bar().unit, '%');
      expect(bar().max, CornerRoundness.mostRatio);
      expect(tools.value.shapeOptions.roundness.length, 20, reason: 'kept');
    });

    // 🗣️I-190-Q7 (유저 2026-12-04): 「직선에 화살촉(시작 · 끝 · 양쪽)」 —
    // the line tile's 「화살촉」 row, and a size.
    testWidgets('the line\'s heads are picked on its tile, and their size '
        'stands under them once one is — what is typed in it is the '
        'tool\'s', (tester) async {
      final size = find.byKey(
        const ValueKey<String>('shape-tool-arrowhead-size'),
      );
      const atTheEnd = ShapeToolOptions(
        arrowheads: LineArrowheads(ends: ArrowEnds.end),
      );
      for (final (shape, options, stands) in [
        (CanvasShapeKind.line, const ShapeToolOptions(), false),
        (CanvasShapeKind.line, atTheEnd, true),
        (CanvasShapeKind.rect, atTheEnd, false),
        (CanvasShapeKind.ellipse, atTheEnd, false),
      ]) {
        await pump(tester, shapeTool(shape: shape, options: options));
        expect(
          size,
          stands ? findsOneWidget : findsNothing,
          reason: '${shape.name}, ${options.arrowheads.ends}',
        );
      }

      final tools = await pump(
        tester,
        shapeTool(shape: CanvasShapeKind.line),
      );
      for (final (key, ends) in [
        ('start', ArrowEnds.start),
        ('both', ArrowEnds.both),
        ('end', ArrowEnds.end),
      ]) {
        await tester.tap(
          find.byKey(ValueKey<String>('shape-tool-arrowheads-$key')),
        );
        await tester.pump();
        expect(tools.value.shapeOptions.arrowheads.ends, ends, reason: key);
      }
      expect(pill(tester, 'arrowheads-end').selected, isTrue);
      expect(
        tester.widget<FieldSlider>(size).value,
        LineArrowheads.defaultSize,
      );

      await tester.tap(
        find.descendant(
          of: size,
          matching: find.byKey(const ValueKey<String>('field-slider-type')),
        ),
      );
      await tester.pump();
      await openThePadsKeyboard(tester);
      await tester.enterText(
        find.byKey(const ValueKey<String>('field-slider-type-input')),
        '36',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(
        tools.value.shapeOptions.arrowheads,
        const LineArrowheads(ends: ArrowEnds.end, size: 36),
      );
    });
  });
}
