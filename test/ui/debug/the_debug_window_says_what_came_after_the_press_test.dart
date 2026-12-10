import 'dart:ui' show FrameTiming;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/press_aftermath.dart';
import 'package:anicel/src/ui/debug/debug_window.dart';
import 'package:anicel/src/ui/debug/frame_stats.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';
import 'package:anicel/src/ui/diagnostics/memory_census.dart';

import '../../helpers/app_faces.dart';

/// H121 · F-642 (검증/서피스 2026-12-04): what came after the newest press
/// ([PressAftermath]) is counted with the debug window shut, and the
/// window — opened after — writes it, its rows there before any was heard,
/// and its copy button takes them.
void main() {
  testWidgets('the window writes what came after the press: its rows at the '
      'first reading, and a hearing since at the next — and the copy takes '
      'them', (tester) async {
    await loadTheAppFaces();
    FrameStats.install();
    PressAftermath.debugMicros = () => 0;
    PressAftermath.forget();
    addTearDown(() {
      PressAftermath.debugMicros = null;
      PressAftermath.forget();
      FrameStats.reset();
      MeasurementMode.reset();
    });
    Finder said(Pattern words) => find.descendant(
      of: find.byKey(DebugWindow.linesKey),
      matching: find.textContaining(words),
    );

    await tester.pumpWidget(
      const MaterialApp(home: DebugWindowHost(child: SizedBox())),
    );
    MeasurementMode.debugWindow.value = true;
    await tester.pump();
    expect(said(PressAftermath.lines().first), findsOneWidget);
    expect(said(RegExp(r'^ —$')), findsOneWidget, reason: 'no press yet');

    PressAftermath.pressed();
    _theSeatLanding();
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
    expect(said(' +0 changed  _theSeatLanding'), findsOneWidget);
  });

  test('the copy takes the press\'s rows with the rest', () {
    const rows = ['PRESS  after it, ms  by', ' +1152 changed  _seat'];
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
      stroke: [],
      press: rows,
      caught: [],
    );
    expect(everyLine(reading), containsAllInOrder(rows));
  });
}

void _theSeatLanding() => PressAftermath.heard(PressHeard.changed);
