// 🗣️I-228 (유저 2026-12-24): 「공용알약만 버튼으로 묶고, 열면 항상
// 열려있도록. 해당버튼 다시눌러서 닫지않는이상」, and 「버튼눌렀을때 펼친다는건
// 캔버스쪽으로 알약으로서 펼쳐진다는거야. 브러시 바나 스크롤바랑 겹치면 그보다
// 더 바깥쪽(패널쪽)이 되게」.
//
// THE SHARED PILL OPENS OVER THE CANVAS: the frame panels' 「편집」 button
// stands it on the edge of the canvas its panel lies on, the nearest thing to
// that panel, until the same button puts it away.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_accents.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/brush/canvas_floor_insets.dart';
import 'package:anicel/src/ui/canvas/canvas_capsule.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/workspace_layout_store.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/collapsed_row_overlay.dart';
import 'package:anicel/src/ui/timeline/timeline_action_toolbar.dart'
    show SharedCommandPill;
import 'package:anicel/src/ui/timeline_tab_host.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/command_pill.dart';
import 'package:anicel/src/ui/widgets/dock_edge_splitter.dart';

import '../../helpers/project_scratch_folder.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/settings_flyout.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/shared_pill.dart';
import '../../helpers/test_window.dart';
import '../../helpers/timeline_host.dart';
import '../../helpers/until_the_panel_pictures_land.dart';

const _margin = CanvasCapsule.margin;

final _pill = find.byKey(
  const ValueKey<String>('timeline-toolbar-shared-group'),
);
final _button = find.byKey(
  const ValueKey<String>('timeline-shared-pill-button'),
);

final _nameCell = find.byWidgetPredicate(
  (widget) =>
      widget is PillNameCell &&
      widget.keyValue == 'timeline-shared-pill-button',
);

/// The timeline at the bottom and the conte in the right rail, both in front.
final _bothInFront = {
  'layout': {
    'docks': {
      EditorWorkspace.bottomGroupId: {
        'tabs': [EditorWorkspace.timelineTabId],
        'active': EditorWorkspace.timelineTabId,
      },
      EditorWorkspace.railGroupId(right: true, slot: 1): {
        'tabs': [EditorWorkspace.storyboardTabId],
        'active': EditorWorkspace.storyboardTabId,
      },
    },
  },
  'openRails': [EditorWorkspace.railGroupId(right: true, slot: 1)],
};

/// Whether the 「편집」 button wears what is on: its word, and its pill.
({bool word, bool pill}) _lit(WidgetTester tester) => (
  word: tester.widget<PillNameCell>(_nameCell).on,
  pill: tester
      .widget<CommandPill>(
        find.ancestor(of: _nameCell, matching: find.byType(CommandPill)),
      )
      .on,
);

Future<WorkspaceLayoutStore> _storeOf(
  WidgetTester tester, [
  Map<String, Object?>? payload,
]) async {
  final directory = (await tester.runAsync(
    () => Directory.systemTemp.createTemp('shared_pill'),
  ))!;
  deleteAfterSessionEnds(directory);
  final store = WorkspaceLayoutStore(
    filePath: '${directory.path}/workspace_layout.json',
  );
  if (payload != null) {
    await tester.runAsync(() => store.save(payload));
  }
  return store;
}

Future<void> _pumpHome(
  WidgetTester tester, {
  WorkspaceLayoutStore? store,
}) async {
  openTestWindow(tester, const Size(1600, 1000));
  await tester.pumpWidget(
    MaterialApp(theme: buildAppTheme(), home: HomePage(layoutStore: store)),
  );
  await tester.pumpAndSettle();
}

