import '../../helpers/screens_left_of_the_engine.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/path_names.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/models/export_spec.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/xdts_sheet_half.dart';
import 'package:anicel/src/native/share_sheet.dart';
import 'package:anicel/src/services/persistence/app_documents.dart';
import 'package:anicel/src/services/persistence/app_export_settings.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/move_into_folder.dart';
import 'package:anicel/src/services/persistence/provider_documents.dart';
import 'package:anicel/src/services/persistence/session_scratch.dart';
import 'package:anicel/src/ui/dialogs/folder_pick_flow.dart'
    show debugOperatingSystemOverride;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_dialog.dart';
import 'package:anicel/src/ui/export/export_format_availability.dart';
import 'package:anicel/src/ui/export/video_export_service.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

import 'fake_ffmpeg_process.dart';
import '../../helpers/export_format_pick.dart';
import '../../helpers/export_preview_probe.dart';
import '../../helpers/fake_drive_tree.dart';
import '../../helpers/files_shared_from_an_export.dart';
import '../../helpers/files_written_under.dart';
import '../../helpers/poll_until.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/the_tree_goes_first.dart';

/// WHERE AN EXPORT GOES IS ASKED WHEN IT IS PRESSED (F-221, 유저 2026-10-06:
/// 「어차피 내보내기누르면 OS창 뜨게하는 최종통일안으로 통일할거니
/// 문제없어보임」) — and the OS says in what order: a platform that can be
/// asked before the files exist is asked first, and one that cannot makes
/// them in the run's room and hands them over once the run is done
/// (drive-folder-windows-Q1, 유저 2026-09-27: 「내보내기가 끝나면 드라이브로
/// 넘긴다 — 파일 창을 거쳐」 — the one way an export reaches Google Drive on
/// iOS).
///
/// The window's side of it: when it asks and through which window (one
/// file — the save window; several — a folder), what it does with the
/// answer, and the line that says which order this export takes. Every
/// OS's road is driven from the Windows workstation through the OS seam.
void main() {
  itsTestsLeaveScreensOfTheEngine({ScreensLeft.ofAShot});
  /// What a hand-over's window is asked when it is backed out of
  /// (`a_backed_out_hand_over_is_asked_about_test` has the law).
  const question = ValueKey<String>('hand-over-pending-dialog');
  const everyTime = 1 << 30;

  late Directory temp;
  late Directory placed;

  Directory outbox() => Directory(SessionScratch.outboxFolder());

  void clearOutbox() => deleteTempQuietly(outbox());

  setUp(() {
    AppExport.settings.value = AppExportSettings();
    temp = Directory.systemTemp.createTempSync('qa-export-hand-over');
    placed = Directory('${temp.path}/placed')..createSync();
    clearOutbox();
  });

  tearDown(() {
    AppExport.settings.value = AppExportSettings();
    debugOperatingSystemOverride = null;
    FolderPicker.debugOperatingSystem = null;
    AppStorage.debugAllFilesAccessOverride = null;
    FolderPicker.debugFolderPicker = null;
    FolderPicker.debugFileExporter = null;
    FolderPicker.debugFilesExporter = null;
    FolderPicker.debugSaveDestinationPicker = null;
    clearOutbox();
    deleteTempQuietly(temp);
  });

  Frame frame(String id) =>
      Frame(id: FrameId(id), duration: 1);

  EditorSessionManager session() => EditorSessionManager(
    initialProject: Project(
      id: const ProjectId('project'),
      name: 'Project',
      cameraSize: const CanvasSize(width: 32, height: 18),
      tracks: [
        Track(
          id: const TrackId('track'),
          name: 'Track',
          cuts: [
            Cut(
              id: const CutId('cut'),
              name: 'Cut',
              duration: 2,
              canvasSize: const CanvasSize(width: 8, height: 8),
              layers: [
                Layer(
                  id: const LayerId('layer'),
                  name: 'A',
                  frames: [frame('f1'), frame('f2')],
                ),
                createCameraLayer(cutId: const CutId('cut')),
              ],
            ),
          ],
        ),
      ],
      createdAt: DateTime.utc(2026),
    ),
  );

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey<String>(key)));
    await tester.pump();
    await tester.pump();
  }

  /// Opens the window as [operatingSystem] shows it.
  Future<ExportDialogState> open(
    WidgetTester tester,
    String operatingSystem, {
    VideoExportService video = const VideoExportService(),
  }) async {
    debugOperatingSystemOverride = operatingSystem;
    // Both seams: the door reads the first, and what a pick GRANTS is read
    // from the picker's own. Inherited, the host would answer the second —
    // and a macOS runner answers it differently from this workstation.
    FolderPicker.debugOperatingSystem = operatingSystem;
    await tester.binding.setSurfaceSize(const Size(1120, 660));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExportDialog(
            session: session(),
            videoExportService: video,
            formatAvailability: ExportFormatAvailability.permissive(),
          ),
        ),
      ),
    );
    await tester.pump();
    return tester.state<ExportDialogState>(find.byType(ExportDialog));
  }

  /// What [directory] still holds at its top — a run's own outbox counts,
  /// empty or not.
  List<String> leftIn(Directory directory) => !directory.existsSync()
      ? const []
      : [for (final entry in directory.listSync()) fileNameOfPath(entry.path)];

  List<String> namesOf(List<String> paths) =>
      [for (final path in paths) fileNameOfPath(path)]..sort();

  String? status(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey<String>('export-status')))
      .data;

  String orderLine(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey<String>('export-order-line')))
      .data!;

  bool exportLive(WidgetTester tester) =>
      tester
          .widget<FilledButton>(
            find.byKey(const ValueKey<String>('export-run-button')),
          )
          .onPressed !=
      null;

  /// The iOS export picker — ONE file's window (H112-Q1): copies what it is
  /// handed into [placed], writing down what it was handed — once it has
  /// been backed out of [backedOut] times — and answers where it landed:
  /// under [keptAs] where it keeps it beside a file of the same name, as
  /// iOS does.
  List<List<String>> iosPickerPlaces({int backedOut = 0, String? keptAs}) {
    final handed = <List<String>>[];
    FolderPicker.debugFilesExporter = (sourcePaths) async {
      handed.add(namesOf(sourcePaths));
      if (handed.length <= backedOut) {
        return const FolderGrant.cancelled();
      }
      final source = sourcePaths.single;
      final landed = '${placed.path}/${keptAs ?? fileNameOfPath(source)}';
      File(source).copySync(landed);
      return FolderGrant.granted(path: landed, kind: GrantKind.file);
    };
    return handed;
  }

  /// A mobile's folder window — SEVERAL outputs' (H112-Q1) — answering
  /// [placed] once it has been backed out of [backedOut] times: how many
  /// times it opened, and where it was told to open.
  List<String?> folderWindowPlaces({int backedOut = 0}) {
    AppStorage.debugAllFilesAccessOverride = true;
    final opened = <String?>[];
    FolderPicker.debugFolderPicker = ({String? initialDirectory}) async {
      opened.add(initialDirectory);
      return opened.length <= backedOut
          ? const FolderGrant.cancelled()
          : FolderGrant.granted(path: placed.path);
    };
    return opened;
  }

  /// Starts [run] and comes back once [reached] — in real time, as a run
  /// writes its files — with the future of the whole of it: a run that
  /// stops at a window of its own to be answered.
  Future<({Future<void> whole})> begun(
    WidgetTester tester,
    Future<void> Function() run,
    bool Function() reached,
  ) async {
    late Future<void> whole;
    await tester.runAsync(() async {
      whole = run();
      expect(await pollUntil(reached), isTrue);
    });
    await tester.pump();
    await tester.pump();
    return (whole: whole);
  }

  /// Lets [whole] run to its end.
  ///
  /// ⚠️With a limit: a run left standing at a window nobody answers never
  /// ends, and without one the test would wait out the binding's ten
  /// minutes — each of them (measured 2026-10-07, a mutant that swapped the
  /// two answers held the machine for twenty). ↩️It was thirty seconds of
  /// its own until 2026-10-17; the limit is [patiently]'s now, the one
  /// every future a test awaits has (board
  /// `a-test-awaits-a-future-with-a-ceiling-of-its-own`).
  Future<void> ended(WidgetTester tester, Future<void> whole) async {
    await tester.runAsync(() => patiently(whole));
    await tester.pump();
  }

  group('asked FIRST, where the platform can be asked before the files '
      'exist', () {
    testWidgets('🚨a desktop: Export opens the folder window before a file is '
        'made, and the run writes straight into the folder it answers', (
      tester,
    ) async {
      List<String>? madeWhenAsked;
      FolderPicker.debugFolderPicker = ({String? initialDirectory}) async {
        madeWhenAsked = [
          ...filesWrittenUnder(placed),
          ...leftIn(outbox()),
        ];
        return FolderGrant.granted(path: placed.path);
      };
      final state = await open(tester, 'windows');
      await pickExportStill(tester, ExportStillFormat.png);
      expect(exportLive(tester), isTrue, reason: 'no place is chosen ahead');
      expect(madeWhenAsked, isNull, reason: 'nothing is asked until Export');

      await tester.runAsync(state.export);
      await tester.pump();

      expect(madeWhenAsked, isEmpty, reason: 'asked before anything was made');
      expect(filesWrittenUnder(placed), ['Cut_0001.png', 'Cut_0002.png']);
      expect(leftIn(outbox()), isEmpty, reason: 'it wrote straight there');
    });

    testWidgets('backing out of the folder window runs nothing — and says '
        'nothing', (tester) async {
      var asked = 0;
      FolderPicker.debugFolderPicker = ({String? initialDirectory}) async {
        asked += 1;
        return const FolderGrant.cancelled();
      };
      final state = await open(tester, 'windows');
      await pickExportStill(tester, ExportStillFormat.png);

      await tester.runAsync(state.export);
      await tester.pump();

      expect(asked, 1);
      expect(filesWrittenUnder(placed), isEmpty);
      expect(leftIn(outbox()), isEmpty);
      expect(status(tester), '');
      expect(exportLive(tester), isTrue);
    });

    testWidgets('the folder window opens where the last export went', (
      tester,
    ) async {
      final asked = <String?>[];
      FolderPicker.debugFolderPicker = ({String? initialDirectory}) async {
        asked.add(initialDirectory);
        return FolderGrant.granted(path: placed.path);
      };
      final state = await open(tester, 'windows');
      await pickExportStill(tester, ExportStillFormat.png);

      await tester.runAsync(state.export);
      await tester.pump();
      await tester.runAsync(state.export);
      await tester.pump();

      expect(asked, [null, placed.path]);
    });

    testWidgets('Android asks a FOLDER first for several files, and the run '
        'writes straight into it', (tester) async {
      AppStorage.debugAllFilesAccessOverride = true;
      List<String>? madeWhenAsked;
      FolderPicker.debugFolderPicker = ({String? initialDirectory}) async {
        madeWhenAsked = leftIn(outbox());
        return FolderGrant.granted(path: placed.path);
      };
      final state = await open(tester, 'android');
      await pickExportStill(tester, ExportStillFormat.png);

      await tester.runAsync(state.export);
      await tester.pump();

      expect(madeWhenAsked, isEmpty);
      expect(filesWrittenUnder(placed), ['Cut_0001.png', 'Cut_0002.png']);
      expect(leftIn(outbox()), isEmpty);
    });

    testWidgets('🎯iOS asks a FOLDER first for several files too, and the run '
        'writes straight into it — a file of the same name REPLACED, which '
        'its export picker never did (H112-Q1, 유저 2026-11-30: 「단일파일은 '
        '일반저장, 복수는 폴더쪽」)', (tester) async {
      final handed = iosPickerPlaces();
      File('${placed.path}/Cut_0001.png').writeAsStringSync('old');
      List<String>? madeWhenAsked;
      FolderPicker.debugFolderPicker = ({String? initialDirectory}) async {
        madeWhenAsked = leftIn(outbox());
        return FolderGrant.granted(path: placed.path);
      };
      final state = await open(tester, 'ios');
      await pickExportStill(tester, ExportStillFormat.png);

      await tester.runAsync(state.export);
      await tester.pump();

      expect(madeWhenAsked, isEmpty, reason: 'asked before anything was made');
      expect(handed, isEmpty, reason: 'several are no export picker\'s');
      expect(filesWrittenUnder(placed), ['Cut_0001.png', 'Cut_0002.png']);
      expect(
        File('${placed.path}/Cut_0001.png').lengthSync(),
        isNot('old'.length),
        reason: 'the file of the same name is the picture now',
      );
      expect(leftIn(outbox()), isEmpty, reason: 'it wrote straight there');
    });

    testWidgets('a queue asks each job its folder when it is QUEUED, and '
        'every job writes into its own', (tester) async {
      final second = Directory('${temp.path}/second')..createSync();
      final folders = [placed.path, second.path];
      var asked = 0;
      FolderPicker.debugFolderPicker = ({String? initialDirectory}) async =>
          FolderGrant.granted(path: folders[asked++]);
      final state = await open(tester, 'windows');
      await pickExportStill(tester, ExportStillFormat.png);

      await tapKey(tester, 'export-queue-add-button');
      expect(asked, 1, reason: 'asked as the job is queued');
      await tapKey(tester, 'export-queue-add-button');
      expect(asked, 2);

      await tester.runAsync(state.runQueue);
      await tester.pump();

      expect(asked, 2, reason: 'the run asks nothing more');
      expect(filesWrittenUnder(placed), ['Cut_0001.png', 'Cut_0002.png']);
      expect(filesWrittenUnder(second), ['Cut_0001.png', 'Cut_0002.png']);
    });

    testWidgets('a job whose folder window is backed out of is not queued', (
      tester,
    ) async {
      FolderPicker.debugFolderPicker = ({String? initialDirectory}) async =>
          const FolderGrant.cancelled();
      await open(tester, 'windows');
      await pickExportStill(tester, ExportStillFormat.png);

      await tapKey(tester, 'export-queue-add-button');

      expect(
        find.byKey(const ValueKey<String>('export-queue-job-1')),
        findsNothing,
      );
    });
  });

  group('ONE file is asked the SAVE window, where the platform has one to '
      'ask before the file exists', () {
    /// A desktop's two windows, written down as they are asked: the save
    /// window answering [saveAs] in [placed] — or backed out of, when null
    /// — and the folder window answering [placed].
    ({
      List<String> names,
      List<String?> openedAt,
      List<List<String>> madeWhenAsked,
      List<String?> folders,
    })
    desktopWindows({required String? saveAs}) {
      final names = <String>[];
      final openedAt = <String?>[];
      final madeWhenAsked = <List<String>>[];
      final folders = <String?>[];
      FolderPicker.debugSaveDestinationPicker = ({
        required String suggestedName,
        String? initialDirectory,
      }) async {
        names.add(suggestedName);
        openedAt.add(initialDirectory);
        madeWhenAsked.add([
          ...filesWrittenUnder(placed),
          ...leftIn(outbox()),
        ]);
        return saveAs == null
            ? const FolderGrant.cancelled()
            : FolderGrant.granted(
                path: '${placed.path}/$saveAs',
                kind: GrantKind.file,
              );
      };
      FolderPicker.debugFolderPicker = ({String? initialDirectory}) async {
        folders.add(initialDirectory);
        return FolderGrant.granted(path: placed.path);
      };
      return (
        names: names,
        openedAt: openedAt,
        madeWhenAsked: madeWhenAsked,
        folders: folders,
      );
    }

    Future<void> showTab(WidgetTester tester, String tab) async {
      await tester.tap(find.byKey(ValueKey<String>('export-tab-$tab')));
      await tester.pump();
    }

    testWidgets('🎯a desktop: Export of ONE file opens the save window with '
        'its name in it before the file is made — and the run writes it at '
        'the path the window answers, under the name given there', (
      tester,
    ) async {
      final windows = desktopWindows(saveAs: 'renamed.png');
      final state = await open(tester, 'windows');
      await showTab(tester, 'image');
      expect(windows.names, isEmpty, reason: 'nothing is asked until Export');

      await tester.runAsync(state.export);
      await tester.pump();

      expect(windows.names, ['Cut.png']);
      expect(windows.folders, isEmpty, reason: 'one file asks no folder');
      expect(windows.madeWhenAsked.single, isEmpty);
      expect(filesWrittenUnder(placed), ['renamed.png']);
      expect(leftIn(outbox()), isEmpty, reason: 'it wrote straight there');
      expect(status(tester), AppText.strings.exDoneFile('renamed.png'));
    });

    testWidgets('the COUNT decides the window, not the format: stills '
        'trimmed to ONE frame are asked the save window by the name their '
        'rule gives, and written under the one given there', (tester) async {
      final windows = desktopWindows(saveAs: 'only.png');
      final state = await open(tester, 'windows');
      await pickExportStill(tester, ExportStillFormat.png);
      await tester.typeExportRange(inFrame: '2');

      await tester.runAsync(state.export);
      await tester.pump();

      expect(windows.names, ['Cut_0001.png']);
      expect(windows.folders, isEmpty);
      expect(filesWrittenUnder(placed), ['only.png']);
    });

    /// 🐞Found reading the run (card
    /// a-lone-sheet-with-its-ink-folder-is-counted-as-one-file, 11-30): the
    /// count read the list's files, and the ink folder the run lays beside
    /// a digital sheet is in no list.
    testWidgets('🎯a lone digital sheet written with its ink is NOT one '
        'file: its ink folder goes beside it, so the folder window is asked',
        (tester) async {
      AppExport.settings.value = AppExportSettings(
        lastSpecs: const ExportTabSpecs(
          cels: CelsExportSpec(
            kinds: {ExportCelKind.timesheet},
            sheetFormat: ExportTimesheetFormat.xdts,
            sheetInk: true,
            xdtsHalves: {XdtsSheetHalf.douga},
          ),
        ),
      );
      final windows = desktopWindows(saveAs: 'only.xdts');
      final state = await open(tester, 'windows');
      await showTab(tester, 'cels');

      await tester.runAsync(state.export);
      await tester.pump();

      expect(windows.names, isEmpty, reason: 'no save window for it');
      expect(windows.folders, hasLength(1));
      expect(filesWrittenUnder(placed), [
        '_TSCut_douga_ts.xdts',
        '_TSCut_xdts/1.png',
        '_TSCut_xdts/config.ini',
      ]);
    });

    testWidgets('the ink is the digital SHEET\'s: a lone envelope is one '
        'file however the sheet\'s ink is set', (tester) async {
      AppExport.settings.value = AppExportSettings(
        lastSpecs: const ExportTabSpecs(
          cels: CelsExportSpec(
            kinds: {ExportCelKind.envelope},
            sheetFormat: ExportTimesheetFormat.xdts,
            sheetInk: true,
          ),
        ),
      );
      final windows = desktopWindows(saveAs: 'only.png');
      final state = await open(tester, 'windows');
      await showTab(tester, 'cels');

      await tester.runAsync(state.export);
      await tester.pump();

      expect(windows.names, hasLength(1));
      expect(windows.folders, isEmpty);
      expect(filesWrittenUnder(placed), ['only.png']);
    });

    testWidgets('a video is encoded AT the path the window answers', (
      tester,
    ) async {
      final windows = desktopWindows(saveAs: 'rush.mp4');
      List<String>? encoderArguments;
      final state = await open(
        tester,
        'windows',
        video: VideoExportService(
          processStarter: (executable, arguments) async {
            encoderArguments = arguments;
            return FakeFfmpegProcess();
          },
        ),
      );

      await tester.runAsync(state.export);
      await tester.pump();

      expect(windows.names, ['Cut.mp4']);
      expect(encoderArguments!.last, '${placed.path}/rush.mp4');
    });

    testWidgets('🎯macOS asks ONE file its save window first, as Windows '
        'does — and writes it STRAIGHT at the place the window answered, '
        'under the name given there (H112-Q5, 유저 2026-11-30: 「데스크톱은 '
        '0바이트 안만들어도 되니까 지금대로」)', (tester) async {
      final windows = desktopWindows(saveAs: 'renamed.png');
      final state = await open(tester, 'macos');
      await showTab(tester, 'image');
      expect(orderLine(tester), AppText.strings.exOrderAsksFirst);

      await tester.runAsync(state.export);
      await tester.pump();

      expect(windows.names, ['Cut.png']);
      expect(windows.folders, isEmpty);
      expect(windows.madeWhenAsked.single, isEmpty);
      expect(filesWrittenUnder(placed), ['renamed.png']);
      expect(leftIn(outbox()), isEmpty, reason: 'it wrote straight there');
      expect(status(tester), AppText.strings.exDoneFile('renamed.png'));
    });

    testWidgets('macOS: a video is encoded AT the path the window answers, '
        'as on Windows — ↩️its encoder was pointed at the run\'s room, and '
        'the file moved onto the place after', (tester) async {
      desktopWindows(saveAs: 'rush.mp4');
      List<String>? encoderArguments;
      final state = await open(
        tester,
        'macos',
        video: VideoExportService(
          processStarter: (executable, arguments) async {
            encoderArguments = arguments;
            return FakeFfmpegProcess();
          },
        ),
      );

      await tester.runAsync(state.export);
      await tester.pump();

      expect(encoderArguments!.last, '${placed.path}/rush.mp4');
      expect(leftIn(outbox()), isEmpty);
    });

    group('🚨nothing is made around the place a save window answered — on '
        'macOS that path is all the sandbox lets the app touch', () {
      // The window always answers in a folder that stands. One that does
      // not stands in for the sandbox's refusal here: a writer that made
      // the folder its file is written in would be seen making it.
      testWidgets('a picture', (tester) async {
        desktopWindows(saveAs: 'gone/renamed.png');
        final state = await open(tester, 'macos');
        await showTab(tester, 'image');

        await tester.runAsync(state.export);
        await tester.pump();

        expect(Directory('${placed.path}/gone').existsSync(), isFalse);
      });

      testWidgets('a video', (tester) async {
        desktopWindows(saveAs: 'gone/rush.mp4');
        List<String>? encoderArguments;
        final state = await open(
          tester,
          'macos',
          video: VideoExportService(
            processStarter: (executable, arguments) async {
              encoderArguments = arguments;
              return FakeFfmpegProcess();
            },
          ),
        );

        await tester.runAsync(state.export);
        await tester.pump();

        expect(
          encoderArguments!.last,
          '${placed.path}/gone/rush.mp4',
          reason: '⛔premise: the run reached its encoder',
        );
        expect(Directory('${placed.path}/gone').existsSync(), isFalse);
      });
    });

    testWidgets('backing out of the save window runs nothing — and says '
        'nothing', (tester) async {
      final windows = desktopWindows(saveAs: null);
      final state = await open(tester, 'windows');
      await showTab(tester, 'image');

      await tester.runAsync(state.export);
      await tester.pump();

      expect(windows.names, hasLength(1));
      expect(filesWrittenUnder(placed), isEmpty);
      expect(status(tester), '');
      expect(exportLive(tester), isTrue);
    });

    testWidgets('the next window opens in the folder the last place stands '
        'in — a file\'s as a folder\'s', (tester) async {
      final windows = desktopWindows(saveAs: 'renamed.png');
      final state = await open(tester, 'windows');
      await showTab(tester, 'image');
      await tester.runAsync(state.export);
      await tester.pump();

      await showTab(tester, 'sequence');
      await pickExportStill(tester, ExportStillFormat.png);
      await tester.runAsync(state.export);
      await tester.pump();

      await showTab(tester, 'image');
      await tester.runAsync(state.export);
      await tester.pump();

      expect(
        windows.folders,
        [placed.path.replaceAll(r'\', '/')],
        reason: 'the folder window, after a file was placed',
      );
      expect(
        windows.openedAt,
        [null, placed.path],
        reason: 'the save window: first of all, then after a folder',
      );
    });

    testWidgets('a lone file is asked its save window when it is QUEUED, '
        'and the queue writes it there — asking nothing more', (tester) async {
      final windows = desktopWindows(saveAs: 'queued.png');
      final state = await open(tester, 'windows');
      await showTab(tester, 'image');

      await tapKey(tester, 'export-queue-add-button');
      expect(windows.names, ['Cut.png'], reason: 'asked as it is queued');
      expect(filesWrittenUnder(placed), isEmpty);

      await tester.runAsync(state.runQueue);
      await tester.pump();

      expect(windows.names, hasLength(1), reason: 'the run asks nothing');
      expect(windows.folders, isEmpty);
      expect(filesWrittenUnder(placed), ['queued.png']);
    });
  });

  group('asked AFTERWARDS, where a place can only be asked of what is '
      'made', () {
    /// The Image tab: the one file its run writes.
    Future<void> imageTab(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey<String>('export-tab-image')));
      await tester.pump();
    }

    testWidgets('🎯iOS: ONE file is made first and handed to its export '
        'picker — the mode that reaches Google Drive — and the room keeps '
        'it for the share window alone: it goes as the window closes', (
      tester,
    ) async {
      final handed = iosPickerPlaces();
      final state = await open(tester, 'ios');
      await imageTab(tester);

      await tester.runAsync(state.export);
      await tester.pump();

      expect(handed, [
        ['Cut.png'],
      ]);
      expect(filesWrittenUnder(placed), ['Cut.png']);
      expect(status(tester), AppText.strings.exDoneFile('Cut.png'));
      expect(namesOf(filesWrittenUnder(outbox())), ['Cut.png']);

      await tester.pumpWidget(const SizedBox.shrink());
      expect(leftIn(outbox()), isEmpty);
    });

    testWidgets('🎯the line names the file as it LANDED — iOS keeps it beside '
        'a file of the same name under a name of its own, and the line said '
        'the name it was made under (H112)', (tester) async {
      iosPickerPlaces(keptAs: 'Cut 2.png');
      final state = await open(tester, 'ios');
      await imageTab(tester);

      await tester.runAsync(state.export);
      await tester.pump();

      expect(filesWrittenUnder(placed), ['Cut 2.png']);
      expect(status(tester), AppText.strings.exDoneFile('Cut 2.png'));
    });

    testWidgets('🎯a hand-over the user backs out of is ASKED about, the '
        'output still in the run\'s room — and 다시 고르기 hands it to the '
        'same window, where it is placed (F-221-Q6)', (tester) async {
      final handed = iosPickerPlaces(backedOut: 1);
      final state = await open(tester, 'ios');
      await imageTab(tester);

      final (whole: exporting) = await begun(
        tester,
        state.export,
        () => handed.length == 1,
      );

      expect(find.byKey(question), findsOneWidget);
      expect(namesOf(filesWrittenUnder(outbox())), [
        'Cut.png',
      ], reason: 'backing out let nothing go');
      await tapKey(tester, 'hand-over-pending-pick-again');
      await ended(tester, exporting);

      expect(handed, [
        ['Cut.png'],
        ['Cut.png'],
      ]);
      expect(filesWrittenUnder(placed), ['Cut.png']);
      expect(status(tester), isNot(AppText.strings.exHandOverDeclined));
    });

    testWidgets('버리기 at that question lets the outputs go, and the run '
        'says so', (tester) async {
      final handed = iosPickerPlaces(backedOut: everyTime);
      final state = await open(tester, 'ios');
      await imageTab(tester);

      final (whole: exporting) = await begun(
        tester,
        state.export,
        () => handed.length == 1,
      );
      await tapKey(tester, 'hand-over-pending-discard');
      await ended(tester, exporting);

      expect(status(tester), AppText.strings.exHandOverDeclined);
      expect(handed, hasLength(1), reason: 'the window was not opened again');
      expect(leftIn(outbox()), isEmpty);
      expect(filesWrittenUnder(placed), isEmpty);
    });

    testWidgets('🗣️outputs that fail on their way are ASKED about, the '
        'failure said (F-221-Q7) — and 버리기 lets them go', (tester) async {
      var tried = 0;
      FolderPicker.debugFilesExporter = (sourcePaths) async {
        tried += 1;
        throw const FileSystemException('the picker lost them');
      };
      final state = await open(tester, 'ios');
      await imageTab(tester);

      final (whole: exporting) = await begun(
        tester,
        state.export,
        () => tried == 1,
      );
      expect(
        find.textContaining(
          AppText.strings.exFailed(
            const FileSystemException('the picker lost them'),
          ),
        ),
        findsOneWidget,
        reason: 'the failure is said in the question',
      );
      expect(leftIn(outbox()), isNotEmpty, reason: 'nothing is let go unasked');
      await tapKey(tester, 'hand-over-pending-discard');
      await ended(tester, exporting);

      expect(status(tester), AppText.strings.exHandOverDeclined);
      expect(tried, 1, reason: 'the window was not opened again');
      expect(leftIn(outbox()), isEmpty);
    });

    testWidgets('Android places ONE output through the save window, once it '
        'is made — and the line names it as the window made it (H112, the '
        'Galaxy Tab: beside a Cut.png it stood as 「Cut (1).png」)', (
      tester,
    ) async {
      AppStorage.debugAllFilesAccessOverride = true;
      final saved = <String>[];
      var askedFolder = 0;
      FolderPicker.debugFolderPicker = ({String? initialDirectory}) async {
        askedFolder += 1;
        return FolderGrant.granted(path: placed.path);
      };
      FolderPicker.debugFileExporter = ({
        required String sourcePath,
        String? suggestedName,
      }) async {
        saved.add(fileNameOfPath(sourcePath));
        final landed = '${placed.path}/Cut (1).png';
        moveFileOnto(sourcePath, landed);
        return FolderGrant.granted(path: landed, kind: GrantKind.file);
      };
      final state = await open(tester, 'android');
      await imageTab(tester);

      await tester.runAsync(state.export);
      await tester.pump();

      expect(askedFolder, 0, reason: 'one file is not asked a folder');
      expect(saved, ['Cut.png']);
      expect(filesWrittenUnder(placed), ['Cut (1).png']);
      expect(status(tester), AppText.strings.exDoneFile('Cut (1).png'));
      expect(leftIn(outbox()), isEmpty);
    });

    /// Counts the windows that take ONE file — Android's save window, iOS's
    /// export picker — which the several outputs of a queue never open.
    int Function() oneFileWindowsCounted() {
      var opened = 0;
      FolderPicker.debugFileExporter = ({
        required String sourcePath,
        String? suggestedName,
      }) async {
        opened += 1;
        return const FolderGrant.cancelled();
      };
      FolderPicker.debugFilesExporter = (sourcePaths) async {
        opened += 1;
        return const FolderGrant.cancelled();
      };
      return () => opened;
    }

    /// The window on [os] with a queue of two single files, a job each —
    /// the Image tab's, and the Sequence tab's trimmed to one frame.
    Future<ExportDialogState> twoSingleFiles(
      WidgetTester tester,
      String os,
    ) async {
      final state = await open(tester, os);
      await imageTab(tester);
      await tapKey(tester, 'export-queue-add-button');
      await tester.tap(
        find.byKey(const ValueKey<String>('export-tab-sequence')),
      );
      await tester.pump();
      await pickExportStill(tester, ExportStillFormat.png);
      await tester.typeExportRange(inFrame: '2');
      await tapKey(tester, 'export-queue-add-button');
      return state;
    }

    for (final os in const ['android', 'ios']) {
      testWidgets('🎯$os: a queue of single files hands them over in ONE '
          'folder window once the last is done — the window for one file '
          'takes one, and these are two (F-221-Q5; iOS since H112-Q1, 유저 '
          '2026-11-30: 「복수는 폴더쪽」)', (tester) async {
        final folders = folderWindowPlaces();
        final oneFileWindows = oneFileWindowsCounted();
        final state = await twoSingleFiles(tester, os);
        expect(folders, isEmpty, reason: 'one file each: nothing asked first');

        await tester.runAsync(state.runQueue);
        await tester.pump();

        expect(folders, hasLength(1));
        expect(oneFileWindows(), 0);
        expect(filesWrittenUnder(placed), ['Cut.png', 'Cut_0001.png']);
        expect(leftIn(outbox()), isEmpty);
      });

      testWidgets('🚨$os: two jobs that each made a file of ONE name hand '
          'them over under names of their own — the later is bumped as a '
          'run bumps its own, where it would have landed on the earlier and '
          'left one', (tester) async {
        folderWindowPlaces();
        final state = await open(tester, os);
        await imageTab(tester);
        await tapKey(tester, 'export-queue-add-button');
        await tapKey(tester, 'export-queue-add-button');

        await tester.runAsync(state.runQueue);
        await tester.pump();

        expect(filesWrittenUnder(placed), ['Cut.png', 'Cut_2.png']);
        expect(leftIn(outbox()), isEmpty);
      });
    }

    testWidgets('names that differ only by CASE are one name on the disks '
        'these land on: the later is bumped all the same', (tester) async {
      folderWindowPlaces();
      final state = await open(tester, 'ios');
      await imageTab(tester);
      await tapKey(tester, 'export-queue-add-button');
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('export-file-name-field')),
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('export-file-name-field')),
        'cut',
      );
      await tester.pump();
      await tapKey(tester, 'export-queue-add-button');

      await tester.runAsync(state.runQueue);
      await tester.pump();

      expect(filesWrittenUnder(placed), ['Cut.png', 'cut_2.png']);
    });

    testWidgets('🎯a queue whose hand-over is backed out of is asked ONCE, '
        'for every job\'s outputs — 다시 고르기 opens the one window again', (
      tester,
    ) async {
      final folders = folderWindowPlaces(backedOut: 1);
      final state = await twoSingleFiles(tester, 'ios');

      final (whole: running) = await begun(
        tester,
        state.runQueue,
        () => folders.length == 1,
      );

      expect(find.byKey(question), findsOneWidget);
      expect(namesOf(filesWrittenUnder(outbox())), [
        'Cut.png',
        'Cut_0001.png',
      ], reason: 'backing out let nothing go');
      await tapKey(tester, 'hand-over-pending-pick-again');
      await ended(tester, running);

      expect(folders, hasLength(2));
      expect(filesWrittenUnder(placed), ['Cut.png', 'Cut_0001.png']);
      expect(leftIn(outbox()), isEmpty);
      expect(status(tester), isNot(AppText.strings.exHandOverDeclined));
    });

    testWidgets('a queue let go at that question says so', (tester) async {
      final handed = iosPickerPlaces(backedOut: everyTime);
      final state = await open(tester, 'ios');
      await imageTab(tester);
      await tapKey(tester, 'export-queue-add-button');

      final (whole: running) = await begun(
        tester,
        state.runQueue,
        () => handed.length == 1,
      );
      await tapKey(tester, 'hand-over-pending-discard');
      await ended(tester, running);

      expect(status(tester), AppText.strings.exHandOverDeclined);
      expect(leftIn(outbox()), isEmpty);
    });

    testWidgets('a run that is stopped hands nothing over and keeps nothing '
        '— and says no more than that it was stopped', (tester) async {
      final handed = iosPickerPlaces();
      late ExportDialogState state;
      final fake = FakeFfmpegProcess(
        onFrame: (framesSoFar) {
          if (framesSoFar >= 1) {
            state.cancelExport();
          }
        },
      );
      state = await open(
        tester,
        'ios',
        video: VideoExportService(
          processStarter: (executable, arguments) async => fake,
        ),
      );

      await tester.runAsync(state.export);
      await tester.pump();

      expect(handed, isEmpty);
      expect(leftIn(outbox()), isEmpty);
      // ↩️「partial video kept」, which is the sentence of a film written
      // where it was asked: here the part went with the outbox
      // (a-cancelled-movie-says-its-part-was-kept-where-it-was-thrown-away).
      expect(
        status(tester),
        AppText.strings.exCancelledAfter(AppText.strings.exFrameCount(1)),
      );
    });

    testWidgets('a run that fails hands nothing over and keeps nothing', (
      tester,
    ) async {
      final handed = iosPickerPlaces();
      final state = await open(
        tester,
        'ios',
        video: VideoExportService(
          processStarter: (executable, arguments) async =>
              FakeFfmpegProcess(exitCodeValue: 1),
        ),
      );

      await tester.runAsync(state.export);
      await tester.pump();

      expect(status(tester), startsWith(AppText.strings.exFailed('').trim()));
      expect(handed, isEmpty);
      expect(leftIn(outbox()), isEmpty);
    });

    group('🎯a folder with no path — Google Drive\'s, which Android\'s folder '
        'window lists — takes the outputs as its documents '
        '(handing-many-outputs-to-a-drive-folder-is-refused-on-android, the '
        'Galaxy Tab, 유저 2026-12-04: 「지금은 가능한걸 불가능하다고 '
        '닫아버리고있는거같아서」)', () {
      const noPath = ValueKey<String>('folder-no-path-dialog');
      late FakeDriveTree drive;

      setUp(() {
        drive = FakeDriveTree(Directory('${temp.path}/drive')..createSync());
        ProviderDocuments.debugChannel = drive.call;
      });

      tearDown(ProviderDocuments.debugReset);

      /// Android's folder window answering the Drive folder `Out`: how
      /// many times it opened.
      List<String?> driveFolderWindow() {
        AppStorage.debugAllFilesAccessOverride = true;
        final opened = <String?>[];
        FolderPicker.debugFolderPicker = ({String? initialDirectory}) async {
          opened.add(initialDirectory);
          return FolderGrant.providerDocument(
            drive.folder('Out'),
            kind: GrantKind.folder,
          );
        };
        return opened;
      }

      testWidgets('several outputs asked a Drive folder FIRST are made in the '
          'run\'s room and poured into it once made — with no window then, '
          'and nothing said of a path', (tester) async {
        final opened = driveFolderWindow();
        final state = await open(tester, 'android');
        await pickExportStill(tester, ExportStillFormat.png);

        await tester.runAsync(state.export);
        await tester.pump();

        expect(opened, hasLength(1), reason: 'asked once, before the run');
        expect(drive.holds, ['Out/Cut_0001.png', 'Out/Cut_0002.png']);
        expect(leftIn(outbox()), isEmpty);
        expect(find.byKey(noPath), findsNothing);
        expect(find.byKey(question), findsNothing);
        expect(status(tester), isNot(AppText.strings.exHandOverDeclined));
        expect(
          drive.standing(await filesShared(tester)),
          drive.holds,
          reason: '「공유」 hands on the documents',
        );
      });

      testWidgets('a queue of single files is poured into the Drive folder '
          'its one folder window answers', (tester) async {
        final opened = driveFolderWindow();
        final state = await twoSingleFiles(tester, 'android');

        await tester.runAsync(state.runQueue);
        await tester.pump();

        expect(opened, hasLength(1));
        expect(drive.holds, ['Out/Cut.png', 'Out/Cut_0001.png']);
        expect(leftIn(outbox()), isEmpty);
        expect(find.byKey(noPath), findsNothing);
      });

      testWidgets('🗣️a Drive that does not take them is ASKED about with its '
          'cause alone — 「그 위치가 파일을 받지 않았습니다」, not the provider\'s '
          'own error (유저 2026-12-04: 「그냥 원인만 심플하게」) — and 다시 '
          '고르기 opens the folder window again for what is left', (
        tester,
      ) async {
        final opened = driveFolderWindow();
        drive.refusesWrites = true;
        final state = await open(tester, 'android');
        await pickExportStill(tester, ExportStillFormat.png);

        final (whole: exporting) = await begun(
          tester,
          state.export,
          () => drive.calls.contains('writeDocument'),
        );
        expect(find.byKey(question), findsOneWidget);
        expect(
          find.textContaining(AppText.strings.placeRefused),
          findsOneWidget,
        );
        expect(
          find.textContaining(FakeDriveTree.writeError),
          findsNothing,
        );
        expect(
          namesOf(filesWrittenUnder(outbox())),
          ['Cut_0001.png', 'Cut_0002.png'],
          reason: 'nothing is let go unasked',
        );

        drive.refusesWrites = false;
        await tapKey(tester, 'hand-over-pending-pick-again');
        await ended(tester, exporting);

        expect(opened, hasLength(2));
        expect(drive.holds, ['Out/Cut_0001.png', 'Out/Cut_0002.png']);
        expect(leftIn(outbox()), isEmpty);
      });
    });
  });

  /// 🗣️a-finished-film-is-handed-to-another-app-Q1 (유저 2026-12-24): 「폰과
  /// 태블릿에만 둔다」 — of 「내보내기가 끝난 자리에 「공유」 버튼을 둘까요?」.
  group('「공유」 stands where an export ends, on a phone and a tablet', () {
    /// Shows the tab that writes ONE picture.
    Future<void> imageTab(WidgetTester tester) =>
        tapKey(tester, 'export-tab-image');

    Future<void> export(WidgetTester tester, ExportDialogState state) async {
      await tester.runAsync(state.export);
      await tester.pump();
    }

    for (final os in const ['windows', 'macos', 'linux']) {
      testWidgets('🚨$os has none', (tester) async {
        await open(tester, os);
        expect(shareButton, findsNothing);
      });
    }

    for (final os in const ['android', 'ios']) {
      testWidgets('$os: it stands from the first, off until a run has left '
          'something, and gives its place to Cancel for the length of one', (
        tester,
      ) async {
        folderWindowPlaces();
        final state = await open(tester, os);
        await pickExportStill(tester, ExportStillFormat.png);
        expect(shareLive(tester), isFalse);
        final place = tester.getRect(shareButton);

        // Made in the run's own zone: one made here is completed on the
        // test's clock, which stands still while a run goes.
        Completer<void>? held;
        state.debugHoldEachRun = () => (held = Completer<void>()).future;
        final (whole: exporting) = await begun(
          tester,
          state.export,
          () => held != null,
        );
        expect(shareButton, findsNothing);
        expect(
          tester
              .getRect(
                find.byKey(const ValueKey<String>('export-cancel-button')),
              )
              .right,
          place.right,
        );
        held!.complete();
        await ended(tester, exporting);

        expect(shareLive(tester), isTrue);
        expect(tester.getRect(shareButton), place);
      });

      testWidgets('🎯$os: every file of a run of several is shared, where the '
          'run wrote it', (tester) async {
        folderWindowPlaces();
        final state = await open(tester, os);
        await pickExportStill(tester, ExportStillFormat.png);
        await export(tester, state);

        expect(namesUnder(placed, await filesShared(tester)), [
          'Cut_0001.png',
          'Cut_0002.png',
        ]);
      });

      testWidgets('🎯$os: a queue\'s outputs are shared together, where its '
          'one window placed them', (tester) async {
        folderWindowPlaces();
        final state = await open(tester, os);
        await imageTab(tester);
        await tapKey(tester, 'export-queue-add-button');
        await tapKey(tester, 'export-queue-add-button');
        await tester.runAsync(state.runQueue);
        await tester.pump();

        expect(namesUnder(placed, await filesShared(tester)), [
          'Cut.png',
          'Cut_2.png',
        ]);
      });

      testWidgets('$os: a queue lets go of what the export before it left', (
        tester,
      ) async {
        folderWindowPlaces();
        final state = await open(tester, os);
        await pickExportStill(tester, ExportStillFormat.png);
        await export(tester, state);
        expect(shareLive(tester), isTrue);

        await imageTab(tester);
        await tapKey(tester, 'export-queue-add-button');
        await tapKey(tester, 'export-queue-add-button');
        await tester.runAsync(state.runQueue);
        await tester.pump();

        expect(namesUnder(placed, await filesShared(tester)), [
          'Cut.png',
          'Cut_2.png',
        ]);
      });
    }

    testWidgets('🚨iOS shares ONE file off the room it was made in — where '
        'its export picker put the copy is not the app\'s to read — and the '
        'next run lets go of it', (tester) async {
      iosPickerPlaces();
      final state = await open(tester, 'ios');
      await imageTab(tester);
      await export(tester, state);

      final first = (await filesShared(tester)).single;
      expect(fileNameOfPath(first), 'Cut.png');
      expect(filesWrittenUnder(outbox()), hasLength(1));
      expect(File(first).existsSync(), isTrue);

      await export(tester, state);
      expect(File(first).existsSync(), isFalse);
      expect(await filesShared(tester), hasLength(1));
    });

    /// Android's save window answering [grant] for a file it took.
    void saveWindowPlaces(FolderGrant grant) =>
        FolderPicker.debugFileExporter = ({
          required String sourcePath,
          String? suggestedName,
        }) async {
          if (grant.path case final path?) {
            moveFileOnto(sourcePath, path);
          }
          return grant;
        };

    testWidgets('Android shares ONE file where its save window put it', (
      tester,
    ) async {
      saveWindowPlaces(
        FolderGrant.granted(
          path: '${placed.path}/Cut (1).png',
          kind: GrantKind.file,
        ),
      );
      final state = await open(tester, 'android');
      await imageTab(tester);
      await export(tester, state);

      expect(namesUnder(placed, await filesShared(tester)), ['Cut (1).png']);
    });

    testWidgets('🎯Android: one put where there is no path — Google Drive — '
        'is shared as its document, and the room keeps none of it', (
      tester,
    ) async {
      const document = ProviderDocument(
        uri: 'content://drive/document/7',
        name: 'Cut.png',
      );
      saveWindowPlaces(
        const FolderGrant.providerDocument(document, kind: GrantKind.file),
      );
      final state = await open(tester, 'android');
      await imageTab(tester);
      await export(tester, state);

      expect(await filesShared(tester), [document.uri]);
      expect(leftIn(outbox()), isEmpty);
    });

    testWidgets('🚨a run let go at its window leaves nothing to share — nor '
        'what the run before it left', (tester) async {
      final handed = iosPickerPlaces();
      final state = await open(tester, 'ios');
      await imageTab(tester);
      await export(tester, state);
      expect(shareLive(tester), isTrue);

      final again = iosPickerPlaces(backedOut: everyTime);
      final (whole: exporting) = await begun(
        tester,
        state.export,
        () => again.length == 1,
      );
      await tapKey(tester, 'hand-over-pending-discard');
      await ended(tester, exporting);

      expect(handed, hasLength(1));
      expect(shareLive(tester), isFalse);
      expect(leftIn(outbox()), isEmpty);
    });

    testWidgets('a window backed out of before a run runs nothing, and the '
        'last run\'s files are still there to share', (tester) async {
      folderWindowPlaces();
      final state = await open(tester, 'android');
      await pickExportStill(tester, ExportStillFormat.png);
      await export(tester, state);

      folderWindowPlaces(backedOut: everyTime);
      await export(tester, state);

      expect(await filesShared(tester), hasLength(2));
    });

    testWidgets('the window that does not open is said — and one is not '
        'opened with a file that is gone', (tester) async {
      folderWindowPlaces();
      final state = await open(tester, 'android');
      await pickExportStill(tester, ExportStillFormat.png);
      await export(tester, state);
      final notOpened = find.text(AppText.strings.noticeShareDidNotOpen);
      final tooMany = find.text(AppText.strings.noticeShareTooMany);

      expect(await filesShared(tester), hasLength(2));
      expect(notOpened, findsNothing);
      expect(tooMany, findsNothing);
      await filesShared(tester, answer: ShareAnswer.refused);
      expect(notOpened, findsOneWidget);
      await filesShared(tester, answer: ShareAnswer.tooMany);
      expect(tooMany, findsOneWidget);
      expect(notOpened, findsNothing);

      File('${placed.path}/Cut_0002.png').deleteSync();
      expect(await filesShared(tester), isEmpty);
      expect(notOpened, findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('a digital sheet is shared with the ink folder beside it', (
      tester,
    ) async {
      AppExport.settings.value = AppExportSettings(
        lastSpecs: const ExportTabSpecs(
          cels: CelsExportSpec(
            kinds: {ExportCelKind.timesheet},
            sheetFormat: ExportTimesheetFormat.xdts,
            sheetInk: true,
            xdtsHalves: {XdtsSheetHalf.douga},
          ),
        ),
      );
      folderWindowPlaces();
      final state = await open(tester, 'android');
      await tapKey(tester, 'export-tab-cels');
      await export(tester, state);

      expect(namesUnder(placed, await filesShared(tester)), [
        '_TSCut_douga_ts.xdts',
        '_TSCut_xdts/1.png',
        '_TSCut_xdts/config.ini',
      ]);
    });
  });

  group('the order line beside Export says which this export takes', () {
    testWidgets('a desktop asks first, several or one — and warns of nothing: '
        'its folder window lists the Drive its client keeps on disk', (
      tester,
    ) async {
      await open(tester, 'windows');
      expect(orderLine(tester), AppText.strings.exOrderAsksFirst);
      await pickExportStill(tester, ExportStillFormat.png);
      expect(orderLine(tester), AppText.strings.exOrderAsksFirst);
    });

    // iOS's folder window will not open a Drive folder; Android's lists
    // Drive, and several outputs are poured into its folder
    // (handing-many-outputs-to-a-drive-folder-is-refused-on-android — the
    // Galaxy Tab, 유저 2026-12-04: 「지금은 가능한걸 불가능하다고
    // 닫아버리고있는거같아서」).
    for (final (os, offDrive) in const [
      ('ios', true),
      ('android', false),
    ]) {
      testWidgets('$os: one file afterwards, several a folder first — and '
          'the line says Google Drive cannot be chosen where its folder '
          'window cannot reach it (H112-Q2, 유저 2026-11-30: 「…드라이브에 '
          '못내보냅니다 이런식으로? 메시지는 맡길게」)', (tester) async {
        await open(tester, os);
        expect(
          orderLine(tester),
          AppText.strings.exOrderAsksAfter,
          reason: 'the tab opens on a video — one file',
        );

        await pickExportStill(tester, ExportStillFormat.png);
        expect(
          orderLine(tester),
          offDrive
              ? AppText.strings.exOrderAsksFirstOffDrive
              : AppText.strings.exOrderAsksFirst,
        );

        await tester.tap(
          find.byKey(const ValueKey<String>('export-tab-image')),
        );
        await tester.pump();
        expect(orderLine(tester), AppText.strings.exOrderAsksAfter);
      });
    }

    testWidgets('the COUNT decides, not the format: stills trimmed to one '
        'frame are one file, and Android asks afterwards', (tester) async {
      await open(tester, 'android');
      await pickExportStill(tester, ExportStillFormat.png);
      expect(orderLine(tester), AppText.strings.exOrderAsksFirst);

      await tester.typeExportRange(inFrame: '2');
      expect(orderLine(tester), AppText.strings.exOrderAsksAfter);
    });

    test('the warning is written in every language the app speaks', () {
      final english = AppStrings.of(AppLanguage.en);
      for (final language in AppLanguage.values) {
        final strings = AppStrings.of(language);
        expect(
          strings.exOrderAsksFirstOffDrive,
          startsWith(strings.exOrderAsksFirst),
          reason: 'the order first, in ${language.name}',
        );
        if (language != AppLanguage.en) {
          expect(
            strings.exOrderAsksFirstOffDrive,
            isNot(english.exOrderAsksFirstOffDrive),
            reason: 'in ${language.name}',
          );
        }
      }
    });
  });
}
