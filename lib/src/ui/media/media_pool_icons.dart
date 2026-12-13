import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/media_asset.dart';
import '../../models/project_frame_rate.dart';
import '../../services/audio/audio_peaks_extractor.dart' show AudioPeaks;
import '../audio/waveform_painter.dart';
import '../input/pen_friendly_scroll_controller.dart';
import '../theme/app_theme.dart';
import '../theme/disabled_ink.dart';
import '../timeline/timeline_grid_metrics.dart' show timelineLayerRowHeightIn;
import '../widgets/content_scrollbar.dart';
import 'media_asset_kind_icon.dart';
import '../widgets/carry_edge_pan.dart';
import 'media_pool_lines.dart';
import 'media_pool_list.dart' show MediaPoolList;
import 'media_pool_pictures.dart';

/// THE POOL AS BIG PICTURES (🗣️asset-placement-presets Q4 · Q6, 유저
/// 2026-11-17 「아이콘보기는 큰 썸네일」 · 「프리미어처럼」): a box a file,
/// its picture 16:10 with what the file is at its top left and how long it
/// runs at its bottom right, and under it the line's own name cell — the
/// list's ([MediaPoolList]), so the two views say one thing. A folder is a
/// box of its own, a double click on it the way in (I-221-Q1).
///
/// 🗣️Q6: 「비디오같은 연속된 재생되는 미디어파일은 프리미어처럼 호버된
/// 마우스커서대로 플립」 — over a movie or a GIF, the cursor's place across
/// the box is the place in the file: the left edge its first frame, the
/// right its last. Off the box, it draws its first again.
///
/// 🗣️F-702 (유저 2026-12-12): 「드래그해서 여러개 선택 … 아이콘보기에서도」 —
/// a sweep from a box picks in reading order: along a row of boxes, then
/// the next row's ([MediaPoolReach]).
class MediaPoolIcons extends StatefulWidget {
  const MediaPoolIcons({
    super.key,
    required this.tiles,
    required this.pictures,
    required this.markOf,
    required this.badgeOf,
    required this.captionOf,
    required this.openOn,
    required this.tileOf,
    required this.soundOf,
    required this.frameRate,
    this.emptySpace = const SizedBox.expand(),
    this.lit = MediaPoolList.everyFileLit,
  });

  /// The narrowest a box is drawn: the pool fits as many across as are at
  /// least this wide.
  static const double narrowest = 150;

  /// Between two boxes, and around them all.
  static const double gap = 8;

  /// What stands where the pool stands, a box each — a folder's the size a
  /// file's is (🗣️I-221-Q1, 유저 2026-12-12 B: 「폴더 타일 + 들어가기
  /// (프리미어처럼)」, [mediaPoolTilesIn]).
  final List<MediaPoolLine> tiles;

  /// Where a box's picture comes from — none draws each box by its kind.
  final MediaPoolPictures? pictures;

  /// What the file is — or that it is missing — as the line's first mark.
  final Widget Function(MediaAsset asset) markOf;

  /// How long the file runs, as the line's length column says it.
  final String Function(MediaAsset asset) badgeOf;

  /// The tile's name cell, under its box — a file's line's, a folder's
  /// name and its ⋯.
  final Widget Function(BuildContext context, MediaPoolLine tile) captionOf;

  /// [box] opening what the tile is on a double click, as its name does.
  final Widget Function(MediaPoolLine tile, Widget box) openOn;

  /// [drawn] as the pool hands the tile out — the drag that carries it
  /// off, the sweep that picks from it, the menu a press on it opens, and
  /// what a drag lets go on it — told how far a sweep from it has reached
  /// ([MediaPoolReach]).
  final Widget Function(MediaPoolLine tile, Widget drawn, MediaPoolReach reach)
  tileOf;

  /// A sound's waveform, where its conform is held — its picture.
  final AudioPeaks? Function(String path) soundOf;

  /// What a waveform is laid out in.
  final ProjectFrameRate frameRate;

  /// What fills the view under the last box — the pool's empty space, as
  /// the list's is ([MediaPoolList.emptySpace]).
  final Widget emptySpace;

