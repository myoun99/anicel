import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart'
    show AnicelZipEntry;
import 'package:anicel/src/services/persistence/media_blob_codec.dart'
    show mediaFramedEntrySuffix;
import 'package:flutter_test/flutter_test.dart';
import '../../helpers/temp_dir.dart';

/// The one named answer to "where are this asset's bytes", introduced while
/// every answer is still a file, so that the archive variant lands later as
/// a second case rather than as a change to four call sites.
void main() {
  late Directory temp;

  setUp(() => temp = Directory.systemTemp.createTempSync('qa_bytes_'));
  tearDown(() => deleteTempQuietly(temp));

  test('a file source hands back exactly what is on disk', () {
    final file = File('${temp.path}/a.bin')
      ..writeAsBytesSync(Uint8List.fromList([1, 2, 3, 4]));
    expect(MediaFileBytes(file.path).readSync(), [1, 2, 3, 4]);
  });

  test('stat answers the cheap facts without opening anything', () {
    final file = File('${temp.path}/b.bin')
      ..writeAsBytesSync(Uint8List(64));
    final stamp = MediaFileBytes(file.path).statSync();
    expect(stamp, isNotNull);
    expect(stamp!.lengthBytes, 64);
    expect(stamp.modifiedMicros, greaterThan(0));
  });

  test('existence and the cheap hint are DIFFERENT questions', () {
    // They were one question while every source was a file, and an archive
    // entry breaks that: it plainly exists and has no stat to give. Fused,
    // every sound inside a project would report as a missing source.
    final file = File('${temp.path}/f.bin')..writeAsBytesSync(Uint8List(4));
    expect(MediaFileBytes(file.path).existsSync(), isTrue);
    expect(MediaFileBytes('${temp.path}/nope.bin').existsSync(), isFalse);
    // A directory exists — "there but not readable as a file" must not be
    // reported as gone, or a cloud file still downloading spends the
    // conform store's retry budget.
    expect(MediaFileBytes(temp.path).existsSync(), isTrue);
  });

  test('asks the path, not a File — the trap that reads as "missing"', () {
    // `File(dir).existsSync()` answers false for a directory, so the
    // obvious spelling would report a path that plainly has something at
    // it as nothing at all.
    expect(File(temp.path).existsSync(), isFalse, reason: 'the trap itself');
    expect(MediaFileBytes(temp.path).statSync(), isNotNull);
  });

  test('serves a WINDOW without reading the whole thing', () {
    // The reason "give me the bytes" was not a sufficient contract: a PDF
    // opened by path is read page by page, and handing PDFium a whole
    // Uint8List instead would pull a hundred-page conte into memory. The
    // archive variant answers this out of the entry's byte range.
    final file = File('${temp.path}/e.bin')
      ..writeAsBytesSync(Uint8List.fromList(List<int>.generate(256, (i) => i)));
    final bytes = MediaFileBytes(file.path);
    expect(bytes.lengthSync(), 256);

    final buffer = Uint8List(4);
    expect(bytes.readIntoSync(buffer, 10, 4), 4);
    expect(buffer, [10, 11, 12, 13]);

    // A window that runs off the end returns what there was, not a throw.
    final tail = Uint8List(8);
    expect(bytes.readIntoSync(tail, 252, 8), 4);
    expect(tail.sublist(0, 4), [252, 253, 254, 255]);
  });

  test('the app-support file serves the SAME window — a carried conform is '
      'read block by block like any other file', () {
    final file = File('${temp.path}/carried.bin')
      ..writeAsBytesSync(Uint8List.fromList(List<int>.generate(64, (i) => i)));
    final bytes = MediaAppFileBytes(path: file.path, framed: false);

    final buffer = Uint8List(3);
    expect(bytes.readIntoSync(buffer, 8, 3), 3);
    expect(buffer, [8, 9, 10]);

    final tail = Uint8List(8);
    expect(bytes.readIntoSync(tail, 60, 8), 4);
    expect(tail.sublist(0, 4), [60, 61, 62, 63]);
  });

  test('a file never claims to know its own checksum', () {
    // Nothing on a filesystem does. The archive variant will, because ZIP
    // writes a CRC-32 per entry anyway — which is the whole reason this
    // getter exists before there is anything to return from it.
    final file = File('${temp.path}/c.bin')..writeAsBytesSync(Uint8List(8));
    expect(MediaFileBytes(file.path).knownCrc32, isNull);
  });

  test('sources compare by value, so one can be a map key', () {
    expect(const MediaFileBytes('/x/a.wav'), const MediaFileBytes('/x/a.wav'));
    expect(
      const MediaFileBytes('/x/a.wav'),
      isNot(const MediaFileBytes('/x/b.wav')),
    );
    expect(
      {const MediaFileBytes('/x/a.wav'): 1}[const MediaFileBytes('/x/a.wav')],
      1,
    );
  });

  group('inside an archive', () {
    /// A stand-in for a `.anicel`: some bytes, with our entry at a known
    /// offset and other entries either side of it.
    ({String path, int offset, int length}) fakeArchive() {
      final before = List<int>.filled(37, 0xAA);
      final payload = List<int>.generate(120, (i) => i);
      final after = List<int>.filled(41, 0xBB);
      final file = File('${temp.path}/scene.anicel')
        ..writeAsBytesSync(Uint8List.fromList([...before, ...payload, ...after]));
      return (path: file.path, offset: before.length, length: payload.length);
    }

    test('reads its own range and nothing either side of it', () {
      final archive = fakeArchive();
      final source = MediaArchiveBytes(
        archivePath: archive.path,
        dataOffset: archive.offset,
        length: archive.length,
      );
      final bytes = source.readSync();
      expect(bytes, hasLength(120));
      expect(bytes.first, 0);
      expect(bytes.last, 119);
      expect(source.lengthSync(), 120);
    });

    test('a window is clamped to the ENTRY, not to the file', () {
      // Without the clamp, a caller reading past the end of its media
      // would be handed whatever follows it in the archive — another
      // asset's bytes, presented as this one's.
      final archive = fakeArchive();
      final source = MediaArchiveBytes(
        archivePath: archive.path,
        dataOffset: archive.offset,
        length: archive.length,
      );
      final buffer = Uint8List(16);
      expect(source.readIntoSync(buffer, 110, 16), 10);
      expect(buffer.sublist(0, 10), [110, 111, 112, 113, 114, 115, 116, 117, 118, 119]);
      expect(buffer[10], 0, reason: '0xBB from the next entry never appears');
      expect(source.readIntoSync(buffer, 120, 4), 0);
      expect(source.readIntoSync(buffer, -1, 4), 0);
    });

    test("a reader's read off the isolate's wait is the same window, "
        'clamped the same — what PDFium reads a PDF through', () async {
      final archive = fakeArchive();
      final reader = MediaArchiveBytes(
        archivePath: archive.path,
        dataOffset: archive.offset,
        length: archive.length,
      ).openWindowReader();
      final buffer = Uint8List(16);

      final read = reader.readInto(buffer, 110, 16);
      expect(buffer, everyElement(0), reason: 'read, this isolate waiting');
      expect(await read, 10);
      expect(buffer.sublist(0, 10), [
        for (var byte = 110; byte < 120; byte += 1) byte,
      ]);
      expect(buffer[10], 0, reason: '0xBB from the next entry never appears');
      expect(await reader.readInto(buffer, 120, 4), 0);
      expect(await reader.readInto(buffer, -1, 4), 0);
      // Read at once by the same reader, from the same bytes.
      expect(reader.readIntoSync(buffer, 0, 2), 2);
      expect(buffer.sublist(0, 2), [0, 1]);

      reader.close();
      // Windows takes no file away that anything holds open.
      File(archive.path).renameSync('${archive.path}.away');
    });

    test('an ENTRY names its own framing — the factory reads the name, the '
        'call site does not', () {
      final archive = fakeArchive();
      AnicelZipEntry entry(String name) => AnicelZipEntry(
        name: name,
        localHeaderOffset: 0,
        dataOffset: archive.offset,
        length: archive.length,
        crc32: 0x1234,
      );

      final plain = MediaArchiveBytes.ofEntry(
        archivePath: archive.path,
        entry: entry('media/take.wav'),
      );
      expect(plain.storedIsFramed, isFalse);
      expect(plain.span, (
        path: archive.path,
        offset: archive.offset,
        length: archive.length,
        framed: false,
      ), reason: 'decodable in place');
      expect(plain.knownCrc32, 0x1234);
      expect(plain.lengthSync(), archive.length);

      final framed = MediaArchiveBytes.ofEntry(
        archivePath: archive.path,
        entry: entry('media/take.wav$mediaFramedEntrySuffix'),
      );
      expect(framed.storedIsFramed, isTrue);
      expect(
        framed.span,
        (
          path: archive.path,
          offset: archive.offset,
          length: archive.length,
          framed: true,
        ),
        reason:
            'the same stretch, SAYING it is framed — a reader handed it '
            'decodes the blocks rather than reading them as the container',
      );
      expect(
        MediaFramedBytes(framed).span,
        framed.span,
        reason: 'and the wrapper that decodes it names the same medium',
      );
    });

    test('a mid-entry window starts where it was asked to', () {
      final archive = fakeArchive();
      final source = MediaArchiveBytes(
        archivePath: archive.path,
        dataOffset: archive.offset,
        length: archive.length,
      );
      final buffer = Uint8List(3);
      expect(source.readIntoSync(buffer, 50, 3), 3);
      expect(buffer, [50, 51, 52]);
    });

    test('exists asks about the ARCHIVE; the hint is absent, not missing', () {
      final archive = fakeArchive();
      final source = MediaArchiveBytes(
        archivePath: archive.path,
        dataOffset: archive.offset,
        length: archive.length,
        entryCrc32: 0x1234,
      );
      expect(source.existsSync(), isTrue);
      expect(source.statSync(), isNull, reason: 'no stat, and that is fine');
      // The expensive half of the identity question, free from the header
      // ZIP had to write anyway.
      expect(source.knownCrc32, 0x1234);
      expect(
        MediaArchiveBytes(
          archivePath: '${temp.path}/gone.anicel',
          dataOffset: 0,
          length: 1,
        ).existsSync(),
        isFalse,
      );
    });
  });

  test('a source survives being sent through an isolate', () async {
    // The constraint that made this plain data rather than a callback:
    // conforming runs inside Isolate.run, which carries values but cannot
    // carry a closure over the session.
    final file = File('${temp.path}/d.bin')
      ..writeAsBytesSync(Uint8List.fromList([9, 8, 7]));
    // The SOURCE crosses, not a path the closure rebuilds one from — that
    // is what a caller in the conform runner actually does.
    final source = MediaFileBytes(file.path);
    final read = await Isolate.run(source.readSync);
    expect(read, [9, 8, 7]);
  });
}
