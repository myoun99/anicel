import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show FrameTiming;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/ui/debug/debug_window.dart';
import 'package:anicel/src/ui/debug/frame_stats.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';
import 'package:anicel/src/ui/diagnostics/memory_census.dart';

import '../../helpers/app_faces.dart';

/// F-627 (브러시/렌더링 2026-12-01 04:53 · 관제 04:55): a Galaxy Tab's driver
/// billed 0.8 to 1.2 GB past what the app's census counted of its own, and
/// nothing said how much of it was the engine's allocator's — the blocks it
/// takes whole and hands out of. The engine says them (rust/src/device.rs
/// `gpu_engine_blocks` pins what), and the debug window's row reads it.
void main() {
  test('the row says what the allocator took, what of it is handed out, '
      'what is not, and in how many blocks — and stands saying none where '
      'none was said', () {
    expect(blocksLine(null), 'GPU blocks  —');
    expect(
      blocksLine((
        reserved: 768 << 20,
        allocated: (401 << 20) + (1 << 19),
        blocks: 5,
        views: null,
      )),
      'GPU blocks  taken 768.0 MB  handed out 401.5  unused 366.5  in 5',
    );
  });

  test("the engine's row says the most the shaders' heap has given out at "
      'once of all it holds — and none where none was said: no blocks '
      'read, a device that makes no such heap', () {
    expect(viewsWords(null), 'views —');
    expect(
      viewsWords((reserved: 0, allocated: 0, blocks: 0, views: null)),
      'views —',
    );
    expect(
      viewsWords((
        reserved: 0,
        allocated: 0,
        blocks: 0,
        views: (most: 100, held: 65536),
      )),
      'views 100/65536',
    );
  });

  test('the memory column holds the row, saying what its reading has — and '
      'the copy button takes it with the rest', () {
    const DebugReading reading = (
      stats: null,
      census: MemoryCensus(
        footprintBytes: 0,
        items: [],
        gpuMemoryIsRam: false,
        videoMemory: null,
      ),
      blocks: (
        reserved: 64 << 20,
        allocated: 16 << 20,
        blocks: 1,
        views: (most: 7, held: 65536),
      ),
      stages: null,
      clocked: false,
      paths: [],
      engine: [],
      budgets: [],
      stroke: [],
      press: [],
      caught: [],
    );
    const row = 'GPU blocks  taken 64.0 MB  handed out 16.0  unused 48.0  in 1';
    expect(memoryColumnLines(reading), contains(row));
    expect(everyLine(reading), contains(row));
  });

  test('an engine says its blocks an ask behind: none before one was read, '
      'then all it took and what of it is handed out — what was made since '
      'among it', () async {
    final engine = GpuEngine.onFirstAdapter();
    addTearDown(engine.close);
    expect(engine.allocatorBlocks, isNull, reason: 'none was read yet');
    await engine.done();
    final before = engine.allocatorBlocks;
    // D3D12's and Vulkan's allocators keep the account; Metal's keeps none.
    if (Platform.isMacOS || Platform.isIOS) {
      expect(before, isNull);
      return;
    }
    expect(before, isNotNull, reason: 'the read the first ask began');
    expect(before!.blocks, greaterThan(0));
    expect(before.reserved, greaterThanOrEqualTo(before.allocated));

    const side = 1024;
    final picture = GpuStampPicture(
      engine,
      Uint8List(side * side * 4),
      side,
      side,
    );
    expect(
      engine.allocatorBlocks!.allocated,
      lessThan(before.allocated + side * side * 4),
      reason: 'an ask says what the ask before it read — the picture made '
          'since is not among it till the next',
    );
    await engine.done();
    final after = engine.allocatorBlocks!;
    expect(picture, isNotNull, reason: 'held till the read');
    expect(
      after.allocated - before.allocated,
      greaterThanOrEqualTo(side * side * 4),
      reason: 'the picture made since is among what is handed out',
    );
    expect(after.reserved, greaterThanOrEqualTo(after.allocated));
    expect(after.blocks, greaterThanOrEqualTo(before.blocks));
  });

  // Last: the app's engine, once open, stays open for every test after.
  testWidgets("the window reads the row of the app's engine: none said at "
      'its first reading, which asks, and what the engine took at the '
      'next', (tester) async {
    await loadTheAppFaces();
    FrameStats.install();
    addTearDown(() {
      FrameStats.reset();
      MeasurementMode.reset();
    });
    final engine = (await tester.runAsync(openAppGpuEngine))!;
    Finder said(Pattern words) => find.descendant(
      of: find.byKey(DebugWindow.linesKey),
      matching: find.textContaining(words),
    );

    await tester.pumpWidget(
      const MaterialApp(home: DebugWindowHost(child: SizedBox())),
    );
    MeasurementMode.debugWindow.value = true;
    await tester.pump();
    expect(said('GPU blocks  —'), findsOneWidget, reason: 'none read yet');

    await tester.runAsync(engine.done);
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
    expect(
      said(
        Platform.isMacOS || Platform.isIOS
            ? 'GPU blocks  —'
            : 'GPU blocks  taken ',
      ),
      findsOneWidget,
      reason: 'the read the first reading began',
    );
    expect(
      said(RegExp('^ENGINE  .*  views ')),
      findsOneWidget,
      reason: "the engine's row says its heap of views",
    );
    if (Platform.isWindows) {
      expect(said(RegExp(r'  views \d+/65536$')), findsOneWidget);
    }
  });
}
