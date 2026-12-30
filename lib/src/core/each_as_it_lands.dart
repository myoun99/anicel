import 'turns.dart';

/// The walk every door that fans out takes, in its [Turns].
///
/// 🚨ONE WALK FOR EVERY DOOR THAT FANS OUT (card F-679). The .clip door's
/// pictures and the .tvpp door's records each walked it on their own — the
/// .clip door wrote down that a third door that fans out would make them
/// one — and a numbered run's pictures were that third, read one at a time
/// (🗣️유저 2026-12-09: 「셀로 래스터라이즈하는게 너무 오래걸리는데
/// 빠르게 가능한가?」).
///
/// 🚨AN ITEM LANDS AS IT IS MADE (F-608 ④, 2026-11-17). ↩️The work went in
/// WAVES the size of the pool, and a wave landed when its slowest item was
/// done.
extension EachAsItLands on Turns {
  /// Every item of [work] made by [decoded] in one of these turns, and
  /// handed to [landed] as it is made: a turn that comes free takes the
  /// next. [landed] answers whether the walk stops — a stop is honoured
  /// after the item in hand — and once one has, nothing more is made, and
  /// what is still being made is handed to [giveBack] unlaid. Answers
  /// whether it stopped. A throw stops it as an answer does, and is thrown
  /// on once nothing is being made any more: whoever walked may let go of
  /// what the items were made of.
  Future<bool> eachAsItLands<W, D>(
    Iterable<W> work, {
    required Future<D> Function(W item) decoded,
    required Future<bool> Function(W item, D made) landed,
    void Function(D made)? giveBack,
  }) async {
    var halted = false;
    await Future.wait([
      for (final item in work)
        run(() async {
          if (halted) {
            return;
          }
          try {
            final made = await decoded(item);
            if (halted) {
              giveBack?.call(made);
              return;
            }
            if (await landed(item, made)) {
              halted = true;
            }
          } on Object {
            halted = true;
            rethrow;
          }
        }),
    ]);
    return halted;
  }
}
