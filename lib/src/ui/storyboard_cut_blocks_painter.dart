import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsProperties;

import '../core/the_last_at_or_before.dart';
import '../models/cut_id.dart';
import '../models/storyboard_coverage.dart';
import 'storyboard_cut_thumbnail_store.dart' show StoryboardThumbnails;
import '../models/timeline_row_address.dart';
import '../models/track_frame_range.dart';
import '../models/transition_geometry.dart'
    show TransitionSpan, cutTransitionHandles;
import 'storyboard_layer_policy.dart';
import 'text/word_condensation.dart';
import '../models/storyboard_timeline_layout.dart';
import 'dialogs/link_window.dart' show LinkKind;
import 'theme/app_theme.dart';
import 'timeline/layer_label_controls.dart' show layerMarkColor;
import 'timeline/timeline_cell_style.dart';
import 'timeline/timeline_frame_coordinate_policy.dart'
    show timelineFrameAt, timelineFrameEdge, timelineFrameEdgeOnTheGrid;
import 'timeline/timeline_frame_geometry.dart';
import 'timeline/timeline_frame_range_policy.dart'
    show timelineRunLengthLabel;
import 'text/laid_out_glyph.dart';
import 'timeline/timeline_glyph_cache.dart';
import 'timeline/timeline_row_edit_chrome.dart'
    show TimelineChromeGround, TimelineChromeGrounds;
import 'layout/device_grid.dart';
import 'panel_picture_paint.dart';
import 'repaint_props.dart';
import 'text/word_bake.dart' show RepaintOnWordBakes;
import 'timeline/memo_token.dart';
import 'widgets/hover_wash.dart' show Wash, paintWash;

/// The ground EVERY piece of CARRIED writing on a cut block receives — all
/// of it in the bands: the cut's own number and length.
///
/// ↩️Each panel's name and comma count stood in bands of their own between
/// them (유저 2026-09-25: 「이름은 윗 띠, 코마는 아랫 띠」) until I-73 moved
/// those two bands out to the conte row under the V row (유저 2026-10-08:
/// 「띠 둘만 이사로 가자」), where they are frame blocks' own print.
///
/// 🚨D29-2 (유저 2026-08-22) — **MAKE THE GROUND THE SAME, DON'T MEASURE
/// IT.** It takes no thumbnail argument, and that is the point: carried
/// writing never rides a picture, so there is nothing about the picture to
/// ask.
///
/// > 「컷블록 내 스토리보드레이어의 블록이름/코마수 텍스트가 아직도 컷블록
/// > 이랑 규칙 다름 … 그렇게 할거면 **타임라인도** 그렇게 해야하는거야.
/// > 통일이니까. 그런데 **무거우니까 하기싫고** 그냥 애초에 **받는 바탕을
/// > 똑같게** 하면 되는거 아닌가? **컷 제목이랑 스토리보드블록의
/// > 썸네일없는공간이랑 뭐가 다른거지?**」
///
/// ⛔My answer was to MEASURE the thumbnail's luminance, and the user struck
/// it down twice over: it would owe the timeline the same treatment, and it
/// is expensive. The answer was: nothing is different, once both are
/// carried. Before, the panel labels sat ON the thumbnails and took the
/// picture's ground — BLACK ink, while the cut's title, carried by its band,
/// resolved WHITE. Same block, two inks. D29-2 carried them on plates of this
/// fill over the picture; the plates covered the pictures, so since
/// 2026-09-25 the labels stand in the bands themselves.
///
/// 🗣️유저 2026-09-26: the bands wear the cut's 색 라벨 — so the ground is the
/// band's own, still carried and still never measured. ↩️The conte blocks'
/// pair wore the storyboard layer's (「안쪽띠, 콘티블록 라벨 반영」), which
/// the conte row's blocks wear as their paper now.
Color storyboardCarriedWritingGround(StoryboardCutBlockVisual block) =>
    storyboardCutBandColor(
      block.cutLabel,
      rangeSelected: block.isRangeSelected,
    );

/// One cut block as the painter draws it — THE probe surface, in place of
/// the widget keys the blocks used to carry.
class StoryboardCutBlockVisual {
  const StoryboardCutBlockVisual({
    required this.cutId,
    required this.startFrame,
    required this.rect,
    required this.isRangeSelected,
    required this.title,
    required this.total,
    required this.drawnLength,
    required this.thumbnails,
    required this.cells,
    required Rect topBand,
    required Rect strip,
    required Rect bottomBand,
    required this.cutLabel,
    this.badges = const [],
  }) : _topBand = topBand,
       _strip = strip,
       _bottomBand = bottomBand;

  final CutId cutId;

  /// The track frame the cut begins on — what its panels' frames are
  /// counted from ([cells]).
  final int startFrame;

  /// The block's box in ROW-local coordinates.
  final Rect rect;

  /// The bands, in row-local coordinates, top to bottom: the CUT's two
  /// ([topBand], [bottomBand]) and the STRIP between — the picture, where
  /// the cut's panels lie side by side and nothing is written. The cut's
  /// number stands at the left end of its top band and its length at the
  /// right end of its bottom one (the conte sheet's CUT and TIME columns
  /// laid on their side).
  ///
  /// ↩️THE CONTE BLOCKS' TWO BANDS LEFT (I-73, 유저 2026-10-08: 「우선
  /// v행은 지금처럼 보여주는건 그대로 보여줘 … 컷 선택만 되도록」 · 「띠
  /// 둘만 이사로 가자」): each panel's name stood over its head in an inner
  /// top band and its comma count under its end in an inner bottom one, on
  /// EVERY cut — 유저 2026-09-26: 「처음부터
  /// 콘티블록 생각해서 띠 위치 잡아두는게 콘티블록 있는거랑 없는거랑 ui차이
  /// 안날거같은데」 — and a cut with no storyboard layer wore the button that
  /// makes one there. They are the conte row's frame blocks now, under the
  /// V row, and the button is that row's. ↩️One band each side, shared by
  /// the cut's writing and its panels', since 2026-09-25.
  ///
  /// 🗣️THE BANDS NEVER FOLD (유저 2026-09-25: 「띠는 v행 세로 줄어도 고정으로
  /// 그 자리에 두자」): a shorter row gives up picture, never writing. ↩️Under
  /// 44px they used to fold, and the writing fell back over the picture.
  Rect get topBand => _topBand;
  Rect get strip => _strip;
  Rect get bottomBand => _bottomBand;

  final Rect _topBand;
  final Rect _strip;
  final Rect _bottomBand;

  /// The cut's 색 라벨, as the colour its two bands wear — the frame blocks'
  /// paper law on the cut's own label (유저 2026-09-26: 「블록도 색라벨에맞춰서
  /// 프레임블록 칠하는거마냥」). An unlabelled cut wears the paper, as an
  /// unlabelled row's blocks do.
  final Color cutLabel;

  /// The buttons the cut's name wears after it (I-25 · I-150) — each opens
  /// its window ([StoryboardCutBlocksPainter.badgesOf]).
  final List<LinkKind> badges;

  /// The cut's panels — the divisions the strip draws its pictures by,
  /// under the coverage rule. Never empty: a cut with no storyboard row
  /// still has one cell.
  final List<StoryboardCoverageCell> cells;

  final bool isRangeSelected;

  /// The cut's name, drawn top-left.
  final String title;

  /// The cut's length, as a frame block's run label prints it (F-89),
  /// drawn bottom-right however narrow the block (F-348) — or null for a
  /// cut of one comma, which prints none (D23).
  final String? total;

  /// The length the cut's O.L draw it for, in the brackets the conte sheet
  /// and the timesheet write it in — or null for a cut they draw no longer
  /// than its own ([StoryboardCutBlocksPainter.lengthPrintedOn]).
  final String? drawnLength;

