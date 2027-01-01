import 'dart:async';

import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart' show LayerFxState;
import 'package:anicel/src/ui/brush/sheet_canvas_panel.dart'
    show sheetBrushSwitch;
import 'package:anicel/src/ui/canvas/canvas_target_pill.dart'
    show pillAntiAliasButton;
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/lane_graph_toggle.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_layer_controls_header.dart';
import 'package:anicel/src/ui/timeline/timeline_layer_controls_row.dart';
import 'package:anicel/src/ui/timeline/timeline_row_filter.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/clip_button.dart';
import 'package:anicel/src/ui/widgets/drawn_icons.dart';
import 'package:anicel/src/ui/widgets/flip_glyph.dart';
import 'package:anicel/src/ui/widgets/icon_while_on.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:anicel/src/ui/widgets/rail_glyph_button.dart';
import 'package:anicel/src/ui/widgets/scale_chain_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/rail_group_button.dart';

/// 🗣️유저 2027-01-01 (card simple-icons-that-fill-when-on): 「시안은 나로
/// 하자. 채움이랑 심플한게 맘에드네」 · 「우리 앱 버튼 컨셉은 심플+채움」 —
/// what is on wears its icon filled, wherever it stands.
void main() {
  /// Every icon [scope] shows, the ones a face draws itself too.
  List<IconData> iconsIn(WidgetTester tester, Finder scope) => [
    for (final face in tester.renderObjectList<RenderRailGlyphFace>(
      find.descendant(
        of: scope,
        matching: find.byType(RailGlyphButton),
        matchRoot: true,
      ),
    ))
      face.spec.glyph.icon,
    for (final icon in tester.widgetList<Icon>(
      find.descendant(
        of: scope,
        matching: find.byType(Icon),
        matchRoot: true,
      ),
    ))
      ?icon.icon,
  ];

  Widget app(Widget child) => MaterialApp(
    theme: buildAppTheme(),
    home: Material(child: child),
  );

  for (final on in [false, true]) {
    final said = on ? 'on' : 'off';

    testWidgets('$said: the app\'s button', (tester) async {
      await tester.pumpWidget(
        app(
          AppIconButton(
            keyValue: 'solo',
            tooltip: '',
            icon: const Icon(DrawnIcons.solo),
            isSelected: on,
            onPressed: () {},
          ),
        ),
      );
      expect(iconsIn(tester, find.byKey(const ValueKey<String>('solo'))), [
        if (on) DrawnIcons.soloOn else DrawnIcons.solo,
      ]);
    });

    testWidgets('$said: the clip, the chain, the anti-alias, a lane\'s graph '
        'and pin, a flip and the sheet\'s brush', (tester) async {
      final faces = <(Widget, IconData, IconData)>[
        (
          ClipButton(name: 'a', isOn: on, onPressed: () {}),
          Icons.vertical_align_bottom,
          DrawnIcons.verticalAlignBottomOn,
        ),
        (
          ScaleChainButton(keyValue: 'b', isOn: on, onPressed: () {}),
          Icons.link,
          DrawnIcons.linkOn,
        ),
        (
          pillAntiAliasButton('c', on: on, onChanged: (_) {}),
          Icons.blur_linear,
          DrawnIcons.blurLinearOn,
        ),
        for (final (kind, off, lit) in [
          (
            LaneGraphToggleKind.graph,
            Icons.show_chart,
            DrawnIcons.showChartOn,
          ),
          (
            LaneGraphToggleKind.pin,
            Icons.push_pin_outlined,
            Icons.push_pin,
          ),
        ])
          (
            LaneGraphToggle(
              kind: kind,
              name: kind.name,
              axis: Axis.horizontal,
              on: on,
              onToggle: () {},
            ),
            off,
            lit,
          ),
        for (final (across, off, lit) in [
          (true, DrawnIcons.flipAcross, DrawnIcons.flipAcrossOn),
          (false, DrawnIcons.flipDown, DrawnIcons.flipDownOn),
        ])
          (
            AppIconButton(
              keyValue: 'flip',
              tooltip: '',
              icon: flipGlyph(horizontal: across),
              isSelected: on,
              onPressed: () {},
            ),
            off,
            lit,
          ),
        (
          sheetBrushSwitch(allowed: on, onChanged: (_) {}, keyPrefix: 'd'),
          Icons.brush_outlined,
          Icons.brush,
        ),
      ];
      for (final (at, (face, off, lit)) in faces.indexed) {
        final key = ValueKey<int>(at);
        await tester.pumpWidget(app(Center(key: key, child: face)));
        expect(iconsIn(tester, find.byKey(key)), [
          if (on) lit else off,
        ], reason: '$at');
      }
    });

    testWidgets('$said: a row\'s timesheet, fx and onion', (tester) async {
      const id = LayerId('a');
      await tester.pumpWidget(
        app(
          TimelineLayerControlsRow(
            layer: Layer(
              id: id,
              name: 'A',
              frames: const [],
              onTimesheet: on,
            ),
            active: false,
            metrics: TimelineGridMetrics.defaults,
            onSelectLayer: (_) {},
            onToggleLayerVisibility: (_) {},
            onLayerOpacityChanged: (_, _) {},
            onToggleLayerTimesheet: (_) {},
            onLayerMarkSelected: (_, _) {},
            fxState: on ? LayerFxState.on : LayerFxState.off,
            onToggleLayerFx: (_) {},
            onionSkinEnabled: on,
            onToggleLayerOnionSkin: (_) {},
          ),
        ),
      );
      for (final (name, off, lit) in [
        ('timesheet', DrawnIcons.timesheet, DrawnIcons.timesheetOn),
        ('fx', DrawnIcons.effects, DrawnIcons.effectsOn),
        ('onion', DrawnIcons.onionSkin, DrawnIcons.onionSkinOn),
      ]) {
        expect(iconsIn(tester, find.named('timeline-layer-$name-$id')), [
          if (on) lit else off,
        ], reason: name);
      }
    });

    testWidgets('$said: the rows\' heads', (tester) async {
      await tester.pumpWidget(
        app(
          SizedBox(
            width: 900,
            child: TimelineLayerControlsHeader(
              metrics: TimelineGridMetrics.defaults,
              optionalColumns: (onion: true, blend: true),
              rowFilter: TimelineRowFilter(
                onTimesheetOnly: on,
                fxOnly: on,
                mattedOnly: on,
              ),
              displayedOnionSkinOn: on,
            ),
          ),
        ),
      );
      for (final (cell, off, lit) in [
        ('legend-sheet', DrawnIcons.timesheet, DrawnIcons.timesheetOn),
        ('legend-fx', DrawnIcons.effects, DrawnIcons.effectsOn),
        ('legend-matte', DrawnIcons.trackMatte, Icons.contrast),
        ('legend-onion', DrawnIcons.onionSkin, DrawnIcons.onionSkinOn),
      ]) {
        expect(iconsIn(tester, find.byKey(ValueKey<String>(cell))), [
          if (on) lit else off,
        ], reason: cell);
      }
    });

    testWidgets('$said: a menu\'s row, checked or the one in force', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => unawaited(
                showPanelFlyout(
                  context,
                  entries: [
                    PanelFlyoutItem(
                      keyValue: 'checked',
                      label: 'A',
                      icon: DrawnIcons.panelTools,
                      checked: on,
                      onSelected: () {},
                    ),
                    PanelFlyoutItem(
                      keyValue: 'selected',
                      label: 'B',
                      icon: DrawnIcons.panelTools,
                      selected: on,
                      onSelected: () {},
                    ),
                  ],
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      for (final row in ['checked', 'selected']) {
        expect(
          iconsIn(tester, find.byKey(ValueKey<String>(row))),
          contains(on ? DrawnIcons.panelToolsOn : DrawnIcons.panelTools),
          reason: row,
        );
      }
    });
  }

  test('Material\'s icon: its own filled one, or the square', () {
    expect(iconWhileOn(Icons.lock_outline, on: true), Icons.lock);
    expect(iconWhileOn(Icons.repeat, on: true), DrawnIcons.repeatOn);
    expect(iconWhileOn(Icons.repeat, on: false), Icons.repeat);
    expect(iconWhileOn(Icons.undo, on: true), Icons.undo);
  });

  testWidgets('a panel that shows: its tab, and its button on the strip', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    // The sheets and the stopwatch: four panels of one button.
    final sheets = EditorWorkspace.railGroupId(right: true, slot: 2);
    final body = find.byKey(ValueKey<String>('rail-group-body-$sheets'));
    if (body.evaluate().isNotEmpty) {
      await tester.tap(railGroupButton(sheets));
      await tester.pumpAndSettle();
    }
    expect(body, findsNothing, reason: '⛔premise');
    final shut = iconsIn(tester, railGroupButton(sheets));
    expect(shut, hasLength(1));
    expect(
      iconWhileOn(shut.single, on: true),
      isNot(shut.single),
      reason: '⛔premise: it has one to be on by',
    );

    await tester.tap(railGroupButton(sheets));
    await tester.pumpAndSettle();
    expect(iconsIn(tester, railGroupButton(sheets)), [
      iconWhileOn(shut.single, on: true),
    ]);

    final tabs = tester.widget<EditorPanelTabs>(
      find.descendant(of: body, matching: find.byType(EditorPanelTabs)),
    );
    final shown = iconsIn(
      tester,
      find.descendant(of: body, matching: find.byType(EditorPanelTabs)),
    );
    for (final tab in tabs.tabs) {
      final on = tab.id == tabs.activeTabId;
      expect(
        shown,
        contains(iconWhileOn(tab.icon, on: on)),
        reason: '${tab.id}, $on',
      );
      expect(
        shown,
        isNot(contains(iconWhileOn(tab.icon, on: !on))),
        reason: '${tab.id}, ${!on}',
      );
    }
    expect(tabs.tabs.length, greaterThan(1), reason: '⛔premise: one behind');
  });
}
