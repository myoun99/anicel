import '../models/brush_frame_key.dart';

/// The key each cel moved since a save last wrote it had then.
///
/// A cel's entry is named by its key, its row in it, so a cel moved to
/// another row is in the file under what the file calls the key it had
/// (`CelNamesInFile`), until a save writes it under the one it has. What the
/// file last held of a cel is asked by that key ([of]): by a save that goes
/// without the cel, and by 마지막 저장 판 불러오기.
///
/// 🚨↩️Both asked by the key the cel has. One pasted over and then moved,
/// left out of a save, was looked for under a name the file never had — and
/// that save took the old name out, so neither its new picture nor the one
/// before was in any file (card a-cel-pasted-over-then-moved-and-left-out-
/// of-a-save-drops-its-older-picture, 2026-12-30).
///
/// The moves are kept in two steps, those before the save under way began
/// and those since: the save writes each cel under the name it had when it
/// began, so once it lands ([written]) only the later ones are moves away
/// from the file — and where it fails, the two are read one after the other.
final class KeysAsSaved {
  /// By the key a cel had as the last save began, the one it was saved by.
  Map<BrushFrameKey, BrushFrameKey> _asItBegan = {};

  /// By the key a cel has, the one it had as the last save began.
  final Map<BrushFrameKey, BrushFrameKey> _since = {};

  /// The key [key]'s cel was saved by, where the file has it at all.
  BrushFrameKey of(BrushFrameKey key) {
    final asItBegan = _since[key] ?? key;
    return _asItBegan[asItBegan] ?? asItBegan;
  }

  /// The cel of [from] is [to]'s from here on.
  void moved(BrushFrameKey from, BrushFrameKey to) {
    final asItBegan = _since.remove(from) ?? from;
    if (asItBegan == to) {
      _since.remove(to);
    } else {
      _since[to] = asItBegan;
    }
  }

  /// A save begins: the key every cel moved since was saved by, by the key
  /// this save writes the cel by.
  Map<BrushFrameKey, BrushFrameKey> asASaveBegins() {
    final left = _since.values.toSet();
    _asItBegan = {
      for (final MapEntry(:key, :value) in _asItBegan.entries)
        if (!left.contains(key) && !_since.containsKey(key)) key: value,
      for (final key in _since.keys)
        if (of(key) case final its when its != key) key: its,
    };
    _since.clear();
    return _asItBegan;
  }

  /// The save that began last landed: every cel is saved by the key it had
  /// then.
  void written() => _asItBegan = {};

  /// Another file's cels, each by its own key.
  void clear() {
    _asItBegan = {};
    _since.clear();
  }
}