  /// One picture per [cells] entry, in the same order — null while a
  /// render is pending (that cell shows its placeholder then). Owned by the
  /// thumbnail store.
  final List<ui.Image?> thumbnails;
}

/// THE cut row's picture, built from the material every drawer of it has:
/// the track's layout entries and the room to draw them in.
///
/// D15 (유저 2026-08-21): the folded storyboard has to show the row it
/// folded, and 「썸네일 띄움 · 텍스트같은것도 같은 규칙따라서 위치 맞춤」 is
/// not a list of features to re-implement over there — it is what asking
/// the SAME painter gets you. The derived map is the reason this is a
/// function rather than a constructor call at each site: resolving a cut's
/// coverage cells by hand is exactly the copy that drifts.
///
/// The interactive inputs stay optional, so a display-only host (the
/// collapsed row) omits them and gets the same picture minus the state
/// nothing can enter: no selection tint. The cut you stand on and the cut
/// you hover are no state of the picture's: their wash lies over the row
/// ([storyboardCutWashOn], F-657-Q2).
StoryboardCutBlocksPainter storyboardCutBlocksPainterFor({
  required List<StoryboardTimelineLayoutEntry> entries,
  required TimelineFrameGeometryHandle geometry,
  required double crossAxisExtent,
  required double minBlockWidth,
  required TimelineRowAddress rowAddress,
  required ColorScheme colorScheme,
  required TextStyle baseTextStyle,
  required bool showSeconds,
  required int countingBase,
  ValueListenable<TrackFrameRangeSelection?>? selectedRange,
  StoryboardThumbnails? thumbnails,
  required double devicePixelRatio,
  ValueListenable<int>? windowBucket,
  Set<CutId> linkedCutIds = const {},
  Set<CutId> syncedCutIds = const {},
  bool drawsLinkGlyphs = true,
  List<TransitionSpan> transitionSpans = const [],
  String drawnLengthWord = '',
}) => StoryboardCutBlocksPainter(
  entries: entries,
  transitionSpans: transitionSpans,
  drawnLengthWord: drawnLengthWord,
  linkedCutIds: linkedCutIds,
  syncedCutIds: syncedCutIds,
  drawsLinkGlyphs: drawsLinkGlyphs,
  geometry: geometry,
  crossAxisExtent: crossAxisExtent,
  minBlockWidth: minBlockWidth,
  selectedRange: selectedRange,
  rowAddress: rowAddress,
  colorScheme: colorScheme,
  baseTextStyle: baseTextStyle,
  showSeconds: showSeconds,
  countingBase: countingBase,
  thumbnails: thumbnails,
  devicePixelRatio: devicePixelRatio,
  windowBucket: windowBucket,
);

/// The cut a folded V row's wash marks as stood on (F-248): the cut under
/// the playhead [cut] while that row is the one you stand on
/// ([standsOnRow]) — [StoryboardCutWash]'s.
///
/// 🗣️유저 2026-10-01: 「s행에서면 s행블록만 칠해지도록」 — one standing place,
/// as the timeline's lane takes the wash off its layer's row. Heard through
/// [changes], which carry both answers; it holds nothing of its own, so a
/// host whose row is built again with it may make one a build.
class StandingCut implements ValueListenable<CutId?> {
  const StandingCut({
    required this.changes,
    required this.standsOnRow,
    required this.cut,
  });

  final Listenable changes;
  final bool Function() standsOnRow;
  final ValueListenable<CutId?> cut;

  @override
  CutId? get value => standsOnRow() ? cut.value : null;

  @override
  void addListener(VoidCallback listener) => changes.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      changes.removeListener(listener);
}

