import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/picture_by_rows.dart';
import 'package:anicel/src/core/place_law.dart';
import 'package:anicel/src/core/placed_picture.dart';
import 'package:anicel/src/core/polar_turn.dart';
import 'package:anicel/src/core/tiled_wall.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/canvas_selection.dart';

/// The laws that lay a whole picture elsewhere, read from the words their
/// kernels take — how far each says it draws and reads, held to the places
/// those words land every pixel on (what the kernels make of them is the
/// engine's own tests').
void main() {
  const paper = Rect.fromLTRB(-20, 10, 100, 90);
  final board = widestPasteboardOf(paper);

  /// Every pixel of [rect], by its corner.
  Iterable<(int, int)> pixelsOf(Rect rect) sync* {
    for (var y = rect.top.floor(); y < rect.bottom; y += 1) {
      for (var x = rect.left.floor(); x < rect.right; x += 1) {
        yield (x, y);
      }
    }
  }

  bool holds(Rect rect, int x, int y) =>
      x >= rect.left && x < rect.right && y >= rect.top && y < rect.bottom;

  int signed(int word) => word.toSigned(32);
  Rect laidBy(List<int> words, [int first = 5]) => Rect.fromLTRB(
    signed(words[first]).toDouble(),
    signed(words[first + 1]).toDouble(),
    signed(words[first + 2]).toDouble(),
    signed(words[first + 3]).toDouble(),
  );

  /// How many words a run of [law] is: where it begins and ends, how much of
  /// a span a pixel is, and where each end of those is read from.
  int runWordsOf(PictureByRows law) => 3 + 2 * ((1 << law.words[5]) + 1);

  /// Where [law] reads the pixel (x, y) from by its words, or null where it
  /// lays nothing there (placed.wgsl's head) — or a part of that pixel, as
  /// far across and down from its middle.
  (double, double)? Function(int x, int y, [double across, double down])
  placedBy(PlacedPicture law) {
    final words = law.words;
    final doubles = ByteData(8);
    final map = [
      for (var at = 18; at < 36; at += 2)
        (doubles
              ..setUint32(0, words[at], Endian.little)
              ..setUint32(4, words[at + 1], Endian.little))
            .getFloat64(0, Endian.little),
    ];
    final lays = laidBy(words);
    final (past, wraps) = (words[4] & 4 != 0, words[4] & 1 != 0);
    return (x, y, [across = 0, down = 0]) {
      final beyond =
          (x - signed(words[9]) / 1024) * signed(words[11]) +
          (y - signed(words[10]) / 1024) * signed(words[12]);
      if (!holds(lays, x, y) || past && beyond <= 0) {
        return null;
      }
      final (at, under) = (
        x - lays.left + 0.5 + across,
        y - lays.top + 0.5 + down,
      );
      final deep = map[6] * at + map[7] * under + map[8];
      if (deep <= 0) {
        return null;
      }
      final u = (map[0] * at + map[1] * under + map[2]) / deep - 0.5;
      final v = (map[3] * at + map[4] * under + map[5]) / deep - 0.5;
      return wraps
          ? (
              paper.left + (u - paper.left) % paper.width,
              paper.top + (v - paper.top) % paper.height,
            )
          : (u, v);
    };
  }

  /// And [law]'s own (rows.wgsl's head).
  (double, double)? Function(int x, int y, [double across, double down])
  laidByRows(PictureByRows law) {
    final (words, of) = (law.words, law.paper);
    final lays = laidBy(words, 6);
    final taps = 1 << words[4];
    final spans = 1 << words[5];
    final each = runWordsOf(law);
    return (x, y, [_ = 0, _ = 0]) {
      if (!holds(lays, x, y)) {
        return null;
      }
      final row = 10 + (y - lays.top.round()) * taps * 2 * each;
      for (final run in [row, row + each]) {
        final [begins, ends] = [signed(words[run]), signed(words[run + 1])];
        if ((x + 1) * 1024 > begins && x * 1024 < ends) {
          final on =
              ((x + 0.5) * 1024).clamp(begins, ends) - begins;
          final place = on * words[run + 2] / 0x800000000;
          final span = math.min(place.floor(), spans - 1);
          double way(int which) {
            final at = run + 3 + 2 * span + which;
            final (from, to) = (signed(words[at]), signed(words[at + 2]));
            return (from + (to - from) * (place - span)) / 1024;
          }

          return (
            of.left + way(0).clamp(0, of.width - 1),
            of.top + way(1).clamp(0, of.height - 1),
          );
        }
      }
      return null;
    };
  }

  PlacedPicture pin(List<(double, double)> corners) {
    final first = corners.first;
    final there = [
      for (final (x, y) in corners) CanvasPoint(x: x - first.$1, y: y - first.$2),
    ];
    final here = [
      for (final (x, y) in const [(0, 0), (120, 0), (120, 80), (0, 80)])
        CanvasPoint(x: x.toDouble(), y: y.toDouble()),
    ];
    return PlacedPicture.pin(
      paper,
      first: first,
      forth: solveHomography(here, there)!,
      back: solveHomography(there, here)!,
    );
  }

  final crossed = PictureByRows(paper, const [
    (-30, 0),
    (90, 20),
    (0, 95),
    (110, 80),
  ]);
  final dented = PictureByRows(paper, const [
    (-30, 0),
    (90, 20),
    (0, 30),
    (-10, 95),
  ]);
  final small = PictureByRows(paper, const [
    (0, 20),
    (40, 25),
    (3, 50),
    (45, 45),
  ]);
  final laws = <
    String,
    (PlaceLaw, (double, double)? Function(int, int, [double, double]))
  >{
    for (final MapEntry(:key, :value) in {
      'an offset': PlacedPicture.offset(paper, (33.4, -21.7)),
      'one by a whole paper and more': PlacedPicture.offset(paper, (-250, 95)),
      'a mirror': PlacedPicture.mirror(paper, (50, 40), degrees: 0),
      'a mirror aslant': PlacedPicture.mirror(paper, (30.5, 61), degrees: 200),
      'a pin': pin(const [(-30, 0), (90, 20), (110, 80), (0, 95)]),
      'one turned over': pin(const [(90, 20), (-30, 0), (0, 95), (110, 80)]),
      'one far narrower at an end': pin(const [
        (-19, 12),
        (99, 40),
        (99, 50),
        (-20, 88),
      ]),
      // Its horizon lies within a pixel of its narrow end, and that of the
      // way there within one of the paper's wide one.
      'one that comes to a point': pin(const [
        (-19, 12),
        (80, 49.8),
        (80, 50.2),
        (-20, 88),
      ]),
      'a lens': PlacedPicture.lens(
        paper,
        (30, 60),
        times: 2.5,
        square: false,
        size: 25,
        feather: 6,
        share: 1,
      ),
      'a square one that makes smaller': PlacedPicture.lens(
        paper,
        (70, 20),
        times: 0.4,
        square: true,
        size: 30,
        feather: 0,
        share: 0.5,
      ),
      'a transform': PlacedPicture.transformed(
        paper,
        anchor: (20, 50),
        position: (60.5, 35),
        scale: (0.6, 1.3),
        skew: 25,
        skewAxis: 40,
        degrees: 30,
      ),
    }.entries)
      key: (value, placedBy(value)),
    'corners that cross': (crossed, laidByRows(crossed)),
    'one in among the others': (dented, laidByRows(dented)),
    'some that cross, small': (small, laidByRows(small)),
  };

  // Those that read the paper and no more.
  final alone = laws.keys.where(
    (said) => !said.startsWith('a mirror') && !said.contains('lens') &&
        !said.startsWith('a square one') && said != 'a transform',
  );

  for (final MapEntry(key: said, value: (law, from)) in laws.entries) {
    test('$said draws nothing past where it says, and reads nothing past '
        'that', () {
      // A pixel's middle, and the parts of one the picture is read by where
      // it is laid smaller: as far as seven sixteenths from it.
      const part = 7 / 16;
      final places = {
        for (final (x, y) in pixelsOf(board))
          (x, y): [
            for (final (across, down) in const [
              (0.0, 0.0),
              (-part, -part),
              (part, -part),
              (-part, part),
              (part, part),
            ])
              ?from(x, y, across, down),
          ],
      }..removeWhere((_, read) => read.isEmpty);
      expect(places.length, greaterThan(300), reason: '⛔premise');
      final own = laidBy(law.words, law is PictureByRows ? 6 : 5);
      // The pixels a place is read between.
      bool reads((double, double) place, Rect box) =>
          place.$1 > box.left - 1 &&
          place.$1 < box.right &&
          place.$2 > box.top - 1 &&
          place.$2 < box.bottom;

      for (final box in const [
        Rect.fromLTRB(-20, 10, -12, 20),
        Rect.fromLTRB(20, 40, 41, 52),
        Rect.fromLTRB(90, 70, 100, 90),
      ]) {
        final drawn = law.past(box);
        for (final MapEntry(key: (x, y), value: read) in places.entries) {
          if (read.any((place) => reads(place, box))) {
            expect(holds(drawn, x, y), isTrue, reason: 'at ($x, $y) of $box');
          }
        }
        expect(drawn.expandToInclude(box), drawn, reason: 'and there');
        final most = own.expandToInclude(box);
        expect(most.expandToInclude(drawn), most, reason: 'and where it lays');

        // Past the paper there is nothing to read, or what comes back in;
        // a transform that makes smaller reads past the widest pasteboard.
        final all = switch (said) {
          'a transform' => board.inflate(board.width),
          _ => alone.contains(said) ? paper : board,
        };
        final taken = law.takes(box);
        expect(taken.expandToInclude(box), taken, reason: 'and there');
        final there = all.expandToInclude(box);
        expect(there.expandToInclude(taken), there, reason: 'and all there is');
        for (final (x, y) in pixelsOf(box)) {
          for (final place in places[(x, y)] ?? const <(double, double)>[]) {
            for (final (across, down) in const [
              (0, 0),
              (1, 0),
              (0, 1),
              (1, 1),
            ]) {
              final read = (place.$1.floor() + across, place.$2.floor() + down);
              if (holds(all, read.$1, read.$2)) {
                expect(
                  holds(taken, read.$1, read.$2),
                  isTrue,
                  reason: '($x, $y) reads $read of $taken',
                );
              }
            }
          }
        }
      }
    });
  }

  test('what leaves an offset on one side is read back on the other, a '
      'mirror lays past its line alone, and a pin is laid by its corners', () {
    void readsFrom((double, double)? read, (double, double) place) {
      expect(read?.$1, closeTo(place.$1, 1e-3));
      expect(read?.$2, closeTo(place.$2, 1e-3));
    }

    final offset = placedBy(PlacedPicture.offset(paper, (33.4, -21.7)));
    readsFrom(offset(50, 40), (16.6, 61.7));
    readsFrom(offset(-18, 85), (68.6, 26.7));
    // Past where its line is, a pixel's middle as far before it.
    final mirror = placedBy(PlacedPicture.mirror(paper, (50, 40), degrees: 0));
    expect(mirror(49, 40), isNull);
    readsFrom(mirror(50, 40), (49, 40));
    readsFrom(mirror(60, 40), (39, 40));
    final law = pin(const [(-30, 0), (90, 20), (110, 80), (0, 95)]);
    // Half a pixel in from its corners, and as far in from the paper's as
    // they stand apart there.
    final twice = pin(const [(0, 0), (240, 0), (240, 160), (0, 160)]);
    readsFrom(placedBy(twice)(0, 0), (-20.25, 9.75));
    readsFrom(placedBy(twice)(100, 41), (29.75, 30.25));
    // A pixel out from its corners: what lies half off the paper shows there.
    const round = Rect.fromLTRB(-31, -1, 111, 96);
    expect(law.lays.expandToInclude(round), law.lays);
    expect(round.inflate(3).expandToInclude(law.lays), round.inflate(3));
  });

  test('the pixels a rectangle lies on are whole, and it has some', () {
    expect(
      wholePixelsOver(const Rect.fromLTRB(-1.5, 2.25, 3.1, 4)),
      const Rect.fromLTRB(-2, 2, 4, 4),
    );
    expect(somethingOf(Rect.zero, paper), const Rect.fromLTWH(-20, 10, 1, 1));
  });

  test('what is keyed farther off than its kernel counts is held where it '
      'still is', () {
    PlacedPicture lens(double size, (double, double) centre) =>
        PlacedPicture.lens(
          paper,
          centre,
          times: 2,
          square: false,
          size: size,
          feather: 0,
          share: 1,
        );
    expect(lens(1e9, (30, 60)).words, lens(1e5, (30, 60)).words);
    expect(lens(1e9, (30, 60)).words[13], (1 << 26) - 1);
    for (final (far, held) in const [
      ((1e9, 40.0), (1e5, 40.0)),
      ((30.0, -1e9), (30.0, -1e5)),
    ]) {
      expect(lens(20, far).words, lens(20, held).words);
      expect(
        PlacedPicture.mirror(paper, far, degrees: 30).words,
        PlacedPicture.mirror(paper, held, degrees: 30).words,
      );
    }
  });

  test('what is drawn is taken no farther than it is laid', () {
    // A map that turns or lays evenly: a pixel or so more, each way.
    const box = Rect.fromLTRB(20, 40, 41, 52);
    for (final (law, there) in [
      (PlacedPicture.offset(paper, (30, 20)), const Rect.fromLTRB(20, 40, 71, 72)),
      (
        PlacedPicture.mirror(paper, (50, 40), degrees: 0),
        const Rect.fromLTRB(20, 40, 80, 52),
      ),
    ]) {
      final drawn = law.past(box);
      expect(drawn.expandToInclude(there), drawn);
      expect(there.inflate(6).expandToInclude(drawn), there.inflate(6));
      final read = law.takes(there);
      expect(there.inflate(40).expandToInclude(read), there.inflate(40));
    }
  });

  test('a pin lays its corners\' pixels and what is read round them, and a '
      'map takes a pixel more than any of the places it reads', () {
    // Twice as large, half a pixel of the paper past its first is laid a
    // pixel before that.
    expect(
      pin(const [(0, 0), (240, 0), (240, 160), (0, 160)]).lays,
      Rect.fromLTRB(-2, -2, board.right, 162),
    );
    // It reads what lies as far from 99 the other way, where it shows.
    final mirror = PlacedPicture.mirror(paper, (50, 40), degrees: 0);
    expect(
      mirror.takes(const Rect.fromLTRB(60, 20, 70, 30)),
      const Rect.fromLTRB(27, 17, 70, 33),
    );
  });

  test('a transform sets its anchor down at its position, and all about it '
      'farther off, then turned, then skewed', () {
    PlacedPicture set({
      (double, double) scale = (1, 1),
      double skew = 0,
      double skewAxis = 0,
      double degrees = 0,
    }) => PlacedPicture.transformed(
      paper,
      anchor: (20, 50),
      position: (35.5, 40.5),
      scale: scale,
      skew: skew,
      skewAxis: skewAxis,
      degrees: degrees,
    );
    void reads(PlacedPicture law, (int, int) at, (double, double) place) {
      final read = placedBy(law)(at.$1, at.$2);
      // The place a pixel's middle is read from, by its corner.
      expect(read?.$1, closeTo(place.$1 - 0.5, 1e-9));
      expect(read?.$2, closeTo(place.$2 - 0.5, 1e-9));
    }

    reads(set(), (35, 40), (20, 50));
    reads(set(), (45, 47), (30, 57));
    // What lay to the right lies under it, half as far off.
    final turned = set(scale: (0.5, 2), degrees: 90);
    reads(turned, (35, 45), (30, 50));
    reads(turned, (25, 40), (20, 55));
    // As far down as across.
    reads(set(skew: 45), (45, 50), (30, 50));
    // And along the line that the axis turns to.
    reads(set(skew: 45, skewAxis: 90), (25, 50), (20, 60));
    // One of no width lands, as thin as the kernel tells — nine and a half
    // up, two more read round it —, and reads no more than there may be of a
    // picture.
    final thin = set(scale: (0, 1));
    expect(
      thin.past(paper),
      paper.expandToInclude(const Rect.fromLTRB(35, -2, 36, 83)),
    );
    final taken = thin.takes(paper);
    expect((taken.left, taken.right), (-100000, 100000));
    expect(taken.expandToInclude(paper), taken);
  });

  test('what is thrown is as much farther from its light, and all the way '
      'what lies at the light alone, wherever it falls', () {
    PlacedPicture thrown(double far) =>
        PlacedPicture.thrown(paper, (50, 40), far: far);
    const past = Rect.fromLTRB(130, 100, 150, 110);
    const before = Rect.fromLTRB(-20, -10, -5, -2);
    const light = Rect.fromLTRB(50, 40, 50, 40);
    for (final (far, shows, there) in const [
      (0.5, past, Rect.fromLTRB(90, 70, 100, 75)),
      (0.5, before, Rect.fromLTRB(15, 15, 22.5, 19)),
      (1.0, past, light),
      (1.0, before, light),
    ]) {
      final read = thrown(far).takes(shows);
      final most = there.inflate(4).expandToInclude(shows);
      expect(read.expandToInclude(there), read, reason: '$far, $shows');
      expect(most.expandToInclude(read), most, reason: '$far, $shows');
    }
    // What lies at the light falls everywhere.
    const everywhere = Rect.fromLTRB(-140, -70, 220, 170);
    expect(thrown(1).lays, everywhere, reason: 'premise');
    expect(thrown(1).past(const Rect.fromLTRB(45, 35, 55, 45)), everywhere);
    // And what lies elsewhere nowhere.
    const elsewhere = Rect.fromLTRB(100, 90, 110, 100);
    expect(thrown(1).past(elsewhere), elsewhere);
  });

  test('a map that runs to its horizon where it is asked takes all there is, '
      'and one that steepens draws all it lays', () {
    PlacedPicture deeper(double by) => PlacedPicture.pin(
      paper,
      first: (paper.left, paper.top),
      forth: [1, 0, 0, 0, 1, 0, by, 0, 1],
      back: [1, 0, 0, 0, 1, 0, -by, 0, 1],
    );
    // Fifty pixels before its first corner.
    const over = Rect.fromLTRB(-80, 20, -60, 30);
    expect(deeper(-0.02).takes(over), over.expandToInclude(paper));

    final steepens = deeper(0.05);
    const near = Rect.fromLTRB(-18, 40, -10, 50);
    expect(steepens.past(near).width, lessThan(steepens.lays.width));
    const far = Rect.fromLTRB(90, 40, 98, 50);
    expect(steepens.past(far), far.expandToInclude(steepens.lays));
  });

  test('what lies past the paper is drawn by what reads it alone', () {
    const off = Rect.fromLTRB(110, 40, 130, 60);
    for (final (law, _) in [
      laws['an offset']!,
      laws['a pin']!,
      laws['corners that cross']!,
    ]) {
      expect(law.past(off), off);
    }
    // A mirror before its line and a lens read what lies there.
    final mirror = PlacedPicture.mirror(paper, (130, 40), degrees: 0);
    expect(mirror.past(off).right, greaterThan(140));
    // And where none of it is laid, nothing is read — a mirror lays past its
    // line as far as there is to see, a transform all of that.
    const away = Rect.fromLTRB(-100, -60, -90, -50);
    for (final MapEntry(key: said, value: (law, _)) in laws.entries) {
      if (!said.startsWith('a mirror') && said != 'a transform') {
        expect(law.takes(away), away, reason: said);
      }
    }
  });

  test('a wall and a turn draw all they lay of any of the paper, and read '
      'any of it', () {
    final wall = TiledWall(
      paper,
      (40, 50),
      tile: (0.5, 0.25),
      laid: (0.5, 1.5),
      mirrored: false,
      phase: 0,
      rows: false,
    );
    expect(wall.lays, const Rect.fromLTRB(10, -10, 70, 110));
    const box = Rect.fromLTRB(20, 40, 41, 52);
    const off = Rect.fromLTRB(110, 40, 130, 60);
    expect(wall.past(box), wall.lays);
    expect(wall.takes(box), paper);
    expect((wall.past(off), wall.takes(off)), (off, off));
    // On what it lays, off the paper.
    const over = Rect.fromLTRB(20, -5, 41, 5);
    expect(wall.past(over), over);
    expect(wall.takes(over), over.expandToInclude(paper));

    final turn = PolarTurn(paper, back: false, goes: 1);
    expect((turn.past(box), turn.takes(box)), (paper, paper));
    expect((turn.past(off), turn.takes(off)), (off, off));
    // Half a pixel of once round the paper, however narrow it is.
    int round(double width) => PolarTurn(
      Rect.fromLTWH(0, 0, width, 20),
      back: true,
      goes: 1,
    ).words[8];
    expect([round(2), round(1)], [1 << 30, 1 << 31]);
    // Its height for as far out as half its shorter side, and no word past
    // 2^32 of a sliver.
    int down(double height) => PolarTurn(
      Rect.fromLTWH(0, 0, 4, height),
      back: false,
      goes: 1,
    ).words[9];
    expect([down(4), down(30)], [2 << 16, 15 << 16]);
    expect(down(131072 * 4), 0xffffffff);
  });

  test('every other column of a wall is pushed by its height, and every other '
      'row by its width, within two tiles', () {
    TiledWall wall({
      double phase = 0,
      bool rows = false,
      double tile = 0.5,
      double laid = 1,
    }) => TiledWall(
      paper,
      (40, 50),
      tile: (tile, tile),
      laid: (laid, laid),
      mirrored: false,
      phase: phase,
      rows: rows,
    );
    double pixels(TiledWall wall, int at) =>
        (wall.words[at] | signed(wall.words[at + 1]) << 32) / (1 << 24);
    double pushed(double phase, {bool rows = false}) =>
        pixels(wall(phase: phase, rows: rows), 13);
    expect([pushed(90), pushed(90, rows: true)], [20, 30]);
    expect([pushed(-90), pushed(360 * 7 + 90)], [-20, -60]);
    expect(pushed(3600000, rows: true), 0);
    // A tile is a pixel at the least, the mean of all of it.
    final least = wall(tile: 0.0001);
    expect((pixels(least, 5), pixels(least, 7)), (120, 80));
    // And no more of it is laid than there is to see.
    expect(wall(laid: 300).lays, board);
  });

  test('an offset stays put by none of the paper or by all of it', () {
    expect(PlacedPicture.staysPut(paper, (0, 0)), isTrue);
    expect(PlacedPicture.staysPut(paper, (-240, 80)), isTrue);
    expect(PlacedPicture.staysPut(paper, (0, 1)), isFalse);
    expect(PlacedPicture.staysPut(paper, (0.1, 80)), isFalse);
  });

  test('one map lays a picture between corners that turn one way, and none '
      'between corners that cross, dent or stand in a line', () {
    const round = [(0.0, 0.0), (50.0, 5.0), (60.0, 40.0), (-5.0, 45.0)];
    expect(PictureByRows.oneMapLays(round), isTrue);
    expect(PictureByRows.oneMapLays(round.reversed.toList()), isTrue);
    final [first, second, third, last] = round;
    for (final corners in [
      [first, second, last, third],
      [first, third, second, last],
      [first, second, (15.0, 15.0), last],
      [first, second, (22.5, 25.0), last],
      [first, first, third, last],
      [first, first, first, first],
    ]) {
      expect(PictureByRows.oneMapLays(corners), isFalse, reason: '$corners');
    }
  });

  test('a picture laid by its rows is halved as often as it is laid '
      'smaller', () {
    List<(double, double)> crossing(double times) => [
      for (final (x, y) in const [
        (0.0, 0.0),
        (120.0, 0.0),
        (0.0, 80.0),
        (120.0, 80.0),
      ])
        (x * times, 10 + y * times),
    ];
    // Two triangles that meet in the middle hold half of what lies round
    // them.
    int halved(double times) =>
        PictureByRows(paper, crossing(times)).words[4];
    expect(
      [for (final times in [1.0, 0.9, 0.5, 0.45, 0.25, 0.2, 0.02]) halved(times)],
      [0, 1, 1, 2, 2, 3, 3],
    );
    final laid = PictureByRows(paper, crossing(0.5));
    // Sixty pixels wide: sixteen spans, and one end more, to a run.
    expect(laid.words[5], 4);
    expect(
      laid.words.length,
      10 + 40 * 2 * 2 * (3 + 2 * 17),
      reason: 'two a pixel down',
    );
    // It lies on the middle of one row of pixels, though the corners of two
    // are in it.
    final flat = PictureByRows(const Rect.fromLTWH(0, 0, 40, 10), const [
      (0, 0.6),
      (100, 0.6),
      (100, 2.4),
      (0, 2.4),
    ]);
    expect(flat.words[4], 1);
  });

  /// The runs of [law] as its kernel reads them, two a row of it, by their
  /// words.
  List<List<int>> runsOf(PictureByRows law) {
    final words = law.words;
    final each = runWordsOf(law);
    return [
      for (var at = 10; at < words.length; at += each)
        [for (final word in words.sublist(at, at + each)) signed(word)],
    ];
  }

  test('🚨a shape turned a quarter round draws its picture turned, and what '
      'lies on a side is as far along it as in the picture', () {
    // Laid no smaller than it is: a pixel is read at its middle alone.
    const square = Rect.fromLTWH(0, 0, 60, 60);
    const corners = [(10.0, 12.0), (90.0, 20.0), (40.0, 45.0), (15.0, 88.0)];
    final law = PictureByRows(square, corners);
    expect(law.words[4], 0, reason: '⛔premise');
    final upright = laidByRows(law);
    // (x, y) at (100 − y, x), a quarter clockwise.
    final turned = laidByRows(
      PictureByRows(square, [
        for (final (x, y) in corners) (100 - y, x),
      ]),
    );
    var most = 0.0;
    for (final (x, y) in const [(20, 20), (45, 25), (60, 22), (20, 60), (30, 40)]) {
      final (u, v) = upright(x, y)!;
      final (across, down) = turned(99 - y, x)!;
      most = math.max(most, math.max((u - across).abs(), (v - down).abs()));
    }
    expect(most, lessThan(0.1));
    // Half of the way from the first corner to the last.
    final (u, v) = upright(12, 49)!;
    expect(u, closeTo(0, 0.1));
    expect(v, closeTo(29.1, 0.1));
  });

  test('a row that lies on a side but for a hair is read as the side is', () {
    const hair = 12.5 - 1e-9;
    final law = PictureByRows(const Rect.fromLTWH(0, 0, 60, 60), const [
      (10, hair),
      (90, hair),
      (90, 90),
      (10, 90),
    ]);
    expect(law.words[4], 0, reason: '⛔premise: a row by its middle, 12.5');
    final (u, v) = laidByRows(law)(49, 12)!;
    // 39.5 of 80 along it, of sixty: a pixel by its corner.
    expect(u, closeTo(39.5 / 80 * 60 - 0.5, 0.1));
    expect(v, 0, reason: 'its first row, held at the edge');
  });

  test('a row in parts is drawn by where the middle of each lies', () {
    expect(small.words[4], 2, reason: '⛔premise: four a pixel');
    final runs = runsOf(small);
    for (var part = 0; part < 4; part += 1) {
      final row = (30 - small.lays.top.round()) * 4 + part;
      // Its side from (45, 45) up to (0, 20).
      final y = 30 + (part + 0.5) / 4;
      expect(runs[row * 2][0], closeTo((y - 20) * 1.8 * 1024, 1));
    }
  });

  test('a row that meets all four sides is drawn from the first to the '
      'second and from the third to the fourth', () {
    // Dented from above: two horns, whose sides the middle of the row at 38
    // meets at 23.75, 71.25, 128.75 and 176.25.
    final law = PictureByRows(paper, const [
      (0, 10),
      (100, 50),
      (200, 10),
      (100, 130),
    ]);
    expect(law.words[4], 0, reason: '⛔premise: one a pixel');
    final row = (38 - law.lays.top.round()) * 2;
    expect(
      [
        for (final [begins, ends, ...] in runsOf(law).sublist(row, row + 2))
          (begins, ends),
      ],
      [
        ((28.5 / 1.2 * 1024).round(), 71.25 * 1024),
        (128.75 * 1024, ((200 - 28.5 / 1.2) * 1024).round()),
      ],
    );
  });

  test('a run is held to what is laid, and a sliver of one is told over a '
      'pixel', () {
    for (final corners in const [
      [(-1e7, 0.0), (1e7, 40.0), (-1e7, 95.0), (1e7, 80.0)],
      // Its last rows lie past the pasteboard's right.
      [(50.0, 10.0), (500.0, 20.0), (40.0, 90.0), (450.0, 95.0)],
    ]) {
      final law = PictureByRows(paper, corners);
      final runs = runsOf(law);
      expect(runs.any((run) => run[1] > run[0]), isTrue, reason: '⛔premise');
      for (final [begins, ends, ...] in runs) {
        expect(begins, lessThanOrEqualTo(ends));
        if (ends > begins) {
          expect(begins, greaterThanOrEqualTo(law.lays.left * 1024));
          expect(ends, lessThanOrEqualTo(law.lays.right * 1024));
        }
      }
    }
    // All of the picture's width over a 170th of a pixel: its first end the
    // one side's, and every other past it the other's.
    final [begins, ends, each, first, _, last, _] = runsOf(
      PictureByRows(paper, const [
        (0.3004, 20),
        (0.3064, 20),
        (0.3004, 60),
        (0.3064, 60),
      ]),
    ).firstWhere((run) => run[1] > run[0]);
    expect(ends - begins, inInclusiveRange(1, 12));
    // One span, 2^35 to it, over the 1024 parts of a pixel.
    expect(each, 1 << 25);
    for (final read in [first, last]) {
      expect(read, inInclusiveRange(-512, 120 * 1024 - 512));
    }
    expect(last, 120 * 1024 - 512);
  });

  test('corners with no picture between them lay nothing', () {
    for (final corners in const [
      [(5.0, 20.0), (5.0, 20.0), (5.0, 20.0), (5.0, 20.0)],
      [(5.0, 20.0), (50.0, 20.0), (80.0, 20.0), (30.0, 20.0)],
      [(5.0, 1020.0), (50.0, 1020.0), (5.0, 1090.0), (50.0, 1090.0)],
    ]) {
      final law = PictureByRows(paper, corners);
      final runs = law.words.sublist(10);
      expect(runs, isNotEmpty);
      expect(runs.every((word) => word == 0), isTrue, reason: '$corners');
    }
  });
}
