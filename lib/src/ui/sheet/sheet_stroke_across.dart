import 'dart:typed_data';
import 'dart:ui' show Offset, Path, Rect;

import '../../models/bitmap_surface.dart';
import '../../models/brush_dab.dart';
import '../../models/brush_edit_canvas_input_settings.dart';
import '../../models/canvas_point.dart';
import '../../models/dirty_region.dart';
import '../../models/guide_transform.dart';
import '../../services/brush_dab_dirty_region.dart';
import '../../services/brush_stroke_commit_data.dart';
import '../../services/brush_stroke_dabs.dart';
import '../../services/canvas_segment_clipper.dart';
import '../../services/input/pen_readings.dart';
import '../../services/layer_pose_matrix.dart' show placedRectBounds;
import '../../services/selection_clip.dart';
import '../canvas/active_stroke_overlay.dart';
import '../canvas/stroke_goes_on.dart';
import '../canvas/stroke_on_a_cel.dart';
import 'sheet_windows.dart';

/// Another window of the sheet as a mark on one of them reaches it: what of
/// its cel it keeps, and the way there.
final class SheetPlaneMap {
  SheetPlaneMap._(this._ground, this._windows, this._index, GuideTransform on)
    : way = paperOntoTheCelOf(_windows[_index]).compose(on);

  final SheetStrokeGround _ground;
  final List<SheetWindow> _windows;
  final int _index;

  SheetWindow get window => _windows[_index];

  /// What of its cel the window keeps ([SheetStrokeGround.keepsAt]). Worked
  /// out where it is asked: most marks come to no other window.
  late final SelectionClip? keeps = _ground.keepsAt(_windows, _index);

  /// What the window keeps of the pixels [dabs] can lay on — null where the
  /// GPU would be asked for it ([SelectionClip.readsHere]).
  ///
  /// 🚨ASKED ONCE FOR THE STROKE. ↩️A dab at a time, each a wait for the GPU:
  /// 🔬검증/맥 2027-01-02 (card F-778), a MacBook Neo, a stroke of 606 dabs
  /// drawn in a conte's picture stood the app still for 236–267 ms as the pen
  /// lifted, asking of the cell under it, and the next stroke was heard late.
  _Kept? _keptUnder(List<BrushDab> dabs) {
    final keeps = this.keeps;
    if (keeps != null && !keeps.readsHere) {
      return null;
    }
    final reached = dabs
        .map(dirtyRegionForBrushDab)
        .nonNulls
        .fold<DirtyRegion?>(null, (all, one) => all?.union(one) ?? one);
    final box = switch (keeps?.box) {
      (:final left, :final top, :final width, :final height) =>
        reached?.intersection(
          DirtyRegion(
            left: left,
            top: top,
            rightExclusive: left + width,
            bottomExclusive: top + height,
          ),
        ),
      null => null,
    };
    return box == null ? const _Kept.none() : _Kept(box, keeps!);
  }

  /// Whether [stroke], cut to what the window [keeps], leaves anything on its
  /// cel. One that only came near leaves nothing — no block, no cut — though
  /// its tip's box reached a tile there: pen-up hands over every tile the
  /// stroke reached, whatever is on it.
  ///
  /// ⚠️The ink is asked for only where the line never came in and the cel
  /// held nothing there: one the engine alone holds is waited for.
  bool isMarkedBy(BrushStrokeCommitData stroke) {
    final tiles = stroke.promotedTiles;
    if (tiles == null) {
      return true;
    }
    final kept = _keptUnder(stroke.sourceDabs);
    if (kept != null && !kept.isAny) {
      return false;
    }
    return kept != null &&
            stroke.sourceDabs.any((dab) => kept.takes(dab.center)) ||
        tiles.any(
          (laid) =>
              stroke.promotedBase?.tileAt(laid.coord) != null ||
              laid.tile.hasInk,
        );
  }

  /// The way there, from the cel the mark is made on.
  final GuideTransform way;

  /// [point] of the cel the mark is made on, on this window's.
  CanvasPoint point(CanvasPoint point) => way.apply(point);

