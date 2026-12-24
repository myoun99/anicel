import 'dart:typed_data';

import 'package:gpu_engine/gpu_engine.dart';

import '../core/argb_channels.dart';
import '../models/bitmap_surface.dart';
import '../models/bitmap_tile.dart';
import '../models/brush_blend_mode.dart';
import '../models/brush_dab.dart';
import '../models/brush_dab_sequence.dart';
import '../models/brush_stamp_image.dart';
import '../models/dirty_region.dart';
import '../models/dirty_tile_set.dart';
import '../models/placed_tile.dart';
import '../models/tile_coord.dart';
import '../models/tiles_covering.dart';
import '../native/app_gpu_engine.dart';
import '../native/engine_stamp_pictures.dart';
import '../native/engine_tile_ledger.dart';
import 'brush_stroke_landing.dart';
import 'brush_stroke_blend.dart';
import 'selection_clip.dart';

class BrushSurfaceMaterialization {
  const BrushSurfaceMaterialization({
    required this.surface,
    required this.dirtyTiles,
  });

  final BitmapSurface surface;
  final DirtyTileSet dirtyTiles;

  bool get hasChanges => dirtyTiles.isNotEmpty;
}

/// Rasterizes [sequence] onto [surface] and returns the updated surface plus
/// the tiles it changed: the engine lays it ([_materializedOnEngine]), and
/// a surface off its grid is refused ([drawnByTheEngineAlone]).
///
/// ⛔A worker has no engine to ask, and what would come back are tiles of a
/// pool no other isolate reads: a vector layer an import draws plans its
/// strokes on a worker and lays them on the isolate that has the engine
/// (`clipVectorTiles`). ↩️Till 2026-11-12 it drew them on the worker, as
/// the small grids were drawn — the last road that way had in the app.
///
/// 🚨★★★A STAMP IN A SELECTION LANDS UNDER THE SELECTION'S MASK (2026-11-14,
/// board `a-selection-mask-is-built-on-the-cpu-at-every-move`): [selection]
/// cuts each stamp of [sequence] where it lands — the stamp's own picture
/// laid under [SelectionClip.maskOnEngine], the mask a stroke under the
/// same clip lands under. ↩️Every road cut its stamps on the CPU before
/// they came here — a mask and a copy of the picture at each.
///
/// ⛔Stamps only: a stroke of brush dabs under a selection lands by its
/// stroke ([strokeLandedOn]) or as one buffer
/// ([compositeStrokePixelsOntoBitmapSurface]), and nothing hands one here.
BrushSurfaceMaterialization materializeBrushDabSequenceOnBitmapSurface({
  required BitmapSurface surface,
  required BrushDabSequence sequence,
  SelectionClip? selection,
}) {
  if (selection != null && sequence.dabs.any((dab) => dab.stamp == null)) {
    throw ArgumentError.value(
      selection,
      'selection',
      'cuts stamps; a brush dab lands under a selection by its stroke',
    );
  }
  drawnByTheEngineAlone(surface.tileSize);
  return _materializedOnEngine(surface, sequence, selection);
}

/// [materializeBrushDabSequenceOnBitmapSurface] of one stamp, [dab]'s, with
/// no wait for the GPU: asked now, over [surface]'s tiles as the engine
/// holds them now, and answered once the GPU has said what each tile
/// became ([EngineTileLedger.landOnceTold]). [unput] is called where the
/// tiles it answered with were not put after all: the surface is
/// forgotten there.
///
/// 🗣️opening-a-transform-box-holds-the-ui-over-half-a-second (브러시/렌더링
/// 2026-11-20): a box at rest cuts its cels ahead of the press — a cel's
/// hole, its float — and each waited for the GPU on the UI's thread, 🔬4
/// to 18 ms a turn and 31 to 63 with the GPU's queue full (공통, S5_BA cut
/// 352, 메인 PC 테스트 VM). What is made ahead waits for nothing.
///
/// ⚠️NOT A SECOND WAY TO THE PIXELS: the stamp is asked as the waited road
/// asks it ([_StampLanding]), laid as it lays it ([_layingOf]) and by the
/// kernel it is laid by, and what lands is made of as it makes of it
/// ([_placedOf]). The engine's door alone differs — `GpuStampLanding.
/// finished` for `land` —, and that the two say the same of every tile is
/// held there (rust/src/kernels/dab/finished_tests.rs) and here
/// (a_stamp_laid_once_told_is_the_stamp_laid_waited_test.dart).
Future<BrushSurfaceMaterialization> materializeStampOnceTold({
  required BitmapSurface surface,
  required BrushDab dab,
  SelectionClip? selection,
  required void Function() unput,
}) => materializeStampsOnceTold(
  surface: surface,
  dabs: [dab],
  selection: selection,
  unput: unput,
);

