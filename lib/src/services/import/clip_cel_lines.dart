/// How the layers inside a CLIP STUDIO file's cels stand in rows across the
/// cels: the top one of every cel in the row of the cels, the others in
/// attach rows under it.
///
/// ⚠️BY NAME, unlike the rows a file is written with for an older Anicel
/// (`rowsOfCelLayersIn`), which stand by place alone: an import has someone
/// to say it to where two layers were turned over.
library;

import '../../core/neighbour_pairs.dart';
import '../../models/layer_blend_mode.dart';
import '../../models/layer_color.dart';
import 'clip_document.dart';

/// How a row shows every cel it holds: it has one blend, one eye and one
/// colour.
typedef ClipRowLook = ({LayerBlendMode blend, bool visible, LayerColor? color});

/// One layer of one cel, as the row it lands on sees it.
final class ClipCelLeaf {
  const ClipCelLeaf({
    required this.layer,
    required this.opacity,
    required this.look,
    required this.spread,
    required this.where,
  });

  final ClipLayer layer;

  /// Its animation folder and cel, as a warning names it (`A / 3`).
  final String where;

  /// Its own opacity times every folder's in the cel, 0 … 1.
  final double opacity;

  /// Its eye is its own and every folder's between it and the cel's top.
  ///
  /// Its colour is its own, through that of each of those folders
  /// ([LayerColor.shownIn]) — exact however the layers of a folder overlap,
  /// the colour keeping what each covers.
  final ClipRowLook look;

  /// Whether a folder's opacity or blend inside the cel was handed down to
  /// it — exact for a layer alone, and only where layers overlap can it
  /// look different.
  final bool spread;
}

/// What lines a cel's layer up with other cels' layers: a [name] another
/// cel's layer wears too — the [index]th layer of that name in its cel —
/// or, with no [name], its [index]th place from the top.
typedef _LineKey = ({String? name, int index});

/// The key of the cels' own row: every cel's top layer (Q2).
const _LineKey _top = (name: null, index: 0);

/// The layers of one line — a key and a look — on their way to one row.
///
/// A row has one eye as it has one blend, so a key whose layers are shown in
/// some cels and hidden in others is two lines — the blend's law, not a rule
/// of the hidden layers' own.
final class ClipCelLine {
  ClipCelLine._(this._key, this.look);

  final _LineKey _key;
  final ClipRowLook look;

  /// Each layer with the cel it is in, by the cel's place in the bank, and
  /// its place from the top in that cel.
  final _leaves = <({int cel, ClipCelLeaf leaf, int place})>[];

  /// Each layer with the cel it is in, by the cel's place in the bank.
  Iterable<(int cel, ClipCelLeaf leaf)> get leaves =>
      _leaves.map((stands) => (stands.cel, stands.leaf));

  /// How high its layers stand, on average.
  double get _height =>
      _leaves.fold(0, (sum, stands) => sum + stands.place) / _leaves.length;
}

/// Lines of the cels' layers: the one that stands in the row of the cels —
/// null where no cel holds a layer — those [under] it from the top, and how
/// many cels' shown layers they [crossed].
typedef ClipCelLines = ({
  ClipCelLine? base,
  List<ClipCelLine> under,
  int crossed,
});

