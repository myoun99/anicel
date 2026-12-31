import 'dart:async';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/pixel_clipboard_verb.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/session/outgoing_copy.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/a_move_lands.dart';
import '../helpers/os_clipboard_stand_in.dart';
import '../helpers/settle_async.dart';

/// 🗣️a-picture-copied-elsewhere-pastes-into-the-canvas (유저 2026-12-20:
/// 「판단 알아서 클튜기준으로」) — what the app copies goes on the OS's
/// clipboard too, as a picture: as the app leaves the front, where another
/// program can ask for it.
void main() {
  late OsClipboardStandIn clipboard;
  setUp(() => clipboard = standInForTheOsClipboard());

  const paper = CanvasSize(width: 40, height: 30);
  const red = [255, 0, 0, 255];
  const blue = [0, 0, 255, 255];
  const clear = [0, 0, 0, 0];

  Project onPaper() {
    final base = createDefaultProject();
    final track = base.tracks.single;
    return base.copyWith(
      tracks: [
        track.copyWith(cuts: [track.cuts.single.copyWith(canvasSize: paper)]),
      ],
    );
  }

  /// A box of [colour] from ([left], 10), four wide and three high, on the
  /// layer [number] of the cel stood on, clear in its top right pixel.
  Future<void> draw(
    WidgetTester tester,
    EditorSessionManager session,
    List<int> colour, {
    int number = 1,
    int left = 10,
  }) async {
    final key = session.brushFrameKeyForCut(
      session.requireActiveCut,
      session.activeLayer!.id,
      PictureId.at(session.selectedFrame!.id, number),
    );
    final coordinator = session.pixelEditing.coordinator!;
    final base = coordinator.currentSurfaceOf(key);
    final size = base.tileSize;
    final pixels = Uint8List(size * size * 4);
    for (var y = 10; y < 13; y += 1) {
      for (var x = left; x < left + 4; x += 1) {
        if (x == left + 3 && y == 10) {
          continue;
        }
        pixels.setAll((y * size + x) * 4, colour);
      }
    }
    coordinator.restoreSurfaceSnapshot(
      key,
      base.putTiles([
        (
          coord: TileCoord(x: 0, y: 0),
          tile: BitmapTile(size: size, pixels: pixels),
        ),
      ]),
    );
    await tester.pump();
    await theMoveLands(tester, session);
  }

  /// The app, standing on a cel with a red box ([draw]).
  Future<EditorSessionManager> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: onPaper())),
    );
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    await draw(tester, session, red);
    return session;
  }

  /// Another window takes the front, and this one has it again.
  Future<void> leaveAndComeBack(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    // Whether something goes out or nothing does, the app is done with it.
    await lendBothClocks(tester, rounds: 20);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
  }

  List<int> at(int x, int y) {
    final (:rgba, :width, height: _) = clipboard.givenOut!;
    final from = (y * width + x) * 4;
    return rgba.sublist(from, from + 4);
  }

  testWidgets('🚨픽셀 복사\'s piece goes out as the app leaves the front, and '
      'once', (tester) async {
    final session = await pump(tester);
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.copy).step();
    await lendBothClocks(tester, rounds: 5);
    expect(clipboard.givenOut, isNull, reason: 'nobody can ask for it yet');

    await leaveAndComeBack(tester);
    final out = clipboard.givenOut!;
    expect((out.width, out.height), (4, 3), reason: 'what it read');
    expect(at(0, 0), red);

    clipboard.givenOut = null;
    await leaveAndComeBack(tester);
    expect(clipboard.givenOut, isNull, reason: 'it is there already');
  });

  testWidgets('🚨a cel the pill copies goes out as large as it is drawn, '
      'clear where nothing is', (tester) async {
    final session = await pump(tester);
    TimelineToolbarPanelContext(session).copyFrame();
    await leaveAndComeBack(tester);

    final out = clipboard.givenOut!;
    expect((out.width, out.height), (4, 3));
    expect([at(0, 0), at(3, 2), at(3, 0)], [red, red, clear]);
  });

  testWidgets('🚨a cel of several layers goes out as the one picture it '
      'showed as it was copied', (tester) async {
    final session = await pump(tester);
    final cel = session.selectedFrame!.id;
    session.celLayers.add(session.activeLayer!.id, cel);
    await tester.pump();
    final over = session.selectedFrame!.layers.layers.last.number;
    await draw(tester, session, blue, number: over, left: 12);
    TimelineToolbarPanelContext(session).copyFrame();
    // The pen goes on at once: the copy is of what stood.
    await draw(tester, session, [0, 255, 0, 255], number: over, left: 12);
    await leaveAndComeBack(tester);

    final out = clipboard.givenOut!;
    expect((out.width, out.height), (6, 3), reason: 'both layers\' boxes');
    expect([at(0, 1), at(2, 1), at(5, 1)], [red, blue, blue]);
    expect([at(5, 0), at(3, 0)], [clear, blue]);
  });

  testWidgets('of a band over several rows, the cel of the row it was swept '
      'from goes out', (tester) async {
    final session = await pump(tester);
    final under = session.activeLayer!.id;
    session.layerStack.addLayer();
    final over = session.activeLayer!.id;
    expect(over, isNot(under), reason: '⛔premise');
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    await draw(tester, session, blue);

    Future<List<int>> sweptFrom(LayerRowAddress row) async {
      session.standOnRow(row, frameIndex: 0);
      session.updateFrameRangeSelectionDrag(
        layerId: row.layerId,
        anchorIndex: 0,
        headIndex: 0,
        spanRows: [LayerRowAddress(over), LayerRowAddress(under)],
      );
      TimelineToolbarPanelContext(session).copyFrame();
      await leaveAndComeBack(tester);
      return at(0, 0);
    }

    expect(await sweptFrom(LayerRowAddress(under)), red);
    expect(await sweptFrom(LayerRowAddress(over)), blue);
  });

  testWidgets('…and where that cel holds nothing, the first the band holds', (
    tester,
  ) async {
    final session = await pump(tester);
    final under = session.activeLayer!.id;
    session.layerStack.addLayer();
    final over = session.activeLayer!.id;
    session.createDrawingAtCurrentFrame();
    await tester.pumpAndSettle();
    session.updateFrameRangeSelectionDrag(
      layerId: over,
      anchorIndex: 0,
      headIndex: 0,
      spanRows: [LayerRowAddress(over), LayerRowAddress(under)],
    );
    TimelineToolbarPanelContext(session).copyFrame();
    await leaveAndComeBack(tester);
    expect(at(0, 0), red);
  });

  testWidgets('🚨a picture the app put there is no copy made elsewhere: each '
      'hand still pastes its own', (tester) async {
    final session = await pump(tester);
    final pill = TimelineToolbarPanelContext(session);
    pill.copyFrame();
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.copy).step();
    await leaveAndComeBack(tester);

    expect(clipboard.hasPicture, isTrue, reason: '⛔premise');
    expect(pill.pastesOutsidePicture, isFalse);
    expect(
      session.pixelVerbs.laysTheOutsidePicture(PixelClipboardVerb.pasteAbove),
      isFalse,
    );

    clipboard.copiedElsewhere(Uint8List(1));
    expect(pill.pastesOutsidePicture, isTrue);
  });

  testWidgets('something copied elsewhere after it stays where it is', (
    tester,
  ) async {
    final session = await pump(tester);
    TimelineToolbarPanelContext(session).copyFrame();
    clipboard.textCopiedElsewhere();
    await leaveAndComeBack(tester);
    expect(clipboard.givenOut, isNull);
  });

  testWidgets('a copy that shows no picture sends none out — nor the one '
      'before it', (tester) async {
    final session = await pump(tester);
    TimelineToolbarPanelContext(session).copyFrame();
    session.appClipboard.keys.onTake!();
    await leaveAndComeBack(tester);
    expect(clipboard.givenOut, isNull);
  });

  test('🚨a copy taken while the one before it is on its way out goes after '
      'it, and stays', () async {
    final outgoing = OutgoingCopy();
    void copied(String id, List<int> colour) => outgoing.copied(
      picture: () async => BrushStampImage(
        id: id,
        width: 1,
        height: 1,
        rgba: Uint8List.fromList(colour),
      ),
    );
    final taken = Completer<void>();
    clipboard.takesAfter = taken.future;

    copied('first', red);
    final first = outgoing.putOut();
    copied('second', blue);
    final second = outgoing.putOut();
    taken.complete();
    await first;
    expect(clipboard.givenOut!.rgba, red, reason: '⛔premise');
    await second;
    expect(clipboard.givenOut!.rgba, blue);
  });

  test('🚨a copy whose picture takes long goes out before the one after it, '
      'never over it', () async {
    final outgoing = OutgoingCopy();
    BrushStampImage dot(List<int> colour) => BrushStampImage(
      id: '$colour',
      width: 1,
      height: 1,
      rgba: Uint8List.fromList(colour),
    );
    final made = Completer<BrushStampImage?>();
    outgoing.copied(picture: () => made.future);
    final first = outgoing.putOut();
    outgoing.copied(picture: () async => dot(blue));
    final second = outgoing.putOut();
    await pumpEventQueue();
    made.complete(dot(red));
    await Future.wait([first, second]);
    expect(clipboard.givenOut!.rgba, blue);
  });

  test('a copy taken while one goes out waits for the app to leave again', () async {
    final outgoing = OutgoingCopy();
    final made = Completer<BrushStampImage?>();
    outgoing.copied(picture: () => made.future);
    final first = outgoing.putOut();
    outgoing.copied(
      picture: () async => BrushStampImage(
        id: 'second',
        width: 1,
        height: 1,
        rgba: Uint8List.fromList(blue),
      ),
    );
    made.complete(null);
    await first;
    expect(clipboard.givenOut, isNull, reason: '⛔premise');
    await outgoing.putOut();
    expect(clipboard.givenOut!.rgba, blue);
  });
}
