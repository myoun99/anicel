import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/stopwatch_clock.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/stopwatch_panel.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/comma_button.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/overflow_scrollers.dart';

import '../../helpers/rail_group_button.dart';
import '../../helpers/text_finders.dart';

/// 🗣️I-195 (유저 2026-12-05): 「스톱워치 패널? 콘티작업용? 최대한 심플하면서
/// 프로툴 방식 참고해서」 — a conte timed by acting it out: the counter says
/// the run in 秒+コマ of the project's rate, and 「블록에 적용」 is the
/// working panel's own N코마 (-Q3, 2026-12-08: 「N코마와 똑같이 (컷 블록도
/// 적용)」) given those frames.
void main() {
  Finder key(String keyValue) => find.byKey(ValueKey<String>(keyValue));

  group('the clock', () {
    late Duration now;
    late StopwatchClock clock;
    setUp(() {
      now = Duration.zero;
      clock = StopwatchClock(now: () => now);
    });
    tearDown(() => clock.dispose());

    test('a run goes on from where the last stopped, and a stop holds it', () {
      clock.startOrStop();
      now = const Duration(seconds: 1);
      clock.startOrStop();
      now = const Duration(seconds: 5);
      expect(clock.elapsed, const Duration(seconds: 1));

      clock.startOrStop();
      now = const Duration(milliseconds: 5500);
      expect(clock.running, isTrue);
      expect(clock.elapsed, const Duration(milliseconds: 1500));

      clock.startOrStop();
      now = const Duration(seconds: 9);
      expect(clock.elapsed, const Duration(milliseconds: 1500),
          reason: 'a second stop keeps what the first banked');
    });

    test('a lap is the time run when it is pressed — none while stopped — '
        'and a reset takes the run and its laps', () {
      clock.lap();
      expect(clock.laps, isEmpty, reason: 'nothing runs, so no lap');

      clock.startOrStop();
      now = const Duration(seconds: 1);
      clock.lap();
      now = const Duration(milliseconds: 1500);
      clock.lap();
      expect(clock.laps, const [
        Duration(seconds: 1),
        Duration(milliseconds: 1500),
      ]);

      clock.reset();
      expect(clock.running, isFalse);
      expect(clock.elapsed, Duration.zero);
      expect(clock.laps, isEmpty);
    });
  });

  group('the panel', () {
    late Duration now;
    late StopwatchClock clock;
    late ProjectFrameRate rate;
    late ValueNotifier<bool> canApply;
    late List<int> applied;
    setUp(() {
      now = Duration.zero;
      clock = StopwatchClock(now: () => now);
      rate = ProjectFrameRate.fps24;
      canApply = ValueNotifier(true);
      applied = [];
    });
    tearDown(() {
      clock.dispose();
      canApply.dispose();
    });

    Future<void> mount(WidgetTester tester, {double height = 320}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 260,
                height: height,
                child: StopwatchPanel(
                  clock: clock,
                  rate: () => rate,
                  gates: canApply,
                  canApply: () => canApply.value,
                  onApply: applied.add,
                ),
              ),
            ),
          ),
        ),
      );
    }

    bool lit(WidgetTester tester, String keyValue) =>
        tester.widget<AppIconButtonFace>(key(keyValue)).onPressed != null;

    String counter(WidgetTester tester) =>
        tester.widget<Text>(key('stopwatch-counter')).data!;

    /// A run of [length] from nothing, stopped.
    Future<void> runFor(WidgetTester tester, Duration length) async {
      await tester.tap(key('stopwatch-run-button'));
      now += length;
      await tester.tap(key('stopwatch-run-button'));
      await tester.pump();
    }

    testWidgets('the counter says the run as every length is said, at the '
        "project's rate", (tester) async {
      await mount(tester);
      expect(counter(tester), '0+0');

      await runFor(tester, const Duration(milliseconds: 1500));
      expect(counter(tester), '1+12');

      rate = const ProjectFrameRate.integer(30);
      await mount(tester);
      await tester.pump();
      expect(counter(tester), '1+15');
    });

    testWidgets('「블록에 적용」 gives the frames the counter shows, and is dark '
        'with no block to give them to', (tester) async {
      await mount(tester);
      expect(lit(tester, 'stopwatch-apply-button'), isFalse,
          reason: 'nothing run, nothing to give');

      await runFor(tester, const Duration(milliseconds: 1500));
      await tester.tap(key('stopwatch-apply-button'));
      expect(applied, [36]);

      canApply.value = false;
      await tester.pump();
      expect(lit(tester, 'stopwatch-apply-button'), isFalse);
      canApply.value = true;
      await tester.pump();
      expect(lit(tester, 'stopwatch-apply-button'), isTrue);
    });

    testWidgets('🚨a run from nothing lights reset and 「블록에 적용」 as it '
        'starts — the row hears no frame pass — and a press gives the time '
        'as it stands', (tester) async {
      await mount(tester);
      await tester.tap(key('stopwatch-run-button'));
      await tester.pump();
      expect(lit(tester, 'stopwatch-reset-button'), isTrue);
      expect(lit(tester, 'stopwatch-apply-button'), isTrue);

      await tester.tap(key('stopwatch-apply-button'));
      expect(applied, isEmpty, reason: 'inside the first frame: none to give');

      now = const Duration(seconds: 1);
      await tester.tap(key('stopwatch-apply-button'));
      expect(applied, [24]);
      expect(clock.running, isTrue, reason: 'giving the time stops nothing');
    });

    testWidgets('its floor holds the counter, its buttons and a lap', (
      tester,
    ) async {
      await mount(tester, height: StopwatchPanel.minContentHeight);
      await tester.tap(key('stopwatch-run-button'));
      await tester.pump();
      now = const Duration(seconds: 1);
      await tester.tap(key('stopwatch-lap-button'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      final panel = tester.getRect(find.byType(StopwatchPanel));
      expect(
        tester.getRect(key('stopwatch-lap-1')).bottom,
        lessThanOrEqualTo(panel.bottom),
      );
      clock.reset();
    });

    testWidgets('the laps stand where they were kept for, newest first, each '
        'its own length', (tester) async {
      await mount(tester);
      final apply = tester.getTopLeft(key('stopwatch-apply-button'));

      await tester.tap(key('stopwatch-run-button'));
      await tester.pump();
      now = const Duration(seconds: 1);
      await tester.tap(key('stopwatch-lap-button'));
      now = const Duration(milliseconds: 1500);
      await tester.tap(key('stopwatch-lap-button'));
      await tester.tap(key('stopwatch-run-button'));
      await tester.pump();

      expect(tester.getTopLeft(key('stopwatch-apply-button')), apply,
          reason: '⛔없다가 생기는 UI: the laps take no room from the row');
      expect(
        tester.getTopLeft(key('stopwatch-lap-2')).dy,
        lessThan(tester.getTopLeft(key('stopwatch-lap-1')).dy),
      );
      Iterable<String> said(String lap) => tester
          .widgetList<Text>(
            find.descendant(of: key(lap), matching: find.anyText()),
          )
          .map((text) => text.data!);
      expect(said('stopwatch-lap-1'), ['1', '1+0']);
      expect(said('stopwatch-lap-2'), ['2', '0+12']);

      await tester.tap(key('stopwatch-reset-button'));
      await tester.pump();
      expect(key('stopwatch-lap-1'), findsNothing);
      expect(counter(tester), '0+0');
    });
  });

  testWidgets('in the app: the stopwatch rides the onion\'s group, and its '
      '「블록에 적용」 is the timeline\'s N코마 — the block it stands on takes '
      'the frames, and it is dark where 1코마 is', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    await tester.tap(railGroupButton('rail-R4'));
    await tester.pumpAndSettle();
    final tab = key('panel-tab-${EditorWorkspace.stopwatchTabId}');
    await tester.ensureVisible(tab);
    await tester.pumpAndSettle();
    await tester.tap(tab);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<OverflowScrollers>(
            find.ancestor(
              of: find.byType(StopwatchPanel),
              matching: find.byType(OverflowScrollers),
            ),
          )
          .minHeight,
      StopwatchPanel.minContentHeight,
      reason: 'a group shorter than the panel scrolls it on its floor, '
          'never squeezes it under',
    );

    // A row is born with its first cel (F-211): the paper past it is empty.
    final firstCel = session.activeLayer!.timeline[0]!;
    session.selectFrameIndex(firstCel.length!);
    await tester.pumpAndSettle();

    await tester.tap(key('stopwatch-run-button'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 250)),
    );
    await tester.tap(key('stopwatch-run-button'));
    await tester.pumpAndSettle();
    final panel = tester.widget<StopwatchPanel>(find.byType(StopwatchPanel));
    final frames = session.projectSettings.projectFrameRate.frameAtElapsed(
      panel.clock.elapsed,
    );
    expect(frames, greaterThanOrEqualTo(2), reason: 'premise: a real run');

    bool lit(String keyValue) =>
        tester.widget<AppIconButtonFace>(key(keyValue)).onPressed != null;
    bool commaLit() =>
        tester
            .widget<CommaButton>(key('set-comma-1-button'))
            .onPressed !=
        null;
    // Measured on empty paper, so the run's length — a busy machine's
    // seconds included — decides nothing the paper shows.
    expect(commaLit(), isFalse, reason: 'premise: empty paper');
    expect(lit('stopwatch-apply-button'), isFalse);

    // The storyboard touched: its own N코마 answers now — the cut's block
    // takes one too (-Q3) — and a touch notifies nothing.
    session.standing.claimStoryboardRow();
    await tester.pump();
    expect(
      workingPanelContextOf(session).canSetComma,
      isTrue,
      reason: 'premise: the storyboard stands on a block',
    );
    expect(lit('stopwatch-apply-button'), isTrue);

    // Back on the timeline, the first cel under the playhead takes them.
    session.standing.claimTimelineRow();
    session.selectFrameIndex(0);
    await tester.pumpAndSettle();
    expect(commaLit(), isTrue);
    expect(lit('stopwatch-apply-button'), isTrue);

    await tester.tap(key('stopwatch-apply-button'));
    await tester.pumpAndSettle();
    expect(session.activeLayer!.timeline[0]!.length, frames);

    await tester.tap(key('stopwatch-reset-button'));
    await tester.pumpAndSettle();
  });
}
