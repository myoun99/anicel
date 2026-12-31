/// Compact binary encoding for the .anicel container's cel payloads: one
/// entry per baked cel — key, canvas geometry, then raw straight-alpha
/// RGBA tile bytes. Little-endian throughout. (The v1 command-drawing
/// codec lived here until R20-E3 — deleted with the v1 reader; no
/// production v1 file was ever written.)
library;

import 'dart:async' show FutureOr;
import 'dart:convert';
import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart' show malloc;
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'anicel_payload_codec.dart';
import 'payload_stretches.dart';
import '../cel_shells.dart';
import '../../core/collection_equality.dart' show listEquals;
import '../../core/on_a_worker.dart';
import '../../core/read_each_once.dart';
import '../../models/bitmap_surface.dart';
import '../../models/bitmap_tile.dart';
import '../../models/brush_frame_key.dart';
import '../../models/canvas_size.dart';
import '../../models/cel_photo.dart';
import '../../models/cel_text.dart';
import '../../models/dirty_region.dart';
import '../../models/pasteboard_bounds.dart';
import '../../models/tile_coord.dart';
import '../../models/cut_id.dart';
import '../../models/frame_id.dart';
import '../../models/layer_id.dart';
import '../../models/media_reference.dart';
import '../../models/project_id.dart';
import '../../models/track_id.dart';
import '../../native/engine_tile_ledger.dart';
import '../../native/tile_blocks.dart';

/// One cel's BAKED raster — the persistence TRUTH from .anicel format v2 on
/// (R19 bake-only): what you saved is exactly what reopens, byte for
/// byte, with no re-materialization ever.
///
/// R19-Z: this is a PLAIN-BYTES snapshot ((coordX, coordY, rgba) records),
/// not a [BitmapSurface] — native-backed tiles are Finalizable and cannot
/// cross the save/open isolate boundary, so the boundary ships bytes and
/// each side converts with [AnicelCelEntry.fromSurface]/[toSurface].
class AnicelCelEntry {
  const AnicelCelEntry({
    required this.key,
    required this.canvasSize,
    required this.tileSize,
    required this.tiles,
    this.texts = const [],
    this.photos = const [],
    this.laidBounds,
  });

  factory AnicelCelEntry.fromSurface(BrushFrameKey key, BitmapSurface surface) {
    final parts = _partsOf(surface, (tile) => tile.pixels);
    return AnicelCelEntry(
      key: key,
      canvasSize: parts.canvasSize,
      tileSize: parts.tileSize,
      tiles: parts.tiles,
      texts: parts.texts,
      photos: parts.photos,
      laidBounds: parts.laidBounds,
    );
  }

  final BrushFrameKey key;
  final CanvasSize canvasSize;
  final int tileSize;
  final List<AnicelTileRecord> tiles;

  /// The texts the cel's picture carries, bottom → top: each one's id, what
  /// the person set (as JSON — plain data, like the tiles, so it crosses
  /// the isolate boundary) and its plate.
  final List<({int id, String content, List<AnicelTileRecord> plate})> texts;

  /// The photos the picture carries, bottom → top (I-97 — a sheet's ink).
  final List<AnicelPhotoRecord> photos;

  /// Where a file's picture lies on the cel, past the pasteboard where it
  /// is larger than the wall (`BitmapSurface.laidBounds`, F-374-Q8).
  final DirtyRegion? laidBounds;

  BitmapSurface toSurface() => _surfaceOf(
    (
      canvasSize: canvasSize,
      tileSize: tileSize,
      tiles: tiles,
      texts: texts,
      photos: photos,
      laidBounds: laidBounds,
    ),
    (pixels, weight) =>
        BitmapTile(size: tileSize, pixels: pixels, weighedBy: weight),
  );
}

/// One tile as it crosses the save/open isolate boundary: where it sits and
/// its raw straight-alpha RGBA bytes.
typedef AnicelTileRecord = ({int x, int y, Uint8List pixels});

/// One photo as it crosses the save/open isolate boundary: its id and its
/// reference as JSON — plain data, as a text's settings are.
typedef AnicelPhotoRecord = ({int id, String reference});

/// A cel's picture in plain parts — where each tile sits with its pixels as
/// [P], the texts with their plates, the photos, and where a file's picture
/// lies on it: the shape both sides of an isolate boundary make a surface
/// of ([_surfaceOf]).
typedef CelParts<P> = ({
  CanvasSize canvasSize,
  int tileSize,
  List<({int x, int y, P pixels})> tiles,
  List<({int id, String content, List<({int x, int y, P pixels})> plate})>
  texts,
  List<AnicelPhotoRecord> photos,
  DirtyRegion? laidBounds,
});

/// A laid tile's pixels as they cross to the isolate that adopts them: the
/// ADDRESS of the bytes holding them — a native block of their own
/// ([LaidBlock]), or where they lie in a cel's inflated bytes
/// ([LaidSpan]) — or, where every pixel is one word, that word and no
/// bytes ([LaidWord]).
///
/// 🚨WHOEVER LAYS A TILE FOR ANOTHER ISOLATE ASKS WHETHER IT IS ONE COLOUR
/// ([oneWordOf], through [LaidPixels.copyOf], [LaidPixels.inPlace] or
/// [LaidPixels.keeping]): the adoption reads nothing
/// (`BitmapTile.adoptNative`), and a block of one colour adopted is the
/// weight the tile was to be without (`BitmapTile`, card
/// `a-file-keeps-all-clear-tiles-in-its-cels`).
///
/// 🚨AND WHETHER IT SHOWS ANYTHING ([anyInkIn]), carried by the bytes it
/// lays ([LaidBytes.hasInk]) — a word's is its alpha: a look letting go of
/// its cels asked it of every tile it shelled, on the UI thread, outside
/// every frame (card `a-picture-lay-holds-the-raster-thread`, 2026-11-17:
/// some 27,000 tiles and 108–156 ms a sweep of the onion on, the Surface).
/// A block's is the box it fills ([LaidBlock.ink]); a span's, whether there
/// is any ([LaidSpan]).
///
/// One value of three shapes, as the tile it becomes holds its pixels: an
/// address beside a word would let a record carry both, or neither.
sealed class LaidPixels {
  const LaidPixels();

  /// [pixels] — a tile's of [tileSize] — laid: copied into a tile's block
  /// ([TileBlocks]), or — one colour — their word, and no block asked for.
  factory LaidPixels.copyOf(Uint8List pixels, {required int tileSize}) {
    final word = oneWordOf(pixels);
    if (word != null) {
      return LaidWord(word);
    }
    final block = TileBlocks.alloc(pixels.length);
    block.asTypedList(pixels.length).setAll(0, pixels);
    return LaidBlock(block.address, ink: _inkOf(pixels, tileSize));
  }

  /// [pixels] — lying at [address] in a cel's inflated bytes — laid where
  /// they lie ([LaidSpan]), or — one colour — their word.
  factory LaidPixels.inPlace(Uint8List pixels, int address) =>
      switch (oneWordOf(pixels)) {
        final word? => LaidWord(word),
        null => LaidSpan(address, hasInk: anyInkIn(pixels)),
      };

  /// [block], whose bytes [pixels] — a tile's of [tileSize] — are, laid:
  /// itself, or — one colour — their word, and the block given back.
  factory LaidPixels.keeping(
    Pointer<Uint8> block,
    Uint8List pixels, {
    required int tileSize,
  }) {
    final word = oneWordOf(pixels);
    if (word == null) {
      return LaidBlock(block.address, ink: _inkOf(pixels, tileSize));
    }
    TileBlocks.free(block);
    return LaidWord(word);
  }

  static TileInkBounds? _inkOf(Uint8List pixels, int tileSize) =>
      inkBoundsIn(pixels, width: tileSize, height: tileSize);

  /// The tile of [tileSize] they are, made on the isolate that keeps it: no
  /// pixel is copied, but those lying in bytes it does not own
  /// ([LaidSpan]). Weighed with the tiles made with it ([weighedBy]), or
  /// by itself.
  BitmapTile adopted(int tileSize, [TileWeight? weighedBy]);

  /// A tile's block holding them, the caller's to free or to lay
  /// again ([LaidPixels.keeping]) — for whoever writes into a laid tile
  /// before it is adopted. These are not used after — what they knew of
  /// the bytes ([LaidBytes.hasInk]) with them: laid again, asked again.
  Pointer<Uint8> inABlock(int tileSize);

  /// Gives back the block they hold — for pixels nothing will adopt.
  void giveBack();
}

/// A tile's bytes at [address]: what the engine stores a look's shell's
/// tile from, where they lie (`CelShells.shellsOfLaid`).
sealed class LaidBytes extends LaidPixels {
  const LaidBytes(this.address);

