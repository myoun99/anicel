import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/engine_tile_ledger.dart';

import '../helpers/a_landing_made_again.dart';
import '../helpers/tiles_on_the_engine.dart';

/// 🗣️유저 2026-12-01 (F-627): 「RAM에 남는 그림 항목? 아직 뭐가 있는지
/// 확인하고」 — what the records of landings hold here, to make again the
/// tiles the engine alone holds (`LandsAgain.countHeld`), added up by the
/// ledger that keeps them (`EngineTileLedger.recordsHold`): each record
/// once, however many tiles it stands for; each thing once, however many
/// records hold it, and not at all where another row counts it; and
/// nothing once no tile stands on the record.
///
/// On an engine and a ledger of the test's own.
void main() {
  late GpuEngine engine;
  late EngineTileLedger ledger;

  setUp(() {
    engine = GpuEngine.onFirstAdapter();
    ledger = EngineTileLedger(engine);
  });
  tearDown(() => engine.close());

  test('a record is counted once, however many tiles it stands for — and '
      'what two records hold, once', () {
    final shared = Uint8List(1000);
    final tiles = [
      ...landedOn(
        ledger,
        [null, null, null],
        2,
        again: LandingThatAdds(2, () => ledger, holds: [shared, Uint8List(30)]),
      ),
      ...landedOn(
        ledger,
        [null],
        3,
        again: LandingThatAdds(3, () => ledger, holds: [shared]),
      ),
    ];

    expect(
      [for (final tile in tiles) ledger.madeBy(tile)],
      everyElement(isNotNull),
      reason: '⛔premise: each stands on its record',
    );
    expect(ledger.recordsHold(Set<Object>.identity()), 1000 + 30);
  });

  test('what another row counts is counted there — and what is counted '
      'here is put with it', () {
    final elsewhere = Uint8List(500);
    final own = Uint8List(70);
    final tile = landedOn(
      ledger,
      [null],
      2,
      again: LandingThatAdds(2, () => ledger, holds: [elsewhere, own]),
    ).single;
    final counted = Set<Object>.identity()..add(elsewhere);

    expect(ledger.recordsHold(counted), 70);
    expect(counted, contains(same(own)));
    expect(ledger.recordsHold(counted), 0, reason: 'counted already');
    expect(tile.isOnlyOnEngine, isTrue, reason: '⛔premise: it stands');
  });

  test('🚨a record no tile stands on any more holds nothing here: its '
      'tiles\' bytes came here', () {
    final [first, second] = landedOn(
      ledger,
      [null, null],
      2,
      again: LandingThatAdds(2, () => ledger, holds: [Uint8List(400)]),
    );
    expect(ledger.recordsHold(Set<Object>.identity()), 400);

    first.readPixels((_, _) {});
    expect(
      ledger.recordsHold(Set<Object>.identity()),
      400,
      reason: 'the other still stands on it',
    );

    second.readPixels((_, _) {});
    expect(ledger.recordsHold(Set<Object>.identity()), 0);
  });
}
