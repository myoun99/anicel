import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/media_viewer_bookmark.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/photo_picker.dart';
import 'package:anicel/src/services/persistence/session_scratch.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import '../../helpers/os_clipboard_stand_in.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/rail_group_button.dart';

/// F-282 (유저 2026-10-09): every entrance a file comes in through, pressed
/// the way a person presses it, reaches the ONE door — the menu's 「파일
/// 열기…」 and 「폴더 열기」, the media panel's ＋, the viewer's 「미디어에
/// 등록」. The door's own sorting is `the_one_door_test.dart`'s; this is
/// the wiring: what each entrance hands it, and whether the window it opens
/// registers (a pool's door) or places.
void main() {
  late Directory folder;

  setUp(() => folder = Directory.systemTemp.createTempSync('qa_entrances_'));
  tearDown(() => deleteTempQuietly(folder));

  String spelled(String path) => path.replaceAll(r'\', '/');

  Future<void> pumpApp(
    WidgetTester tester, {
    MediaViewerBookmarks viewing = const {},
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1600, 1000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          initialProject: createDefaultProject().copyWith(
            mediaViewerBookmarks: viewing,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final target = find.byKey(ValueKey<String>(key));
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  /// Presses [key] and waits for the import window it opens — its picture
  /// landed, so the preview's spinner is down and the frames settle.
  Future<void> tapToTheWindow(WidgetTester tester, String key) async {
    final target = find.byKey(ValueKey<String>(key));
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    final opened = await settleAsync(
      tester,
      () => find.byType(ImportDialog).evaluate().isNotEmpty,
    );
    expect(opened, isTrue, reason: 'the import window opened');
    await settleLoadedPages(tester);
  }

  /// The file picker answers [grants], as the platform's would.
  void pickerAnswers(List<FolderGrant> grants) {
    FolderPicker.debugFilePicker =
        ({
          required List<XTypeGroup> acceptedTypeGroups,
          required bool allowMultiple,
        }) async => grants;
  }

  FolderGrant granted(String path) =>
      FolderGrant.granted(path: path, kind: GrantKind.file);

  Future<String> picture(WidgetTester tester, String name) async =>
      spelled((await tester.runAsync(() => writeSolidPng(folder, name)))!);

  /// The import window the door opened.
  ImportDialog window(WidgetTester tester) =>
      tester.widget<ImportDialog>(find.byType(ImportDialog));

  List<String?> handed(WidgetTester tester) => [
    for (final grant in window(tester).picked) grant.path,
  ];

  /// The import window, opened on [png] through 「파일 열기 ▸」's files.
  Future<void> openOn(WidgetTester tester, String png) async {
    await pumpApp(tester);
    pickerAnswers([granted(png)]);
    await tapKey(tester, 'top-strip-project-button');
    await tapKey(tester, 'menu-file-open-from');
    await tapToTheWindow(tester, 'menu-file-open');
  }

  testWidgets('「파일 열기」 hands the pick to the door — a picture comes in '
      'through a window that places', (tester) async {
    final png = await picture(tester, 'A1.png');
    await pumpApp(tester);
    pickerAnswers([granted(png)]);

    await tapKey(tester, 'top-strip-project-button');
    await tapKey(tester, 'menu-file-open-from');
    await tapToTheWindow(tester, 'menu-file-open');

    expect(handed(tester), [png]);
    expect(window(tester).poolOnly, isFalse);
    expect(
      find.byKey(const ValueKey<String>('import-row-A1.png')),
      findsOneWidget,
      reason: 'the window lists what it was handed, from its first frame',
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey<String>('import-source-line')))
          .data,
      png,
      reason: 'its top line names what was opened',
    );
  });

  testWidgets('「폴더 열기」 hands the folder over — its files, into the '
      'window (H93)', (tester) async {
    final cut = Directory('${folder.path}/upn_02_063_lo')..createSync();
    await tester.runAsync(() => writeSolidPng(cut, 'B1.png'));
    await pumpApp(tester);
    FolderPicker.debugFolderPicker = ({initialDirectory}) async =>
        FolderGrant.granted(path: spelled(cut.path));

    await tapKey(tester, 'top-strip-project-button');
    await tapToTheWindow(tester, 'menu-file-open-folder');

    expect(
      handed(tester),
      [spelled('${cut.path}/B1.png'), spelled(cut.path)],
      reason: 'its file — and its grant, for the token',
    );
    expect([for (final grant in window(tester).picked) grant.kind], [
      GrantKind.file,
      GrantKind.folder,
    ]);
  });

  testWidgets('🎯the media panel\'s ＋ picks FIRST, and the window it opens '
      'registers', (tester) async {
    final png = await picture(tester, 'BG.png');
    await pumpApp(tester);
    pickerAnswers([granted(png)]);

    await tapKey(
      tester,
      railGroupButtonKey(EditorWorkspace.railGroupId(right: true, slot: 3)),
    );
    await tapToTheWindow(tester, 'media-import-button');

    expect(handed(tester), [png]);
    expect(window(tester).poolOnly, isTrue);
  });

  testWidgets('a file the ＋ is handed that nothing opens is named — and no '
      'window opens on it', (tester) async {
    final notes = spelled('${folder.path}/notes.docx');
    File(notes).writeAsStringSync('x');
    await pumpApp(tester);
    pickerAnswers([granted(notes)]);

    await tapKey(
      tester,
      railGroupButtonKey(EditorWorkspace.railGroupId(right: true, slot: 3)),
    );
    await tapKey(tester, 'media-import-button');

    expect(
      find.byKey(const ValueKey<String>('unsupported-file-notice')),
      findsOneWidget,
    );
    await tapKey(tester, 'app-notice-close');
    expect(find.byType(ImportDialog), findsNothing);
  });

  testWidgets('the viewer\'s 「미디어에 등록」 goes through the door too — into '
      'a window that registers (F-282-Q4)', (tester) async {
    final png = await picture(tester, 'pose.png');
    await pumpApp(
      tester,
      viewing: {
        EditorWorkspace.mediaViewerTabId: MediaViewerBookmark(
          path: png,
          kind: MediaAssetKind.image,
        ),
      },
    );

    final floor = find.byKey(
      const ValueKey<String>(
        'top-strip-floor-${EditorWorkspace.mediaViewerTabId}',
      ),
    );
    await tester.tap(floor);
    // The viewer opens on the picture it was showing — the spinner stands
    // until that page lands. The main viewer's bar holds the button itself
    // (the sub viewer's folds it into its settings list).
    await settleLoadedPages(tester);
    await tapToTheWindow(tester, 'media-viewer-register-asset-button');

    expect(handed(tester), [png]);
    expect(window(tester).poolOnly, isTrue);
  });

  // 🗣️H81 (유저 2026-11-24): 「애초에 임포트창 떠있을때 밖 누르면 창닫혀서
  // 추가임포트못해. 그러니 동일한 코드로 부르도록. 파일 폴더 둘다두는게
  // 좋을듯」.
  group('the window\'s 「파일 추가」 · 「폴더 추가」 (H81)', () {
    testWidgets('🚨both stand from the window\'s first frame', (tester) async {
      await openOn(tester, await picture(tester, 'A1.png'));

      for (final key in ['import-add-files', 'import-add-folder']) {
        expect(find.byKey(ValueKey<String>(key)), findsOneWidget);
      }
    });

    testWidgets('🚨「파일 추가」 is 「파일 열기」\'s pick, and what it brings '
        'joins the window that stands — no second window', (tester) async {
      final a1 = await picture(tester, 'A1.png');
      final other = Directory('${folder.path}/other')..createSync();
      final b1 = spelled(
        (await tester.runAsync(() => writeSolidPng(other, 'B1.png')))!,
      );
      await openOn(tester, a1);
      pickerAnswers([granted(b1)]);

      await tapKey(tester, 'import-add-files');
      await tapKey(tester, 'menu-file-open');
      await settleLoadedPages(tester);

      expect(find.byType(ImportDialog), findsOneWidget);
      for (final name in ['A1.png', 'B1.png']) {
        expect(
          find.byKey(ValueKey<String>('import-row-$name')),
          findsOneWidget,
          reason: '$name is listed in the one window',
        );
      }
    });

    // A2 is read through a copy of the app's own, as a picture from Drive or
    // the phone's photos is. ↩️It was in another folder of the person's, and
    // pictures of two of those run apart since F-741 (2026-12-22).
    testWidgets('a picture added beside one of its run joins its row', (
      tester,
    ) async {
      final a1 = await picture(tester, 'A1.png');
      final a2 = SessionScratch.freshOpenedCopy('A2.png');
      addTearDown(() => SessionScratch.letOpenedCopyGo(a2));
      await tester.runAsync(() => writeSolidPng(File(a2).parent, 'A2.png'));
      await openOn(tester, a1);
      pickerAnswers([granted(a2)]);

      await tapKey(tester, 'import-add-files');
      // A2 runs with A1: the row turns its spinner while the run is
      // measured (F-678), so the tap settles as a page does.
      await tester.tap(find.byKey(const ValueKey<String>('menu-file-open')));
      await settleLoadedPages(tester);

      expect(
        find.byKey(const ValueKey<String>('import-row-A2.png')),
        findsNothing,
        reason: 'A2 is A1\'s row\'s',
      );
    });

    testWidgets('once the window has closed, what the door brings opens a '
        'window of its own again', (tester) async {
      final a1 = await picture(tester, 'A1.png');
      await openOn(tester, a1);
      await tapKey(tester, 'import-cancel-button');
      expect(find.byType(ImportDialog), findsNothing, reason: '⛔premise');

      await tapKey(tester, 'top-strip-project-button');
      await tapKey(tester, 'menu-file-open-from');
      await tapToTheWindow(tester, 'menu-file-open');

      expect(tester.takeException(), isNull);
      expect(handed(tester), [a1], reason: 'a new window, on the new pick');
    });

    // ↩️Until H93 the folder took the window over as its source.
    testWidgets('「폴더 추가」 is 「폴더 열기」\'s pick, and its files join the '
        'window that stands (H93)', (tester) async {
      final cut = Directory('${folder.path}/upn_02_063_lo')..createSync();
      await tester.runAsync(() => writeSolidPng(cut, 'B1.png'));
      await openOn(tester, await picture(tester, 'A1.png'));
      FolderPicker.debugFolderPicker = ({initialDirectory}) async =>
          FolderGrant.granted(path: spelled(cut.path));

      await tapKey(tester, 'import-add-folder');
      await settleLoadedPages(tester);

      expect(find.byType(ImportDialog), findsOneWidget);
      for (final name in ['A1.png', 'B1.png']) {
        expect(
          find.byKey(ValueKey<String>('import-row-$name')),
          findsOneWidget,
          reason: '$name is listed in the one window',
        );
      }
    });
  });

  // 🗣️I-189-Q1 (유저 2026-12-04): 「「파일 열기 ▸」 둘째 단」 — files, the
  // photo library and the camera; the window's 「파일 추가」 opens the same
  // list. -Q2 「흐리게(누를 수 없음)」 and -Q4 「지금은 흐리게 — 모바일
  // 먼저」: on a desktop the photo library and the camera are dim. And the
  // OS's clipboard (유저 2026-12-20: 「파일열기에 클립보드버튼 만들어서 거기
  // 입구로」), dim while no picture is on it.
  group('「파일 열기 ▸」 and 「파일 추가」 — files, photos, camera (I-189), '
      'clipboard', () {
    const rows = [
      'menu-file-open',
      'menu-file-open-photos',
      'menu-file-open-camera',
      'menu-file-open-clipboard',
    ];
    final asked = <PhotoSource>[];

    setUp(asked.clear);

    /// The photo windows answer [photos], as the plugin would.
    void photosAnswer(List<String> photos) {
      PhotoPicker.debugWindow = (source) async {
        asked.add(source);
        return photos;
      };
      PhotoPicker.debugLost = () async => const [];
    }

    /// A photo the plugin left in its cache as [name].
    Future<String> cached(WidgetTester tester, String name) async {
      final cache = Directory('${folder.path}/cache')
        ..createSync(recursive: true);
      return spelled((await tester.runAsync(() => writeSolidPng(cache, name)))!);
    }

    /// Taps each dim row of the list standing open; none may ask a window.
    Future<void> tapTheDimRows(WidgetTester tester) async {
      for (final key in rows.skip(1)) {
        await tester.tap(find.byKey(ValueKey<String>(key)));
        await tester.pumpAndSettle();
      }
      expect(asked, isEmpty, reason: 'a dim row asks no window');
      expect(
        find.byKey(const ValueKey<String>('app-notice-close')),
        findsNothing,
        reason: 'nor does the clipboard say that it has none',
      );
    }

    testWidgets('🚨the menu\'s second level is the four — the photo library '
        'and the camera dim on a desktop, the clipboard with no picture on '
        'it', (tester) async {
      photosAnswer(const []);
      await pumpApp(tester);
      await tapKey(tester, 'top-strip-project-button');
      await tapKey(tester, 'menu-file-open-from');

      for (final key in rows) {
        expect(find.byKey(ValueKey<String>(key)), findsOneWidget, reason: key);
      }
      await tapTheDimRows(tester);
    });

    testWidgets('🚨「파일 추가」 opens the same four over the window, dim the '
        'same', (tester) async {
      photosAnswer(const []);
      await openOn(tester, await picture(tester, 'A1.png'));

      await tapKey(tester, 'import-add-files');

      for (final key in rows) {
        expect(find.byKey(ValueKey<String>(key)), findsOneWidget, reason: key);
      }
      await tapTheDimRows(tester);
    });

    testWidgets('🚨the clipboard\'s picture comes into the window as an opened '
        'copy, let go when it closes — and from 「파일 추가」 joins the one '
        'that stands', (tester) async {
      final clipboard = standInForTheOsClipboard();
      final png = await picture(tester, 'copied.png');
      clipboard.copiedElsewhere(
        (await tester.runAsync(() => File(png).readAsBytes()))!,
      );
      await pumpApp(tester);

      await tapKey(tester, 'top-strip-project-button');
      await tapKey(tester, 'menu-file-open-from');
      await tapToTheWindow(tester, 'menu-file-open-clipboard');

      final copy = handed(tester).single!;
      expect(SessionScratch.isOpenedCopy(copy), isTrue);
      final row = find.byKey(
        ValueKey<String>('import-row-${AppText.strings.clipboardName}.png'),
      );
      expect(row, findsOneWidget);

      await tapKey(tester, 'import-add-files');
      await tester.tap(
        find.byKey(const ValueKey<String>('menu-file-open-clipboard')),
      );
      expect(
        await settleAsync(tester, () => row.evaluate().length == 2),
        isTrue,
        reason: 'two copies of its one name, in the one window',
      );
      expect(find.byType(ImportDialog), findsOneWidget);
      await settleLoadedPages(tester);

      await tapKey(tester, 'import-cancel-button');
      expect(File(copy).existsSync(), isFalse, reason: 'let go with it');
    });

    testWidgets('on a tablet the photo library\'s photos come into the window '
        'as opened copies, let go when it closes', (tester) async {
      final photo = await cached(tester, 'IMG_0001.png');
      photosAnswer([photo]);
      FolderPicker.debugOperatingSystem = 'android';
      await pumpApp(tester);

      await tapKey(tester, 'top-strip-project-button');
      await tapKey(tester, 'menu-file-open-from');
      await tapToTheWindow(tester, 'menu-file-open-photos');

      expect(asked, [PhotoSource.library]);
      final copy = handed(tester).single!;
      expect(SessionScratch.isOpenedCopy(copy), isTrue);
      expect(spelled(copy).split('/').last, 'IMG_0001.png');
      expect(
        find.byKey(const ValueKey<String>('import-row-IMG_0001.png')),
        findsOneWidget,
      );

      await tapKey(tester, 'import-cancel-button');
      expect(File(copy).existsSync(), isFalse, reason: 'let go with it');
    });

    testWidgets('on a tablet the camera\'s photo, from 「파일 추가」, joins the '
        'window that stands', (tester) async {
      await openOn(tester, await picture(tester, 'A1.png'));
      photosAnswer([await cached(tester, 'IMG_0002.png')]);
      FolderPicker.debugOperatingSystem = 'android';

      await tapKey(tester, 'import-add-files');
      await tapKey(tester, 'menu-file-open-camera');
      await settleLoadedPages(tester);

      expect(asked, [PhotoSource.camera]);
      expect(find.byType(ImportDialog), findsOneWidget);
      for (final name in ['A1.png', 'IMG_0002.png']) {
        expect(
          find.byKey(ValueKey<String>('import-row-$name')),
          findsOneWidget,
          reason: '$name is listed in the one window',
        );
      }
    });

    testWidgets('on a tablet, the photos Android handed back of a window it '
        'closed the app behind come into the window at the start', (
      tester,
    ) async {
      final lost = await cached(tester, 'IMG_0003.png');
      photosAnswer(const []);
      // Android answers when it answers — after the app is up here, so the
      // window's spinner is not what the app's first settle waits on.
      final android = Completer<List<String>>();
      PhotoPicker.debugLost = () => android.future;
      FolderPicker.debugOperatingSystem = 'android';

      await pumpApp(tester);
      expect(find.byType(ImportDialog), findsNothing);
      android.complete([lost]);
      final opened = await settleAsync(
        tester,
        () => find.byType(ImportDialog).evaluate().isNotEmpty,
      );
      expect(opened, isTrue, reason: 'the import window opened');
      await settleLoadedPages(tester);

      final copy = handed(tester).single!;
      expect(SessionScratch.isOpenedCopy(copy), isTrue);
      expect(spelled(copy).split('/').last, 'IMG_0003.png');
      expect(asked, isEmpty, reason: 'no window was opened for them');
    });

    testWidgets('a camera the device keeps from the app says so, and no '
        'window opens', (tester) async {
      PhotoPicker.debugWindow = (source) async {
        asked.add(source);
        throw PlatformException(code: 'camera_access_denied');
      };
      PhotoPicker.debugLost = () async => const [];
      FolderPicker.debugOperatingSystem = 'ios';
      await pumpApp(tester);

      await tapKey(tester, 'top-strip-project-button');
      await tapKey(tester, 'menu-file-open-from');
      await tapKey(tester, 'menu-file-open-camera');

      expect(asked, [PhotoSource.camera]);
      expect(find.text(AppText.strings.photoCameraOff), findsOneWidget);
      await tapKey(tester, 'app-notice-close');
      expect(find.byType(ImportDialog), findsNothing);
    });
  });
}
