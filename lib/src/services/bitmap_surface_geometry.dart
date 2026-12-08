import 'dart:typed_data';

import 'package:gpu_engine/gpu_engine.dart' show gpuTileSide;

import '../core/floor_math.dart';
import '../core/zero_bytes.dart';
import '../models/bitmap_surface.dart';
import '../models/bitmap_tile.dart';
import '../models/brush_frame_key.dart';
import '../models/canvas_point.dart';
import '../models/canvas_size.dart';
import '../models/cel_photo.dart';
import '../models/cel_text.dart';
import '../models/cut_content_translation.dart'
    show ResizeWalk, carriedPoint, carriedPose, resizeSizeOf, resizeWalk;
import '../models/dirty_region.dart';
import '../models/pasteboard_bounds.dart';
import '../models/tile_coord.dart';
import '../native/engine_tile_ledger.dart';
import 'cel_text_box_edits.dart' show celTextScaledAbout;
import 'guide_geometry.dart' show GuideTransform;

/// Raster geometry ops for baked surfaces (R19 bake-only): canvas resize
/// and anchored-content translation operate on PIXELS now — the raster
/// is the truth. A resize is top-left anchored: in-bounds tiles keep
/// their coords, tiles beyond the new PASTEBOARD drop (raster crop, PS
/// semantics — the pasteboard shrinks with the canvas). The resize
/// COMMAND keeps a reference snapshot of the pre-resize baked surfaces,
/// so its undo restores cropped pixels exactly.
/// The tight pixel bounding box of the surface's INK (any pixel with a
/// non-zero alpha), in canvas coordinates — or null when no visible
/// pixel exists. R26 #13 follow-up (user rule 07-22): the whole-picture
/// transform box frames exactly the picture, PS-style, not the canvas.
///
/// 🚨★★★**IT USED TO RESCAN EVERY PIXEL THE CEL HELD, ON EVERY COMMIT.**
/// Both callers memoize — but on the SURFACE INSTANCE, and a commit makes
/// a new one, so the memo missed exactly while the user drew. The work
/// was nearly all repeated: a commit replaces a handful of tiles and
/// every other tile is the SAME OBJECT, whose ink cannot have moved
/// because tiles are immutable. So the box is memoized per TILE
/// ([BitmapTile.inkBounds]) and only the tiles that still owe an answer
/// are scanned. The surface-level memo above it stays — it saves the
/// walk itself, this saves the pixels.
///
/// ⚠️The old note here also warned that `surface.tiles` copied the whole
/// map before the scan started. It no longer does (2026-09-09) — the
/// getter hands the field over.
({int left, int top, int rightExclusive, int bottomExclusive})?
bitmapSurfaceContentBounds(BitmapSurface surface) {
  rememberInkOf([surface]);
  final box = _InkBox();
  final tileSize = surface.tileSize;
  for (final entry in surface.tiles.entries) {
    _includeTileBox(box, entry.key, entry.value.inkBounds, tileSize);
  }
  if (box.maxX < box.minX) {
    return null;
  }
  return (
    left: box.minX,
    top: box.minY,
    rightExclusive: box.maxX + 1,
    bottomExclusive: box.maxY + 1,
  );
}

/// Has the engine find the ink of every tile of [surfaces] that does not
/// know its own box yet ([BitmapTile.inkBoundsKnown]) — in ONE scan,
/// whichever cels they are of: [EngineTileLedger.rememberInk] lays the
/// tiles side by side as a cel of those tiles alone. A tile that knows
/// costs nothing; a tile two of them share is asked once.
///
/// 🗣️브러시/렌더링 2026-11-20 (card
/// opening-a-transform-box-holds-the-ui-over-half-a-second): a walk that
/// asks [bitmapSurfaceContentBounds] of many pictures asks this of them
/// all first — the scan waits for the GPU, once a call. ↩️The box at rest
/// over S5_BA cut 352 asked it a picture at a time: the UI thread waited
/// for the GPU 58 times in Ctrl+T's one frame, 62 rows shown (공통
/// 2026-11-20, 메인 PC 테스트 VM).
void rememberInkOf(Iterable<BitmapSurface> surfaces) {
  // ⛔Not a plain set: a tile is equal to any tile of its pixels, read.
  final unknown = Set<BitmapTile>.identity();
  for (final surface in surfaces) {
    // ⛔Not a picture on another grid: the engine stores tiles of its own
    // alone (`EngineTileLedger._refuseOtherGrids`), and such a tile finds
    // its ink in its own bytes ([BitmapTile.hasInk]) — the pass over it
    // runs in Dart for the same reason (`cel_pixel_overwrite.dart`
    // `_onTheEngine`).
    if (surface.tileSize != gpuTileSide) {
      continue;
    }
    for (final tile in surface.tiles.values) {
      if (!tile.inkBoundsKnown) {
        unknown.add(tile);
      }
    }
  }
  if (unknown.isNotEmpty) {
    EngineTileLedger.instance.rememberInk(
      BrushFrameKey.noCel,
      unknown.toList(),
    );
  }
}

