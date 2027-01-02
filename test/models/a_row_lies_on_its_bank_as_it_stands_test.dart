import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cel_rekey.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/row_on_its_bank.dart';
import 'package:anicel/src/models/timeline_exposure.dart';

/// 상담 2027-01-01: two rows linked with each other show one bank of cels,
/// and an edit of the one was read from it before an edit of the other
/// wrote it.
void main() {
  Frame cel(String id, {String? name}) =>
      Frame(id: FrameId(id), duration: 1, name: name);
  Layer row(List<Frame> cels, {List<String> shows = const []}) => Layer(
    id: const LayerId('row'),
    name: 'A',
    frames: cels,
    timeline: {
      for (final (at, id) in shows.indexed)
        at: TimelineExposure.drawing(FrameId(id), length: 1),
    },
  );

  /// What an edit of [before] into [after] leaves on [bank].
  List<Frame> left(Layer before, Layer after, List<Frame> bank) =>
      rowOnItsBank(after, before: before, bank: bank).frames;

  final (a, b, c, d) = (cel('a'), cel('b'), cel('c'), cel('d'));

  test('a cel come since stands, beside the one the edit brings', () {
    expect(left(row([a]), row([a, b]), [a, c]), [a, c, b]);
  });

  test('one gone since stays gone, and one the edit takes out goes', () {
    expect(left(row([a, b, c]), row([a, b]), [a, c, d]), [a, d]);
  });

  test('one changed since stands so, and one the edit changes as it does',
      () {
    final (named, renamed) = (cel('a', name: '1'), cel('b', name: '2'));
    expect(left(row([a, b]), row([a, renamed]), [named, b]), [named, renamed]);
  });

  test('one let go of by the row it was carried off stands in the row it '
      'comes to', () {
    final before = row([a, b], shows: ['a']);
    final after = row([a, b], shows: ['a', 'b']);
    expect(left(before, after, [a]), [a, b]);
    expect(
      rowOnItsBank(after, before: before, bank: [a]).timeline,
      after.timeline,
    );
  });

  test('🚨one another row shows stays, in its place, though the edit takes '
      'every cel out — the rest go', () {
    List<Frame> beside(Set<FrameId> shown) => rowOnItsBank(
      row([d]),
      before: row([a, b, c]),
      bank: [a, b, c],
      shownBeside: shown,
    ).frames;
    expect(beside({b.id}), [b, d]);
    expect(beside(const {}), [d]);
  });

  group('every cel gives its picture once', () {
    CelPictureMove move(String from, String cel, String to, String onto) => (
      fromRow: LayerId(from),
      fromCel: FrameId(cel),
      toRow: LayerId(to),
      toCel: FrameId(onto),
    );
    Object bankOf(LayerId row) => row.value.substring(0, 1);

    test('and the same twice is once', () {
      expect(
        everyCelGivesOnce([
          move('a1', 'x', 'b1', 'y'),
          move('a2', 'x', 'b2', 'y'),
        ], bankOf: bankOf),
        isTrue,
      );
    });

    test('⛔not to two, from whichever of its rows', () {
      expect(
        everyCelGivesOnce([
          move('a1', 'x', 'b1', 'y'),
          move('a2', 'x', 'b1', 'z'),
        ], bankOf: bankOf),
        isFalse,
      );
    });

    test('a cel of the same name in another bank is another', () {
      expect(
        everyCelGivesOnce([
          move('a1', 'x', 'b1', 'y'),
          move('c1', 'x', 'b1', 'z'),
        ], bankOf: bankOf),
        isTrue,
      );
    });
  });
}
