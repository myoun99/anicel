import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../layout/device_grid_scroll_controller.dart'
    show singleScrollPositionOf;
import '../theme/app_theme.dart';
import '../listenable_rebind.dart';
import '../theme/text_on_ground.dart' show textOnColor;
import '../timeline/axis_turn.dart'
    show extentAcross, extentAlong, partAlong, stripAlong;
import 'app_scrollbar_lane.dart';
import 'live_sheet.dart';
import 'owning_axis_grip.dart';
import 'tick_layer.dart';

/// The lane vocabulary lives next door so calculation-only files can name
/// a width without importing a widget; everyone who has the scrollbar has
/// the vocabulary too.
export 'app_scrollbar_lane.dart';

/// The lane the bars under it are given where they are not given one —
/// the bar laid over an overflowing scrollable, the content column's, the
/// canvas panel's panbars — [AppScrollbarLane.thin] outside any scope.
///
/// The PANEL says it, once, for everything laid in it: F-440 (유저
/// 2026-10-23) 「뒷 배경에 깔리는 패널만 두꺼운 스크롤바 사용. 나중에
/// 콘티용지패널을 뒤에 깔수있게 할거기 때문에 입구를 그런식으로 설계」 — a
/// panel that finds itself on the workspace's floor (`CanvasFloorInsets`)
/// says thick, and the same panel docked passes on the lane its seat gives.
/// ↩️The preferences window said thick here from F-409 (10-20) to F-440.
class AppScrollbarLaneScope extends InheritedWidget {
  const AppScrollbarLaneScope({
    super.key,
    required this.lane,
    this.press = AppScrollbarLanePress.jumpToPointer,
    required super.child,
  });

  final double lane;

  /// What a press beside the thumb does on the bar laid over an overflowing
  /// scrollable — the one kind here with something under its lane.
  final AppScrollbarLanePress press;

  static double of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<AppScrollbarLaneScope>()
          ?.lane ??
      AppScrollbarLane.thin;

  static AppScrollbarLanePress pressOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<AppScrollbarLaneScope>()
          ?.press ??
      AppScrollbarLanePress.jumpToPointer;

  @override
  bool updateShouldNotify(AppScrollbarLaneScope oldWidget) =>
      lane != oldWidget.lane || press != oldWidget.press;
}

/// How a press on the lane (outside the thumb) behaves.
enum AppScrollbarLanePress {
  /// Press/tap centers the thumb at the pointer, then drags relatively
  /// (timeline rails, panel scrollables).
  jumpToPointer,

  /// The whole lane is a relative drag surface: the thumb moves 1:1 with
  /// the pointer no matter where the press lands (canvas panbars).
  relativeDrag,

  /// The thumb alone takes a press: the lane is laid over controls, and what
  /// lands beside the thumb is theirs (a command bar's pills — F-748's law, a
  /// pill's whole height is its buttons').
  thumbAlone,
}

/// What a lane shows while its content fits — nothing to scroll.
///
/// 🗣️F-692 (유저 2026-12-10): 「패널 지금 스크롤바 항상 보이게 했는데,
/// 역시 필요해지면 보이도록. 세로스크롤바같은거. 공간은 지금처럼 항상
/// 차지」, and F-692-Q1 (12-12): 「넘칠 때만 — 앱 전체 한 법」 — [empty].
/// 🗣️F-697 (유저 2026-12-12): 「타임라인/콘티패널의 스크롤바만 예외로
/// 안차도 항상 보이도록」 — their three bars (layer axis, rail, frame axis)
/// say [filled].
enum AppScrollbarFitted {
  /// No thumb; the lane keeps its room.
  empty,

  /// A thumb as long as the lane. ↩️Every bar's, 07-16 (#515) to F-692.
  filled,
}

