import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/conte_key.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart'
    show createBareCut;
import 'package:anicel/src/services/persistence/cel_layers_as_rows.dart';
import 'package:anicel/src/services/persistence/cel_names_in_file.dart';
import 'package:anicel/src/services/persistence/rows_of_cel_layers.dart';
import 'package:flutter_test/flutter_test.dart';

/// Card a-cel-holds-layers-of-its-own (유저 2026-12-29: 「클튜임포트 기준대로
/// 어태치로 분해」): the rows an Anicel from before cels held layers reads in
/// their place.
void main() {
  CelLayer layer(
    int number, {
    double opacity = 1,
    LayerBlendMode blend = LayerBlendMode.normal,
    bool shown = true,
    bool clips = false,
    LayerColor? color,
  }) => CelLayer(
    number: number,
    laying: (
      opacity: opacity,
      blendMode: blend,
      isVisible: shown,
      clipsToBelow: clips,
      layerColor: color,
    ),
  );

  CelFolder folder(
    List<CelLayerNode> nodes, {
    double opacity = 1,
    LayerBlendMode blend = LayerBlendMode.passThrough,
    bool shown = true,
    bool clips = false,
    LayerColor? color,
  }) => CelFolder(
    nodes: nodes,
    laying: (
      opacity: opacity,
      blendMode: blend,
      isVisible: shown,
      clipsToBelow: clips,
      layerColor: color,
    ),
  );

  Frame cel(String id, List<CelLayerNode> nodes, {CelLaying? laying}) => Frame(
    id: FrameId(id),
    duration: 1,
    layers: CelLayers(nodes: nodes, laying: laying ?? laidPlain),
  );

  Layer rowOf(
    List<Frame> cels, {
    double opacity = 1,
    LayerBlendMode blend = LayerBlendMode.normal,
    bool shown = true,
    bool clips = false,
    LayerKind kind = LayerKind.animation,
  }) => Layer(
    id: const LayerId('a'),
    name: 'A',
    frames: cels,
    opacity: opacity,
    blendMode: blend,
    isVisible: shown,
    clipsToBelow: clips,
    kind: kind,
    timeline: {
      for (final (at, cel) in cels.indexed)
        at: TimelineExposure.drawing(cel.id, length: 1),
    },
  );

  Cut cutOf(List<Layer> rows) {
    final bare = createBareCut(cutId: const CutId('c'), name: '1');
    return bare.copyWith(layers: [...bare.layers, ...rows]);
  }

  /// The rows made of [rows] in a cut, the highest first: each its name, and
  /// the layers its cels show, by the cel.
  List<List<Object>> linesOf(List<Layer> rows) => [
    for (final (of: _, line: _, :row)
        in rowsOfCelLayersIn(cutOf(rows)).reversed)
      [
        row.name,
        {
          for (final frame in row.frames)
            if (layerShownBy(frame.id) case final picture?)
              picture.cel.value: picture.number,
        },
      ],
  ];

  List<Layer> madeOf(Layer row) => [
    for (final made in rowsOfCelLayersIn(cutOf([row])).reversed) made.row,
  ];

  test('🎯the top layer stands in the row itself, the rest in attach rows '
      'below it, each cel\'s by their place from the top', () {
    final row = rowOf([
      cel('x', [layer(1), layer(2), layer(3)]),
      cel('y', [layer(2), layer(1)]),
      Frame(id: const FrameId('plain'), duration: 1),
    ]);

    expect(linesOf([row]), [
      ['A-1', {'x': 2, 'y': 2}],
      ['A-2', {'x': 1}],
    ]);
    for (final made in madeOf(row)) {
      expect(made.attachedToLayerId, row.id);
      expect(made.attachedPlacement, AttachedPlacement.below);
      expect(made.attachedMode, AttachedMode.synced);
      expect(made.timeline, isEmpty);
      expect(made.onTimesheet, isFalse);
      expect(
        made.baseFrameLinks.values.toSet(),
        {for (final frame in made.frames) frame.id},
      );
    }
    expect(
      madeOf(row).first.baseFrameLinks.keys,
      const [FrameId('x'), FrameId('y')],
    );
  });

  test('a cut whose cels hold one plain layer each makes no row', () {
    expect(
      linesOf([
        rowOf([Frame(id: const FrameId('x'), duration: 1)]),
      ]),
      isEmpty,
    );
  });

  test('🚨a top layer that is not laid plainly leaves the row\'s own cel '
      'empty: a row lays every cel alike', () {
    final row = rowOf([
      cel('x', [layer(1), layer(2, opacity: 0.5)]),
      cel('y', [layer(1), layer(2)]),
    ]);

    expect(linesOf([row]), [
      ['A-1', {'x': 2}],
      ['A-2', {'x': 1, 'y': 1}],
    ]);
    expect(madeOf(row).first.opacity, 0.5);
  });

  test('what a folder, the cel and the row are laid by goes down to each: '
      'strengths multiplied, one eye shut shuts it, the outermost blend '
      'decides', () {
    Layer made(Layer row) => madeOf(row).last;
    final inAll = made(
      rowOf(
        [
          cel(
            'x',
            [
              folder([layer(1, opacity: 0.5)], opacity: 0.5),
              layer(2),
            ],
            laying: (
              opacity: 0.5,
              blendMode: LayerBlendMode.normal,
              isVisible: true,
              clipsToBelow: false,
              layerColor: null,
            ),
          ),
        ],
        opacity: 0.5,
      ),
    );
    expect(inAll.opacity, 0.0625);
    expect(inAll.isVisible, isTrue);

    LayerBlendMode blendOf(
      LayerBlendMode row,
      LayerBlendMode box,
      LayerBlendMode of,
    ) => made(
      rowOf([
        cel('x', [
          folder([layer(1, blend: of)], blend: box),
          layer(2),
        ]),
      ], blend: row),
    ).blendMode;
    const normal = LayerBlendMode.normal;
    const multiply = LayerBlendMode.multiply;
    const screen = LayerBlendMode.screen;
    expect(blendOf(normal, normal, multiply), multiply);
    expect(blendOf(normal, LayerBlendMode.passThrough, multiply), multiply);
    expect(blendOf(normal, screen, multiply), screen);
    expect(blendOf(LayerBlendMode.add, screen, multiply), LayerBlendMode.add);

    bool shownOf({bool row = true, bool box = true, bool own = true}) => made(
      rowOf([
        cel('x', [
          folder([layer(1, shown: own)], shown: box),
          layer(2),
        ]),
      ], shown: row),
    ).isVisible;
    expect(shownOf(), isTrue);
    expect(shownOf(row: false), isFalse);
    expect(shownOf(box: false), isFalse);
    expect(shownOf(own: false), isFalse);
  });

  test('its colour goes through each it stands in, one switched off through '
      'none — and two colours are two rows', () {
    const red = LayerColor(main: 0xFFFF0000);
    const blue = LayerColor(main: 0xFF0000FF, sub: 0xFF00FF00);
    final plainTop = layer(9);
    List<LayerColor?> shownBy(CelLayerNode node, {LayerColor? row}) => [
      for (final made in madeOf(
        rowOf([
          cel('x', [node, plainTop]),
        ]).copyWith(layerColor: row),
      ))
        made.layerColor,
    ];

    expect(shownBy(layer(1)), [null]);
    expect(shownBy(layer(1, color: red)), [red]);
    expect(shownBy(folder([layer(1)], color: blue)), [blue]);
    expect(
      shownBy(folder([layer(1, color: red)], color: blue)),
      [red.shownIn(blue)],
    );
    expect(shownBy(layer(1, color: red), row: blue), [red.shownIn(blue)]);
    expect(
      shownBy(
        folder([
          layer(1, color: red),
        ], color: blue.copyWith(isOn: false)),
      ),
      [red],
    );
    expect(
      linesOf([
        rowOf([
          cel('x', [layer(1, color: red), layer(2)]),
          cel('y', [layer(1, color: blue), layer(2)]),
          cel('z', [layer(1, color: red), layer(2)]),
        ]),
      ]).map((line) => line.last),
      unorderedEquals([
        {'x': 1, 'z': 1},
        {'y': 1},
      ]),
    );
  });

  test('🚨what is clipped stands directly on what it is clipped to, no other '
      'cel\'s row between: an older Anicel cuts by the row under it', () {
    final row = rowOf([
      cel('x', [layer(1), layer(2, clips: true), layer(3, clips: true)]),
      cel('y', [layer(1), layer(2, opacity: 0.5), layer(3)]),
      cel('z', [layer(1), layer(2)]),
    ]);

    final rows = madeOf(row);
    final shown = [
      for (final made in rows)
        [
          made.clipsToBelow,
          {
            for (final frame in made.frames)
              layerShownBy(frame.id)!.cel.value: layerShownBy(frame.id)!.number,
          },
        ],
    ];
    final at = shown.indexWhere((line) => line.first == true);
    expect(shown.sublist(at, at + 3), [
      [true, {'x': 3}],
      [true, {'x': 2}],
      [false, {'x': 1}],
    ]);
    expect(shown.where((line) => line.first == true), hasLength(2));
  });

  test('🚨what cannot be told clipped is told whole, never cut away', () {
    List<bool> clipsOf(Layer row) => [
      for (final made in madeOf(row)) made.clipsToBelow,
    ];

    expect(
      clipsOf(
        rowOf([
          cel('x', [
            folder([layer(1)]),
            layer(2, clips: true),
            layer(3),
          ]),
        ]),
      ),
      [false, false],
      reason: 'clipped onto a folder',
    );
    expect(
      clipsOf(
        rowOf([
          cel('x', [
            layer(1),
            folder([layer(2)], clips: true),
            layer(3, clips: true),
          ]),
        ]),
      ),
      [false, false],
      reason: 'a folder that clips, and one clipped over it',
    );
    expect(
      clipsOf(
        rowOf([
          cel('x', [layer(1, clips: true), layer(2, clips: true), layer(3)]),
        ]),
      ),
      [false, false],
      reason: 'nothing under it to clip to',
    );
  });

  test('under a row that clips, every one of them clips as the row does', () {
    final rows = madeOf(
      rowOf([
        cel('x', [layer(1), layer(2, clips: true), layer(3)]),
      ], clips: true),
    );

    expect([for (final row in rows) row.clipsToBelow], [true, true]);
  });

  test('🚨a line\'s row keeps its id whatever other lines come: a picture '
      'is filed anew only where its own cel changed', () {
    final one = cel('x', [layer(1), layer(2)]);
    final before = madeOf(rowOf([one])).single.id;
    final after = madeOf(
      rowOf([
        one,
        cel('y', [
          layer(1),
          layer(2, opacity: 0.5),
          layer(3, blend: LayerBlendMode.multiply),
        ]),
      ]),
    );

    expect([for (final row in after) row.id], contains(before));
  });

  test('a row of the cut that has the id or the name already keeps it', () {
    final holding = rowOf([
      cel('x', [layer(1), layer(2)]),
    ]);
    final made = madeOf(holding).single;
    final own = Layer(id: made.id, name: made.name, frames: const []);

    final again = rowsOfCelLayersIn(cutOf([own, holding])).single.row;

    expect(again.id, isNot(made.id));
    expect(again.name, isNot(made.name));
  });

  group('a row that rides another', () {
    final base = Layer(
      id: const LayerId('base'),
      name: 'B',
      frames: [
        Frame(id: const FrameId('b1'), duration: 1),
        Frame(id: const FrameId('b2'), duration: 1),
      ],
      timeline: const {
        0: TimelineExposure.drawing(FrameId('b1'), length: 2),
        2: TimelineExposure.drawing(FrameId('b2'), length: 2),
      },
    );
    final cels = [
      cel('x', [layer(1), layer(2)]),
      Frame(id: const FrameId('y'), duration: 1),
    ];

    test('synced: its layers ride the same base, by its own links', () {
      final riding = rowOf(cels).copyWith(
        attachedToLayerId: base.id,
        attachedPlacement: AttachedPlacement.above,
        timeline: const {},
        baseFrameLinks: const {
          FrameId('b1'): FrameId('x'),
          FrameId('b2'): FrameId('y'),
        },
      );

      final made = rowsOfCelLayersIn(cutOf([base, riding])).single;

      expect(made.of, riding.id);
      expect(made.row.attachedToLayerId, base.id);
      expect(made.row.attachedPlacement, AttachedPlacement.above);
      expect(made.row.baseFrameLinks, {
        const FrameId('b1'): made.row.frames.single.id,
      });
    });

    test('free: its layers keep its timing, an empty cel where a cel has '
        'none', () {
      final riding = rowOf(cels).copyWith(
        attachedToLayerId: base.id,
        attachedMode: AttachedMode.free,
        timeline: const {
          1: TimelineExposure.drawing(FrameId('x'), length: 3),
          4: TimelineExposure.drawing(FrameId('y'), length: 2),
          6: TimelineExposure.drawing(FrameId('x'), length: 1),
        },
      );

      final row = rowsOfCelLayersIn(cutOf([base, riding])).single.row;

      expect(row.attachedMode, AttachedMode.free);
      expect(row.baseFrameLinks, isEmpty);
      expect(
        {
          for (final MapEntry(key: at, value: block) in row.timeline.entries)
            at: (block.length, layerShownBy(block.frameId!)?.number),
        },
        {1: (3, 1), 4: (2, null), 6: (1, 1)},
      );
      expect(
        {for (final block in row.timeline.values) block.frameId},
        {for (final frame in row.frames) frame.id},
      );
    });
  });

  test('🚨a conte\'s are rows of its track\'s structure, by a key every cut '
      'has alike, and wear its fx', () {
    final conte = rowOf([
      cel('x', [layer(1), layer(2)]),
    ], kind: LayerKind.storyboard).copyWith(transformEnabled: false);

    final row = rowsOfCelLayersIn(cutOf([conte])).single.row;

    expect(row.kind, LayerKind.storyboard);
    expect(row.conteKey, isA<ConteKey>());
    expect(row.transformEnabled, isFalse);
  });

  test('its move is written as the conte\'s is, a half of it unkeyed '
      'too', () {
    final cut = cutOf([
      rowOf([
        cel('x', [layer(1), layer(2)]),
      ], kind: LayerKind.storyboard).copyWith(
        transformTrack: TransformTrack().withPositionHalves((
          x: PropertyTrack(keys: {0: const PropertyKey(40.0)}),
          y: PropertyTrack.empty(),
        )),
      ),
    ]);

    final moves = [
      for (final json
          in cutJsonWithRowsOfCelLayers(cut)['layers']! as List<dynamic>)
        ?(json as Map<String, dynamic>)['transform'],
    ];

    expect(moves, hasLength(2));
    expect(moves.first, moves.last);
  });
}
