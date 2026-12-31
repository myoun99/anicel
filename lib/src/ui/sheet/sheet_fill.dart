import 'dart:ui' as ui;

import '../../models/bitmap_surface.dart';
import '../../models/brush_blend_mode.dart';
import '../../models/brush_dab.dart';
import '../../models/brush_frame_key.dart';
import '../../models/canvas_point.dart';
import '../../models/canvas_size.dart';
import '../../models/composite_tree.dart';
import '../../models/cut_id.dart';
import '../../models/dirty_region.dart';
import '../../models/frame_id.dart';
import '../../models/guide_transform.dart';
import '../../models/layer_id.dart';
import '../../models/pasteboard_bounds.dart' show PasteboardReach;
import '../../models/project_background.dart' show ProjectBackground;
import '../../models/project_id.dart';
import '../../models/tile_coord.dart';
import '../../models/track_id.dart';
import '../../native/engine_frame_tools.dart';
import '../../services/bitmap_surface_geometry.dart' show tilesBehindWall;
import '../../services/brush_fill_promotion.dart' show promoteFillDabs;
import '../../services/brush_stroke_commit_data.dart';
import '../../services/canvas_flood_fill.dart';
import '../../services/canvas_read_source.dart';
import '../../services/layer_pose_matrix.dart' show placedRectBounds;
import '../../services/selection_clip.dart';
import '../canvas/active_stroke_overlay.dart';
import '../canvas/canvas_layer_stack_view.dart';
import '../canvas/fill_goes_on.dart';
import '../canvas/fill_range_mark.dart';
import '../canvas/shape_show.dart';
import '../playback/stacked_frame_picture.dart' show stackedFrameOf;
import 'sheet_ground.dart';
import 'sheet_reads.dart';
import 'sheet_stroke_across.dart';
import 'sheet_windows.dart';

/// Where a fill is pressed on a sheet: at [point] of [from]'s cel, on
/// [paper].
typedef SheetFillPress = ({
  SheetWindow from,
  CanvasPoint point,
  SheetPaperShown paper,
});

/// The range a fill pressed at [press] of a sheet's [cels] makes over its
/// paper, in the pixels of the cel it was pressed on.
///
/// 🗣️유저 2026-12-30 (sheets-ink-takes-the-canvas-tools-Q2): 「페인트는
/// 참조가 표시면 모두에서고 레이어면 직접 그린 잉크만 포함 … 그림칸 안에서
/// 칠하는거랑 밖에서 칠하는건 나누는게 … 밖에서는 표시면 표시대로하고 레이어면
/// 그림칸의 안쪽으로 새어들어가진 않도록 경계지키는정도」 — read as shown, it
/// stops at anything seen on the paper; read as the layer, at ink alone and
/// at the edge of every picture. The paper's own edge is always its wall.
Future<FillRange?> sheetFillRange(
  SheetFillPress press, {
  required SheetCels cels,
  required FloodFillOptions options,
  required double opacity,
}) async {
  final (:from, :point, :paper) = press;
  final ground = SheetGround.of(from, paper.paper);
  final size = ground.size;
  final ink = [
    for (final window in cels.windows)
      if (window is SheetInkWindow && isSheetWindowOn(window, paper.paper))
        ?_inkOf(window, cels.celOf(window), ground),
  ];
  final read = switch (options.source) {
    CanvasReadSource.display => [
      _Read(
        await sheetUnderItsInk(paper, ground: ground, cels: cels),
        null,
      ),
      ...ink,
    ],
    CanvasReadSource.layer => [
      ...ink,
      ?await _picturesWalled(
        cels.windows,
        ground,
        _farFrom(cels.celOf(from), point),
      ),
    ],
  };
  final range = await fillRangeAt(
    canvasSize: size,
    reads: _readsOf(read, size),
    point: ground.fromCel.apply(point),
    opacity: opacity,
    // The paper's edge walls it, whatever the canvas's fill goes past.
    options: options.copyWith(extendBeyondCanvas: false),
  );
  return range?.onto(ground.toCel, within: ground.onTheCel);
}

/// A row a fill on a sheet reads: [cel], laid [way] — as it lies, null.
final class _Read {
  const _Read(this.cel, this.way);

  final BitmapSurface cel;
  final GuideTransform? way;
}

/// [window]'s ink, [cel], as [window] shows it: a cel goes on past its box
/// where the box was made smaller.
_Read? _inkOf(SheetWindow window, BitmapSurface cel, SheetGround ground) {
  final onTheCel = paperOntoTheCelOf(window);
  final back = onTheCel.back;
  if (back == null || cel.tiles.isEmpty) {
    return null;
  }
  return _Read(
    BitmapSurface(
      canvasSize: cel.canvasSize,
      tileSize: cel.tileSize,
      tiles: tilesBehindWall(
        cel.tiles,
        wall: DirtyRegion.wholePixelsOf(
          placedRectBounds(onTheCel, window.documentRect),
        ),
        tileSize: cel.tileSize,
      ),
    ),
    ground.fromPaper.compose(back),
  );
}

