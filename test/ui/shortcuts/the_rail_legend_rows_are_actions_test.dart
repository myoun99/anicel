// 🗣️I-40 (유저 2026-09-18): 「버튼 전수감사해서 숏컷리스트에 등록 … 뭐든 모든
// 버튼」; asked how far (I-40-Q1, 10-08): the editing screen's command
// buttons and menu rows.
//
// THE RAIL LEGEND'S ROWS ARE ACTIONS, AND A KEY PRESSES THE ROW — the row the
// header of the panel being worked in opens, counted on that panel's own
// rows: every row the legend's columns can show names an action, every such
// action has its row, and a key recorded for one does what the row does,
// only where the row is shown.
import '../../helpers/screens_left_of_the_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/main.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_shelf.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_layer_controls_header.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart'
    show PanelFlyoutItem, flyoutRowsOf;
import 'package:anicel/src/ui/timeline/timeline_legend_menus.dart';
import 'package:anicel/src/ui/timeline/xsheet_timeline_grid.dart';

import '../../helpers/app_icon_button_probe.dart';

const k = LogicalKeyboardKey.keyK;

/// Every verb a legend can be handed, none doing anything.
LayerLegendCallbacks everyVerb() => LayerLegendCallbacks(
  onShowAllLayers: () {},
  onHideAllLayers: () {},
  onToggleVisibilitySolo: () {},
  onSheetAllOn: () {},
  onSheetAllOff: () {},
  onClearMarkFilter: () {},
  onClearTakeFilter: () {},
  onClearAllClips: () {},
  onClearAllMattes: () {},
  onBypassAllFx: () {},
  onEnableAllFx: () {},
  onToggleMarkFilter: (_) {},
  onToggleTakeFilter: (_) {},
  onToggleKindFilter: (_) {},
  onToggleSheetOnlyFilter: () {},
  onToggleFxOnlyFilter: () {},
  onToggleClippedOnlyFilter: () {},
  onToggleMattedOnlyFilter: () {},
  onPreviewLayersOpacity: (_, _) {},
  onCommitLayersOpacity: (_, _) {},
  onToggleOnionSkinForDisplayed: () {},
  onRevealOnionSkinPanel: () {},
  onSetBlendModeForDisplayed: (_, _) {},
);

/// The legend at its fullest: every column wired, every label and every kind
/// on the rows.
TimelineLegendMenus fullest() => TimelineLegendMenus(
  legend: everyVerb(),
  sections: TimelineSectionSwitches(
    onToggleShow: (_) {},
    onTogglePin: (_) {},
    onToggleConteWords: () {},
  ),
  marksInUse: () => {
    ...everyLayerMark(),
    for (final take in LayerMark.takeChoices) LayerMark.none.withTake(take),
  },
  kinds: LayerKind.known.toSet(),
  displayedLayerIds: () => const {},
);

