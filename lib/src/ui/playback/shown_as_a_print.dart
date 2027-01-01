part of 'frame_picture_view.dart';

/// How a frame is shown where its print lies: shot into a raster of
/// [raster]'s pixels through its view — on [ground], cut at its [canvas] —
/// and that laid over [laid] of its box, in the box's logical pixels and to
/// a part of one, read as [quality] says.
///
/// 🗣️F-215-Q1 (유저 2026-10-08): 「둘 다 카메라 해상도로」, and F-215: 「on하든
/// off하든 바뀌는게 없어야」 — a conte's picture is shown live while the brush
/// is on and printed while it is off, and neither shows a pixel the other
/// does not.
///
/// 🚨THE ENGINE LAYS THE RASTER, so what a step of a stroke shows is one
/// opaque picture of the panel's own pixels, which goes beneath the window as
/// the canvas's does ([BeneathTheWindow]). 🗣️유저 2027-01-01 (F-778): 「그림칸
/// 안에 그릴때, 일반 캔버스에서 그릴때보다 느린거같은데 … 일반 캔버스랑
/// 통일했으면 그만큼 동일하게 빨라야할거같은데.」 ↩️Flutter laid it, scaled
/// by a layer over a ground of its own, and a stroke on a picture waited for
/// the app's frames.
@immutable
final class ShownAsAPrint {
  const ShownAsAPrint({
    required this.raster,
    required this.laid,
    required this.quality,
    required this.ground,
    required this.canvas,
  });

  final CanvasSize raster;
  final Rect laid;
  final FilterQuality quality;
  final Color ground;
  final CanvasSize canvas;

  /// The ground, under all of it: of the raster, and of the box it is laid
  /// in.
  ScreenStackPart get _floor => StackedFloor(StackColour(ground.toARGB32()));

  /// What a [picture]'s raster holds, bottom to top.
  List<ScreenStackPart> _shot(StackedScreen picture) => [
    _floor,
    StackedGroup(
      [picture],
      within: [canvasOutline(canvas, picture.viewport, picture.landing)],
    ),
  ];

  /// The view its box lays [screen], the raster, through: one of its pixels
  /// is as wide as [laid] has room for.
  StackedScreen _laidOn(EngineStackScreen screen) => StackedScreen.asAPrint(
    screen,
    viewport: CanvasViewport(
      zoom: laid.width / raster.width,
      panX: laid.left,
      panY: laid.top,
    ),
    quality: quality,
  );

  @override
  bool operator ==(Object other) =>
      other is ShownAsAPrint &&
      other.raster == raster &&
      other.laid == laid &&
      other.quality == quality &&
      other.ground == ground &&
      other.canvas == canvas;

  @override
  int get hashCode => Object.hash(raster, laid, quality, ground, canvas);
}

/// The raster a box shows its frame through as a print ([ShownAsAPrint]),
/// kept from one show to the next: a step of a stroke lays again what it
/// changed of it, alone.
final class _PrintsRaster {
  EngineStackScreen? _screen;

  /// What [of] laid last — null before it laid any.
  EngineStackScreen? get screen => _screen;

  /// The rasters kept now, for what they weigh ([keptBytes]).
  static final Set<_PrintsRaster> _kept = {};

  /// What the engine keeps for every one of them.
  static int get keptBytes =>
      _kept.fold(0, (sum, raster) => sum + (raster._screen?.bytes ?? 0));

  /// [picture], shot as [print] says and laid where it lies.
  StackedScreen of(
    StackedScreen picture,
    ShownAsAPrint print, {
    required double devicePixelRatio,
  }) {
    if (_screen case final screen?
        when !screen.isOnTheToolsOf(picture.screen)) {
      free();
    }
    final screen = _screen ??= picture.screen.another();
    _kept.add(this);
    screen.layShown(
      print._shot(picture),
      (print.raster.width, print.raster.height),
      devicePixelRatio: devicePixelRatio,
    );
    return print._laidOn(screen);
  }

  void free() {
    _screen?.free();
    _screen = null;
    _kept.remove(this);
  }
}
