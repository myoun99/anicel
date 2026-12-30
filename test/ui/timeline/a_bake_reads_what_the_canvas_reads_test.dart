import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_folder.dart' show createFolderLayer;
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_matte.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/import/raster_cel_import.dart'
    show bakeCelSurface;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/merge_layer_rows.dart';
import 'package:anicel/src/ui/timeline/rasterize_fx_group.dart';

import '../../helpers/a_bake_drawn.dart';
import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/wait_window.dart';

/// Card an-fx-rasterized-loses-a-map-that-is-a-folder (🗣️I-120-Q1 「늘
/// 보이던 그대로」 · I-78-Q6): a RASTERIZE and a MERGE bake what the canvas
/// shows, so a blur map and a matte are read for them as the canvas reads
/// them — whatever lends its picture, and wherever it and the row baked lie.
void main() {
  opensTheEnginesScreens();

  const canvasSize = CanvasSize(width: 64, height: 48);
  const cutId = CutId('cut');
  const white = [255, 255, 255, 255];

  /// A cel filled with [rgba] over `from` · `to`, its canvas's pixels.
  BitmapSurface filled(
    ({int x, int y}) from,
    ({int x, int y}) to,
    List<int> rgba,
  ) {
    final pixels = Uint8List(defaultCelTileSize * defaultCelTileSize * 4);
    for (var y = from.y; y < to.y; y += 1) {
      for (var x = from.x; x < to.x; x += 1) {
        final at = (y * defaultCelTileSize + x) * 4;
        pixels.setRange(at, at + 4, rgba);
      }
    }
    return BitmapSurface(
      canvasSize: canvasSize,
      tileSize: defaultCelTileSize,
      tiles: {
        TileCoord(x: 0, y: 0): BitmapTile(
          size: defaultCelTileSize,
          pixels: pixels,
        ),
      },
    );
  }

  Layer still(String id) => Layer(
    id: LayerId(id),
    name: id,
    frames: [Frame(id: FrameId('$id-1'), duration: 2, name: '1')],
    timeline: {0: TimelineExposure.drawing(FrameId('$id-1'), length: 2)},
  );

  TransformTrack pose({
    double x = 32,
    double y = 24,
    double scale = 1,
    double degrees = 0,
  }) => TransformTrack.empty().copyWith(
    position: PropertyTrack<CanvasPoint>.empty().withKey(
      0,
      CanvasPoint(x: x, y: y),
    ),
    scale: scale == 1
        ? null
        : PropertyTrack<CanvasPoint>.empty().withKey(
            0,
            CanvasPoint(x: scale, y: scale),
          ),
    rotation: degrees == 0
        ? null
        : PropertyTrack<double>.empty().withKey(0, degrees),
  );

  Layer folder(String id, [TransformTrack? track]) =>
      createFolderLayer(id: LayerId(id), name: id).copyWith(
        transformTrack: track,
      );

  Layer within(String folder, Layer row) =>
      row.copyWith(folderId: LayerId(folder));

  const lensId = EffectId('lens');

  Layer blurredBy(String map, Layer row) => row.copyWith(
    effects: [
      LayerEffect.defaults(id: lensId, kind: EffectKind.cameraLensBlur)
          .withParameter('blurRadius', EffectParameter(value: 6))
          .withLayer('blurMapLayer', LayerId(map)),
    ],
  );

  Layer cutBy(String matte, Layer row) =>
      row.copyWith(matte: TrackMatte(row: LayerId(matte)));

  /// The rows that lend a picture, by what lends it, and the row they are
  /// read by the name of: white over the canvas's left part, up to the
  /// middle of what `a` and `b` draw.
  final lends = <String, ({String name, List<Layer> rows})>{
    'a row': (name: 'm', rows: [still('m')]),
    'a row moved itself': (
      name: 'm',
      rows: [still('m').copyWith(transformTrack: pose(x: 38, y: 20))],
    ),
    'a row in a moved folder': (
      name: 'm',
      rows: [within('mf', still('m')), folder('mf', pose(x: 38, y: 20))],
    ),
    'a folder': (
      name: 'mf',
      rows: [within('mf', still('m')), folder('mf')],
    ),
    'a moved folder': (
      name: 'mf',
      rows: [within('mf', still('m')), folder('mf', pose(x: 38, y: 20))],
    ),
    'a synced row': (
      name: 'm',
      rows: [
        still('s').copyWith(isVisible: false),
        Layer(
          id: const LayerId('m'),
          name: 'm',
          attachedToLayerId: const LayerId('s'),
          frames: [Frame(id: const FrameId('m-1'), duration: 1, name: '1')],
          baseFrameLinks: {const FrameId('s-1'): const FrameId('m-1')},
          timeline: const {},
        ),
      ],
    ),
  };

  /// [lent]'s rows, the eye of the one read shut: the canvas shows what
  /// reads it alone.
  List<Layer> unseen(({String name, List<Layer> rows}) lent) => [
    for (final row in lent.rows)
      if (row.id.value == lent.name) row.copyWith(isVisible: false) else row,
  ];

  /// A session standing on `a` in a cut of [rows], every row with a cel
  /// inked: `a` green, `b` red, and the others white.
  EditorSessionManager sessionOf(WidgetTester tester, List<Layer> rows) {
    final s = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('project'),
        name: 'Project',
        cameraSize: canvasSize,
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Track',
            cuts: [
              Cut(
                id: cutId,
                name: 'Cut',
                duration: 2,
                canvasSize: canvasSize,
                layers: [...rows, createCameraLayer(cutId: cutId)],
              ),
            ],
          ),
        ],
        createdAt: DateTime.utc(2026),
      ),
    );
    addTearDown(s.dispose);
    final cut = s.requireActiveCut;
    for (final row in cut.layers) {
      for (final cel in row.frames) {
        bakeCelSurface(
          s.renderCaches.brushFrameStore,
          s.brushFrameKeyForCut(cut, row.id, PictureId.first(cel.id)),
          switch (row.id.value) {
            'a' => filled((x: 16, y: 12), (x: 48, y: 28), [0, 160, 0, 255]),
            'b' => filled((x: 16, y: 24), (x: 48, y: 40), [200, 0, 0, 255]),
            _ => filled((x: 0, y: 0), (x: 32, y: 48), white),
          },
        );
      }
    }
    s.selectLayer(const LayerId('a'));
    return s;
  }

  Layer rowOf(EditorSessionManager s, String id) =>
      s.requireActiveCut.layers.byId(LayerId(id))!;

  Future<BuildContext> hostedContext(WidgetTester tester) async {
    late BuildContext hosted;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              hosted = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );
    return hosted;
  }

  bool gone(String window) =>
      find.byKey(ValueKey<String>(window)).evaluate().isEmpty;

  /// How far [one] and [other] lie apart: the most a channel of a pixel
  /// does, by as much of it as shows — a colour all but clear is of few
  /// levels, and one of those read straight is many.
  int apart(WallDrawn one, WallDrawn other) {
    int shown(WallDrawn drawn, int at) => at % 4 == 3
        ? drawn.rgba[at]
        : (drawn.rgba[at] * drawn.rgba[at | 3] / 255).round();
    var most = 0;
    for (var at = 0; at < one.rgba.length; at += 1) {
      final by = (shown(one, at) - shown(other, at)).abs();
      most = by > most ? by : most;
    }
    return most;
  }

  /// That [press] leaves [s] showing what it showed — and that this is not
  /// what it shows with nothing read, so the test asks something.
  Future<void> showsTheSame(
    WidgetTester tester,
    EditorSessionManager s,
    Future<void> Function() press,
  ) async {
    final cut = s.requireActiveCut;
    final was = await wallDrawn(tester, s, cut, 0);
    final unread = await wallDrawn(
      tester,
      s,
      cut.copyWith(
        layers: [
          for (final row in cut.layers)
            if (row.id == const LayerId('a'))
              row.copyWith(
                matte: null,
                effects: [
                  for (final effect in row.effects)
                    effect.withLayer('blurMapLayer', null),
                ],
              )
            else
              row,
        ],
      ),
      0,
    );
    expect(apart(was, unread), greaterThan(40), reason: '⛔premise');
    await press();
    expect(s.requireActiveCut.layers, isNot(cut.layers), reason: 'pressed');
    // A pixel baked is a byte a channel, and one a pose moves is mixed of
    // them anew.
    expect(
      apart(await wallDrawn(tester, s, s.requireActiveCut, 0), was),
      lessThanOrEqualTo(2),
    );
  }

  Future<void> rasterize(
    WidgetTester tester,
    EditorSessionManager s,
    EffectId? effect,
  ) async {
    final before = rowOf(s, 'a');
    final context = await hostedContext(tester);
    unawaited(rasterizeFxGroup(context, s, before.id, effect, 'fx'));
    await settleBehindTheWaitWindow(
      tester,
      () => rowOf(s, 'a') != before && gone('fx-rasterize-progress'),
    );
  }

  group('a lens RASTERIZED', () {
    final stands = <String, List<Layer> Function(Layer a)>{
      'as it is': (a) => [a],
      'moved itself': (a) => [a.copyWith(transformTrack: pose(x: 40, y: 20))],
      'turned and scaled itself': (a) => [
        a.copyWith(transformTrack: pose(x: 36, scale: 1.25, degrees: 30)),
      ],
      'in a moved folder': (a) => [
        within('af', a),
        folder('af', pose(x: 40, y: 20)),
      ],
      'moved in a turned folder': (a) => [
        within('af', a.copyWith(transformTrack: pose(x: 40))),
        folder('af', pose(degrees: 30)),
      ],
    };
    for (final MapEntry(key: what, value: lent) in lends.entries) {
      for (final MapEntry(key: how, value: lies) in stands.entries) {
        testWidgets('$how, its map $what', (tester) async {
          final s = sessionOf(tester, [
            ...unseen(lent),
            ...lies(blurredBy(lent.name, still('a'))),
          ]);
          await showsTheSame(tester, s, () => rasterize(tester, s, lensId));
          expect(rowOf(s, 'a').rowsRead, isEmpty);
        });
      }
    }

    testWidgets('a picture to each place it moves over its map at', (
      tester,
    ) async {
      final s = sessionOf(tester, [
        still('m').copyWith(isVisible: false),
        blurredBy('m', still('a')).copyWith(
          transformTrack: TransformTrack.empty().copyWith(
            position: PropertyTrack<CanvasPoint>.empty()
                .withKey(0, CanvasPoint(x: 32, y: 24))
                .withKey(1, CanvasPoint(x: 44, y: 24)),
          ),
        ),
      ]);
      final was = await wallDrawn(tester, s, s.requireActiveCut, 1);
      await showsTheSame(tester, s, () => rasterize(tester, s, lensId));
      expect(
        apart(await wallDrawn(tester, s, s.requireActiveCut, 1), was),
        lessThanOrEqualTo(2),
      );
      expect(rowOf(s, 'a').frames, hasLength(2));
    });

    testWidgets('with its transform, in a moved folder', (tester) async {
      final s = sessionOf(tester, [
        still('m').copyWith(isVisible: false),
        within(
          'af',
          blurredBy('m', still('a')).copyWith(transformTrack: pose(x: 40)),
        ),
        folder('af', pose(x: 40, y: 20)),
      ]);
      await showsTheSame(tester, s, () => rasterize(tester, s, null));
      expect(rowOf(s, 'a').transformTrack.isEmpty, isTrue);
    });

    testWidgets('with a row riding it, which wears the lens too', (
      tester,
    ) async {
      final s = sessionOf(tester, [
        still('m').copyWith(isVisible: false),
        blurredBy('m', still('a')).copyWith(transformTrack: pose(x: 40)),
        Layer(
          id: const LayerId('b'),
          name: 'b',
          attachedToLayerId: const LayerId('a'),
          frames: [Frame(id: const FrameId('b-1'), duration: 2, name: '1')],
          baseFrameLinks: {const FrameId('a-1'): const FrameId('b-1')},
          timeline: const {},
        ),
      ]);
      await showsTheSame(tester, s, () => rasterize(tester, s, lensId));
    });

  });

  group('rows MERGED', () {
    Future<void> merge(WidgetTester tester, EditorSessionManager s) async {
      s.rowSelection.value = const [
        LayerRowAddress(LayerId('a')),
        LayerRowAddress(LayerId('b')),
      ];
      final context = await hostedContext(tester);
      unawaited(mergeLayerRows(context, s));
      await settleBehindTheWaitWindow(
        tester,
        () =>
            s.requireActiveCut.layers.byId(const LayerId('b')) == null &&
            gone('layer-merge-progress'),
      );
    }

    final stands = <String, List<Layer> Function(Layer a)>{
      'where they are': (a) => [still('b'), a],
      'in a moved folder': (a) => [
        within('af', still('b')),
        within('af', a),
        folder('af', pose(x: 40, y: 20)),
      ],
      'the other out of a moved folder': (a) => [
        within('af', still('b')),
        folder('af', pose(x: 40, y: 20)),
        a,
      ],
    };
    for (final MapEntry(key: what, value: lent) in lends.entries) {
      for (final MapEntry(key: how, value: lies) in stands.entries) {
        for (final (reads, on) in [('map', blurredBy), ('matte', cutBy)]) {
          testWidgets('$how, the $reads of one $what', (tester) async {
            final s = sessionOf(tester, [
              ...unseen(lent),
              ...lies(on(lent.name, still('a'))),
            ]);
            await showsTheSame(tester, s, () => merge(tester, s));
            expect(rowOf(s, 'a').rowsRead, isEmpty);
          });
        }
      }
    }
  });
}
