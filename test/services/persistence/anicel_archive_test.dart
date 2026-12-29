import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/path_names.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart'
    show PropertyTrackKeys;
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart';
import 'package:anicel/src/services/media/media_moves.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';

void main() {
  _manifestCompression();
  const key = BrushFrameKey(
    projectId: ProjectId('p'),
    trackId: TrackId('t'),
    cutId: CutId('c'),
    layerId: LayerId('l'),
    pictureId: PictureId.first(FrameId('f')),
  );

  test('the archive round-trips project + BAKED cels byte-exactly (R19 '
      'bake-only); media under the save directory records relative paths '
      'and remaps on the way in', () {
    final project = createDefaultProject().copyWith(
      mediaAssets: [
        MediaAsset(path: 'D:/work/proj/audio/boom.wav', name: 'boom'),
        MediaAsset(path: 'E:/elsewhere/hiss.wav', name: 'hiss'),
      ],
    );
    const side = defaultCelTileSize;
    final pixels = Uint8List(side * side * 4);
    for (var i = 0; i < pixels.length; i += 1) {
      pixels[i] = (i * 37) & 0xFF;
    }
    final surface = BitmapSurface(
      canvasSize: const CanvasSize(width: 2 * side, height: 2 * side),
      tileSize: side,
      tiles: {
        TileCoord(x: 1, y: 0): BitmapTile(
          size: side,
          pixels: pixels,
        ),
      },
    );

    final blob = AnicelCelBlob.ofSurface(key, surface);
    final bytes = buildAnicelArchiveBytes(
      project: project,
      cels: [blob],
      saveDirectory: r'D:\work\proj',
    );
    final contents = parseAnicelArchiveBytes(bytes);

    expect(contents.project, project);
    expect(contents.cels, hasLength(1));
    expect(contents.cels.single.key, key);
    expect(
      contents.cels.single.bytes,
      blob.bytes,
      reason:
          'R20-A1: the archive entry IS the cold blob byte-for-byte '
          '(STORE mode) — cold cels save with zero re-encode',
    );
    final reopened = contents.cels.single.toSurface();
    expect(reopened.canvasSize, surface.canvasSize);
    expect(reopened.tileSize, side);
    expect(
      reopened.tiles[TileCoord(x: 1, y: 0)]!.pixels,
      pixels,
      reason: 'what you saved is what reopens, byte for byte',
    );
    // Only the in-folder path got a relative entry.
    expect(contents.mediaRelativePaths, {
      'D:/work/proj/audio/boom.wav': 'audio/boom.wav',
    });

    // Resolution on another machine: the relative entry rewrites the pool.
    final remapped = projectWithMediaMoved(contents.project, {
      'D:/work/proj/audio/boom.wav': 'G:/drive/proj/audio/boom.wav',
    });
    expect(remapped.mediaAssets.first.path, 'G:/drive/proj/audio/boom.wav');
    expect(remapped.mediaAssets[1].path, 'E:/elsewhere/hiss.wav');
  });

  test('a project at the top of a disk records the media under it relative '
      'too — and a bare file name stands in no folder', () {
    // The save asked a folder of its own, which answered `.` for
    // `/scene.anicel` — the working directory — so a project kept at the
    // top of a Mac's or Linux's disk recorded nothing relative (board
    // `the-save-keeps-its-own-folder-of-a-path`).
    final project = createDefaultProject().copyWith(
      mediaAssets: [
        MediaAsset(path: '/snd/boom.wav', name: 'boom'),
        MediaAsset(path: 'C:/snd/hiss.wav', name: 'hiss'),
      ],
    );
    Map<String, String> recordedBeside(String projectPath) =>
        parseAnicelArchiveBytes(
          buildAnicelArchiveBytes(
            project: project,
            cels: const [],
            saveDirectory: folderOfPath(projectPath),
          ),
        ).mediaRelativePaths;

    expect(recordedBeside('/scene.anicel'), {'/snd/boom.wav': 'snd/boom.wav'});
    expect(recordedBeside('C:/scene.anicel'), {
      'C:/snd/hiss.wav': 'snd/hiss.wav',
    });
    expect(
      recordedBeside('scene.anicel'),
      isEmpty,
      reason: 'nothing is under no folder',
    );
  });

  test('pasteboard tiles (negative coords) round-trip through the cel '
      'blob (v2 signed coords)', () {
    const side = defaultCelTileSize;
    final pixels = Uint8List(side * side * 4);
    for (var i = 0; i < pixels.length; i += 1) {
      pixels[i] = (i * 11) & 0xFF;
    }
    final surface = BitmapSurface(
      canvasSize: const CanvasSize(width: 2 * side, height: 2 * side),
      tileSize: side,
      tiles: {
        TileCoord(x: -1, y: -2): BitmapTile(
          size: side,
          pixels: pixels,
        ),
        TileCoord(x: 3, y: 0): BitmapTile.blank(
          size: side,
        ),
      },
    );

    final blob = AnicelCelBlob.ofSurface(key, surface);
    final reopened = AnicelCelBlob(blob.bytes).toSurface();
    expect(
      reopened.tiles[TileCoord(x: -1, y: -2)]!.pixels,
      pixels,
      reason: 'off-canvas artwork reopens byte for byte',
    );
    expect(reopened.tiles.containsKey(TileCoord(x: 3, y: 0)), isTrue);
  });

  /// A document that says it is [formatVersion] — or says nothing, for
  /// null — around a project this build wrote.
  List<int> documentSaying(int? formatVersion) => utf8.encode(
    jsonEncode({
      'formatVersion': ?formatVersion,
      'project': createDefaultProject().toJson(),
    }),
  );

  Matcher refusesNaming(String said) => throwsA(
    isA<FormatException>().having(
      (error) => error.message,
      'message',
      contains(said),
    ),
  );

  // 🗣️유저 2026-10-06 (the save law): 「옛파일 읽는코드는 필요없다고
  // 확신했어」 → 「아까 답변 범위 ok 옛파일 열었을때 보이는거 ok.」
  // ↩️This was 「legacy v1 entries (drawings/tips) are IGNORED without
  // error」: a v1 file opened with its drawings left out and nothing said —
  // the open the law takes away.
  test('🚨a file older than this build reads is refused by ITS number — a '
      'v1 archive, drawings and all, does not open with them left out', () {
    final archive = Archive()
      ..add(ArchiveFile.bytes('project.json', documentSaying(1)))
      ..add(ArchiveFile.bytes('tips.bin', Uint8List.fromList([1, 0, 0])))
      ..add(ArchiveFile.bytes('drawings/0.bin', Uint8List.fromList([2, 0, 0])));
    final v1Bytes = ZipEncoder().encodeBytes(archive);

    expect(
      () => parseAnicelArchiveBytes(Uint8List.fromList(v1Bytes)),
      refusesNaming('format 1,'),
    );
  });

  test('the floor is the first format that opens: the one below it is '
      'refused by its number, and so is a file that says no format', () {
    const floor = anicelOldestReadFormatVersion;
    expect(
      decodeAnicelProjectDocument(documentSaying(floor)).project,
      isNotNull,
    );
    expect(
      () => decodeAnicelProjectDocument(documentSaying(floor - 1)),
      refusesNaming('format ${floor - 1},'),
    );
    expect(
      () => decodeAnicelProjectDocument(documentSaying(null)),
      refusesNaming('format 0,'),
    );
  });

  // F-252 (format 10): a v9 file may hold the timesheet's strip ink, which
  // this build no longer reads — it is refused by its number rather than
  // opened with that writing gone and saved back without it.
  test('🚨a v9 file is refused by its number — its strip ink would open '
      'gone', () {
    expect(
      () => decodeAnicelProjectDocument(documentSaying(9)),
      refusesNaming('format 9,'),
    );
  });

  // F-301 (format 11): a v10 file's cuts each hold ONE note, which this
  // build no longer reads — refused by its number rather than opened with
  // every memo gone.
  test('🚨a v10 file is refused by its number — its notes would open '
      'gone', () {
    expect(
      () => decodeAnicelProjectDocument(documentSaying(10)),
      refusesNaming('format 10,'),
    );
  });

  // I-68 (format 12): a v11 file's references say nothing of where their
  // pictures stand — refused by its number rather than opened with a stand
  // made up for each, which the next save would write as the truth.
  test('🚨a v11 file is refused by its number — where its references stand '
      'is written nowhere in it', () {
    expect(
      () => decodeAnicelProjectDocument(documentSaying(11)),
      refusesNaming('format 11,'),
    );
  });

  // I-89 (format 13): a v12 file's keys each carry ONE `interpolation`,
  // which this build no longer reads — refused by its number rather than
  // opened with every hold turned into a ramp.
  test('🚨a v12 file is refused by its number — its holds would open as '
      'ramps', () {
    expect(
      () => decodeAnicelProjectDocument(documentSaying(12)),
      refusesNaming('format 12,'),
    );
  });

  // F-382 (format 26 — F-382-Q1 「법 그대로 — 바닥을 26 으로 올린다」): a
  // v25 file's viewer bookmarks each say the page the viewer was at, which
  // this build no longer reads — refused by its number rather than opened
  // with every viewer at its first page, which the next save would write as
  // the truth.
  test('🚨a v25 file is refused by its number — its viewers would open at '
      'their first pages', () {
    expect(
      () => decodeAnicelProjectDocument(documentSaying(25)),
      refusesNaming('format 25,'),
    );
  });

  // anchor-walks-a-path (format 27): an anchor's key may rove now, and a
  // v26 build turns the whole file away at one — 「A key roves on a lane
  // walking no path」 — in words nobody could act on. A file this build
  // writes says a number a v26 build refuses as a newer Anicel's.
  test('🚨a file that may hold a roving anchor key says a format a v26 '
      'build refuses as newer', () {
    expect(anicelFormatVersion, greaterThan(26));
  });

  // anchor-walks-a-path ② (format 28 — anchor-walks-a-path-Q5 「이 레인에서
  // 같이 올린다」): a key on a path holds a handle on each side, `joined` or
  // `split`. A v27 file's keys say one handle and its mirror (`tangent`),
  // which this build no longer reads — refused by its number rather than
  // turned away at the key in words nobody could act on; and a file this
  // build writes says a number a v27 build refuses as a newer Anicel's.
  test('🚨a v27 file is refused by its number — its keys would say one '
      'handle and its mirror', () {
    expect(
      () => decodeAnicelProjectDocument(documentSaying(27)),
      refusesNaming('format 27,'),
    );
    expect(anicelFormatVersion, greaterThan(27));
  });

  // a-cooled-empty-cel-reads-drawn (format 29): a cel's blob says in its
  // head whether its picture shows anything (blob v4). A v28 file's blobs
  // do not say, and this build reads no blob that does not — so it is
  // refused by its number rather than at its first cel in words nobody
  // could act on; and a file this build writes says a number a v28 build
  // refuses as a newer Anicel's.
  test('🚨a v28 file is refused by its number — its cels do not say whether '
      'they show anything', () {
    expect(
      () => decodeAnicelProjectDocument(documentSaying(28)),
      refusesNaming('format 28,'),
    );
    expect(anicelFormatVersion, greaterThan(28));
  });

  // F-542 (format 31): a timesheet page has a memo on its right as on its
  // left, and a cut says whether its papers write their fixed lines. A v30
  // build reads none of the words and its next save writes the cut back
  // without them, nothing said — so a file this build writes says a number
  // a v30 build refuses as a newer Anicel's. No older shape went for it, so
  // a v30 file was read here, until format 33's floor.
  test('🚨a file that may hold a right memo says a format a v30 build '
      'refuses as newer', () {
    expect(anicelFormatVersion, greaterThan(30));
  });

  // I-151 (format 32): a film turned off on the Cels tab's list is kept as
  // a page of the document `video`. A v31 build knows no such document and
  // its next save writes the film back on, nothing said — so a file this
  // build writes says a number a v31 build refuses as a newer Anicel's.
  // No older shape went for it, so a v31 file was read here, until format
  // 33's floor.
  test('🚨a file that may hold a film turned off says a format a v31 build '
      'refuses as newer', () {
    expect(anicelFormatVersion, greaterThan(31));
  });

  // I-150 (format 33): a project holds its timelines, where a v32 file has
  // its one set of tracks right under the project — a shape this build no
  // longer reads, so it is refused by its number rather than at the cast;
  // and a file this build writes says a number a v32 build refuses as a
  // newer Anicel's.
  test('🚨a v32 file is refused by its number — its tracks stand in no '
      'timeline', () {
    expect(
      () => decodeAnicelProjectDocument(documentSaying(32)),
      refusesNaming('format 32,'),
    );
    expect(anicelFormatVersion, greaterThan(32));
  });

  // I-150 ⑤ (format 34): the link registry keeps its 동기컷. A v33 build
  // drops the word and its next save writes the rows back linked across
  // timelines with no sync, nothing said — so a file this build writes says
  // a number a v33 build refuses as a newer Anicel's. No older shape went
  // for it, so a v33 file was read here, until format 35's floor.
  test('🚨a file that may hold a 동기컷 says a format a v33 build refuses '
      'as newer', () {
    expect(anicelFormatVersion, greaterThan(33));
  });

  // F-578 (format 35): a colour label has no 美術. A v34 file's `"process":
  // "art"` names no process here and would open unlabelled, its revise gone
  // with it — so it is refused by its number, to be carried over by hand.
  test('🚨a v34 file is refused by its number — its labels may say 美術', () {
    expect(
      () => decodeAnicelProjectDocument(documentSaying(34)),
      refusesNaming('format 34,'),
    );
    expect(anicelFormatVersion, greaterThan(34));
  });

  // F-589 (format 36): a carry records when the file its bytes came from
  // had last changed (`carriedModified`). A v35 build drops the word and its
  // next save writes the carry back with no date, nothing said — so a file
  // this build writes says a number a v35 build refuses as newer. No older
  // shape went for it, so a v35 file was read here, until format 38's floor.
  test('🚨a file that may hold a carry\'s date says a format a v35 build '
      'refuses as newer', () {
    expect(anicelFormatVersion, greaterThan(35));
  });

  // I-169 (format 37): a ruler holds its markers — a cut's and a
  // timeline's. A v36 build drops the lists and its next save writes the
  // cut and the timeline back with no marker, nothing said — so a file this
  // build writes says a number a v36 build refuses as newer. No older shape
  // went for it, so a v36 file was read here, until format 38's floor.
  test('🚨a file that may hold a ruler marker says a format a v36 build '
      'refuses as newer', () {
    expect(anicelFormatVersion, greaterThan(36));
  });

  // I-175 (format 38): a base folds each side of its attach group on its
  // own (`foldedAttaches`), and `collapsed` is a folder's alone. A v37
  // base's `"collapsed": true` is not read — its group would open, and the
  // next save would make that the truth — so a v37 file is refused by its
  // number, to be carried over by hand; and a file this build writes says
  // a number a v37 build refuses as newer.
  test('🚨a v37 file is refused by its number — a base may say its whole '
      'group is folded', () {
    expect(
      () => decodeAnicelProjectDocument(documentSaying(37)),
      refusesNaming('format 37,'),
    );
    expect(anicelFormatVersion, greaterThan(37));
  });

  // H103 (format 39): a colour label has 美術 again (`"process": "art"`, and
  // a 用紙 label `"paperOf": "art"`). A v38 build names no such process: the
  // label opens there as none and its next save makes that the truth,
  // nothing said — so a file this build writes says a number a v38 build
  // refuses as newer. No older shape went for it (유저 H103-Q7: 「라벨은
  // 그대로 둔다」), so a v38 file was read here, until format 41's floor.
  test('🚨a file that may hold a 美術 label says a format a v38 build '
      'refuses as newer', () {
    expect(anicelFormatVersion, greaterThan(38));
  });

  // -Q2 (format 41, card a-drawing-is-three-objects-on-the-dart-heap): a
  // drawing named after another is a record of what it is named after. A
  // v40 file's mirrors and ink are strings that joined it, which are not
  // read — its rows would make their mirrors anew and lose their ink — so a
  // v40 file is refused by its number; and a file this build writes says a
  // number a v40 build refuses as newer. ↩️The files of the round were
  // carried over by a one-off tool outside the app (tool/carry_to_v41.dart),
  // deleted once they were (-Q3, 유저 2026-12-08 「더 없다 — 도구를 지운다」).
  test('🚨a v40 file is refused by its number — a drawing id may join what '
      'it is named after', () {
    expect(
      () => decodeAnicelProjectDocument(documentSaying(40)),
      refusesNaming('format 40,'),
    );
    expect(anicelFormatVersion, greaterThan(40));
  });

  // What 1.0.0 went public writing (format 41), word for word.
  test('🎯a position 1.0.0 saved opens whole, its keys as they were', () {
    final project = createDefaultProject().toJson();
    final timeline = (project['timelines'] as List).first as Map;
    final cut = ((timeline['tracks'] as List).first as Map)['cuts'] as List;
    final row = ((cut.first as Map)['layers'] as List).first as Map;
    row['transform'] = {
      'position': [
        {
          'index': 2,
          'value': {'x': 10.0, 'y': 20.0},
          'path': 'auto',
          'name': 'A',
        },
        {
          'index': 5,
          'value': {'x': 30.0, 'y': 5.0},
          'path': 'auto',
          'rove': true,
        },
        {
          'index': 9,
          'value': {'x': 50.0, 'y': 40.0},
          'path': 'auto',
        },
      ],
    };

    final opened = decodeAnicelProjectDocument(
      utf8.encode(jsonEncode({'formatVersion': 41, 'project': project})),
    );

    expect(opened.savedByANewerAnicel, isFalse);
    final track = opened
        .project
        .timelines
        .first
        .tracks
        .first
        .cuts
        .first
        .layers
        .first
        .transformTrack;
    expect(track.halves, isNull);
    expect(track.position.keys.values.map((key) => key.value), [
      CanvasPoint(x: 10, y: 20),
      CanvasPoint(x: 30, y: 5),
      CanvasPoint(x: 50, y: 40),
    ]);
    expect(track.position.keys.values.map((key) => key.roving), [
      false,
      true,
      false,
    ]);
    expect(track.position.namedKeysByFrame, {2: 'A'});
  });

  // Format 43 (card a-position-splits-into-its-x-and-its-y): a position told
  // apart is two words a v42 reader passes over, so the file says it is a
  // newer one's; what that reader stands the row by is said beside them
  // (a_position_told_apart_keeps_its_keys_test).
  test('🚨a file that may hold a position told apart says a format a v42 '
      'build knows it is behind, and its bones a v41 build still reads', () {
    expect(anicelFormatVersion, greaterThan(42));
    expect(anicelReadableFromFormatVersion, 41);
    expect(anicelOldestReadFormatVersion, 41);
  });

  test('a newer formatVersion refuses to load with a clear error', () {
    final bytes = buildAnicelArchiveBytes(
      project: createDefaultProject(),
      cels: const [],
    );
    expect(parseAnicelArchiveBytes(bytes).project, isNotNull);

    expect(
      () => decodeAnicelProjectDocument(
        utf8.encode(
          jsonEncode({
            'formatVersion': anicelFormatVersion + 1,
            'project': createDefaultProject().toJson(),
          }),
        ),
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('newer Anicel'),
        ),
      ),
      reason:
          'what a build does not understand it must not open and save '
          'back shortened',
    );
    expect(
      () => parseAnicelArchiveBytes(Uint8List.fromList([1, 2, 3])),
      throwsA(anything),
    );
  });

  /// The format version a project written by this build says it is.
  Object? writtenFormatVersion() {
    final archive = ZipDecoder().decodeBytes(
      buildAnicelArchiveBytes(project: createDefaultProject(), cels: const []),
    );
    final entry = archive.find(anicelProjectEntryNameCompressed)!;
    final written =
        jsonDecode(
              utf8.decode(
                decodeAnicelProjectEntryBytes(entry.name, entry.readBytes()!),
              ),
            )
            as Map<String, dynamic>;
    return written['formatVersion'];
  }

  test('🚨a build that reads version 3 refuses what this one writes — a '
      'carry\'s name is the whole name now', () {
    expect(
      writtenFormatVersion(),
      greaterThan(3),
      reason:
          'a v3 build reads `carriedAs` as a bare token and finds none of '
          'the carried bytes — it must refuse the file, not open it without '
          'them and save it back that way (audit 09-25)',
    );
  });

  test('🚨a build that reads version 4 refuses what this one writes — a '
      'cel\'s entry carries the texts set on its picture now', () {
    expect(
      writtenFormatVersion(),
      greaterThan(4),
      reason:
          'a v4 build stops at such a cel with 「Unsupported cel entry '
          'version」 the first time it shows it, one cel at a time, deep in '
          'a session — it must refuse the file up front (R9-rest, 10-06)',
    );
  });

  test('🚨a build that reads version 6 refuses what this one writes — a '
      'project carries the fonts its texts are set with now', () {
    expect(
      writtenFormatVersion(),
      greaterThan(6),
      reason:
          'a v6 build reads neither the document\'s fonts nor their '
          'entries: it opens the project without them and its next save '
          'writes the document back without the list — it must refuse the '
          'file, not shorten it (R9-rest, 10-07)',
    );
  });

  test('🚨a build that reads version 7 refuses what this one writes — a '
      'letter says whether its edges are smoothed now', () {
    expect(
      writtenFormatVersion(),
      greaterThan(7),
      reason:
          'a v7 build reads a hard letter as a smooth one, and the first '
          'edit of its text bakes it smooth and writes it back that way — '
          'it must refuse the file, not soften it (R9-rest, 10-07)',
    );
  });

  test('🚨a build that reads version 8 refuses what this one writes — a '
      'text says when it is written in columns now', () {
    expect(
      writtenFormatVersion(),
      greaterThan(8),
      reason:
          'a v8 build sets a text in columns in lines, over a plate that '
          'shows columns, and its first edit writes the lines back — it '
          'must refuse the file (R9-rest, 10-07)',
    );
  });

  test('🚨a build that reads version 11 refuses what this one writes — a '
      'reference says where its picture stands now', () {
    expect(
      writtenFormatVersion(),
      greaterThan(11),
      reason:
          'a v11 build fits a reference\'s file to the canvas as it is each '
          'time it lays it — on a canvas grown since, in its middle — and '
          'saves it back without its pose (I-68)',
    );
  });
}

