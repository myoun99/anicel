import 'dart:typed_data';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_group.dart';
import 'package:anicel/src/models/brush_group_id.dart';
import 'package:anicel/src/models/brush_preset.dart';
import 'package:anicel/src/models/brush_preset_id.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/ui/brush/brush_preset_panel.dart';
import 'package:anicel/src/ui/brush/brush_preset_view_options.dart';
import 'package:anicel/src/ui/brush/brush_tip_preview.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/shortcuts/brush_actions.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart';
import 'package:anicel/src/ui/theme/app_scroll_behavior.dart';
import 'package:anicel/src/ui/widgets/group_tab.dart';

/// 🗣️F-723 (유저 2026-12-19): 「더 줄일수있게. 지금 브러시 그룹쪽 쓸데없이
/// 공간 차지하니까 줄어들면 공간줄어들고 이름줄어들고 ...되도록. 아무튼
/// 최대한 줄게. 브러시 프리뷰쪽 영역도 마찬가지로 줄어들고 최대한 줄어들고
/// 이름 ...으로 될수있게.」 — and F-726 (the same day): 「팁 아이콘만 남기고
/// 패널 크기 조절하면 조절할때마다 팁 아이콘이 살짝씩 순간이동함」.
///
/// ⚠️Nothing runs over on the way: a portrait phone stood the library 154
/// wide and every cell's row ran over by 29 (board the-brush-preset-row-
/// runs-over-on-a-portrait-phone, 12-03). ↩️A floor of 221 had the panel
/// scroll sideways under it, names and all, until F-723.
void main() {
  const ink = BrushGroupId('ink');
  const groupName = 'Ink brushes of the second chapter';

  final presets = [
    for (var n = 0; n < 12; n++)
      BrushPreset(
        id: BrushPresetId('b$n'),
        name: 'Brush with a long name $n',
        groupId: ink,
        settings: BrushSettings(size: 10.0 + n),
      ),
  ];
  final groups = [const BrushGroup(id: ink, name: groupName)];

  Future<void> pumpAt(
    WidgetTester tester,
    double width, {
    EditorShortcutBindings? keys,
    BrushPresetViewOptions view = const BrushPresetViewOptions(),
    List<BrushGroup>? shelf,
  }) {
    final panel = BrushPresetPanel(
      presets: presets,
      groups: shelf ?? groups,
      selectedPresetId: presets.first.id,
      viewOptions: view,
    );
    return tester.pumpWidget(
      MaterialApp(
        scrollBehavior: const AppScrollBehavior(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              height: 400,
              child: keys == null
                  ? panel
                  : EditorShortcutScope(bindings: keys, child: panel),
            ),
          ),
        ),
      ),
    );
  }

  /// The body's sideways scroller — the outermost horizontal one.
  ScrollPosition sideways(WidgetTester tester) => tester
      .state<ScrollableState>(
        find
            .byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.right,
            )
            .first,
      )
      .position;

  Finder cell(int n) => find.byKey(ValueKey<String>('brush-preset-entry-b$n'));
  final tab = find.byKey(const ValueKey<String>('brush-preset-tab-ink'));
  Finder tipOf(Finder place) =>
      find.descendant(of: place, matching: find.byType(BrushTipPreview));

  /// What a mouse resting on [target] reads.
  Future<void> hover(WidgetTester tester, Finder target) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(target));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await mouse.removePointer();
  }

  for (final (named, view) in const [
    ('as it ships', BrushPresetViewOptions()),
    ('names alone', BrushPresetViewOptions(showStrokePreview: false)),
    ('strokes alone', BrushPresetViewOptions(showName: false)),
    ('no tips', BrushPresetViewOptions(showTipIcon: false)),
    (
      'tips alone',
      BrushPresetViewOptions(showName: false, showStrokePreview: false),
    ),
    ('a rail of names alone', BrushPresetViewOptions(railShowIcon: false)),
    ('a rail of pictures alone', BrushPresetViewOptions(railShowName: false)),
  ]) {
    testWidgets('🚨$named: at every width from the panel\'s own down to its '
        'least nothing runs over and nothing scrolls sideways — with a long '
        'chord on a name of each column too', (tester) async {
      final keys = EditorShortcutBindings()
        ..setBrushActions(brushActionsOf(groups, presets));
      addTearDown(keys.dispose);
      for (final action in [
        brushPresetActionId(CanvasTool.brush, presets.first.id),
        brushGroupActionId(CanvasTool.brush, ink),
      ]) {
        keys.setActivators(action, const [
          SingleActivator(
            LogicalKeyboardKey.f12,
            control: true,
            alt: true,
            shift: true,
          ),
        ]);
      }
      for (
        var width = 280.0;
        width >= BrushPresetPanel.leastWidth;
        width -= width > 100 ? 7 : 1
      ) {
        await pumpAt(tester, width, keys: keys, view: view);
        expect(tester.takeException(), isNull, reason: 'at $width');
        expect(
          sideways(tester).maxScrollExtent,
          0,
          reason: 'at $width',
        );
        final listLeft =
            tester.getTopLeft(cell(0)).dx * tester.view.devicePixelRatio;
        expect(
          listLeft,
          closeTo(listLeft.roundToDouble(), 1e-6),
          reason: 'the list starts on a device pixel, at $width',
        );
      }
      // ⚠️The least is the least: a pixel under it the body scrolls.
      await pumpAt(tester, BrushPresetPanel.leastWidth - 1, view: view);
      expect(tester.takeException(), isNull);
      expect(sideways(tester).maxScrollExtent, greaterThan(0));
    });
  }

  testWidgets('🚨as the panel narrows the rail narrows with the list, and a '
      'name of each ends in its … and says itself to a mouse', (tester) async {
    await pumpAt(tester, 280);
    final railWide = tester.getSize(tab).width;
    final cellWide = tester.getSize(cell(0)).width;

    await pumpAt(tester, 170);
    expect(tester.getSize(tab).width, lessThan(railWide - 20));
    expect(tester.getSize(cell(0)).width, lessThan(cellWide - 20));
    final name = find.descendant(
      of: cell(0),
      matching: find.text(presets.first.name),
    );
    expect(tester.getSize(name).width, greaterThan(10), reason: '⛔premise');
    await hover(tester, name);
    expect(
      find.text(presets.first.name),
      findsNWidgets(2),
      reason: 'the name in the cell, and the whole of it in the tooltip',
    );
  });

  testWidgets('🚨at the least width a tab is its picture and a cell its tip, '
      'both whole and in view — and each says its name to a mouse', (
    tester,
  ) async {
    await pumpAt(tester, BrushPresetPanel.leastWidth);
    for (final place in [tab, cell(0)]) {
      final box = tester.getRect(place);
      final tip = tester.getRect(tipOf(place));
      expect(tip.width, greaterThan(16), reason: 'a picture to tell it by');
      expect(tip.left, greaterThanOrEqualTo(box.left));
      expect(tip.right, lessThanOrEqualTo(box.right));
    }
    expect(
      tester.getRect(cell(0)).right,
      lessThanOrEqualTo(BrushPresetPanel.leastWidth),
    );
    await hover(tester, tipOf(cell(0)));
    expect(find.text(presets.first.name), findsNWidgets(2));
    await hover(tester, tipOf(tab));
    expect(find.text(groupName), findsNWidgets(2));
  });

  testWidgets('a name of one letter leaves no mark where its tab has no room '
      'for it', (tester) async {
    Future<ByteData> drawn(String name, double width) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: const ValueKey<String>('shot'),
                child: SizedBox(
                  width: width,
                  child: GroupTab(
                    keyValue: 'tab',
                    label: name,
                    selected: false,
                    face: const SizedBox.expand(),
                    onTap: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      return (await tester.runAsync(() async {
        final image = await captureImage(
          tester.element(find.byKey(const ValueKey<String>('shot'))),
        );
        return (await image.toByteData())!;
      }))!;
    }

    List<int> bytes(ByteData data) => data.buffer.asUint8List();
    expect(
      bytes(await drawn('W', GroupTab.namedWidth)),
      isNot(bytes(await drawn('', GroupTab.namedWidth))),
      reason: '⛔premise: it is written where there is room',
    );
    expect(
      bytes(await drawn('W', GroupTab.extent)),
      bytes(await drawn('', GroupTab.extent)),
    );
  });

  testWidgets('a cell that shows its name says no tooltip over its tip', (
    tester,
  ) async {
    await pumpAt(tester, 260);
    await hover(tester, tipOf(cell(0)));
    expect(find.text(presets.first.name), findsOneWidget);
  });

  testWidgets('🐛F-726: with the tips alone every tip stands still while the '
      'panel\'s edge goes by, till a column more or less fits', (tester) async {
    const view = BrushPresetViewOptions(
      showName: false,
      showStrokePreview: false,
    );
    List<Offset> tips() => [
      for (var n = 0; n < presets.length; n += 1) tester.getTopLeft(cell(n)),
    ];
    Map<int, double> lefts(List<Offset> at) => {
      for (final (n, place) in at.indexed) n: place.dx,
    };
    var columns = 0;
    var changes = 0;
    List<Offset>? before;
    for (var width = 180.0; width <= 420; width += 1) {
      await pumpAt(tester, width, view: view);
      final now = tips();
      final across = now.where((place) => place.dy == now.first.dy).length;
      if (before != null && across == columns) {
        expect(lefts(now), lefts(before), reason: 'at $width');
      } else {
        changes += 1;
      }
      // A column's place is its own whatever the width.
      expect(
        now[across - 1].dx - now.first.dx,
        (across - 1) * tester.getSize(cell(0)).width,
        reason: 'at $width',
      );
      expect(now.first.dx, (before ?? now).first.dx, reason: 'at $width');
      columns = across;
      before = now;
    }
    expect(changes, greaterThan(4), reason: '⛔premise: the columns did grow');
  });

  testWidgets('with no group the list has the whole body, down to one tip', (
    tester,
  ) async {
    final loose = [
      for (final preset in presets.take(2)) preset.copyWith(groupId: null),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 49,
              height: 400,
              child: BrushPresetPanel(presets: loose),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('at the panel\'s own 260 nothing scrolls sideways', (
    tester,
  ) async {
    await pumpAt(tester, 260);
    expect(tester.takeException(), isNull);
    expect(sideways(tester).maxScrollExtent, 0);
  });
}
