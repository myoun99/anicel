/// GRADIENT NOISE — a cloud with no picture behind it: a lattice whose
/// corners each hold a slope of their own, drawn any way (Perlin, "An Image
/// Synthesizer", SIGGRAPH 1985), and between them what those slopes come to,
/// eased from one to the next by 6t⁵ − 15t⁴ + 10t³ (Perlin, "Improving
/// Noise", 2002). Two sides of it are the plane's, and the third is time.
///
/// ⛔Not the twelve slopes to a cube's edges of 2002: eight of those lie along
/// a side of the plane wherever time comes to a corner, so its clouds have
/// straight edges there, and are a seventh fainter than between two. One here
/// points any way across the plane and 9/16 as far into time, which leaves
/// them as strong at any moment as at another, to a fiftieth: five quarters
/// long, a quarter of all there is off the middle, as Perlin's.
///
/// And it is drawn by where its corner stands ([drawnNumbers]) where Perlin
/// looks it up in a table of 256: the lattice does not come round.
///
/// 🚨INTEGERS ALONE, STEP FOR STEP WITH THE ENGINE'S `perlin.wgsl`:
/// the engine runs it over a picture and this over the eyedropper's one
/// pixel, from the same words, and the two give the same number.
library;

import 'dart:math' as math;

import 'double_hexcone.dart' show partOf;
import 'drawn_numbers.dart';
import 'plane_map.dart';

const int _word = 0xFFFFFFFF;

/// How strong each of [deep] noises that go together is, no more of them
/// than [most]: [each] as strong as the one before, and of a last part of one
/// as much.
List<double> noiseShares(
  double deep, {
  required double each,
  required int most,
}) {
  final shares = <double>[];
  var whole = 1.0;
  for (var at = 0; at < deep.ceil().clamp(1, most); at += 1) {
    shares.add(whole * math.min(1.0, deep - at));
    whole *= each;
  }
  return shares;
}

/// Where the pixels lie on one lattice.
final class NoiseLattice {
  const NoiseLattice._(this.words);

  /// The lattice [cells] lays the plane on, one of its cells one there, of the
  /// [at]th of the noises that go together, that far into all there is of it
  /// as it and [seed] say: another seed, another cloud. A pixel lies at its
  /// middle.
  ///
  /// It lies by itself, and in a moment of its own: the corners of none on
  /// another's, where each is nothing, however many there are — by the
  /// plane's own golden ratio and one's (Roberts, "The Unreasonable
  /// Effectiveness of Quasirandom Sequences", 2018).
  factory NoiseLattice.of(PlaneMap cells, {required int seed, int at = 0}) {
    final [a, b, c, d, e, f, ...] = PlaneMap.move(
      at * .7548776662466927 % 1,
      at * .5698402909980532 % 1,
    ).after(cells).after(PlaneMap.move(.5, .5)).entries;
    final ahead = at * .6180339887498949 % 1;
    final (right, below, _) = drawnNumbers(seed, at, 0);
    return NoiseLattice._(
      List.unmodifiable([
        ..._parted(a),
        ..._parted(b),
        ..._parted(c, further: right),
        ..._parted(d),
        ..._parted(e),
        ..._parted(f, further: below),
        (ahead * 65536).floor().clamp(0, 65535),
      ]),
    );
  }

  /// How many [words] there are.
  static const int count = 13;

  /// The cells a pixel across, a pixel down and the first one lie at, across
  /// and then down, each in 2^-32ths of one and its low word first; then how
  /// far on in time it is, in 2^-16ths of a cell.
  final List<int> words;

  /// [cells] and [further] whole ones as the kernel counts them: what is past
  /// 2^32 comes round.
  static List<int> _parted(double cells, {int further = 0}) {
    final whole = cells.floorToDouble();
    return [
      ((cells - whole) * 4294967296).floor().clamp(0, _word),
      ((whole % 4294967296).toInt() + further) & _word,
    ];
  }

  /// Where the pixel ([x], [y]) lies, across and down, in 2^-32ths of a cell.
  (int, int) placeOf(int x, int y) => (_side(0, x, y), _side(6, x, y));