/// The project manifest is compressed, and an old uncompressed one still
/// opens — 유저 2026-08-29 asked for「압축한게 좋은것들」 compressed even
/// where the number is small, and this is the one that grows with the film
/// (`anicel_file_service` notes it「can be megabytes」).
void _manifestCompression() {
  test('🚨the manifest entry is COMPRESSED, and it is much smaller', () {
    final project = createDefaultProject();
    final bytes = buildAnicelArchiveBytes(project: project, cels: const []);
    final archive = ZipDecoder().decodeBytes(bytes);

    final entry = archive.find(anicelProjectEntryNameCompressed);
    expect(entry, isNotNull, reason: 'the save writes the compressed name');
    expect(
      archive.find(anicelProjectEntryName),
      isNull,
      reason: 'and not both — one manifest, or a reader has to pick',
    );

    final raw = buildAnicelProjectJsonBytes(project: project);
    expect(
      entry!.readBytes()!.length,
      lessThan(raw.length),
      reason: 'JSON deflates; measured ~14× on a real project',
    );
  });

  test('🚨an OLD archive — uncompressed manifest — still parses', () {
    final project = createDefaultProject();
    final legacy = Archive()
      ..add(
        ArchiveFile.bytes(
          anicelProjectEntryName,
          buildAnicelProjectJsonBytes(project: project),
        )..compression = CompressionType.none,
      );
    final contents = parseAnicelArchiveBytes(
      Uint8List.fromList(ZipEncoder().encodeBytes(legacy)),
    );
    expect(contents.project.name, project.name);
  });
}