/// Pure scrollbar geometry shared by every scrollbar in the app.
///
/// When there is nothing to scroll ([canScroll] false) the thumb is what
/// [fitted] says: none ([thumbExtent] 0) or the whole lane — and the lane
/// it runs in stays where it is either way. ↩️H35's 「항상 보이도록」
/// (09-11) showed a bar wherever a panel's content stood.
class AppScrollbarGeometry {
  AppScrollbarGeometry({
    required double trackExtent,
    required double viewportExtent,
    required double contentExtent,
    required double offset,
    required this.minThumbExtent,
    this.fitted = AppScrollbarFitted.empty,
  }) : trackExtent = finiteNonNegativeExtent(trackExtent),
       viewportExtent = finiteNonNegativeExtent(viewportExtent),
       contentExtent = finiteNonNegativeExtent(contentExtent) {
    maxScroll = scrollRangeFor(
      contentExtent: this.contentExtent,
      viewportExtent: this.viewportExtent,
    );
    canScroll = maxScroll > 0 && this.trackExtent > 0;
    if (!canScroll) {
      thumbExtent = switch (fitted) {
        AppScrollbarFitted.empty => 0,
        AppScrollbarFitted.filled => this.trackExtent,
      };
      thumbTravel = 0;
      thumbStart = 0;
      this.offset = 0;
      return;
    }
    final proportionalExtent =
        this.viewportExtent / this.contentExtent * this.trackExtent;
    final safeMinimum = minThumbExtent.clamp(0.0, this.trackExtent).toDouble();
    thumbExtent = proportionalExtent
        .clamp(safeMinimum, this.trackExtent)
        .toDouble();
    thumbTravel = (this.trackExtent - thumbExtent)
        .clamp(0.0, double.infinity)
        .toDouble();
    this.offset = offset.clamp(0.0, maxScroll).toDouble();
    thumbStart = thumbTravel == 0 ? 0 : this.offset / maxScroll * thumbTravel;
  }

  final double trackExtent;
  final double viewportExtent;
  final double contentExtent;
  final double minThumbExtent;
  final AppScrollbarFitted fitted;
  late final double offset;
  late final double maxScroll;
  late final bool canScroll;
  late final double thumbExtent;
  late final double thumbTravel;
  late final double thumbStart;

  double offsetForThumbStart(double thumbStart) {
    if (!canScroll || thumbTravel <= 0) {
      return 0;
    }
    final clamped = thumbStart.clamp(0.0, thumbTravel).toDouble();
    return clamped / thumbTravel * maxScroll;
  }

  bool containsThumb(double axisPosition) =>
      axisPosition >= thumbStart && axisPosition <= thumbStart + thumbExtent;
}

/// The app-wide scrollbar visual: no track, a grey thumb whose ONLY state
/// signal is colour — grey at rest, white under the pointer, accent while
/// pressed. The thickness never changes (유저 지시: 어떤 레일이든 눌렀다고
/// 크기가 바뀌지 않는다), so a press cannot nudge the layout of whatever sits
/// beside the lane. Parents supply the lane ([AppScrollbarLane]), and the
/// thumb fills it across — F-409: 「조작 가능한 만큼 위젯의 모양새가
/// 위치하도록」. ↩️It was 4px wherever the lane was, so most of what took the
/// pointer was air.
///
/// The pressed colour lights on pointer-DOWN, a tap's as a drag's — a
/// full-lane thumb's too ([fitted]): a control the user pressed that stayed
/// grey read as a dead widget. With nothing to scroll and an empty lane
/// there is no thumb to light ([AppScrollbarGeometry], F-692).
///
/// Fully controlled: position comes from [offset] against
/// [viewportExtent]/[contentExtent]; interactions emit absolute offsets
/// through [onOffsetChanged]. [onChangeEnd] fires once per drag on both
/// end and cancel (the canvas panbar sync contract).
class AppScrollbar extends StatefulWidget {
  const AppScrollbar({
    super.key,
    required this.axis,
    required this.offset,
    required this.viewportExtent,
    required this.contentExtent,
    required this.onOffsetChanged,
    this.onChangeEnd,
    this.lanePress = AppScrollbarLanePress.jumpToPointer,
    this.minThumbExtent = AppScrollbarThumb.minimum,
    this.thumbKey,
    this.laneKey,
    this.enabled = true,
    this.fitted = AppScrollbarFitted.empty,
  });