/// [materializeBrushDabSequenceOnBitmapSurface] of a run of stamps,
/// [dabs]', with no wait for the GPU: each laid as
/// [materializeStampOnceTold] lays one, over what the one before it left —
/// as the waited road lays a run of stamps ([_materializedOnEngine]), a
/// lift's landing being its hole and then its piece. [unput] is called
/// where the tiles of any of them were not put after all.
///
/// 🗣️card an-edit-of-a-full-cel-takes-a-long-turn-on-the-ui-thread
/// (2026-12-05, the matrix card the-ui-isolate-still-waits-for-the-gpu-in-
/// places W1②): a confirm's landings, worked out ahead of its step, each
/// stood a turn of the UI isolate for the GPU.
Future<BrushSurfaceMaterialization> materializeStampsOnceTold({
  required BitmapSurface surface,
  required List<BrushDab> dabs,
  SelectionClip? selection,
  required void Function() unput,
}) async {
  drawnByTheEngineAlone(surface.tileSize);
  final landed = _LandedSoFar(surface);
  for (final dab in dabs) {
    final stamp = dab.stamp;
    if (stamp == null) {
      throw ArgumentError.value(dab, 'dab', 'is no stamp');
    }
    landed.put(
      await _stampOnceTold(
        landed.surface,
        _layingOf(dab, stamp),
        selection,
        unput,
      ),
    );
  }
  return landed.materialized;
}

/// [_stampOnEngine] with no wait for the GPU: the tiles a stamp laid as
/// [laying] says leaves of [surface] ([materializeStampOnceTold]).
Future<List<PlacedTile>> _stampOnceTold(
  BitmapSurface surface,
  _Laying laying,
  SelectionClip? selection,
  void Function() unput,
) async =>
    // A box at rest cutting ahead, a confirm worked out ahead, a ghost on
    // its way up: no hand's landing.
    await _StampLanding.of(
      surface,
      laying,
      selection,
      ofTheHand: false,
    )?.laidOnceTold(unput) ??
    const [];

/// The landing a stamp laid on [surface] as [laying] says makes, under
/// [within]'s mask where there is one, and the tiles it asks — laid by
/// either door: waited ([laid], [_stampOnEngine]) or told
/// ([laidOnceTold], [_stampOnceTold]).
final class _StampLanding {
  _StampLanding._(
    this._again,
    this._coords,
    this._asks,
    this._tileSize,
    this._ofOneColour,
  );

  /// Null where nothing of the stamp can land ([_stampClip]).
  static _StampLanding? of(
    BitmapSurface surface,
    _Laying laying,
    SelectionClip? within, {
    required bool ofTheHand,
  }) {
    final clip = _stampClip(surface, laying.landing, within);
    if (clip == null) {
      return null;
    }
    final tileSize = surface.tileSize;
    final leaves = within == null ? laying.leaves : null;
    final coords = <TileCoord>[];
    final asks = <TileAsk>[];
    final ofOneColour = <PlacedTile>[];
    for (final span in tileSpansOf(clip, tileSize: tileSize)) {
      final coord = span.coord;
      final under = surface.tileAt(coord);
      final whole =
          span.rightExclusive - span.left == tileSize &&
          span.bottomExclusive - span.top == tileSize;
      if (leaves == null || !whole) {
        coords.add(coord);
        asks.add((column: coord.x, row: coord.y, under: under));
        continue;
      }
      final left = BitmapTile.ofOneColour(size: tileSize, word: leaves);
      final same = under == null
          ? leaves == 0
          : identical(under.pixelsKey, left.pixelsKey);
      if (!same) {
        ofOneColour.add((coord: coord, tile: left));
      }
    }
    return _StampLanding._(
      StampLandsAgain._(
        laying.lays,
        clip,
        within,
        laid: laying.laid,
        ofTheHand: ofTheHand,
      ),
      coords,
      asks,
      tileSize,
      ofOneColour,
    );
  }

  final StampLandsAgain _again;
  final List<TileCoord> _coords;
  final List<TileAsk> _asks;
  final int _tileSize;

  /// The tiles it covers whole in one colour ([_Laying]'s `leaves`), with
  /// nothing asked of the engine.
  final List<PlacedTile> _ofOneColour;

  /// The tiles it leaves, each tile's answer read in the call.
  List<PlacedTile> laid() => [
    ..._ofOneColour,
    if (_asks.isNotEmpty)
      ..._placedOf(_coords, _again._land(_asks, kept: true), _tileSize),
  ];

