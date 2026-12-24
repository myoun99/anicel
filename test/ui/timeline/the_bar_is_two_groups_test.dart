import '../../helpers/lifting_buttons.dart';
import '../../helpers/screens_left_of_the_engine.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/frame_panel_frame.dart';
import 'package:anicel/src/ui/timeline/timeline_command_bar.dart';
import 'package:anicel/src/ui/timeline/timeline_view_cluster.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/drag_value_label.dart';
import 'package:anicel/src/ui/widgets/kept_tail_row.dart' show FoldFloor;

import '../../helpers/rail_group_button.dart';
import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';

/// 🗣️F-491 (유저 2026-10-27 23:15): 「다시 번복해서 미안한데, 재생쪽은 역시
/// 왼쪽 묶음의 제일 왼쪽으로 옮기도록 … 오른쪽묶음엔 컷이름/줌/fit
/// 이순서로 남도록. 그리고 공간 좁아서 오른쪽 묶음 줄기시작할때, 지금
/// 스크롤의 제일 왼쪽이 마지막에 남을텐데, 그게아니라 오른쪽이 마지막에
/// 남도록. 즉 지금으로 치면 fit버튼. 왼쪽묶음은 기존 버튼들에 왼쪽에 아까말한
/// 재생버튼들 넣는느낌. 줄어들때도 같은룰대로 제일 왼쪽것이 마지막으로
/// 남는구조」 — and F-463 ⑥ (16:46) 「각 묶음마다 최소길이가 있어서 … 우선
/// 컷쪽은 컷알약까지 최소폭 … 먼저 컷/레이어/프레임쪽 줄어들고」: each frame
/// panel's bar is the pills in their overflow scroller, and the cut's name,
/// the zoom and its fit at its end. The pills give way first, down to the cut
/// pill, then the right group from its start down to the fit; below that both
/// are shown smaller.
///
/// 🗣️I-228 (유저 2026-12-24): the transport stands down the panel's left edge
/// (`the_transport_stands_at_the_left_test`), and at the head of this bar
/// while the panel is FOLDED to it — kept before the cut pill, as it was for
/// every panel from F-491 till then. ⑤ 「카메라버튼은 루프버튼 오른쪽에」.
///
/// ↩️F-463 ⑥ (17:15) 「재생버튼쪽은 오른쪽에 줌쪽 버튼이랑 같은묶음」 and
/// F-463-Q1 (20:2x) 「오른쪽묶음은 오른쪽묶음에서 제일 왼쪽이 남는구조」
/// stood the transport before the zoom, kept by its first button.
/// F-111-Q1 (10-08 「버튼행 맨 왼쪽에 고정 — 알약 칸 밖」) pinned the
/// transport at the bar's start before that, as now; it stands outside the
/// pills' scroller, and the region's 문턱 still holds its tabs and its ⌃
/// alone (F-111).
///
/// The bar and its transport are the TAB's, so most of this opens the tab
/// alone, at the size the app lays it out. What the app answers opens the
/// app: the fold (the workspace's ⌃), a panel moved to a rail of its own,
/// and a language switch — the panel strip is what hears the language and
/// builds the tab again (`OpenTabContent`), and the tab alone has no strip.
void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  /// Either tab as the app lays it out in a 1700 × 900 window (🔬1069 ×
  /// 396, both, 2026-10-25).
  const appTab = Size(1069, 396);

  Future<void> pumpApp(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
  }

  EditorSessionManager sessionOf(WidgetTester tester) =>
      tester.widget<EditorWorkspace>(find.byType(EditorWorkspace)).session;

  Finder byKey(String key) => find.byKey(ValueKey<String>(key));

  Finder barOf(Finder piece) =>
      find.ancestor(of: piece, matching: find.byType(TimelineCommandBar));

  /// The pills' overflow scroller on [bar] — its first: the right group
  /// stands in one of its own after it (F-491).
  Finder scrollerOn(Finder bar) => find
      .descendant(of: bar, matching: find.byType(SingleChildScrollView))
      .first;

  /// The scroller [group] stands in on its bar.
  Finder stripOf(Finder group) =>
      find.ancestor(of: group, matching: find.byType(SingleChildScrollView));

  final panels = [
    (
      name: 'timeline',
      tab: 'timeline-mode-timeline-button',
      pumpTab: (WidgetTester tester, {bool folded = false}) =>
          pumpTimelineHost(
            tester,
            createDefaultProject(),
            surface: appTab,
            folded: folded,
          ),
      transport: 'playback-transport-activeCut',
      camera: 'timeline-camera-view-button',
    ),
    (
      name: 'storyboard',
      tab: 'timeline-mode-storyboard-button',
      pumpTab: (WidgetTester tester, {bool folded = false}) =>
          pumpStoryboardHost(
            tester,
            createDefaultProject(),
            surface: appTab,
            folded: folded,
          ),
      transport: 'playback-transport-allCuts',
      camera: 'storyboard-camera-view-button',
    ),
  ];

  /// The zoom's cluster on [bar].
  Finder clusterOn(Finder bar) =>
      find.descendant(of: bar, matching: find.byType(TimelineViewCluster));

  for (final panel in panels) {
    testWidgets('🚨the ${panel.name}\'s bar, folded, is two groups — the '
        'transport and the pills from its start, the cut\'s name, the zoom '
        'and its fit at its end — and the camera view stands right of the '
        'loop', (tester) async {
      await panel.pumpTab(tester, folded: true);

      final transport = byKey(panel.transport);
      expect(transport, findsOneWidget);
      final bar = barOf(transport);
      expect(bar, findsOneWidget, reason: 'on the bar, not on the 문턱');
      final scroller = scrollerOn(bar);
      expect(scroller, findsOneWidget);
      expect(
        find.descendant(of: scroller, matching: transport),
        findsNothing,
        reason: 'outside the pills\' scroller',
      );
      final barRect = tester.getRect(bar);
      expect(
        tester.getRect(transport).left,
        moreOrLessEquals(barRect.left + TimelineCommandBar.padding.left),
        reason: '「재생쪽은 역시 왼쪽 묶음의 제일 왼쪽으로」',
      );
      expect(
        tester.getRect(transport).right,
        lessThan(tester.getRect(scroller).left),
        reason: '「기존 버튼들에 왼쪽에 … 재생버튼들」',
      );
      final cluster = tester.getRect(clusterOn(bar));
      expect(
        cluster.right,
        moreOrLessEquals(barRect.right - TimelineCommandBar.padding.right),
        reason: 'the zoom ends the bar',
      );
      expect(
        tester.getRect(scroller).right,
        lessThan(cluster.left),
        reason: 'the pills before the right group',
      );

      final camera = byKey(panel.camera);
      expect(
        find.descendant(of: transport, matching: camera),
        findsOneWidget,
        reason: 'in the transport\'s row',
      );
      final loop = tester.getRect(
        find.descendant(of: transport, matching: byKey('playback-loop-toggle')),
      );
      expect(tester.getRect(camera).left, moreOrLessEquals(loop.right));
      final mic = find.descendant(
        of: transport,
        matching: byKey('playback-record-voice-button'),
      );
      if (mic.evaluate().isNotEmpty) {
        expect(
          tester.getRect(camera).right,
          lessThanOrEqualTo(tester.getRect(mic).left),
          reason: 'before the mic, where it stood after the row',
        );
      }
    });
  }

  for (final (panel, folded) in [
    for (final panel in panels) ...[(panel, false), (panel, true)],
  ]) {
    testWidgets('🚨narrowed, the ${panel.name}\'s PILLS give way first — '
        'down to the cut pill${folded ? ', the transport kept before it' : ''} '
        '— then the right group from its START, down to the zoom fit; '
        '${folded ? 'below that both are shown smaller, each floor whole' : 'the narrowest panel a rail holds has room for both floors'}', (
      tester,
    ) async {
      await panel.pumpTab(tester, folded: folded);
      final transport = byKey(panel.transport);
      final bar = find.byType(TimelineCommandBar);
      final cluster = clusterOn(bar);
      final floor = find.descendant(
        of: scrollerOn(bar),
        matching: find.byType(FoldFloor),
      );
      expect(floor, findsOneWidget, reason: '⛔전제: the cut pill');
      expect(
        find.ancestor(of: transport, matching: find.byType(FoldFloor)),
        folded ? findsOneWidget : findsNothing,
        reason: 'the transport kept whole, the cut pill\'s floor past it — '
            'on the bar at all only while the panel is folded to it',
      );
      final last = find.descendant(
        of: cluster,
        matching: find.byType(FoldFloor),
      );
      expect(
        find.descendant(of: last, matching: byKey('timeline-zoom-fit-button')),
        findsOneWidget,
        reason: '「오른쪽이 마지막에 남도록. 즉 지금으로 치면 fit버튼」',
      );
      final strip = stripOf(cluster).first;
      double shown() => tester.getRect(strip).width;
      final right = tester.getSize(cluster);
      expect(
        shown(),
        moreOrLessEquals(right.width),
        reason: '⛔전제: at the app\'s size nothing gives way',
      );
      // The transport at the bar's head and its gap: 8.
      final left =
          (folded ? tester.getSize(transport).width + 8 : 0) +
          tester.getSize(floor).width;
      final lastWidth = tester.getSize(last).width;
      final besideTheBar = appTab.width - tester.getRect(bar).width;
      // The bar's padding, the pills' inset and the gap between the groups:
      // 16 + 4 + 8.
      const kept = 28.0;
      Future<void> narrowTo(double barWidth) async {
        final width = barWidth + besideTheBar;
        await tester.binding.setSurfaceSize(Size(width, appTab.height));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'at $width');
      }

      final transportAt = tester.getRect(transport).left;
      await narrowTo(left + right.width + kept + 20);
      expect(
        shown(),
        moreOrLessEquals(right.width),
        reason: 'the right group keeps its size',
      );
      final pills = tester
          .state<ScrollableState>(
            find.descendant(
              of: scrollerOn(bar),
              matching: find.byType(Scrollable),
            ),
          )
          .position;
      expect(pills.maxScrollExtent, greaterThan(0), reason: 'the pills gave');
      expect(
        tester.getRect(floor).right,
        lessThanOrEqualTo(tester.getRect(scrollerOn(bar)).right),
        reason: 'the cut pill shown whole',
      );
      expect(
        tester.getRect(transport).left,
        transportAt,
        reason: 'the transport where it stood',
      );

      // Past the cut pill the right group gives way from its start, its end
      // shown at its end — and the cut pill is still whole IN the strip: the
      // floor counts the inset the pills' scroller stands in.
      await narrowTo(left + right.width + kept - 20);
      expect(
        tester.getRect(floor).right,
        lessThanOrEqualTo(tester.getRect(scrollerOn(bar)).right + 0.01),
        reason: 'the cut pill shown whole in the strip',
      );
      expect(shown(), moreOrLessEquals(right.width - 20));
      expect(
        tester.getRect(last).right,
        moreOrLessEquals(tester.getRect(strip).right),
        reason: 'its fit shown, at its end',
      );
      expect(
        tester.getRect(cluster).left,
        moreOrLessEquals(tester.getRect(strip).left - 20),
        reason: '「오른쪽이 마지막에 남도록」 — hidden from its start',
      );

      if (!folded) {
        // I-228: with no transport in it the bar has room for both floors in
        // a panel 180 wide, the column off it. (A rail goes narrower still:
        // `every_panel_stands_in_the_narrowest_rail_test`.)
        const narrow = 180.0;
        expect(left + lastWidth + kept, lessThan(narrow - besideTheBar));
        await narrowTo(narrow - besideTheBar);
        expect(tester.getSize(last).width, moreOrLessEquals(lastWidth));
        expect(
          tester.getRect(floor).right,
          lessThanOrEqualTo(tester.getRect(scrollerOn(bar)).right + 0.01),
        );
        return;
      }
      // Below both floors, both smaller — each floor and no more.
      await narrowTo(left + lastWidth + kept - 30);
      final shownLast = tester.getRect(last);
      expect(
        shownLast.width,
        lessThan(lastWidth - 0.5),
        reason: 'below the floors the right group is smaller too',
      );
      expect(shown(), moreOrLessEquals(shownLast.width));
      expect(
        tester.getRect(transport).left,
        greaterThanOrEqualTo(tester.getRect(bar).left),
      );
      expect(
        tester.getRect(floor).right,
        lessThanOrEqualTo(tester.getRect(strip).left),
        reason: 'what the left group keeps, whole, before the right group',
      );
      expect(
        tester.getRect(strip).right,
        lessThanOrEqualTo(tester.getRect(bar).right),
      );
    });
  }

  for (final panel in panels) {
    testWidgets('a notify that moves nothing on it builds none of the '
        '${panel.name}\'s transport again — its host keeps it', (
      tester,
    ) async {
      final session = await panel.pumpTab(tester);
      List<Widget> controls() => [
        ...tester.widgetList(
          find.descendant(
            of: byKey(panel.transport),
            matching: find.byType(AppIconButton),
          ),
        ),
        tester.widget(byKey(panel.camera)),
      ];
      final before = controls();
      expect(before.length, greaterThan(3), reason: 'premise: the buttons');

      // A full session notify — the host is built again — that changes
      // nothing the transport shows.
      session.layerSwitches.toggleLayerVisibility(
        session.layers.firstWhere((layer) => layer.kind == LayerKind.se).id,
      );
      await tester.pump();

      final after = controls();
      expect(after.length, before.length);
      for (var i = 0; i < after.length; i += 1) {
        expect(identical(after[i], before[i]), isTrue, reason: 'control $i');
      }
    });
  }

  /// The play button in [transport], as built.
  AppIconButton playOn(WidgetTester tester, String transport) => tester
      .widgetList<AppIconButton>(
        find.descendant(
          of: byKey(transport),
          matching: find.byType(AppIconButton),
        ),
      )
      .firstWhere((button) => button.keyValue == 'playback-play-button');

  for (final panel in panels) {
    testWidgets('a language switch says the ${panel.name}\'s transport in '
        'the new language — the bar seats the transport built for it', (
      tester,
    ) async {
      await pumpApp(tester, const Size(1700, 900));
      await tester.tap(byKey(panel.tab));
      await tester.pumpAndSettle();
      final session = sessionOf(tester);
      final was = session.languageSettings.value;
      addTearDown(() => session.setLanguageSettings(was));
      final said = playOn(tester, panel.transport).tooltip;

      session.setLanguageSettings(
        AppLanguageSettings(
          programLanguage: was.programLanguage == AppLanguage.ko
              ? AppLanguage.en
              : AppLanguage.ko,
        ),
      );
      await tester.pump();

      expect(playOn(tester, panel.transport).tooltip, isNot(said));
    });
  }

  for (final (panel, seek) in [
    (panels[0], (EditorSessionManager s) => s.selectFrameIndex(2)),
    (panels[1], (EditorSessionManager s) => s.selectGlobalFrame(2)),
  ]) {
    testWidgets('the ${panel.name}\'s play button plays from where its '
        'playhead stands', (tester) async {
      final session = await panel.pumpTab(tester);
      seek(session);
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: byKey(panel.transport),
          matching: byKey('playback-play-button'),
        ),
      );
      await tester.pump();

      final playback = session.playbackRig.playback;
      expect(playback.isPlaying, isTrue, reason: '⛔premise: it plays');
      expect(playback.playlistFrame, 2);
      playback.stop();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('a pill row scrolled to its end leaves the transport where it '
      'stands', (tester) async {
    // The timeline as the app lays it out in a 1000 × 900 window (🔬640 ×
    // 396, 2026-10-25).
    await pumpTimelineHost(
      tester,
      createDefaultProject(),
      surface: const Size(640, 396),
    );
    final transport = byKey('playback-transport-activeCut');
    final scroller = scrollerOn(find.byType(TimelineCommandBar));
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: scroller, matching: find.byType(Scrollable)),
        )
        .position;
    expect(
      position.maxScrollExtent,
      greaterThan(0),
      reason: '⛔premise: the pills overflow at this width',
    );
    final pill = find
        .descendant(of: scroller, matching: find.byType(AppIconButton))
        .first;
    final before = tester.getRect(transport);
    final pillBefore = tester.getRect(pill);

    position.jumpTo(position.maxScrollExtent);
    await tester.pump();

    expect(
      tester.getRect(pill).left,
      lessThan(pillBefore.left),
      reason: '⛔liveness: the row scrolled',
    );
    expect(tester.getRect(transport), before);
  });

  testWidgets('the fold keeps the bar, and the transport on it plays', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1700, 900));
    await tester.tap(byKey('floating-bottom-collapse'));
    await tester.pumpAndSettle();

    final session = sessionOf(tester);
    expect(session.playbackRig.playback.isPlaying, isFalse);
    await tester.tap(
      find.descendant(
        of: byKey('playback-transport-activeCut'),
        matching: byKey('playback-play-button'),
      ),
    );
    await tester.pump();
    expect(session.playbackRig.playback.isPlaying, isTrue);
    session.playbackRig.playback.stop();
    await tester.pumpAndSettle();
  });

  // ⛔없다가 생기는 UI: the right group keeps its place with no cut to zoom,
  // and the transport at the bar's start keeps its own.
  testWidgets('with no cut selected, the transport stands where it stands '
      'with one — and the right group too, with nothing to zoom', (
    tester,
  ) async {
    final session = await panels[0].pumpTab(tester);
    final cut = session.repository.requireProject().tracks.first.cuts.first;
    session.repository.updateCutLeadingGap(
      cutId: cut.id,
      leadingGapFrames: 3,
    );
    session.selectCut(cut.id);
    await tester.pumpAndSettle();
    final transport = byKey('playback-transport-activeCut');
    final withACut = tester.getRect(transport);
    final zoomWithACut = tester.getRect(byKey('timeline-zoom-readout'));
    DragValueLabel readout() => tester.widget<DragValueLabel>(
      find.ancestor(
        of: byKey('timeline-zoom-readout'),
        matching: find.byType(DragValueLabel),
      ),
    );
    expect(readout().enabled, isTrue, reason: '⛔premise');

    session.selectGlobalFrame(1);
    await tester.pumpAndSettle();

    expect(session.activeCutOrNull, isNull, reason: '⛔premise: the gap');
    expect(byKey('timeline-empty-no-cut'), findsOneWidget);
    expect(transport, findsOneWidget);
    expect(tester.getRect(transport), withACut);
    expect(tester.getRect(byKey('timeline-zoom-readout')), zoomWithACut);
    expect(readout().enabled, isFalse, reason: 'no cut to zoom');
    expect(
      tester
          .widget<AppIconButton>(
            find.ancestor(
              of: byKey('timeline-zoom-fit-button'),
              matching: find.byType(AppIconButton),
            ),
          )
          .onPressed,
      isNull,
      reason: 'no end line to fit',
    );
  });

  // ↩️It showed its transport and its cluster WHOLE, smaller, until F-463-Q1
  // (유저 2026-10-27): each gave way to a button of its own (15:23, 「묶음
  // 안에서 재생 · 줌이 따로」), then the two as one, down to the
  // transport's first (20:2x), and since F-491 the right group down to its
  // fit — scrolling to the rest. The transport stood at the left group's
  // start then; it is no part of the bar since I-228.
  testWidgets('🚨the storyboard alone in a rail — narrower than its bar\'s '
      'floor, and narrowed to the least it can be — runs nothing over, and '
      'still plays from its transport', (
    tester,
  ) async {
    await pumpApp(tester, const Size(1600, 1000));

    final railId = EditorWorkspace.railGroupId(right: true, slot: 6);
    final freeSlot = railGroupButton(railId);
    final gesture = await tester.startGesture(
      tester.getCenter(panelTabToLift('storyboard')),
    );
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    expect(freeSlot, findsOneWidget, reason: 'premise: the free slot');
    await gesture.moveTo(tester.getCenter(freeSlot));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(StoryboardPanel), findsOneWidget, reason: 'premise');

    // A right rail narrows as its inner edge moves right. The grip runs the
    // group's height beside the panel's own controls, so it is taken where
    // nothing lies over it.
    final grip = byKey('dock-resize-$railId');
    Offset? handle() {
      final rect = tester.getRect(grip);
      final box = tester.renderObject(grip);
      for (var y = rect.top + 4; y < rect.bottom; y += 8) {
        final at = Offset(rect.center.dx, y);
        if (tester
            .hitTestOnBinding(at)
            .path
            .any((entry) => entry.target == box)) {
          return at;
        }
      }
      return null;
    }

    // A rail is narrower than the bar's floor: the right group shows less
    // than itself, the case this pins.
    final transport = byKey('playback-transport-allCuts');
    final itsBar = find.descendant(
      of: find.ancestor(
        of: find.byType(StoryboardPanel),
        matching: find.byType(FramePanelFrame),
      ),
      matching: find.byType(TimelineCommandBar),
    );
    final strip = stripOf(clusterOn(itsBar)).first;
    final group = clusterOn(itsBar);
    // …and narrowed a step at a time down to the least the rail lets it be.
    double barWidth() => tester.getRect(itsBar).width;
    final atFirst = barWidth();
    var was = double.infinity;
    for (var step = 0; step < 80 && barWidth() < was; step += 1) {
      was = barWidth();
      final at = handle();
      expect(at, isNotNull, reason: 'premise: the rail\'s grip is free');
      await tester.dragFrom(
        at!,
        const Offset(4, 0),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'at step $step');
    }
    expect(barWidth(), lessThan(atFirst), reason: '⛔LIVENESS: it narrowed');
    expect(
      tester.getRect(strip).width,
      lessThan(tester.getSize(group).width - 0.5),
      reason: '⛔premise: in a rail the right group gives way',
    );

    final bar = tester.getRect(itsBar);
    final shown = tester.getRect(strip);
    expect(shown.left, greaterThanOrEqualTo(bar.left));
    expect(shown.right, lessThanOrEqualTo(bar.right));

    final session = sessionOf(tester);
    final play = find.descendant(
      of: transport,
      matching: byKey('playback-play-button'),
    );
    await tester.ensureVisible(play);
    await tester.pumpAndSettle();
    await tester.tap(play);
    await tester.pump();
    expect(session.playbackRig.playback.isPlaying, isTrue);
    session.playbackRig.playback.stop();
    await tester.pumpAndSettle();
  });
}
