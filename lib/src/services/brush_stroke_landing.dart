import 'dart:math' as math;

import '../models/bitmap_surface.dart';
import '../models/brush_blend_mode.dart';
import '../models/brush_dab.dart';
import '../models/brush_dab_sequence.dart';
import '../models/placed_tile.dart';
import 'brush_dab_tip_geometry.dart';
import 'brush_live_stroke_rasterizer.dart';
import 'selection_clip.dart';
import 'step_aside.dart';

/// 🚨★★★A STROKE THAT HAS NOTHING BUT ITS DABS IS LAID BY THE ONE RASTERIZER
/// THAT SHOWS A STROKE: [stroke]'s dabs piled as the live stroke piles them
/// (`BrushLiveStrokeRasterizer`) and laid once over [surface] — the cel as
/// it stands now — capped by the stroke's opacity and by [selection]
/// exactly as a live stroke is, erasing where its dabs erase. So what lands
/// is what a pen drawing the same dabs would have shown.
///
/// I-75: a BLUR stroke re-derived from its dabs — the commit when the cel
/// moved under its promotion, a selection's cut of it, 확정 laying it on
/// another cel. A blur has no stroke buffer to composite
/// (`BrushBlurPicture`): what it lands is the cel it found, rewritten dab by
/// dab, so the only way to land what the user watched is this one.
///
/// A run of brush dabs the engine lays (flip lane ⓒ,
/// `materializeBrushDabSequenceOnBitmapSurface` on the app's grid) comes
/// through here too, and — over turns, [strokeLandedOverTurns] — each
/// stroke of a vector layer an import draws (`clipVectorTiles`), at the
/// stroke's own opacity. ↩️Till 2026-11-12 the
/// blur had this to itself and the engine's run a copy with no ceiling and
/// no selection; the import's would have been the third.
///
/// And every stroke of brush dabs re-derived at its commit, laid in its
/// [mode] — the blend a pen-up lays it in (card a-rederived-stroke-reads-
/// back-each-tile-and-uploads-a-stamp, 2026-12-09). ↩️Those were piled on an
/// empty surface, read back to the CPU a tile at a time, capped there and
/// handed up again to be laid a second time: 2.5–3.4 times this one door.
///
/// The tiles that differ from [surface]; none when the stroke moved nothing.
List<PlacedTile> strokeLandedOn(
  BitmapSurface surface,
  BrushDabSequence stroke, {
  SelectionClip? selection,
  BrushBlendMode mode = BrushBlendMode.color,
}) {
  final laying = _StrokeLaying(surface, stroke, selection, mode);
  try {
    laying.pileTo(stroke.length);
    return laying.landed();
  } finally {
    laying.clear();
  }
}

/// [strokeLandedOn] of a stroke laid with no pen: its tips made first
/// ([_tipsMadeOverTurns]), its dabs piled [_pilesOfATurn] at a time, a turn
/// of this isolate's apart, and its landing told what it changed — the GPU
/// waited for by nobody here
/// ([BrushLiveStrokeRasterizer.changedStrokeTilesOnceTold]).
///
/// 🔬card clip-vector-import-draws-with-the-c-brush (main PC, a vector
/// layer of 194 strokes on 2340 × 1654, 2026-12-17): landed with
/// [strokeLandedOn], a stroke of 2,000–3,400 dabs held this isolate 13–31
/// ms in one turn — its piles 6–16 ms, its landing, which waited for the
/// GPU to make them, 8–16. ↩️Till 2026-12-29 the piles alone were waited
/// for off this isolate, and the landing was compared on it: 2–5 ms there,
/// for its own work — but it waits for whatever else the engine was handed
/// by then, and a .clip's layers are drawn several at once: half of what
/// the Surface Pro 11's screen still stood while one opened (card
/// opening-a-clip-stalls-the-ui-at-its-two-ends).
Future<List<PlacedTile>> strokeLandedOverTurns(
  BitmapSurface surface,
  BrushDabSequence stroke,
) async {
  await _tipsMadeOverTurns(stroke.dabs);
  final laying = _StrokeLaying(surface, stroke, null, BrushBlendMode.color);
  try {
    for (var piled = 0; piled < stroke.length;) {
      if (piled > 0) {
        await stepAside();
      }
      piled = laying.pileTo(math.min(piled + _pilesOfATurn, stroke.length));
    }
    return await laying.landedOnceTold();
  } finally {
    laying.clear();
  }
}