  /// The tiles it leaves, with no wait for the GPU.
  Future<List<PlacedTile>> laidOnceTold(void Function() unput) async => [
    ..._ofOneColour,
    if (_asks.isNotEmpty)
      ..._placedOf(
        _coords,
        await _again._landOnceTold(_asks, unput: unput),
        _tileSize,
      ),
  ];
}

/// [surface] with [tiles] put on it, and the tiles they change: what one
/// landing leaves of a surface.
BrushSurfaceMaterialization _materialized(
  BitmapSurface surface,
  List<PlacedTile> tiles,
) => (_LandedSoFar(surface)..put(tiles)).materialized;

/// What landings leave of a surface, each laid on what the one before it
/// left: the surface so far, and every tile they changed.
final class _LandedSoFar {
  _LandedSoFar(this.surface);

  BitmapSurface surface;
  final _changed = <TileCoord>{};

  void put(List<PlacedTile> tiles) {
    if (tiles.isNotEmpty) {
      surface = surface.putMaterializedTiles(tiles);
      _changed.addAll(tiles.map((tile) => tile.coord));
    }
  }

  BrushSurfaceMaterialization get materialized {
    final coords = _changed.toList()..sort(TileCoord.compareRowMajor);
    return BrushSurfaceMaterialization(
      surface: surface,
      dirtyTiles: coords.isEmpty ? DirtyTileSet.empty() : DirtyTileSet(coords),
    );
  }
}

/// [sequence] laid on [surface] by the engine (flip lane ⓒ), in its order:
/// a run of brush dabs piled and laid as one stroke, each stamp by itself —
/// a lift's landing means what it says only dab by dab —, under
/// [selection]'s mask where there is one. What each lands on is what the
/// one before it left. A tile a landing emptied is DROPPED rather than
/// stored — see [BitmapSurface.putMaterializedTiles].
///
/// ⚠️[DirtyTileSet] still names a dropped coordinate, and has to: its one
/// consumer is [CacheInvalidationPlan.fromDirtyTiles], and a coordinate
/// whose tile just went away is exactly one whose cached picture must go
/// with it.
BrushSurfaceMaterialization _materializedOnEngine(
  BitmapSurface surface,
  BrushDabSequence sequence,
  SelectionClip? selection,
) {
  final landed = _LandedSoFar(surface);
  final dabs = sequence.dabs;
  var at = 0;
  while (at < dabs.length) {
    final first = dabs[at];
    final stamp = first.stamp;
    if (stamp != null) {
      at += 1;
      landed.put(_stampDabOnEngine(landed.surface, first, stamp, selection));
      continue;
    }
    var end = at + 1;
    while (end < dabs.length &&
        dabs[end].stamp == null &&
        dabs[end].erase == first.erase) {
      end += 1;
    }
    landed.put(
      strokeLandedOn(landed.surface, BrushDabSequence(dabs.getRange(at, end))),
    );
    at = end;
  }
  return landed.materialized;
}

/// [dab]'s [stamp] laid on [surface] by the engine, under [selection]'s
/// mask where there is one: a picture, or a mask under its paint
/// ([EngineStampPictures.madeOfMask]).
List<PlacedTile> _stampDabOnEngine(
  BitmapSurface surface,
  BrushDab dab,
  BrushStampImage stamp,
  SelectionClip? selection,
) {
  return _stampOnEngine(surface, _layingOf(dab, stamp), selection);
}

/// A stroke of ONE stamp — [stroke]'s — laid on [surface] in [blendMode]
/// under the ceiling the stroke's opacity puts on it
/// ([strokeOpacityCoverage]), under [selection]'s mask where there is one:
/// a blend that takes the whole stroke as one buffer (BB-1 · F-12) takes
/// this one's, which IS its stamp's picture — laid by the engine in the
/// mode, as any stroke's buffer is ([compositeStrokePixelsOntoBitmapSurface]).
///
/// 🔬card whole-canvas-pixel-verbs-are-slow-on-a-5000-canvas (2026-12-04,
/// the desktop's VM): 픽셀 아래 붙여넣기 of a 5000² board over a drawn cel
/// piled the stamp on an empty surface first, read that back to the CPU a
/// tile at a time — 1,600 reads, 2.0 s of its 2.1–3.0 s ahead — and handed
/// the bytes up again to lay them.
BrushSurfaceMaterialization stampInItsModeOnBitmapSurface({
  required BitmapSurface surface,
  required BrushDabSequence stroke,
  required BrushBlendMode blendMode,
  SelectionClip? selection,
}) {
  drawnByTheEngineAlone(surface.tileSize);
  final tiles = _stampOnEngine(
    surface,
    _inItsMode(stroke, blendMode),
    selection,
  );
  return _materialized(surface, tiles);
}

