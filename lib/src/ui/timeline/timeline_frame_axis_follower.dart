import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../layout/device_grid_scroll_controller.dart';
import 'timeline_edge_auto_pan.dart';
import 'timeline_frame_range_policy.dart';
import 'timeline_frame_window.dart';

/// The frame axis following its scroll controller — UI-R9 #12a: NO
/// setState per pixel. The offset notifier carries the offset to the
/// windows and to the frame math; the window bucket drives the
/// re-windowing (UI-R16: quantized span buckets, so the painters repaint
/// once per span crossing and the frames between are pure translation);
/// only an ENDLESS-extent growth (a real relayout, rare) still rebuilds
/// the host.
///
/// ↩️F-95: the notifier used to drive the ruler translate as well. It is a
/// COPY of the position, and a copy can fall behind ([rereadAfterLayout]
/// says when), so the rulers read the position itself now
/// ([ScrollFollower]).
///
/// 🚨One object for the rail, the sheet and the storyboard. Each kept its
/// own copy of this walk — three `handle…Scroll` bodies, three activity
/// watchers, three trailing-frame fields — and the audit's clone scan
/// (2026-09-03) found them. The host hands over its notifiers and its
/// numbers; the follower owns the watched position and the trailing count.
class TimelineFrameAxisFollower {
  TimelineFrameAxisFollower({
    required this.controller,
    required ValueNotifier<double> frameAxisOffset,
    required this.frameWindowBucket,
    required this.cellExtent,
    required this.baseFrameCount,
    required this.viewportFillFrames,
    required this.rebuild,
    required this.isMounted,
  }) : _frameAxisOffset = frameAxisOffset {
    frameAxisOffset.addListener(_followTheAxis);
    _stoodAt = frameAxisOffset.value;
    _standUnread();
  }

  /// 🚨Born where the axis stands (F-143), its windows cut there too: a
  /// panel is built only while it shows (유저 2026-10-14), and a tab put
  /// back in front at a kept offset otherwise cut its rows and its ruler
  /// for the first page until a scroll crossed a span. 🧪Bucket 0 under a
  /// grid standing in bucket 58.
  ///
  /// And so again whenever the axis moves with no scrollable under it — a
  /// panel that keeps its State through a fold and builds no body there
  /// (the storyboard): the one built when it opens is built as a newborn,
  /// reaching where the folded row turned the axis.
  void _standUnread() {
    _read = false;
    frameWindowBucket.value = timelineFrameWindowBucketOf(
      offset: frameAxisOffset.value,
      cellExtent: cellExtent(),
    );
  }

  final ScrollController controller;

  /// The frame-axis pixel offset, for the surfaces that window and count —
  /// the place's the panel shows now ([standOn]).
  ValueNotifier<double> get frameAxisOffset => _frameAxisOffset;
  ValueNotifier<double> _frameAxisOffset;

  /// [axis] followed from here on — another place's: a cut or a timeline
  /// opened (H78), each keeping its own scroll. The scrollable stands where
  /// that place was left at once, not after the frame, so no layout of the
  /// place it leaves can clamp its position into the record of the place
  /// it opens.
  void standOn(ValueNotifier<double> axis) {
    if (identical(axis, _frameAxisOffset)) {
      return;
    }
    _frameAxisOffset.removeListener(_followTheAxis);
    _frameAxisOffset = axis..addListener(_followTheAxis);
    if (!controller.hasClients) {
      _standUnread();
      return;
    }
    _jumpToTheAxis(controller.position);
  }

  /// The quantized span bucket — the painters' repaint trigger.
  final ValueNotifier<int> frameWindowBucket;

  /// The frame cell's extent along the axis, read at event time (zoom
  /// changes it).
  final double Function() cellExtent;

  /// The frames the content holds before the endless trailing room.
  final int Function() baseFrameCount;

  /// The frames the viewport needs to read papered
  /// ([endlessViewportFillFrames]) — recorded by the host's layout.
  final int Function() viewportFillFrames;

  /// The host's setState, for the rare relayout.
  final void Function(VoidCallback fn) rebuild;

  final bool Function() isMounted;

