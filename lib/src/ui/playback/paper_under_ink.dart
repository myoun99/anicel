part of 'frame_picture_view.dart';

/// 🚨★★★WHAT LIES UNDER A SHEET'S INK — its paper, its photos — and a
/// picture of it as it is seen, for the screen the pen is on to have its
/// floor in its frames as the canvas has its own (`StackedFloor`): so the
/// ink is seen beneath the window, in no frame of the app's
/// ([BeneathTheWindow]).
///
/// 🔬검증/맥 2026-12-30 (card handwriting-on-a-sheets-paper-is-seen-in-the-
/// apps-frames): of the steps drawn on an iPad's timesheet 0 of 95 were
/// seen beneath the window, on a conte's paper 1 of 47. The ink was a
/// picture seen through over what Flutter draws, and what goes beneath has
/// nothing under it.
///
/// ⛔Not the sheet drawn by the engine too: its form, its words and its
/// photos drawn twice are two things to keep alike (「두 길이 같은 코드로
/// 그리게 해서, 다를 수가 없게 합니다」, 관제 2026-12-23).
final class PaperUnderInk extends ChangeNotifier {
  _RenderPaperUnderInk? _box;

  /// How many times what is seen there changed.
  int _changes = 0;

  /// Told as a frame with another picture there is put together.
  void _changed() {
    _changes += 1;
    // Where nothing may be asked to be painted.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!_disposed) {
        notifyListeners();
      }
    });
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// A picture of what lies under [over] now, at [devicePixelRatio] — null
  /// where there is none to be had: nothing painted there, no engine's
  /// tools open, or something of it is seen through.
  Future<_PaperStill?> _under(RenderBox over, double devicePixelRatio) async {
    final box = _box;
    final tools = appEngineFrameToolsOpen;
    if (box == null || tools == null || !box.isSeen) {
      return null;
    }
    final changes = _changes;
    (int, int) texel(Offset at) => (
      (at.dx * devicePixelRatio).round(),
      (at.dy * devicePixelRatio).round(),
    );
    final corner = box.globalToLocal(over.localToGlobal(Offset.zero));
    final (overLeft, overTop) = texel(corner);
    final shows = (corner & over.size).intersect(Offset.zero & box.size);
    final (left, top) = texel(shows.topLeft);
    final (right, bottom) = texel(shows.bottomRight);
    if (right <= left || bottom <= top) {
      return null;
    }
    final surface = await _read(
      await box.picture(
        Rect.fromLTRB(
          left / devicePixelRatio,
          top / devicePixelRatio,
          right / devicePixelRatio,
          bottom / devicePixelRatio,
        ),
        devicePixelRatio,
      ),
      CanvasSize(width: right - left, height: bottom - top),
    );
    if (surface == null ||
        _changes != changes ||
        !identical(tools, appEngineFrameToolsOpen)) {
      return null;
    }
    final screen = EngineStackScreen(tools.composite, tools.letters);
    final still = _PaperStill._(
      screen,
      stands: () =>
          _changes == changes && identical(tools, appEngineFrameToolsOpen),
      corner: (left - overLeft, top - overTop),
      painter: BitmapSurfacePainter(
        surface: surface,
        showTransparentBackground: false,
      ),
    );
    try {
      await screen.compose(still._frame);
    } on Object {
      still.free();
      rethrow;
    }
    return still;
  }

  /// [picture]'s corner of [size], and [picture] let go of — null where it
  /// is smaller, or none is read of it.
  static Future<BitmapSurface?> _read(ui.Image picture, CanvasSize size) async {
    final ByteData? read;
    final (across, down) = (picture.width, picture.height);
    try {
      read = await picture.toByteData();
    } finally {
      picture.dispose();
    }
    if (read == null || across < size.width || down < size.height) {
      return null;
    }
    return _surfaceOf(
      read.buffer.asUint32List(read.offsetInBytes),
      across: across,
      size: size,
    );
  }

  /// The pixels of [read], rows [across] wide, as a cel of [size] — null
  /// where one of them is seen through. A row of tiles at a turn: it is made
  /// as the hand is still, and the app is not held for it.
  static Future<BitmapSurface?> _surfaceOf(
    Uint32List read, {
    required int across,
    required CanvasSize size,
  }) async {
    const side = defaultCelTileSize;
    final tiles = <TileCoord, BitmapTile>{};
    for (var y = 0; y * side < size.height; y += 1) {
      final down = math.min(side, size.height - y * side);
      for (var row = y * side; row < y * side + down; row += 1) {
        var all = 0xFF000000;
        for (var at = row * across; at < row * across + size.width; at += 1) {
          all &= read[at];
        }
        if (all != 0xFF000000) {
          return null;
        }
      }
      for (var x = 0; x * side < size.width; x += 1) {
        final wide = math.min(side, size.width - x * side);
        tiles[TileCoord(x: x, y: y)] = BitmapTile.written(
          size: side,
          write: (pixels) {
            final into = pixels.buffer.asUint32List(
              pixels.offsetInBytes,
              side * side,
            );
            if (wide < side || down < side) {
              into.fillRange(0, into.length, 0);
            }
            for (var row = 0; row < down; row += 1) {
              final from = (y * side + row) * across + x * side;
              into.setRange(row * side, row * side + wide, read, from);
            }
          },
        );
      }
      await Future<void>.delayed(Duration.zero);
    }
    return BitmapSurface(canvasSize: size, tiles: tiles);
  }
}

