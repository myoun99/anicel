import 'package:anicel/src/ui/widgets/app_tooltip.dart';
import 'dart:typed_data';

import 'package:flutter/gestures.dart' show PointerDeviceKind, kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show debugOnProfilePaint, debugProfilePaintsEnabled;
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_group.dart';
import 'package:anicel/src/models/brush_group_icon.dart';
import 'package:anicel/src/models/brush_group_id.dart';
import 'package:anicel/src/models/brush_preset.dart';
import 'package:anicel/src/models/brush_preset_id.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/ui/brush/brush_library_look.dart';
import 'package:anicel/src/ui/brush/brush_name_label.dart';
import 'package:anicel/src/ui/brush/brush_preset_panel.dart';
import 'package:anicel/src/ui/brush/brush_preset_view_options.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/shortcuts/brush_actions.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show AppColors, AppShapes;
import 'package:anicel/src/ui/widgets/app_scrollbar.dart';
import 'package:anicel/src/ui/widgets/content_scrollbar.dart';
import 'package:anicel/src/ui/widgets/name_line.dart';
import 'package:anicel/src/ui/brush/brush_preset_reorder_grid.dart';
import 'package:anicel/src/ui/brush/brush_stroke_preview.dart';
import 'package:anicel/src/ui/brush/brush_tip_preview.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/ui/panels/panel_sill.dart' show PanelSettingsMenu;
import 'package:anicel/src/ui/text/app_strings.dart';

import '../helpers/app_icon_button_probe.dart';
import '../helpers/panel_sill.dart';

const _ink = BrushGroupId('ink');
const _paint = BrushGroupId('paint');

BrushPreset _calligraphy() {
  return BrushPreset(
    id: const BrushPresetId('preset-calligraphy'),
    name: 'Calligraphy',
    settings: BrushSettings(
      size: 14,
      hardness: 0.9,
      roundness: 0.3,
      angleDegrees: 45,
      sizePressureCurve: BrushPressureCurve.identity(),
    ),
  );
}

BrushPreset _marker() {
  return BrushPreset(
    id: const BrushPresetId('preset-marker'),
    name: 'Marker',
    settings: BrushSettings(size: 16, opacity: 0.7),
  );
}

BrushPreset _sampled() {
  return BrushPreset(
    id: const BrushPresetId('preset-sampled'),
    name: 'Sampled',
    settings: BrushSettings(
      size: 20,
      tips: [
        BrushTipMask(
          id: 'test-mask',
          size: 4,
          alpha: Uint8List.fromList(List<int>.filled(16, 200)),
        ),
      ],
    ),
  );
}

/// Records every callback the panel fires, and applies the group edits to
/// its own state so folds and reorders show up on screen like they do in the
/// workspace.
class _PanelHost extends StatefulWidget {
  const _PanelHost({
    required this.groups,
    required this.presets,
    this.selectedPresetId,
    this.onPresetApplied,
    this.onPresetSaveRequested,
    this.onPresetDeleted,
    this.onPresetImportRequested,
    this.onPresetRenamed,
    this.onPresetsReordered,
    this.onGroupCreated,
    this.onGroupEdited,
    this.onGroupDeleted,
    this.onGroupOpened,
    this.onGroupsReordered,
    this.onLibraryReset,
    this.canResetLibrary,
  });

  final List<BrushGroup> groups;
  final List<BrushPreset> presets;
  final BrushPresetId? selectedPresetId;
  final ValueChanged<BrushPreset>? onPresetApplied;
  final VoidCallback? onPresetSaveRequested;
  final ValueChanged<BrushPresetId>? onPresetDeleted;
  final VoidCallback? onPresetImportRequested;
  final void Function(BrushPresetId id, String name)? onPresetRenamed;
  final ValueChanged<List<BrushPreset>>? onPresetsReordered;
  final ValueChanged<String>? onGroupCreated;
  final void Function(BrushGroupId id, String name, BrushGroupIcon? icon)?
  onGroupEdited;
  final ValueChanged<BrushGroupId>? onGroupDeleted;
  final ValueChanged<BrushGroupId?>? onGroupOpened;
  final ValueChanged<List<BrushGroup>>? onGroupsReordered;
  final VoidCallback? onLibraryReset;
  final bool Function()? canResetLibrary;

  @override
  State<_PanelHost> createState() => _PanelHostState();
}