  /// The endless room past the content's end, in frames — grown as the
  /// user scrolls past the end, shrunk back once the scroll settles; until
  /// the scrollable is first read, the room reaching the axis
  /// ([_reachingTheAxis]).
  int get trailingFrames => _read ? _trailing : _reachingTheAxis();

  int _trailing = 0;

  /// The frames the axis is BUILT for (UI-R12 #16): the cells scrolled
  /// into existence — the content and the endless room past it — and never
  /// fewer than the viewport needs to read as one continuous sheet. The
  /// scrollbar and the scroll physics clamp here, and only a move that
  /// overshoots — a ruler's edge-drag, a walk or a page past the end —
  /// grows it, with a screen of runway ahead while a hand holds the strip
  /// that drags it ([_cutAt]).
  ///
  /// 🚨ONE law for the rail, the sheet and the storyboard: each spelled it
  /// beside its follower, and a run's next page asks it again for where
  /// the turn will stand the axis ([nextPage]).
  int get renderedFrameCount => _builtWith(trailingFrames);

  int _builtWith(int trailing) =>
      math.max(baseFrameCount() + trailing, viewportFillFrames());

  /// Whether the scrollable has been read since the follower was born
  /// ([handleScroll]) — until then it is built reaching the axis.
  bool _read = false;

  /// The room grown to reach the view standing where the AXIS stands —
  /// what a scrollable not yet read is built for.
  ///
  /// 🚨A panel is built where its axis was left: it is built only while it
  /// shows (유저 2026-10-14), so a tab put back in front builds its grid
  /// anew at the kept offset — and the kept offset may stand in the endless
  /// room, which belonged to the grid that went. ↩️Built for none of it,
  /// the new grid's first layout pulled the view back to the cut's end and
  /// handed that back to the axis: 🧪1,334px lost on one switch. Its first
  /// read keeps the room it was built for ([handleScroll]).
  ///
  /// ⛔Only until then: past it, the room is the one its scrolls grew. A
  /// film that shortens under a view at its end pulls the view back
  /// (F-119), and a grid that reached the axis on every build held the view
  /// where the film no longer was.
  ///
  /// ⚠️By the view the scrollable has once it has one — the room [_cutAt]
  /// grows is measured by it, and a run's next page is built as that cut
  /// builds it ([nextPage]). Before its first layout, a view the fill rounds
  /// up to.
  int _reachingTheAxis() {
    final position = controller.hasClients ? controller.position : null;
    return _grownFor(
      _trailing,
      endlessTrailingFrames(
        baseFrameCount: baseFrameCount(),
        currentTrailingFrames: _trailing,
        scrollOffset: frameAxisOffset.value,
        viewportExtent: position != null && position.hasViewportDimension
            ? position.viewportDimension
            : viewportFillFrames() * cellExtent(),
        frameCellExtent: cellExtent(),
      ),
    );
  }

  /// [next] as the room the axis takes over [current]: ⚠️GROWN ONLY WHERE
  /// THE FRAMES BUILT FALL SHORT of the view — not where the fill papers it
  /// already, as it papers a view standing at the start. A host reads the
  /// room for its own geometry (the storyboard's frame end), and a room
  /// grown there for nothing painted that host again on the frame after its
  /// first. 🧪The camera row of a storyboard built again for nothing.
  ///
  /// 🚨One law for every way the room changes — the axis born
  /// ([_reachingTheAxis]), moved ([_cutAt]) and come to rest ([_settle]).
  /// ↩️Only the first kept it: the first scroll to come to rest at the
  /// start grew the room the fill papered already, and the host built its
  /// whole grid for it — the first ruler pick after opening laid the
  /// timeline out again and dropped the bottom dock's image (card
  /// a-plain-frame-pick-stamps-the-whole-bottom-dock-again-once, 11-20).
  int _grownFor(int current, int next) =>
      next > current && _builtWith(next) == _builtWith(current)
      ? current
      : next;

