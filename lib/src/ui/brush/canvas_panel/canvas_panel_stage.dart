part of '../brush_canvas_panel.dart';

/// WHERE A SELECTION STANDS ON CONTENT THAT IS NOT ONE CEL ([ContentStage]):
/// which stage is up, the press that takes another, and what of the
/// selection the content hears.
///
/// A collaborator of `_BrushCanvasPanelState`, as the selection's seat is
/// (`canvas_panel_selection.dart`). On one cel there is no stage but the
/// canvas ([_BrushCanvasPanelState._selectionStage]).
class _CanvasPanelStage implements SelectionStage {
  _CanvasPanelStage(this._state);

  final _BrushCanvasPanelState _state;

  ContentMarks? get _marks => _state.widget.contentMarks;

  CanvasSelectionRegion? get _region => _state.widget.selectionCommands?.region;

  /// The picture the stage is — null for the paper.
  ContentPlace? _on;

  /// Whether a press took [_on] and what it began is still in the hand: the
  /// selection it found stands on its own stage till that is through.
  bool _taken = false;

  /// Where a press of the move tool was with nothing selected — what is
  /// lifted then: a sheet has no one picture to stand for 「the whole」.
  ContentPlace? _pressed;

  /// Which picture each region was selected in ([_on]) — kept beside the
  /// region, so a step of the history that puts one back puts its stage
  /// back.
  final Expando<({ContentPlace? on})> _whose = Expando();

  /// The picture the stage is now: the standing region's, but where a press
  /// took another. A region first seen is the stage's it was made on.
  ContentPlace? get _onNow {
    final region = _region;
    if (region == null) {
      return _on;
    }
    final whose = _whose[region];
    if (whose == null) {
      _whose[region] = (on: _on);
    } else if (!_taken) {
      _on = whose.on;
    }
    return _on;
  }

  /// The stage as it was last up: a picture's place is still known while
  /// its page is off the screen.
  ContentStage? _lastUp;

  ContentStage? get now {
    final on = _onNow;
    if (_marks?.stageOn(on) case final up?) {
      _lastUp = up;
    }
    return _lastUp?.on == on ? _lastUp : null;
  }

  @override
  CanvasViewport through(CanvasViewport panel) => _onNow == null
      ? panel
      : now?.viewport(panel) ?? panel;

  @override
  PasteboardWall wallOr(PasteboardWall panel) =>
      _onNow == null ? panel : now?.wall ?? panel;

  @override
  bool holds(CanvasSelectionRegion region) {
    final on = _onNow;
    final whose = _whose[region];
    return (whose == null || whose.on == on) && (on == null || now != null);
  }

  @override
  bool get lifts => cels.isNotEmpty;

  @override
  void takenAt(Offset position) {
    final marks = _marks;
    if (marks == null) {
      return;
    }
    final global = _state._box.localToGlobal(position);
    final tool = _state._brush.tool;
    ContentPlace? picture;
    if (tool == CanvasTool.move) {
      final pressed = marks.placeAt(global, pressed: true);
      if (pressed == null) {
        return;
      }
      _pressed = pressed;
      picture = marks.pictureAt(global);
    } else {
      _pressed = null;
      picture = tool == CanvasTool.select ? marks.pictureAt(global) : null;
    }
    _onNow;
    _state._rebuild(() {
      _on = picture;
      _taken = true;
    });
  }

  /// The channel, or a drag on it, moved: a region made is this stage's, and
  /// what a press took is let go of once nothing of it is in the hand.
  void heard() {
    if (_marks == null) {
      return;
    }
    _onNow;
    if (!_state._selectionDragActive &&
        !(_state.widget.selectionCommands?.hasOpenPolygon ?? false)) {
      _taken = false;
    }
  }

  /// What a lift takes up here ([_BrushCanvasPanelState._celsUnderfoot]):
  /// every cel of the stage the selection reaches — with none, the one the
  /// press was on.
  List<_Underfoot> get cels {
    final region = _region;
    final up = now?.cels ?? const <ContentLiftCel>[];
    return [
      for (final cel
          in region == null
              ? _pressedOf(up)
              : up.where((cel) => _reaches(region, cel)))
        _Underfoot(
          cel.cel,
          placement: cel.placement,
          live: false,
          keeps: cel.keeps,
        ),
    ];
  }

  /// The one of [up] the press was on — or, its cel gone, as the sheet of a
  /// cut walked away from is, the one seen through the same box now: the box
  /// goes on over its ink (F-86 · F-564). ↩️The cel alone was asked, and the
  /// box walked over found nothing to take up.
  Iterable<ContentLiftCel> _pressedOf(List<ContentLiftCel> up) {
    final pressed = _pressed;
    final its = up.where((cel) => cel.cel.key == pressed?.cel);
    return its.isNotEmpty
        ? its
        : up.where((cel) => cel.window == pressed?.window);
  }

