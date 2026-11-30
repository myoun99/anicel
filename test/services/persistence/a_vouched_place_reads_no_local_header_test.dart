import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/temp_dir.dart';

/// 🔬F-534 (card a-save-of-the-1500-cut-file-holds-the-hand-nine-seconds,
/// 11-30): a save read four bytes of every local header — 187,673 reads,
/// 0.65 s of each Ctrl+S at 1500 cuts. Where a reader already reads an
/// entry's bytes, and the directory puts that entry's header where such a
/// place would have it, the place is taken and the header is not read
/// ([parseAnicelZipLayoutFile]'s `vouched`).
///
/// What tells a header unread from one read: each test rewrites the name
/// length of one local header IN PLACE, under a directory that did not
/// move — read, it would put that entry's bytes somewhere else.
void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('anicel-vouched');
  });

  tearDown(() => deleteTempQuietly(directory));

  Uint8List filled(int length, int seed) => Uint8List.fromList(
    List<int>.generate(length, (i) => (i * seed + 1) & 0xFF),
  );

  /// Three entries — the middle one the test looks at — with the middle
  /// one's local header garbled where its name length sits.
  ({String path, AnicelZipEntry middle}) garbled() {
    final path = '${directory.path}/vouched.anicel';
    writeAnicelArchiveFile(
      path: path,
      entries: [
        for (var i = 0; i < 3; i += 1)
          (name: 'cels/entry-$i.celz', bytes: filled(100 + i, i + 3)),
      ],
    );
    final middle = parseAnicelZipLayoutFile(path).entryNamed(
      'cels/entry-1.celz',
    )!;
    final raf = File(path).openSync(mode: FileMode.append);
    try {
      raf
        ..setPositionSync(middle.localHeaderOffset + 26)
        ..writeFromSync(const [0x40, 0x00]);
    } finally {
      raf.closeSync();
    }
    return (path: path, middle: middle);
  }

  test('🎯a vouched place is taken — its local header is not read', () {
    final (:path, :middle) = garbled();

    final unvouched = parseAnicelZipLayoutFile(path);
    expect(
      unvouched.entryNamed(middle.name)!.dataOffset,
      isNot(middle.dataOffset),
      reason: 'premise: read, the garbled header moves the bytes',
    );

    final vouched = parseAnicelZipLayoutFile(
      path,
      vouched: {middle.dataOffset},
    );
    expect(vouched.entryNamed(middle.name)!.dataOffset, middle.dataOffset);
    expect(
      [for (final entry in vouched.entries) entry.name],
      [for (final entry in unvouched.entries) entry.name],
      reason: 'every other entry is read as before',
    );
  });

  test('a place the directory\'s header does not lead to is not taken', () {
    final (:path, :middle) = garbled();

    final layout = parseAnicelZipLayoutFile(
      path,
      vouched: {middle.dataOffset + 1},
    );

    expect(
      layout.entryNamed(middle.name)!.dataOffset,
      parseAnicelZipLayoutFile(path).entryNamed(middle.name)!.dataOffset,
      reason: 'a place one byte off is no reader\'s: the header is read',
    );
  });

  test('a header with this writer\'s ZIP64 extra is vouched for too', () {
    anicelZip64FieldLimit = 64;
    addTearDown(() => anicelZip64FieldLimit = anicelZip64FieldLimitShipped);
    final (:path, :middle) = garbled();
    expect(
      middle.dataOffset - middle.localHeaderOffset,
      30 + middle.name.length + 20,
      reason: 'premise: the entry carries the extra',
    );

    final vouched = parseAnicelZipLayoutFile(
      path,
      vouched: {middle.dataOffset},
    );

    expect(vouched.entryNamed(middle.name)!.dataOffset, middle.dataOffset);
  });
}