  int _side(int from, int x, int y) {
    int entry(int at) => words[from + at] | words[from + at + 1] << 32;
    return entry(0) * x + entry(2) * y + entry(4);
  }
}

/// The noise at one moment of its evolution.
final class GradientNoise {
  /// [turns] of its evolution on, coming round after [cycle] of them where it
  /// does.
  factory GradientNoise({required double turns, int? cycle}) {
    final comesRound = cycle == null ? _endless : cycle * cellsATurn;
    final cells = turns * cellsATurn % comesRound;
    return GradientNoise._(
      List.unmodifiable([(cells * 65536).floor() & _word, comesRound]),
    );
  }

  const GradientNoise._(this.words);

  /// How many cells of time go by in a turn of the evolution: a quarter of
  /// one is another cloud, and one that comes round every turn has four.
  static const int cellsATurn = 4;

  /// A moment of 32 bits comes round by itself after this many cells.
  static const int _endless = 65536;

  /// How many [words] there are.
  static const int count = 2;

  /// The moment, in 2^-16ths of a cell of time, and how many of those come
  /// round.
  final List<int> words;

  /// The two noises of [on] at the pixel ([x], [y]), 65536 to one: about
  /// nothing, a quarter off it, and seldom past a half.
  (int, int) at(int x, int y, NoiseLattice on) =>
      atPlace(on.placeOf(x, y), ahead: on.words[12]);

  /// The same at a [place] of a lattice, in 2^-32ths of a cell, [ahead] on in
  /// time.
  (int, int) atPlace((int, int) place, {int ahead = 0}) {
    final moment = (words[0] + ahead) & _word;
    final now = comeRound(moment >> 16);
    final far = (
      place.$1 >> 16 & 0xFFFF,
      place.$2 >> 16 & 0xFFFF,
      moment & 0xFFFF,
    );
    final node = (place.$1 >> 32 & _word, place.$2 >> 32 & _word);
    final way = (faded(far.$1), faded(far.$2));
    return _between(
      _plane(node, now, far, way),
      _plane(node, comeRound(now + 1), (far.$1, far.$2, far.$3 - 65536), way),
      faded(far.$3),
    );
  }

  /// The [cell] of time that it is, of those there are before it comes round.
  int comeRound(int cell) => cell >= words[1] ? cell - words[1] : cell;

  /// 6t⁵ − 15t⁴ + 10t³ of [part] of 65536.
  static int faded(int part) {
    final square = part * part >> 16;
    final cube = square * part >> 16;
    return cube * (655360 + 6 * square - 15 * part) >> 16;
  }

  /// What the four corners of the cell [node] come to at one time.
  static (int, int) _plane(
    (int, int) node,
    int time,
    (int, int, int) far,
    (int, int) way,
  ) {
    (int, int) corner(int across, int down) => _slope(
      drawnNumbers(node.$1 + across, node.$2 + down, time),
      far.$1 - (across << 16),
      far.$2 - (down << 16),
      far.$3,
    );
    return _between(
      _between(corner(0, 0), corner(1, 0), way.$1),
      _between(corner(0, 1), corner(1, 1), way.$1),
      way.$2,
    );
  }

  /// How far two slopes [drawn] for a corner have risen ([x], [y], [z]) from
  /// it. One goes 1 − p² across and 2p − p² down, a quarter round to within a
  /// sixteenth of a circle, to any of the four sides.
  static (int, int) _slope((int, int, int) drawn, int x, int y, int z) {
    int risen(int number) {
      final part = number >> 19;
      final square = part * part >> 13;
      final bent = square + (square >> 2);
      int turned(int way, int by) => number >> by & 1 == 0 ? way : -way;
      return (turned(10240 - bent, 16) * x +
              turned(2 * part + (part >> 1) - bent, 17) * y +
              turned(5760, 18) * z +
              4096) >>
          13;
    }

    return (risen(drawn.$1), risen(drawn.$2));
  }

  static (int, int) _between((int, int) from, (int, int) to, int way) => (
    from.$1 + partOf(to.$1 - from.$1, way),
    from.$2 + partOf(to.$2 - from.$2, way),
  );
}
