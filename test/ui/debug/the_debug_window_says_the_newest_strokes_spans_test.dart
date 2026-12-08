import 'dart:ui' show FrameTiming;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/stroke_by_the_span.dart';
import 'package:anicel/src/ui/debug/debug_window.dart';
import 'package:anicel/src/ui/debug/frame_stats.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';
import 'package:anicel/src/ui/diagnostics/memory_census.dart';

import '../../helpers/app_faces.dart';

/// Card the-first-stroke-on-a-cel-just-moved-to-stalls-a-fifth-of-a-second
/// (검증/서피스 2026-12-01 21:38): a line stood at a quarter till its pen
/// lifted only while this window was shut. What the newest stroke did by
/// the span is counted with it shut ([StrokeByTheSpan]), and the window —
/// opened after — writes it down, and its copy button takes it.
void main() {
  test('the memory column holds the newest stroke\'s rows as its reading '
      'has them — and the copy button takes them with the rest', () {
    const rows = ['STROKE  by 50 ms  lift 603 ms', ' points 66.'];
    const DebugReading reading = (
      stats: null,
      census: MemoryCensus(
        footprintBytes: 0,
        items: [],
        gpuMemoryIsRam: false,
        videoMemory: null,
      ),
      blocks: null,
      stages: null,
      clocked: false,
      paths: [],
      engine: [],
      budgets: [],
      stroke: rows,
      press: [],
      caught: [],
    );
    expect(memoryColumnLines(reading), containsAllInOrder(rows));
    expect(everyLine(reading), containsAllInOrder(rows));
  });

  testWidgets('the window writes what was counted with it shut: every row '
      'at its first reading, and what a stroke pressed since did at the '
      'next', (tester) async {
    await loadTheAppFaces();
    FrameStats.install();
    const pressedAt = 4000000;
    StrokeByTheSpan.debugMicros = () => pressedAt;
    StrokeByTheSpan.forget();
    addTearDown(() {
      StrokeByTheSpan.debugMicros = null;
      StrokeByTheSpan.forget();
      FrameStats.reset();
      MeasurementMode.reset();
    });
    Finder said(Pattern words) => find.descendant(
      of: find.byKey(DebugWindow.linesKey),
      matching: find.textContaining(words),
    );

    // Counted with the window shut.
    StrokeByTheSpan.pressed();
    StrokeByTheSpan.did(StrokeDid.waited, 3);
    await tester.pumpWidget(
      const MaterialApp(home: DebugWindowHost(child: SizedBox())),
    );
    MeasurementMode.debugWindow.value = true;
    await tester.pump();
    expect(said('STROKE  by 50 ms  lift —'), findsOneWidget);
    expect(
      said(' waited 3${'.' * (StrokeByTheSpan.spans - 1)}'),
      findsOneWidget,
      reason: 'what was counted before the window opened',
    );
    for (final what in StrokeDid.values) {
      expect(
        said(
          RegExp(
            '^ ${what.row.padRight(7)}[.0-9+]{${StrokeByTheSpan.spans}}\$',
          ),
        ),
        findsOneWidget,
        reason: 'a row of its own, whatever was counted: ${what.name}',
      );
    }

    StrokeByTheSpan.pressed();
    StrokeByTheSpan.did(StrokeDid.held, 2);
    StrokeByTheSpan.lifted();
    // A reading is taken as the statistics publish: one frame told.
    FrameStats.debugFeed(<FrameTiming>[
      FrameTiming(
        vsyncStart: 0,
        buildStart: 0,
        buildFinish: 1000,
        rasterStart: 1000,
        rasterFinish: 2000,
        rasterFinishWallTime: 2000,
      ),
    ]);
    FrameStats.publish();
    await tester.pump();
    expect(said('STROKE  by 50 ms  lift 0 ms'), findsOneWidget);
    expect(
      said(' held   2${'.' * (StrokeByTheSpan.spans - 1)}'),
      findsOneWidget,
    );
    expect(
      said(' waited ${'.' * StrokeByTheSpan.spans}'),
      findsOneWidget,
      reason: 'a press counts anew',
    );
  });
}