/// The cut row's blocks, PAINTED (the storyboard's half of the timeline's
/// row painterization).
///
/// The row used to be three widgets a cut — the block, plus a grip at each
/// edge — laid into one `Stack` for the whole track, so a zoom step relaid
/// out every cut on the film and every build asked the thumbnail store for
/// every cut's picture. The timeline solved this years of rounds ago: cells
/// are canvas work and only the sparse interactive chrome stays widgets.
/// This is the same treatment for cuts, which lets the row take the shared
/// frame WINDOW as well — off-screen cuts cost nothing, thumbnails included.
///
/// Only the drawing lives here. Selecting, sliding and reordering are the
/// shared range gesture's, mounted above.
class StoryboardCutBlocksPainter extends CustomPainter
    with RepaintOnProps, RepaintOnWordBakes {
  StoryboardCutBlocksPainter({
    required this.entries,
    this.linkedCutIds = const {},
    this.syncedCutIds = const {},
    this.drawsLinkGlyphs = true,
    this.transitionSpans = const [],
    this.drawnLengthWord = '',
    required this.geometry,
    required this.crossAxisExtent,
    required this.minBlockWidth,
    required this.selectedRange,
    required this.rowAddress,
    required this.colorScheme,
    required this.baseTextStyle,
    required this.showSeconds,
    required this.countingBase,
    this.thumbnails,
    required this.devicePixelRatio,
    this.windowBucket,
  }) : super(
         repaint: Listenable.merge([
           timelineFrameDrawing(geometry),
           ?selectedRange,
           ?windowBucket,
           // Its own cuts' pictures, never another track's.
           ?thumbnails?.noticesFor(entries.map((entry) => entry.cut.id)),
         ]),
       );

  final List<StoryboardTimelineLayoutEntry> entries;

  /// The spans of the track's transition row, which say how long each cut
  /// is drawn for ([cutTransitionHandles]) — as a drag in flight shows them.
  final List<TransitionSpan> transitionSpans;

  /// The conte sheet's word before that length (`ConteWords.olLength`).
  final String drawnLengthWord;

  /// The LINKED cuts among [entries] (I-25), resolved by the host that
  /// knows the project's links — the painter only reads them.
  final Set<CutId> linkedCutIds;

  /// The 동기컷 among [entries] (I-150-Q3), resolved as [linkedCutIds] are.
  final Set<CutId> syncedCutIds;

  /// The buttons [cutId]'s name wears after it, in this order: the link's
  /// where it is linked, the sync's where it is a 동기컷 — two apart
  /// ([LinkKind]). What the painter draws and the open row stands its
  /// buttons on ([badgeSquaresOf]).
  List<LinkKind> badgesOf(CutId cutId) => [
    if (linkedCutIds.contains(cutId)) LinkKind.link,
    if (syncedCutIds.contains(cutId)) LinkKind.sync,
  ];

  /// Whether the painter draws the link glyph in each linked cut's square
  /// ([badgeSquaresOf]). The open row stands the rail's button there
  /// instead (I-150), which draws its own; the folded row has no press, and
  /// the painter draws it.
  final bool drawsLinkGlyphs;

  /// The LIVE frame-axis geometry: a zoom step repaints instead of
  /// rebuilding the row that built this.
  final TimelineFrameGeometryHandle geometry;

  final double crossAxisExtent;

  /// Blocks never draw narrower than this, however short the cut — the
  /// `TimelineScale` rule the widget blocks were sized by.
  final double minBlockWidth;

  /// The live frame RANGE on this track's global axis. A block is selected
  /// when the range COVERS it — the cut row is a frame-axis row and a cut
  /// is a long block on it, so there is no list of selected cuts to carry.
  final ValueListenable<TrackFrameRangeSelection?>? selectedRange;

  /// This row's address, so a selection anchored on another row (an S row,
  /// once those select too) does not tint these blocks.
  final TimelineRowAddress rowAddress;

  final ColorScheme colorScheme;

  /// The ambient text style the row sits in — the app's face. Every word
  /// on a block is printed from it the one way ([timelineBlockWordStyle]).
  final TextStyle baseTextStyle;
  final bool showSeconds;
  final int countingBase;

  /// Painted, never disposed here: the thumbnail store owns the image.
  /// Asked ONLY for blocks inside the window, which is the point — and a
  /// landed one repaints this painter alone, never the row that built it.
  final StoryboardThumbnails? thumbnails;

  bool get showThumbnails => thumbnails != null;

  /// The screen's pixels per logical one: the pictures are asked at the
  /// device pixels they are drawn with, not the layout's.
  final double devicePixelRatio;

  final ValueListenable<int>? windowBucket;

  /// How far the view reaches along the frames — the live geometry's, so a
  /// widened view repaints the strip ([TimelineFrameGeometry.viewExtentPx]).
  double get viewportMainExtent => geometry.value.viewExtentPx;

  static const double _padding = 4;

  double get _cellExtent => geometry.value.frameCellExtent;

  /// A frame's leading edge in the ROW's coordinates — measured from the
  /// geometry's first frame, which is the contract every row painter keeps
  /// ([TimelineFrameGeometry.leadingFrameSpacerWidth]: 「[frameStartIndex]'s
  /// leading edge in the ROW's own coordinates」).
  ///
  /// ⚠️This was `frame * cell`, which is the same number only while the
  /// geometry starts at frame 0 with no spacer — and the panel's always
  /// does, so nothing ever showed it. The folded track row's geometry starts
  /// at the first VISIBLE frame (F-143), and there `frame * cell` put every
  /// block that many cells too far right.
  ///
  /// It is the geometry's own [TimelineFrameGeometry.edgeAt] — the frame
  /// axis' one law (F-220) — rather than a copy of it, painted on the
  /// device grid as every block's edge is ([timelineFrameEdgeOnTheGrid]):
  /// two cuts that touch meet on one device column, where the row's ground
  /// showed between their partings (cut-blocks-need-a-line-between-them —
  /// measured 7C7B7A at 1.5).
  double _left(int frame) => timelineFrameEdgeOnTheGrid(
    geometry.value.edgeAt(frame),
    _cellExtent,
    _grid,
  );

  DeviceGrid get _grid => DeviceGrid(devicePixelRatio);

  /// A cut's block width: its frames, and at least [minBlockWidth] so a
  /// short cut can be seen — but never past where the next cut starts.
  ///
  /// 🗣️유저 2026-09-26 (zoom-floor-fixed-marks-Q1, 「다음 컷 앞에서 멈춘다 …
  /// 안겹치고 … 프리미어처럼」): at I-22's ten-minute floor the 8px floor was
  /// 64 frames, and every shorter cut lay over the next one — drawn under it
  /// and pressed as itself. A row of short cuts reads frame for frame now,
  /// as Premiere's does.
  ///
  /// 🗣️유저 2026-09-27 (「최대한 원래 공간만 차지하도록」): the floor is one
  /// pixel ([StoryboardPanel.cutBlockMinWidth]) — it keeps a sub-pixel cut
  /// from vanishing and grows nothing that covers a pixel of its own.
  ///
  /// The cut after the one [at] stands behind it in [entries], which are in
  /// track order; the last has no one to stop for.
  double _widthOf(int at) {
    final entry = entries[at];
    final start = _left(entry.startFrame);
    final width = _left(entry.endFrame) - start;
    final floor = at + 1 == entries.length
        ? minBlockWidth
        : math.min(minBlockWidth, _left(entries[at + 1].startFrame) - start);
    return width < floor ? floor : width;
  }

  /// The frame after the one [entry]'s block, [width] wide, reaches into.
  /// A block reaches at least [minBlockWidth], so its visible end is
  /// measured in pixels, not in the cut's own frames.
  int _reachedEndFrame(StoryboardTimelineLayoutEntry entry, double width) {
    if (_cellExtent <= 0) {
      return entry.endFrame;
    }
    final farEdge = timelineFrameEdge(entry.startFrame, _cellExtent) + width;
    return timelineFrameAt(farEdge - 1e-6, _cellExtent) + 1;
  }

  /// The frame span worth drawing — the axis's frames under the classic
  /// contract, the bucket's whole window when the row is self-windowing:
  /// what every row on a frame axis draws
  /// ([TimelineFrameGeometry.rowDrawnFrames]), not cut where the axis ends.
  ({int startIndex, int endIndexExclusive}) visibleFrameWindow() =>
      geometry.value.rowDrawnFrames(windowBucket);

  /// Where each cut starts — [entries] are in track order, so they ascend.
  late final List<int> _starts = [
    for (final entry in entries) entry.startFrame,
  ];

  /// The cuts whose blocks can lie in [window], each as its place in
  /// [entries] — of a whole film, the few by it: a block reaches past its
  /// own frames no further than where the next cut starts ([_widthOf]), so
  /// none before the last cut to start by the
  /// window's first frame reaches in. Asked a pixel's frames before that
  /// frame, for the device grid rounds where a block ends.
  ///
  /// ⚠️Whether one does lie there is [_placedFor]'s to say.
  Iterable<int> _cutsBy(({int startIndex, int endIndexExclusive}) window) {
    var from = 0;
    var to = entries.length;
    if (entries.isNotEmpty && _cellExtent > 0) {
      final first = window.startIndex - (1 / _cellExtent).ceil();
      from = lastAtOrBefore(_starts, first);
      to = lastAtOrBefore(_starts, window.endIndexExclusive) + 1;
    }
    return Iterable.generate(to - from, (index) => from + index);
  }

  /// Where the block of the cut [at] lies and what it prints — its rect, its
  /// title, its total and the length it is drawn for — or null when it lies
  /// outside the visible window:
  /// what a sentence about the block reads, and what the rest of its picture
  /// stands on ([_visualFor]).
  ({Rect rect, String title, String? total, String? drawnLength})? _placedFor(
    int at, {
    required ({int startIndex, int endIndexExclusive}) window,
  }) {
    final entry = entries[at];
    final width = _widthOf(at);
    final endFrame = _reachedEndFrame(entry, width);
    if (endFrame <= window.startIndex ||
        entry.startFrame >= window.endIndexExclusive) {
      return null;
    }
    final frames = entry.endFrame - entry.startFrame;
    final handles = cutTransitionHandles(
      cutStart: entry.startFrame,
      cutEnd: entry.endFrame,
      spans: transitionSpans,
    );
    final total = _lengthLabel(frames);
    return (
      rect: Rect.fromLTWH(_left(entry.startFrame), 0, width, crossAxisExtent),
      title: entry.cut.name,
      // ↩️F-89 (유저 2026-09-12): 「컷블록의 컷 길이 텍스트가 실제 컷길이랑
      // 다름 … 프레임블록이랑 똑같은거니까 거기서 사용하는 로직 그대로
      // 재사용」 — the cut's own length, by the frame blocks' run label. It
      // printed the running END frame, the conte sheet's TIME column (D23),
      // which the conte sheet itself keeps.
      //
      // 🗣️F-348 (유저 2026-10-12): 「1G컷이 코마텍스트가 사라짐. 콘티레이어나
      // 기존 프레임 블록은 공간 부족하면 글자 좌우 길이 짧게한다던가 그런식으로
      // 하면서 최대한 버티는데 컷블록은 그런게없음. 법 통일해서 적용」 — it
      // narrows into its band as every block word does ([paintBandWord]).
      // ↩️A block under 48px printed none (the widget rule it was painted
      // from, #729).
      total: total,
      // Beside its total, never in its place: a cut of one comma prints none.
      drawnLength: total == null || handles.isEmpty
          ? null
          : '(${_lengthLabel(handles.drawnFrames(frames))})',
    );
  }

  String? _lengthLabel(int frames) => timelineRunLengthLabel(
    frames,
    showSeconds: showSeconds,
    countingBase: countingBase,
  );

  /// The block of the cut [at], or null when it lies outside the visible
  /// window: where it lies and what it prints ([_placedFor]), its bands, its
  /// panels — what the strip shows a picture each of, under the coverage
  /// rule, as the conte row under this one draws its blocks —, the
  /// selection, and the thumbnails when they are shown.
  StoryboardCutBlockVisual? _visualFor(
    int at, {
    required ({int startIndex, int endIndexExclusive}) window,
    required TrackFrameRangeSelection? selection,
  }) {
    final placed = _placedFor(at, window: window);
    if (placed == null) {
      return null;
    }
    final entry = entries[at];
    final (:rect, :title, :total, :drawnLength) = placed;
    final bands = storyboardCutBandsOf(rect, grid: _grid);
    final cells = storyboardCellsOf(entry);
    return StoryboardCutBlockVisual(
      cutId: entry.cutId,
      startFrame: entry.startFrame,
      rect: rect,
      topBand: bands.top,
      strip: bands.strip,
      bottomBand: bands.bottom,
      // The palette's own reading of the label — the rail chip's plate and
      // the frame blocks' paper ask the same function.
      cutLabel: layerMarkColor(entry.cut.metadata.mark),
      badges: badgesOf(entry.cutId),
      cells: cells,
      isRangeSelected:
          selection?.overlaps(entry.startFrame, entry.endFrame) ?? false,
      title: title,
      total: total,
      drawnLength: drawnLength,
      thumbnails: _thumbnailsFor(entry, cells, plate: rect),
    );
  }

  /// One picture per PANEL, each at the frame that panel is about — asked
  /// ONLY for blocks the window keeps: the row used to request every
  /// cut's picture on every build.
  ///
  /// ⛔And not at all for a panel nothing is drawn of ([_pictureFramesOf]):
  /// a V row at its floor keeps its bands and no picture, and it still
  /// asked for every panel's — a render each, and a render thaws its cut's
  /// cels at the canvas's full size whatever width it is for (measured
  /// 09-28 on the user's film: 26 pictures nobody could see, +570MB).
  List<ui.Image?> _thumbnailsFor(
    StoryboardTimelineLayoutEntry entry,
    List<StoryboardCoverageCell> cells, {
    required Rect plate,
  }) {
    final thumbnails = this.thumbnails;
    if (thumbnails == null) {
      return const [];
    }
    // The picture is drawn at most the strip's height tall ([panelPictureIn]),
    // so that many device pixels is what it asks for — the conte cell's law.
    //
    // 🗣️유저 2026-09-26: 「최대값은 최대한 키울수있으면 좋아」 — a V row may
    // grow to [StoryboardPanel.maxTrackLaneHeightFor], and a picture stretched
    // past the pixels it was rendered with is a picture bought with
    // resolution (⛔해상도로 속도를 사지 않는다). ↩️It chose between a 128px
    // and a 640px picture, and read neither the screen's density nor the
    // camera's shape.
    final shownHeight =
        storyboardCutBandsOf(plate, grid: _grid).strip.height *
        devicePixelRatio;
    return [
      for (final frame in _pictureFramesOf(entry, cells, plate: plate))
        if (frame == null)
          null
        else
          thumbnails.resolve(entry.cut, frame, shownHeight: shownHeight),
    ];
  }

  /// The frame of [entry]'s cut each of [cells] is about, whose picture the
  /// block on [plate] shows — null for a panel its strip has no slot for
  /// ([storyboardPanelSlotsIn]), which is where none is drawn
  /// ([_picturesOf]).
  ///
  /// ↩️Only a strip too low for a picture was asked for none. 🔬A film of
  /// 1,500 cuts zoomed out to its floor — a cut 1.4px wide, and a parting at
  /// each of its ends — asked for 3,508 pictures and drew not one; they came
  /// one at a time, each landing painting the row again, and the strip held
  /// the app's UI thread for over 20 s (a Surface, 2027-01-02).
  List<int?> _pictureFramesOf(
    StoryboardTimelineLayoutEntry entry,
    List<StoryboardCoverageCell> cells, {
    required Rect plate,
  }) {
    final conteStart = storyboardConteStart(
      storyboardLayerForCut(entry.cut)?.timeline,
    );
    final frames = List<int?>.filled(cells.length, null);
    for (final (:index, span: _, slot: _) in storyboardPanelSlotsIn(
      storyboardCutBandsOf(plate, grid: _grid).strip,
      _panelSpansOn(plate, (startFrame: entry.startFrame, cells: cells)),
      grid: _grid,
    )) {
      frames[index] = storyboardCellPictureFrame(
        cells[index],
        conteStart: conteStart,
      );
    }
    return frames;
  }

  /// What the pictures [entry]'s block on [plate] asks for are made of
  /// ([StoryboardThumbnails.madeOf]), in [_thumbnailsFor]'s order.
  List<Object> _picturesMadeOf(
    StoryboardTimelineLayoutEntry entry, {
    required Rect plate,
  }) {
    final thumbnails = this.thumbnails;
    return thumbnails == null
        ? const []
        : [
            for (final frame in _pictureFramesOf(
              entry,
              storyboardCellsOf(entry),
              plate: plate,
            ))
              if (frame != null) thumbnails.madeOf(entry.cut, frame),
          ];
  }

  /// Every block this row would draw, in track order — THE probe surface.
  ///
  /// Off-window cuts are absent by construction, which is also what keeps
  /// [thumbnails] from being asked for pictures nobody can see.
  List<StoryboardCutBlockVisual> blocks() {
    final window = visibleFrameWindow();
    final selectionValue = selectedRange?.value;
    final selection =
        selectionValue != null && selectionValue.coversRow(rowAddress)
        ? selectionValue
        : null;
    final visuals = <StoryboardCutBlockVisual>[];
    for (final at in _cutsBy(window)) {
      final visual = _visualFor(at, window: window, selection: selection);
      if (visual != null) {
        visuals.add(visual);
      }
    }
    return visuals;
  }

  /// 🗣️I-25 (유저 2026-09-14): 「링크컷이 발생해있는 경우, 모든 컷에 적용.
  /// 내용은 컷블록에서 컷 이름 오른쪽에 링크아이콘(레이어에서 사용하는거랑
  /// 똑같은 것) 사용. 그리고 해당 버튼 클릭시 공용창 띄움」 — each badge's
  /// square right after the cut's name, in its top band, in [badgesOf]'s
  /// order: the ONE rect the paint draws and the press reads (the D30 create
  /// affordance's shape). None on a cut with no badge, or a band too narrow
  /// for its squares.
  List<(LinkKind, Rect)> badgeSquaresOf(StoryboardCutBlockVisual block) =>
      _badgeSquaresIn(block.topBand, block.title, block.badges);

  /// What moves [badgeSquares]: the frames as they are laid and the window
  /// over them — what the open row's buttons are stood again by.
  ///
  /// 🚨Not the paint's whole repaint (I-211): a selection and a picture
  /// landing repaint the blocks and stand no button anywhere else. 🔬Heard
  /// through the painter, a pointer entering a cut block built the buttons
  /// again and painted 26 render objects of the row where its blocks' one
  /// painter was all that moved.
  late final Listenable badgeMoves = Listenable.merge([
    timelineFrameDrawing(geometry),
    ?windowBucket,
  ]);

  /// Each badge of each cut in the window and its square ([badgeSquaresOf])
  /// — where the open row stands its buttons, read without the rest of a
  /// block's picture.
  List<(CutId, LinkKind, Rect)> badgeSquares() {
    final window = visibleFrameWindow();
    final squares = <(CutId, LinkKind, Rect)>[];
    for (final at in _cutsBy(window)) {
      final cutId = entries[at].cutId;
      final badges = badgesOf(cutId);
      final placed = badges.isEmpty ? null : _placedFor(at, window: window);
      if (placed == null) {
        continue;
      }
      final top = storyboardCutBandsOf(placed.rect, grid: _grid).top;
      for (final (kind, square) in _badgeSquaresIn(top, placed.title, badges)) {
        squares.add((cutId, kind, square));
      }
    }
    return squares;
  }

  List<(LinkKind, Rect)> _badgeSquaresIn(
    Rect band,
    String title,
    List<LinkKind> badges,
  ) {
    final side = band.height;
    final inset = math.min(_padding, band.width / 2);
    final titleRoom = band.width - inset * 2 - side * badges.length;
    if (badges.isEmpty || side <= 0 || titleRoom < 0) {
      return const [];
    }
    final titleWidth = _bandTextWidth(
      title,
      _titleStyle,
      Size(titleRoom, band.height),
    );
    final left = band.left + inset + titleWidth;
    return [
      for (final (index, kind) in badges.indexed)
        (kind, Rect.fromLTWH(left + side * index, band.top, side, side)),
    ];
  }

  /// The width [text] is painted at in a [room] ([_paintBandText]'s fit).
  double _bandTextWidth(String text, TextStyle style, Size room) {
    if (text.isEmpty || room.width <= 0) {
      return 0;
    }
    final set = timelineWordSetOnto(text, style, room.width);
    return set.glyph.width * wordFit(set.glyph.size, room).x;
  }

  /// A row badge's glyph ([LinkKind.glyph]) in the accent, centred in
  /// [rect].
  void _paintLinkIcon(Canvas canvas, Rect rect, IconData icon) {
    final glyph = laidOutGlyph(
      String.fromCharCode(icon.codePoint),
      TextStyle(
        fontSize: rect.height,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        color: colorScheme.primary,
        height: 1.0,
      ),
    );
    glyph.paint(
      canvas,
      rect.center - Offset(glyph.width / 2, glyph.height / 2),
    );
  }

  /// The wash over [cutId]'s block where the window keeps it, row-local
  /// ([storyboardCutWashOn]); none outside the window.
  Wash? washOf(CutId cutId) {
    final window = visibleFrameWindow();
    for (final at in _cutsBy(window)) {
      final entry = entries[at];
      if (entry.cutId != cutId) {
        continue;
      }
      final plate = _placedFor(at, window: window)?.rect;
      return plate == null
          ? null
          : storyboardCutWashOn(
              plate,
              panelSpans: _panelSpansOn(plate, (
                startFrame: entry.startFrame,
                cells: storyboardCellsOf(entry),
              )),
              corner: plateCorner,
              grid: _grid,
            );
    }
    return null;
  }

  /// The block covering row-local [position], or null between blocks.
  StoryboardCutBlockVisual? blockAt(Offset position) {
    for (final block in blocks()) {
      if (block.rect.contains(position)) {
        return block;
      }
    }
    return null;
  }

  StoryboardCutBlockVisual? blockForCut(CutId cutId) {
    for (final block in blocks()) {
      if (block.cutId == cutId) {
        return block;
      }
    }
    return null;
  }

  /// D29: the cut-block text grade — the title and the length alike, not a
  /// cell-fitted 9 that shrank to ~6px at storyboard zooms.
  static const double _wordSize = 11;

  // The CELLS' writing convention on every cut-block label too (user
  // 2026-07-29, "cut blocks and storyboard blocks read as one"): panel ink
  // carried by the shared GROUND LAW (2026-08-17, the difference blend's
  // successor) — one solid, black or white by the luminance of the fill
  // each label sits on, in place of scrims, halos and per-surface colours.
  // The styles' colors are layout/cache identity; the paint resolves the
  // real ink through [paintTimelineGlyphOnGround].
  //
  // 🗣️F-234 (유저 2026-09-29): 「코마텍스트가 위아래 정렬이 중앙이아니라
  // 살짝위라던가 … 특히 컷블록의 코마텍스트. 관련 텍스트 통일」 — the words
  // are printed the block word's one way ([timelineBlockWordStyle]).
  // ↩️They were `labelSmall` at 11, whose 1.45 line made a 16px box: taller
  // than the 13px band, so every word was narrowed to 81% of its height to
  // fit a band its ink never overflowed.
  TextStyle get _titleStyle => bandWordStyleOn(baseTextStyle);

  /// A band's word in [base]'s face — the cut's name, and the `+` the conte
  /// row under this one wears where a cut has no conte layer
  /// ([paintBandWord]).
  static TextStyle bandWordStyleOn(TextStyle base) => timelineBlockWordStyle(
    base,
    ink: timelineDrawingInkColor,
    fontSize: _wordSize,
    bold: true,
  );

  /// The bands' LENGTH word — the cut's length, at the frame blocks' 0.72
  /// (R27 #3: bold — the readout was too easy to miss).
  TextStyle get _totalStyle => timelineBlockWordStyle(
    baseTextStyle,
    ink: timelineDrawingInkColor.withValues(alpha: 0.72),
    fontSize: _wordSize,
    bold: true,
  );

  /// The BANDS' composited fill — the ground the writing in them sits on.
  /// The bands wear the range tint whenever the block is range-selected, so
  /// this is one expression of the same fills [_paintBlock] lays down.
  Color _bandGround(StoryboardCutBlockVisual block) =>
      storyboardCarriedWritingGround(block);

  /// The PLATE — around the strip's pictures, in no state of the block's:
  /// a selection colours what is NOT the picture, and the wash of the cut
  /// you stand on or hover lies over that ([storyboardCutWashOn]).
  Color get _stripGround => storyboardCutBlockBackgroundColor;

  @override
  void paintWords(Canvas canvas, Size size) {
    for (final block in blocks()) {
      _paintBlock(canvas, block);
    }
  }

  /// The CUT PLATE's corner — the V row's block, rounded by the frame-block
  /// law like every other block: 6px, no larger than half a frame's cell or
  /// half the plate. The plate is a container with bands, and it is the ONE
  /// rounded thing in it — what sits inside is square and clipped by this
  /// corner (유저 2026-09-26: 「블록이 모서리 둥근건 블록 자체」).
  ///
  /// 🗣️F-219 (유저 2026-09-28): 「컷블록의 꼭짓점은 10%대에서도 작은 줌에서도
  /// 둥근데, se블록이나 타임라인의 프레임블록은 네모남 … 컷블록을 작은 줌에서
  /// 네모나게 되는 법으로 통일」. ↩️A constant 8px, round at every zoom.
  Radius get plateCorner => timelineBlockCornerRadiusAt(
    cellExtent: _cellExtent,
    crossExtent: crossAxisExtent,
  );

  void _paintBlock(Canvas canvas, StoryboardCutBlockVisual block) {
    final rrect = RRect.fromRectAndRadius(block.rect, plateCorner);
    // 🗣️유저 2026-09-26: 「패딩/실루엣선 이런거 싹 없도록 심플하게만」 — the
    // block is its plate, its bands, its partings and its pictures, painted,
    // and nothing else: no outline, no silhouette. The plate's one rounded
    // outline clips everything inside it. ↩️A light outline wrapped the
    // plate (R26 #8) and each panel (#15, the seam between two touching
    // pictures) until then; the edges' white triangles drowned in it
    // (「애초 블럭이 실루엣이 흰색이라」). The cut you stand in is the
    // playhead's to say (F-212); ↩️its plate said it too, in the accent.
    canvas.drawRRect(rrect, Paint()..color = _stripGround);
    canvas.save();
    canvas.clipRRect(rrect);
    _paintBandGround(canvas, block);
    _paintPanelPictures(canvas, block);
    canvas.restore();
    _paintWriting(canvas, block);
  }

  /// The block's band ground ([storyboardCutBandGround]) in the cut's
  /// label. A range selection tints it ([storyboardCutBandColor]).
  void _paintBandGround(Canvas canvas, StoryboardCutBlockVisual block) {
    final cut = Paint()..color = _bandGround(block);
    for (final ground in storyboardCutBandGround(
      block.rect,
      panelSpans: _panelSpansOf(block),
      grid: _grid,
    )) {
      canvas.drawRect(ground, cut);
    }
  }

  /// THE BANDS carry the writing, so nothing is drawn over the picture and
  /// no scrim is needed. The cut's number at its top band's left end and its
  /// length at its bottom band's right end — the conte sheet's CUT and TIME
  /// columns sit outside the picture cell exactly this way, one above and one
  /// below, and this is that sheet turned on its side.
  void _paintWriting(Canvas canvas, StoryboardCutBlockVisual block) {
    final cutGround = _bandGround(block);
    canvas.save();
    canvas.clipRect(block.topBand);
    final badges = badgeSquaresOf(block);
    final top = block.topBand;
    paintBandWord(
      canvas,
      text: block.title,
      style: _titleStyle,
      // A linked cut's name gives up its badges' squares at its end, so they
      // stand right of it however the name narrows.
      band: Rect.fromLTRB(
        top.left,
        top.top,
        top.right - badges.length * top.height,
        top.bottom,
      ),
      alignRight: false,
      ground: cutGround,
    );
    if (drawsLinkGlyphs) {
      for (final (kind, square) in badges) {
        _paintLinkIcon(canvas, square, kind.glyph);
      }
    }
    canvas.restore();

    canvas.save();
    canvas.clipRect(block.bottomBand);
    // D27: a cut with no storyboard layer prints NOTHING beside its length —
    // the explanatory copy is gone.
    if (lengthPrintedOn(block) case final length?) {
      paintBandWord(
        canvas,
        text: length,
        style: _totalStyle,
        band: block.bottomBand,
        alignRight: true,
        ground: cutGround,
      );
    }
    canvas.restore();
  }

  /// What [block] prints of its length: its total, and where its O.L draw it
  /// longer, that length after it — as much of it as the band has room for.
  ///
  /// 🗣️F-755 (유저 2026-12-29): 「ol넣으면 컷블록의 오른쪽아래 초수 쓰는곳에
  /// ol포함한 샤쿠도 적도록. 공간있으면 콘티용지패널이랑 동일하게 2+12
  /// OL포함길이 (3+6) 이렇게 쓰고, 부족하면 OL포함길이 없애고 2+12 (3+6)
  /// 이렇게 쓰도록」. Short of that room too it is the total alone (관제
  /// 12-29), which narrows as every band word does: a bracket is never shown
  /// half.
  String? lengthPrintedOn(StoryboardCutBlockVisual block) {
    final (total, drawn) = (block.total, block.drawnLength);
    if (total == null || drawn == null) {
      return total;
    }
    final room = block.bottomBand.width - _padding * 2;
    for (final said in ['$total $drawnLengthWord $drawn', '$total $drawn']) {
      if (laidOutGlyph(said, _totalStyle).width <= room) {
        return said;
      }
    }
    return total;
  }

  /// [block]'s panels' stretches along it, row-local ([storyboardPanelSpans]).
  List<({double from, double to})> _panelSpansOf(
    StoryboardCutBlockVisual block,
  ) => _panelSpansOn(
    block.rect,
    (startFrame: block.startFrame, cells: block.cells),
  );

  /// [_panelSpansOf] of a cut whose block lies on [plate].
  List<({double from, double to})> _panelSpansOn(
    Rect plate,
    ({int startFrame, List<StoryboardCoverageCell> cells}) cut,
  ) => storyboardPanelSpans(
    plate,
    cut,
    left: _left,
    cellExtent: _cellExtent,
  );

  /// A band's word, held to one end of [band]. Nothing is drawn with
  /// nothing to draw, or no stretch at all to draw it in. The cut's name
  /// and length are printed so — and the `+` of a cut with no conte layer,
  /// on the conte row under this one, so the two rows' words are one print.
  ///
  /// 🚨It keeps its type and narrows into the band (B, 유저 2026-09-24:
  /// 「컷블록의 텍스트든 se텍스트든 뭐든」) — to a sliver if that is all the
  /// room there is, never to nothing ([wordCondensation]: 「절대 안
  /// 사라지도록」). ↩️A title too long for its band was cut to an ellipsis —
  /// the `Text` + `TextOverflow.ellipsis` it was painted in for — so a cut's
  /// name lost its end at zoom-out.
  static void paintBandWord(
    Canvas canvas, {
    required String text,
    required TextStyle style,
    required Rect band,
    required bool alignRight,
    required Color ground,
  }) {
    if (text.isEmpty || band.width <= 0) {
      return;
    }
    // The inset gives way to a stretch narrower than two of it, so a word
    // narrowed there stays in its own stretch.
    final inset = math.min(_padding, band.width / 2);
    final room = Size(band.width - inset * 2, band.height);
    // Its letter gaps give way first, then it narrows (F-234-Q1).
    final set = timelineWordSetOnto(text, style, room.width);
    final fit = wordFit(set.glyph.size, room);
    final width = set.glyph.width * fit.x;
    final height = set.glyph.height * fit.y;
    final dx = alignRight ? band.right - inset - width : band.left + inset;
    final origin = Offset(dx, band.top + (band.height - height) / 2);
    paintTimelineGlyphOnGround(
      canvas,
      origin,
      text,
      style,
      ground: ground,
      fit: fit,
      tightening: set.tightening,
    );
  }

  /// One picture per PANEL, each in its own slice of the strip — where the
  /// painter draws them AND where the edges read their ground
  /// ([groundsOf]): one definition, or an edge's ink disagrees with what it
  /// stands on.
  ///
  /// The slice is measured in FRAMES, like every other x on this row: a
  /// panel's picture starts where its division does, so it lines up with
  /// the ruler, the playhead and the SE rows. A block drawn at
  /// [minBlockWidth] is wider than its frames, and its panels simply clip.
  ///
  /// No coverage reading (or a mid-rebuild mismatch) places nothing, and
  /// the plate under the strip shows. ↩️It laid a shade over the whole
  /// block, which would cover the bands now that they are painted first.
  Iterable<({Rect slot, ui.Image? image})> _picturesOf(
    StoryboardCutBlockVisual block,
  ) sync* {
    if (!showThumbnails || block.thumbnails.length != block.cells.length) {
      return;
    }
    for (final (:index, span: _, :slot) in _panelSlotsOf(block)) {
      yield (slot: slot, image: block.thumbnails[index]);
    }
  }

  /// Each panel's slice of the strip, row-local
  /// ([storyboardPanelSlotsIn]) — where its picture is drawn.
  Iterable<({int index, ({double from, double to}) span, Rect slot})>
  _panelSlotsOf(StoryboardCutBlockVisual block) =>
      storyboardPanelSlotsIn(block.strip, _panelSpansOf(block), grid: _grid);

  /// What a mark over [block] stands on besides its plate, row-local: its
  /// two bands in their fill and each panel's picture on its paper — a
  /// pending one on its placeholder's shade. The same fills [_paintBlock]
  /// lays down, read rather than measured.
  List<TimelineChromeGround> groundsOf(StoryboardCutBlockVisual block) {
    final cut = _bandGround(block);
    return [
      (rect: block.topBand, color: cut),
      (rect: block.bottomBand, color: cut),
      for (final (:slot, :image) in _picturesOf(block))
        if (image == null)
          (rect: slot, color: AppColors.washUp)
        else
          (
            rect: panelPictureIn(slot, image).intersect(slot),
            color: storyboardPanelPictureGroundColor,
          ),
    ];
  }

  void _paintPanelPictures(Canvas canvas, StoryboardCutBlockVisual block) {
    for (final (:slot, :image) in _picturesOf(block)) {
      canvas.save();
      // 🚨THE ROUNDING IS THE PLATE'S (유저 2026-09-26): 「블록이 모서리
      // 둥근건 블록 자체잖아 … 지금 컷블록이나 콘티블록은 둥근 모서리의
      // 안쪽에 있는것이잖아. 띠가 있으니까. 그래서 모서리가 둥글 이유가
      // 없을거같거든? 관련 로직 삭제. 만약 나중에 띠부분까지 전면 썸네일로
      // 표시한다면 자연스럽게 모서리 잘리도록 낡지않는구조로」 — a picture is
      // clipped to its own panel and nothing rounder. Every picture is drawn
      // inside the plate's clip ([_paintBlock]), so the one round corner a
      // picture can meet is the plate's: a picture that some day fills the
      // bands too is cut by it with no change here.
      // ↩️D30 / I-43 gave each picture the timeline's block corner (「a panel
      // is a frame block in thumbnail mode」), which rounded it INSIDE the
      // plate, between the bands.
      canvas.clipRect(slot);
      paintPanelPicture(canvas, image, slot);
      canvas.restore();
      // ⛔No silhouette (유저 2026-09-26: 「패딩/실루엣선 이런거 싹 없도록」):
      // two touching panels part by the band's ground before the second
      // ([storyboardCutBandGround]). ↩️#15 outlined each panel, the seam the
      // removed division rules used to draw; then nothing parted them until
      // cut-blocks-need-a-line-between-them-Q1.
    }
  }


  /// What [entry]'s block is drawn from, its pictures aside: its place —
  /// where it starts and where it ends, which is its length too
  /// ([_placedFor]; no block reads the entry's `duration`) — the cut's
  /// name and colour label, and the cut's conte row — whose blocks the
  /// strip is cut into panels by.
  Object _drawnOf(StoryboardTimelineLayoutEntry entry) => (
    entry.cutId,
    entry.startFrame,
    entry.endFrame,
    entry.cut.name,
    entry.cut.metadata.mark,
    ByIdentity(storyboardLayerForCut(entry.cut)),
  );

  /// What a pass draws: each block the window keeps ([_drawnOf]), with what
  /// the pictures it asks for are made of ([_picturesMadeOf], the ones
  /// [_thumbnailsFor] is asked for). Two painters of one row read
  /// the same live window, so it compares what the two would draw NOW — and
  /// a window that moves repaints the row whatever this said.
  ///
  /// ↩️The blocks of the whole film were compared, and only the pictures by
  /// the window (a-storyboard-drag-asks-every-cut-at-every-step).
  List<Object> get _drawn {
    final window = visibleFrameWindow();
    return [
      for (final at in _cutsBy(window))
        if (_placedFor(at, window: window)?.rect case final rect?)
          (
            _drawnOf(entries[at]),
            ByList(_picturesMadeOf(entries[at], plate: rect)),
          ),
    ];
  }

  @override
  // Geometry, selection, hover and a landed picture are absent on purpose —
  // they arrive through `repaint`.
  //
  // 🚨THE CUTS BY WHAT THE ROW DRAWS OF THEM, never by the cut (card
  // a-twirl-repaints-the-film-views-cut-band, 11-22). ↩️`ByIdentity
  // (entries)`: every edit inside a cut makes a new cut and the row is
  // built again with it — as it must be, its presses and its pictures are
  // asked with the cut as it is — so a lane twirled on the camera row
  // painted every block of the film again (🔬the test VM, three cuts: four
  // twirls, the band four times, an image each).
  Object get props => (
    ByList(_drawn),
    BySet(linkedCutIds),
    BySet(syncedCutIds),
    drawsLinkGlyphs,
    ByList(transitionSpans),
    drawnLengthWord,
    crossAxisExtent,
    minBlockWidth,
    rowAddress,
    colorScheme,
    baseTextStyle,
    showSeconds,
    countingBase,
    showThumbnails,
    devicePixelRatio,
  );

  // 🚨ONLY WHAT THE SENTENCE READS (I-57, 10-14) — where a block lies and
  // what it prints ([_placedFor]). It asked each block for its whole
  // picture — its panels' thumbnails, the cut you stand on — for a sentence
  // that reads its name and its length, as the timeline's row asked its
  // cells for theirs ([TimelineRowCellsPainter.semanticsBuilder]).
  @override
  SemanticsBuilderCallback get semanticsBuilder => (size) {
    final window = visibleFrameWindow();
    return [
      // One node per block: the `Text` widgets these replaced carried their
      // own, and dropping them would take the row away from screen readers.
      for (final at in _cutsBy(window))
        if (_placedFor(at, window: window) case (
          :final rect,
          :final title,
          :final total,
          :final drawnLength,
        ))
          CustomPainterSemantics(
            rect: rect,
            properties: SemanticsProperties(
              // Joined from the parts that EXIST: a cut of one comma prints
              // no length (D23), and an unconditional joiner would leave
              // its space behind. ↩️The storyboard layer's name stood
              // between the two while the conte blocks were this block's
              // (I-73: they are the conte row's cells, which say their own).
              label: [title, ?total, ?drawnLength].join(' '),
              textDirection: TextDirection.ltr,
            ),
          ),
    ];
  };
}