/// The app as a layout file that keeps [payload] opens it, its shared pill
/// open: the frame panels at the bottom but for those [inTheRightRail], which
/// stand open there, each in a group of its own.
Future<void> _openedWith(
  WidgetTester tester,
  Map<String, Object?> payload, {
  List<String> inTheRightRail = const [],
}) async {
  final atTheBottom = [
    for (final tab in const [
      EditorWorkspace.timelineTabId,
      EditorWorkspace.storyboardTabId,
    ])
      if (!inTheRightRail.contains(tab)) tab,
  ];
  final inTheRail = {
    for (final (i, tab) in inTheRightRail.indexed)
      EditorWorkspace.railGroupId(right: true, slot: i + 1): [tab],
  };
  await _pumpHome(
    tester,
    store: await _storeOf(tester, {
      'layout': {
        'docks': {
          for (final MapEntry(:key, value: tabs) in {
            EditorWorkspace.bottomGroupId: atTheBottom,
            ...inTheRail,
          }.entries)
            key: {'tabs': tabs, 'active': tabs.firstOrNull},
        },
      },
      'openRails': [...inTheRail.keys],
      ...payload,
      'sharedPillOpen': true,
    }),
  );
  await settleAsync(tester, () => _pill.evaluate().isNotEmpty);
  await tester.pumpAndSettle();
}

CanvasFloorInsets _floor(WidgetTester tester) =>
    tester.widget<CanvasFloorInsets>(find.byType(CanvasFloorInsets));

/// The canvas as it is seen: the floor less the window's safe area on it and
/// what covers its edges.
Rect _seen(WidgetTester tester) {
  final floor = _floor(tester);
  return (floor.strips + floor.insets).deflateRect(
    tester.getRect(find.byType(CanvasFloorInsets)),
  );
}

/// The strips on a ground of their own, or their pills on the canvas
/// (F-750-Q2): what stands past a panel stands past it either way.
const _grounds = {true: 'beside the strips', false: 'under their pills'};

void _wearGround(WidgetTester tester, {required bool laid}) {
  AppColors.accentSettings.value = AppAccentSettings(stripGround: laid);
  addTearDown(
    () => AppColors.accentSettings.value = const AppAccentSettings(),
  );
}

/// ⛔Premise: the strips lie on the canvas where they have no ground.
void _expectWorn(WidgetTester tester, {required bool laid}) => expect(
  _floor(
    tester,
  ).edgePills.standing.where((pill) => pill.name.startsWith('strip-')),
  laid ? isEmpty : isNotEmpty,
  reason: '⛔premise: the ground',
);

/// Where [name] stands on the floor, as the floor says it.
Rect _seat(WidgetTester tester, String name) => _floor(
  tester,
).edgePills.standing.singleWhere((pill) => pill.name == name).rect;

/// The conte in front has its pictures.
Future<void> _untilTheContesPicturesLand(WidgetTester tester) =>
    untilThePanelPicturesLand(
      tester,
      tester
          .widget<StoryboardTabHost>(find.byType(StoryboardTabHost))
          .thumbnails!,
    );

const _timelines = 'shared-${EditorWorkspace.timelineTabId}';
const _contes = 'shared-${EditorWorkspace.storyboardTabId}';

/// [name]'s pill on the screen.
Finder _drawn(String name) => find.descendant(
  of: find.byKey(ValueKey<String>('canvas-edge-$name')),
  matching: _pill,
);

/// [size] — to a hundredth, for a seat's sides are reckoned from its place.
Matcher _asLargeAs(Size size) => within(distance: 0.01, from: size);

