import 'dart:math' as math;
import 'dart:typed_data';

import '../core/argb_channels.dart';
import '../core/color_matrix.dart' show luminanceOf;
import '../core/floor_math.dart';
import '../core/lru.dart';
import '../models/bitmap_surface.dart';
import '../models/bitmap_tile.dart';
import '../models/brush_frame_key.dart';
import '../models/canvas_point.dart';
import '../models/canvas_size.dart';
import '../models/composite_tree.dart';
import '../models/cut.dart';
import '../models/frame.dart';
import '../models/frame_id.dart';
import '../models/layer.dart';
import '../models/layer_effect.dart';
import '../models/layer_id.dart';
import '../models/pasteboard_bounds.dart' show PasteboardBounds;
import '../models/project_background.dart';
import '../models/tile_coord.dart';
import '../models/track_matte.dart' show MatteReading;
import '../native/engine_tile_ledger.dart';
import 'composite_effect_paint.dart' show PixelOfPaper, pixelThroughChain;
import 'layer_pose_matrix.dart' show canvasToArtwork;
import 'canvas_read_source.dart';
import 'cel_layers_laid.dart';
import 'cel_text_laying.dart';
import 'cut_frame_composite_plan.dart';
import 'mask_cut.dart';
import 'row_paint.dart' show paintedPlain;

/// A cel as a pick reads it: `at` a pixel of its own artwork, the
/// straight-alpha RGBA, or null beyond the pasteboard's wall — and the
/// `paper` it is drawn on, which its masks are measured by. One that
/// [shows] nothing at all is no part of the picture, nor is what its row's
/// chain would lay (`FramePictures`' own law of a blank cel).
typedef CelPixels = ({
  CanvasSize paper,
  bool shows,
  int? Function(int x, int y) at,
});

/// The picture [picture] of [row]'s cel as a canvas SHOWS it where it draws
/// it from anything but the store — the hole a lift cut with its float over
/// it, a text in hand: what a pick there reads. Null where it draws the
/// store's.
///
/// A held eyedropper picks over what is open (a hold puts nothing down —
/// `TemporaryTool`); ↩️it landed it first, so the store was what was shown.
typedef HeldCels = CelPixels? Function(LayerId row, PictureId picture);

/// The surface of a picture of [layer]'s cel as the store has it — null
/// where it has none.
typedef PictureSurfaceResolver =
    BitmapSurface? Function(Layer layer, PictureId picture);

/// Samples the visible composite's colour at a canvas point, over what the
/// canvas asking holds open ([HeldCels]). Null where there is none.
typedef CanvasColourSampler = int? Function(CanvasPoint point, HeldCels held);

/// Opens a [CanvasColourSampler] on the picture as the canvas shows it NOW
/// — with the edit in flight it shows, a colour window's not yet written
/// among them —, which it reads for as long as it is held.
///
/// ⛔HELD FOR A PRESS, opened anew for the next: what a press picks may be
/// what the edit in flight shows — a window's own colour —, and read anew
/// at each move it would be handed back the colour it had just turned the
/// picture into, and the one before it at the move after.
typedef CanvasColourSamplerOpener = CanvasColourSampler Function();

/// The default blend base when the caller does not thread the project
/// background (R10-⑥: production passes the project's paper; a
/// transparent background blends over its opaque export-fallback color).
///
/// R28 #9: aliases the ONE paper constant rather than repeating a
/// literal — the near-white the user caught was spelled out separately in
/// five files, so they could drift.
const int canvasPaperColor = ProjectBackground.defaultPaperArgb;

/// The straight-alpha RGBA of [surface] at integer canvas coords, or null
/// beyond the PASTEBOARD wall (missing tiles are fully transparent).
/// Off-canvas coordinates are real pixels — the eyedropper picks them
/// like Flash does; floorDiv keeps negative coords on the right tile.
int? surfacePixelRgba(BitmapSurface surface, int x, int y) {
  if (!surface.pasteboard.containsPixel(x: x, y: y)) {
    return null;
  }
  final tile = _tileUnder(surface, x, y);
  return tile == null ? 0 : tilePixelRgba(tile, x, y);
}

