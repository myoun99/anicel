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

    final walk = Turns(2).eachAsItLands<int, int>(
      [0, 1, 2, 3],
      decoded: (item) async {
        making += 1;
        most = making > most ? making : most;
        final made = await asked[item]!.future;
        making -= 1;
        return made;
      },
      landed: (item, _) async {
        landed.add(item);
        return false;
      },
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

  test('a stop a landing answers is honoured after the item in hand: nothing '
      'more is made, and what comes back after it is given back unlaid', () async {
    final making = Completer<int>();
    var made = 0;
    final landed = <int>[];
    final givenBack = <int>[];

    final stopped = await Turns(2).eachAsItLands<int, int>(
      [0, 1, 2, 3],
      decoded: (item) async {
        made += 1;
        return item == 1 ? making.future : item;
      },
      landed: (item, _) async {
        landed.add(item);
        // Made once the stop is in: after the item in hand is through.
        unawaited(Future(() => making.complete(1)));
        return true;
      },
      giveBack: givenBack.add,
    );

    expect(stopped, isTrue);
    expect(landed, [0], reason: 'the item in hand, then the stop');
    expect(givenBack, [1], reason: 'the one being made when it stopped');
    expect(made, 2, reason: 'nothing made past the stop');
  });

  test('🚨a throw stops it too, and is thrown on once nothing is being made '
      'any more: what the items are made of may be let go of then', () async {
    final making = Completer<int>();
    final asked = <int>[];
    final givenBack = <int>[];
    Object? thrown;

    final walk = Turns(2)
        .eachAsItLands<int, int>(
          [0, 1, 2, 3],
          decoded: (item) async {
            asked.add(item);
            return item == 0
                ? throw const FormatException('torn')
                : making.future;
          },
          landed: (item, _) async => false,
          giveBack: givenBack.add,
        )
        .then<void>((_) {}, onError: (Object error) => thrown = error);
    await pumpEventQueue();

    expect(asked, [0, 1], reason: 'nothing more is made past the throw');
    expect(thrown, isNull, reason: 'the second is still being made');
    making.complete(1);
    await walk;
    expect(thrown, isFormatException);
    expect(givenBack, [1]);
  });
}