  final int address;

  /// Whether its pixels show anything ([anyInkIn]) — asked by whoever laid
  /// them, on their isolate, and adopted with them.
  bool get hasInk;

  Pointer<Uint8> get _bytes => Pointer.fromAddress(address);
}

/// A tile's block ([TileBlocks]) at [address], the adopting tile's to
/// free.
final class LaidBlock extends LaidBytes {
  const LaidBlock(super.address, {required this.ink});

  /// The box its ink fills, null where it shows nothing — found by whoever
  /// laid it ([inkBoundsIn]), on their isolate, and adopted with it.
  ///
  /// 🗣️관제 2026-11-12 (the UI never waits for the GPU; card
  /// the-ui-isolate-still-waits-for-the-gpu-in-places): a block is a cel's
  /// that is stood on or edited, and a transform asks its box the moment it
  /// is — ↩️a scan of the engine's, the UI's thread waiting for it.
  final TileInkBounds? ink;

  @override
  bool get hasInk => ink != null;

  @override
  BitmapTile adopted(int tileSize, [TileWeight? weighedBy]) =>
      BitmapTile.adoptNative(
        size: tileSize,
        pixels: _bytes,
        hasInk: hasInk,
        weighedBy: weighedBy,
      )..rememberInkBounds(ink);

  @override
  Pointer<Uint8> inABlock(int tileSize) => _bytes;

  @override
  void giveBack() => TileBlocks.free(_bytes);
}

/// A tile's bytes where they lie, at [address], in a cel's inflated bytes
/// ([AnicelCelBlob.laidInPlace]) — no block of their own: the engine
/// stores its shell's tile from them there, and a tile adopted of them
/// copies them into one. The inflated bytes are [LaidInPlace]'s to give
/// back, so nothing of them is given here.
///
/// 🗣️관제 (2026-12-04, card
/// conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file): a
/// look's thaw laid every tile into a block of its own, for the engine to
/// copy from and the block to be given back — 🔬a third of each thaw's
/// job on its worker, 19–31 µs a tile beside 39–57 inflating it (the
/// Surface, the 1,500-cut file's conte, 2026-12-04).
///
/// ⛔Its box is not asked ([LaidBlock.ink]): looks thaw tens of cels a
/// second while a film plays, and none asks it of them. 🔬The box beside
/// [anyInkIn] is 4.7 and 9.6 % of the thaw more (260 cels each of a copy of
/// S5_BA and of a larger file, the main PC, 2026-12-19). A use that takes
/// up what a look holds has the engine say it (`CelShells.tellInkOf`).
final class LaidSpan extends LaidBytes {
  const LaidSpan(super.address, {required this.hasInk});

  @override
  final bool hasInk;

  @override
  BitmapTile adopted(int tileSize, [TileWeight? weighedBy]) =>
      BitmapTile.adoptNative(
        size: tileSize,
        pixels: inABlock(tileSize),
        hasInk: hasInk,
        weighedBy: weighedBy,
      );

  /// Its bytes copied into a block of their own.
  @override
  Pointer<Uint8> inABlock(int tileSize) {
    final length = BitmapTile.bytesFor(tileSize);
    final block = TileBlocks.alloc(length);
    block.asTypedList(length).setAll(0, _bytes.asTypedList(length));
    return block;
  }

  @override
  void giveBack() {}
}

/// Every pixel is [word] ([oneWordOf]): nothing was laid, and nothing is
/// there to free.
final class LaidWord extends LaidPixels {
  const LaidWord(this.word);

  final int word;

  @override
  BitmapTile adopted(int tileSize, [TileWeight? weighedBy]) =>
      BitmapTile.ofOneColour(size: tileSize, word: word);

  @override
  Pointer<Uint8> inABlock(int tileSize) {
    final block = TileBlocks.alloc(BitmapTile.bytesFor(tileSize));
    block
        .cast<Uint32>()
        .asTypedList(tileSize * tileSize)
        .fillRange(0, tileSize * tileSize, word);
    return block;
  }

  @override
  void giveBack() {}
}

/// A cel laid on a worker ([layCelEntry]): each tile's `pixels` is the
/// native block holding them, or their one word ([LaidPixels]), which the
/// main isolate adopts ([laidCelSurface]).
typedef AnicelLaidCel = CelParts<LaidPixels>;

/// [surface] in plain parts, each tile's pixels as [pixelsOf] gives them:
/// the copy [AnicelCelEntry.fromSurface] makes, or the tiles' places
/// ([onAWorkerWithCelCopy]) — the way back of [_surfaceOf], one for both.
CelParts<P> _partsOf<P>(
  BitmapSurface surface,
  P Function(BitmapTile tile) pixelsOf,
) {
  List<({int x, int y, P pixels})> records(Map<TileCoord, BitmapTile> tiles) =>
      [
        for (final MapEntry(key: coord, value: tile) in tiles.entries)
          (x: coord.x, y: coord.y, pixels: pixelsOf(tile)),
      ];
  return (
    canvasSize: surface.canvasSize,
    tileSize: surface.tileSize,
    tiles: records(surface.tiles),
    texts: [
      for (final text in surface.texts)
        (
          id: text.id,
          content: jsonEncode(text.content.toJson()),
          plate: records(text.plate),
        ),
    ],
    photos: _photoRecordsOf(surface.photos),
    laidBounds: surface.laidBounds,
  );
}

List<AnicelPhotoRecord> _photoRecordsOf(List<CelPhoto> photos) => [
  for (final photo in photos)
    (id: photo.id, reference: jsonEncode(photo.reference.toJson())),
];

/// [job]'s answer, made on a worker of a copy of the hot cel [surface]: a
/// surface that isolate owns and frees as its own, behind the wall the
/// picture stands behind here — which its parts do not carry.
///
/// A worker has no engine ([EngineTileLedger.instance]), so it asks this
/// isolate for the tiles ([onAWorkerAsking]) — read as [cel]'s, the name
/// its painters give the cel ([BrushFrameKey.cel]). But one of one colour
/// ([BitmapTile.oneColour]) is told by it, and no byte of it is read: a
/// cel poured to its pasteboard's ends is two thousand of them, and was
/// 131 MB copied on this isolate to say a colour or two (card
/// a-cels-one-colour-tiles-are-written-out-whole, 2026-12-26).
///
/// 🚨A BATCH AT A TIME, THROUGH ONE BLOCK [blocks] GIVES, NEVER THE CEL
/// WHOLE: a block of every tile was 132 MiB on this isolate for a cel of
/// 5800² inked whole (저장's review of the flip lane, 11-09), what
/// [EngineTileLedger.readEach] was written not to ask for.
///
/// 🚨THE WORKER IS ANSWERED WITH THE BLOCK'S ADDRESS, and copies the batch
/// out of it THERE: its next ask says it is done with the bytes, so the
/// block is read into again only then, and freed here when its work ends.
/// ↩️Till 2026-11-14 each batch was copied out of the block HERE for the
/// crossing (`TransferableTypedData`) — 117–246 ms of a heavy save's UI
/// isolate on Surface for twenty cels, the reads the same either way
/// (card `a-save-serialises-each-hot-cel-on-the-ui-isolate`, ⓑ). ⛔Not a
/// block a batch, freed by the worker (that lane's first cut): it measured
/// the same, and sent the allocator across isolates for it.
///
/// 🚨AND THIS ISOLATE WAITS FOR NO GPU TO ANSWER
/// ([EngineTileLedger.readOnceTold]): the worker waits, the screen does not.
/// ↩️Till 2026-12-29 each batch was read here with the GPU waited for —
/// behind whatever else it had been handed: 🔬what the Surface's screen
/// still stood most for as a .clip opened, whose layers are parked as they
/// land (card opening-a-clip-stalls-the-ui-at-its-two-ends).
Future<T> onAWorkerWithCelCopy<T>(
  Object cel,
  BitmapSurface surface,
  FutureOr<T> Function(BitmapSurface copy) job, {
  Allocator blocks = malloc,
}) => _onAWorkerAskingTiles(
  cel,
  surface,
  (across) => _onACopyOf(across, surface.pasteboardReach, job),
  blocks,
);

/// A hot cel as it crosses to a worker: its [parts], each tile named by its
/// place among those of one colour, told by it ([colours]), and after them
/// the [tileCount] a worker can ask for.
typedef _CelAcross = ({CelParts<int> parts, List<int> colours, int tileCount});

/// The tiles of one colour of [cel], made on the worker it crossed to.
List<BitmapTile> _tilesToldBy(_CelAcross cel) => [
  for (final word in cel.colours)
    BitmapTile.ofOneColour(size: cel.parts.tileSize, word: word),
];

