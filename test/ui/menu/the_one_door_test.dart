import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/home_folded.dart';
import 'package:anicel/src/native/app_file.dart';
import 'package:anicel/src/services/persistence/file_type_groups.dart'
    show openableExtensions;
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/dialogs/app_confirm_dialog.dart';
import 'package:anicel/src/ui/menu/opened_files_door.dart';
import 'package:anicel/src/ui/menu/project_open_door.dart' show ProjectPick;
import 'package:anicel/src/ui/text/app_strings.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/temp_dir.dart';

/// F-282 (유저 2026-10-09): 「열기랑 임포트랑 되도록 하나로」 — every door
/// hands what it holds to ONE door, and one judgement says where each goes:
/// a project to a tab, media to the import window — a folder's files each
/// where it goes (H93) — a brush to
/// the library, a font to this device's fonts, a program's shortcut files
/// into a preset (I-107) — and what nothing opens is named. ↩️A drop let
/// anything into the window, and the window registered what it could not
/// name as a picture.
void main() {
  late Directory folder;

  setUp(() => folder = Directory.systemTemp.createTempSync('qa_one_door_'));
  tearDown(() => deleteTempQuietly(folder));

  /// [path] as a pick spells it — and so a drop ([handedFile]).
  String spelled(String path) => path.replaceAll(r'\', '/');

  /// A file named [name] holding [bytes], handed over as a drop hands it.
  FolderGrant fileNamed(String name, [List<int> bytes = const [1, 2, 3]]) {
    final file = File('${folder.path}/$name')..writeAsBytesSync(bytes);
    return handedFile(file.path);
  }

  /// What the door did, in the order it did it.
  final done = <String>[];
  late List<FolderGrant> windowGot;
  late Map<String, String> windowTexts;

  /// Whether the import window came straight after the wait window: its last
  /// frame is what is on the screen yet.
  late bool windowAfterAWait;
  late bool windowToPool;
  late List<ProjectPick> projectsGot;
  late Map<String, Uint8List> brushesGot;
  late List<Uint8List> fontsGot;
  late Map<String, Uint8List> shortcutsGot;
  late Map<String, Uint8List> presetsGot;
  late Map<String, Uint8List> fxPluginsGot;

  /// Whether the import window stood as each library was brought into.
  late List<bool> broughtBehindTheWindow;
  void bringing() => broughtBehindTheWindow.add(
    find
        .byKey(const ValueKey<String>('import-progress-dialog'))
        .evaluate()
        .isNotEmpty,
  );

  OpenedFilesDoor door() {
    broughtBehindTheWindow = [];
    windowGot = [];
    windowTexts = {};
    windowToPool = false;
    projectsGot = [];
    brushesGot = {};
    fontsGot = [];
    shortcutsGot = {};
    presetsGot = {};
    fxPluginsGot = {};
    return OpenedFilesDoor(
      openProjects: (picks) async {
        done.add('projects');
        projectsGot = picks;
      },
      importWindow:
          (
            picked, {
            required folders,
            required ownRowTexts,
            required toPool,
          }) async {
            done.add('window');
            windowGot = picked;
            windowTexts = ownRowTexts;
            windowAfterAWait = find
                .byKey(const ValueKey<String>('import-progress-dialog'))
                .evaluate()
                .isNotEmpty;
            windowToPool = toPool;
          },
      bringBrushes: (name, bytes) async {
        done.add('brushes');
        bringing();
        brushesGot[name] = bytes;
        return 'brushes from $name';
      },
      bringFont: (bytes) async {
        done.add('font');
        bringing();
        fontsGot.add(bytes);
        return 'a font';
      },
      bringShortcuts: (files) async {
        done.add('shortcuts');
        bringing();
        shortcutsGot = {for (final (:name, :bytes) in files) name: bytes};
        return ['keys from ${[for (final file in files) file.name]}'];
      },
      bringPresets: (name, bytes) async {
        done.add('presets');
        bringing();
        presetsGot[name] = bytes;
        return 'presets from $name';
      },
      bringFxPlugins: (name, bytes) async {
        done.add('fx plugins');
        bringing();
        fxPluginsGot[name] = bytes;
        return 'a plugin from $name';
      },
    );
  }

  /// Whether the door the last press opened has done with it.
  var finished = false;

  /// [handed] through the door from inside a real Navigator, which its
  /// notices need.
  Future<void> press(
    WidgetTester tester,
    FutureOr<List<FolderGrant>> handed, {
    bool toPool = false,
  }) async {
    done.clear();
    final theDoor = door();
    finished = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                await theDoor.open(context, handed, toPool: toPool);
                finished = true;
              },
              child: const Text('go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
  }

  /// [press], and frames until the door is done — closing each notice as it
  /// comes. A frame at a time: the wait window the libraries are brought
  /// behind turns for as long as it stands, and never settles.
  Future<void> knock(
    WidgetTester tester,
    List<FolderGrant> handed, {
    bool toPool = false,
    void Function()? onNotice,
  }) async {
    await press(tester, handed, toPool: toPool);
    await settleAsync(
      tester,
      () => finished,
      everyFrame: () async {
        await tester.pump();
        final close = find.byKey(const ValueKey<String>('app-notice-close'));
        if (close.evaluate().isNotEmpty) {
          onNotice?.call();
          done.add('notice');
          await tester.tap(close);
          await tester.pump();
        }
      },
    );
    expect(finished, isTrue, reason: 'the door finished');
  }

  testWidgets('each kind goes where it goes — the libraries first, then '
      'the import window, and the projects once it has closed', (
    tester,
  ) async {
    final project = fileNamed('Cut 12.anicel');
    final picture = fileNamed('A1.png');
    final brush = fileNamed('Pack.abr', [7, 7]);
    final font = fileNamed('Face.otf', [9]);
    final keys = fileNamed('default.khc', [4]);
    // I-142: our own settings files — a palette into the palettes, a
    // preset where every shortcut file goes.
    final palette = fileNamed('Skin.anipalette', [6]);
    final preset = fileNamed('Mine.anishortcut', [8]);
    // I-132: an fx plugin into this device's plugins.
    final plugin = fileNamed('Invert.anifx', [3]);
    // 🗣️I-142-Q6: every setting's file comes in as the import window's
    // rows.
    final settings = fileNamed('Anicel 설정.anisettings', [5]);
    // I-197: a company paper into this device's papers.
    final paper = fileNamed('OO 스튜디오.anisheet', [2]);
    // I-224: an fx preset into this device's presets.
    final fxPreset = fileNamed('線画抜き (エフェクト).anipreset', [8]);

    await knock(tester, [
      paper,
      fxPreset,
      project,
      keys,
      settings,
      palette,
      picture,
      brush,
      font,
      preset,
      plugin,
    ]);

    expect(done, [
      'brushes',
      'font',
      'presets',
      'presets',
      'presets',
      'presets',
      'fx plugins',
      'shortcuts',
      'notice',
      'window',
      'projects',
    ]);
    expect(presetsGot, {
      'OO 스튜디오.anisheet': [2],
      '線画抜き (エフェクト).anipreset': [8],
      'Skin.anipalette': [6],
      'Mine.anishortcut': [8],
    });
    expect(fxPluginsGot, {
      'Invert.anifx': [3],
    });
    expect([for (final grant in windowGot) grant.path], [
      picture.path,
      settings.path,
    ]);
    expect([for (final pick in projectsGot) pick.path], [project.path]);
    expect(brushesGot.keys, ['Pack.abr']);
    expect(brushesGot['Pack.abr'], [7, 7]);
    expect(fontsGot.single, [9]);
    expect(shortcutsGot, {
      'default.khc': [4],
    });
  });

  // 🗣️H82 (유저 2026-11-24): 「갤탭에서 tvp브러시 임포트해봣는데 진행창이
  // 안뜨고 갑자기 가져왔다고만 뜸. 다른거도 확인해서 뭐든 임포트면 통일해서
  // 뜨게」.
  testWidgets('🚨every library is brought into behind the one wait window — '
      'the import window\'s — and it is down before what they said is said', (
    tester,
  ) async {
    var windowAtNotice = true;
    await knock(
      tester,
      [
        fileNamed('Pack.tvpx', [7]),
        fileNamed('Face.otf', [9]),
        fileNamed('Skin.anipalette', [6]),
        fileNamed('Invert.anifx', [3]),
        fileNamed('OO 스튜디오.anisheet', [2]),
        fileNamed('線画抜き (エフェクト).anipreset', [8]),
        fileNamed('default.khc', [4]),
      ],
      onNotice: () => windowAtNotice = find
          .byKey(const ValueKey<String>('import-progress-dialog'))
          .evaluate()
          .isNotEmpty,
    );

    expect(done.take(7), [
      'brushes',
      'font',
      'presets',
      'presets',
      'presets',
      'fx plugins',
      'shortcuts',
    ], reason: '⛔premise: each was brought');
    expect(broughtBehindTheWindow, List.filled(7, true));
    expect(windowAtNotice, isFalse);
  });

  // The window listed them as it was built, each read there: one a cloud
  // drive had yet to bring down stood the app still till it was here (card
  // sound-export-trim-and-sheets-use-the-disk-on-the-screens-thread).
  testWidgets('🚨what the import window\'s rows of their own hold is read '
      'before it opens, behind the one wait window', (tester) async {
    final sheet = fileNamed('c012.tdts', utf8.encode('a sheet'));
    final settings = fileNamed('Mine.anisettings', utf8.encode('settings'));
    var waitWindows = 0;
    AppFile.debugWaitsHere = (_) => waitWindows += find
        .byKey(const ValueKey<String>('import-progress-dialog'))
        .evaluate()
        .length;
    addTearDown(() => AppFile.debugWaitsHere = null);

    await knock(tester, [sheet, fileNamed('A1.png'), settings]);

    expect(windowTexts, {sheet.path: 'a sheet', settings.path: 'settings'});
    expect(waitWindows, greaterThan(0), reason: 'read behind it');
    expect(windowAfterAWait, isTrue, reason: 'and no bare frame between');
  });

  testWidgets('pictures alone wait behind no window', (tester) async {
    await knock(tester, [fileNamed('A1.png')]);

    expect(done, ['window']);
    expect(windowTexts, isEmpty);
    expect(windowAfterAWait, isFalse);
  });

  testWidgets('a program\'s shortcut files are handed over together, once '
      '— one program\'s make one preset — and one that cannot be read is '
      'named', (tester) async {
    final menus = fileNamed('default.khc', [4]);
    final tools = fileNamed('EditImageTool.todb', [5]);
    final gone = fileNamed('config.ini');
    File(gone.path!).deleteSync();
    String? message;

    await knock(
      tester,
      [menus, gone, tools],
      onNotice: () => message = tester
          .widget<AppConfirmDialog>(find.byType(AppConfirmDialog))
          .message,
    );

    expect(done.where((step) => step == 'shortcuts'), hasLength(1));
    expect(shortcutsGot, {
      'default.khc': [4],
      'EditImageTool.todb': [5],
    });
    expect(
      message,
      '${AppText.strings.imUnreadable('config.ini')}\n'
      'keys from [default.khc, EditImageTool.todb]',
    );
  });

  testWidgets('what the libraries said is said once, together', (
    tester,
  ) async {
    String? message;
    await knock(
      tester,
      [fileNamed('Pack.abr'), fileNamed('config.ini'), fileNamed('Face.ttf')],
      onNotice: () => message = tester
          .widget<AppConfirmDialog>(find.byType(AppConfirmDialog))
          .message,
    );

    expect(message, 'brushes from Pack.abr\na font\nkeys from [config.ini]');
    expect(done.where((step) => step == 'notice'), hasLength(1));
  });

  testWidgets('🎯a file nothing opens is named — and goes nowhere, the '
      'import window least of all', (tester) async {
    // The temp is the home here, so a fold would change the path named on
    // every machine — not only where the temp stands under the user's home.
    debugHomesInstead = [folder.path];
    addTearDown(() => debugHomesInstead = null);
    List<String>? named;
    String? said;
    await knock(
      tester,
      [fileNamed('notes.docx'), fileNamed('A1.png')],
      onNotice: () {
        final notice = tester.widget<AppConfirmDialog>(
          find.byType(AppConfirmDialog),
        );
        named ??= notice.details.single.lines;
        said ??= notice.message;
      },
    );

    expect(
      named,
      [spelled('${folder.path}/notes.docx')],
      reason: 'named as every pick names a refusal — a file by its real '
          'path whole, the user\'s home and all (🗣️유저 2026-12-16; ↩️it '
          'was written ~)',
    );
    expect(
      said,
      AppText.strings.unsupportedFileMessage(openableExtensions),
      reason: 'the sentence names what the door takes, and no file',
    );
    expect(
      find.byKey(const ValueKey<String>('unsupported-file-notice')),
      findsNothing,
    );
    expect([for (final grant in windowGot) grant.path], [
      spelled('${folder.path}/A1.png'),
    ], reason: 'what CAN come in still does');
    expect(done, ['notice', 'window']);
  });

  testWidgets('a folder is its files: they go where each goes, and the '
      'window gets the folder\'s grant beside them for its token (H93)', (
    tester,
  ) async {
    final cut = Directory('${folder.path}/upn_02_063_lo')..createSync();
    File('${cut.path}/A1.png').writeAsBytesSync(const [1, 2, 3]);
    File('${cut.path}/Pack.abr').writeAsBytesSync(const [7, 7]);

    await knock(tester, await handedPaths([cut.path]));

    expect([for (final grant in windowGot) grant.path], [
      spelled('${cut.path}/A1.png'),
      spelled(cut.path),
    ]);
    expect([for (final grant in windowGot) grant.kind], [
      GrantKind.file,
      GrantKind.folder,
    ]);
    expect(brushesGot.keys, ['Pack.abr']);
  });

  testWidgets('a folder that cannot be listed is named, and opens nothing', (
    tester,
  ) async {
    String? said;
    await knock(
      tester,
      [
        FolderGrant.granted(
          path: spelled('${folder.path}/gone'),
          kind: GrantKind.folder,
        ),
      ],
      onNotice: () => said = tester
          .widget<AppConfirmDialog>(find.byType(AppConfirmDialog))
          .message,
    );

    expect(said, AppText.strings.imUnreadable('gone'));
    expect(done, ['notice']);
  });

  testWidgets('a folder with no file right inside it says so, and opens no '
      'window — one that holds only folders among them', (tester) async {
    final empty = Directory('${folder.path}/empty')..createSync();
    Directory('${empty.path}/inner').createSync();
    File('${empty.path}/inner/A1.png').writeAsStringSync('-');

    var said = '';
    await knock(
      tester,
      await handedPaths([empty.path]),
      onNotice: () => said = tester
          .widget<AppConfirmDialog>(find.byType(AppConfirmDialog))
          .message,
    );

    expect(done, ['notice']);
    expect(said, AppText.strings.imFolderHasNoFile('empty'));
  });

  testWidgets('a pool\'s door says so to the window — the media panel\'s ＋ '
      'and the viewer\'s 「미디어에 등록」', (tester) async {
    await knock(tester, [fileNamed('take3.mov')], toPool: true);
    expect(windowToPool, isTrue);

    await knock(tester, [fileNamed('take3.mov')]);
    expect(windowToPool, isFalse);
  });

  testWidgets('a pick\'s project keeps its token on the way to the tab', (
    tester,
  ) async {
    await knock(tester, const [
      FolderGrant.granted(
        path: '/work/C-045/scene.tvpp',
        bookmark: 'BOOK==',
        kind: GrantKind.file,
      ),
    ]);

    expect(projectsGot.single.folderBookmark, 'BOOK==');
    expect(projectsGot.single.placed, isFalse);
  });

  /// Card a-file-on-a-machine-that-does-not-answer-stands-the-app: what a
  /// drop or a launch holds is a file or a folder as its disk says, and
  /// another machine's may be long in saying it.
  final asking = find.byKey(const ValueKey<String>('open-progress-dialog'));

  testWidgets('🚨what is handed over stands behind the open\'s window till '
      'its disk has said what it is', (tester) async {
    final disk = Completer<List<FolderGrant>>();
    await press(tester, disk.future);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(asking, findsOneWidget);
    expect(done, isEmpty);

    disk.complete([fileNamed('A1.png')]);
    await settleAsync(tester, () => finished);
    await tester.pump();
    expect(asking, findsNothing);
    expect(done, ['window']);
    expect(windowGot.single.path, spelled('${folder.path}/A1.png'));
  });

  testWidgets('🚨a person who stops waiting for a disk is let go, and what '
      'it says later opens nothing', (tester) async {
    final disk = Completer<List<FolderGrant>>();
    await press(tester, disk.future);
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('app-progress-cancel')),
    );
    await settleAsync(
      tester,
      () => finished,
      step: const Duration(milliseconds: 500),
    );
    await tester.pump();
    expect(finished, isTrue);
    expect(asking, findsNothing);

    disk.complete([fileNamed('A1.png')]);
    await tester.pump();
    expect(done, isEmpty);
  });

  testWidgets('files a window of the system\'s picked are known for files, '
      'and stand behind nothing', (tester) async {
    await press(tester, [fileNamed('A1.png')]);
    await tester.pump();
    expect(asking, findsNothing);
    expect(done, ['window']);
  });

  testWidgets('nothing that can come in, nothing opened — and no window', (
    tester,
  ) async {
    await knock(tester, const []);
    expect(done, isEmpty);
  });
}
