// WHAT THE PROJECT KEEPS INSIDE IS NEVER JUDGED BY ITS ORIGINAL (card
// a-pool-file-goes-into-a-new-project).
//
// 🗣️유저 2026-11-04 (I-156-Q5): 「품은거는 항상 뭘하든 품은 데이터를
// 읽는것임. 이 이외에도 품은파일인데 원본경로로 무언가를 판단하는게있다면
// 싹다개선」.
//
// The import window asked the disk three things of a file the pool keeps:
// how long it is, when it was written, and which pictures it is numbered
// with. And of a numbered run picked again, only the picture that was
// pointed at came in as it is now.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/import/import_destination.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/import/import_file_table.dart';
import 'package:anicel/src/ui/text/byte_size_label.dart';

import '../../helpers/project_scratch_folder.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/staged_carry.dart';
import '../../helpers/wait_window.dart';

void main() {
  late Directory folder;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('anicel-kept-inside');
    deleteAfterSessionEnds(folder);
  });

  // Each picture of a run a shade of its own: a run folds a picture told
  // twice over into a hold.
  const red = 0xFF0000FF;
  const green = 0x00FF00FF;
  const shade = 0x10101000;

  EditorSessionManager open() {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    return session;
  }

  /// Pictures of [names] in the folder, each of [rgba], last written on
  /// [written].
  Future<List<String>> pictures(
    List<String> names, {
    int rgba = red,
    DateTime? written,
  }) async {
    final paths = <String>[];
    for (final (at, name) in names.indexed) {
      final path = await writeSolidPng(
        folder,
        '$name.png',
        rgba: rgba - (rgba & (shade * at)),
      );
      if (written != null) {
        File(path).setLastModifiedSync(written);
      }
      paths.add(normalizedMediaPath(path));
    }
    return paths;
  }

  Future<void> show(WidgetTester tester, ImportDialog window) async {
    tester.view.physicalSize = const Size(1800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: window)));
    await settleLoadedPages(tester);
  }

  ImportFileTable table(WidgetTester tester) =>
      tester.widget<ImportFileTable>(find.byType(ImportFileTable));

  ImportFileRow rowOf(WidgetTester tester, String path) =>
      table(tester).rows.singleWhere((row) => row.path == path);

  Future<void> press(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
    await pumpPastTheWaitWindow(tester);
    await tester.pumpAndSettle();
  }

  /// [red] or [green], whatever its shade, of each cel the row that came in
  /// holds, in order.
  List<int> coloursOf(EditorSessionManager session) {
    final cut = session.requireActiveCut;
    // Every default project is born with the same rows.
    final born = {
      for (final cut in createDefaultProject().tracks.first.cuts)
        for (final row in cut.layers) row.id,
    };
    final layer = cut.layers.singleWhere((row) => !born.contains(row.id));
    int colourOf(BitmapSurface surface) {
      for (final tile in surface.tiles.values) {
        final pixels = tile.pixels;
        for (var at = 0; at < pixels.length; at += 4) {
          if (pixels[at + 3] != 0) {
            return pixels[at] > pixels[at + 1] ? red : green;
          }
        }
      }
      return 0;
    }

    return [
      for (final cel in layer.frames)
        colourOf(
          session.renderCaches.brushFrameStore.bakedSurfaceOrNull(
            session.brushFrameKeyForCut(
              cut,
              layer.id,
              PictureId.first(cel.id),
            ),
          )!,
        ),
    ];
  }

  for (final gone in [true, false]) {
    testWidgets('🗣️a kept file\'s row says the length and the day it was '
        'kept with — its original ${gone ? 'gone' : 'another file by now'}',
        (tester) async {
      final session = open();
      final (path, length) = (await tester.runAsync(() async {
        final path = (await pictures(
          ['board'],
          written: DateTime(2026, 3, 7, 12),
        )).single;
        await session.mediaPool.importMediaFiles(
          [path],
          copyIntoProject: true,
        );
        final length = File(path).lengthSync();
        if (gone) {
          File(path).deleteSync();
        } else {
          File(path)
            ..writeAsBytesSync(List.filled(90000, 7))
            ..setLastModifiedSync(DateTime(2026, 11, 30, 12));
        }
        return (path, length);
      }))!;

      await show(
        tester,
        ImportDialog(session: session, initialPaths: [path], placeOnly: true),
      );

      final row = rowOf(tester, path);
      expect((row.size, row.modified), (byteSizeLabel(length), '03-07'));
    });
  }

  testWidgets('a file the pool only POINTS at says what lies there now',
      (tester) async {
    final session = open();
    final path = (await tester.runAsync(() async {
      final path = (await pictures(['board'])).single;
      await session.mediaPool.importMediaFiles([path], copyIntoProject: false);
      File(path)
        ..writeAsBytesSync(List.filled(90000, 7))
        ..setLastModifiedSync(DateTime(2026, 11, 30, 12));
      return path;
    }))!;

    await show(
      tester,
      ImportDialog(session: session, initialPaths: [path], placeOnly: true),
    );

    final row = rowOf(tester, path);
    expect((row.size, row.modified), (byteSizeLabel(90000), '11-30'));
  });

  testWidgets('🗣️a kept picture runs with the ones kept with it — their '
      'folder gone, and whatever lies there now', (tester) async {
    for (final gone in [true, false]) {
      final session = open();
      final (paths, lengths) = (await tester.runAsync(() async {
        final paths = await pictures(['A1', 'A2', 'A3']);
        await session.mediaPool.importMediaFiles(paths, copyIntoProject: true);
        final lengths = [for (final path in paths) File(path).lengthSync()];
        for (final path in paths) {
          File(path).deleteSync();
        }
        if (!gone) {
          // A picture the project knows nothing of, numbered on.
          await pictures(['A4'], rgba: green);
        }
        return (paths, lengths);
      }))!;

      await show(
        tester,
        ImportDialog(
          session: session,
          initialPaths: [paths.first],
          placeOnly: true,
        ),
      );
      final row = rowOf(tester, paths.first);
      expect(
        row.size,
        byteSizeLabel(lengths.reduce((sum, bytes) => sum + bytes)),
        reason: 'the three of them together',
      );
      await press(tester);

      expect(coloursOf(session), [red, red, red], reason: 'gone: $gone');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a picture the pool only POINTS at runs with what lies beside '
      'it, as before', (tester) async {
    final session = open();
    final paths = (await tester.runAsync(() async {
      final paths = await pictures(['A1', 'A2']);
      await session.mediaPool.importMediaFiles(
        [paths.first],
        copyIntoProject: false,
      );
      return paths;
    }))!;

    await show(
      tester,
      ImportDialog(
        session: session,
        initialPaths: [paths.first],
        placeOnly: true,
      ),
    );
    await press(tester);

    expect(coloursOf(session), [red, red]);
  });

  testWidgets('🗣️a numbered run picked again comes in as it is now, every '
      'picture of it — not only the one pointed at (F-550-Q3 「새로 받는다」)',
      (tester) async {
    final session = open();
    final paths = (await tester.runAsync(() async {
      final paths = await pictures(['A1', 'A2', 'A3']);
      await session.mediaPool.importMediaFiles(paths, copyIntoProject: true);
      return pictures(['A1', 'A2', 'A3'], rgba: green);
    }))!;
    final before = [for (final path in paths) carryIn(session, path)];

    await show(
      tester,
      ImportDialog(
        session: session,
        picked: [
          FolderGrant.granted(path: paths.first, kind: GrantKind.file),
        ],
      ),
    );
    table(tester).columns.singleWhere((column) => column.id == 'into').onPick([
      paths.first,
    ], ImportDestination.activeCutLayer);
    await settleLoadedPages(tester);
    await press(tester);

    expect(coloursOf(session), [green, green, green]);
    for (final (at, path) in paths.indexed) {
      expect(carryIn(session, path), isNot(before[at]), reason: path);
      expect(
        await tester.runAsync(
          () => readHeldMediaBytes(session.projectFile.holdMediaBytes, path),
        ),
        File(path).readAsBytesSync(),
      );
    }
  });
}