/// The tile of [surface] the pixel ([x], [y]) is in, null where it has none.
BitmapTile? _tileUnder(BitmapSurface surface, int x, int y) {
  final tileSize = surface.tileSize;
  // 🚀`tileAt`, not `tiles[...]` — `BitmapSurface.tiles` is
  // `Map.unmodifiable(_tiles)`, so the subscript rebuilt the entire tile
  // map, per contributing layer, per POINTER EVENT, and Flutter delivers
  // every queued event: a 200Hz pen bills this a dozen-odd times a frame
  // (유저, R4 #3: 스포이드 커서).
  return surface.tileAt(
    TileCoord(x: floorDiv(x, tileSize), y: floorDiv(y, tileSize)),
  );
}

/// The straight-alpha RGBA [tile] holds at the surface pixel ([x], [y]),
/// which is in it.
int tilePixelRgba(BitmapTile tile, int x, int y) {
  final tileSize = tile.size;
  final index = ((y % tileSize) * tileSize + (x % tileSize)) * 4;
  final pixels = _tilesPicked.resolve(tile, () => _readBack(tile));
  return (pixels[index] << 24) |
      (pixels[index + 1] << 16) |
      (pixels[index + 2] << 8) |
      pixels[index + 3];
}

/// The bytes of the tiles a pick last read back: a read waits for the GPU,
/// [surfacePixelRgba] is asked a dozen times a frame for every layer under
/// the pointer, and a tile's bytes never change — so a pick waits only as
/// the pointer comes onto a tile. By the object: a tile's `==` reads every
/// byte.
///
/// 🔢64 tiles, 4 MiB (flip lane ⓓ-5, 브러시/렌더링's pick) — or as many as
/// one pick read together, where that is more ([_readTogether]): a stack of
/// more under one pixel let go of its own, and read again at every event.
final Lru<BitmapTile, Uint8List> _tilesPicked = Lru(
  entryCap: () => math.max(64, _pickedTogether),
  byIdentity: true,
);

/// How many tiles the last pick had to read together.
int _pickedTogether = 0;

Uint8List _readBack(BitmapTile tile) {
  late final Uint8List bytes;
  EngineTileLedger.instance.readEach(BrushFrameKey.noCel, [tile], (view) {
    bytes = Uint8List.fromList(view);
  });
  return bytes;
}

/// Reads those of [tiles] whose bytes are the engine's in one read, for the
/// pick that asks for each of them next: it waits for the GPU once.
///
/// ↩️Each row's tile was read by itself as the walk came to it. 🔬On the
/// main PC, its GPU at rest (2026-12-29): 20 rows 8.7 ms, 50 rows 20.4 ms —
/// read together 2.2 and 4.0. ⛔Not the tiles whose bytes are here: they
/// wait for nothing, and were slower for going through one block.
void _readTogether(Iterable<BitmapTile> tiles) {
  // By the object: linked rows show one cel, and a tile's `==` reads bytes.
  final under = Set<BitmapTile>.identity()..addAll(tiles);
  _pickedTogether = under.length;
  final asked = [
    for (final tile in under)
      if (!tile.hasItsBytesHere && _tilesPicked.use(tile) == null) tile,
  ];
  var at = 0;
  EngineTileLedger.instance.readEach(BrushFrameKey.noCel, asked, (view) {
    _tilesPicked.keep(asked[at], Uint8List.fromList(view));
    at += 1;
  });
}

/// A stack laid up so far, PREMULTIPLIED: its colour and its coverage.
typedef _Stack = ({double r, double g, double b, double coverage});

const _Stack _clear = (r: 0, g: 0, b: 0, coverage: 0);