/// One stamp at full strength a road with no wait lays: [dab] on [surface]
/// in [blendMode], within [selection] ([stampPieceOnceTold]).
typedef StampPiece = ({
  BitmapSurface surface,
  BrushDab dab,
  BrushBlendMode blendMode,
  SelectionClip? selection,
});

/// [piece] laid with no wait for the GPU on the road the commit lays it by
/// — in its mode where its blend takes the whole stroke
/// ([stampInItsModeOnBitmapSurface]), the materialize where it does not
/// ([materializeStampOnceTold]): asked now, answered once the GPU has said
/// what each tile became. [unput] as there.
///
/// 🗣️the-stamp-cursor-rebuilds-on-every-hover-move-Q1 = a (유저
/// 2026-12-10): 「한 프레임 늦게 따라가도 된다 — 앱이 안 멈춤」 — the stamp's
/// ghost waits for no GPU, laid in its mode or not.
Future<BrushSurfaceMaterialization> stampPieceOnceTold(
  StampPiece piece, {
  required void Function() unput,
}) async {
  final (:surface, :dab, :blendMode, :selection) = piece;
  if (!blendMode.blendsTheWholeStroke) {
    return materializeStampOnceTold(
      surface: surface,
      dab: dab,
      selection: selection,
      unput: unput,
    );
  }
  drawnByTheEngineAlone(surface.tileSize);
  final tiles = await _stampOnceTold(
    surface,
    _inItsMode(BrushDabSequence([dab]), blendMode),
    selection,
    unput,
  );
  return _materialized(surface, tiles);
}

/// How [stroke]'s one stamp is laid in [blendMode], under the ceiling its
/// opacity puts on it ([stampInItsModeOnBitmapSurface]).
_Laying _inItsMode(BrushDabSequence stroke, BrushBlendMode blendMode) {
  final dab = stroke.dabs.single;
  return _layingOf(
    dab,
    dab.stamp!,
    blendMode: blendMode,
    ceiling: strokeOpacityCoverage(stroke.opacity),
  );
}

/// Where a stamp lands, how the engine lays it over the `clip` of that it
/// is handed, under the `mask` it is handed if any — and the stamp whose
/// picture it lays, where it lays one (`StampLandsAgain.again`). `leaves`
/// is what each tile it covers whole becomes, whatever lay there: every
/// pixel this word ([BitmapTile.ofOneColour]) — null where that is the
/// engine's to say.
typedef _Laying = ({
  DirtyRegion landing,
  _Lays Function(DirtyRegion clip, GpuMask? mask) lays,
  BrushStampImage? laid,
  int? leaves,
});

/// What a stamp made as [ofMask] says, laid at [opacity] (65535 whole) in
/// [blendMode], leaves of every pixel it covers whole ([_Laying]): nothing
/// where it erases, its colour where it lays one in normal — null for the
/// rest, a gradient's, a blend's or a part's.
///
/// 🗣️F-747 (유저 2026-12-24: 「서너배 느린건 개선해야할사항」): a fill nothing
/// closes covers a pasteboard nine times its canvas, and nearly every tile
/// of it was laid by the GPU, read for what it became and held in the pool
/// as 64 KB of one colour. ↩️Till then a fill's every tile was.
int? _leavesWhole(
  StampOfMask ofMask, {
  required int opacity,
  required BrushBlendMode blendMode,
  required bool erase,
}) {
  if (!ofMask.everywhere || opacity != 65535) {
    return null;
  }
  return switch ((ofMask.paint, blendMode)) {
    _ when erase => 0,
    (GpuColour(:final argb), BrushBlendMode.color) =>
      argbAsRgbWord(argb) | 0xFF000000,
    _ => null,
  };
}

