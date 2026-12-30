import 'dart:io';

import 'package:anicel/src/core/stopwatch_clock.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panels/stopwatch_panel.dart';
import 'package:anicel/src/ui/panels/workspace_layout_store.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/panel_sill.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/settings_flyout.dart';
import '../../helpers/settle_async.dart';

/// 🗣️I-195-Q2 (유저 2026-12-08): 「Avid Pro Tools 의 Big Counter 처럼」 — the
/// option taken: 「패널 크기에 맞춰 커지는 큰 숫자. 단위를 고른다(秒+コマ ·
/// 프레임 수 · 타임코드), 기본은 秒+コマ」.
void main() {
  Finder key(String keyValue) => find.byKey(ValueKey<String>(keyValue));
  final counter = key('stopwatch-counter');
  String said(WidgetTester tester) => tester.widget<Text>(counter).data!;

  test('a timecode is hours, minutes, seconds and frames, at the base', () {
    expect(timecodeLabel(0, 24), '00:00:00:00');
    expect(timecodeLabel(51, 24), '00:00:02:03');
    expect(timecodeLabel(((3600 + 23 * 60 + 45) * 30) + 7, 30), '01:23:45:07');
  });

  group('the panel', () {
    late Duration now;
    late StopwatchClock clock;
    setUp(() {
      now = Duration.zero;
      clock = StopwatchClock(now: () => now);
    });
    tearDown(() => clock.dispose());

    Future<void> mount(
      WidgetTester tester, {
      StopwatchUnit unit = StopwatchUnit.secondsPlusFrames,
      Size size = const Size(260, 320),
    }) => tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox.fromSize(
              size: size,
              child: StopwatchPanel(
                clock: clock,
                rate: () => ProjectFrameRate.fps24,
                unit: unit,
                gates: clock,
                canApply: () => true,
                onApply: (_) {},
              ),
            ),
          ),
        ),
      ),
    );

    /// The clock stopped at [frames], from where it stood.
    void stopAt(int frames) {
      clock
        ..reset()
        ..startOrStop();
      now += Duration(microseconds: (frames * 1000000 / 24).ceil());
      clock.startOrStop();
    }

    testWidgets('the counter and its laps are said in the unit', (
      tester,
    ) async {
      clock.startOrStop();
      now = const Duration(milliseconds: 1500);
      clock
        ..lap()
        ..startOrStop();
      for (final (unit, words) in [
        (StopwatchUnit.secondsPlusFrames, '1+12'),
        (StopwatchUnit.frames, '36'),
        (StopwatchUnit.timecode, '00:00:01:12'),
      ]) {
        await mount(tester, unit: unit);
        expect(said(tester), words);
        expect(
          find.descendant(of: key('stopwatch-lap-1'), matching: find.text(words)),
          findsOneWidget,
          reason: '$unit',
        );
      }
    });

    testWidgets('🎯the counter is as big as the panel lets it be, and the '
        'buttons and the laps keep their room', (tester) async {
      Future<Rect> at(Size size, StopwatchUnit unit) async {
        await mount(tester, unit: unit, size: size);
        expect(tester.takeException(), isNull);
        final box = tester.getRect(counter);
        final panel = Offset.zero & size;
        expect(panel.contains(box.topLeft), isTrue, reason: '$unit in $size');
        expect(
          panel.contains(box.bottomRight),
          isTrue,
          reason: '$unit in $size',
        );
        final row = tester.getRect(key('stopwatch-run-button'));
        expect(box.bottom, lessThanOrEqualTo(row.top));
        expect(row.bottom, lessThanOrEqualTo(size.height - 20));
        return box;
      }

      for (final unit in StopwatchUnit.values) {
        final small = await at(const Size(200, 400), unit);
        final large = await at(const Size(600, 800), unit);
        expect(
          large.height,
          greaterThan(small.height * 2.5),
          reason: '$unit: three times as wide',
        );
        // Wide and low, it is the height that holds it.
        final low = await at(const Size(1200, 260), unit);
        expect(low.height, greaterThan(100), reason: '$unit');
        // Narrow and tall, its figures' own height: nothing left empty
        // between them and the buttons.
        final tall = await at(const Size(300, 1400), unit);
        expect(
          tester.getRect(key('stopwatch-run-button')).top - tall.bottom,
          lessThan(24),
          reason: '$unit',
        );
        // The floor the dock states.
        await at(const Size(160, StopwatchPanel.minContentHeight), unit);
      }
    });

    testWidgets('a figure gained moves none of the others', (tester) async {
      Future<Rect> showing(int frames, String words, StopwatchUnit unit) async {
        stopAt(frames);
        await mount(tester, unit: unit);
        await tester.pump();
        expect(said(tester), words, reason: '⛔premise');
        return tester.getRect(counter);
      }

      const plus = StopwatchUnit.secondsPlusFrames;
      expect(
        (await showing(9, '0+9', plus)).left,
        moreOrLessEquals((await showing(10, '0+10', plus)).left, epsilon: .01),
      );
      expect(
        (await showing(9 * 24, '9+0', plus)).right,
        moreOrLessEquals(
          (await showing(10 * 24, '10+0', plus)).right,
          epsilon: .01,
        ),
      );
      const count = StopwatchUnit.frames;
      expect(
        (await showing(99, '99', count)).right,
        moreOrLessEquals(
          (await showing(100, '100', count)).right,
          epsilon: .01,
        ),
      );
    });
  });

  testWidgets('in the app: its ⋮ picks the unit, the layout file keeps it, and '
      'a workspace reset brings 秒+コマ back', (tester) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('stopwatch_unit'),
    ))!;
    deleteAfterSessionEnds(directory);
    final store = WorkspaceLayoutStore(
      filePath: '${directory.path}/workspace_layout.json',
    );
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Future<void> pumpHome() async {
      await tester.pumpWidget(
        MaterialApp(theme: buildAppTheme(), home: HomePage(layoutStore: store)),
      );
      await tester.pumpAndSettle();
    }

    Future<void> showStopwatch() async {
      final tab = key('panel-tab-${EditorWorkspace.stopwatchTabId}');
      await tester.ensureVisible(tab);
      await tester.pumpAndSettle();
      await tester.tap(tab);
      await tester.pumpAndSettle();
    }

    await pumpHome();
    await showStopwatch();
    expect(said(tester), '0+0');
    // What the tab's own showing saves is through before the pick.
    Object? saved;
    Future<void> savedAs(String unit) async {
      await tester.pump(const Duration(milliseconds: 900));
      await settleAsync(tester, () async {
        final payload = await tester.runAsync<Map<String, Object?>?>(
          store.load,
        );
        saved = payload?['stopwatchUnit'];
        return saved == unit;
      });
    }

    await savedAs('secondsPlusFrames');
    expect(saved, 'secondsPlusFrames', reason: '⛔premise');
    await pickPanelSetting(tester, 'stopwatch', 'stopwatch-unit-timecode');
    expect(said(tester), '00:00:00:00');
    final row = await readPanelSetting(
      tester,
      'stopwatch',
      'stopwatch-unit-timecode',
    );
    expect(row.selected, isTrue);

    await savedAs('timecode');
    expect(saved, 'timecode', reason: 'the pick is the change that saved');

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpHome();
    if (counter.evaluate().isEmpty) {
      await showStopwatch();
    }
    await settleAsync(tester, () => said(tester) == '00:00:00:00');
    expect(said(tester), '00:00:00:00', reason: 'a restart keeps it');

    await tapPanelsDrawerRow(tester, 'menu-window-reset-layout');
    if (counter.evaluate().isEmpty) {
      await showStopwatch();
    }
    expect(said(tester), '0+0');
  });
}
