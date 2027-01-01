import 'dart:async' show unawaited;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show debugWaitsHere;
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_cache_invalidation.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/pixel_clipboard_verb.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_frame_range.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/selection_clip.dart';
import 'package:anicel/src/services/wait_window.dart' show reachesManyBlocks;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/session/pixel_board.dart';

import '../helpers/a_move_lands.dart';
import '../helpers/settle_async.dart';
import '../helpers/shared_pill.dart';

/// 🗣️I-55 (유저 2026-10-01): 픽셀 복사 · 픽셀 위 붙여넣기 · 픽셀 아래
/// 붙여넣기 in the 색 편집 list — 「픽셀복사는 화면 전체(현재 셀의 그림
/// 존재하는것들 …), 다만 선택도구로 선택한게 있으면 선택된곳만 복사 …
/// 프레임 복사랑 같은 클립보드 기억하는게아니야 … 붙여넣기는 위나 아래로
/// 나뉨 … 붙여넣기로 선택도구 있으면 선택부분에만, 없으면 기억된 전체 …
/// 여러 프레임 선택해서 동시 붙여넣기 가능」.
/// ↩️「다만 복사는 여러프레임 선택해도 무시. 현재 그림만 복사임」 — till
/// 유저 2027-01-01 (places-that-act-on-one-of-several-picked-Q3 = a): a copy
/// holds every picture picked.
void main() {
  // The one drawable row's timeline: three single cels, a cel HELD for two
  // frames (3–4), an EMPTY frame (5) and one more cel (6).
  const cels = ['c0', 'c1', 'c2', 'c3', 'c4'];
  const starts = {0: 'c0', 1: 'c1', 2: 'c2', 3: 'c3', 6: 'c4'};

  Project fixture() {
    final base = createDefaultProject();
    final track = base.tracks.first;
    final cut = track.cuts.first;
    final row = cut.layers.firstWhere(layerAcceptsBrushInput);
    return base.copyWith(
      tracks: [
        track.copyWith(
          cuts: [
            cut.copyWith(
              layers: [
                for (final layer in cut.layers)
                  if (layer.id == row.id)
                    layer.copyWith(
                      frames: [
                        for (final id in cels)
                          Frame(
                            id: FrameId(id),
                            duration: 1,
                          ),
                      ],
                      timeline: {
                        for (final MapEntry(key: at, value: id)
                            in starts.entries)
                          at: TimelineExposure.drawing(
                            FrameId(id),
                            length: id == 'c3' ? 2 : 1,
                          ),
                      },
                    )
                  else
                    layer,
              ],
            ),
          ],
        ),
      ],
    );
  }

  Layer row(EditorSessionManager session) =>
      session.layers.firstWhere((l) => l.frames.length == cels.length);

  Future<EditorSessionManager> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: fixture())),
    );
    await tester.pumpAndSettle();
    await openSharedPill(tester);
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    session.selectLayer(row(session).id);
    session.selectFrameIndex(0);
    await tester.pump();
    await theMoveLands(tester, session);
    return session;
  }

  BrushFrameKey keyOf(EditorSessionManager session, String cel) =>
      session.brushFrameKeyForCut(
        session.requireActiveCut,
        row(session).id,
        PictureId.first(FrameId(cel)),
      );

  /// Paints [cel] with one colour inside [left, right) × [top, bottom),
  /// through the COORDINATOR — the surface the verbs read and write.
  void paint(
    EditorSessionManager session,
    String cel, {
    required int left,
    required int top,
    required int right,
    required int bottom,
    required List<int> rgba,
  }) {
    final key = keyOf(session, cel);
    final coordinator = session.pixelEditing.coordinator!;
    final base = coordinator.currentSurfaceOf(key);
    final size = base.tileSize;
    final pixels = Uint8List(size * size * 4);
    for (var y = top; y < bottom; y += 1) {
      for (var x = left; x < right; x += 1) {
        pixels.setRange((y * size + x) * 4, (y * size + x) * 4 + 4, rgba);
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
  }

  /// [cel]'s RGBA at (x, y) — zero where it holds no tile.
  List<int> pixel(EditorSessionManager session, String cel, int x, int y) {
    final tile = session.pixelEditing.coordinator!
        .currentSurfaceOf(keyOf(session, cel))
        .tileAt(TileCoord(x: 0, y: 0));
    if (tile == null) {
      return const [0, 0, 0, 0];
    }
    final at = tile.byteOffsetForPixel(x: x, y: y);
    return tile.pixels.sublist(at, at + 4);
  }

  const red = [255, 0, 0, 255];
  const blue = [0, 0, 255, 255];
  const clear = [0, 0, 0, 0];

  void selectAcross(EditorSessionManager session, int start, int end) {
    session.frameRangeSelection.value = TimelineFrameRangeSelection(
      layerId: row(session).id,
      startIndex: start,
      endIndexExclusive: end,
    );
  }

  void marquee(EditorSessionManager session, CanvasSelectionRegion? region) {
    session.pixelVerbs.pixelVerbCanvas = () => (
      region: region,
      argb: 0xFF000000,
      mask: SelectionMaskOptions.none,
    );
  }

  testWidgets('copy reads every cel of a frame range, and gives the other '
      'programs the one you stand on', (tester) async {
    final session = await pump(tester);
    paint(session, 'c0', left: 10, top: 10, right: 20, bottom: 20, rgba: red);
    paint(session, 'c1', left: 40, top: 40, right: 50, bottom: 50, rgba: blue);
    selectAcross(session, 0, 3);
    session.selectFrameIndex(1);
    await tester.pump();
    await theMoveLands(tester, session);

    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.copy).step();
    final PixelBoard(piece: piece!, clip: clip!) = session.appClipboard.pixels;

    expect(
      [for (final held in clip.pieces) (held.originLeft, held.originTop)],
      [(10, 10), (40, 40)],
      reason: 'c0 and c1, in the range\'s order; c2 holds nothing',
    );
    expect((piece.originLeft, piece.originTop), (40, 40));
    bool heldPastItsProject(String cel) => session.pixelEditing.coordinator!
        .currentSurfaceOf(keyOf(session, cel))
        .tiles
        .values
        .every((tile) => tile.isCopied);
    expect(
      (heldPastItsProject('c0'), heldPastItsProject('c1')),
      (true, true),
      reason: 'every piece is held one way, the one stood on too',
    );
    expect(piece.image.rgba.sublist(0, 4), blue);
    expect(
      pixel(session, 'c1', 45, 45),
      blue,
      reason: 'a copy leaves the cel as it was — 잘라내기 is the row above',
    );
    expect(session.historyManager.canUndo, isFalse, reason: 'and writes none');
  });

  // 🚨card whole-canvas-pixel-verbs-are-slow-on-a-5000-canvas ③ (브러시/
  // 렌더링 2026-12-10): the press waited for the lift to say whether it
  // took anything. One block's step now, as a confirm is (a-single-cel-
  // confirm-still-waits-for-the-gpu-in-its-step-Q1 = a).
  testWidgets('🚨a copy reads its piece ahead with no wait for the GPU here, '
      'and its step holds what was told — the piece it reads where it '
      'stands, waited for', (tester) async {
    final session = await pump(tester);
    paint(session, 'c0', left: 10, top: 10, right: 20, bottom: 20, rgba: red);
    await tester.pump();
    await theMoveLands(tester, session);
    final press = session.pixelVerbs.pixelClipboardVerbStep(
      PixelClipboardVerb.copy,
    );
    // Counted where the copy is the only one at work — the press, and its
    // step: the app's own frames meanwhile wait for theirs.
    var waits = debugWaitsHere;
    var told = false;
    unawaited(press.ahead!((_) {}).then((_) => told = true));
    expect(debugWaitsHere, waits, reason: 'a wait for the GPU at the press');
    expect(await settleAsync(tester, () => told), isTrue);
    expect(
      session.appClipboard.pixels.piece,
      isNull,
      reason: 'held by its step',
    );
    waits = debugWaitsHere;
    press.step();
    final piece = session.appClipboard.pixels.piece!;
    expect(debugWaitsHere, waits, reason: 'the step read it again, waited');
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.copy).step();
    final waited = session.appClipboard.pixels.piece!;
    expect(
      (piece.originLeft, piece.originTop, piece.image.width),
      (waited.originLeft, waited.originTop, waited.image.width),
    );
    expect(piece.image.rgba, waited.image.rgba);
    expect(piece.image.rgba.sublist(0, 4), red, reason: 'LIVENESS');
  });

  // 🗣️I-90 (유저 2026-10-10): 「픽셀 잘라내기 버튼 신설. 복사버튼 위. 내용은
  // 동일하게 원본대상 삭제하고 복사한단느낌. 진짜 단어 그대로 잘라내기라는
  // 느낌」.
  testWidgets('cut puts on the board what copy would, and takes it off the '
      'cel — whole pixels, as one undo; the board keeps it', (tester) async {
    final session = await pump(tester);
    paint(session, 'c0', left: 10, top: 10, right: 30, bottom: 30, rgba: red);
    // Through an ANTI-ALIASED marquee whose right edge splits a column: its
    // edge covers pixels in part, and what the board takes there it takes
    // whole — so nothing of those pixels may stay on the cel.
    final region = CanvasSelectionRegion.shape(
      CanvasSelectionShape.rect(left: 10, top: 10, right: 19.3, bottom: 30),
    );
    const soft = SelectionMaskOptions(antiAlias: true);
    final surface = session.pixelEditing.coordinator!.currentSurfaceOf(
      keyOf(session, 'c0'),
    );
    final clip = SelectionClip.of(
      region,
      wall: surface.canvasSize.pasteboardAt(PasteboardReach.whole),
      options: soft,
    );
    final box = clip.box!;
    final reading = clip.maskFor(
      left: box.left,
      top: box.top,
      width: box.width,
      height: box.height,
    );
    expect(
      reading.any((coverage) => coverage > 0 && coverage < 255),
      isTrue,
      reason: '⛔premise: the marquee covers some pixel in part',
    );
    session.pixelVerbs.pixelVerbCanvas = () => (
      region: region,
      argb: 0xFF000000,
      mask: soft,
    );
    final heard = <BrushFrameKey>[];
    void hear(BrushFrameCacheInvalidation change) => heard.add(change.frameKey);
    final hub = session.renderCaches.cacheInvalidationHub;
    hub.addBrushFrameListener(hear);
    addTearDown(() => hub.removeBrushFrameListener(hear));

    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.cut).step();
    await tester.pump();

    final piece = session.appClipboard.pixels.piece!;
    int onTheBoard(int x, int y) {
      final (column, line) = (x - piece.originLeft, y - piece.originTop);
      if (column < 0 ||
          line < 0 ||
          column >= piece.image.width ||
          line >= piece.image.height) {
        return 0;
      }
      return piece.image.rgba[(line * piece.image.width + column) * 4 + 3];
    }

    expect(onTheBoard(15, 20), 255, reason: 'inside the marquee: cut');
    expect(pixel(session, 'c0', 25, 20), red, reason: 'outside it: stays');
    for (var y = 8; y < 32; y += 1) {
      for (var x = 8; x < 32; x += 1) {
        final painted = x >= 10 && x < 30 && y >= 10 && y < 30;
        expect(
          (onTheBoard(x, y), pixel(session, 'c0', x, y)[3]),
          painted ? anyOf((255, 0), (0, 255)) : (0, 0),
          reason: '($x, $y): a pixel is on the board or on the cel, whole — '
              'never both, never in part',
        );
      }
    }
    expect(
      heard,
      contains(keyOf(session, 'c0')),
      reason: 'the canvas hears it at once — 「이런 캔버스 조작은 바로바로 '
          '반영되야지」',
    );

    session.historyManager.undo();
    await tester.pump();
    expect(pixel(session, 'c0', 15, 20), red, reason: 'one undo puts it back');
    expect(
      session.appClipboard.pixels.piece,
      same(piece),
      reason: 'and the board keeps it — the board is not history',
    );
  });

  testWidgets('paste above lays the board on every cel of the range, at the '
      'coordinates it came from, as ONE undo', (tester) async {
    final session = await pump(tester);
    paint(session, 'c0', left: 10, top: 10, right: 20, bottom: 20, rgba: red);
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.copy).step();

    selectAcross(session, 1, 3);
    await tester.pump();
    // 🗣️F-566 「복수선택 동작이면 띄움」: what the wait window measures is the
    // cels the paste lays on — the range's, not the one you stand on.
    final lands = session.pixelVerbs.pixelClipboardVerbCels(
      PixelClipboardVerb.pasteAbove,
    );
    expect(reachesManyBlocks(lands), isTrue, reason: 'two cels of the range');
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.pasteAbove).step();
    await tester.pump();

    expect(pixel(session, 'c1', 15, 15), red, reason: 'a blank cel takes it');
    expect(pixel(session, 'c2', 15, 15), red);
    expect(pixel(session, 'c1', 25, 25), clear, reason: 'only the piece');

    session.historyManager.undo();
    await tester.pump();
    expect(pixel(session, 'c1', 15, 15), clear, reason: 'one undo, all cels');
    expect(pixel(session, 'c2', 15, 15), clear);
  });

  testWidgets('🎯a range\'s pictures go one by one onto the cels of another, '
      'and from the cel stood on along the row — a cel held over frames '
      'once, an empty frame passed by', (tester) async {
    final session = await pump(tester);
    paint(session, 'c0', left: 10, top: 10, right: 20, bottom: 20, rgba: red);
    paint(session, 'c1', left: 10, top: 10, right: 20, bottom: 20, rgba: blue);
    selectAcross(session, 0, 2);
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.copy).step();

    Future<void> pasted(String onto) async {
      final steps = session.historyManager.undoCount;
      session.pixelVerbs
          .pixelClipboardVerbStep(PixelClipboardVerb.pasteAbove)
          .step();
      await tester.pump();
      expect(
        [
          for (final cel in ['c2', 'c3', 'c4']) pixel(session, cel, 15, 15),
        ],
        [clear, red, blue],
        reason: onto,
      );
      expect(session.historyManager.undoCount, steps + 1);
      session.historyManager.undo();
      await tester.pump();
    }

    selectAcross(session, 3, 7);
    await pasted('over the range of c3, held for two frames, and c4');

    session.frameRangeSelection.value = null;
    session.selectFrameIndex(3);
    await tester.pump();
    await theMoveLands(tester, session);
    await pasted('from c3, where you stand');
  });

  testWidgets('above and below are composite ORDER — below keeps what the '
      'cel already has on top (「위/아래는 합성순서」)', (tester) async {
    final session = await pump(tester);
    paint(session, 'c0', left: 10, top: 10, right: 20, bottom: 20, rgba: red);
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.copy).step();
    // c1 holds blue over the piece's left half.
    paint(session, 'c1', left: 10, top: 10, right: 15, bottom: 20, rgba: blue);

    session.selectFrameIndex(1);
    await tester.pump();
    await theMoveLands(tester, session);
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.pasteBelow).step();
    await tester.pump();
    expect(pixel(session, 'c1', 12, 12), blue, reason: 'below: blue stays');
    expect(pixel(session, 'c1', 17, 12), red, reason: 'and red fills in');

    session.historyManager.undo();
    await tester.pump();
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.pasteAbove).step();
    await tester.pump();
    expect(pixel(session, 'c1', 12, 12), red, reason: 'above: red covers');
  });

  testWidgets('a selection confines BOTH halves — the copy reads inside it '
      'and the paste lands inside it', (tester) async {
    final session = await pump(tester);
    paint(session, 'c0', left: 10, top: 10, right: 30, bottom: 30, rgba: red);

    marquee(
      session,
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(left: 10, top: 10, right: 20, bottom: 30),
      ),
    );
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.copy).step();
    final piece = session.appClipboard.pixels.piece!;
    expect(piece.originLeft, 10);
    expect(
      piece.image.width,
      lessThan(20),
      reason: 'the left half only, not the whole 20×20 drawing',
    );

    // The paste, through a marquee that starts INSIDE the piece on both
    // axes — so a window read off the wrong corner would show.
    marquee(
      session,
      CanvasSelectionRegion.shape(
        CanvasSelectionShape.rect(left: 14, top: 12, right: 20, bottom: 30),
      ),
    );
    session.selectFrameIndex(1);
    await tester.pump();
    await theMoveLands(tester, session);
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.pasteAbove).step();
    await tester.pump();
    expect(pixel(session, 'c1', 16, 15), red);
    expect(pixel(session, 'c1', 12, 15), clear, reason: 'left of the marquee');
    expect(pixel(session, 'c1', 16, 11), clear, reason: 'above the marquee');
  });

  testWidgets('both halves follow the marquee\'s FEATHER — the pixel verbs\' '
      'reading of a selection (유저 09-09 「선택의 aa 따르게」)', (tester) async {
    final session = await pump(tester);
    paint(session, 'c0', left: 10, top: 10, right: 40, bottom: 40, rgba: red);
    final box = CanvasSelectionRegion.shape(
      CanvasSelectionShape.rect(left: 10, top: 10, right: 30, bottom: 30),
    );
    void through(SelectionMaskOptions mask) =>
        session.pixelVerbs.pixelVerbCanvas = () => (
          region: box,
          argb: 0xFF000000,
          mask: mask,
        );

    // COPY: the pixel just inside the marquee's right edge.
    through(const SelectionMaskOptions(featherPx: 6));
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.copy).step();
    final soft = session.appClipboard.pixels.piece!;
    final edge = (15 * soft.image.width + (29 - soft.originLeft)) * 4 + 3;
    expect(
      soft.image.rgba[edge],
      lessThan(255),
      reason: 'a feathered copy takes the edge in part',
    );

    // PASTE: a hard board, laid through a feathered marquee.
    through(SelectionMaskOptions.none);
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.copy).step();
    through(const SelectionMaskOptions(featherPx: 6));
    session.selectFrameIndex(1);
    await tester.pump();
    await theMoveLands(tester, session);
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.pasteAbove).step();
    await tester.pump();
    expect(pixel(session, 'c1', 20, 20)[3], 255, reason: 'deep inside');
    expect(
      pixel(session, 'c1', 29, 20)[3],
      allOf(greaterThan(0), lessThan(255)),
      reason: 'the edge lands in part',
    );
  });

  testWidgets('one landing per PHYSICAL cel, and no cel is made on an empty '
      'frame (08-12 C5 · C6)', (tester) async {
    final session = await pump(tester);
    // Half-transparent, so a second landing on the held cel would show.
    paint(
      session,
      'c0',
      left: 10,
      top: 10,
      right: 20,
      bottom: 20,
      rgba: const [255, 0, 0, 128],
    );
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.copy).step();
    final exposuresBefore = Map.of(row(session).timeline);

    // 3–4 is ONE cel held twice; 5 is empty.
    selectAcross(session, 3, 6);
    await tester.pump();
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.pasteAbove).step();
    await tester.pump();

    expect(
      pixel(session, 'c3', 15, 15)[3],
      128,
      reason: 'twice would have laid 128 over 128 — 「같은게 두개인곳에 '
          '붙여넣으면 한번만 발리도록」',
    );
    expect(
      row(session).timeline.keys.toSet(),
      exposuresBefore.keys.toSet(),
      reason: 'the empty frame stays empty — a pixel verb makes no cel',
    );
  });

  testWidgets('the board is its own: a frame copy neither reads nor clears '
      'it, and a paste does not use it up', (tester) async {
    final session = await pump(tester);
    paint(session, 'c0', left: 10, top: 10, right: 20, bottom: 20, rgba: red);
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.copy).step();
    final held = session.appClipboard.pixels.piece;

    session.clipboard.copyFrameAtCurrentFrame();
    session.selectFrameIndex(1);
    await tester.pump();
    await theMoveLands(tester, session);
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.pasteAbove).step();
    await tester.pump();

    expect(
      session.appClipboard.pixels.piece,
      same(held),
      reason: '「프레임 복사한다고해서 픽셀복사 내역이 사라지지않아」 · '
          '「붙여넣는다고 들고있는거 삭제시키지않음」',
    );
  });

  testWidgets('each row dims on its own gate, and the 색 편집 head opens when '
      'any row can run', (tester) async {
    final session = await pump(tester);
    final pixels = session.pixelVerbs;
    // Standing on a blank cel with nothing on the board.
    session.selectFrameIndex(1);
    await tester.pump();
    await theMoveLands(tester, session);
    expect(pixels.canRunPixelClipboardVerb(PixelClipboardVerb.copy), isFalse);
    expect(
      pixels.canRunPixelClipboardVerb(PixelClipboardVerb.pasteAbove),
      isFalse,
    );
    expect(pixels.canOpenColourEdit, isFalse);

    paint(session, 'c0', left: 10, top: 10, right: 20, bottom: 20, rgba: red);
    session.selectFrameIndex(0);
    await tester.pump();
    await theMoveLands(tester, session);
    pixels.pixelClipboardVerbStep(PixelClipboardVerb.copy).step();
    session.selectFrameIndex(1);
    await tester.pump();
    await theMoveLands(tester, session);

    expect(pixels.canRunPixelVerb, isFalse, reason: 'c1 holds no drawing');
    expect(
      pixels.canRunPixelClipboardVerb(PixelClipboardVerb.cut),
      isFalse,
      reason: 'nor anything to cut, whatever the board holds',
    );
    expect(
      pixels.canRunPixelClipboardVerb(PixelClipboardVerb.pasteBelow),
      isTrue,
      reason: 'a blank cel is exactly where a paste goes',
    );
    expect(
      pixels.canOpenColourEdit,
      isTrue,
      reason: 'the head opens when any row can run',
    );
  });

  testWidgets('the 색 편집 list shows the clipboard rows under the colour '
      'rows', (tester) async {
    final session = await pump(tester);
    paint(session, 'c0', left: 10, top: 10, right: 20, bottom: 20, rgba: red);
    await tester.pump();
    // Scrolled into view first: the head sits at the far end of a strip
    // that scrolls since I-18's 자동 이름 지정 took the last of the bar's
    // room, and a tap off the strip's view opens nothing.
    final head = find.byKey(
      const ValueKey<String>('shared-colour-edit-button'),
    );
    await tester.ensureVisible(head);
    await tester.pumpAndSettle();
    await tester.tap(head);
    await tester.pumpAndSettle();
    // Top to bottom — the order itself is pinned on the menu's entries
    // (timeline_bar_rows_are_actions_test); this is that it SHOWS.
    final keys = [
      'shared-keep-colour-button',
      'shared-clear-pixels-button',
      'shared-cut-pixels-button',
      'shared-copy-pixels-button',
      'shared-paste-pixels-above-button',
      'shared-paste-pixels-below-button',
    ];
    final tops = [
      for (final key in keys)
        tester.getTopLeft(find.byKey(ValueKey<String>(key))).dy,
    ];
    for (var i = 1; i < tops.length; i += 1) {
      expect(tops[i], greaterThan(tops[i - 1]), reason: keys[i]);
    }
    expect(session.appClipboard.pixels.piece, isNull);
  });
}