  /// Where the window lies on its cel.
  Rect get box => placedRectBounds(
    paperOntoTheCelOf(window),
    window.documentRect,
  );
}

/// What a window keeps of its cel over a box of it, read there once.
final class _Kept {
  _Kept(DirtyRegion box, SelectionClip keeps)
    : _box = box,
      _bytes = keeps.maskFor(
        left: box.left,
        top: box.top,
        width: box.rightExclusive - box.left,
        height: box.bottomExclusive - box.top,
      );

  const _Kept.none() : _box = null, _bytes = null;

  final DirtyRegion? _box;
  final Uint8List? _bytes;

  /// Whether it keeps any pixel there.
  bool get isAny => _bytes?.any((byte) => byte > 0) ?? false;

  /// Whether it keeps what lies at [point].
  bool takes(CanvasPoint point) {
    final (box, bytes) = (_box, _bytes);
    if (box == null || bytes == null) {
      return false;
    }
    final (x, y) = (point.x.floor() - box.left, point.y.floor() - box.top);
    final width = box.rightExclusive - box.left;
    return x >= 0 &&
        x < width &&
        y >= 0 &&
        y * width < bytes.length &&
        bytes[y * width + x] > 0;
  }
}

/// The planes under a mark made on [from]: every other of [windows] that
/// takes ink, bottom of the stack first, each with the way from [from]'s
/// cel to its own. ONE question for whatever marks a sheet — a stroke's
/// line, a shape's outline, a point pressed.
List<SheetPlaneMap> sheetPlanesUnder(
  List<SheetWindow> windows, {
  required SheetWindow from,
  required SheetStrokeGround ground,
}) {
  final toPaper = paperOntoTheCelOf(from).back;
  if (toPaper == null) {
    return const [];
  }
  return [
    for (final (index, window) in windows.indexed)
      if (window.id != from.id && window.shows != null)
        SheetPlaneMap._(ground, windows, index, toPaper),
  ];
}

/// The paper onto [window]'s cel: the one map the window has
/// ([SheetWindow.surfacePointOf]).
GuideTransform paperOntoTheCelOf(SheetWindow window) => GuideTransform.of(
  (point) => window.surfacePointOf(Offset(point.x, point.y)),
);

/// What a stroke running on over a sheet asks of it.
abstract interface class SheetStrokeGround {
  /// The sheet's windows now, bottom of the stack first.
  List<SheetWindow> get strokeWindows;

  /// Every window of the papers on screen, one too far off to be drawn
  /// through among them: a fill reaches it, and lands in it.
  List<SheetWindow> get fillWindows;

  /// [window]'s cel as it stands.
  BitmapSurface celOf(SheetWindow window);

  /// What of its cel the window at [index] of [windows] keeps of a mark
  /// made now: what it shows ([sheetInkRegionOf]), and of that what is
  /// selected on the sheet — null where nothing.
  SelectionClip? keepsAt(List<SheetWindow> windows, int index);

  /// What shows a stroke on [window] ([SheetInkStrokes.of]).
  ActiveStrokeOverlayModel strokeOn(SheetWindow window);

  /// Whether a mark on [window]'s cel may begin.
  bool mayMark(SheetWindow window);

  /// Says why a window the stroke came to takes no ink.
  void refuse(String why);

  /// Lands [stroke] on [window]'s cel, cut to what it [keeps].
  void land(
    SheetWindow window,
    SelectionClip keeps,
    BrushStrokeCommitData stroke,
  );
}

