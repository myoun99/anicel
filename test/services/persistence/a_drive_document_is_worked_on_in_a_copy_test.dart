import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/provider_documents.dart';
import 'package:anicel/src/services/persistence/recent_projects.dart';
import 'package:anicel/src/services/persistence/recent_projects_store.dart';
import 'package:anicel/src/services/persistence/save_failure.dart';
import 'package:anicel/src/services/persistence/save_stretch.dart';
import 'package:anicel/src/services/persistence/session_scratch.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/menu/project_open_door.dart';
import 'package:anicel/src/ui/open_projects.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/wait_window.dart'
    show expectOneBar, pumpPastTheWaitWindow, watchTheBar;

/// PICK-7: a project in a document with no filesystem path — Google Drive
/// on Android — opens through a WORKING COPY in this run's room, saves
/// there like any file, and is handed back after every save: the spans the
/// save wrote, where the provider writes a document in place, or whole.
///
/// 🗣️유저 2026-09-27 (android-cloud-project-open-Q1): 「드라이브 파일을
/// 그대로 읽고, 저장은 통째로 다시 쓴다」 · 「통째로 다시쓸수밖에
/// 없는건가? 증분저장못하고, 일단진행해줘」.
///
/// The provider here is a fake with the native side's contract: documents
/// are files behind URIs, and the channel copies them in and out.
void main() {
  late Directory temp;
  late _FakeProvider provider;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('anicel-provider-document');
    provider = _FakeProvider(temp);
    ProviderDocuments.debugChannel = provider.call;
  });

  tearDown(() {
    ProviderDocuments.debugReset();
    deleteTempQuietly(temp);
  });

  String spelled(String path) => path.replaceAll(r'\', '/');

  /// A real project saved as [name]'s bytes, handed to the provider —
  /// [inked]: with a drawing of many tiles, the bulk of a real file, which
  /// the saves after it leave as it is.
  Future<String> projectDocument(String name, {bool inked = false}) async {
    final seed = '${spelled(temp.path)}/seed-${provider.files.length}.anicel';
    final session = EditorSessionManager(initialProject: createDefaultProject());
    if (inked) {
      drawOnCurrentFrame(session);
      final selection = session.editingCanvas.activeBrushEditorSelection!;
      final cut = session.requireActiveCut;
      final key = session.brushFrameKeyForCut(
        cut,
        selection.layerId,
        selection.pictureId,
      );
      final random = math.Random(7);
      for (var dab = 0; dab < 400; dab += 1) {
        inkCelIn(
          session.renderCaches.brushFrameStore,
          key,
          canvasSize: cut.canvasSize,
          at: CanvasPoint(
            x: random.nextDouble() * cut.canvasSize.width,
            y: random.nextDouble() * cut.canvasSize.height,
          ),
          size: 4 + random.nextDouble() * 40,
          color: 0xFF000000 | random.nextInt(0x1000000),
        );
      }
    }
    await session.projectDoor.saveProjectToFile(
      seed,
      asked: SaveAsked.byAPerson,
    );
    session.dispose();
    final uri = provider.add(File(seed).readAsBytesSync());
    ProviderDocuments.remember(ProviderDocument(uri: uri, name: name));
    return uri;
  }

  Future<int> cutsIn(String path) async =>
      (await const AnicelFileService().open(
        filePath: path,
      )).project.tracks.first.cuts.length;

  /// What each save asked of the provider to hand its copy back.
  List<String> handBacks() => [
    for (final call in provider.calls)
      if (call.startsWith('writeDocument')) call,
  ];

  /// [uri] brought in and opened from its working copy.
  Future<(String, EditorSessionManager)> opened(String uri) async {
    final source = await FolderPicker.materializeOpenedFile(
      uri,
      within: null,
      isCancelled: () => false,
    );
    final session = await openedSession(source.path);
    addTearDown(session.dispose);
    return (source.path, session);
  }

  Future<void> save(EditorSessionManager session, String path) => session
      .projectDoor
      .saveProjectToFile(path, asked: SaveAsked.byAPerson);

  group('the channel', () {
    test('🎯a picked file with no path comes back as a DOCUMENT — its URI, '
        'its name and its size — beside the files that have one', () {
      final grants = FolderPicker.decodeChannelAnswer({
        'status': 'granted',
        'items': [
          {'uri': 'content://drive/doc/7', 'name': 'Cut.anicel', 'size': 12},
          {'path': '/storage/emulated/0/Documents/a.anicel'},
          {'uri': 'content://drive/doc/8'},
          <String, Object?>{},
        ],
      }, kind: GrantKind.file);

      expect(grants.map((grant) => grant.status), [
        FolderPickStatus.providerDocument,
        FolderPickStatus.granted,
        FolderPickStatus.providerDocument,
      ]);
      expect(
        grants.first.document,
        const ProviderDocument(
          uri: 'content://drive/doc/7',
          name: 'Cut.anicel',
          length: 12,
        ),
      );
      expect(grants.first.path, isNull, reason: 'a URI is never a path');
      expect(grants.first.isGranted, isFalse);
      expect(grants[1].path, '/storage/emulated/0/Documents/a.anicel');
      expect(
        grants[2].document!.name,
        '8',
        reason: 'a provider that gives no name still names the document',
      );
    });
  });

  group('opening', () {
    test('🎯a document opens from a WORKING COPY in this run\'s room, under '
        'its own name — not staged, and known as that document\'s', () async {
      final uri = await projectDocument('Cut.anicel');

      final source = await FolderPicker.materializeOpenedFile(
        uri,
        within: null,
        isCancelled: () => false,
      );

      expect(source.staged, isFalse, reason: 'the working copy is the road');
      expect(
        source.path,
        startsWith(spelled(SessionScratch.openedFolder())),
      );
      expect(source.path, endsWith('/Cut.anicel'));
      expect(
        File(source.path).readAsBytesSync(),
        File(provider.files[uri]!).readAsBytesSync(),
      );
      expect(ProviderDocuments.workingCopyOf(uri), source.path);
      expect(ProviderDocuments.documentBehind(source.path)?.uri, uri);
      final session = await openedSession(source.path);
      addTearDown(session.dispose);
      expect(session.projectFile.path, source.path);
    });

    test('🚨the copy is ONE wait with the cloud\'s — the bar follows the '
        'bytes it has moved of the size the provider gave, and a Cancel '
        'stops the copy and registers nothing', () async {
      final uri = await projectDocument('Slow.anicel');
      // 🗣️F-608 (유저 2026-11-23, a Galaxy Tab: 「퍼센테이지도안뜨고」).
      ProviderDocuments.remember(
        ProviderDocument(uri: uri, name: 'Slow.anicel', length: 4),
      );
      provider.holdCopy = Completer<void>();
      final told = <({Duration waited, bool cloud})>[];
      final copied = <double>[];
      var cancelled = false;

      final opening = FolderPicker.materializeOpenedFile(
        uri,
        within: null,
        step: const Duration(milliseconds: 5),
        onWaiting: (waited, {required fromTheCloud}) {
          told.add((waited: waited, cloud: fromTheCloud));
          if (told.length == 3) {
            cancelled = true;
          }
        },
        isCancelled: () => cancelled,
        onCopied: copied.add,
      );

      await expectLater(opening, throwsA(isA<MaterializeCancelled>()));
      expect(
        copied,
        containsAllInOrder([0, 0.25]),
        reason: 'one byte of four moved is a quarter — from 0 before it had '
            'moved any',
      );
      expect(
        [for (final beat in told) beat.cloud],
        everyElement(isFalse),
        reason: 'a document poured in is bytes coming in, from its '
            'provider\'s network or its cache — the app cannot tell, so the '
            'line says it is reading (F-621-Q2)',
      );
      expect(provider.calls, contains('cancelDocumentCopy'));
      provider.holdCopy!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(ProviderDocuments.workingCopyOf(uri), isNull);
    });

    test('a document whose provider gives no size, picked or asked, tells '
        'the bar nothing — never a number the app cannot know', () async {
      final uri = await projectDocument('Sizeless.anicel');
      final copied = <double>[];

      await FolderPicker.materializeOpenedFile(
        uri,
        within: null,
        isCancelled: () => false,
        onCopied: copied.add,
      );

      expect(provider.calls, contains('describeDocument'));
      expect(copied, isEmpty);
    });

    /// Board recent-drive-document-opens-without-percent (F-608): a new run
    /// reopening a document from Recents knows it by its name alone.
    test('🎯a document known by its name alone — a Recent row in a new run — '
        'has its size ASKED of the provider, and the bar follows the copy '
        'all the same', () async {
      final uri = await projectDocument('Recent.anicel');
      provider.sizes[uri] = 4;
      provider.holdCopy = Completer<void>();
      final copied = <double>[];
      var told = 0;

      final opening = FolderPicker.materializeOpenedFile(
        uri,
        within: null,
        step: const Duration(milliseconds: 5),
        onWaiting: (_, {required fromTheCloud}) => told += 1,
        isCancelled: () => told >= 3,
        onCopied: copied.add,
      );

      await expectLater(opening, throwsA(isA<MaterializeCancelled>()));
      expect(
        copied,
        containsAllInOrder([0, 0.25]),
        reason: 'one byte of the four the provider said, from 0',
      );
      provider.holdCopy!.complete();
    });

    test('⚠️a size answered after the copy is over says nothing — the read\'s '
        'half of the bar may have begun', () async {
      final uri = await projectDocument('Late.anicel');
      provider
        ..sizes[uri] = 4
        ..holdSize = Completer<void>();
      final copied = <double>[];

      await FolderPicker.materializeOpenedFile(
        uri,
        within: null,
        isCancelled: () => false,
        onCopied: copied.add,
      );
      provider.holdSize!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(copied, isEmpty);
    });

    test('🎯a document read in whole is ONE bar across its two passes — the '
        'copy fills the first half, the read the second, and it never runs '
        'back', () async {
      final uri = await projectDocument('Drive.tvpp');
      final length = File(provider.files[uri]!).lengthSync();
      ProviderDocuments.remember(
        ProviderDocument(uri: uri, name: 'Drive.tvpp', length: length),
      );
      final told = <double>[];

      final read = await FolderPicker.readOpenedFile(
        uri,
        isCancelled: () => false,
        onRead: told.add,
      );

      expect(read.bytes, File(provider.files[uri]!).readAsBytesSync());
      expectOneBar(told, [0, 0.5, 1]);
    });

    testWidgets('🎯a project opened from a document is ONE bar on the open '
        'window — the copy fills its first half, the read its second '
        '(F-608, 유저 2026-11-23: 「퍼센테이지도안뜨고」)', (tester) async {
      final uri = (await tester.runAsync(
        () => projectDocument('Drive.anicel'),
      ))!;
      ProviderDocuments.remember(
        ProviderDocument(
          uri: uri,
          name: 'Drive.anicel',
          length: File(provider.files[uri]!).lengthSync(),
        ),
      );
      final projects = OpenProjects(
        first: createDefaultProject(),
        openSession: (project) => EditorSessionManager(initialProject: project),
        letGo: (session) => session.dispose(),
      );
      addTearDown(projects.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => ProjectOpenDoor(projects).open(context, (
                  path: uri,
                  folderBookmark: null,
                  placed: false,
                )),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      final told = watchTheBar(tester);

      await tester.tap(find.text('open'));
      await pumpPastTheWaitWindow(tester);

      expect(projects.sessions, hasLength(2), reason: '⛔premise: it opened');
      expectOneBar(told, [0, 0.5, 1]);
    });

    test('a document the provider will not give says it could not be read '
        '— and leaves no folder behind in the room', () async {
      List<String> roomFolders() {
        final room = Directory(SessionScratch.openedFolder());
        return room.existsSync()
            ? [for (final entry in room.listSync()) entry.path]
            : const [];
      }

      final before = roomFolders();
      await expectLater(
        FolderPicker.materializeOpenedFile(
          'content://drive/doc/gone',
          within: null,
          isCancelled: () => false,
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(roomFolders(), before);
    });

    test('🎯a document brought in TWICE keeps a copy each — and each is let '
        'go of on its own', () async {
      final uri = await projectDocument('A1.png');
      Future<String> bringIn() async => (await FolderPicker
          .materializeOpenedFile(uri, within: null, isCancelled: () => false))
          .path;

      final first = await bringIn();
      final second = await bringIn();

      expect(first, isNot(second));
      expect(ProviderDocuments.documentBehind(first)?.uri, uri);
      expect(ProviderDocuments.documentBehind(second)?.uri, uri);
      expect(ProviderDocuments.workingCopyOf(uri), second);

      ProviderDocuments.letGo(first);

      expect(File(first).parent.existsSync(), isFalse);
      expect(File(second).existsSync(), isTrue);
      expect(ProviderDocuments.workingCopyOf(uri), second);

      ProviderDocuments.letGo(second);

      expect(File(second).parent.existsSync(), isFalse);
      expect(ProviderDocuments.workingCopyOf(uri), isNull);
    });

    test('a name a path cannot hold is made one', () async {
      final uri = await projectDocument('a/b:c.anicel');
      final source = await FolderPicker.materializeOpenedFile(
        uri,
        within: null,
        isCancelled: () => false,
      );
      expect(source.path, endsWith('/a_b_c.anicel'));
    });
  });

  group('saving', () {
    test('🎯a save lands in the working copy AND the document holds it, '
        'byte for byte', () async {
      final uri = await projectDocument('Cut.anicel');
      final source = await FolderPicker.materializeOpenedFile(
        uri,
        within: null,
        isCancelled: () => false,
      );
      final session = await openedSession(source.path);
      addTearDown(session.dispose);
      final before = await cutsIn(provider.files[uri]!);
      session.cutVerbs.createCut();
      final progress = <double>[];

      await session.projectDoor.saveProjectToFile(
        source.path,
        asked: SaveAsked.byAPerson,
        onProgress: progress.add,
      );

      expect(await cutsIn(source.path), before + 1);
      expect(
        await cutsIn(provider.files[uri]!),
        before + 1,
        reason: 'the DOCUMENT holds the save — the copy is only the road',
      );
      expect(
        File(provider.files[uri]!).readAsBytesSync(),
        File(source.path).readAsBytesSync(),
      );
      expect(session.projectFile.hasUnsavedChanges, isFalse);
      expect(progress.last, 1);
    });

    test('🗣️F-494: the hand-back names itself once the write is done — the '
        'window says the file is going back to its document', () async {
      final uri = await projectDocument('Back.anicel');
      final source = await FolderPicker.materializeOpenedFile(
        uri,
        within: null,
        isCancelled: () => false,
      );
      final session = await openedSession(source.path);
      addTearDown(session.dispose);
      session.cutVerbs.createCut();
      final told = <Object>[];

      await session.projectDoor.saveProjectToFile(
        source.path,
        asked: SaveAsked.byAPerson,
        onProgress: told.add,
        onStretch: told.add,
      );

      final stretches = told.whereType<SaveStretch>();
      expect(stretches, isNotEmpty);
      expect(stretches.last, SaveStretch.handingBack);
      expect(
        stretches.where((stretch) => stretch == SaveStretch.handingBack),
        hasLength(1),
      );
      final handingBack = told.indexOf(SaveStretch.handingBack);
      expect(
        told.take(handingBack).whereType<double>(),
        everyElement(lessThanOrEqualTo(0.5)),
        reason: 'the write is the first half of the bar: $told',
      );
      expectOneBar(told.whereType<double>().toList(), [0.5, 1]);
    });

    test('🚨a hand-back the provider refuses leaves the session UNSAVED, '
        'the work in the working copy, and offers it for backup — the next '
        'save that lands takes the offer back', () async {
      final uri = await projectDocument('Cut.anicel');
      final source = await FolderPicker.materializeOpenedFile(
        uri,
        within: null,
        isCancelled: () => false,
      );
      final session = await openedSession(source.path);
      addTearDown(session.dispose);
      final before = await cutsIn(provider.files[uri]!);
      session.cutVerbs.createCut();
      provider.refuseWrites = true;

      await expectLater(
        session.projectDoor.saveProjectToFile(
          source.path,
          asked: SaveAsked.byAPerson,
        ),
        throwsA(
          isA<SaveFailure>()
              .having((f) => f.cause, 'cause', SaveFailureCause.replaceRefused)
              .having((f) => f.failedCopy, 'failedCopy', source.path),
        ),
      );
      expect(
        session.projectFile.hasUnsavedChanges,
        isTrue,
        reason: 'the document does not hold these edits — the close asks',
      );
      expect(await cutsIn(provider.files[uri]!), before);
      expect(await cutsIn(source.path), before + 1);
      expect(
        session.failedSaveCopies.entries.map((entry) => entry.copyPath),
        [source.path],
      );

      provider
        ..refuseWrites = false
        ..calls.clear();
      await session.projectDoor.saveProjectToFile(
        source.path,
        asked: SaveAsked.byTheClock,
      );

      expect(
        handBacks(),
        ['writeDocument'],
        reason: 'a hand-back that did not land may have left the document '
            'half-poured — only the whole file is sure to make it the copy',
      );
      expect(await cutsIn(provider.files[uri]!), before + 1);
      expect(session.projectFile.hasUnsavedChanges, isFalse);
      expect(session.failedSaveCopies.entries, isEmpty);
      expect(
        File(source.path).existsSync(),
        isTrue,
        reason: '⛔never retired like a failed copy — the session reads it',
      );
    });

    test('while the saves go to a failed copy, the clock hands NOTHING back '
        '— the document is never given a file the save did not write',
        () async {
      final uri = await projectDocument('Cut.anicel');
      final source = await FolderPicker.materializeOpenedFile(
        uri,
        within: null,
        isCancelled: () => false,
      );
      final session = await openedSession(source.path);
      addTearDown(session.dispose);
      final failed = '${spelled(temp.path)}/failed/Cut.anicel';
      Directory('${spelled(temp.path)}/failed').createSync();
      session.projectFile.keptInFailedCopy(failed, asOf: -1);
      session.cutVerbs.createCut();
      provider.calls.clear();

      await session.projectDoor.saveProjectToFile(
        source.path,
        asked: SaveAsked.byTheClock,
      );

      expect(File(failed).existsSync(), isTrue, reason: 'the clock kept it');
      expect(handBacks(), isEmpty);
    });

    test('a file that is no document\'s working copy hands nothing back',
        () async {
      final path = '${spelled(temp.path)}/local.anicel';
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);

      await session.projectDoor.saveProjectToFile(
        path,
        asked: SaveAsked.byAPerson,
      );

      expect(handBacks(), isEmpty);
    });
  });

  /// 🗣️PICK-7 (유저 2026-09-27, android-cloud-project-open-Q1): 「통째로
  /// 다시쓸수밖에 없는건가? 증분저장못하고」.
  group('handing back only what the save wrote', () {
    test('🎯every save hands back ONLY the spans it wrote — the document '
        'reads as the copy byte for byte after each, as it grows and as it '
        'shrinks, and the whole file never goes', () async {
      final uri = await projectDocument('Cut.anicel', inked: true);
      final (copy, session) = await opened(uri);
      provider.calls.clear();

      for (final edit in [
        session.cutVerbs.createCut,
        session.cutVerbs.createCut,
        session.cutVerbs.deleteActiveCut,
      ]) {
        edit();
        await save(session, copy);
        expect(
          File(provider.files[uri]!).readAsBytesSync(),
          File(copy).readAsBytesSync(),
        );
        expect(
          provider.spanned.last,
          lessThan(File(copy).lengthSync() / 2),
          reason: 'the drawing no save touched stays where the document '
              'already has it',
        );
      }

      expect(handBacks(), List.filled(3, 'writeDocumentSpans'));
    });

    test('🎯a project Saved As into a document is in step with it — its next '
        'save hands back only what it wrote', () async {
      final uri = await projectDocument('Cut.anicel');
      final staged = '${spelled(temp.path)}/stage/Cut.anicel';
      Directory('${spelled(temp.path)}/stage').createSync();
      File(provider.files[uri]!).copySync(staged);
      final copy = ProviderDocuments.adoptAsWorkingCopy(
        ProviderDocument(uri: uri, name: 'Cut.anicel'),
        staged,
      );
      final session = await openedSession(copy);
      addTearDown(session.dispose);
      provider.calls.clear();

      session.cutVerbs.createCut();
      await save(session, copy);

      expect(handBacks(), ['writeDocumentSpans']);
      expect(
        File(provider.files[uri]!).readAsBytesSync(),
        File(copy).readAsBytesSync(),
      );
    });

    test('a provider that will not write a document in place takes the '
        'whole file, as every save did before', () async {
      final uri = await projectDocument('Cut.anicel');
      final (copy, session) = await opened(uri);
      provider
        ..refuseSpans = true
        ..calls.clear();

      session.cutVerbs.createCut();
      await save(session, copy);

      expect(handBacks(), ['writeDocumentSpans', 'writeDocument']);
      expect(
        File(provider.files[uri]!).readAsBytesSync(),
        File(copy).readAsBytesSync(),
      );
    });

    test('🚨a document written elsewhere since it came in takes the whole '
        'file — spans are never laid over bytes the copy did not have',
        () async {
      final uri = await projectDocument('Cut.anicel');
      final (copy, session) = await opened(uri);
      final document = File(provider.files[uri]!);
      final elsewhere = document.readAsBytesSync();
      elsewhere.last ^= 0xFF;
      document.writeAsBytesSync(elsewhere);
      provider.calls.clear();

      session.cutVerbs.createCut();
      await save(session, copy);

      expect(handBacks(), ['writeDocumentSpans', 'writeDocument']);
      expect(document.readAsBytesSync(), File(copy).readAsBytesSync());
    });

    test('spans that went in only part-way are made whole — the document '
        'never stands half-written', () async {
      final uri = await projectDocument('Cut.anicel');
      final (copy, session) = await opened(uri);
      provider
        ..tearSpans = true
        ..calls.clear();

      session.cutVerbs.createCut();
      await save(session, copy);

      expect(handBacks(), ['writeDocumentSpans', 'writeDocument']);
      expect(
        File(provider.files[uri]!).readAsBytesSync(),
        File(copy).readAsBytesSync(),
      );
    });
  });

  group('Save As into a document', () {
    test('🎯what the picker poured in becomes the working copy — MOVED, '
        'never copied', () {
      final staged = '${spelled(temp.path)}/stage/Cut.anicel';
      File(staged)
        ..createSync(recursive: true)
        ..writeAsStringSync('the project');
      const document = ProviderDocument(
        uri: 'content://drive/doc/new',
        name: 'Cut.anicel',
      );

      final copy = ProviderDocuments.adoptAsWorkingCopy(document, staged);

      expect(File(staged).existsSync(), isFalse);
      expect(File(copy).readAsStringSync(), 'the project');
      expect(copy, endsWith('/Cut.anicel'));
      expect(ProviderDocuments.documentBehind(copy), document);
    });
  });

  group('recents', () {
    late RecentProjects kept;

    setUp(() => kept = AppRecent.projects.value);
    tearDown(() => AppRecent.projects.value = kept);

    test('🎯a working copy is remembered as its DOCUMENT — by URI, under '
        'its own name — because the copy goes with the run', () async {
      final uri = await projectDocument('Cut.anicel');
      final source = await FolderPicker.materializeOpenedFile(
        uri,
        within: null,
        isCancelled: () => false,
      );
      final store = RecentProjectsStore(
        filePath: '${spelled(temp.path)}/recent.json',
      );

      recordRecentProject(RecentProject(path: source.path), store: store);

      final row = AppRecent.projects.value.entries.first;
      expect(row.path, uri);
      expect(row.name, 'Cut.anicel');
      final reloaded = store.load().entries.first;
      expect(reloaded.path, uri);
      expect(reloaded.name, 'Cut.anicel', reason: 'the name survives a launch');
    });

    test('a file is remembered as itself', () {
      final store = RecentProjectsStore(
        filePath: '${spelled(temp.path)}/recent.json',
      );
      recordRecentProject(
        RecentProject(path: '/storage/emulated/0/Documents/Cut.anicel'),
        store: store,
      );
      final row = AppRecent.projects.value.entries.first;
      expect(row.path, '/storage/emulated/0/Documents/Cut.anicel');
      expect(row.displayName, isNull);
      expect(row.name, 'Cut.anicel');
    });
  });
}

/// Documents behind URIs, copied in and out the way the native side does
/// (`MainActivity.copyDocument` / `writeDocument` / `writeDocumentSpans`).
class _FakeProvider {
  _FakeProvider(this.root);

  final Directory root;

  /// The file behind each URI.
  final Map<String, String> files = {};

  /// Every method asked of it, in order.
  final List<String> calls = [];

  /// Bytes moved so far, by local path.
  final Map<String, int> moved = {};

  /// The size the provider says of each URI it is asked about; none for
  /// the rest.
  final Map<String, int> sizes = {};

  /// Holds the provider's answer about a document while it is open.
  Completer<void>? holdSize;

  final Set<String> cancelled = {};

  bool refuseWrites = false;

  /// Will not open a document to be written in place.
  bool refuseSpans = false;

  /// Writes the first span half-way and stops.
  bool tearSpans = false;

  /// How many bytes each `writeDocumentSpans` that went in wrote.
  final List<int> spanned = [];

  /// Holds a copy mid-way while it is open.
  Completer<void>? holdCopy;

  String add(List<int> bytes) {
    final index = files.length;
    final uri = 'content://drive/doc/$index';
    final file = File('${root.path}/document-$index')..writeAsBytesSync(bytes);
    files[uri] = file.path;
    return uri;
  }

  Future<Map<Object?, Object?>?> call(
    String method,
    Map<String, Object?> arguments,
  ) async {
    calls.add(method);
    switch (method) {
      case 'copyDocument':
        final destination = arguments['destinationPath']! as String;
        final source = files[arguments['uri']];
        if (source == null) {
          return {'status': 'unavailable', 'error': 'no such document'};
        }
        moved[destination] = 1;
        await holdCopy?.future;
        if (cancelled.contains(destination)) {
          return {'status': 'cancelled'};
        }
        File(source).copySync(destination);
        return {
          'status': 'granted',
          'items': [
            {'path': destination},
          ],
        };
      case 'cancelDocumentCopy':
        cancelled.add(arguments['destinationPath']! as String);
        return null;
      case 'writeDocument':
        if (refuseWrites) {
          return {'status': 'unavailable', 'error': 'offline'};
        }
        final uri = arguments['uri']! as String;
        File(arguments['sourcePath']! as String).copySync(files[uri]!);
        return {
          'status': 'granted',
          'items': [
            {'uri': uri},
          ],
        };
      case 'writeDocumentSpans':
        if (refuseWrites || refuseSpans) {
          return {'status': 'unavailable', 'error': 'rw'};
        }
        return _splice(
          File(files[arguments['uri']]!),
          File(arguments['sourcePath']! as String).readAsBytesSync(),
          arguments,
        );
      case 'describeDocument':
        await holdSize?.future;
        final uri = arguments['uri']! as String;
        return {'uri': uri, 'size': sizes[uri]};
      case 'documentTransferred':
        return {'value': moved[arguments['path']] ?? 0};
    }
    return null;
  }

  /// `MainActivity.spliceIntoDocument`: nothing written unless [document]
  /// is the length and ends in the bytes it is said to; then each span of
  /// [source] over it where it stands, and the length cut — a regular
  /// file's, so what it grows by reads as zeros until written.
  Map<String, Object?> _splice(
    File document,
    Uint8List source,
    Map<String, Object?> arguments,
  ) {
    final standing = document.readAsBytesSync();
    final tail = arguments['expectedTail']! as Uint8List;
    if (standing.length != arguments['expectedLength'] ||
        tail.length > standing.length ||
        !_same(standing.sublist(standing.length - tail.length), tail)) {
      return {'status': 'unavailable', 'error': 'changed'};
    }
    final length = arguments['length']! as int;
    final spans = arguments['spans']! as List<int>;
    final next = Uint8List(length)
      ..setRange(
        0,
        standing.length < length ? standing.length : length,
        standing,
      );
    var wrote = 0;
    for (var at = 0; at < spans.length; at += 2) {
      final (start, end) = (spans[at], spans[at + 1]);
      if (tearSpans) {
        next.setRange(start, start + (end - start) ~/ 2, source, start);
        document.writeAsBytesSync(next);
        return {'status': 'torn', 'error': 'gone mid-way'};
      }
      next.setRange(start, end, source, start);
      wrote += end - start;
    }
    document.writeAsBytesSync(next);
    spanned.add(wrote);
    return {'status': 'granted'};
  }

  static bool _same(List<int> a, List<int> b) {
    for (var at = 0; at < a.length; at += 1) {
      if (a[at] != b[at]) {
        return false;
      }
    }
    return a.length == b.length;
  }
}