/// Where [dab]'s [stamp] lands, and how the engine lays it over the
/// `clip` of that it is handed, under the `mask` it is handed if any: a
/// picture, or a mask under its paint — in [blendMode], at its opacity
/// under [ceiling] (0–255).
_Laying _layingOf(
  BrushDab dab,
  BrushStampImage stamp, {
  BrushBlendMode blendMode = BrushBlendMode.color,
  int ceiling = 255,
}) {
  final landing = stamp.landingRect(dab.center);
  final opacity = (dab.opacity * (ceiling / 255) * 65535).round();
  final mode = engineBlendModeOf(blendMode, erase: dab.erase);
  final ofMask = EngineStampPictures.madeOfMask(stamp);
  return (
    landing: landing,
    lays: (clip, mask) => ofMask == null
        ? _picture((
            picture: EngineStampPictures.of(stamp),
            landing: landing,
            clip: clip,
            opacity: opacity,
            mode: mode,
            mask: mask,
          ))
        : _ofMask(
            ofMask,
            opacity: opacity,
            mode: mode,
            mask: mask,
          ),
    // A mask lays no picture of its own: its mask is its owner's — a
    // selection's —, made again on the next engine by what lays it again
    // there and let go of once laid (`EngineSelectionMasks.layingAgain`).
    // ↩️Till 2026-12-01 one made there was kept with its clip, lest a
    // second landing of the same erase make it again: 🔬154.1 MB after a
    // loss (masks-made-again-after-a-loss-stay-with-the-historys-region).
    laid: ofMask == null ? stamp : null,
    leaves: ofMask == null
        ? null
        : _leavesWhole(
            ofMask,
            opacity: opacity,
            blendMode: blendMode,
            erase: dab.erase,
          ),
  );
}

/// How the engine lays a stamp on the tiles asked, by either of its
/// doors: [waited] for, each tile's answer read in the call
/// ([EngineTileLedger.land]), or finished with no wait and [told]
/// ([EngineTileLedger.landOnceTold]).
typedef _Lays = ({LandedBy waited, FinishedBy told});

/// A stamp over [laying]'s landing, what the pasteboard's wall leaves of
/// it — a selection dropped past the stage's edge keeps its pixels there —,
/// laid on [surface] as [laying] says for that `clip`, under [within]'s
/// mask where there is one: the tiles it changes, a blank one where none
/// is left. How it lays is asked only where something of the stamp can
/// land.
List<PlacedTile> _stampOnEngine(
  BitmapSurface surface,
  _Laying laying,
  SelectionClip? within,
) =>
    _StampLanding.of(surface, laying, within, ofTheHand: true)?.laid() ??
    const [];

/// A stamp's landing — [_lays]'s, over the [_clip] of it the pasteboard's
/// wall leaves, under [_within]'s mask where there is one — and that very
/// landing made again ([LandsAgain]) on the engine the app stands on once
/// the one it was made on is gone: a paste's, a box's, a fill's, a
/// selection's erase, a text's, a stroke's buffer.
///
/// 🗣️유저 2026-11-21 (cel-originals-are-held-twice-in-ram-and-on-the-gpu-Q4):
/// 「Q2 대로 끝까지 — 기록이 있는 타일은 RAM 사본을 안 만든다」 · 「최대한
/// 사본안만드는게 중요」. What it holds is what the landing was made of and
/// nothing of an engine's: [_lays] asks the engine the app has at each call
/// for the stamp's picture — made there as the last one made it
/// (`EngineStampPictures` — a lift's, a carry's, a mesh's), or its mask's
/// coverage (`EngineSelectionMasks.keptFor` — a fill's), or handed up from
/// its bytes —, and the selection's mask is made there as this one's was.
/// ⚖️What it keeps alive beside: a stamp whose bytes are here (a paste's, a
/// text's, a stroke's buffer) as long as the tiles it stands for — the
/// bytes of its landing's box, where their copies were those of every tile
/// it changed, each whole. ↩️Till 2026-11-26 a rest copied each.
final class StampLandsAgain implements LandsAgain {
  StampLandsAgain._(
    this._lays,
    this._clip,
    this._within, {
    BrushStampImage? laid,
    required bool ofTheHand,
  }) : _laid = laid,
       _ofTheHand = ofTheHand;

  final _Lays Function(DirtyRegion clip, GpuMask? mask) _lays;
  final DirtyRegion _clip;
  final SelectionClip? _within;

  /// The stamp whose picture [_lays] lays, where it lays one — let go of
  /// once laid again ([again]).
  final BrushStampImage? _laid;

  /// Whether a hand at work landed it ([EngineTileLedger.land]).
  final bool _ofTheHand;

  /// The landing of [asks], each over the tile it names, waited for — this
  /// kept with each tile it makes where [kept].
  List<LandedTile> _land(List<TileAsk> asks, {required bool kept}) =>
      EngineTileLedger.instance.land(
        asks,
        by: _lays(_clip, _within?.maskOnEngine()).waited,
        ofTheHand: _ofTheHand,
        tellsInk: true,
        again: kept ? this : null,
      );

  /// [_land] with no wait for the GPU ([EngineTileLedger.landOnceTold]).
  Future<List<LandedTile>> _landOnceTold(
    List<TileAsk> asks, {
    required void Function() unput,
  }) => EngineTileLedger.instance.landOnceTold(
    asks,
    by: _lays(_clip, _within?.maskOnEngine()).told,
    unput: unput,
    again: this,
  );