/// The job [jobOf] makes of the hot cel [surface] as it crosses, on a
/// worker, which is answered as [onAWorkerWithCelCopy] says.
Future<T> _onAWorkerAskingTiles<T>(
  Object cel,
  BitmapSurface surface,
  FutureOr<T> Function(Future<int> Function(int first) ask) Function(
    _CelAcross across,
  )
  jobOf,
  Allocator blocks,
) async {
  // By the tile itself: a tile's == compares, and hashes, every byte.
  final indices = Map<BitmapTile, int>.identity();
  int placeOf(BitmapTile tile) =>
      indices.putIfAbsent(tile, () => indices.length);
  // Those of one colour have the first places.
  final colours = <int>[];
  for (final tiles in [
    surface.tiles.values,
    for (final text in surface.texts) text.plate.values,
  ]) {
    for (final tile in tiles) {
      if (tile.oneColour case final word? when !indices.containsKey(tile)) {
        placeOf(tile);
        colours.add(word);
      }
    }
  }
  final parts = _partsOf(surface, placeOf);
  final tiles = [...indices.keys.skip(colours.length)];
  final bytes = BitmapTile.bytesFor(surface.tileSize);
  // One tile's at the least: C may answer a malloc of 0 with null, which
  // package:ffi throws for.
  final capacity = math.max(1, _batchEnd(0, tiles.length)) * bytes;
  final block = blocks<Uint8>(capacity);
  try {
    return await onAWorkerAsking<int, int, T>(
      (first) async {
        // Not under way as the work ends, and the block with it: the
        // worker waits for each batch.
        await EngineTileLedger.instance.readOnceTold(
          cel,
          tiles.sublist(first, _batchEnd(first, tiles.length)),
          block,
        );
        return block.address;
      },
      jobOf((parts: parts, colours: colours, tileCount: tiles.length)),
    );
  } finally {
    blocks.free(block);
  }
}

/// Where the batch a worker asks for at [first] of [tileCount] ends — read
/// by the isolate that answers and the one that asks alike.
int _batchEnd(int first, int tileCount) =>
    math.min(first + EngineTileLedger.readBatch, tileCount);

/// [job] on a copy of [cel] — a tile at two places one tile there too. Each
/// answer is the address of the block holding the batch asked for, which
/// is copied out of before the next ask.
///
/// ⚠️Made HERE: the closure crosses, and one made beside the answer would
/// carry the surface's tiles, which no isolate message carries
/// (`_reportingInto`).
FutureOr<T> Function(Future<int> Function(int first) ask) _onACopyOf<T>(
  _CelAcross cel,
  PasteboardReach standsBehind,
  FutureOr<T> Function(BitmapSurface copy) job,
) => (ask) async {
  final (:parts, colours: _, :tileCount) = cel;
  final bytes = BitmapTile.bytesFor(parts.tileSize);
  final tiles = _tilesToldBy(cel);
  for (var first = 0; first < tileCount;) {
    final end = _batchEnd(first, tileCount);
    final read = Pointer<Uint8>.fromAddress(
      await ask(first),
    ).asTypedList((end - first) * bytes);
    first = end;
    // 🚨A batch's tiles weighed as one, as a cel's are ([TileWeight]): this
    // worker shares the app's heap, and its scavenges are the app's —
    // the bare VM (`--verbose_gc`, 저장 2026-11-16) logged a worker's
    // as the group's own, 337 for 200 batches of 64 a tile weighed alone,
    // 198 a batch weighed once.
    TileWeight.together((weight) {
      for (var at = 0; at < read.length; at += bytes) {
        tiles.add(
          BitmapTile(
            size: parts.tileSize,
            pixels: Uint8List.sublistView(read, at, at + bytes),
            weighedBy: weight,
          ),
        );
      }
    });
  }
  return job(
    _surfaceOf(parts, (index, _) => tiles[index], standsBehind: standsBehind),
  );
};

/// [parts] made a surface, each tile's pixels made a tile by [tileOf] and
/// weighed with the rest, a cel at once ([TileWeight]): the copy
/// [AnicelCelEntry.toSurface] makes, or the adoption a laid cel's blocks
/// take ([laidCelSurface]) — one assembly for both.
///
/// ⚠️Every tile is made BEFORE what can refuse a damaged record — a text's
/// or a photo's JSON, the surface's own checks: a laid block not adopted
/// yet is one nothing would ever free.
BitmapSurface _surfaceOf<P>(
  CelParts<P> parts,
  BitmapTile Function(P pixels, TileWeight weight) tileOf, {
  PasteboardReach standsBehind = PasteboardReach.whole,
}) {
  final (tiles, plates) = TileWeight.together((weight) {
    Map<TileCoord, BitmapTile> tilesOf(
      List<({int x, int y, P pixels})> records,
    ) => {
      for (final tile in records)
        // 🎯The coordinate has ALWAYS lived beside the pixels here —
        // Finalizable tiles cannot cross the save/open isolate boundary, so
        // the durable shape never had one on the tile. It used to build the
        // TileCoord twice per tile, once as the key and once for a field
        // that no longer exists.
        TileCoord(x: tile.x, y: tile.y): tileOf(tile.pixels, weight),
    };
    return (
      tilesOf(parts.tiles),
      [for (final text in parts.texts) tilesOf(text.plate)],
    );
  });
  return BitmapSurface(
    canvasSize: parts.canvasSize,
    pasteboardReach: standsBehind,
    tileSize: parts.tileSize,
    tiles: tiles,
    texts: [
      for (final (index, text) in parts.texts.indexed)
        CelText(
          id: text.id,
          content: CelTextContent.fromJson(
            jsonDecode(text.content) as Map<String, dynamic>,
          ),
          plate: plates[index],
        ),
    ],
    photos: [for (final photo in parts.photos) _photoOf(photo)],
    laidBounds: parts.laidBounds,
  );
}

/// [record] as the photo it is — the one parse of a photo's JSON, for a
/// picture made of a cel ([_surfaceOf]) and a blob's index of what its
/// photos name ([_CelBlobPress.close]).
CelPhoto _photoOf(AnicelPhotoRecord record) => CelPhoto(
  id: record.id,
  reference: MediaReference.fromJson(
    jsonDecode(record.reference) as Map<String, dynamic>,
  ),
);

/// [entry] laid into tile blocks ([TileBlocks]) — the copies
/// [AnicelCelEntry.toSurface] makes, made on the worker that decoded the
/// cel, so they cost the screen nothing (card
/// `cel-thaw-holds-the-ui-thread`: ~40 ms of a first playback's late frames
/// were these copies on the UI thread).
///
/// A tile of one colour takes no block ([LaidPixels.copyOf]): its word
/// crosses instead, and the main isolate has that much less to adopt. A
/// tile of the drawing whose bytes lie where [inPlace] says — an address in
/// a cel's inflated bytes; null where it cannot say — takes none either: it
/// is laid where it lies ([LaidPixels.inPlace], [AnicelCelBlob.laidInPlace]).
/// ⛔Not a text's plate: a shell leaves one as it is, so it is adopted, and
/// a tile adopted of a span copies it on the isolate that adopts it
/// ([LaidSpan]).
///
/// 🚨A block it could not get frees every block it got — nothing else knows
/// they exist. ⚠️The tile size is asked BEFORE the first block: the main
/// isolate's adoption asks it again, and must never be the first to refuse,
/// for it would refuse with blocks not adopted yet.
AnicelLaidCel layCelEntry(
  AnicelCelEntry entry, {
  int? Function(Uint8List pixels)? inPlace,
}) {
  BitmapTile.checkSize(entry.tileSize);
  final got = <LaidPixels>[];
  // A list that is several tiles' — one colour's ([PayloadStretches.tile]) —
  // is asked its word once.
  final words = Map<Uint8List, LaidWord>.identity();
  LaidPixels laid(Uint8List pixels, int? address) {
    if (words[pixels] case final word?) {
      return word;
    }
    final one = address == null
        ? LaidPixels.copyOf(pixels, tileSize: entry.tileSize)
        : LaidPixels.inPlace(pixels, address);
    if (one is LaidWord) {
      words[pixels] = one;
    }
    got.add(one);
    return one;
  }

  List<({int x, int y, LaidPixels pixels})> lay(
    List<AnicelTileRecord> records, {
    int? Function(Uint8List pixels)? inPlace,
  }) => [
    for (final (:x, :y, :pixels) in records)
      (x: x, y: y, pixels: laid(pixels, inPlace?.call(pixels))),
  ];
  try {
    return (
      canvasSize: entry.canvasSize,
      tileSize: entry.tileSize,
      tiles: lay(entry.tiles, inPlace: inPlace),
      texts: [
        for (final text in entry.texts)
          (id: text.id, content: text.content, plate: lay(text.plate)),
      ],
      photos: entry.photos,
      laidBounds: entry.laidBounds,
    );
  } on Object {
    for (final one in got) {
      one.giveBack();
    }
    rethrow;
  }
}