/// What the V row's edges stand on ([TimelineChromeGrounds]): the bands and
/// the pictures of the block under an edge ([StoryboardCutBlocksPainter
/// .groundsOf]). The plate is the rest — the chrome's own `gripGround`.
///
/// Made once a paint: the blocks are read against the live geometry then,
/// and each edge finds its block by halving rather than by a walk.
///
/// ↩️It took the offset of a chrome layer mounted part-way down the row —
/// the conte blocks', a band in — while the row had two papers; the cut's
/// own chrome covers the whole row (I-73).
class StoryboardPlateGrounds implements TimelineChromeGrounds {
  StoryboardPlateGrounds(this._painter) : _blocks = _painter.blocks();

  final StoryboardCutBlocksPainter _painter;

  /// In track order — so in x order.
  final List<StoryboardCutBlockVisual> _blocks;

  @override
  List<TimelineChromeGround> under(Rect box) {
    final block = _blockAt(box.center.dx);
    if (block == null) {
      return const [];
    }
    return [
      for (final ground in _painter.groundsOf(block))
        if (ground.rect.overlaps(box)) ground,
    ];
  }

  /// The first block not wholly left of [x]. In a gap that is the next
  /// block, which is harmless: [under] keeps only the grounds its box
  /// touches.
  StoryboardCutBlockVisual? _blockAt(double x) {
    var low = 0;
    var high = _blocks.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_blocks[middle].rect.right <= x) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low == _blocks.length ? null : _blocks[low];
  }
}

