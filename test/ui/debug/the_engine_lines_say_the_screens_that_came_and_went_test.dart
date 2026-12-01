import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/ui/debug/debug_window.dart';

/// 🗣️관제 2026-12-01 (card the-first-stroke-on-a-cel-just-moved-to-stalls-
/// a-fifth-of-a-second): a release run with the debug window shut stalled
/// at a first stroke, and whether a screen was opened in it could not be
/// counted — the engine's own tally of its surfaces runs only while the
/// window times it. The window says how many screens were opened and freed
/// in all, counted at each with nothing timed: read before and after, the
/// window opened once the stall is over.
void main() {
  final line = RegExp(r'^ screens open (-?\d+)  opened (\d+)  freed (\d+)$');

  /// What the window says of the screens: open, opened in all, freed in
  /// all.
  List<int> said() {
    final match = line.firstMatch(
      engineLines().singleWhere((line) => line.startsWith(' screens ')),
    );
    expect(match, isNotNull, reason: engineLines().join('\n'));
    return [for (var i = 1; i <= 3; i++) int.parse(match![i]!)];
  }

  test('the engine lines say the screens open, and those opened and freed '
      "in all — with no engine of the app's open, and nothing timed",
      () async {
    expect(engineLines().first, 'ENGINE  —', reason: '⛔premise: none open');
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
    final [open, opened, freed] = said();

    final first = ScreenTexture.debugOnSurface(surfaces[0]);
    final second = ScreenTexture.debugOnSurface(surfaces[1]);
    addTearDown(second.free);
    await first.free();

    expect(
      said(),
      [open + 1, opened + 2, freed + 1],
      reason: 'two came and one went: open, opened in all, freed in all',
    );
  });
}