void main() {
  group('「편집」', () {
    testWidgets('opens the pill, leaves it open whatever else is pressed and '
        'whichever of the two panels is in front, and shuts it', (
      tester,
    ) async {
      await _pumpHome(tester);
      expect(_pill, findsNothing, reason: 'shut until it is asked for');
      expect(_lit(tester), (word: false, pill: false));

      await tester.tap(_button);
      await tester.pumpAndSettle();
      expect(_pill, findsOneWidget);
      expect(_lit(tester), (word: true, pill: true), reason: 'it says so');

      await tester.tap(find.byKey(const ValueKey<String>('new-frame-button')));
      await tester.pumpAndSettle();
      expect(_pill, findsOneWidget, reason: 'a press elsewhere');

      await tester.tap(
        find.byKey(const ValueKey<String>('timeline-mode-storyboard-button')),
      );
      await tester.pumpAndSettle();
      await _untilTheContesPicturesLand(tester);
      expect(_pill, findsOneWidget, reason: 'the conte in front');
      expect(
        tester
            .widget<SharedCommandPill>(find.byType(SharedCommandPill))
            .panelContext
            .runtimeType
            .toString(),
        contains('Storyboard'),
        reason: 'and it acts on the conte',
      );

      await tester.tap(_button);
      await tester.pumpAndSettle();
      expect(_pill, findsNothing);
    });

    testWidgets('is dark on a panel with no canvas beside it', (tester) async {
      await pumpTimelineHost(tester, createDefaultProject());
      expect(tester.widget<PillNameCell>(_nameCell).onPressed, isNull);
    });

    testWidgets('its Edit draws a frame\'s pictures the way the timeline runs '
        '— down, on the X-sheet', (tester) async {
      await _pumpHome(tester);
      await openSharedPill(tester);
      Axis runs() => tester
          .widget<SharedCommandPill>(find.byType(SharedCommandPill))
          .previewAxis;
      expect(runs(), Axis.horizontal);

      await tester.tap(
        find.byKey(
          const ValueKey<String>('timeline-orientation-toggle-button'),
        ),
      );
      await tester.pumpAndSettle();
      expect(runs(), Axis.vertical);
    });

    testWidgets('is kept with the layout: open again after a restart, shut '
        'by a reset of the layout', (tester) async {
      final store = await _storeOf(tester);
      await _pumpHome(tester, store: store);
      await openSharedPill(tester);
      await tester.pump(const Duration(milliseconds: 900));
      await settleAsync(tester, () async {
        final saved = await tester.runAsync(store.load);
        return saved?['sharedPillOpen'] == WorkingPanel.timeline.name;
      });

      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpHome(tester, store: store);
      await settleAsync(tester, () => _pill.evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(_pill, findsOneWidget);

      await tapPanelsDrawerRow(tester, 'menu-window-reset-layout');
      expect(_pill, findsNothing);
    });

    testWidgets('is open still where 1.0.1 kept that it was, and not on '
        'which', (tester) async {
      await _openedWith(tester, const {});
      expect(_pill, findsOneWidget);
    });
  });

  test('🎯what steps in past one pill onto another steps past that one too, '
      'whichever was told first', () {
    CanvasEdgePill pill(CanvasEdge edge, Rect rect) => CanvasEdgePill(
      name: edge.name,
      edge: edge,
      rect: rect,
      floor: const Size(400, 400),
      child: const SizedBox.shrink(),
    );
    const beside = Rect.fromLTRB(5, 90, 40, 150);
    const over = Rect.fromLTRB(45, 5, 100, 140);
    Rect placed(EdgeInsets clear) =>
        Offset(clear.left, math.max(100, clear.top)) & const Size(30, 30);

    for (final standing in [
      [pill(CanvasEdge.top, over), pill(CanvasEdge.left, beside)],
      [pill(CanvasEdge.left, beside), pill(CanvasEdge.top, over)],
    ]) {
      expect(
        placed(CanvasEdgePills(standing).clearOf(placed)),
        const Rect.fromLTWH(40 + _margin, 140 + _margin, 30, 30),
      );
    }
  });

  for (final (off, along) in const [
    (CanvasEdge.left, CanvasEdge.top),
    (CanvasEdge.right, CanvasEdge.top),
    (CanvasEdge.top, CanvasEdge.left),
    (CanvasEdge.bottom, CanvasEdge.left),
  ]) {
    test('🎯what stepped in from the ${off.name} and then past a pill along '
        'the ${along.name} goes back to the ${off.name} where the first one '
        'does not reach it', () {
      const floor = Size(400, 400);
      // [from]..[to] in from [off], [start]..[end] in from [along].
      Rect at(double from, double to, double start, double end) =>
          switch (off) {
            CanvasEdge.left => Rect.fromLTRB(from, start, to, end),
            CanvasEdge.right => Rect.fromLTRB(400 - to, start, 400 - from, end),
            CanvasEdge.top => Rect.fromLTRB(start, from, end, to),
            CanvasEdge.bottom => Rect.fromLTRB(start, 400 - to, end, 400 - from),
          };
      double inFrom(CanvasEdge edge, EdgeInsets clear) => switch (edge) {
        CanvasEdge.left => clear.left,
        CanvasEdge.right => clear.right,
        CanvasEdge.top => clear.top,
        CanvasEdge.bottom => clear.bottom,
      };
      CanvasEdgePill pill(CanvasEdge edge, Rect rect) => CanvasEdgePill(
        name: edge.name,
        edge: edge,
        rect: rect,
        floor: floor,
        child: null,
      );
      Rect placed(EdgeInsets clear) {
        final from = math.max(5.0, inFrom(off, clear));
        final start = math.max(5.0, inFrom(along, clear));
        return at(from, from + 30, start, start + 30);
      }

      final corner = pill(off, at(5, 45, 5, 50));
      final row = pill(along, at(52, 390, 5, 50));
      for (final standing in [
        [corner, row],
        [row, corner],
      ]) {
        expect(
          placed(CanvasEdgePills(standing).clearOf(placed)),
          at(5, 35, 50 + _margin, 80 + _margin),
        );
      }
    });
  }

  group('it stands', () {
    for (final MapEntry(key: laid, value: where) in _grounds.entries) {
      testWidgets('🎯just past its panel, where the panel\'s buttons begin — '
          'as large as it was reckoned before it was laid out, the canvas '
          '$where', (tester) async {
        _wearGround(tester, laid: laid);
        await _pumpHome(tester);
        await openSharedPill(tester);
        _expectWorn(tester, laid: laid);

        final pill = tester.getRect(_pill);
        expect(pill.bottom, closeTo(_seen(tester).bottom - _margin, 0.01));
        expect(pill.left, closeTo(tester.getRect(_button).left, 1));
        final reckoned = SharedCommandPill.sizeAlongEdge(Axis.horizontal);
        expect(_seat(tester, _timelines).size, _asLargeAs(reckoned));
        expect(
          tester.getSize(_pill),
          _asLargeAs(reckoned),
          reason: 'whole and unscaled in its seat',
        );
      });
    }

    testWidgets('🎯nearer the panel than the brush\'s bar and the scrollbar '
        'where they would lie on it', (tester) async {
      await _openedWith(tester, {
        'brushBar': {'edge': 'bottom', 'along': 0.2},
      });

      final pill = _seat(tester, _timelines);
      final brush = _seat(tester, 'brush');
      expect(
        brush.left < pill.right && pill.left < brush.right,
        isTrue,
        reason: '⛔premise: they share the edge',
      );
      expect(brush.bottom, closeTo(pill.top - _margin, 0.01));
    });

    testWidgets('🎯nearer than a bar in hand is shown to land', (tester) async {
      await _openedWith(tester, const {});
      final pill = tester.getRect(_pill);

      final hand = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey<String>('brush-bar-grip'))),
      );
      await hand.moveBy(const Offset(40, 0));
      await tester.pump();
      await hand.moveTo(pill.center);
      await tester.pump();
      final landing = tester.getRect(
        find.byKey(const ValueKey<String>('brush-bar-landing')),
      );
      expect(
        landing.left < pill.right && pill.left < landing.right,
        isTrue,
        reason: '⛔premise: over the pill',
      );
      expect(landing.bottom, closeTo(pill.top - _margin, 0.01));
      await hand.up();
      await tester.pumpAndSettle();
      expect(_seat(tester, 'brush').size, _asLargeAs(landing.size));
    });

    testWidgets('🎯and leaves alone what does not lie on it: a bar past its '
        'end keeps the edge', (tester) async {
      await _openedWith(tester, {
        'brushBar': {'edge': 'bottom', 'along': 1.0},
      });

      final pill = _seat(tester, _timelines);
      final brush = _seat(tester, 'brush');
      expect(brush.left, greaterThan(pill.right), reason: '⛔premise');
      expect(brush.bottom, closeTo(pill.bottom, 0.01));
    });

    testWidgets('🎯under a region at the top of the window', (tester) async {
      await _openedWith(tester, {'regionOnTop': true});
      expect(
        _seen(tester).top,
        greaterThan(tester.getRect(find.byType(CanvasFloorInsets)).top + 100),
        reason: '⛔premise: the region is there',
      );
      expect(
        tester.getRect(_pill).top,
        closeTo(_seen(tester).top + _margin, 0.01),
      );
    });

    for (final (onTop, laid) in const [
      (false, true),
      (true, true),
      (true, false),
    ]) {
      testWidgets('🎯clear of the folded panel\'s row, at the '
          '${onTop ? 'top' : 'bottom'}, the canvas ${_grounds[laid]}', (
        tester,
      ) async {
        _wearGround(tester, laid: laid);
        await _openedWith(tester, {
          'regionOnTop': onTop,
          'bottomCollapsed': true,
        });
        _expectWorn(tester, laid: laid);
        final row = tester.getRect(find.byType(CollapsedRowOverlay));
        final pill = tester.getRect(_pill);
        expect(row.height, greaterThan(0), reason: '⛔premise: folded');
        expect(
          onTop ? pill.top - row.bottom : row.top - pill.bottom,
          inInclusiveRange(_margin, _margin + DockEdgeSplitter.thickness),
          reason: 'past the row and the region\'s own edge',
        );
      });
    }

    for (final MapEntry(key: laid, value: where) in _grounds.entries) {
      testWidgets('🎯upright on the side its panel stands at in a rail, by the '
          'panel\'s head, the canvas $where', (tester) async {
        _wearGround(tester, laid: laid);
        await _openedWith(
          tester,
          const {},
          inTheRightRail: const [EditorWorkspace.timelineTabId],
        );
        await _untilTheContesPicturesLand(tester);
        _expectWorn(tester, laid: laid);

        final seat = _seat(tester, _timelines);
        final reckoned = SharedCommandPill.sizeAlongEdge(Axis.vertical);
        expect(seat.size, _asLargeAs(reckoned));
        final pill = tester.getRect(_drawn(_timelines));
        expect(pill.size, _asLargeAs(reckoned), reason: 'whole, unscaled');
        expect(pill.right, closeTo(_seen(tester).right - _margin, 0.01));
        expect(
          seat.top,
          closeTo(_floor(tester).rightRailBand!.top + _margin, _margin),
          reason: 'at the head of the panel',
        );
      });
    }

    testWidgets('🎯whole, wherever its panel is moved with it open: to a rail '
        'on either side and back, in a window of any size (F-770)', (
      tester,
    ) async {
      await _pumpHome(tester);
      await openSharedPill(tester);
      final tab = find.byKey(
        const ValueKey<String>('timeline-mode-timeline-button'),
      );

      Future<void> move(Offset Function() to) async {
        await tester.ensureVisible(tab);
        await tester.pumpAndSettle();
        final hand = await tester.startGesture(tester.getCenter(tab));
        await tester.pump(const Duration(milliseconds: 20));
        await hand.moveBy(const Offset(30, 0));
        await tester.pump();
        await hand.moveTo(to() + const Offset(0, -5));
        await tester.pump();
        await hand.moveTo(to());
        await tester.pump();
        await hand.up();
        await tester.pumpAndSettle();
      }

      void expectWhole(Axis axis, String where) {
        expect(
          _floor(tester).edgePills.standing.where(
            (pill) => pill.name.startsWith('shared-'),
          ),
          hasLength(1),
          reason: where,
        );
        final reckoned = SharedCommandPill.sizeAlongEdge(axis);
        final own = tester.renderObject<RenderBox>(_pill).size;
        expect(own, _asLargeAs(reckoned), reason: where);
        final seen = tester.getRect(_pill);
        expect(
          tester.getRect(find.byType(CanvasFloorInsets)).expandToInclude(seen),
          tester.getRect(find.byType(CanvasFloorInsets)),
          reason: 'on the floor: $where',
        );
        for (final button in find
            .descendant(of: _pill, matching: find.byType(AppIconButton))
            .evaluate()) {
          final box = button.renderObject! as RenderBox;
          final at = MatrixUtils.transformRect(
            box.getTransformTo(null),
            Offset.zero & box.size,
          );
          expect(
            seen.inflate(0.5).expandToInclude(at),
            seen.inflate(0.5),
            reason: 'each of its buttons in it: $where',
          );
        }
      }

      expectWhole(Axis.horizontal, 'at the bottom');
      for (final (right, slot) in [(true, 3), (false, 1), (true, 1)]) {
        await move(
          () => tester.getCenter(
            railGroupButton(
              EditorWorkspace.railGroupId(right: right, slot: slot),
            ),
          ),
        );
        for (final size in const [
          Size(1600, 1000),
          Size(1200, 700),
          Size(900, 560),
          Size(1600, 1000),
        ]) {
          openTestWindow(tester, size);
          await tester.pumpAndSettle();
          expectWhole(
            Axis.vertical,
            '${right ? 'right' : 'left'} $slot, $size',
          );
        }
      }
      await _untilTheContesPicturesLand(tester);
      await move(
        () =>
            tester.getCenter(
              find.byKey(
                const ValueKey<String>('timeline-mode-storyboard-button'),
              ),
            ) +
            const Offset(20, 0),
      );
      expectWhole(Axis.horizontal, 'at the bottom again');
    });

    testWidgets('🎯over the panel it was opened on alone: the other\'s button '
        'takes it there, and a panel put behind lends it to the one in front '
        '(F-770)', (tester) async {
      final store = await _storeOf(tester, _bothInFront);
      await _pumpHome(tester, store: store);
      await settleAsync(tester, () => _button.evaluate().length == 2);
      await _untilTheContesPicturesLand(tester);
      Finder buttonOf(Type host) => find.descendant(
        of: find.byType(host),
        matching: _button,
      );
      final timelines = buttonOf(TimelineTabHost);
      final contes = buttonOf(StoryboardTabHost);
      List<bool> lit() => [
        for (final button in [timelines, contes])
          tester
              .widget<PillNameCell>(
                find.ancestor(
                  of: button,
                  matching: find.byType(PillNameCell),
                ),
              )
              .on,
      ];
      List<String> shown() => [
        for (final pill in _floor(tester).edgePills.standing)
          if (pill.name.startsWith('shared-')) pill.name,
      ];
      Future<void> press(Finder button) async {
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      expect(shown(), isEmpty);
      expect(lit(), [false, false]);
      await press(timelines);
      expect(shown(), [_timelines]);
      expect(lit(), [true, false]);
      await press(contes);
      expect(shown(), [_contes]);
      expect(lit(), [false, true]);

      // A press on it is a press on its panel.
      final session = tester
          .widget<EditorWorkspace>(find.byType(EditorWorkspace))
          .session;
      session.claimTimelineRow();
      await tester.tap(
        find.descendant(
          of: _drawn(_contes),
          matching: find.byKey(const ValueKey<String>('shared-copy-button')),
        ),
      );
      await tester.pumpAndSettle();
      expect(session.workingPanel, WorkingPanel.storyboard);

      // The conte's rail shut, and open again.
      final rail = railGroupButton(
        EditorWorkspace.railGroupId(right: true, slot: 1),
      );
      await press(rail);
      expect(shown(), [_timelines]);
      await press(rail);
      await _untilTheContesPicturesLand(tester);
      expect(shown(), [_contes]);

      // Open on the conte again after a restart.
      await tester.pump(const Duration(milliseconds: 900));
      await settleAsync(tester, () async {
        final saved = await tester.runAsync(store.load);
        return saved?['sharedPillOpen'] == WorkingPanel.storyboard.name;
      });
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpHome(tester, store: store);
      await settleAsync(tester, () => _button.evaluate().length == 2);
      await _untilTheContesPicturesLand(tester);
      expect(shown(), [_contes]);
      expect(lit(), [false, true]);

      await press(contes);
      expect(shown(), isEmpty);
      expect(lit(), [false, false]);
    });
  });
}
