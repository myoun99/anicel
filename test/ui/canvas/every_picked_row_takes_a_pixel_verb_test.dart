import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_layers_edited.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/pixel_clipboard_verb.dart';
import 'package:anicel/src/models/pixel_verb_subject.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_frame_range.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart';
import 'package:anicel/src/services/command.dart' show PressedStep;
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/canvas/canvas_selection_layer.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

import '../../helpers/settle_async.dart';
import '../../helpers/wait_window.dart';

/// 🗣️유저 2027-01-01 (card places-that-act-on-one-of-several-picked, Q1):
/// 「서있거나 선택한 대상에 라고 확장하면될듯. 모두적용」 — with several LAYER
/// rows picked and no range of frames, a pixel verb works each one's picture
/// at the playhead, as a range works its cels: one step, a picture two rows
/// share worked once, a row that cannot take it left as it is, and no row
/// that is not picked touched.
void main() {
  const a = LayerId('row-a');
  const b = LayerId('row-b');
  const c = LayerId('row-c');
  const folder = LayerId('folder');
  const inner = LayerId('inner');

  /// Where each row's ink starts: a column 20 wide of its own, y 20..40.
  final lefts = {a: 10, b: 40, c: 70, inner: 100};

  FrameId cel(LayerId row, int at) => FrameId('${row.value}-$at');

  /// Two cels on every drawing row — the layers of [layersOf]'s in each —
  /// none at the playhead on [blank], [hidden]'s eye shut, and [linked] the
  /// two rows that are one.
  Project rows({
    LayerId? blank,
    LayerId? hidden,
    List<LayerId> linked = const [],
    Map<LayerId, CelLayers> layersOf = const {},
  }) {
    final project = createDefaultProject();
    final track = project.tracks.first;
    final cut = track.cuts.first;
    final row = cut.layers.firstWhere(layerAcceptsBrushInput);
    Layer drawn(LayerId id, {LayerId? inFolder}) {
      // A linked row shows its bank's cels: the first's.
      final bank = linked.contains(id) ? linked.first : id;
      return row.copyWith(
        id: id,
        name: id.value,
        folderId: inFolder,
        isVisible: id != hidden,
        frames: [
          for (var at = 0; at < 2; at += 1)
            Frame(
              id: cel(bank, at),
              duration: 1,
              layers: layersOf[id] ?? CelLayers.plain,
            ),
        ],
        timeline: {
          for (var at = id == blank ? 1 : 0; at < 2; at += 1)
            at: TimelineExposure.drawing(cel(bank, at), length: 1),
        },
      );
    }

    return project.copyWith(
      linkRegistry: LayerLinkRegistry(
        groups: [
          if (linked.isNotEmpty)
            LayerLinkGroup(
              id: 'one',
              members: [
                for (final id in linked)
                  LayerLinkMember(
                    trackId: track.id,
                    cutId: cut.id,
                    layerId: id,
                  ),
              ],
            ),
        ],
      ),
      tracks: [
        track.copyWith(
          cuts: [
            cut.copyWith(
              layers: [
                drawn(a),
                drawn(b),
                drawn(c),
                drawn(inner, inFolder: folder),
                createFolderLayer(id: folder, name: 'F'),
                for (final layer in cut.layers)
                  if (layer.id != row.id) layer,
              ],
            ),
          ],
        ),
      ],
    );
  }

  BitmapSurface columnOn(EditorSessionManager session, int left) {
    const size = defaultCelTileSize;
    final pixels = Uint8List(size * size * 4);
    for (var y = 20; y < 40; y += 1) {
      for (var x = left; x < left + 20; x += 1) {
        pixels[(y * size + x) * 4 + 2] = 0x80;
        pixels[(y * size + x) * 4 + 3] = 0xFF;
      }
    }
    return BitmapSurface(
      canvasSize: session.requireActiveCut.canvasSize,
      tiles: {TileCoord(x: 0, y: 0): BitmapTile(size: size, pixels: pixels)},
    );
  }

  /// ⛔Not `pumpAndSettle`: the marching ants of an open box never settle.
  Future<void> pumpFrames(WidgetTester tester, [int frames = 6]) async {
    for (var i = 0; i < frames; i += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// Every picture of every drawing row, by the cel it is of.
  Iterable<(String, BrushFrameKey, LayerId)> pictures(
    EditorSessionManager session,
  ) sync* {
    final cut = session.requireActiveCut;
    for (final row in lefts.keys) {
      for (final frame in cut.layers.byId(row)!.frames) {
        for (final layer in frame.layers.layers) {
          final key = session.brushFrameKeyForCut(
            cut,
            row,
            PictureId.at(frame.id, layer.number),
          );
          yield (key.pictureId.spelling, key, row);
        }
      }
    }
  }

  /// Stood on [a] at frame 0, every picture inked.
  Future<EditorSessionManager> pump(
    WidgetTester tester,
    Project project,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(home: HomePage(initialProject: project)));
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    for (final (_, key, row) in pictures(session)) {
      session.renderCaches.brushFrameStore.storeBakedSurface(
        key,
        columnOn(session, lefts[row]!),
      );
    }
    session.selectLayer(a);
    session.selectFrameIndex(0);
    await tester.pumpAndSettle();
    return session;
  }

  void pick(EditorSessionManager session, List<LayerId> rows) =>
      session.rowSelection.value = [
        for (final row in rows) LayerRowAddress(row),
      ];

  /// The left edge of each picture's ink — null where it holds none — by
  /// the cel, as a row of its own or a linked one names it.
  Map<String, int?> inkLefts(EditorSessionManager session) {
    int? leftOf(BitmapSurface? surface) {
      final pixels = surface?.tiles[TileCoord(x: 0, y: 0)]?.pixels;
      if (pixels == null) {
        return null;
      }
      for (var x = 0; x < defaultCelTileSize; x += 1) {
        if (pixels[(30 * defaultCelTileSize + x) * 4 + 3] != 0) {
          return x;
        }
      }
      return null;
    }

    return {
      for (final (spelling, key, _) in pictures(session))
        spelling: leftOf(
          session.renderCaches.brushFrameStore.bakedSurfaceOrNull(key),
        ),
    };
  }

  Future<void> press(
    WidgetTester tester,
    EditorSessionManager session,
    PressedStep Function() step,
  ) async {
    final press = step();
    await tester.runAsync(() async => press.ahead?.call((_) {}));
    press.step();
    await tester.pump();
  }

  Future<void> clear(WidgetTester tester, EditorSessionManager session) =>
      press(
        tester,
        session,
        () => session.pixelVerbs.pixelVerbStep(CelPixelVerb.clearPixels),
      );

  /// What [inkLefts] says after [moved]'s pictures went by [by] — or, by
  /// none, were cleared.
  Map<String, int?> after(
    Map<String, int?> before,
    Set<String> moved, {
    int? by,
  }) => {
    for (final MapEntry(:key, :value) in before.entries)
      key: !moved.contains(key)
          ? value
          : by == null
          ? null
          : value! + by,
  };

  testWidgets('🎯every picked row\'s picture at the playhead, in one step — '
      'and no other\'s', (tester) async {
    final session = await pump(tester, rows());
    final before = inkLefts(session);
    expect(before.values, everyElement(isNotNull), reason: '⛔premise: inked');
    pick(session, [a, b]);
    expect(session.pixelVerbs.pixelVerbSubject, PixelVerbSubject.rows);

    final steps = session.historyManager.undoCount;
    await clear(tester, session);

    expect(inkLefts(session), after(before, {'row-a-0', 'row-b-0'}));
    expect(session.historyManager.undoCount, steps + 1);
    session.historyManager.undo();
    await tester.pump();
    expect(inkLefts(session), before);
  });

  testWidgets('the one row stood on, picked or not, is what it was', (
    tester,
  ) async {
    final session = await pump(tester, rows());
    final stood = session.pixelVerbs.pixelVerbCellKeys();
    expect(stood.single.pictureId.cel, cel(a, 0), reason: '⛔premise');

    pick(session, [a]);
    expect(session.pixelVerbs.pixelVerbCellKeys(), stood);
    expect(session.pixelVerbs.transformCellKeys(), stood);
    expect(session.pixelVerbs.transformCelsUnderfoot(), isNull);
  });

  testWidgets('a range of frames is asked before the rows picked', (
    tester,
  ) async {
    final session = await pump(tester, rows());
    pick(session, [a, b]);
    session.frameRangeSelection.value = const TimelineFrameRangeSelection(
      layerId: c,
      startIndex: 0,
      endIndexExclusive: 2,
    );
    expect(session.pixelVerbs.pixelVerbSubject, PixelVerbSubject.range);
    expect(
      [
        for (final key in session.pixelVerbs.pixelVerbCellKeys())
          key.pictureId.cel,
      ],
      [cel(c, 0), cel(c, 1)],
    );
  });

  // 🗣️유저 2026-08-26: 「설마 프로퍼티행에 서있는데도 레이어 그림에
  // 적용하게한거 아니지?」
  testWidgets('a picked property row is no picture: the row stood on is it', (
    tester,
  ) async {
    final session = await pump(tester, rows());
    session.rowSelection.value = [
      const LaneRowAddress(b, 'opacity'),
    ];
    expect(session.pixelVerbs.pixelVerbSubject, PixelVerbSubject.standing);
    expect(
      session.pixelVerbs.pixelVerbCellKeys().single.pictureId.cel,
      cel(a, 0),
    );
  });

  testWidgets('a picked row with no picture there, and one that does not '
      'show, stay as they are', (tester) async {
    for (final project in [rows(blank: b), rows(hidden: b)]) {
      await tester.pumpWidget(const SizedBox());
      final session = await pump(tester, project);
      final before = inkLefts(session);
      pick(session, [a, b, folder]);

      await clear(tester, session);

      expect(inkLefts(session), after(before, {'row-a-0'}));
    }
  });

  testWidgets('of a picture with layers, the layer stood on in each row '
      'alone', (tester) async {
    final two = CelLayers(
      nodes: [CelLayer.first, const CelLayer(number: 2)],
    );
    final session = await pump(tester, rows(layersOf: {a: two, b: two}));
    session.standingCelLayers
      ..pick(a, cel(a, 0), 1)
      ..pick(b, cel(b, 0), 2);
    final before = inkLefts(session);
    pick(session, [a, b]);

    await clear(tester, session);

    expect(
      inkLefts(session),
      after(before, {
        PictureId.at(cel(a, 0), 1).spelling,
        PictureId.at(cel(b, 0), 2).spelling,
      }),
    );
  });

  /// A marquee round every row's ink — what a nudge slides inside.
  void markAll(EditorSessionManager session) =>
      session.pixelVerbs.pixelVerbCanvas = () => (
        region: CanvasSelectionRegion.shape(
          CanvasSelectionShape.rect(left: 0, top: 0, right: 200, bottom: 100),
        ),
        argb: 0xFF000000,
        mask: SelectionMaskOptions.none,
      );

  // The lines of the layer panel are picked as its rows are (F-759), and the
  // user's 「선택한 대상에 … 모두적용」 is said of them too.
  group('the lines of the layer panel picked', () {
    /// 1 · a folder of 2 and 3 · 4, whose eye is shut.
    final layers = CelLayers(
      nodes: [
        CelLayer.first,
        CelFolder(
          name: 'in',
          nodes: const [CelLayer(number: 2), CelLayer(number: 3)],
        ),
        CelLayer(number: 4, laying: laidPlain.withEye(isVisible: false)),
      ],
    );

    Future<EditorSessionManager> pumpLayered(WidgetTester tester) =>
        pump(tester, rows(layersOf: {a: layers, b: layers}));

    CelNodeRowAddress line(LayerId row, [List<int> at = const []]) =>
        CelNodeRowAddress((row: row, cel: cel(row, 0), at: at));

    String picture(LayerId row, int number) =>
        PictureId.at(cel(row, 0), number).spelling;

    for (final (named, lines, worked) in [
      (
        'layers of two cels: each of them, not the one stood on',
        [line(a, [1, 1]), line(b, [0])],
        {picture(a, 3), picture(b, 1)},
      ),
      (
        'a folder: what it holds',
        [line(a, [1])],
        {picture(a, 2), picture(a, 3)},
      ),
      (
        'a cel: all it shows, and not the layer whose eye is shut',
        [line(b)],
        {picture(b, 1), picture(b, 2), picture(b, 3)},
      ),
      (
        'a row with a line of another: both',
        [const LayerRowAddress(a), line(b, [0])],
        {picture(a, 1), picture(b, 1)},
      ),
      (
        'a row with its own cel: the cel, all of it',
        [const LayerRowAddress(a), line(a)],
        {picture(a, 1), picture(a, 2), picture(a, 3)},
      ),
      (
        'a folder with a layer in it: once each',
        [line(a, [1]), line(a, [1, 0])],
        {picture(a, 2), picture(a, 3)},
      ),
    ]) {
      testWidgets('🎯$named — in one step', (tester) async {
        final session = await pumpLayered(tester);
        session.standingCelLayers.pick(a, cel(a, 0), 1);
        final before = inkLefts(session);
        session.rowSelection.value = lines;
        expect(session.pixelVerbs.pixelVerbSubject, PixelVerbSubject.rows);
        markAll(session);
        final steps = session.historyManager.undoCount;

        await press(
          tester,
          session,
          () => session.pixelVerbs.nudgeStep(dx: 7, dy: 0),
        );

        expect(inkLefts(session), after(before, worked, by: 7));
        expect(session.historyManager.undoCount, steps + 1);
        session.historyManager.undo();
        await tester.pump();
        expect(inkLefts(session), before);
      });
    }

    testWidgets('a layer whose eye is shut, picked alone, is nothing to '
        'work', (tester) async {
      final session = await pumpLayered(tester);
      session.rowSelection.value = [
        line(a, [2]),
      ];
      expect(session.pixelVerbs.pixelVerbSubject, PixelVerbSubject.nothing);
      expect(session.pixelVerbs.canRunPixelVerb, isFalse);
    });
  });

  testWidgets('🚨a picture two picked rows share is worked once: slid by the '
      'step, not by two', (tester) async {
    final session = await pump(tester, rows(linked: [b, c]));
    final before = inkLefts(session);
    pick(session, [a, b, c]);
    markAll(session);

    await press(
      tester,
      session,
      () => session.pixelVerbs.nudgeStep(dx: 7, dy: 0),
    );

    expect(inkLefts(session), after(before, {'row-a-0', 'row-b-0'}, by: 7));
  });

  // 🗣️유저 2027-01-01 (-Q3 = a): every picture picked is copied, and they go
  // back one by one from where you stand.
  group('the pixel board', () {
    Future<void> board(
      WidgetTester tester,
      EditorSessionManager session,
      PixelClipboardVerb verb,
    ) => press(
      tester,
      session,
      () => session.pixelVerbs.pixelClipboardVerbStep(verb),
    );

    // The pictures are told apart by where their ink stands.
    testWidgets('🎯the layers of a cel picked in the layer panel go onto '
        'those picked then, top to bottom, whatever order the hand picked '
        'them in — one step', (tester) async {
      final layers = CelLayers(
        nodes: [
          CelLayer.first,
          CelFolder(
            name: 'in',
            nodes: const [CelLayer(number: 2), CelLayer(number: 3)],
          ),
        ],
      );
      final session = await pump(tester, rows(layersOf: {a: layers, b: layers}));
      PictureId id(LayerId row, int number) =>
          PictureId.at(cel(row, 0), number);
      void ink(LayerId row, int number, int left) =>
          session.renderCaches.brushFrameStore.storeBakedSurface(
            session.brushFrameKeyForCut(
              session.requireActiveCut,
              row,
              id(row, number),
            ),
            columnOn(session, left),
          );
      for (final (number, left) in [(1, 10), (2, 30), (3, 50)]) {
        ink(a, number, left);
        ink(b, number, 100);
      }
      final before = inkLefts(session);
      void pickLines(LayerId row, List<List<int>> places) =>
          session.rowSelection.value = [
            for (final at in places)
              CelNodeRowAddress((row: row, cel: cel(row, 0), at: at)),
          ];

      // The folder takes the layer in it along.
      pickLines(a, [
        [0],
        [1, 1],
        [1],
      ]);
      await board(tester, session, PixelClipboardVerb.copy);
      expect(
        [
          for (final row in session.appClipboard.pixels.clip!.rows)
            [for (final held in row) held.length],
        ],
        [
          [3],
        ],
        reason: 'the folder over the layer under it, in one cel of one row',
      );

      pickLines(b, [
        [0],
        [1],
      ]);
      final steps = session.historyManager.undoCount;
      await board(tester, session, PixelClipboardVerb.pasteAbove);

      expect(inkLefts(session), {
        ...before,
        id(b, 1).spelling: 10,
        id(b, 2).spelling: 30,
        id(b, 3).spelling: 50,
      });
      expect(session.historyManager.undoCount, steps + 1);
      session.historyManager.undo();
      await tester.pump();
      expect(inkLefts(session), before);
    });

    /// [row]'s cel at [at] holding 1 and 2 over it, 1 inked at [under] and 2
    /// at [over], each blank with none.
    void inkTwo(
      EditorSessionManager session,
      LayerId row,
      int at, {
      int? under,
      int? over,
    }) {
      for (final (number, left) in [(1, under), (2, over)]) {
        session.renderCaches.brushFrameStore.storeBakedSurface(
          session.brushFrameKeyForCut(
            session.requireActiveCut,
            row,
            PictureId.at(cel(row, at), number),
          ),
          left == null
              ? BitmapSurface(canvasSize: session.requireActiveCut.canvasSize)
              : columnOn(session, left),
        );
      }
    }

    String two(LayerId row, int at, int number) =>
        PictureId.at(cel(row, at), number).spelling;

    /// Every row's cels of two layers, blank — [underOneShut], a third over
    /// them, its eye shut.
    Future<EditorSessionManager> pumpOfTwo(
      WidgetTester tester, {
      bool underOneShut = false,
    }) async {
      final layers = CelLayers(
        nodes: [
          CelLayer.first,
          const CelLayer(number: 2),
          if (underOneShut)
            CelLayer(number: 3, laying: laidPlain.withEye(isVisible: false)),
        ],
      );
      final session = await pump(
        tester,
        rows(layersOf: {for (final row in lefts.keys) row: layers}),
      );
      for (final row in lefts.keys) {
        inkTwo(session, row, 0);
        inkTwo(session, row, 1);
      }
      return session;
    }

    for (final (how, copied) in [
      (
        'picked in the layer panel',
        [
          for (final at in [0, 1])
            CelNodeRowAddress((row: a, cel: cel(a, 0), at: [at])),
        ],
      ),
      ('a range took with their cel', null),
    ]) {
      testWidgets('🚨the layers of a cel $how go, with none picked, into the '
          'layers of the cel stood on, from the one stood on down — and into '
          'no row below it', (tester) async {
        final session = await pumpOfTwo(tester);
        inkTwo(session, a, 0, under: 10, over: 30);
        final before = inkLefts(session);
        if (copied == null) {
          session.frameRangeSelection.value = const TimelineFrameRangeSelection(
            layerId: a,
            startIndex: 0,
            endIndexExclusive: 1,
          );
        } else {
          session.rowSelection.value = copied;
        }
        await board(tester, session, PixelClipboardVerb.copy);

        session.frameRangeSelection.value = null;
        session.rowSelection.value = const [];
        session.selectFrameIndex(1);
        session.standingCelLayers.pick(a, cel(a, 1), 2);
        await tester.pump();
        final steps = session.historyManager.undoCount;
        await board(tester, session, PixelClipboardVerb.pasteAbove);

        final pasted = {...before, two(a, 1, 1): 10, two(a, 1, 2): 30};
        expect(inkLefts(session), pasted);
        expect(session.historyManager.undoCount, steps + 1);
        session.historyManager.undo();
        await tester.pump();
        expect(inkLefts(session), before);

        // Stood on the lowest, there is room for the topmost alone.
        session.standingCelLayers.pick(a, cel(a, 1), 1);
        await board(tester, session, PixelClipboardVerb.pasteAbove);
        expect(inkLefts(session), {...before, two(a, 1, 1): 30});
        expect(
          find.text(AppText.strings.noticePasteLeftOut(1)),
          findsOneWidget,
        );
        await tester.pumpAndSettle(const Duration(seconds: 1));
      });
    }

    testWidgets('🚨the cels of a row picked in the layer panel go along the '
        'row from the playhead, in its order and not the hand\'s — and into '
        'no row below it', (tester) async {
      final session = await pumpOfTwo(tester);
      inkTwo(session, a, 0, under: 10);
      inkTwo(session, a, 1, under: 30);
      final before = inkLefts(session);
      session.rowSelection.value = [
        for (final at in [1, 0])
          CelNodeRowAddress((row: a, cel: cel(a, at), at: const [0])),
      ];
      await board(tester, session, PixelClipboardVerb.copy);

      session.rowSelection.value = const [];
      session.selectLayer(b);
      for (final at in [0, 1]) {
        session.standingCelLayers.pick(b, cel(b, at), 1);
      }
      await tester.pump();
      await board(tester, session, PixelClipboardVerb.pasteAbove);

      expect(inkLefts(session), {
        ...before,
        two(b, 0, 1): 10,
        two(b, 1, 1): 30,
      });
    });

    testWidgets('a cel copied by one of its layers alone goes onto the one '
        'stood on alone, whatever lies under that and however many the cel '
        'before it gave', (tester) async {
      final session = await pumpOfTwo(tester);
      inkTwo(session, a, 0, under: 10, over: 30);
      inkTwo(session, a, 1, under: 50);
      final before = inkLefts(session);
      session.rowSelection.value = [
        for (final (at, line) in [(0, 0), (0, 1), (1, 0)])
          CelNodeRowAddress((row: a, cel: cel(a, at), at: [line])),
      ];
      await board(tester, session, PixelClipboardVerb.copy);

      session.rowSelection.value = const [];
      session.selectLayer(b);
      for (final at in [0, 1]) {
        session.standingCelLayers.pick(b, cel(b, at), 2);
      }
      await tester.pump();
      await board(tester, session, PixelClipboardVerb.pasteAbove);

      expect(inkLefts(session), {
        ...before,
        two(b, 0, 1): 10,
        two(b, 0, 2): 30,
        two(b, 1, 2): 50,
      });
    });

    testWidgets('a cel picked by a layer whose eye is shut keeps its seat: '
        'the one after it goes where it went from', (tester) async {
      final session = await pumpOfTwo(tester, underOneShut: true);
      // Two in it: one picture alone goes where you stand.
      inkTwo(session, a, 1, under: 10, over: 50);
      final before = inkLefts(session);
      session.rowSelection.value = [
        for (final (at, line) in [(0, 2), (1, 0), (1, 1)])
          CelNodeRowAddress((row: a, cel: cel(a, at), at: [line])),
      ];
      await board(tester, session, PixelClipboardVerb.copy);

      session.rowSelection.value = const [];
      session.selectLayer(b);
      for (final at in [0, 1]) {
        session.standingCelLayers.pick(b, cel(b, at), 2);
      }
      await tester.pump();
      await board(tester, session, PixelClipboardVerb.pasteAbove);

      expect(inkLefts(session), {
        ...before,
        two(b, 1, 1): 10,
        two(b, 1, 2): 50,
      });
    });

    testWidgets('a row picked with a line of its cel gives both pictures, '
        'once each and in one cel', (tester) async {
      final session = await pumpOfTwo(tester);
      inkTwo(session, a, 0, under: 10, over: 30);
      session.standingCelLayers.pick(a, cel(a, 0), 1);
      session.rowSelection.value = [
        const LayerRowAddress(a),
        CelNodeRowAddress((row: a, cel: cel(a, 0), at: const [1])),
      ];
      await board(tester, session, PixelClipboardVerb.copy);
      final [[held]] = session.appClipboard.pixels.clip!.rows;
      expect([for (final piece in held) piece!.originLeft], [30, 10]);
    });

    /// [cel]'s ink made one column at [left], or none.
    void ink(EditorSessionManager session, LayerId row, int at, int? left) {
      final key = session.brushFrameKeyForCut(
        session.requireActiveCut,
        row,
        PictureId.first(cel(row, at)),
      );
      final surface = left == null
          ? BitmapSurface(canvasSize: session.requireActiveCut.canvasSize)
          : columnOn(session, left);
      session.renderCaches.brushFrameStore.storeBakedSurface(key, surface);
    }

    /// The drawing rows from the top of the timeline down.
    List<LayerId> drawnRows(EditorSessionManager session) => [
      for (final id in session.clipboard.celRowsDrawn(WorkingPanel.timeline))
        if (lefts.containsKey(id)) id,
    ];

    /// Stood on the top row, the cels of the rows from [blankFrom] down
    /// blank.
    Future<(EditorSessionManager, List<LayerId>)> stood(
      WidgetTester tester, {
      required int blankFrom,
      Project? project,
    }) async {
      final session = await pump(tester, project ?? rows());
      final drawn = drawnRows(session);
      expect(drawn, hasLength(4), reason: '⛔premise');
      for (final row in drawn.skip(blankFrom)) {
        ink(session, row, 0, null);
        ink(session, row, 1, null);
      }
      session.selectLayer(drawn.first);
      await tester.pump();
      return (session, drawn);
    }

    testWidgets('🎯the picked rows\' pictures go onto the rows picked then, '
        'top to bottom, whatever order the hand picked them in — one step', (
      tester,
    ) async {
      final (session, [w, x, y, z]) = await stood(tester, blankFrom: 2);
      final before = inkLefts(session);
      pick(session, [x, w]);
      await board(tester, session, PixelClipboardVerb.copy);
      expect(inkLefts(session), before, reason: 'a copy takes nothing');

      pick(session, [z, y]);
      final steps = session.historyManager.undoCount;
      await board(tester, session, PixelClipboardVerb.pasteAbove);

      expect(inkLefts(session), {
        ...before,
        cel(y, 0).spelling: lefts[w],
        cel(z, 0).spelling: lefts[x],
      });
      expect(session.historyManager.undoCount, steps + 1);
      session.historyManager.undo();
      await tester.pump();
      expect(inkLefts(session), before);
    });

    testWidgets('🎯with none picked they go down from the row stood on, and '
        'those with no row there are told', (tester) async {
      final (session, [w, x, y, z]) = await stood(tester, blankFrom: 3);
      final before = inkLefts(session);
      pick(session, [w, x, y]);
      await board(tester, session, PixelClipboardVerb.copy);
      expect(session.appClipboard.pixels.clip!.pieces, hasLength(3));

      pick(session, const []);
      session.selectLayer(y);
      await tester.pump();
      await board(tester, session, PixelClipboardVerb.pasteBelow);

      expect(inkLefts(session), {
        ...before,
        // Under its own, the leftmost of the two shows.
        cel(y, 0).spelling: [lefts[w]!, lefts[y]!].reduce(min),
        cel(z, 0).spelling: lefts[x],
      });
      expect(find.text(AppText.strings.noticePasteLeftOut(1)), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });

    testWidgets('🎯the pictures of a range go along the row from the '
        'playhead', (tester) async {
      final (session, [w, x, y, _]) = await stood(tester, blankFrom: 1);
      ink(session, w, 1, 25);
      final before = inkLefts(session);
      session.frameRangeSelection.value = TimelineFrameRangeSelection(
        layerId: w,
        startIndex: 0,
        endIndexExclusive: 2,
      );
      await board(tester, session, PixelClipboardVerb.copy);

      session.frameRangeSelection.value = null;
      pick(session, [x, y]);
      await board(tester, session, PixelClipboardVerb.pasteAbove);

      // One row goes onto every row picked.
      expect(inkLefts(session), {
        ...before,
        for (final row in [x, y]) ...{
          cel(row, 0).spelling: lefts[w],
          cel(row, 1).spelling: 25,
        },
      });
    });

    testWidgets('🚨a row a range took with no cel in it keeps its seat: the '
        'rows round it go where they stood, and it takes nothing', (
      tester,
    ) async {
      final (session, drawn) = await stood(
        tester,
        blankFrom: 4,
        project: rows(blank: b),
      );
      final [w, x, y] = drawn.where({a, b, c}.contains).toList();
      expect(x, b, reason: '⛔premise: the one in the middle');
      session.selectLayer(w);
      session.frameRangeSelection.value = TimelineFrameRangeSelection(
        layerId: w,
        layerIds: [w, x, y],
        startIndex: 0,
        endIndexExclusive: 1,
      );
      await board(tester, session, PixelClipboardVerb.copy);
      expect(
        session.appClipboard.pixels.clip!.rows[1],
        isEmpty,
        reason: '⛔premise',
      );

      session.frameRangeSelection.value = null;
      // The playhead goes there with the frame's picture.
      session.selectFrameIndex(1);
      expect(
        await settleAsync(
          tester,
          () => session.editingFrameCursor.value == 1,
        ),
        isTrue,
        reason: '⛔premise',
      );
      for (final row in [w, x, y]) {
        ink(session, row, 1, null);
      }
      await tester.pump();
      final before = inkLefts(session);
      await board(tester, session, PixelClipboardVerb.pasteAbove);
      expect(inkLefts(session), {
        ...before,
        cel(w, 1).spelling: lefts[w],
        cel(y, 1).spelling: lefts[y],
      });
    });

    testWidgets('a cut takes every picture it copied, in one step, and gives '
        'the other programs the one stood on', (tester) async {
      final (session, [w, x, _, _]) = await stood(tester, blankFrom: 4);
      final before = inkLefts(session);
      pick(session, [x, w]);
      session.selectLayer(x);
      pick(session, [x, w]);
      final steps = session.historyManager.undoCount;

      await board(tester, session, PixelClipboardVerb.cut);

      expect(
        inkLefts(session),
        after(before, {cel(w, 0).spelling, cel(x, 0).spelling}),
      );
      expect(session.appClipboard.pixels.piece!.originLeft, lefts[x]);
      expect(session.historyManager.undoCount, steps + 1);
      session.historyManager.undo();
      await tester.pump();
      expect(inkLefts(session), before);
    });

    testWidgets('🚨a picture two picked rows share is held once, and taken '
        'once', (tester) async {
      final session = await pump(tester, rows(linked: [b, c]));
      final before = inkLefts(session);
      pick(session, [a, b, c]);

      await board(tester, session, PixelClipboardVerb.cut);

      expect(session.appClipboard.pixels.clip!.pieces, hasLength(2));
      expect(inkLefts(session), after(before, {'row-a-0', 'row-b-0'}));
    });

    testWidgets('two rows that share a picture are two rows of the clip, as '
        'a timeline\'s are: pasted, they go onto two', (tester) async {
      final session = await pump(tester, rows(linked: [b, c]));
      for (final row in [a, inner]) {
        ink(session, row, 0, null);
      }
      final before = inkLefts(session);
      pick(session, [b, c]);
      await board(tester, session, PixelClipboardVerb.copy);
      expect(session.appClipboard.pixels.clip!.rows, hasLength(2));

      pick(session, [a, inner]);
      await board(tester, session, PixelClipboardVerb.pasteAbove);

      expect(inkLefts(session), {
        ...before,
        for (final row in [a, inner])
          cel(row, 0).spelling: inkLefts(session)[cel(b, 0).spelling],
      });
    });
  });

  group('the transform', () {
    Future<CanvasSelectionCommands> openTheBox(WidgetTester tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyT);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await pumpFrames(tester);
      final commands = tester
          .widget<CanvasSelectionLayer>(find.byType(CanvasSelectionLayer).first)
          .selectionCommands!;
      commands.beginTransform();
      await pumpFrames(tester);
      expect(commands.transformActive, isTrue, reason: '⛔premise: it is open');
      return commands;
    }

    Set<String> lifted(WidgetTester tester) => {
      for (final key
          in tester
              .widget<FramePictureView>(find.byType(FramePictureView).first)
              .live!
              .liftedRows
              .keys)
        key.pictureId.cel.spelling,
    };

    Future<void> confirm(
      WidgetTester tester,
      CanvasSelectionCommands commands,
    ) async {
      await windowBehind(tester, () async => commands.applyTransform());
      await pumpFrames(tester);
    }

    testWidgets('🎯lifts every picked row\'s picture and lands them all, in '
        'one step — a folder\'s rows with it', (tester) async {
      final session = await pump(tester, rows());
      final before = inkLefts(session);
      pick(session, [a, b, folder]);
      await pumpFrames(tester);
      final steps = session.historyManager.undoCount;

      final commands = await openTheBox(tester);
      expect(lifted(tester), {'row-b-0', 'inner-0'});
      commands.editTransformValues((now) => now.copyWith(tx: 20));
      await pumpFrames(tester);
      await confirm(tester, commands);

      expect(
        inkLefts(session),
        after(before, {'row-a-0', 'row-b-0', 'inner-0'}, by: 20),
      );
      expect(session.historyManager.undoCount, steps + 1);
      session.historyManager.undo();
      await pumpFrames(tester);
      expect(inkLefts(session), before);
    });

    testWidgets('🚨lands a picture two picked rows share once', (tester) async {
      final session = await pump(tester, rows(linked: [a, b]));
      final before = inkLefts(session);
      pick(session, [a, b, c]);
      await pumpFrames(tester);

      final commands = await openTheBox(tester);
      commands.editTransformValues((now) => now.copyWith(tx: 20));
      await pumpFrames(tester);
      await confirm(tester, commands);

      expect(inkLefts(session), after(before, {'row-a-0', 'row-c-0'}, by: 20));
    });

    testWidgets('a row picked while the box is open is lifted with it', (
      tester,
    ) async {
      final session = await pump(tester, rows());
      await openTheBox(tester);
      expect(lifted(tester), isEmpty, reason: '⛔premise: the one stood on');

      pick(session, [a, b]);
      await pumpFrames(tester);

      expect(lifted(tester), {'row-b-0'});
    });
  });
}
