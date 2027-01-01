import '../models/brush_blend_mode.dart';
import '../models/brush_dab.dart';
import '../models/brush_frame_key.dart';
import '../models/layer_id.dart';
import '../models/pasteboard_bounds.dart';
import 'brush_frame_editing_coordinator.dart';
import 'cache_invalidation_executor.dart';
import 'canvas_selection.dart' show SelectionMaskOptions;
import 'canvas_selection_region.dart';
import 'cel_pixel_region.dart' show regionInArtworkSpace;
import 'commands/brush_lift_move_history_command.dart';
import 'layer_pose_matrix.dart' show LayerPlacement;
import 'selection_clip.dart';

/// WHERE a held picture lands: the cels a press names, where each of their
/// rows stands on the canvas, and the selection it lands through.
///
/// Read at the press, all of it at once — the range, the marquee and its
/// softness all move under an open panel.
class PieceGround {
  const PieceGround({
    required this.cels,
    required this.placementOf,
    this.selection,
    this.options = SelectionMaskOptions.none,
  });

  /// The cels the ladder names: a frame range's whole block, or the cel you
  /// stand on. ⚠️As the ladder spells them — it may name one physical cel
  /// twice, and the door is what keys them ([pieceDabs]).
  final List<BrushFrameKey> cels;

  /// Where a cel's row stands on the canvas — null for an unplaced row.
  final LayerPlacement? Function(BrushFrameKey key) placementOf;

  /// The selection as it is drawn on the CANVAS, or null with none: the
  /// piece then lands whole (「선택 있으면 그 영역, 없으면 전체」).
  final CanvasSelectionRegion? selection;

  /// The selection's softness — 확장 · 페더 · AA (유저 2026-09-09 「선택의 aa
  /// 따르게」).
  final SelectionMaskOptions options;

  /// This ground on the one physical cel [cel] alone: the ladder's keys
  /// that name it, in the ladder's order, as [canonicalKeyOf] reads a key —
  /// the reading the door keys a cel by ([pieceDabs]). What the cut tool's
  /// ghost shows of the cel on screen, and what a stamp drag shows there as
  /// it is laid.
  PieceGround on(
    BrushFrameKey cel,
    BrushFrameKey Function(BrushFrameKey key) canonicalKeyOf,
  ) => PieceGround(
    cels: [
      for (final key in cels)
        if (canonicalKeyOf(key) == cel) key,
    ],
    placementOf: placementOf,
    selection: selection,
    options: options,
  );
}

/// The picture as the cel [key] takes it, its row standing at [placement],
/// in that row's own artwork — a paste hands each cel the piece that is its,
/// a stamp pressed on the canvas restates its press on each row. Null where
/// it cannot take it.
///
/// ⚠️Hand back the SAME dab wherever the answer is the same: the door cuts
/// one dab through one outline once, however many cels take it.
typedef PieceOnTheRow =
    BrushDab? Function(LayerPlacement? placement, BrushFrameKey key);

/// WHAT lands: the picture, how it composites, and what the step is called.
class PieceStamp {
  PieceStamp({
    required PieceOnTheRow onTheRow,
    required this.blend,
    required this.description,
  }) : laid = [onTheRow];

  /// The picture laid as many times as a drag laid it, in the order it was
  /// laid ([laid]).
  const PieceStamp.along({
    required this.laid,
    required this.blend,
    required this.description,
  });

  /// Every time the picture is laid, first to last — once for a paste and a
  /// press, once a stamp for a drag. A cel takes all of them as ONE landing,
  /// as a stroke's dabs are one (a-stamp-drag-undoes-a-stamp-at-a-time).
  final List<PieceOnTheRow> laid;

  /// The ORDER it lands in: `color` over what the cel holds, `behind` under
  /// it (위/아래 = 합성순서, 유저 08-10) — or any other mode a stamp wears;
  /// `erase` clears with the picture.
  final BrushBlendMode blend;

  final String description;
}

/// One cel's share of a landing: the dabs as they land there, the selection
/// they land through there, if there is one, and the step that lands them.
typedef PieceLanding = ({
  List<BrushDab> dabs,
  SelectionClip? within,
  BrushLiftMoveHistoryCommand landing,
});

/// One cel's answer from the door, before anything lands: the key that
/// answered for the cel, the dabs as they land there and the selection they
/// land through there ([pieceDabs]).
typedef PieceDab = ({
  BrushFrameKey key,
  List<BrushDab> dabs,
  SelectionClip? within,
});

