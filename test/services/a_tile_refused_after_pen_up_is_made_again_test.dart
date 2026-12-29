// The first told compiles the compare kernel: tens of seconds on a machine
// this busy.
@Timeout(Duration(minutes: 3))
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused;

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';

import '../helpers/a_mixing_stroke_on_the_engine.dart';
import '../helpers/poll_until.dart';
import '../helpers/the_apps_engine_let_go.dart';

/// 🚨A TILE THE ENGINE REFUSED AFTER PEN-UP IS MADE AGAIN (card
/// a-tile-refused-after-pen-up-is-not-made-again): pen-up hands the cel
/// tiles still on their way, and the engine may tell afterwards that it did
/// not put them — on a device that stands. The stroke that hears of it is
/// over: ↩️the cel kept whatever lay in the slot before, drawn and saved as
/// its own.
///
/// 🔬Refused on purpose on a standing device: a dab so flat that the engine
/// will not lay it ([tooFlat] — «a roundness of … stretches past u32»), told
/// on its own thread after the pile was handed over, and every landing of
/// the stroke after it refused with it (`Stroke::unrefused`).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const canvasSize = CanvasSize(width: 256, height: 128);
  const tileSize = 128;
  final left = TileCoord(x: 0, y: 0);
  final right = TileCoord(x: 1, y: 0);

  BrushDab dab(double x, double y, {int sequence = 0, bool blurs = false}) =>
      BrushDab(
        center: CanvasPoint(x: x, y: y),
        color: 0xB02266AA,
        size: 26,
        opacity: 0.7,
        flow: 0.8,
        hardness: 0.45,
        tipShape: BrushTipShape.round,
        pressure: 1,
        sequence: sequence,
        blurs: blurs,
      );

  /// A dab the engine refuses to lay.
  BrushDab tooFlat({bool blurs = false}) =>
      dab(60, 52.5, sequence: 99, blurs: blurs).copyWith(roundness: 1e-12);

  /// Right across both tiles.
  List<BrushDab> across({bool blurs = false}) => [
    for (var i = 0; i < 20; i += 1)
      dab(24.0 + i * 11.0, 52.5, sequence: i, blurs: blurs),
  ];

  /// Paint under the stroke, its bytes here: a colour and an alpha that
  /// change from pixel to pixel.
  BitmapSurface paint() => aGroundOf(
    canvasSize,
    (x, y) =>
        ((40 + (x * 3 + y) % 200) << 24) | (0x99 << 16) | ((y * 2) << 8) | x,
  );

  /// The stroke of [dabs] over [base] as pen-up hands it over: the dabs
  /// before [shownTo] shown at a step of the pen's, the rest — and, where
  /// [refused], one the engine refuses — laid by pen-up alone. Made again by
  /// [madeOf], the stroke's own dabs where none is given.
  Map<TileCoord, PromotedStrokeTile> handedOver(
    List<BrushDab> dabs,
    BitmapSurface base, {
    required bool refused,
    int shownTo = 0,
    bool blurs = false,
    List<BrushDab>? madeOf,
  }) {
    final stroke = BrushLiveStrokeRasterizer(
      pasteboard: canvasSize.pasteboardAt(PasteboardReach.whole),
      tileSize: tileSize,
    );
    if (blurs) {
      stroke.blurOver(base);
    }
    final shown = <TileCoord, ({BitmapTile tile, int revision})>{};
    if (shownTo > 0) {
      final region = stroke.blendFrom(dabs.sublist(0, shownTo), from: 0);
      for (final coord in region!.toTileCoords(tileSize: tileSize)) {
        final tile = stroke.preBlendedOverlayTile(
          tileX: coord.x,
          tileY: coord.y,
          base: base,
          mode: BrushBlendMode.color,
          erase: false,
        )!;
        shown[coord] = (tile: tile.landed, revision: tile.revision);
      }
    }
    stroke.blendFrom([
      ...dabs,
      if (refused) tooFlat(blurs: blurs),
    ], from: shownTo);
    final promoted = stroke.promoteStrokeTiles(
      base: base,
      mode: BrushBlendMode.color,
      erase: false,
      dabs: madeOf ?? dabs,
      shown: shown,
    );
    stroke.clear();
    return {for (final tile in promoted) tile.coord: tile};
  }

  Map<TileCoord, Uint8List> bytesOf(Map<TileCoord, PromotedStrokeTile> tiles) =>
      {
        for (final MapEntry(:key, :value) in tiles.entries)
          key: Uint8List.fromList(value.tile.pixels),
      };

  /// The refusal made here on purpose, taken: the engine tells it at what
  /// it is next waited for at too — the app's next picture up.
  Future<void> refusalTaken() =>
      patiently(expectLater(appGpuEngine.done(), throwsA(isA<GpuRefused>())));

  /// [tiles] once the engine has told whether it put them.
  Future<void> told(Iterable<PromotedStrokeTile> tiles) async {
    expect(
      [for (final one in tiles) one.tile.isOnlyOnEngine],
      everyElement(isTrue),
      reason: '⛔premise: handed over, each is the engine\'s alone',
    );
    await patiently(
      Future.wait([for (final one in tiles) ?one.tile.inkTold]),
    );
  }

  for (final blurs in [false, true]) {
    final what = blurs ? 'a blur' : 'a stroke';

    test('$what the engine refused whole after pen-up is made again, over '
        'the paint it landed on', () async {
      final base = paint();
      final drawn = bytesOf(
        handedOver(across(blurs: blurs), base, refused: false, blurs: blurs),
      );
      expect(drawn.keys, {left, right}, reason: '⛔premise: over both tiles');

      final refused = handedOver(
        across(blurs: blurs),
        base,
        refused: true,
        blurs: blurs,
      );
      expect(refused.keys, drawn.keys, reason: '⛔premise: handed over alike');
      await told(refused.values);
      await refusalTaken();

      for (final MapEntry(key: coord, value: one) in refused.entries) {
        expect(
          EngineTileLedger.wasNotPut(one.tile),
          isTrue,
          reason: '⛔premise: $coord was told not put',
        );
        expect(
          EngineTileLedger.lostItsLanding(one.tile),
          isFalse,
          reason: '$coord lost nothing: a save writes it whole',
        );
      }
      expect(bytesOf(refused), drawn, reason: 'as the pen showed it');
    });
  }

  test('where the pen showed the first of it, what was put stays as it is, '
      'and what was not is made again', () async {
    // Shown over the left tile alone; the rest of the line is pen-up's.
    final base = paint();
    final drawn = bytesOf(handedOver(across(), base, refused: false));

    final refused = handedOver(across(), base, refused: true, shownTo: 8);
    expect(refused.keys, {left, right}, reason: '⛔premise: both handed over');
    await told(refused.values);
    await refusalTaken();

    expect(
      EngineTileLedger.wasNotPut(refused[right]!.tile),
      isTrue,
      reason: '⛔premise: pen-up\'s own was told not put',
    );
    expect(bytesOf(refused), drawn);
  });

  test('its slot is let go: the next that draws it stores it from its bytes, '
      'and reads the same', () async {
    final ledger = EngineTileLedger.instance;
    final refused = handedOver(across(), paint(), refused: true);
    final tiles = [for (final one in refused.values) one.tile];
    expect(
      tiles.map(ledger.slotOf),
      everyElement(isNotNull),
      reason: '⛔premise: each has a slot on its way',
    );
    await told(refused.values);
    await refusalTaken();

    expect(tiles.map(ledger.slotOf), everyElement(isNull));
    final kept = bytesOf(refused);
    final read = <Uint8List>[];
    ledger.readEach(
      EngineTileLedger.landedCel,
      tiles,
      (bytes) => read.add(Uint8List.fromList(bytes)),
    );
    expect(read, kept.values.toList());
  });

  for (final asked in [false, true]) {
    test('its ink is its own, not what lay in the slot before'
        '${asked ? ' — asked before the engine told, too' : ''}', () async {
      // On nothing, at a height no other stroke here is at: the slot asked
      // holds no ink, or another's.
      final empty = BitmapSurface(canvasSize: canvasSize, tileSize: tileSize);
      final dabs = [
        for (var i = 0; i < 20; i += 1)
          dab(24.0 + i * 11.0, asked ? 80.5 : 96.5, sequence: i),
      ];
      Map<TileCoord, TileInkBounds?> inkOf(
        Map<TileCoord, PromotedStrokeTile> tiles,
      ) => {
        for (final MapEntry(:key, :value) in tiles.entries)
          key: value.tile.inkBounds,
      };
      final drawn = handedOver(dabs, empty, refused: false);
      final boxes = {
        for (final MapEntry(:key, :value) in bytesOf(drawn).entries)
          key: BitmapTile(size: tileSize, pixels: value).inkBounds,
      };

      final refused = handedOver(dabs, empty, refused: true);
      if (asked) {
        // As a transform's box asks it (`rememberInkOf`): no bytes read.
        EngineTileLedger.instance.rememberInk(EngineTileLedger.landedCel, [
          for (final one in refused.values) one.tile,
        ]);
        expect(inkOf(refused), isNot(boxes), reason: '⛔premise: the slot\'s');
      }
      expect(
        await pollUntil(
          () => refused.values.every(
            (one) => EngineTileLedger.wasNotPut(one.tile),
          ),
        ),
        isTrue,
        reason: '⛔premise: told not put',
      );
      await refusalTaken();

      expect(inkOf(refused), boxes);
    });
  }

  test('⛔one refused again, as it would be each time, reads as the paint it '
      'landed on — and a save is told it lost its landing', () async {
    final base = paint();
    final refused = handedOver(
      across(),
      base,
      refused: true,
      madeOf: [...across(), tooFlat()],
    );
    await told(refused.values);
    await refusalTaken();

    for (final MapEntry(key: coord, value: one) in refused.entries) {
      expect(one.tile.pixels, base.tileAt(coord)!.pixels, reason: '$coord');
      expect(EngineTileLedger.lostItsLanding(one.tile), isTrue);
    }
  });

  test('⛔one refused under the pen is the stroke\'s to land again, and '
      'nobody\'s made again: pen-up says why it fails', () async {
    final base = paint();
    final stroke = BrushLiveStrokeRasterizer(
      pasteboard: canvasSize.pasteboardAt(PasteboardReach.whole),
      tileSize: tileSize,
    );
    final dabs = [...across(), tooFlat()];
    PreBlendedOverlayTile shownAt(TileCoord coord) =>
        stroke.preBlendedOverlayTile(
          tileX: coord.x,
          tileY: coord.y,
          base: base,
          mode: BrushBlendMode.color,
          erase: false,
        )!;
    stroke.blendFrom(dabs, from: 0);
    final shown = shownAt(left);
    expect(
      await pollUntil(() => shownAt(left).revision > shown.revision),
      isTrue,
      reason: '⛔premise: the engine told of a step it did not put',
    );

    expect(EngineTileLedger.wasNotPut(shown.landed), isFalse);
    expect(EngineTileLedger.lostItsLanding(shown.landed), isFalse);
    expect(
      () => stroke.promoteStrokeTiles(
        base: base,
        mode: BrushBlendMode.color,
        erase: false,
        dabs: dabs,
      ),
      throwsA(isA<GpuRefused>()),
    );
    stroke.clear();
    await refusalTaken();
  });

  group('the cel that holds one', () {
    const key = BrushFrameKey(
      projectId: ProjectId('p'),
      trackId: TrackId('t'),
      cutId: CutId('c'),
      layerId: LayerId('l'),
      pictureId: PictureId.first(FrameId('f')),
    );

    /// A cel of [tiles] over [base], stored as pen-up's commit stores it.
    BrushFrameStore storeOf(
      BitmapSurface base,
      Map<TileCoord, PromotedStrokeTile> tiles,
    ) => BrushFrameStore()
      ..storeBakedSurface(
        key,
        base.putTiles([
          for (final one in tiles.values) (coord: one.coord, tile: one.tile),
        ]),
      )
      ..markCelEdited(key);

    test('is told to all that draw it: its revision moves, the one before '
        'left for good, and it holds another tile there — to be saved '
        'again', () async {
      final base = paint();
      final drawn = bytesOf(handedOver(across(), base, refused: false));
      final refused = handedOver(across(), base, refused: true);
      final store = storeOf(base, refused);
      final held = store.bakedSurfaceOrNull(key)!;
      final revision = store.sourceRevisionOf(key);
      final pixels = store.celPixelRevision.value;
      final edits = store.bakedSnapshotForSave().dirtyTicks[key]!;
      await told(refused.values);
      await refusalTaken();

      expect(
        await pollUntil(() => store.celPixelRevision.value > pixels),
        isTrue,
        reason: 'what draws the cel is woken',
      );
      expect(store.sourceRevisionOf(key), isNot(revision));
      expect(
        store.revisionsLastLeft,
        contains(revision),
        reason: 'a picture made of it meanwhile is let go of',
      );
      expect(
        store.bakedSnapshotForSave().dirtyTicks[key],
        greaterThan(edits),
        reason: 'a save that read it meanwhile read what lay in its slot',
      );
      final now = store.bakedSurfaceOrNull(key)!;
      for (final coord in refused.keys) {
        expect(
          identical(now.tileAt(coord), held.tileAt(coord)),
          isFalse,
          reason: '$coord: a canvas draws again what is another object',
        );
        expect(now.tileAt(coord)!.pixels, drawn[coord]);
        expect(
          held.tileAt(coord)!.pixels,
          drawn[coord],
          reason: '$coord: and a step that holds the one before is right too',
        );
      }
    });

    test('⛔CONTROL: one whose tiles were put is told nothing of it', () async {
      final base = paint();
      final put = handedOver(across(), base, refused: false);
      final store = storeOf(base, put);
      final held = store.bakedSurfaceOrNull(key);
      final revision = store.sourceRevisionOf(key);
      final pixels = store.celPixelRevision.value;
      await told(put.values);
      await pumpEventQueue();

      expect(store.celPixelRevision.value, pixels);
      expect(store.sourceRevisionOf(key), revision);
      expect(identical(store.bakedSurfaceOrNull(key), held), isTrue);
    });
  });

  // ⚠️Last: a device that is gone is gone for its process.
  test('⛔one whose device went is left for the engine after it: made again '
      'there where it is read, not read as the paint under it', () async {
    final base = paint();
    final drawn = bytesOf(handedOver(across(), base, refused: false));
    final lost = handedOver(across(), base, refused: true);
    // Gone at once, as wgpu says it of a device it gave up for want of
    // memory: before this isolate has heard of what was not put.
    appGpuEngine.debugLose(forMemory: true);
    await told(lost.values);
    for (final one in lost.values) {
      expect(EngineTileLedger.lostItsLanding(one.tile), isFalse);
      expect(one.tile.isOnlyOnEngine, isTrue, reason: 'left as it was');
    }

    theAppsEngineLostAndLetGo();
    expect(bytesOf(lost), drawn);
  });
}