  final Axis axis;
  final double offset;
  final double viewportExtent;
  final double contentExtent;
  final ValueChanged<double> onOffsetChanged;
  final VoidCallback? onChangeEnd;
  final AppScrollbarLanePress lanePress;
  final double minThumbExtent;

  final Key? thumbKey;
  final Key? laneKey;

  /// False takes no press, no drag and no hover colour: the thumb stays at
  /// rest where the view is, because the extents are still the truth.
  final bool enabled;

  /// What the lane shows while nothing scrolls ([AppScrollbarFitted]).
  final AppScrollbarFitted fitted;

  @override
  State<AppScrollbar> createState() => _AppScrollbarState();
}

class _AppScrollbarState extends State<AppScrollbar>
    with SingleTickerProviderStateMixin {
  static const Duration _stateAnimation = Duration(milliseconds: 100);

  // 🚨A POINTER ON THE BAR BUILDS NOTHING (card a-hover-in-a-capsule-or-a-
  // dock-takes-the-regions-image-again, 2026-11-24): hover and press are
  // said to the thumb's look, which lays its colour on the bar's sheet.
  // ↩️They were state, set under the LayoutBuilder: the thumb was built,
  // laid out and painted again for a pointer coming onto the bar, and the
  // dock holding a panel's bar took its image again (dock:bottom's bar).
  bool _hovered = false;

  /// Whether a pointer is down on the lane. Tracked by a [Listener] rather
  /// than the drag recognisers because a plain TAP must light it too, and
  /// because the drag callbacks bail out early when there is nothing to
  /// scroll — that pair of gaps is why the timeline rails never turned
  /// accent no matter how hard they were clicked.
  bool _pressed = false;
  double? _dragThumbStart;
  double? _dragPointerStart;

  late final ThumbLook _look = ThumbLook(_colorNow);
  late final AnimationController _toward = AnimationController(
    vsync: this,
    duration: _stateAnimation,
  )..addListener(_step);
  late Color _from = _look.shown;

  // Colour is the whole state machine (see the class doc). The ink the
  // chrome takes (white on the dark palette, black on the light, I-143)
  // rather than a palette grey because a thumb has to win against the lane
  // behind it to read as "the pointer is here".
  Color get _colorNow => !widget.enabled
      ? AppColors.hairlineStrong
      : _pressed
      ? AppColors.accent
      : _hovered
      ? textOnColor(AppColors.surface)
      : AppColors.hairlineStrong;

  /// Turns the thumb toward the colour its state says, from the one it
  /// shows — as an [AnimatedContainer] turned its decoration.
  void _retarget() {
    final target = _colorNow;
    if (target == _look.target) {
      return;
    }
    _from = _look.shown;
    _look.target = target;
    _toward.forward(from: 0);
  }

  void _step() => _look.shown = Color.lerp(
    _from,
    _look.target,
    Curves.easeOut.transform(_toward.value),
  )!;

  @override
  void didUpdateWidget(AppScrollbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _retarget();
  }

  @override
  void dispose() {
    _toward.dispose();
    _look.dispose();
    super.dispose();
  }

  AppScrollbarGeometry _geometry(double trackExtent) => AppScrollbarGeometry(
    trackExtent: trackExtent,
    viewportExtent: widget.viewportExtent,
    contentExtent: widget.contentExtent,
    offset: widget.offset,
    minThumbExtent: widget.minThumbExtent,
    fitted: widget.fitted,
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final trackExtent = extentAlong(widget.axis, constraints.biggest);
        final geometry = _geometry(trackExtent);
        // 🚨F-202 (유저 2026-09-27): 「안에서 동작하는 스크롤이나 드래그는 절대
        // 밖으로 안새게」. A thumb's drag is the bar's VERB, so the bar wears
        // the grip every drag verb on a control wears — the claim, and a
        // drag that takes the arena on its FIRST movement. ↩️It waited for
        // the slop, and a pull whose first step went across the bar's axis
        // (a horizontal panbar inside the vertical strip of panels) gave
        // the strip the drag instead: the strip scrolled, the thumb did not.
        final takes = widget.lanePress == AppScrollbarLanePress.thumbAlone
            ? HitTestBehavior.deferToChild
            : HitTestBehavior.opaque;
        final lane = OwningAxisGrip(
          axis: widget.axis,
          behavior: takes,
          configure: (recognizer) {
            recognizer.onStart = (details) =>
                _dragStart(_axisPosition(details.localPosition), geometry);
            recognizer.onUpdate = (details) =>
                _dragUpdate(_axisPosition(details.localPosition), geometry);
            recognizer.onEnd = (_) => _dragEnd();
            recognizer.onCancel = _dragEnd;
          },
          child: MouseRegion(
            hitTestBehavior: takes,
            onEnter: (_) => _setHovered(true),
            onExit: (_) => _setHovered(false),
            child: LiveSheet(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fill(child: SizedBox.expand(key: widget.laneKey)),
                  if (geometry.thumbExtent > 0)
                    stripAlong(
                      widget.axis,
                      along: geometry.thumbStart,
                      alongExtent: geometry.thumbExtent,
                      child: AppScrollbarThumbFace(
                        key: widget.thumbKey,
                        look: _look,
                        rest: AppColors.hairlineStrong,
                        shape: AppShapes.control(
                          extentAcross(widget.axis, constraints.biggest),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
        return Listener(
          // Outside the recognisers on purpose: a tap on the thumb has to
          // light the accent too, and it never reaches the drag callbacks.
          onPointerDown: (_) => _setPressed(true),
          onPointerUp: (_) => _setPressed(false),
          onPointerCancel: (_) => _setPressed(false),
          child: widget.lanePress == AppScrollbarLanePress.jumpToPointer
              ? GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (details) => _lanePressed(
                    _axisPosition(details.localPosition),
                    geometry,
                  ),
                  child: lane,
                )
              : lane,
        );
      },
    );
  }

  void _setPressed(bool value) {
    // A press is let go of wherever its down was, the bar gone or not.
    if (!mounted) {
      return;
    }
    _pressed = value;
    _retarget();
  }

  void _setHovered(bool value) {
    _hovered = value;
    _retarget();
  }

  double _axisPosition(Offset localPosition) =>
      partAlong(widget.axis, localPosition);

  void _lanePressed(double position, AppScrollbarGeometry geometry) {
    if (!widget.enabled ||
        !geometry.canScroll ||
        geometry.containsThumb(position)) {
      return;
    }
    widget.onOffsetChanged(
      geometry.offsetForThumbStart(position - geometry.thumbExtent / 2),
    );
  }

  void _dragStart(double position, AppScrollbarGeometry geometry) {
    // A drag that does not start leaves `_dragThumbStart` null, which is
    // what stops `_dragUpdate` too.
    if (!widget.enabled || !geometry.canScroll) {
      return;
    }
    var thumbStart = geometry.thumbStart;
    if (widget.lanePress == AppScrollbarLanePress.jumpToPointer &&
        !geometry.containsThumb(position)) {
      thumbStart = (position - geometry.thumbExtent / 2)
          .clamp(0.0, geometry.thumbTravel)
          .toDouble();
      widget.onOffsetChanged(geometry.offsetForThumbStart(thumbStart));
    }
    _dragThumbStart = thumbStart;
    _dragPointerStart = position;
  }

  void _dragUpdate(double position, AppScrollbarGeometry geometry) {
    final dragThumbStart = _dragThumbStart;
    final dragPointerStart = _dragPointerStart;
    if (dragThumbStart == null || dragPointerStart == null) {
      return;
    }
    if (!geometry.canScroll) {
      return;
    }
    final nextThumbStart = (dragThumbStart + (position - dragPointerStart))
        .clamp(0.0, geometry.thumbTravel)
        .toDouble();
    widget.onOffsetChanged(geometry.offsetForThumbStart(nextThumbStart));
  }

  void _dragEnd() {
    final wasDragging = _dragThumbStart != null;
    _dragThumbStart = null;
    _dragPointerStart = null;
    // The pressed colour is the Listener's to clear — a drag that ends
    // with the pointer still down (a cancel from an arena loss) must stay
    // lit until the finger actually lifts.
    if (wasDragging) {
      widget.onChangeEnd?.call();
    }
  }
}

/// [AppScrollbar] driven by a [ScrollController].
///
/// Extents come from the attached position; before attachment (or while
/// dimensions are unknown) the fallback extents keep the thumb meaningful —
/// the timeline rails pass their layout-derived sizes there.
class AppControllerScrollbar extends StatefulWidget {
  const AppControllerScrollbar({
    super.key,
    required this.controller,
    required this.axis,
    this.lanePress = AppScrollbarLanePress.jumpToPointer,
    this.minThumbExtent = AppScrollbarThumb.minimum,
    this.fallbackViewportExtent,
    this.fallbackContentExtent,
    this.thumbKey,
    this.laneKey,
    this.fitted = AppScrollbarFitted.empty,
  });

  final ScrollController controller;
  final Axis axis;
  final AppScrollbarLanePress lanePress;
  final double minThumbExtent;

  final double? fallbackViewportExtent;
  final double? fallbackContentExtent;
  final Key? thumbKey;
  final Key? laneKey;

  /// [AppScrollbar.fitted].
  final AppScrollbarFitted fitted;

  @override
  State<AppControllerScrollbar> createState() => _AppControllerScrollbarState();
}

class _AppControllerScrollbarState extends State<AppControllerScrollbar> {
  /// The metrics the last build DREW, so the post-frame check can tell a
  /// stale thumb from a settled one.
  ///
  /// 🚨T7 — a [ScrollController] notifies when the OFFSET moves and at no
  /// other time. Content growing or shrinking under a stationary offset —
  /// adding layers, expanding a lane group, switching to a cut with a
  /// different number of rows — changes what the thumb should be and rings
  /// no bell at all. The bar then keeps the size it had, which is exactly
  /// the report: 「컷1에서 레이어 많이 만들고, 컷2 가면 스크롤바가 작은 채로」.
  ///
  /// A host rebuild used to be the accidental cure, and where one did not
  /// arrive the bar simply lied. It is worse than a missed notify: the
  /// scrollable LAYS OUT after this widget builds, so even in the frame
  /// where everything changes, the numbers read here are the previous
  /// frame's. Something has to look again once the frame is done.
  ///
  /// ★So the existing one-shot attach retry is generalised rather than
  /// joined by a second mechanism: the same "look again after the frame"
  /// answers both, and one of them was already the trusted idiom here.
  ({double viewport, double content, double offset})? _drawn;

  /// The controller's position, or null when it is attached to anything
  /// other than exactly one view.
  ///
  /// 🚨`ScrollController.position` ASSERTS on both zero and TWO — and
  /// `hasClients` only rules out zero. Two scroll views sharing one
  /// controller (synchronised panes) would have thrown, which stopped
  /// mattering the moment this bar became something the app hands out
  /// automatically rather than something a caller chose.
  ScrollPosition? get _position => singleScrollPositionOf(widget.controller);

  bool get _hasDimensions => _position?.hasContentDimensions ?? false;

  /// The metrics as they stand RIGHT NOW, falling back while unattached.
  ({double viewport, double content, double offset}) get _metrics {
    final position = _position;
    if (!_hasDimensions || position == null) {
      return (
        viewport: widget.fallbackViewportExtent ?? 0.0,
        content: widget.fallbackContentExtent ?? 0.0,
        offset: 0.0,
      );
    }
    return (
      viewport: position.viewportDimension,
      content: position.viewportDimension + position.maxScrollExtent,
      offset: _fromTheLanesStart(position, position.pixels),
    );
  }

  /// How far [offset] of [position]'s stands from the end its lane starts at
  /// — and back: a reversed scroller counts from the far end, and its thumb
  /// stands where what it shows does. ↩️The command bar's zoom, the app's one
  /// reversed scroller, showed its end with the thumb at the lane's start.
  static double _fromTheLanesStart(ScrollPosition position, double offset) =>
      axisDirectionIsReversed(position.axisDirection)
      ? position.maxScrollExtent - offset
      : offset;

  /// Looks once more after the frame has laid out, and rebuilds only if what
  /// was drawn is no longer true. Costs one callback and three comparisons
  /// per build; a settled bar stops there.
  void _scheduleSettledCheck() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _metrics == _drawn) {
        return;
      }
      setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    // A ScrollController does not notify on attach, so the first build can
    // race the scrollable's layout — and (T7) it never notifies for a content
    // extent that changed under a still offset either. One post-frame look
    // covers both, which is why the one-shot attach retry that used to sit
    // here is GONE rather than kept beside it: it was this check with a
    // narrower question ([[duplication-program]] — the last step is deleting
    // the predecessor).
    _scheduleSettledCheck();
    // 🚨A SCROLL REDRAWS THE BAR AND NOTHING BESIDE IT
    // (playback-page-turn-repaints-the-whole-timeline, 10-11). The bar is
    // built again at every pixel of scroll, and a widget built again is laid
    // out by the nearest [LayoutBuilder] above it — Flutter runs a
    // LayoutBuilder's subtree's rebuilds in its own layout. So the bar
    // brings its own: given the lane it fills as TIGHT constraints, it is a
    // relayout boundary, and the layer above it keeps the repaint there.
    // ↩️The rebuild was laid out by the panel's LayoutBuilder around the
    // bar, whose relayout climbed to the panel, and that panel's layer was
    // painted again whole: 🔬393 of the timeline's render objects for a
    // one-pixel scroll of its frame axis — at every page turn of a run.
    // (The bar's [Stack] expands to its lane already, so tightening it
    // changes no size.)
    // ↩️It brought the paint and the layout halves of a [TickLayer] by hand
    // and not the third: a scroll's relayout climbed to the semantics
    // boundary above it, and a page turn of a run re-walked 351 render
    // objects of the workspace for a moved thumb (2026-10-11). It is a tick
    // of the scroll, so it is one.
    //
    // 🗣️F-668 (유저 2026-12-08): 「변형도구 세로 스크롤바, 패널 세로길이같은거
    // 바뀌면 전혀 갱신안됨 … 스크롤바 자체 전체적으로 검사」 — a view made
    // taller or shorter rings no bell either, and nothing rebuilds a bar
    // whose host did not change: the tool settings' stayed as long as the
    // panel had been. Its LANE is as long as its view, so a lane laid out
    // at another length is the bell — and the bar looks again, by the same
    // check, wherever it stands. ↩️F-659 had the conte panel's bar told
    // its rows' height, so a host rebuild carried the change; a host that
    // tells it nothing (`ContentScrollbar`) had no such cure.
    return SizedBox.expand(
      child: NotificationListener<SizeChangedLayoutNotification>(
        onNotification: (_) {
          _scheduleSettledCheck();
          return true;
        },
        child: SizeChangedLayoutNotifier(child: TickLayer(child: _bar())),
      ),
    );
  }

  Widget _bar() => AnimatedBuilder(
    animation: widget.controller,
    builder: (context, _) {
      final metrics = _metrics;
      final viewportExtent = metrics.viewport;
      final contentExtent = metrics.content;
      final offset = metrics.offset;
      // Recorded from INSIDE the AnimatedBuilder: an offset notification
      // rebuilds only this closure, and the check must compare against
      // what was actually painted rather than the outer build's snapshot.
      _drawn = metrics;
      return AppScrollbar(
        axis: widget.axis,
        offset: offset,
        viewportExtent: viewportExtent,
        contentExtent: contentExtent,
        lanePress: widget.lanePress,
        minThumbExtent: widget.minThumbExtent,
        thumbKey: widget.thumbKey,
        laneKey: widget.laneKey,
        fitted: widget.fitted,
        onOffsetChanged: _jumpTo,
      );
    },
  );

  void _jumpTo(double offset) {
    final position = _position;
    if (position == null || !_hasDimensions) {
      return;
    }
    widget.controller.jumpTo(
      _fromTheLanesStart(
        position,
        offset.clamp(0.0, position.maxScrollExtent).toDouble(),
      ),
    );
  }
}

/// What a scrollbar's thumb shows: the colour its state says ([target]) and
/// the one it shows on the way there ([shown]).
class ThumbLook extends ChangeNotifier {
  ThumbLook(Color color) : _target = color, _shown = color;

  Color _target;
  Color get target => _target;
  set target(Color value) {
    if (value == _target) {
      return;
    }
    _target = value;
    notifyListeners();
  }

  Color _shown;
  Color get shown => _shown;
  set shown(Color value) {
    if (value == _shown) {
      return;
    }
    _shown = value;
    notifyListeners();
  }
}

/// A scrollbar's thumb ([AppScrollbar]): at rest in its own picture, and
/// lit — hovered, pressed, on the way to either — on the sheet over it.
class AppScrollbarThumbFace extends LeafRenderObjectWidget {
  const AppScrollbarThumbFace({
    super.key,
    required this.look,
    required this.rest,
    required this.shape,
  });

  final ThumbLook look;

  /// The thumb at rest: what its own picture holds, whatever it shows.
  final Color rest;
  final ShapeBorder shape;

  @override
  RenderAppScrollbarThumb createRenderObject(BuildContext context) =>
      RenderAppScrollbarThumb(look: look, rest: rest, shape: shape)
        ..wearSheet(LiveSheet.overOf(context));

  @override
  void updateRenderObject(
    BuildContext context,
    RenderAppScrollbarThumb renderObject,
  ) {
    renderObject
      ..look = look
      ..rest = rest
      ..shape = shape
      ..wearSheet(LiveSheet.overOf(context));
  }
}

/// The box of [AppScrollbarThumbFace].
class RenderAppScrollbarThumb extends RenderBox {
  RenderAppScrollbarThumb({
    required ThumbLook look,
    required Color rest,
    required ShapeBorder shape,
  }) : _look = look,
       _rest = rest,
       _shape = shape;

  Color _rest;
  Color get rest => _rest;
  set rest(Color value) {
    if (value == _rest) {
      return;
    }
    _rest = value;
    markNeedsPaint();
    _laid.changed();
  }

  ThumbLook _look;
  ThumbLook get look => _look;
  set look(ThumbLook value) {
    if (identical(value, _look)) {
      return;
    }
    if (attached) {
      rebindListener(_look, value, _show);
    }
    _look = value;
    _show();
  }

  ShapeBorder _shape;
  ShapeBorder get shape => _shape;
  set shape(ShapeBorder value) {
    if (value == _shape) {
      return;
    }
    _shape = value;
    markNeedsPaint();
    _laid.changed();
  }

  /// The colour the thumb's state says, which it is turning toward.
  Color get color => _look.target;

  /// The colour the thumb shows now.
  Color get shown => _look.shown;

  void _show() {
    if (_laid.onSheet) {
      _laid.changed();
    } else {
      markNeedsPaint();
    }
  }

  // The rest is in the picture; what lights it lies over it, in its shape.
  // All three colours are opaque, so the lit one laid over the rest shows
  // what one lit thumb showed.
  late final LaidLook<(Color, ShapeBorder)> _laid =
      LaidLook<(Color, ShapeBorder)>(
        this,
        () => shown == rest ? null : (shown, _shape),
        (canvas, lit) => _paint(canvas, Offset.zero & size, lit.$2, lit.$1),
      );

  void wearSheet(LiveLooks? looks) => _laid.wear(looks);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _look.addListener(_show);
    _laid.attached();
  }

  @override
  void detach() {
    _laid.detached();
    _look.removeListener(_show);
    super.detach();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      constraints.biggest;

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    final thumb = offset & size;
    _paint(context.canvas, thumb, _shape, rest);
    if (!_laid.onSheet && shown != rest) {
      _paint(context.canvas, thumb, _shape, shown);
    }
  }

  // A colour and a shape: nothing to load, nothing to paint again for.
  static void _noImages() {}

  static void _paint(
    Canvas canvas,
    Rect thumb,
    ShapeBorder shape,
    Color color,
  ) {
    final painter = ShapeDecoration(
      color: color,
      shape: shape,
    ).createBoxPainter(_noImages);
    painter.paint(canvas, thumb.topLeft, ImageConfiguration(size: thumb.size));
    painter.dispose();
  }
}