  /// The landing laid again on the next engine — and the pictures it made
  /// there to lay it let go of once laid ([EngineStampPictures.letGo]).
  ///
  /// 🗣️a-transform-box-that-ended-keeps-its-mask-and-pictures-alive ⓑ
  /// (브러시/렌더링 2026-12-01 07:57 ④): a warp made again makes its lift
  /// again too, and both sit on the next engine as the confirm's did on
  /// its own — kept, a device lost once brings the 1.7 GB back for as long
  /// as the tiles wait to come here. What lays the stamp again after this
  /// makes it again, a value lost only with a device.
  @override
  List<LandedTile> again(List<TileAsk> asks) {
    final landed = _land(asks, kept: false);
    if (_laid case final laid?) {
      EngineStampPictures.letGo(laid);
    }
    return landed;
  }

  /// The stamp it lays, where it lays one, as much of it as is here
  /// ([EngineStampPictures.bytesHere] — asked without reading its bytes).
  /// ⏳Not the selection that cut it ([_within]): what that holds here is
  /// the selection's to say (selection_clip.dart), and says nothing yet.
  @override
  void countHeld(void Function(Object what, int bytes) count) {
    if (_laid case final stamp?) {
      count(stamp, EngineStampPictures.bytesHere(stamp));
    }
  }
}

/// What of a stamp over [landing] can land on [surface]: the part of it the
/// pasteboard's wall leaves — null where that is nothing, or where [within]
/// covers none of it.
DirtyRegion? _stampClip(
  BitmapSurface surface,
  DirtyRegion landing,
  SelectionClip? within,
) {
  final clip = landing.intersection(surface.pasteboard.region);
  return clip != null && (within?.mayCover(clip) ?? true) ? clip : null;
}

/// [surface] with each tile of it that pen-up handed over, once told what it
/// is ([EngineTileLedger.toldOf]), put as a compared landing would have put
/// it ([EngineTileLedger.toldInPlaceOf], [_placedOf]'s answers): the tile it
/// landed on where told the same as that, none where told no ink is left
/// ([BitmapSurface.putMaterializedTiles]) — the same pixels, held by what the
/// cel held before the stroke or by nothing — with where it put them. Null
/// where no tile of it was told either.
///
/// 🗣️관제 2026-11-24 (card the-start-of-every-stroke-stalls-on-the-galaxy-
/// tab ③-1): 「Same → 원래 객체 · Cleared → 버림」 — the cel's picture taken
/// in place of the one it was told of where the cel and its history alone
/// hold it (`BrushFrameEditingCoordinator.takeToldTidied`).
({BitmapSurface surface, DirtyTileSet tiles})? toldTidied(
  BitmapSurface surface,
) {
  final ledger = EngineTileLedger.instance;
  final put = <PlacedTile>[
    for (final MapEntry(key: coord, value: tile) in surface.tiles.entries)
      if (ledger.toldInPlaceOf(tile) case final told?)
        (coord: coord, tile: told),
  ];
  if (put.isEmpty) {
    return null;
  }
  return (
    surface: surface.putMaterializedTiles(put),
    tiles: DirtyTileSet([for (final one in put) one.coord]),
  );
}

/// The tiles a compared landing changed, each at its place among
/// [coords]: the one that [landed], a blank one where none is left.
List<PlacedTile> _placedOf(
  List<TileCoord> coords,
  List<LandedTile> landed,
  int tileSize,
) => [
  for (var at = 0; at < landed.length; at += 1)
    if (landed[at].change != GpuChange.same)
      (
        coord: coords[at],
        tile: landed[at].tile ?? BitmapTile.blank(size: tileSize),
      ),
];

/// A [picture], its top-left pixel at [landing]'s, what of it lies within
/// [clip], as it is laid: at [opacity] (65535 whole) in [mode], under
/// [mask] if any.
typedef _PictureLaid = ({
  GpuStampPicture picture,
  DirtyRegion landing,
  DirtyRegion clip,
  int opacity,
  int mode,
  GpuMask? mask,
});

/// [clip] as the engine takes it: (left, top, right, bottom).
(int, int, int, int) _withinOf(DirtyRegion clip) =>
    (clip.left, clip.top, clip.rightExclusive, clip.bottomExclusive);

