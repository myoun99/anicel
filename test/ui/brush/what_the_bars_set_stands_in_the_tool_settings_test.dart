import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_input_source.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/models/brush_settings_row.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/cut_piece.dart';
import 'package:anicel/src/models/shape_tool_options.dart';
import 'package:anicel/src/services/cut_piece_slot.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/tool_settings_panel.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/model_vocabulary.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:anicel/src/ui/widgets/pressure_curve_popup.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';

/// 🗣️유저 2026-12-24: 「그렇게하고 없을때 합성모드 툴설정에서 챙겨야하니까
/// 클튜처럼 합성모드 두도록」 — the brush's bars can be put away, so what they
/// set for a tool is set in that tool's settings too.
void main() {
  opensTheEnginesScreens();

  const size = ValueKey<String>('tool-settings-size-bar');
  const opacity = ValueKey<String>('tool-value-opacity-bar');
  const blend = ValueKey<String>('tool-value-blend-menu-button');
  const rows = {
    ToolParameter.size: size,
    ToolParameter.opacity: opacity,
    ToolParameter.blend: blend,
  };

  /// A brush in hand whose blend's eye is on: it starts off.
  final held = BrushToolState.defaults.copyWith(
    shown: {...BrushToolState.defaults.shown, BrushSettingsRow.blend},
  );

  Future<ValueNotifier<BrushToolState>> pump(
    WidgetTester tester,
    BrushToolState start,
  ) async {
    await tester.binding.setSurfaceSize(const Size(420, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final notifier = ValueNotifier<BrushToolState>(start);
    addTearDown(notifier.dispose);
    // The stamp has settings while it holds a piece.
    final slot = CutPieceSlot()
      ..hold(
        CutPiece(
          image: BrushStampImage(
            id: 'p',
            width: 4,
            height: 4,
            rgba: Uint8List(4 * 4 * 4),
          ),
          originLeft: 5,
          originTop: 6,
        ),
      );
    addTearDown(slot.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: ValueListenableBuilder<BrushToolState>(
            valueListenable: notifier,
            builder: (context, state, _) => ToolSettingsPanel(
              state: state,
              onChanged: (next) => notifier.value = next,
              cutPieceSlot: slot,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return notifier;
  }

  FieldSlider bar(WidgetTester tester, Key key) =>
      tester.widget<FieldSlider>(find.byKey(key));

  PanelFlyoutButton blendButton(WidgetTester tester) =>
      tester.widget<PanelFlyoutButton>(
        find.descendant(
          of: find.byKey(blend),
          matching: find.byType(PanelFlyoutButton),
        ),
      );

  for (final tool in CanvasTool.values) {
    testWidgets('${tool.name}: a row for each value the bars set for it, and '
        'none for the rest', (tester) async {
      final state = held.copyWith(tool: tool);
      final notifier = await pump(tester, state);
      for (final MapEntry(key: parameter, value: key) in rows.entries) {
        expect(
          find.byKey(key),
          state.supports(parameter) ? findsOneWidget : findsNothing,
          reason: parameter.name,
        );
      }

      // Each row sets the value of the tool in hand.
      if (state.supports(ToolParameter.size)) {
        bar(tester, size).onChanged!(37);
        await tester.pump();
        expect(notifier.value.activeSize, 37);
        expect(bar(tester, size).value, 37);
      }
      if (state.supports(ToolParameter.opacity)) {
        bar(tester, opacity).onChanged!(0.4);
        await tester.pump();
        expect(notifier.value.activeOpacity, 0.4);
        expect(bar(tester, opacity).value, 0.4);
      }
      if (state.blendIsAChoice) {
        await tester.tap(find.byKey(blend));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('brush-tool-blend-multiply')),
        );
        await tester.pumpAndSettle();
        expect(notifier.value.activeBlendMode, BrushBlendMode.multiply);
        expect(
          notifier.value.activeOpacity,
          0.4,
          reason: 'on the tool as it is now, not as the row was built',
        );
      }
    });
  }

  testWidgets('the eraser\'s blend stands dimmed on its one mode, as it does '
      'in the strip (F-442)', (tester) async {
    // From a pen whose blend is that one mode already: the row says the same
    // word and is no choice any more.
    final notifier = await pump(
      tester,
      held.copyWith(blendMode: BrushBlendMode.erase),
    );
    expect(blendButton(tester).enabled, isTrue);
    notifier.value = notifier.value.copyWith(tool: CanvasTool.eraser);
    await tester.pump();
    expect(blendButton(tester).enabled, isFalse);
  });

  testWidgets('a shape that lays its fill alone has no size to set', (
    tester,
  ) async {
    final state = BrushToolState.defaults.copyWith(tool: CanvasTool.shape);
    final fill = state.copyWith(
      shapeOptions: state.shapeOptions.copyWith(part: ShapePart.fill),
    );
    await pump(tester, fill);
    expect(find.byKey(size), findsNothing);
    expect(find.byKey(opacity), findsOneWidget);
  });

  testWidgets('the size steps through the tool size panel\'s rack, as the '
      'bars do (F-325), as it is now', (tester) async {
    final was = AppInput.settings.value;
    addTearDown(() => AppInput.settings.value = was);
    final notifier = await pump(
      tester,
      BrushToolState.defaults.copyWith(size: 10),
    );
    AppInput.settings.value = was.copyWith(toolSizes: const [5, 10, 33]);
    await tester.pump();
    expect(bar(tester, size).stepFrom(10, 1, fine: false), 33);
    expect(bar(tester, size).stepFrom(10, -1, fine: false), 5);
    expect(notifier.value.size, 10);
  });

  testWidgets('the size and the opacity of a brush end in their curves, and '
      'write their numbers with a unit', (tester) async {
    await pump(tester, held);
    for (final (key, target) in [
      (size, BrushPressureTarget.size),
      (opacity, BrushPressureTarget.opacity),
    ]) {
      final curve = find.byKey(
        ValueKey<String>('brush-tool-pressure-${target.name}'),
      );
      expect(
        tester.getRect(curve).left,
        greaterThanOrEqualTo(tester.getRect(find.byKey(key)).right),
      );
      expect(
        tester.getRect(curve).center.dy,
        closeTo(tester.getRect(find.byKey(key)).center.dy, 0.6),
      );
    }
    expect(bar(tester, size).unit, ' px');
    expect(bar(tester, opacity).unit, '%');
    expect(bar(tester, opacity).divisions, 100, reason: 'F-34: 자연수');
    expect(find.text(AppText.strings.toolBlend), findsOneWidget);
  });

  testWidgets('no other tool\'s rows have one', (tester) async {
    await pump(
      tester,
      BrushToolState.defaults.copyWith(tool: CanvasTool.shape),
    );
    expect(find.byKey(size), findsOneWidget);
    expect(find.byType(PressureCurveButton), findsNothing);
  });

  testWidgets('a brush hides each by its eye, as any row of its — the blend '
      'from the start, and no other tool its own', (tester) async {
    final notifier = await pump(tester, BrushToolState.defaults);
    expect(find.byKey(blend), findsNothing);
    notifier.value = notifier.value.copyWith(tool: CanvasTool.fill);
    await tester.pump();
    expect(find.byKey(blend), findsOneWidget, reason: 'a fill has no eyes');
    notifier.value = held;
    await tester.pump();
    for (final (row, key) in [
      (BrushSettingsRow.size, size),
      (BrushSettingsRow.opacity, opacity),
      (BrushSettingsRow.blend, blend),
    ]) {
      expect(find.byKey(key), findsOneWidget, reason: row.name);
      notifier.value = notifier.value.copyWith(
        shown: {...notifier.value.shown}..remove(row),
      );
      await tester.pump();
      expect(find.byKey(key), findsNothing, reason: row.name);
    }
  });

  testWidgets('🚨a row shows its own news and no one else\'s', (tester) async {
    final notifier = await pump(tester, held);
    final kept = {
      for (final key in rows.values) key: tester.widget(find.byKey(key)),
    };
    notifier.value = notifier.value.copyWith(flow: 0.3);
    await tester.pump();
    for (final MapEntry(:key, :value) in kept.entries) {
      expect(identical(tester.widget(find.byKey(key)), value), isTrue);
    }
    final curve = BrushPressureCurve.linearFrom(0.3);
    notifier.value = notifier.value.withTargetCurves(
      BrushPressureTarget.size,
      {BrushInputSource.tilt: curve},
    );
    await tester.pump();
    expect(identical(tester.widget(find.byKey(blend)), kept[blend]), isTrue);
    expect(
      identical(tester.widget(find.byKey(opacity)), kept[opacity]),
      isTrue,
    );
    final button = tester.widget<PressureCurveButton>(
      find.byWidgetPredicate(
        (widget) =>
            widget is PressureCurveButton &&
            widget.target == BrushPressureTarget.size,
      ),
    );
    expect(button.curves[BrushInputSource.tilt], curve);
    notifier.value = notifier.value.copyWith(
      size: 21,
      opacity: 0.5,
      blendMode: BrushBlendMode.screen,
    );
    await tester.pump();
    expect(bar(tester, size).value, 21);
    expect(bar(tester, opacity).value, 0.5);
    expect(
      blendButton(tester).label,
      BrushBlendMode.screen.labelFor(AppText.settings.value.programLanguage),
    );
  });
}