/// Folds one tile's LOCAL box onto the canvas axis. A null box is an
/// ink-free tile, which contributes nothing.
void _includeTileBox(
  _InkBox box,
  TileCoord coord,
  TileInkBounds? bounds,
  int tileSize,
) {
  if (bounds == null) {
    return;
  }
  final originX = coord.x * tileSize;
  final originY = coord.y * tileSize;
  box.include(
    left: originX + bounds.left,
    top: originY + bounds.top,
    right: originX + bounds.rightExclusive - 1,
    bottom: originY + bounds.bottomExclusive - 1,
  );
}

/// The running extent of the ink found so far. Empty is stated as an
/// INVERTED box — max below min — which is the one value no real box can
/// take, so "nothing yet" needs no flag beside it.
class _InkBox {
  int minX = 0x7fffffff;
  int minY = 0x7fffffff;
  int maxX = -0x7fffffff;
  int maxY = -0x7fffffff;

  void include({
    required int left,
    required int top,
    required int right,
    required int bottom,
  }) {
    if (left < minX) minX = left;
    if (top < minY) minY = top;
    if (right > maxX) maxX = right;
    if (bottom > maxY) maxY = bottom;
  }
}

BitmapSurface resizeBitmapSurfaceCanvas(
  BitmapSurface surface,
  CanvasSize canvasSize,
) {
  if (surface.canvasSize == canvasSize) {
    return surface;
  }
  final tileSize = surface.tileSize;
  final reach = surface.pasteboardReach;
  final laid = _laidMoved(surface, dx: 0, dy: 0);
  return BitmapSurface(
    canvasSize: canvasSize,
    pasteboardReach: reach,
    tileSize: tileSize,
    tiles: {
      for (final entry in surface.tiles.entries)
        if (pictureKeepsTileAt(
          entry.key,
          wall: canvasSize.pasteboardAt(reach),
          tileSize: tileSize,
          laid: laid,
        ))
          entry.key: entry.value,
    },
    texts: _textsMoved(surface, dx: 0, dy: 0, canvasSize: canvasSize),
    photos: _photosMoved(surface, dx: 0, dy: 0),
    laidBounds: laid,
  );
}

/// [surface] behind the wall of [reach] (I-109): the same picture on the
/// same canvas with its pasteboard moved — itself when [reach] is its own.
///
/// 🗣️What lies past the new wall is CUT AWAY, to the pixel (Q2, 유저
/// 2026-10-20: 「잘라낸다 — 페이스트보드쪽에 그림이 기록되는게 싫은것임 …
/// 페이스트보드 끈다고 안쪽 그림이 위치가 바뀐다거나 그런것들도 다 조심하고」):
/// nothing inside moves, and a text's letters are cut as its cel's pixels
/// are. A FILE laid on it stays whole (Q4: 「참조 그림은 그대로 둔다」 —
/// [BitmapSurface.laidBounds]). A tile wholly inside is kept as the very
/// tile, so the picture and its undo share it.
///
/// The tiles the wall CROSSES — the only ones it copies — may have been
/// cleared already, on a worker ([wallCrossingsOf]): handed in as [crossed],
/// each is taken as it came, and every other tile is still decided here.
BitmapSurface surfaceBehindReach(
  BitmapSurface surface,
  PasteboardReach reach, {
  BitmapSurface? crossed,
}) => _behindReach(surface, reach, crossed: crossed).behind;

/// [surfaceBehindReach], with whether the wall took anything of the picture
/// ([_BehindWall.took]) — unknown, and so false, of the tiles [crossed]
/// hands in.
({BitmapSurface behind, bool took}) _behindReach(
  BitmapSurface surface,
  PasteboardReach reach, {
  BitmapSurface? crossed,
}) {
  if (surface.pasteboardReach == reach) {
    return (behind: surface, took: false);
  }
  final wall = _BehindWall(
    wall: surface.canvasSize.pasteboardAt(reach).region,
    laid: surface.laidBounds,
    tileSize: surface.tileSize,
  );
  final behind = surface.copyWith(
    pasteboardReach: reach,
    tiles: wall.tilesOf(surface.tiles, crossed: crossed?.tiles),
    texts: [
      for (final (index, text) in surface.texts.indexed)
        CelText(
          id: text.id,
          content: text.content,
          plate: wall.tilesOf(
            text.plate,
            crossed: crossed?.texts[index].plate,
          ),
        ),
    ],
  );
  return (behind: behind, took: wall.took);
}