/// [laid] as the engine lays it, by either of its doors.
_Lays _picture(_PictureLaid laid) => (
  waited: (pool, cel, asked) => appGpuStampLanding.land(
    appGpuComposite,
    pool,
    cel,
    laid.picture,
    left: laid.landing.left,
    top: laid.landing.top,
    within: _withinOf(laid.clip),
    asks: asked,
    opacity: laid.opacity,
    mode: laid.mode,
    mask: laid.mask,
  ),
  told: (pool, asked) => appGpuStampLanding.finished(
    appGpuComposite,
    pool,
    laid.picture,
    left: laid.landing.left,
    top: laid.landing.top,
    within: _withinOf(laid.clip),
    asks: asked,
    opacity: laid.opacity,
    mode: laid.mode,
    mask: laid.mask,
  ),
);

/// [laid] put on its way, with no wait for the engine's turn and nothing
/// told of what it made (`GpuStampLanding.landOnItsWay`); [unput] is
/// called where it was not put.
LandedBy _pictureOnItsWay(_PictureLaid laid, void Function() unput) =>
    (pool, cel, asked) => appGpuStampLanding.landOnItsWay(
      appGpuComposite,
      pool,
      cel,
      laid.picture,
      left: laid.landing.left,
      top: laid.landing.top,
      within: _withinOf(laid.clip),
      asks: asked,
      opacity: laid.opacity,
      mode: laid.mode,
      mask: laid.mask,
      unput: unput,
    );

/// A stamp [made] of a mask ([EngineStampPictures.ofMask]) — its box made
/// to the wall — as the engine lays it under its paint at [opacity] (65535
/// whole) in [mode], under [mask] if any.
_Lays _ofMask(
  StampOfMask made, {
  required int opacity,
  required int mode,
  required GpuMask? mask,
}) {
  final coverage = made.coverage();
  return (
    waited: (pool, cel, asked) => appGpuStampLanding.landMask(
      appGpuComposite,
      pool,
      cel,
      coverage,
      paint: made.paint,
      whole: made.whole,
      asks: asked,
      opacity: opacity,
      mode: mode,
      mask: mask,
    ),
    told: (pool, asked) => appGpuStampLanding.finishedMask(
      appGpuComposite,
      pool,
      coverage,
      paint: made.paint,
      whole: made.whole,
      asks: asked,
      opacity: opacity,
      mode: mode,
      mask: mask,
    ),
  );
}

/// A stamp where it lies on a cel: its top-left pixel at ([left], [top]).
typedef PlacedStamp = ({BrushStampImage stamp, int left, int top});

/// [at]'s stamp laid at full strength on [unders] — tiles of [grid]'s cel
/// at their coordinates, null where it has none — as a picture stamped
/// there lands ([compositeStrokePixelsOntoBitmapSurface]): what each
/// becomes, the very tile where no byte of it changed, null where nothing
/// is left.
///
/// ⚠️Only [unders]' coordinates are laid, however many more the stamp
/// reaches: a caller that already knows what the others become (the texts'
/// pairs of tiles, cel_text_laying.dart) would otherwise have them laid a
/// second time over what they became.
///
/// Where [unput] is given, the stamp is PUT ON ITS WAY, as a stroke's step
/// is (`GpuStroke.landOnItsWay`): no wait for the GPU, so nothing is told
/// of what it made — each coordinate becomes a tile of its own, one no
/// byte of which changed too, and its ink is for who asked to say
/// ([BitmapTile.toldInk]) — and [unput] is called where it was not put
/// after all. Laid again on the next engine as the other is
/// ([StampLandsAgain]).
///
/// ↩️Till 2026-12-19 every plate of a cel's texts waited for the GPU —
/// under the pen a tile at a time, and at the first build after each
/// commit and undo (card the-ui-isolate-still-waits-for-the-gpu-in-places)
/// —, and a hand's preview of a landing asked a door told later (H108),
/// which answers no build: it has no tile to show till the GPU has said.
Map<TileCoord, BitmapTile?> stampLaidOver(
  BitmapSurface grid,
  PlacedStamp at, {
  required Map<TileCoord, BitmapTile?> unders,
  void Function()? unput,
}) {
  final over = _stampOver(grid, at, unders);
  if (over == null) {
    return {...unders};
  }
  final (:lands, :onItsWay, :asks) = over;
  return _placedOver(
    unders,
    unput == null
        ? lands._land(asks, kept: true)
        : EngineTileLedger.instance.land(
            asks,
            by: onItsWay(unput),
            // As [_stampOver]'s: a picture made as its frame is.
            ofTheHand: false,
            again: lands,
          ),
  );
}

