part of '../interactive_brush_edit_canvas_view.dart';

/// THE SHAPE WHILE IT IS DRAGGED — the shape tool's area or stroke laid a
/// share of each frame, shown when it is whole, and landed as it was shown
/// — as its own object.
///
/// 🗣️유저 답 I-69-Q4ⓒ (2026-10-08): 「윤곽선은 손을 따라오고, 실제 결과는
/// 따라 그린다」 — the outline follows the hand every frame and stays light;
/// under it the actual result is laid at the pace the device can manage,
/// once more at the hand's newest shape each time the last is done, and
/// what was showing when the hand lets go is what stays.
///
/// 🚨★★★WHOLE OR NOT AT ALL. A shape half laid is a wrong picture, and the
/// answer allows only a LATE one, so a shape is laid OFF SCREEN and put up
/// in one call when it is whole; until then the last whole one stays up.
/// An area is laid as the fill's result tiles — each piece by the fill's
/// own promotion ([promoteFillDabs]), on the cel with the pieces before it
/// — and put up as a fill's result is ([_BrushEditFill.showResult]). A
/// stroke of the brush is THE stroke, not one like it: opened, started,
/// advanced and rasterized by the stroke's own code ([_BrushEditStroke]),
/// its tiles pictured off screen ([ActiveStrokeOverlayModel.stageRegion])
/// and put up together ([ActiveStrokeOverlayModel.showStaged]).
///
/// 🚨★★★WHAT LANDS IS WHAT WAS SHOWN. Let go on the shape on screen and it
/// lands as it is — an area through the landing a fill takes
/// ([_BrushEditFill.landResult]), a stroke through the pen-up's own
/// ([_BrushEditPress.landActiveStroke]) — nothing laid twice, not a byte on
/// screen changed. A shape the hand moved on from is finished first, on the
/// spot.
///
/// ⚠️A frame lays a stroke for [shapeShowFrameShare] at most, and always at
/// least one step: the debug build is the bar for lag (유저 2026-09-26 「5배
/// 느린 빌드가 기준」), and one shape laid whole costs more than a frame — a
/// filled 2010×1510 ellipse is built and laid in 23–33 ms on the desktop's
/// VM, a 100px square of a 4px brush in 45–110 ms in the debug app (I-69-Q4)
/// — which in one go would take the outline the hand drags down with it.
///
/// 🚨AN AREA IS LAID WITH NO WAIT FOR THE GPU: its pieces are asked one on
/// another and told ([_ShapeLaying.layOnceTold]), and the frame after the
/// last is told puts it up; a landing alone lays them waited ([land]).
/// 🗣️the-stamp-cursor-rebuilds-on-every-hover-move-Q1 = a (유저 2026-12-10):
/// 「한 프레임 늦게 따라가도 된다 — 앱이 안 멈춤」 — 🔬the stamp's ghost, an
/// area laid where the cursor rests, stood the UI's thread 3.5 ms a frame for
/// the GPU on the Surface (검증/서피스 12-09 21:12). ↩️An area was laid as a
/// stroke is, a piece at a time for the frame's share, each waited for.
///
/// 🚨★★★A STROKE'S DABS GO TO THE ENGINE AS A HAND'S DO: the dabs a frame
/// made, as ONE pile ([_pile]) — a hand stroke's step
/// ([_BrushEditOverlay.flushPendingOverlayDabs]) —, its tiles pictured in
/// one call once they are all made; and a frame of the canvas's pictures
/// being drawn holds the next frame's laying as it holds a hand's step
/// ([_InteractiveBrushEditCanvasViewState._heldForTheFramesDrawn]).
/// 🔬F-642 (2026-12-03, the desktop's VM in debug, a 2400×1700 cel, the
/// rectangle of a 6px brush dragged corner to corner): up in 49 frames,
/// 1,024 piles of 8 dabs costing 151 ms and 247 calls of a tile each, where
/// the shape's whole work in one frame was 116 ms. ↩️Till then a step
/// blended 8 dabs or pictured 1 tile (2026-10-09, measured on the CPU's
/// rasterizer: a tile pictured 0.5–0.9 ms, a dab blended 25 µs at 4px) —
/// on the engine each such call is a pile of its own, and the frames'
/// shares went to the calls.
///
/// ⛔The law is [LaidWhole]'s, and this show holds two of it — the area
/// and the stroke —, a screen's texture the third: what to ask, how a
/// piece is laid and when it is whole are this show's, the rest is that
/// one code's.
class _BrushEditShapeShow implements ShapeShow {
  _BrushEditShapeShow(this._state);