/// The pictures of [ground]'s paper, each a wall of [colour].
Future<_Read?> _picturesWalled(
  List<SheetWindow> windows,
  SheetGround ground,
  ui.Color colour,
) async {
  final outlines = [
    for (final window in windows)
      if (window is SheetPictureWindow &&
          isSheetWindowOn(window, ground.paper))
        [
          for (final corner in window.paperOutline)
            ground.fromPaper.apply(CanvasPoint(x: corner.dx, y: corner.dy)),
        ],
  ].where((outline) => outline.length > 2);
  if (outlines.isEmpty) {
    return null;
  }
  final wall = ui.Paint()
    ..isAntiAlias = false
    ..color = colour;
  return _Read(
    await drawnAsACel(ground.size, (canvas) {
      for (final outline in outlines) {
        canvas.drawPath(
          ui.Path()..addPolygon([
            for (final corner in outline) ui.Offset(corner.x, corner.y),
          ], true),
          wall,
        );
      }
    }),
    null,
  );
}

/// What a fill reads of [rows], bottom first, on no paper of its own.
FillReads _readsOf(List<_Read> rows, CanvasSize size) {
  final EngineFrameTools(:composite, :letters) =
      appEngineFrameToolsOpen ??
      (throw StateError(
        'A fill on a sheet asked for its picture while the engine\'s tools '
        'were not open.',
      ));
  final cels = {for (final (at, row) in rows.indexed) _keyOf(at): row.cel};
  final frame = stackedFrameOf(
    [
      for (final (at, row) in rows.indexed)
        CompositeLeaf<CanvasStackRow>(
          CanvasLayerImageRequest(
            frameKey: _keyOf(at),
            opacity: 1,
            placement: row.way,
          ),
        ),
    ],
    page: (
      canvasSize: size,
      pasteboardReach: PasteboardReach.none,
      paintPaper: false,
      paperBackground: ProjectBackground.defaultBackground,
      look: null,
    ),
    surfaceOf: (cel) => cels[cel],
  );
  return (
    drawn: fillDrawnOf(frame, letters),
    over: (box) => fillPictureOf(frame, composite, letters, box),
  );
}

/// No cel's: the rows are drawn from what [_readsOf] has.
BrushFrameKey _keyOf(int row) => BrushFrameKey(
  projectId: const ProjectId('a fill on a sheet'),
  trackId: const TrackId('a fill on a sheet'),
  cutId: const CutId('a fill on a sheet'),
  layerId: LayerId('$row'),
  pictureId: const PictureId.first(FrameId('a fill on a sheet')),
);

/// An opaque colour as far as can be, channel by channel, from what [cel]
/// has at [at]: one a flood from there does not take for its own.
ui.Color _farFrom(BitmapSurface cel, CanvasPoint at) {
  final x = at.x.floor();
  final y = at.y.floor();
  final side = cel.tileSize;
  final coord = TileCoord.fromPixel(pixelX: x, pixelY: y, tileSize: side);
  int far(int channel) => channel < 128 ? 255 : 0;
  return cel.tiles[coord]?.readPixels((_, pixels) {
        final from = ((y - coord.y * side) * side + x - coord.x * side) * 4;
        return ui.Color.fromARGB(
          255,
          far(pixels[from]),
          far(pixels[from + 1]),
          far(pixels[from + 2]),
        );
      }) ??
      const ui.Color(0xFFFFFFFF);
}

/// What a fill coming out over a sheet asks of it, beside what a stroke
/// does.
abstract interface class SheetFillSeat implements SheetStrokeGround {
  /// Every window a fill comes out on, bottom of the stack first.
  List<SheetWindow> get fillWindows;

  /// [window]'s view's hand for what is laid as an area — null while it has
  /// none up.
  ShapeShow? showOn(SheetWindow window);

  /// Whether a fill pressed on [from] comes out on [window] at all.
  bool fillReaches(SheetWindow window, {required SheetWindow from});

  /// Runs [landings] as one step.
  void asOneStep(void Function() landings);

  /// [land], of what is no drawing of the hand's — a hole, what was carried:
  /// nothing 확정 lays again.
  void put(SheetWindow window, SelectionClip keeps, BrushStrokeCommitData laid);
}

extension SheetDabsLanded on SheetFillSeat {
  /// Lands [dabs] under [blend] on [window]'s cel, whether its view is up or
  /// not, in what it [keeps] — [drawn] by the hand ([land]), or [put].
  void landDabs(
    SheetWindow window,
    List<BrushDab> dabs, {
    required SelectionClip keeps,
    required bool drawn,
    BrushBlendMode blend = BrushBlendMode.color,
  }) {
    final base = celOf(window);
    final tiles = promoteFillDabs(
      surface: base,
      dabs: dabs,
      blendMode: blend,
      selection: keeps,
      layerId: window.key.layerId,
      pictureId: window.key.pictureId,
    );
    if (tiles.isNotEmpty) {
      final laid = BrushStrokeCommitData.ofResult(
        tiles: tiles,
        dabs: dabs,
        blend: blend,
        base: base,
      );
      (drawn ? land : put)(window, keeps, laid);
    }
  }
}

