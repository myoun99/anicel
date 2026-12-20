import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/screens_turn.dart';

/// A walk on the UI isolate that awaits nothing but its turns took no press
/// on Windows: the engine posts itself a message for a turn of no length,
/// and Windows hands a thread what is posted to it before any input (card
/// cancel-goes-unheard-while-an-export-repeats-one-picture). So the turn has
/// a length while input waits — and none while none does, which is every
/// frame of an export nobody is stopping.
void main() {
  tearDown(() => debugInputWaits = null);

  /// How long each timer a turn of [take] waits on is, the input waiting as
  /// [waits] says, asked anew of each.
  Future<List<Duration>> turnsOf(
    List<bool> waits,
    Future<void> Function() take,
  ) async {
    final lengths = <Duration>[];
    final left = [...waits];
    debugInputWaits = () => left.removeAt(0);
    await runZoned(
      () async {
        for (final _ in waits) {
          await take();
        }
      },
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, length, run) {
          lengths.add(length);
          return parent.createTimer(zone, length, run);
        },
      ),
    );
    return lengths;
  }

  const none = Duration.zero;
  const some = Duration(milliseconds: 1);

  test('🎯a turn has a length while input waits, and none once it is in', () async {
    expect(
      await turnsOf([false, true, true, false], theScreensTurn),
      [none, some, some, none],
    );
  });

  test('and so has one a walk can withdraw', () async {
    final walk = WalkToLetGo();
    expect(
      await turnsOf([true, false], () => walk.run(theScreensTurn)),
      [some, none],
    );
  });
}