/// Gives back every block [laid] holds — for a worker whose work failed
/// after laying it, when nothing will adopt it ([layCelEntry]'s rule).
void freeLaidCel(AnicelLaidCel laid) {
  for (final tile in [
    ...laid.tiles,
    for (final text in laid.texts) ...text.plate,
  ]) {
    tile.pixels.giveBack();
  }
}

/// [laid]'s blocks adopted as its tiles — no pixel is copied here, but a
/// span's ([LaidSpan]), and a tile of one colour is made of its word —
/// behind the wall the worker that laid them made the picture
/// [standsBehind]: none, for one laid as its bytes were. Bytes the engine
/// stored ([onEngine], by their address — `CelShells.shellsOfLaid`) are the
/// tile they became there, and adopted by nothing: the engine tells when
/// it has read them.
BitmapSurface laidCelSurface(
  AnicelLaidCel laid, {
  PasteboardReach standsBehind = PasteboardReach.whole,
  Map<int, BitmapTile> onEngine = const {},
}) => _surfaceOf(
  laid,
  (pixels, weight) =>
      (pixels is LaidBytes ? onEngine[pixels.address] : null) ??
      pixels.adopted(laid.tileSize, weight),
  standsBehind: standsBehind,
);

/// A cel laid in place ([AnicelCelBlob.laidInPlace]), on the isolate that
/// adopts it: the bytes it was inflated into given back once no span of
/// them ([LaidSpan]) is waited on — each the engine stored, once its copy
/// has read it ([copied]); the rest, once the cel is adopted ([adopted]).
///
/// 🚨ONE COUNT, WHICHEVER COMES FIRST: the engine tells of its copy in its
/// own time (`GpuPool.store`'s `read`), before the adoption ends or after.
final class LaidInPlace {
  LaidInPlace(AnicelLaidInPlace laid)
    : cel = laid.laid,
      _inflated = laid.inflated,
      _spans = {
        for (final (:pixels, x: _, y: _) in laid.laid.tiles)
          if (pixels case LaidSpan(:final address)) address,
      } {
    debugHolding += 1;
  }

  /// Test seam: how many cels laid in place hold bytes not given back yet.
  @visibleForTesting
  static int debugHolding = 0;

  final AnicelLaidCel cel;
  final List<BlockAt> _inflated;
  final Set<int> _spans;

  /// The spans waited on, and the adoption.
  late int _waiting = _spans.length + 1;

  /// [cel]'s tiles held in bytes ([LaidBytes]), each where it lies, and
  /// this to take the bytes back ([copied]): what a look stores on the
  /// engine as its shell's (`CelShells.shellsOfLaid`) before the rest is
  /// adopted ([laidCelSurface]'s `onEngine`). A text's plate is not among
  /// them: a shell leaves one as it is ([CelShells.shellOf]).
  LaidBlocks get blocks => (
    tileSize: cel.tileSize,
    tiles: [
      for (final (:x, :y, :pixels) in cel.tiles)
        if (pixels case LaidBytes(:final address, :final hasInk))
          (at: TileCoord(x: x, y: y), address: address, hasInk: hasInk),
    ],
    copied: copied,
  );

  /// Told the addresses of [cel]'s bytes the engine's copy has read
  /// (`CelShells.shellsOfLaid`'s `copied`): a span waited on no more, a
  /// block of its own ([LaidBlock]) given back.
  void copied(Iterable<int> addresses) {
    for (final address in addresses) {
      if (_spans.contains(address)) {
        _waitedOn();
      } else {
        TileBlocks.free(Pointer.fromAddress(address));
      }
    }
  }

  /// [cel] adopted — or its adoption thrown —, [onEngine] what the engine
  /// stored of it (`CelShells.shellsOfLaid`'s answer): each span it did not
  /// store waited on no more, adopted as a copy or not at all.
  void adopted(Map<int, BitmapTile> onEngine) {
    for (final span in _spans) {
      if (!onEngine.containsKey(span)) {
        _waitedOn();
      }
    }
    _waitedOn();
  }

  /// 🧪In a debug build the bytes are spoiled as they are given back, as a
  /// payload read is ([readAnicelPayload]): an engine's copy that read
  /// them after reads [spoiledPayloadByte] rather than the picture.
  void _waitedOn() {
    _waiting -= 1;
    if (_waiting > 0) {
      return;
    }
    for (final (:address, :length) in _inflated) {
      final block = Pointer<Uint8>.fromAddress(address);
      assert(spoilPayload(block.asTypedList(length)));
      malloc.free(block);
    }
    debugHolding -= 1;
  }
}

/// v5 (2026-10-18, F-374-Q8 — 유저 「맞춘다 — 참조 그림은 벽 밖까지
/// 통째로」): after the texts comes WHERE A FILE'S PICTURE LIES on the cel
/// (`BitmapSurface.laidBounds`) — a byte that says whether it is there,
/// then its left, top, right and bottom as i32. Its tiles may lie past the
/// pasteboard, and a reader that did not know the rect would refuse them.
/// A cel no file was laid on writes a zero.
///
/// v4 (2026-10-15, a sheet's photos — I-97): the header ends with the
/// PHOTOS the picture carries — a count, then for each its id and its
/// reference (JSON: the pool file, where it stands, its own size) — and the
/// tiles' count follows, where v3's header ended. A cel with none writes a
/// zero. ⚠️In the header, not after the texts: a reader of the stream's head
/// must not have to walk a cel's pixels to reach them.
///
/// v3 (2026-10-06, the text tool — R9-rest): after the tiles comes the
/// TEXTS the cel's picture carries — a count, then for each its id, what
/// the person set (JSON) and its plate's tiles, written as the drawing's
/// are. A cel with none writes a zero.
///
/// v2 (pasteboard): tile coords are SIGNED i32 — pasteboard tiles sit at
/// negative coords.
///
/// ⛔Only v5 is read. Every stream rides in a cel blob, and from format 29
/// on every blob is a v4 one written from a picture by a build that writes
/// v5 (`_anicelCelBlobVersion`) — the readers of v1–v4 went with that
/// floor, as the blob's did.
const int anicelCelBinaryVersion = 5;


/// A cel's stream, a piece at a time in the order it is written: the bytes
/// of what the cel is ([_StreamBytes]), and a tile's pixels ([_StreamPixels])
/// as its parts name them.
///
/// 🚨THE ONE PLACE THE ORDER IS SAID. Who writes a cel has its tiles' pixels
/// at hand ([AnicelCelBlob.ofSurface]) or asks another isolate for them
/// ([onAWorkerWithCelBlob]), and lays them where this says they go.
sealed class _StreamPiece<P> {
  const _StreamPiece();
}

final class _StreamBytes<P> extends _StreamPiece<P> {
  const _StreamBytes(this.bytes);
  final Uint8List bytes;
}

final class _StreamPixels<P> extends _StreamPiece<P> {
  const _StreamPixels(this.pixels);
  final P pixels;
}

Iterable<_StreamPiece<P>> _celStreamOf<P>(
  BrushFrameKey key,
  CelParts<P> parts,
) sync* {
  final writer = _ByteWriter()
    ..celStreamHeader(key, parts.canvasSize, parts.tileSize, parts.photos);
  Iterable<_StreamPiece<P>> tilesOf(
    List<({int x, int y, P pixels})> tiles,
  ) sync* {
    writer.u32(tiles.length);
    for (final tile in tiles) {
      writer
        ..i32(tile.x)
        ..i32(tile.y);
      yield _StreamBytes(writer.takeBytes());
      yield _StreamPixels(tile.pixels);
    }
  }

  yield* tilesOf(parts.tiles);
  writer.u32(parts.texts.length);
  for (final text in parts.texts) {
    writer.celTextHeader(text.id, text.content);
    yield* tilesOf(text.plate);
  }
  writer.celLaid(parts.laidBounds);
  yield _StreamBytes(writer.takeBytes());
}

/// [key]'s blob of the cel [parts] say, being made: its stream pressed as it
/// is written ([PayloadPress]), never held.
///
/// 🚨★★★**PARKING IS WHAT MEMORY PRESSURE DOES, SO IT MUST NOT ASK FOR
/// MEMORY.** The park road used to go surface → [AnicelCelEntry] (a
/// `tile.pixels` copy each) → isolate message (another copy of all of it) →
/// writer buffer (a third) — four times the cel, asked for at the instant
/// the budget says there is no room. ↩️Till 2026-12-26 it still was: a
/// worker's copy of the tiles, the stream they were joined into, the
/// compressor's own copy of that, and room for as much again to press it
/// into — 1.84 GB for a cel of 564 MB (Surface Pro 11, release, 검증/서피스,
/// card `saving-one-big-picture-asks-for-three-to-four-times-its-size`).
/// What it asks for now is a batch of tiles, the compressor's window, and
/// the blob.
///
/// ⛔Never the `pixels` getter: that getter IS a defensive copy a tile.
final class _CelBlobPress<P> {
  _CelBlobPress(
    BrushFrameKey key,
    CelParts<P> parts, {
    required bool isKnownToShow,
  }) : _key = key,
       _parts = parts,
       _showsSomething = isKnownToShow;

