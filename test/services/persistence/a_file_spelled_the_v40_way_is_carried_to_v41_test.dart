import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/envelope/cut_envelope_ink_keys.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timesheet_ink_keys.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/persistence/anicel_payload_codec.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../tool/carry_to_v41.dart' show carryToV41;
import '../../helpers/cel_text_fixture.dart';
import '../../helpers/project_scratch_folder.dart';

/// v41 raised the floor (anicel_project_archive.dart): a drawing id that
/// joined what it was named after into a string is not read any more. The
/// copies the round measures and shoots with are carried over by a tool
/// outside the app (tool/carry_to_v41.dart — 관제 12-03, card
/// a-drawing-is-three-objects-on-the-dart-heap); this pins that it carries
/// a file spelled the v40 way to one the floor opens, its drawings' and
/// its ink's pixels under their records.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('anicel-carry');
    deleteAfterSessionEnds(root);
  });

  test('🚨a v40 file\'s mirrors, span cels and ink are respelled as their '
      'records, and the floor opens it', () async {
    final path = '${root.path}/v40.anicel';
    final project = newUntitledProject();
    final track = project.tracks.first;
    final cut = track.cuts.first;
    final row = cut.layers.firstWhere((layer) => layer.frames.isNotEmpty);
    final counted = row.frames.first.id;
    // As v40 spelled them: a mirror of a named drawing, a mirror of a
    // counted one, a mirror that outlived the cel it showed, and a span's
    // cel.
    const named = FrameId('a-base');
    final mirrorOfNamed = FrameId('attach-mirror-${row.id.value}-a-base');
    final mirrorOfCounted = FrameId(
      'attach-mirror-${row.id.value}-${counted.spelling}',
    );
    final spanCel = FrameId('${row.id.value}-span-4-2');
    final mirrorOfGone = FrameId('attach-mirror-${row.id.value}-gone-1');
    final spelledRow = row.copyWith(
      frames: [
        ...row.frames,
        for (final id in [
          named,
          mirrorOfNamed,
          mirrorOfCounted,
          mirrorOfGone,
          spanCel,
        ])
          Frame(id: id, duration: 1),
      ],
    );
    final spelledV40 = project.copyWith(
      tracks: [
        track.copyWith(
          cuts: [
            for (final c in track.cuts)
              if (c.id != cut.id)
                c
              else
                c.copyWith(
                  layers: [
                    for (final layer in c.layers)
                      if (layer.id != row.id) layer else spelledRow,
                  ],
                ),
          ],
        ),
      ],
    );
    BrushFrameKey drawn(FrameId id) => BrushFrameKey(
      projectId: project.id,
      trackId: track.id,
      cutId: cut.id,
      layerId: row.id,
      frameId: id,
    );
    BrushFrameKey ink(BrushFrameKey of, String spelled) => BrushFrameKey(
      projectId: of.projectId,
      trackId: of.trackId,
      cutId: of.cutId,
      layerId: of.layerId,
      frameId: FrameId(spelled),
    );
    final box = ink(
      envelopeInkBoxKey(cut.id, 'box-1'),
      'envelope-${cut.id.value}-box-1',
    );
    final page = ink(
      timesheetInkPageKey(cut.id, 2),
      'sheet-page-${cut.id.value}-p2',
    );
    final store = BrushFrameStore();
    final inks = BrushFrameStore();
    for (final (i, key) in [drawn(mirrorOfNamed), drawn(mirrorOfCounted)]
        .indexed) {
      store.storeBakedSurface(
        key,
        drawingOf({
          TileCoord(x: 0, y: 0): tileFilledWith([i, 9, 9, 255]),
        }),
      );
    }
    for (final key in [box, page]) {
      inks.storeBakedSurface(
        key,
        drawingOf({
          TileCoord(x: 0, y: 0): tileFilledWith([7, 7, 7, 255]),
        }),
      );
    }
    await const AnicelFileService().save(
      project: spelledV40,
      brushFrameStore: store,
      auxCelStores: [inks],
      filePath: path,
    );
    _sayFormat(path, 40);
    await expectLater(
      const AnicelFileService().open(filePath: path),
      throwsA(isA<AnicelFormatRefused>()),
      reason: '⛔premise: the floor turns a v40 file away',
    );
    final before = {
      for (final entry in readAnicelZipLayoutFile(path).entries)
        if (isAnicelCelEntryName(entry.name))
          anicelCelKeyOfEntryName(entry.name): _payloadOf(path, entry),
    };
    final lengthBefore = File(path).lengthSync();

    final carried = await carryToV41(path);

    expect(
      File(path).lengthSync(),
      lessThanOrEqualTo(lengthBefore),
      reason: 'what it wrote is packed into what it let go, as a save packs',
    );
    expect(carried.fromVersion, 40);
    expect(carried.cels, 4, reason: 'two mirrors and two pages of ink');
    expect(carried.unresolved, 0);
    final mirrorNamed = FrameId.mirror(under: row.id, base: named);
    final mirrorCounted = FrameId.mirror(under: row.id, base: counted);
    final after = {
      for (final entry in readAnicelZipLayoutFile(path).entries)
        if (isAnicelCelEntryName(entry.name))
          anicelCelKeyOfEntryName(entry.name): _payloadOf(path, entry),
    };
    expect(after.keys.toSet(), {
      drawn(mirrorNamed),
      drawn(mirrorCounted),
      envelopeInkBoxKey(cut.id, 'box-1'),
      timesheetInkPageKey(cut.id, 2),
    });
    for (final (was, now) in [
      (drawn(mirrorOfNamed), drawn(mirrorNamed)),
      (drawn(mirrorOfCounted), drawn(mirrorCounted)),
      (box, envelopeInkBoxKey(cut.id, 'box-1')),
      (page, timesheetInkPageKey(cut.id, 2)),
    ]) {
      expect(after[now], before[was], reason: 'its pixels, spliced through');
    }

    final opened = await const AnicelFileService().open(filePath: path);
    final frames = {
      for (final layer in opened.project.tracks.first.cuts.first.layers)
        if (layer.id == row.id)
          for (final frame in layer.frames) frame.id,
    };
    expect(
      frames,
      containsAll([
        counted,
        named,
        mirrorNamed,
        mirrorCounted,
        FrameId.span(row: row.id, start: 4, step: 2),
        FrameId.mirror(under: row.id, base: const FrameId('gone-1')),
      ]),
    );
    expect(opened.cels.keys, containsAll([drawn(mirrorNamed)]));

    expect(
      (await carryToV41(path)).fromVersion,
      anicelFormatVersion,
      reason: 'a carried file is left as it is',
    );
  });
}

