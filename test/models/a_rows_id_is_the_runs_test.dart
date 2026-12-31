import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/run_count.dart';
import 'package:anicel/src/models/layer_id.dart';

/// Where a new row's id comes from ([LayerId.minted]), and what keeps it one
/// no other row has.
///
/// ↩️A session counted its own from 1 and asked the project which were free
/// (`LayerIdMint`, 2026-09-08): free there, and still what the session kept a
/// deleted row's pictures under.
void main() {
  test('every id minted is a new one', () {
    final minted = [for (var i = 0; i < 5; i += 1) LayerId.minted()];

    expect(minted.toSet(), hasLength(5));
  });

  test('🚨an id read from a file is never minted after it', () {
    final next = countedSoFar() + 1;
    final spelled = LayerId.minted().value;
    final held = spelled.replaceFirst('$next', '${next + 40}');
    expect(held, isNot(spelled), reason: '전제: an id is spelled by its count');

    expect(LayerId.fromJson({'value': held}).value, held);

    expect(
      [for (var i = 0; i < 60; i += 1) LayerId.minted().value],
      isNot(contains(held)),
    );
  });

  test('a name no run counted is read as it is, and counts nothing', () {
    final before = countedSoFar();

    for (final name in ['default-layer-9000', 'row-', 'row-a', 'track-se-1']) {
      expect(LayerId.fromJson({'value': name}).value, name);
    }

    expect(countedSoFar(), before);
  });
}