/// A pixel straight, each of its four on the byte scale.
typedef _Straight = ({double red, double green, double blue, double alpha});

/// [stack] straight — of no colour where nothing covers the pixel.
_Straight _straightOf(_Stack stack) {
  final (:r, :g, :b, :coverage) = stack;
  return coverage <= 0
      ? (red: 0, green: 0, blue: 0, alpha: 0)
      : (
          red: r / coverage,
          green: g / coverage,
          blue: b / coverage,
          alpha: coverage * 255,
        );
}

/// A pixel as it shows: its straight colour, and its alpha byte.
typedef _Shown = ({double red, double green, double blue, int alpha});

/// What [effects] leave of [pixel], which lies under [point] on [paper],
/// their masks cutting it before they run ([pixelThroughChain]) — null
/// where nothing shows.
///
/// ⛔THE CHAIN IS ASKED, clear as the pixel may be: some draw where nothing
/// was (`ChainDraw.drawsAnywhere` — a pattern laid by None or Normal, an
/// alpha lifted off none), and the paint routes show it there. ↩️A pixel with
/// no ink, or none its masks left, was none to pick before its chain was
/// asked, on a row, an adjustment row and the V row alike: the pattern was on
/// the screen and the dropper stood empty over it (card the-eyedropper-reads-
/// what-an-effect-lays-on-clear-paper).
_Shown? _shownThrough(
  List<ResolvedLayerEffect> effects,
  _Straight pixel, {
  required CanvasPoint point,
  required CanvasSize paper,
}) {
  final shown = pixelThroughChain(
    effects,
    on: _pixelAt(point, paper),
    red: pixel.red,
    green: pixel.green,
    blue: pixel.blue,
    alpha: pixel.alpha * maskedShareAt(_masksOn(effects, paper), point),
  );
  return shown.alpha <= 0 ? null : shown;
}

/// What an ADJUSTMENT row makes of [stack] — everything laid up below it —
/// as the paint routes grade its scope: its chain run over the pixel in
/// the chain's order, as a row's own runs ([pixelThroughChain]), and that
/// crossfaded with the pixel by the row's MIX, as the engine lays it
/// (composite_tree_plan.dart).
/// Null when the row filters nothing this walk can answer (hidden, in a
/// hidden folder, mix 0).
///
/// ↩️It folded the chain's colour matrices alone, so a key on an adjustment
/// row picked as if it were not there — the row's own chain had been read
/// in its order since the keys became one (I-132 ⑥), the adjustment's not.
///
/// ⚠️ The row's SCOPE is approximated by "everything accumulated so far",
/// which is this sampler's existing flat-path fidelity: it already ignores
/// group buffers and blend modes. An adjustment inside an isolating folder
/// therefore reads as if it applied to the whole stack below, and one in a
/// folder at less than its whole strength as if that were whole.
_Stack? _throughAdjustment(
  _Stack stack, {
  required CanvasPoint point,
  required Layer adjustment,
  required Cut cut,
  required int frameIndex,
}) {
  final mix = adjustment.opacity.clamp(0.0, 1.0).toDouble();
  if (!adjustment.isVisible || mix <= 0) {
    return null;
  }
  if (!resolveFolderChainAt(
    cut: cut,
    layer: adjustment,
    frameIndex: frameIndex,
  ).visible) {
    return null;
  }
  final effects = effectsOnTheCanvas(cut, adjustment, frameIndex);
  // What its masks leave out is the stack as it is: its mix is theirs.
  final share = mix * maskedShareAt(_masksOn(effects, cut.canvasSize), point);
  final graded = _throughChain(
    stack,
    effects,
    on: _pixelAt(point, cut.canvasSize),
  );
  double mixed(double from, double to) => from + (to - from) * share;
  return (
    r: mixed(stack.r, graded.r),
    g: mixed(stack.g, graded.g),
    b: mixed(stack.b, graded.b),
    coverage: mixed(stack.coverage, graded.coverage),
  );
}

