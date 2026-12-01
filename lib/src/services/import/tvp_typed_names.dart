import '../../models/cel_bank_lanes.dart' show CelBankLanes, layerJoined;
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/layer_section_defaults.dart' show firstUnusedName;
import 'picture_print.dart';

/// A drawing of a TVPaint layer and the instance name the animator typed
/// for it there — empty where none was.
typedef TvpTypedCel<K> = ({K cel, String name});

/// THE CELS A LAYER'S TYPED NAMES MAKE: which drawings are one cel, and
/// what each cel is called.
///
/// 🗣️tvpp-repeats-of-one-name-come-in-as-1-1-Q1 (유저 2026-12-01)
/// 「같은 그림은 한 셀 · 다른 그림은 다음 숫자」, and in chat 「셀란엔
/// 숫자만들어가」. [typed] is every drawing of the layer in the order the
/// timeline first shows it. A name's first drawing wears it. A later
/// drawing of the name whose picture an earlier drawing of the name shows
/// IS that drawing — [joins] sends it there. One whose picture is another
/// takes the first number the layer wears nowhere ([firstUnusedName], the
/// rule every row names itself by — I-178 「1부터 · 있으면 건너뛰고」): B's
/// 1 to 6 give a seventh picture 7. A drawing whose picture is not known
/// ([pictureOf] answers null — before the pictures are read, or one that
/// would not read) is another picture.
///
/// ↩️Till 2026-12-01 a later drawing of a name was 「name-1」, 「name-2」…
/// and no picture was compared: cut 23's B read 1 · 2 · 1-1 · 2-1 … where
/// TVPaint said 1 · 2 · 1 · 2 (TVPaint stores a re-exposed drawing again,
/// pixel for pixel, at every slot that shows it).
({Map<K, K> joins, Map<K, String> names}) tvpCelsOfTypedNames<K>(
  List<TvpTypedCel<K>> typed, {
  Object? Function(K cel)? pictureOf,
}) {
  final worn = {
    for (final (cel: _, :name) in typed)
      if (name.isNotEmpty) name,
  };
  final shown = <String, List<({K cel, Object? picture})>>{};
  final joins = <K, K>{};
  final names = <K, String>{};
  for (final (:cel, :name) in typed) {
    if (name.isEmpty) {
      continue;
    }
    final picture = pictureOf?.call(cel);
    final pictures = shown[name];
    final same = picture == null
        ? null
        : pictures?.where((each) => each.picture == picture).firstOrNull;
    if (same != null) {
      joins[cel] = same.cel;
      continue;
    }
    final wears = pictures == null
        ? name
        : firstUnusedName(worn, (index) => '$index');
    worn.add(wears);
    names[cel] = wears;
    (shown[name] ??= []).add((cel: cel, picture: picture));
  }
  return (joins: joins, names: names);
}

/// The names [typed] gives more than one drawing.
Set<String> tvpNamesTypedAgain<K>(List<TvpTypedCel<K>> typed) {
  final once = <String>{};
  return {
    for (final (cel: _, :name) in typed)
      if (name.isNotEmpty && !once.add(name)) name,
  };
}

/// The pictures of the drawings a clip's rows name alike, as its bake reads
/// them — the [PicturePrint] of each — and which of them landed: the first
/// of a name to be read with a picture lands it, and one of that name read
/// with that picture after it lands nothing ([landsFirst]). Once all are
/// read, [settled] makes each row's cels of what was read.
final class TvpPicturesOfTypedNames {
  TvpPicturesOfTypedNames(this._typed) : _nameOf = _namesTypedAgainOf(_typed);

  /// `TvpImportPlan.typedNames`.
  final Map<LayerId, List<TvpTypedCel<FrameId>>> _typed;

  /// Each drawing whose name its row types again, with its row and name.
  final Map<FrameId, ({LayerId layer, String name})> _nameOf;
  final _prints = <FrameId, PicturePrint>{};
  final _landed = <({LayerId layer, String name, PicturePrint print}),
      FrameId>{};

  static Map<FrameId, ({LayerId layer, String name})> _namesTypedAgainOf(
    Map<LayerId, List<TvpTypedCel<FrameId>>> typed,
  ) {
    final named = <FrameId, ({LayerId layer, String name})>{};
    for (final MapEntry(key: layer, value: cels) in typed.entries) {
      final again = tvpNamesTypedAgain(cels);
      for (final (:cel, :name) in cels) {
        if (again.contains(name)) {
          named[cel] = (layer: layer, name: name);
        }
      }
    }
    return named;
  }

  /// Whether no row names two drawings alike: nothing to print or settle.
  bool get namesNoneAlike => _nameOf.isEmpty;

  /// Whether [cel]'s picture is printed: its row types its name again.
  bool prints(FrameId cel) => _nameOf.containsKey(cel);

  /// Whether [cel], whose picture printed [print], is the first drawing of
  /// its name to be read with that picture — false where one was: [cel] is
  /// that drawing ([settled]), and lands nothing.
  bool landsFirst(FrameId cel, PicturePrint print) {
    _prints[cel] = print;
    final (:layer, :name) = _nameOf[cel]!;
    final key = (layer: layer, name: name, print: print);
    if (_landed.containsKey(key)) {
      return false;
    }
    _landed[key] = cel;
    return true;
  }

  /// [layer] with the drawings it names alike made cels by their pictures
  /// ([tvpCelsOfTypedNames]) — and, where a cel's picture landed under
  /// another drawing of its name (the first READ, which need not be the
  /// first the timeline shows), the move that brings the picture home.
  ({Layer layer, List<(FrameId from, FrameId to)> moves}) settled(
    Layer layer,
  ) {
    final typed = _typed[layer.id];
    if (typed == null) {
      return (layer: layer, moves: const []);
    }
    final (:joins, :names) = tvpCelsOfTypedNames(
      typed,
      pictureOf: (cel) => _prints[cel],
    );
    final joined = layerJoined(layer, joins, bank: CelBankLanes.unshared);
    return (
      layer: joined.copyWith(
        frames: [
          for (final frame in joined.frames)
            if (names[frame.id] case final name?)
              frame.copyWith(name: name)
            else
              frame,
        ],
      ),
      moves: [
        for (final cel in names.keys)
          if (_landedAs(cel) case final landed? when landed != cel)
            (landed, cel),
      ],
    );
  }

  /// The drawing [cel]'s picture landed under — null where its name is not
  /// typed again, or it was never printed (it would not read).
  FrameId? _landedAs(FrameId cel) {
    final print = _prints[cel];
    final named = _nameOf[cel];
    if (print == null || named == null) {
      return null;
    }
    return _landed[(layer: named.layer, name: named.name, print: print)];
  }
}
