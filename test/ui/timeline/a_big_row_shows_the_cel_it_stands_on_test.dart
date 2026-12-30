import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_cache_invalidation.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_pictures.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/playback/editor_cache_invalidation_hub.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/input/value_control_pointers.dart';
import 'package:anicel/src/ui/session/session_row_pictures.dart';
import 'package:anicel/src/ui/storyboard_cut_thumbnail_store.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show AppColors;
import 'package:anicel/src/ui/timeline/berth_row.dart';
import 'package:anicel/src/ui/timeline/row_picture.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';

import '../../helpers/named_finders.dart';
import '../../helpers/storyboard_host.dart';
import '../../helpers/timeline_host.dart';

/// 🗣️I-187 (유저 2026-12-02): a big row shows the cel it stands on — Q3
/// 「R2 — R1 + 그 아래 이 행의 지금 프레임 그림 한 장」, Q7 「왼쪽에 한 장」,
/// Q8 「이 레이어랑 프레임 썸네일은 순수한 그림만을 보여주는것임. 즉 다른거없이
/// 그 레이어의 그림만 보임」, Q11 E1 「캔버스 크기 체크무늬(TVP 처럼)」 — held
/// beside the panels' pictures in their one store, by the same code.
void main() {
  tearDown(debugClearValueControlPointers);

  Future<ui.Image> solidImage(int width, int height, Color color) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = color,
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(width, height);
    } finally {
      picture.dispose();
    }
  }

  /// [paint]'s asks, made again whenever a picture lands, until nothing is
  /// left to render — bounded, so a store that never rests fails here.
  Future<void> shownUntilIdle(
    WidgetTester tester,
    StoryboardCutThumbnailStore store,
    void Function() paint,
  ) async {
    store.addListener(paint);
    try {
      await tester.runAsync(() async {
        paint();
        for (var wait = 0; store.pending; wait += 1) {
          if (wait == 400) {
            fail('the store never came to rest');
          }
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      });
    } finally {
      store.removeListener(paint);
    }
  }

  group('the store holds a cel\'s picture beside the panels\'', () {
    Cut cut() => Cut(
      id: const CutId('c'),
      name: 'C',
      duration: 12,
      canvasSize: const CanvasSize(width: 64, height: 36),
      layers: [
        Layer(
          id: const LayerId('a'),
          name: 'A',
          frames: [
            Frame(id: const FrameId('f1'), duration: 1),
            Frame(id: const FrameId('f2'), duration: 1),
          ],
        ),
      ],
    );

    BrushFrameKey celOf(String frame) => BrushFrameKey(
      projectId: const ProjectId('p'),
      trackId: const TrackId('t'),
      cutId: const CutId('c'),
      layerId: const LayerId('a'),
      pictureId: PictureId.first(FrameId(frame)),
    );

    testWidgets('🚨a cel\'s picture is drawn again when ITS cel is drawn on '
        '— never for another cel of its cut — and the painters of its cut '
        'hear it land', (tester) async {
      final hub = EditorCacheInvalidationHub();
      final drawn = <String>[];
      final store = StoryboardCutThumbnailStore(
        originalSize: () => const ui.Size(1920, 1080),
        render: (_, _, _, _) => solidImage(2, 2, Colors.black),
        renderCel: (_, cel, _, _) {
          drawn.add(cel.pictureId.cel.spelling);
          return solidImage(2, 2, Colors.black);
        },
        invalidationHub: hub,
      );
      addTearDown(store.dispose);
      var heard = 0;
      store.noticesFor([const CutId('c')]).addListener(() => heard += 1);
      void paint() {
        for (final frame in ['f1', 'f2']) {
          store.celPictureFor(cut(), celOf(frame), 0, shownHeight: 48);
        }
      }

      await shownUntilIdle(tester, store, paint);
      expect(drawn, ['f1', 'f2']);
      expect(heard, greaterThan(0), reason: 'the cut\'s painters heard');
      expect(
        store.celPictureFor(cut(), celOf('f1'), 0, shownHeight: 48),
        isNotNull,
      );

      hub.invalidateBrushFrame(
        BrushFrameCacheInvalidation(frameKey: celOf('f1'), wholeFrame: true),
      );
      await tester.pump(Duration.zero);
      await shownUntilIdle(tester, store, paint);
      expect(
        drawn,
        ['f1', 'f2', 'f1'],
        reason: 'drawn on, f1 is drawn again — and f2, not drawn on, is not',
      );
    });

    testWidgets('a cel\'s picture is drawn again when its row shows in '
        'another colour — or as drawn again', (tester) async {
      var drawn = 0;
      final store = StoryboardCutThumbnailStore(
        originalSize: () => const ui.Size(1920, 1080),
        render: (_, _, _, _) => solidImage(2, 2, Colors.black),
        renderCel: (_, _, _, _) {
          drawn += 1;
          return solidImage(2, 2, Colors.black);
        },
      );
      addTearDown(store.dispose);
      const blue = LayerColor(main: 0xFF3E8CEC);
      for (final (shown, times) in [
        (null, 1),
        (blue, 2),
        (blue, 2),
        (blue.copyWith(sub: 0xFF000000), 3),
        (blue.copyWith(isOn: false), 4),
      ]) {
        final asked = cut().copyWith(
          layers: [cut().layers.single.copyWith(layerColor: shown)],
        );
        await shownUntilIdle(
          tester,
          store,
          () => store.celPictureFor(asked, celOf('f1'), 0, shownHeight: 48),
        );
        expect(drawn, times, reason: '$shown');
      }
    });

    testWidgets('🚨a cel of several layers is drawn again when any of them is '
        'drawn on, and when one is laid another way', (tester) async {
      final hub = EditorCacheInvalidationHub();
      var drawn = 0;
      final store = StoryboardCutThumbnailStore(
        originalSize: () => const ui.Size(1920, 1080),
        render: (_, _, _, _) => solidImage(2, 2, Colors.black),
        renderCel: (_, _, _, _) {
          drawn += 1;
          return solidImage(2, 2, Colors.black);
        },
        invalidationHub: hub,
      );
      addTearDown(store.dispose);
      Future<void> shown(Iterable<CelLayerNode> over) => shownUntilIdle(
        tester,
        store,
        () => store.celPictureFor(
          cut().copyWith(
            layers: [
              rowWithLayersHung(cut().layers.single, {
                const FrameId('f1'): CelLayers(
                  nodes: [CelLayer.first, ...over],
                  made: 2,
                ),
              }),
            ],
          ),
          celOf('f1'),
          0,
          shownHeight: 48,
        ),
      );
      const second = CelLayer(number: 2);
      await shown(const [second]);
      await shown(const [second]);
      expect(drawn, 1);

      hub.invalidateBrushFrame(
        BrushFrameCacheInvalidation(
          frameKey: celOf('f1').atLayer(2),
          wholeFrame: true,
        ),
      );
      await tester.pump(Duration.zero);
      await shown(const [second]);
      expect(drawn, 2, reason: 'its second layer was drawn on');

      await shown(const [
        CelLayer(
          number: 2,
          laying: (
            opacity: 0.5,
            blendMode: LayerBlendMode.normal,
            isVisible: true,
            clipsToBelow: false,
            layerColor: null,
          ),
        ),
      ]);
      expect(drawn, 3, reason: 'its second layer is laid at half');

      await shown(const []);
      expect(drawn, 4, reason: 'it holds one of them no more');
    });

    testWidgets('a cel asked at another width shows the one in hand until '
        'that width lands — as a panel\'s does', (tester) async {
      final store = StoryboardCutThumbnailStore(
        originalSize: () => const ui.Size(1920, 1080),
        render: (_, _, _, _) => solidImage(2, 2, Colors.black),
        renderCel: (_, _, _, width) => solidImage(width, 1, Colors.black),
      );
      addTearDown(store.dispose);
      await shownUntilIdle(
        tester,
        store,
        () => store.celPictureFor(cut(), celOf('f1'), 0, shownHeight: 36),
      );
      final small = store.celPictureFor(
        cut(),
        celOf('f1'),
        0,
        shownHeight: 36,
      )!;
      expect(
        store.celPictureFor(cut(), celOf('f1'), 0, shownHeight: 360),
        same(small),
        reason: 'another width of the same cel stands in',
      );
      expect(
        store.celPictureFor(cut(), celOf('f2'), 0, shownHeight: 36),
        isNull,
        reason: 'another cel is not this one',
      );
    });
  });

  group('the session\'s pictures: the cel each row shows where it stands', () {
    const canvas = CanvasSize(width: 64, height: 36);

    Layer drawingRow(String id, Map<int, String> blocks) => Layer(
      id: LayerId(id),
      name: id,
      kind: LayerKind.animation,
      frames: [
        for (final frame in {...blocks.values})
          Frame(id: FrameId(frame), duration: 1),
      ],
      timeline: {
        for (final MapEntry(key: at, value: frame) in blocks.entries)
          at: TimelineExposure.drawing(FrameId(frame), length: 3),
      },
    );

    Project project() => Project(
      id: const ProjectId('rows'),
      name: 'Rows',
      createdAt: DateTime.utc(2026, 12, 2),
      tracks: [
        Track(
          id: const TrackId('t'),
          name: 'V',
          cuts: [
            Cut(
              id: const CutId('one'),
              name: '1',
              duration: 12,
              canvasSize: canvas,
              layers: [
                // f1 over [0, 3) is inked, f2 over [3, 6) is not; [6, 12)
                // is a gap.
                drawingRow('a', {0: 'f1', 3: 'f2'}),
                Layer(
                  id: const LayerId('cam'),
                  name: 'Camera',
                  kind: LayerKind.camera,
                  frames: const [],
                ),
              ],
            ),
            Cut(
              id: const CutId('two'),
              name: '2',
              duration: 12,
              canvasSize: canvas,
              layers: [
                drawingRow('b', {0: 'g1', 3: 'g2'}),
              ],
            ),
          ],
        ),
      ],
    );

    /// [frame] of [layer] in [cutId] inked — a dab its store holds.
    void ink(EditorSessionManager s, String cutId, String layer, String frame) {
      final cut = s.repository
          .requireProject()
          .tracks
          .single
          .cuts
          .singleWhere((cut) => cut.id == CutId(cutId));
      final pixels = Uint8List(defaultCelTileSize * defaultCelTileSize * 4);
      pixels[3] = 255;
      s.renderCaches.brushFrameStore.storeBakedSurface(
        s.brushFrameKeyForCut(
          cut,
          LayerId(layer),
          PictureId.first(FrameId(frame)),
        ),
        BitmapSurface(canvasSize: canvas).putTiles([
          (
            coord: TileCoord(x: 0, y: 0),
            tile: BitmapTile(size: defaultCelTileSize, pixels: pixels),
          ),
        ]),
      );
    }

    ({
      EditorSessionManager session,
      StoryboardCutThumbnailStore store,
      RowPictures pictures,
      List<(String, int)> drawn,
    })
    rows() {
      final s = EditorSessionManager(initialProject: project());
      addTearDown(s.dispose);
      ink(s, 'one', 'a', 'f1');
      ink(s, 'two', 'b', 'g1');
      final drawn = <(String, int)>[];
      final store = StoryboardCutThumbnailStore(
        originalSize: () => const ui.Size(1920, 1080),
        render: (_, _, _, _) => solidImage(2, 2, Colors.black),
        renderCel: (_, cel, frameIndex, _) {
          drawn.add((cel.pictureId.cel.spelling, frameIndex));
          return solidImage(2, 2, Colors.black);
        },
        invalidationHub: s.renderCaches.cacheInvalidationHub,
      );
      addTearDown(store.dispose);
      return (
        session: s,
        store: store,
        pictures: sessionRowPictures(s, store),
        drawn: drawn,
      );
    }

    testWidgets('🚨a drawing row shows the cel it shows at the cursor — its '
        'picture once it lands, over its cut\'s canvas; a cel with no '
        'pixels and a gap show the checker alone', (tester) async {
      final (:session, :store, :pictures, :drawn) = rows();
      RowPictureNow? a() => standing(pictures, const LayerId('a'));
      expect(session.activeCutId, const CutId('one'), reason: '⛔전제');

      session.selectFrameIndex(1);
      expect(a()?.drawn, isTrue);
      expect(a()?.canvas, const ui.Size(64, 36));
      await shownUntilIdle(tester, store, a);
      expect(drawn, [('f1', 1)], reason: 'the cel at the cursor, there');
      expect(a()?.image, isNotNull, reason: 'its picture, landed');

      session.selectFrameIndex(4);
      expect(a()?.drawn, isFalse, reason: 'f2 holds no pixels');
      session.selectFrameIndex(8);
      expect(a()?.drawn, isFalse, reason: 'a gap shows no cel');
      await shownUntilIdle(tester, store, a);
      expect(drawn, [('f1', 1)], reason: 'nothing to draw is drawn');
    });

    testWidgets('a row whose cels hold no artwork shows none; a row of a '
        'cut not stood in shows its cut\'s first frame — where a projection '
        'row\'s lane labels read it', (tester) async {
      final (:session, :store, :pictures, :drawn) = rows();
      session.selectFrameIndex(4);
      expect(
        standing(pictures, const LayerId('cam')),
        isNull,
        reason: 'a camera row has no cel to show',
      );
      expect(pictures.standsAt(const LayerId('b')), 0);
      final b = standing(pictures, const LayerId('b'));
      expect(b?.drawn, isTrue, reason: 'g1 at its first frame, inked');
      await shownUntilIdle(
        tester,
        store,
        () => standing(pictures, const LayerId('b')),
      );
      expect(drawn, [('g1', 0)]);
    });

    testWidgets('🚨a frame block shows the cel at the frame it starts on, '
        'wherever the cursor stands (I-187 걸음 3)', (tester) async {
      final (:session, :store, :pictures, :drawn) = rows();
      session.selectFrameIndex(8);
      expect(
        standing(pictures, const LayerId('a'))?.drawn,
        isFalse,
        reason: '⛔전제: the cursor stands in the gap',
      );
      RowPictureNow? block(int start) =>
          pictures.at(const LayerId('a'), start, shownHeight: 57);
      expect(block(0)?.drawn, isTrue, reason: 'f1, inked');
      expect(block(3)?.drawn, isFalse, reason: 'f2 holds no pixels');
      await shownUntilIdle(tester, store, () => block(0));
      expect(drawn, [('f1', 0)], reason: 'its own cel, at its own frame');
      expect(block(0)?.image, isNotNull);
    });

    testWidgets('a row\'s pictures hear an edit of its cut and a landing; '
        'the frame it stands on, the cursor — which a block never waits on',
        (tester) async {
      final (:session, :store, :pictures, drawn: _) = rows();
      var heard = 0;
      var stood = 0;
      // Asked for many rows at once, as the conte's row of every cut asks —
      // the first of them in no cut.
      pictures
          .noticesFor([const LayerId('gone'), const LayerId('a')])
          .addListener(() => heard += 1);
      pictures.cursor.addListener(() => stood += 1);
      session.selectFrameIndex(2);
      expect(stood, greaterThan(0), reason: 'the cursor');
      expect(pictures.standsAt(const LayerId('a')), 2);
      heard = 0;
      await shownUntilIdle(
        tester,
        store,
        () => standing(pictures, const LayerId('a')),
      );
      expect(heard, greaterThan(0), reason: 'its picture landed');
      heard = 0;
      session.selectFrameIndex(1);
      expect(heard, 0, reason: 'a step of the cursor alone');
    });
  });

  group('the room under a big row\'s first line', () {
    Project project() => Project(
      id: const ProjectId('room'),
      name: 'Room',
      createdAt: DateTime.utc(2026, 12, 2),
      tracks: [
        Track(
          id: const TrackId('t'),
          name: 'V',
          cuts: [
            Cut(
              id: const CutId('c'),
              name: 'C',
              duration: 12,
              canvasSize: const CanvasSize(width: 640, height: 360),
              layers: [
                for (var i = 0; i < 3; i += 1)
                  Layer(id: LayerId('l$i'), name: 'L$i', frames: const []),
              ],
            ),
          ],
        ),
      ],
    );

    /// Pictures that answer one shape for every row, and note who asked.
    ({RowPictures pictures, List<(LayerId, double)> asked}) asking() {
      final asked = <(LayerId, double)>[];
      return (
        pictures: (
          standsAt: (_) => 0,
          at: (layer, _, {required shownHeight}) {
            asked.add((layer, shownHeight));
            return (
              canvas: const ui.Size(16, 9),
              image: null,
              drawn: false,
            );
          },
          noticesFor: (_) => const _Silent(),
          cursor: const _Silent(),
        ),
        asked: asked,
      );
    }

    testWidgets('🚨a big row stands its picture under its first line, past '
        'its label, held left and clear of the room\'s edges; a small row '
        'has none', (tester) async {
      final (:pictures, :asked) = asking();
      final s = await pumpTimelineHost(
        tester,
        project(),
        surface: const Size(870, 446),
        pictures: pictures,
      );
      expect(find.byType(RowPicture), findsNothing, reason: 'no row is big');

      s.railView.bigRowIds.value = {const LayerId('l1')};
      await tester.pumpAndSettle();
      final picture = find.byType(RowPicture);
      expect(picture, findsOneWidget);
      final row = tester.getRect(find.named('timeline-layer-row-l1'));
      final room = tester.getRect(picture);
      final line = row.height / timelineBigRowRows;
      expect(
        room.left,
        tester.getRect(find.named('timeline-big-row-l1')).left +
            rowPictureInset,
        reason: 'past the label, where the first line\'s controls begin',
      );
      expect(room.top, row.top + line + rowPictureInset);
      expect(room.bottom, row.bottom - rowPictureInset);
      expect(asked.map((ask) => ask.$1).toSet(), {const LayerId('l1')});
      expect(
        asked.last.$2,
        room.height * tester.view.devicePixelRatio,
        reason: 'it asks for as many device pixels as it shows',
      );

      s.railView.bigRowIds.value = const {};
      await tester.pumpAndSettle();
      expect(find.byType(RowPicture), findsNothing);
    });

    testWidgets('every big head of the conte panel stands the same picture — '
        'the transition\'s, the camera\'s, the conte\'s and an SE\'s', (
      tester,
    ) async {
      final (:pictures, asked: _) = asking();
      // A new project's track — its camera and its S rows — and a conte
      // row in its cut.
      final film = createDefaultProject();
      final cut = film.tracks.single.cuts.single;
      final s = await pumpStoryboardHost(
        tester,
        film.copyWith(
          tracks: [
            film.tracks.single.copyWith(
              cuts: [
                cut.copyWith(
                  layers: [
                    ...cut.layers,
                    Layer(
                      id: const LayerId('conte'),
                      name: 'Conte',
                      kind: LayerKind.storyboard,
                      frames: const [],
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        surface: const Size(1600, 1400),
        pictures: pictures,
      );
      expect(find.byType(RowPicture), findsNothing);
      final track = s.repository.requireProject().tracks.single;
      s.railView.bigRowIds.value = {
        track.transitionLayer.id,
        for (final cut in track.cuts)
          for (final layer in cut.layers) layer.id,
        for (final layer in track.seLayers) layer.id,
      };
      await tester.pumpAndSettle();
      final id = track.id.value;
      for (final head in [
        'storyboard-transition-label-$id',
        'storyboard-camera-label-$id',
        'storyboard-conte-label-$id',
        'storyboard-se-label-$id-1',
      ]) {
        expect(
          find.descendant(
            of: find.byKey(ValueKey<String>(head)),
            matching: find.byType(RowPicture),
          ),
          findsOneWidget,
          reason: '$head wears the timeline row, room and all',
        );
      }
    });
  });

  group('what the room paints', () {
    final boundary = GlobalKey();

    /// A room 200 × 48 for row `l`, standing in a row kept for [berth]
    /// where one is given.
    Future<void> room(
      WidgetTester tester,
      RowPictures pictures, {
      Layer? berth,
    }) {
      Widget picture = RowPicture(
        layer: const LayerId('l'),
        pictures: pictures,
      );
      if (berth != null) {
        picture = BerthRow(layer: berth, child: picture);
      }
      return tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: boundary,
              child: SizedBox(width: 200, height: 48, child: picture),
            ),
          ),
        ),
      );
    }

    Future<ui.Image> painted(WidgetTester tester) async =>
        (await tester.runAsync(
          () =>
              (boundary.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary)
                  .toImage(),
        ))!;

    Future<ui.Image> shot(WidgetTester tester, RowPictureNow now) async {
      await room(tester, (
        standsAt: (_) => 0,
        at: (_, _, {required shownHeight}) => now,
        noticesFor: (_) => const _Silent(),
        cursor: const _Silent(),
      ));
      return painted(tester);
    }

    Future<Color> pixel(WidgetTester tester, ui.Image image, int x, int y) async {
      final bytes = (await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
      ))!;
      final at = (y * image.width + x) * 4;
      return Color.fromARGB(
        bytes.getUint8(at + 3),
        bytes.getUint8(at),
        bytes.getUint8(at + 1),
        bytes.getUint8(at + 2),
      );
    }

    testWidgets('🚨its cut\'s canvas held to the left: the cel over the '
        'checker; an empty one the checker alone, and one still to come '
        'too; nothing past the canvas', (tester) async {
      const red = Color(0xFFFF0000);
      final cel = (await tester.runAsync(() => solidImage(16, 9, red)))!;
      addTearDown(cel.dispose);
      const canvas = ui.Size(16, 9);
      // 48 tall over 16:9 is 85⅓ wide, from the left.
      final drawn = await shot(tester, (
        canvas: canvas,
        image: cel,
        drawn: true,
      ));
      expect(await pixel(tester, drawn, 4, 24), red, reason: 'the cel');
      expect(
        (await pixel(tester, drawn, 150, 24)).a,
        0,
        reason: 'past the canvas, nothing',
      );

      final empty = await shot(tester, (
        canvas: canvas,
        image: null,
        drawn: false,
      ));
      final cell = await pixel(tester, empty, 4, 24);
      expect(cell.a, 1, reason: 'the checker, opaque');
      expect(cell, isNot(red));
      expect(
        cell,
        isNot(AppColors.washUp),
        reason: 'the checker, not the wash of a picture still to come',
      );
      expect((await pixel(tester, empty, 150, 24)).a, 0);

      final waiting = await shot(tester, (
        canvas: canvas,
        image: null,
        drawn: true,
      ));
      expect(
        await pixel(tester, waiting, 4, 24),
        cell,
        reason: '「회색? … 안생기도록」 — the canvas as before it was drawn, '
            'not the wash (F-639)',
      );
    });

    testWidgets('a notice of its row paints it again, with what the pictures '
        'say then', (tester) async {
      const red = Color(0xFFFF0000);
      final cel = (await tester.runAsync(() => solidImage(16, 9, red)))!;
      addTearDown(cel.dispose);
      final notice = ValueNotifier(0);
      addTearDown(notice.dispose);
      RowPictureNow now = (
        canvas: const ui.Size(16, 9),
        image: null,
        drawn: false,
      );
      await room(tester, (
        standsAt: (_) => 0,
        at: (_, _, {required shownHeight}) => now,
        noticesFor: (_) => notice,
        cursor: const _Silent(),
      ));
      expect(
        await pixel(tester, await painted(tester), 4, 24),
        isNot(red),
        reason: '⛔전제: the checker alone',
      );

      now = (canvas: const ui.Size(16, 9), image: cel, drawn: true);
      notice.value += 1;
      await tester.pump();
      expect(await pixel(tester, await painted(tester), 4, 24), red);
    });

    testWidgets('🚨it shows the frame its row stands on, and the cursor '
        'moving paints it again at the frame it stands on then', (
      tester,
    ) async {
      const red = Color(0xFFFF0000);
      final cel = (await tester.runAsync(() => solidImage(16, 9, red)))!;
      addTearDown(cel.dispose);
      final cursor = ValueNotifier(3);
      addTearDown(cursor.dispose);
      final asked = <int>[];
      await room(tester, (
        standsAt: (_) => cursor.value,
        at: (_, frame, {required shownHeight}) {
          asked.add(frame);
          return frame == 7
              ? (canvas: const ui.Size(16, 9), image: cel, drawn: true)
              : (canvas: const ui.Size(16, 9), image: null, drawn: false);
        },
        noticesFor: (_) => const _Silent(),
        cursor: cursor,
      ));
      expect(asked.toSet(), {3});
      expect(
        await pixel(tester, await painted(tester), 4, 24),
        isNot(red),
        reason: '⛔전제: frame 3 holds no cel',
      );

      cursor.value = 7;
      await tester.pump();
      expect(asked.last, 7);
      expect(await pixel(tester, await painted(tester), 4, 24), red);
    });

    testWidgets('it shows the layer its kept row stands for now — not the '
        'one it was built for (I-57 ㉣)', (tester) async {
      final asked = <LayerId>[];
      final RowPictures pictures = (
        standsAt: (_) => 0,
        at: (layer, _, {required shownHeight}) {
          asked.add(layer);
          return null;
        },
        noticesFor: (_) => const _Silent(),
        cursor: const _Silent(),
      );
      Layer row(String id) =>
          Layer(id: LayerId(id), name: id, frames: const []);

      await room(tester, pictures, berth: row('m'));
      expect(asked.toSet(), {const LayerId('m')});
      asked.clear();
      await room(tester, pictures, berth: row('n'));
      expect(asked.toSet(), {const LayerId('n')}, reason: 'kept, re-berthed');
    });
  });
}

/// [layer]'s picture where its row stands — what its rail shows.
RowPictureNow? standing(RowPictures pictures, LayerId layer) =>
    pictures.at(layer, pictures.standsAt(layer), shownHeight: 48);

/// A notice no one gives.
class _Silent implements Listenable {
  const _Silent();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}