  final BrushFrameKey _key;
  final CelParts<P> _parts;

  /// The stream, for the maker to go through in order: what it is to
  /// [press].
  ///
  /// ⚠️Written once asked for, as [press] is opened: this is made by the
  /// isolate that has the cel, and crosses to the one that presses it.
  late final List<_StreamPiece<P>> pieces = [..._celStreamOf(_key, _parts)];

  /// What the head says of [BitmapSurface.showsSomething], for the stream
  /// holds no copy of it: a stream never needed one — its reader decodes
  /// the picture — and the head's is the only one there is. Handed in as far
  /// as it is known ([BitmapSurface.isKnownToShow]), and [seenIn] the tiles
  /// from there.
  ///
  /// ↩️Till 2026-12-29 the isolate that has the cel said it, and waited for
  /// the GPU where no tile had been told its ink — with the bytes about to
  /// be read all the same.
  bool _showsSomething;

  /// [pixels], a tile's as it is pressed.
  void seenIn(Uint8List pixels) =>
      _showsSomething = _showsSomething || anyInkIn(pixels);

  /// [seenIn] the [bytes] at [at], where they lie.
  void seenAt(Pointer<Uint8> at, int bytes) => seenIn(at.asTypedList(bytes));

  late final PayloadPress press = PayloadPress(
    pieces.fold(
      0,
      (length, piece) =>
          length +
          switch (piece) {
            _StreamBytes(:final bytes) => bytes.length,
            _StreamPixels() => BitmapTile.bytesFor(_parts.tileSize),
          },
    ),
  );

  /// The blob in the parts it is made of, in their order, every one of
  /// [pieces] having been pressed: its head — written of what the stream was
  /// written of, so the two cannot say two cels — and its stream.
  List<Uint8List> close() => [
    AnicelCelBlob._headOfABlob(_key, press.codec, (
      canvasSize: _parts.canvasSize,
      tileSize: _parts.tileSize,
      showsSomething: _showsSomething,
      photoPaths: celPhotoPaths([
        for (final photo in _parts.photos) _photoOf(photo),
      ]),
    )),
    ...press.close(),
  ];
}

/// [then] of [key]'s blob of the hot cel [surface], in the parts it is made
/// of ([_CelBlobPress.close]), made on a worker: the tiles asked of this
/// isolate a batch at a time, the screen's turns between
/// ([onAWorkerWithCelCopy]), and each pressed off the block it was read
/// into, copied nowhere.
///
/// 🎯ONE road for every hot cel that leaves for bytes: a save's
/// (`_CelSources.workFor`), a cooling's
/// (`BrushFrameStore._coolLoop`) and an undo snapshot's park
/// (`UndoSurfaceSnapshot._park`) — the cooling and the park were matched on
/// purpose and move together, and the save took the park's shape (F-304).
/// ↩️The cooling and the park serialised the whole cel on the UI isolate in
/// one stretch and compressed it on a worker (card
/// `the-cooling-serialises-each-hot-cel-on-the-ui-isolate`, the CPU census —
/// 관제 2026-11-13).
Future<T> onAWorkerWithCelBlob<T>(
  BrushFrameKey key,
  BitmapSurface surface,
  T Function(List<Uint8List> blob) then, {
  Allocator blocks = malloc,
}) {
  final isKnownToShow = surface.isKnownToShow;
  return _onAWorkerAskingTiles(
    key.cel,
    surface,
    (across) => _pressedAsItComes(
      _CelBlobPress(key, across.parts, isKnownToShow: isKnownToShow),
      across,
      then,
    ),
    blocks,
  );
}

/// ⚠️Made HERE, so the closure crosses with what it names alone
/// (`onAWorkerReporting`'s 🚨).
FutureOr<T> Function(Future<int> Function(int first) ask) _pressedAsItComes<T>(
  _CelBlobPress<int> blob,
  _CelAcross cel,
  T Function(List<Uint8List> blob) then,
) => (ask) async {
  final bytes = BitmapTile.bytesFor(cel.parts.tileSize);
  final told = _tilesToldBy(cel);
  // The batch in the block now: from which tile to which, and where it is.
  var (first, end, batch) = (0, 0, nullptr.cast<Uint8>());
  try {
    for (final piece in blob.pieces) {
      switch (piece) {
        case _StreamBytes(bytes: final written):
          blob.press.add(written);
        case _StreamPixels(pixels: final place) when place < told.length:
          told[place].readPixels((at, _) => blob.press.addAt(at, bytes));
        case _StreamPixels(pixels: final place):
          final index = place - told.length;
          // The next batch, or an earlier one for a tile at two places.
          if (index < first || index >= end) {
            first = index - index % EngineTileLedger.readBatch;
            end = _batchEnd(first, cel.tileCount);
            batch = Pointer.fromAddress(await ask(first));
          }
          final from = (index - first) * bytes;
          blob.press.addAt(batch + from, bytes);
          blob.seenAt(batch + from, bytes);
      }
    }
    return then(blob.close());
  } finally {
    blob.press.letGo();
  }
};

/// What a cel stream says it is, up to its tiles: its version, its key,
/// its canvas and its tile size, and the photos its picture carries — read
/// in ONE place, for the reason [_ByteWriter.celStreamHeader] is written in
/// one.
_CelHead<List<AnicelPhotoRecord>> _celStreamHeaderOf(_ByteReader reader) =>
    reader.celHead(
      anicelCelBinaryVersion,
      anicelCelBinaryVersion,
      'Unsupported cel entry version.',
      (_) => reader.celPhotos(),
    );

/// A cel head as [_ByteReader.celHead] reads it: the version, what the cel
/// is, and what that version says [follows].
typedef _CelHead<T> = ({
  int version,
  BrushFrameKey key,
  CanvasSize canvasSize,
  int tileSize,
  T follows,
});

/// A cel's key of its five ids, [nextId] asked for each in the order
/// `_ByteWriter.celIdentity` writes them — each the read's ONE object for
/// its value ([theOne]): a cel names the rows its document holds. Its
/// head's, and its entry name's (`anicelCelKeyOfEntryName`).
BrushFrameKey anicelCelKeyOf(String Function() nextId) => BrushFrameKey(
  projectId: theOne(ProjectId(nextId())),
  trackId: theOne(TrackId(nextId())),
  cutId: theOne(CutId(nextId())),
  layerId: theOne(LayerId(nextId())),
  pictureId: PictureId.read(nextId()),
);

/// What an open keeps of a cel's head besides its key
/// ([AnicelCelBlob.summary]).
typedef AnicelCelSummary = ({
  CanvasSize canvasSize,
  int tileSize,
  bool showsSomething,
  List<String> photoPaths,
});

/// Throws a [FormatException] where [bytes] are no cel's stream, or end in
/// the middle of one.
AnicelCelEntry decodeCelEntry(Uint8List bytes) {
  try {
    return _celEntryOf(_ByteReader(bytes));
  } on RangeError catch (past) {
    throw FormatException('A cel cut short in its stream: $past');
  }
}

/// [decodeCelEntry] of the stream [stretches] is, read to its end.
AnicelCelEntry _celEntryOfStretches(PayloadStretches stretches) {
  final entry = _celEntryOf(_ByteReader.ofStretches(stretches));
  stretches.end();
  return entry;
}

AnicelCelEntry _celEntryOf(_ByteReader reader) {
  final (:key, :canvasSize, :tileSize, follows: photos, version: _) =
      _celStreamHeaderOf(reader);
  final tileCount = reader.u32();
  final tileByteLength = tileSize * tileSize * BitmapTile.bytesPerPixel;
  List<AnicelTileRecord> tiles(int count) => [
    for (var i = 0; i < count; i += 1)
      (x: reader.i32(), y: reader.i32(), pixels: reader.tile(tileByteLength)),
  ];
  final drawing = tiles(tileCount);
  return AnicelCelEntry(
    key: key,
    canvasSize: canvasSize,
    tileSize: tileSize,
    tiles: drawing,
    texts: [
      for (var i = reader.u32(); i > 0; i -= 1)
        (
          id: reader.i32(),
          content: reader.longString(),
          plate: tiles(reader.u32()),
        ),
    ],
    photos: photos,
    // After the texts, so read after them: arguments are read in order.
    laidBounds: reader.celLaid(),
  );
}

