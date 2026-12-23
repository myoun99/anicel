import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/out_of_flutters_hands.dart';
import 'package:anicel/src/native/screen_texture.dart';

/// 🗣️유저 2026-12-01 (card a-conte-scrub-over-a-cut-ol-reset-the-gpu-driver-
/// on-the-main-pc): 「코드보고도 원인 진단가능하다고 생각하니 그런부분 알아서
/// 해줘」 — the driver reset as a scrub reached an O.L, and the file the loss
/// left said nothing of the screens. 🔬A Surface opened and freed a screen
/// at every frame there (검증 12-01 04:17): a loss now says how many stand
/// open, how many came and went in all, and when each of the newest came,
/// went and had its surfaces freed — on the clock the engine's submits are
/// told by. ↩️It said how many there were in the two seconds before the
/// line, which is written seconds after the driver's error (12-23).
void main() {
  final line = RegExp(
    r'^screens open=(-?\d+) bytes=(\d+) '
    r'surfaces-going=\d+ opened=(\d+) freed=(\d+) '
    r'opened-at=([\d,]+|—) freed-at=([\d,]+|—) '
    r'surfaces-freed-at=([\d,]+|—)$',
  );

  RegExpMatch partsOf(String said) {
    final match = line.firstMatch(said);
    expect(match, isNotNull, reason: said);
    return match!;
  }

  /// The four numbers of [said], in the line's order.
  List<int> numbersOf(String said) => [
    for (var i = 1; i <= 4; i++) int.parse(partsOf(said)[i]!),
  ];

  /// The three rows of moments of [said], in the line's order: a `—` is
  /// none.
  List<List<int>> momentsOf(String said) => [
    for (var i = 5; i <= 7; i++)
      [
        if (partsOf(said)[i] != '—')
          for (final at in partsOf(said)[i]!.split(',')) int.parse(at),
      ],
  ];

  test('with no engine open the app still says its screens', () {
    final lines = appGpuEngineLossLines;
    expect(lines.first, 'engine none open', reason: '⛔premise: none open');
    expect(lines, hasLength(2));
    expect(line.hasMatch(lines.last), isTrue, reason: lines.last);
  });

  test('a screen opened and one freed are counted, each with the moment it '
      'came or went', () async {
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

    final after = numbersOf(ScreenTexture.lossLine);
    expect(after[0], before[0] + 1, reason: 'open: two came, one went');
    expect(after[1], before[1] + 64 * 32 * 4, reason: 'the bytes of one');
    expect(after[2], before[2] + 2, reason: 'opened in all');
    expect(after[3], before[3] + 1, reason: 'freed in all');

    final [opened, freed, _] = momentsOf(ScreenTexture.lossLine);
    int since(List<int> at) =>
        at.where((micros) => micros >= from && micros <= to).length;
    expect(since(opened), 2, reason: 'when each of the two came');
    expect(since(freed), 1, reason: 'when the one went');
  });

  test('the newest moments alone are said, oldest first', () async {
    final engine = GpuEngine.onFirstAdapter();
    addTearDown(engine.close);
    final surface = ScreenTexture.surfaceOf(engine, 64, 32);
    addTearDown(surface.free);
    for (var i = 0; i < momentsKept + 3; i++) {
      await ScreenTexture.debugOnSurface(surface).free();
    }
    for (final at in momentsOf(ScreenTexture.lossLine).take(2)) {
      expect(at, hasLength(momentsKept));
      expect(at, [...at]..sort());
    }
  });

  testWidgets('surfaces out of Flutter\'s hands are said freed at the moment '
      'they are, not as they are let go of', (tester) async {
    final engine = GpuEngine.onFirstAdapter();
    addTearDown(engine.close);
    final surface = ScreenTexture.surfaceOf(engine, 64, 32);
    final before = surfacesFreedAt.length;

    final freed = outOfFluttersHands(const [], [surface]);
    expect(surfacesGoing, 1, reason: '⛔premise: on its way');
    expect(surfacesFreedAt, hasLength(before));

    await tester.pump();
    await freed;
    expect(surfacesGoing, 0);
    expect(surfacesFreedAt, hasLength(before + 1));
    expect(
      momentsOf(ScreenTexture.lossLine).last,
      surfacesFreedAt,
      reason: 'and the line says it',
    );

    await outOfFluttersHands(const [], const []);
    expect(
      surfacesFreedAt,
      hasLength(before + 1),
      reason: 'a screen refused before its first was made freed none',
    );
  });

  test("the app's engine says its screens after its submits", () async {
    expect(appGpuEngine.isGone, isFalse, reason: '⛔premise: it is open');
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