/// What [stampLaidOver] asks of the engine: [at]'s stamp as a picture
/// stamped there lands, over the part of it the pasteboard's wall leaves,
/// on each of [unders]' coordinates — null where none of it is left.
({
  StampLandsAgain lands,
  LandedBy Function(void Function() unput) onItsWay,
  List<TileAsk> asks,
})?
_stampOver(
  BitmapSurface grid,
  PlacedStamp at,
  Map<TileCoord, BitmapTile?> unders,
) {
  final (:stamp, :left, :top) = at;
  final landing = DirtyRegion(
    left: left,
    top: top,
    rightExclusive: left + stamp.width,
    bottomExclusive: top + stamp.height,
  );
  drawnByTheEngineAlone(grid.tileSize);
  final clip = landing.intersection(grid.pasteboard.region);
  if (clip == null) {
    return null;
  }
  _PictureLaid laidIn(DirtyRegion clip, GpuMask? mask) => (
    picture: EngineStampPictures.of(stamp),
    landing: landing,
    clip: clip,
    opacity: 65535,
    mode: engineBlendModeOf(BrushBlendMode.color, erase: false),
    mask: mask,
  );
  return (
    onItsWay: (unput) => _pictureOnItsWay(laidIn(clip, null), unput),
    lands: StampLandsAgain._(
      (clip, mask) => _picture(laidIn(clip, mask)),
      clip,
      null,
      laid: stamp,
      // A cel's texts laid: a picture made as its frame is, no hand's.
      ofTheHand: false,
    ),
    asks: [
      for (final MapEntry(key: coord, value: under) in unders.entries)
        (column: coord.x, row: coord.y, under: under),
    ],
  );
}

/// What each of [unders] became under a landing that [landed] answers, in
/// their order: the very tile where no byte of it changed, null where
/// nothing is left.
Map<TileCoord, BitmapTile?> _placedOver(
  Map<TileCoord, BitmapTile?> unders,
  List<LandedTile> landed,
) => {
  for (final (at, MapEntry(key: coord, value: under))
      in unders.entries.indexed)
    coord: landed[at].change == GpuChange.same ? under : landed[at].tile,
};

/// Composites a pre-rasterized straight-alpha stroke buffer onto [surface]
/// within [bounds].
///
/// [strokePixels] is BOUNDS-LOCAL: row-major with stride = the bounds
/// width, exactly what `BrushLiveStrokeRasterizer.strokePixelsWithinBounds`
/// materializes — its size scales with the stroke, never the canvas.
///
/// This is the pen-up fast path: the interactive view piles the stroke up
/// on its own buffer while the pointer moves (`BrushLiveStrokeRasterizer`,
/// the dab kernels [materializeBrushDabSequenceOnBitmapSurface] runs), so
/// commit is one source-over pass of the finished stroke over the existing
/// artwork — removing the commit hiccup for long dense strokes. The
/// composited pixels are exactly the stroke the user watched being drawn.
///
/// ⚠️It is also the ONLY way a stroke of brush dabs lands: one re-derived
/// from its dabs is piled up on an empty surface first and comes through
/// here (`brushCommitResultForBrushDabSequenceOnBitmapSurface`). The same
/// dabs laid on the artwork one by one reach the same sum but round after
/// every dab, a level away over paint.
///
/// ↩️R21: off the engine's grid it was one synthetic stamp dab through the
/// materializer, a brush blend computed here first (BB-1); that grid is
/// refused now ([drawnByTheEngineAlone]).
///
/// [selection] cuts it as [materializeBrushDabSequenceOnBitmapSurface] cuts
/// a stamp: under the clip's mask.
BrushSurfaceMaterialization compositeStrokePixelsOntoBitmapSurface({
  required BitmapSurface surface,
  required Uint8List strokePixels,
  required DirtyRegion bounds,
  bool erase = false,
  BrushBlendMode blendMode = BrushBlendMode.color,
  SelectionClip? selection,
}) {
  final width = bounds.rightExclusive - bounds.left;
  final height = bounds.bottomExclusive - bounds.top;
  if (width <= 0 || height <= 0) {
    return BrushSurfaceMaterialization(
      surface: surface,
      dirtyTiles: DirtyTileSet.empty(),
    );
  }
  drawnByTheEngineAlone(surface.tileSize);
  // One landing whatever the blend: the engine lays the stroke's picture
  // in its mode.
  final tiles = _stampOnEngine(
    surface,
    (
      landing: bounds,
      lays: (clip, mask) => _picture((
        picture: GpuStampPicture(appGpuEngine, strokePixels, width, height),
        landing: bounds,
        clip: clip,
        opacity: 65535,
        mode: engineBlendModeOf(blendMode, erase: erase),
        mask: mask,
      )),
      laid: null,
      leaves: null,
    ),
    selection,
  );
  return _materialized(surface, tiles);
}