class _PanelHostState extends State<_PanelHost> {
  late List<BrushGroup> _groups = widget.groups;
  final _settings = PanelSettingsMenu();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 260,
          child: underItsSill(
            'brush-preset',
            settings: _settings.entries,
            panel: SingleChildScrollView(
              child: BrushPresetPanel(
              settings: _settings,
              groups: _groups,
              presets: widget.presets,
              selectedPresetId: widget.selectedPresetId,
              onPresetApplied: widget.onPresetApplied,
              onPresetSaveRequested: widget.onPresetSaveRequested,
              onPresetDeleted: widget.onPresetDeleted,
              onPresetImportRequested: widget.onPresetImportRequested,
              onPresetRenamed: widget.onPresetRenamed,
              onPresetsReordered: widget.onPresetsReordered,
              onGroupCreated: widget.onGroupCreated,
              onGroupEdited: widget.onGroupEdited,
              onGroupDeleted: widget.onGroupDeleted,
              onGroupOpened: widget.onGroupOpened,
              onGroupsReordered: widget.onGroupsReordered == null
                  ? null
                  : (groups) {
                      widget.onGroupsReordered!(groups);
                      setState(() => _groups = groups);
                    },
              onLibraryReset: widget.onLibraryReset,
              canResetLibrary: widget.canResetLibrary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _pumpPanel(
  WidgetTester tester, {
  required List<BrushPreset> presets,
  List<BrushGroup> groups = const <BrushGroup>[],
  BrushPresetId? selectedPresetId,
  ValueChanged<BrushPreset>? onPresetApplied,
  VoidCallback? onPresetSaveRequested,
  ValueChanged<BrushPresetId>? onPresetDeleted,
  VoidCallback? onPresetImportRequested,
  void Function(BrushPresetId id, String name)? onPresetRenamed,
  ValueChanged<List<BrushPreset>>? onPresetsReordered,
  ValueChanged<String>? onGroupCreated,
  void Function(BrushGroupId id, String name, BrushGroupIcon? icon)?
  onGroupEdited,
  ValueChanged<BrushGroupId>? onGroupDeleted,
  ValueChanged<BrushGroupId?>? onGroupOpened,
  ValueChanged<List<BrushGroup>>? onGroupsReordered,
  VoidCallback? onLibraryReset,
  bool Function()? canResetLibrary,
}) async {
  await tester.pumpWidget(
    _PanelHost(
      groups: groups,
      presets: presets,
      selectedPresetId: selectedPresetId,
      onPresetApplied: onPresetApplied,
      onPresetSaveRequested: onPresetSaveRequested,
      onPresetDeleted: onPresetDeleted,
      onPresetImportRequested: onPresetImportRequested,
      onPresetRenamed: onPresetRenamed,
      onPresetsReordered: onPresetsReordered,
      onGroupCreated: onGroupCreated,
      onGroupEdited: onGroupEdited,
      onGroupDeleted: onGroupDeleted,
      onGroupOpened: onGroupOpened,
      onGroupsReordered: onGroupsReordered,
      onLibraryReset: onLibraryReset,
      canResetLibrary: canResetLibrary,
    ),
  );
}

Finder _tab(String idValue) =>
    find.byKey(ValueKey<String>('brush-preset-tab-$idValue'));

Finder _row(String idValue) =>
    find.byKey(ValueKey<String>('brush-preset-chip-$idValue'));

/// The fill [idValue]'s row shows under what it shows: a held brush's
/// colour, or none.
Color? _rowFill(WidgetTester tester, String idValue) =>
    switch (tester.widget<DecoratedBox>(_row(idValue)).decoration) {
      ShapeDecoration(:final color) || BoxDecoration(:final color) => color,
      _ => null,
    };

/// Opens the panel's options menu and picks one of the OPEN GROUP's verbs.
///
/// 유저, R4 #10: they moved off the tab's ⋯ corner and into here, so every
/// test that used to reach for `brush-preset-tab-<id>-menu` comes through
/// this instead.
Future<void> _openGroupMenu(WidgetTester tester, String label) async {
  await tester.tap(
    find.byKey(const ValueKey<String>('brush-preset-settings')),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('renders icon, stroke preview, and name for every preset', (
    tester,
  ) async {
    await _pumpPanel(tester, presets: [_calligraphy(), _marker(), _sampled()]);

    // The hosting tab names the panel; the frame itself renders no title.
    expect(
      find.byKey(const ValueKey<String>('editor-panel-frame-Brushes')),
      findsOneWidget,
    );
    expect(_row('preset-calligraphy'), findsOneWidget);
    expect(_row('preset-marker'), findsOneWidget);
    expect(_row('preset-sampled'), findsOneWidget);
    expect(find.byType(BrushTipPreview), findsNWidgets(3));
    // 🗣️a-live-dock-frame-costs-a-whole-draw-Q10 (유저 2026-11-08, 2): a
    // preset's tip stands in a well in a still region — cut by the well's
    // corners, never clipped to them.
    expect(
      [
        for (final tip in tester.widgetList<BrushTipPreview>(
          find.byType(BrushTipPreview),
        ))
          tip.well,
      ],
      everyElement(AppShapes.container(AppShapes.wellRadius)),
    );
    expect(find.byType(BrushStrokePreview), findsNWidgets(3));
    expect(find.text('Marker'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('applies, saves, and imports presets', (tester) async {
    final calligraphy = _calligraphy();
    final applied = <BrushPreset>[];
    var saveRequests = 0;
    var importRequests = 0;

    await _pumpPanel(
      tester,
      presets: [calligraphy, _marker()],
      onPresetApplied: applied.add,
      onPresetSaveRequested: () => saveRequests += 1,
      onPresetDeleted: (_) {},
      onPresetImportRequested: () => importRequests += 1,
    );

    // Tapping a row applies its preset.
    await tester.tap(find.text('Calligraphy'));
    await tester.pumpAndSettle();
    expect(applied.single, calligraphy);

    // The ⋮'s save requests a preset save (I-212: off the header row).
    await pickPanelSetting(tester, 'brush-preset', 'brush-preset-save-button');
    expect(saveRequests, 1);

    // The ⋮'s import requests a brush-file import.
    await pickPanelSetting(
      tester,
      'brush-preset',
      'brush-preset-import-button',
    );
    expect(importRequests, 1);
  });

  testWidgets('options menu deletes the selected preset', (tester) async {
    final deleted = <BrushPresetId>[];

    await _pumpPanel(
      tester,
      presets: [_calligraphy(), _marker()],
      selectedPresetId: const BrushPresetId('preset-marker'),
      onPresetDeleted: deleted.add,
    );

    // No per-row delete affordance (stray clicks cannot delete).
    expect(find.wornIcon(Icons.close), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-settings')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete selected brush'));
    await tester.pumpAndSettle();

    expect(deleted.single, const BrushPresetId('preset-marker'));
  });

  testWidgets('options menu delete is disabled without a selection', (
    tester,
  ) async {
    final deleted = <BrushPresetId>[];

    await _pumpPanel(
      tester,
      presets: [_marker()],
      onPresetDeleted: deleted.add,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-settings')),
    );
    await tester.pumpAndSettle();

    final item = tester.widget<PopupMenuItem<Object?>>(
      find.byKey(const ValueKey<String>('brush-preset-menu-delete')),
    );
    expect(item.enabled, isFalse);

    await tester.tap(find.text('Delete selected brush'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(deleted, isEmpty);
  });

  testWidgets('highlights only the selected preset row', (tester) async {
    await _pumpPanel(
      tester,
      presets: [_calligraphy(), _marker()],
      selectedPresetId: const BrushPresetId('preset-marker'),
    );

    expect(_rowFill(tester, 'preset-marker'), isNotNull);
    expect(_rowFill(tester, 'preset-calligraphy'), isNull);
  });

  testWidgets('a pick repaints the highlight bar and replaces nothing — the '
      'bar is the same box, held or not', (tester) async {
    // 2026-09-26: a bar that came and went was a child added and dropped on
    // every pick, laid out again up the row, each object a semantics update.
    final presets = [_calligraphy(), _marker()];
    await _pumpPanel(tester, presets: presets, selectedPresetId: _marker().id);
    Finder bar(String id) =>
        find.byKey(ValueKey<String>('brush-preset-bar-$id'));
    Decoration paintOf(String id) =>
        tester.widget<DecoratedBox>(bar(id)).decoration;
    final markerBar = tester.renderObject(bar('preset-marker'));
    final calligraphyBar = tester.renderObject(bar('preset-calligraphy'));
    expect(paintOf('preset-marker'), isA<ShapeDecoration>());
    expect(paintOf('preset-calligraphy'), const BoxDecoration());

    await _pumpPanel(
      tester,
      presets: presets,
      selectedPresetId: _calligraphy().id,
    );

    expect(paintOf('preset-calligraphy'), isA<ShapeDecoration>());
    expect(paintOf('preset-marker'), const BoxDecoration());
    expect(tester.renderObject(bar('preset-marker')), same(markerBar));
    expect(
      tester.renderObject(bar('preset-calligraphy')),
      same(calligraphyBar),
    );
  });

  testWidgets('🚨H40: a pick moves the highlight and rebuilds neither the '
      'list nor the rail', (tester) async {
    // 유저 2026-09-11: 「고르는 프레임에서 끝나더라도 지금 안그래도 고를때
    // 렉있어서 그부분도 효율적으로 가볍게 하고싶어」 — every tab and every row
    // was rebuilt for a highlight that moves between two rows.
    // The SAME list object both times, the way the library hands it over on
    // a pick: a new list is new presets, and those are rebuilt on purpose.
    final presets = [_calligraphy(), _marker()];
    const groups = [BrushGroup(id: _ink, name: 'Ink')];
    const listKey = ValueKey<String>('brush-preset-list');
    const railKey = ValueKey<String>('brush-preset-tab-rail');
    await _pumpPanel(
      tester,
      presets: presets,
      groups: groups,
      selectedPresetId: _marker().id,
    );
    final list = tester.widget(find.byKey(listKey));
    final rail = tester.widget(find.byKey(railKey));

    await _pumpPanel(
      tester,
      presets: presets,
      groups: groups,
      selectedPresetId: _calligraphy().id,
    );

    expect(
      identical(tester.widget(find.byKey(listKey)), list),
      isTrue,
      reason: 'the grid is kept as built — a pick changes nothing it is '
          'built from',
    );
    expect(
      identical(tester.widget(find.byKey(railKey)), rail),
      isTrue,
      reason: 'and so is the rail',
    );
    expect(_rowFill(tester, 'preset-calligraphy'), isNotNull);
    expect(
      _rowFill(tester, 'preset-marker'),
      isNull,
      reason: 'the highlight moved all the same',
    );
  });

  testWidgets('shows a compact empty state without header actions', (
    tester,
  ) async {
    await _pumpPanel(tester, presets: const []);

    expect(
      find.byKey(const ValueKey<String>('editor-panel-frame-Brushes')),
      findsOneWidget,
    );
    expect(find.byType(BrushStrokePreview), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('brush-preset-save-button')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('brush-preset-import-button')),
      findsNothing,
    );
    expect(find.byIcon(Icons.brush_outlined), findsOneWidget);
  });

  testWidgets('an empty group still shows its header', (tester) async {
    // The library has no presets at all, but a group the user just created
    // must be visible — otherwise there is nowhere to drag brushes into.
    await _pumpPanel(
      tester,
      presets: const [],
      groups: const [BrushGroup(id: _ink, name: 'Ink')],
    );

    expect(_tab('ink'), findsOneWidget);
    expect(find.byIcon(Icons.brush_outlined), findsNothing);
  });

  testWidgets('omits the delete item when deletion is not wired', (
    tester,
  ) async {
    await _pumpPanel(tester, presets: [_marker()]);

    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-settings')),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('brush-preset-view-stroke-toggle')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('brush-preset-menu-delete')),
      findsNothing,
    );
  });

  testWidgets('view toggles hide the icon, stroke preview, and name', (
    tester,
  ) async {
    Future<void> toggle(String keyValue) async {
      await tester.tap(
        find.byKey(const ValueKey<String>('brush-preset-settings')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey<String>(keyValue)));
      await tester.pumpAndSettle();
    }

    await _pumpPanel(tester, presets: [_marker()]);
    expect(find.byType(BrushTipPreview), findsOneWidget);
    expect(find.byType(BrushStrokePreview), findsOneWidget);
    expect(find.text('Marker'), findsOneWidget);

    await toggle('brush-preset-view-icon-toggle');
    expect(find.byType(BrushTipPreview), findsNothing);
    expect(find.byType(BrushStrokePreview), findsOneWidget);

    await toggle('brush-preset-view-stroke-toggle');
    expect(find.byType(BrushStrokePreview), findsNothing);
    // The name falls back to a plain row label when the stroke is hidden.
    expect(find.text('Marker'), findsOneWidget);

    await toggle('brush-preset-view-icon-toggle');
    await toggle('brush-preset-view-name-toggle');
    expect(find.text('Marker'), findsNothing);
    expect(find.byType(BrushTipPreview), findsOneWidget);
  });

  // F-318's disease, found by reading the table's unread words (card
  // the-string-table-holds-words-nobody-reads): the name row wrote 'Name'
  // itself — English in every language, beside two rows that spoke.
  testWidgets('the view rows speak the program language — the name row too',
      (tester) async {
    final before = AppText.settings.value;
    addTearDown(() => AppText.settings.value = before);
    AppText.settings.value = const AppLanguageSettings(
      programLanguage: AppLanguage.ko,
    );
    final ko = AppStrings.of(AppLanguage.ko);
    expect(
      ko.brName,
      isNot(AppStrings.of(AppLanguage.en).brName),
      reason: '⛔premise: the table has the word in Korean',
    );
    await _pumpPanel(tester, presets: [_marker()]);
    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-settings')),
    );
    await tester.pumpAndSettle();

    for (final (keyValue, words) in [
      ('brush-preset-view-icon-toggle', ko.brTipIcon),
      ('brush-preset-view-stroke-toggle', ko.brStrokePreview),
      ('brush-preset-view-name-toggle', ko.brName),
    ]) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey<String>(keyValue)),
          matching: find.text(words),
        ),
        findsOneWidget,
        reason: keyValue,
      );
    }
  });

  testWidgets('🚨H37: with only the tips showing, a cell is as wide as a tip '
      '— and the columns are not capped at four', (tester) async {
    // 유저 2026-09-11: 「그룹이름처럼 이름이나 스트로크 프리뷰 없애고 팁
    // 이미지? 아이콘만 남게하면 그에 맞춰서 공간 줄이도록」.
    Future<void> toggle(String keyValue) async {
      await tester.tap(
        find.byKey(const ValueKey<String>('brush-preset-settings')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey<String>(keyValue)));
      await tester.pumpAndSettle();
    }

    Finder cell(int index) =>
        find.byKey(ValueKey<String>('brush-preset-entry-m$index'));

    await _pumpPanel(
      tester,
      presets: [
        for (var i = 0; i < 12; i += 1)
          _marker().copyWith(id: BrushPresetId('m$i'), name: 'M$i'),
      ],
    );
    final withStrokes = tester.getSize(cell(0)).width;

    await toggle('brush-preset-view-stroke-toggle');
    await toggle('brush-preset-view-name-toggle');

    expect(
      tester.getSize(cell(0)).width,
      lessThan(withStrokes / 2),
      reason: 'the cell kept the width of a stroke it no longer draws',
    );
    final columns = {
      for (var i = 0; i < 12; i += 1) tester.getTopLeft(cell(i)).dx,
    };
    expect(
      columns.length,
      greaterThan(brushPresetMaxColumns),
      reason: 'a row of bare tips is not four strokes side by side',
    );
  });

  testWidgets('🚨H35: the rail and the list each keep a lane for their bar — '
      'with nothing to scroll, too', (tester) async {
    // 유저 2026-09-11: 「그룹쪽이랑 브러시리스트쪽. 그니까 내용물에
    // 공통적으로 스크롤바 넣자. 항상 보이도록」 — the lane; F-692 (12-10:
    // 「필요해지면 보이도록 … 공간은 지금처럼 항상 차지」) took the thumb
    // out of it while nothing scrolls (`app_scrollbar_test`).
    await _pumpPanel(
      tester,
      groups: const [BrushGroup(id: _ink, name: 'Ink')],
      presets: [_calligraphy().copyWith(groupId: _ink)],
    );

    expect(
      find.descendant(
        of: find.byType(BrushPresetPanel),
        matching: find.byType(ContentScrollbar),
      ),
      findsNWidgets(2),
    );
    Finder barsOn(Axis axis) => find.descendant(
      of: find.byType(BrushPresetPanel),
      matching: find.byWidgetPredicate(
        (widget) => widget is AppControllerScrollbar && widget.axis == axis,
      ),
    );
    expect(
      barsOn(Axis.vertical),
      findsNWidgets(2),
      reason: 'one brush fits, and the lanes are there anyway',
    );
    // And no floor's lane along the bottom: the library's floor keeps one
    // only while the room is short of it, and this room holds it
    // (floor-lanes-show-only-when-the-panel-overflows, 유저 2026-12-08:
    // 「필요없는 상황에선 안보이게 할수있나」). ↩️It stood here whatever the
    // width (the-brush-preset-row-runs-over-on-a-portrait-phone-Q1).
    expect(barsOn(Axis.horizontal), findsNothing);
  });

  testWidgets('the rail lists groups in order with the root tab last', (
    tester,
  ) async {
    await _pumpPanel(
      tester,
      groups: const [
        BrushGroup(id: _paint, name: 'Paint'),
        BrushGroup(id: _ink, name: 'Ink'),
      ],
      presets: [
        // Library ORDER puts the loose preset first; the GROUP list decides
        // the rail, so the leftovers tab still comes last.
        _marker(),
        _calligraphy().copyWith(groupId: _ink),
        _sampled().copyWith(groupId: _paint),
      ],
    );

    double top(Finder finder) => tester.getTopLeft(finder).dy;

    expect(top(_tab('paint')), lessThan(top(_tab('ink'))));
    expect(top(_tab('ink')), lessThan(top(_tab('root'))));
  });

  testWidgets('one tab at a time — the list shows only its group', (
    tester,
  ) async {
    final applied = <BrushPreset>[];
    await _pumpPanel(
      tester,
      groups: const [
        BrushGroup(id: _ink, name: 'Ink'),
        BrushGroup(id: _paint, name: 'Paint'),
      ],
      presets: [
        _calligraphy().copyWith(groupId: _ink),
        _sampled().copyWith(groupId: _paint),
        _marker(),
      ],
      onPresetApplied: applied.add,
    );

    // Opens on the first tab.
    expect(_row('preset-calligraphy'), findsOneWidget);
    expect(_row('preset-sampled'), findsNothing);
    expect(_row('preset-marker'), findsNothing);

    await tester.tap(_tab('paint'));
    await tester.pumpAndSettle();
    expect(_row('preset-sampled'), findsOneWidget);
    expect(_row('preset-calligraphy'), findsNothing);

    await tester.tap(_tab('root'));
    await tester.pumpAndSettle();
    expect(_row('preset-marker'), findsOneWidget);

    // Rows stay tappable wherever the rail has landed.
    await tester.tap(find.text('Marker'));
    await tester.pumpAndSettle();
    expect(applied.single.id, const BrushPresetId('preset-marker'));
  });

  testWidgets('유저 R4 #10: a rail tab is ONE button — no ⋯ in its corner', (
    tester,
  ) async {
    // 그 시스템 삭제. 그냥 심플하게 그룹 버튼 하나만.
    //
    // ⛔CONTRACT CHANGE. The ⋯ used to hold rename/delete in a 12px corner
    // of a 26px tab, sized down from a `PopupMenuButton`'s 48px minimum
    // precisely so it would stop swallowing the tab it sat on — a control
    // that needed a rule to keep it from eating its own host. The verbs are
    // in the panel's options menu now, where they act on the open group.
    await _pumpPanel(
      tester,
      groups: const [BrushGroup(id: _ink, name: 'Ink')],
      presets: [_calligraphy().copyWith(groupId: _ink)],
      onGroupEdited: (_, _, _) {},
      onGroupDeleted: (_) {},
    );

    expect(
      find.byKey(const ValueKey<String>('brush-preset-tab-ink-menu')),
      findsNothing,
    );
    expect(
      find.descendant(
        of: _tab('ink'),
        matching: find.wornIcon(Icons.more_horiz),
      ),
      findsNothing,
    );
  });

  testWidgets('rail tabs drop their tooltips while being dragged', (
    tester,
  ) async {
    // A Tooltip is an OverlayPortal, and reordering re-parents items by
    // global key. If autoscroll revives one mid-layout the portal adds
    // itself to the overlay right then and takes the rail down with
    // "a _RenderLayoutBuilder was mutated in performLayout".
    await _pumpPanel(
      tester,
      groups: const [
        BrushGroup(id: _ink, name: 'Ink'),
        BrushGroup(id: _paint, name: 'Paint'),
      ],
      presets: [_calligraphy().copyWith(groupId: _ink)],
      onGroupsReordered: (_) {},
    );

    expect(find.byType(AppTooltip), findsWidgets);

    final drag = await tester.startGesture(tester.getCenter(_tab('ink')));
    await tester.pump(const Duration(milliseconds: 100));
    // The rail uses an immediate drag listener, so it takes movement past
    // the slop rather than a hold.
    await drag.moveBy(const Offset(0, 24));
    await tester.pump();
    await drag.moveBy(const Offset(0, 24));
    await tester.pump();

    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('brush-preset-tab-rail')),
        matching: find.byType(AppTooltip),
      ),
      findsNothing,
      reason: 'nothing in a dragging tab may reach for the overlay',
    );

    await drag.up();
    await tester.pumpAndSettle();
  });

