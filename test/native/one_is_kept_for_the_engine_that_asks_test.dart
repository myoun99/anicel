import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/kept_on_its_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

/// 🚨ONE OF A KIND IS KEPT FOR THE ENGINE THAT ASKS ([KeptOnItsEngine]):
/// the same for each of its asks, and let go of before another engine's is
/// made — a window has room beneath it for one screen, and what one engine
/// made the next refuses.
void main() {
  /// What is made and let go of, in order: no engine's is 1, the app's 2.
  (KeptOnItsEngine<GpuEngine?, int?>, List<String>) aKeeper({
    bool none = false,
  }) {
    final did = <String>[];
    return (
      KeptOnItsEngine((engine) {
        final made = engine == null ? 1 : 2;
        did.add('made $made');
        return none ? null : made;
      }, (made) => did.add('let go $made')),
      did,
    );
  }

  test('🚨one for each engine that asks, the one before let go of first', () {
    final (kept, did) = aKeeper();
    expect((kept.isMade, kept.orNull), (false, null));

    expect([kept.of(null), kept.of(null)], [1, 1]);
    expect(did, ['made 1'], reason: 'one, however many ask');
    expect((kept.isMade, kept.orNull), (true, 1));

    expect(kept.of(appGpuEngine), 2);
    expect(did, ['made 1', 'let go 1', 'made 2']);
    expect(kept.of(null), 1, reason: 'made again: the first is gone');
    expect(did.skip(3), ['let go 2', 'made 1']);
  });

  test('let go of once, and made again at the next ask', () {
    final (kept, did) = aKeeper();
    kept.free();
    expect(did, isEmpty, reason: 'none to let go of');

    kept
      ..of(null)
      ..free()
      ..free();
    expect(did, ['made 1', 'let go 1']);
    expect((kept.isMade, kept.orNull), (false, null));

    expect(kept.of(null), 1);
    expect(did.last, 'made 1');
  });

  test('that there is none is kept as well: it is asked for once', () {
    final (kept, did) = aKeeper(none: true);

    expect([kept.of(null), kept.of(null)], [null, null]);
    expect(did, ['made 1']);
    expect((kept.isMade, kept.orNull), (true, null));
  });
}