/// [stack] through [effects] in their order ([pixelThroughChain]), their
/// masks not asked.
_Stack _throughChain(
  _Stack stack,
  List<ResolvedLayerEffect> effects, {
  required PixelOfPaper on,
}) {
  if (effects.isEmpty) {
    return stack;
  }
  final (:red, :green, :blue, :alpha) = _straightOf(stack);
  final made = pixelThroughChain(
    effects,
    on: on,
    red: red,
    green: green,
    blue: blue,
    alpha: alpha,
  );
  final coverage = made.alpha / 255;
  return (
    r: made.red * coverage,
    g: made.green * coverage,
    b: made.blue * coverage,
    coverage: coverage,
  );
}

/// The canvas point mapped into [entry]'s ARTWORK space — the inverse of
/// the placement every composite route paints with ([canvasToArtwork], the
/// one inverse). Null when the placement is singular (a zero scale
/// collapses the layer to nothing, so there is no pixel under the pointer).
///
/// R28 #7: posed layers used to be SKIPPED here, which meant any layer
/// carrying a transform — or merely sitting inside a folder that did —
/// contributed nothing and the pick fell through to the paper. That is the
/// "그림이 있는 레이어인데도 뭐든 #EDEDED" report, and it came and went with
/// whether a transform key happened to exist at the time.
CanvasPoint? _artworkPointFor(
  CutFrameCompositeEntry entry,
  CanvasPoint point,
) {
  final placement = entry.placement;
  return placement == null ? point : canvasToArtwork(placement)?.apply(point);
}

/// [entry]'s pixel under [point] as it SHOWS, of its cel's [pixels] —
/// through its pose, with its cel's letters laid (유저 2026-10-06: 「셀의
/// 그림이랑 정확히 동일」) and its own chain run over it ([_shownThrough]).
/// Null where it has none.
_Shown? _shownPixelAt(
  CutFrameCompositeEntry entry,
  CanvasPoint point,
  CelPixels? pixels,
) {
  final artworkPoint = _artworkPointFor(entry, point);
  if (pixels == null || artworkPoint == null) {
    return null;
  }
  final rgba = pixels.at(artworkPoint.x.floor(), artworkPoint.y.floor());
  if (rgba == null) {
    return null;
  }
  double channel(int shift) => ((rgba >> shift) & 0xFF).toDouble();
  return _shownThrough(
    entry.effects,
    (red: channel(24), green: channel(16), blue: channel(8), alpha: channel(0)),
    point: artworkPoint,
    paper: pixels.paper,
  );
}

/// The pixel of [paper] that [point] lies in.
PixelOfPaper _pixelAt(CanvasPoint point, CanvasSize paper) =>
    (paper: paper, x: point.x.floor(), y: point.y.floor());

/// The masks of [effects] on a picture of [paper]'s size.
List<MaskCut> _masksOn(List<ResolvedLayerEffect> effects, CanvasSize paper) =>
    masksOf(effects, paper: paper.canvasRect);

/// [drawing]'s cel as the store has it, its letters laid.
CelPixels _storedCel(BitmapSurface drawing) => (
  paper: drawing.canvasSize,
  shows: drawing.showsSomethingNow,
  at: (x, y) => surfacePixelRgba(celSurfaceWithTextsLaid(drawing), x, y),
);