  testWidgets('🐛유저 R4 #11: reordering the rail WITH the group verbs wired '
      'does not take the panel down', (tester) async {
    // 브러시그룹을 드래그로 옮기면 가끔 버그나는데, 2번째 버튼부터 끝부분
    // 영역까지 빨간 에러 뜨고 콘솔에 무한 에러 뜸.
    //
    // 🚨WHY THE EXISTING DRAG TEST NEVER SAW IT: the tooltip test above
    // passes `onGroupsReordered` and nothing else, so `onRename`/`onDelete`
    // are null, so `hasMenu` is false and `_LegacyGroupMenuHost` — the ⋯
    // corner, whose `PopupMenuButton` carries a `tooltip:` and therefore an
    // `OverlayPortal` of its own — IS NEVER MOUNTED. The fixture could not
    // reach the defect. The real panel wires all three.
    //
    // ⚠️The tab's own tooltip is dropped for the duration of a drag
    // (`showTooltip: !_railDragging`); the ⋯'s was not, and nothing in a
    // dragging item may reach for the overlay.
    const sketch = BrushGroupId('sketch');
    await _pumpPanel(
      tester,
      groups: const [
        BrushGroup(id: _ink, name: 'Ink'),
        BrushGroup(id: _paint, name: 'Paint'),
        BrushGroup(id: sketch, name: 'Sketch'),
      ],
      presets: [
        _calligraphy().copyWith(groupId: _ink),
        _sampled().copyWith(groupId: _paint),
      ],
      onGroupsReordered: (_) {},
      onGroupEdited: (_, _, _) {},
      onGroupDeleted: (_) {},
    );

    // HOVER FIRST. A `Tooltip`'s `OverlayPortal` only has an overlay child
    // while the tooltip is actually up, and an entry that is not mounted
    // cannot be re-parented into a half-laid-out theater. The hand that hits
    // this bug has been resting on the tab it is about to drag.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(_tab('paint')));
    await tester.pump(const Duration(seconds: 2));

    // The reported gesture: the SECOND group dragged below the third.
    final drag = await tester.startGesture(tester.getCenter(_tab('paint')));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 4; i += 1) {
      await drag.moveBy(const Offset(0, 14));
      await tester.pump();
    }
    await drag.up();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);

