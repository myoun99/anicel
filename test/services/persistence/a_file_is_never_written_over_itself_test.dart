import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/media/medium_file.dart';
import 'package:anicel/src/services/persistence/media_blob_codec.dart';
import 'package:anicel/src/services/persistence/same_file.dart';
import 'package:anicel/src/ui/media/pool_file_export.dart';

import '../../helpers/hard_link.dart';
import '../../helpers/short_name.dart';
import '../../helpers/temp_dir.dart';

/// A pool file written out as it is ([writeMediumAsItIs]): byte for byte,
/// and never over itself — opening a file to write it empties it (관제
/// 2026-12-29, card a-pool-file-is-taken-out-as-it-is).
void main() {
  late Directory folder;
  late Uint8List bytes;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('anicel-written-out');
    // Past one piece of the copy, and pressed well by the carry's codec.
    bytes = Uint8List.fromList([
      for (var at = 0; at < 1300000; at += 1) (at >> 6) & 0xff,
    ]);
  });
  tearDown(() => deleteTempQuietly(folder));

  String at(String name) => '${folder.path}/$name';
  File made(String name) => File(at(name))
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(bytes);

  /// The folder at [path] by another name.
  String folderLinked(String path, String name) {
    Link(at(name)).createSync(path);
    return at(name);
  }

  group('byte for byte', () {
    test('a file of the disk\'s, told as it goes', () async {
      final told = <double>[];
      await writeMediumAsItIs(
        MediaFileBytes(made('one.png').path),
        at('out.png'),
        onProgress: told.add,
      );
      expect(File(at('out.png')).readAsBytesSync(), bytes);
      expect(told.length, greaterThan(1));
      expect(told.last, 1);
    });

    test('a stretch of the project\'s file', () async {
      final archive = File(at('project.anicel'))
        ..writeAsBytesSync([...List.filled(77, 1), ...bytes, 2, 3]);
      await writeMediumAsItIs(
        MediaArchiveBytes(
          archivePath: archive.path,
          dataOffset: 77,
          length: bytes.length,
        ),
        at('out.png'),
      );
      expect(File(at('out.png')).readAsBytesSync(), bytes);
    });

    test('one the project keeps pressed', () async {
      final kept = writeMediaBlob(
        basePath: at('kept'),
        length: bytes.length,
        readInto: MediaFileBytes(made('one.png').path).readIntoSync,
      );
      expect(kept.framed, isTrue, reason: '⛔premise');
      await writeMediumAsItIs(mediaAppFileSource(kept.path), at('out.png'));
      expect(File(at('out.png')).readAsBytesSync(), bytes);
    });
  });

  test('🚨never over itself: in its own name, in another case, through a '
      'link to it and through its folder\'s other name', () async {
    final one = made('in/One.png');
    final places = [
      one.path,
      _native(one.path),
      hardLinked(one.path, at('in/other.png')),
      '${folderLinked(at('in'), 'aside')}/One.png',
      // Where the volume tells the two apart, the other is another file.
      if (File(at('in/oNE.PNG')).existsSync()) at('in/oNE.PNG'),
    ];
    if (Platform.isWindows) {
      expect(places, hasLength(5), reason: '⛔premise: this disk folds case');
    }
    for (final place in places) {
      expect(writesOver(place, original: one.path), isTrue, reason: place);
      expect(
        standsAt(place, original: one.path),
        StandsThere.itself,
        reason: place,
      );
      // The same place, for what is read from elsewhere.
      expect(
        standsAt(place, original: null),
        StandsThere.another,
        reason: place,
      );
      await writeMediumAsItIs(MediaFileBytes(one.path), place);
      expect(one.readAsBytesSync(), bytes, reason: place);
    }
  });

  test('🚨nor in the short name the disk gives it', () async {
    final one = made('in/A picture of a long name.png');
    final short = shortNamed(one.path);
    if (short == null) {
      markTestSkipped('this disk gives no short names');
      return;
    }
    expect(standsAt(short, original: one.path), StandsThere.itself);
    expect(standsAt(short, original: null), StandsThere.another);
    await writeMediumAsItIs(MediaFileBytes(one.path), short);
    expect(one.readAsBytesSync(), bytes);
  });

  test('🚨nor over the file it is a stretch of: the project\'s own keeps all '
      'it holds', () async {
    final held = [...List.filled(77, 1), ...bytes, 2, 3];
    final archive = File(at('project.anicel'))..writeAsBytesSync(held);
    final entry = MediaArchiveBytes(
      archivePath: archive.path,
      dataOffset: 77,
      length: bytes.length,
    );
    expect(standsAt(archive.path, original: null), StandsThere.another);
    await expectLater(
      writeMediumAsItIs(entry, archive.path),
      throwsA(isA<FileSystemException>()),
    );
    expect(archive.readAsBytesSync(), held);
  });

  test('another file is written over, and a name with nothing there is no '
      'one\'s', () async {
    final one = made('one.png');
    final other = File(at('other.png'))..writeAsBytesSync([1, 2, 3]);
    expect(writesOver(other.path, original: one.path), isFalse);
    expect(writesOver(at('none.png'), original: one.path), isFalse);
    expect(standsAt(other.path, original: one.path), StandsThere.another);
    for (final original in [one.path, null]) {
      expect(
        standsAt(at('none.png'), original: original),
        StandsThere.nothing,
      );
    }

    await writeMediumAsItIs(MediaFileBytes(one.path), other.path);
    expect(other.readAsBytesSync(), bytes);
  });

  test('🚨one that is gone leaves what stands where it was to go', () async {
    final other = File(at('other.png'))..writeAsBytesSync([1, 2, 3]);
    await expectLater(
      writeMediumAsItIs(MediaFileBytes(at('gone.png')), other.path),
      throwsA(isA<FileSystemException>()),
    );
    expect(other.readAsBytesSync(), [1, 2, 3]);

    // Nor one whose length is known, and which does not open: it is read
    // from a project's file, and that is what is gone.
    await expectLater(
      writeMediumAsItIs(
        MediaArchiveBytes(
          archivePath: at('gone.anicel'),
          dataOffset: 0,
          length: 9,
        ),
        other.path,
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(other.readAsBytesSync(), [1, 2, 3]);
  });

  test('one that ends before its length leaves no file', () async {
    final archive = File(at('project.anicel'))..writeAsBytesSync(bytes);
    await expectLater(
      writeMediumAsItIs(
        MediaArchiveBytes(
          archivePath: archive.path,
          dataOffset: 0,
          length: bytes.length + 9,
        ),
        at('out.png'),
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(File(at('out.png')).existsSync(), isFalse);
  });

  group('several into one folder', () {
    test('two of one name are each a file; what else stands there is '
        'written over', () {
      made('out/a.png');
      expect(
        poolFileNamesIn(at('out'), [
          (name: 'a.png', original: made('x/a.png').path),
          (name: 'A.png', original: made('y/A.png').path),
          (name: 'b.png', original: made('y/b.png').path),
        ]),
        ['a.png', 'A_2.png', 'b.png'],
      );
    });

    test('🚨the name of one lying there is its own, whichever is written '
        'first', () {
      expect(
        poolFileNamesIn(at('x'), [
          (name: 'a.png', original: made('y/a.png').path),
          (name: 'a.png', original: made('x/a.png').path),
        ]),
        ['a_2.png', 'a.png'],
      );
    });

    test('one the project carries has no place of its own there: what it '
        'came from is another file', () {
      final files = [
        (name: 'a.png', original: null),
        (name: 'b.png', original: made('x/b.png').path),
      ];
      made('x/a.png');
      final names = poolFileNamesIn(at('x'), files);
      expect(names, ['a.png', 'b.png']);
      expect(namesTakenIn(at('x'), files, names), ['a.png']);
    });

    test('🚨nor is one lying there written over where it leaves under '
        'another name', () {
      expect(
        poolFileNamesIn(at('x'), [
          (name: 'a.png', original: made('y/a.png').path),
          (name: 'hero.png', original: made('x/a.png').path),
        ]),
        ['a_2.png', 'hero.png'],
      );
    });
  });
}

String _native(String path) => path.replaceAll('/', Platform.pathSeparator);