/// v2 (2026-08-29): the payload carries a CODEC byte — [anicelCodecDeflate]
/// or [anicelCodecZstd].
///
/// 🚨**Why a codec at all: the read is on the frame path.** A cel is
/// compressed once per save on a background isolate and DECOMPRESSED on
/// the main isolate, synchronously, the first time it is scrubbed onto
/// (`BrushFrameStore` promotion). So the axis that binds is decompression
/// speed at a good ratio, and that is exactly what zstd is for.
///
/// 🧪Measured end to end on a real 22.8MB project (104 cels), promotion =
/// decompress + parse:
///
///     deflate6 (v1)   22,616,728   0.92ms median   66.1ms worst
///     deflate9        21,829,624   1.07ms          67.3ms
///     zstd9           20,319,920   0.76ms          29.9ms
///     zstd19          16,985,138   0.74ms          34.5ms
///
/// zstd19 is a QUARTER smaller and reads faster than what it replaces.
/// The level is paid only on the save, and only on a background isolate.
///
/// 🪦A PNG-style「sub」filter shipped in the first draft of v2 and was
/// REMOVED before merge, by the same measurements. It helped deflate
/// (−7%) but with zstd it bought 5% for **+1ms on every promotion** —
/// `sub + deflate9` and `zstd9` land within 3KB of each other on the whole
/// project and zstd reads 2.3× faster. An entropy coder that models the
/// data already captures what the filter was hand-rolling. ⛔A planar
/// de-interleave was measured too: **122% worse**.
///
/// v3 (2026-10-15, a sheet's photos — I-97): the header ends with the
/// cel's PHOTO INDEX — the pool files its photos name, each once
/// ([celPhotoPaths]) — after its byte length, so a reader of the head alone
/// knows how much head there is ([AnicelCelBlob.headerLengthOf]).
///
/// 🚨★★★**THE INDEX IS NOT THE PHOTOS.** The stream holds them, and a
/// decode reads them there and nowhere else ([AnicelCelBlob.decoded]). The
/// index is for the readers that read a head and nothing more — the open
/// path's refs (`AnicelCelFileRef.photoPaths`), what the media pool asks of
/// a cel it will not decode (I-97 E: 사용 중 · 제거 · 다시 연결). It is
/// written from the same picture as the stream it wraps, in the same call
/// ([_CelBlobPress.close]), and nothing writes one without the other:
/// a cel whose photos change is a cel written again — a pool file moved is
/// a rewrite of every cel that names it, never a new head over an old
/// stream (저장 세션과 합의, 2026-10-15).
///
/// v4 (2026-10-24, board a-cooled-empty-cel-reads-drawn): after the codec
/// byte comes whether the picture SHOWS anything (`BitmapSurface.
/// showsSomething` — ink in a tile, a text, a photo), a one or a zero, so
/// a cel that is not hot answers its block without being decoded
/// ([showsSomething]). It is asked of the picture the blob is written
/// from, in the same call as the stream, as the photo index is.
/// ↩️A cel that was not hot answered 「그려짐」 by being kept at all, and a
/// cel cleared and then cooled, cut to nothing by a shrinking wall, or
/// saved and opened again was kept with nothing in it.
///
/// ⛔Only v4 is read. A file older than format 29 is refused at the door
/// by its number (`anicelOldestReadFormatVersion`) — the save law, 🗣️유저
/// 2026-10-06 「옛파일 읽는코드는 필요없다고 확신했어」 — and no file from
/// 29 on holds an older blob: every one was written from a picture by a
/// build that writes v4, or spliced from such a blob ([reKeyed]). The
/// v1–v3 readers went with that floor (a v1 blob had no codec byte, v1–v2
/// no photo index).
const int _anicelCelBlobVersion = 4;

/// A cel in its COLD form (R20-A1): a tiny plain header (key + canvas
/// geometry, readable WITHOUT inflating) followed by the cel's stream
/// ([_celStreamOf]), compressed.
///
/// This one byte layout is BOTH the in-RAM cold-cel form (the store's
/// tier-1 compression) and the .anicel v3 archive entry (STORE'd, since the
/// payload is already deflated) — so an untouched cel saves with zero
/// re-encode and a project opens without decoding a single pixel.
class AnicelCelBlob {
  /// The cel [bytes] hold. Throws a [FormatException] where they are no
  /// cel's: torn, or cut short in the head.
  AnicelCelBlob(this.bytes) {
    final reader = _ByteReader(bytes);
    try {
      final head = _headOf(reader);
      key = head.key;
      canvasSize = head.canvasSize;
      tileSize = head.tileSize;
      codec = head.follows.codec;
      showsSomething = head.follows.showsSomething;
      photoPaths = reader.celPhotoIndex();
      _deflatedOffset = reader.offset;
    } on RangeError catch (past) {
      throw FormatException('A cel cut short in its head: $past');
    }
  }

  /// How many bytes the header of the blob that starts with [head] takes,
  /// its photo index and all — what a reader of heads alone (the open
  /// path) must have read before it parses one: a cel with many photos, or
  /// long paths, outgrows a first read of a few kilobytes.
  static int headerLengthOf(Uint8List head) {
    final reader = _ByteReader(head);
    _headOf(reader);
    final index = reader.u32();
    return reader.offset + index;
  }

  /// What an open keeps of this blob's head besides its key — the key its
  /// entry's name says ([anicelEntrySummaryOf]): its canvas and tile size,
  /// whether it shows anything, its photo index. Told in the entry's
  /// directory record, so the open reads no cel (card
  /// a-cold-open-of-the-1500-cut-file-reads-every-cel-twice).
  Uint8List get summary => summaryOf(head);

  /// [head] as a directory record tells it ([summary]).
  static Uint8List summaryOf(AnicelCelSummary head) =>
      (_ByteWriter()
            ..celGeometry(head.canvasSize, head.tileSize)
            ..u8(head.showsSomething ? 1 : 0)
            ..celPhotoIndex(head.photoPaths))
          .takeBytes();

  /// This blob's head besides its key: what a ref keeps of a cel
  /// (`AnicelCelFileRef.head`).
  AnicelCelSummary get head => (
    canvasSize: canvasSize,
    tileSize: tileSize,
    showsSomething: showsSomething,
    photoPaths: photoPaths,
  );

  /// A [summary], read.
  static AnicelCelSummary summaryRead(Uint8List summary) {
    final reader = _ByteReader(summary);
    final (:canvasSize, :tileSize) = reader.celGeometry();
    return (
      canvasSize: canvasSize,
      tileSize: tileSize,
      showsSomething: reader.u8() != 0,
      photoPaths: reader.celPhotoIndex(),
    );
  }

  /// The header up to the photo index — read in ONE place, for a blob and
  /// for [headerLengthOf].
  static _CelHead<({int codec, bool showsSomething})> _headOf(
    _ByteReader reader,
  ) => reader.celHead(
    _anicelCelBlobVersion,
    _anicelCelBlobVersion,
    'Unsupported cel blob version.',
    (_) => (codec: reader.u8(), showsSomething: reader.u8() != 0),
  );

  /// This cel labelled [key]: itself where it is already.
  AnicelCelBlob named(BrushFrameKey key) =>
      this.key == key ? this : AnicelCelBlob.reKeyed(this, key);

  /// Rewrites ONLY the header's key label, splicing the deflate stream
  /// through untouched — a rekeyed cel (cross-layer block move) has
  /// identical pixels, so re-encoding them would be pure waste (R22-C).
  factory AnicelCelBlob.reKeyed(AnicelCelBlob source, BrushFrameKey key) =>
      AnicelCelBlob(
        inOneList([
          // 🚨The SOURCE's codec, never the build's: this SPLICES that
          // payload through, so the header has to describe the payload it is
          // wrapping. And the source's photo index and whether it shows
          // anything, which the stream spliced through still answers to.
          _headOfABlob(key, source.codec, source.head),
          Uint8List.sublistView(source.bytes, source._deflatedOffset),
        ]),
      );