/// Of [behind] — [surface] behind a wall ([surfaceBehindReach]) — only the
/// tiles the wall crossed, cleared past it: what a cut made anew, for a
/// [surfaceBehindReach] where [surface]'s own tiles are to take as its
/// `crossed`. The ones it kept as they were stay there, shared with the
/// undo, and are not copied to cross back.
BitmapSurface wallCrossingsOf(BitmapSurface surface, BitmapSurface behind) {
  Map<TileCoord, BitmapTile> made(
    Map<TileCoord, BitmapTile> was,
    Map<TileCoord, BitmapTile> now,
  ) => {
    for (final MapEntry(key: coord, value: tile) in now.entries)
      if (!identical(was[coord], tile)) coord: tile,
  };
  return behind.copyWith(
    tiles: made(surface.tiles, behind.tiles),
    texts: [
      for (final (index, text) in behind.texts.indexed)
        CelText(
          id: text.id,
          content: text.content,
          plate: made(surface.texts[index].plate, text.plate),
        ),
    ],
  );
}

/// [surface] behind the wall of [reach] when the wall takes anything of its
/// picture ([_BehindWall.took]) — null when every pixel stays as it was.
/// What a kept cel's rewrite asks, on the main isolate and on a worker alike
/// (`remakeKeptCelInWorker`), and a hot cel's move of the wall.
BitmapSurface? cutBehindReach(BitmapSurface surface, PasteboardReach reach) {
  final (:behind, :took) = _behindReach(surface, reach);
  return took ? behind : null;
}

/// [tiles] on a grid of [tileSize] with what lies past [wall] cut away, to
/// the pixel — [surfaceBehindReach]'s cut, for tiles that were laid out
/// behind another wall: a text copied in another project (I-101), whose
/// pasteboard may reach further than this one's.
Map<TileCoord, BitmapTile> tilesBehindWall(
  Map<TileCoord, BitmapTile> tiles, {
  required DirtyRegion wall,
  required int tileSize,
}) => _BehindWall(wall: wall, laid: null, tileSize: tileSize).tilesOf(tiles);

/// [tiles] — a cel's, as plain bytes, on a grid of [tileSize] — behind
/// [wall], a file's picture [laid] left whole: [surfaceBehindReach]'s cut,
/// made of the bytes before they are laid into tiles (`layCelInWorker`), so
/// a tile the wall keeps whole is laid as it came and only one it crosses
/// is copied.
List<({int x, int y, Uint8List pixels})> tileBytesBehindWall(
  List<({int x, int y, Uint8List pixels})> tiles, {
  required DirtyRegion wall,
  required DirtyRegion? laid,
  required int tileSize,
}) => _BehindWall(wall: wall, laid: laid, tileSize: tileSize).recordsOf(tiles);

/// What of a tile is kept behind a [wall] — inside it, or inside where a
/// file was [laid].
final class _BehindWall {
  _BehindWall({
    required this.wall,
    required this.laid,
    required this.tileSize,
  });

  final DirtyRegion wall;
  final DirtyRegion? laid;
  final int tileSize;

  /// Whether this wall has taken anything of a picture yet: a tile wholly
  /// past it, or a byte that was not zero cleared off one it crosses.
  ///
  /// 🗣️[a-save-grows-the-file-without-drawing] (2026-10-28): a tile the
  /// wall crosses is COPIED to be cleared, and the cut was read off the
  /// copies — not the very tiles, so cut. A cel with ink beside the paper's
  /// edge and none past it read as cut: S5_BA, 1.5x → off, 108 cels cut and
  /// 76 of them every pixel as it was — each one dirty, held twice by the
  /// undo, and written again by the next save (189MB → 332MB).
  bool took = false;

  Map<TileCoord, BitmapTile> tilesOf(
    Map<TileCoord, BitmapTile> tiles, {
    Map<TileCoord, BitmapTile>? crossed,
  }) => {
    for (final MapEntry(key: coord, value: tile) in tiles.entries)
      coord: ?_kept(coord, tile, crossed),
  };

  /// [records] — tiles as plain bytes — cut as [tilesOf] cuts tiles: the
  /// very bytes of one the wall keeps whole, a cleared copy of one it
  /// crosses, nothing of one past it.
  List<({int x, int y, Uint8List pixels})> recordsOf(
    List<({int x, int y, Uint8List pixels})> records,
  ) => [
    for (final record in records)
      if (_keptBytes(record) case final pixels?)
        (x: record.x, y: record.y, pixels: pixels),
  ];

  /// [tile] at [coord] with what lies outside cleared: the very tile where
  /// nothing does, null where nothing of it is left — as [crossed] has it
  /// already where it was cleared elsewhere.
  BitmapTile? _kept(
    TileCoord coord,
    BitmapTile tile,
    Map<TileCoord, BitmapTile>? crossed,
  ) => switch (_keepsOf(coord)) {
    null => tile,
    [] => _gone(),
    final keeps =>
      crossed != null
          ? crossed[coord]
          : _cleared(coord, keeps, tile.copyPixelsInto),
  };