  /// 🚨WHERE A PLAYING RUN'S NEXT PAGE TURN STANDS THIS AXIS: the bucket
  /// its windows are cut by there, and the frames it is built for there —
  /// what a row bakes that page's tiles for while the run plays the page
  /// before ([TimelineRowCellsPainter.tileSpansOfThePage]). Where the
  /// turn goes is the page law's ([nextPageScrollOffset]) — on, or back to
  /// the first frame once a run of [runFrames] wraps before it leaves the
  /// window — and the axis stands there by its own cut ([_standAt]): a
  /// page past the built end grows the endless room under it, and a wrap
  /// may shrink it.
  ///
  /// ↩️A row guessed the turn off its bucket, and took a window that
  /// reached the built end for a run about to wrap: the last page before
  /// the cut's end was never baked, and the turn to it grew the axis, so
  /// even its spans cut at the old end were not the ones the turn showed.
  /// 🔬Cut 302 at 144Hz, first loop (10-12): every row's last three spans
  /// landed cold after that turn, and the rows were laid out again.
  ///
  /// Null while the axis is not laid out.
  TimelineNextPage? nextPage({required int runFrames}) {
    if (!controller.hasClients ||
        !controller.position.hasViewportDimension) {
      return null;
    }
    final position = controller.position;
    final to = nextPageScrollOffset(
      (offset: position.pixels, viewport: position.viewportDimension),
      extent: cellExtent(),
      runSteps: runFrames,
    );
    final (:bucket, :trailing) = _cutAt(to);
    return (
      bucket: bucket,
      builtFrames: _builtWith(trailing),
      along: to - position.pixels,
    );
  }

  ScrollPosition? _watchedPosition;

  late final _OnceAfterThisFrame _reread = _OnceAfterThisFrame(() {
    if (isMounted()) {
      handleScroll();
      if (controller.hasClients) {
        keepWindowWhereShown(controller.position, frameAxisOffset);
      }
    }
  });

  late final _OnceAfterThisFrame _follow = _OnceAfterThisFrame(() {
    if (isMounted()) {
      _followTheAxis();
    }
  });

  /// The offset the axis is PAINTED at: the position itself, read now —
  /// what [ScrollFollower] moves a ruler by, so a press on that ruler
  /// counts its frame from the same number.
  double get paintedOffset =>
      singleScrollPixelsOf(controller) ?? frameAxisOffset.value;

  /// The controller's listener.
  ///
  /// ⛔A scrollable folded away does not write the axis — the row on screen
  /// owns it then, and this one only follows ([_followTheAxis]). Clamped to
  /// its own range, or pulled there by its own layout, it would hand the
  /// row a place the row never turned to.
  ///
  /// 🚨Its FIRST read keeps the room it was built for: born at the kept
  /// offset, it was built for the room reaching it ([_reachingTheAxis]),
  /// and the next build took it back otherwise. Kept, not built again — it
  /// is the room this build already has.
  void handleScroll() {
    if (!controller.hasClients ||
        !controller.position.hasViewportDimension) {
      return;
    }
    _watchScrollActivity();
    if (!_read) {
      _trailing = _reachingTheAxis();
      _read = true;
    }
    final offset = controller.offset;
    if (offset == frameAxisOffset.value) {
      return;
    }
    keepWhereShown(controller.position, frameAxisOffset);
    _standAt(offset);
  }