/// [cels]' layers, each cel's from the top, in lines.
///
/// Each cel's top layer stands in the cels' own row whatever its name (Q2:
/// 「맨 위 레이어가 기준, 나머지는 기준 아래 어태치」). Below it — 유저 10-09:
/// 「클튜에서 같은이름 레이어면 최대한 같은 레이어에 묶는것 … 같은이름 있으면
/// 같은행 없으면 전처럼 위치관계기준」 — a layer whose name a layer of another
/// cel wears too stands in that name's line, and one whose name no other
/// cel wears by its place from the top. A key whose layers blend two ways,
/// show in two colours, or are shown in some cels and hidden in others, is
/// two lines: a row has one [ClipRowLook]. ↩️Every layer stood by its place
/// alone, so one cel with an extra layer pushed its same-named layers into
/// other cels' rows (a 46-cel sample did) — and the hidden ones were counted
/// apart, a rule of their own (유저 10-09: 「숨긴레이어 이상한 규칙
/// 만들지말고 그냥 눈만 끄게하면되는거야」).
ClipCelLines clipCelLines(List<List<ClipCelLeaf>> cels) {
  final named = [for (final cel in cels) _namedIn(cel)];
  // The cels each name — its nth layer of that name — stands in.
  final wearers = <_LineKey, Set<int>>{};
  for (final (cel, names) in named.indexed) {
    for (final name in names.nonNulls) {
      (wearers[name] ??= {}).add(cel);
    }
  }
  final lines = <(_LineKey, ClipRowLook), ClipCelLine>{};
  final stacks = <List<ClipCelLine>>[];
  for (final (cel, leaves) in cels.indexed) {
    final stack = <ClipCelLine>[];
    for (final (place, leaf) in leaves.indexed) {
      final name = named[cel][place];
      final key = name != null && wearers[name]!.length > 1
          ? name
          : (name: null, index: place);
      final line = lines.putIfAbsent(
        (key, leaf.look),
        () => ClipCelLine._(key, leaf.look),
      );
      line._leaves.add((cel: cel, leaf: leaf, place: place));
      stack.add(line);
    }
    stacks.add(stack);
  }
  final ordered = _ordered(lines.values.toList(), stacks);
  final at = {for (final (i, line) in ordered.indexed) line: i};
  bool crosses(List<ClipCelLine> stack) {
    final shown = [
      for (final line in stack)
        if (line.look.visible) at[line]!,
    ];
    return neighbourPairs(shown).any((pair) => pair.$1 > pair.$2);
  }

  // The cels' row is the line most top layers stand in — the first of the
  // top lines, which nothing stands above.
  final base = ordered.firstOrNull?._key == _top ? ordered.first : null;
  return (
    base: base,
    under: base == null ? ordered : ordered.sublist(1),
    crossed: stacks.where(crosses).length,
  );
}

/// Each of [cel]'s layers below its top as its name and how many before it
/// in the cel wear that name — the top's null: only its place counts.
List<_LineKey?> _namedIn(List<ClipCelLeaf> cel) {
  final seen = <String, int>{};
  return [
    for (final (place, leaf) in cel.indexed)
      if (place == 0)
        null
      else
        (
          name: leaf.layer.name,
          index: seen.update(
            leaf.layer.name,
            (count) => count + 1,
            ifAbsent: () => 0,
          ),
        ),
  ];
}

/// [lines] from the top. A line comes once every line some cel stacks right
/// above it has come ([stacks]: each cel's lines, top to bottom), so no
/// cel's own order is crossed where the cels agree; of the lines free to
/// come — or of all left, where the cels disagree — the one whose layers
/// stand highest on average comes first, then the one more cels stand in,
/// then the one made first.
List<ClipCelLine> _ordered(
  List<ClipCelLine> lines,
  List<List<ClipCelLine>> stacks,
) {
  final above = {for (final line in lines) line: <ClipCelLine>{}};
  for (final stack in stacks) {
    for (final (upper, lower) in neighbourPairs(stack)) {
      above[lower]!.add(upper);
    }
  }
  final made = {for (final (i, line) in lines.indexed) line: i};
  bool before(ClipCelLine a, ClipCelLine b) {
    if (a._height != b._height) {
      return a._height < b._height;
    }
    if (a._leaves.length != b._leaves.length) {
      return a._leaves.length > b._leaves.length;
    }
    return made[a]! < made[b]!;
  }

  final left = [...lines];
  final out = <ClipCelLine>[];
  final done = <ClipCelLine>{};
  while (left.isNotEmpty) {
    final free = [
      for (final line in left)
        if (above[line]!.every(done.contains)) line,
    ];
    final next = (free.isEmpty ? left : free).reduce(
      (a, b) => before(b, a) ? b : a,
    );
    out.add(next);
    done.add(next);
    left.remove(next);
  }
  return out;
}