/// 🚨★★★**THE PIECE DOOR** — a held picture, landed on every cel a press
/// names. 픽셀 위 / 아래 붙여넣기 (I-55), and the cut tool's stamp by all three
/// of its roads: a press on the canvas, a drag, and 원래 위치에 붙여넣기.
///
/// 🗣️F-293 (유저 2026-10-05): 「잘라내기도구의 스탬프, 여러 프레임 선택해서
/// 여러프레임 붙여넣을수있도록. **색편집의 픽셀붙여넣기랑 법 통일**」 · 「선택
/// 범위로 선택한채로 커서로 붙여넣거나, 원래 위치에 붙여넣기나 동일하게」.
/// 🗣️I-28-paste-in-place-Q1 (유저 2026-10-01): 「같은 문으로 — 범위 전부 ·
/// 페더 따름」.
///
/// ↩️The stamp used to be a STROKE: it went down the pen's funnel, which
/// names the cel you stand on by construction and cuts through a selection's
/// hard outline. So one outline meant two edges and one range meant two
/// sets of cels, by which button held the picture.
///
/// The law, the paste's (유저 08-12 · 10-01):
/// - **every cel the ladder names** — a range's whole block or the cel you
///   stand on, a blank cel too (「변형도구처럼 여러 프레임 선택해서 동시
///   붙여넣기 가능」), and no cel is made (C6);
/// - **one landing per PHYSICAL cel** (C5: 「같은게 두개인곳에 붙여넣으면
///   한번만 발리도록」) — keyed the way everything that lands on cels keys
///   them, `frameStore.canonicalKeyOf`, which resolves links: a linked row
///   is a window onto another's cel, so a range can name one cel under two
///   keys. The first row whose reading leaves something of the piece
///   answers for the cel — stack order is the tiebreak, as it is for a
///   transform's landings;
/// - **through the selection when there is one**, each cel reading it on its
///   own row and at its softness;
/// - **one undo**: the caller folds what comes back into one step. Each cel
///   lands through the transform's multi-cel door
///   ([BrushLiftMoveHistoryCommand]) — one cel or a whole range, the same
///   code answers (절대명령 2).
///
/// Keyed by the physical cel, in the ladder's order. Empty when nothing
/// lands — no cel named, or the selection leaves nothing of the piece.
Map<BrushFrameKey, PieceLanding> pieceLandings({
  required BrushFrameEditingCoordinator coordinator,
  required PieceGround ground,
  required PieceStamp stamp,
  CacheInvalidationSink? cacheInvalidationSink,
}) {
  final answers = pieceDabs(
    coordinator: coordinator,
    ground: ground,
    stamp: stamp,
  );
  return {
    for (final MapEntry(key: cel, value: answer) in answers.entries)
      cel: (
        dabs: answer.dabs,
        within: answer.within,
        landing: BrushLiftMoveHistoryCommand(
          coordinator: coordinator,
          frameKey: answer.key,
          landingDabs: answer.dabs,
          landingSelection: answer.within,
          blendMode: stamp.blend,
          description: stamp.description,
          // Without a sink the canvas keeps the old composite until you
          // leave the frame — the pixels change and every cache serves what
          // it had.
          cacheInvalidationSink: cacheInvalidationSink,
        ),
      ),
  };
}

/// THE LADDER WALKED BY THE PHYSICAL CEL: each of [keys] in order, with the
/// cel it is ([celOf]) — save one whose cel has [landed] already. Linked
/// rows are windows onto one bank, so a ladder can name one cel under two
/// row keys, and a cel lands once.
///
/// ⚠️LAZY: [landed] is asked as the walk reaches each key, so its caller
/// lands each before it asks for the next — a cel that landed nothing is
/// asked again by its next key.
///
/// ⛔ONE WALK for every road a range lands by: the paste's ([pieceDabs]),
/// the transform's confirm (`_ConfirmRange._rangeRows`) and the nudge's
/// (`SelectionNudge`, I-200) — the third asker merged the three.
Iterable<({int index, BrushFrameKey key, BrushFrameKey cel})> keysByTheirCel(
  Iterable<BrushFrameKey> keys, {
  required BrushFrameKey Function(BrushFrameKey key) celOf,
  required bool Function(BrushFrameKey cel) landed,
}) sync* {
  for (final (index, key) in keys.indexed) {
    final cel = celOf(key);
    if (!landed(cel)) {
      yield (index: index, key: key, cel: cel);
    }
  }
}

