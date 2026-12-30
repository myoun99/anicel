import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_section_defaults.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/native/qa_image_encoder.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/photoshop/psd_reader.dart';
import 'package:anicel/src/ui/export/export_plan.dart'
    show sanitizeExportFileComponent;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/menu/editor_top_strip.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show saveAsImageActionId;
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/app_window.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/png_chunks.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/settle_async.dart';

/// 🗣️backlog-21 (유저 08-13): 「다른이름으로 저장으로 csp처럼 현재 보이는대로
/// png나 jpg 이런식으로 저장하게하고싶어. 물론 캔버스영역으로 클립하는건
/// 당연」 — Q7 (09-30): 「내보내기 「이미지」와 같은 깨끗한 한 장」, Q1
/// (10-08): 「「다른 이름으로 저장」에 둘째 단 — 프로젝트(.anicel) · PNG ·
/// JPG」 — and I-117-Q1 (10-21) the export window's four new formats after
/// them: 「넷 다 넣음」 — F-335 (10-10): 「다른이름저장의 png, 형식 기본값 RGB의
/// 배경흰색으로」 — taken back for the PNG by F-371 (10-16): 「그냥 저번처럼
/// RGBA 고정으로」 · 「바탕 앱에서 설정한 캔버스 색 따라감. 캔버스색이 없으면
/// 투명인거고 그런식」 — and for the JPG with it: 「jpg도 바탕 흰색고정말고
/// 용지색으로 가자. 없음같은 투명한상황에서만 흰색으로 하고」.
///
/// The picture is the image tab's own (`writeFrameImage`), so what is pinned
/// here is the road to it: where it is chosen, what it is asked, what it
/// writes, what the windows say on the way — and that the project stays
/// the file it was.
void main() {
  late Directory folder;

  setUp(() {
    // The straight road — a save window that answers with a path, written
    // where it said — wherever this runs. A Mac asks the same window and
    // writes there too (the tests below), and the iPad's road is the last
    // test's. (The macOS CI runner, 2026-10-15:
    // three tests waited on a picker nobody answered — a Mac took the
    // iPad's road then, board mac-one-file-hand-over-still-makes-first.)
    FolderPicker.debugOperatingSystem = 'windows';
    folder = Directory.systemTemp.createTempSync('save-as-picture');
    deleteAfterSessionEnds(folder);
  });

  Future<EditorTopStrip> pumpApp(
    WidgetTester tester, {
    Project? project,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(initialProject: project ?? createDefaultProject()),
      ),
    );
    await tester.pumpAndSettle();
    return tester.widget<EditorTopStrip>(find.byType(EditorTopStrip));
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey<String>(key)));
    await tester.pumpAndSettle();
  }

  Future<void> openSaveAs(WidgetTester tester) async {
    await tapKey(tester, 'top-strip-project-button');
    await tapKey(tester, 'menu-file-save-as-format');
  }

  Future<void> pressRow(WidgetTester tester, String key) async {
    await openSaveAs(tester);
    await tester.tap(find.byKey(ValueKey<String>(key)));
    await tester.pump();
  }

  bool noWindowUp() => find.byType(AppWindow).evaluate().isEmpty;

  /// The default project on a small canvas, its cut holding an adjustment
  /// row 「FX」 — whose filter no row of a PSD holds, so a PSD of it leaves
  /// that out.
  Project aCutWithAnAdjustment() {
    final bare = createDefaultProject();
    final track = bare.tracks.single;
    final cut = track.cuts.single;
    return bare.copyWith(
      tracks: [
        track.copyWith(
          cuts: [
            cut.copyWith(
              canvasSize: const CanvasSize(width: 64, height: 48),
              layers: [
                ...cut.layers,
                createAdjustmentLayer(id: const LayerId('fx'), name: 'FX'),
              ],
            ),
          ],
        ),
      ],
    );
  }

  /// The save labels that reached the screen, in the order they first did,
  /// and whether any window stood — while the work runs on the real clock
  /// (a picture is drawn and written by real IO, whose continuations only a
  /// pump drains) until [done].
  Future<({List<String> labels, bool windowStood})> watchUntil(
    WidgetTester tester,
    bool Function() done,
  ) async {
    final strings = AppText.strings;
    final words = [strings.savePrepareRunning, strings.saveProgressRunning];
    final labels = <String>[];
    var windowStood = false;
    await settleAsync(
      tester,
      done,
      beat: const Duration(milliseconds: 10),
      step: const Duration(milliseconds: 16),
      everyFrame: () {
        for (final word in words) {
          if (!labels.contains(word) &&
              find.text(word).evaluate().isNotEmpty) {
            labels.add(word);
          }
        }
        windowStood |= !noWindowUp();
      },
    );
    return (labels: labels, windowStood: windowStood);
  }

  /// [bytes] decoded: its size, and the RGBA of each of [points].
  Future<({int width, int height, List<List<int>> rgba})?> pixelsOf(
    WidgetTester tester,
    Uint8List bytes,
    List<(int, int)> points,
  ) => tester.runAsync(() async {
    final codec = await ui.instantiateImageCodec(bytes);
    final image = (await codec.getNextFrame()).image;
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final picture = (
      width: image.width,
      height: image.height,
      rgba: [
        for (final (x, y) in points)
          data!.buffer.asUint8List((y * image.width + x) * 4, 4).toList(),
      ],
    );
    image.dispose();
    return picture;
  });

  /// The RGBA at the canvas's middle — off the dab, and inside the camera's
  /// frame, round which an open eye dims the picture (F-547) — so the paper
  /// and what the file stands it on are all there is — of the picture Save As
  /// writes as [format] once [session]'s paper is [paper]. Read back by the
  /// `image` package, by the file's name, so every format Save As writes is
  /// read one way — Flutter's own decoder reads neither TGA nor TIFF.
  Future<List<int>> middleOn(
    WidgetTester tester,
    EditorSessionManager session,
    ExportStillFormat format,
    ProjectBackground paper,
  ) async {
    session.projectSettings.setProjectBackground(paper);
    final canvas = session.requireActiveCut.canvasSize;
    final target =
        '${folder.path}${Platform.pathSeparator}'
        '${paper.argb}-${paper.none}.${format.fileExtension}';
    FolderPicker.debugSaveDestinationPicker = ({
      required String suggestedName,
      String? initialDirectory,
    }) async => FolderGrant.granted(path: target, kind: GrantKind.file);
    await pressRow(tester, 'menu-${saveAsImageActionId(format)}');
    await watchUntil(tester, () => File(target).existsSync() && noWindowUp());
    final picture = img.decodeNamedImage(
      target,
      File(target).readAsBytesSync(),
    )!;
    final middle = picture.getPixel(canvas.width ~/ 2, canvas.height ~/ 2);
    return [
      for (final channel in [middle.r, middle.g, middle.b, middle.a])
        channel.toInt(),
    ];
  }

  testWidgets('「다른 이름으로 저장」 opens a second level of eight — the '
      'project, then the image tab\'s formats in its order: PNG, JPG, '
      'F-716\'s PSD and I-117-Q1\'s BMP, TGA, TIFF, WEBP — and runs nothing '
      'itself', (tester) async {
    await pumpApp(tester);
    await tapKey(tester, 'top-strip-project-button');
    const rows = [
      'menu-file-save-as',
      'menu-file-save-as-png',
      'menu-file-save-as-jpg',
      'menu-file-save-as-psd',
      'menu-file-save-as-bmp',
      'menu-file-save-as-tga',
      'menu-file-save-as-tiff',
      'menu-file-save-as-webp',
    ];
    for (final row in rows) {
      expect(
        find.byKey(ValueKey<String>(row)),
        findsNothing,
        reason: '$row waits one level in',
      );
    }
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('menu-file-save-as-format')),
        matching: find.text(AppText.strings.saveAsTitle),
      ),
      findsOneWidget,
    );

    await tapKey(tester, 'menu-file-save-as-format');

    final tops = [
      for (final row in rows)
        tester.getTopLeft(find.byKey(ValueKey<String>(row))).dy,
    ];
    expect([...tops]..sort(), tops, reason: 'the project first, as asked');
    for (final label in [
      'Project (.anicel)',
      'PNG',
      'JPG',
      'PSD',
      'BMP',
      'TGA',
      'TIFF',
      'WEBP',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(noWindowUp(), isTrue, reason: 'the door opened a level, no more');
  });

  testWidgets('Ctrl+Shift+S still opens the PROJECT\'s save window', (
    tester,
  ) async {
    final asked = <String>[];
    FolderPicker.debugSaveDestinationPicker = ({
      required String suggestedName,
      String? initialDirectory,
    }) async {
      asked.add(suggestedName);
      return const FolderGrant.cancelled();
    };
    await pumpApp(tester);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();

    expect(asked, hasLength(1));
    expect(asked.single, endsWith('.anicel'));
  });

  testWidgets('🚨PNG: the frame under the playhead, the canvas\'s size, on '
      'its paper, written where it was put — and the project stays the file '
      'it was', (
    tester,
  ) async {
    final strip = await pumpApp(tester);
    final session = strip.projects.active;
    drawOnCurrentFrame(session);
    final canvas = session.requireActiveCut.canvasSize;
    final camera = session.camera.cameraFrameSize;
    expect(
      (camera.width, camera.height),
      isNot((canvas.width, canvas.height)),
      reason: '⛔premise: a camera-sized picture would be told apart',
    );
    final pathBefore = session.projectFile.path;
    final asked = <String>[];
    final target = '${folder.path}${Platform.pathSeparator}frame.png';
    FolderPicker.debugSaveDestinationPicker = ({
      required String suggestedName,
      String? initialDirectory,
    }) async {
      asked.add(suggestedName);
      return FolderGrant.granted(path: target, kind: GrantKind.file);
    };

    await pressRow(tester, 'menu-file-save-as-png');
    final watched = await watchUntil(
      tester,
      () => File(target).existsSync() && noWindowUp(),
    );

    final cutName = session.requireActiveCut.name;
    expect(
      cutName,
      isNot(session.repository.requireProject().name),
      reason: '⛔premise: the cut\'s name is told apart from the project\'s',
    );
    expect(asked, [
      '${sanitizeExportFileComponent(cutName)}.png',
    ], reason: 'F-404: named as the export window\'s image is — after its cut');
    final bytes = File(target).readAsBytesSync();
    expect(bytes.sublist(1, 4), 'PNG'.codeUnits, reason: 'a PNG file');
    expect(
      pngColourTypeOf(bytes),
      6,
      reason: 'F-371: 「RGBA 고정으로」 — the alpha channel is back',
    );
    final picture = await pixelsOf(tester, bytes, [
      (10, 10),
      (canvas.width ~/ 2, canvas.height ~/ 2),
    ]);
    expect(
      (picture!.width, picture.height),
      (canvas.width, canvas.height),
      reason: 'the canvas, not the camera, and no pasteboard',
    );
    expect(
      picture.rgba.first.take(3),
      everyElement(lessThan(200)),
      reason: 'the dab is in it',
    );
    expect(
      picture.rgba.last,
      [255, 255, 255, 255],
      reason: 'F-371: on the paper — and a new project\'s paper is white',
    );
    expect(watched.labels, [
      AppText.strings.saveProgressRunning,
    ], reason: 'a save window answers with a path: the write IS the save');
    expect(
      session.projectFile.path,
      pathBefore,
      reason: 'a picture is a copy — never where the project saves from now',
    );
  });

  testWidgets('🚨F-371: the PNG stands on the paper the canvas shows — its '
      'colour, its alpha, and nothing where the paper is absent', (
    tester,
  ) async {
    final strip = await pumpApp(tester);
    final session = strip.projects.active;
    drawOnCurrentFrame(session);
    Future<List<int>> png(ProjectBackground paper) =>
        middleOn(tester, session, ExportStillFormat.png, paper);

    expect(
      await png(const ProjectBackground.color(0xFF2040C0)),
      [0x20, 0x40, 0xC0, 0xFF],
      reason: '「앱에서 설정한 캔버스 색 따라감」',
    );
    expect(
      await png(const ProjectBackground.color(0xFF2040C0, none: true)),
      [0, 0, 0, 0],
      reason: '「캔버스색이 없으면 투명」',
    );
    expect(
      (await png(const ProjectBackground.color(0x80FFFFFF)))[3],
      0x80,
      reason: 'a thinned paper keeps its alpha in the file',
    );
  });

  testWidgets('🚨I-117-Q1: BMP, TGA, TIFF and WEBP are written as their rows '
      'say, on the paper as the PNG is — its colour, and nothing where the '
      'paper is absent', (tester) async {
    // A small canvas: the eight pictures go through writers the engine
    // has none of, which walk every pixel in Dart, and under a busy
    // machine's eighteen suites one WEBP at the default canvas outwaited
    // the wait (2026-10-22). What is pinned is the paper at the middle,
    // which a canvas of any size has.
    final bare = createDefaultProject();
    final track = bare.tracks.single;
    final strip = await pumpApp(
      tester,
      project: bare.copyWith(
        tracks: [
          track.copyWith(
            cuts: [
              track.cuts.single.copyWith(
                canvasSize: const CanvasSize(width: 64, height: 48),
              ),
            ],
          ),
        ],
      ),
    );
    final session = strip.projects.active;
    drawOnCurrentFrame(session);

    for (final format in [
      ExportStillFormat.bmp,
      ExportStillFormat.tga,
      ExportStillFormat.tiff,
      ExportStillFormat.webp,
    ]) {
      expect(
        await middleOn(
          tester,
          session,
          format,
          const ProjectBackground.color(0xFF2040C0),
        ),
        [0x20, 0x40, 0xC0, 0xFF],
        reason: '$format: 「앱에서 설정한 캔버스 색 따라감」',
      );
      expect(
        await middleOn(
          tester,
          session,
          format,
          const ProjectBackground.color(0xFF2040C0, none: true),
        ),
        [0, 0, 0, 0],
        reason: '$format: 「캔버스색이 없으면 투명」',
      );
    }
  });

  testWidgets('🚨F-716: a PSD is the image tab\'s — the cut\'s rows apart — '
      'and once it is where it was put it says what it left out, as the '
      'export window does; the project stays the file it was', (
    tester,
  ) async {
    // 🗣️F-716 (유저 2026-12-16): 「다른이름저장에 psd도 추가」. A flat
    // picture says nothing: the tests above wait for no window once their
    // file is written, and would wait out the clock on a notice.
    final strip = await pumpApp(tester, project: aCutWithAnAdjustment());
    final session = strip.projects.active;
    drawOnCurrentFrame(session);
    final inked = session.requireActiveCut.layers
        .singleWhere(
          (layer) =>
              layer.id ==
              session.editingCanvas.activeBrushEditorSelection!.layerId,
        )
        .name;
    final pathBefore = session.projectFile.path;
    final target = '${folder.path}${Platform.pathSeparator}frame.psd';
    FolderPicker.debugSaveDestinationPicker = ({
      required String suggestedName,
      String? initialDirectory,
    }) async => FolderGrant.granted(path: target, kind: GrantKind.file);
    final notice = find.byKey(const ValueKey<String>('export-left-out-notice'));

    await pressRow(
      tester,
      'menu-${saveAsImageActionId(ExportStillFormat.psd)}',
    );
    await watchUntil(
      tester,
      () => File(target).existsSync() && notice.evaluate().isNotEmpty,
    );

    final read = readPsdDocument(File(target).readAsBytesSync());
    expect(
      [
        for (final row in read.layers)
          if (row.role == PsdLayerRole.raster) row.name,
      ],
      contains(inked),
      reason: 'the inked row is a row of the file, not a flat picture',
    );
    expect(
      find.descendant(
        of: notice,
        matching: find.text(AppText.strings.exLeftOutOfTheFile),
      ),
      findsOneWidget,
      reason: 'the export window\'s own sentence',
    );
    expect(find.descendant(of: notice, matching: find.text('FX')), findsOne);
    expect(
      session.projectFile.path,
      pathBefore,
      reason: 'a copy — never where the project saves from now',
    );
  });

  testWidgets('🚨F-371: the JPG stands on the paper too — its colour, and '
      'white where the paper is absent or thin, as a file with no alpha '
      'can only show it', (tester) async {
    final strip = await pumpApp(tester);
    final session = strip.projects.active;
    drawOnCurrentFrame(session);
    Future<List<int>> jpg(ProjectBackground paper) async =>
        (await middleOn(tester, session, ExportStillFormat.jpg, paper))
            .take(3)
            .toList();
    // A JPEG's flat colour comes back within a few levels of what it was.
    List<Matcher> near(List<int> rgb) => [
      for (final channel in rgb) closeTo(channel, 6),
    ];

    expect(
      await jpg(const ProjectBackground.color(0xFF2040C0)),
      near([0x20, 0x40, 0xC0]),
      reason: '「jpg도 바탕 흰색고정말고 용지색으로」',
    );
    expect(
      await jpg(const ProjectBackground.color(0xFF2040C0, none: true)),
      near([0xFF, 0xFF, 0xFF]),
      reason: '「없음같은 투명한상황에서만 흰색으로」',
    );
    expect(
      await jpg(const ProjectBackground.color(0x80000000)),
      near([0x80, 0x80, 0x80]),
      reason: 'a thinned paper lets the white through as much as it is thin',
    );
  });

  testWidgets('JPG writes a JPEG of the same frame at the canvas\'s size', (
    tester,
  ) async {
    final strip = await pumpApp(tester);
    final session = strip.projects.active;
    drawOnCurrentFrame(session);
    final canvas = session.requireActiveCut.canvasSize;
    final asked = <String>[];
    final target = '${folder.path}${Platform.pathSeparator}frame.jpg';
    FolderPicker.debugSaveDestinationPicker = ({
      required String suggestedName,
      String? initialDirectory,
    }) async {
      asked.add(suggestedName);
      return FolderGrant.granted(path: target, kind: GrantKind.file);
    };

    await pressRow(tester, 'menu-file-save-as-jpg');
    await watchUntil(tester, () => File(target).existsSync() && noWindowUp());

    expect(asked.single, endsWith('.jpg'));
    final bytes = File(target).readAsBytesSync();
    expect(bytes.sublist(0, 2), [0xFF, 0xD8], reason: 'a JPEG file');
    final picture = await pixelsOf(tester, bytes, [
      (10, 10),
      (canvas.width ~/ 2, canvas.height ~/ 2),
    ]);
    expect((picture!.width, picture.height), (canvas.width, canvas.height));
    expect(
      picture.rgba.last.take(3),
      everyElement(greaterThan(230)),
      reason: 'on the paper — and a new project\'s paper is white',
    );
    expect(
      picture.rgba.first.take(3),
      everyElement(lessThan(200)),
      reason: 'and the dab is in it',
    );
  });

  testWidgets('⛔a picture with no bytes to write fails — the window goes, '
      'and a notice says why', (tester) async {
    QaImageEncoder.debugForceRefusal = true;
    addTearDown(() => QaImageEncoder.debugForceRefusal = false);
    final target = '${folder.path}${Platform.pathSeparator}frame.jpg';
    FolderPicker.debugSaveDestinationPicker = ({
      required String suggestedName,
      String? initialDirectory,
    }) async => FolderGrant.granted(path: target, kind: GrantKind.file);
    final strip = await pumpApp(tester);
    final session = strip.projects.active;
    final said = find.text(AppText.strings.exNothingInFrame);

    // What the row runs, when the encoder refuses the picture.
    unawaited(
      saveFrameAsImage(
        tester.element(find.byType(EditorTopStrip)),
        session,
        ExportStillFormat.jpg,
      ),
    );
    await tester.pump();
    await watchUntil(tester, () => said.evaluate().isNotEmpty);

    expect(said, findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('save-progress-dialog')),
      findsNothing,
      reason: 'the window goes',
    );
    expect(File(target).existsSync(), isFalse);
  });

  testWidgets('🚨and the file that stood where a picture could not be '
      'written stands there still', (tester) async {
    QaImageEncoder.debugForceRefusal = true;
    addTearDown(() => QaImageEncoder.debugForceRefusal = false);
    final there = File('${folder.path}/mine.jpg')..writeAsStringSync('mine');
    FolderPicker.debugSaveDestinationPicker = ({
      required String suggestedName,
      String? initialDirectory,
    }) async => FolderGrant.granted(path: there.path, kind: GrantKind.file);
    final strip = await pumpApp(tester);
    unawaited(
      saveFrameAsImage(
        tester.element(find.byType(EditorTopStrip)),
        strip.projects.active,
        ExportStillFormat.jpg,
      ),
    );
    await tester.pump();
    final said = find.text(AppText.strings.exNothingInFrame);
    await watchUntil(tester, () => said.evaluate().isNotEmpty);

    expect(said, findsOneWidget);
    expect(there.readAsStringSync(), 'mine');
  });

  group('a row that cannot write is dim — nothing fails only once it is '
      'pressed', () {
    PanelFlyoutItem rowOf(
      EditorTopStrip strip,
      WidgetTester tester,
      String action,
    ) => strip
        .menuRows(tester.element(find.byType(EditorTopStrip)))
        .singleWhere((row) => row.shortcuts.contains(action));

    testWidgets('off a cut, every picture — as Export is — and the project '
        'is still saved as', (tester) async {
      final strip = await pumpApp(tester);
      strip.projects.active.selectGlobalFrame(500);
      await tester.pump();
      expect(
        strip.projects.active.activeCutOrNull,
        isNull,
        reason: '⛔premise: the playhead is parked in the gap',
      );

      for (final action in [
        'file-save-as-png',
        'file-save-as-jpg',
        'file-save-as-bmp',
        'file-save-as-tga',
        'file-save-as-tiff',
        'file-save-as-webp',
      ]) {
        expect(rowOf(strip, tester, action).enabled, isFalse, reason: action);
      }
      expect(rowOf(strip, tester, 'file-export').enabled, isFalse);
      expect(rowOf(strip, tester, 'file-save-as').enabled, isTrue);
    });
  });

  testWidgets('🎯a Mac asks its save window first, as here — the picture '
      'lands where it said with nothing beside it, and the write IS the save '
      '(F-221 ③)', (tester) async {
    FolderPicker.debugOperatingSystem = 'macos';
    final strip = await pumpApp(tester);
    final session = strip.projects.active;
    drawOnCurrentFrame(session);
    final target = '${folder.path}${Platform.pathSeparator}frame.png';
    FolderPicker.debugSaveDestinationPicker = ({
      required String suggestedName,
      String? initialDirectory,
    }) async => FolderGrant.granted(path: target, kind: GrantKind.file);

    await pressRow(tester, 'menu-file-save-as-png');
    final watched = await watchUntil(
      tester,
      () => File(target).existsSync() && noWindowUp(),
    );

    expect(File(target).readAsBytesSync().sublist(1, 4), 'PNG'.codeUnits);
    expect(folder.listSync(), hasLength(1), reason: 'nothing beside it');
    expect(watched.labels, [
      AppText.strings.saveProgressRunning,
    ], reason: 'no picker after it to back out of: SAVING, never READY');
  });

  testWidgets('🚨nothing is made around the place a Mac\'s save window '
      'answered — that path is all its sandbox lets the app touch (H112-Q5: '
      'written there straight)', (tester) async {
    FolderPicker.debugOperatingSystem = 'macos';
    final strip = await pumpApp(tester);
    drawOnCurrentFrame(strip.projects.active);
    // The window always answers in a folder that stands. One that does not
    // stands in for the sandbox's refusal: a writer that made the folder
    // its picture is written in would be seen making it.
    final gone = '${folder.path}${Platform.pathSeparator}gone';
    FolderPicker.debugSaveDestinationPicker = ({
      required String suggestedName,
      String? initialDirectory,
    }) async => FolderGrant.granted(
      path: '$gone${Platform.pathSeparator}frame.png',
      kind: GrantKind.file,
    );
    final said = find.text(AppText.strings.commonNotice);

    await pressRow(tester, 'menu-file-save-as-png');
    await watchUntil(tester, () => said.evaluate().isNotEmpty);

    expect(said, findsOneWidget, reason: '⛔premise: the write was refused');
    expect(Directory(gone).existsSync(), isFalse);
  });

  testWidgets('🚨where the picker PLACES it (iPad), the write says it is '
      'getting READY, and no window follows the picker — the order Save As '
      'keeps', (tester) async {
    FolderPicker.debugOperatingSystem = 'ios';
    final pickerOpened = Completer<void>();
    final letPickerAnswer = Completer<FolderGrant>();
    Uint8List? offered;
    FolderPicker.debugFileExporter = ({
      required String sourcePath,
      String? suggestedName,
    }) {
      offered = File(sourcePath).readAsBytesSync();
      pickerOpened.complete();
      return letPickerAnswer.future;
    };
    final strip = await pumpApp(tester);
    final session = strip.projects.active;
    drawOnCurrentFrame(session);

    await pressRow(tester, 'menu-file-save-as-png');
    final beforePicker = await watchUntil(
      tester,
      () => pickerOpened.isCompleted,
    );

    expect(pickerOpened.isCompleted, isTrue, reason: '⛔premise');
    expect(
      offered!.sublist(1, 4),
      'PNG'.codeUnits,
      reason: 'what the picker was offered IS the picture',
    );
    expect(beforePicker.labels, [
      AppText.strings.savePrepareRunning,
    ], reason: '🚨nothing is saved yet — backing out still drops the file');

    letPickerAnswer.complete(
      FolderGrant.granted(
        path: '${folder.path}/frame.png',
        kind: GrantKind.file,
      ),
    );
    var rounds = 0;
    final afterPicker = await watchUntil(tester, () => (rounds += 1) > 30);
    expect(
      afterPicker.windowStood,
      isFalse,
      reason: '🗣️no window follows the picker to say 「Saved」: no wait '
          'window says its work is over (11-05)',
    );
  });

  testWidgets('⛔a PSD whose picker was backed out of (iPad) says nothing it '
      'left out — written for the picker, it was handed to no one (F-716)', (
    tester,
  ) async {
    FolderPicker.debugOperatingSystem = 'ios';
    final pickerOpened = Completer<void>();
    final letPickerAnswer = Completer<FolderGrant>();
    late String offered;
    FolderPicker.debugFileExporter = ({
      required String sourcePath,
      String? suggestedName,
    }) {
      offered = sourcePath;
      pickerOpened.complete();
      return letPickerAnswer.future;
    };
    final strip = await pumpApp(tester, project: aCutWithAnAdjustment());
    drawOnCurrentFrame(strip.projects.active);

    await pressRow(
      tester,
      'menu-${saveAsImageActionId(ExportStillFormat.psd)}',
    );
    await watchUntil(tester, () => pickerOpened.isCompleted);
    expect(
      pickerOpened.isCompleted,
      isTrue,
      reason: '⛔premise: the PSD, and what it left out, were written first',
    );

    letPickerAnswer.complete(const FolderGrant.cancelled());
    // Backed out of, it is asked 「다시 고르기 · 버리기」 (F-221-Q6), and let
    // go the file written for the picker goes — the save is over then — and
    // a notice it ran into would stand by a beat later.
    final discard = find.byKey(
      const ValueKey<String>('hand-over-pending-discard'),
    );
    await watchUntil(tester, () => discard.evaluate().isNotEmpty);
    await tester.tap(discard);
    await tester.pump();
    await watchUntil(tester, () => !File(offered).existsSync());
    expect(
      File(offered).existsSync(),
      isFalse,
      reason: '⛔premise: the save ran to its end',
    );
    var rounds = 0;
    await watchUntil(tester, () => (rounds += 1) > 30);
    expect(
      find.byKey(const ValueKey<String>('export-left-out-notice')),
      findsNothing,
    );
  });
}