  /// [record]'s bytes as [_kept] keeps its tile.
  Uint8List? _keptBytes(({int x, int y, Uint8List pixels}) record) {
    final coord = TileCoord(x: record.x, y: record.y);
    return switch (_keepsOf(coord)) {
      null => record.pixels,
      [] => _gone(),
      final keeps => _cleared(
        coord,
        keeps,
        (pixels) => pixels.setAll(0, record.pixels),
      )?.pixels,
    };
  }

  /// What of the tile at [coord] lies behind the wall — inside it, or
  /// inside where a file was laid: null where all of it does, none where
  /// nothing of it does.
  List<DirtyRegion>? _keepsOf(TileCoord coord) {
    final box = _boxOf(coord);
    final inWall = box.intersection(wall);
    final inLaid = laid == null ? null : box.intersection(laid!);
    if (inWall == box || inLaid == box) {
      return null;
    }
    return [?inWall, ?inLaid];
  }

  /// A tile wholly past the wall: nothing of it is left, and that is
  /// something taken — whatever its pixels held, which nobody asks.
  T? _gone<T>() {
    took = true;
    return null;
  }

  DirtyRegion _boxOf(TileCoord coord) => DirtyRegion(
    left: coord.x * tileSize,
    top: coord.y * tileSize,
    rightExclusive: (coord.x + 1) * tileSize,
    bottomExclusive: (coord.y + 1) * tileSize,
  );

  /// The tile at [coord] of the pixels [copyInto] writes, cleared but for
  /// [keeps] — null where nothing of it is left.
  BitmapTile? _cleared(
    TileCoord coord,
    List<DirtyRegion> keeps,
    void Function(Uint8List pixels) copyInto,
  ) {
    final box = _boxOf(coord);
    final cleared = BitmapTile.written(
      size: tileSize,
      write: (pixels) {
        copyInto(pixels);
        for (var row = 0; row < tileSize; row += 1) {
          _clearRowOutside(pixels, row, box, keeps);
        }
      },
    );
    return cleared.hasInk ? cleared : null;
  }

  /// Clears [row] of [pixels] — a tile at [box] — but for the columns any
  /// of [keeps], each inside [box], holds on that row.
  ///
  /// A run of columns at a time, between the runs [keeps] hold: 🧪F-432,
  /// S5_BA — asked of each pixel, a redo cutting 92 cels' tiles at the
  /// paper's edge spent 0.68 s on the UI thread here.
  void _clearRowOutside(
    Uint8List pixels,
    int row,
    DirtyRegion box,
    List<DirtyRegion> keeps,
  ) {
    final y = box.top + row;
    final held = [
      for (final keep in keeps)
        if (keep.top <= y && y < keep.bottomExclusive)
          (from: keep.left - box.left, to: keep.rightExclusive - box.left),
    ]..sort((a, b) => a.from.compareTo(b.from));
    final rowStart = row * tileSize;
    void clear(int from, int to) {
      final start = (rowStart + from) * BitmapTile.bytesPerPixel;
      final end = (rowStart + to) * BitmapTile.bytesPerPixel;
      if (!took) {
        for (var at = start; at < end; at += 1) {
          if (pixels[at] != 0) {
            took = true;
            break;
          }
        }
      }
      pixels.fillRange(start, end, 0);
    }

    var column = 0;
    for (final (:from, :to) in held) {
      if (from > column) {
        clear(column, from);
      }
      if (to > column) {
        column = to;
      }
    }
    if (column < tileSize) {
      clear(column, tileSize);
    }
  }
}

/// [surface]'s texts as a move of its pixels by ([dx], [dy]) onto
/// [canvasSize] leaves them: each where the picture now is.
///
/// 🚨★★★A TEXT MOVES AS THE PICTURE IT IS PART OF (유저 2026-10-06: 「셀의
/// 그림이랑 정확히 동일」). Its plate is pixels, so it takes the very pass the
/// drawing's tiles take — [translateBitmapSurface], run on the plate as a
/// surface of its own — and is cut at the same pasteboard wall. Its anchor
/// is the number those pixels were set from, so it moves by the same
/// offset: left where it was, the next edit would set the letters back at
/// the place the resize moved them away from.
///
/// ⛔Nothing is clamped or brought back when a text ends up off the page —
/// the tool law (유저 2026-09-20: 「그건 유저가 그렇게 하고싶지않으면 생각해서
/// 할일이야」).
List<CelText> _textsMoved(
  BitmapSurface surface, {
  required int dx,
  required int dy,
  required CanvasSize canvasSize,
}) => [
  for (final text in surface.texts)
    CelText(
      id: text.id,
      content: celTextContentMoved(text.content, dx: dx, dy: dy),
      plate: translateBitmapSurface(
        celTextPlateSurface(
          text.plate,
          canvasSize: surface.canvasSize,
          pasteboardReach: surface.pasteboardReach,
          tileSize: surface.tileSize,
        ),
        dx: dx,
        dy: dy,
        canvasSize: canvasSize,
      ).tiles,
    ),
];