  final _InteractiveBrushEditCanvasViewState _state;

  // ── an area ──────────────────────────────────────────────────────────

  /// The area the hand asks for, the one being laid off screen and the one
  /// on screen, whole.
  late final LaidWhole<ShapeArea, _ShapeLaying> _area = LaidWhole(
    begin: _begin,
    holds: _isOf,
  );

  // ── a stroke of the brush ────────────────────────────────────────────

  /// Whether the tool's stroke is open for this show
  /// ([_BrushEditStroke.openToolStroke]).
  bool _strokeOpen = false;

  /// The path the hand asks for, the stroke being laid along one off
  /// screen and the one on screen, whole.
  final LaidWhole<_ToolPath, _StrokeLaying> _path = LaidWhole(
    begin: _StrokeLaying.new,
    holds: (laid, path) => _samePath(laid.path, path),
  );

  /// The path whose stroke is on screen AND whole in the live rasterizer —
  /// what a release on it lands. Null once a newer path is being laid: the
  /// rasterizer holds that one now, whatever the screen still shows.
  _ToolPath? _rasterHolds;

  bool _frameAsked = false;

  /// A cel this view can draw on: one there is, on a row that takes marks.
  bool get _canLay => _state.widget.editable && _state.widget.rowAcceptsStrokes;

  @override
  void show(ShapeArea area) {
    if (!_canLay) {
      return;
    }
    // The overlay shows one shape: an area asked for puts away a stroke.
    _dropTheStroke();
    // A shape being laid has its frame asked already, and the same shape
    // asked again asks for nothing — not a frame: the stamp's ghost is
    // asked again on every rebuild of its panel.
    if (_area.ask(area)) {
      _askFrame();
    }
  }

  @override
  bool land(ShapeArea area) {
    if (!_canLay) {
      drop();
      return false;
    }
    _dropTheStroke();
    final shown = _area.shown;
    final laying = _area.laying;
    // A laying still on its way is let go of: the landing lays its own,
    // waited.
    final landing = shown != null && _isOf(shown, area)
        ? shown
        : laying != null && laying.done && !laying.failed && _isOf(laying, area)
        ? laying
        : _begin(area);
    while (landing.layNext()) {}
    _area.drop();
    if (landing.tiles.isEmpty) {
      _state._overlay.resetOverlay();
      return false;
    }
    final tiles = landing.tiles.values.toList();
    if (!identical(landing, shown)) {
      // The overlay's pictures stand for the tiles it shows, and the
      // landing hands them over: the one landing has to be what it shows.
      _state._fill.showResult(
        base: landing.base,
        blend: area.blend,
        tiles: tiles,
      );
    }
    _state._fill.landResult(
      tiles: tiles,
      dabs: landing.dabs,
      blend: area.blend,
      base: landing.base,
    );
    return true;
  }

  @override
  void showStroke(List<CanvasPoint> path, {double pressure = 1}) {
    if (!_canLay || path.length < 2) {
      return;
    }
    // The overlay shows one shape: a stroke asked for puts away an area.
    _dropTheArea();
    _path.ask((points: path, pressure: pressure));
    _askFrame();
  }

  @override
  bool landStroke(List<CanvasPoint> path, {double pressure = 1}) {
    _dropTheArea();
    if (!_strokeOpen || !_canLay || path.length < 2) {
      // Nothing laid ahead: the path is laid and landed in one go — the
      // road that also asks for a cel where there is none.
      _dropTheStroke();
      return _state._pathStroke.strokeAlong(path, pressure: pressure);
    }
    final wanted = (points: path, pressure: pressure);
    if (!_samePath(_rasterHolds, wanted)) {
      final laying = _path.laying;
      final landing = laying != null && _samePath(laying.path, wanted)
          ? laying
          : _StrokeLaying(wanted);
      while (_stepStroke(landing)) {}
      _putUp(landing);
    }
    _forgetTheStroke();
    _state._stroke.flyToolStroke();
    return _state._press.landActiveStroke();
  }

