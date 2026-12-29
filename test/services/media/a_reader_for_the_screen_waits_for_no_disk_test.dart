import 'dart:async' show Zone;
import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/core/on_a_worker.dart' show debugWorkersRunHere;
import 'package:anicel/src/native/app_file.dart';
import 'package:anicel/src/native/qa_media_span.dart';
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/persistence/media_blob_codec.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/framed_media_fixture.dart';
import '../../helpers/temp_dir.dart';

/// 🚨★★★A DOCUMENT READ FROM THE ISOLATE THE APP IS DRAWN ON WAITS FOR NO
/// DISK THERE — not to open its file, nor to be told its length, nor to read
/// a window of it.
///
/// card opening-a-project-opens-its-file-on-the-screens-thread (2026-12-27):
/// the user's app stood 0.75, 0.92 and 0.71 s in one afternoon as PDFs were
/// opened, their windows awaited and all that comes before the first of them
/// not.
void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('anicel-reader-apart');
    debugWorkersRunHere = false;
  });

  tearDown(() {
    debugWorkersRunHere = true;
    AppFile.debugWaitsHere = null;
    QaMediaSpan.debugWaitsHere = null;
    QaMediaSpan.debugOnClose = null;
    deleteTempQuietly(directory);
  });

  Uint8List bytesOf(int length) => Uint8List.fromList([
    for (var at = 0; at < length; at += 1) (at ~/ 7 + at % 5) & 0xFF,
  ]);

  String written(String name, List<int> bytes) {
    final path = '${directory.path}/$name';
    File(path).writeAsBytesSync(bytes);
    return path;
  }

  /// [medium] kept compressed in blocks, as a file of the app's.
  MediaByteSource framedOf(Uint8List medium) => mediaAppFileSource(
    written(
      'take.wav$mediaFramedEntrySuffix',
      framedEntryBytes(medium, blockBytes: mediaBlockBytes)!,
    ),
  );

  /// [reading] with every wait for the disk here told in the list answered.
  Future<List<String>> waitsOf(Future<void> Function() reading) async {
    final waits = <String>[];
    AppFile.debugWaitsHere = waits.add;
    QaMediaSpan.debugWaitsHere = () => waits.add('a span');
    await IOOverrides.runZoned(
      reading,
      createFile: (path) =>
          _Awaited(Zone.root.run(() => File(path)), waits),
    );
    return waits;
  }

  test('🎯a file, a stretch of one, a file of the app\'s and a framed medium: '
      'opened, measured and read, and nothing waited for', () async {
    final medium = bytesOf(mediaBlockBytes + 900);
    final around = [9, 9, 9, ...medium, 8, 8];
    final kinds = <String, MediaByteSource>{
      'a file': MediaFileBytes(written('plain.pdf', medium)),
      'a stretch': MediaArchiveBytes(
        archivePath: written('p.anicel', around),
        dataOffset: 3,
        length: medium.length,
      ),
      'the app\'s': MediaAppFileBytes(
        path: written('staged.pdf', medium),
        framed: false,
      ),
      'framed': framedOf(medium),
    };

    for (final MapEntry(key: kind, value: source) in kinds.entries) {
      late int length;
      final window = Uint8List(1000);
      late List<int> landed;

      final waits = await waitsOf(() async {
        final reader = await source.openReaderApart();
        length = reader.length;
        landed = [
          await reader.readInto(window, mediaBlockBytes - 100, 1000),
          await reader.readInto(Uint8List(8), medium.length - 3, 8),
          await reader.readInto(Uint8List(8), medium.length, 8),
          await reader.readInto(Uint8List(8), -1, 8),
        ];
        reader.close();
      });

      expect(waits, isEmpty, reason: kind);
      expect(length, medium.length, reason: kind);
      // Clamped to the medium: never the bytes past it.
      expect(landed, [1000, 3, 0, 0], reason: kind);
      expect(
        window,
        Uint8List.sublistView(
          medium,
          mediaBlockBytes - 100,
          mediaBlockBytes + 900,
        ),
        reason: kind,
      );
    }
  });

  test('⛔premise: the ways in that wait are told', () async {
    final medium = bytesOf(5000);
    final file = MediaFileBytes(written('plain.pdf', medium));
    final framed = framedOf(medium);

    expect(
      await waitsOf(() async => file.openWindowReader().close()),
      isNotEmpty,
    );
    expect(await waitsOf(() async => file.lengthSync()), isNotEmpty);
    expect(
      await waitsOf(() async => framed.openWindowReader().close()),
      isNotEmpty,
    );
  });

  test('a file that is not there is refused as it opens', () async {
    await expectLater(
      MediaFileBytes('${directory.path}/gone.pdf').openReaderApart(),
      throwsA(isA<FileSystemException>()),
    );
    await expectLater(
      mediaAppFileSource(
        '${directory.path}/gone$mediaFramedEntrySuffix',
      ).openReaderApart(),
      throwsA(isA<FileSystemException>()),
    );
  });

  group('a framed medium', () {
    late List<({int blocksDecoded, int storedBytesRead})> costs;

    setUp(() {
      costs = [];
      QaMediaSpan.debugOnClose = costs.add;
    });

    test('🚨decodes a block once for the windows in it, and none its windows '
        'do not reach', () async {
      final medium = bytesOf(mediaBlockBytes * 3);
      final reader = await framedOf(medium).openReaderApart();
      final window = Uint8List(300);

      for (var at = mediaBlockBytes; at < mediaBlockBytes + 6000; at += 400) {
        expect(await reader.readInto(window, at, 300), 300);
        expect(window, Uint8List.sublistView(medium, at, at + 300));
      }
      reader.close();

      expect(costs.single.blocksDecoded, 1);
    });

    test('🚨sends one worker for the windows of a block, asked for in turn '
        'or at once', () async {
      final reader = await framedOf(
        bytesOf(mediaBlockBytes * 2),
      ).openReaderApart();
      var reads = 0;
      // Run here, a worker's read is one this isolate hears.
      debugWorkersRunHere = true;
      QaMediaSpan.debugWaitsHere = () => reads += 1;

      await Future.wait([
        for (var at = 0; at < 4000; at += 400)
          reader.readInto(Uint8List(300), at, 300),
      ]);
      await reader.readInto(Uint8List(300), 9000, 300);
      expect(reads, 1);
      await reader.readInto(Uint8List(300), mediaBlockBytes, 300);
      expect(reads, 2);
      reader.close();
    });

    test('windows asked for at once are each their own', () async {
      final medium = bytesOf(mediaBlockBytes * 3);
      final reader = await framedOf(medium).openReaderApart();
      const places = [10, mediaBlockBytes * 2 + 5, mediaBlockBytes - 50, 10];
      final windows = [for (final _ in places) Uint8List(100)];

      final landed = await Future.wait([
        for (final (n, at) in places.indexed)
          reader.readInto(windows[n], at, 100),
      ]);
      reader.close();

      expect(landed, everyElement(100));
      for (final (n, at) in places.indexed) {
        expect(windows[n], Uint8List.sublistView(medium, at, at + 100));
      }
    });

    test('closed while a worker reads it, it is closed as that is done — '
        'and read no more', () async {
      final medium = bytesOf(mediaBlockBytes * 2);
      final source = framedOf(medium);
      final reader = await source.openReaderApart();

      final reading = reader.readInto(Uint8List(100), 0, 100);
      await Future<void>.delayed(Duration.zero);
      reader.close();
      expect(costs, isEmpty, reason: 'closed under the worker reading it');
      expect(await reading, 100);

      expect(costs, hasLength(1));
      reader.close();
      expect(costs, hasLength(1), reason: 'closed twice');
      await expectLater(
        reader.readInto(Uint8List(100), 0, 100),
        throwsStateError,
      );
    });

    test('a block that would not read back says so, and the others are read '
        'after it', () async {
      final entry = framedEntryBytes(
        bytesOf(mediaBlockBytes * 4),
        blockBytes: mediaBlockBytes,
      )!;
      entry.fillRange(entry.length * 7 ~/ 8, entry.length, 0xFF);
      final reader = await mediaAppFileSource(
        written('torn.wav$mediaFramedEntrySuffix', entry),
      ).openReaderApart();

      await expectLater(
        reader.readInto(Uint8List(100), mediaBlockBytes * 3 + 5, 100),
        throwsFormatException,
      );
      expect(await reader.readInto(Uint8List(100), 0, 100), 100);
      reader.close();

      expect(costs, hasLength(1));
    });
  });
}

/// [_file] as an isolate that waits for no disk may ask it: what is awaited
/// is its, and everything else is told in [_waits].
class _Awaited implements File {
  _Awaited(this._file, this._waits);

  final File _file;
  final List<String> _waits;

  @override
  String get path => _file.path;

  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) =>
      _file.open(mode: mode);

  @override
  int lengthSync() {
    _waits.add(path);
    return _file.lengthSync();
  }

  @override
  RandomAccessFile openSync({FileMode mode = FileMode.read}) {
    _waits.add(path);
    return _file.openSync(mode: mode);
  }

  @override
  dynamic noSuchMethod(Invocation asked) => super.noSuchMethod(asked);
}
