import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/argb_channels.dart';
import 'package:anicel/src/core/bounded_memo.dart';
import 'package:anicel/src/core/byte_needle.dart';
import 'package:anicel/src/core/contain_rect.dart';
import 'package:anicel/src/core/copy_with_sentinel.dart';
import 'package:anicel/src/core/identity_memo.dart';
import 'package:anicel/src/core/inserted_at.dart';
import 'package:anicel/src/core/item_beside.dart';
import 'package:anicel/src/core/mapped_or_same.dart';
import 'package:anicel/src/core/rgba_premultiply.dart';
import 'package:anicel/src/core/set_toggle.dart';
import 'package:anicel/src/core/signed_memo.dart';
import 'package:anicel/src/core/the_last_at_or_before.dart';
import 'package:anicel/src/core/unit_direction.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/rgba_image_bytes.dart';
import 'package:anicel/src/services/brush_preset_id_mint.dart';

import '../helpers/pinned_fingerprints.dart';

/// The small shared laws in `core` and beside it — each one replaced two
/// to four hand-written copies, and none was named by a test (the audit's
/// untested-file pass, 2026-09-05).
void main() {
  test('bytesAreAt: the wanted bytes stand there whole, or not at all', () {
    final bytes = Uint8List.fromList([1, 2, 3, 4]);
    expect(bytesAreAt(bytes, [1, 2]), isTrue);
    expect(bytesAreAt(bytes, [1, 3]), isFalse);
    expect(bytesAreAt(bytes, [3, 4], 2), isTrue, reason: 'to the last byte');
    expect(bytesAreAt(bytes, [4, 5], 3), isFalse, reason: 'past the end');
    expect(bytesAreAt(bytes, [1, 2, 3, 4, 5]), isFalse);
    expect(bytesAreAt(bytes, const []), isTrue);
  });

  group('argb channels — the four bytes of 0xAARRGGBB, named once', () {
    test('each accessor reads its own byte and nothing of its neighbours', () {
      expect(argbAlpha(0x80123456), 0x80);
      expect(argbRed(0x80123456), 0x12);
      expect(argbGreen(0x80123456), 0x34);
      expect(argbBlue(0x80123456), 0x56);
    });

    test('a full-range colour masks to bytes — no sign, no spill', () {
      expect(argbAlpha(0xFFFFFFFF), 0xFF);
      expect(argbRed(0x00FF0000), 0xFF);
      expect(argbGreen(0x0000FF00), 0xFF);
      expect(argbBlue(0x000000FF), 0xFF);
      expect(argbRed(0xFF00FFFF), 0);
    });
  });

  group('IdentityMemo — rebuilt when the identity or the key moves, and '
      'only then', () {
    test('the same identity and key answers the SAME instance without a '
        'second build', () {
      final memo = IdentityMemo<List<int>>();
      final subject = Object();
      var builds = 0;
      List<int> build() {
        builds += 1;
        return [builds];
      }

      final first = memo.resolve(identity: subject, key: 'a', build: build);
      final again = memo.resolve(identity: subject, key: 'a', build: build);
      expect(identical(first, again), isTrue);
      expect(builds, 1);
    });

    test('a new identity rebuilds; so does a new key on the old identity', () {
      final memo = IdentityMemo<int>();
      final one = Object();
      final two = Object();
      var builds = 0;
      int build() => ++builds;

      expect(memo.resolve(identity: one, key: 1, build: build), 1);
      expect(memo.resolve(identity: two, key: 1, build: build), 2);
      expect(memo.resolve(identity: two, key: 2, build: build), 3);
      expect(memo.resolve(identity: two, key: 2, build: build), 3);
    });

    test('identity is `identical`, never `==` — an equal-but-distinct '
        'object is a change (a Project\'s == is a deep value compare)', () {
      final memo = IdentityMemo<int>();
      var builds = 0;
      int build() => ++builds;
      expect(memo.resolve(identity: _Twin(), build: build), 1);
      expect(memo.resolve(identity: _Twin(), build: build), 2);
      final same = _Twin();
      expect(memo.resolve(identity: same, build: build), 3);
      expect(memo.resolve(identity: same, build: build), 3);
    });
  });

  group('BoundedMemo — built once, and let go whole when it is full', () {
    test('a key asked again answers the SAME value without a second '
        'build', () {
      final memo = BoundedMemo<int, List<int>>(4);
      var builds = 0;
      List<int> build() => [++builds];

      final first = memo.resolve(1, build);
      expect(identical(memo.resolve(1, build), first), isTrue);
      expect(builds, 1);
    });

    test('one more than it holds starts it over — every value goes, not '
        'the oldest (a recency shuffle a dab was the dab share\'s cost)', () {
      final memo = BoundedMemo<int, List<int>>(2);
      var builds = 0;
      List<int> build() => [++builds];

      memo
        ..resolve(1, build)
        ..resolve(2, build)
        ..resolve(3, build);
      expect(builds, 3);
      memo.resolve(3, build);
      expect(builds, 3, reason: 'the value it started over with is held');
      memo.resolve(2, build);
      expect(builds, 4, reason: 'the newest it held went with the rest');
    });
  });

  group('BoundedMemoOn — a bounded memo of its own for each source', () {
    test('a source asked again under a key answers the SAME value; another '
        'source builds its own', () {
      final memo = BoundedMemoOn<int, List<int>>('test', 4);
      final one = Object();
      final other = Object();
      var builds = 0;
      List<int> build() => [++builds];

      final first = memo.resolve(one, 1, build);
      expect(memo.resolve(one, 1, build), same(first));
      expect(memo.resolve(other, 1, build), isNot(same(first)));
      expect(memo.resolve(one, 2, build), isNot(same(first)));
      expect(builds, 3);
    });

    test('a source past its bound starts ITS memo over, and no other '
        'source\'s', () {
      final memo = BoundedMemoOn<int, List<int>>('test', 2);
      final one = Object();
      final other = Object();
      var builds = 0;
      List<int> build() => [++builds];

      final kept = memo.resolve(other, 1, build);
      memo
        ..resolve(one, 1, build)
        ..resolve(one, 2, build)
        ..resolve(one, 3, build);
      expect(builds, 4);
      memo.resolve(one, 1, build);
      expect(builds, 5, reason: 'its own memo started over');
      expect(memo.resolve(other, 1, build), same(kept));
      expect(builds, 5, reason: 'the other source kept what it had');
    });
  });

  group('SignedMemo — one value per source, kept while the signature is the '
      'same by the memo\'s own law', () {
    test('the same source under the same signature answers the SAME value '
        'without a second make', () {
      final memo = SignedMemo<int, List<int>>('test');
      final source = Object();
      var makes = 0;
      List<int> make() => [++makes];

      final first = memo.resolve(source, 7, make);
      expect(identical(memo.resolve(source, 7, make), first), isTrue);
      expect(makes, 1);
    });

    test('a new signature makes it again and keeps only that — the old '
        'signature asked again makes it a third time', () {
      final memo = SignedMemo<int, int>('test');
      final source = Object();
      var makes = 0;
      int make() => ++makes;

      expect(memo.resolve(source, 1, make), 1);
      expect(memo.resolve(source, 2, make), 2);
      expect(memo.resolve(source, 2, make), 2);
      expect(memo.resolve(source, 1, make), 3, reason: 'one per source');
    });

    test('each source keeps its own, on its identity', () {
      final memo = SignedMemo<int, int>('test');
      final one = _Twin();
      final two = _Twin();
      var makes = 0;
      int make() => ++makes;

      expect(memo.resolve(one, 0, make), 1);
      expect(memo.resolve(two, 0, make), 2, reason: 'equal, not the same');
      expect(memo.resolve(one, 0, make), 1);
      expect(memo.resolve(two, 0, make), 2);
    });

    test('what makes two signatures the same is the memo\'s: `==` unless '
        'it says otherwise', () {
      final source = Object();
      var makes = 0;
      int make() => ++makes;

      final byValue = SignedMemo<_Twin, int>('test');
      expect(byValue.resolve(source, _Twin(), make), 1);
      expect(byValue.resolve(source, _Twin(), make), 1);
      final byIdentity = SignedMemo<_Twin, int>('test', same: identical);
      expect(byIdentity.resolve(source, _Twin(), make), 2);
      expect(byIdentity.resolve(source, _Twin(), make), 3);
      final byValues = SignedMemo<List<double>, int>('test', same: listEquals);
      expect(byValues.resolve(source, [1, 2], make), 4);
      expect(byValues.resolve(source, [1, 2], make), 4);
    });

    test('a value that was made null is kept, not made again', () {
      final memo = SignedMemo<int, int?>('test');
      final source = Object();
      var makes = 0;
      int? make() {
        makes += 1;
        return null;
      }

      expect(memo.resolve(source, 0, make), isNull);
      expect(memo.resolve(source, 0, make), isNull);
      expect(makes, 1);
    });

    test('a lookup answers what is kept, under whatever signature, and '
        'makes nothing', () {
      final memo = SignedMemo<int, int>('test');
      final source = Object();
      var makes = 0;
      int make() => ++makes;

      expect(memo.keptOf(source), isNull, reason: 'nothing made yet');
      memo.resolve(source, 1, make);
      memo.resolve(source, 2, make);
      expect(memo.keptOf(source), 2, reason: 'the newest');
      expect(memo.keptOf(Object()), isNull, reason: 'another source\'s');
      expect(makes, 2);
    });
  });

  group('premultiply — one rounding, or a seam between a stroke and its '
      'landed pixels', () {
    Uint8List pixel(int r, int g, int b, int a) =>
        Uint8List.fromList([r, g, b, a]);

    test('opaque bytes are left EXACTLY alone', () {
      final bytes = pixel(10, 200, 255, 255);
      premultiplyRgbaInPlace(bytes);
      expect(bytes, [10, 200, 255, 255]);
    });

    test('a transparent pixel loses its colour — a premultiplied buffer '
        'with colour under alpha 0 blends as a halo', () {
      final bytes = pixel(10, 200, 255, 0);
      premultiplyRgbaInPlace(bytes);
      expect(bytes, [0, 0, 0, 0]);
    });

    test('mul255Round is the app-wide rounding, not a plain divide', () {
      // 128 * 128 / 255 = 64.25; the app's rounding answers 64, and the
      // exact quarter-way cases are where a drifted copy shows.
      expect(mul255Round(128, 128), 64);
      expect(mul255Round(255, 255), 255);
      expect(mul255Round(255, 128), 128);
      expect(mul255Round(1, 1), 0);
      expect(mul255Round(0, 200), 0);
    });

    test('every value round-trips at full alpha', () {
      for (var value = 0; value <= 255; value += 1) {
        expect(mul255Round(value, 255), value, reason: 'value $value');
      }
    });

    test('the copy leaves the source straight', () {
      final straight = pixel(200, 100, 50, 128);
      final premultiplied = premultipliedRgbaCopy(straight);

      expect(straight, [200, 100, 50, 128], reason: 'untouched');
      expect(premultiplied[3], 128);
      expect(premultiplied[0], mul255Round(200, 128));
    });

    test('a whole buffer is walked, four bytes at a time', () {
      final bytes = Uint8List.fromList([
        ...[255, 255, 255, 0],
        ...[255, 255, 255, 255],
        ...[100, 100, 100, 128],
      ]);
      premultiplyRgbaInPlace(bytes);

      expect(bytes.sublist(0, 4), [0, 0, 0, 0]);
      expect(bytes.sublist(4, 8), [255, 255, 255, 255]);
      expect(bytes.sublist(8, 12), [
        mul255Round(100, 128),
        mul255Round(100, 128),
        mul255Round(100, 128),
        128,
      ]);
    });

    test('the GPU premultiplies the bytes this does — one ledger row, '
        'pinned by both (the engine\'s premultiply.wgsl)', () {
      // Every alpha (outer) by every byte c (inner) as R c, G 255 − c,
      // B 7c mod 256, as the engine's every_byte_by_every_alpha lays them.
      final bytes = Uint8List(256 * 256 * 4);
      var at = 0;
      for (var alpha = 0; alpha <= 255; alpha += 1) {
        for (var c = 0; c <= 255; c += 1) {
          bytes[at++] = c;
          bytes[at++] = 255 - c;
          bytes[at++] = (7 * c) % 256;
          bytes[at++] = alpha;
        }
      }
      premultiplyRgbaInPlace(bytes);
      expect(fingerprintHex(bytes), pinnedFingerprint('surface/premultiply'));
    });

    test('straight bytes for premultiplied ones premultiply back to them '
        'exactly — every channel under every alpha', () {
      for (var alpha = 0; alpha <= 255; alpha += 1) {
        final premultiplied = Uint8List(4 * (alpha + 1));
        for (var channel = 0; channel <= alpha; channel += 1) {
          premultiplied.setAll(4 * channel, [
            channel,
            alpha - channel,
            0,
            alpha,
          ]);
        }
        final straight = straightRgbaFor(premultiplied);
        expect(
          premultipliedRgbaCopy(straight),
          premultiplied,
          reason: 'alpha $alpha',
        );
      }
    });

    test('the straight copy leaves the premultiplied source alone', () {
      final premultiplied = pixel(10, 20, 30, 64);
      final straight = straightRgbaFor(premultiplied);

      expect(premultiplied, [10, 20, 30, 64], reason: 'untouched');
      expect(straight[3], 64);
      expect(straight[0], greaterThan(10));
    });

    test('a channel over its alpha, which no premultiply makes, takes 255', () {
      expect(straightRgbaFor(pixel(200, 101, 100, 100)), [255, 255, 255, 100]);
    });
  });

  group('lastAtOrBefore — where a value falls in ascending ints', () {
    test('the last at or before it; the first where every one is past it',
        () {
      const heads = [0, 100, 130];
      expect(
        [
          for (final at in [-5, 0, 99, 100, 129, 130, 9999])
            lastAtOrBefore(heads, at),
        ],
        [0, 0, 0, 1, 1, 2, 2],
        reason: 'a page is the last head at or before its frame',
      );
    });

    test("a row's cell edges, which begin before its first frame: every "
        'frame finds the edge its stretch starts on', () {
      const edges = [-1, 0, 1, 23, 24, 25];
      expect(
        [
          for (final frame in [0, 1, 2, 22, 23, 24, 25, 400])
            edges[lastAtOrBefore(edges, frame)],
        ],
        [0, 1, 1, 1, 23, 24, 25, 25],
      );
      expect(lastAtOrBefore(const [7], 3), 0, reason: 'one alone');
    });
  });

  group('unitDirection', () {
    test('an axis direction is exactly the axis', () {
      expect(unitDirection(5, 0), (dx: 1.0, dy: 0.0));
      expect(unitDirection(0, -5), (dx: 0.0, dy: -1.0));
    });

    test('a diagonal comes out unit-length', () {
      final direction = unitDirection(3, 4)!;
      expect(direction.dx, closeTo(0.6, 1e-12));
      expect(direction.dy, closeTo(0.8, 1e-12));
    });

    test('🚨a vanishing point MILLIONS of units away still resolves — '
        'squaring before scaling is what overflows', () {
      final direction = unitDirection(3e200, 4e200)!;
      expect(direction.dx, closeTo(0.6, 1e-12));
      expect(direction.dy, closeTo(0.8, 1e-12));
    });

    test('a vanishingly SHORT vector resolves too', () {
      final direction = unitDirection(3e-200, 4e-200)!;
      expect(direction.dx, closeTo(0.6, 1e-12));
      expect(direction.dy, closeTo(0.8, 1e-12));
    });

    test('no direction is null, not a zero vector', () {
      expect(unitDirection(0, 0), isNull);
      expect(unitDirection(double.nan, 1), isNull);
      expect(unitDirection(double.infinity, 1), isNull);
    });
  });

  group('containRect — 늘어난 도장은 도장이 아니다', () {
    test('a wide picture letterboxes: full width, centred vertically', () {
      expect(
        containRect(const Size(200, 100), const Rect.fromLTWH(0, 0, 100, 100)),
        const Rect.fromLTWH(0, 25, 100, 50),
      );
    });

    test('a tall picture pillarboxes: full height, centred horizontally', () {
      expect(
        containRect(const Size(100, 200), const Rect.fromLTWH(0, 0, 100, 100)),
        const Rect.fromLTWH(25, 0, 50, 100),
      );
    });

    test('the slot is honoured where it SITS, not at the origin', () {
      expect(
        containRect(
          const Size(20, 10),
          const Rect.fromLTWH(30, 40, 100, 100),
        ),
        const Rect.fromLTWH(30, 65, 100, 50),
      );
    });

    test('a picture larger than the slot shrinks; a smaller one grows — '
        'contain is a fit, not a cap', () {
      expect(
        containRect(const Size(400, 400), const Rect.fromLTWH(0, 0, 100, 100)),
        const Rect.fromLTWH(0, 0, 100, 100),
      );
      expect(
        containRect(const Size(10, 10), const Rect.fromLTWH(0, 0, 100, 100)),
        const Rect.fromLTWH(0, 0, 100, 100),
      );
    });

    test('an exact-ratio picture fills the slot with nothing left over', () {
      expect(
        containRect(const Size(64, 32), const Rect.fromLTWH(5, 5, 128, 64)),
        const Rect.fromLTWH(5, 5, 128, 64),
      );
    });

    test('a picture with no area answers an empty rect at the slot origin', () {
      expect(
        containRect(Size.zero, const Rect.fromLTWH(7, 9, 100, 100)),
        const Rect.fromLTWH(7, 9, 0, 0),
      );
    });

    test('the side a picture fills is the slot\'s own measure, to the bit — '
        'multiplied back out of the scale it comes back a rounding short, '
        'and that is a margin nobody asked for (F-294)', () {
      expect(
        7 * (115 / 7),
        isNot(115),
        reason: 'fixture: the product misses',
      );

      final across = containRect(
        const Size(7, 1),
        const Rect.fromLTWH(0, 0, 115, 1000),
      );
      expect(across.width, 115);
      expect(across.left, 0);

      final down = containRect(
        const Size(1, 7),
        const Rect.fromLTWH(0, 0, 1000, 115),
      );
      expect(down.height, 115);
      expect(down.top, 0);
    });

    test('content of the slot\'s own shape takes the whole slot — the side '
        'it does not fill comes back a rounding short, and is the slot\'s '
        'own measure too (F-654 ②)', () {
      const content = Size(3, 25);
      const slot = Rect.fromLTWH(10, 20, 131, 25 * (131 / 3));
      expect(
        3 * (slot.height / 25),
        isNot(131),
        reason: 'fixture: the product misses',
      );

      expect(containRect(content, slot), slot);
      expect(containRect(content, slot, leadDown: 0), slot);
    });
  });

  group('containFit — the one contain every fit goes through', () {
    test('says the scale, and the side of the slot the content fills', () {
      expect(
        containFit(const Size(200, 100), const Size(100, 100)),
        (scale: 0.5, fillsWidth: true),
      );
      expect(
        containFit(const Size(100, 200), const Size(100, 100)),
        (scale: 0.5, fillsWidth: false),
      );
    });

    test('a content of the slot\'s own shape fills its width', () {
      expect(
        containFit(const Size(64, 32), const Size(128, 64)),
        (scale: 2.0, fillsWidth: true),
      );
    });
  });

  group('insertedAt', () {
    test('a null index appends', () {
      expect(insertedAt([1, 2], 3, null), [1, 2, 3]);
    });

    test('an index places, and the original list is not touched', () {
      final original = [1, 2, 3];
      expect(insertedAt(original, 9, 1), [1, 9, 2, 3]);
      expect(original, [1, 2, 3]);
    });

    test('an out-of-range index CLAMPS rather than throwing', () {
      expect(insertedAt([1, 2], 9, -5), [9, 1, 2]);
      expect(insertedAt([1, 2], 9, 40), [1, 2, 9]);
    });

    test('inserting into nothing gives the one item', () {
      expect(insertedAt(<int>[], 9, 3), [9]);
    });
  });

  group('mappedOrSame — the identity-preserving walk every write-time '
      'normalization stands on', () {
    test('when no item changes the SAME list comes back, not a copy', () {
      final items = ['a', 'b', 'c'];
      expect(identical(mappedOrSame(items, (item) => item), items), isTrue);
    });

    test('nothing at all comes back as itself', () {
      final items = <String>[];
      expect(identical(mappedOrSame(items, (item) => '$item!'), items), isTrue);
    });

    test('one changed item gives a NEW list with only that slot replaced, '
        'and the original is not touched', () {
      final items = ['a', 'b', 'c'];
      final next = mappedOrSame(items, (item) => item == 'b' ? 'B' : item);
      expect(identical(next, items), isFalse);
      expect(next, ['a', 'B', 'c']);
      expect(items, ['a', 'b', 'c']);
    });

    test('an EQUAL but not identical result still counts as a change — the '
        'walk asks identity, not ==', () {
      final a = Object();
      final items = [a];
      final next = mappedOrSame(items, (item) => Object());
      expect(identical(next, items), isFalse);
      expect(identical(next.single, a), isFalse);
    });

    test('every item is visited, in order, exactly once', () {
      final seen = <int>[];
      mappedOrSame([3, 1, 2], (item) {
        seen.add(item);
        return item;
      });
      expect(seen, [3, 1, 2]);
    });
  });

  group('estimatedImageBytes', () {
    test('is the same number BitmapTile bills for the pixels we own', () {
      expect(estimatedImageBytes(64, 32), 64 * 32 * BitmapTile.bytesPerPixel);
    });

    test('a zero dimension costs nothing', () {
      expect(estimatedImageBytes(0, 100), 0);
    });
  });

  group('BrushPresetIdMint — a pack may name two brushes the same', () {
    test('a fresh name mints itself', () {
      expect(BrushPresetIdMint().next('ink').value, 'ink');
    });

    test('a collision takes -2, -3, … — the first one free', () {
      final mint = BrushPresetIdMint();
      expect(
        [for (var i = 0; i < 4; i += 1) mint.next('ink').value],
        ['ink', 'ink-2', 'ink-3', 'ink-4'],
      );
    });

    test('🚨an id it was told is taken is never handed out — an import '
        'lands BESIDE the library\'s brush of that id (F-433)', () {
      final mint = BrushPresetIdMint(taken: ['ink', 'ink-2']);
      expect(mint.next('ink').value, 'ink-3');
      expect(mint.next('pen').value, 'pen');
    });

    test('a name that COLLIDES with a generated suffix skips past it', () {
      final mint = BrushPresetIdMint();
      expect(mint.next('ink').value, 'ink');
      expect(mint.next('ink-2').value, 'ink-2');
      expect(
        mint.next('ink').value,
        'ink-3',
        reason: 'the suffix walk keeps going until it finds a free one',
      );
    });

    test('two mints do not share a numbering — one file, one mint', () {
      expect(BrushPresetIdMint().next('ink').value, 'ink');
      expect(BrushPresetIdMint().next('ink').value, 'ink');
    });
  });

  group('the copyWith sentinel', () {
    test('is its own identity, so "not provided" and "set to null" are '
        'different arguments', () {
      expect(identical(copyWithSentinel, copyWithSentinel), isTrue);
      expect(copyWithSentinel, isNot(isNull));
    });
  });

  group('toggledSet — the copy-then-flip law of the view-state sets', () {
    test('an absent value is added, a present one is removed', () {
      expect(toggledSet(const <int>{}, 1), <int>{1});
      expect(toggledSet(const <int>{1}, 1), isEmpty);
    });

    test('the other members survive both directions', () {
      expect(toggledSet(const <int>{1, 2}, 3), <int>{1, 2, 3});
      expect(toggledSet(const <int>{1, 2, 3}, 2), <int>{1, 3});
    });

    test('the source set is never touched — the answer is a NEW set', () {
      final source = <int>{1, 2};
      final next = toggledSet(source, 2);
      expect(source, <int>{1, 2});
      expect(identical(next, source), isFalse);
      expect(toggledSet(source, 9), isNot(same(source)));
    });

    test('toggling twice returns to where it started', () {
      expect(toggledSet(toggledSet(const <String>{'a'}, 'b'), 'b'), <String>{
        'a',
      });
    });
  });

  group('indexOfBytes — the byte-needle scan every file reader goes '
      'through', () {
    final bytes = Uint8List.fromList([1, 2, 3, 1, 2, 3, 4]);

    test('the first start at or after where it looks', () {
      expect(indexOfBytes(bytes, [2, 3], 0), 1);
      expect(indexOfBytes(bytes, [2, 3], 2), 4);
      expect(indexOfBytes(bytes, [1, 2, 3, 4], 0), 3);
      expect(indexOfBytes(bytes, [1, 2], 3), 3, reason: 'right where it looks');
    });

    test('a needle must END by the bound — one that only starts inside it '
        'is not found', () {
      expect(indexOfBytes(bytes, [3, 4], 0, 7), 5);
      expect(indexOfBytes(bytes, [3, 4], 0, 6), -1);
      expect(indexOfBytes(bytes, [9], 0), -1);
    });
  });

  group('itemBeside — what takes the place of an item that goes', () {
    test('the one after it, the one before for the last, none alone', () {
      expect(itemBeside(['a', 'b', 'c'], 0), 'b');
      expect(itemBeside(['a', 'b', 'c'], 1), 'c');
      expect(itemBeside(['a', 'b', 'c'], 2), 'b', reason: 'the last');
      expect(itemBeside(['a'], 0), isNull);
    });

    test('an index outside the list is refused, not answered', () {
      expect(() => itemBeside(['a', 'b'], -1), throwsRangeError);
      expect(() => itemBeside(['a', 'b'], 2), throwsRangeError);
    });
  });
}

/// Every instance is EQUAL to every other — what a rebuilt-equal Project
/// looks like to `==`, and exactly what the memo must not mistake for the
/// same object.
class _Twin {
  @override
  bool operator ==(Object other) => other is _Twin;

  @override
  int get hashCode => 0;
}