  @override
  void drop() {
    _dropTheArea();
    _dropTheStroke();
  }

  /// The stroke's own reading ([_BrushEditPressure.pressureOf]) — device,
  /// driver stream and curve alike. ⚠️A press reads before a Pencil has
  /// measured, so on an iPad it is the force the contact pressed with:
  /// the stand-in a stroke waits past has nothing after it to wait for.
  @override
  double pressureOf(PointerDownEvent press) =>
      _state._pressure.pressureOf(press).pressure;

  void _dropTheArea() {
    final shown = _area.shown;
    _area.drop();
    if (shown != null) {
      _state._overlay.resetOverlay();
    }
  }

  /// The stroke this show opened goes, with nothing landed and nothing said
  /// — the host never heard of it ([_BrushEditStroke.openToolStroke]).
  void _dropTheStroke() {
    final open = _strokeOpen;
    _forgetTheStroke();
    if (open) {
      _state._stroke.clearStrokeInputState();
      _state._overlay.resetOverlay();
      // Native tiles back to the engine (R21).
      _state._liveRasterizer?.clear();
    }
  }

  void _forgetTheStroke() {
    _strokeOpen = false;
    _path.drop();
    _rasterHolds = null;
  }

  /// Whether [laid] is a laying of [area]'s shape.
  static bool _isOf(_ShapeLaying laid, ShapeArea area) =>
      laid.area.shape == area.shape;

  _ShapeLaying _begin(ShapeArea area) => _ShapeLaying(
    area,
    base: _state.widget.celNow(),
    layerId: _state.widget.layerId,
    frameId: _state.widget.frameId,
  );

