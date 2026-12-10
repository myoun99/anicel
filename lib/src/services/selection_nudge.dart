import '../models/bitmap_surface.dart';
import '../models/brush_dab.dart';
import '../models/brush_frame_key.dart';
import 'brush_frame_editing_coordinator.dart';
import 'cache_invalidation_executor.dart';
import 'canvas_selection.dart' show SelectionMaskOptions, carryStampDab;
import 'canvas_selection_region.dart';
import 'cel_pixel_region.dart' show regionInArtworkSpace;
import 'commands/brush_lift_move_history_command.dart';
import 'guide_geometry.dart' show GuideTransform;
import 'layer_pose_matrix.dart' show LayerPlacement;
import 'piece_landing.dart' show PieceGround, keysByTheirCel;
import 'selection_lift.dart' show buildSelectionLiftDabs;
import 'selection_placement.dart';

/// 🚨THE NUDGE (I-200) — the picture inside the marquee slid one pixel, on
/// every cel the press names, as one undo.
///
/// 🗣️I-200-Q2 (유저 2026-12-08, through 관제): 「창처럼 — 개미행렬 안에서만
/// 그림이 미끄러진다」. The marquee is a WINDOW, and it stays where it is:
/// inside it the cel shows its own picture moved by [by], outside it
/// nothing changes. A line that crosses the ants is cut there, and the
/// line a slide leaves behind takes what lay just outside the window. ⛔No
/// float: each press lands at once.
///
/// It is the transform's confirm moved by [by], cel by cel
/// (`_ConfirmRange._workRow`): the move's lift ([buildSelectionLiftDabs]),
/// its erase, and its stamp carried across the canvas ([carryStampDab])
/// and laid as one landing ([BrushLiftMoveHistoryCommand]). One thing
/// differs, and it is the window: the stamp is lifted from the marquee
/// moved BACK by [by], so that, moved on by [by], it covers the marquee and
/// no more — through the same mask, at the same softness, as the erase it
/// lands over.
///
/// 🗣️I-200-Q3 = A (유저 2026-12-09, through 관제): 「지금처럼(변형 확정과
/// 같은 합성)」 — on a feathered marquee the edge thins a little with each
/// press, as it does under a paste, a colour edit and a transform's
/// confirm: the slide follows the feather as they do.
///
/// A posed row reads the marquee in its own artwork, both of it, and its
/// stamp crosses onto the canvas to move and back, as a range row's does
/// ([stampOnCanvas] · [stampInArtwork]).
///
/// The ground is the paste's reading of the press ([PieceGround]) — the
/// ladder's cels, each row's placement, the marquee and its softness — and
/// a cel the ladder names twice lands once, keyed by the physical cel as
/// the piece door keys it (`pieceDabs`). A cel the slide changes nothing
/// of — nothing in the window, nothing beside it to take in — lands
/// nothing; with no marquee, nothing lands at all.
Map<BrushFrameKey, BrushLiftMoveHistoryCommand> selectionNudgeLandings({
  required BrushFrameEditingCoordinator coordinator,
  required PieceGround ground,
  required ({int dx, int dy}) by,
  CacheInvalidationSink? cacheInvalidationSink,
}) {
  final window = ground.selection;
  if (window == null) {
    return const {};
  }
  final slide = _Slide(window, by, ground.options);
  final press = _nextNudgeId();
  final store = coordinator.frameStore;
  final landings = <BrushFrameKey, BrushLiftMoveHistoryCommand>{};
  for (final (:index, :key, :cel) in keysByTheirCel(
    ground.cels,
    celOf: store.canonicalKeyOf,
    landed: landings.containsKey,
  )) {
    final dabs = slide.on(
      coordinator.currentSurfaceOf(key),
      placement: ground.placementOf(key),
      liftId: '$press-$index',
    );
    if (dabs.isEmpty) {
      continue;
    }
    landings[cel] = BrushLiftMoveHistoryCommand(
      coordinator: coordinator,
      frameKey: key,
      landingDabs: dabs,
      description: 'Nudge selection',
      // Without a sink the canvas keeps the old composite until you leave
      // the frame — the pixels change and every cache serves what it had.
      cacheInvalidationSink: cacheInvalidationSink,
    );
  }
  return landings;
}

/// One press's slide — the marquee it slides inside ([window]), how far
/// ([by]) and the mask it reads the marquee through ([options]) — the same
/// on every cel the press lands on.
final class _Slide {
  _Slide(this.window, this.by, this.options)
    : source = window.translated(
        dx: -by.dx.toDouble(),
        dy: -by.dy.toDouble(),
      );

  final CanvasSelectionRegion window;
  final ({int dx, int dy}) by;
  final SelectionMaskOptions options;

  /// The [window] moved back by [by]: what the slide carries into it.
  final CanvasSelectionRegion source;

  /// What the slide lays on one cel's [surface], shown through
  /// [placement]: the [window]'s picture erased and, over it, what lay at
  /// [source] carried on by [by]. The erase first, the stamp over it: the
  /// order a lift's landing keeps (`_landingDabs`). None where the row
  /// shows the window as nothing, or the slide moves nothing.
  List<BrushDab> on(
    BitmapSurface surface, {
    required LayerPlacement? placement,
    required String liftId,
  }) {
    final windowOnTheRow = regionInArtworkSpace(
      region: window,
      placement: placement,
    );
    final sourceOnTheRow = regionInArtworkSpace(
      region: source,
      placement: placement,
    );
    if (windowOnTheRow == null || sourceOnTheRow == null) {
      return const [];
    }
    final out = buildSelectionLiftDabs(
      region: windowOnTheRow,
      surface: surface,
      liftId: '$liftId-out',
      options: options,
    );
    final into = buildSelectionLiftDabs(
      region: sourceOnTheRow,
      surface: surface,
      liftId: '$liftId-in',
      options: options,
    );
    final (dx, dy) = (by.dx.toDouble(), by.dy.toDouble());
    return [
      ?out?.eraseDab,
      if (into != null)
        stampInArtwork(
          carryStampDab(
            stampOnCanvas(into.stampDab, placement),
            to: GuideTransform(1, 0, 0, 1, dx, dy),
            from: GuideTransform(1, 0, 0, 1, -dx, -dy),
          ),
          placement,
        ),
    ];
  }
}

/// One name per press: a press's lifts are pictures on the engine, and a
/// name is what they are kept and let go by.
String _nextNudgeId() => 'nudge-$_nudgeRun-${_nudgeSequence += 1}';

final String _nudgeRun = '${DateTime.now().microsecondsSinceEpoch}';
var _nudgeSequence = 0;
