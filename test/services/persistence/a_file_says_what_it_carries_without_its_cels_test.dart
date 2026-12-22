import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';

import '../../helpers/temp_dir.dart';

/// WHAT A FILE CARRIES IS READ PAST ITS CELS ([readAnicelCarriedLayoutFile]):
/// the very entries the whole directory has, and no cel and no manifest —
/// whatever state a crash or a fault left the directory in.
void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('anicel-carried-read');
  });

  tearDown(() => deleteTempQuietly(directory));

  const cel = 'cels/a.celz';
  const media = '${anicelMediaEntryPrefix}take.mov';
  const conform = '${anicelConformEntryPrefix}take.conform';
  const font = '${anicelFontEntryPrefix}ab12-cd34-font-1.ttf';

  Uint8List bytes(int length, int of) =>
      Uint8List(length)..fillRange(0, length, of);

  /// A project file holding a cel and one entry of each kind it can carry —
  /// the cels between them, as saves leave them.
  Future<String> written() async {
    final path = '${directory.path}/a.anicel';
    await const AnicelFileService().save(
      project: createDefaultProject(),
      brushFrameStore: BrushFrameStore(),
      filePath: path,
    );
    for (final (name, length) in [
      (media, 40),
      (cel, 30),
      (conform, 50),
      ('cels/b.celz', 20),
      (font, 60),
      // Names that begin as a carried one's do, and are none.
      ('med', 4),
      ('mediate/x', 4),
    ]) {
      appendAnicelEntries(
        path: path,
        newEntries: {name: bytes(length, length)},
      );
    }
    return path;
  }

  Map<String, (int, int, int, int)> entriesOf(
    Iterable<AnicelZipEntry> entries,
  ) => {
    for (final entry in entries)
      entry.name: (
        entry.localHeaderOffset,
        entry.dataOffset,
        entry.length,
        entry.crc32,
      ),
  };

  Map<String, (int, int, int, int)> carriedInTheWhole(String path) => entriesOf(
    readAnicelZipLayoutFile(
      path,
    ).entries.where((entry) => anicelEntryIsCarried(entry.name)),
  );

  test('🎯the carried entries, each where the whole directory has it, and '
      'nothing else', () async {
    final path = await written();
    final carried = readAnicelCarriedLayoutFile(path);
    expect(entriesOf(carried.entries).keys, {media, conform, font});
    expect(entriesOf(carried.entries), carriedInTheWhole(path));
    expect(
      carried.centralDirectoryOffset,
      parseAnicelZipLayoutFile(path).centralDirectoryOffset,
    );
  });

  test('a torn tail answers what the recovery finds, its cels left out', () async {
    final path = await written();
    final healthy = parseAnicelZipLayoutFile(path);
    File(path).openSync(mode: FileMode.append)
      ..truncateSync(healthy.centralDirectoryOffset + 7)
      ..closeSync();
    expect(() => parseAnicelZipLayoutFile(path), throwsFormatException);
    final carried = entriesOf(readAnicelCarriedLayoutFile(path).entries);
    expect(carried.keys, {media, conform, font});
    expect(carried, carriedInTheWhole(path));
  });

  test('🚨a directory broken in a cel\'s record is not believed for the rest: '
      'the recovery answers, as it does for the whole', () async {
    final path = await written();
    appendAnicelEntries(
      path: path,
      newEntries: {cel: bytes(31, 31)},
      removeNames: {conform},
    );
    expect(
      entriesOf(readAnicelCarriedLayoutFile(path).entries).keys,
      {media, font},
      reason: 'the premise: this directory no longer has the conform',
    );
    _breakTheRecordOf(cel, path);
    expect(() => parseAnicelZipLayoutFile(path), throwsFormatException);

    final carried = entriesOf(readAnicelCarriedLayoutFile(path).entries);
    expect(carried, carriedInTheWhole(path));
    expect(
      carried.keys,
      contains(conform),
      reason: 'the recovery goes by the directory before, which has it',
    );
  });
}

/// Points [name]'s record in the last directory of the file at [path] past
/// the file's end — the directory itself whole.
void _breakTheRecordOf(String name, String path) {
  final from = parseAnicelZipLayoutFile(path).centralDirectoryOffset;
  final bytes = File(path).readAsBytesSync();
  final spelled = name.codeUnits;
  var at = from;
  while (!spelled.indexed.every((each) => bytes[at + each.$1] == each.$2)) {
    at += 1;
  }
  // A record's fixed part is 46 bytes, its local header's offset at 42.
  ByteData.sublistView(bytes).setUint32(at - 4, 0xFFFFFFFE, Endian.little);
  File(path).writeAsBytesSync(bytes, flush: true);
}
