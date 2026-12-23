import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/tree_nodes.dart' show preorderNodes;
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_color_preset.dart';
import 'package:anicel/src/models/layer_color_settings.dart';
import 'package:anicel/src/ui/color/color_status_bar.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/services/layer_color_preset_library.dart';
import 'package:anicel/src/services/project_lookup.dart'
    show layerAnywhereOrNull;
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/color/color_wheel_panel.dart' show ColorWheel;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart';
import 'package:anicel/src/ui/timeline/layer_color_dots.dart';
import 'package:anicel/src/ui/timeline/layer_color_rows.dart';
import 'package:anicel/src/ui/timeline/press_menu.dart';
import 'package:anicel/src/ui/timeline/timeline_action_toolbar.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:anicel/src/ui/timeline_tab_host.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/an_empty_drawing_row.dart';
import '../../helpers/conte_track_fixture.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/storyboard_host.dart';
import '../../helpers/temp_dir.dart';

/// THE LAYER COLOUR'S ROW (card a-row-shows-in-one-colour, 유저 2026-12-20:
/// 「버튼이랑 옆에 삼각형 버튼으로 색고르는 2중구조 좋은데, 위치만 레이어
/// 버튼 안으로 옮기자」): one in the 「레이어」 button's list, for the rows
/// selected — its body the switch CLIP STUDIO's layer palette has, its ▸ end
/// the two colours, the default and the presets this device keeps.
void main() {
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

  group('the row it presses', () {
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

  group('in the app\'s list', () {
    late Directory room;
    late LayerColorPresetLibrary presets;

    setUp(() {
      room = Directory.systemTemp.createTempSync('anicel_layer_colour_row_');
      presets = LayerColorPresetLibrary(filePath: '${room.path}/presets.json');
    });
    tearDown(() {
      presets.dispose();
      deleteTempQuietly(room);
    });

    Future<EditorSessionManager> pumpApp(
      WidgetTester tester, {
      List<LayerColorPreset> kept = const [],
    }) async {
      await tester.runAsync(() async {
        for (final preset in kept) {
          await presets.keep(preset);
        }
      });
      await tester.binding.setSurfaceSize(const Size(1900, 950));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            initialProject: createDefaultProject(),
            layerColorPresets: presets,
          ),
        ),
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

    /// The row as the list would hold it now.
    PanelFlyoutItem listed(WidgetTester tester, EditorSessionManager s) =>
        LayerColorRows(
          session: s,
          panel: TimelineToolbarPanelContext(s),
        ).row(tester.element(find.byType(TimelineTabHost)));

    Future<void> pick(WidgetTester tester, String key) async {
      await tester.tap(find.byKey(ValueKey<String>(key)));
      await tester.pumpAndSettle();
    }

    Future<void> openTheLayerList(WidgetTester tester) async {
      await tester.tap(
        find.descendant(
          of: find.descendant(
            of: find.byType(TimelineTabHost),
            matching: find.byType(TimelineActionToolbar),
          ),
          matching: find.byKey(
            const ValueKey<String>('timeline-layer-menu-button'),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> press(WidgetTester tester) async {
      await openTheLayerList(tester);
      await pick(tester, 'layer-color-button');
    }

    Future<void> openItsList(WidgetTester tester) async {
      await openTheLayerList(tester);
      await pick(tester, 'layer-color-button-opener');
    }

    Future<void> closeTheWindow(WidgetTester tester) => pick(
      tester,
      'color-picker-popup-dismiss-field',
    );

    /// The colours the timeline's rail marks [id]'s row with.
    LayerColor? markOn(WidgetTester tester, LayerId id) => tester
        .widgetList<LayerColorDots>(
          find.descendant(
            of: find.byType(TimelineTabHost),
            matching: find.byWidgetPredicate(
              (w) => w is LayerColorDots && w.idValue == '$id',
            ),
          ),
        )
        .firstOrNull
        ?.color;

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

    testWidgets('🎯a press of its body shows the row in its colour and the '
        'list says it is on; a second shows it as drawn — one undo each', (
      tester,
    ) async {
      final s = await pumpApp(tester);
      final row = s.activeLayerId!;
      final steps = s.historyManager.undoCount;
      expect(listed(tester, s).checked, isFalse);

      await press(tester);
      expect(rowOf(s, row).layerColor, first);
      expect(listed(tester, s).checked, isTrue);
      expect(markOn(tester, row), first);

      await press(tester);
      expect(rowOf(s, row).layerColor, first.copyWith(isOn: false));
      expect(listed(tester, s).checked, isFalse);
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

    testWidgets('it is dark, its ▸ end and all, on a row that takes no '
        'colour', (tester) async {
      final s = await pumpApp(tester);
      expect(listed(tester, s).enabled, isTrue, reason: 'the premise');
      s.selectLayer(theOnlyOf(s, LayerKind.camera));
      await tester.pumpAndSettle();

      expect(listed(tester, s).enabled, isFalse);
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

    /// [hand]'s drag over the open window's wheel, a step a frame: the
    /// colours [s]'s canvas laid [row] in as it went.
    Future<Set<LayerColor>> turnTheWheel(
      WidgetTester tester,
      EditorSessionManager s,
      LayerId row,
    ) async {
      final hand = await tester.startGesture(
        tester.getCenter(
          find.byKey(const ValueKey<String>('color-picker-wheel')),
        ),
      );
      final passed = <LayerColor>{};
      for (var step = 0; step < 4; step += 1) {
        await hand.moveBy(const Offset(12, 8));
        await tester.pump();
        passed.add(laidIn(s, row)!);
      }
      await hand.up();
      await tester.pump();
      return passed;
    }

    for (final (dot, of) in [
      ('main', (LayerColor color) => color.main),
      ('sub', (LayerColor color) => color.sub),
    ]) {
      testWidgets('🎯a row\'s $dot dot opens the same window, and what it '
          'rests on is written on every selected row — one undo', (
        tester,
      ) async {
        final s = await pumpApp(tester);
        final b = s.activeLayerId!;
        final a = s.requireActiveCut.layers
            .firstWhere(
              (layer) => layer.kind == LayerKind.animation && layer.id != b,
            )
            .id;
        select(s, [a, b]);
        await press(tester);
        final steps = s.historyManager.undoCount;
        expect([rowOf(s, a).layerColor, rowOf(s, b).layerColor], [
          first,
          first,
        ]);

        await tester.tap(find.named('timeline-layer-color-$dot-$a'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<ColorWheel>(
                find.byKey(const ValueKey<String>('color-picker-wheel')),
              )
              .hsv,
          HSVColor.fromColor(Color(of(first))),
          reason: 'opened on the colour the dot shows',
        );
        final passed = await turnTheWheel(tester, s, a);
        expect(passed.map(of).toSet().length, greaterThan(1));
        expect(s.historyManager.undoCount, steps, reason: 'not written yet');
        await closeTheWindow(tester);

        final rested = passed.last;
        expect(of(rested), isNot(of(first)), reason: 'the premise');
        expect(
          [rowOf(s, a).layerColor, rowOf(s, b).layerColor],
          [rested, rested],
        );
        expect(markOn(tester, a), rested);
        expect(s.historyManager.undoCount, steps + 1, reason: 'ONE step');
      });
    }

    for (final (key, of) in [
      ('layer-color-main', (LayerColor color) => color.main),
      ('layer-color-sub', (LayerColor color) => color.sub),
    ]) {
      testWidgets('🚨$key: the rows follow the wheel on the canvas while it '
          'turns, nothing is written, and the window closing writes the '
          'colour it rests on — one undo', (tester) async {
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
        // On its own colour of the two the rows wait with — the default's.
        final opened = Color(
          tester
              .widget<ColorStatusBar>(
                find.byKey(const ValueKey<String>('color-picker-status')),
              )
              .color,
        );
        final waiting = Color(of(LayerColorSettings.settings.value.first));
        for (final (one, other) in [
          (opened.r, waiting.r),
          (opened.g, waiting.g),
          (opened.b, waiting.b),
        ]) {
          expect(one, closeTo(other, 1 / 255), reason: '$opened, $waiting');
        }
        final passed = await turnTheWheel(tester, s, a);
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
        expect([markOn(tester, a), markOn(tester, b)], [rested, rested]);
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
      s.layerColors.pickLayerColor(row, main: red);
      await tester.pumpAndSettle();
      PanelFlyoutItem keep() => flyoutRowsOf([
        listed(tester, s),
      ]).singleWhere((row) => row.keyValue == 'layer-color-keep-as-default');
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

    testWidgets('a row\'s press menu holds it once, split as the list\'s '
        'is', (tester) async {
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
      final held = rows.singleWhere(
        (row) => row.keyValue == 'layer-color-button',
      );
      expect(held.splits, isTrue);
      expect(held.checked, isFalse);
    });

    const shadow = LayerColorPreset(
      id: 'shadow',
      name: '그림자',
      color: LayerColor(main: 0xFF1030C0, sub: 0xFFD0E0FF),
    );
    const light = LayerColorPreset(
      id: 'light',
      name: '하이라이트',
      color: LayerColor(main: 0xFFFF8000),
    );

    // 유저 2026-12-20: 「유저가 그림자용/하이라이트용 이렇게 레이어컬러
    // 프리셋 만들게하고, 그거 누르면 바로 적용되는식」.
    testWidgets('🎯the presets stand in the person\'s order under their '
        'names; a press shows every selected row in both its colours at '
        'once — on, where they were off — as one undo', (tester) async {
      final s = await pumpApp(tester, kept: [shadow, light]);
      final b = s.activeLayerId!;
      final a = s.requireActiveCut.layers
          .firstWhere(
            (layer) => layer.kind == LayerKind.animation && layer.id != b,
          )
          .id;
      final steps = s.historyManager.undoCount;
      final waiting = LayerColorSettings.settings.value.first;
      select(s, [a, b]);
      await tester.pumpAndSettle();
      List<(String, bool)> rows() => [
        for (final row in flyoutRowsOf([listed(tester, s)]))
          if (row.keyValue.startsWith('layer-color-preset-') &&
              row.keyValue != 'layer-color-preset-manage')
            (row.label, row.selected),
      ];
      expect(rows(), [('그림자', false), ('하이라이트', false)]);
      // 🗣️관제 12-20: two presets apart in the sub colour alone read the
      // same by one dot — the layer colour left, the sub colour right, and
      // each of the two rows above in its own of the places.
      expect(
        {
          for (final row in flyoutRowsOf([listed(tester, s)]))
            if (row.swatch case final swatch?)
              row.keyValue: (swatch.color, swatch.second, swatch.isPair),
        },
        {
          'layer-color-main': (Color(waiting.main), null, true),
          'layer-color-sub': (null, Color(waiting.sub), true),
          'layer-color-keep-as-default': (null, null, true),
          for (final preset in [shadow, light])
            'layer-color-preset-${preset.id}': (
              Color(preset.color.main),
              Color(preset.color.sub),
              true,
            ),
        },
      );

      await openItsList(tester);
      await pick(tester, 'layer-color-preset-shadow');

      expect(
        [rowOf(s, a).layerColor, rowOf(s, b).layerColor],
        [shadow.color, shadow.color],
      );
      expect(laidIn(s, a), shadow.color);
      expect(s.historyManager.undoCount, steps + 1, reason: 'ONE step');
      expect(rows(), [('그림자', true), ('하이라이트', false)]);

      await press(tester);
      expect(
        rows(),
        [('그림자', false), ('하이라이트', false)],
        reason: 'shown as drawn, it shows in none',
      );
    });

    testWidgets('🎯the level\'s last row opens the one window they are kept '
        'in, whose save keeps the colours the row shows in; so does its key '
        '— with a row that takes no colour stood on too', (tester) async {
      final s = await pumpApp(tester);
      s.layerColors.pickLayerColor(s.activeLayerId!, main: red);
      await tester.pumpAndSettle();
      final window = find.byKey(
        const ValueKey<String>('layer-color-preset-window'),
      );

      await openItsList(tester);
      await pick(tester, 'layer-color-preset-manage');
      expect(window, findsOneWidget);
      await pick(tester, 'layer-color-preset-add');
      await tester.enterText(
        find.byKey(
          const ValueKey<String>('layer-color-preset-name-text-field'),
        ),
        '그림자',
      );
      await pick(tester, 'layer-color-preset-name-ok-button');
      expect(
        await settleAsync(tester, () => presets.presets.isNotEmpty),
        isTrue,
      );
      expect(
        [for (final kept in presets.presets) (kept.name, kept.color)],
        [('그림자', const LayerColor(main: red))],
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(window, findsNothing, reason: 'the premise');

      s.selectLayer(theOnlyOf(s, LayerKind.camera));
      EditorShortcutScope.peek(
        tester.element(find.byType(EditorWorkspace)),
      )!.setActivators(EditorActionIds.layerColorPresetsManage, const [
        SingleActivator(LogicalKeyboardKey.keyK),
      ]);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.pumpAndSettle();
      expect(window, findsOneWidget);
    });
  });

  // The conte rail's row wears the conte it holds in hand, whichever cut is
  // open: cut-1 holds the track's and cut-2 none.
  testWidgets('a conte row\'s dots on the storyboard write the conte it '
      'holds in hand', (tester) async {
    final s = await pumpStoryboardHost(
      tester,
      conteTrackProject(),
      surface: const Size(1600, 900),
      pixelsPerFrame: 12,
    );
    const conte = LayerId('cut-1-conte');
    s.layerColors.pickLayerColor(conte, main: red);
    s.selectCut(const CutId('cut-2'));
    await tester.pumpAndSettle();
    expect(s.activeCutId, const CutId('cut-2'), reason: '⛔premise');
    final dot = find.named('storyboard-layer-color-sub-$conte');
    await tester.ensureVisible(dot);
    await tester.pumpAndSettle();

    await tester.tap(dot);
    await tester.pumpAndSettle();
    await tester.tapAt(
      tester.getCenter(
            find.byKey(const ValueKey<String>('color-picker-wheel')),
          ) +
          const Offset(12, 8),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('color-picker-popup-dismiss-field')),
    );
    await tester.pumpAndSettle();

    final written = layerAnywhereOrNull(
      s.repository.requireProject(),
      conte,
    )!.layerColor!;
    expect(written.main, red, reason: 'the one not picked is kept');
    expect(written.sub, isNot(LayerColor.white));
  });

  test('the preview stands in for the rows it names alone, and is the same '
      'while they are', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final a = theOnlyOf(s, LayerKind.animation);
    final camera = theOnlyOf(s, LayerKind.camera);
    s.layerColors.previewLayersColor([a, camera], main: red);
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
    s.layerColors.previewLayersColor([a, camera], main: red);
    expect(s.dragPreview.value, shown);
    s.layerColors.previewLayersColor([a], sub: red);
    expect(s.dragPreview.value, isNot(shown));
    s.layerColors.endLayerColorPreview();
    expect(s.dragPreview.value, isNull);
  });
}