/// A text's [plate] as a surface of its own on the grid of its cel —
/// [canvasSize] with its [pasteboardReach], in tiles of [tileSize]: what
/// lets its pixels take the passes a drawing's tiles take, be read as
/// theirs are, and stop at the wall theirs stop at.
BitmapSurface celTextPlateSurface(
  Map<TileCoord, BitmapTile> plate, {
  required CanvasSize canvasSize,
  required PasteboardReach pasteboardReach,
  required int tileSize,
}) => BitmapSurface(
  canvasSize: canvasSize,
  pasteboardReach: pasteboardReach,
  tileSize: tileSize,
  tiles: plate,
);

/// [surface]'s photos as a move of its pixels by ([dx], [dy]) leaves them
/// ([celPhotosCarried]).
List<CelPhoto> _photosMoved(
  BitmapSurface surface, {
  required int dx,
  required int dy,
}) => celPhotosCarried(
  surface.photos,
  resizeWalk(dx: dx.toDouble(), dy: dy.toDouble(), centreDx: 0, centreDy: 0),
);

/// [photos] as a resize carries the picture they stand on, by [walk]: each
/// where the picture now is, and as large. A photo stands on the picture's
/// grid (I-97), so it goes by the very map the drawing does — and nothing
/// is clamped, as nothing is for a text (the tool law above).
///
/// ↩️It moved its centre by the offset alone, a spelling of 「a reference
/// goes with the content」 beside the reference row's (`carryLayerForResize`)
/// — two, left two by the rule of three until a fit's photos (I-180) made
/// the third: all three are [carriedPose] now.
List<CelPhoto> celPhotosCarried(List<CelPhoto> photos, ResizeWalk walk) => [
  for (final photo in photos)
    photo.withReference(
      photo.reference.copyWith(pose: carriedPose(photo.reference.pose, walk)),
    ),
];

/// Where [surface]'s laid picture lies ([BitmapSurface.laidBounds]) once a
/// move of its pixels by ([dx], [dy]) has carried it — the whole of it,
/// never cut at the new pasteboard (F-374-Q8: 「참조 그림은 벽 밖까지
/// 통째로」).
DirtyRegion? _laidMoved(
  BitmapSurface surface, {
  required int dx,
  required int dy,
}) {
  final laid = surface.laidBounds;
  return laid == null || (dx == 0 && dy == 0)
      ? laid
      : DirtyRegion(
          left: laid.left + dx,
          top: laid.top + dy,
          rightExclusive: laid.rightExclusive + dx,
          bottomExclusive: laid.bottomExclusive + dy,
        );
}

/// [content] standing ([dx], [dy]) whole pixels from where it stood — the
/// number its plate's pixels were set from, moved as they are
/// ([celTextPlateMoved]).
CelTextContent celTextContentMoved(
  CelTextContent content, {
  required int dx,
  required int dy,
}) => dx == 0 && dy == 0
    ? content
    : content.copyWith(
        anchor: CanvasPoint(x: content.anchor.x + dx, y: content.anchor.y + dy),
      );

/// [content] as a resize's fit by [walk] leaves it: standing where the
/// picture now is — its anchor carried by the walk — with every length of
/// it ([celTextScaledAbout]: the letters' size, tracking and outline, the
/// box's width and least height) the walk's one size ([resizeSizeOf])
/// times what it was.
///
/// 🗣️I-180-Q7 a (유저 2026-11-20): 「a 숫자를 키워 다시 조판」 — the numbers
/// grow by Q2's law, and the text is set again from them ([celTextsFitted]):
/// a fit that differs across and down leaves the letters' shape as it was.
CelTextContent celTextContentFitted(
  CelTextContent content,
  ResizeWalk walk,
) => celTextScaledAbout(
  content,
  resizeSizeOf(walk),
  content.anchor,
).copyWith(anchor: carriedPoint(content.anchor, walk));

/// How a text is SET from its numbers: its content's plate behind a wall
/// ([CelText.plate]) — the text tool's own setting, which lives where
/// letters are laid out (`setCelTextPlate`) and is handed in.
typedef CelTextSetter =
    Future<Map<TileCoord, BitmapTile>> Function(
      CelTextContent content,
      PasteboardWall wall,
    );

