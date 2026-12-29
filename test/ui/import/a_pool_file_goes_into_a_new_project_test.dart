// A FILE OF THE POOL GOES INTO A NEW PROJECT AS THE POOL KEEPS IT (card
// a-pool-file-goes-into-a-new-project).
//
// 🗣️유저 2026-12-29: 「지금 미디어풀에있는 파일을 새 프로젝트로 넣으려하니
// 미리보기에서 파일 읽지못했다고 뜨거든? 만들어지지도않고 … 품은파일로 새
// 프로젝트 만들때 참조로 만드는건 불가능하게 하는게 맞을듯. 참조된 파일을
// 새 프로젝트하면 같은파일 참조하게 독립적으로 만들면되니」 — and I-156-Q5
// (2026-11-04): 「품은 데이터를 옮겨 품는다」, 「품은거는 항상 뭘하든 품은
// 데이터를 읽는것임」.
//
// The table: every kind of file × kept inside, its original gone, or pointed
// at × where it goes × rasterized or not — shown in the preview, brought in,
// and read again out of the project it went to once that is saved, opened
// anew, and the project it came from closed.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/import/import_destination.dart';
import 'package:anicel/src/models/import/import_warning.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/services/audio/audio_conform_pipeline.dart';
import 'package:anicel/src/services/audio/audio_peaks_extractor.dart'
    show AudioPeaks;
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/media/video_decode_worker.dart';
import 'package:anicel/src/services/pdf/pdf_render_service.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/media_blob_codec.dart'
    show mediaBlockBytes, mediaFramedEntrySuffix;
import 'package:anicel/src/services/persistence/media_staging_store.dart';
import 'package:anicel/src/ui/audio/audio_conform_store.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart';
import 'package:anicel/src/ui/import/import_file_table.dart';
import 'package:anicel/src/ui/import/import_preview.dart';
import 'package:anicel/src/ui/open_projects.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:anicel/src/ui/text/app_strings.dart' show AppText;
import 'package:anicel/src/ui/text/model_vocabulary.dart';

import '../../helpers/carried_media_fixture.dart';
import '../../helpers/fake_pdf_document.dart';
import '../../helpers/import_preview_probe.dart';
import '../../helpers/import_warnings.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/psd_fixture.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/staged_carry.dart';
import '../../helpers/three_frame_gif.dart';
import '../../helpers/wait_window.dart';

/// A kind of file the pool holds, and what a row of it brings.
enum _Kind {
  picture,
  movie,
  movieWithSound,
  pdf,
  photoshopLayers,
  numberedRun;

  /// Whether it is only ever drawn — no layer can point at it.
  bool get alwaysRasterized => this == photoshopLayers || this == numberedRun;

  /// Whether a row of it leaves its file in the pool it lands in
  /// (F-282-Q6): one a layer or a sound goes on reading.
  bool staysInThePool({required bool rasterized}) =>
      !rasterized || this == movieWithSound;

  Future<List<String>> write(Directory dir) async => [
    for (final path in switch (this) {
      picture => [await writeCarriedPicture(dir)],
      movie || movieWithSound => [await writeCarriedMovie(dir)],
      pdf => [await writeCarriedPdf(dir)],
      photoshopLayers => [
        await written(
          dir,
          'layout.psd',
          buildPsd(
            width: 8,
            height: 8,
            layers: [
              PsdTestLayer(
                name: 'ink',
                left: 0,
                top: 0,
                right: 8,
                bottom: 8,
                planes: psdSolidPlanes(8, 8, [10, 20, 30]),
              ),
            ],
            compositePlanes: [Uint8List(64), Uint8List(64), Uint8List(64)],
          ),
        ),
      ],
      numberedRun => [
        for (final (at, colour) in [0xFF0000FF, 0x00FF00FF, 0x0000FFFF].indexed)
          await writeSolidPng(dir, 'A${at + 1}.png', rgba: colour),
      ],
    })
      normalizedMediaPath(path),
  ];
}