/// A cut block's three bands in its [plate], top to bottom: the cut's, the
/// strip, the cut's ([panelStripBandOf]) — each band from the plate's edge
/// to the strip's, so the three meet on the device rows the strip's edges
/// stand on.
({Rect top, Rect strip, Rect bottom}) storyboardCutBandsOf(
  Rect plate, {
  required DeviceGrid grid,
}) {
  final band = panelStripBandOf(plate.height, grid: grid);
  final stripTop = plate.top + band.top;
  final stripBottom = stripTop + band.height;
  return (
    top: Rect.fromLTRB(plate.left, plate.top, plate.right, stripTop),
    strip: Rect.fromLTRB(plate.left, stripTop, plate.right, stripBottom),
    bottom: Rect.fromLTRB(plate.left, stripBottom, plate.right, plate.bottom),
  );
}

/// Whether a block's [strip] has room for its panels' pictures — the one
/// answer for what is drawn there, what is asked for it and where its
/// partings stand ([storyboardPanelSlotsIn]).
bool storyboardStripShowsPictures(Rect strip) =>
    strip.width > 0 && strip.height > 0;

/// Each of [cut]'s panels' stretch along its [plate]: measured in FRAMES
/// ([left], a frame's leading edge where the plate is laid) from the cut's
/// first like every other x on the row, and held inside the plate (a plate
/// drawn at its floor width is wider than its frames).
List<({double from, double to})> storyboardPanelSpans(
  Rect plate,
  ({int startFrame, List<StoryboardCoverageCell> cells}) cut, {
  required double Function(int frame) left,
  required double cellExtent,
}) => [
  for (final cell in cut.cells)
    if (cellExtent <= 0)
      (from: plate.left, to: plate.right)
    else
      // ↩️The cut's first frame was read back off the block's left edge
      // (「a block starts on its cut's first boundary」) — and the edge is
      // painted on the device grid, so where that rounded it down, 37 to
      // 36.8 at 1.25, it read frame 36 and every panel stood a frame early:
      // the plate showed between the last one and the end parting (101010,
      // cut-blocks-need-a-line-between-them, 12-03).
      (
        from: math.max(plate.left, left(cut.startFrame + cell.startIndex)),
        to: math.min(
          plate.right,
          left(cut.startFrame + cell.endIndexExclusive),
        ),
      ),
];