/// [texts] as a resize's fit by [walk] leaves them, behind [wall]: each
/// one's numbers fitted ([celTextContentFitted]) and set again from them by
/// [setText] — never its old plate stretched (🗣️I-180-Q7 a).
///
/// ⚠️Throws where there are texts and nothing to set them with: a step
/// that cannot set them is not taken, as a lay that fails is not
/// (`BrushFrameStore.fitCutCelsAhead`).
Future<List<CelText>> celTextsFitted(
  List<CelText> texts,
  ResizeWalk walk, {
  required PasteboardWall wall,
  required CelTextSetter? setText,
}) async {
  if (texts.isEmpty) {
    return texts;
  }
  if (setText == null) {
    throw StateError('a fit of a cel with texts was given no way to set them');
  }
  Future<CelText> fitted(CelText text) async {
    final content = celTextContentFitted(text.content, walk);
    return CelText(
      id: text.id,
      content: content,
      plate: await setText(content, wall),
    );
  }

  return Future.wait([for (final text in texts) fitted(text)]);
}

/// A text's [pixels] — its plate moved by whole pixels — cut onto the grid
/// of its cel, [canvasSize] in tiles of [tileSize]: the very pass a
/// drawing's tiles take ([translateBitmapSurface]), run on the plate as a
/// surface of its own ([celTextPlateSurface]), and cut at the same
/// pasteboard wall.
///
/// The text tool moves a text by this (R9-rest) — a text dragged a whole
/// number of pixels is its pixels dragged, with nothing set again.
Map<TileCoord, BitmapTile> celTextPlateMoved(
  CelTextPixels pixels, {
  required CanvasSize canvasSize,
  required PasteboardReach pasteboardReach,
  required int tileSize,
}) => translateBitmapSurface(
  celTextPlateSurface(
    pixels.plate,
    canvasSize: canvasSize,
    pasteboardReach: pasteboardReach,
    tileSize: tileSize,
  ),
  dx: pixels.dx,
  dy: pixels.dy,
  canvasSize: canvasSize,
).tiles;

/// A resize's move of a cut's pictures: onto [canvasSize], by ([dx], [dy])
/// whole pixels — what [translateBitmapSurface] makes of each.
typedef CelMove = ({CanvasSize canvasSize, int dx, int dy});

/// A resize's fit of a cel's picture (I-180): onto [canvasSize], each
/// canvas pixel of the cel carried where [move] takes it — a scale and an
/// offset, laid anew as a picture is laid (`celFitted`).
typedef CelFit = ({CanvasSize canvasSize, GuideTransform move});

/// [fit] as the whole-pixel move it is ([CelMove]) — a translation by whole
/// pixels — or null where it scales or moves by part of a pixel: the one a
/// resize by an anchor makes, which copies its pixels where a fit lays them.
CelMove? wholePixelMoveOf(CelFit fit) {
  final GuideTransform(:a, :b, :c, :d, :tx, :ty) = fit.move;
  if (a != 1 || b != 0 || c != 0 || d != 1) {
    return null;
  }
  if (tx != tx.roundToDouble() || ty != ty.roundToDouble()) {
    return null;
  }
  return (canvasSize: fit.canvasSize, dx: tx.toInt(), dy: ty.toInt());
}

/// [surface] as [move] leaves it ([translateBitmapSurface]) — on the UI
/// thread where a resize takes it, and on a worker ahead of it.
BitmapSurface movedBy(BitmapSurface surface, CelMove move) =>
    translateBitmapSurface(
      surface,
      dx: move.dx,
      dy: move.dy,
      canvasSize: move.canvasSize,
    );

/// Whether a move by ([dx], [dy]) carries whole tiles of [tileSize]: each
/// tile renamed where it sits, the very tile kept and not a pixel copied
/// ([translateBitmapSurface]).
bool movesWholeTiles({
  required int dx,
  required int dy,
  required int tileSize,
}) => dx % tileSize == 0 && dy % tileSize == 0;