void main() {
  late Directory folder;
  var sounds = false;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('anicel-pool-to-new');
    deleteAfterSessionEnds(folder);
    sounds = false;
    debugVideoDecodeBackend = ReadingVideoBackend();
    PdfRenderService.debugOpenerOverride = openPdfThatReads;
  });
  tearDown(() {
    debugVideoDecodeBackend = null;
    PdfRenderService.debugResetForTests();
  });

  var made = 0;

  /// A session over [project], its staged copies in a room of its own and
  /// its sounds read where it keeps them — none in a movie but where the
  /// movies here have one.
  EditorSessionManager sessionOn(Project project) {
    late final EditorSessionManager session;
    final heard = AudioConformStore(
      resolveConformPath: (_) => null,
      resolveBytes: (path) => session.projectFile.soundBytesFor(path),
      resolveCarry: (path) => session.projectFile.mediaCarryFor(path),
      runner: (request) async {
        // Read, as a conform reads what it is made of.
        final there = request.effectiveSource.existsSync();
        return there && sounds
            ? ConformResult(
                outcome: ConformOutcome.built,
                peaks: AudioPeaks(
                  bucketsPerSecond: 100,
                  peaks: Float32List(13),
                ),
                samples: Float32List(4),
                channels: 1,
                sampleRate: request.projectSampleRate,
                frames: 4,
              )
            : ConformResult(
                outcome: there
                    ? ConformOutcome.undecodable
                    : ConformOutcome.sourceMissing,
              );
      },
      log: (_) {},
    );
    return session = EditorSessionManager(
      initialProject: project,
      mediaStagingStore: MediaStagingStore(
        directoryPath: '${folder.path}/room-${made += 1}',
      ),
      audioConformStore: heard,
    )..playbackRig.prerenderScheduler.beginInputHold();
  }

  OpenProjects tabs() {
    final projects = OpenProjects(
      first: createDefaultProject(),
      openSession: sessionOn,
      letGo: (session) => session.dispose(),
    );
    addTearDown(projects.dispose);
    return projects;
  }

  /// [kind]'s files in [session]'s pool — [carried], and their originals
  /// gone since, or pointed at — and what each held.
  Future<Map<String, Uint8List>> pooled(
    WidgetTester tester,
    EditorSessionManager session,
    _Kind kind, {
    required bool carried,
  }) async {
    sounds |= kind == _Kind.movieWithSound;
    return (await tester.runAsync(() async {
      final paths = await kind.write(folder);
      final held = {
        for (final path in paths) path: File(path).readAsBytesSync(),
      };
      await session.mediaPool.importMediaFiles(
        paths,
        copyIntoProject: carried,
      );
      if (carried) {
        for (final path in paths) {
          expect(stagedCopyIn(session, path), isNotNull, reason: '⛔전제');
          OriginalFate.deleted.befall(path);
        }
      }
      return held;
    }))!;
  }

  /// The window the pool places [paths] through.
  Future<void> openWindow(
    WidgetTester tester,
    OpenProjects projects,
    List<String> paths,
  ) async {
    tester.view.physicalSize = const Size(1400, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportDialog(
            session: projects.active,
            initialPaths: paths,
            placeOnly: true,
            projects: projects,
          ),
        ),
      ),
    );
    await settleLoadedPages(tester);
  }

  ImportFileTable table(WidgetTester tester) =>
      tester.widget<ImportFileTable>(find.byType(ImportFileTable));

  /// [value] answered in the [column] column of every row.
  Future<void> answer(WidgetTester tester, String column, Object value) async {
    final shown = table(tester);
    shown.columns.singleWhere((each) => each.id == column).onPick([
      for (final row in shown.rows) row.path,
    ], value);
    await settleLoadedPages(tester);
  }

  Future<void> press(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('import-run-button')));
    await pumpPastTheWaitWindow(tester);
    await tester.pumpAndSettle();
  }

  /// What [session]'s project reads at [path] now, wherever it keeps it.
  Future<Uint8List> readIn(EditorSessionManager session, String path) =>
      readHeldMediaBytes(session.projectFile.holdMediaBytes, path);

  /// How many cels of [session]'s cuts show a picture, drawn or a file's.
  int picturesIn(EditorSessionManager session) {
    final track = session.repository.requireProject().tracks.first;
    return [
      for (final cut in track.cuts)
        for (final row in cut.layers)
          for (final cel in row.frames)
            if (session.layerStack.celHoldsAPicture(cut, row.id, cel.id)) cel,
    ].length;
  }

  /// The files the rows and the sounds of [session]'s project name.
  Set<String> namedIn(EditorSessionManager session) {
    final track = session.repository.requireProject().tracks.first;
    final rows = <Layer>[
      for (final cut in track.cuts) ...cut.layers,
      ...track.seLayers,
    ];
    return {
      for (final row in rows) ...{
        ?row.mediaReference?.assetPath,
        for (final sound in row.audioClips) sound.filePath,
      },
    };
  }

  /// That [session] holds what [kind]'s row brought, by itself: each file
  /// it goes on reading kept as the pool it came from keeps it, read as it
  /// was, and the pictures it drew.
  Future<void> holdsWhatCame(
    WidgetTester tester,
    EditorSessionManager session,
    _Kind kind,
    Map<String, Uint8List> held, {
    required bool carried,
    required bool rasterized,
  }) async {
    final stays = kind.staysInThePool(rasterized: rasterized);
    final pool = session.mediaPool.mediaAssets;
    expect(
      {for (final asset in pool) asset.path: asset.carried},
      {if (stays) for (final path in held.keys) path: carried},
      reason: 'kept as the pool it came from keeps it',
    );
    expect(namedIn(session), {if (stays) ...held.keys});
    for (final asset in pool) {
      expect(
        await tester.runAsync(() => readIn(session, asset.path)),
        held[asset.path],
        reason: 'and read as it was',
      );
    }
    expect(
      picturesIn(session),
      kind == _Kind.numberedRun ? 3 : isPositive,
      reason: 'and its pictures show',
    );
  }

  for (final kind in _Kind.values) {
    for (final carried in [true, false]) {
      for (final rasterized in [
        true,
        if (!kind.alwaysRasterized) false,
      ]) {
        final what =
            '${kind.name}, '
            '${carried ? 'kept inside, its original gone' : 'pointed at'}, '
            '${rasterized ? 'rasterized' : 'drawn from the file'}';

        testWidgets('🗣️$what: into a new project of its own', (tester) async {
          final projects = tabs();
          final here = projects.active;
          final held = await pooled(tester, here, kind, carried: carried);
          final before = here.repository.requireProject();
          await openWindow(tester, projects, [...held.keys]);
          expect(tester.importPreviewImage, isNotNull, reason: '⛔전제');

          await answer(tester, 'into', ImportDestination.newProject);
          expect(tester.importPreviewImage, isNotNull, reason: 'the preview');
          expect(
            table(tester).columns.map((column) => column.id),
            isNot(contains('file')),
            reason: 'how it is kept is the pool\'s answer, not asked again',
          );
          if (!kind.alwaysRasterized) {
            await answer(tester, 'bake', rasterized);
          }
          await press(tester);

          expect(importWarningsButton, findsNothing);
          expect(projects.sessions, hasLength(2));
          final there = projects.active;
          expect(there, isNot(same(here)));
          expect(here.repository.requireProject(), same(before));
          Future<void> stands(EditorSessionManager session) => holdsWhatCame(
            tester,
            session,
            kind,
            held,
            carried: carried,
            rasterized: rasterized,
          );
          await stands(there);
          for (final path in held.keys) {
            if (carryIn(there, path) case final carry?) {
              expect(carry, isNot(carryIn(here, path)), reason: 'its own');
            }
          }

          // Saved, the project it came from closed, and opened anew.
          await tester.pumpWidget(const SizedBox());
          final file = normalizedMediaPath('${folder.path}/there.anicel');
          final again = (await tester.runAsync(() async {
            await there.projectDoor.saveProjectToFile(
              file,
              asked: SaveAsked.byAPerson,
            );
            projects
              ..close(here, fresh: createDefaultProject)
              ..close(there, fresh: createDefaultProject);
            return openedSession(file, make: sessionOn);
          }))!;
          addTearDown(again.dispose);
          await stands(again);
        });

        for (final into in [
          ImportDestination.newCut,
          ImportDestination.activeCutLayer,
        ]) {
          testWidgets('$what: into ${into.name} here', (tester) async {
            final projects = tabs();
            final here = projects.active;
            final held = await pooled(tester, here, kind, carried: carried);
            final pool = here.mediaPool.mediaAssets;
            await openWindow(tester, projects, [...held.keys]);
            await answer(tester, 'into', into);
            expect(tester.importPreviewImage, isNotNull);
            if (!kind.alwaysRasterized) {
              await answer(tester, 'bake', rasterized);
            }
            await press(tester);

            expect(importWarningsButton, findsNothing);
            expect(projects.sessions, [here]);
            expect(here.mediaPool.mediaAssets, pool, reason: 'as it was');
            final stays = kind.staysInThePool(rasterized: rasterized);
            expect(namedIn(here), {if (stays) ...held.keys});
            expect(picturesIn(here), isPositive);
          });
        }
      }
    }
  }

  /// Keeps [first] to [last] of the file the preview shows.
  Future<void> keep(WidgetTester tester, int first, int last) async {
    tester
        .widget<ImportPreview>(find.byType(ImportPreview))
        .onRangeChanged(first, last);
    await settleLoadedPages(tester);
  }

  testWidgets('🗣️a part of a kept GIF goes in as that part alone, cut from '
      'the copy (「자른것만 안으로 들어가도록」)', (tester) async {
    final projects = tabs();
    final here = projects.active;
    final path = normalizedMediaPath((await tester.runAsync(
      () => writeThreeFrameGif(folder, 'walk.gif'),
    ))!);
    await tester.runAsync(
      () => here.mediaPool.importMediaFiles([path], copyIntoProject: true),
    );
    File(path).deleteSync();
    await openWindow(tester, projects, [path]);
    await answer(tester, 'into', ImportDestination.newProject);
    await answer(tester, 'bake', false);
    await keep(tester, 1, 2);
    await press(tester);

    expect(importWarningsButton, findsNothing);
    final there = projects.active;
    expect(there, isNot(same(here)));
    final piece = there.mediaPool.mediaAssets.single;
    expect(mediaFileName(piece.path), 'walk_2-3.png');
    expect(piece.carried, isTrue);
    expect(piece.sourcePath, path, reason: 'where it came from');
    expect(stagedCopyIn(there, piece.path), isNotNull);
    expect(namedIn(there), {piece.path});
    expect(here.mediaPool.mediaAssets.single.path, path, reason: 'as it was');
  });

  testWidgets('a kept movie cut to its sound goes in as the sound of the '
      'copy, and a PDF as the pages of the copy', (tester) async {
    final asked = <(int, int)>[];
    PdfRenderService.debugPageSpanOverride = (_, first, count) async {
      asked.add((first, count));
      return Uint8List.fromList('${pdfMagic}kept'.codeUnits);
    };
    PdfRenderService.debugOpenerOverride = (source) async {
      await openPdfThatReads(source);
      return FakePdfDocument(pageSizes: List.filled(4, const Size(8, 8)));
    };
    final projects = tabs();
    final here = projects.active;
    final held = await pooled(tester, here, _Kind.pdf, carried: true);
    final path = held.keys.single;
    await openWindow(tester, projects, [path]);
    await answer(tester, 'into', ImportDestination.newProject);
    await answer(tester, 'bake', false);
    await keep(tester, 1, 2);
    await press(tester);

    expect(importWarningsButton, findsNothing);
    expect(asked, [(1, 2)]);
    final piece = projects.active.mediaPool.mediaAssets.single;
    expect(mediaFileName(piece.path), 'conte_2-3.pdf');
    expect(piece.sourcePath, path);
    expect(
      await tester.runAsync(() => readIn(projects.active, piece.path)),
      '${pdfMagic}kept'.codeUnits,
    );
  });

  for (final (gone, original) in [
    (true, false),
    (false, false),
    (false, true),
  ]) {
    final state = '${gone ? 'is gone' : 'will not read'}, its original '
        '${original ? 'there' : 'gone too'},';
    testWidgets('🚨a kept file whose copy $state makes no project, and says '
        'why', (tester) async {
      final projects = tabs();
      final here = projects.active;
      final held = await pooled(tester, here, _Kind.pdf, carried: true);
      final MapEntry(key: path, value: bytes) = held.entries.single;
      if (original) {
        File(path).writeAsBytesSync(bytes);
      }
      await openWindow(tester, projects, [path]);
      await answer(tester, 'into', ImportDestination.newProject);
      await answer(tester, 'bake', false);
      // Its copy goes, or tears, between the window and the press.
      final copy = File(stagedCopyIn(here, path)!.path);
      if (!gone) {
        File('${copy.path}$mediaFramedEntrySuffix').writeAsStringSync('torn');
      }
      copy.deleteSync();
      await press(tester);

      expect(projects.sessions, [here]);
      expect(importWarningsButton, findsOneWidget);
      final notice = await openImportWarnings(tester);
      final (about: _, :says) = ImportWarning.fileUnreadable(
        mediaFileName(path),
        gone ? 'no file at its path' : 'FormatException',
      ).partsFor(AppText.language);
      expect(
        find.descendant(
          of: notice,
          matching: find.textContaining(says, findRichText: true),
        ),
        findsOneWidget,
      );
    });
  }

  testWidgets('🚨a kept movie whose copy opens and tears further in makes '
      'no project: the whole of it is brought before anything is laid', (
    tester,
  ) async {
    final projects = tabs();
    final here = projects.active;
    final path = normalizedMediaPath((await tester.runAsync(
      () => written(folder, 'take.mp4', [
        ...movieMagic.codeUnits,
        for (var i = 0; i < 3 * mediaBlockBytes; i += 1) (i ~/ 97) & 0xFF,
      ]),
    ))!);
    await tester.runAsync(
      () => here.mediaPool.importMediaFiles([path], copyIntoProject: true),
    );
    final copy = File(stagedCopyIn(here, path)!.path);
    expect(copy.path, endsWith(mediaFramedEntrySuffix), reason: '⛔premise');
    final bytes = copy.readAsBytesSync();
    copy.writeAsBytesSync([
      ...bytes.take(bytes.length ~/ 2),
      for (final byte in bytes.skip(bytes.length ~/ 2)) byte ^ 0xFF,
    ]);
    await openWindow(tester, projects, [path]);
    await answer(tester, 'into', ImportDestination.newProject);
    await answer(tester, 'bake', false);
    expect(tester.importPreviewImage, isNotNull, reason: '⛔premise: it opens');
    await press(tester);

    expect(projects.sessions, [here]);
    expect(importWarningsButton, findsOneWidget);
  });

  testWidgets('🗣️a file named in the pool keeps that name, one pointed at '
      'the permission to read it, and neither a folder of the pool it came '
      'from — one step there takes all of it back', (tester) async {
    final projects = tabs();
    final here = projects.active;
    final held = await pooled(tester, here, _Kind.picture, carried: false);
    final path = held.keys.single;
    here.mediaPool
      ..renameMediaAsset(path, '거리')
      ..addMediaFolder(holdingFile: path);
    here.mediaGrants.rememberMediaGrants([
      FolderGrant.granted(
        path: path,
        bookmark: 'Ym9va21hcms=',
        kind: GrantKind.file,
      ),
    ]);
    await openWindow(tester, projects, [path]);
    await answer(tester, 'into', ImportDestination.newProject);
    await answer(tester, 'bake', false);
    await press(tester);

    final there = projects.active;
    expect(there, isNot(same(here)));
    final came = there.mediaPool.mediaAssets.single;
    expect(mediaAssetNameFor(came, path), '거리');
    expect(came.folderId, isNull);
    expect(there.mediaGrants.debugStoredGrants.single.path, path);
    final track = there.repository.requireProject().tracks.first;
    expect(track.cuts.single.name, '거리', reason: 'as a pool row here is');
    there.historyManager.undo();
    expect(there.mediaPool.mediaAssets, isEmpty);
    expect(there.historyManager.canUndo, isFalse, reason: 'one step');
  });

  /// What [session]'s newest cut is called, its rows, and the blocks of
  /// sound beside it.
  List<String?> calledIn(EditorSessionManager session) {
    final track = session.repository.requireProject().tracks.first;
    return [
      track.cuts.last.name,
      for (final row in track.cuts.last.layers) row.name,
      for (final row in track.seLayers)
        for (final block in row.frames) block.name,
    ];
  }

  for (final kind in _Kind.values) {
    for (final rasterized in [true, if (!kind.alwaysRasterized) false]) {
      for (final part in [false, if (kind == _Kind.pdf) true]) {
        testWidgets('🚨${kind.name}${part ? ', a part of it' : ''}, '
            '${rasterized ? 'rasterized' : 'drawn from the file'}: named in '
            'the pool, it is called in a new project what a new cut here '
            'calls it', (tester) async {
          PdfRenderService.debugPageSpanOverride = (_, _, _) async =>
              Uint8List.fromList('${pdfMagic}kept'.codeUnits);
          PdfRenderService.debugOpenerOverride = (source) async {
            await openPdfThatReads(source);
            return FakePdfDocument(pageSizes: List.filled(4, const Size(8, 8)));
          };
          final projects = tabs();
          final here = projects.active;
          final held = await pooled(tester, here, kind, carried: true);
          here.mediaPool.renameMediaAsset(held.keys.first, '거리');
          Future<List<String?>> called(ImportDestination into) async {
            await openWindow(tester, projects, [...held.keys]);
            await answer(tester, 'into', into);
            if (!kind.alwaysRasterized) {
              await answer(tester, 'bake', rasterized);
            }
            if (part) {
              await keep(tester, 1, 2);
            }
            await press(tester);
            expect(importWarningsButton, findsNothing);
            await tester.pumpWidget(const SizedBox());
            return calledIn(projects.active);
          }

          final named = await called(ImportDestination.newCut);
          if (!part && kind != _Kind.numberedRun) {
            expect(named.first, '거리', reason: '⛔전제');
          }
          expect(named.length, greaterThan(1), reason: '⛔전제');
          expect(await called(ImportDestination.newProject), named);
          expect(projects.active, isNot(same(here)));
        });
      }
    }
  }

  testWidgets('a piece of a named movie and the sound beside it are both '
      'called what the movie is', (tester) async {
    final projects = tabs();
    final here = projects.active;
    final held = await pooled(
      tester,
      here,
      _Kind.movieWithSound,
      carried: false,
    );
    final path = held.keys.single;
    here.mediaPool.renameMediaAsset(path, '거리');
    final there = sessionOn(createDefaultProject());
    addTearDown(there.dispose);
    final came = await tester.runAsync(() async {
      final piece = await written(folder, 'take_2-3.mp4', held[path]!);
      return there.importDoors
          .readingFrom(here.mediaPool)
          .importVideoFile(
            path: piece,
            sourcePath: path,
            settings: const ImportFileSettings(into: ImportDestination.newCut),
          );
    });
    expect(came, isTrue);
    expect(
      mediaFileName(there.mediaPool.mediaAssets.single.path),
      'take_2-3.mp4',
    );
    final called = calledIn(there);
    expect(called.first, '거리');
    expect(called.last, '거리', reason: 'the block of its sound');
    expect(namedIn(there), hasLength(1));
  });

  testWidgets('🗣️several at once: a project each, each holding its own '
      '(I-156-Q1 「파일마다 프로젝트 하나」)', (tester) async {
    final projects = tabs();
    final here = projects.active;
    final kinds = [_Kind.picture, _Kind.movie, _Kind.pdf];
    final held = {
      for (final kind in kinds)
        kind: await pooled(tester, here, kind, carried: kind != _Kind.movie),
    };
    await openWindow(tester, projects, [
      for (final files in held.values) ...files.keys,
    ]);
    await answer(tester, 'into', ImportDestination.newProject);
    await answer(tester, 'bake', false);
    await press(tester);

    expect(importWarningsButton, findsNothing);
    expect(projects.sessions.skip(1), hasLength(3));
    for (final (at, kind) in kinds.indexed) {
      await holdsWhatCame(
        tester,
        projects.sessions[at + 1],
        kind,
        held[kind]!,
        carried: kind != _Kind.movie,
        rasterized: false,
      );
    }
  });
}
