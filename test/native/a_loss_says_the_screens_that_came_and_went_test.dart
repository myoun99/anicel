import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/screen_texture.dart';

/// 🗣️유저 2026-12-01 (card a-conte-scrub-over-a-cut-ol-reset-the-gpu-driver-
/// on-the-main-pc): 「코드보고도 원인 진단가능하다고 생각하니 그런부분 알아서
/// 해줘」 — the driver reset as a scrub reached an O.L, and the file the loss
/// left said nothing of the screens. 🔬A Surface opened and freed a screen
/// at every frame there (검증 12-01 04:17): a loss now says how many stand
/// open, how many came and went in all and in the two seconds before, and
/// when the newest of each was — on the clock the engine's submits are
/// told by.
void main() {
  final line = RegExp(
    r'^screens open=(-?\d+) bytes=(\d+) opened=(\d+) freed=(\d+) '
    r'in-2s opened=(\d+) freed=(\d+) '
    r'last-opened=(\d+|—) last-freed=(\d+|—)$',
  );

  /// The numbers of [said], in the line's order; a `—` is null.
  List<int?> numbersOf(String said) {
    final match = line.firstMatch(said);
    expect(match, isNotNull, reason: said);
    return [for (var i = 1; i <= 8; i++) int.tryParse(match![i]!)];
  }

  test('with no engine open the app still says its screens', () {
    final lines = appGpuEngineLossLines;
    expect(lines.first, 'engine none open', reason: '⛔premise: none open');
    expect(lines, hasLength(2));
    expect(line.hasMatch(lines.last), isTrue, reason: lines.last);
  });

  test('a screen opened and one freed are counted, in all and in the two '
      'seconds before, each with the moment of the newest', () async {
    final engine = GpuEngine.onFirstAdapter();
    addTearDown(engine.close);
    final surfaces = [
      for (var i = 0; i < 2; i++) ScreenTexture.surfaceOf(engine, 64, 32),
    ];
    addTearDown(() {
      for (final surface in surfaces) {
        surface.free();
      }
    });
    final before = numbersOf(ScreenTexture.lossLine);
    final from = DateTime.now().microsecondsSinceEpoch;

    final first = ScreenTexture.debugOnSurface(surfaces[0]);
    final second = ScreenTexture.debugOnSurface(surfaces[1]);
    await first.free();
    final to = DateTime.now().microsecondsSinceEpoch;
    addTearDown(second.free);

    final after = numbersOf(ScreenTexture.lossLineAt(to));
    expect(after[0], before[0]! + 1, reason: 'open: two came, one went');
    expect(after[1], before[1]! + 64 * 32 * 4, reason: 'the bytes of one');
    expect(after[2], before[2]! + 2, reason: 'opened in all');
    expect(after[3], before[3]! + 1, reason: 'freed in all');
    expect(after[4], greaterThanOrEqualTo(2), reason: 'opened in 2 s');
    expect(after[5], greaterThanOrEqualTo(1), reason: 'freed in 2 s');
    expect(after[6], inInclusiveRange(from, to), reason: 'last opened');
    expect(after[7], inInclusiveRange(from, to), reason: 'last freed');

    // 🧪Past two seconds none of them is in the two seconds before, and
    // the rest stands as it was.
    final later = numbersOf(ScreenTexture.lossLineAt(to + 2000001));
    expect(later.sublist(4, 6), [0, 0]);
    expect(later.sublist(0, 4), after.sublist(0, 4));
    expect(later.sublist(6), after.sublist(6));
  });

  test("the app's engine says its screens after its submits", () async {
    final engine = appGpuEngine;
    addTearDown(() => engine.debugLose(forMemory: true));
    addTearDown(letTheGoneAppGpuEngineGo);
    final lines = appGpuEngineLossLines;
    expect(lines.first, startsWith('engine gone=false'));
    expect(line.hasMatch(lines.last), isTrue, reason: lines.last);
    expect(
      lines.where(line.hasMatch),
      hasLength(1),
      reason: 'once, after what it had sent',
    );
  });
}