/// Translates the surface's pixels by integer ([dx], [dy]) and adopts
/// [canvasSize] — the anchored-resize blit. Whole-tile shifts rebase
/// coordinates for free; fractional-of-a-tile shifts blit each input
/// tile's rows into up to four output tiles. Fully transparent output
/// tiles are dropped.
BitmapSurface translateBitmapSurface(
  BitmapSurface surface, {
  required int dx,
  required int dy,
  required CanvasSize canvasSize,
}) {
  if (dx == 0 && dy == 0) {
    return resizeBitmapSurfaceCanvas(surface, canvasSize);
  }
  final tileSize = surface.tileSize;
  final reach = surface.pasteboardReach;
  final wall = canvasSize.pasteboardAt(reach);

  if (movesWholeTiles(dx: dx, dy: dy, tileSize: tileSize)) {
    // 🚨★★★**ONE PASS, AND ONE CLIP LAW.** This built a whole map, handed
    // it to the public constructor (which COPIES it and re-validates
    // every tile), then handed THAT to `resizeBitmapSurfaceCanvas`, which
    // built a second map and re-validated a second time: three maps and
    // two full validations per cel, on a command that runs over every cel
    // of a cut.
    //
    // ⛔**AND THE TWO BRANCHES OF THIS FUNCTION DISAGREED ABOUT CLIPPING.**
    // The fractional branch below clips against the TARGET canvas's
    // pasteboard, as this function's own doc says it does. This branch
    // built its intermediate surface at the SOURCE canvas size, so a
    // rebase that carried a tile past the OLD pasteboard threw an
    // ArgumentError where the other branch would have clipped it. One
    // law, applied here too.
    final tileDx = dx ~/ tileSize;
    final tileDy = dy ~/ tileSize;
    final laid = _laidMoved(surface, dx: dx, dy: dy);
    final rebased = <TileCoord, BitmapTile>{};
    for (final entry in surface.tiles.entries) {
      final coord = TileCoord(x: entry.key.x + tileDx, y: entry.key.y + tileDy);
      if (!pictureKeepsTileAt(
        coord,
        wall: wall,
        tileSize: tileSize,
        laid: laid,
      )) {
        continue;
      }
      // 🎯**THE SHIFT IS A KEY REWRITE.** The tile does not know where it
      // sits, so moving it is renaming its map entry — the very same
      // object, which means zero pixels copied AND every decoded picture
      // the image cache holds under that object still found.
      rebased[coord] = entry.value;
    }
    return BitmapSurface(
      canvasSize: canvasSize,
      pasteboardReach: reach,
      tileSize: tileSize,
      tiles: rebased,
      texts: _textsMoved(surface, dx: dx, dy: dy, canvasSize: canvasSize),
      photos: _photosMoved(surface, dx: dx, dy: dy),
      laidBounds: laid,
    );
  }

  final blit = _MovedBlit(tileSize: tileSize, dx: dx, dy: dy);

  // The output is bounded by the TARGET canvas's pasteboard; pixels
  // shifted beyond it clip — the anchored-resize command snapshots baked
  // references for its undo, so nothing is lost across an undo round
  // trip.
  blit.into(
    surface.tiles.entries,
    clip: (
      left: wall.left,
      top: wall.top,
      rightExclusive: null,
      bottomExclusive: null,
    ),
    keeps: wall.tileRange(tileSize),
  );
  // A laid picture goes where its pixels went, whole (F-374-Q8: 「참조
  // 그림은 벽 밖까지 통째로」) — the same blit, into the rect it covers now,
  // from the tiles that held it.
  final laid = _laidMoved(surface, dx: dx, dy: dy);
  final laidBefore = surface.laidBounds;
  if (laid != null && laidBefore != null) {
    final held = laidBefore.tileRange(tileSize: tileSize);
    blit.into(
      surface.tiles.entries.where((entry) => tileRangeHolds(held, entry.key)),
      clip: (
        left: laid.left,
        top: laid.top,
        rightExclusive: laid.rightExclusive,
        bottomExclusive: laid.bottomExclusive,
      ),
      keeps: laid.tileRange(tileSize: tileSize),
    );
  }

  // The blank ones are dropped by the SAME law the commit tails keep —
  // this pass wrote the filter itself until 2026-09-08, and being first
  // is not a reason to keep a second copy of a rule.
  return BitmapSurface(
    canvasSize: canvasSize,
    pasteboardReach: reach,
    tileSize: tileSize,
    texts: _textsMoved(surface, dx: dx, dy: dy, canvasSize: canvasSize),
    photos: _photosMoved(surface, dx: dx, dy: dy),
    laidBounds: laid,
  ).putMaterializedTiles([
    for (final entry in blit.buffers.entries)
      (
        coord: entry.key,
        tile: BitmapTile(
          size: tileSize,
          pixels: entry.value,
        ),
      ),
  ]);
}

/// Where a moved pixel may land, in canvas pixels: right of [left] and
/// below [top], and left of and above the other two edges where it has
/// them — the pasteboard cuts its right and bottom at the tile ([keeps]).
typedef _BlitClip = ({
  int left,
  int top,
  int? rightExclusive,
  int? bottomExclusive,
});

/// The fractional-of-a-tile move of [translateBitmapSurface]: each input
/// tile's rows blitted into the up to four output tiles they land in,
/// gathered in [buffers].
class _MovedBlit {
  _MovedBlit({required this.tileSize, required this.dx, required this.dy})
    : _rowBytes = tileSize * BitmapTile.bytesPerPixel;

  final int tileSize;
  final int dx;
  final int dy;
  final int _rowBytes;

  /// The output tiles, by where they sit.
  final buffers = <TileCoord, Uint8List>{};