/// Each panel's slice of a block's [strip], by its index in [panelSpans]:
/// what of the strip its stretch leaves it ([panelSlotIn]) — where its
/// picture is drawn, and where the partings stand
/// ([storyboardCutBandGround]). None in a strip that shows no picture.
Iterable<({int index, ({double from, double to}) span, Rect slot})>
storyboardPanelSlotsIn(
  Rect strip,
  List<({double from, double to})> panelSpans, {
  required DeviceGrid grid,
}) sync* {
  if (!storyboardStripShowsPictures(strip)) {
    return;
  }
  for (final (index, span) in panelSpans.indexed) {
    final slot = panelSlotIn(strip, span, axis: Axis.horizontal, grid: grid);
    if (slot.width > 0) {
      yield (index: index, span: span, slot: slot);
    }
  }
}

/// THE BAND GROUND of a cut's [plate] — its two bands, and across its strip
/// the partings at its two ends and before each panel, where the matter
/// stands back ([panelPartingWidth]): what the row lays in the cut's label
/// ([StoryboardCutBlocksPainter]), and all the wash of the cut you stand on
/// or hover covers ([storyboardCutWashOn]).
List<Rect> storyboardCutBandGround(
  Rect plate, {
  required List<({double from, double to})> panelSpans,
  required DeviceGrid grid,
}) {
  final bands = storyboardCutBandsOf(plate, grid: grid);
  final strip = bands.strip;
  if (!storyboardStripShowsPictures(strip)) {
    return [bands.top, bands.bottom];
  }
  // Each from the numbers the slots beside it are read from
  // ([panelSlotIn]), so the two meet on one device column.
  Rect before(({double from, double to}) span) =>
      panelPartingBefore(strip, span, axis: Axis.horizontal, grid: grid);
  return [
    bands.top,
    bands.bottom,
    before((from: strip.left, to: strip.right)),
    for (final (index: _, :span, slot: _) in storyboardPanelSlotsIn(
      strip,
      panelSpans,
      grid: grid,
    ))
      if (before(span) case final parting when parting.left > strip.left)
        parting,
    panelPartingAtEnd(strip, axis: Axis.horizontal, grid: grid),
  ];
}

