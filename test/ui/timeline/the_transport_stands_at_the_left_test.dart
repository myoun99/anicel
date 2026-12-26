import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';
import 'package:anicel/src/ui/timeline/layer_rail_window.dart';
import 'package:anicel/src/ui/timeline/layer_timeline_grid.dart';
import 'package:anicel/src/ui/timeline/timeline_command_bar.dart';
import 'package:anicel/src/ui/timeline/timeline_panel.dart';

import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';

/// 🗣️I-228 (유저 2026-12-24): 「일단 줄은 늘리고싶지않아. 가로로 긴 화면이라
/// 세로로 짧을거라 거기서 세로로 좁아지면 캔버스 그림이 확연하게 작아져.
/// 그래서 일단 왼쪽의 재생영역 좌우길이 줄여서 최대한 컴팩트하게」 · -Q1
/// 「일단 왼쪽에 재생쪽 버튼들 두고싶음. 중앙정렬로?」 · -Q3 「그림대로
/// 만들자」 — a frame panel's transport stands down its left edge, and the
/// row it stood in is the pills' and the zoom's; folded, it is back at the
/// row's head.
void main() {
  Finder byKey(String key) => find.byKey(ValueKey<String>(key));

  /// The buttons down the column, in their order, but the panel's own camera
  /// view button after the loop.
  List<String> buttonsOf(String panel) => [
    'playback-skip-to-start-button',
    'playback-play-button',
    'playback-loop-toggle',
    '$panel-camera-view-button',
    'playback-record-voice-button',
  ];

  const tab = Size(1069, 396);

  final panels =
      <
        ({
          String name,
          String transport,
          double Function(BuildContext context) least,
          Future<EditorSessionManager> Function(
            WidgetTester tester,
            Size surface, {
            bool folded,
          })
          pump,
        })
      >[
        (
          name: 'timeline',
          transport: 'playback-transport-activeCut',
          least: TimelinePanel.minPanelHeightIn,
          pump: (tester, surface, {folded = false}) => pumpTimelineHost(
            tester,
            createDefaultProject(),
            surface: surface,
            folded: folded,
          ),
        ),
        (
          name: 'storyboard',
          transport: 'playback-transport-allCuts',
          least: StoryboardTabHost.minPanelHeightIn,
          pump: (tester, surface, {folded = false}) => pumpStoryboardHost(
            tester,
            createDefaultProject(),
            surface: surface,
            folded: folded,
          ),
        ),
      ];

  for (final panel in panels) {
    List<Rect> stood(WidgetTester tester) => [
      for (final key in buttonsOf(panel.name))
        tester.getRect(
          find.descendant(of: byKey(panel.transport), matching: byKey(key)),
        ),
    ];

    testWidgets('🚨the ${panel.name}\'s transport stands down its left edge, '
        'the whole panel high, its buttons in the middle one under the other '
        'and the meter under them — its bar and its body right of it', (
      tester,
    ) async {
      await panel.pump(tester, tab);
      final column = tester.getRect(byKey(panel.transport));
      expect(column.topLeft, Offset.zero);
      expect(column.size, Size(24, tab.height), reason: '「최대한 컴팩트하게」');
      expect(
        find.ancestor(
          of: byKey(panel.transport),
          matching: find.byType(TimelineCommandBar),
        ),
        findsNothing,
      );
      expect(tester.getRect(find.byType(TimelineCommandBar)).left, 24);

      final buttons = stood(tester);
      for (var i = 0; i < buttons.length; i += 1) {
        expect(buttons[i].left, 0, reason: buttonsOf(panel.name)[i]);
        expect(buttons[i].size, const Size(24, 32));
        if (i > 0) {
          expect(buttons[i].top, buttons[i - 1].bottom);
        }
      }
      final meter = tester.getRect(
        find.descendant(
          of: byKey(panel.transport),
          matching: byKey('audio-level-meter'),
        ),
      );
      expect(meter.top, greaterThan(buttons.last.bottom));
      expect(meter.width, greaterThan(meter.height), reason: 'it lies');
      expect(meter.left, greaterThanOrEqualTo(0));
      expect(meter.right, lessThanOrEqualTo(24));
      expect(
        buttons.first.top - column.top,
        moreOrLessEquals(column.bottom - meter.bottom, epsilon: 0.51),
        reason: '「중앙정렬로?」',
      );
    });

    testWidgets('at the least height the ${panel.name} is laid at, every one '
        'of them stands in the column', (tester) async {
      await panel.pump(tester, tab);
      final least = panel.least(
        tester.element(find.byType(TimelineCommandBar)),
      );
      await panel.pump(tester, Size(tab.width, least));
      expect(tester.takeException(), isNull);
      final buttons = stood(tester);
      expect(buttons.first.top, greaterThanOrEqualTo(0));
      for (var i = 1; i < buttons.length; i += 1) {
        expect(buttons[i].top, buttons[i - 1].bottom);
      }
      for (final button in buttons) {
        expect(button.width, 24);
        expect(
          button.height,
          greaterThanOrEqualTo(23),
          reason: 'a bar\'s 24, a pixel short at a panel\'s least',
        );
      }
      expect(
        tester
            .getRect(
              find.descendant(
                of: byKey(panel.transport),
                matching: byKey('audio-level-meter'),
              ),
            )
            .bottom,
        lessThanOrEqualTo(least),
      );
    });

    testWidgets('folded to its bar, the ${panel.name}\'s transport stands at '
        'the bar\'s head, in a row', (tester) async {
      await panel.pump(tester, const Size(1069, 36), folded: true);
      expect(
        find.ancestor(
          of: byKey(panel.transport),
          matching: find.byType(TimelineCommandBar),
        ),
        findsOneWidget,
      );
      expect(tester.getRect(find.byType(TimelineCommandBar)).left, 0);
      final buttons = stood(tester);
      expect(
        buttons.first.left,
        TimelineCommandBar.padding.left,
        reason: 'as it was from F-491 till I-228',
      );
      for (var i = 1; i < buttons.length; i += 1) {
        expect(buttons[i].left, greaterThanOrEqualTo(buttons[i - 1].right));
        expect(buttons[i].center.dy, buttons.first.center.dy);
      }
    });

    // ↩️From the foot of its 32, till every icon button was pressed on the
    // circle one sees of it (F-750-Q3, 유저 2026-12-25: 「눌리는자리도 원으로
    // 하라고」).
    testWidgets('a press at the foot of a button\'s circle is the button\'s, '
        'and one between two circles is nobody\'s — the ${panel.name}\'s '
        'loop', (tester) async {
      final session = await panel.pump(tester, tab);
      final playback = session.playbackRig.playback;
      final before = playback.loopMode;
      final loop = stood(tester)[2];
      final foot = Offset(0, loop.shortestSide / 2);
      await tester.tapAt(loop.center + foot + const Offset(0, 1));
      await tester.pump();
      expect(playback.loopMode, before);
      await tester.tapAt(loop.center + foot - const Offset(0, 1));
      await tester.pump();
      expect(playback.loopMode, isNot(before));
    });
  }

  testWidgets('the conte\'s panel stands through a fold: what hands the '
      'folded row its rows is not built anew', (tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    await pumpStoryboardHostOn(tester, session, surface: tab);
    final panel = find.byType(StoryboardPanel);
    final open = tester.state(panel);
    await pumpStoryboardHostOn(tester, session, surface: tab, folded: true);
    expect(tester.state(panel), same(open));
    await pumpStoryboardHostOn(tester, session, surface: tab);
    expect(tester.state(panel), same(open));
  });

  // 🗣️I-228 (유저 2026-12-25): 「좁을때 이렇게하는거 없이 그냥 항상
  // 좁게한다던가 통일감원하는데. 굳이 안좁히는게 나으면 안좁히고싶고」 — no
  // width has a rule of its own: the column stands outside the grid, and the
  // rail keeps the one law it had ([layerRailAvailableExtent]) — as wide as
  // it is, and giving way only where the frames would lose their two cells.
  testWidgets('the rail is as wide beside the column as without it, and in a '
      'panel short of room the frames keep their two cells', (tester) async {
    ({double rail, double frames}) laid() {
      final grid = tester.getRect(find.byType(LayerTimelineGrid));
      final splitter = tester.getRect(find.byType(LayerRailSplitter));
      return (
        rail: splitter.left - grid.left,
        frames: grid.right - splitter.right,
      );
    }

    await pumpTimelineHost(tester, createDefaultProject(), surface: tab);
    expect(
      tester.getRect(find.byType(LayerTimelineGrid)).left,
      24,
      reason: 'premise: beside the column',
    );
    final beside = laid();
    await pumpTimelineHost(
      tester,
      createDefaultProject(),
      surface: tab + const Offset(200, 0),
    );
    expect(laid().rail, beside.rail, reason: 'its own width, both');
    expect(laid().frames, beside.frames + 200);

    await pumpTimelineHost(
      tester,
      createDefaultProject(),
      surface: const Size(360, 396),
    );
    expect(tester.takeException(), isNull);
    expect(laid().rail, lessThan(beside.rail), reason: '⛔premise: short');
    expect(
      laid().frames,
      greaterThanOrEqualTo(layerRailFrameReserveExtent),
    );
  });
}
