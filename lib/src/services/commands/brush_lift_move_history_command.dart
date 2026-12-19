import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/screens_turn.dart';
import '../../models/bitmap_surface.dart';
import '../../models/brush_blend_mode.dart';
import '../../models/brush_dab.dart';
import '../../models/brush_frame_key.dart';
import '../brush_frame_editing_coordinator.dart';
import '../canvas_selection_region.dart';
import '../cache_invalidation_executor.dart';
import '../command.dart';
import '../selection_clip.dart';
import '../undo_surface_snapshot.dart';
import 'cel_snapshot_step.dart';

/// Adopts a CONFIRMED move session (R16-①, TVP-style) into app history
/// as ONE undoable step (R19 P3b surface-snapshot form).
///
/// The session writes NOTHING while it is open: it shows the cel with the
/// hole the erase would make, derived and held by the panel, and the stamp
/// floats over it through every drag and Ctrl+T. The first execute is
/// therefore the first time the cel hears about either half — it lands
/// [landingDabs] (the erase, then the stamp where it ended up) and captures
/// the post surface; [preLiftSurface] is the picture the session opened on,
/// which is simply the live surface, because nothing has touched it. One
/// Ctrl+Z restores it byte-exactly, session and cache state notwithstanding
/// (the surfaces are self-contained references).
///
/// ↩️Until 2026-09-17 the erase was committed the moment the move began
/// (「the origin must vanish instantly, but nothing is undoable until the
/// user confirms」), so this entry landed the stamp ALONE onto an
/// already-erased base and its undo target had to be a snapshot the host
/// captured before that erase and held for the whole session. 유저 reversed
/// that on 09-17 — the hole the user sees is a view now, not an edit — and
/// the two consequences meet here: the landing carries both dabs, and the
/// undo target costs nothing to name.
///
/// 🆕I-55 (유저 2026-10-01): 픽셀 위 / 아래 붙여넣기 lands through this same
/// door — a paste is dabs on a NAMED cel as one step, the question this
/// command already answers for every cel a range confirm reaches (「변형도구
/// 처럼 여러 프레임 선택해서 동시 붙여넣기」). [blendMode] is the one thing a
/// paste adds: 위 = `color`, 아래 = `behind` (위/아래 was always composite
/// order, 유저 08-10). ⛔Not a second command for the same landing.
///
/// 🗣️F-615 (유저 2026-11-19: 「ui안멈추게 뒤에서 돌게?하고 대상 프레임 수에
/// 맞춰서 몇퍼센트인지 표시. 말한것들은 다른 진행창뜨는거에 다 통일적용」):
/// the first landing is worked out ahead of its step ([workAhead]) — the
/// colour verbs' cel by cel, one cel each here; a range's step tells its
/// cels as its shares (`CompositeCommand.workAhead`).
class BrushLiftMoveHistoryCommand
    with CelSnapshotStep
    implements Command, WorksAheadCommand {
  BrushLiftMoveHistoryCommand({
    required this.coordinator,
    required this.frameKey,
    required List<BrushDab> landingDabs,
    BitmapSurface? preLiftSurface,
    this.cacheInvalidationSink,
    this.regionBefore,
    this.restoreRegion,
    this.readRegion,
    this.blendMode = BrushBlendMode.color,
    this.landingSelection,
    this.description = 'Move selection',
  }) : _preLiftSurface = preLiftSurface,
       _landingDabs = landingDabs;

  @override
  final BrushFrameEditingCoordinator coordinator;
  final BrushFrameKey frameKey;
  @override
  final CacheInvalidationSink? cacheInvalidationSink;

  /// How the landing composites — `color` for a move, either order for a
  /// paste (see the class note).
  final BrushBlendMode blendMode;

  /// The selection the landing is cut by where it lands — a piece pasted or
  /// stamped through a selection (`pieceLandings`); null for a move, whose
  /// piece lands whole wherever it was carried.
  final SelectionClip? landingSelection;

  @override
  final String description;

  /// The selection as the SESSION FOUND IT, and the way back to it.
  ///
  /// 🚨★★★UNDO PUTS THE SELECTION BACK TOO. 유저 2026-08-27: 「선택 후
  /// 변형툴 확정하고, 언두하면 그림만 돌리는게아니라 **선택도 이전 선택으로
  /// 되돌리기**. 그에 따라 결과적으로 변형툴ui도 바뀌는게 정상적인 구조겠지」.
  ///
  /// A transform moves two things — the pixels and the outline around them —
  /// and this entry only ever carried the pixels back. So an undo left the
  /// drawing where it started with the selection still wearing the shape the
  /// transform had given it, and the box on screen followed the selection.
  ///
  /// ⛔ONE entry, not two. A separate selection command would mean two
  /// undos for one confirm, and the user asked for one.
  ///
  /// ⚠️A CALLBACK rather than the selection channel itself: that channel
  /// lives in `ui/`, and a command in `services/` may not reach up there
  /// (`layer_dependency_direction_test`). The region type is a service type,
  /// so it travels fine.
  final CanvasSelectionRegion? regionBefore;
  final void Function(CanvasSelectionRegion? region)? restoreRegion;

  /// Reads the live selection — used ONCE, right after the landing.
  final CanvasSelectionRegion? Function()? readRegion;

  /// The shape the confirm left behind — what a REDO has to put back.
  CanvasSelectionRegion? _regionAfter;

  /// The pre-lift picture, held plainly until the landing: there is
  /// nothing to weigh it against yet — it IS the live surface until the
  /// landing, sharing every tile with it — and a snapshot that cannot name
  /// its neighbour cannot say what it owns.
  ///
  /// 🚨★★★**"UNTIL THE LANDING" WAS THE INTENT AND `final` WAS THE BUG.**
  /// It was never released, so a confirmed transform pinned its entire
  /// pre-lift surface for the life of the entry — and [parkPayload] then
  /// encoded those very tiles to disk, dropped the snapshot's references,
  /// reported ZERO, and freed nothing at all, because this field still
  /// held every one of them. The stack's budget saw the number fall and
  /// stopped spilling; the RAM never moved. That is the same defect
  /// [UndoSurfaceSnapshot] fixed one file over for the SHARED tiles, and
  /// here the fraction still pinned was 100%, not 35%.
  ///
  /// ⚠️It is the neighbour of [_landingDabs], which is nulled two lines down
  /// with「the stamp's RGBA payload is megabytes」as the reason. This is
  /// the larger of the two.
  ///
  /// Null from the start for a landing that names no session's picture (a
  /// piece, `pieceLandings`): the live surface is read as it lands. Read at
  /// the press, every frozen cel of a range thawed on the UI isolate before
  /// the wait window could draw (🔬F-615: 127 cels of S5_BA, about 0.2 s).
  BitmapSurface? _preLiftSurface;

  /// Dropped after the landing — the stamp's RGBA payload is megabytes,
  /// and redo restores the post SURFACE instead (same retention
  /// discipline as BrushStrokeHistoryCommand).
  List<BrushDab>? _landingDabs;
  UndoSurfacePair? _surfaces;
  bool _landed = false;

  /// Diagnostic for the accumulation regression guard, the same shape
  /// `BrushStrokeHistoryCommand.retainsCommitPayload` is — and the reason
  /// this one exists is that nothing could see the leak from outside: the
  /// bill fell to zero on parking whether or not the picture was released,
  /// so every test stayed green while the RAM never moved.
  bool get retainsPreLiftSurface => _preLiftSurface != null;

  /// Null until the landing — nothing of its own to move or to read — and
  /// then the pre-lift tiles the confirm left behind: the one law, asked of
  /// the snapshot that holds them ([CelSnapshotStep]).
  ///
  /// ⛔Its bill used to be the STAMP rectangle, which is not a thing this
  /// command holds. Measured 2026-09-07: a 64×64 stamp reported 32 KB
  /// against 64 MiB actually retained (2048×), and a null stamp reported
  /// ZERO while holding a full-canvas surface — so the byte budget never
  /// fired on the very entries that killed the app.
  @override
  UndoSurfacePair? get surfaces => _surfaces;

  /// The selection it moved is a change of its own, which its undo takes
  /// back ([regionBefore]).
  @override
  bool get changedNothing =>
      super.changedNothing &&
      (restoreRegion == null || _regionAfter == regionBefore);

  @override
  void execute() {
    if (_landed) {
      restoreAfter();
      restoreRegion?.call(_regionAfter);
      return;
    }
    // First execute = the confirm itself: the cel hears about BOTH halves
    // here — the session showed its hole without ever writing it (F-116).
    //
    // 🚨★★★**ON [frameKey], WHICHEVER CEL THAT IS.** ↩️It used to call
    // `commitSourceStroke`, which writes to the cel the panel is STANDING
    // on — so this command took a `frameKey`, recorded its undo against
    // that key, and landed the pixels somewhere else. That was invisible
    // while only the standing cel was ever confirmed, and F-116-b is where
    // it stops being invisible: a confirm over a frame range lands on every
    // cel in it, and the second one would have overwritten the first.
    //
    // 🧪Measured, not reasoned: the first multi-cel pin came back with the
    // standing cel ERASED and nothing stamped — the range's second command
    // had landed its own (empty) lift on top of it.
    final before = _preLiftSurface ?? coordinator.currentSurfaceOf(frameKey);
    _landOnFrameKey();
    _surfaces = UndoSurfacePair(
      key: frameKey,
      before: before,
      after: coordinator.currentSurfaceOf(frameKey),
    );
    // The pair owns the picture now, and it is the only thing that may:
    // it can weigh it, park it and give it back. Holding a second
    // reference here would make every one of those answers a lie.
    _preLiftSurface = null;
    _landingDabs = null;
    _landed = true;
    // Read AFTER the landing, so a redo restores the shape the confirm
    // actually produced rather than the one it started from.
    _regionAfter = readRegion?.call();
  }

  /// Lands [_landingDabs] on [frameKey] — derive, then write THAT cel.
  ///
  /// ⛔Two calls rather than `commitSourceStroke`, because that one names
  /// the cel the panel is STANDING on by construction and this command
  /// names its own. The keyed pair — `deriveSurfaceWith(key:)` then
  /// `restoreSurfaceSnapshot(key)` — is the same materialize, and the same
  /// pair the pixel verbs already write several cels with
  /// (`CelPixelOverwriteCommand`).
  ///
  /// 🚨★★★**AND THE STANDING CEL GOES THROUGH IT TOO — NO BRANCH.** A
  /// `frameKey == activeFrameKey` shortcut sat here for one round on the
  /// belief that the pair skipped「the three things that make a commit a
  /// commit」. It skips none of them: [BrushFrameEditingCoordinator
  /// .restoreSurfaceSnapshot] marks the cel edited, donates to the display
  /// cache and invalidates, which is why it is also what every undo of a
  /// stroke leaves through. ⛔The measurement that had justified the
  /// branch — 「R28 #10 goes red the keyed way」 — was a pin I had edited
  /// myself; with the pin restored the whole file is green with one door.
  /// The only real difference is that the pair invalidates the FRAME where
  /// a commit can name its dirty tiles, the same coarser bill undo pays.
  void _landOnFrameKey() {
    final ahead = _ahead;
    _ahead = null;
    final derived =
        ahead != null &&
            identical(ahead.from, coordinator.currentSurfaceOf(frameKey))
        ? ahead.made
        : _derive();
    if (derived == null) {
      // The dabs changed nothing, which is the answer a no-op stroke gets
      // everywhere else too.
      return;
    }
    coordinator.restoreSurfaceSnapshot(
      frameKey,
      derived,
      cacheInvalidationSink: cacheInvalidationSink,
    );
  }

  /// [_landingDabs] on [frameKey]'s picture as it is now, written nowhere —
  /// null when they change nothing.
  BitmapSurface? _derive() {
    derivesHere += 1;
    return coordinator.deriveSurfaceWith(
      _landingDabs!,
      blendMode: blendMode,
      key: frameKey,
      selection: landingSelection,
    );
  }

  /// How many landings this command has derived — ahead or in its step.
  @visibleForTesting
  int derivesHere = 0;

  /// The landing worked out ahead ([workAhead]) and the picture it was
  /// worked out over: the step takes it only over that very picture, and
  /// derives again over one drawn on since.
  ({BitmapSurface from, BitmapSurface? made})? _ahead;

  /// This landing already SHOWN on [frameKey], over [before]: the cel's
  /// picture now is what it lands as, so the step records [before] and that
  /// picture as its pair and works nothing out — a stamp drag's trail,
  /// written on the cel you stand on as it was laid (`_StampTrail`).
  ///
  /// ⛔Not put back and laid again: the cel would show three pictures for
  /// one lift, and whatever reads the cel would lay its answer once each.
  void shownOver(BitmapSurface before) {
    final now = coordinator.currentSurfaceOf(frameKey);
    _preLiftSurface = before;
    _ahead = (from: now, made: identical(now, before) ? null : now);
  }

  /// The first landing, worked out ahead of the step behind the wait window:
  /// the cel thawed on a worker, the derive — the engine's, so the UI
  /// isolate's — and its ink, then the screen's turn. Landed, it has
  /// nothing to work out: an undo or a redo, which come only after the
  /// landing, puts back a picture it holds. Nor has a landing already
  /// worked out — one already shown ([shownOver]): worked out again over
  /// the picture that shows it, the trail would land twice.
  ///
  /// 🚨THE DERIVE IS TOLD, NOT WAITED FOR, where the landing is a run of
  /// stamps in the colour blend — every move's, and a paste's 위
  /// ([BrushFrameEditingCoordinator.deriveSurfaceOnceTold], card
  /// the-ui-isolate-still-waits-for-the-gpu-in-places W1②, as the colour
  /// verbs' is W3): a cel's turn stood for the GPU. One its tiles were not
  /// put for after all is worked again in the step. ⚠️A paste's 아래 lays
  /// its run piled ([BrushBlendMode.blendsTheWholeStroke]), and brush dabs
  /// land as one stroke, which no told door lays: those are derived waited.
  ///
  /// A step on one cel is taken with no window, at once where anything
  /// comes first (`StepUnderWay`): one landed while this was under way
  /// derived its own, and this keeps nothing it made after.
  @override
  WorkAhead? workAhead({required bool undo}) {
    if (_landed || _ahead != null) {
      return null;
    }
    return (report) async {
      await coordinator.frameStore.thawAhead(
        frameKey,
        canvasSize: coordinator.sessionStore.canvasSize,
      );
      final from = coordinator.currentSurfaceOf(frameKey);
      BitmapSurface? made;
      var unput = false;
      if (blendMode == BrushBlendMode.color &&
          _landingDabs!.every((dab) => dab.stamp != null)) {
        made = await coordinator.deriveSurfaceOnceTold(
          _landingDabs!,
          key: frameKey,
          selection: landingSelection,
          unput: () {
            unput = true;
            if (made != null && identical(_ahead?.made, made)) {
              _ahead = null;
            }
          },
        );
        derivesHere += 1;
      } else {
        made = _derive();
      }
      if (!unput && !_landed) {
        // The landing asks whether the cel still shows anything, and a tile
        // the engine made reads itself back to answer: asked here, the
        // answer is the tile's own from now on (`CelPixelOverwriteCommand`'s
        // reason).
        made?.showsSomething;
        _ahead = (from: from, made: made);
      }
      report(1);
      await theScreensTurn();
    };
  }

  /// ⛔A payload that will not come back leaves the PIXELS alone — but the
  /// selection still travels, because the outline is held in memory here
  /// and putting it back is never the destructive half. That asymmetry is
  /// this command's own; the pixel half is `restoreCelSnapshot`'s.
  @override
  void undo() {
    restoreBefore();
    restoreRegion?.call(regionBefore);
  }
}