/// THE WASH OF A CUT BLOCK — the cut you stand on's on a V row, and the cut
/// you hover's the same (I-211-Q1: 「호버하면서 서있는곳이면 색은 딱히
/// 안바뀜. 중첩안됨」): the standing wash over its [plate]'s band ground
/// alone, inside the plate's round [corner] — never over its pictures or
/// its plate (F-248, 10-01: 「썸네일 제외한 띠 부분」).
///
/// 🗣️F-657-Q2 (유저 2026-12-12): 「다른 행처럼 위에 덮는 층으로 (통일)」 —
/// it lies over the row on the layer every row's standing wash rides, and
/// the cut's words are under it as every block's are. ↩️The row painted it
/// as its bands' ground, and a cut crossed while you stood on the V row
/// painted every block's words and edges again (🔬1.5 ms of a crossing's
/// 2.4 ms paint, 검증 12-11).
Wash storyboardCutWashOn(
  Rect plate, {
  required List<({double from, double to})> panelSpans,
  required Radius corner,
  required DeviceGrid grid,
}) => (
  rect: plate,
  decoration: StoryboardCutBandWash(
    ground: [
      for (final ground in storyboardCutBandGround(
        plate,
        panelSpans: panelSpans,
        grid: grid,
      ))
        ground.shift(-plate.topLeft),
    ],
    corner: corner,
  ),
);

