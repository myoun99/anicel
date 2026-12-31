import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect;

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/composite_tree_plan.dart';
import 'package:anicel/src/native/engine_letters.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/composite_effect_paint.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../helpers/an_effect_sampled.dart';

/// 🚨HOW FAR AN EFFECT READS A PIXEL FROM IS SAID ONCE, BY THE APP, AND THE
/// ENGINE GOES BY IT (card a-wide-turbulent-displace-is-refused-by-the-
/// engine, 2026-12-29): two that each worked it out were two pixels apart in
/// a wide Turbulent Displace, and its frame was refused; a Compound Blur and
/// a Bevel Alpha read farther than the app said, and a picture laid a part at
/// a time was not the one laid whole.
///
/// So every effect there is is asked at the ends of its lanes, and what each
/// says of itself is held to what the engine makes of it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final side = gpuTileSide;
  const map = LayerId('map');
  late GpuComposite composite;
  late EngineLetters letters;
  late EngineTileLedger ledger;

  setUpAll(() async {
    composite = GpuComposite(appGpuEngine);
    letters = await EngineLetters.open(composite);
    ledger = EngineTileLedger(appGpuEngine);
  });
  tearDownAll(() {
    ledger.pool.free();
    composite.free();
  });

  /// The lanes of [kind] that hold a number: no word, colour or strength.
  List<EffectParameterSpec> numbersOf(EffectKind kind) => [
    for (final spec in kind.specs)
      if (!spec.holds &&
          spec.unit != EffectParameterUnit.color &&
          spec.id != effectOpacitySpec.id)
        spec,
  ];

  /// [kind] by [lanes], its points at [at] and every row it reads the map.
  ResolvedLayerEffect sampled(
    EffectKind kind,
    Map<String, double> lanes, {
    CanvasPoint? at,
  }) => fx(
    kind,
    lanes,
    points: {
      if (at != null)
        for (final spec in kind.specs)
          if (spec.unit == EffectParameterUnit.point) spec.id: at,
    },
    layers: {
      for (final spec in kind.specs)
        if (spec.unit == EffectParameterUnit.layer) spec.id: map,
    },
    frame: 3,
  );

  /// The plan of [picture] under [effect], [told] by a row where it reads
  /// one, asked for what [shows] — handed to [use], where that is told.
  T planned<T>(
    BitmapSurface picture,
    ResolvedLayerEffect effect, {
    required BitmapSurface told,
    required Rect shows,
    required T Function(GpuPlan plan) use,
  }) => ledger.held((hold) {
    final plan = GpuPlan(appGpuEngine);
    CompositeLeaf<EngineRow> row(
      BitmapSurface of, [
      List<ResolvedLayerEffect> effects = const [],
    ]) => CompositeLeaf(
      EngineTiles(lineage: of, surface: of, effects: effects),
    );
    try {
      planCompositeTree(
        plan,
        [
          CompositeReadsRows<EngineRow>(
            node: row(picture, [effect]),
            rows: {
              map: [row(told)],
            },
          ),
        ],
        hold: hold,
        paper: picture.canvasSize.canvasRect,
        shows: shows,
        letters: letters,
      );
      return use(plan);
    } finally {
      plan.free();
    }
  });

  // Every two of its lanes at an end of theirs together, as what a lane says
  // is times what another does.
  test('the engine refuses no effect at the ends of its lanes', () {
    const canvas = CanvasSize(width: 1920, height: 1080);
    final picture = BitmapSurface(
      canvasSize: canvas,
      tileSize: side,
      tiles: {TileCoord(x: 3, y: 2): _blots(side, 3 * side, 2 * side)},
    );
    var asked = 0;
    for (final kind in EffectKind.values) {
      // One of the cel's, not of a chain's.
      if (kind == EffectKind.celNumber) {
        continue;
      }
      final ends = [
        for (final spec in numbersOf(kind))
          for (final end in [spec.minimum, spec.maximum + 0.0]) (spec.id, end),
        for (final spec in kind.specs)
          for (var word = 1; word < spec.choices.length; word += 1)
            (spec.id, word + 0.0),
      ];
      for (final (nth, (id, end)) in ends.indexed) {
        for (final (other, value) in ends.skip(nth)) {
          final lanes = {id: end, if (other != id) other: value};
          try {
            planned(
              picture,
              sampled(kind, lanes),
              told: picture,
              shows: canvas.canvasRect,
              use: (_) {},
            );
          } on GpuRefused catch (refused) {
            fail('${kind.name} by $lanes: ${refused.message}');
          }
          asked += 1;
        }
      }
    }
    expect(asked, greaterThan(5000), reason: '⛔premise');
  });

  group('A pixel is changed by none farther off than its effect says:', () {
    const across = 12;
    final canvas = CanvasSize(width: across * side, height: across * side);
    final paper = canvas.canvasRect;
    final tiles = {
      for (var x = 0; x < across; x += 1)
        for (var y = 0; y < across; y += 1)
          TileCoord(x: x, y: y): _blots(side, x * side, y * side),
    };
    BitmapSurface surface(Map<TileCoord, BitmapTile> tiles) =>
        BitmapSurface(canvasSize: canvas, tileSize: side, tiles: tiles);
    final picture = surface(tiles);
    final gone = TileCoord(x: 5, y: 5);
    final without = surface({...tiles}..remove(gone));
    final goneRect = Rect.fromLTWH(
      gone.x * side + 0.0,
      gone.y * side + 0.0,
      side + 0.0,
      side + 0.0,
    );

    /// The pixels of the tiles [those], one after another.
    Uint32List laid(
      BitmapSurface of,
      ResolvedLayerEffect effect,
      List<(int, int)> those, {
      Rect? shows,
    }) => planned(
      of,
      effect,
      told: picture,
      shows: shows ?? paper,
      use: (plan) {
        final out = composite.run(ledger.pool, plan, those, (
          0,
          0,
          canvas.width,
          canvas.height,
        ));
        try {
          return Uint8List.fromList(out.read()).buffer.asUint32List();
        } finally {
          out.free();
        }
      },
    );

    /// How many pixels of the tiles [those], as [counts] picks them, are not
    /// alike in [one] and in [other].
    int apart(
      Uint32List one,
      Uint32List other,
      List<(int, int)> those,
      bool Function(Offset middle) counts,
    ) {
      var many = 0;
      for (var at = 0; at < one.length; at += 1) {
        if (one[at] != other[at]) {
          final (x, y) = those[at ~/ (side * side)];
          final within = at % (side * side);
          many += counts(
                Offset(
                  x * side + within % side + 0.5,
                  y * side + within ~/ side + 0.5,
                ),
              )
              ? 1
              : 0;
        }
      }
      return many;
    }

    final round = [
      for (var y = 2; y < 9; y += 1)
        for (var x = 2; x < 9; x += 1) (x, y),
    ];

    // Something else drawn far off has a chain run over the way there too:
    // what comes out here is the same, or the narrower run cut it.
    test('it is cut nowhere by how little it runs over', () {
      final alone = surface({gone: tiles[gone]!});
      final withMore = surface({
        gone: tiles[gone]!,
        TileCoord(x: 0, y: 11): tiles[TileCoord(x: 0, y: 11)]!,
      });
      for (final lanes in const [
        {'geometricSoftness1': 12.0, 'choke1': 0.0, 'iterations': 20.0},
        {'geometricSoftness1': 7.0, 'choke1': -2.0, 'iterations': 20.0},
        {
          'geometricSoftness1': 9.0,
          'greyLevelSoftness1': 100.0,
          'iterations': 20.0,
        },
        {
          'geometricSoftness1': 9.0,
          'greyLevelSoftness1': 60.0,
          'geometricSoftness2': 11.0,
          'choke2': -1.0,
          'iterations': 12.0,
        },
        // Drawn in by so much and let go by as much, or by all but a pixel.
        {
          'geometricSoftness1': 5.0,
          'choke1': 3.5,
          'geometricSoftness2': 5.0,
          'choke2': -3.5,
          'iterations': 12.0,
        },
        {
          'geometricSoftness1': 11.0,
          'choke1': 5.0,
          'geometricSoftness2': 9.0,
          'choke2': -4.0,
          'iterations': 8.0,
        },
      ]) {
        final effect = sampled(EffectKind.matteChoker, lanes);
        final made = laid(alone, effect, round);
        expect(
          apart(made, laid(withMore, effect, round), round, (_) => true),
          0,
          reason: '$lanes',
        );
        expect(
          made.any((each) => each != 0),
          isTrue,
          reason: '⛔premise: $lanes leave some of it',
        );
      }
    });

    for (final kind in EffectKind.values) {
      // A little of everything it has, as a lane at rest says nothing of what
      // it is times.
      final strong = {
        for (final spec in numbersOf(kind))
          spec.id: math.min(
            spec.defaultValue == 0 ? 37.0 : spec.defaultValue * 1.7 + 3.3,
            spec.maximum + 0.0,
          ),
      };
      final cases = [
        const <String, double>{},
        strong,
        for (final spec in kind.specs)
          for (var word = 0; word < spec.choices.length; word += 1)
            {...strong, spec.id: word + 0.0},
        for (final spec in numbersOf(kind))
          for (final value in const [-30.0, 8.0, 100.0])
            if (value >= spec.minimum && value <= spec.maximum)
              {...strong, spec.id: value},
      ];
      final effects = [
        if (kind != EffectKind.celNumber)
          for (final lanes in cases)
            sampled(kind, lanes, at: CanvasPoint(x: 700, y: 610)),
      ];
      final plans = [
        for (final effect in effects)
          if (resolveCompositeEffectPlan([effect], paper: paper)
              case final plan
              when plan.draws &&
                  !plan.runsApart &&
                  plan.past(goneRect) != goneRect)
            (effect, plan),
      ];
      if (plans.isEmpty) {
        continue;
      }
      test(kind.name, () {
        for (final (effect, plan) in plans) {
          final said = plan.past(goneRect);
          final changed = apart(
            laid(picture, effect, round),
            laid(without, effect, round),
            round,
            (middle) => !said.contains(middle),
          );
          expect(changed, 0, reason: 'past $said, by ${effect.values}');

          // And a part of it, the first pixel it says it reads the first of a
          // tile, is what it is of the whole.
          final first = 4.0 * side;
          var left = 2 * first;
          for (var again = 0; again < 3; again += 1) {
            final part = Rect.fromLTWH(left, left, 24, 24);
            left = first + left - plan.takes(part).left;
          }
          final part = Rect.fromLTWH(left, left, 24, 24);
          if (left + 24 > canvas.width || left < first) {
            continue;
          }
          final those = [
            for (var y = left ~/ side; y <= (left + 23) ~/ side; y += 1)
              for (var x = left ~/ side; x <= (left + 23) ~/ side; x += 1)
                (x, y),
          ];
          expect(
            apart(
              laid(picture, effect, those),
              laid(picture, effect, those, shows: part),
              those,
              part.contains,
            ),
            0,
            reason: 'of $part, by ${effect.values}',
          );
        }
      });
    }
  });
}

/// A tile whose first pixel is the canvas' ([left], [top]).
BitmapTile _blots(int side, int left, int top) {
  final pixels = Uint8List(side * side * 4);
  for (var y = 0; y < side; y += 1) {
    for (var x = 0; x < side; x += 1) {
      final (across, down) = (left + x, top + y);
      final way = math.sin(across / 11) + math.cos(down / 7) + 1;
      final alpha = (way * 200).clamp(0, 255).round();
      final at = (y * side + x) * 4;
      pixels[at] = (across * 3 & 255) * alpha ~/ 255;
      pixels[at + 1] = (down * 5 & 255) * alpha ~/ 255;
      pixels[at + 2] = ((across + down) & 255) * alpha ~/ 255;
      pixels[at + 3] = alpha;
    }
  }
  return BitmapTile(size: side, pixels: pixels);
}