/// The door's answer, cel by cel, before anything lands — the law above
/// ([pieceLandings]) and the one loop that keeps it: what a landing lands,
/// and what the cut tool's stamp shows of the cel on screen before a click
/// (brush-fidelity-Q9: the ghost is what lands, so it asks here rather
/// than answering for the cel itself). The ghost asks for the cel on
/// screen alone ([PieceGround.on]).
Map<BrushFrameKey, PieceDab> pieceDabs({
  required BrushFrameEditingCoordinator coordinator,
  required PieceGround ground,
  required PieceStamp stamp,
}) {
  final store = coordinator.frameStore;
  final through = _SelectionOnTheRows(
    ground,
    // Every surface the coordinator writes stops at this wall.
    coordinator.sessionStore.pasteboard,
  );
  final answered = <BrushFrameKey, PieceDab>{};
  // 🚨ONE LANDING PER PHYSICAL CEL, AND THE MAP IS WHAT SAYS SO — the form a
  // transform's landings keep (`landingsPerCel`); 유저's word for this door
  // is 「변형도구처럼」.
  //
  // ↩️A set of the cels ASKED stood beside the map (the paste's older form:
  // the first key answered for its cel whether or not it landed anything).
  // Two mechanisms for one invariant: a mutant deleted the set's skip with
  // every pin green, the map folding the cel anyway (2026-10-06).
  for (final (:key, :cel, index: _) in keysByTheirCel(
    ground.cels,
    celOf: store.canonicalKeyOf,
    landed: answered.containsKey,
  )) {
    final placement = ground.placementOf(key);
    final dabs = <BrushDab>[];
    SelectionClip? within;
    for (final onTheRow in stamp.laid) {
      final whole = onTheRow(placement, key);
      final inside = whole == null
          ? null
          : through.cut(whole, row: key.layerId, placement: placement);
      if (inside == null) {
        continue;
      }
      // 🚨ERASE rides a flag on the DAB ([BrushDab.underBlend] says why);
      // every road a piece lands by passes this line.
      dabs.add(inside.dab.underBlend(stamp.blend));
      // A row's selection is the row's ([_SelectionOnTheRows]), whichever
      // of the laid pictures reads it.
      within ??= inside.within;
    }
    if (dabs.isEmpty) {
      continue;
    }
    answered[cel] = (key: key, dabs: dabs, within: within);
  }
  return answered;
}

/// The selection as each row shows it: a clip per distinct outline, which
/// the engine cuts the piece by where it lands
/// ([BrushLiftMoveHistoryCommand.landingSelection]).
///
/// A range is mostly one row, and rows are mostly unplaced: every plain row
/// shares one clip, so a feathered marquee over twenty-four cels has its
/// mask made once ([SelectionClip.maskOnEngine]). ↩️Till 2026-11-14 the
/// piece was cut here on the CPU, once per distinct outline
/// (`clipStampDabToSelection`) — a mask and a copy of the piece each.
///
/// ⛔One per asking of the door, dropped with it. ↩️The stamp's ghost kept
/// one across a hover (brush-fidelity-Q9): it read the marquee at the
/// softness and the placements of the hover's first asking.
class _SelectionOnTheRows {
  _SelectionOnTheRows(this._ground, this._wall);

  final PieceGround _ground;
  final PasteboardWall _wall;

  /// A row's placement is the row's, whichever of its cels asks.
  final _ofRow = <LayerId, SelectionClip?>{};

  /// [dab] and the selection it lands through as the row at [placement]
  /// shows it — no selection with nothing selected; null where the
  /// selection reaches none of it ([SelectionClip.mayCover]).
  ///
  /// ⚠️Null no longer says that the selection leaves nothing of [dab]'s ink
  /// — only that it reaches none of its pixels: a piece whose ink all lies
  /// outside a selection its box meets lands nothing, and its landing
  /// changes no tile.
  ({BrushDab dab, SelectionClip? within})? cut(
    BrushDab dab, {
    required LayerId row,
    required LayerPlacement? placement,
  }) {
    final selection = _ground.selection;
    if (selection == null) {
      return (dab: dab, within: null);
    }
    final clip = _ofRow.putIfAbsent(row, () {
      // Drawn on the canvas, read in the row's own artwork: a posed row
      // draws its pixels somewhere else than the marquee was drawn.
      final onTheRow = regionInArtworkSpace(
        region: selection,
        placement: placement,
      );
      return onTheRow == null
          ? null
          : SelectionClip.of(onTheRow, wall: _wall, options: _ground.options);
    });
    if (clip == null || !clip.mayCover(dab.stamp!.landingRect(dab.center))) {
      return null;
    }
    return (dab: dab, within: clip);
  }
}