/// The standing wash over [ground], in the box it is laid in, inside the
/// plate's round [corner] ([storyboardCutWashOn]).
@immutable
class StoryboardCutBandWash extends Decoration {
  const StoryboardCutBandWash({required this.ground, required this.corner});

  final List<Rect> ground;
  final Radius corner;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _StoryboardCutBandWashPainter(this);

  @override
  bool operator ==(Object other) =>
      other is StoryboardCutBandWash &&
      other.corner == corner &&
      listEquals(other.ground, ground);

  @override
  int get hashCode => Object.hash(corner, Object.hashAll(ground));
}

class _StoryboardCutBandWashPainter extends BoxPainter {
  _StoryboardCutBandWashPainter(this._wash);

  final StoryboardCutBandWash _wash;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null) {
      return;
    }
    final ground = Path();
    for (final rect in _wash.ground) {
      ground.addRect(rect.shift(offset));
    }
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(offset & size, _wash.corner));
    canvas.drawPath(ground, Paint()..color = timelineStandingWashColor);
    canvas.restore();
  }
}

/// The wash of the cut [cut] names over a folded V row's [blocks]
/// ([StoryboardCutBlocksPainter.washOf]) — on a layer of its own over
/// them, as the open row's rides its group's ([storyboardCutWashOn]).
class StoryboardCutWash extends StatelessWidget {
  const StoryboardCutWash({super.key, required this.blocks, required this.cut});

  final StoryboardCutBlocksPainter blocks;
  final ValueListenable<CutId?> cut;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(painter: _StoryboardCutWashPainter(blocks, cut)),
    ),
  );
}

class _StoryboardCutWashPainter extends CustomPainter {
  _StoryboardCutWashPainter(this.blocks, this.cut)
    : super(
        repaint: Listenable.merge([
          cut,
          timelineFrameDrawing(blocks.geometry),
          ?blocks.windowBucket,
        ]),
      );

  final StoryboardCutBlocksPainter blocks;
  final ValueListenable<CutId?> cut;

  @override
  void paint(Canvas canvas, Size size) {
    final cutId = cut.value;
    final wash = cutId == null ? null : blocks.washOf(cutId);
    if (wash != null) {
      paintWash(canvas, wash);
    }
  }

  @override
  bool shouldRepaint(_StoryboardCutWashPainter oldDelegate) =>
      !identical(oldDelegate.blocks, blocks) ||
      !identical(oldDelegate.cut, cut);
}