/// 🚨★★★A STROKE ON A SHEET RUNS ON INTO THE NEXT BOX (유저 2026-12-30,
/// F-756: 「그냥 한 스트로크에서 다른칸. 더 넘어서 그림칸까지 이어지게하고싶음.
/// 그림칸에서 시작한 스트로크라도 내용이나 대사쪽으로 한 스트로크로 쓸수있게.
/// 물론 언두한번에 돌아가고. 다른칸에도 그려지고. 물론 잉크는 칸별로 나누는
/// 시스템은 동일하니 칸을 이동하면 그림이 잘려서 이동하는걸로 문제없음」): the
/// window the pen came down in hears the hand, and what it lays is laid on
/// every other window's cel it comes to — each keeping only what it shows
/// ([sheetInkRegions]) — and lands on each, in the stroke's one step
/// ([HistoryGestures.open]).
///
/// 🗣️유저 2026-12-30 (F-756-Q1 · Q2): 「칸마다 제 굵기로, 옆칸에만」 — the
/// line is one, and each window's cel takes it as the brush drawn there
/// lays it ([BrushStrokeDabs]): its size a cel's pixels, its spacing counted
/// along that cel's own line. And no part of it is kept but where it is
/// seen: ↩️from 09-30 (H49) a picture's stroke went on into its cut's canvas
/// past the camera.
///
/// ↩️A stroke was the window's it began in from 2026-09-30 (H49), and for the
/// five days before it every window heard every stroke and steadied, pressed
/// and threw its own.
final class SheetStrokeAcross implements StrokeGoesOn {
  SheetStrokeAcross({required this.from, required SheetStrokeGround ground})
    : _ground = ground;

  /// The id of the window whose view hears the hand.
  final String from;

  final SheetStrokeGround _ground;

  _Running? _running;

  @override
  void begins(BrushEditCanvasInputSettings stroke, StrokeOpening from) {
    ends();
    final windows = _ground.strokeWindows;
    final own = windows.where((window) => window.id == this.from).firstOrNull;
    if (own != null) {
      _running = _Running(_ground, own, stroke, from);
    }
  }

  @override
  void presses(PenReadings readings, {double? directionDegrees}) =>
      _running?.press(readings, directionDegrees);

  @override
  void goesTo(PenPoint to) => _running?.goTo(to);

  @override
  void looksAhead(PenPoint? to) => _running?.looksAhead(to);

  @override
  bool get waits => _running?.waits ?? false;

  @override
  void lays() => _running?.lay();

  @override
  void lands() {
    final running = _running;
    _running = null;
    running?.land();
  }

  @override
  void ends() {
    final running = _running;
    _running = null;
    running?.drop();
  }
}

/// The windows of a sheet that take no ink, each saying why once a mark
/// comes to it — at the cursor, as the canvas does on an empty cell.
final class SheetRefusals {
  SheetRefusals(this._windows, {required void Function(String why) refuse})
    : _refuse = refuse,
      _yetToSay = [
        for (final window in _windows)
          if (window.refusal != null) window,
      ];

  final List<SheetWindow> _windows;
  final void Function(String why) _refuse;
  final List<SheetWindow> _yetToSay;

  /// Those the line from [from] to [to], both on the paper, crosses.
  void along(Offset from, Offset to) => _say((window) {
    final across = const CanvasSegmentClipper().clip(
      previous: CanvasPoint(x: from.dx, y: from.dy),
      current: CanvasPoint(x: to.dx, y: to.dy),
      wall: DirtyRegion.wholePixelsOf(window.documentRect),
    );
    return across == null
        ? null
        : Offset(
            (across.start.x + across.end.x) / 2,
            (across.start.y + across.end.y) / 2,
          );
  });

  /// Those [outline], on the paper, goes round.
  void within(List<Offset> outline) {
    if (_yetToSay.isEmpty) {
      return;
    }
    final inside = Path()..addPolygon(outline, true);
    _say((window) {
      final middle = window.documentRect.center;
      return inside.contains(middle) ? middle : null;
    });
  }

  /// Those what is laid over [box], of the paper, comes to.
  void over(Rect box) => _say((window) {
    final shared = box.intersect(window.documentRect);
    return shared.isEmpty ? null : shared.center;
  });

  /// Those a mark comes to at the point [comesTo] answers, where they are
  /// the window on top.
  void _say(Offset? Function(SheetWindow window) comesTo) {
    _yetToSay.removeWhere((window) {
      final at = comesTo(window);
      if (at == null || sheetInkOwnerAt(_windows, at)?.id != window.id) {
        return false;
      }
      _refuse(window.refusal!);
      return true;
    });
  }
}