  /// Whether a file's box stands lit — its picture, its waveform, its
  /// length and the kind it shows dimmed for one a window does not take, as
  /// the list's columns are ([MediaPoolList.lit]).
  final bool Function(MediaAsset asset) lit;

  @override
  State<MediaPoolIcons> createState() => _MediaPoolIconsState();
}

class _MediaPoolIconsState extends State<MediaPoolIcons> {
  final ScrollController _down = PenFriendlyScrollController();

  @override
  void dispose() {
    _down.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const gap = MediaPoolIcons.gap;
    final captionHeight = timelineLayerRowHeightIn(context);
    // Its bar in a lane of its own, always there, as the list's is
    // (🗣️H62, `MediaPoolList`) — the boxes laid out in what the lane
    // leaves.
    return ContentScrollbar(
      controller: _down,
      builder: (context, controller) => CarryEdgePan(
        scrolled: controller,
        child: LayoutBuilder(
          builder: (view, room) {
            final grid = _Grid.across(room.maxWidth, captionHeight);
            return CustomScrollView(
              controller: controller,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.all(gap),
                  sliver: SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: grid.across,
                      mainAxisSpacing: gap,
                      crossAxisSpacing: gap,
                      mainAxisExtent: grid.height,
                    ),
                    itemCount: widget.tiles.length,
                    itemBuilder: (context, index) => _tile(
                      context,
                      widget.tiles[index],
                      grid,
                      (
                        pitch: grid.height + gap,
                        boxesTo: (globalPosition) =>
                            _boxAt(view, grid, controller, globalPosition) -
                            index,
                      ),
                    ),
                  ),
                ),
                // The view's empty space under the boxes, a box of its own as
                // the list's is: no tile stands in it, so what is pressed or
                // let go there is the pool's (I-221).
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: widget.emptySpace,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// [tile]'s box over its name cell, handed out as its line is.
  Widget _tile(
    BuildContext context,
    MediaPoolLine tile,
    _Grid grid,
    MediaPoolReach reach,
  ) => widget.tileOf(
    tile,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: grid.boxHeight,
          child: widget.openOn(tile, _boxOf(tile)),
        ),
        SizedBox(
          height: grid.captionHeight,
          child: widget.captionOf(context, tile),
        ),
      ],
    ),
    reach,
  );

  /// The box under [globalPosition] in reading order — the first where it
  /// stands over the boxes, the last where it stands under them — of the
  /// [grid] that [view] lays, as far down as [scrolled] has gone. Between
  /// two boxes, the one before.
  int _boxAt(
    BuildContext view,
    _Grid grid,
    ScrollController scrolled,
    Offset globalPosition,
  ) {
    final box = view.findRenderObject();
    if (box is! RenderBox || !box.hasSize || widget.tiles.isEmpty) {
      return 0;
    }
    const gap = MediaPoolIcons.gap;
    final across = grid.across;
    final at = box.globalToLocal(globalPosition);
    final down = scrolled.hasClients ? scrolled.offset : 0;
    final width = (box.size.width - gap * (across + 1)) / across;
    final row = ((at.dy + down - gap) / (grid.height + gap)).floor();
    final column = ((at.dx - gap) / (width + gap)).floor().clamp(
      0,
      across - 1,
    );
    return (row * across + column).clamp(0, widget.tiles.length - 1);
  }

  /// A file's picture box — or a folder's, which shows what it is.
  Widget _boxOf(MediaPoolLine tile) => switch (tile) {
    MediaPoolFileLine(:final asset) => _MediaPoolBox(
      key: ValueKey<String>('media-pool-box-${asset.path}'),
      asset: asset,
      pictures: widget.pictures,
      mark: widget.markOf(asset),
      badge: widget.badgeOf(asset),
      sound: asset.kind == MediaAssetKind.audio
          ? widget.soundOf(asset.path)
          : null,
      frameRate: widget.frameRate,
      lit: widget.lit(asset),
    ),
    MediaPoolFolderLine(:final folder) => _BoxGround(
      key: ValueKey<String>('media-pool-folder-box-${folder.id.value}'),
      icon: mediaFolderIcon,
    ),
  };
}

