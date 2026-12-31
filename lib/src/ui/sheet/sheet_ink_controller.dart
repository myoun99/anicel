import 'package:flutter/foundation.dart';

import '../../models/bitmap_surface.dart';
import '../../models/brush_edit_session_state.dart';
import '../../models/brush_frame_key.dart';
import '../../models/canvas_size.dart';
import '../../models/media_reference.dart';
import '../../services/brush_frame_editing_coordinator.dart';
import '../../services/brush_frame_store.dart';
import '../../services/brush_stroke_commit_data.dart';
import '../../services/cache_invalidation_executor.dart';
import '../../services/commands/brush_stroke_history_command.dart';
import '../../services/commands/cel_photo_edit_command.dart';
import '../../services/history_manager.dart';
import '../canvas/text/cel_text_tool.dart' show CelTextCel;
import '../told_outside_the_build.dart';

/// 🚨★★★WHAT EVERY SHEET'S INK CONTROLLER DOES, once.
///
/// The conte's and the envelope's controllers were the same object with
/// one difference: which coordinator a window's ink belongs to. The conte
/// picks by plane (paper vs cell), the envelope has a single one — and
/// every method below was written twice around that one lookup.
///
/// 🚨THE COPIES HAD ALREADY DIVERGED, which is why this exists rather than
/// a third copy of a guard. `displayImageFor` then composed tiles
/// asynchronously and notified when the image landed; the envelope checked
/// `_disposed` first, because "the panel can close while a compose is in
/// flight — a notify then would throw, and the image would leak". The
/// conte never got that check: the fix arrived with the envelope and did
/// not flow back. Closing the conte panel mid-compose threw and leaked.
/// (The asynchronous compose itself went on 2026-09-17 — see
/// [surfaceFor] — and the guard with it; the lesson is the merge.)
///
/// ⛔SO THE FIX IS THE MERGE, not a guard added in a second place — a
/// second place to remember is what produced the bug.
///
/// [P] is the panel's own plane type. A sheet with one plane passes a
/// type with one value (or `void`-like) and ignores the argument.
///
/// 🚨THE TIMESHEET WAS THE THIRD COPY (F-80 ②, 2026-09-15). Its controller
/// re-wrote the session lookup, the commit and the has-ink oracle beside
/// this class instead of extending it, so a law written here reached two
/// sheets of three. It extends this now, and every sheet hands over its
/// planes rather than answering the two lookups by hand.
abstract class SheetInkController<P> extends ChangeNotifier {
  /// [planes] is every plane the sheet draws on, keyed by the plane value
  /// its windows carry.
  ///
  /// 🚨★★★F-80 ② — THE PANEL FOLLOWS THE STORE, NOT THE CALLER.
  ///
  /// 유저 2026-09-11: 「드로잉on인상태에서 그릴때 undo로 기록이안되는거같음.
  /// 언두해도 언두안되고 다른곳 타임라인 조작이나 그 패널 바깥의 동작이
  /// 언두됨」. The stroke WAS in history, and undo did put the surface back.
  /// The panel was never told: its ink windows take their surface when the
  /// host rebuilds, the host rebuilds on this notifier, and this notified
  /// for a commit only — undo and redo reach the store through the history
  /// command, never through here. The session's notify after every undo had
  /// been covering for that until 44bdeb49 (2026-09-10) stopped an undo
  /// that moves no row from tidying the document up. The stroke stayed on
  /// the sheet, and the next press undid something outside the panel.
  ///
  /// The canvas met the same thing on 2026-08-27, and its answer is the one
  /// here: [BrushFrameStore.celPixelRevision] is the one signal every
  /// surface write bumps — a stroke, an undo, a redo, a file restore — so
  /// the controller follows that, whoever made the write. (The windows hear
  /// this for themselves now, [SheetInkLayer.inkChanges], not through their
  /// hosts: a host that did not hear lost the stroke, I-127.)
  ///
  /// 🚨AND A CEL THAT READS AGAIN ([BrushFrameStore.refusedThisMomentMoved]):
  /// a window shows one that would not as nothing, and no write tells that
  /// it does (🔬2026-12-23, the canvas's own row).
  ///
  /// [store] is the one behind every plane where a sheet makes its planes as
  /// it comes to them, and hands none. ↩️Each of those heard its store by a
  /// listener of its own.
  SheetInkController(
    Map<P, InkPlaneSlot> planes, {
    BrushFrameStore? store,
    this.cacheInvalidationSink,
  }) : _planes = planes,
      _heard = {for (final slot in planes.values) slot.store, ?store} {
    for (final store in _heard) {
      store.celPixelRevision.addListener(_onCelPixelsChanged);
      store.refusedThisMomentMoved.addListener(_onCelReadsMoved);
    }
  }

  final Map<P, InkPlaneSlot> _planes;