    // And the rail is still alive and still answering the pointer.
    expect(_tab('paint'), findsOneWidget);
    await tester.tap(_tab('sketch'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('🐛유저 2026-09-10: a group dragged to the BOTTOM lands at the '
      'bottom, not one above it', (tester) async {
    // 「브러시 탭 그룹 움직일때 그룹 하나를 맨 밑으로 옮기려하면 맨 밑의 한칸
    // 위로 강제로 이동」.
    //
    // 🚨THE END OF THE LIST IS THE ONLY PLACE THIS IS VISIBLE. The rail read
    // its TARGET (an index in the list without the dragged tab) against
    // `widget.groups` (the list that still holds it), so every landing at or
    // past the moved tab's own place came out one short — and one short is
    // indistinguishable from correct everywhere except the last slot, where
    // there is nothing after it to absorb the error.
    const sketch = BrushGroupId('sketch');
    List<BrushGroup>? reordered;
    await _pumpPanel(
      tester,
      groups: const [
        BrushGroup(id: _ink, name: 'Ink'),
        BrushGroup(id: _paint, name: 'Paint'),
        BrushGroup(id: sketch, name: 'Sketch'),
      ],
      presets: [
        _calligraphy().copyWith(groupId: _ink),
        _sampled().copyWith(groupId: _paint),
      ],
      onGroupsReordered: (groups) => reordered = groups,
    );

    // ⚠️The pitch is MEASURED, not written down. A test that hard-codes the
    // tab height stops testing the drag and starts testing the constant —
    // this file already had one, and it broke on the height change rather
    // than on any behaviour.
    final pitch =
        tester.getCenter(_tab('paint')).dy - tester.getCenter(_tab('ink')).dy;
    expect(pitch, greaterThan(0), reason: 'fixture premise: the rail is a column');

    // Ink is first; drag it past Sketch. ⚠️IN STEPS, WITH A PUMP EACH: the
    // list re-reads the carried item's overlap every frame, and one long
    // jump asks it to resolve two crossings in a single update.
    // `kTouchSlop` is spent before the gesture reaches the item at all.
    final drag = await tester.startGesture(tester.getCenter(_tab('ink')));
    await tester.pump(const Duration(milliseconds: 100));
    await drag.moveBy(const Offset(0, kTouchSlop + 2));
    await tester.pump();
    for (var step = 0; step < 8; step += 1) {
      await drag.moveBy(Offset(0, pitch / 2));
      await tester.pump();
    }
    await drag.up();
    await tester.pumpAndSettle();

    expect(reordered, isNotNull, reason: 'the drag reordered');
    expect(
      reordered!.map((group) => group.id.value).toList(),
      <String>['paint', 'sketch', 'ink'],
      reason: 'Ink went all the way down, not to the middle',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a chosen icon replaces the first-brush face', (tester) async {
    await _pumpPanel(
      tester,
      groups: const [
        BrushGroup(id: _ink, name: 'Ink', icon: BrushGroupIcon.pen),
        BrushGroup(id: _paint, name: 'Paint'),
      ],
      presets: [
        _calligraphy().copyWith(groupId: _ink),
        _sampled().copyWith(groupId: _paint),
      ],
    );

    expect(
      find.descendant(of: _tab('ink'), matching: find.byIcon(Icons.create)),
      findsOneWidget,
    );
    // Paint chose nothing, so it keeps wearing its first brush.
    expect(
      find.descendant(of: _tab('paint'), matching: find.byIcon(Icons.create)),
      findsNothing,
    );
  });

  testWidgets('🚨a group tab is TWO THIRDS of a brush cell, and wide enough '
      'to read', (tester) async {
    // 유저 `brush-group-tab-shape-Q1` 답 1 (2026-09-10). Their spec was two
    // sentences that fought each other in pixels — 「그룹도 좀 더 길게해서
    // 그룹이름 어느정도 제대로 보이도록」 and 「비율적으로 그룹은 브러시
    // 프리뷰 세로길이의 반」 — and the answer reads 「길게」 as WIDTH. Both
    // halves are pinned here because either one alone reads as arbitrary.
    //
    // The FRACTION then moved on sight: 유저 2026-09-10, 「지금 브러시의
    // 절반인데 너무 작으니 2/3로 하고싶고」.
    await _pumpPanel(
      tester,
      groups: const [BrushGroup(id: _ink, name: 'Ink')],
      presets: [_calligraphy().copyWith(groupId: _ink)],
    );

    final tab = tester.getSize(_tab('ink'));
    // ⚠️THE ROUNDING, NOT THE FRACTION. 34 does not divide by 3, and a
    // 22.67 row would put every tab boundary on a third of a logical pixel
    // — a seam between tabs at every DPR. Asserting the ROUNDED two thirds
    // still fails the moment either number moves without the other, which
    // is the whole job of this line.
    expect(
      tab.height,
      (brushPresetRowHeight * 2 / 3).roundToDouble(),
      reason: 'the tab is two thirds of the brush cell it sits beside',
    );
    expect(
      tab.width,
      greaterThan(brushPresetCellTargetWidth * 0.8),
      reason: 'and 「길게」 is the WIDTH — 96 cut a name at two characters',
    );

    // ⛔AND THE NAME STILL FITS ON ITS LINE. Shrinking the height is what
    // made this worth a pin: an 11pt line in a 23px tab is the collision
    // the decision existed to resolve, so a future tweak to the margin or
    // the border has to keep it.
    final name = find.descendant(
      of: find.byKey(const ValueKey<String>('brush-preset-tab-rail')),
      matching: find.text('Ink'),
    );
    expect(name, findsOneWidget);
    // ⛔INTRINSIC height, not the laid-out box. The `Text` sits in an
    // `Expanded` inside a fixed-height row, so its SIZE is the tab's height
    // whatever the font does — a first draft asserted that and a mutation
    // raising the font to 16pt sailed straight through it. What has to be
    // asked is how tall the line WANTS to be.
    final paragraph = tester.renderObject<RenderBox>(name);
    expect(
      paragraph.getMaxIntrinsicHeight(paragraph.size.width),
      lessThanOrEqualTo(tab.height),
      reason: 'the name wants more height than the tab has',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the rail shows names when asked, with the tail clipped', (
    tester,
  ) async {
    await _pumpPanel(
      tester,
      groups: const [
        BrushGroup(id: _ink, name: 'A very long group name indeed'),
      ],
      presets: [_calligraphy().copyWith(groupId: _ink)],
    );

    final railName = find.descendant(
      of: find.byKey(const ValueKey<String>('brush-preset-tab-rail')),
      matching: find.text('A very long group name indeed'),
    );
    // 🚨NAMES START ON (유저 2026-09-08: 「아이콘 버튼이아니라 아이콘+이름
    // 으로 해서, 이름 넣을수있게 가로로 좀 더 길게해주고」). This assertion
    // used to read `findsNothing, reason: 'names start off'` — the named
    // rail existed since 2026-07-27 and only ever opened closed.
    expect(railName, findsOneWidget, reason: 'names start on');
    // A long name gives at the tail rather than pushing the rail wider.
    expect(tester.widget<Text>(railName).overflow, TextOverflow.ellipsis);

    // 유저 confirmed 「토글은 그대로 남김」 — a narrow screen trades the
    // names back for brush-list width, so the control has to survive the
    // new default.
    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-settings')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-rail-name-toggle')),
    );
    await tester.pumpAndSettle();

    expect(railName, findsNothing);
  });

  testWidgets('double-tapping a tab edits its name and icon', (tester) async {
    final edits = <(String, BrushGroupIcon?)>[];
    await _pumpPanel(
      tester,
      groups: const [BrushGroup(id: _ink, name: 'Ink')],
      presets: [_calligraphy().copyWith(groupId: _ink)],
      onGroupEdited: (_, name, icon) => edits.add((name, icon)),
    );

    await tester.tap(_tab('ink'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(_tab('ink'));
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-group-icon-watercolor')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey<String>('brush-preset-group-rename-text-field')),
      'Watercolour',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(edits.single, ('Watercolour', BrushGroupIcon.watercolor));
  });

  testWidgets('the open tab follows the selected brush', (tester) async {
    // Opening the panel should land where you are painting from, not on
    // whatever tab happens to be first.
    await _pumpPanel(
      tester,
      groups: const [
        BrushGroup(id: _ink, name: 'Ink'),
        BrushGroup(id: _paint, name: 'Paint'),
      ],
      presets: [
        _calligraphy().copyWith(groupId: _ink),
        _sampled().copyWith(groupId: _paint),
      ],
      selectedPresetId: const BrushPresetId('preset-sampled'),
    );

    expect(_row('preset-sampled'), findsOneWidget);
    expect(_row('preset-calligraphy'), findsNothing);
  });

  // 🗣️F-319 (유저 2026-10-08): 「브러시는 항상 선택된그룹/브러시 를 보여줌 …
  // 계속해서 이런 선택된걸 제대로 표시안하는걸 몇번째 피드백하는지
  // 모르겟는데」 · 「이상한건 됫다가 말았다가 함」.
  //
  // The panel followed the held brush only UNTIL A TAB WAS TAPPED — a latch
  // that lasted for as long as the panel stayed mounted. And the tool
  // library keeps one panel mounted for EACH paint tool, each with its own:
  // one tool's library followed while the other's had stopped.
  // ↩️This said 「it is mounted only while a paint tool is in hand: so it
  // followed again after a trip through any other tool」 — written from the
  // panel alone, and wrong: a panel is kept alive off stage
  // (`KeyedKeepAliveStack`). What was measured is in
  // workspace_applies_a_preset_test.
  group('the open tab is the held brush\'s', () {
    const dry = BrushGroupId('dry');
    const groups = [
      BrushGroup(id: _ink, name: 'Ink'),
      BrushGroup(id: _paint, name: 'Paint'),
      BrushGroup(id: dry, name: 'Dry'),
    ];
    List<BrushPreset> presets() => [
      _calligraphy().copyWith(groupId: _ink),
      _sampled().copyWith(groupId: _paint),
      _marker().copyWith(groupId: _paint),
    ];
    Future<void> holding(WidgetTester tester, String held) => _pumpPanel(
      tester,
      groups: groups,
      presets: presets(),
      selectedPresetId: BrushPresetId(held),
    );

    testWidgets('🚨after a tab was tapped too: the hand changes, and the '
        'library shows what it holds', (tester) async {
      await holding(tester, 'preset-sampled');
      // Nothing is wired to take a brush up here, so the tap only LOOKS.
      await tester.tap(_tab('ink'));
      await tester.pumpAndSettle();
      expect(_row('preset-calligraphy'), findsOneWidget, reason: '⛔premise');

      await holding(tester, 'preset-marker');

      expect(_row('preset-marker'), findsOneWidget);
      expect(_row('preset-calligraphy'), findsNothing);

      await holding(tester, 'preset-calligraphy');
      expect(_row('preset-calligraphy'), findsOneWidget, reason: 'and again');
      expect(_row('preset-marker'), findsNothing);
    });

    testWidgets('a tab with no brush to take up is LOOKED INTO — for as '
        'long as the hand is the same', (tester) async {
      await holding(tester, 'preset-sampled');

      await tester.tap(_tab('dry'));
      await tester.pumpAndSettle();
      expect(_row('preset-sampled'), findsNothing, reason: 'the empty tab');

      // The same hand, built again: nothing to follow.
      await holding(tester, 'preset-sampled');
      expect(_row('preset-sampled'), findsNothing);

      await holding(tester, 'preset-calligraphy');
      expect(_row('preset-calligraphy'), findsOneWidget);
    });

    testWidgets('tapping the tab the library already shows looks into '
        'nothing', (tester) async {
      await holding(tester, 'preset-sampled');
      await tester.tap(_tab('paint'));
      await tester.pumpAndSettle();
      expect(_row('preset-sampled'), findsOneWidget);

      await holding(tester, 'preset-calligraphy');
      expect(_row('preset-calligraphy'), findsOneWidget);
    });

    /// The library as a host mounts it: the look, the tool and the keys
    /// handed in.
    Future<void> hosted(
      WidgetTester tester,
      String held, {
      BrushLibraryLook? look,
      CanvasTool tool = CanvasTool.brush,
      EditorShortcutBindings? keys,
      BrushPresetViewOptions view = const BrushPresetViewOptions(),
      ValueChanged<BrushGroupId?>? onGroupOpened,
    }) async {
      final panel = BrushPresetPanel(
        groups: groups,
        presets: presets(),
        selectedPresetId: BrushPresetId(held),
        tool: tool,
        look: look,
        viewOptions: view,
        onGroupOpened: onGroupOpened,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 260,
              child: SingleChildScrollView(
                child: keys == null
                    ? panel
                    : EditorShortcutScope(bindings: keys, child: panel),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    // The tool library keeps a panel alive for each paint tool, and one kept
    // off stage is not built again when another tool comes to hand — so the
    // look is the HOST's there, which hears the hand itself
    // ([BrushLibraryLook]).
    testWidgets('🚨a look the host hands in is the host\'s to keep: the '
        'panel shows it, tells the host of a tab pressed, and neither '
        'settles nor ends it', (tester) async {
      final look = BrushLibraryLook();
      addTearDown(look.dispose);
      final pressed = <BrushGroupId?>[];
      Future<void> holding(String held) =>
          hosted(tester, held, look: look, onGroupOpened: pressed.add);
      await holding('preset-sampled');

      await tester.tap(_tab('ink'));
      await tester.pumpAndSettle();
      expect(pressed, [_ink]);
      expect(look.value, isNull, reason: 'the host settles it, or nobody');
      expect(_row('preset-sampled'), findsOneWidget, reason: 'so it stays');

      look.settle(dry, held: (group: _paint));
      await tester.pumpAndSettle();
      expect(_row('preset-sampled'), findsNothing, reason: 'the empty tab');

      // Built again holding another brush — as a panel kept off stage is,
      // long after the host looked into a tab for it.
      await holding('preset-calligraphy');
      expect(look.value, (group: dry), reason: 'not the panel\'s to end');
      expect(_row('preset-calligraphy'), findsNothing);

      look.end();
      await tester.pumpAndSettle();
      expect(_row('preset-calligraphy'), findsOneWidget);
    });

    test('a look is settled by the tab pressed and the tab the hand is '
        'in', () {
      final look = BrushLibraryLook();
      addTearDown(look.dispose);
      var told = 0;
      look.addListener(() => told += 1);

      look.settle(_ink, held: (group: _ink));
      expect(look.value, isNull, reason: 'the hand says it');
      expect(told, 0);

      look.settle(dry, held: (group: _ink));
      expect(look.value, (group: dry));
      // The root section — a null group — is a tab like any other.
      look.settle(null, held: (group: _ink));
      expect(look.value, (group: null), reason: 'looking into the root');
      look.settle(null, held: (group: null));
      expect(look.value, isNull, reason: 'the hand is in the root');
      // A hand holding no brush the library can name says no tab at all.
      look.settle(null, held: null);
      expect(look.value, (group: null));

      look.end();
      expect(look.value, isNull);
      expect(told, 5);
    });

    // 🗣️F-319 (유저 2026-10-08): 「단축키는 이름 표시하는것처럼 브러시 그룹
    // 옆에 흐린글자로 표시하는거 잊지말고. 이름이 있는곳은 흐린글자로
    // 표시임」 · 「브러시도구의 브러시그룹/브러시 … 지우개도구의
    // 브러시그룹/브러시」.
    group('a key stands after the name it is the key of', () {
      const sampled = BrushPresetId('preset-sampled');
      const brush = CanvasTool.brush;
      const eraser = CanvasTool.eraser;
      EditorShortcutBindings keysWith(Map<String, LogicalKeyboardKey> keys) {
        final bindings = EditorShortcutBindings()
          ..setBrushActions(brushActionsOf(groups, presets()));
        addTearDown(bindings.dispose);
        for (final MapEntry(key: action, value: key) in keys.entries) {
          bindings.setActivators(action, [SingleActivator(key)]);
        }
        return bindings;
      }

      Finder keyIn(Finder place, String key) =>
          find.descendant(of: place, matching: find.text(key));

      testWidgets('a group\'s after its tab\'s name and a brush\'s after its '
          'row\'s — dim, and the size of that name', (tester) async {
        final keys = keysWith({
          brushGroupActionId(brush, _paint): LogicalKeyboardKey.keyK,
          brushPresetActionId(brush, sampled):
              LogicalKeyboardKey.keyJ,
        });
        await hosted(tester, 'preset-sampled', keys: keys);

        final onTab = tester.widget<Text>(keyIn(_tab('paint'), 'K'));
        expect(onTab.style?.color, AppColors.shortcutKeys);
        expect(
          onTab.style?.fontSize,
          tester.widget<Text>(keyIn(_tab('paint'), 'Paint')).style?.fontSize,
        );
        final onRow = tester.widget<Text>(keyIn(_row('preset-sampled'), 'J'));
        expect(onRow.style?.color, AppColors.shortcutKeys);
        expect(onRow.style?.fontSize, BrushNameLabel.fontSize);
        // After the name: further along the row.
        expect(
          tester.getTopLeft(keyIn(_tab('paint'), 'K')).dx,
          greaterThan(tester.getTopRight(keyIn(_tab('paint'), 'Paint')).dx),
        );
        expect(
          tester.getTopLeft(keyIn(_row('preset-sampled'), 'J')).dx,
          greaterThan(
            tester.getTopLeft(keyIn(_row('preset-sampled'), 'Sampled')).dx,
          ),
        );
        // A name with no key wears none.
        expect(keyIn(_tab('ink'), 'K'), findsNothing);
        expect(keyIn(_row('preset-marker'), 'J'), findsNothing);

        // Re-recorded: the key shown is the key in force.
        keys.setActivators(brushGroupActionId(brush, _paint), const [
          SingleActivator(LogicalKeyboardKey.keyM),
        ]);
        await tester.pump();
        expect(keyIn(_tab('paint'), 'M'), findsOneWidget);
        expect(keyIn(_tab('paint'), 'K'), findsNothing);
      });

      testWidgets('🚨the ERASER\'s library wears the eraser\'s keys, not the '
          'brush tool\'s', (tester) async {
        final keys = keysWith({
          brushGroupActionId(brush, _paint): LogicalKeyboardKey.keyK,
          brushPresetActionId(brush, sampled):
              LogicalKeyboardKey.keyJ,
          brushGroupActionId(eraser, _ink): LogicalKeyboardKey.keyL,
        });
        await hosted(
          tester,
          'preset-sampled',
          keys: keys,
          tool: eraser,
        );

        expect(keyIn(_tab('paint'), 'K'), findsNothing);
        expect(keyIn(_row('preset-sampled'), 'J'), findsNothing);
        expect(keyIn(_tab('ink'), 'L'), findsOneWidget);
      });

      testWidgets('where no name shows, no key does', (tester) async {
        final keys = keysWith({
          brushGroupActionId(brush, _paint): LogicalKeyboardKey.keyK,
          brushPresetActionId(brush, sampled):
              LogicalKeyboardKey.keyJ,
        });
        await hosted(
          tester,
          'preset-sampled',
          keys: keys,
          view: const BrushPresetViewOptions(
            showName: false,
            railShowName: false,
          ),
        );

        expect(_tab('paint'), findsOneWidget, reason: '⛔premise');
        expect(find.text('Paint'), findsNothing, reason: '⛔premise');
        expect(find.text('K'), findsNothing);
        expect(find.text('J'), findsNothing);
      });

      testWidgets('a long chord gives its own tail — the row does not '
          'overflow, and the name keeps most of it', (tester) async {
        final bindings = keysWith(const {});
        const chord = SingleActivator(
          LogicalKeyboardKey.f12,
          control: true,
          alt: true,
          shift: true,
        );
        bindings
          ..setActivators(brushGroupActionId(brush, _paint), const [
            chord,
          ])
          ..setActivators(brushPresetActionId(brush, sampled), const [
            chord,
          ]);
        await hosted(tester, 'preset-sampled', keys: bindings);

        expect(tester.takeException(), isNull);
        final tab = tester.getSize(_tab('paint'));
        final name = tester.getSize(keyIn(_tab('paint'), 'Paint'));
        expect(name.width, greaterThan(tab.width / 3));
      });
    });
  });

  testWidgets('no root tab when every brush is filed', (tester) async {
    await _pumpPanel(
      tester,
      groups: const [BrushGroup(id: _ink, name: 'Ink')],
      presets: [_calligraphy().copyWith(groupId: _ink)],
    );

    expect(_tab('ink'), findsOneWidget);
    expect(_tab('root'), findsNothing);
  });

  testWidgets('the group menu renames the group', (tester) async {
    final renames = <(BrushGroupId, String)>[];
    await _pumpPanel(
      tester,
      groups: const [BrushGroup(id: _ink, name: 'Ink')],
      presets: [_calligraphy().copyWith(groupId: _ink)],
      onGroupEdited: (id, name, _) => renames.add((id, name)),
    );

    // 유저, R4 #10: the OPEN group's verbs live in the panel's own menu.
    await _openGroupMenu(tester, 'Rename group');

    final field = find.byKey(
      const ValueKey<String>('brush-preset-group-rename-text-field'),
    );
    expect(tester.widget<TextField>(field).controller!.text, 'Ink');
    await tester.enterText(field, 'Inking');
    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-group-rename-ok-button')),
    );
    await tester.pumpAndSettle();

    expect(renames.single, (_ink, 'Inking'));
  });

  testWidgets('deleting a group confirms and names the member count', (
    tester,
  ) async {
    final deleted = <BrushGroupId>[];
    await _pumpPanel(
      tester,
      groups: const [BrushGroup(id: _ink, name: 'Ink')],
      presets: [
        _calligraphy().copyWith(groupId: _ink),
        _marker().copyWith(groupId: _ink),
      ],
      onGroupDeleted: deleted.add,
    );

    await _openGroupMenu(tester, 'Delete group');

    // The count is what makes this safe to click: it says what goes away.
    expect(
      find.text('Delete "Ink" and the 2 brushes inside it?'),
      findsOneWidget,
    );
    expect(deleted, isEmpty);

    await tester.tap(
      find.byKey(
        const ValueKey<String>('brush-preset-group-delete-cancel-button'),
      ),
    );
    await tester.pumpAndSettle();
    expect(deleted, isEmpty);

    await _openGroupMenu(tester, 'Delete group');
    await tester.tap(
      find.byKey(
        const ValueKey<String>('brush-preset-group-delete-confirm-button'),
      ),
    );
    await tester.pumpAndSettle();

    expect(deleted.single, _ink);
  });

  testWidgets('an empty group deletes without a member count', (tester) async {
    final deleted = <BrushGroupId>[];
    await _pumpPanel(
      tester,
      groups: const [BrushGroup(id: _ink, name: 'Ink')],
      presets: const [],
      onGroupDeleted: deleted.add,
    );

    await _openGroupMenu(tester, 'Delete group');

    expect(find.text('Delete the empty group "Ink"?'), findsOneWidget);
  });

  // 🔎brush-tip-delete-question-speaks-english (10-19): the question was
  // written in English beside the string tables, its plural too.
  testWidgets('the group question speaks the program language', (
    tester,
  ) async {
    final before = AppText.settings.value;
    addTearDown(() => AppText.settings.value = before);
    AppText.settings.value = const AppLanguageSettings(
      programLanguage: AppLanguage.ko,
    );
    await _pumpPanel(
      tester,
      groups: const [BrushGroup(id: _ink, name: 'Ink')],
      presets: [_calligraphy().copyWith(groupId: _ink)],
      onGroupDeleted: (_) {},
    );

    await _openGroupMenu(tester, AppText.strings.brDeleteGroup);

    expect(
      find.text(AppText.strings.brDeleteGroupBody('Ink', 1)),
      findsOneWidget,
    );
  });

  testWidgets('the ROOT section has no group verbs — it is not a group', (
    tester,
  ) async {
    // "Default" is not an entity: it cannot be renamed or deleted. That used
    // to be said by withholding the tab's ⋯; it is said by the panel menu's
    // two entries standing DOWN while root is the open tab.
    await _pumpPanel(
      tester,
      groups: const [BrushGroup(id: _ink, name: 'Ink')],
      presets: [
        _calligraphy().copyWith(groupId: _ink),
        _marker(),
      ],
      onGroupEdited: (_, _, _) {},
      onGroupDeleted: (_) {},
    );

    expect(_tab('root'), findsOneWidget);
    await tester.tap(_tab('root'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-settings')),
    );
    await tester.pumpAndSettle();
    for (final key in const [
      'brush-preset-menu-rename-group',
      'brush-preset-menu-delete-group',
    ]) {
      expect(
        tester
            .widget<PopupMenuItem<Object?>>(find.byKey(ValueKey<String>(key)))
            .enabled,
        isFalse,
        reason: '$key must stand down on the root section',
      );
    }
    // And they come back the moment a real group is open. (Escape, not a
    // tap on the disabled entry — a disabled entry swallows the tap and
    // leaves the menu standing over everything behind it.)
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(_tab('ink'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-settings')),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<PopupMenuItem<Object?>>(
            find.byKey(
              const ValueKey<String>('brush-preset-menu-rename-group'),
            ),
          )
          .enabled,
      isTrue,
    );
  });

  testWidgets('the options menu creates a group', (tester) async {
    final created = <String>[];
    await _pumpPanel(tester, presets: [_marker()], onGroupCreated: created.add);

    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-settings')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('New group'));
    await tester.pumpAndSettle();

    final field = find.byKey(
      const ValueKey<String>('brush-preset-group-new-text-field'),
    );
    expect(tester.widget<TextField>(field).controller!.text, 'New Group');
    await tester.enterText(field, 'Sketch');
    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-group-new-ok-button')),
    );
    await tester.pumpAndSettle();

    expect(created.single, 'Sketch');
  });

  testWidgets('the library reset is out on the built-ins and lit off them, '
      'asked as the menu opens (F-583, I-176)', (tester) async {
    var builtIns = true;
    await _pumpPanel(
      tester,
      presets: [_marker()],
      onLibraryReset: () {},
      canResetLibrary: () => !builtIns,
    );
    final row = find.byKey(const ValueKey<String>('brush-preset-menu-reset'));
    Future<({bool live, Color? ink})> asked() async {
      await tester.tap(
        find.byKey(const ValueKey<String>('brush-preset-settings')),
      );
      await tester.pumpAndSettle();
      final answer = (
        live: tester.widget<PopupMenuItem<Object?>>(row).enabled,
        ink: tester
            .widget<Text>(
              find.descendant(
                of: row,
                matching: find.text('Reset brush library'),
              ),
            )
            .style
            ?.color,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      return answer;
    }

    final atBuiltIns = await asked();
    expect(atBuiltIns.live, isFalse);
    expect(atBuiltIns.ink, isNot(AppColors.accent));

    builtIns = false;
    final offThem = await asked();
    expect(offThem.live, isTrue);
    expect(offThem.ink, AppColors.accent);
  });

  testWidgets('resetting the library confirms first', (tester) async {
    var resets = 0;
    await _pumpPanel(
      tester,
      presets: [_marker()],
      onLibraryReset: () => resets += 1,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-settings')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset brush library'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('brush-preset-reset-dialog')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-reset-cancel-button')),
    );
    await tester.pumpAndSettle();
    expect(resets, 0);

    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-settings')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset brush library'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-reset-confirm-button')),
    );
    await tester.pumpAndSettle();
    expect(resets, 1);
  });

  testWidgets('options menu renames the selected preset', (tester) async {
    final renames = <(BrushPresetId, String)>[];
    await _pumpPanel(
      tester,
      presets: [_calligraphy(), _marker()],
      selectedPresetId: const BrushPresetId('preset-marker'),
      onPresetRenamed: (id, name) => renames.add((id, name)),
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-settings')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename selected brush'));
    await tester.pumpAndSettle();

    final field = find.byKey(
      const ValueKey<String>('brush-preset-rename-text-field'),
    );
    expect(tester.widget<TextField>(field).controller!.text, 'Marker');

    // An empty name keeps the dialog open with an error.
    await tester.enterText(field, '   ');
    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-rename-ok-button')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('brush-preset-rename-dialog')),
      findsOneWidget,
    );
    expect(renames, isEmpty);

    await tester.enterText(field, 'Wet wash');
    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-rename-ok-button')),
    );
    await tester.pumpAndSettle();

    expect(renames.single, (const BrushPresetId('preset-marker'), 'Wet wash'));
    expect(
      find.byKey(const ValueKey<String>('brush-preset-rename-dialog')),
      findsNothing,
    );
  });

  testWidgets('rename is disabled without a selection', (tester) async {
    await _pumpPanel(tester, presets: [_marker()], onPresetRenamed: (_, _) {});

    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-settings')),
    );
    await tester.pumpAndSettle();

    final item = tester.widget<PopupMenuItem<Object?>>(
      find.byKey(const ValueKey<String>('brush-preset-menu-rename')),
    );
    expect(item.enabled, isFalse);
  });

  testWidgets('dragging a row reorders the library', (tester) async {
    final reordered = <List<BrushPreset>>[];
    final calligraphy = _calligraphy();
    final marker = _marker();
    final sampled = _sampled();
    await _pumpPanel(
      tester,
      presets: [calligraphy, marker, sampled],
      onPresetsReordered: reordered.add,
    );

    // Drag the first row down past the second (rows are 36px tall).
    await tester.drag(
      find.byKey(
        const ValueKey<String>('brush-preset-entry-preset-calligraphy'),
      ),
      const Offset(0, 44),
    );
    await tester.pumpAndSettle();

    expect(reordered, isNotEmpty);
    expect(reordered.last.map((preset) => preset.id.value), [
      'preset-marker',
      'preset-calligraphy',
      'preset-sampled',
    ]);
  });

  testWidgets('a row drag stays inside its own group', (tester) async {
    // One tab shows one group, so a row can only move within it — crossing
    // groups is what dragging onto a tab is for.
    final reordered = <List<BrushPreset>>[];
    await _pumpPanel(
      tester,
      groups: const [
        BrushGroup(id: _ink, name: 'Ink'),
        BrushGroup(id: _paint, name: 'Paint'),
      ],
      presets: [
        _calligraphy().copyWith(groupId: _ink),
        _marker().copyWith(groupId: _ink),
        _sampled().copyWith(groupId: _paint),
      ],
      onPresetsReordered: reordered.add,
    );

    await tester.drag(
      find.byKey(
        const ValueKey<String>('brush-preset-entry-preset-calligraphy'),
      ),
      const Offset(0, 44),
    );
    await tester.pumpAndSettle();

    expect(reordered, isNotEmpty);
    final moved = reordered.last.firstWhere(
      (preset) => preset.id == const BrushPresetId('preset-calligraphy'),
    );
    expect(moved.groupId, _ink);
    // Inside Ink the order flipped; Paint's brush never moved.
    expect(
      reordered.last.map((preset) => preset.id.value),
      containsAllInOrder(['preset-marker', 'preset-calligraphy']),
    );
  });

  testWidgets('dragging a tab reorders the groups', (tester) async {
    final reordered = <List<BrushGroup>>[];
    await _pumpPanel(
      tester,
      groups: const [
        BrushGroup(id: _ink, name: 'Ink'),
        BrushGroup(id: _paint, name: 'Paint'),
      ],
      presets: [
        _calligraphy().copyWith(groupId: _ink),
        _sampled().copyWith(groupId: _paint),
      ],
      onGroupsReordered: reordered.add,
    );

    // ⛔MEASURE the tab, do not restate its height. This line used to say
    // "Tabs are 26px" and drag -32; the tab is 17 now (유저
    // `brush-group-tab-shape-Q1` 답 1) and the number went stale silently —
    // the drag simply stopped reordering anything.
    final pitch =
        tester
            .getCenter(
              find.byKey(const ValueKey<String>('brush-preset-tab-entry-paint')),
            )
            .dy -
        tester
            .getCenter(
              find.byKey(const ValueKey<String>('brush-preset-tab-entry-ink')),
            )
            .dy;
    // ⚠️AND ADD THE SLOP. `tester.drag` moves in one step, so the first
    // `kTouchSlop` of it is spent recognising the gesture and never reaches
    // the list. The old `-32` cleared it only because the tabs were 26: it
    // left 14, just over half a tab. At 17 the same 32 would leave 14 again
    // — but half a tab is now 8.5, and the number that mattered was never
    // written down anywhere.
    await tester.drag(
      find.byKey(const ValueKey<String>('brush-preset-tab-entry-paint')),
      Offset(0, -(pitch + kTouchSlop + 4)),
    );
    await tester.pumpAndSettle();

    expect(reordered, isNotEmpty);
    expect(reordered.last.map((group) => group.id.value), ['paint', 'ink']);
    // Members follow their group by reference — the preset list is not
    // touched at all.
    expect(_tab('paint'), findsOneWidget);
  });

  testWidgets('F-250: a tapped tab is told to the workspace — the open one '
      'too', (tester) async {
    // Whether the hand already holds a brush of the tab is the workspace's
    // question (`openGroup`); the panel only reports the tap.
    final opened = <BrushGroupId?>[];
    await _pumpPanel(
      tester,
      groups: const [
        BrushGroup(id: _ink, name: 'Ink'),
        BrushGroup(id: _paint, name: 'Paint'),
      ],
      presets: [
        _calligraphy().copyWith(groupId: _ink),
        _sampled().copyWith(groupId: _paint),
      ],
      onGroupOpened: opened.add,
    );

    await tester.tap(_tab('paint'));
    await tester.pumpAndSettle();
    await tester.tap(_tab('paint'));
    await tester.pumpAndSettle();

    expect(opened, [_paint, _paint]);
  });

  testWidgets('holding a dragged brush over a tab opens that tab', (
    tester,
  ) async {
    final opened = <BrushGroupId?>[];
    // The move-between-groups gesture. A tab that only accepted a DROP
    // would lose the ordering; opening it lets the brush be placed.
    await _pumpPanel(
      tester,
      groups: const [
        BrushGroup(id: _ink, name: 'Ink'),
        BrushGroup(id: _paint, name: 'Paint'),
      ],
      presets: [
        _calligraphy().copyWith(groupId: _ink),
        _marker().copyWith(groupId: _ink),
        _sampled().copyWith(groupId: _paint),
      ],
      onPresetsReordered: (_) {},
      onGroupsReordered: (_) {},
      onGroupOpened: opened.add,
    );
    expect(_row('preset-calligraphy'), findsOneWidget);
    expect(_row('preset-sampled'), findsNothing);

    final gesture = await tester.startGesture(
      tester.getCenter(
        find.byKey(
          const ValueKey<String>('brush-preset-entry-preset-calligraphy'),
        ),
      ),
    );
    // Nudge past the touch slop so the reorder engages, then hover the
    // other tab and wait out the spring delay.
    await gesture.moveBy(const Offset(0, 30));
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveTo(tester.getCenter(_tab('paint')));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(_row('preset-sampled'), findsOneWidget);
    expect(
      opened,
      isEmpty,
      reason: 'F-250: a drag opens the tab to drop into — it picks no '
          'brush; only a tapped tab does',
    );

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a brush merely passing over the rail changes nothing', (
    tester,
  ) async {
    // Crossing the rail on the way somewhere must not flip through every
    // tab it touches, so the switch waits.
    await _pumpPanel(
      tester,
      groups: const [
        BrushGroup(id: _ink, name: 'Ink'),
        BrushGroup(id: _paint, name: 'Paint'),
      ],
      presets: [
        _calligraphy().copyWith(groupId: _ink),
        _sampled().copyWith(groupId: _paint),
      ],
      onPresetsReordered: (_) {},
      onGroupsReordered: (_) {},
    );

    final gesture = await tester.startGesture(
      tester.getCenter(
        find.byKey(
          const ValueKey<String>('brush-preset-entry-preset-calligraphy'),
        ),
      ),
    );
    await gesture.moveBy(const Offset(0, 12));
    await tester.pump();
    await gesture.moveTo(tester.getCenter(_tab('paint')));
    await tester.pump(const Duration(milliseconds: 80));
    await gesture.moveBy(const Offset(120, 0));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(_row('preset-calligraphy'), findsOneWidget);
    expect(_row('preset-sampled'), findsNothing);

    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('the root tab never starts a drag', (tester) async {
    final reordered = <List<BrushGroup>>[];
    await _pumpPanel(
      tester,
      groups: const [BrushGroup(id: _ink, name: 'Ink')],
      presets: [
        _calligraphy().copyWith(groupId: _ink),
        _marker(),
      ],
      onGroupsReordered: reordered.add,
    );

    await tester.drag(
      find.byKey(const ValueKey<String>('brush-preset-tab-entry-root')),
      const Offset(0, -60),
    );
    await tester.pumpAndSettle();

    expect(reordered, isEmpty);
  });

  testWidgets('no rail at all when there are no groups', (tester) async {
    await _pumpPanel(tester, presets: [_calligraphy(), _marker()]);

    expect(_tab('root'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('brush-preset-tab-rail')),
      findsNothing,
    );
    expect(find.byType(BrushStrokePreview), findsNWidgets(2));
  });

  testWidgets('the last visible element cannot be hidden', (tester) async {
    Future<void> toggle(String keyValue) async {
      await tester.tap(
        find.byKey(const ValueKey<String>('brush-preset-settings')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey<String>(keyValue)),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
    }

    await _pumpPanel(tester, presets: [_marker()]);
    await toggle('brush-preset-view-icon-toggle');
    await toggle('brush-preset-view-name-toggle');

    // Only the stroke preview is left; its toggle must be disabled.
    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-settings')),
    );
    await tester.pumpAndSettle();
    // R6 #4: the toggles are shared flyout rows now, not
    // `CheckedPopupMenuItem`s — same key, same `enabled`, and the check
    // moved from the left gutter to the right like every other flyout's.
    final strokeToggle = tester.widget<PopupMenuItem<Object?>>(
      find.byKey(const ValueKey<String>('brush-preset-view-stroke-toggle')),
    );
    expect(strokeToggle.enabled, isFalse);

    await tester.tap(
      find.byKey(const ValueKey<String>('brush-preset-view-stroke-toggle')),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(find.byType(BrushStrokePreview), findsOneWidget);
  });

  /// 🚨★★★**F-82 — 이름은 제 칸을 갖는다.** 유저 2026-09-16: 「이것도
  /// 아닌거같음. 그냥 **이름 공간 따로 할당**해서 두는게 좋아보임. 팁 프리뷰는
  /// 왼쪽영역의 중앙정렬로 지금처럼 두는데, **오른쪽영역을 위에 스트로크
  /// 프리뷰**(크기는 지금과같음), **아래를 브러시 이름**으로 위아래 영역 나눠서
  /// 두도록. 브러시 이름 … 글자크기는 지금보다 **더 작아도될듯**. 이렇게 하고
  /// **글자 뒤에 바탕넣은건 삭제**」.
  ///
  /// ↩️**뒤집힌 것 둘**, 그래서 여기 적어 둔다 — 안 적으면 다음에 읽는 쪽이 더
  /// 오래된 답을 고른다. ①H38(2026-09-11)의 「텍스트 위치도 중앙아래가 아니라
  /// **완전중앙**」은 이름이 **스트로크 위에 있을 때**의 자리였다. 이제 위에
  /// 있지 않다. ②F-82 앞 라운드(09-11 19:28)가 되살린 **판(78% 알파 배경)**은
  /// 「스트로크 위에서 안 읽힌다」의 답이었고, 칸을 나눈 지금은 읽을 것을 가릴
  /// 스트로크가 없다 — 유저가 바로 그 판을 지우라고 했다.
  ///
  /// ⛔살아남은 법: **한 이름 UI**(「스트로크 프리뷰 없앨때의 이름이랑 있을떄의
  /// 이름이랑 텍스트 ui가 다르지않도록 통일」) — 판만 빠지고 통일은 그대로다.
  testWidgets('🚨F-82: the name has a band of its own UNDER the stroke, and '
      'the tip sits centred beside them', (tester) async {
    await _pumpPanel(tester, presets: [_calligraphy()]);

    expect(
      find.descendant(
        of: find.byType(BrushStrokePreview),
        matching: find.byType(BrushNameLabel),
      ),
      findsNothing,
      reason:
          '「이름 공간 따로 할당」 — a name laid OVER the stroke is the thing '
          'being replaced, not a different spelling of it',
    );

    final stroke = tester.getRect(find.byType(BrushStrokePreview));
    // The line the name is written on, its clear ends with it.
    final name = tester.getRect(
      find.ancestor(
        of: find.byType(BrushNameLabel),
        matching: find.byType(NameLine),
      ),
    );
    expect(
      name.top,
      greaterThanOrEqualTo(stroke.bottom),
      reason: '「위에 스트로크 프리뷰, 아래를 브러시 이름」',
    );
    expect(
      name.left,
      closeTo(stroke.left, 0.01),
      reason: 'the two share the RIGHT AREA — one column, split top/bottom',
    );

    final tip = tester.getRect(find.byType(BrushTipPreview));
    expect(
      tip.right,
      lessThanOrEqualTo(stroke.left),
      reason: '「팁 프리뷰는 왼쪽영역」',
    );
    final row = tester.getRect(
      find.byKey(
        ValueKey<String>('brush-preset-chip-${_calligraphy().id.value}'),
      ),
    );
    expect(
      tip.center.dy,
      closeTo(row.center.dy, 0.51),
      reason: '「왼쪽영역의 중앙정렬로 지금처럼」 — the tip stays centred as the '
          'row grows a band under the stroke',
    );
  });

  testWidgets('🚨F-82: the stroke keeps the size it had, and the row grows '
      'by the band instead', (tester) async {
    await _pumpPanel(tester, presets: [_calligraphy()]);

    expect(
      tester.getRect(find.byType(BrushStrokePreview)).height,
      brushPresetStrokeBandHeight,
      reason:
          '유저: 「스트로크 프리뷰(크기는 지금과같음)」 — 28 은 이 라운드 전에 '
          '이 샘플이 재던 값이다(할당 34 − 셀 간격 1 − 안쪽 여백 2, 위아래)',
    );
    expect(
      tester
          .getRect(
            find.byKey(
              ValueKey<String>('brush-preset-entry-${_calligraphy().id.value}'),
            ),
          )
          .height,
      brushPresetRowHeightFor(showName: true, showStrokePreview: true),
      reason:
          '⛔그리는 높이와 드롭 슬롯이 **같은 한 수**를 읽는다 — 둘이 갈리면 '
          '드래그가 화면에 없는 틈을 겨눈다',
    );
    expect(
      brushPresetRowHeightFor(showName: false, showStrokePreview: true),
      brushPresetRowHeight,
      reason:
          '⛔이름을 끈 행은 **한 픽셀도 안 바뀐다** — 띠를 더한 것이지 행을 '
          '새로 잰 것이 아니다',
    );
  });

  testWidgets('🚨F-82: nothing is painted behind the name any more', (
    tester,
  ) async {
    await _pumpPanel(tester, presets: [_calligraphy()]);

    expect(
      find.descendant(
        of: find.byType(BrushNameLabel),
        matching: find.byType(DecoratedBox),
      ),
      findsNothing,
      reason: '유저: 「글자 뒤에 바탕넣은건 삭제」',
    );
  });

  testWidgets('🚨F-82: the name is smaller, and ONE ui in both views', (
    tester,
  ) async {
    Future<void> toggle(String keyValue) async {
      await tester.tap(
        find.byKey(const ValueKey<String>('brush-preset-settings')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey<String>(keyValue)));
      await tester.pumpAndSettle();
    }

    await _pumpPanel(
      tester,
      presets: [_calligraphy(), _marker()],
      selectedPresetId: _marker().id,
    );
    final scheme = Theme.of(
      tester.element(find.byType(BrushPresetPanel)),
    ).colorScheme;
    TextStyle? styleOf(String name) => tester
        .widget<Text>(
          find.descendant(
            of: find.ancestor(
              of: find.text(name),
              matching: find.byType(BrushNameLabel),
            ),
            matching: find.text(name),
          ),
        )
        .style;

    final withStroke = styleOf('Marker');
    expect(
      withStroke?.fontSize,
      lessThan(12),
      reason: '유저: 「글자크기는 지금보다 더 작아도될듯」 — 12 was the size',
    );
    expect(withStroke?.color, scheme.onSurface, reason: 'the selected row');
    expect(styleOf('Calligraphy')?.color, scheme.onSurfaceVariant);
    expect(
      withStroke?.foreground,
      isNull,
      reason: '「고정색」 — one ink, not runs that follow the stroke',
    );

    await toggle('brush-preset-view-stroke-toggle');
    expect(find.byType(BrushStrokePreview), findsNothing);
    expect(
      find.byType(BrushNameLabel),
      findsNWidgets(2),
      reason: 'the same label writes the row with no preview',
    );
    expect(
      styleOf('Marker'),
      withStroke,
      reason: '「텍스트 ui가 다른데 다르지않도록 통일」 — 살아남은 법',
    );
  });

  testWidgets('🚨H40: a pick paints the two cells whose selection flipped and '
      'no other — every cell is its own boundary', (tester) async {
    final presets = [_calligraphy(), _marker(), _sampled()];
    await _pumpPanel(
      tester,
      presets: presets,
      selectedPresetId: _marker().id,
    );
    await tester.pumpAndSettle();

    RenderObject cellOf(BrushPreset preset) => tester.renderObject(
      find.byKey(ValueKey<String>('brush-preset-entry-${preset.id.value}')),
    );
    final cells = {for (final preset in presets) preset.id: cellOf(preset)};
    // Which cell a painted render object sits INSIDE — the cell's own box
    // is the grid's, and is not counted.
    BrushPresetId? cellHolding(RenderObject painted) {
      for (var node = painted.parent; node != null; node = node.parent) {
        for (final entry in cells.entries) {
          if (identical(node, entry.value)) {
            return entry.key;
          }
        }
      }
      return null;
    }

    final touched = <BrushPresetId>{};
    debugProfilePaintsEnabled = true;
    debugOnProfilePaint = (painted) {
      final cell = cellHolding(painted);
      if (cell != null) {
        touched.add(cell);
      }
    };
    try {
      await _pumpPanel(
        tester,
        presets: presets,
        selectedPresetId: _calligraphy().id,
      );
    } finally {
      debugProfilePaintsEnabled = false;
      debugOnProfilePaint = null;
    }

    expect(
      touched,
      {_calligraphy().id, _marker().id},
      reason: 'the selection moved between those two; the sampled cell shows '
          'what it showed and is not painted again',
    );
  });
}
