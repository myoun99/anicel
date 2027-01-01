import '../models/bitmap_surface.dart';
import '../models/brush_dab.dart';
import '../models/brush_frame_key.dart';
import '../models/guide_transform.dart';
import 'brush_frame_editing_coordinator.dart';
import 'cache_invalidation_executor.dart';
import 'canvas_selection.dart' show SelectionMaskOptions, carryStampDab;
import 'canvas_selection_region.dart';
import 'cel_pixel_region.dart' show regionInArtworkSpace, wholePictureOf;
import 'command.dart' show WorkAhead;
import 'commands/brush_lift_move_history_command.dart';
import 'layer_pose_matrix.dart' show LayerPlacement;
import 'piece_landing.dart' show PieceGround, keysByTheirCel;
import 'selection_lift.dart'
    show
        SelectionLiftDabs,
        SelectionLiftDoor,
        buildSelectionLiftDabs,
        buildSelectionLiftDabsOnceTold;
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
/// With no marquee there is no window: each cel's whole picture goes
/// ([wholePictureOf] — 「선택 있으면 그 영역, 없으면 전체」, I-239), and what is
/// carried past the pasteboard's wall is cut there, as a transform's is.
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
/// nothing.
///
/// 🚨EACH CEL IS LIFTED AHEAD OF THE STEP ([workAhead]), THE GPU TOLD OF AND
/// NOT WAITED FOR (card the-ui-isolate-still-waits-for-the-gpu-in-places,
/// cell ③, 2026-12-19): [landings] takes what was lifted from the very
/// picture its cel still stands at, and lifts the rest where it is called,
/// as a step taken early does (`StepUnderWay`). ↩️Till then the press
/// itself lifted every cel twice — what the window loses and what comes
/// into it —, waiting for the GPU each time, before there was a step whose
/// work could go ahead of it.
final class SelectionNudge {
  /// The nudge [by] on what [ground] names.
  SelectionNudge({
    required BrushFrameEditingCoordinator coordinator,
    required PieceGround ground,
    required ({int dx, int dy}) by,
    CacheInvalidationSink? cacheInvalidationSink,
  }) : _coordinator = coordinator,
       _ground = ground,
       _slide = _Slide(ground.selection, by, ground.options),
       _sink = cacheInvalidationSink;

  final BrushFrameEditingCoordinator _coordinator;
  final PieceGround _ground;
  final _Slide _slide;
  final CacheInvalidationSink? _sink;

  /// What [workAhead] made of each key's cel, and the picture it lifted it
  /// from: no landing where the slide changes nothing of it.
  final Map<
    BrushFrameKey,
    ({BitmapSurface from, BrushLiftMoveHistoryCommand? landing})
  >
  _ahead = {};

  /// Whether the step has been taken: nothing is worked out for it past
  /// that.
  bool _taken = false;

  /// The landings of the press, a cel each, in the ladder's order.
  List<BrushLiftMoveHistoryCommand> landings() {
    _taken = true;
    final press = _nextNudgeId();
    final landed = <BrushFrameKey, BrushLiftMoveHistoryCommand>{};
    for (final (:index, :key, :cel) in _cels(landed)) {
      final from = _coordinator.currentSurfaceOf(key);
      final ahead = _ahead[key];
      final landing = ahead != null && identical(ahead.from, from)
          ? ahead.landing
          : _landingOf(
              key,
              _slide.on(
                from,
                placement: _ground.placementOf(key),
                liftId: '$press-$index',
              ),
            );
      if (landing != null) {
        landed[cel] = landing;
      }
    }
    _ahead.clear();
    return [...landed.values];
  }

  /// Every cel lifted and its landing worked out
  /// ([BrushLiftMoveHistoryCommand.workAhead]), one after another — a cel
  /// kept cold thawed on a worker first, the screen its turn between two.
  WorkAhead get workAhead => (report) async {
    final press = _nextNudgeId();
    final landed = <BrushFrameKey, BrushLiftMoveHistoryCommand>{};
    for (final (:index, :key, :cel) in _cels(landed)) {
      await _coordinator.frameStore.thawAhead(
        key,
        canvasSize: _coordinator.sessionStore.canvasSize,
      );
      if (_taken) {
        return;
      }
      final from = _coordinator.currentSurfaceOf(key);
      final landing = _landingOf(
        key,
        await _slide.onOnceTold(
          from,
          placement: _ground.placementOf(key),
          liftId: '$press-$index',
        ),
      );
      if (_taken) {
        return;
      }
      _ahead[key] = (from: from, landing: landing);
      if (landing != null) {
        landed[cel] = landing;
        await landing.workAhead(undo: false)?.call((_) {});
      }
      report((index + 1) / _ground.cels.length);
    }
  };