/// How the boxes lie in a view: [across] of them in a row, each
/// [boxHeight] tall over a name cell [captionHeight] tall, with
/// [MediaPoolIcons.gap] between them and around them all.
final class _Grid {
  /// As many across as are at least [MediaPoolIcons.narrowest] wide in
  /// [width], the boxes 16:10 in what the gaps leave.
  factory _Grid.across(double width, double captionHeight) {
    const gap = MediaPoolIcons.gap;
    final across = math.max(
      1,
      ((width - gap) / (MediaPoolIcons.narrowest + gap)).floor(),
    );
    final boxWidth = math.max(1.0, (width - gap * (across + 1)) / across);
    return _Grid._(across, boxWidth / MediaPoolPictures.aspect, captionHeight);
  }

  const _Grid._(this.across, this.boxHeight, this.captionHeight);

  final int across;
  final double boxHeight;
  final double captionHeight;

  /// A box with its name cell.
  double get height => boxHeight + captionHeight;
}

/// A box's ground, and what its tile is in the middle of it — all a
/// folder's box shows, and what a file's shows under its picture.
class _BoxGround extends StatelessWidget {
  const _BoxGround({
    super.key,
    required this.icon,
    this.over = const [],
    this.lit = true,
  });

  final IconData icon;

  /// What the box lays over its ground and its [icon].
  final List<Widget> over;

  /// Whether its [icon] stands lit ([MediaPoolIcons.lit]) — the ground
  /// stays as it is.
  final bool lit;

  static Color colorIn(BuildContext context) =>
      Theme.of(context).colorScheme.surfaceContainerHighest;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: colorIn(context),
      shape: AppShapes.container(AppShapes.wellRadius),
    ),
    child: Stack(
      fit: StackFit.expand,
      children: [
        Center(
          child: Icon(
            icon,
            size: 32,
            color: dimmedIfDisabled(AppColors.textDim, enabled: lit),
          ),
        ),
        ...over,
      ],
    ),
  );
}

/// One file's picture box, and the frame under the cursor while it crosses.
class _MediaPoolBox extends StatefulWidget {
  const _MediaPoolBox({
    super.key,
    required this.asset,
    required this.pictures,
    required this.mark,
    required this.badge,
    required this.sound,
    required this.frameRate,
    required this.lit,
  });

  final MediaAsset asset;
  final MediaPoolPictures? pictures;
  final Widget mark;
  final String badge;
  final AudioPeaks? sound;
  final ProjectFrameRate frameRate;
  final bool lit;

  @override
  State<_MediaPoolBox> createState() => _MediaPoolBoxState();
}

class _MediaPoolBoxState extends State<_MediaPoolBox> {
  /// The page the box draws — its first, or the one under the cursor.
  int _page = 0;

  /// Between the box's edge and its picture: the box's rounded corners are
  /// filled, not clipped — the pool is drawn as a still region, which is
  /// not clipped (`SuperellipseClip`) — so the picture keeps off them.
  static const double _inset = 2;

  /// How many frames a cursor crosses — a movie's or a GIF's, a file that
  /// plays (Q6); none for a still, a PDF's pages or a sound.
  int get _frames {
    final asset = widget.asset;
    final pictures = asset.pictures ?? 0;
    return switch (asset.kind) {
      MediaAssetKind.video || MediaAssetKind.image => pictures,
      MediaAssetKind.pdf || MediaAssetKind.audio => 0,
    };
  }

  void _follow(Offset at, double width) {
    final frames = _frames;
    if (frames < 2 || width <= 0) {
      return;
    }
    final page = (at.dx / width * frames).floor().clamp(0, frames - 1);
    if (page != _page) {
      setState(() => _page = page);
    }
  }

