import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🚨★★★**THE ONE THING THAT MAKES THE PARK ROUTE WORTH HAVING IS
/// INVISIBLE TO EVERY BEHAVIOURAL TEST.** A cel's tiles go to the press off
/// where they lie — the block they were read into, a batch at a time
/// (`_pressedAsItComes`), or the view their reader hands over
/// (`AnicelCelBlob.ofSurface`). Copied on the way — `tile.pixels`, a
/// worker's own tiles, the stream they make — the blob is BYTE-FOR-BYTE the
/// same, and the cel is asked for once more at the moment the byte budget
/// said there was no room: 1.84 GB for a cel of 564 MB when it was copied
/// four times (검증/서피스 2026-12-26).
///
/// ⚠️Verified by mutation: swapping `readPixels` for the getter left the
/// whole suite green. So the contract is enforced on the source, the way
/// this repo closes 「사본 금지」.
void main() {
  /// [file] from [from] to [to].
  String part(String file, String from, String to) {
    final source = File(file).readAsStringSync();
    final start = source.indexOf(from);
    expect(start, greaterThan(-1), reason: 'setup: $from is there');
    final end = source.indexOf(to, start);
    expect(end, greaterThan(start), reason: 'setup: and $to after it');
    return source.substring(start, end);
  }

  const codec = 'lib/src/services/persistence/brush_drawing_binary_codec.dart';
  const copies =
      'a tile copied on its way to the press is the cel asked for again. '
      'The blob is identical either way, so no behavioural test can see it.';

  test('🚨neither road to a blob copies a tile on its way to the press', () {
    final roads = {
      'on a worker': (
        part(codec, ' _pressedAsItComes<T>(', '/// What a cel stream says'),
        'blob.press.addAt(batch + ',
      ),
      'of a surface': (
        part(
          codec,
          'factory AnicelCelBlob.ofSurface(',
          "/// A blob's head, up to its stream",
        ),
        'blob.press.add(bytes)',
      ),
    };
    roads.forEach((road, told) {
      final (body, presses) = told;
      expect(body, contains(presses), reason: 'setup: $road presses');
      for (final copy in [
        '.pixels',
        'Uint8List.fromList',
        'asTypedList',
        'BitmapTile(',
        '_ByteWriter',
        'AnicelCelEntry',
      ]) {
        expect(body, isNot(contains(copy)), reason: '$road: $copies');
      }
    });
  });

  test('and each reader a road is handed hands views: the engine\'s, the '
      'default, and the worker\'s', () {
    final each = part(
      'lib/src/native/engine_tile_ledger.dart',
      'void readEach(',
      'static const int readBatch',
    );
    expect(each, contains('Uint8List.sublistView'), reason: copies);
    expect(each, isNot(contains('.pixels')), reason: copies);

    final source = File('lib/src/models/bitmap_tile.dart').readAsStringSync();
    final inPlace = source.substring(source.indexOf('void readTilesInPlace('));
    expect(inPlace, contains('readPixels'), reason: 'setup: it reads');
    expect(inPlace, isNot(contains('.pixels')), reason: copies);
  });
}
