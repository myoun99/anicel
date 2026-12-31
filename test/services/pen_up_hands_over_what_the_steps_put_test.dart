import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuChange, debugWaitsHere;

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/bitmap_surface_brush_commit.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/services/selection_clip.dart';

import '../helpers/poll_until.dart';

/// What the overlay shows at each coordinate, as
/// `ActiveStrokeOverlayModel.landedTiles` hands it to pen-up: the tile the
/// engine laid there last and the stroke revision it shows.
typedef Shown = Map<TileCoord, ({BitmapTile tile, int revision})>;

/// 🚨★PEN-UP HANDS OVER WHAT THE STEPS PUT (관제 2026-11-24, card
/// the-start-of-every-stroke-stalls-on-the-galaxy-tab ③-2): a coordinate the
/// overlay shows at the stroke's newest revision there is the very tile the
/// step put, the cel's from here on — not laid again, and no wait for the
/// GPU ([BrushLiveStrokeRasterizer.promoteStrokeTiles]). ㉢ What it hands
/// over is what laying the stroke again gives, byte for byte, every brush of
/// the family: each blend, the eraser, the ceiling, a selection, a blur,
/// dabs laid after the last picture, tiles left as they were.
///
/// 🚨AND WHAT NO STEP SHOWED IS ONE STEP MORE (2026-12-19, card the-ui-
/// isolate-still-waits-for-the-gpu-in-places ②b): a stroke over before its
/// first frame, or the tail the lift lays, is put on its way too and handed
/// over with the rest — no wait at pen-up whatever was shown.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const canvasSize = CanvasSize(width: 384, height: 256);
  const tileSize = 128;
  final wall = canvasSize.pasteboardAt(PasteboardReach.whole);

  BrushDab dab({
    required double x,
    required double y,
    double size = 26,
    int color = 0xB02266AA,
    double opacity = 0.7,
    int sequence = 0,
    bool blurs = false,
  }) => BrushDab(
    center: CanvasPoint(x: x, y: y),
    color: color,
    size: size,
    opacity: opacity,
    flow: 0.8,
    hardness: 0.45,
    tipShape: BrushTipShape.round,
    pressure: 1,
    sequence: sequence,
    blurs: blurs,
  );

  /// A painted base, its left two tiles drawn and the right one bare.
  BitmapSurface paintedBase() => materializeBrushDabSequenceOnBitmapSurface(
    surface: BitmapSurface(canvasSize: canvasSize, tileSize: tileSize),
    sequence: BrushDabSequence([
      for (var i = 0; i < 9; i += 1)
        dab(
          x: 18.5 + i * 22.0,
          y: 40.5 + (i.isEven ? 0 : 14),
          size: 34,
          color: 0xD0994411,
          opacity: 0.9,
          sequence: i,
        ),
    ]),
  ).surface;

  BitmapSurface emptyBase() =>
      BitmapSurface(canvasSize: canvasSize, tileSize: tileSize);

  /// Right across three tiles, and back across its own ink.
  List<BrushDab> loopBack({bool blurs = false}) {
    var sequence = 0;
    return [
      for (var i = 0; i < 16; i += 1)
        dab(x: 24.0 + i * 20.0, y: 52.5, sequence: ++sequence, blurs: blurs),
      for (var i = 0; i < 16; i += 1)
        dab(x: 324.0 - i * 20.0, y: 60.5, sequence: ++sequence, blurs: blurs),
    ];
  }

  /// [dabs] drawn as the canvas draws them: a batch at a time, each batch's
  /// tiles shown as the overlay shows them — what it then holds is [Shown].
  ({BrushLiveStrokeRasterizer stroke, Shown shown}) drawn(
    List<BrushDab> dabs, {
    required BitmapSurface base,
    required BrushBlendMode mode,
    void Function(BrushLiveStrokeRasterizer stroke)? asked,
    int batchSize = 4,
  }) {
    final stroke = BrushLiveStrokeRasterizer(
      pasteboard: wall,
      tileSize: tileSize,
    );
    asked?.call(stroke);
    final shown = <TileCoord, ({BitmapTile tile, int revision})>{};
    for (var start = 0; start < dabs.length; start += batchSize) {
      final end = (start + batchSize).clamp(0, dabs.length);
      final region = stroke.blendFrom(dabs.sublist(0, end), from: start);
      for (final coord in region?.toTileCoords(tileSize: tileSize) ?? const <TileCoord>{}) {
        final tile = stroke.preBlendedOverlayTile(
          tileX: coord.x,
          tileY: coord.y,
          base: base,
          mode: mode,
          erase: mode == BrushBlendMode.erase,
        );
        if (tile != null) {
          shown[coord] = (tile: tile.landed, revision: tile.revision);
        }
      }
    }
    return (stroke: stroke, shown: shown);
  }

  Map<TileCoord, Uint8List> bytesOf(BitmapSurface surface) => {
    for (final MapEntry(:key, :value) in surface.tiles.entries)
      key: value.pixels,
  };

  /// [actual] holds [expected]'s picture: a tile of nothing on one side
  /// alone is the same as none.
  void expectSamePicture(
    BitmapSurface actual,
    BitmapSurface expected,
    String reason,
  ) {
    final a = bytesOf(actual);
    final b = bytesOf(expected);
    for (final coord in {...a.keys, ...b.keys}) {
      final one = a[coord];
      final other = b[coord];
      if (one == null || other == null) {
        expect(
          (one ?? other!).every((byte) => byte == 0),
          isTrue,
          reason: '$reason: $coord holds ink on one side alone',
        );
        continue;
      }
      expect(one, other, reason: '$reason: $coord');
    }
  }

  /// [dabs] drawn and lifted the two ways — handed over what the overlay
  /// showed, and every coordinate laid again as before ③-2 — each on [base].
  ({List<PromotedStrokeTile> handed, Shown shown}) liftedBothWays(
    List<BrushDab> dabs, {
    required BitmapSurface base,
    required BrushBlendMode mode,
    void Function(BrushLiveStrokeRasterizer stroke)? asked,
    List<BrushDab> owed = const [],
    String? reason,
  }) {
    final erase = mode == BrushBlendMode.erase;
    ({List<PromotedStrokeTile> promoted, Shown shown}) lifted({
      required bool handsOver,
    }) {
      final (:stroke, :shown) = drawn(
        dabs,
        base: base,
        mode: mode,
        asked: asked,
      );
      if (owed.isNotEmpty) {
        stroke.blendFrom([...dabs, ...owed], from: dabs.length);
      }
      final promoted = stroke.promoteStrokeTiles(
        base: base,
        mode: mode,
        erase: erase,
        dabs: [...dabs, ...owed],
        shown: handsOver ? shown : const {},
      );
      stroke.clear();
      return (promoted: promoted, shown: shown);
    }

    BitmapSurface landed(List<PromotedStrokeTile> promoted) => base.putTiles([
      for (final one in promoted) (coord: one.coord, tile: one.tile),
    ]);

    final (promoted: handed, :shown) = lifted(handsOver: true);
    final (promoted: laid, shown: _) = lifted(handsOver: false);
    expectSamePicture(
      landed(handed),
      landed(laid),
      '${reason ?? mode.name}: ㉢ handed over == laid again',
    );
    return (handed: handed, shown: shown);
  }

  test('every blend and the eraser, over ink and over nothing: what is '
      'handed over is the tile the overlay showed, and what laying the '
      'stroke again gives', () {
    for (final base in [paintedBase(), emptyBase()]) {
      for (final mode in BrushBlendMode.values) {
        final (:handed, :shown) = liftedBothWays(
          loopBack(),
          base: base,
          mode: mode,
        );
        expect(
          {for (final one in handed) one.coord},
          shown.keys.toSet(),
          reason: '${mode.name}: each coordinate shown is handed over',
        );
        for (final one in handed) {
          expect(
            identical(one.tile, shown[one.coord]!.tile),
            isTrue,
            reason: '${mode.name}: ${one.coord} is the very tile shown',
          );
        }
      }
    }
  });

  // 🗣️F-666: an eraser adds no ink, so where the cel holds no tile it
  // leaves the cel as it was — neither shown nor handed over there, and the
  // engine not asked.
  test('an eraser shows and hands over nothing where the cel holds no '
      'tile', () {
    final bare = TileCoord(x: 2, y: 0);
    final painted = paintedBase();
    expect(painted.tileAt(bare), isNull, reason: '⛔premise: bare on the right');
    final (:handed, :shown) = liftedBothWays(
      loopBack(),
      base: painted,
      mode: BrushBlendMode.erase,
    );
    expect(shown.keys, isNot(contains(bare)));
    expect({for (final one in handed) one.coord}, isNot(contains(bare)));
    expect(handed, isNotEmpty, reason: 'it erases where there is ink');

    final (handed: none, shown: nothingShown) = liftedBothWays(
      loopBack(),
      base: emptyBase(),
      mode: BrushBlendMode.erase,
    );
    expect(nothingShown, isEmpty);
    expect(none, isEmpty);

    // Not laid again either: nothing is asked of the engine at pen-up.
    final empty = emptyBase();
    final (:stroke, shown: _) = drawn(
      loopBack(),
      base: empty,
      mode: BrushBlendMode.erase,
    );
    final waits = debugWaitsHere;
    final promoted = stroke.promoteStrokeTiles(
      base: empty,
      mode: BrushBlendMode.erase,
      erase: true,
      dabs: loopBack(),
    );
    stroke.clear();
    expect(promoted, isEmpty);
    expect(debugWaitsHere, waits, reason: 'the engine is not asked');
  });

  /// The tile [inkedInTheMiddle] inks — off the canvas's corner both ways,
  /// so what it reaches is counted from its own corner.
  final inked = TileCoord(x: 1, y: 1);

  /// A cel whose [inked] tile holds ink in its middle alone, 16 pixels
  /// square from (56, 56) of its own, its box not said.
  BitmapSurface inkedInTheMiddle() {
    final pixels = Uint8List(tileSize * tileSize * 4);
    for (var y = 56; y < 72; y += 1) {
      pixels.fillRange((y * tileSize + 56) * 4, (y * tileSize + 72) * 4, 0xC0);
    }
    return emptyBase().putTiles([
      (coord: inked, tile: BitmapTile(size: tileSize, pixels: pixels)),
    ]);
  }

  /// Small eraser dabs at [xs] × [ys] on the canvas, one after another.
  List<BrushDab> path(List<double> xs, List<double> ys) {
    var sequence = 0;
    return [
      for (final x in xs)
        for (final y in ys) dab(x: x, y: y, size: 10, sequence: ++sequence),
    ];
  }

  // The ink's middle on the canvas, and paths beside it each way, in its
  // tile.
  const middle = 192.5;
  final besideTheInk = {
    'left': path([140, 146, 152], [middle]),
    'right': path([216, 222, 228], [middle]),
    'above': path([middle], [140, 146, 152]),
    'below': path([middle], [228, 234, 240]),
  };

  // 🗣️F-666 ③: where the cel's tile is known to hold its ink in its middle
  // alone, an eraser that reaches none of it leaves the cel as it was. One
  // whose box is not known yet lands as before, its box not asked for —
  // asking would wait for the GPU.
  test('an eraser shows and hands over nothing where it misses the ink a '
      'tile is known to hold', () {
    final known = inkedInTheMiddle();
    final ink = known.tileAt(inked)!.inkBounds;
    expect(
      ink,
      (left: 56, top: 56, rightExclusive: 72, bottomExclusive: 72),
      reason: '⛔premise: ink in the middle, its box known',
    );
    for (final MapEntry(key: side, value: dabs) in besideTheInk.entries) {
      final (:handed, :shown) = liftedBothWays(
        dabs,
        base: known,
        mode: BrushBlendMode.erase,
        reason: side,
      );
      expect(shown, isEmpty, reason: side);
      expect(handed, isEmpty, reason: side);
    }
    // ⚠️Over the ink and off it: what it reached all along meets the ink.
    final (handed: crossing, shown: _) = liftedBothWays(
      path([middle, 204.5, 216.5, 228.5], [middle]),
      base: known,
      mode: BrushBlendMode.erase,
    );
    expect({for (final one in crossing) one.coord}, {inked});

    final unknown = inkedInTheMiddle();
    final (:stroke, shown: shownOver) = drawn(
      besideTheInk['right']!,
      base: unknown,
      mode: BrushBlendMode.erase,
    );
    stroke.clear();
    expect(shownOver.keys, {inked}, reason: 'shown as before');
    expect(
      unknown.tileAt(inked)!.inkBoundsKnown,
      isFalse,
      reason: 'its box is not asked for',
    );
    final (handed: landed, shown: _) = liftedBothWays(
      besideTheInk['right']!,
      base: unknown,
      mode: BrushBlendMode.erase,
    );
    expect({for (final one in landed) one.coord}, {inked});
  });

  test('the ceiling and a selection: handed over as laid again', () {
    final base = paintedBase();
    liftedBothWays(
      loopBack(),
      base: base,
      mode: BrushBlendMode.color,
      asked: (stroke) => stroke.strokeOpacity = 0.4,
      reason: 'the ceiling',
    );
    liftedBothWays(
      loopBack(),
      base: base,
      mode: BrushBlendMode.color,
      asked: (stroke) => stroke.selectionClip = SelectionClip.outline(
        CanvasSelectionRegion.shape(
          CanvasSelectionShape.rect(left: 60, top: 0, right: 300, bottom: 56),
        ),
      ),
      reason: 'a selection',
    );
  });

  // Each its colour and thickness resolved, as pen-up keeps them.
  test('a mixing brush: handed over as its canvas moved again', () {
    final base = paintedBase();
    final (:handed, :shown) = liftedBothWays(
      [
        for (final dab in loopBack())
          dab.copyWith(mixes: true, color: 0x40205080 + dab.sequence),
      ],
      base: base,
      mode: BrushBlendMode.color,
      asked: (stroke) => stroke
        ..rewrites(base)
        ..strokeOpacity = 0.7,
      reason: 'a mixing brush',
    );
    expect(handed, isNotEmpty, reason: '⛔premise: it moved ink');
    for (final one in handed) {
      expect(identical(one.tile, shown[one.coord]!.tile), isTrue);
    }
  });

  test('a blur: handed over as rubbed again', () {
    final base = paintedBase();
    final (:handed, :shown) = liftedBothWays(
      loopBack(blurs: true),
      base: base,
      mode: BrushBlendMode.color,
      asked: (stroke) => stroke.rewrites(base),
      reason: 'a blur',
    );
    expect(handed, isNotEmpty, reason: '⛔premise: the blur moved ink');
    for (final one in handed) {
      expect(identical(one.tile, shown[one.coord]!.tile), isTrue);
    }
  });

  test('dabs laid after the last picture (後補正 · 抜き) are laid again where '
      'they fall, and only there', () {
    final base = paintedBase();
    final dabs = loopBack();
    // The tail the pen's lift lays: on the first tile alone.
    final owed = [
      dab(x: 30.5, y: 90.5, sequence: dabs.length + 1),
      dab(x: 34.5, y: 92.5, sequence: dabs.length + 2),
    ];
    final (:handed, :shown) = liftedBothWays(
      dabs,
      base: base,
      mode: BrushBlendMode.color,
      owed: owed,
      reason: 'owed',
    );
    final first = TileCoord(x: 0, y: 0);
    for (final one in handed) {
      expect(
        identical(one.tile, shown[one.coord]!.tile),
        one.coord != first,
        reason: '${one.coord}: a tile behind what the stroke laid is laid '
            'again, and one at its newest is handed over',
      );
    }
  });

  test('pen-up waits for no GPU where every tile it hands over was shown',
      () {
    final base = paintedBase();
    final (:stroke, :shown) = drawn(
      loopBack(),
      base: base,
      mode: BrushBlendMode.color,
    );
    final waits = debugWaitsHere;
    final promoted = stroke.promoteStrokeTiles(
      base: base,
      mode: BrushBlendMode.color,
      erase: false,
      dabs: loopBack(),
      shown: shown,
    );
    expect(debugWaitsHere, waits, reason: 'no wait for the GPU here');
    expect(promoted, hasLength(shown.length), reason: '⛔premise');
    stroke.clear();
  });

  for (final (name, mode, asIt) in <(String, BrushBlendMode, BrushDab Function(BrushDab))>[
    ('a colour', BrushBlendMode.color, (dab) => dab),
    ('an eraser', BrushBlendMode.erase, (dab) => dab),
    ('a blur', BrushBlendMode.color, (dab) => dab.copyWith(blurs: true)),
    ('a mixing brush', BrushBlendMode.color, (dab) => dab.copyWith(mixes: true)),
  ]) {
    test('🚨pen-up waits for no GPU where no step was shown either — and what '
        'it hands over is told as laying the stroke again says: $name',
        () async {
      final base = paintedBase();
      final dabs = [for (final dab in loopBack()) asIt(dab)];
      final stroke = BrushLiveStrokeRasterizer(
        pasteboard: wall,
        tileSize: tileSize,
      );
      if (dabs.first.rewritesTheCel) {
        stroke.rewrites(base);
      }
      stroke.blendFrom(dabs, from: 0);

      // ⛔Mutation: the last landing compared as it was, or the stroke put
      // away as it was → the UI's thread waits here.
      final waits = debugWaitsHere;
      final promoted = stroke.promoteStrokeTiles(
        base: base,
        mode: mode,
        erase: mode == BrushBlendMode.erase,
        dabs: dabs,
      );
      stroke.clear();
      expect(debugWaitsHere, waits, reason: 'no wait for the GPU here');
      expect(promoted, isNotEmpty, reason: '⛔premise');

      await patiently(
        Future.wait([for (final one in promoted) ?one.tile.inkTold]),
      );
      // Made again by the record kept of it: a landing waited for.
      final ledger = EngineTileLedger.instance;
      final again = ledger.madeBy(promoted.first.tile)!.again([
        for (final one in promoted)
          (
            column: one.coord.x,
            row: one.coord.y,
            under: base.tileAt(one.coord),
          ),
      ]);
      for (final (at, one) in promoted.indexed) {
        final (:change, tile: laid) = again[at];
        final told = ledger.toldInPlaceOf(one.tile);
        expect(
          (told ?? one.tile).pixels,
          (laid ??
                  (change == GpuChange.same ? base.tileAt(one.coord) : null) ??
                  BitmapTile.blank(size: tileSize))
              .pixels,
          reason: '${one.coord}: $change',
        );
        expect(told == null, change == GpuChange.inked, reason: '${one.coord}');
      }
    });
  }

  test('what each tile handed over is is asked of the GPU, and told',
      () async {
    final base = paintedBase();
    final (:stroke, :shown) = drawn(
      loopBack(),
      base: base,
      mode: BrushBlendMode.color,
    );
    final promoted = stroke.promoteStrokeTiles(
      base: base,
      mode: BrushBlendMode.color,
      erase: false,
      dabs: loopBack(),
      shown: shown,
    );
    final told = [for (final one in promoted) one.tile.inkTold];
    expect(told, everyElement(isNotNull), reason: 'each is asked');

    await patiently(Future.wait([for (final each in told) each!]));
    expect(
      [for (final one in promoted) one.tile.inkWithNoWait],
      everyElement(isTrue),
      reason: 'and each is told its ink',
    );
    stroke.clear();
  });
}
