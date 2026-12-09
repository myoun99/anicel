import 'turns.dart';

/// Every item of [work] made by [decoded] in a turn of [turns], and handed
/// to [landed] as it is made: a turn that comes free takes the next.
/// [stopped] is asked as an item lands — a stop is honoured after the item
/// in hand — and once it says so nothing more is made, and what is still
/// being made is handed to [giveBack] unlaid. Answers whether it stopped.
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
Future<bool> eachAsItLands<W, D>(
  Iterable<W> work, {
  required Turns turns,
  required Future<D> Function(W item) decoded,
  required Future<void> Function(W item, D decoded) landed,
  required bool Function() stopped,
  void Function(D decoded)? giveBack,
}) async {
  var halted = false;
  await Future.wait([
    for (final item in work)
      turns.run(() async {
        if (halted) {
          return;
        }
        final made = await decoded(item);
        if (halted) {
          giveBack?.call(made);
          return;
        }
        await landed(item, made);
        if (stopped()) {
          halted = true;
        }
      }),
  ]);
  return halted;
}
