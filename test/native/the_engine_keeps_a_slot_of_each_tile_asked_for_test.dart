import 'dart:async';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/bitmap_surface_brush_commit.dart';
import 'package:anicel/src/ui/canvas/bitmap_tile_image_cache.dart';
import 'package:anicel/src/ui/canvas/tile_picture_budget.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

import '../helpers/census_where_textures_are_ram.dart';
import '../helpers/poll_until.dart';
import '../helpers/tiles_on_the_engine.dart';

/// The app's tiles get their slots on the engine through the ledger
/// (screen-on-the-engine c4): stored inside the call that asks, once a
/// tile object, each slot holding its tile's bytes; kept while a hold has
/// them; let go when a pool is full of what no hold has; read back as
/// their bytes, a batch at a time. Let go with their tile is
/// a_tile_collected_lets_its_engine_slot_go_test.dart's, which waits for
/// the collector; what the pool does with a store is its own
/// test's (the_engine_pool_keeps_the_apps_tiles_test.dart) — here, what
/// the ledger asks of it.
void main() {
  late GpuComposite composite;
  const all = (-1 << 31, -1 << 31, (1 << 31) - 1, (1 << 31) - 1);
  const identity = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0];
  // Cels by the name a painter gives one.
  const a = (1, 1);
  const b = (1, 2);
  const c = (1, 3);

  setUpAll(() => composite = GpuComposite(appGpuEngine));
  tearDownAll(() => composite.free());

  /// An opaque tile of bytes of its own, by [seed].
  BitmapTile tileOf(int seed) => BitmapTile.written(
    size: gpuTileSide,
    write: (pixels) {
      for (var at = 0; at < pixels.length; at++) {
        pixels[at] = at % 4 == 3
            ? 255
            : (at * 2654435761 + seed * 40503) >> 13 & 255;
      }
    },
  );

  /// [count] tiles of bytes of their own ([aTileOfItsOwn]), a slot each: a
  /// page's worth fills it, as a cel's tiles share one till none has room.
  List<BitmapTile> tilesOfTheirOwn(int count) => [
    for (var tile = 0; tile < count; tile++) aTileOfItsOwn(),
  ];

  /// What a row of [slots] lays back copied over nothing: their bytes, as
  /// [tileOf]'s are opaque.
  Uint8List laidBack(EngineTileLedger ledger, List<GpuTile> slots) {
    final plan = GpuPlan(appGpuEngine);
    addTearDown(plan.free);
    final added = plan.row(
      set: plan.set(0, 0, slots.length, 1, slots),
      inverse: identity,
      sampling: GpuSampling.blend,
      columns: slots.length * gpuTileSide,
      rows: gpuTileSide,
      mode: GpuBlend.normal,
    );
    expect(added, isTrue);
    final out = composite.run(ledger.pool, plan, [
      for (var column = 0; column < slots.length; column++) (column, 0),
    ], all);
    addTearDown(out.free);
    return out.read();
  }

  test('a tile asked for is stored once, in a slot holding its bytes — a '
      'tile alike it in one of its own', () {
    final ledger = EngineTileLedger(appGpuEngine);
    final first = tileOf(1);
    final second = tileOf(2);
    final twin = BitmapTile(size: gpuTileSide, pixels: first.pixels);

    ledger.held((hold) {
      final slots = hold.slotsOf(a, [first, second, first, twin]);

      expect(slots[2], slots[0]);
      expect(slots.toSet(), hasLength(3));
      expect(
        laidBack(ledger, slots),
        [...first.pixels, ...second.pixels, ...first.pixels, ...first.pixels],
      );
    });
    expect(ledger.slotCount, 3);
    expect(ledger.held((hold) => hold.slotsOf(a, [second])), [
      ledger.slotOf(second),
    ]);
    expect(ledger.slotCount, 3, reason: 'asked again, stored once');
  });

  // 🗣️uniform-tiles-take-a-pool-slot-each (관제 2026-11-16): a tile of one
  // colour holds its colour's block, and the block is its key — found
  // unread, as `==` finds two such tiles alike.
  BitmapTile ofColour(int word) =>
      BitmapTile.ofOneColour(size: gpuTileSide, word: word);

  test('🚨the tiles of one colour are one slot, holding their bytes — '
      'another colour one of its own', () {
    final ledger = EngineTileLedger(appGpuEngine);
    final white = ofColour(0xFFFFFFFF);
    final again = ofColour(0xFFFFFFFF);
    final clear = ofColour(0x00FFFFFF);
    expect(identical(white, again), isFalse, reason: 'premise: two tiles');

    ledger.held((hold) {
      final slots = hold.slotsOf(a, [white, clear, again]);

      expect(slots[2], slots[0]);
      expect(slots.toSet(), hasLength(2));
      expect(laidBack(ledger, [slots[0]]), white.pixels);
    });
    expect(ledger.slotCount, 2);
    expect(ledger.held((hold) => hold.slotsOf(b, [ofColour(0xFFFFFFFF)])), [
      ledger.slotOf(white),
    ]);
    expect(ledger.slotCount, 2, reason: 'a third of the colour, the same');
  });

  test("🚨a tile of one colour retired lets its colour's slot stay — the "
      'others of it draw on it', () {
    final ledger = EngineTileLedger(appGpuEngine);
    final retired = ofColour(0xFF336699);
    final drawn = ofColour(0xFF336699);
    final [slot, _] = ledger.held(
      (hold) => hold.slotsOf(a, [retired, drawn]),
    );

    ledger.retire(retired);

    expect(ledger.slotOf(drawn), slot);
    expect(ledger.slotCount, 1);
    // A tile of its own retired lets its own go, as ever.
    final own = aTileOfItsOwn();
    ledger.held((hold) => hold.slotsOf(a, [own]));
    ledger.retire(own);
    expect(ledger.slotOf(own), isNull);
    expect(ledger.slotCount, 1);
  });

  test('🚨a full pool lets go no colour a hold has, through whichever tile '
      'of it', () {
    final ledger = EngineTileLedger(
      appGpuEngine,
      byteBudget: 0,
      roomBatch: 1,
    );
    final first = ofColour(0xFF808080);
    ledger.held((hold) => hold.slotsOf(a, [first]));
    final slots = ledger.pool.bytes ~/ gpuTileBytes;
    final rest = tilesOfTheirOwn(slots - 1);
    ledger.held((hold) => hold.slotsOf(a, rest));

    ledger.held((hold) {
      hold.slotsOf(a, [ofColour(0xFF808080)]);
      hold.slotsOf(b, tilesOfTheirOwn(1));
    });

    expect(ledger.slotOf(first), isNotNull, reason: 'a hold had its colour');
    expect(ledger.slotOf(rest[0]), isNull, reason: 'the next oldest went');
    expect(ledger.pool.bytes, slots * gpuTileBytes, reason: 'room, no page');
  });

  test('a stroke on a surface of another grid is refused — the engine\'s '
      'grid is the only one a commit lands on', () {
    expect(
      () => materializeBrushDabSequenceOnBitmapSurface(
        surface: BitmapSurface(
          canvasSize: const CanvasSize(width: 64, height: 64),
          tileSize: 64,
        ),
        sequence: BrushDabSequence([
          BrushDab(
            center: CanvasPoint(x: 32, y: 32),
            color: 0xFF0000FF,
            size: 12,
            opacity: 1,
            flow: 1,
            hardness: 1,
            tipShape: BrushTipShape.round,
            pressure: 1,
            sequence: 0,
          ),
        ]),
      ),
      throwsStateError,
    );
  });

  test('a tile of another side is refused, and nothing the call asks for '
      'is stored', () {
    final ledger = EngineTileLedger(appGpuEngine);
    final kept = tileOf(3);
    final half = gpuTileSide ~/ 2;

    expect(
      () => ledger.held(
        (hold) => hold.slotsOf(a, [kept, BitmapTile.blank(size: half)]),
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('$half²'),
        ),
      ),
    );
    expect(ledger.slotOf(kept), isNull);
    expect(ledger.slotCount, 0);
  });

  test('a full pool lets go what no hold has, and stores what one has past '
      'the budget', () {
    final ledger = EngineTileLedger(appGpuEngine, byteBudget: 0);
    final one = tileOf(4);
    final two = tileOf(5);
    final three = tileOf(6);

    ledger.held((hold) => hold.slotsOf(a, [one]));
    final page = ledger.pool.bytes;
    expect(ledger.slotOf(one), isNotNull, reason: 'a call is never refused');
    expect(page, greaterThan(0));
    final rest = tilesOfTheirOwn(page ~/ gpuTileBytes - 1);
    ledger.held((hold) => hold.slotsOf(a, rest));
    expect(ledger.pool.bytes, page, reason: 'the page has room for them');

    ledger.held((hold) => hold.slotsOf(b, [two]));
    expect(ledger.slotOf(one), isNull, reason: 'no hold has it');
    expect(ledger.pool.bytes, page, reason: "its page is the next cel's");

    ledger.held((hold) {
      final kept = hold.slotsOf(a, [one, ...rest]).first;
      final [past] = hold.slotsOf(b, [three]);

      expect(ledger.slotOf(one), kept, reason: 'this hold has it');
      expect(laidBack(ledger, [kept, past]), [
        ...one.pixels,
        ...three.pixels,
      ]);
    });
    expect(ledger.slotOf(two), isNull);
    expect(ledger.pool.bytes, 2 * page);
    expect(ledger.slotCount, rest.length + 2);
  });

  test('🚨a hold through an answer told later lets go of nothing it has '
      'till the answer is through', () async {
    final ledger = EngineTileLedger(appGpuEngine, byteBudget: 0);
    final one = tileOf(7);
    ledger.held((hold) => hold.slotsOf(a, [one]));
    final rest = tilesOfTheirOwn(ledger.pool.bytes ~/ gpuTileBytes - 1);
    ledger.held((hold) => hold.slotsOf(a, rest));
    final told = Completer<void>();

    final through = ledger.heldTill((hold) async {
      hold.slotsOf(a, [one]);
      await told.future;
    });
    ledger.held((hold) => hold.slotsOf(b, [tileOf(8)]));

    expect(ledger.slotOf(one), isNotNull, reason: 'a hold had it');
    told.complete();
    await through;
    ledger.held((hold) => hold.slotsOf(c, tilesOfTheirOwn(rest.length + 1)));
    expect(ledger.slotOf(one), isNull, reason: 'no hold has it now');
  });

  // 🔬What it is for: the Surface, FNK_02 cut 59 as the onion's ghosts were
  // laid (캔버스 베이스 2026-11-15, card
  // a-picture-lay-holds-the-raster-thread) — a full pool let go every slot
  // no hold had, some 21,000 a time and 15.2 to 22.0 ms of the UI thread.
  // With a batch of one, so the count is the store's own: the page's worth
  // a full pool lets go at the least is pinned where a budget moves, below.
  test('🚨a full pool lets go as many slots as the store is short — the ones '
      'stored longest ago that no hold has, and no more', () {
    final ledger = EngineTileLedger(
      appGpuEngine,
      byteBudget: 0,
      roomBatch: 1,
    );
    final first = tileOf(12);
    ledger.held((hold) => hold.slotsOf(a, [first]));
    final slots = ledger.pool.bytes ~/ gpuTileBytes;
    final rest = tilesOfTheirOwn(slots - 1);
    ledger.held((hold) => hold.slotsOf(a, rest));

    ledger.held((hold) => hold.slotsOf(b, tilesOfTheirOwn(3)));

    expect(ledger.pool.bytes, slots * gpuTileBytes, reason: 'room, no page');
    expect(
      [first, rest[0], rest[1]].map(ledger.slotOf),
      everyElement(isNull),
      reason: 'the three stored longest ago',
    );
    expect(
      rest.skip(2).map(ledger.slotOf),
      everyElement(isNotNull),
      reason: 'no more than the store was short',
    );
    expect(ledger.slotCount, slots);

    // The one stored longest ago is a hold's: the next after it goes.
    ledger.held((hold) {
      hold.slotsOf(a, [rest[2]]);
      hold.slotsOf(c, tilesOfTheirOwn(1));
    });
    expect(ledger.slotOf(rest[2]), isNotNull, reason: 'a hold had it');
    expect(ledger.slotOf(rest[3]), isNull);
    expect(ledger.slotOf(rest[4]), isNotNull);

    // Passed over, it is still the one stored longest ago.
    ledger.held((hold) => hold.slotsOf(c, tilesOfTheirOwn(1)));
    expect(ledger.slotOf(rest[2]), isNull, reason: 'no hold has it now');
    expect(ledger.slotOf(rest[4]), isNotNull);
    expect(ledger.pool.bytes, slots * gpuTileBytes);
    expect(ledger.slotCount, slots);
  });

  test('🚨a pool at the line the OS gives moves here the oldest tiles the '
      'engine alone holds, one read of them, and their slots go', () {
    addTearDown(() => EngineTileLedger.debugBeforeRead = null);
    final ledger = EngineTileLedger(appGpuEngine);
    final first = ledger.debugOnEngine(tileOf(1));
    final page = ledger.pool.bytes;
    ledger.debugKeepToOsBudget(0);
    final source = tileOf(2);
    final theirs = [
      first,
      for (var tile = 1; tile < page ~/ gpuTileBytes; tile++)
        ledger.debugOnEngine(source),
    ];
    final asked = <int>[];
    EngineTileLedger.debugBeforeRead = (tiles) => asked.add(tiles.length);
    final here = tileOf(3);

    ledger.held((hold) {
      final [slot] = hold.slotsOf(b, [here]);

      expect(laidBack(ledger, [slot]), here.pixels);
    });

    expect(ledger.pool.bytes, page, reason: 'no page past the line');
    expect(asked, [EngineTileLedger.readBatch], reason: 'one read, a batch');
    expect(ledger.slotOf(first), isNull, reason: 'the oldest went');
    expect(first.isOnlyOnEngine, isFalse);
    expect(first.pixels, tileOf(1).pixels);
    expect(ledger.slotOf(theirs.last), isNotNull);
    expect(theirs.last.isOnlyOnEngine, isTrue);
    expect(ledger.slotCount, theirs.length - EngineTileLedger.readBatch + 1);

    asked.clear();
    final into = malloc<Uint8>(3 * gpuTileBytes);
    addTearDown(() => malloc.free(into));
    ledger.read(a, [first, theirs.last, here], into);

    expect(into.asTypedList(3 * gpuTileBytes), [
      ...tileOf(1).pixels,
      ...source.pixels,
      ...here.pixels,
    ]);
    expect(asked, [1], reason: 'bytes here are not asked of the engine');
    expect(ledger.slotOf(first), isNull, reason: 'a read stores nothing');

    ledger.held((hold) {
      final [again] = hold.slotsOf(a, [first]);

      expect(laidBack(ledger, [again]), tileOf(1).pixels);
    });
    expect(asked, [1], reason: 'stored again from the bytes here');
  });

  test('🚨what a call holds is stored past the line the OS gives, and the '
      'line stands again after', () {
    addTearDown(() => EngineTileLedger.debugBeforeRead = null);
    final ledger = EngineTileLedger(appGpuEngine);
    final first = ledger.debugOnEngine(tileOf(1));
    final page = ledger.pool.bytes;
    ledger.debugKeepToOsBudget(0);
    final source = tileOf(2);
    final theirs = [
      first,
      for (var tile = 1; tile < page ~/ gpuTileBytes; tile++)
        ledger.debugOnEngine(source),
    ];
    final asked = <int>[];
    EngineTileLedger.debugBeforeRead = (tiles) => asked.add(tiles.length);
    final here = tileOf(3);

    ledger.held((hold) {
      hold.slotsOf(a, theirs);
      final [past] = hold.slotsOf(b, [here]);

      expect(laidBack(ledger, [past]), here.pixels);
    });

    expect(ledger.pool.bytes, 2 * page, reason: 'a page past the line');
    expect(asked, isEmpty, reason: 'what a hold has is not read here');
    expect(theirs.every((tile) => tile.isOnlyOnEngine), isTrue);
    expect(ledger.slotCount, theirs.length + 1);

    final rest = tilesOfTheirOwn(page ~/ gpuTileBytes - 1);
    ledger.held((hold) => hold.slotsOf(c, rest));
    expect(ledger.pool.bytes, 2 * page, reason: 'the page has room for them');
    expect(
      () => ledger.debugOnEngine(tileOf(4)),
      throwsStateError,
      reason: 'the line stands again',
    );
    expect(ledger.pool.bytes, 2 * page);
    expect(ledger.slotOf(here), isNotNull);
    expect(ledger.slotCount, theirs.length + 1 + rest.length);
  });

  test('the tiles read back are their bytes, in order', () {
    final ledger = EngineTileLedger(appGpuEngine);
    final first = ledger.debugOnEngine(tileOf(10));
    final second = ledger.debugOnEngine(tileOf(11));
    final into = malloc<Uint8>(3 * gpuTileBytes);
    addTearDown(() => malloc.free(into));

    ledger.read(a, [second, first, second], into);

    expect(into.asTypedList(3 * gpuTileBytes), [
      ...second.pixels,
      ...first.pixels,
      ...second.pixels,
    ]);
    expect(ledger.slotCount, 2);
  });

  test('🚨a tile whose bytes are here gives them as they are — no slot, '
      'nothing asked of the engine, whatever is read beside it', () {
    addTearDown(() => EngineTileLedger.debugBeforeRead = null);
    final ledger = EngineTileLedger(appGpuEngine);
    final asked = <int>[];
    EngineTileLedger.debugBeforeRead = (tiles) => asked.add(tiles.length);
    final here = [tileOf(20), tileOf(21), tileOf(22)];
    final theirs = [
      for (var seed = 23; seed < 26; seed++) ledger.debugOnEngine(tileOf(seed)),
    ];
    final walk = [here[0], theirs[0], here[1], theirs[1], theirs[2], here[2]];
    final into = malloc<Uint8>(walk.length * gpuTileBytes);
    addTearDown(() => malloc.free(into));

    ledger.read(a, walk, into);

    expect(into.asTypedList(walk.length * gpuTileBytes), [
      for (final tile in walk) ...tile.pixels,
    ]);
    expect(asked, [3], reason: "only the engine's are asked for");
    expect([for (final tile in here) ledger.slotOf(tile)], [null, null, null]);
    expect(ledger.slotCount, 3);

    asked.clear();
    ledger.read(a, here, into);

    expect(into.asTypedList(3 * gpuTileBytes), [
      for (final tile in here) ...tile.pixels,
    ]);
    expect(asked, isEmpty, reason: 'none to ask for: no wait on the GPU');
  });

  test('a grid of tiles is the box they span, a gap where there is none', () {
    final ledger = EngineTileLedger(appGpuEngine);
    final first = tileOf(30);
    final second = tileOf(31);

    ledger.held((hold) {
      final grid = hold.gridOf(a, {
        TileCoord(x: 5, y: -2): first,
        TileCoord(x: 7, y: -1): second,
      });

      expect((grid.x0, grid.y0, grid.columns, grid.rows), (5, -2, 3, 2));
      expect(grid.tiles, [
        ledger.slotOf(first),
        null,
        null,
        null,
        null,
        ledger.slotOf(second),
      ]);
    });
  });

  // Every plan asks every row's tiles whole, and a row that did not
  // change hands over the same map (card every-plan-asks-every-rows-tile-
  // slots-again).
  test('a map of tiles asked again is answered as it was — its slots not '
      'asked again — till a slot is let go', () {
    final ledger = EngineTileLedger(appGpuEngine);
    final last = tileOf(51);
    final tiles = {
      TileCoord(x: 0, y: 0): tileOf(50),
      TileCoord(x: 1, y: 0): last,
    };
    final grid = ledger.held((hold) => hold.gridOf(a, tiles));
    final asked = ledger.debugSlotsAsked;

    final again = ledger.held((hold) => hold.gridOf(a, tiles));

    expect(ledger.debugSlotsAsked, asked);
    expect(again.tiles, grid.tiles);

    // Its last: every slot is asked whether it is out, not the first.
    ledger.retire(last);
    final anew = ledger.held((hold) => hold.gridOf(a, tiles));

    expect(ledger.debugSlotsAsked, greaterThan(asked));
    expect(anew.tiles.last, ledger.slotOf(last), reason: 'its slot now');
    expect(anew.tiles.last, isNotNull);
  });

  // A stroke's tiles are collected as it goes, each letting its slot go
  // (card every-plan-asks-every-rows-tile-slots-again, k1279).
  test('a slot of no tile of the map let go leaves its grid answered as it '
      'was', () {
    final ledger = EngineTileLedger(appGpuEngine);
    final tiles = {TileCoord(x: 0, y: 0): tileOf(54)};
    final other = tileOf(55);
    ledger.held((hold) => hold.slotsOf(b, [other]));
    final grid = ledger.held((hold) => hold.gridOf(a, tiles));
    final asked = ledger.debugSlotsAsked;

    ledger.retire(other);
    final again = ledger.held((hold) => hold.gridOf(a, tiles));

    expect(ledger.slotOf(other), isNull, reason: 'the premise: let go');
    expect(ledger.debugSlotsAsked, asked);
    expect(again.tiles, grid.tiles);
  });

  test('a slot of its page let go leaves the grid answered as it was, and '
      'one of its own let go after it does not', () {
    final ledger = EngineTileLedger(appGpuEngine);
    final (one, other) = (tileOf(56), tileOf(57));
    final tiles = {TileCoord(x: 0, y: 0): one};
    ledger.held((hold) => hold.slotsOf(a, [other]));
    final grid = ledger.held((hold) => hold.gridOf(a, tiles));
    expect(
      ledger.slotOf(other)!.page,
      ledger.slotOf(one)!.page,
      reason: 'the premise: on one page',
    );
    final asked = ledger.debugSlotsAsked;

    ledger.retire(other);
    final again = ledger.held((hold) => hold.gridOf(a, tiles));

    expect(ledger.debugSlotsAsked, asked);
    expect(again.tiles, grid.tiles);

    ledger.retire(one);
    final anew = ledger.held((hold) => hold.gridOf(a, tiles));

    expect(ledger.debugSlotsAsked, greaterThan(asked));
    expect(anew.tiles, [ledger.slotOf(one)]);
    expect(anew.tiles.single, isNotNull);
  });

  test('a grid on several pages is asked anew once a slot of any of them is '
      'let go', () {
    final ledger = EngineTileLedger(appGpuEngine, debugTilesAPage: 2);
    addTearDown(ledger.free);
    final tiles = {
      for (var x = 0; x < 5; x += 1) TileCoord(x: x, y: 0): tileOf(60 + x),
    };
    List<GpuTile?> asked() =>
        ledger.held((hold) => hold.gridOf(a, tiles)).tiles;
    final laid = asked();
    expect(
      {for (final at in laid) at!.page},
      hasLength(3),
      reason: 'the premise: on three pages',
    );

    for (final tile in tiles.values) {
      ledger.retire(tile);
      // Its slot is another's by now.
      ledger.held((hold) => hold.slotsOf(b, [tileOf(70)]));

      expect(asked(), [for (final tile in tiles.values) ledger.slotOf(tile)]);
      expect(ledger.slotOf(tile), isNotNull);
    }
  });

  // 🗣️관제 2026-12-24 (card a-stroke-trails-three-times-tvpaints): 「바뀌지
  // 않은 행의 타일 목록은 엔진이 들고, 걸음은 바뀐 행만 넘긴다」.
  test('a map of tiles is handed to the engine once, and again once a slot '
      'of its is let go', () {
    final ledger = EngineTileLedger(appGpuEngine);
    final tiles = {
      TileCoord(x: 0, y: 0): tileOf(58),
      TileCoord(x: 1, y: 0): tileOf(59),
    };
    final made = GpuTileSet.debugMade;
    GpuTileSet asked() => ledger.held((hold) => hold.setOf(a, tiles));

    final first = asked();

    expect(asked(), same(first));
    expect(GpuTileSet.debugMade, made + 1);

    ledger.retire(tiles.values.last);

    expect(asked(), isNot(same(first)));
    expect(GpuTileSet.debugMade, made + 2);
  });

  test('🚨a grid answered as it was kept holds its tiles — a full pool '
      'lets none of them go', () {
    final ledger = EngineTileLedger(appGpuEngine, byteBudget: 0);
    final one = tileOf(52);
    final tiles = {TileCoord(x: 0, y: 0): one};
    ledger.held((hold) => hold.gridOf(a, tiles));
    final page = ledger.pool.bytes;
    final rest = tilesOfTheirOwn(page ~/ gpuTileBytes - 1);
    ledger.held((hold) => hold.slotsOf(a, rest));
    final asked = ledger.debugSlotsAsked;

    ledger.held((hold) {
      final [kept] = hold.gridOf(a, tiles).tiles;
      expect(ledger.debugSlotsAsked, asked, reason: 'the premise: kept');
      hold.slotsOf(b, [tileOf(53)]);

      expect(ledger.slotOf(one), kept, reason: 'this hold has it');
    });
  });

  // The rows of a frame a stroke is not on, asked at each of its steps
  // (card a-strokes-steps-are-made-off-the-screens-thread).
  group('maps asked for at once', () {
    test('are each answered as alone, in their order, and again as they were '
        'till a slot of any of them is let go', () {
      final ledger = EngineTileLedger(appGpuEngine, debugTilesAPage: 2);
      addTearDown(ledger.free);
      final maps = [
        for (var map = 0; map < 3; map += 1)
          {
            for (var x = 0; x < 2; x += 1)
              TileCoord(x: x, y: 0): tileOf(80 + 2 * map + x),
          },
      ];
      final together = TilesAskedAtOnce([
        for (final (at, tiles) in maps.indexed) (cel: (2, at), tiles: tiles),
      ]);
      List<GpuTileSet> asked() =>
          ledger.held((hold) => hold.setsOf(together));
      List<GpuTileSet> alone() => ledger.held(
        (hold) => [
          for (final (at, tiles) in maps.indexed) hold.setOf((2, at), tiles),
        ],
      );
      final others = [tileOf(90), tileOf(91)];
      ledger.held((hold) => hold.slotsOf(b, others));

      var last = asked();
      expect(last, alone());
      int pageOf(BitmapTile tile) => ledger.slotOf(tile)!.page;
      expect(
        [for (final tiles in maps) ...tiles.values.map(pageOf)],
        isNot(contains(pageOf(others.first))),
        reason: 'the premise: on no page of theirs',
      );
      ledger.retire(others.first);
      expect(asked(), same(last), reason: 'none of theirs went');

      for (final tiles in maps) {
        final slots = ledger.debugSlotsAsked;
        ledger.retire(tiles.values.last);

        final now = asked();

        expect(ledger.debugSlotsAsked, greaterThan(slots));
        expect(now, isNot(same(last)));
        expect(now, alone());
        expect(ledger.slotOf(tiles.values.last), isNotNull);
        last = now;
      }
    });

    test('🚨hold their tiles, answered as they were — a full pool lets none '
        'of them go', () {
      final ledger = EngineTileLedger(appGpuEngine, byteBudget: 0);
      final one = tileOf(91);
      final together = TilesAskedAtOnce([
        (cel: a, tiles: {TileCoord(x: 0, y: 0): one}),
      ]);
      final sets = ledger.held((hold) => hold.setsOf(together));
      final rest = tilesOfTheirOwn(ledger.pool.bytes ~/ gpuTileBytes - 1);
      ledger.held((hold) => hold.slotsOf(a, rest));
      final kept = ledger.slotOf(one);

      ledger.held((hold) {
        expect(hold.setsOf(together), same(sets), reason: 'the premise: kept');
        hold.slotsOf(b, [tileOf(92)]);

        expect(ledger.slotOf(one), kept, reason: 'this hold has it');
      });
    });

    test('are asked of a ledger anew, whatever another answered', () {
      final (one, other) = (
        EngineTileLedger(appGpuEngine),
        EngineTileLedger(appGpuEngine),
      );
      final tile = tileOf(93);
      final together = TilesAskedAtOnce([
        (cel: a, tiles: {TileCoord(x: 0, y: 0): tile}),
      ]);
      one.held((hold) => hold.setsOf(together));
      other.held((hold) => hold.setsOf(together));

      expect(other.slotOf(tile), isNotNull);
    });

    test('are asked inside the call the hold was handed to', () {
      final ledger = EngineTileLedger(appGpuEngine);
      final kept = ledger.held((hold) => hold);
      expect(() => kept.setsOf(TilesAskedAtOnce([])), throwsStateError);
    });
  });

  test('a tile of another grid is refused, not read as far as a place goes',
      () {
    final ledger = EngineTileLedger(appGpuEngine);
    final into = malloc<Uint8>(gpuTileBytes);
    addTearDown(() => malloc.free(into));

    expect(
      () => ledger.read(a, [BitmapTile.blank(size: 2 * gpuTileSide)], into),
      throwsStateError,
    );
  });

  test('each tile read back a batch at a time is handed over in order', () {
    final ledger = EngineTileLedger(appGpuEngine);
    final tiles = [
      for (var seed = 0; seed < EngineTileLedger.readBatch + 2; seed++)
        ledger.debugOnEngine(tileOf(seed)),
    ];
    final handed = <Uint8List>[];

    ledger.readEach(a, tiles, (bytes) => handed.add(Uint8List.fromList(bytes)));

    expect(handed, [for (final tile in tiles) tile.pixels]);
    ledger.readEach(a, const [], (_) => fail('none to hand over'));
  });

  test("a read of many batches asks for one batch's block, once, and gives "
      'it back — a read of fewer tiles, theirs alone', () {
    final ledger = EngineTileLedger(appGpuEngine);
    final tile = ledger.debugOnEngine(tileOf(12));
    final many = _Counted();
    final few = _Counted();

    ledger.readEach(
      a,
      List.filled(2 * EngineTileLedger.readBatch + 1, tile),
      (_) {},
      blocks: many,
    );
    ledger.readEach(a, [tile, tile], (_) {}, blocks: few);

    expect(many.asked, [EngineTileLedger.readBatch * gpuTileBytes]);
    expect(few.asked, [2 * gpuTileBytes]);
    expect([many.givenBack, few.givenBack], [1, 1]);
  });

  test("a copy at rest asks for its batch's block, and gives it back — as "
      'its bytes come, and as the copy is refused', () async {
    final ledger = EngineTileLedger(appGpuEngine);
    final blocks = _Counted();
    final tiles = [
      for (final seed in [1, 2]) ledger.debugOnEngine(tileOf(seed)),
    ];

    expect(await ledger.copyHereABatch(blocks: blocks), isFalse);
    expect(tiles.where((tile) => tile.isOnlyOnEngine), isEmpty);
    final refused = ledger.debugOnEngine(tileOf(3));
    // Let go behind the ledger: the pool refuses a read of a slot not held.
    expect(ledger.pool.release(ledger.slotOf(refused)!), isTrue);
    await expectLater(
      ledger.copyHereABatch(blocks: blocks),
      throwsA(isA<GpuReadFailed>()),
    );

    expect(blocks.asked, [2 * gpuTileBytes, gpuTileBytes]);
    expect(blocks.givenBack, 2);
  });

  test('what the engine finds of each tile is told to that tile — a box '
      'where it has ink, none where it has none', () {
    final ledger = EngineTileLedger(appGpuEngine);
    BitmapTile inkedAt(int x, int y) => BitmapTile(
      size: gpuTileSide,
      pixels: Uint8List(BitmapTile.bytesFor(gpuTileSide))
        ..[(y * gpuTileSide + x) * 4 + 3] = 255,
    );
    final (first, clear, last) = (
      inkedAt(2, 1),
      BitmapTile.blank(size: gpuTileSide),
      inkedAt(9, 7),
    );

    ledger.rememberInk(a, [first, clear, last]);

    expect(first.inkBounds, (
      left: 2,
      top: 1,
      rightExclusive: 3,
      bottomExclusive: 2,
    ));
    expect(last.inkBounds, (
      left: 9,
      top: 7,
      rightExclusive: 10,
      bottomExclusive: 8,
    ));
    expect(first.inkBoundsKnown && last.inkBoundsKnown, isTrue);
    expect(clear.inkBoundsKnown, isTrue);
    expect(clear.hasInk, isFalse);
  });

  test('a tile with ink is told it has some, and a tile asked for twice is '
      'told once and alike', () {
    final ledger = EngineTileLedger(appGpuEngine);
    final tile = tileOf(14);

    ledger.rememberInk(a, [tile, tile]);

    expect(tile.inkBoundsKnown, isTrue);
    expect(tile.hasInk, isTrue);
  });

  // Card the-ui-isolate-still-waits-for-the-gpu-in-places, the ink box: a
  // use that takes up what a look left here asks its tiles' boxes ahead.
  group('what the engine finds of a surface\'s tiles is told them once it '
      'has said', () {
    BitmapTile inkedAt(int x, int y) => BitmapTile(
      size: gpuTileSide,
      pixels: Uint8List(BitmapTile.bytesFor(gpuTileSide))
        ..[(y * gpuTileSide + x) * 4] = 90
        ..[(y * gpuTileSide + x) * 4 + 3] = 255,
    );
    BitmapSurface surfaceOf(List<BitmapTile> tiles) => BitmapSurface(
      canvasSize: CanvasSize(
        width: gpuTileSide * tiles.length,
        height: gpuTileSide,
      ),
      tileSize: gpuTileSide,
      tiles: {
        for (final (at, tile) in tiles.indexed) TileCoord(x: at, y: 0): tile,
      },
    );

    test('🚨each that lies here knows its box, this thread waiting for no '
        'GPU — and one with no slot here is stored for none', () async {
      final ledger = EngineTileLedger(appGpuEngine);
      final (first, last, loose) = (inkedAt(2, 1), inkedAt(9, 7), tileOf(3));
      ledger.held((hold) => hold.slotsOf(a, [first, last]));
      final (slots, scans, waits) = (
        ledger.slotCount,
        ledger.debugInkScans,
        debugWaitsHere,
      );
      expect(slots, 2, reason: '⛔premise: two lie here');
      final surface = surfaceOf([first, loose, last]);

      ledger.tellInkOf(surface);
      expect(first.inkBoundsKnown, isFalse, reason: 'till it is told');
      expect(
        await pollUntil(() => first.inkBoundsKnown && last.inkBoundsKnown),
        isTrue,
      );

      expect(first.inkBounds, (
        left: 2,
        top: 1,
        rightExclusive: 3,
        bottomExclusive: 2,
      ));
      expect(last.inkBounds, (
        left: 9,
        top: 7,
        rightExclusive: 10,
        bottomExclusive: 8,
      ));
      expect(loose.inkBoundsKnown, isFalse, reason: 'none asked of it');
      expect(ledger.slotCount, slots, reason: 'nor stored to be asked');
      expect(ledger.debugInkScans, scans);
      expect(debugWaitsHere - waits, 0, reason: 'nothing waited for');
    });

    test('a tile whose slot went while it was asked is told nothing — what '
        'was said may be of pixels that are gone', () async {
      final ledger = EngineTileLedger(appGpuEngine);
      final (stays, goes) = (inkedAt(2, 1), inkedAt(9, 7));
      ledger.held((hold) => hold.slotsOf(a, [stays, goes]));

      final told = ledger.rememberInkOnceTold([stays, goes]);
      ledger.retire(goes);
      await patiently(told);

      expect(stays.inkBoundsKnown, isTrue);
      expect(goes.inkBoundsKnown, isFalse);
    });

    test('where every one knows its box, nothing is asked: it is done '
        'before the engine could answer', () async {
      final ledger = EngineTileLedger(appGpuEngine);
      final tile = inkedAt(2, 1);
      ledger.held((hold) => hold.slotsOf(a, [tile]));
      expect(tile.inkBounds, isNotNull, reason: '⛔premise: it knows');

      var done = false;
      unawaited(
        ledger.rememberInkOnceTold([tile]).then((_) => done = true),
      );
      // The engine's word is an event of its own: no microtask hears it.
      for (var turn = 0; turn < 8; turn += 1) {
        await null;
      }

      expect(done, isTrue);
    });

    test('where the engine cannot say, none is told and nothing is '
        'thrown', () async {
      final engine = GpuEngine.onFirstAdapter();
      final ledger = EngineTileLedger(engine);
      final tile = inkedAt(2, 1);
      ledger.held((hold) => hold.slotsOf(a, [tile]));
      engine.debugLose();

      await patiently(ledger.rememberInkOnceTold([tile]));

      expect(tile.inkBoundsKnown, isFalse);
    });
  });

  test('a hold is asked inside the call it was handed to', () {
    final ledger = EngineTileLedger(appGpuEngine);
    final kept = ledger.held((hold) => hold);

    expect(() => kept.slotsOf(a, [tileOf(7)]), throwsStateError);
    expect(ledger.slotCount, 0);
  });

  // The-ui-thread-never-enters-the-driver B1-b (11-15): a slot is told at
  // once, the books being the caller's, and its copy — the engine's
  // thread's — says its place unwritten once it has failed
  // (GpuPool.onUnwritten). Let go, its tile is stored again where it is
  // next asked for; kept, a frame would lay a slot nothing was written to.
  test('a slot whose copy the device refused is let go, its tile to be '
      'stored again', () async {
    final engine = GpuEngine.onFirstAdapter();
    addTearDown(engine.close);
    final ledger = EngineTileLedger(engine);
    addTearDown(ledger.pool.free);
    final kept = tileOf(12);
    ledger.held((hold) => hold.slotsOf(a, [kept]));
    await engine.done();
    expect(ledger.slotCount, 1, reason: 'the premise: a slot written');

    engine.debugLose();
    final refused = tileOf(13);
    ledger.held((hold) => hold.slotsOf(a, [refused]));
    expect(ledger.slotCount, 2, reason: 'its slot told at once');
    await expectLater(engine.done(), throwsA(isA<GpuRefused>()));

    expect(ledger.slotOf(refused), isNull);
    expect(ledger.slotOf(kept), isNotNull);
  });

  // 🚨The page's worth a full pool lets go at the least
  // ([EngineTileLedger.roomBatch]), by a ledger made as the app's is: of
  // two pages, the one stored first goes whole for a store one slot short,
  // and the tile stored after it stays.
  test('a budget moved is the one a full pool keeps to, the pages made '
      'staying — 🚨and one slot short, it lets go a page\'s worth of the '
      'slots stored longest ago, and no more', () {
    final ledger = EngineTileLedger(appGpuEngine);
    final one = tileOf(8);
    final two = tileOf(9);

    ledger.held((hold) => hold.slotsOf(a, [one]));
    final slots = ledger.pool.bytes ~/ gpuTileBytes;
    expect(slots, EngineTileLedger.roomBatch, reason: 'the premise: a page');
    final rest = tilesOfTheirOwn(slots - 1);
    ledger.held((hold) => hold.slotsOf(a, rest));
    ledger.held((hold) => hold.slotsOf(b, [two]));
    final made = ledger.pool.bytes;
    expect(
      made,
      2 * slots * gpuTileBytes,
      reason: "no budget: a test's pool keeps to none of the OS's",
    );
    expect(ledger.slotOf(one), isNotNull);

    ledger.byteBudget = 0;
    // One more than the second page has room for.
    final last = tilesOfTheirOwn(slots);
    ledger.held((hold) => hold.slotsOf(c, last));

    expect(ledger.byteBudget, 0);
    expect(ledger.pool.bytes, made, reason: 'room made, not a page');
    expect(
      [one, ...rest].map(ledger.slotOf),
      everyElement(isNull),
      reason: "a page's worth: the page stored first",
    );
    expect(ledger.slotOf(two), isNotNull, reason: 'stored after them');
    expect(last.map(ledger.slotOf), everyElement(isNotNull));
  });

  testWidgets("the app's ledger takes the session's line, before it opens "
      'and after, and the census counts its pages on that line', (
    tester,
  ) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final line = TilePictureBudget.instance.byteBudget;
    expect(EngineTileLedger.appByteBudget, line);

    final app = EngineTileLedger.instance;
    expect(app.byteBudget, line);
    EngineTileLedger.appByteBudget = line + 1;
    expect(app.byteBudget, line + 1);

    app.held((hold) => hold.slotsOf(a, [tileOf(11)]));
    expect(EngineTileLedger.appPoolBytes, app.pool.bytes);
    expect(app.pool.bytes, greaterThan(0));
    final rows = {
      for (final item in collectMemoryCensusWhereTexturesAreRam([
        session,
      ]).items)
        item.id: item.bytes,
    };
    expect(
      rows['tileImages'],
      BitmapTileImageCache.liveImageBytes + app.pool.bytes,
    );
  });
}

/// [malloc], counting what it is asked: each block's bytes, and the blocks
/// given back.
final class _Counted implements Allocator {
  final asked = <int>[];
  int givenBack = 0;

  @override
  Pointer<T> allocate<T extends NativeType>(int byteCount, {int? alignment}) {
    asked.add(byteCount);
    return malloc.allocate(byteCount, alignment: alignment);
  }

  @override
  void free(Pointer pointer) {
    givenBack += 1;
    malloc.free(pointer);
  }
}