  static bool _reaches(CanvasSelectionRegion region, ContentLiftCel cel) {
    final keeps = cel.keeps?.selectedBounds;
    final placement = cel.placement;
    if (keeps == null || placement == null) {
      return true;
    }
    return region.mayCover(
      DirtyRegion.wholePixelsOf(
        placedRectBounds(
          placement,
          Rect.fromLTRB(keeps.left, keeps.top, keeps.right, keeps.bottom),
        ),
      ),
    );
  }

  /// [cel]'s place in what is landed ([ContentLiftCel.landIn]).
  void Function(VoidCallback land)? landInOf(BrushFrameKey cel) {
    for (final up in now?.cels ?? const <ContentLiftCel>[]) {
      if (up.cel.key == cel) {
        return up.landIn;
      }
    }
    return null;
  }

  // ── what the content hears ──────────────────────────────────────────

  /// What is selected, as the content asks it ([ContentMarks.keepsInside]).
  ContentSelected? _selected() {
    final region = _region;
    _onNow;
    return region == null
        ? null
        : (
            region: region,
            on: _whose[region]?.on,
            options: _state._brush.selectionMaskOptions,
          );
  }

  void bind() {
    final marks = _marks;
    if (marks == null) {
      return;
    }
    marks.keepsInside(_selected);
    _state.widget.selectionCommands?.itsWall = () =>
        wallOr(_state._stagePasteboard);
  }

  void dispose() {
    if (_marks case final marks?) {
      marks.keepsInside(null);
      _state.widget.selectionCommands?.itsWall = null;
    }
  }

  /// [point] of the stage's canvas on the screen.
  Offset onTheScreen(CanvasPoint point) {
    final local = through(
      _state._viewportState._viewport,
    ).canvasToViewport(point);
    return _state._box.localToGlobal(Offset(local.x, local.y));
  }

  /// [point] of the stage's canvas on the panel's.
  CanvasPoint pointOnThePanel(CanvasPoint point) {
    if (_onNow == null) {
      return point;
    }
    final panel = _state._viewportState._viewport;
    final at = through(panel).canvasToViewport(point);
    return panel.viewportToCanvas(ViewportPoint(x: at.x, y: at.y));
  }

  /// [region] of the stage's canvas on the panel's.
  CanvasSelectionRegion onThePanel(CanvasSelectionRegion region) =>
      _onNow == null ? region : region.mapped(pointOnThePanel);
}

/// WHAT IS LIFTED OFF CONTENT THAT IS NOT ONE CEL, as the content shows it
/// ([ContentHeld]): each cel with the hole the lift cut, and over every one
/// of them whatever the hand carries there — off its own cel or another's.
class _LiftOnTheContent {
  _LiftOnTheContent(this._lift);

  final _CanvasPanelLift _lift;

  ({ContentStage stage, List<_LiftedCel> cels})? _up;

  /// What the content shows for the lift — null while none is up.
  ContentHeld? get held => _up == null ? null : _held;

  late final ContentHeld _held = (
    under: (key, cel) => _lift.holedSurfaceFor(key) ?? cel,
    over: (_) => null,
    floats: (key) => _floats[key] ??= ValueNotifier(_floatsOver(key)),
  );

  /// What floats over each cel asked — read by the painters of the cels, so
  /// a hand carrying it builds nothing.
  final Map<BrushFrameKey, ValueNotifier<List<RowFloat>>> _floats = {};

  void lifted(ContentStage stage, List<_LiftedCel> cels) {
    _up = (stage: stage, cels: cels);
    for (final cel in cels) {
      cel.ownSlot?.addListener(_carried);
    }
  }

  void letGo() {
    for (final cel in _up?.cels ?? const <_LiftedCel>[]) {
      cel.ownSlot?.removeListener(_carried);
    }
    _up = null;
    _carried();
    _floats.clear();
  }

  void _carried() {
    for (final MapEntry(:key, value: floats) in _floats.entries) {
      floats.value = _floatsOver(key);
    }
  }

  List<RowFloat> _floatsOver(BrushFrameKey key) {
    final up = _up;
    if (up == null) {
      return const [];
    }
    return [
      for (final placement in up.stage.placementsOf(key))
        for (final cel in up.cels)
          if (cel.ownSlot?.value case final float? when !float.isEmpty)
            // On a stage of one cel it is shown as the canvas's rows show
            // theirs, its landing where its own pixels are not what lands.
            if (up.stage.on == null)
              (preview: float, canvasToRow: placementUndone(placement))
            else
              float.shownOn(const [], canvasToRow: _lift.canvasToRowOf(key)),
    ];
  }
}
