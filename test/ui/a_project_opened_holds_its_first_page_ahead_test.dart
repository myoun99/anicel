import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/drawing_engines.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/ui/home_page.dart';

import '../helpers/poll_until.dart';

/// 🗣️A PROJECT OPENED HOLDS ITS POOL'S FIRST PAGE AHEAD OF ITS FIRST STROKE
/// (유저 2026-12-14, card the-start-of-every-stroke-stalls-on-the-galaxy-
/// tab: 「미리만들기 대가 24mb쓰는거정도는 문제없어보이는데」): the app's
/// ledger has the page made as the project opens
/// ([EngineTileLedger.aProjectOpens]), and again where a closed project's
/// pages were given back while one stays open.
void main() {
  setUpAll(openAppGpuEngine);

  testWidgets('a project opened has the ledger\'s pool make a page ahead of '
      'the first store', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();

    final made = await tester.runAsync(
      () => pollUntil(
        () => (EngineTileLedger.opened?.pool.aheadBytes ?? 0) > 0,
      ),
    );
    expect(made, isTrue, reason: 'no page was made ahead as it opened');
  });

  test('a closed project\'s pages given back, the one still open has its '
      'first page made ahead again', () async {
    final pool = EngineTileLedger.instance.pool;
    EngineTileLedger.aProjectOpens();
    addTearDown(EngineTileLedger.aProjectCloses);
    expect(
      await pollUntil(() => pool.aheadBytes > 0),
      isTrue,
      reason: '⛔premise: the open project\'s page',
    );

    DrawingEngines.respondToMemoryPressure();
    expect(pool.aheadBytes, 0, reason: '⛔premise: given back with the rest');

    DrawingEngines.aProjectClosed();
    expect(
      await pollUntil(() => pool.aheadBytes > 0),
      isTrue,
      reason: 'the project still open has no page ahead again',
    );
  });
}