  /// Who hears which cel an edit of this ink changed — a stroke, a photo, a
  /// way out of ink that would not read. Null where no picture is made of
  /// the cels: a sheet's own ink, whose keys reach no cache.
  ///
  /// ↩️Handed beside the ink at every edit till 2026-12-28, down through each
  /// panel's layers; a sheet's own handed one that nobody read.
  final CacheInvalidationSink? cacheInvalidationSink;

  /// The stores it hears.
  final Set<BrushFrameStore> _heard;

  void _onCelPixelsChanged() => notifyListeners();

  /// A read can come mid-build, and is told once the frame is done — the
  /// panel may be gone by then, and this with it.
  void _onCelReadsMoved() => tellOutsideTheBuild(() {
    if (hasListeners) {
      notifyListeners();
    }
  });

  /// The cels of [shown] whose ink would not read the last time it was asked
  /// for ([BrushFrameStore.isRefusedThisMoment]). [shown] is not walked
  /// while every cel here reads.
  List<BrushFrameKey> unreadOf(Iterable<BrushFrameKey> Function() shown) =>
      _heard.every((store) => store.celsRefusedThisMoment.isEmpty)
      ? const []
      : [
          for (final key in shown())
            if (_heard.any((store) => store.isRefusedThisMoment(key))) key,
        ];

  /// Why each of [cels] would not read — none for one that has since.
  List<CelUnreadableNow> missesOf(Iterable<BrushFrameKey> cels) => [
    for (final key in cels)
      for (final store in _heard)
        if (store.isRefusedThisMoment(key)) store.unreadNow(key),
  ];

  /// WHICH coordinator owns [plane]'s surfaces — asked besides by the door
  /// of an edit (`aSheetEditMayBegin`). Throws if geometry has not
  /// been synced — the panels all build their coordinators lazily from
  /// their own `syncGeometry`, whose rules genuinely differ (the conte
  /// derives two sizes from sheet metrics, the envelope one from an aspect
  /// ratio), so that stays with each panel.
  BrushFrameEditingCoordinator coordinatorFor(P plane) =>
      _planes[plane]!.coordinator;

  /// WHICH store holds [plane]'s baked surfaces.
  @protected
  BrushFrameStore storeFor(P plane) => _planes[plane]!.store;

  /// The session surface for one window (created blank on first access).
  BrushEditSessionState sessionStateFor(P plane, BrushFrameKey key) {
    final coordinator = coordinatorFor(plane);
    coordinator.selectFrame(key);
    return coordinator.activeSessionState;
  }

  /// [key]'s cel, for a text — null where its picture would not read, as
  /// none of its texts is there to take.
  CelTextCel? textCelOf(P plane, BrushFrameKey key) {
    final coordinator = coordinatorFor(plane);
    return coordinator.whyAnEditOfItIsRefused(key) != null
        ? null
        : (
            key: key,
            coordinator: coordinator,
            cacheInvalidationSink: cacheInvalidationSink,
          );
  }

  /// Commits a finished sheet stroke through the app history (one undo
  /// step, exactly like a canvas stroke — and none for a stroke that lands
  /// nothing, F-666).
  void commitStroke({
    required P plane,
    required BrushFrameKey key,
    required BrushStrokeCommitData strokeData,
    required HistoryManager historyManager,
  }) {
    final coordinator = coordinatorFor(plane);
    coordinator.selectFrame(key);
    historyManager.executeAsOneStep(BrushStrokeHistoryCommand.label, [
      ?BrushStrokeHistoryCommand.of(
        coordinator: coordinator,
        strokeData: strokeData,
        cacheInvalidationSink: cacheInvalidationSink,
      ),
    ]);
    notifyListeners();
  }

  /// Puts a pool photo on [key]'s ink where [reference] stands it (I-97) —
  /// one undo step through the app history, as a stroke is.
  void putPhoto({
    required P plane,
    required BrushFrameKey key,
    required MediaReference reference,
    required HistoryManager historyManager,
  }) => historyManager.execute(
    CelPhotoEditCommand.put(
      coordinator: coordinatorFor(plane),
      frameKey: key,
      reference: reference,
      cacheInvalidationSink: cacheInvalidationSink,
    ),
  );

  /// Whether the window's cel holds any ink (display gate + test oracle).
  ///
  /// The baked raster IS the content, so "count" collapses to
  /// has-content.
  bool hasInkFor(P plane, BrushFrameKey key) =>
      storeFor(plane).celHasRenderableContent(key);

