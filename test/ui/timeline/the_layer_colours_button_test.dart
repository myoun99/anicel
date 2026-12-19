import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/tree_nodes.dart' show preorderNodes;
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_color_settings.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/layer_rail_columns.dart';
import 'package:anicel/src/ui/timeline/press_menu.dart';
import 'package:anicel/src/ui/timeline/timeline_action_toolbar.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:anicel/src/ui/timeline_tab_host.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/an_empty_drawing_row.dart';
import '../../helpers/screens_left_of_the_engine.dart';

/// THE LAYER COLOUR'S BUTTON (card a-row-shows-in-one-colour, 유저
/// 2026-12-20: 「판단 알아서 클튜기준으로 해줘」): one on the layer pill, as
/// CLIP STUDIO's layer palette has one, for the rows selected — and beside
/// it, under its caret, the two colours and the default.
void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  tearDown(
    () => LayerColorSettings.settings.value = const LayerColorSettings(),
  );

  const red = 0xFFFF0000;
  const first = LayerColor(main: 0xFF3E8CEC);

  Layer rowOf(EditorSessionManager s, LayerId id) =>
      s.requireActiveCut.layers.firstWhere((layer) => layer.id == id);

  LayerId theOnlyOf(EditorSessionManager s, LayerKind kind) =>
      s.requireActiveCut.layers.firstWhere((layer) => layer.kind == kind).id;

  void select(EditorSessionManager s, List<LayerId> rows) =>
      s.rowSelection.value = [for (final id in rows) LayerRowAddress(id)];

  group('the row the button presses', () {
    /// A and B, two drawing rows of the open cut, standing on B.
    (EditorSessionManager, LayerId a, LayerId b) open() {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      final a = theOnlyOf(s, LayerKind.animation);
      addAnEmptyDrawingRow(s);
      return (s, a, s.activeLayerId!);
    }

    test('🎯with none selected, the row stood on — and none where that row '
        'takes no colour', () {
      final (s, a, b) = open();
      final panel = TimelineToolbarPanelContext(s);
      expect(panel.layerColorRow, b);
      s.selectLayer(a);
      expect(panel.layerColorRow, a);
      s.selectLayer(theOnlyOf(s, LayerKind.camera));
      expect(panel.layerColorRow, isNull);
    });

    test('🎯with rows selected, one of them: the row stood on where it is, '
        'else the first that takes a colour; none where none does', () {
      final (s, a, b) = open();
      final camera = theOnlyOf(s, LayerKind.camera);
      final panel = TimelineToolbarPanelContext(s);
      select(s, [a, b]);
      expect(panel.layerColorRow, b, reason: 'stood on, though listed last');
      s.selectLayer(camera);
      select(s, [camera, a, b]);
      expect(panel.layerColorRow, a);
      select(s, [camera]);
      expect(panel.layerColorRow, isNull);
      s.selectLayer(b);
      select(s, [a]);
      expect(
        panel.layerColorRow,
        a,
        reason: 'the rows selected are what a press acts on',
      );
    });

    test('on the storyboard, the conte row stood on — and none on its V '
        'row', () {
      final (s, _, _) = open();
      s.layerStack.addLayerOfKind(LayerKind.storyboard);
      final conte = theOnlyOf(s, LayerKind.storyboard);
      final panel = StoryboardToolbarPanelContext(s);
      s.selectRow(LayerRowAddress(trackConteRowId(s.activeTrack.id)));
      expect(s.activeLayerId, conte, reason: 'premise: the stand seats it');
      expect(panel.layerColorRow, conte);
      s.selectRow(TrackRowAddress(s.activeTrack.id));
      expect(panel.layerColorRow, isNull);
    });
  });

  group('on the app\'s bar', () {
    Future<EditorSessionManager> pumpApp(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1900, 950));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(home: HomePage(initialProject: createDefaultProject())),
      );
      await tester.pumpAndSettle();
      final s = tester
          .widget<EditorWorkspace>(find.byType(EditorWorkspace))
          .session;
      s.selectFrameIndex(0);
      s.createDrawingAtCurrentFrame();
      addAnEmptyDrawingRow(s);
      s.createDrawingAtCurrentFrame();
      await tester.pumpAndSettle();
      return s;
    }

    Finder onTheBar(String key) => find.descendant(
      of: find.descendant(
        of: find.byType(TimelineTabHost),
        matching: find.byType(TimelineActionToolbar),
      ),
      matching: find.byKey(ValueKey<String>(key)),
    );

    AppIconButton button(WidgetTester tester) => tester.widget<AppIconButton>(
      find.descendant(
        of: find.byType(TimelineTabHost),
        matching: find.byWidgetPredicate(
          (w) => w is AppIconButton && w.keyValue == 'layer-color-button',
        ),
      ),
    );

    Future<void> press(WidgetTester tester) async {
      await tester.tap(onTheBar('layer-color-button'));
      await tester.pumpAndSettle();
    }

    Future<void> openItsList(WidgetTester tester) async {
      await tester.tap(onTheBar('layer-color-menu'));
      await tester.pumpAndSettle();
    }

    Future<void> pick(WidgetTester tester, String key) async {
      await tester.tap(find.byKey(ValueKey<String>(key)));
      await tester.pumpAndSettle();
    }

    Future<void> closeTheWindow(WidgetTester tester) => pick(
      tester,
      'color-picker-popup-dismiss-field',
    );

    /// The colour the timeline's rail marks [id]'s row with.
    LayerColor? markOn(WidgetTester tester, LayerId id) => tester
        .widget<LayerTypeButton>(
          find.descendant(
            of: find.byType(TimelineTabHost),
            matching: find.byWidgetPredicate(
              (w) => w is LayerTypeButton && w.idValue == '$id',
            ),
          ),
        )
        .shownIn;

    /// The colour the canvas lays [id]'s picture in.
    LayerColor? laidIn(EditorSessionManager s, LayerId id) {
      for (final node in preorderNodes(s.editingCanvas.stack.nodes)) {
        if (node case CompositeLeaf(
          payload: CanvasLayerImageRequest(:final frameKey, :final effects),
        ) when frameKey.layerId == id) {
          return switch (effects.lastOrNull) {
            ResolvedLayerEffect(kind: EffectKind.layerColor, :final values) =>
              LayerColor(main: values[0].toInt(), sub: values[1].toInt()),
            _ => null,
          };
        }
      }
      fail('premise: the canvas lays $id');
    }

    testWidgets('🎯a press shows the row in its colour and the glyph says so '
        'in colour alone; a second shows it as drawn — one undo each', (
      tester,
    ) async {
      final s = await pumpApp(tester);
      final row = s.activeLayerId!;
      final steps = s.historyManager.undoCount;
      final place = tester.getRect(onTheBar('layer-color-button'));
      Color? ink() => (button(tester).icon as Icon).color;
      expect(ink(), isNull, reason: 'off: one of its peers');

      await press(tester);
      expect(rowOf(s, row).layerColor, first);
      expect(ink(), AppColors.accent);
      expect(markOn(tester, row), first);
      expect(tester.getRect(onTheBar('layer-color-button')), place);

      await press(tester);
      expect(rowOf(s, row).layerColor, first.copyWith(isOn: false));
      expect(ink(), isNull);
      expect(markOn(tester, row), isNull);
      expect(s.historyManager.undoCount, steps + 2);
    });

    testWidgets('🎯a press reaches every selected row as one undo', (
      tester,
    ) async {
      final s = await pumpApp(tester);
      final b = s.activeLayerId!;
      final a = s.requireActiveCut.layers
          .firstWhere(
            (layer) => layer.kind == LayerKind.animation && layer.id != b,
          )
          .id;
      final steps = s.historyManager.undoCount;
      select(s, [a, b]);
      await tester.pumpAndSettle();

      await press(tester);

      expect([rowOf(s, a).layerColor, rowOf(s, b).layerColor], [first, first]);
      expect(s.historyManager.undoCount, steps + 1);
    });

    testWidgets('it is dark, caret and all, on a row that takes no colour', (
      tester,
    ) async {
      final s = await pumpApp(tester);
      expect(button(tester).onPressed, isNotNull, reason: 'the premise');
      s.selectLayer(theOnlyOf(s, LayerKind.camera));
      await tester.pumpAndSettle();

      expect(button(tester).onPressed, isNull);
      await openItsList(tester);
      expect(
        find.byKey(const ValueKey<String>('layer-color-main')),
        findsNothing,
      );
    });

    testWidgets('🎯the key recorded for it presses it', (tester) async {
      final s = await pumpApp(tester);
      final row = s.activeLayerId!;
      EditorShortcutScope.peek(
        tester.element(find.byType(EditorWorkspace)),
      )!.setActivators(EditorActionIds.layerColorToggle, const [
        SingleActivator(LogicalKeyboardKey.keyK),
      ]);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.pumpAndSettle();
      expect(rowOf(s, row).layerColor, first);
    });

    for (final (key, of) in [
      ('layer-color-main', (LayerColor color) => color.main),
      ('layer-color-sub', (LayerColor color) => color.sub),
    ]) {
      testWidgets('🚨$key: the rows follow the wheel on the canvas and the '
          'rail while it turns, nothing is written, and the window closing '
          'writes the colour it rests on — one undo', (tester) async {
        final s = await pumpApp(tester);
        final b = s.activeLayerId!;
        final a = s.requireActiveCut.layers
            .firstWhere(
              (layer) => layer.kind == LayerKind.animation && layer.id != b,
            )
            .id;
        select(s, [a, b]);
        await tester.pumpAndSettle();
        final steps = s.historyManager.undoCount;

        await openItsList(tester);
        await pick(tester, key);
        expect(s.dragPreview.value, isNull, reason: 'opened, nothing shown');
        final hand = await tester.startGesture(
          tester.getCenter(
            find.byKey(const ValueKey<String>('color-picker-wheel')),
          ),
        );
        final passed = <LayerColor>{};
        for (var step = 0; step < 4; step += 1) {
          await hand.moveBy(const Offset(12, 8));
          await tester.pump();
          final shown = laidIn(s, a)!;
          passed.add(shown);
          expect(markOn(tester, a)!.main, shown.main);
          expect(markOn(tester, b)!.main, shown.main);
        }
        await hand.up();
        await tester.pump();
        expect(passed.map(of).toSet().length, greaterThan(1));
        expect(rowOf(s, a).layerColor, isNull, reason: 'nothing written yet');
        expect(s.historyManager.undoCount, steps);

        final rested = passed.last;
        await closeTheWindow(tester);

        expect(s.dragPreview.value, isNull);
        expect(
          [rowOf(s, a).layerColor, rowOf(s, b).layerColor],
          [rested, rested],
        );
        expect(laidIn(s, a), rested);
        expect(s.historyManager.undoCount, steps + 1, reason: 'ONE step');
        expect(of(rested), isNot(of(first)), reason: 'the premise');
      });
    }

    testWidgets('a window closed with no colour touched writes nothing', (
      tester,
    ) async {
      final s = await pumpApp(tester);
      final steps = s.historyManager.undoCount;
      await openItsList(tester);
      await pick(tester, 'layer-color-main');
      await closeTheWindow(tester);
      expect(rowOf(s, s.activeLayerId!).layerColor, isNull);
      expect(s.historyManager.undoCount, steps);
    });

    testWidgets('🎯the row\'s colours are kept as the default, which the '
        'next row starts from — and there is nothing to keep once they are', (
      tester,
    ) async {
      final s = await pumpApp(tester);
      final row = s.activeLayerId!;
      s.layerSwitches.pickLayerColor(row, main: red);
      await tester.pumpAndSettle();
      PanelFlyoutItem keep() => flyoutRowsOf(
        PanelPressMenus(
          session: s,
          panel: TimelineToolbarPanelContext(s),
          onEditInstance: null,
          onDeleteRowSelection: null,
        ).entriesFor(
          tester.element(find.byType(TimelineTabHost)),
          PressMenuNoun.layer,
        ),
      ).singleWhere((row) => row.keyValue == 'layer-color-keep-as-default');
      expect(keep().enabled, isTrue);

      await openItsList(tester);
      await pick(tester, 'layer-color-keep-as-default');

      expect(
        LayerColorSettings.settings.value.first,
        const LayerColor(main: red),
      );
      expect(keep().enabled, isFalse);
      addAnEmptyDrawingRow(s);
      await tester.pumpAndSettle();
      await press(tester);
      expect(
        rowOf(s, s.activeLayerId!).layerColor,
        const LayerColor(main: red),
      );
    });

    testWidgets('a row\'s press menu lists it beside the ＋, split as the '
        'pill\'s is', (tester) async {
      final s = await pumpApp(tester);
      final rows = PanelPressMenus(
        session: s,
        panel: TimelineToolbarPanelContext(s),
        onEditInstance: null,
        onDeleteRowSelection: null,
      ).entriesFor(
        tester.element(find.byType(TimelineTabHost)),
        PressMenuNoun.layer,
      ).whereType<PanelFlyoutItem>().toList();
      final listed = rows.singleWhere(
        (row) => row.keyValue == 'layer-color-button',
      );
      expect(listed.splits, isTrue);
      expect(listed.checked, isFalse);
      expect(
        rows[rows.indexOf(listed) - 1].keyValue,
        'timeline-toolbar-add-layer-button',
      );
    });
  });

  test('the preview stands in for the rows it names alone, and is the same '
      'while they are', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final a = theOnlyOf(s, LayerKind.animation);
    final camera = theOnlyOf(s, LayerKind.camera);
    s.layerSwitches.previewLayersColor([a, camera], main: red);
    final shown = s.dragPreview.value;
    expect(
      timelineDragPreviewLayerFor(shown, a)!.layerColor,
      const LayerColor(main: red),
    );
    expect(timelineDragPreviewLayerFor(shown, camera), isNull);
    expect(
      projectWithTimelineDragPreview(s.repository.requireProject(), shown)
          .tracks
          .first
          .cuts
          .first
          .layers
          .firstWhere((layer) => layer.id == a)
          .layerColor,
      const LayerColor(main: red),
      reason: 'the project views read it as the canvas does',
    );
    s.layerSwitches.previewLayersColor([a, camera], main: red);
    expect(s.dragPreview.value, shown);
    s.layerSwitches.previewLayersColor([a], sub: red);
    expect(s.dragPreview.value, isNot(shown));
    s.layerSwitches.endLayerColorPreview();
    expect(s.dragPreview.value, isNull);
  });
}
