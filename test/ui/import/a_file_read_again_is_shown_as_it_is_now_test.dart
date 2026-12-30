import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/dirty_region.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/import/import_destination.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/media_reference.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/transform_pose.dart';
import 'package:anicel/src/services/brush_stroke_blend.dart'
    show bitmapSurfaceRegionPixels;
import 'package:anicel/src/services/media/video_decode_worker.dart';
import 'package:anicel/src/services/pdf/pdf_render_service.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/import/read_media_again.dart';
import 'package:anicel/src/ui/media/media_pool_panel.dart';
import 'package:anicel/src/ui/media/media_viewer_tab_host.dart';
import 'package:anicel/src/ui/sheet/sheet_image_cache.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timesheet_tab_host.dart';

import '../../helpers/fake_pdf_document.dart';
import '../../helpers/fake_video_backend.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/staged_carry.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️I-205 (유저 2026-12-09 「레이어의 참조버튼에 전처럼 래스터라이즈버튼
/// 되돌리고, 거기에 추가로 갱신버튼」) and its Q1 (「품기에선 「원본에서 다시
/// 품기」」): a file read again is shown as it is now — a file the pool
/// carries carried anew from its original, one it points at read anew by
/// every reader that kept what it read — and every reference row showing it
/// drawn from it again, the press one undo step.
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-read-again');
  });
  tearDown(() => deleteTempQuietly(tempDir));

  Future<bool> settle(WidgetTester tester, bool Function() until) =>
      settleAsync(tester, until, step: const Duration(milliseconds: 50));

  const red = 0xFF0000FF;
  const blue = 0x0000FFFF;
  const redPixel = [0xFF, 0, 0, 0xFF];
  const bluePixel = [0, 0, 0xFF, 0xFF];
  const window = ValueKey<String>('media-read-again-progress');

  /// The RGBA in the middle of the canvas on [row]'s cel, in the open cut.
  List<int> middleOf(EditorSessionManager session, LayerId row) {
    final cut = session.requireActiveCut;
    final layer = cut.layers.firstWhere((layer) => layer.id == row);
    final cel = session.renderCaches.brushFrameStore.bakedSurfaceOrNull(
      session.brushFrameKeyForCut(
        cut,
        row,
        PictureId.first(layer.frames.single.id),
      ),
    )!;
    return bitmapSurfaceRegionPixels(
      cel,
      DirtyRegion.fromXYWH(
        x: cut.canvasSize.width ~/ 2,
        y: cut.canvasSize.height ~/ 2,
        width: 1,
        height: 1,
      ),
    );
  }

  /// `bg.png` — red, 8×8 — placed as a reference row of the open cut,
  /// [carried] or pointed at; then the file on disk turns blue, 16×16.
  Future<({String path, LayerId row})> place(
    WidgetTester tester,
    EditorSessionManager session, {
    required bool carried,
  }) async {
    final path = normalizedMediaPath(
      (await tester.runAsync(() => writeSolidPng(tempDir, 'bg.png', rgba: red)))!,
    );
    expect(
      await tester.runAsync(
        () => session.importDoors.importImageFile(
          path: path,
          destination: ImportDestination.activeCutLayer,
          copyIntoProject: carried,
        ),
      ),
      isTrue,
      reason: 'premise: the row is placed',
    );
    final row = session.requireActiveCut.layers
        .firstWhere((layer) => layer.mediaReference?.assetPath == path)
        .id;
    await tester.runAsync(
      () => writeSolidPng(tempDir, 'bg.png', rgba: blue, width: 16, height: 16),
    );
    return (path: path, row: row);
  }

  /// A context under an app, for the press's windows.
  Future<BuildContext> hosted(WidgetTester tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (built) {
            context = built;
            return const SizedBox.expand();
          },
        ),
      ),
    );
    return context;
  }

  CanvasSize pictureOf(EditorSessionManager session, LayerId row) =>
      session.layerById(row)!.mediaReference!.pictureSize;

  testWidgets('a still row its file is POINTED AT is drawn from the file as '
      'it is now — behind the wait window, as ONE undo step', (tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final (:path, :row) = await place(tester, session, carried: false);
    expect(middleOf(session, row), redPixel, reason: 'premise');
    final context = await hosted(tester);
    final steps = session.historyManager.undoCount;

    unawaited(readMediaAgain(context, session, {path}));
    await tester.pump();
    expect(find.byKey(window), findsOneWidget);
    await settle(
      tester,
      () => find.byKey(window).evaluate().isEmpty &&
          pictureOf(session, row).width == 16,
    );

    expect(middleOf(session, row), bluePixel);
    expect(pictureOf(session, row), const CanvasSize(width: 16, height: 16));
    expect(
      session.repository.requireProject().mediaAssetByPath(path)!.carried,
      isFalse,
      reason: 'a file pointed at stays one',
    );
    expect(session.historyManager.undoCount, steps + 1);

    session.historyManager.undo();
    expect(middleOf(session, row), redPixel);
    expect(pictureOf(session, row), const CanvasSize(width: 8, height: 8));
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('🗣️Q1 a CARRIED file is carried anew from its original, and its '
      'rows drawn from that — the carry and the rows one undo step', (
    tester,
  ) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final (:path, :row) = await place(tester, session, carried: true);
    final before = carryIn(session, path);
    final context = await hosted(tester);

    unawaited(readMediaAgain(context, session, {path}));
    await settle(
      tester,
      () => find.byKey(window).evaluate().isEmpty &&
          pictureOf(session, row).width == 16,
    );

    expect(carryIn(session, path), isNot(before));
    expect(
      (await session.projectFile.mediaByteSourceFor(path)).readSync(),
      File(path).readAsBytesSync(),
    );
    expect(middleOf(session, row), bluePixel);

    session.historyManager.undo();
    expect(carryIn(session, path), before);
    expect(middleOf(session, row), redPixel);
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('a row its file no longer draws is said, as the import window '
      'says it — and keeps what it showed', (tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final (:path, :row) = await place(tester, session, carried: false);
    await tester.runAsync(() => File(path).writeAsString('not a picture'));
    final context = await hosted(tester);

    unawaited(readMediaAgain(context, session, {path}));
    final said = AppText.strings.imUnreadable(
      session.repository.requireProject().shownNameOfMedia(path),
    );
    expect(
      await settle(tester, () => tester.any(find.textContaining(said))),
      isTrue,
    );
    expect(middleOf(session, row), redPixel);
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('the pool\'s own columns read a file read again anew — its '
      'picture\'s size', (tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final path = normalizedMediaPath(
      (await tester.runAsync(() => writeSolidPng(tempDir, 'fg.png')))!,
    );
    await tester.runAsync(
      () => session.mediaPool.importMediaFiles([path], copyIntoProject: false),
    );
    // The facts as read, once they are: asked for by the look itself.
    Future<int?> widthOfItsPicture() async {
      await settleAsync(
        tester,
        () => session.mediaPool.mediaFactsOf(path) != null,
      );
      return session.mediaPool.mediaFactsOf(path)?.picture?.size.width;
    }

    expect(await widthOfItsPicture(), 8, reason: 'premise');
    await tester.runAsync(
      () => writeSolidPng(tempDir, 'fg.png', width: 16, height: 16),
    );
    expect(await widthOfItsPicture(), 8, reason: 'premise: not watched');

    await tester.runAsync(() => session.importDoors.readAgainFrom({path}));

    expect(await widthOfItsPicture(), 16);
  });

  testWidgets('a file that was gone and is back, read again, is missing no '
      'more and shows its date — one gone still is missing yet', (
    tester,
  ) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final paths = <String>[
      for (final name in ['back.png', 'gone.png'])
        normalizedMediaPath(
          (await tester.runAsync(() => writeSolidPng(tempDir, name)))!,
        ),
    ];
    final [back, gone] = paths;
    await tester.runAsync(
      () => session.mediaPool.importMediaFiles(paths, copyIntoProject: false),
    );
    await tester.runAsync(() async {
      for (final path in paths) {
        await File(path).delete();
      }
    });
    await session.mediaPool.refreshMediaExistence();
    expect(session.mediaPool.missingMediaPaths, {back, gone}, reason: 'premise');

    await tester.runAsync(() => writeSolidPng(tempDir, 'back.png'));
    await tester.runAsync(
      () => session.importDoors.readAgainFrom({back, gone}),
    );

    expect(session.mediaPool.missingMediaPaths, {gone});
    expect(session.mediaPool.mediaModifiedTimes.keys, [back]);
  });

  testWidgets('a file that is not there is left as it is — no step is spent, '
      'and its readers are told nothing', (tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final (:path, :row) = await place(tester, session, carried: true);
    await tester.runAsync(() => File(path).delete());
    final told = <Set<String>>[];
    final listening = session.mediaPool.readAgainPaths.listen(told.add);
    addTearDown(listening.cancel);
    final steps = session.historyManager.undoCount;

    expect(
      session.mediaPool.readsAgain(path),
      isTrue,
      reason: 'as it was last looked for',
    );
    await session.mediaPool.refreshMediaExistence();
    expect(session.mediaPool.readsAgain(path), isFalse);
    final undrawn = await tester.runAsync(
      () => session.importDoors.readAgainFrom({path}),
    );

    expect(undrawn, isEmpty);
    expect(told, isEmpty);
    expect(session.historyManager.undoCount, steps);
    expect(middleOf(session, row), redPixel);
  });

  testWidgets('every reader of the files read again is told — a carried one '
      'once its carry anew is the pool\'s', (tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final (path: carried, row: _) = await place(tester, session, carried: true);
    final pointed = normalizedMediaPath(
      (await tester.runAsync(() => writeSolidPng(tempDir, 'fg.png')))!,
    );
    await tester.runAsync(
      () => session.mediaPool.importMediaFiles(
        [pointed],
        copyIntoProject: false,
      ),
    );
    final before = carryIn(session, carried);
    final told = <(Set<String>, MediaCarry?)>[];
    final listening = session.mediaPool.readAgainPaths.listen(
      (paths) => told.add((paths, carryIn(session, carried))),
    );
    addTearDown(listening.cancel);

    await tester.runAsync(
      () => session.importDoors.readAgainFrom({carried, pointed}),
    );

    expect(told, hasLength(1));
    expect(told.single.$1, {carried, pointed});
    expect(told.single.$2, isNot(before), reason: 'told after the carry');
  });

  testWidgets('a movie POINTED AT, read again, is opened again and says what '
      'it is now — kept by its path alone, nothing else tells it', (
    tester,
  ) async {
    debugVideoDecodeBackend = FakeVideoBackend(width: 640, height: 360);
    addTearDown(() => debugVideoDecodeBackend = null);
    final path = normalizedMediaPath('${tempDir.path}/take.mp4');
    await tester.runAsync(() => File(path).writeAsBytes([1, 2, 3, 4]));
    const takeRow = LayerId('take-row');
    final session = EditorSessionManager(
      initialProject: createDefaultProject().copyWith(
        mediaAssets: [
          MediaAsset(
            path: path,
            name: mediaAssetDefaultName(path),
            kind: MediaAssetKind.video,
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    session.repository.insertLayer(
      cutId: session.requireActiveCut.id,
      layer: Layer(
        id: takeRow,
        name: 'take',
        frames: [Frame(id: const FrameId('take-cel'), duration: 1)],
        timeline: {
          0: const TimelineExposure.drawing(FrameId('take-cel'), length: 6),
        },
        mediaReference: MediaReference(
          assetPath: path,
          pose: TransformPose(center: CanvasPoint(x: 960, y: 540)),
          pictureSize: const CanvasSize(width: 640, height: 360),
        ),
      ),
    );
    Future<void> hydrate() => tester.runAsync(
      () => session.movieCels.hydrate(session.requireActiveCut, 0),
    );
    await hydrate();
    expect(session.movieCels.factsFor(path)?.width, 640, reason: 'premise');
    // The file is another movie now — and the open one still answers.
    debugVideoDecodeBackend = FakeVideoBackend(width: 1280, height: 720);
    await hydrate();
    expect(session.movieCels.factsFor(path)?.width, 640, reason: 'premise');

    await tester.runAsync(() => session.importDoors.readAgainFrom({path}));
    await hydrate();

    expect(session.movieCels.factsFor(path)?.width, 1280);
    expect(
      session.layerById(takeRow)!.mediaReference!.pictureSize,
      const CanvasSize(width: 1280, height: 720),
    );
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('a movie POINTED AT, rewritten at the SAME size, has its cels '
      'decoded again — a cel keeps its picture only while its movie is the '
      'one it showed', (tester) async {
    final before = FakeVideoBackend(width: 640, height: 360);
    debugVideoDecodeBackend = before;
    addTearDown(() => debugVideoDecodeBackend = null);
    final path = normalizedMediaPath('${tempDir.path}/take.mp4');
    await tester.runAsync(() => File(path).writeAsBytes([1, 2, 3, 4]));
    const takeRow = LayerId('take-row');
    final session = EditorSessionManager(
      initialProject: createDefaultProject().copyWith(
        mediaAssets: [
          MediaAsset(
            path: path,
            name: mediaAssetDefaultName(path),
            kind: MediaAssetKind.video,
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    session.repository.insertLayer(
      cutId: session.requireActiveCut.id,
      layer: Layer(
        id: takeRow,
        name: 'take',
        frames: [Frame(id: const FrameId('take-cel'), duration: 1)],
        timeline: {
          0: const TimelineExposure.drawing(FrameId('take-cel'), length: 6),
        },
        mediaReference: MediaReference(
          assetPath: path,
          pose: TransformPose(center: CanvasPoint(x: 960, y: 540)),
          pictureSize: const CanvasSize(width: 640, height: 360),
        ),
      ),
    );
    Future<void> hydrate() => tester.runAsync(
      () => session.movieCels.hydrate(session.requireActiveCut, 0),
    );
    await hydrate();
    expect(before.asked, isNotEmpty, reason: 'premise: the cel was decoded');
    final after = FakeVideoBackend(width: 640, height: 360);
    debugVideoDecodeBackend = after;

    await tester.runAsync(() => session.importDoors.readAgainFrom({path}));
    await hydrate();

    expect(after.openedAt, isNotEmpty, reason: 'the file opened again');
    expect(after.asked, isNotEmpty, reason: 'its cel decoded from it');
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('the app\'s own picture caches hear a read again — the sheets\' '
      'and the pool\'s icons, as it is told', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1500, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    // The sheet ships open in the right dock; the pool is its media group.
    final sheets = tester
        .widget<TimesheetTabHost>(find.byType(TimesheetTabHost))
        .imageRepaint;
    await tester.tap(
      railGroupButton(EditorWorkspace.railGroupId(right: true, slot: 3)),
    );
    await tester.pumpAndSettle();
    final icons = tester
        .widget<MediaPoolPanel>(find.byType(MediaPoolPanel))
        .pictures;
    if (sheets is! SheetImageCache || icons == null) {
      fail('premise: the panels draw from the workspace\'s caches');
    }
    final told = <String>[];
    void sheetsTold() => told.add('sheets');
    void iconsTold() => told.add('icons');
    sheets.addListener(sheetsTold);
    icons.addListener(iconsTold);
    addTearDown(() {
      sheets.removeListener(sheetsTold);
      icons.removeListener(iconsTold);
    });

    session.mediaPool.readAgain({'C:/anywhere/bg.png'});

    expect(told, containsAll(['sheets', 'icons']));
  });

  testWidgets('an open viewer of a file POINTED AT opens it again when it is '
      'read again', (tester) async {
    // The document the bytes are: four pages before, two after.
    PdfRenderService.debugOpenerOverride = (source) async => FakePdfDocument(
      pageSizes: List<ui.Size>.filled(
        source.lengthSync() == 4 ? 4 : 2,
        const ui.Size(595, 842),
      ),
    );
    addTearDown(PdfRenderService.debugResetForTests);
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final slot = MediaViewerSlot();
    addTearDown(slot.dispose);
    final path = normalizedMediaPath('${tempDir.path}/conte.pdf');
    await tester.runAsync(() async {
      await File(path).writeAsBytes([1, 2, 3, 4]);
      await session.mediaPool.importMediaFiles([path], copyIntoProject: false);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<int>(
            valueListenable: slot.position,
            builder: (context, position, _) => MediaViewerTabHost(
              viewerId: 'media-viewer',
              session: session,
              request: slot.request,
              position: slot.position,
            ),
          ),
        ),
      ),
    );
    slot.request.value = MediaViewerRequest(
      path: path,
      kind: MediaAssetKind.pdf,
    );
    await settle(tester, () => tester.any(find.text('1 / 4')));
    await tester.runAsync(
      () => File(path).writeAsBytes([1, 2, 3, 4, 5, 6, 7, 8]),
    );
    session.notifyChanged();
    await tester.pump();
    expect(find.text('1 / 4'), findsOneWidget, reason: 'premise: not watched');

    await tester.runAsync(() => session.importDoors.readAgainFrom({path}));

    expect(
      await settle(tester, () => tester.any(find.text('1 / 2'))),
      isTrue,
    );
  });
}
