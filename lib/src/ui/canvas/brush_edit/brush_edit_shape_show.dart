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
/// 🚨AN AREA IS LAID WITH NO WAIT FOR THE GPU: its pieces are asked together
/// and told ([_ShapeLaying.layOnceTold]), and it is up as the last is told
/// ([_putUpTheArea]); a landing alone lays them waited ([land]).
/// 🗣️the-stamp-cursor-rebuilds-on-every-hover-move-Q1 = a (유저 2026-12-10):
/// 「한 프레임 늦게 따라가도 된다 — 앱이 안 멈춤」 — 🔬the stamp's ghost, an
/// area laid where the cursor rests, stood the UI's thread 3.5 ms a frame for
/// the GPU on the Surface (검증/서피스 12-09 21:12). ↩️An area was laid as a
/// stroke is, a piece at a time for the frame's share, each waited for. ↩️Told,
/// it waited for the app's next frame to go up, and the newest asked for the
/// one after that (till 2027-01-02): 🔬검증/서피스 2026-12-28, a gradient
/// dragged came 50 ms a picture, of which the GPU had 10 (card a-gradient-
/// fill-preview-stays-at-twenty-pictures-a-second).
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
/// 🗣️I-190-Q4 (유저 답 2026-12-04): 「선 + 채움 — 선은 주색, 채움은
/// 보조색」 — 채움 먼저, 선을 그 위에, 한 번에 되돌린다. A stroke over an
/// area ([ShapeShow.showStroke]'s `under`) is laid over its GROUND: the
/// area laid first as an area is, the stroke pre-blended against the cel
/// with it, both put up as one; the release lands the ground, then the
/// stroke on the cel the ground made — the tiles on screen, each.
///
/// ⛔The law is [LaidWhole]'s, and this show holds two of it — the area
/// and the stroke (with its ground) —, a screen's texture the third: what
/// to ask, how a piece is laid and when it is whole are this show's, the
/// rest is that one code's.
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
  late final LaidWhole<_ToolPath, _StrokeLaying> _path = LaidWhole(
    begin: _beginStroke,
    holds: (laid, path) => _samePath(laid.path, path),
  );

  /// The stroke on screen AND whole in the live rasterizer — what a release
  /// on its path lands. Null once a newer path is being laid: the
  /// rasterizer holds that one now, whatever the screen still shows.
  _StrokeLaying? _rasterHolds;

  late final _NextShare _nextShare = _NextShare(_state, _layAFrame);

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
      _nextShare.ask();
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
      _state._overlay.showResult(
        base: landing.base,
        blend: area.blend,
        tiles: tiles,
      );
    }
    _state._onTheCel.landResult(
      tiles: tiles,
      dabs: landing.dabs,
      blend: area.blend,
      base: landing.base,
    );
    return true;
  }

  @override
  void showStroke(
    List<CanvasPoint> path, {
    double pressure = 1,
    ShapeArea? under,
  }) {
    if (!_canLay || path.length < 2) {
      return;
    }
    // The overlay shows one shape: a stroke asked for puts away an area.
    _dropTheArea();
    _path.ask((points: path, pressure: pressure, under: under));
    _nextShare.ask();
  }

  @override
  bool landStroke(
    List<CanvasPoint> path, {
    double pressure = 1,
    ShapeArea? under,
  }) {
    _dropTheArea();
    if (!_canLay || path.length < 2 || (!_strokeOpen && under == null)) {
      // Nothing laid ahead: the path is laid and landed in one go — the
      // road that also asks for a cel where there is none. A stroke over
      // an area lands on a cel there is or not at all: the shape tool's
      // press asked for its cel already.
      _dropTheStroke();
      return under == null &&
          _state._pathStroke.strokeAlong(path, pressure: pressure);
    }
    final wanted = (points: path, pressure: pressure, under: under);
    final held = _rasterHolds;
    final landing = held != null && _samePath(held.path, wanted)
        ? held
        : _laidWholeNow(wanted);
    _forgetTheStroke();
    // In flight from here: what lands under it lands while it is.
    _state._stroke.flyToolStroke();
    final groundLanded = switch (landing.ground) {
      final ground? => _landTheGround(ground),
      null => false,
    };
    return _state._press.landActiveStroke() || groundLanded;
  }

  /// The stroke along [wanted] laid whole now, and up — the one being laid
  /// carried on where it is [wanted]'s and its ground is laid whole, and
  /// one begun where not, its ground laid waited as a landing area's is
  /// ([land]).
  _StrokeLaying _laidWholeNow(_ToolPath wanted) {
    final laying = _path.laying;
    final landing =
        laying != null &&
            _samePath(laying.path, wanted) &&
            _groundWhole(laying)
        ? laying
        : _beginStroke(wanted);
    final ground = landing.ground;
    if (ground != null) {
      while (ground.layNext()) {}
    }
    while (_stepStroke(landing)) {}
    _putUp(landing);
    return landing;
  }

  /// [ground] — the area the stroke on screen was laid over — landed
  /// through the commit a fill's result lands by
  /// ([BrushStrokeCommitData.ofResult]), its pictures left with the overlay:
  /// the stroke over it is up still, and goes with its own landing. Its
  /// pixels are the cel's then, and the stroke's pre-blend stands on the
  /// cel as it is. Whether anything of it landed.
  bool _landTheGround(_ShapeLaying ground) {
    final tiles = ground.tiles.values;
    if (tiles.isNotEmpty) {
      _state.widget.onSourceStrokeCommitted(
        BrushStrokeCommitData.ofResult(
          tiles: tiles,
          dabs: ground.dabs,
          blend: ground.area.blend,
          base: ground.base,
        ),
      );
    }
    _state._overlay._overlayModel.preBlendBase = _state.widget.celNow();
    return tiles.isNotEmpty;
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
      _state._onTheCel.rasterizer?.clear();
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
    pictureId: _state.widget.pictureId,
  );

  /// The stroke along [path] begun — over its ground, the area it is laid
  /// over, begun with it where it has one.
  _StrokeLaying _beginStroke(_ToolPath path) => _StrokeLaying(
    path,
    ground: switch (path.under) {
      final under? => _begin(under),
      null => null,
    },
  );

  /// Whether [laying]'s ground is laid whole — or it has none.
  static bool _groundWhole(_StrokeLaying laying) => switch (laying.ground) {
    final ground? => ground.done && !ground.failed,
    null => true,
  };

  void _layAFrame() {
    _layAreaFrame();
    _layStrokeFrame(Stopwatch()..start());
  }

  void _layAreaFrame() {
    final laying = _area.laying;
    if (laying != null) {
      _layOnceTold(laying, _onItsOwn);
    }
  }

  /// An area laid to be shown.
  late final _LaidFor<ShapeArea, _ShapeLaying> _onItsOwn = (
    whole: _area,
    areaOf: (laid) => laid,
    goesOn: _putUpTheArea,
    drop: _dropTheArea,
  );

  /// An area laid for a stroke to go over, begun on it the frame after it is
  /// told whole.
  late final _LaidFor<_ToolPath, _StrokeLaying> _asAGround = (
    whole: _path,
    areaOf: (laid) => laid.ground,
    goesOn: _nextShare.ask,
    drop: _dropTheStroke,
  );

  /// Lays [area] with no wait for the GPU, once it is ready.
  void _layOnceTold<W extends Object, L extends Object>(
    _ShapeLaying area,
    _LaidFor<W, L> laidFor,
  ) {
    if (!area.area.ready()) {
      _nextShare.ask();
      return;
    }
    area.layOnceTold(
      (laid) => _told(laid, laidFor),
      unput: (laid) => _unput(laid, laidFor),
    );
  }

  /// The area being laid is whole: up now, in no frame of the app's where the
  /// canvas is seen beneath the window. ⛔The next is begun at a frame, though:
  /// what its pieces take of this thread is a frame's to bear once.
  void _putUpTheArea() {
    final laying = _area.laying!;
    if (_area.laid() != null) {
      _state._overlay.showResult(
        base: laying.base,
        blend: laying.area.blend,
        tiles: laying.tiles.values.toList(),
      );
    }
    // 「앞의 것을 다 그리면 지금 손 위치로 한 번 더」.
    if (_area.layTheNewest()) {
      _nextShare.ask();
    }
  }

  /// [area] told whole, or given up. Whole, what it is [laidFor] goes on;
  /// given up, so is what it lays, and the newest asked meanwhile is begun.
  /// An area no longer being laid was let go of meanwhile, and is nothing.
  void _told<W extends Object, L extends Object>(
    _ShapeLaying area,
    _LaidFor<W, L> laidFor,
  ) {
    final laying = laidFor.whole.laying;
    if (!_state.mounted ||
        laying == null ||
        !identical(laidFor.areaOf(laying), area)) {
      return;
    }
    area.failed ? _giveUp(laidFor.whole) : laidFor.goesOn();
  }

  void _giveUp<W extends Object, L extends Object>(LaidWhole<W, L> whole) {
    if (whole.layingGivenUp() && whole.layTheNewest()) {
      _nextShare.ask();
    }
  }

  /// Tiles [area] answered were not put after all: up, what it is [laidFor]
  /// is laid again, dropped first; whole and not up yet, it is given up
  /// ([_giveUp]); still being laid, it is given up as it ends. One landed or
  /// let go of is nothing.
  void _unput<W extends Object, L extends Object>(
    _ShapeLaying area,
    _LaidFor<W, L> laidFor,
  ) {
    if (!_state.mounted) {
      return;
    }
    final (:whole, :areaOf, goesOn: _, :drop) = laidFor;
    final laying = whole.laying;
    if (laying != null && identical(areaOf(laying), area) && area.done) {
      _giveUp(whole);
      return;
    }
    final shown = whole.shown;
    if (shown == null || !identical(areaOf(shown), area)) {
      return;
    }
    final wanted = whole.wanted;
    drop();
    if (wanted != null && whole.ask(wanted)) {
      _nextShare.ask();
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
    if (!_groundWhole(laying)) {
      _layOnceTold(laying.ground!, _asAGround);
      return;
    }
    while (_stepStroke(laying)) {
      if (clock.elapsed >= shapeShowFrameShare) {
        _pile(laying);
        _nextShare.ask();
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
      _nextShare.ask();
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
      // Pre-blended against what it is laid on: the cel, or the cel with
      // its ground laid — as it will be once the ground lands under it
      // ([_landTheGround]).
      _state._overlay._overlayModel.preBlendBase =
          laying.ground?.laidOn ?? _state.widget.celNow();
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
        source: _state._onTheCel.rasterizer!,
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
    final region = _state._onTheCel.rasterizer!.blendFrom(
      laying.made,
      from: from,
    );
    laying.piled = laying.made.length;
    if (region != null) {
      laying.touched = laying.touched?.union(region) ?? region;
    }
  }

  /// [laying], whole — over its ground where it has one — in place of the
  /// stroke on screen.
  void _putUp(_StrokeLaying laying) {
    final overlay = _state._overlay._overlayModel
      ..showStaged(laying.made, ground: [...?laying.ground?.tiles.values]);
    final touched = laying.touched;
    if (!laying.staged && touched != null) {
      overlay.updateRegion(
        source: _state._onTheCel.rasterizer!,
        region: touched,
      );
    }
    _rasterHolds = laying;
  }
}

/// What an area is laid for: the [whole] that lays it, or lays what goes over
/// it ([areaOf] finds it there), what [goesOn] once it is told whole, and
/// what is [drop]ped where its tiles are not put after all.
typedef _LaidFor<W extends Object, L extends Object> = ({
  LaidWhole<W, L> whole,
  _ShapeLaying? Function(L laid) areaOf,
  VoidCallback goesOn,
  VoidCallback drop,
});

/// A dragged shape's next share, laid at the next frame's start as a
/// stroke's step is ([_BrushEditOverlay._stepAtTheNextFrame]): in a frame
/// drawn for what it puts up, and not for the laying ([LookOnce]). ↩️Each
/// laying asked for the app's window to be drawn again (till 2027-01-02,
/// card F-783).
class _NextShare {
  _NextShare(this._state, this._lays);

  final _InteractiveBrushEditCanvasViewState _state;
  final VoidCallback _lays;

  final LookOnce _frame = LookOnce();

  /// Whether the frames that were being drawn when it was due are up
  /// ([_waitsForTheFramesDrawn]).
  bool _waited = false;

  void ask() => _frame.ask((_) {
    if (_state.mounted && !_waitsForTheFramesDrawn()) {
      _lays();
    }
  });

  /// Whether it waits for the frames being drawn now, and for none begun
  /// after them.
  ///
  /// 🚨ONCE, NOT TILL NONE IS BEING DRAWN. The line in the hand is in the
  /// canvas's picture, and each move of the hand draws that: one is being
  /// drawn whenever this asks, for as long as the hand goes on. ↩️Asked
  /// again each time, a shape dragged without a rest stood as it was first
  /// laid till the hand did (검증/서피스 2027-01-02: 「처음의 점 그대로 서
  /// 있다가, 손이 멈춘 뒤에야 선이 된다」 — from the day the line went into
  /// the picture, d772da8be3; 1.0.1 drew it over that).
  bool _waitsForTheFramesDrawn() {
    final waits =
        !_waited &&
        _state._heldForTheFramesDrawn(() {
          _waited = true;
          ask();
        });
    _waited = false;
    return waits;
  }
}

/// One area being laid: its pieces asked for one at a time, each laid —
/// as the fill's result tiles — on the cel with the pieces before it.
class _ShapeLaying {
  _ShapeLaying(
    this.area, {
    required this.base,
    required this.layerId,
    required this.pictureId,
  }) : _pieces = area.pieces().iterator,
       _laidOn = base;

  final ShapeArea area;

  /// The cel as the shape found it — what its tiles were made against.
  final BitmapSurface base;
  final LayerId layerId;
  final PictureId pictureId;
  final Iterator<BrushDab> _pieces;

  /// [base] with every piece laid so far: the next piece is laid on it, so
  /// two pieces sharing a tile of the cel make one tile with both.
  BitmapSurface _laidOn;

  /// [base] with every piece laid so far — the cel as it stands once this
  /// lands, whole: what a stroke laid over it is laid on.
  BitmapSurface get laidOn => _laidOn;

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
        pictureId: pictureId,
      ),
    );
    return true;
  }

  /// Lays every piece as [layNext] does, with no wait for the GPU
  /// ([promoteFillDabOnceTold]) — and tells [then] once [done], or [failed];
  /// [unput] where tiles it answered were not put after all. Asked once.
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
    var more = _pieces.moveNext();
    while (!failed && more) {
      final asked = <Future<List<PromotedStrokeTile>>>[];
      more = _askTheNextTogether(asked, unput);
      for (final laid in await Future.wait(asked)) {
        _put(laid);
      }
    }
    done = !failed;
  }

  /// Asks the piece [_pieces] stands on, into [asked], and each after it
  /// that shares no tile of the cel with one asked here — no more of them
  /// than [shapeShowFrameShare] takes of this thread. Whether one is left.
  ///
  /// 🔬Card F-783 (검증/서피스 2027-01-02): a gradient dragged came 9 to 10
  /// pictures a second. ↩️Each piece — a run along one row of tiles — was
  /// asked once the one before it was told: an area ten rows high went to
  /// the GPU and back ten times, a frame of the canvas between any two.
  bool _askTheNextTogether(
    List<Future<List<PromotedStrokeTile>>> asked,
    void Function(_ShapeLaying laying) unput,
  ) {
    final clock = Stopwatch()..start();
    final taken = <TileCoord>{};
    do {
      final dab = _pieces.current;
      final its = dab.stamp!
          .landingRect(dab.center)
          .toTileCoords(tileSize: base.tileSize);
      if (its.any(taken.contains)) {
        return true;
      }
      taken.addAll(its);
      asked.add(
        promoteFillDabOnceTold(
          (
            surface: _laidOn,
            dab: _nextDab(),
            blendMode: area.blend,
            selection: area.selection(),
          ),
          unput: () {
            failed = true;
            unput(this);
          },
        ),
      );
      if (!_pieces.moveNext()) {
        return false;
      }
    } while (clock.elapsed < shapeShowFrameShare);
    return true;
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
/// A stroke the tool lays: its path, the one pressure it is laid at and
/// the area it is laid over, if any ([ShapeShow.showStroke]). The same path
/// at another pressure, or over another area, is another stroke.
typedef _ToolPath = ({
  List<CanvasPoint> points,
  double pressure,
  ShapeArea? under,
});

/// Whether [a] is [b] — the same points, at the same pressure, over the
/// same area's shape.
bool _samePath(_ToolPath? a, _ToolPath b) =>
    a != null &&
    a.pressure == b.pressure &&
    a.under?.shape == b.under?.shape &&
    listEquals(a.points, b.points);

class _StrokeLaying {
  _StrokeLaying(this.path, {this.ground})
    : waypoints = _strokeWaypoints(path.points);

  final _ToolPath path;

  /// The area the stroke is laid over, laid first ([_ToolPath.under]).
  final _ShapeLaying? ground;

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
