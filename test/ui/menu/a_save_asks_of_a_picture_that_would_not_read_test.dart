import 'dart:async';
import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/native/lost_screen.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/session/project_file_door.dart'
    show StagedArchive;
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_picture_kept_nowhere.dart';
import '../../helpers/poll_until.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️a-cel-pasted-into-another-project-loses-its-picture-once-its-source-
/// closes-Q1 a (유저 2026-12-23): 「창으로 묻는다(내보내기와 같은 창)」 — 「저장이
/// 그 셀에서 멈추면 어느 그림인지 이름을 대고 「다시 읽기 · 뺀 채로 저장 ·
/// 취소」를 묻습니다」.
///
/// Through a Save As whose picker places what the app wrote — the end whose
/// writer a test can hand (`ProjectArchiveWriter`); every save a person
/// makes asks through the same door (`savedPastUnreadPictures`).
void main() {
  const window = ValueKey<String>('unread-cel-window');
  const told = ValueKey<String>('save-cels-lost-notice');
  final strings = AppText.strings;

  late EditorSessionManager session;
  late BrushFrameKey one;
  late BrushFrameKey other;
  late Directory folder;
  late int picked;

  /// The drawing [name] as the window that asks and the notice that tells
  /// both name it.
  String placed(String name) {
    final cut = session.requireActiveCut;
    return '${cut.name} · ${cut.layers.first.name} · $name';
  }

  /// Each write: whether it was made to go without what would not read.
  late List<bool> written;

  /// What would not read, as the writer meets it.
  late List<BrushFrameKey> unread;

  setUp(() {
    var project = createDefaultProject();
    final track = project.tracks.first;
    final cut = track.cuts.first;
    final row = cut.layers.first.copyWith(
      frames: [
        Frame(id: const FrameId('one'), duration: 1, name: '7'),
        Frame(id: const FrameId('other'), duration: 1, name: '8'),
      ],
    );
    project = project.copyWith(
      tracks: [
        track.copyWith(
          cuts: [
            cut.copyWith(layers: [row, ...cut.layers.skip(1)]),
          ],
        ),
      ],
    );
    session = EditorSessionManager(initialProject: project);
    BrushFrameKey key(String frame) => session.brushFrameKeyForCut(
      session.requireActiveCut,
      row.id,
      PictureId.first(FrameId(frame)),
    );
    one = key('one');
    other = key('other');
    // In hand and whole, so 다시 읽기 reads it.
    session.renderCaches.brushFrameStore.storeBakedSurface(
      one,
      aCelFilled(session.requireActiveCut.canvasSize, const [9, 0, 0, 255]),
    );
    folder = Directory.systemTemp.createTempSync('qa_save_asks_');
    picked = 0;
    written = [];
    unread = [one];
    FolderPicker.debugOperatingSystem = 'ios';
    FolderPicker.debugFileExporter =
        ({required String sourcePath, String? suggestedName}) async {
          picked += 1;
          return FolderGrant.granted(
            path: '${folder.path}/scene.anicel',
            kind: GrantKind.file,
          );
        };
  });

  tearDown(() {
    FolderPicker.debugOperatingSystem = null;
    FolderPicker.debugFileExporter = null;
    LostScreen.debugForget();
    session.dispose();
    deleteTempQuietly(folder);
  });

  Future<StagedArchive> write(
    String path,
    void Function(double) report,
    Object say,
    CelLeftOut? onLeftOut,
  ) async {
    written.add(onLeftOut != null);
    for (final cel in unread) {
      final miss = CelUnreadableNow(
        cel,
        why: CelReadMiss.busy,
        keptIn: CelKeptIn.runsRoom,
      );
      if (onLeftOut == null) {
        throw miss;
      }
      onLeftOut(miss);
    }
    File(path).writeAsBytesSync(const [7, 7, 7, 7]);
    report(1);
    return (
      mediaInFile: const <String>{},
      fontsInFile: const <String>{},
      cleanAsOf: session.projectFile.editCount - (unread.isEmpty ? 0 : 1),
    );
  }

  Future<void> until(WidgetTester tester, bool Function() ready) async {
    for (var frame = 0; frame < 400 && !ready(); frame += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(ready(), isTrue, reason: 'it came');
  }

  bool up(Key key) => find.byKey(key).evaluate().isNotEmpty;

  Future<void> saveAs(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => promptSaveProjectAs(
                context,
                session,
                writeArchive: write,
              ),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
  }

  Future<void> press(WidgetTester tester, String way) async {
    await tester.tap(find.byKey(ValueKey<String>(way)));
    await tester.pump();
  }

  testWidgets('🚨the save stops and asks of the picture by its name, with '
      'the three ways', (tester) async {
    await saveAs(tester);
    await until(tester, () => up(window));

    // ↩️Its row and frame alone, no cut: the notice called it another name.
    expect(find.text(placed('7')), findsOneWidget);
    expect(find.text(strings.unreadCelRoomBusy), findsOneWidget);
    for (final way in [
      strings.commonCancel,
      strings.unreadCelSaveWithout,
      strings.unreadCelReadAgain,
    ]) {
      expect(find.text(way), findsOneWidget);
    }
    expect(up(const ValueKey<String>('save-progress-dialog')), isFalse);
    expect(picked, 0, reason: 'nothing to place yet');
    await press(tester, 'unread-cel-cancel');
    await tester.pumpAndSettle();
  });

  testWidgets('🚨취소: nothing is placed, nothing more is said, and the '
      'project is as it was', (tester) async {
    await saveAs(tester);
    await until(tester, () => up(window));
    await press(tester, 'unread-cel-cancel');
    await tester.pumpAndSettle();

    expect(up(window), isFalse);
    // ⛔Mutation: the miss told as a file error → a second window after the
    // person said no.
    expect(find.byType(Dialog), findsNothing);
    expect(picked, 0);
    expect(written, [false]);
    expect(session.projectFile.path, isNull);
  });

  testWidgets('🚨뺀 채로 저장: the rest is saved in one more run, the next that '
      'would not read goes unasked, and both are told by name', (tester) async {
    unread = [one, other];
    await saveAs(tester);
    await until(tester, () => up(window));
    await press(tester, 'unread-cel-leave-out');
    await until(tester, () => up(told));

    expect(up(window), isFalse, reason: 'asked once');
    // ⛔Mutation: handed the cels to leave out → a run for each of them.
    expect(written, [false, true]);
    expect(picked, 1);
    expect(session.projectFile.path, '${folder.path}/scene.anicel');
    expect(session.projectFile.hasUnsavedChanges, isTrue);
    expect(
      find.text(strings.saveCelsUnreadTemplate.replaceAll('{count}', '2')),
      findsOneWidget,
    );
    await press(tester, 'app-notice-details-toggle');
    for (final name in ['7', '8']) {
      expect(find.text(placed(name)), findsOneWidget);
    }
    await tester.pumpAndSettle();
  });

  testWidgets('one that reads by the time it is left out is in the file, and '
      'not told', (tester) async {
    await saveAs(tester);
    await until(tester, () => up(window));
    unread = [];
    await press(tester, 'unread-cel-leave-out');
    await until(tester, () => picked == 1);
    await tester.pumpAndSettle();

    expect(written, [false, true]);
    // ⛔Mutation: told as pressed → a picture said unsaved that the file has.
    expect(up(told), isFalse);
    expect(session.projectFile.hasUnsavedChanges, isFalse);
  });

  testWidgets('🚨다시 읽기: read, the save goes on with it, and nothing is '
      'told', (tester) async {
    await saveAs(tester);
    await until(tester, () => up(window));
    unread = [];
    await press(tester, 'unread-cel-read-again');
    await until(tester, () => picked == 1);
    await tester.pumpAndSettle();

    expect(written, [false, false]);
    expect(up(told), isFalse);
    expect(session.projectFile.path, '${folder.path}/scene.anicel');
  });

  testWidgets('🚨실패본 백업 asks of it the same way, and the backup is made '
      'without it and says so', (tester) async {
    session.renderCaches.brushFrameStore
      ..storeBakedSurface(
        one,
        aPictureKeptNowhere(
          aCelOfManyColours(session.requireActiveCut.canvasSize, 9),
        ),
      )
      ..storeBakedSurface(
        other,
        aCelOfManyColours(session.requireActiveCut.canvasSize, 5),
      );
    final at = folder.path.replaceAll('\\', '/');
    final copy = '$at/room/scene.anicel';
    File(copy)
      ..createSync(recursive: true)
      ..writeAsStringSync('the work');
    session.failedSaveCopies.record(copy, '$at/work/scene.anicel');
    session.projectFile
      ..keptInFailedCopy(copy, asOf: session.projectFile.editCount)
      ..markDirty();
    final backup = '$at/backup.anicel';
    FolderPicker.debugFileExporter =
        ({required String sourcePath, String? suggestedName}) async {
          File(sourcePath).copySync(backup);
          return FolderGrant.granted(path: backup, kind: GrantKind.file);
        };
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (built) {
            context = built;
            return const SizedBox();
          },
        ),
      ),
    );

    // The copy is brought up to date in an isolate, which needs real time.
    await tester.runAsync(() async {
      Future<void> comes(Key key) async => expect(
        await pollUntil(() async {
          await tester.pump(const Duration(milliseconds: 16));
          return up(key);
        }, beat: const Duration(milliseconds: 5)),
        isTrue,
        reason: '$key came',
      );
      unawaited(backUpFailedCopy(context, session, copy: copy));
      // ⛔Mutation: brought up to date with nobody asked → the backup throws
      // while one picture would not read, and no file is made.
      await comes(window);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(
        find.byKey(const ValueKey<String>('unread-cel-leave-out')),
      );
      await comes(told);
    });

    expect(
      find.text(strings.saveCelsUnreadTemplate.replaceAll('{count}', '1')),
      findsOneWidget,
    );
    final cels = (await tester.runAsync(
      () => const AnicelFileService().open(filePath: backup),
    ))!.cels;
    expect(cels.keys, contains(other));
    expect(cels.keys, isNot(contains(one)));
    expect(session.projectFile.failedCopyIsCurrent, isFalse);
    await tester.pumpAndSettle();
  });

  group('once the screen went', () {
    late List<List<Object?>> asked;
    late List<int> answers;

    setUp(() {
      asked = [];
      answers = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(LostScreen.channel, (call) async {
            asked.add(call.arguments as List<Object?>);
            return answers.isEmpty ? -1 : answers.removeAt(0);
          });
      LostScreen.debugGo();
    });

    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(LostScreen.channel, null),
    );

    /// The save, with no window of Flutter's to wait for.
    Future<({int saved, Set<BrushFrameKey> leftOut})?> save(
      WidgetTester tester,
    ) async {
      late BuildContext context;
      await tester.pumpWidget(
        Builder(
          builder: (built) {
            context = built;
            return const SizedBox();
          },
        ),
      );
      return savedPastUnreadPictures(context, session, (onLeftOut) async {
        await write('${folder.path}/staged', (_) {}, '', onLeftOut);
        return written.length;
      });
    }

    testWidgets('🚨Windows asks it — a window Flutter draws would be seen by '
        'nobody, and the save would wait on it for ever', (tester) async {
      answers = [1];
      final saved = await save(tester);

      expect(asked, hasLength(1));
      final [title, message, ...buttons] = asked.single;
      expect(title, strings.unreadCelTitle);
      expect(message, contains(strings.unreadCelRoomBusy));
      expect(message, contains(placed('7')));
      expect(buttons, [
        strings.commonCancel,
        strings.unreadCelSaveWithout,
        strings.unreadCelReadAgain,
      ]);
      expect(saved?.leftOut, {one});
    });

    testWidgets('closed with no button, nothing is saved', (tester) async {
      expect(await save(tester), isNull);
      expect(asked, hasLength(1));
      expect(written, hasLength(1));
    });

    testWidgets('a read again that read nothing asks again, and says '
        'so', (tester) async {
      // Its bytes are kept nowhere any more: no read of it reads.
      unread = [other];
      session.renderCaches.brushFrameStore.storeBakedSurface(
        other,
        aPictureKeptNowhere(
          aCelOfManyColours(session.requireActiveCut.canvasSize, 9),
        ),
      );
      answers = [2, 0];

      expect(await save(tester), isNull);
      expect(asked, hasLength(2));
      expect(asked.last.first, strings.unreadCelStillUnread);
    });
  });
}
