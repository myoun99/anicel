import 'dart:typed_data';
import 'dart:ui' show Rect;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/place_law.dart';
import 'package:anicel/src/core/warp_style.dart';
import 'package:anicel/src/core/warped_patch.dart';

import '../helpers/a_bicubic_patch.dart';

/// What the engine is told of a picture bent, and what of it is read and
/// drawn.
void main() {
  const paper = Rect.fromLTWH(-40, 20, 300, 210);

  WarpNet net(WarpStyle style, double bend) =>
      style.net(bend, width: paper.width, height: paper.height);

  /// The pixels its words say it lays.
  Rect lays(WarpedPatch patch) {
    final [left, top, right, bottom] = Int32List.sublistView(
      patch.words,
      4,
      8,
    );
    return Rect.fromLTRB(
      left.toDouble(),
      top.toDouble(),
      right.toDouble(),
      bottom.toDouble(),
    );
  }

  test('its words are the paper, what it lays, and the net as doubles', () {
    final arch = net(WarpStyle.arch, 0.5);
    final patch = WarpedPatch(paper, arch);
    expect(patch.kind, PlaceLawKind.warped);
    expect(patch.words, hasLength(74));
    expect(Int32List.sublistView(patch.words, 0, 4), [-40, 20, 260, 230]);
    expect(patch.words.sublist(8, 10), [1, 1], reason: 'patches of it');
    expect(Float64List.sublistView(patch.words, 10), [
      for (final (x, y) in arch) ...[x, y],
    ]);
  });

  test('of several patches they are where those meet too, and it lays what '
      'they all do', () {
    // Two across and two down, the net's middle place carried far off.
    final net = [
      for (var down = 0; down < 7; down += 1)
        for (var across = 0; across < 7; across += 1)
          (across * 50.0, down * 35.0),
    ];
    final still = WarpedPatch(
      paper,
      net,
      across: const [0, 0.4, 1],
      down: const [0, 0.7, 1],
    );
    expect(still.words, hasLength(10 + 2 * (1 + 1 + 2 * 49)));
    expect(still.words.sublist(8, 10), [2, 2]);
    expect(Float64List.sublistView(still.words, 10, 14), [0.4, 0.7]);
    final drawn = [...net]..[3 * 7 + 3] = (150, 380);
    final far = WarpedPatch(
      paper,
      drawn,
      across: const [0, 0.4, 1],
      down: const [0, 0.7, 1],
    );
    expect(lays(still).bottom, lessThan(20 + 215));
    expect(lays(far).bottom, greaterThan(20 + 380));
  });

  test('a pixel of a narrow patch drawn wide is as wide as that draws it', () {
    // A tenth of the paper drawn half of it: 30 of its pixels over 150, and
    // down 21 over 105. One is 5 of what is drawn, and so soft is the edge.
    final net = [
      for (var down = 0; down < 7; down += 1)
        for (var across = 0; across < 7; across += 1)
          (across * 50.0, down * 35.0),
    ];
    final wide = lays(
      WarpedPatch(paper, net, across: const [0, .1, 1], down: const [0, .5, 1]),
    );
    expect((wide.left, wide.top), (-40 - 5, 20 - 5));
    final high = lays(
      WarpedPatch(paper, net, across: const [0, .5, 1], down: const [0, .1, 1]),
    );
    expect((high.left, high.top), (-40 - 5, 20 - 5));
  });

  test('it lays all the paper is drawn to, and a pixel of it as large as '
      'one is drawn there', () {
    for (final style in WarpStyle.values) {
      for (final bend in const [-1.0, -0.5, 0.5, 1.0]) {
        final bent = net(style, bend);
        final laid = lays(WarpedPatch(paper, bent));
        for (var at = 0; at < 21 * 21; at += 1) {
          final (:drawn, :across, :down, face: _) = patchAt(
            bent,
            at % 21 / 20,
            at ~/ 21 / 20,
          );
          final (x, y) = (drawn.$1 + paper.left, drawn.$2 + paper.top);
          final pixel = [
            across.$1.abs() / paper.width,
            across.$2.abs() / paper.width,
            down.$1.abs() / paper.height,
            down.$2.abs() / paper.height,
          ].reduce((one, other) => one > other ? one : other);
          final round = Rect.fromLTRB(
            x - pixel,
            y - pixel,
            x + pixel,
            y + pixel,
          ).intersect(widestPasteboardOf(paper));
          expect(
            laid.expandToInclude(round),
            laid,
            reason: '$style by $bend: $round',
          );
        }
      }
    }
  });

  test('it lays no more than there is to see round its paper', () {
    final far = WarpedPatch(paper, net(WarpStyle.arc, 1));
    final board = widestPasteboardOf(paper);
    expect(lays(far).expandToInclude(board), board);
    expect(lays(far).left, greaterThan(board.left), reason: '⛔premise');
  });

  test('all that lies on its paper may show anywhere on it, and what lies '
      'off that is as it was', () {
    final patch = WarpedPatch(paper, net(WarpStyle.arch, 0.5));
    const on = Rect.fromLTWH(100, 100, 4, 4);
    expect(patch.past(on), lays(patch));
    expect(patch.takes(on), paper);
    const off = Rect.fromLTWH(-900, 0, 4, 4);
    expect(patch.past(off), off);
    expect(patch.takes(off), off);
  });
}
