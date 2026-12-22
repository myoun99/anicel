import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RendererBinding;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_preset_panel.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/drawing_cursor.dart';
import 'package:anicel/src/ui/brush/sheet_canvas_panel.dart'
    show sheetBrushSwitch;
import 'package:anicel/src/ui/brush/tool_cursor_look.dart';
import 'package:anicel/src/ui/brush/tool_cursor_sprite.dart';
import 'package:anicel/src/ui/brush/tool_glyph.dart';
import 'package:anicel/src/ui/brush/tool_library_panel.dart';
import 'package:anicel/src/ui/brush/tool_press.dart';
import 'package:anicel/src/ui/brush/tools_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show toolActionIdFor;
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/colour_edit_rows.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../helpers/brush_canvas_fixture.dart';
import '../../helpers/settle_async.dart';
import '../brush_canvas_test_helpers.dart';

/// 🗣️I-192 (유저 2026-12-03): 「커서설정쪽에 왼손잡이용 커서 방향 반전
/// 넣고싶음. 적용하면 브러시도구같은게 지금 왼쪽방향인데 좌우반전되서
/// 오른쪽방향됨. 실제 보이는 커서도 물론 반전. 이는 알아서 통일.」 — one hand
/// ([CursorHand]), read alike by the tools' buttons ([HeldToolGlyph]) and the
/// cursors they wear ([ToolCursorLook.heldBy]). The setting's own row is
/// `display_settings_section_test`.
void main() {
  void holdIn(CursorHand hand, {DrawingCursor? cursor}) =>
      AppInput.settings.value = AppInputSettings.testCorpusBaseline.copyWith(
        cursorHand: hand,
        drawingCursor: cursor,
      );

  tearDown(
    () => AppInput.settings.value = AppInputSettings.testCorpusBaseline,
  );

  group('🚨a look held in the left hand is mirrored about its box\'s '
      'middle, its point with it', () {
    for (final look in [
      penCursorLook(),
      fillCursorLook(),
      eyedropperCursorLook(),
    ]) {
      test('${look.key}', () {
        expect(look.heldBy(CursorHand.right), same(look));
        final held = look.heldBy(CursorHand.left);
        expect(held.key, '${look.key}-left');
        expect(held.extent, look.extent);
        expect(
          held.hotspot,
          Offset(look.extent.width - look.hotspot.dx, look.hotspot.dy),
        );
      });
    }

    test('its painter paints the look turned over, at the box\'s width', () {
      final inner = _Recording();
      final held = ToolCursorLook(
        key: 'look',
        painter: inner,
        extent: const Size(22, 22),
        hotspot: Offset.zero,
      ).heldBy(CursorHand.left);

      held.painter.paint(ui.Canvas(ui.PictureRecorder()), held.extent);

      final at = inner.transform!;
      expect(at[0], -1, reason: 'x turned over');
      expect(at[5], 1, reason: 'y as it was');
      expect(at[12], 22, reason: 'moved back into the box');
    });

    test('and is repainted when the look is', () {
      final repaint = ChangeNotifier();
      addTearDown(repaint.dispose);
      final held = ToolCursorLook(
        key: 'look',
        painter: _Recording(repaint: repaint),
        extent: const Size(22, 22),
        hotspot: Offset.zero,
      ).heldBy(CursorHand.left);
      var heard = 0;
      void listener() => heard += 1;

      held.painter.addListener(listener);
      repaint.notifyListeners();
      expect(heard, 1);

      held.painter.removeListener(listener);
      repaint.notifyListeners();
      expect(heard, 1);
    });
  });

  group('🚨the tools\' buttons wear their glyphs in the hand chosen', () {
    double turnOf(WidgetTester tester, Finder button) => tester
        .widget<Transform>(
          find.descendant(
            of: find.descendant(
              of: button,
              matching: find.byType(HeldToolGlyph),
            ),
            matching: find.byType(Transform),
          ).first,
        )
        .transform
        .storage[0];

    Future<void> pumpRail(WidgetTester tester) => tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Material(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: ToolsPanel.dockWidth,
              height: 800,
              child: ToolsPanel(tool: CanvasTool.brush, onPress: (_) {}),
            ),
          ),
        ),
      ),
    );

    const held = ['brush', 'eraser', 'eyedropper', 'fill'];
    Finder button(String tool) =>
        find.byKey(ValueKey<String>('tool-$tool-button'));

    testWidgets('the brush, the eraser, the eyedropper and the fill — turned '
        'over for the left, as the hand changes', (tester) async {
      holdIn(CursorHand.right);
      await pumpRail(tester);
      for (final tool in held) {
        expect(turnOf(tester, button(tool)), 1, reason: tool);
      }

      holdIn(CursorHand.left);
      await tester.pump();
      for (final tool in held) {
        expect(turnOf(tester, button(tool)), -1, reason: tool);
      }
    });

    testWidgets('and the tool library\'s bucket', (tester) async {
      holdIn(CursorHand.left);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: ToolLibraryPanel(
              tool: CanvasTool.fill,
              onPress: (_) {},
              brushLibrary: const SizedBox.shrink(),
            ),
          ),
        ),
      );
      final tile = toolActionIdFor(const ToolTilePress(CanvasTool.fill));

      expect(turnOf(tester, find.byKey(ValueKey<String>('sub-$tile'))), -1);
    });

    testWidgets('⛔a tool that holds nothing in the hand keeps its glyph', (
      tester,
    ) async {
      holdIn(CursorHand.left);
      await pumpRail(tester);
      for (final tool in ['text', 'shape', 'select', 'move']) {
        expect(
          find.descendant(
            of: button(tool),
            matching: find.byType(HeldToolGlyph),
          ),
          findsNothing,
          reason: tool,
        );
      }
    });
  });

  group('🚨the cursors over the canvas are held in the hand chosen', () {
    Future<void> pumpPanel(
      WidgetTester tester, {
      CanvasTool tool = CanvasTool.brush,
      bool samples = false,
    }) async {
      final frameKeys = BrushCanvasFixture.createFrameKeys();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BrushCanvasPanel(
              coordinator: BrushCanvasFixture.createCoordinator(
                frameKeys: frameKeys,
              ),
              availableFrameKeys: frameKeys,
              cacheInvalidationSink: BrushEditCacheInvalidationSink(),
              brushToolState: ValueNotifier(
                BrushToolState.defaults.copyWith(tool: tool, size: 40),
              ),
              openColourSampler: samples ? () => (_, _) => 0xFF123456 : null,
              onEyedropperPick: samples ? (_) {} : null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<TestGesture> hover(WidgetTester tester) async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(canvasGlobalOffset(tester, const Offset(40, 40)));
      await tester.pump();
      return mouse;
    }

    MouseCursor? shown() =>
        RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);

    ToolCursorLook lookOf(WidgetTester tester, String sprite) => tester
        .widget<ToolCursorSprite>(find.byKey(ValueKey<String>(sprite)))
        .look;

    testWidgets('on Windows the system wears the pen, the bucket and the '
        'eyedropper turned over, each pointing where it is held — and the '
        'dropper\'s swatch beside it on the other side', (tester) async {
      final made = <Map<Object?, Object?>>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.mouseCursor,
        (call) async {
          if (call.method == 'createCustomCursor/windows') {
            final arguments = call.arguments as Map<Object?, Object?>;
            made.add(arguments);
            return arguments['name'];
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.mouseCursor,
          null,
        ),
      );
      holdIn(CursorHand.left, cursor: DrawingCursor.pen);
      TestGesture? mouse;
      for (final (tool, look) in [
        (CanvasTool.brush, penCursorLook()),
        (CanvasTool.fill, fillCursorLook()),
        (CanvasTool.eyedropper, eyedropperCursorLook()),
      ]) {
        await pumpPanel(tester, tool: tool, samples: true);
        if (mouse == null) {
          mouse = await hover(tester);
        } else {
          await mouse.moveTo(canvasGlobalOffset(tester, const Offset(44, 40)));
          await tester.pump();
        }
        expect(
          shown(),
          LookMouseCursor(look.heldBy(CursorHand.left), devicePixelRatio: 3),
          reason: tool.name,
        );
        await settleAsync(
          tester,
          () => made.any(
            (each) => each['name'] == 'anicel-${look.key}-left-66',
          ),
        );
      }
      expect(
        lookOf(tester, 'eyedropper-hover-swatch').key,
        'eyedropper-swatch-left',
      );
      // Each point in the screen's pixels: 22 logical px less the right
      // hand's, three screen px each.
      expect(
        [for (final each in made) each['hotX']],
        [(22 - 3) * 3.0, (22 - 4.5) * 3.0, (22 - 3) * 3.0],
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('🚨the system\'s cursor turns over as the hand changes, not '
        'only as the canvas is made', (tester) async {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.mouseCursor,
        (call) async => call.method == 'createCustomCursor/windows'
            ? (call.arguments as Map<Object?, Object?>)['name']
            : null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.mouseCursor,
          null,
        ),
      );
      holdIn(CursorHand.right);
      await pumpPanel(tester, tool: CanvasTool.fill, samples: true);
      final mouse = await hover(tester);
      expect(shown(), LookMouseCursor(fillCursorLook(), devicePixelRatio: 3));

      holdIn(CursorHand.left);
      await tester.pump();
      await mouse.moveTo(canvasGlobalOffset(tester, const Offset(44, 40)));
      await tester.pump();

      expect(
        shown(),
        LookMouseCursor(
          fillCursorLook().heldBy(CursorHand.left),
          devicePixelRatio: 3,
        ),
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    group('where the app draws them (iPadOS)', () {
      testWidgets('the pen, turned over as the hand changes', (tester) async {
        holdIn(CursorHand.right, cursor: DrawingCursor.pen);
        await pumpPanel(tester);
        await hover(tester);
        expect(lookOf(tester, 'pen-cursor-overlay').key, 'pen');

        holdIn(CursorHand.left, cursor: DrawingCursor.pen);
        await tester.pump();

        final look = lookOf(tester, 'pen-cursor-overlay');
        expect(look.key, 'pen-left');
        expect(look.hotspot, penCursorLook().heldBy(CursorHand.left).hotspot);
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

      testWidgets('the bucket and the eyedropper, turned over as the hand '
          'changes', (tester) async {
        TestGesture? mouse;
        for (final (tool, sprite, look) in [
          (CanvasTool.fill, 'fill-cursor-icon', fillCursorLook()),
          (
            CanvasTool.eyedropper,
            'eyedropper-cursor-icon',
            eyedropperCursorLook(),
          ),
        ]) {
          holdIn(CursorHand.right);
          await pumpPanel(tester, tool: tool, samples: true);
          if (mouse == null) {
            mouse = await hover(tester);
          } else {
            await mouse.moveTo(
              canvasGlobalOffset(tester, const Offset(44, 40)),
            );
            await tester.pump();
          }
          expect(lookOf(tester, sprite).key, look.key, reason: tool.name);

          holdIn(CursorHand.left);
          await tester.pump();

          final left = look.heldBy(CursorHand.left);
          expect(lookOf(tester, sprite).key, left.key, reason: tool.name);
          expect(lookOf(tester, sprite).hotspot, left.hotspot);
        }
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

      testWidgets('⛔the brush\'s outline and the crosshair as they are — '
          'the outline is the stroke the brush lays, and the crosshair holds '
          'no tool', (tester) async {
        holdIn(CursorHand.right, cursor: DrawingCursor.brush);
        await pumpPanel(tester);
        await hover(tester);
        for (final (cursor, sprite) in [
          (DrawingCursor.brush, 'brush-cursor-overlay'),
          (DrawingCursor.crosshair, 'crosshair-cursor-overlay'),
        ]) {
          holdIn(CursorHand.right, cursor: cursor);
          await tester.pump();
          final right = lookOf(tester, sprite);

          holdIn(CursorHand.left, cursor: cursor);
          await tester.pump();
          final left = lookOf(tester, sprite);

          expect(left.key, right.key, reason: cursor.name);
          expect(left.hotspot, right.hotspot, reason: cursor.name);
          expect(left.painter.runtimeType, right.painter.runtimeType);
        }
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    });
  });

  group('🚨and wherever else a held tool\'s glyph stands for it', () {
    double turnOf(WidgetTester tester, Finder within) => tester
        .widget<Transform>(
          find.descendant(
            of: find.descendant(
              of: within,
              matching: find.byType(HeldToolGlyph),
            ),
            matching: find.byType(Transform),
          ).first,
        )
        .transform
        .storage[0];

    Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Material(child: child),
      ),
    );

    testWidgets('the colour edit\'s 색 변환 bucket and 색 유지 dropper — its '
        'other rows\' glyphs as they are', (tester) async {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      await pump(tester, const SizedBox());
      final rows = ColourEditRows(session)
          .rows(tester.element(find.byType(SizedBox)))
          .whereType<PanelFlyoutItem>()
          .toList();
      Widget? glyphOf(String key) =>
          rows.singleWhere((row) => row.keyValue == key).glyph;

      for (final key in [
        'shared-replace-colour-button',
        'shared-keep-colour-button',
      ]) {
        expect(glyphOf(key), isA<HeldToolGlyph>(), reason: key);
      }
      for (final key in [
        'shared-clear-pixels-button',
        'shared-binarize-button',
        'shared-delete-colour-button',
      ]) {
        expect(glyphOf(key), isNull, reason: key);
      }
    });

    testWidgets('the sheet\'s brush switch, turned over for the left', (
      tester,
    ) async {
      holdIn(CursorHand.left);
      await pump(
        tester,
        sheetBrushSwitch(allowed: true, onChanged: (_) {}, keyPrefix: 'p'),
      );

      expect(
        turnOf(tester, find.byKey(const ValueKey('p-brush-toggle-button'))),
        -1,
      );
    });

    testWidgets('an empty brush list\'s mark, turned over for the left', (
      tester,
    ) async {
      holdIn(CursorHand.left);
      await pump(
        tester,
        const SizedBox(
          width: 320,
          height: 400,
          child: BrushPresetPanel(presets: []),
        ),
      );

      expect(turnOf(tester, find.byType(BrushPresetPanel)), -1);
    });
  });
}

/// A look that records the transform it is painted under.
class _Recording extends CustomPainter {
  _Recording({super.repaint});

  Float64List? transform;

  @override
  void paint(Canvas canvas, Size size) => transform = canvas.getTransform();

  @override
  bool shouldRepaint(_Recording oldDelegate) => false;
}
