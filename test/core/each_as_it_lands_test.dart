import 'dart:async';

import 'package:anicel/src/core/each_as_it_lands.dart';
import 'package:anicel/src/core/turns.dart';
import 'package:flutter_test/flutter_test.dart';

/// The one walk every door that fans out takes (card F-679): the .clip
/// door's pictures, the .tvpp door's records and a numbered run's pictures.
void main() {
  test('🎯makes as many at once as it has turns — no more — and lands each '
      'as it is made, a turn come free taking the next', () async {
    final asked = <int, Completer<int>>{
      for (var item = 0; item < 4; item += 1) item: Completer<int>(),
    };
    var making = 0;
    var most = 0;
    final landed = <int>[];

    final walk = eachAsItLands<int, int>(
      [0, 1, 2, 3],
      turns: Turns(2),
      decoded: (item) async {
        making += 1;
        most = making > most ? making : most;
        final made = await asked[item]!.future;
        making -= 1;
        return made;
      },
      landed: (item, _) async => landed.add(item),
      stopped: () => false,
    );
    await pumpEventQueue();
    expect(making, 2, reason: 'two turns, two made at once');

    asked[1]!.complete(1);
    await pumpEventQueue();
    expect(landed, [1], reason: 'the second lands before the first is made');
    asked[2]!.complete(2);
    await pumpEventQueue();
    asked[3]!.complete(3);
    await pumpEventQueue();
    asked[0]!.complete(0);

    expect(await walk, isFalse, reason: 'it was never stopped');
    expect(landed, [1, 2, 3, 0]);
    expect(most, 2, reason: 'never more than its turns');
  });

  test('a stop is honoured after the item in hand: nothing more is made, and '
      'what comes back after it is given back unlaid', () async {
    final making = Completer<int>();
    var made = 0;
    final landed = <int>[];
    final givenBack = <int>[];

    final stopped = await eachAsItLands<int, int>(
      [0, 1, 2, 3],
      turns: Turns(2),
      decoded: (item) async {
        made += 1;
        return item == 1 ? making.future : item;
      },
      landed: (item, _) async {
        landed.add(item);
        // Made once the stop is in: after the item in hand is through.
        unawaited(Future(() => making.complete(1)));
      },
      stopped: () => true,
      giveBack: givenBack.add,
    );

    expect(stopped, isTrue);
    expect(landed, [0], reason: 'the item in hand, then the stop');
    expect(givenBack, [1], reason: 'the one being made when it stopped');
    expect(made, 2, reason: 'nothing made past the stop');
  });
}