/// The pixels of [entry]'s cel — its blob past its head.
Uint8List _payloadOf(String path, AnicelZipEntry entry) {
  final file = File(path).openSync();
  try {
    file.setPositionSync(entry.dataOffset);
    final blob = AnicelCelBlob(file.readSync(entry.length));
    final head = AnicelCelBlob.headerLengthOf(blob.bytes);
    return Uint8List.sublistView(blob.bytes, head);
  } finally {
    file.closeSync();
  }
}

/// Writes [path]'s document again saying [version], as a file of that
/// format would.
void _sayFormat(String path, int version) {
  final layout = readAnicelZipLayoutFile(path);
  final doc = layout.entryNamed(anicelProjectEntryNameCompressed)!;
  final file = File(path).openSync();
  final Uint8List bytes;
  try {
    file.setPositionSync(doc.dataOffset);
    bytes = file.readSync(doc.length);
  } finally {
    file.closeSync();
  }
  final json =
      jsonDecode(utf8.decode(decodeAnicelProjectEntryBytes(doc.name, bytes)))
          as Map<String, dynamic>
        ..['formatVersion'] = version;
  final packed = compressAnicelPayload(utf8.encode(jsonEncode(json)));
  appendAnicelEntries(
    path: path,
    newEntries: {
      anicelProjectEntryNameCompressed: Uint8List(1 + packed.bytes.length)
        ..[0] = packed.codec
        ..setRange(1, 1 + packed.bytes.length, packed.bytes),
    },
    found: layout,
  );
}