  /// The blob of [surface], [key]'s picture, its tiles read by [bytesOf] —
  /// off the engine a batch at a time through one block
  /// ([EngineTileLedger.readEach]) where none is given — and pressed as they
  /// are read ([_CelBlobPress]).
  factory AnicelCelBlob.ofSurface(
    BrushFrameKey key,
    BitmapSurface surface, {
    TileBytesOf? bytesOf,
  }) {
    final read =
        bytesOf ??
        (tiles, use) =>
            EngineTileLedger.instance.readEach(key.cel, tiles, use);
    final blob = _CelBlobPress(
      key,
      _partsOf(surface, (tile) => tile),
      isKnownToShow: surface.isKnownToShow,
    );
    try {
      final left = blob.pieces.iterator;
      void upToATile() {
        while (left.moveNext()) {
          switch (left.current) {
            case _StreamBytes(:final bytes):
              blob.press.add(bytes);
            case _StreamPixels():
              return;
          }
        }
      }

      upToATile();
      final tiles = [
        for (final piece in blob.pieces)
          if (piece case _StreamPixels(:final pixels)) pixels,
      ];
      // Not asked for none, so a picture of no tiles opens no engine.
      if (tiles.isNotEmpty) {
        read(tiles, (bytes) {
          blob.press.add(bytes);
          blob.seenIn(bytes);
          upToATile();
        });
      }
      return AnicelCelBlob(inOneList(blob.close()));
    } finally {
      blob.press.letGo();
    }
  }

  /// A blob's head, up to its stream, [codec] what that is pressed by. Of
  /// [cel], `photoPaths` is what the picture the stream was written from
  /// names ([celPhotoPaths]), and `showsSomething` what it shows
  /// ([BitmapSurface.showsSomething]).
  ///
  /// ⛔The header is written HERE and only here — a new blob's
  /// ([_CelBlobPress.close]) and a re-keyed one's ([reKeyed]). Two spellings
  /// of this header is a file format that can drift from itself, and the
  /// re-key was the second until the photo index came (I-97).
  static Uint8List _headOfABlob(
    BrushFrameKey key,
    int codec,
    AnicelCelSummary cel,
  ) =>
      (_ByteWriter()
            ..u8(_anicelCelBlobVersion)
            ..celIdentity(key, cel.canvasSize, cel.tileSize)
            ..u8(codec)
            ..u8(cel.showsSomething ? 1 : 0)
            ..celPhotoIndex(cel.photoPaths))
          .takeBytes();

  /// The whole blob — header + deflate stream. Archive entries carry
  /// exactly these bytes (STORE'd).
  final Uint8List bytes;

  late final BrushFrameKey key;
  late final CanvasSize canvasSize;
  late final int tileSize;

  /// Which compressor wrote the payload — [anicelCodecDeflate] or
  /// [anicelCodecZstd]. ⛔Read from the blob, never assumed from the build:
  /// an engine-less run must still open a zstd file it cannot decode with
  /// a clear failure rather than garbage.
  late final int codec;

  /// The pool files this cel's photos name — the index its head carries for
  /// a reader that reads nothing else. ⛔Not the photos themselves, which
  /// [decoded] reads off the stream.
  late final List<String> photoPaths;

  /// Whether the picture this blob holds shows anything (v4) — what its
  /// head keeps for a reader that will not decode it: the block of a cel
  /// that is not hot (`AnicelCelFileRef.showsSomething`).
  late final bool showsSomething;

  late final int _deflatedOffset;

  int get byteLength => bytes.length;

  /// What [read] makes of the cel this blob holds.
  ///
  /// 🚨★★★**THE ENTRY LIVES ONLY WHILE [read] RUNS.** Its tiles' pixels are
  /// views of the decompressed bytes, freed when it returns
  /// ([readAnicelPayload]), so [read] lays them somewhere of its own — a
  /// surface ([toSurface]), the tile blocks ([layCelEntry]) — and never
  /// answers the entry, or anything holding a view of it.
  R decoded<R>(R Function(AnicelCelEntry entry) read) {
    final payload = Uint8List.sublistView(bytes, _deflatedOffset);
    final stretches = PayloadStretches.of(codec, payload);
    if (stretches == null) {
      return readAnicelPayload(
        codec,
        payload,
        (inflated) => read(decodeCelEntry(inflated)),
      );
    }
    try {
      return read(_celEntryOfStretches(stretches));
    } finally {
      stretches.letGo();
    }
  }

  /// Whether [other]'s stream is this one's, byte for byte: the one is the
  /// other re-named ([reKeyed]), and their picture one with nothing
  /// decoded. Two pressed each on its own are not, whatever they hold — a
  /// stream names its cel.
  bool isPressedAs(AnicelCelBlob other) => listEquals(
    Uint8List.sublistView(bytes, _deflatedOffset),
    Uint8List.sublistView(other.bytes, other._deflatedOffset),
  );

  /// Whether [other] holds the very picture this one does, whatever cel each
  /// is kept as: the same tiles, pixel for pixel, on the same canvas.
  ///
  /// ⛔Not the two blobs' bytes: a stream names its cel, so a copy's differs
  /// from the original's in every compressed byte. A cel with a text or a
  /// photo on it is told apart from any other — this is asked to know two
  /// cels are ONE, and those it cannot say it of.
  bool holdsThePictureOf(AnicelCelBlob other) =>
      canvasSize == other.canvasSize &&
      tileSize == other.tileSize &&
      showsSomething == other.showsSomething &&
      photoPaths.isEmpty &&
      other.photoPaths.isEmpty &&
      decoded((mine) => other.decoded((theirs) => _sameTiles(mine, theirs)));

  static bool _sameTiles(AnicelCelEntry a, AnicelCelEntry b) {
    if (a.texts.isNotEmpty ||
        b.texts.isNotEmpty ||
        a.tiles.length != b.tiles.length) {
      return false;
    }
    final theirs = {for (final tile in b.tiles) (tile.x, tile.y): tile.pixels};
    return a.tiles.every(
      (tile) => switch (theirs[(tile.x, tile.y)]) {
        final pixels? => listEquals(tile.pixels, pixels),
        null => false,
      },
    );
  }

  /// The cel this blob holds, as a surface of its own.
  BitmapSurface toSurface() => decoded((entry) => entry.toSurface());

  /// The cel this blob holds, inflated into bytes of its own and laid as
  /// [cut] leaves it — each tile of its drawing that [cut] keeps as it
  /// came laid where it lies there ([LaidSpan]), none copied into a block;
  /// one [cut] made anew is copied, as [layCelEntry] lays any. The bytes
  /// cross by their address, for the isolate that adopts the cel to give
  /// back once nothing waits on them ([LaidInPlace]).
  ///
  /// 🚨A TILE IS LAID IN PLACE ONLY WHERE IT IS ONE OF THE VIEWS THE DECODE
  /// MADE OF THESE BYTES — the very list ([_ByteReader.bytes]), at its own
  /// offset there. A tile [cut] copied has an offset of its own list.
  ///
  /// ⚠️Given back here where the lay throws: nothing else knows them yet.
  AnicelLaidInPlace laidInPlace(
    AnicelCelEntry Function(AnicelCelEntry entry) cut,
  ) {
    final payload = Uint8List.sublistView(bytes, _deflatedOffset);
    final stretches = PayloadStretches.of(codec, payload);
    if (stretches != null) {
      try {
        final laid = layCelEntry(
          cut(_celEntryOfStretches(stretches)),
          inPlace: stretches.addressOf,
        );
        return (laid: laid, inflated: stretches.takeBlocks());
      } finally {
        stretches.letGo();
      }
    }
    final (:block, :length) = takeAnicelPayload(codec, payload);
    try {
      final entry = decodeCelEntry(block.asTypedList(length));
      final views = Set<Uint8List>.identity()
        ..addAll([for (final tile in entry.tiles) tile.pixels]);
      return (
        laid: layCelEntry(
          cut(entry),
          inPlace: (pixels) => views.contains(pixels)
              ? block.address + pixels.offsetInBytes
              : null,
        ),
        inflated: [(address: block.address, length: length)],
      );
    } on Object {
      malloc.free(block);
      rethrow;
    }
  }
}

/// A cel laid in place on a worker ([AnicelCelBlob.laidInPlace]): [laid],
/// and the bytes it was inflated into, which its spans lie in ([LaidSpan]).
typedef AnicelLaidInPlace = ({AnicelLaidCel laid, List<BlockAt> inflated});

/// The bytes of a head, or of what a cel's stream says between its tiles —
/// ⛔never the tiles themselves, which go to the press off where they lie
/// ([_CelBlobPress]): joined to the rest here they were the cel over again.
class _ByteWriter {
  static const int _least = 256;

  Uint8List _buffer = Uint8List(_least);
  int _length = 0;
  final ByteData _scratch = ByteData(8);

  /// Room for [count] more bytes past what is written.
  void _roomFor(int count) {
    final needed = _length + count;
    if (needed <= _buffer.length) {
      return;
    }
    var size = _buffer.length * 2;
    while (size < needed) {
      size *= 2;
    }
    _buffer = Uint8List(size)..setRange(0, _length, _buffer);
  }

  void _add(List<int> value) {
    _roomFor(value.length);
    _buffer.setRange(_length, _length + value.length, value);
    _length += value.length;
  }

  void u8(int value) {
    _roomFor(1);
    _buffer[_length] = value;
    _length += 1;
  }