  void _askFrame() {
    if (_frameAsked) {
      return;
    }
    _frameAsked = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) {
      _frameAsked = false;
      if (_state.mounted && !_state._heldForTheFramesDrawn(_askFrame)) {
        _layAFrame();
      }
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  void _layAFrame() {
    _layAreaFrame();
    _layStrokeFrame(Stopwatch()..start());
  }

  void _layAreaFrame() {
    final laying = _area.laying;
    if (laying == null) {
      return;
    }
    if (!laying.area.ready()) {
      _askFrame();
      return;
    }
    if (!laying.done) {
      laying.layOnceTold(_areaTold, unput: _areaUnput);
      return;
    }
    if (_area.laid() != null) {
      _state._fill.showResult(
        base: laying.base,
        blend: laying.area.blend,
        tiles: laying.tiles.values.toList(),
      );
    }
    // 「앞의 것을 다 그리면 지금 손 위치로 한 번 더」.
    if (_area.layTheNewest()) {
      _askFrame();
    }
  }

  /// [laying] told whole, or given up: put up the next frame — or, given
  /// up, the newest asked meanwhile begun. One no longer being laid was let
  /// go of meanwhile, and is nothing.
  void _areaTold(_ShapeLaying laying) {
    if (!_state.mounted || !identical(_area.laying, laying)) {
      return;
    }
    if (laying.failed) {
      if (_area.layingGivenUp() && _area.layTheNewest()) {
        _askFrame();
      }
      return;
    }
    _askFrame();
  }

  /// Tiles [laying] answered were not put after all: up, it is laid again;
  /// whole and not up yet, it is given up ([_areaTold]); still being laid,
  /// it is given up as it ends. One landed or let go of is nothing.
  void _areaUnput(_ShapeLaying laying) {
    if (!_state.mounted) {
      return;
    }
    if (identical(_area.laying, laying) && laying.done) {
      _areaTold(laying);
      return;
    }
    if (!identical(_area.shown, laying)) {
      return;
    }
    final wanted = _area.wanted;
    _dropTheArea();
    if (wanted != null && _area.ask(wanted)) {
      _askFrame();
    }
  }

  void _layStrokeFrame(Stopwatch clock) {
    final laying = _path.laying;
    if (laying == null) {
      return;
    }
    if (!_canLay) {
      _dropTheStroke();
      return;
    }
    while (_stepStroke(laying)) {
      if (clock.elapsed >= shapeShowFrameShare) {
        _pile(laying);
        _askFrame();
        return;
      }
    }
    // Let go of unseen ([LaidWhole.laid]), it is in the live rasterizer and
    // not on screen: [_rasterHolds] stays null from its start, and a
    // release lays its path again ([landStroke]). ⛔Not named there to save
    // that laying — the record is of what is on screen AND in it.
    if (_path.laid() != null) {
      _putUp(laying);
    }
    // 「앞의 것을 다 그리면 지금 손 위치로 한 번 더」.
    if (_path.layTheNewest()) {
      _askFrame();
    }
  }

  /// Takes [laying] one step on, and answers whether there is more to do —
  /// false once it is whole. A step is one of: the stroke started at the
  /// path's first point, the stroke taken to its next waypoint, or — every
  /// waypoint reached — the dabs not yet piled piled ([_pile]) and every
  /// tile they touched pictured off screen, in one call.
  bool _stepStroke(_StrokeLaying laying) {
    final stroke = _state._stroke;
    final waypoints = laying.waypoints;
    if (laying.reached == 0) {
      if (!_strokeOpen) {
        stroke.openToolStroke();
        _strokeOpen = true;
      }
      // One path, one roll: the same shape laid again rolls the same
      // scatter and jitter — and lands as the shape laid in one go does.
      stroke.startToolStrokeAt(
        waypoints.first,
        dice: Object.hashAll(laying.path.points),
        pressure: laying.path.pressure,
        length: lengthThrough(waypoints),
      );
      _state._overlay._overlayModel.dropStaged();
      _rasterHolds = null;
      laying.reached = 1;
      return true;
    }
    if (laying.reached < waypoints.length) {
      stroke.advanceStrokeTo(waypoints[laying.reached]);
      laying.reached += 1;
      // The stroke queued its dabs for the per-frame flush, which puts
      // tiles up as it blends them; this show is the flush for its stroke,
      // and puts them up whole.
      laying.made.addAll(_state._pendingOverlayDabs);
      _state._pendingOverlayDabs.clear();
      return true;
    }
    _pile(laying);
    final overlay = _state._overlay._overlayModel;
    final coords = [
      ...?laying.touched?.toTileCoords(tileSize: overlay.tileSize),
    ];
    if (coords.isNotEmpty) {
      // An overlay that pictures as it shows stages nothing: [_putUp] does
      // it all at once.
      laying.staged = overlay.stageRegion(
        source: _state._liveRasterizer!,
        coords: coords,
      );
    }
    return false;
  }

  /// The dabs [laying] made since it last piled, blended into the live
  /// rasterizer — ONE pile on the engine, as a hand stroke's step is.
  void _pile(_StrokeLaying laying) {
    final from = laying.piled;
    if (from == laying.made.length) {
      return;
    }
    final region = _state._liveRasterizer!.blendFrom(laying.made, from: from);
    laying.piled = laying.made.length;
    if (region != null) {
      laying.touched = laying.touched?.union(region) ?? region;
    }
  }

  /// [laying], whole, in place of the stroke on screen.
  void _putUp(_StrokeLaying laying) {
    final overlay = _state._overlay._overlayModel..showStaged(laying.made);
    final touched = laying.touched;
    if (!laying.staged && touched != null) {
      overlay.updateRegion(source: _state._liveRasterizer!, region: touched);
    }
    _rasterHolds = laying.path;
  }
}

/// One area being laid: its pieces asked for one at a time, each laid —
/// as the fill's result tiles — on the cel with the pieces before it.
class _ShapeLaying {
  _ShapeLaying(
    this.area, {
    required this.base,
    required this.layerId,
    required this.frameId,
  }) : _pieces = area.pieces().iterator,
       _laidOn = base;

  final ShapeArea area;

  /// The cel as the shape found it — what its tiles were made against.
  final BitmapSurface base;
  final LayerId layerId;
  final FrameId frameId;
  final Iterator<BrushDab> _pieces;

  /// [base] with every piece laid so far: the next piece is laid on it, so
  /// two pieces sharing a tile of the cel make one tile with both.
  BitmapSurface _laidOn;