  /// The ladder's cels, a physical cel once ([keysByTheirCel]): one that
  /// [landed] nothing is asked again by its next key.
  Iterable<({int index, BrushFrameKey key, BrushFrameKey cel})> _cels(
    Map<BrushFrameKey, BrushLiftMoveHistoryCommand> landed,
  ) => keysByTheirCel(
    _ground.cels,
    celOf: _coordinator.frameStore.canonicalKeyOf,
    landed: landed.containsKey,
  );

  /// [dabs] landed on [key]'s cel — null where the slide moves nothing.
  BrushLiftMoveHistoryCommand? _landingOf(
    BrushFrameKey key,
    List<BrushDab> dabs,
  ) => dabs.isEmpty
      ? null
      : BrushLiftMoveHistoryCommand(
          coordinator: _coordinator,
          frameKey: key,
          landingDabs: dabs,
          description: 'Nudge selection',
          // Without a sink the canvas keeps the old composite until you leave
          // the frame — the pixels change and every cache serves what it had.
          cacheInvalidationSink: _sink,
        );
}

/// One press's slide — the marquee it slides inside ([window], null where
/// each cel's whole picture goes), how far ([by]) and the mask it reads the
/// marquee through ([options]) — the same on every cel the press lands on.
final class _Slide {
  _Slide(this.window, this.by, this.options)
    : source = window?.translated(
        dx: -by.dx.toDouble(),
        dy: -by.dy.toDouble(),
      );

  final CanvasSelectionRegion? window;
  final ({int dx, int dy}) by;
  final SelectionMaskOptions options;

  /// The [window] moved back by [by]: what the slide carries into it.
  final CanvasSelectionRegion? source;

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
    final lifted = _lifted(
      buildSelectionLiftDabs,
      surface,
      placement: placement,
      liftId: liftId,
    );
    return lifted == null
        ? const []
        : _laid(out: lifted.out, into: lifted.into, placement: placement);
  }

  /// [on] with no wait for the GPU ([buildSelectionLiftDabsOnceTold]): both
  /// lifts asked at once, of [surface] as it stands now.
  Future<List<BrushDab>> onOnceTold(
    BitmapSurface surface, {
    required LayerPlacement? placement,
    required String liftId,
  }) async {
    final told = _lifted(
      buildSelectionLiftDabsOnceTold,
      surface,
      placement: placement,
      liftId: liftId,
    );
    if (told == null) {
      return const [];
    }
    // ⛔Not a record's `.wait`: that wraps what one fails with, and a
    // refusal is heard by its own type (`EngineRefusals`).
    final [out, into] = await Future.wait([told.out, told.into]);
    return _laid(out: out, into: into, placement: placement);
  }

  /// What the slide lifts of [surface], each as [lift] does — waited for,
  /// or told: [out] of the [window] and [into] it of the [source], both in
  /// the artwork of a row shown through [placement] — one and the same
  /// where the whole picture goes. Null where the row shows either as
  /// nothing.
  ({T out, T into})? _lifted<T>(
    SelectionLiftDoor<T> lift,
    BitmapSurface surface, {
    required LayerPlacement? placement,
    required String liftId,
  }) {
    final (window, source) = (this.window, this.source);
    if (window == null || source == null) {
      final whole = lift(
        region: wholePictureOf(surface),
        surface: surface,
        liftId: liftId,
      );
      return (out: whole, into: whole);
    }
    final windowOnTheRow = regionInArtworkSpace(
      region: window,
      placement: placement,
    );
    final sourceOnTheRow = regionInArtworkSpace(
      region: source,
      placement: placement,
    );
    if (windowOnTheRow == null || sourceOnTheRow == null) {
      return null;
    }
    T lifted(CanvasSelectionRegion region, String way) => lift(
      region: region,
      surface: surface,
      liftId: '$liftId-$way',
      options: options,
    );
    return (
      out: lifted(windowOnTheRow, 'out'),
      into: lifted(sourceOnTheRow, 'in'),
    );
  }

  /// The slide's dabs of what was lifted: [out]'s erase, then [into]'s
  /// stamp carried on by [by].
  List<BrushDab> _laid({
    required SelectionLiftDabs? out,
    required SelectionLiftDabs? into,
    required LayerPlacement? placement,
  }) {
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