  void _leave() {
    if (_page != 0) {
      setState(() => _page = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ground = _BoxGround.colorIn(context);
    final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, room) => MouseRegion(
        onHover: (event) => _follow(event.localPosition, room.maxWidth),
        onExit: (_) => _leave(),
        child: _BoxGround(
          icon: mediaAssetKindIcon(widget.asset.kind, path: widget.asset.path),
          lit: widget.lit,
          over: [
            Padding(
              padding: const EdgeInsets.all(_inset),
              child: _face(
                ground,
                devicePixelRatio,
                room.maxWidth - 2 * _inset,
              ),
            ),
            Positioned(left: 4, top: 4, child: _chip(widget.mark)),
            Positioned(right: 4, bottom: 4, child: _badge(context)),
          ],
        ),
      ),
    );
  }

  Widget _badge(BuildContext context) => _chip(
    Text(
      widget.badge,
      style: TextStyle(
        fontSize: 10.5,
        fontFeatures: const [FontFeature.tabularFigures()],
        // The letters' own colour, dimmed where the box is not lit; the
        // chip under them stays.
        color: widget.lit
            ? null
            : dimmedIfDisabled(
                DefaultTextStyle.of(context).style.color ?? AppColors.text,
                enabled: false,
              ),
      ),
    ),
  );

  /// The file's picture over the kind it is — drawn when it is in.
  Widget _face(Color ground, double devicePixelRatio, double width) {
    final sound = widget.sound;
    if (widget.asset.kind == MediaAssetKind.audio) {
      final frames = sound?.durationFrames(widget.frameRate) ?? 0;
      if (sound == null || frames <= 0) {
        return const SizedBox.shrink();
      }
      return ColoredBox(
        color: ground,
        child: CustomPaint(
          painter: WaveformPainter(
            peaks: sound,
            frameRate: widget.frameRate,
            pixelsPerFrame: width / frames,
            color: dimmedIfDisabled(AppColors.text, enabled: widget.lit),
            devicePixelRatio: devicePixelRatio,
          ),
        ),
      );
    }
    final pictures = widget.pictures;
    if (pictures == null) {
      return const SizedBox.shrink();
    }
    return CustomPaint(
      painter: _PicturePainter(
        pictures: pictures,
        asset: widget.asset,
        page: _page,
        devicePixelRatio: devicePixelRatio,
        ground: ground,
        opacity: widget.lit ? 1 : disabledInkOpacity,
      ),
    );
  }

  Widget _chip(Widget child) => DecoratedBox(
    decoration: ShapeDecoration(
      color: AppColors.surface.withValues(alpha: 0.85),
      shape: AppShapes.container(AppShapes.wellRadius),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: child,
    ),
  );
}

/// A file's [page] contained in the box, asked of [pictures] as it paints.
///
/// 🚨ASKED AT PAINT, NEVER KEPT: a held picture is let go — disposed — the
/// moment it is the one over the budget ([MediaPoolPictures]), and one kept
/// in a widget would be drawn after. Every paint asks again, and a landing
/// repaints ([repaint]).
class _PicturePainter extends CustomPainter {
  _PicturePainter({
    required this.pictures,
    required this.asset,
    required this.page,
    required this.devicePixelRatio,
    required this.ground,
    required this.opacity,
  }) : super(repaint: pictures);

  final MediaPoolPictures pictures;
  final MediaAsset asset;
  final int page;
  final double devicePixelRatio;
  final Color ground;

  /// How much of the picture stands over the [ground] — all of it, or
  /// [disabledInkOpacity] of a box not lit ([MediaPoolIcons.lit]).
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final image = pictures.pictureOf(
      asset,
      page: page,
      width: math.max(1, (size.width * devicePixelRatio).round()),
    );
    if (image == null) {
      return;
    }
    final box = Offset.zero & size;
    canvas.drawRect(box, Paint()..color = ground);
    final source = Size(image.width.toDouble(), image.height.toDouble());
    final fitted = applyBoxFit(BoxFit.contain, source, size);
    paintPoolPicture(
      canvas,
      image,
      Alignment.center.inscribe(fitted.destination, box),
      opacity: opacity,
    );
  }

  @override
  bool shouldRepaint(_PicturePainter old) =>
      old.pictures != pictures ||
      old.asset.path != asset.path ||
      old.asset.carry != asset.carry ||
      old.page != page ||
      old.devicePixelRatio != devicePixelRatio ||
      old.ground != ground ||
      old.opacity != opacity;
}