/// What lay under a sheet's ink, as it was seen ([PaperUnderInk]), on a
/// screen of the engine's.
final class _PaperStill {
  _PaperStill._(
    this._screen, {
    required bool Function() stands,
    required this.corner,
    required BitmapSurfacePainter painter,
  }) : _stands = stands,
       _frame = _frameOf(painter);

  final EngineStackScreen _screen;
  final StackedFrame _frame;
  final bool Function() _stands;

  /// Where its corner stands from the corner of the box it was taken for,
  /// in device pixels.
  final (int, int) corner;

  bool _freed = false;

  /// Whether what is seen there now is what it shows.
  bool get stands => !_freed && _stands();

  /// It, laid under what is drawn over it: a texel a device pixel.
  StackedScreen under(double devicePixelRatio) => StackedScreen(
    _screen,
    viewport: CanvasViewport(
      zoom: 1 / devicePixelRatio,
      panX: corner.$1 / devicePixelRatio,
      panY: corner.$2 / devicePixelRatio,
    ),
    landing: PictureLanding.fitted,
  );

  void free() {
    if (!_freed) {
      _freed = true;
      _screen.free();
    }
  }

  /// [painter]'s surface as the one row of a frame, on no paper.
  static StackedFrame _frameOf(BitmapSurfacePainter painter) => StackedFrame.of(
    [
      const CompositeLeaf(CanvasActiveLayerRow(opacity: 1, frameKey: _key)),
    ],
    page: (
      canvasSize: painter.surface.canvasSize,
      pasteboardReach: PasteboardReach.none,
      paintPaper: false,
      paperBackground: ProjectBackground.defaultBackground,
      look: null,
    ),
    storedRowOf: (_) => null,
    bareRowOf: (_) => null,
    live: (
      rows: (
        activeSurfacePainter: painter,
        floatOverlay: null,
        liftedRows: const {},
      ),
      painters: LiftedRowPainters(),
    ),
  );

  /// No cel's: the row is drawn from the painter it is handed.
  static const _key = BrushFrameKey(
    projectId: ProjectId('paper under ink'),
    trackId: TrackId('paper under ink'),
    cutId: CutId('paper under ink'),
    layerId: LayerId('paper under ink'),
    pictureId: PictureId.first(FrameId('paper under ink')),
  );
}

/// [child] lies under a sheet's ink: [paper] has a picture of it made
/// ([PaperUnderInk]).
class PaperUnderInkBoundary extends SingleChildRenderObjectWidget {
  const PaperUnderInkBoundary({
    super.key,
    required this.paper,
    required super.child,
  });

  final PaperUnderInk paper;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPaperUnderInk(paper);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderPaperUnderInk).paper = paper;
}

class _RenderPaperUnderInk extends RenderProxyBox {
  _RenderPaperUnderInk(this._paper) {
    _paper._box = this;
  }

  PaperUnderInk get paper => _paper;
  PaperUnderInk _paper;
  set paper(PaperUnderInk paper) {
    if (identical(paper, _paper)) {
      return;
    }
    _letGo();
    _paper = paper.._box = this;
  }

  void _letGo() {
    if (identical(_paper._box, this)) {
      _paper._box = null;
    }
  }

  @override
  void dispose() {
    _letGo();
    super.dispose();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  OffsetLayer updateCompositedLayer({required _LayerThatTells? oldLayer}) =>
      oldLayer ?? _LayerThatTells(() => _paper._changed());

  /// Whether the frame up has it.
  bool get isSeen => attached && (layer?.attached ?? false);

  /// [bounds] of it as the frame up shows it.
  Future<ui.Image> picture(Rect bounds, double devicePixelRatio) {
    final layer = this.layer! as _LayerThatTells;
    return layer.whileNotTelling(
      () => layer.toImage(bounds, pixelRatio: devicePixelRatio),
    );
  }
}

/// A layer that tells when a frame put together has another picture in it:
/// Flutter hands the engine its layers of the frame before where nothing in
/// them moved, whoever's boundary it moved in.
class _LayerThatTells extends OffsetLayer {
  _LayerThatTells(this._changed);

  final void Function() _changed;
  bool _tells = true;

  Future<ui.Image> whileNotTelling(Future<ui.Image> Function() take) {
    _tells = false;
    try {
      return take();
    } finally {
      _tells = true;
    }
  }

  @override
  void addToScene(ui.SceneBuilder builder) {
    if (_tells) {
      _changed();
    }
    super.addToScene(builder);
  }
}
