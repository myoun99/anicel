import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/pixel_clipboard_verb.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/persistence/session_scratch.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/paste_outside_picture.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/colour_edit_rows.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/a_move_lands.dart';
import '../helpers/app_icon_button_probe.dart';
import '../helpers/files_written_under.dart';
import '../helpers/os_clipboard_stand_in.dart';
import '../helpers/settle_async.dart';
import '../helpers/shared_pill.dart';
import '../helpers/solid_png_fixture.dart';
import '../helpers/temp_dir.dart';

/// 🗣️a-picture-copied-elsewhere-pastes-into-the-canvas (유저 2026-12-20):
/// 「윈도우에서 화면캡쳐해서 클립보드에 이미지 복사됫거나 하는등 os의
/// 클립보드의 이미지를 넣는 기능 … 그냥 앱에서 붙여넣기누르면」 · 「판단
/// 알아서 클튜기준으로」 · Q1 「새 이미지 레이어로」 — the app's paste puts
/// down whichever was copied last, outside it or in it.
void main() {
  late Directory folder;
  late OsClipboardStandIn clipboard;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('qa_clipboard_');
    clipboard = standInForTheOsClipboard();
  });
  tearDown(() => deleteTempQuietly(folder));

  const paper = CanvasSize(width: 40, height: 30);

  Project onPaper() {
    final base = createDefaultProject();
    final track = base.tracks.single;
    return base.copyWith(
      tracks: [
        track.copyWith(cuts: [track.cuts.single.copyWith(canvasSize: paper)]),
      ],
    );
  }

  Future<EditorSessionManager> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: onPaper())),
    );
    await tester.pumpAndSettle();
    await openSharedPill(tester);
    return tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
  }

  /// A picture of one colour, [width] × [height], copied in another program.
  Future<Uint8List> picture(
    WidgetTester tester, {
    int width = 8,
    int height = 6,
    int rgba = 0xFF0000FF,
  }) async =>
      (await tester.runAsync(
        () async => File(
          await writeSolidPng(
            folder,
            'copied.png',
            width: width,
            height: height,
            rgba: rgba,
          ),
        ).readAsBytes(),
      ))!;

  /// Whether the independent paste's button is lit.
  bool pasteIsLit(WidgetTester tester) =>
      tester
          .appIconButton(
            find.byKey(
              const ValueKey<String>('shared-paste-independent-button'),
            ),
          )
          .onPressed !=
      null;

  /// Presses [press] and waits till its window — [keyed] — has gone.
  Future<void> behindItsWindow(
    WidgetTester tester,
    Future<void> Function() press, {
    String keyed = 'paste-progress-dialog',
  }) async {
    final window = find.byKey(ValueKey<String>(keyed));
    await press();
    await tester.pump();
    expect(window, findsOneWidget, reason: 'the paste\'s wait window');
    expect(
      await settleAsync(tester, () => window.evaluate().isEmpty),
      isTrue,
      reason: 'the paste ends',
    );
    await tester.pumpAndSettle();
  }

  Future<void> paste(WidgetTester tester) async {
    final button = find.byKey(
      const ValueKey<String>('shared-paste-independent-button'),
    );
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    expect(pasteIsLit(tester), isTrue);
    await behindItsWindow(tester, () => tester.tap(button));
  }

  List<Layer> rows(EditorSessionManager session) =>
      session.requireActiveCut.layers;

  /// The RGBA of [surface] at (x, y) — zero where it holds no tile.
  List<int> pixel(BitmapSurface surface, int x, int y) {
    final size = surface.tileSize;
    final tile = surface.tileAt(
      TileCoord(x: (x / size).floor(), y: (y / size).floor()),
    );
    if (tile == null) {
      return const [0, 0, 0, 0];
    }
    final at = tile.byteOffsetForPixel(x: x % size, y: y % size);
    return tile.pixels.sublist(at, at + 4);
  }

  const red = [255, 0, 0, 255];
  const clear = [0, 0, 0, 0];

  testWidgets('🚨it pastes as a new image row over the active one — at its '
      'own size, in the middle, its own pixels, one undo', (
    tester,
  ) async {
    final session = await pump(tester);
    // Two rows up from the one stood on, so 「over it」 is not 「on top」.
    final stood = session.activeLayerId;
    session.layerStack
      ..addLayer()
      ..addLayer();
    session.selectLayer(stood!);
    await tester.pumpAndSettle();
    await theMoveLands(tester, session);
    final before = [for (final row in rows(session)) row.id];
    expect(pasteIsLit(tester), isFalse);

    clipboard.copiedElsewhere(await picture(tester));
    await tester.pump();
    expect(
      pasteIsLit(tester),
      isTrue,
      reason: 'the OS said it changed: nothing in the app moved',
    );
    await paste(tester);

    final made = rows(session).where((row) => !before.contains(row.id));
    final row = made.single;
    expect(row.kind, LayerKind.image);
    expect(row.name, AppText.strings.clipboardName);
    final at = [for (final row in rows(session)) row.id];
    expect(at.indexOf(row.id), at.indexOf(stood) + 1, reason: 'right over');

    final surface = session.renderCaches.brushFrameStore.bakedSurfaceOrNull(
      session.brushFrameKeyForCut(
        session.requireActiveCut,
        row.id,
        PictureId.first(row.frames.single.id),
      ),
    )!;
    expect(
      [
        for (final (x, y) in [(16, 12), (23, 17), (15, 12), (24, 17)])
          pixel(surface, x, y),
      ],
      [red, red, clear, clear],
      reason: '8 × 6 in the middle of 40 × 30',
    );

    expect(
      row.mediaReference,
      isNull,
      reason: 'as the import window\'s own picture is until someone says '
          'otherwise (I-233)',
    );
    expect(session.repository.requireProject().mediaAssets, isEmpty);
    expect(
      filesWrittenUnder(
        Directory('${SessionScratch.thisRunsFolder()}/Opened'),
      ),
      isEmpty,
      reason: 'the copy it was read from is let go',
    );

    session.historyManager.undo();
    expect(
      [for (final row in rows(session)) row.id],
      before,
      reason: 'ONE step',
    );
  });

  testWidgets('🚨whichever was copied last is pasted: the app\'s own copy '
      'after it, the one elsewhere after that', (tester) async {
    final session = await pump(tester);
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    await theMoveLands(tester, session);
    final png = await picture(tester);
    final stood = rows(session).length;
    ToolbarPanelContext pill() => TimelineToolbarPanelContext(session);

    clipboard.copiedElsewhere(png);
    expect(pill().pastesOutsidePicture, isTrue);
    pill().copyFrame();
    expect(pill().pastesOutsidePicture, isFalse, reason: 'the app\'s is later');
    clipboard.textCopiedElsewhere();
    expect(pill().pastesOutsidePicture, isFalse, reason: 'text: no picture');

    session.selectFrameIndex(3);
    await tester.pump();
    await theMoveLands(tester, session);
    expect(pill().canPasteIndependentFrame, isTrue);
    pill().pasteIndependentPress!();
    await tester.pumpAndSettle();
    expect(rows(session), hasLength(stood), reason: 'a cel, and no new row');
    expect(session.activeLayer!.frames, hasLength(2));

    clipboard.copiedElsewhere(png);
    await tester.pump();
    await paste(tester);
    expect(rows(session), hasLength(stood + 1));
  });

  testWidgets('🚨the button lights and dims as the OS says its clipboard '
      'changed — nothing in the app moving', (tester) async {
    final png = await picture(tester);
    final session = await pump(tester);
    await theMoveLands(tester, session);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse, reason: '⛔premise');
    expect(pasteIsLit(tester), isFalse);

    clipboard.copiedElsewhere(png);
    await tester.pump();
    expect(pasteIsLit(tester), isTrue);
    clipboard.otherCopiedElsewhere();
    await tester.pump();
    expect(pasteIsLit(tester), isFalse);
    clipboard.textCopiedElsewhere();
    await tester.pump();
    expect(pasteIsLit(tester), isTrue, reason: 'a copy in words, it may be');
  });

  testWidgets('the key pastes as the button does', (tester) async {
    final session = await pump(tester);
    final stood = rows(session).length;
    clipboard.copiedElsewhere(await picture(tester));
    await tester.pump();

    await behindItsWindow(tester, () async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    });

    expect(rows(session), hasLength(stood + 1));
  });

  testWidgets('with no cut on screen it comes as a new cut of its size', (
    tester,
  ) async {
    final session = await pump(tester);
    session.parkGlobalFrame(session.requireActiveCut.duration + 10);
    await tester.pumpAndSettle();
    expect(session.activeCutOrNull, isNull, reason: '⛔premise');
    clipboard.copiedElsewhere(await picture(tester, width: 12, height: 10));
    await tester.pump();

    await paste(tester);

    expect(
      session.requireActiveCut.canvasSize,
      const CanvasSize(width: 12, height: 10),
    );
  });

  testWidgets('a clipboard that gives none after all says so, and nothing '
      'is made', (tester) async {
    final session = await pump(tester);
    final stood = rows(session).length;
    clipboard
      ..copiedElsewhere(await picture(tester))
      ..letsGoOfNothing = true;
    await tester.pump();

    await paste(tester);

    final name = AppText.strings.clipboardName;
    expect(find.text(AppText.strings.imCouldNotImport(name)), findsOneWidget);
    expect(rows(session), hasLength(stood));
    expect(session.historyManager.canUndo, isFalse);
  });

  group('픽셀 붙여넣기', () {
    Future<void> press(
      WidgetTester tester,
      EditorSessionManager session,
      PixelClipboardVerb verb,
    ) => behindItsWindow(tester, keyed: 'work-progress-dialog', () async {
      final context = tester.element(find.byType(EditorWorkspace));
      final row = ColourEditRows(session)
          .rows(context)
          .whereType<PanelFlyoutItem>()
          .firstWhere(
            (item) =>
                item.keyValue ==
                switch (verb) {
                  PixelClipboardVerb.pasteAbove =>
                    'shared-paste-pixels-above-button',
                  _ => 'shared-paste-pixels-below-button',
                },
          );
      expect(row.enabled, isTrue);
      row.onSelected!();
    });

    BitmapSurface standing(EditorSessionManager session) =>
        session.pixelEditing.coordinator!.currentSurfaceOf(
          session.brushFrameKeyForCut(
            session.requireActiveCut,
            session.activeLayer!.id,
            PictureId.first(session.selectedFrame!.id),
          ),
        );

    testWidgets('🚨lays it on the cel you stand on, in the middle, over and '
        'under what is there — no row made, one undo each', (tester) async {
      final session = await pump(tester);
      session.createDrawingAtCurrentFrame();
      await tester.pumpAndSettle();
      await theMoveLands(tester, session);
      final stood = rows(session).length;

      clipboard.copiedElsewhere(await picture(tester));
      await press(tester, session, PixelClipboardVerb.pasteAbove);
      expect(pixel(standing(session), 16, 12), red);
      expect(pixel(standing(session), 15, 12), clear);

      clipboard.copiedElsewhere(
        await picture(tester, width: 10, height: 8, rgba: 0x0000FFFF),
      );
      await press(tester, session, PixelClipboardVerb.pasteBelow);
      expect(
        [pixel(standing(session), 16, 12), pixel(standing(session), 15, 11)],
        [
          red,
          [0, 0, 255, 255],
        ],
        reason: 'behind the first, seen round it',
      );
      expect(rows(session), hasLength(stood));

      session.historyManager.undo();
      expect(pixel(standing(session), 15, 11), clear);
      expect(pixel(standing(session), 16, 12), red);
    });

    testWidgets('픽셀 복사 after it lays the board\'s own piece, and the '
        'pill\'s copy lets nothing of it go', (tester) async {
      final session = await pump(tester);
      session.createDrawingAtCurrentFrame();
      await tester.pumpAndSettle();
      await theMoveLands(tester, session);
      clipboard.copiedElsewhere(await picture(tester));
      final verbs = session.pixelVerbs;
      bool outside() =>
          verbs.laysTheOutsidePicture(PixelClipboardVerb.pasteAbove);
      expect(outside(), isTrue);

      TimelineToolbarPanelContext(session).copyFrame();
      expect(session.appClipboard.outside.inHand, isFalse, reason: 'the pill\'s');
      expect(outside(), isTrue, reason: 'a memory of its own');

      await press(tester, session, PixelClipboardVerb.pasteAbove);
      verbs.pixelClipboardVerbStep(PixelClipboardVerb.copy).step();
      expect(outside(), isFalse);
    });
  });

  test('each copy of the pill\'s lets it go', () {
    final session = EditorSessionManager(
      initialProject: onPaper(),
    );
    addTearDown(session.dispose);
    final hand = session.appClipboard;
    clipboard.copiedElsewhere(Uint8List(1));
    for (final take in [
      hand.frames.onTake,
      hand.layers.onTake,
      hand.keys.onTake,
      hand.texts.onTake,
      hand.effects.onTake,
      hand.cuts.onTake,
    ]) {
      expect(hand.outside.inHand, isTrue);
      take!();
      expect(hand.outside.inHand, isFalse);
      clipboard.copiedElsewhere(Uint8List(1));
    }
    expect(canPasteOutsidePicture(session), isTrue);
  });
}