/// One stroke on its way over the sheet, begun on [own].
final class _Running {
  _Running(
    this._ground,
    SheetWindow own,
    this._stroke,
    this._from,
  ) : _windows = _ground.strokeWindows,
      _toPaper = paperOntoTheCelOf(own).back,
      _at = _from.at {
    _planes = [
      for (final map in sheetPlanesUnder(_windows, from: own, ground: _ground))
        _PlaneStroke(map, _stroke, _from.at),
    ];
    _refusing = SheetRefusals(_windows, refuse: _ground.refuse);
  }

  final SheetStrokeGround _ground;
  final BrushEditCanvasInputSettings _stroke;
  final List<SheetWindow> _windows;
  final GuideTransform? _toPaper;
  final StrokeOpening _from;

  /// What the pen read at the press, and which way it set off — null till
  /// it is painted.
  ({PenReadings readings, double? directionDegrees})? _press;

  /// The line since, on the cel it was begun on.
  final List<PenPoint> _line = [];

  /// Where the line is, on the cel it was begun on.
  CanvasPoint _at;

  late final List<_PlaneStroke> _planes;

  late final SheetRefusals _refusing;

  void press(PenReadings readings, double? directionDegrees) {
    _press = (readings: readings, directionDegrees: directionDegrees);
    for (final plane in _planes) {
      if (plane.isNear(_from.at)) {
        _walkOn(plane);
      }
    }
  }

  void goTo(PenPoint to) {
    _refuseAlong(_at, to.position);
    _at = to.position;
    _line.add(to);
    for (final plane in _planes) {
      if (plane.walks) {
        plane.goesTo(to);
      } else if (plane.isNear(to.position)) {
        _walkOn(plane);
      }
    }
  }

  void looksAhead(PenPoint? to) {
    for (final plane in _planes) {
      if (!plane.walks && to != null && plane.isNearing(to.position)) {
        _walkOn(plane);
      }
      plane.looksAhead(to);
    }
  }

  /// The line comes near [plane] for the first time: the brush walks it
  /// there from its beginning, so it is as far along — in its 入り, its
  /// dice, the way it goes — as the line is.
  void _walkOn(_PlaneStroke plane) {
    plane.begins(_stroke, _from);
    if (_press case (:final readings, :final directionDegrees)?) {
      plane.presses(readings, directionDegrees);
    }
    _line.forEach(plane.goesTo);
  }

  /// Has each refusing window the line crosses from [from] to [to] say why,
  /// once.
  void _refuseAlong(CanvasPoint from, CanvasPoint to) {
    if (_toPaper case final toPaper?) {
      Offset onPaper(CanvasPoint point) {
        final there = toPaper.apply(point);
        return Offset(there.x, there.y);
      }

      _refusing.along(onPaper(from), onPaper(to));
    }
  }

  bool get waits => _planes.any((plane) => plane.waits);

  void lay() {
    for (final plane in _planes) {
      if (plane.waits) {
        plane.lays(open: _open);
      }
    }
  }

  /// The stroke on [map]'s cel, standing and with nothing laid yet — null
  /// where no mark may begin there.
  StrokeOnACel? _open(SheetPlaneMap map) {
    final SheetPlaneMap(:window, :keeps) = map;
    // Read as the stroke lands ([SheetPlaneMap.isMarkedBy]).
    keeps?.asksAhead();
    return keeps != null && _ground.mayMark(window)
        ? (StrokeOnACel(
            celNow: () => _ground.celOf(window),
            overlayNow: () => _ground.strokeOn(window),
            onLanded: (stroke) {
              if (map.isMarkedBy(stroke)) {
                _ground.land(window, keeps, stroke);
              }
            },
          )
            ..open(_stroke)
            ..stand(_stroke, within: keeps))
        : null;
  }

  void land() {
    for (final plane in _planes) {
      plane.lands(_stroke);
    }
  }

  void drop() {
    for (final plane in _planes) {
      plane.on?.drop();
    }
  }
}

