@Tags(['gc'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'collect_garbage.dart';

/// berth-gc-flake (2026-12-11): the berth pin read its keep's row alive
/// after [collectGarbage] twice in a master check — the row its keep had
/// let go of with `removeWhere`, and nothing else held. Two collections
/// take a fresh object nothing ever held; what a live map held and removed
/// they did not, in 125 of 200 rounds on this machine, and the next wait
/// took it every time. So the wait waits for one such object of its own
/// (collect_garbage.dart has the rest), and this is what says it does.
///
/// ⚠️Many rounds, because one is not a pin: the berth pin went red twice
/// in a master check and green every time it was run alone.
void main() {
  test('🚨what a live map let go of reads gone after one wait — in every '
      'one of 200 rounds', () async {
    const rounds = 200;
    var held = 0;
    for (var round = 0; round < rounds; round += 1) {
      final map = <int, Object>{0: Object(), 1: Object()};
      final gone = WeakReference(map[1]!);
      map.remove(1);

      await collectGarbage();

      if (gone.target != null) held += 1;
      expect(map, hasLength(1), reason: 'the map is alive, and let go');
    }
    expect(held, 0, reason: 'rounds whose let-go object was still held');
  });

  test('🚨and after one wait inside a turn as well', () async {
    const rounds = 200;
    var held = 0;
    for (var round = 0; round < rounds; round += 1) {
      final map = <int, Object>{0: Object(), 1: Object()};
      final gone = WeakReference(map[1]!);
      map.remove(1);

      collectGarbageInThisTurn();

      if (gone.target != null) held += 1;
      expect(map, hasLength(1), reason: 'the map is alive, and let go');
      // A turn between rounds, as a test's own awaits give.
      await Future<void>.delayed(Duration.zero);
    }
    expect(held, 0, reason: 'rounds whose let-go object was still held');
  });
}