  /// 🚨THE SCROLLABLE STANDS WHERE THE AXIS STANDS, whoever turned it
  /// (유저 2026-09-27: 「접힌 오버레이도 … 스크롤이동이나 다 구조적으로
  /// 동기화」). ↩️From 09-28 a folded panel kept its whole subtree while the
  /// folded row turned the axis this scrollable shares ([pageKeptAxis]);
  /// caught up only by the open layout's own pull
  /// ([TimelineScrollOffsetSync]), the first frame open painted the page it
  /// was folded on and jumped after it — and the storyboard, which has no
  /// such pull, stayed there for good. A fold builds no body since 10-23:
  /// with no scrollable, the windows follow by value ([_standUnread]).
  ///
  /// ⚠️Written from the middle of a build (the folded row anchoring a
  /// zoom), the move waits for the frame's end: moving a position there
  /// dirties the widgets that follow it while another subtree is building.
  void _followTheAxis() {
    if (!controller.hasClients) {
      _standUnread();
      return;
    }
    final position = controller.position;
    if (frameAxisOffset.value == position.pixels ||
        !position.hasContentDimensions) {
      return;
    }
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      _follow.ask();
      return;
    }
    // 🗣️F-225 (유저 2026-09-29): 「발생해서 스크롤 바뀐상태에서 타임라인
    // 펼치면 스크롤 동기화 안되어있음」. The axis may stand past the built end
    // — the folded row turns it by value, and a walk or a page reaches past
    // it ([jumpToReveal]) — and the scrollable goes there too, the cells
    // grown under it below ([_standAt]). ↩️It was held to the built end, so
    // the grid opened on a page the row had already left.
    _jumpToTheAxis(position);
  }

  void _jumpToTheAxis(ScrollPosition position) {
    final target = math.max(position.minScrollExtent, frameAxisOffset.value);
    if (target == position.pixels) {
      return;
    }
    controller.jumpTo(target);
    // The jump to the axis's own number finds nothing to write in
    // [handleScroll], so it cuts the windows here.
    _standAt(target);
  }

  /// The windows and the endless room, cut for the scrollable standing at
  /// [offset].
  void _standAt(double offset) {
    final (:bucket, :trailing) = _cutAt(offset);
    _stoodAt = offset;
    if (bucket != frameWindowBucket.value) {
      frameWindowBucket.value = bucket;
    }
    if (trailing != trailingFrames) {
      rebuild(() => _trailing = trailing);
    }
  }

  /// Where the axis last stood ([_standAt]) — what tells a move on from a
  /// move back.
  double _stoodAt = 0;

  /// Whether a hand holds a strip that drags the axis ([hold]), until it
  /// lets go ([letGo]).
  bool _held = false;

  /// A hand drags the axis by its strip — the timeline's ruler, the
  /// x-sheet's rail, the storyboard's ruler — and holds it until [letGo]: a
  /// view it pushes past the built end grows a screen of runway ahead
  /// ([_cutAt]).
  void hold() => _held = true;

  /// The hand let go of the strip ([hold]): no runway is grown past the end
  /// any more, and the axis comes to rest ([_settle]).
  void letGo() {
    _held = false;
    _settle();
  }

  /// The bucket and the endless room the axis takes standing at [offset]:
  /// what [_standAt] writes, and what [nextPage] reads before a turn.
  ///
  /// 🗣️유저 2026-11-07 (card a-live-dock-frame-costs-a-whole-draw-Q5, a:
  /// 「끌 때만 한 화면씩 — 구간 폭 일 다음에 같이 재서 착지」): a view a
  /// held strip pushes past the built end ([hold]) grows a screen of runway
  /// ahead ([endlessTrailingFrames]); and a move on never shrinks it, or the
  /// next pointer move would take back what this one built and every move
  /// would build the axis again. Moving back, or come to rest ([_settle]), the
  /// room shrinks as it always did. 🔬The drag past the end built the axis
  /// at every pointer move — 90 builds for 90 moves, 8 with the runway; the
  /// frame's build 5.6 → 4.3 ms on the timeline, 8.0 → 5.4 on the x-sheet,
  /// 6.4 → 2.4 on the storyboard (main PC at a ratio of 1.5, 11-07).
  /// ↩️A walk or a page past the end grew one too (Q4), and a short cut
  /// played on a loop built the axis 9 times in 5 s instead of once: the
  /// page past the end built a screen ahead, and the wrap to the start
  /// shrank it back.
  ({int bucket, int trailing}) _cutAt(double offset) {
    final position = controller.position;
    final viewport = position.viewportDimension;
    final pushedPast =
        _held &&
        position.hasContentDimensions &&
        offset > position.maxScrollExtent;
    return (
      bucket: timelineFrameWindowBucketOf(
        offset: offset,
        cellExtent: cellExtent(),
      ),
      trailing: _grownFor(
        trailingFrames,
        endlessTrailingFrames(
          baseFrameCount: baseFrameCount(),
          currentTrailingFrames: trailingFrames,
          scrollOffset: offset,
          viewportExtent: viewport,
          frameCellExtent: cellExtent(),
          runwayFrames: pushedPast
              ? endlessViewportFillFrames(
                  viewportExtent: viewport,
                  frameCellExtent: cellExtent(),
                )
              : 0,
          allowShrink:
              !position.isScrollingNotifier.value && offset <= _stoodAt,
        ),
      ),
    );
  }

  /// Re-reads the position once this frame's layout is done.
  ///
  /// 🚨F-95 (유저 2026-09-12): 「패널의 스플리터로 좌우 길이 바꾸면 타임라인
  /// 룰러랑 내부 프레임 영역이랑 위치가 좌우 방향으로 어긋남」. A viewport
  /// that grows past the end of its content pulls its position back during
  /// layout (`correctBy`) and calls no listener, so [handleScroll] never
  /// ran. 🧪Measured on the timeline, scrolled to 2635 and widened from 700
  /// to 1300: the position went to 2035 and [frameAxisOffset] stayed at
  /// 2635, settled. Everything that reads the copy kept the old number —
  /// the windows, the scrub math, and the layout's clamp, which pulled the
  /// view back to 2335 when the panel narrowed again.
  ///
  /// The host calls this from the layout that sizes the axis's viewport:
  /// that pass is where every such correction happens. One callback a
  /// frame, however many layouts ask.
  ///
  /// And the window that layout gave the axis is kept beside it
  /// ([keepWindowWhereShown]) — what the panel is revealed against when it
  /// is brought forward again, before it is built.
  void rereadAfterLayout() => _reread.ask();

  void _watchScrollActivity() {
    final position = controller.position;
    if (identical(position, _watchedPosition)) {
      return;
    }
    _watchedPosition?.isScrollingNotifier.removeListener(_settle);
    _watchedPosition = position;
    position.isScrollingNotifier.addListener(_settle);
  }

  /// The axis come to rest — its scroll settled, or the strip that dragged
  /// it let go ([letGo]): the trailing room shrinks as far as the view lets
  /// it, a runway left ahead with it.
  ///
  /// 🚨A scroll that stops while the frame lays out has not come to rest: a
  /// move past the built end leaves the position out of its range, its
  /// physics start the pull back to the end, and the layout that grows the
  /// room under it stops that pull (`BallisticScrollActivity`'s
  /// `applyNewDimensions`). Shrunk there, the runway that layout was built
  /// for went the frame after — every move past the end built the axis
  /// twice — and the rebuild was asked from the middle of a layout. 🧪The
  /// three strips' drag past the end (11-07,
  /// `a_drag_past_the_end_builds_a_screen_at_a_time_test.dart`).
  void _settle() {
    final position = _watchedPosition;
    if (position == null ||
        position.isScrollingNotifier.value ||
        SchedulerBinding.instance.schedulerPhase ==
            SchedulerPhase.persistentCallbacks) {
      return;
    }
    final next = _grownFor(
      trailingFrames,
      endlessTrailingFrames(
        baseFrameCount: baseFrameCount(),
        currentTrailingFrames: trailingFrames,
        scrollOffset: position.pixels,
        viewportExtent: position.viewportDimension,
        frameCellExtent: cellExtent(),
        allowShrink: true,
      ),
    );
    if (next != trailingFrames && isMounted()) {
      rebuild(() => _trailing = next);
    }
  }

  /// Drops the activity watch and the axis; the host disposes the
  /// controller itself.
  void dispose() {
    frameAxisOffset.removeListener(_followTheAxis);
    _watchedPosition?.isScrollingNotifier.removeListener(_settle);
    _watchedPosition = null;
  }
}

/// A job run ONCE after this frame, however many times it is asked for
/// before then — the follower's two frame-end jobs, the re-read after a
/// layout and the follow held back from a build, were one body written
/// twice.
class _OnceAfterThisFrame {
  _OnceAfterThisFrame(this._job);

  final VoidCallback _job;
  bool _asked = false;

  void ask() {
    if (_asked) {
      return;
    }
    _asked = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _asked = false;
      _job();
    });
  }
}