/// [cel] as a pick reads it: the one picture it holds as [pictureOf] has it,
/// or its layers' laid together a pixel at a time, as they are laid
/// ([_pixelOver]).
CelPixels? _celAsShown(
  Frame cel,
  CelPixels? Function(PictureId picture) pictureOf,
) {
  if (cel.layers.isPlain) {
    return pictureOf(PictureId.first(cel.id));
  }
  final pictures = {
    for (final number in celLayersShown(cel.layers))
      number: ?pictureOf(PictureId.at(cel.id, number)),
  };
  if (pictures.isEmpty) {
    return null;
  }
  final nodes = celLaidAlone(cel.layers, paintedPlain);
  final paper = pictures.values.first.paper;
  return (
    paper: paper,
    shows: pictures.values.any((picture) => picture.shows),
    at: (x, y) => _rgbaOf(
      nodes.fold(
        _clear,
        (under, node) => _pixelOver(
          under,
          node,
          (layer) => _throughChain(
            _over(_clear, pictures[layer.number]?.at(x, y) ?? 0, 1),
            layer.paint.effects,
            on: (paper: paper, x: x, y: y),
          ),
          on: (paper: paper, x: x, y: y),
        ),
      ),
    ),
  );
}

/// [stack] with the pixel [rgba] laid over it at [strength].
_Stack _over(_Stack stack, int rgba, double strength) {
  final alpha = (rgba & 0xFF) / 255 * strength;
  double laid(double under, int shift) =>
      ((rgba >> shift) & 0xFF) * alpha + under * (1 - alpha);
  return (
    r: laid(stack.r, 24),
    g: laid(stack.g, 16),
    b: laid(stack.b, 8),
    coverage: alpha + stack.coverage * (1 - alpha),
  );
}

/// [over] laid over [under] at [strength].
_Stack _stackOver(_Stack under, _Stack over, double strength) {
  final left = 1 - over.coverage * strength;
  return (
    r: over.r * strength + under.r * left,
    g: over.g * strength + under.g * left,
    b: over.b * strength + under.b * left,
    coverage: over.coverage * strength + under.coverage * left,
  );
}

/// [stack] as a straight RGBA pixel.
int _rgbaOf(_Stack stack) {
  final (:red, :green, :blue, :alpha) = _straightOf(stack);
  int byte(double value) => value.round().clamp(0, 255);
  return byte(red) << 24 | byte(green) << 16 | byte(blue) << 8 | byte(alpha);
}

/// [under] with [node] of a cel's layers laid over it at the pixel [on],
/// each layer's as [pixelOf] has it, in its colour — a clip by its base's
/// alpha ([CompositeClip]).
///
/// ⚠️In the normal blend, whatever its own is: this sampler's flat fidelity
/// for a row's blend too ([sampleCompositeColor]).
_Stack _pixelOver(
  _Stack under,
  CompositeNode<CelLayerAlone> node,
  _Stack Function(CelLayerAlone layer) pixelOf, {
  required PixelOfPaper on,
}) {
  _Stack together(List<CompositeNode<CelLayerAlone>> nodes) => nodes.fold(
    _clear,
    (under, node) => _pixelOver(under, node, pixelOf, on: on),
  );
  switch (node) {
    case CompositeLeaf(:final payload):
      return _stackOver(
        under,
        pixelOf(payload),
        payload.paint.opacity,
      );
    case CompositeGroup(:final children, :final opacity, :final effects):
      return _stackOver(
        under,
        _throughChain(together(children), effects, on: on),
        opacity,
      );
    // In normal alone, mixed with what lies below is laid over it.
    case CompositePassing(:final members, :final opacity):
      return _stackOver(under, together(members), opacity);
    case CompositeBackdropBlend(:final backdrop, :final source):
      return _pixelOver(
        _stackOver(under, together(backdrop), 1),
        source,
        pixelOf,
        on: on,
      );
    case CompositeClip(:final base, :final scope, :final opacity):
      final cutBy = together([base]);
      final over = together(scope);
      final left = 1 - over.coverage;
      return _stackOver(under, (
        r: over.r * cutBy.coverage + cutBy.r * left,
        g: over.g * cutBy.coverage + cutBy.g * left,
        b: over.b * cutBy.coverage + cutBy.b * left,
        coverage: cutBy.coverage,
      ), opacity);
    case CompositeOpaque():
      final (:r, :g, :b, :coverage) = together(node.children);
      return coverage <= 0
          ? under
          : (r: r / coverage, g: g / coverage, b: b / coverage, coverage: 1);
    // A cel's layers wear no chain, matte or number of their own.
    case CompositeAdjustment() ||
        CompositeMatte() ||
        CompositeCelNumber() ||
        CompositeReadsRows():
      return under;
  }
}

