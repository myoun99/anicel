import '../../models/brush_frame_key.dart';
import '../brush_frame_store.dart';
import '../command.dart';

/// Re-homes brush drawings to new store keys — the brush-store half of a
/// cross-layer block move (R10-④b), composed with the layer timeline
/// updates into one undo step. Undo takes the moves back, the last first,
/// so the drawings land under their original keys and whatever stood where
/// they went is there again ([CelsLaid]). The pairs are the ROWS' keys; the
/// store resolves them ([BrushFrameStore.carryCels]).
///
/// ⚠️The pairs are moved one after another, so a chain (a → b, b → c) takes
/// the drawing of a on to c: a trade is `MoveCelPicturesCommand`'s. No
/// caller builds one: a cel appears in exactly one pair, and it lands under
/// a name its row had no cel of before the move (`namesOnto`), so no `to`
/// is another pair's `from`. ↩️Its undo would have dropped the drawing that
/// landed on b too, replayed in the same order.
///
/// ↩️「A frameId names one cel」, it said, measured 2026-09-05 — and two rows
/// of one cut can each have a cel of one name, once their link is undone: a
/// trade of the two was a → b, b → a, and lost one of them (2026-12-31).
class RekeyBrushFramesCommand implements Command {
  RekeyBrushFramesCommand({required this.store, required this.pairs});

  final BrushFrameStore store;
  final List<(BrushFrameKey from, BrushFrameKey to)> pairs;

  @override
  String get description => 'Rekey ${pairs.length} brush frame(s)';

  CelsLaid? _laid;

  @override
  void execute() => _laid = store.carryCels(pairs);

  @override
  void undo() => _laid?.takeBack();
}
