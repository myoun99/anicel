import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/key_line.dart';
import 'package:anicel/src/models/key_range_move.dart'
    show transformKeyLineUnion;
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/transform_track.dart';

/// 🗣️유저 2026-12-01: 「멈춘구간은 선 안긋도록」 · 「타임라인행도 끊도록
/// 통일하자」 — and 2026-12-02 (Q1 「키 행 전부」): 「이걸 fx의 기본
/// 규칙으로」. Every keyed row draws the line between its keys over the
/// stretches its value moves along, read off its keys.
void main() {
  PropertyTrack<double> keyed(Map<int, PropertyKey<double>> keys) =>
      PropertyTrack(keys: keys);

  PropertyKey<double> at(double value, {KeyExit? out}) =>
      PropertyKey(value, outgoing: out ?? KeySide.linear);

  group('a lane\'s line', () {
    test('🎯over the stretches it moves along, none over the one it stands '
        'still along — the keys either side the same value', () {
      expect(
        keyLineStretchesOf(
          keyed({0: at(0), 5: at(40), 14: at(40), 23: at(80)}),
        ),
        [(first: 0, last: 5), (first: 14, last: 23)],
      );
    });

    test('moves that meet are one run', () {
      expect(keyLineStretchesOf(keyed({0: at(0), 5: at(40), 14: at(80)})), [
        (first: 0, last: 14),
      ]);
    });

    test('a key that holds stands still to the next, whatever it holds', () {
      expect(
        keyLineStretchesOf(
          keyed({0: at(0), 5: at(40, out: KeyExit.hold), 14: at(80)}),
        ),
        [(first: 0, last: 5)],
      );
    });

    test('a key on the very next frame is jumped to, not moved to', () {
      expect(keyLineStretchesOf(keyed({4: at(0), 5: at(40)})), isEmpty);
    });

    test('a place keyed twice stands still on a smooth path — an auto key '
        'reaches a third of the way to its neighbour, here none', () {
      final copied = PropertyTrack<CanvasPoint>(
        keys: {
          0: PropertyKey(CanvasPoint(x: 0, y: 0)),
          5: PropertyKey(CanvasPoint(x: 9, y: 0), path: KeyPath.auto),
          14: PropertyKey(CanvasPoint(x: 9, y: 0), path: KeyPath.auto),
          23: PropertyKey(CanvasPoint(x: 18, y: 0), path: KeyPath.auto),
        },
      );
      expect(keyLineStretchesOf(copied), [
        (first: 0, last: 5),
        (first: 14, last: 23),
      ]);
    });

    for (final (side, bent) in [
      (
        'ahead of the first',
        {
          0: PropertyKey(
            CanvasPoint(x: 0, y: 0),
            path: const JoinedPath(degrees: 90, ahead: 4, behind: 4),
          ),
          9: PropertyKey(CanvasPoint(x: 0, y: 0)),
        },
      ),
      (
        'behind the second',
        {
          0: PropertyKey(CanvasPoint(x: 0, y: 0)),
          9: PropertyKey(
            CanvasPoint(x: 0, y: 0),
            path: SplitPath(
              ahead: CanvasPoint(x: 0, y: 0),
              behind: CanvasPoint(x: 3, y: 3),
            ),
          ),
        },
      ),
    ]) {
      test('a handle placed $side loops the path off the place: it moves',
          () {
        expect(
          keyLineStretchesOf(PropertyTrack<CanvasPoint>(keys: bent)),
          [(first: 0, last: 9)],
        );
      });
    }

    test('a key alone, and no key, has none', () {
      expect(keyLineStretchesOf(keyed({3: at(1)})), isEmpty);
      expect(keyLineStretchesOf(PropertyTrack<double>.empty()), isEmpty);
    });
  });

  group('a group\'s line', () {
    test('wherever any member moves — a stop in one under another\'s move '
        'is covered', () {
      expect(
        unionKeyLineStretches([
          [(first: 0, last: 5)],
          [(first: 3, last: 9), (first: 20, last: 24)],
          [(first: 9, last: 12)],
        ]),
        [(first: 0, last: 12), (first: 20, last: 24)],
      );
    });

    test('a member\'s short move inside another\'s long one leaves it '
        'whole', () {
      expect(
        unionKeyLineStretches([
          [(first: 0, last: 12)],
          [(first: 3, last: 5)],
        ]),
        [(first: 0, last: 12)],
      );
    });

    test('a transform\'s header: its lanes\' one line', () {
      final track = TransformTrack.empty().copyWith(
        position: PropertyTrack<CanvasPoint>(
          keys: {
            0: PropertyKey(CanvasPoint(x: 0, y: 0)),
            5: PropertyKey(CanvasPoint(x: 9, y: 0)),
            14: PropertyKey(CanvasPoint(x: 9, y: 0)),
          },
        ),
        rotation: keyed({14: at(0), 23: at(90)}),
      );
      expect(transformKeyLineUnion(track), [
        (first: 0, last: 5),
        (first: 14, last: 23),
      ]);
    });
  });
}