/// The tile [_storedCel] of [drawing] reads for a pick at [point] of its
/// artwork — null where it reads none.
BitmapTile? _storedTileUnder(BitmapSurface? drawing, CanvasPoint? point) =>
    drawing == null || point == null || !drawing.showsSomethingNow
    ? null
    : _tileUnder(
        celSurfaceWithTextsLaid(drawing),
        point.x.floor(),
        point.y.floor(),
      );

/// The pixels of an entry's cel, its letters laid — null where it has none,
/// or is blank ([CelPixels]).
typedef _CelPixelsOf = CelPixels? Function(CutFrameCompositeEntry entry);

/// How much of [point] [cutBy] covers, 0…1 — their pixels' alpha laid
/// together, each what its mattes leave of it: where a row clipped to them
/// shows ([flatClipOf]).
double _coverageAt(
  List<CutFrameCompositeEntry> cutBy,
  CanvasPoint point,
  _CelPixelsOf pixelsOf, {
  required double Function(Layer row) leftOf,
}) {
  var covered = 0.0;
  for (final entry in cutBy) {
    final alphaByte = _shownPixelAt(entry, point, pixelsOf(entry))?.alpha;
    if (alphaByte != null) {
      final alpha = alphaByte / 255.0 * leftOf(entry.layer);
      covered = alpha + covered * (1 - alpha);
    }
  }
  return covered;
}

/// How much [mattes] leave of a row at [point], 0…1 ([flatMattesOf]): what
/// each draws there laid together at its rows' strength, read as it cuts —
/// its coverage, or how bright that is — as the engine reads it
/// (composite.wgsl's STEP_CLOSE_MATTE).
double _leftByMattes(
  List<({List<CutFrameCompositeEntry> drawn, MatteReading by})> mattes,
  CanvasPoint point,
  _CelPixelsOf pixelsOf,
) {
  var left = 1.0;
  for (final (:drawn, :by) in mattes) {
    var covered = 0.0;
    var bright = 0.0;
    for (final entry in drawn) {
      final shown = _shownPixelAt(entry, point, pixelsOf(entry));
      if (shown == null) {
        continue;
      }
      final alpha = shown.alpha / 255.0 * entry.opacity;
      final light =
          luminanceOf(shown.red, shown.green, shown.blue) / 255.0 * alpha;
      covered = alpha + covered * (1 - alpha);
      bright = light + bright * (1 - alpha);
    }
    final cut = by.byLuminance ? bright : covered;
    left *= by.inverted ? 1 - cut : cut;
  }
  return left;
}