/// The stroke on one plane: the brush walked along the line as it lies
/// there, from when it first comes near, and what it lays shown once it
/// comes to the window.
final class _PlaneStroke {
  factory _PlaneStroke(
    SheetPlaneMap map,
    BrushEditCanvasInputSettings stroke,
    CanvasPoint from,
  ) {
    final box = map.box;
    return _PlaneStroke._(
      map,
      box,
      DirtyRegion.wholePixelsOf(box.inflate(strokeReachOf(stroke))),
      map.point(from),
    );
  }

  _PlaneStroke._(this._map, this._box, this._wall, this._at);

  final SheetPlaneMap _map;
  final Rect _box;

  /// Past this the line lays nothing the window shows.
  final DirtyRegion _wall;

  /// Where the line is, while it has not come near.
  CanvasPoint _at;

  /// The brush on this cel, from when the line first comes near.
  BrushStrokeDabs? _dabs;

  bool get walks => _dabs != null;

  /// The stroke as the cel has it, from where it first comes to the window.
  StrokeOnACel? on;

  /// Whether no mark may begin on the cel.
  bool _shut = false;

  /// Its dabs not laid yet.
  final List<BrushDab> _waiting = [];

  /// Whether one of them comes to the window: the others are laid with it.
  bool _comes = false;

  /// What is shown past them ([StrokeGoesOn.looksAhead]), and whether it is
  /// what the last step showed.
  List<BrushDab> _ahead = const [];
  bool _aheadIsShown = true;

  bool get waits => _comes && (_waiting.isNotEmpty || !_aheadIsShown);

  /// Whether the line comes near on its way to [to].
  bool isNear(CanvasPoint to) {
    final near = isNearing(to);
    _at = _map.point(to);
    return near;
  }

  /// [isNear], the line left where it is.
  bool isNearing(CanvasPoint to) =>
      const CanvasSegmentClipper().clip(
        previous: _at,
        current: _map.point(to),
        wall: _wall,
      ) !=
      null;

  void begins(BrushEditCanvasInputSettings stroke, StrokeOpening from) {
    _dabs = BrushStrokeDabs(
      stroke,
      from: (
        at: _map.point(from.at),
        dice: from.dice,
        length: switch (from.length) {
          final length? => length * _map.way.grows,
          null => null,
        },
      ),
      wall: _wall,
    );
  }

  void presses(PenReadings readings, double? directionDegrees) => _hears(
    _dabs?.press(
      readings,
      directionDegrees: switch (directionDegrees) {
        final degrees? => _map.way.mapTipAngleDegrees(degrees),
        null => null,
      },
    ),
  );

  void goesTo(PenPoint to) => _hears(_dabs?.goTo(_here(to)));

  /// [to] as it lies on this cel.
  PenPoint _here(PenPoint to) =>
      (position: _map.point(to.position), readings: to.readings);

  void _hears(List<BrushDab>? dabs) {
    if (_shut || dabs == null) {
      return;
    }
    _waiting.addAll(dabs);
    _comes = _comes || dabs.any(_reachesTheWindow);
  }

  bool _reachesTheWindow(BrushDab dab) =>
      dirtyRegionForBrushDab(dab)?.rect.overlaps(_box) ?? false;

  void looksAhead(PenPoint? to) {
    if (_shut) {
      return;
    }
    final ahead = to == null ? null : _dabs?.ahead(_here(to));
    _aheadIsShown = _ahead.isEmpty && (ahead?.isEmpty ?? true);
    _ahead = ahead ?? const [];
    _comes = _comes || _ahead.any(_reachesTheWindow);
  }

  void lays({required StrokeOnACel? Function(SheetPlaneMap map) open}) {
    final on = this.on ??= open(_map);
    _shut = on == null;
    on?.lay(List.of(_waiting), ahead: _ahead);
    _waiting.clear();
    _aheadIsShown = true;
  }

  void lands(BrushEditCanvasInputSettings stroke) {
    if (_dabs case final dabs?) {
      on?.land(dabs.laid, blendMode: stroke.blendMode, end: dabs.at);
    }
  }
}