Future<void> pumpApp(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(1700, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(const AnicelApp());
  await tester.pumpAndSettle();
}

EditorSessionManager sessionOf(WidgetTester tester) =>
    tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;

EditorShortcutBindings keys(WidgetTester tester) => EditorShortcutScope.peek(
  tester.element(find.byType(EditorWorkspace)),
)!;

/// The action [pressKeyOf] last recorded [k] for.
String? _held;

/// Records [k] for [actionId] — alone — and presses it.
Future<void> pressKeyOf(WidgetTester tester, String actionId) async {
  if (_held case final before? when before != actionId) {
    keys(tester).resetAction(before);
  }
  _held = actionId;
  keys(tester).setActivators(actionId, const [SingleActivator(k)]);
  await tester.pump();
  await tester.sendKeyEvent(k);
  await tester.pumpAndSettle();
}

Future<void> workIn(WidgetTester tester, WorkingPanel panel) async {
  await tester.tap(
    find.byKey(
      ValueKey<String>(switch (panel) {
        WorkingPanel.timeline => 'timeline-mode-timeline-button',
        WorkingPanel.storyboard => 'timeline-mode-storyboard-button',
      }),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  setUp(() => _held = null);

  group('the registry', () {
    // 🗣️the-shortcut-window-reads-like-the-pros (유저 2026-12-13): 「색솔로
    // 테이크솔로 종류솔로 표시중 전레이어 이거 그냥 싹 다 삭제. 필요없음」 —
    // the rows of a colour's, a take's and a kind's solo, and of the blend
    // column's sweep.
    bool declined(PanelFlyoutItem row) => const [
      'legend-filter-mark-',
      'legend-filter-take-',
      'legend-filter-kind-',
      'legend-blend-',
    ].any(row.keyValue.startsWith);

    test('🚨every row the legend can open names one action of the registry '
        '— but a solo\'s of a colour, a take or a kind and the blend sweep\'s, '
        'which name none — and every action of the legend has its row', () {
      final registry = {
        for (final definition in editorActionDefinitions) definition.id,
      };
      final rows = fullest().rows();
      expect(rows, hasLength(greaterThan(40)), reason: '⛔premise: the rows');
      expect(
        rows.where(declined).map((row) => row.keyValue.split('-')[1]).toSet(),
        {'filter', 'blend'},
        reason: '⛔premise: the rows that name none are among them',
      );
      for (final row in rows) {
        if (declined(row)) {
          expect(row.shortcuts, isEmpty, reason: row.keyValue);
          continue;
        }
        expect(row.shortcuts, hasLength(1), reason: row.keyValue);
        expect(registry, contains(row.shortcuts.single), reason: row.keyValue);
      }
      // The onion skin's button stands on the header with no row of the
      // legend's (workspace_rail.dart).
      expect(
        {
          for (final definition in editorActionDefinitions)
            if (definition.shelf == ShortcutShelf.layerHeader &&
                definition.id != EditorActionIds.onionSkinToggle)
              definition.id,
        },
        {
          for (final row in rows)
            if (!declined(row)) row.shortcuts.single,
        },
      );
    });

    // 🗣️the-shortcut-window-reads-like-the-pros-Q4 a (유저 2026-12-13): the
    // active layer's solo and the onion skin stand on the shelf too, where
    // their buttons are — with the keys named for them (I-63: Q · T).
    const keyed = {
      EditorActionIds.layerVisibilitySolo,
      EditorActionIds.onionSkinToggle,
    };

    test('they stand on the layer header\'s own shelf, as menu rows, '
        'and none ships with a key — nobody named one; beside them the '
        'solo\'s and the onion skin\'s buttons, with theirs', () {
      final header = [
        for (final definition in editorActionDefinitions)
          if (definition.shelf == ShortcutShelf.layerHeader) definition,
      ];
      expect(header, isNotEmpty);
      for (final definition in header) {
        if (keyed.contains(definition.id)) {
          expect(
            definition.defaultActivators,
            isNotEmpty,
            reason: definition.id,
          );
          continue;
        }
        expect(definition.menuRow, isTrue, reason: definition.id);
        expect(definition.defaultActivators, isEmpty, reason: definition.id);
      }
      expect(
        [for (final definition in header) definition.id],
        containsAll(keyed),
      );
      expect(
        AppStrings.of(AppLanguage.ko).shortcutShelfName('layerHeader', ''),
        '레이어 머리',
      );
    });

    test('🗣️F-689: the sections stand as the rows do — the camera\'s over '
        'the SE\'s, in the flyout and on the shortcut list', () {
      final sections = [
        for (final row in flyoutRowsOf(fullest().sectionsFlyout()))
          row.keyValue,
      ];
      // Each section's pin over its show (F-689 ②) — and the conte panel's
      // words row last, at the foot as the row is (I-219).
      expect(sections, [
        'legend-section-camera-pin',
        'legend-section-camera',
        'legend-section-se-pin',
        'legend-section-se',
        'legend-section-conte-words',
      ]);
      final ids = [
        for (final definition in editorActionDefinitions) definition.id,
      ];
      final first = ids.indexOf(RailLegendActionIds.pinCamera);
      expect(ids.sublist(first, first + 4), [
        RailLegendActionIds.pinCamera,
        RailLegendActionIds.sectionCamera,
        RailLegendActionIds.pinSe,
        RailLegendActionIds.sectionSe,
      ]);
    });

    test('a row is named by its own words where they say what it does, and '
        'with its column first where they need one', () {
      expect(
        editorActionLabel(RailLegendActionIds.sheetAllOff),
        'All off timesheet',
      );
      expect(
        editorActionLabel(RailLegendActionIds.eyeHideAll),
        'Visibility column: Hide all',
      );
    });

    test('…in the program\'s language', () {
      addTearDown(() => AppText.settings.value = const AppLanguageSettings());
      AppText.settings.value = const AppLanguageSettings(
        programLanguage: AppLanguage.ko,
      );
      expect(
        editorActionLabel(RailLegendActionIds.eyeHideAll),
        '표시 열: 모두 숨기기',
      );
      expect(
        editorActionLabel(RailLegendActionIds.onionOnDisplayed),
        '표시 중인 레이어의 어니언 스킨 켜기/끄기',
      );
    });
  });

  group('a key presses the row the working panel\'s header shows', () {
    testWidgets('on the timeline: the eye column hides every layer, and '
        'shows them again', (tester) async {
      await pumpApp(tester);
      final session = sessionOf(tester);
      List<bool> eyes() => [
        for (final layer in session.activeCutOrNull!.layers)
          if (layer.kind != LayerKind.camera) layer.isVisible,
      ];
      expect(eyes(), everyElement(isTrue), reason: '⛔premise');

      await pressKeyOf(tester, RailLegendActionIds.eyeHideAll);
      expect(eyes(), everyElement(isFalse));

      await pressKeyOf(tester, RailLegendActionIds.eyeShowAll);
      expect(eyes(), everyElement(isTrue));
    });

    // 🗣️F-443 (유저 2026-10-23): 「콘티패널에서도 어니언스킨버튼 둬도 된다고
    // 생각. 이거는 자리차지하고 레전드행에도 버튼있는거 감수」. ↩️The conte
    // rail carried no onion column, and this key answered nothing there.
    testWidgets('on the storyboard its own header answers — the onion as '
        'the timeline\'s, and the eye', (tester) async {
      await pumpApp(tester);
      final session = sessionOf(tester);
      expect(session.onionSkin.displayedLayersOnionSkinEnabled, isFalse);

      await workIn(tester, WorkingPanel.storyboard);
      expect(session.workingPanel, WorkingPanel.storyboard);
      await pressKeyOf(tester, RailLegendActionIds.onionOnDisplayed);
      expect(session.onionSkin.displayedLayersOnionSkinEnabled, isTrue);
      await pressKeyOf(tester, RailLegendActionIds.onionOnDisplayed);
      expect(session.onionSkin.displayedLayersOnionSkinEnabled, isFalse);

      await pressKeyOf(tester, RailLegendActionIds.eyeHideAll);
      expect(
        [
          for (final layer in session.activeCutOrNull!.layers)
            if (layer.kind != LayerKind.camera) layer.isVisible,
        ],
        everyElement(isFalse),
      );
      await pressKeyOf(tester, RailLegendActionIds.eyeShowAll);

      await workIn(tester, WorkingPanel.timeline);
      await pressKeyOf(tester, RailLegendActionIds.onionOnDisplayed);
      expect(
        session.onionSkin.displayedLayersOnionSkinEnabled,
        isTrue,
        reason: '⛔premise: on the timeline the same key does press the row',
      );
    });

    // Card conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file
    // (2026-12-03): the storyboard's header finds the cut stood in by the
    // project's one walk (`cutPositionOnCurrentTimeline`) — its rows are the
    // header's colour solos.
    testWidgets('on the storyboard the header\'s colour solos are the labels '
        'the cut stood in wears', (tester) async {
      await pumpApp(tester);
      final session = sessionOf(tester);
      const layout = LayerMark(process: LayerProcess.layout);
      final row = session.activeCutOrNull!.layers.firstWhere(
        (layer) => layer.kind != LayerKind.camera,
      );
      session.layerMarks.setLayerMark(row.id, layout);
      await tester.pumpAndSettle();

      await workIn(tester, WorkingPanel.storyboard);

      expect(
        [
          for (final legendRow in session.railLegends.rowsOf(
            WorkingPanel.storyboard,
          ))
            legendRow.keyValue,
        ],
        contains('legend-filter-mark-${layout.keySlug}'),
      );
    });

    // 🗣️F-408 ② (유저 2026-10-19): 「다른 레전드 행도 점검하면서 법 통일」.
    // ↩️Stood up as the x-sheet the corner opened no menu, so a key had no
    // row to press there.
    testWidgets('stood up as the x-sheet, the corner opens the rail\'s rows '
        '— its kind column lists them, a key presses them — and laid down '
        'again they are the rail\'s', (tester) async {
      await pumpApp(tester);
      final session = sessionOf(tester);
      final turn = find.byKey(
        const ValueKey<String>('timeline-orientation-toggle-button'),
      );
      List<bool> eyes() => [
        for (final layer in session.activeCutOrNull!.layers)
          if (layer.kind != LayerKind.camera) layer.isVisible,
      ];

      await tester.tap(turn);
      await tester.pumpAndSettle();
      expect(
        find.byType(XSheetTimelineGrid),
        findsOneWidget,
        reason: '⛔premise: the sheet stands',
      );
      expect(
        session.railLegends.rowsOf(WorkingPanel.timeline),
        isNotEmpty,
        reason: 'the corner told its rows — and the rail it stood in for '
            'took none of them as it went',
      );
      await pressKeyOf(tester, RailLegendActionIds.eyeHideAll);
      expect(eyes(), everyElement(isFalse));
      await pressKeyOf(tester, RailLegendActionIds.eyeShowAll);
      expect(eyes(), everyElement(isTrue));

      await tester.tap(find.byKey(const ValueKey<String>('legend-kind')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(
          ValueKey<String>('legend-filter-kind-${LayerKind.animation.name}'),
        ),
      );
      await tester.pumpAndSettle();
      expect(session.railView.rowFilter.value.kinds, {LayerKind.animation});

      await tester.tap(turn);
      await tester.pumpAndSettle();
      expect(session.railLegends.rowsOf(WorkingPanel.timeline), isNotEmpty);
    });
  });

  // Found reading the header for this round (10-09): the lane toggle's and
  // the SE mute's tooltips, and the onion row, were English in every
  // language. (The SE mute left the header with F-443.)
  testWidgets('the header\'s direct button and its onion row speak the '
      'program language', (tester) async {
    addTearDown(() => AppText.settings.value = const AppLanguageSettings());
    AppText.settings.value = const AppLanguageSettings(
      programLanguage: AppLanguage.ko,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 900,
            child: TimelineLayerControlsHeader(
              metrics: TimelineGridMetrics.defaults,
              optionalColumns: (onion: true, blend: false),
              legend: everyVerb(),
              onExpandAllLanes: () {},
              onCollapseAllLanes: () {},
            ),
          ),
        ),
      ),
    );
    // The cell is a rail plate (I-57 ①): its face summons the one tooltip
    // window rather than holding a `Tooltip`.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('legend-lanes-toggle')),
        matching: find.tooltipSaying('모든 레이어 펼치기'),
        matchRoot: true,
      ),
      findsOneWidget,
    );
    expect(
      [
        for (final row in tester
            .widget<TimelineLayerControlsHeader>(
              find.byType(TimelineLayerControlsHeader),
            )
            .menus
            .rows())
          if (row.keyValue == 'legend-onion-toggle-displayed') row.label,
      ],
      ['표시 중인 레이어에 어니언 스킨 적용'],
    );
  });
}
