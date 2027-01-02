import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show EditorActionIds;
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart'
    show editorActionLabel;
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/timeline_layer_controls_header.dart';
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';
import 'package:anicel/src/ui/timeline_tab_host.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/rail_glyph_button.dart';
import 'package:anicel/src/ui/widgets/tick_layer.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/repaint_strays.dart';
import '../../helpers/timeline_host.dart';

/// 🗣️I-154 (유저 2026-11-04): 「타임라인패널의 레전드행의 레이어부분,
/// 콘티패널에선 타임라인 버튼 보여주도록 바꼈으니 여기도 활용. 현재컷 이름을
/// 여기로 옮겨서, 누르면 컷 바꿀수있게 리스트팝오버로 비춤 … 그리고 해당
/// 레전드의 컷버튼 누르면 콘티패널은 타임라인 이름변경 삭제같은거 있는데
/// 여기선 이름변경만. 일단은. 그러고 추가로 컷 버튼에 이름변경, 레이어버튼에도
/// 이름변경 추가」.
void main() {
  Cut cut(String id, String name) => Cut(
    id: CutId(id),
    name: name,
    duration: 24,
    canvasSize: const CanvasSize(width: 640, height: 360),
    layers: [Layer(id: LayerId('$id-layer'), name: 'A', frames: const [])],
  );

  Project project({List<Track>? tracks}) => Project(
    id: const ProjectId('cut-list'),
    name: 'Cut list',
    createdAt: DateTime.utc(2026, 11, 4),
    tracks:
        tracks ??
        [
          Track(
            id: const TrackId('t'),
            name: 'Video',
            cuts: [cut('cut-a', '001'), cut('cut-b', '002')],
          ),
        ],
  );

  Finder byKey(String key) => find.byKey(ValueKey<String>(key));

  /// The tab as the app's window of 1600 × 1000 laid it, standing in cut A.
  Future<EditorSessionManager> open(
    WidgetTester tester, {
    Project? of,
    TimelineOrientation orientation = TimelineOrientation.horizontal,
  }) async {
    final session = await pumpTimelineHost(
      tester,
      of ?? project(),
      surface: const Size(1003, 446),
      orientation: orientation,
    );
    session.selectCut(const CutId('cut-a'));
    await tester.pumpAndSettle();
    return session;
  }

  final heading = byKey('legend-heading');

  RailGlyphButton step(WidgetTester tester, String way) =>
      tester.widget(find.named('legend-heading-step-$way'));

  /// What of the legend turns over with the cut stood in: its words, and the
  /// steps beside them, each on a layer of its own.
  final steps = find.byType(ValueListenableBuilder<({bool before, bool after})>);

  String headingWords(WidgetTester tester) => tester
      .widget<Text>(
        find.descendant(of: heading, matching: byKey('legend-layer')),
      )
      .data!;

  Future<void> openList(WidgetTester tester) async {
    await tester.tap(heading);
    await tester.pumpAndSettle();
  }

  Cut cutOf(EditorSessionManager session, String id) => session.repository
      .requireProject()
      .tracks
      .expand((track) => track.cuts)
      .singleWhere((cut) => cut.id == CutId(id));

  testWidgets('the legend\'s heading names the cut stood in, with a c '
      'before it, where the rows\' heading stood — and the bar names none', (
    tester,
  ) async {
    final session = await open(tester);

    expect(headingWords(tester), 'c001');
    expect(find.text(AppText.strings.tlLegendLayer), findsNothing);
    expect(
      byKey('timeline-cut-name'),
      findsNothing,
      reason: '「현재컷 이름을 여기로 옮겨서」',
    );

    session.selectCut(const CutId('cut-b'));
    await tester.pumpAndSettle();
    expect(headingWords(tester), 'c002', reason: 'the name follows the cut');
  });

  // 🚨I-22 ③ · I-57: the name turns over on a scrub's move, so it is drawn
  // on a layer of its own, and the legend is kept across the crossing.
  testWidgets('a scrub over another cut names it at the crossing — the '
      'words\' layer repaints and nothing else of the legend', (tester) async {
    final session = await open(tester);
    session.frameScrub.scrubGlobalFrame(20);
    await tester.pump();
    final header = find.byType(TimelineLayerControlsHeader);
    final legend = tester.renderObject(header);
    // Inside the legend: the grid it heads stands on one too.
    final own = find.descendant(
      of: header,
      matching: find.ancestor(
        of: find.descendant(of: heading, matching: byKey('legend-layer')),
        matching: find.byType(TickLayer),
      ),
    );
    expect(own, findsOneWidget, reason: 'a layer of the words\' own');
    final stepsOwn = find.ancestor(of: steps, matching: find.byType(TickLayer));
    final layers = {
      tester.renderObject(own),
      tester.renderObject(stepsOwn.first),
    };

    // Cut A is frames [0, 24) of the track; this is inside cut B.
    session.frameScrub.scrubGlobalFrame(26);
    await tester.pump(null, EnginePhase.layout);
    final strays = repaintStrays(legend, allowed: layers);
    await tester.pump();

    expect(headingWords(tester), 'c002', reason: '⛔전제: the move crossed');
    expect(strays, isEmpty);
    session.frameScrub.commitFrameScrub();
    await tester.pumpAndSettle();
  });

  // 🚨I-57 ㉢-2 (`a_cut_switch_keeps_the_legend_test`): the header is kept
  // by every fact it shows, and the host makes its heading anew each build
  // — the same name's source, so the same heading.
  testWidgets('a cut switch builds the host again and nothing of the legend '
      'but the heading\'s words', (tester) async {
    final session = await open(tester);
    var hosts = 0;
    final strays = <Type>[];
    final words = find.descendant(
      of: heading,
      matching: find.byType(ValueListenableBuilder<String>),
    );
    debugOnRebuildDirtyWidget = (element, _) {
      if (element.widget is TimelineTabHost) {
        hosts += 1;
      }
      bool turnsOver(Widget widget) =>
          widget is ValueListenableBuilder<String> ||
          widget is ValueListenableBuilder<({bool before, bool after})>;
      var inWords = false;
      element.visitAncestorElements((ancestor) {
        if (turnsOver(ancestor.widget)) {
          inWords = true;
        }
        if (ancestor.widget is! TimelineLayerControlsHeader) {
          return true;
        }
        if (!inWords && !turnsOver(element.widget)) {
          strays.add(element.widget.runtimeType);
        }
        return false;
      });
    };
    try {
      session.selectCut(const CutId('cut-b'));
      await tester.pumpAndSettle();
    } finally {
      debugOnRebuildDirtyWidget = null;
    }

    expect(words, findsOneWidget, reason: '⛔전제: the words\' builder');
    expect(headingWords(tester), 'c002', reason: '⛔전제: the cut switched');
    expect(hosts, greaterThan(0), reason: 'LIVENESS: the host was built');
    expect(strays, isEmpty);
  });

  testWidgets('the list: the timeline\'s cuts, the one stood in in the '
      'accent — and choosing a row stands in it', (tester) async {
    final session = await open(tester);
    await openList(tester);

    expect(find.text(AppText.strings.cuts), findsWidgets);
    expect(
      find.text('Video'),
      findsNothing,
      reason: 'one track: no track heads its cuts',
    );
    Color inkOf(String id, String written) => tester
        .widget<Text>(
          find.descendant(
            of: byKey('cut-list-$id'),
            matching: find.text(written),
          ),
        )
        .style!
        .color!;
    expect(inkOf('cut-a', 'c001'), AppColors.accent, reason: 'stood in');
    expect(inkOf('cut-b', 'c002'), isNot(AppColors.accent));

    await tester.tap(byKey('cut-list-cut-b'));
    await tester.pumpAndSettle();

    expect(session.activeCutId, const CutId('cut-b'));
    expect(headingWords(tester), 'c002');
  });

  testWidgets('a timeline of several tracks heads each track\'s cuts with '
      'its name', (tester) async {
    await open(
      tester,
      of: project(
        tracks: [
          Track(
            id: const TrackId('t1'),
            name: 'V1',
            cuts: [cut('cut-a', '001'), cut('cut-b', '002')],
          ),
          Track(
            id: const TrackId('t2'),
            name: 'V2',
            cuts: [cut('cut-c', '003')],
          ),
        ],
      ),
    );
    await openList(tester);

    final down = [
      find.text('V1'),
      byKey('cut-list-cut-a'),
      byKey('cut-list-cut-b'),
      find.text('V2'),
      byKey('cut-list-cut-c'),
    ].map((row) => tester.getTopLeft(row).dy).toList();
    expect(down, [...down]..sort(), reason: 'each track over its cuts');
  });

  // 🗣️F-784 (유저 2027-01-02): 「그 버튼 오른쪽에 위아래 버튼둬서 컷버튼의
  // 리스트 순서상 전/후 컷 버튼으로 이동하게하는버튼 추가 … 해당 영역에서 둘이
  // 공간 나눠쓰는느낌으로. 굳이 이 버튼때문에 전체적인 가로길이 늘리지
  // 않는다는뜻」.
  for (final orientation in TimelineOrientation.values) {
    testWidgets('🗣️F-784: two steps past the cut button go through the cuts '
        'as its list has them, in the button\'s own slot'
        ' (${orientation.name})', (tester) async {
      final session = await open(
        tester,
        orientation: orientation,
        of: project(
          tracks: [
            Track(
              id: const TrackId('t1'),
              name: 'V1',
              cuts: [cut('cut-a', '001'), cut('cut-b', '002')],
            ),
            Track(
              id: const TrackId('t2'),
              name: 'V2',
              cuts: [cut('cut-c', '003')],
            ),
          ],
        ),
      );
      final button = tester.getRect(heading);
      final up = tester.getRect(find.named('legend-heading-step-up'));
      final down = tester.getRect(find.named('legend-heading-step-down'));
      final slot = tester.getRect(
        find.ancestor(of: heading, matching: find.byType(Flex)).first,
      );
      expect(slot.expandToInclude(up).expandToInclude(down), slot);
      expect(button.overlaps(up) || button.overlaps(down), isFalse);
      expect(up.overlaps(down), isFalse);

      Future<void> press(String way) async {
        await tester.tap(find.named('legend-heading-step-$way'));
        await tester.pumpAndSettle();
      }

      void standsIn(String id, {required bool before, required bool after}) {
        expect(session.activeCutId, CutId(id));
        expect(
          (
            step(tester, 'up').onPressed != null,
            step(tester, 'down').onPressed != null,
          ),
          (before, after),
          reason: id,
        );
      }

      standsIn('cut-a', before: false, after: true);
      await press('up');
      standsIn('cut-a', before: false, after: true);
      await press('down');
      standsIn('cut-b', before: true, after: true);
      await press('down');
      standsIn('cut-c', before: true, after: false);
      await press('up');
      standsIn('cut-b', before: true, after: true);

      // Two presses before anything is drawn are two cuts.
      await press('up');
      await tester.tap(find.named('legend-heading-step-down'));
      await tester.tap(find.named('legend-heading-step-down'));
      await tester.pumpAndSettle();
      standsIn('cut-c', before: true, after: false);
    });
  }

  testWidgets('a cut made or deleted beside the one stood in turns its step '
      'over', (tester) async {
    final session = await open(tester);
    expect(step(tester, 'down').onPressed, isNotNull);
    session.cutCommandCoordinator.deleteCut(cutId: const CutId('cut-b'));
    session.notifyChanged();
    await tester.pumpAndSettle();
    expect(session.activeCutId, const CutId('cut-a'), reason: '⛔premise');
    expect(step(tester, 'down').onPressed, isNull);
    session.undo();
    await tester.pumpAndSettle();
    expect(
      (
        step(tester, 'up').onPressed != null,
        step(tester, 'down').onPressed != null,
      ),
      session.activeCutId == const CutId('cut-a')
          ? (false, true)
          : (true, false),
    );
  });

  testWidgets('a row\'s pencil names THAT cut — the one stood in stays, '
      'and it is one step', (tester) async {
    final session = await open(tester);
    await openList(tester);
    expect(
      tester
          .widget<AppIconButton>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is AppIconButton &&
                  widget.keyValue == 'cut-list-cut-b-rename',
            ),
          )
          .tooltip,
      editorActionLabel(EditorActionIds.cutRename),
      reason: 'the cut button\'s rename, by its name',
    );
    await tester.tap(byKey('cut-list-cut-b-rename'));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextField>(byKey('rename-cut-text-field'))
          .controller!
          .text,
      '002',
    );
    await tester.enterText(byKey('rename-cut-text-field'), '010');
    await tester.tap(byKey('rename-cut-confirm-button'));
    await tester.pumpAndSettle();

    expect(cutOf(session, 'cut-b').name, '010');
    expect(cutOf(session, 'cut-a').name, '001');
    expect(session.activeCutId, const CutId('cut-a'));
    expect(headingWords(tester), 'c001');

    session.undo();
    await tester.pumpAndSettle();
    expect(cutOf(session, 'cut-b').name, '002', reason: 'one step');
  });

  testWidgets('the cut button\'s menu and the layer button\'s each head '
      'with their rename', (tester) async {
    final session = await open(tester);

    await tester.tap(byKey('cut-menu-button'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(byKey('rename-cut-button')).dy,
      lessThan(tester.getTopLeft(byKey('cut-mark-button')).dy),
      reason: 'at the head of the menu',
    );
    await tester.tap(byKey('rename-cut-button'));
    await tester.pumpAndSettle();
    await tester.enterText(byKey('rename-cut-text-field'), '100');
    await tester.tap(byKey('rename-cut-confirm-button'));
    await tester.pumpAndSettle();
    expect(cutOf(session, 'cut-a').name, '100');
    expect(headingWords(tester), 'c100');

    await tester.tap(byKey('timeline-layer-menu-button'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(byKey('timeline-rename-layer-button')).dy,
      lessThan(tester.getTopLeft(byKey('timeline-detach-layer-button')).dy),
      reason: 'at the head of the menu',
    );
    await tester.tap(byKey('timeline-rename-layer-button'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(byKey('rename-layer-text-field'))
          .controller!
          .text,
      'A',
    );
    await tester.enterText(byKey('rename-layer-text-field'), 'BG');
    await tester.tap(byKey('rename-layer-ok-button'));
    await tester.pumpAndSettle();
    expect(cutOf(session, 'cut-a').layers.single.name, 'BG');
  });
}