  /// A window's ink as the sheet shows it on screen: the baked surface
  /// itself, which the engine lays on the ink's screen with the brush off
  /// (`SheetInkScreens`, F-215). ↩️It was the surface's tiles
  /// composed into one raster here and kept until the surface changed
  /// (`displayImageFor`) — drawn `medium` in paper space, the soft and
  /// shifted ink the brush switch gave away.
  ///
  /// 🚨★★★IT IS THE SURFACE THE MOMENT IT IS THE SURFACE — a stroke's
  /// pen-up, an undo, a redo, ink mode switched off (유저 절대규칙
  /// 2026-09-17 「보이는 중이랑 결과랑 절대로 다르면 안 되」). The painter
  /// makes a tile's missing picture through the one synchronous door
  /// (`BitmapTileImageCache.pictureFor`), so there is nothing to wait for.
  ///
  /// 🪦Before 09-17 the raster was composed ASYNCHRONOUSLY and 「the stale
  /// image holds meanwhile」: an undo made while ink mode was off left the
  /// undone stroke on the sheet for the frames the compose took. That road
  /// is also what needed a `_disposed` guard — the panel could close while
  /// a compose was in flight, a notify then threw and the image leaked —
  /// and the guard existed on ONE of the two copies this class replaced
  /// (the header's story). With nothing in flight there is nothing to guard
  /// — but a read's word, told once its frame is done ([_onCelReadsMoved]).
  ///
  /// 🚨NONE WHERE IT WOULD NOT READ — told by the panel's warning
  /// (`UnreadInkWarning`), and read again by the app
  /// (`UnreadCelsReadAgain`). ↩️Ink kept in the project file threw out of
  /// here, in the build of the sheet's screens: one cell's handwriting that
  /// would not read took every other's on the sheet with it.
  BitmapSurface? surfaceFor(P plane, BrushFrameKey key) {
    try {
      return storeFor(plane).bakedSurfaceOrNull(key);
    } on CelUnreadableNow {
      return null;
    }
  }

  /// What [key]'s window shows on screen ([SheetInkScreens.surfaceOf]):
  /// while the sheet takes strokes ([drawing]), the surface its view draws
  /// on, so a pen-up shows what the view drew; else the baked one
  /// ([surfaceFor]).
  BitmapSurface? shownSurfaceFor(
    P plane,
    BrushFrameKey key, {
    required bool drawing,
  }) => drawing
      ? sessionStateFor(plane, key).canvasState.currentSurface
      : surfaceFor(plane, key);

  @override
  void dispose() {
    // The stores can outlive the panel — the session keeps the envelope's
    // and the conte's for the life of the project.
    for (final store in _heard) {
      store.celPixelRevision.removeListener(_onCelPixelsChanged);
      store.refusedThisMomentMoved.removeListener(_onCelReadsMoved);
    }
    super.dispose();
  }
}

/// [coordinator] on [canvasSize], or a fresh one over [store] when the
/// plane has none yet — the sync every ink plane runs once its own
/// geometry rule has picked the size. No cel is rewritten: each is laid
/// on the new size as a window's session seeds from it, its pixels where
/// they were (`BrushFrameEditingCoordinator.overInk`).
///
/// 🚨ONE law for the conte, envelope and timesheet inks (the audit's clone
/// scan, 2026-09-03); each keeps only its initial frame key.
BrushFrameEditingCoordinator inkCoordinatorSynced(
  BrushFrameEditingCoordinator? coordinator, {
  required BrushFrameStore store,
  required CanvasSize canvasSize,
  required BrushFrameKey initialFrameKey,
}) {
  if (coordinator != null) {
    coordinator.adoptCanvasSize(canvasSize);
    return coordinator;
  }
  return BrushFrameEditingCoordinator.overInk(
    store: store,
    canvasSize: canvasSize,
    initialFrameKey: initialFrameKey,
  );
}

/// One ink PLANE: its coordinator, the canvas size that coordinator was
/// built for, and the store behind it.
///
/// ⛔THREE CONTROLLERS KEPT THOSE THREE AS LOOSE FIELDS — the conte's page
/// and row, the timesheet's strip and page, the envelope's one — and each
/// re-wrote the same guard: rebuild when the coordinator is missing OR the
/// size moved, and remember the new size. Five copies of a three-field
/// invariant is five chances to update the size and not the coordinator.
///
/// [coordinator] throws rather than returning null: asking before the
/// geometry is known is a programming error, not a state to render around
/// — and that is the message all three already threw.
class InkPlaneSlot {
  InkPlaneSlot({required this.store, required this.initialFrameKey});

  final BrushFrameStore store;
  final BrushFrameKey initialFrameKey;

  BrushFrameEditingCoordinator? _coordinator;
  CanvasSize? _size;

  /// The size the coordinator was built for, or null before the first
  /// [syncTo] — the surface size the controllers expose.
  CanvasSize? get size => _size;

  /// Whether the plane has been given its geometry yet.
  bool get isReady => _coordinator != null;

  BrushFrameEditingCoordinator get coordinator {
    final coordinator = _coordinator;
    if (coordinator == null) {
      throw StateError('syncGeometry must run before ink access.');
    }
    return coordinator;
  }

  void syncTo(CanvasSize canvasSize) {
    if (_coordinator != null && canvasSize == _size) {
      return;
    }
    _size = canvasSize;
    _coordinator = inkCoordinatorSynced(
      _coordinator,
      store: store,
      canvasSize: canvasSize,
      initialFrameKey: initialFrameKey,
    );
  }
}