  /// The pieces laid so far, as they were laid ([BrushDab.underBlend]).
  final List<BrushDab> dabs = [];

  /// The result so far, a tile per coordinate — the last piece's word on
  /// it, which holds every piece before.
  final Map<TileCoord, PromotedStrokeTile> tiles = {};

  /// Whether every piece is laid.
  bool done = false;

  /// Whether its pieces could not all be laid with no wait for the GPU — a
  /// laying refused, or tiles it answered not put ([layOnceTold]).
  bool failed = false;

  /// Whether [layOnceTold] was asked.
  bool _toldAsked = false;

  /// Lays the next piece and answers true, or answers false when every
  /// piece is laid.
  bool layNext() {
    if (done) {
      return false;
    }
    if (!_pieces.moveNext()) {
      done = true;
      return false;
    }
    final dab = _nextDab();
    _put(
      promoteFillDabs(
        surface: _laidOn,
        dabs: [dab],
        blendMode: area.blend,
        selection: area.selection(),
        layerId: layerId,
        frameId: frameId,
      ),
    );
    return true;
  }

  /// Lays every piece as [layNext] does, with no wait for the GPU — each
  /// asked once the one before it is told ([promoteFillDabOnceTold]) — and
  /// tells [then] once [done], or [failed]; [unput] where tiles it answered
  /// were not put after all. Asked once.
  void layOnceTold(
    void Function(_ShapeLaying laying) then, {
    required void Function(_ShapeLaying laying) unput,
  }) {
    if (_toldAsked) {
      return;
    }
    _toldAsked = true;
    unawaited(
      _layEveryPieceOnceTold(unput).then(
        (_) => then(this),
        onError: (Object _) {
          failed = true;
          then(this);
        },
      ),
    );
  }

  Future<void> _layEveryPieceOnceTold(
    void Function(_ShapeLaying laying) unput,
  ) async {
    while (!failed && _pieces.moveNext()) {
      final dab = _nextDab();
      _put(
        await promoteFillDabOnceTold(
          (
            surface: _laidOn,
            dab: dab,
            blendMode: area.blend,
            selection: area.selection(),
          ),
          unput: () {
            failed = true;
            unput(this);
          },
        ),
      );
    }
    done = !failed;
  }

  /// The piece [_pieces] stands on, under the area's blend — kept with the
  /// pieces laid.
  BrushDab _nextDab() {
    final dab = _pieces.current.underBlend(area.blend);
    dabs.add(dab);
    return dab;
  }

  /// [laid], the next piece's tiles, put on the result and on the cel the
  /// next piece is laid on.
  void _put(List<PromotedStrokeTile> laid) {
    if (laid.isEmpty) {
      return;
    }
    for (final tile in laid) {
      tiles[tile.coord] = tile;
    }
    _laidOn = _laidOn.putMaterializedTiles([
      for (final tile in laid) (coord: tile.coord, tile: tile.tile),
    ]);
  }
}

/// One stroke being laid off screen ([_BrushEditShapeShow._stepStroke]).
/// A stroke the tool lays: its path, and the one pressure it is laid at
/// ([ShapeShow.showStroke]). The same path at another pressure is another
/// stroke.
typedef _ToolPath = ({List<CanvasPoint> points, double pressure});

/// Whether [a] is [b] — the same points, at the same pressure.
bool _samePath(_ToolPath? a, _ToolPath b) =>
    a != null && a.pressure == b.pressure && listEquals(a.points, b.points);

class _StrokeLaying {
  _StrokeLaying(this.path) : waypoints = _strokeWaypoints(path.points);

  final _ToolPath path;

  /// The points the stroke is taken through ([_strokeWaypoints]).
  final List<CanvasPoint> waypoints;

  /// How many of [waypoints] the stroke has been taken through — none
  /// until it is started at the first.
  int reached = 0;

  /// The dabs the stroke has made so far, in order.
  final List<BrushDab> made = [];

  /// How many of [made] are piled into the rasterizer
  /// ([_BrushEditShapeShow._pile]).
  int piled = 0;

  /// Where the blended dabs reach.
  DirtyRegion? touched;

  /// False where the overlay could not picture ahead.
  bool staged = true;
}
