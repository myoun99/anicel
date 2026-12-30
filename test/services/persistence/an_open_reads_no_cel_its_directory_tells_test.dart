import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_project_showing_its_cels.dart';
import '../../helpers/cel_photo_fixture.dart';
import '../../helpers/cel_text_fixture.dart';
import '../../helpers/project_scratch_folder.dart';

/// 🔬F-534 (card a-cold-open-of-the-1500-cut-file-reads-every-cel-twice,
/// 12-01): an open read four bytes of every entry's local header, then the
/// head of every cel — 42.7 s from a cold disk at 1500 cuts, the directory
/// itself 0.11 s of it. A directory record of this writer tells where its
/// entry's data begins, and a cel's tells what the open keeps of its head:
/// an open of a file it wrote reads no cel.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final a = TileCoord(x: 0, y: 0);
  final ink = tileOf({
    (1, 1): [9, 9, 9, 255],
  });

  late String path;
  setUp(() {
    final directory = Directory.systemTemp.createTempSync('qa-told-open');
    deleteAfterSessionEnds(directory);
    path = '${directory.path}/told.anicel';
  });

  BrushFrameKey keyOf(Project project, String frame) => BrushFrameKey(
    projectId: project.id,
    trackId: const TrackId('track'),
    cutId: const CutId('cut'),
    layerId: const LayerId('row'),
    pictureId: PictureId.first(FrameId(frame)),
  );

  /// A project whose row lists each of [frames] ([keyOf]).
  Project showing(List<String> frames) {
    final project = createDefaultProject();
    return showingCels(project, [
      for (final frame in frames) keyOf(project, frame),
    ]);
  }

  /// What an open keeps of each cel in the file at [path], as its bytes
  /// say it — read here, entry by entry.
  Map<BrushFrameKey, Object> celsAsTheirBytesSay() {
    final cels = <BrushFrameKey, Object>{};
    final raf = File(path).openSync();
    try {
      for (final entry in parseAnicelZipLayoutFile(path).entries) {
        if (!isAnicelCelEntryName(entry.name)) {
          continue;
        }
        raf.setPositionSync(entry.dataOffset);
        final blob = AnicelCelBlob(raf.readSync(entry.length));
        cels[blob.key] = (
          entry.dataOffset,
          entry.length,
          blob.canvasSize,
          blob.tileSize,
          blob.showsSomething,
          blob.photoPaths.join(_between),
        );
      }
    } finally {
      raf.closeSync();
    }
    return cels;
  }

  /// Every cel's head in the file at [path] made unreadable — its version
  /// byte one no build writes — so an open that reads one fails.
  void spoilEveryCelHead() {
    final entries = [
      for (final entry in parseAnicelZipLayoutFile(path).entries)
        if (isAnicelCelEntryName(entry.name)) entry,
    ];
    final raf = File(path).openSync(mode: FileMode.append);
    try {
      for (final entry in entries) {
        raf
          ..setPositionSync(entry.dataOffset)
          ..writeByteSync(0xEE);
      }
    } finally {
      raf.closeSync();
    }
  }

  Future<Map<BrushFrameKey, Object>> celsAsAnOpenKeepsThem() async {
    final opened = await const AnicelFileService().open(filePath: path);
    return {
      for (final MapEntry(:key, value: ref) in opened.cels.entries)
        key: (
          ref.dataOffset,
          ref.length,
          ref.canvasSize,
          ref.tileSize,
          ref.showsSomething,
          ref.photoPaths.join(_between),
        ),
    };
  }

  /// The cels the file at [path] holds open as their bytes say — with
  /// every cel's head spoiled first, so the open read none of them.
  Future<void> expectAnOpenThatReadsNoCel() async {
    final expected = celsAsTheirBytesSay();
    expect(
      [
        for (final entry in parseAnicelZipLayoutFile(path).entries)
          if (isAnicelCelEntryName(entry.name)) entry.summary,
      ],
      everyElement(isNotNull),
      reason: 'premise: every cel record tells',
    );
    spoilEveryCelHead();
    expect(await celsAsAnOpenKeepsThem(), expected);
  }

  BrushFrameStore storeOf(Map<BrushFrameKey, BitmapSurface> cels) {
    final store = BrushFrameStore();
    for (final MapEntry(:key, value: surface) in cels.entries) {
      store.storeBakedSurface(key, surface);
    }
    return store;
  }

  test('🚨an open of a file a whole write made reads no cel — a cel that '
      'shows ink, one with photos', () async {
    final project = showing(['ink', 'photos']);
    await const AnicelFileService().save(
      project: project,
      brushFrameStore: storeOf({
        keyOf(project, 'ink'): drawingOf({a: ink}),
        keyOf(project, 'photos'): drawingOf({a: ink}).withPhotos([
          photoOf(1, path: 'C:/pool/a.png'),
          photoOf(2, path: 'C:/pool/b.png'),
        ]),
      }),
      filePath: path,
    );

    expect(celsAsTheirBytesSay(), hasLength(2), reason: 'premise: two cels');
    await expectAnOpenThatReadsNoCel();
  });

  test('🚨an append and the push-down behind it carry what every record '
      'told — the cels left in place and the cel written again', () async {
    final project = showing(['1', '2', '3']);
    final store = storeOf({
      for (final frame in ['1', '2', '3'])
        keyOf(project, frame): drawingOf({a: ink}),
    });
    const service = AnicelFileService();
    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
    );
    final first = parseAnicelZipLayoutFile(path);
    store.storeBakedSurface(
      keyOf(project, '2'),
      drawingOf({a: tileFilledWith([1, 2, 3, 255])}),
    );

    await service.save(
      project: project,
      brushFrameStore: store,
      filePath: path,
    );

    expect(
      parseAnicelZipLayoutFile(path).centralDirectoryOffset,
      isNot(first.centralDirectoryOffset),
      reason: 'premise: the second save wrote',
    );
    await expectAnOpenThatReadsNoCel();
  });

  for (final zip64 in [false, true]) {
    test('🚨a record tells where its data begins: where its local header '
        'says, ${zip64 ? 'a ZIP64 extra in it' : 'a name alone'}', () {
      if (zip64) {
        anicelZip64FieldLimit = 4;
        addTearDown(() => anicelZip64FieldLimit = anicelZip64FieldLimitShipped);
      }
      final project = showing(['1', '2']);
      writeAnicelArchiveFile(
        path: path,
        entries: [
          for (final frame in ['1', '2'])
            (
              name: anicelCelEntryName(keyOf(project, frame)),
              bytes: AnicelCelBlob.ofSurface(
                keyOf(project, frame),
                drawingOf({a: ink}),
              ).bytes,
            ),
          (name: 'media/a.bin', bytes: Uint8List.fromList([1, 2, 3, 4, 5])),
        ],
      );

      final raf = File(path).openSync();
      try {
        for (final entry in parseAnicelZipLayoutFile(path).entries) {
          raf.setPositionSync(entry.localHeaderOffset + 26);
          final lengths = ByteData.sublistView(raf.readSync(4));
          expect(
            entry.dataOffset,
            entry.localHeaderOffset +
                30 +
                lengths.getUint16(0, Endian.little) +
                lengths.getUint16(2, Endian.little),
            reason: entry.name,
          );
        }
      } finally {
        raf.closeSync();
      }
    });
  }

  test('a record tells nothing of a cel named other than by its own key, '
      'nor of bytes that are no cel — and an open reads that one', () async {
    final project = showing(['its own']);
    final misnamed = AnicelCelBlob.ofSurface(
      keyOf(project, 'its own'),
      drawingOf({a: ink}),
    );
    final manifest = buildAnicelProjectEntry(project: project);
    writeAnicelArchiveFile(
      path: path,
      entries: [
        (name: manifest.name, bytes: manifest.bytes),
        (
          name: anicelCelEntryName(keyOf(project, 'other')),
          bytes: misnamed.bytes,
        ),
      ],
    );
    expect(
      [
        for (final entry in parseAnicelZipLayoutFile(path).entries)
          entry.summary,
      ],
      everyElement(isNull),
    );

    final opened = await const AnicelFileService().open(filePath: path);

    expect(opened.cels.keys.toList(), [keyOf(project, 'its own')]);
    expect(
      anicelEntrySummaryOf(
        anicelCelEntryName(keyOf(project, 'x')),
        Uint8List.fromList([1, 2, 3]),
      ),
      isNull,
    );
  });

  test('a cel whose summary does not fit its record is left untold, and an '
      'open reads its head', () async {
    final project = showing(['many']);
    final paths = [
      for (var index = 0; index < 600; index += 1)
        'C:/pool/${'a folder deep down/' * 6}photo $index.png',
    ];
    await const AnicelFileService().save(
      project: project,
      brushFrameStore: storeOf({
        keyOf(project, 'many'): drawingOf({a: ink}).withPhotos([
          for (final (index, photo) in paths.indexed)
            photoOf(index, path: photo),
        ]),
      }),
      filePath: path,
    );
    final cel = parseAnicelZipLayoutFile(
      path,
    ).entries.singleWhere((entry) => isAnicelCelEntryName(entry.name));
    expect(cel.summary, isNull);

    final opened = await const AnicelFileService().open(filePath: path);

    expect(opened.cels[keyOf(project, 'many')]!.photoPaths, paths);
  });

  test('a summary reads back as the head it was told of', () {
    final key = keyOf(createDefaultProject(), 'f');
    for (final surface in [
      drawingOf({a: ink}),
      drawingOf(const {}),
      drawingOf({a: ink}).withPhotos([photoOf(1, path: 'C:/pool/한 장.png')]),
    ]) {
      final blob = AnicelCelBlob.ofSurface(key, surface);
      final read = AnicelCelBlob.summaryRead(blob.summary);
      expect(read.canvasSize, blob.canvasSize);
      expect(read.tileSize, blob.tileSize);
      expect(read.showsSomething, blob.showsSomething);
      expect(read.photoPaths, blob.photoPaths);
    }
  });

  test('a cel entry name reads back as the key it was made of', () {
    const key = BrushFrameKey(
      projectId: ProjectId('프로젝트 🎬'),
      trackId: TrackId('a/b+c=d'),
      cutId: CutId('컷 1'),
      layerId: LayerId('row?'),
      pictureId: PictureId.first(FrameId('')),
    );

    expect(anicelCelKeyOfEntryName(anicelCelEntryName(key)), key);
  });
}

/// What joins a cel's photo paths into one value a record compares.
const _between = '\u0000';