  /// [tiles] moved, each pixel kept where it lands inside [clip] on a tile
  /// [keeps] holds. A pixel two blits keep is written twice, the same bytes
  /// both times.
  void into(
    Iterable<MapEntry<TileCoord, BitmapTile>> tiles, {
    required _BlitClip clip,
    required TileRange keeps,
  }) {
    final bottom = clip.bottomExclusive;
    final right = clip.rightExclusive;
    for (final entry in tiles) {
      final sourceLeft = entry.key.x * tileSize + dx;
      final sourceTop = entry.key.y * tileSize + dy;
      final width = right == null || right >= sourceLeft + tileSize
          ? tileSize
          : right - sourceLeft;
      // 🔬Read where the tile keeps them: [BitmapTile.pixels] copies the
      // whole tile, and a resize reads every tile its cut holds — S5_BA's
      // 12,789, 818 MB copied for nothing (card
      // `a-resize-redo-moves-every-cel-on-the-ui-thread`).
      entry.value.readPixels((_, pixels) {
        for (var row = 0; row < tileSize; row += 1) {
          final worldY = sourceTop + row;
          if (worldY < clip.top || (bottom != null && worldY >= bottom)) {
            continue;
          }
          _row(
            pixels,
            (row: row, worldY: worldY, from: sourceLeft, width: width),
            left: clip.left,
            keeps: keeps,
          );
        }
      });
    }
  }

  /// One row of a source tile's [pixels] — its [_SourceRow.width] pixels
  /// from x [_SourceRow.from], landing at [_SourceRow.worldY] — in up to two
  /// horizontal output tiles, from [left] on.
  void _row(
    Uint8List pixels,
    _SourceRow source, {
    required int left,
    required TileRange keeps,
  }) {
    final (:row, :worldY, from: sourceLeft, :width) = source;
    final tileY = floorDiv(worldY, tileSize);
    final localY = worldY - tileY * tileSize;
    var worldX = sourceLeft;
    var sourceOffset = row * _rowBytes;
    var remaining = width;
    while (remaining > 0) {
      if (worldX < left) {
        final skip = left - worldX;
        final clipped = skip > remaining ? remaining : skip;
        worldX += clipped;
        sourceOffset += clipped * BitmapTile.bytesPerPixel;
        remaining -= clipped;
        continue;
      }
      final tileX = floorDiv(worldX, tileSize);
      final localX = worldX - tileX * tileSize;
      final span = (tileSize - localX) < remaining
          ? (tileSize - localX)
          : remaining;
      final target = _bufferFor(TileCoord(x: tileX, y: tileY), keeps);
      if (target != null) {
        target.setRange(
          (localY * tileSize + localX) * BitmapTile.bytesPerPixel,
          (localY * tileSize + localX + span) * BitmapTile.bytesPerPixel,
          pixels,
          sourceOffset,
        );
      }
      worldX += span;
      sourceOffset += span * BitmapTile.bytesPerPixel;
      remaining -= span;
    }
  }

  /// The output tile at [coord], made blank the first time — or null where
  /// [keeps] holds no tile there.
  Uint8List? _bufferFor(TileCoord coord, TileRange keeps) =>
      tileRangeHolds(keeps, coord)
      ? buffers.putIfAbsent(coord, () => Uint8List(tileSize * _rowBytes))
      : null;
}

/// A row of a source tile as [_MovedBlit] lands it: which [row] of the
/// tile, the canvas row [worldY] it lands on, and the [width] pixels kept
/// of it from the x it lands at, [from].
typedef _SourceRow = ({int row, int worldY, int from, int width});

/// [straight] — rgba of [region], a row its width — as tiles of [tileSize]
/// by their coordinates: every tile [region] reaches, holding its bytes
/// where it lies and nothing past it.
Map<TileCoord, BitmapTile> tilesOfRegion(
  DirtyRegion region,
  Uint8List straight, {
  int tileSize = defaultCelTileSize,
}) {
  const bytes = BitmapTile.bytesPerPixel;
  final DirtyRegion(:left, :top, :rightExclusive, :bottomExclusive) = region;
  BitmapTile tileAt(int x, int y) => BitmapTile.written(
    size: tileSize,
    write: (pixels) {
      zeroBytes(pixels);
      final (x0, y0) = (x * tileSize, y * tileSize);
      final from = left < x0 ? x0 : left;
      final to = rightExclusive < x0 + tileSize
          ? rightExclusive
          : x0 + tileSize;
      final rowsFrom = top < y0 ? y0 : top;
      final rowsTo = bottomExclusive < y0 + tileSize
          ? bottomExclusive
          : y0 + tileSize;
      for (var row = rowsFrom; row < rowsTo; row += 1) {
        final source = ((row - top) * region.width + from - left) * bytes;
        final target = ((row - y0) * tileSize + from - x0) * bytes;
        pixels.setRange(target, target + (to - from) * bytes, straight, source);
      }
    },
  );
  return {
    for (
      var y = floorDiv(top, tileSize);
      y < ceilDiv(bottomExclusive, tileSize);
      y += 1
    )
      for (
        var x = floorDiv(left, tileSize);
        x < ceilDiv(rightExclusive, tileSize);
        x += 1
      )
        TileCoord(x: x, y: y): tileAt(x, y),
  };
}