  void u16(int value) {
    _scratch.setUint16(0, value, Endian.little);
    _add(_scratch.buffer.asUint8List(0, 2));
  }

  void u32(int value) {
    _scratch.setUint32(0, value, Endian.little);
    _add(_scratch.buffer.asUint8List(0, 4));
  }

  void i32(int value) {
    _scratch.setInt32(0, value, Endian.little);
    _add(_scratch.buffer.asUint8List(0, 4));
  }

  void f32(double value) {
    _scratch.setFloat32(0, value, Endian.little);
    _add(_scratch.buffer.asUint8List(0, 4));
  }

  void string(String value) {
    final encoded = utf8.encode(value);
    u16(encoded.length);
    _add(encoded);
  }

  /// The cel stream's header, written in ONE place: what the cel is — its
  /// key, its canvas, its tile size and the photos its picture carries
  /// (v4). The tiles' count follows it.
  ///
  /// ↩️Two routes wrote this stream — one from an [AnicelCelEntry] and
  /// one straight off a [BitmapSurface] — and the clone ratchet caught them
  /// each spelling the header out when the second arrived (88 → 89,
  /// 2026-09-10). The entry's went with format 29 (2026-10-24: a blob is
  /// made from a picture, which says whether it shows anything); the
  /// stream's parts stay spelled once, beside the reader's.
  void celStreamHeader(
    BrushFrameKey key,
    CanvasSize canvasSize,
    int tileSize,
    List<AnicelPhotoRecord> photos,
  ) {
    u8(anicelCelBinaryVersion);
    celIdentity(key, canvasSize, tileSize);
    celPhotos(photos);
  }

  /// What a cel is — its key, its canvas and its tile size — as both its
  /// heads write it after their version: the stream's ([celStreamHeader])
  /// and the blob's (`AnicelCelBlob._headOfABlob`). ONE spelling, so the two
  /// heads cannot drift apart over what the cel is.
  void celIdentity(BrushFrameKey key, CanvasSize canvasSize, int tileSize) {
    string(key.projectId.value);
    string(key.trackId.value);
    string(key.cutId.value);
    string(key.layerId.value);
    string(key.pictureId.spelling);
    celGeometry(canvasSize, tileSize);
  }

  /// A cel's canvas and its tile size — its head's, after its key, and
  /// its summary's ([AnicelCelBlob.summary]).
  void celGeometry(CanvasSize canvasSize, int tileSize) {
    u32(canvasSize.width);
    u32(canvasSize.height);
    u16(tileSize);
  }

  /// One text of the cel stream (v3), up to its plate: its id, and what the
  /// person set as JSON.
  void celTextHeader(int id, String contentJson) {
    i32(id);
    longString(contentJson);
  }

  /// Where a file's picture lies on the cel (v5), the end of its stream: a
  /// byte that says whether it is there, then its four edges.
  void celLaid(DirtyRegion? laid) {
    if (laid == null) {
      u8(0);
      return;
    }
    u8(1);
    i32(laid.left);
    i32(laid.top);
    i32(laid.rightExclusive);
    i32(laid.bottomExclusive);
  }

  /// The photos of the cel stream (v4): how many, then each one's id and
  /// its reference as JSON — the end of its header.
  void celPhotos(List<AnicelPhotoRecord> photos) {
    u32(photos.length);
    for (final photo in photos) {
      i32(photo.id);
      longString(photo.reference);
    }
  }

  /// A blob's photo index (v3): its byte length, then how many paths, then
  /// each one — the length first, so a reader of heads knows where the
  /// head ends ([AnicelCelBlob.headerLengthOf]).
  void celPhotoIndex(List<String> paths) {
    final index = _ByteWriter()..u32(paths.length);
    for (final path in paths) {
      index.longString(path);
    }
    final written = index.takeBytes();
    u32(written.length);
    bytes(written);
  }

  /// A text's settings: a string that can outgrow [string]'s 16-bit length
  /// (a page of letters is tens of thousands of bytes as JSON).
  void longString(String value) {
    final encoded = utf8.encode(value);
    u32(encoded.length);
    _add(encoded);
  }

  void bytes(List<int> value) => _add(value);

  /// What is written, as a view of the one buffer — not copied out, as
  /// `BytesBuilder.takeBytes` did not; the writer starts empty again.
  Uint8List takeBytes() {
    final written = Uint8List.sublistView(_buffer, 0, _length);
    _buffer = Uint8List(_least);
    _length = 0;
    return written;
  }
}

class _ByteReader {
  _ByteReader(Uint8List bytes)
    : _data = ByteData.sublistView(bytes),
      _bytes = bytes,
      _stretches = null;

  /// A reader of [stretches] from its start: what it reads comes as it is
  /// read.
  _ByteReader.ofStretches(PayloadStretches stretches)
    : _data = ByteData(0),
      _bytes = stretches.bytes,
      _stretches = stretches;

  ByteData _data;
  Uint8List _bytes;
  final PayloadStretches? _stretches;
  int _offset = 0;

  int get offset => _offset;

  /// Where the next [count] bytes lie, gone past.
  ///
  /// 🚨ASKED BEFORE [_data] AND [_bytes] ARE NAMED, in a statement of its
  /// own: what comes may come into another buffer, the one before it given
  /// back — and `_data.getUint8(_next(1))` names [_data] first.
  int _next(int count) {
    final stretches = _stretches;
    if (stretches != null && stretches.have - _offset < count) {
      _offset = stretches.more(_offset, count);
      _bytes = stretches.bytes;
      _data = ByteData.sublistView(_bytes);
    }
    final at = _offset;
    _offset += count;
    return at;
  }

  int u8() {
    final at = _next(1);
    return _data.getUint8(at);
  }

  int u16() {
    final at = _next(2);
    return _data.getUint16(at, Endian.little);
  }

  int u32() {
    final at = _next(4);
    return _data.getUint32(at, Endian.little);
  }

  int i32() {
    final at = _next(4);
    return _data.getInt32(at, Endian.little);
  }

  double f32() {
    final at = _next(4);
    return _data.getFloat32(at, Endian.little);
  }

  String string() => _text(u16());

  /// A string written by `_ByteWriter.longString`.
  String longString() => _text(u32());

  String _text(int length) => utf8.decode(_view(_next(length), length));

  /// A tile's [length] bytes, there as long as what is read is.
  Uint8List tile(int length) {
    final at = _next(length);
    return _stretches?.tile(at, length) ?? _view(at, length);
  }

  Uint8List _view(int at, int length) =>
      Uint8List.sublistView(_bytes, at, at + length);

  /// A cel head — the stream's and the blob's alike: its version, refused
  /// with [refusal] when a later build wrote it (past [newest]); what the
  /// cel is, as `_ByteWriter.celIdentity` wrote it; and what that version
  /// says follows, read by [follows] — the stream's photos, the blob's
  /// codec.
  _CelHead<T> celHead<T>(
    int newest,
    int oldest,
    String refusal,
    T Function(int version) follows,
  ) {
    final version = u8();
    if (version > newest || version < oldest) {
      throw FormatException(refusal);
    }
    final key = anicelCelKeyOf(string);
    final (:canvasSize, :tileSize) = celGeometry();
    return (
      version: version,
      key: key,
      canvasSize: canvasSize,
      tileSize: tileSize,
      follows: follows(version),
    );
  }

  /// A cel's canvas and its tile size, as `_ByteWriter.celGeometry` wrote
  /// them — the canvas the read's ONE object for its value ([theOne]):
  /// every cel of a file names its size.
  ({CanvasSize canvasSize, int tileSize}) celGeometry() => (
    canvasSize: theOne(CanvasSize(width: u32(), height: u32())),
    tileSize: u16(),
  );

  /// Where a file's picture lies, written by `_ByteWriter.celLaid`.
  DirtyRegion? celLaid() => u8() == 0
      ? null
      : DirtyRegion(
          left: i32(),
          top: i32(),
          rightExclusive: i32(),
          bottomExclusive: i32(),
        );

  /// Photos written by `_ByteWriter.celPhotos`.
  List<AnicelPhotoRecord> celPhotos() => [
    for (var i = u32(); i > 0; i -= 1) (id: i32(), reference: longString()),
  ];

  /// A photo index written by `_ByteWriter.celPhotoIndex` — its length is
  /// for a reader of heads ([AnicelCelBlob.headerLengthOf]), not this one.
  ///
  /// A cel with no photo holds the one empty list: an open reads a head a
  /// cel, most of them naming none (저장 2026-11-30).
  List<String> celPhotoIndex() {
    u32();
    final count = u32();
    return count == 0
        ? const []
        : [for (var i = count; i > 0; i -= 1) longString()];
  }
}