/// Samples the color at [point] (P5 eyedropper); returns opaque ARGB, or
/// null where the visible picture has nothing to pick.
///
/// [source] picks the reference (R28 #6) — the layers [layersReadBy]
/// answers, the fill's answer too: `display` blends the shared composite
/// visit's entries bottom-up with each entry's effective opacity, with no
/// paper under them (I-163-Q6), `layer` reads [activeLayerId]'s FINISHED
/// pixels alone (its own chain applied; transparent artwork reads as the
/// paper beneath, which is what Photoshop's "current layer" does once there
/// is nothing to pick). Either way a POSED layer samples through the
/// inverse of its pose, so the pick matches what the screen shows. A cel
/// the canvas holds something open over is read as [held] answers.
///
/// [overTheCut] is the V row's chain at the frame, laid over the cut's
/// finished picture as every route that draws a cut lays it
/// (`underTheCutsFx`): on what the rows made, before any paper, and none of
/// it on a row read alone — it is the V row's.
///
/// Works in every section and on every layer kind by construction: a row
/// with no artwork simply contributes nothing (an SE row read alone picks
/// the canvas color, which is the behaviour the user described).
int? sampleCompositeColor({
  required Cut cut,
  required int frameIndex,
  required PictureSurfaceResolver surfaceResolver,
  required CanvasPoint point,
  int paperColor = canvasPaperColor,
  CanvasReadSource source = CanvasReadSource.display,
  LayerId? activeLayerId,
  HeldCels? held,
  List<ResolvedLayerEffect> overTheCut = const [],
}) {
  final drawings = <(LayerId, PictureId), BitmapSurface?>{};
  BitmapSurface? drawingOf(Layer row, PictureId picture) =>
      drawings.putIfAbsent(
        (row.id, picture),
        () => surfaceResolver(row, picture),
      );
  CelPixels? pixelsOf(CutFrameCompositeEntry entry) {
    final cel = _celAsShown(
      entry.frame,
      (picture) =>
          held?.call(entry.layer.id, picture) ??
          switch (drawingOf(entry.layer, picture)) {
            null => null,
            final drawing => _storedCel(drawing),
          },
    );
    return cel != null && cel.shows ? cel : null;
  }

  final read = layersReadBy(source, activeLayerId);
  final entries = resolveCutFrameCompositeEntries(
    cut: cut,
    frameIndex: frameIndex,
  );
  _readTogether([
    for (final entry in entries)
      if (read == null || read.contains(entry.layer.id))
        for (final number in celLayersShown(entry.frame.layers))
          if (PictureId.at(entry.frame.id, number) case final picture
              when held?.call(entry.layer.id, picture) == null)
            ?_storedTileUnder(
              drawingOf(entry.layer, picture),
              _artworkPointFor(entry, point),
            ),
  ]);
  // The LAYER STACK accumulates on its own, PREMULTIPLIED, with its own
  // coverage — the paper, for a read that has one, joins once at the end.
  //
  // ★ It used to start at the paper, which made an adjustment row compute
  // `filter(stack over paper)` while every paint route computes
  // `filter(stack) over paper` (the adjustment's saveLayer wraps the scope;
  // the background is drawn outside it). The two agree only where the stack
  // is fully opaque, so a grade over a half-covered cel — or over nothing
  // at all — read a colour no route would ever paint.
  //
  // None till a row that draws is met, wherever it does: over nothing at
  // all no adjustment and no V row's chain is laid, over what is clear here
  // each is.
  _Stack? stack;

  final entryByLayerId = {for (final entry in entries) entry.layer.id: entry};

  // What a row's mattes leave of it here, in the whole picture — each is
  // another row, as a clip's base is (below).
  double leftOf(Layer row) => _leftByMattes(
    flatMattesOf(cut: cut, layer: row, frameIndex: frameIndex),
    point,
    pixelsOf,
  );

  // Walked in STACK order so the R6 effects land where they do on screen:
  // a row's own chain filters its pixel before it blends, and an
  // ADJUSTMENT row (which resolves no entry of its own) filters everything
  // accumulated below it.
  //
  // COLOUR only. A blur is a spatial filter — it answers "what colour is
  // at this point" by reading its neighbours, which a one-pixel byte walk
  // cannot do — so a blurred picture samples as its unblurred self. Same
  // class of honest gap as this sampler's blend modes and group buffers,
  // and named here so it is not mistaken for a bug.
  for (final layer in cut.layers) {
    if (layer.kind.filtersBelow) {
      // "Pick from the current layer" is the what-ink-is-this mode: it
      // reads the row as DRAWN and no adjustment applies to it. Any read
      // narrower than everything visible is that: an adjustment is another
      // row, and only the whole picture has it.
      if (read != null) {
        continue;
      }
      // No row under it = nothing to grade, which is exactly when the
      // composite tree emits no adjustment node either.
      if (stack case final below?) {
        stack =
            _throughAdjustment(
              below,
              point: point,
              adjustment: layer,
              cut: cut,
              frameIndex: frameIndex,
            ) ??
            below;
      }
      continue;
    }
    final entry = entryByLayerId[layer.id];
    if (entry == null) {
      continue;
    }
    if (read != null && !read.contains(entry.layer.id)) {
      continue;
    }
    // ★THE ROW'S OWN CHAIN APPLIES IN BOTH MODES — 유저 2026-08-27:
    // 「레이어의 완성본 픽셀을 스포이드 찍도록 하고싶어. 그러니 fx가 싫으면
    // fx끄고 스포이드 찍도록」. The layer mode used to read the ink AS DRAWN,
    // which meant the dropper could hand back a colour that is nowhere on
    // screen. What separates the two modes is WHOSE pixels are read, not
    // whether they are finished: an ADJUSTMENT row is a different row and
    // still stays out of the layer mode (above).
    //
    // The row's own chain filters its pixel BEFORE its opacity meets the
    // stack — the same order the paint routes use.
    final pixels = pixelsOf(entry);
    if (pixels == null) {
      continue;
    }
    final (:r, :g, :b, :coverage) = stack ??= _clear;
    final shown = _shownPixelAt(entry, point, pixels);
    if (shown == null) {
      continue;
    }
    final (red: sourceR, green: sourceG, blue: sourceB, alpha: alphaByte) =
        shown;
    // A row that clips to the layer below shows where its base is, at the
    // base's strength (I-92) — in the whole picture. The base is another
    // row, so a read of one row reads it as drawn, as with an adjustment.
    final clip = read != null
        ? null
        : flatClipOf(
            cut: cut,
            layer: layer,
            frameIndex: frameIndex,
            entries: entries,
          );
    final cutTo = clip == null
        ? 1.0
        : _coverageAt(clip.cutBy, point, pixelsOf, leftOf: leftOf) *
              clip.strength;
    final matted = read != null ? 1.0 : leftOf(layer);
    final alpha = alphaByte / 255.0 * entry.opacity * cutTo * matted;
    if (alpha <= 0) {
      continue;
    }
    // Premultiplied src-over, coverage tracked alongside.
    stack = (
      r: sourceR * alpha + r * (1 - alpha),
      g: sourceG * alpha + g * (1 - alpha),
      b: sourceB * alpha + b * (1 - alpha),
      coverage: alpha + coverage * (1 - alpha),
    );
  }
  // 🗣️I-163-Q6 (유저 2026-11-05): 「지금 합성에서 종이만 뺀다」 — the visible
  // picture is read as this composite with the paper left out: where nothing
  // is laid up there is no colour to pick, and a part-covered pixel picks
  // its ink's own colour. ⛔The question was the display read's alone
  // (I-163-Q4 · Q5 · Q6): the layer read keeps the paper under it.
  if (read == null) {
    final shown = stack == null
        ? null
        : _shownThrough(
            overTheCut,
            _straightOf(stack),
            point: point,
            paper: cut.canvasSize,
          );
    return shown == null ? null : _opaque(shown.red, shown.green, shown.blue);
  }
  // The paper joins LAST, under the graded stack — the order the routes
  // paint in.
  final (:r, :g, :b, :coverage) = stack ?? _clear;
  return _opaque(
    r + argbRed(paperColor) * (1 - coverage),
    g + argbGreen(paperColor) * (1 - coverage),
    b + argbBlue(paperColor) * (1 - coverage),
  );
}

/// The opaque ARGB of channels on the byte scale.
int _opaque(double red, double green, double blue) => argbOf(
  red: red.round().clamp(0, 255),
  green: green.round().clamp(0, 255),
  blue: blue.round().clamp(0, 255),
);