/// 🚨A FILL ON A SHEET COMES OUT IN EVERY BOX IT FLOODS — the range one
/// press found ([sheetFillRange]), and each window's cel keeps what of it
/// the window shows, as a stroke running on does ([SheetStrokeAcross]).
final class SheetFillAcross implements FillGoesOn {
  SheetFillAcross({required this.from, required SheetFillSeat seat})
    : _seat = seat;

  /// The id of the window whose view hears the hand.
  final String from;

  final SheetFillSeat _seat;

  /// The range as each window has it, and which it is.
  (FillRange, List<_FillOnAPlane>)? _on;

  /// Whether it is shown as it will be laid.
  bool _shown = false;

  List<_FillOnAPlane> _planesOf(FillRange range) {
    final now = _on;
    if (now != null && identical(now.$1, range)) {
      return now.$2;
    }
    _letGo();
    final windows = _seat.fillWindows;
    final own = windows.where((window) => window.id == from).firstOrNull;
    final planes = [
      if (own != null)
        for (final map in sheetPlanesUnder(windows, from: own, ground: _seat))
          if (_seat.fillReaches(map.window, from: own))
            _FillOnAPlane(
              map,
              range.onto(
                map.way,
                within: DirtyRegion.wholePixelsOf(map.box),
              ),
            ),
    ];
    _on = (range, planes);
    return planes;
  }

  void _letGo() {
    for (final plane in _on?.$2 ?? const <_FillOnAPlane>[]) {
      if (_shown) {
        _seat.showOn(plane.window)?.drop();
      }
      if (plane.mark != null) {
        _strokeOn(plane).showFillRange(null);
      }
    }
    _shown = false;
    _on = null;
  }

  ActiveStrokeOverlayModel _strokeOn(_FillOnAPlane plane) =>
      _seat.strokeOn(plane.window);

  @override
  void marks(FillRange? range, {required ui.Offset shift}) {
    if (range == null || _shown) {
      _letGo();
    }
    if (range == null) {
      return;
    }
    for (final plane in _planesOf(range)) {
      if (plane.mark case final mark?) {
        _strokeOn(plane).showFillRange(mark.shifted(shift));
      }
    }
  }

  @override
  void shows(FillRange range, FillLaid laid) {
    for (final plane in _planesOf(range)) {
      if (plane.laidAs(laid) case final there?) {
        _seat.showOn(plane.window)?.showLaid(there);
        _shown = true;
      }
    }
  }

  @override
  void lands(
    FillRange range,
    FillLaid laid, {
    required void Function() onItsOwn,
  }) {
    final planes = _planesOf(range);
    _letGo();
    _seat.asOneStep(() {
      onItsOwn();
      for (final plane in planes) {
        _land(plane, laid);
      }
    });
  }

  /// Lands what [plane] takes on its cel — an area straight, its view up or
  /// not; a stroke is its view's to draw.
  void _land(_FillOnAPlane plane, FillLaid laid) {
    final window = plane.window;
    final there = plane.laidAs(laid);
    final keeps = plane.keeps;
    if (there == null || keeps == null || !_seat.mayMark(window)) {
      return;
    }
    if (there.stroke != null) {
      _seat.showOn(window)?.landLaid(there);
    } else if (there.area case final area?) {
      _seat.landDabs(
        window,
        [for (final dab in area.pieces()) dab.underBlend(area.blend)],
        keeps: keeps,
        drawn: true,
        blend: area.blend,
      );
    }
  }
}

/// A fill on another window's cel: its range there — null where it does not
/// come to the window, which what goes over it still may.
final class _FillOnAPlane {
  _FillOnAPlane(this._map, this._range);

  final SheetPlaneMap _map;
  final FillRange? _range;

  SheetWindow get window => _map.window;

  SelectionClip? get keeps => _map.keeps;

  /// Its mark, cut to what the window keeps — null where none is left.
  late final FillRangeMark? mark = _markOf(_range);

  FillRangeMark? _markOf(FillRange? range) {
    final keeps = range == null ? null : _map.keeps;
    if (range == null || keeps == null) {
      return null;
    }
    final mark = FillRangeMark(range.coveredWithin(keeps));
    return mark.isEmpty ? null : mark;
  }

  /// What lands here, kept to what the window keeps.
  ShapeLaid? laidAs(FillLaid laid) {
    final there = laid(_range, _map.point);
    final comes = there?.bounds?.overlaps(_map.box) ?? true;
    return there == null || !comes || _map.keeps == null
        ? null
        : (
            area: switch (there.area) {
              final area? => _kept(area),
              null => null,
            },
            stroke: there.stroke,
            bounds: there.bounds,
          );
  }

  ShapeArea _kept(ShapeArea area) => (
    shape: (area.shape, window.id),
    pieces: area.pieces,
    blend: area.blend,
    selection: () => _map.keeps,
    ready: area.ready,
  );
}