/// The dabs [strokeLandedOverTurns] piles in one turn: some 2 ms of this
/// isolate's on the main PC, where a stroke's 2,000–3,400 took 6–16 —
/// their tips made ([_tipsMadeOverTurns]): what a [TurnOfWork] takes.
const _pilesOfATurn = 512;

/// [dabs]' tips made ([brushDabTipGeometry]) before one of them is piled,
/// a turn's work ([TurnOfWork]) at a time.
///
/// 🔬A tip's tables are made the first time its size is laid
/// ([RoundTipProfile]), and a stroke laid with no pen can reach a new size
/// at every dab: a brush's swatch, its pressure rising from nothing and
/// falling back (card brush-previews-read-their-tips-on-the-cpu, main PC,
/// 2026-12-17) — Brush Pen's 129 dabs held this isolate 11–21 ms in the
/// turn that piled them, all but 1–2 ms of it tables, a small circle's
/// (≤ 5 px, read by area) 0.2–1 ms each and a larger one's some 4 µs.
/// Made here, the piles find every one made.
Future<void> _tipsMadeOverTurns(List<BrushDab> dabs) async {
  final turn = TurnOfWork();
  for (final dab in dabs) {
    if (turn.isSpent) {
      await stepAside();
      turn.anew();
    }
    brushDabTipGeometry(dab);
  }
}

/// [stroke] laid over [surface] by the rasterizer that shows a stroke: its
/// dabs piled, then laid once — the one laying both doors take.
final class _StrokeLaying {
  _StrokeLaying(
    this._surface,
    this._stroke,
    SelectionClip? selection,
    this._mode,
  ) : _rasterizer =
          BrushLiveStrokeRasterizer(
              pasteboard: _surface.pasteboard,
              tileSize: _surface.tileSize,
            )
            ..selectionClip = selection
            ..strokeOpacity = _stroke.opacity {
    if (_stroke.firstOrNull?.rewritesTheCel ?? false) {
      _rasterizer.rewrites(_surface);
    }
  }

  final BitmapSurface _surface;
  final BrushDabSequence _stroke;
  final BrushBlendMode _mode;
  final BrushLiveStrokeRasterizer _rasterizer;

  /// Piles the stroke's dabs up to [end], from where it got to; answers
  /// [end].
  int pileTo(int end) {
    final dabs = _stroke.dabs;
    _rasterizer.blendFrom(end == dabs.length ? dabs : dabs.sublist(0, end));
    return end;
  }

  /// The tiles that differ from the surface, the stroke laid once.
  List<PlacedTile> landed() => _placed(
    _rasterizer.changedStrokeTiles(
      base: _surface,
      mode: _mode,
      erase: _erases,
      dabs: _stroke.dabs,
    ),
  );

  /// [landed], the GPU waited for by nobody here.
  Future<List<PlacedTile>> landedOnceTold() async => _placed(
    await _rasterizer.changedStrokeTilesOnceTold(
      base: _surface,
      mode: _mode,
      erase: _erases,
      dabs: _stroke.dabs,
    ),
  );

  // A stroke is homogeneous: every dab shares the tool's erase mode. Read
  // by no blur, nor is its mode: it lays no colour to blend or erase.
  bool get _erases => _stroke.firstOrNull?.erase ?? false;

  static List<PlacedTile> _placed(List<PromotedStrokeTile> changed) => [
    for (final PromotedStrokeTile(:coord, :tile) in changed)
      (coord: coord, tile: tile),
  ];

  void clear() => _rasterizer.clear();
}
