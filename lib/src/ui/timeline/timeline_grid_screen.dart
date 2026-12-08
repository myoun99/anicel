import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data' show Float64List;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/widgets.dart';
import 'package:gpu_engine/gpu_engine.dart';

import '../../native/app_gpu_engine.dart';
import '../../native/engine_faces.dart';
import '../../native/screen_texture.dart';
import '../engine_screen_texture.dart';
import '../layout/device_grid.dart';
import '../quiet_turns.dart' show QuietSpan, QuietTurns;
import '../widgets/still_raster.dart';
import 'axis_turn.dart'
    show
        endAcross,
        endAlong,
        offsetAlong,
        partAlong,
        rectAlong,
        startAcross,
        startAlong;
import 'timeline_grid_tile_picture.dart';
import 'timeline_grid_tile_store.dart' show TimelineGridTileStore;
import '../listenable_rebind.dart';

/// How far past what the view shows a screen holds, in device pixels, along
/// an axis on which the box goes on past it (공통 2026-11-09, for 관제's F).
/// A scroll moves the screen's layer and lays nothing while what the view
/// shows stays on the screen; a side that is a whole step already — a panel
/// 1024 across — would leave it no room at all, and every pixel of a scroll
/// would lay it again.
const int _screenRoom = 128;

/// What a row lays where a playing run's next page turn stands its grid
/// ([TimelineGridScreenLaying.laysAhead]): its [tiles], in the row's own
/// pixels as it stands now, and the move [along] its frame [axis] the turn
/// makes.
typedef TimelineGridScreenAhead = ({
  Axis axis,
  double along,
  List<TimelineGridScreenTile> tiles,
});

/// A tile a row lays on its grid's screen: the part [from] of its
/// [picture], in the picture's pixels, onto the part [onto] of the row, in
/// the row's own.
typedef TimelineGridScreenTile = ({
  TimelineGridTilePicture picture,
  Rect from,
  Rect onto,
});

/// Where a row's frames stand along its [axis]
/// ([TimelineGridScreenLaying.framesStand]): the boundary before frame f
/// at [zero] + f × [extent] before the frame law rounds it
/// (`timelineFrameEdge`) — in the row's own pixels as the row says it, in
/// the box's once on the screen ([_RenderGridScreenSlot._frames]).
typedef TimelineGridScreenFrames = ({Axis axis, double zero, double extent});

/// The frame up, laid at other frames than the rows stand at now, as it is
/// shown stretched to them ([_GridScreen._stretchOf]): a point [from] + x
/// along [axis] on the box shows at [to] + x × [ratio].
typedef _Stretch = ({Axis axis, double from, double to, double ratio});

/// Where [at] on the box, along its axis, shows under [stretch].
double _stretchedAlong(_Stretch stretch, double at) =>
    stretch.to + (at - stretch.from) * stretch.ratio;

/// [rect] on the box as [stretch] shows it — itself where there is none.
Rect _stretched(_Stretch? stretch, Rect rect) {
  if (stretch == null) {
    return rect;
  }
  final axis = stretch.axis;
  return rectAlong(
    axis,
    along: (
      from: _stretchedAlong(stretch, startAlong(axis, rect)),
      to: _stretchedAlong(stretch, endAlong(axis, rect)),
    ),
    across: (from: startAcross(axis, rect), to: endAcross(axis, rect)),
  );
}

/// Whether [a] and [b] say the frames stand alike — within a hair, as a
/// transform to the box lands.
bool _framesAlike(TimelineGridScreenFrames a, TimelineGridScreenFrames b) =>
    a.axis == b.axis &&
    (a.zero - b.zero).abs() < 1e-6 &&
    (a.extent - b.extent).abs() < 1e-9;

/// Whether [a] and [b] stretch alike — both none, or within a hair.
bool _stretchesAlike(_Stretch? a, _Stretch? b) =>
    (a == null && b == null) ||
    (a != null &&
        b != null &&
        a.axis == b.axis &&
        (a.from - b.from).abs() < 1e-6 &&
        (a.to - b.to).abs() < 1e-6 &&
        (a.ratio - b.ratio).abs() < 1e-9);

/// THE FRAME GRID'S SCREEN ON THE ENGINE (grid-on-the-engine ④ D1, 관제
/// 2026-11-08 20:54): one grid's rows lay their tiles on one screen, which
/// one box under them (`_ScreenBox`) shows — laid and presented as the box's
/// layer is composited, so what a frame lays is what that frame shows.
/// ↩️Not a `Texture` widget rebuilt off the texture's id: a rebuild comes a
/// frame late, and the two textures it alternates between would each show a
/// frame old.
///
/// Holds the screen for [child] — the grid's rows — and shows it under
/// them, as big as they are: their slots ([TimelineGridScreenSlot]) lay on
/// it once the app's engine is open ([appGpuEngineOpen]) and the grids'
/// passes are compiled on it ([appGpuGridKernels]); till then, and wherever
/// a row has no slot, a row draws its cells itself. What lies under the
/// rows — the grid's sheet — lies under it.
class TimelineGridScreenHost extends StatefulWidget {
  const TimelineGridScreenHost({super.key, required this.child});

  final Widget child;

  /// What of the frame up a grid's screen in the scene — [layer] — showed
  /// as the scene was last built, in its box's pixels: null where all of it
  /// ([_RenderGridScreen._shownPart]).
  @visibleForTesting
  static Path? debugShownOnly(TextureLayer layer) =>
      (layer as _ScreenLayer)._shownOnly;

  /// 🚨A PLAYING RUN'S NEXT PAGE IS LAID AHEAD ON EVERY GRID'S SCREEN, in
  /// the quiet between held frames, once its rows can say what they lay
  /// there ([_GridScreen._ahead]) — asked after each frame a run's look
  /// changed, as its tiles are baked ([TimelineGridTileStore
  /// .warmTheNextPage]).
  static void layTheNextPageAhead() {
    for (final screen in _GridScreen._open) {
      screen._askToLayAhead();
    }
  }

  @override
  State<TimelineGridScreenHost> createState() => _TimelineGridScreenHostState();
}

class _TimelineGridScreenHostState extends State<TimelineGridScreenHost> {
  final _GridScreen _screen = _GridScreen();

  /// The scrolls around the grid and where each stood when last heard, so
  /// a step that takes what the view shows past the frame up asks its rows
  /// again in that frame ([_GridScreen.scrolled]).
  final Map<ScrollPosition, double?> _scrolls = {};

  @override
  void initState() {
    super.initState();
    _screen.start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The nearest scroll's position, heard as it is replaced; those
    // around it, as they stand.
    Scrollable.maybeOf(context);
    final scrolls = <ScrollPosition>[];
    context.visitAncestorElements((element) {
      if (element case StatefulElement(state: final ScrollableState scroll)) {
        scrolls.add(scroll.position);
      }
      return true;
    });
    _stopHearing();
    for (final scroll in scrolls) {
      _scrolls[scroll] = scroll.hasPixels ? scroll.pixels : null;
      scroll.addListener(_heard);
    }
  }

  /// A scroll around the grid moved, or said it did: how far each moved what
  /// the view shows of the content it scrolls, told to the screen.
  void _heard() {
    for (final MapEntry(key: scroll, value: was) in _scrolls.entries) {
      final now = scroll.hasPixels ? scroll.pixels : null;
      if (now == was) {
        continue;
      }
      _scrolls[scroll] = now;
      if (was == null || now == null) {
        continue;
      }
      final direction = scroll.axisDirection;
      _screen.scrolled(
        axisDirectionToAxis(direction),
        axisDirectionIsReversed(direction) ? was - now : now - was,
      );
    }
  }

  void _stopHearing() {
    for (final scroll in _scrolls.keys) {
      scroll.removeListener(_heard);
    }
    _scrolls.clear();
  }

  @override
  void dispose() {
    _stopHearing();
    _screen.stop();
    super.dispose();
  }

  // The rows as they were laid out, and drawn, without it.
  @override
  Widget build(BuildContext context) => _GridScreenScope(
    screen: _screen,
    child: Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [const Positioned.fill(child: _ScreenBox()), widget.child],
    ),
  );
}

class _GridScreenScope extends InheritedWidget {
  const _GridScreenScope({required this.screen, required super.child});

  final _GridScreen screen;

  static _GridScreen? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_GridScreenScope>()?.screen;

  @override
  bool updateShouldNotify(_GridScreenScope oldWidget) =>
      !identical(oldWidget.screen, screen);
}

/// One grid's screen: the box that shows it, the rows that lay on it, and
/// the texture it is shown through once the app's engine is open and a row
/// is there to lay on it (관제 2026-11-09 08:07 E③) — as big as what of the
/// box the view shows, with room to scroll ([_screenRoom]), its sides rounded
/// up ([EngineScreenTexture]), in device pixels.
final class _GridScreen {
  _RenderGridScreen? _box;
  final Set<_RenderGridScreenSlot> _slots = {};

  /// The rows this screen, open, told to draw their cells themselves: the
  /// texture held had not what the view showed of them on it ([_answers]).
  /// Asked again as a scene is built, once it has
  /// ([_RenderGridScreen._askRowsAgain]).
  final Set<_RenderGridScreenSlot> _unheld = {};

  /// What it is shown through, as big as what of the box the view showed in
  /// the frame last composited, and its room.
  late final EngineScreenTexture _shownThrough = EngineScreenTexture(
    asks: () => _box != null && _slots.isNotEmpty,
    opened: (_) {
      // Asked for by the first screen there is to lay on, whoever else
      // asks; compiled behind what the launch compiles for a hand
      // ([appGpuGridKernels]). The rows lay once they have come.
      if (appGpuGridKernels.compiled == null) {
        unawaited(appGpuGridKernels.warm().then((_) => _laysChanged()));
      }
      // And the faces its tiles' words are set in, read while those
      // compile: a word waits for them once a process, and a tile asked
      // for before they are read is drawn off the paint
      // (`TimelineGridTileStore._glyphNow`).
      unawaited(EngineFaces.bundled());
      _textureCame();
    },
    // No row lays here till the next engine's is open: each paints again,
    // lets go of the tiles it laid, and draws its cells itself.
    letGo: _laysChanged,
    // The rows' tiles, laid as the GPU finished them, are shown by the
    // next scene — and laid again there where they changed meanwhile.
    putUp: ({required behind}) {
      if (behind) {
        _laid = null;
      }
      _box?.markNeedsPaint();
      _rowsSeeTheFrameUp();
      // And one the new frame up lacks, laid elsewhere than the one before.
      _askRowsTheFrameUpLacks();
    },
  );

  ScreenTexture? get _texture => _shownThrough.texture;

  /// 🚨A PLAYING RUN'S NEXT PAGE IS LAID AHEAD, AND IS THE FRAME UP THE
  /// MOMENT THE TURN STANDS THE VIEW ON IT (card a-page-turn-while-playing-
  /// takes-a-long-frame-on-the-surface, 관제 12-01): the turn came in a frame
  /// with no frame up laid where it stood the view, so every row drew its
  /// cells itself. 🔬Main PC, S5_BA cut 352, 150%: 36 spans a turn on no frame
  /// up, cold 0 — their tiles were baked ([TimelineGridTileStore
  /// .warmTheNextPage]) — and 313 pictures sent up in a play of 300 frames,
  /// every one a span drawn itself; on the Surface Pro 11 the frames that
  /// first drew them took 21–53 ms in the render pass.
  ///
  /// ONE LAW WITH THE FRAME UP, not one beside it: a row asks as it always
  /// does whether the frame up holds what it lays ([_RenderGridScreenSlot
  /// ._isUp]) — the frame laid ahead is put up by the scroll that stands
  /// the view where it was laid for ([scrolled]), and holds what it laid by
  /// the lay it was drawn as. A turn no frame was laid ahead for — a page
  /// turned by hand, one that came before the GPU finished — is what it
  /// was: the rows draw what no frame up holds.
  _LaidAhead? _ahead;

  /// What the frame laid ahead held, row by row, once it is up — read by a
  /// row as it paints ([_RenderGridScreenSlot._sinceLaid]) — and the lay it
  /// was drawn as.
  final Map<_RenderGridScreenSlot, _RowAhead> _aheadUp = {};
  int _aheadUpLay = 0;

  /// The screens open, each told to lay the next page ahead
  /// ([TimelineGridScreenHost.layTheNextPageAhead]).
  static final Set<_GridScreen> _open = {};

  /// Whether a quiet turn is asked for this screen's lay ahead already.
  bool _layAheadAsked = false;
  static final QuietSpan _aheadSpan = QuietSpan();

  /// Asks to lay the next page ahead in the quiet between held frames, as
  /// a warm span is rastered there ([QuietTurns]) — once at a time.
  void _askToLayAhead() {
    if (_layAheadAsked || _ahead != null || !shows) {
      return;
    }
    _layAheadAsked = true;
    unawaited(() async {
      final turn = await QuietTurns.instance.inThisQuiet(
        _aheadSpan,
        gone: () => !_open.contains(this),
      );
      _layAheadAsked = false;
      if (turn == null) {
        return;
      }
      final laid = _layAhead();
      await (laid ? turn.landed() : turn.gaveUp());
    }());
  }

  /// Lays ahead where the next page's turn will stand the view: answers
  /// whether a frame was drawn.
  bool _layAhead() {
    final box = _box;
    final texture = _texture;
    // Not while a frame laid is not up yet: the texture draws none ahead
    // of it ([ScreenTexture.drawAhead]), and the rows are not asked for
    // one. ↩️Not "at rest" besides — a frame up, no lay to come, no row
    // drawing what is not up (mutants, 12-01): a lay after it lets go of it
    // whatever it was laid in ([_RenderGridScreen._composited]), and a row
    // that draws itself for good kept a run from laying any ahead.
    // 🔬Nor between a turn and its rows' paint ([_aheadUp] — what they have
    // not found yet): they paint in the turn's frame, and the lay that
    // comes with them lets go of a frame laid before it — one drawn for
    // nothing at every turn, in the very frame the turn is to be light in
    // (main PC 12-01: 21 laid ahead over 10 turns, 10 let go of by a lay).
    if (box == null ||
        !box.attached ||
        texture == null ||
        !shows ||
        _ahead != null ||
        _aheadUp.isNotEmpty ||
        texture.drawnLastFor != texture.shownFor) {
      return false;
    }
    final ahead = box._layAhead(texture, appGpuGridKernels.kept.lay);
    if (ahead == null) {
      return false;
    }
    _ahead = ahead;
    return true;
  }

  /// The frame laid ahead, unseen, is let go of: what it held is not held.
  void _letGoOfAhead() {
    final ahead = _ahead;
    if (ahead == null) {
      return;
    }
    _ahead = null;
    ahead.texture.letGoOfAhead();
    for (final picture in ahead.held) {
      picture.letGo();
    }
  }

  /// [along] [axis] is the turn the frame ahead was laid for: it is up, and
  /// what it holds is what the rows find up as they paint. Any other move
  /// lets it go.
  void _turnToTheFrameAhead(Axis axis, double along) {
    final ahead = _ahead;
    if (ahead == null) {
      return;
    }
    final texture = _texture;
    if (axis != ahead.axis ||
        (along - ahead.along).abs() > 1e-6 ||
        texture == null ||
        !identical(texture, ahead.texture) ||
        texture.aheadFor == null) {
      _letGoOfAhead();
      return;
    }
    _ahead = null;
    texture.putUpAhead();
    for (final picture in ahead.held) {
      picture.letGo();
    }
    _aheadUp
      ..clear()
      ..addAll(ahead.rows);
    _aheadUpLay = ahead.lay;
    _laid = ahead.at;
  }

  /// Where the rows' tiles were last laid, in the box's own pixels — null
  /// where they are to be laid again. What is shown is the frame the GPU
  /// finished last, where it was laid ([ScreenTexture.shownFor]).
  Rect? _laid;

  /// How many times the rows' tiles have been laid ([_RenderGridScreen
  /// ._layAt]) — each lay drawn for its count ([_LaidFor]), so the frame up
  /// tells which lay it shows.
  int _laysMade = 0;

  /// What the frame up was laid for — where, and which lay — null where
  /// none is up ([ScreenTexture.shownFor]).
  _LaidFor? get _up => switch (_texture) {
    final texture? when texture.showsAFrame => switch (texture.shownFor) {
      final _LaidFor up => up,
      _ => null,
    },
    _ => null,
  };

  /// The lay the frame up shows — null where none is up.
  int? get _layUp => _up?.lay;

  /// Where the rows' frames stand on the box, as each row that says
  /// ([TimelineGridScreenLaying.framesStand]) last painted — null where
  /// none says, or two say otherwise: a stretch is the whole screen's.
  TimelineGridScreenFrames? get _framesNow {
    TimelineGridScreenFrames? now;
    for (final slot in _slots) {
      final frames = slot._frames;
      if (frames == null) {
        continue;
      }
      if (now != null && !_framesAlike(now, frames)) {
        return null;
      }
      now ??= frames;
    }
    return now;
  }

  /// 🗣️F-658 (유저 2026-12-08: 「콘티패널 줌 조작할때 낮은줌에서 특히
  /// 느리고 … 줌도 더 확실하게 극한으로 성능 좋게」 · 「줌하는동안 그래픽장치
  /// 리셋됬다는 메시지」), and zoom-step-lays-out-five-times-the-07-25-count-
  /// Q1 (유저 2026-10-30: 「줌이 멈출 때까지 늘린 옛 타일만 보여 준다」) carried
  /// to the screen (관제 12-08 17:4x): THE FRAME UP, LAID AT OTHER FRAMES
  /// THAN [now], IS SHOWN STRETCHED TO THEM along their axis about frame
  /// 0 — and while a zoom is under way the screen lays nothing
  /// ([_RenderGridScreen._composited]): 줌 중엔 10-30, and once it stops a
  /// lay is up within its bound as H121-Q3 has it
  /// ([_RenderGridScreen.upWithin]). Null where the frames stand as the
  /// frame up was laid at, where either is not said, or where a zoom moved
  /// them past twice either way — the band a tile stands stretched in
  /// ([TimelineGridTileStore.standsStretched]): past it the rows lay
  /// again, then.
  /// ↩️Every step laid every row's tiles anew, the stretched ones its tile
  /// store stood in with alike, and the frame waited for the GPU up to its
  /// bound: 🔬Surface Pro 11, the user's OP, profile (12-08): a step whose
  /// lay was not up within it — nearly every one in, the GPU shared with
  /// Flutter's raster — had its rows draw themselves on the CPU, 28–35 ms,
  /// a frame of 45–65 ms on the UI thread; and the frame the zoom settled in
  /// missed again.
  /// 📐About frame 0, where no rounding stands: a cell a pixel or more wide
  /// puts every boundary on the whole pixel nearest it (F-220), so a
  /// boundary stretched lands within (r + 1) / 2 of where the law lays it at
  /// a ratio r — 1.12 px at the worst of one step of the zoom's table, none
  /// under a pixel's cell. A tile stood in for edge to edge, as the store
  /// did alone, adds its start's rounding: 2.14 px (계산 전수, 12-08).
  _Stretch? _stretchOf(_LaidFor up, {TimelineGridScreenFrames? now}) {
    final laid = up.frames;
    final frames = now ?? _framesNow;
    if (laid == null ||
        frames == null ||
        laid.axis != frames.axis ||
        _framesAlike(laid, frames) ||
        !TimelineGridTileStore.standsStretched(laid.extent, frames.extent)) {
      return null;
    }
    return (
      axis: frames.axis,
      from: laid.zero,
      to: frames.zero,
      ratio: frames.extent / laid.extent,
    );
  }

  /// The lay just made is up in the frame that laid it ([_RenderGridScreen
  /// .upWithin]): the rows see it after the frame — its scene is being
  /// built — as they see one up later ([ScreenTexture.putUp]).
  void _upInItsPaint() => SchedulerBinding.instance.addPostFrameCallback(
    (_) => _rowsSeeTheFrameUp(),
  );

  /// A frame is up: each row that drew itself some of what it laid keeps
  /// its paint as the frame up shows it, where that frame shows all it
  /// laid ([_RenderGridScreenSlot._keepItAsUp]) — and asks again where it
  /// does not yet. A frame laid after the one laid ahead is up: what that
  /// one held, the rows have laid again or drawn themselves by now.
  /// ↩️Till 2026-12-04 every such row painted again, asked again and laid
  /// the screen again with it — one lay more for every one up.
  void _rowsSeeTheFrameUp() {
    for (final slot in _slots) {
      if (!slot._drawsWhatIsNotUp) {
        continue;
      }
      if (slot._showsUp) {
        slot._keepItAsUp();
      } else {
        slot.markNeedsPaint();
      }
    }
    if ((_layUp ?? 0) > _aheadUpLay) {
      _aheadUp.clear();
    }
  }

  /// A scroll around the grid moved what the view shows of its box [along]
  /// [axis], since the frame last laid out: the box asks again the rows the
  /// frame up will not hold ([_askRowsTheFrameUpLacks]).
  void scrolled(Axis axis, double along) {
    _turnToTheFrameAhead(axis, along);
    if (!_mayAskRows) {
      return;
    }
    if (_scrolledBy == Offset.zero) {
      // Laid out again, the box stands where the scroll took it.
      SchedulerBinding.instance.addPostFrameCallback(
        (_) => _scrolledBy = Offset.zero,
      );
    }
    _scrolledBy += offsetAlong(axis, along: along, across: 0);
    _askRowsTheFrameUpLacks();
  }

  /// 🚨ASKED AS EITHER SIDE OF THE QUESTION MOVES — what the view will show
  /// (a scroll, [scrolled]) and the frame up (a frame the GPU finished goes
  /// up, [EngineScreenTexture]'s putUp): the box asks again each row that
  /// lays and that the frame up will not hold
  /// ([_RenderGridScreen._askRowsTheFrameUpLacks]).
  ///
  /// 🗣️Card a-fast-vertical-timeline-scroll-paints-row-pictures-a-notch-
  /// behind-their-labels ⓐ again (검증 2026-11-27 00:04, at 1.5): the first
  /// step back up after steps down, and the row it brought in at the top
  /// stood cut for a frame where the frame up began. ↩️Asked at the scroll
  /// alone: the frame up then, laid higher before the steps down, held the
  /// row; the one laid at the last step down went up between the step and
  /// its frame, and the row, held by the one before, was asked by none.
  void _askRowsTheFrameUpLacks() {
    if (_mayAskRows) {
      _box!._askRowsTheFrameUpLacks(_up!, _scrolledBy);
    }
  }

  /// Whether the rows may be asked again ([_askRowsTheFrameUpLacks]): a box
  /// shows the screen with a frame up — ⛔and not while a frame is laid out
  /// or painted (there it may not).
  bool get _mayAskRows =>
      _box != null &&
      _up != null &&
      shows &&
      SchedulerBinding.instance.schedulerPhase !=
          SchedulerPhase.persistentCallbacks;

  /// How far the scrolls around the grid have moved what the view shows of
  /// its box since the frame last laid out ([scrolled]).
  Offset _scrolledBy = Offset.zero;

  /// Whether rows lay their tiles here at all: a box shows the screen, a
  /// texture is open for it, and the grids' passes are compiled
  /// ([appGpuGridKernels]). ↩️The passes compiled where the first row laid:
  /// a row draws its cells itself till they are, as it does before the
  /// engine is open, and no frame waits for a compile (🗣️관제 2026-11-10
  /// 18:14, gpu-canonical-store ⑦: 「UI 스레드가 직접 하는 커널 컴파일
  /// 0개」).
  bool get shows =>
      _box != null && _texture != null && appGpuGridKernels.compiled != null;

  /// 🚨A ROW LAYS ITS TILES HERE WHERE THE TEXTURE HELD HAS WHAT THE VIEW
  /// SHOWS OF IT, and draws its cells itself where it has not — each row
  /// by its own answer ([_RenderGridScreen._holds]), given as it paints.
  ///
  /// ↩️Any texture open: while a bigger one opened, the rows laid on the one
  /// held, and what of them lay past its edge was shown nowhere
  /// (타임라인/콘티 리뷰 2026-11-09 B).
  /// ↩️One answer for the whole screen — B's: no row laid till the texture
  /// held what the view showed. A row past the edge of the one held was
  /// drawn, and so was every row within it: 🔬the whole workspace, the
  /// timeline, a row's lanes opened so its rows' area passed a step of the
  /// texture's side (140 to 196 px at a ratio of 3: 420 to 588 device
  /// pixels, past 512) — the frame after, each of the five rows already
  /// there was painted again with no painter asking, and its still image
  /// let go; and once more as the bigger one opened (card
  /// the-first-lanes-opened-retake-the-rows-already-there, 11-22). And the
  /// row that CAME past the edge laid there for the frame it came in,
  /// shown nowhere: it asks as it paints now, and draws itself.
  bool laysFor(_RenderGridScreenSlot slot) => shows && _box!._holds(slot);

  /// [slot]'s row is about to paint: whether it lays its tiles here
  /// ([laysFor]), kept where the screen, open, tells it not to ([_unheld]).
  bool _answers(_RenderGridScreenSlot slot) {
    final lays = laysFor(slot);
    if (shows && !lays) {
      _unheld.add(slot);
    } else {
      _unheld.remove(slot);
    }
    return lays;
  }

  void start() {
    _open.add(this);
    _shownThrough.start();
    AppGpuGridBatch.picturesLost.addListener(_picturesLost);
  }

  void stop() {
    AppGpuGridBatch.picturesLost.removeListener(_picturesLost);
    _open.remove(this);
    _letGoOfAhead();
    _shownThrough.stop();
  }

  /// A flush drew nothing into pictures ([AppGpuGridBatch.picturesLost]):
  /// each row that laid one paints again, and lays what its store or its
  /// band bakes anew ([TimelineGridTileStore], `EngineWaveBand`).
  ///
  /// 🚨WHAT A ROW LAID THAT WAS DRAWN WRONG IS NOT LEFT LAID (브러시/렌더링
  /// 2026-12-08 19:02 ⓒ): the batch's trips wait for no turn of the
  /// engine's thread (card a-grid-screen-present-blocks-the-ui-thread), and
  /// a flush that fails is told after its rows laid what it was to draw —
  /// laid and left, it shows wrong till the row paints for another reason.
  void _picturesLost() {
    for (final slot in _slots) {
      if (slot._laid.any((tile) => tile.picture.picture.isLost)) {
        slot.markNeedsPaint();
      }
    }
  }

  void showBy(_RenderGridScreen box) {
    assert(_box == null || identical(_box, box), 'one box shows a screen');
    _box = box;
    _laysChanged();
  }

  void hiddenBy(_RenderGridScreen box) {
    if (identical(_box, box)) {
      _box = null;
      _laysChanged();
    }
  }

  void slotCame(_RenderGridScreenSlot slot) {
    _slots.add(slot);
    unawaited(_shownThrough.open());
  }

  /// The box tells what of it the view shows, [shown] of [bounds], in device
  /// pixels: a texture that holds it is opened after the frame. The rows
  /// of this frame have laid on the one held, or not, each by what the one
  /// held has of it ([laysFor]) — and those the view has grown round, which
  /// paint nothing by themselves, are asked again as the frame's scene is
  /// built ([_RenderGridScreen._askRowsAgain]).
  /// ↩️What it showed changed the whole screen's one answer after the
  /// frame, and every row painted again by it.
  ///
  /// ↩️The view's size, off the MediaQuery (타임라인/콘티 리뷰 2026-11-09 A ·
  /// 01:46: a window grown stayed laid at the size it opened at): the view
  /// says nothing of a panel's size, and a texture as big as the view held
  /// a strip's few rows at the price of a whole window (관제 08:07 E②).
  void showed(Rect shown, Rect bounds) {
    final wanted = shown.isEmpty
        ? (0, 0)
        : (
            _sideOf(shown.left, shown.right, bounds.left, bounds.right),
            _sideOf(shown.top, shown.bottom, bounds.top, bounds.bottom),
          );
    if (wanted == _shownThrough.wanted) {
      return;
    }
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _shownThrough.wanted = wanted;
      unawaited(_shownThrough.open());
    });
  }

  /// The side that holds [from] to [to], of a box from [boxFrom] to [boxTo],
  /// all on device pixels: with room for a scroll where the box goes on
  /// past it.
  static int _sideOf(double from, double to, double boxFrom, double boxTo) =>
      (to - from).toInt() + (from > boxFrom || to < boxTo ? _screenRoom : 0);

  /// A row's paint, or its going, changed what the screen shows: it is
  /// laid again as the frame's scene is built.
  void _rowChanged() {
    _laid = null;
  }

  /// Whether rows lay here changed ([shows]): every row asks again whether
  /// it lays its tiles here, and the box whether it shows what they lay.
  void _laysChanged() {
    for (final slot in _slots) {
      slot.markNeedsPaint();
    }
    _box?.markNeedsPaint();
  }

  /// A texture has just been opened — the first, or one bigger than the one
  /// held: the rows that drew their cells themselves ask again, and those
  /// that lay are laid on it as the next scene is built, unpainted — what a
  /// row laid is its tiles' pictures, of no texture's.
  void _textureCame() {
    _laid = null;
    for (final slot in _slots) {
      if (!slot._lays) {
        slot.markNeedsPaint();
      }
    }
    _box?.markNeedsPaint();
  }
}

/// The box that shows its grid's screen ([TimelineGridScreenHost]): between
/// the grid's sheet and its rows, as big as the rows' area. It shows what
/// of the rows' tiles the view shows — the box's bounds within every clip
/// over it — on a rect of the texture's size around that, in the box's own
/// pixels, so a scroll of anything around it moves it with the rows.
///
/// What a frame's rows lay is on the screen that frame shows: the box's
/// layer lays the screen once the frame has painted ([_ScreenLayer]).
/// ↩️Laid in the box's paint, a row that came after was not on it: a frame
/// paints what is deeper first ([PipelineOwner.flushPaint]), and a row comes
/// in the paint of a layer shallower than the box.
///
/// ↩️Every scroll of any scrollable around it marked it to paint and laid
/// the screen again, on a texture of the view's size at the view's corner
/// (관제 2026-11-09 08:07 F, D1 as drawn: 「픽셀 스크롤은 레이어째 따라가니
/// 다시 깔지 않고, 행이 다시 그려질 때만 깐다」).
class _ScreenBox extends LeafRenderObjectWidget {
  const _ScreenBox();

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGridScreen(_GridScreenScope.of(context)!);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderGridScreen)._showOn(
        _GridScreenScope.of(context)!,
      );
}

class _RenderGridScreen extends RenderBox {
  _RenderGridScreen(this._screen);

  _GridScreen _screen;

  void _showOn(_GridScreen screen) {
    if (attached && !identical(screen, _screen)) {
      _screen.hiddenBy(this);
      screen.showBy(this);
    }
    _screen = screen;
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  /// 🚨A ROW THE FRAME UP HOLDS NOT DRAWS ITSELF IN THE FRAME A SCROLL BRINGS
  /// IT IN ([_GridScreen.scrolled]), or a frame up laid elsewhere goes up
  /// before ([_GridScreen._askRowsTheFrameUpLacks]): told the scroll as it
  /// moves, before the
  /// frame is laid out, the box asks again each row that lays and that what
  /// the view will show of it — what it shows now, [scrolledBy] on — reaches
  /// past where the frame up was laid. Painted in that frame, the row asks
  /// whether the frame up holds it ([_upHolds]) and draws itself where not
  /// ([TimelineGridScreenLaying.lay]).
  ///
  /// 🗣️Card a-fast-vertical-timeline-scroll-paints-row-pictures-a-notch-
  /// behind-their-labels ⓐ (검증 2026-11-26 22:52): a wheel's step, and the
  /// row it brought in at the edge stood a frame without its blocks, cut
  /// where the frame up ended. ↩️A row asked only by the lay it was laid
  /// with: one laid while out of the view — on none of the screen's pixels,
  /// which hold what the view shows and its room ([_screenRoom]) — and
  /// scrolled in paints nothing, so it took itself as up till the screen,
  /// laid again, was.
  /// ⛔Not asked as the frame is laid out: a box may not read the sizes of
  /// those around it there, and once painting it may mark no row.
  void _askRowsTheFrameUpLacks(_LaidFor up, Offset scrolledBy) {
    final last = _shownLast;
    if (!attached || last == null) {
      return;
    }
    final shown = last.shift(scrolledBy);
    // A pixel short of its edges, as the scene shows it ([_composited]): a
    // row that stands on one is asked again, and its paint tells on whole
    // device pixels.
    final held = _stretched(_screen._stretchOf(up), up.at).deflate(1);
    for (final slot in _screen._slots) {
      if (!slot._lays || !slot.attached || !slot.hasSize) {
        continue;
      }
      final row = MatrixUtils.transformRect(
        slot.getTransformTo(this),
        Offset.zero & slot.size,
      ).intersect(shown);
      if (!_windowHolds(held, row)) {
        slot.markNeedsPaint();
      }
    }
  }

  /// Whether the frame up, shown over [at] on the box, has all the view —
  /// as [seen] — shows of [parts], each on the box: a row's tiles, each by
  /// its own answer ([_RenderGridScreenSlot._isUp]).
  /// ↩️One answer for the whole row — all it showed within the frame up, or
  /// every tile drew itself: 🗣️F-658, a zoom step out leaves the edges of a
  /// frame up stretched bare (관제 12-08 17:4x, 「줌 중 행이 스스로 그리는
  /// 길은 늘린 화면이 비는 가장자리 몫뿐」), and every row reached them. The
  /// row draws itself the spans it answered for ([TimelineGridScreenLaying
  /// .drawItself]), and the frame up is cut out under those alone
  /// ([_shownPart]).
  static bool _upHolds(_Seen seen, Rect at, Iterable<Rect> parts) {
    final (:toView, :shown) = seen;
    if (shown.isEmpty) {
      return true;
    }
    // On the whole device pixels it was laid on, as the box's pixels took
    // it off them ([_composited]).
    final laid = MatrixUtils.transformRect(toView, at);
    final window = Rect.fromLTRB(
      laid.left.roundToDouble(),
      laid.top.roundToDouble(),
      laid.right.roundToDouble(),
      laid.bottom.roundToDouble(),
    );
    return parts.every(
      (part) => _windowHolds(window, _inView(toView, part).intersect(shown)),
    );
  }

  /// How the box stands in the view, and what of it the view shows there
  /// ([_upHolds]) — asked once a paint that lays.
  _Seen _seen() {
    // To the root by name: its transform — the ratio — is carried
    // ([_measured]).
    final view = owner!.rootNode!;
    final toView = getTransformTo(view);
    return (toView: toView, shown: _inView(toView, _shownRect()));
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _screen.showBy(this);
  }

  @override
  void detach() {
    _screen.hiddenBy(this);
    super.detach();
  }

  // Only where it lays: a grid with no screen is one like any other. It says
  // what it shows all the same, or no texture would ever open. ↩️A texture
  // under no tick kept a dock from being held as a still image (`StillRaster`)
  // for as long as it showed one: under one always live, the region draws it
  // between what it holds (11-09, card the-grid-screen-keeps-the-dock-from-baking).
  @override
  void paint(PaintingContext context, Offset offset) {
    final shows = _screen.shows;
    _measured();
    if (shows) {
      context.addLayer(
        TickSceneLayer(alwaysLive: true)
          ..size = size
          ..append(_ScreenLayer(this)),
      );
    }
  }

  /// What of this box the view shows, in the view's device pixels — told to
  /// its screen — and the transform that took it there. To the root by name,
  /// its transform — the ratio — is carried; to `null` it is not.
  ({Matrix4 toView, Rect shown}) _measured() {
    final view = owner!.rootNode!;
    final toView = getTransformTo(view);
    final local = _shownLast = _shownRect();
    final shown = _inView(toView, local);
    _screen.showed(shown, _inView(toView, Offset.zero & size));
    return (toView: toView, shown: shown);
  }

  /// What of this box the view showed, in its own pixels, when it was last
  /// measured ([_measured]) — as a frame was painted and composited: what
  /// a scroll since is told against ([_askRowsTheFrameUpLacks]). ⚠️Not
  /// measured again there: a viewport that lays its content out takes a
  /// scroll into its transform as it lays out, one that paints it at its
  /// offset at once.
  Rect? _shownLast;

  /// [rect] taken to the view by [toView], on whole device pixels.
  /// ⚠️Asked empty before it is turned: what no clip left anything of is a
  /// rect inside out, and a transform turns it right side out again.
  static Rect _inView(Matrix4 toView, Rect rect) => rect.isEmpty
      ? Rect.zero
      : _outToDevicePixels(MatrixUtils.transformRect(toView, rect));

  /// Whether the texture held has on it what the view shows of [slot]'s
  /// row, where this frame's scene lays it ([_composited]): around what the
  /// view shows of the box, and from its start along a side the texture is
  /// outgrown on ([EngineScreenTexture.windowOf]). Asked as the row paints
  /// — the frame is laid out by then, the box with it.
  bool _holds(_RenderGridScreenSlot slot) {
    final view = owner!.rootNode!;
    final shown = _inView(getTransformTo(view), _shownRect());
    return shown.isEmpty ||
        _holdsOn(
          EngineScreenTexture.windowOf(_screen._texture!, shown),
          shown,
          slot,
          view,
        );
  }

  /// Whether [window], in the device pixels of [view], has on it what of
  /// [slot]'s row lies within [shown]: all of it, or the row draws its
  /// cells itself — a row is not laid in part.
  static bool _holdsOn(
    Rect window,
    Rect shown,
    _RenderGridScreenSlot slot,
    RenderObject view,
  ) => _windowHolds(
    window,
    _inView(
      slot.getTransformTo(view),
      Offset.zero & slot.size,
    ).intersect(shown),
  );

  /// Whether [window] has all of [row] on it — nothing of it, at none.
  static bool _windowHolds(Rect window, Rect row) =>
      row.width <= 0 ||
      row.height <= 0 ||
      (window.left <= row.left &&
          window.top <= row.top &&
          window.right >= row.right &&
          window.bottom >= row.bottom);

  /// [rect], in device pixels, out to the whole ones it touches — by the
  /// grid's own rounding, or a ratio's last bit is a pixel more or less.
  static Rect _outToDevicePixels(Rect rect) {
    const pixels = DeviceGrid(1);
    return Rect.fromLTRB(
      pixels.position(rect.left),
      pixels.position(rect.top),
      pixels.clearance(rect.right),
      pixels.clearance(rect.bottom),
    );
  }

  /// What this frame shows of the screen — laid first where a row changed
  /// or moved ([_aRowMoved]), or what the view shows has left it — asked
  /// as the frame's scene is built: nothing is told of a move of any
  /// scrollable around this box, or of the growing of a panel it stands
  /// in, and a frame built is the one moment all of them are known to have
  /// come to rest.
  ({Rect at, int id})? _composited() {
    final screen = _screen;
    final (:toView, :shown) = _measured();
    if (shown.isEmpty) {
      return null;
    }
    final texture = screen._texture!;
    _askRowsAgain(texture, shown);
    final laid = screen._laid;
    if (!_aZoomHolds() &&
        (laid == null ||
            !_has(MatrixUtils.transformRect(toView, laid), shown) ||
            _aRowMoved())) {
      // 🚨A LAY LETS GO OF THE FRAME LAID AHEAD ([_GridScreen._ahead]): it
      // was laid of the rows as they stood, where they stood, in a view as
      // big — and a row painted, one moved without painting (F-602), the
      // view outgrew it, or a texture came: it holds none of them as they
      // are now. The one place it is let go of but its turn and its
      // screen's end ([_GridScreen.stop]).
      screen._letGoOfAhead();
      final window = EngineScreenTexture.windowOf(texture, shown);
      final at = MatrixUtils.inverseTransformRect(toView, window);
      _layAt(
        window.topLeft,
        texture,
        appGpuGridKernels.kept.lay,
        owner!.rootNode!,
        drawnFor: at,
      );
      screen._laid = at;
      if (screen._layUp == screen._laysMade) {
        screen._upInItsPaint();
      }
    }
    return switch (texture.shownFor) {
      final _LaidFor up when texture.showsAFrame => (
        at: _stretched(_stretchShown(up), up.at),
        id: texture.textureId.value,
      ),
      _ => null,
    };
  }

  /// 🚨WHILE A ZOOM IS UNDER WAY THE SCREEN LAYS NOTHING, its frame up shown
  /// stretched to the frames as they stand ([_GridScreen._stretchOf]): a
  /// row's paint, a move of the view or of a row lays nothing then. What a
  /// row lays that the frame up, stretched, does not show — at the edges a
  /// step out leaves bare, a span baked anew — it draws itself
  /// ([_RenderGridScreenSlot._isUp]). Once the zoom has stopped
  /// ([TimelineGridTileStore.zoomUnderWay]) — or moved the frames past
  /// twice those of the frame up — the rows' next paint lays as any other.
  bool _aZoomHolds() {
    final up = _screen._up;
    return up != null &&
        TimelineGridTileStore.instance.zoomUnderWay &&
        _screen._stretchOf(up) != null;
  }

  /// How the scene shows the frame [up] — stretched to the frames as they
  /// stand, or as laid ([_GridScreen._stretchOf]) — and each row that found
  /// what it lays up in another frame, or by another stretch, asked again
  /// after the frame — where a stretch is either's, and the frame up was
  /// laid before the row painted: as it painted, the rows after it had not
  /// said where their frames stand yet, or another frame went up since.
  /// ⛔Not where the rows say their frames stand otherwise: asked again,
  /// each would find it by its own again.
  _Stretch? _stretchShown(_LaidFor up) {
    final stretch = _screen._stretchOf(up);
    if (_screen._framesNow == null) {
      return stretch;
    }
    final again = [
      for (final slot in _screen._slots)
        if (slot._foundUpBy case (:final by, :final lay, :final before)
            when up.lay < before &&
                (by != null || stretch != null) &&
                (up.lay != lay || !_stretchesAlike(by, stretch)))
          slot,
    ];
    if (again.isNotEmpty) {
      final screen = _screen;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        for (final slot in again) {
          if (slot.attached && identical(slot._screen, screen)) {
            slot.markNeedsPaint();
          }
        }
      });
    }
    return stretch;
  }

  /// What of the frame up, laid [at], the scene shows: all of it but what
  /// a row draws itself over it — every part it laid that the frame up does
  /// not show ([TimelineGridScreenLaying.lay]), and the whole of a row that
  /// lays nothing here — or null where no row draws anything itself.
  ///
  /// 🚨WHAT A ROW DRAWS ITSELF, THE FRAME UP DOES NOT SHOW UNDER IT (card
  /// a-fast-vertical-timeline-scroll-paints-row-pictures-a-notch-behind-
  /// their-labels, 검증 t15 at 0.9, measured: a stand-in parted from its
  /// tile by up to 12/255 at its slanted edges, its corners and its foot,
  /// the flat paper alike). A row the frame up holds in part draws itself
  /// whole — a row is not laid in part — and drew over the frame up's
  /// picture of it: the pixels its shapes cover in part were laid twice
  /// (one at its right edge, 72 over the tile's 65 on a ground of 31: the
  /// same paper of 74 at 0.79 over itself). Under a stand-in lies what lies
  /// under a tile — the sheet — and the two are one picture laid once.
  /// ↩️Laid on whole device pixels (9dfb49d80): nearest sampling picks the
  /// same pixel wherever a fraction puts it, and nothing changed.
  /// ⚠️Even-odd: a row's parts and the rows touch, and none overlaps.
  Path? _shownPart(Rect at) {
    Path? only;
    for (final slot in _screen._slots) {
      if (!slot.attached || !slot.hasSize) {
        continue;
      }
      final drawn = slot._lays
          ? slot._drawnItselfShown
          : [Offset.zero & slot.size];
      if (drawn.isEmpty) {
        continue;
      }
      only ??= Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(at);
      final toBox = slot.getTransformTo(this);
      for (final rect in drawn) {
        only.addRect(MatrixUtils.transformRect(toBox, rect));
      }
    }
    return only;
  }

  /// Whether a row that lays here stands elsewhere on this box than where
  /// the screen last laid it ([_RenderGridScreenSlot._standing]).
  ///
  /// 🗣️F-602 (유저 2026-11-16): 「레이어 위치관계 드래그로 바꾸면 … 프레임
  /// 블록쪽이 갱신이 이상하게되있음. 비슷한 문제 가끔 나오는 것 같은데
  /// 근본·구조적으로」 — two rows swapped by a drag each showed the other's
  /// blocks. A row that only moves keeps its picture (its slot is a repaint
  /// boundary) and paints nothing, so its paint never told the screen; the
  /// screen asks where its rows stand instead, as it asks what the view
  /// shows. Against the BOX, not the view: a scroll moves the box and its
  /// rows together, and lays nothing.
  bool _aRowMoved() {
    for (final slot in _screen._slots) {
      if (slot._laid.isNotEmpty &&
          slot._standing != slot.getTransformTo(this)) {
        return true;
      }
    }
    return false;
  }

  /// The rows whose answer — lay on the texture held, or draw their cells
  /// themselves ([_GridScreen.laysFor]) — is no longer the one they painted
  /// by, painted again after this frame: a row that lays and stands past
  /// what the texture has of [shown] now (the view grew round it, and it
  /// paints nothing by itself), and a row that drew itself and is held now.
  ///
  /// Asked as the scene is built, as where the screen is laid is
  /// ([_composited]) — and of no row where the texture has all the view
  /// shows and none drew itself: every frame but the few a bigger one
  /// opens in.
  void _askRowsAgain(ScreenTexture texture, Rect shown) {
    final screen = _screen;
    final outgrown =
        texture.width < shown.width || texture.height < shown.height;
    if (!outgrown && screen._unheld.isEmpty) {
      return;
    }
    final view = owner!.rootNode!;
    final window = EngineScreenTexture.windowOf(texture, shown);
    final again = [
      for (final slot in outgrown ? screen._slots : screen._unheld)
        if (slot._lays != _holdsOn(window, shown, slot, view)) slot,
    ];
    if (again.isEmpty) {
      return;
    }
    // Asked once: a row marked and out of what is painted is told no more
    // till it paints, and answers then.
    screen._unheld.removeAll(again);
    SchedulerBinding.instance.addPostFrameCallback((_) {
      for (final slot in again) {
        if (slot.attached && identical(slot._screen, screen)) {
          slot.markNeedsPaint();
        }
      }
    });
  }

  /// Whether the screen, standing at [laid], still has on it what it can
  /// of [shown] — [laid] on whole device pixels but for what the box's
  /// pixels took off it and gave back. Along a side as long as what is
  /// shown, all of it; along one [shown] has outgrown, from its start —
  /// where it is laid ([EngineScreenTexture.windowOf]) — so a frame that
  /// moved nothing lays nothing while a bigger one opens, either.
  ///
  /// 🚨WITH A THIRD OF ITS ROOM LEFT EITHER SIDE (card
  /// the-left-edge-of-the-rows-blinks-for-a-frame-as-a-scroll-rewinds,
  /// 검증 11-25): a lay is shown once the GPU has finished it, and the
  /// frame up meanwhile is the one laid before — so the screen is laid
  /// again while that one still has what the view shows, around it with
  /// half its room either side, and a step of a third of it a frame is on
  /// the frame up in every frame. The canvas's law, and its share: a pan
  /// asks for the next frame with its margin, a third of its room, still to
  /// spare (`_RenderFrameScreen._servedByTheFrameDrawnLast`). ↩️Laid again
  /// once what the view shows had left it: the frame up had not got the
  /// step past its edge, and the rows, laying on the new one, did not draw
  /// it — a scroll's last step blank at the edge it came to for a frame,
  /// nearly every time.
  static bool _has(Rect laid, Rect shown) =>
      _hasAlong(laid.left, laid.right, shown.left, shown.right) &&
      _hasAlong(laid.top, laid.bottom, shown.top, shown.bottom);

  static bool _hasAlong(
    double from,
    double to,
    double shownFrom,
    double shownTo,
  ) {
    final (start, end) = (from.roundToDouble(), to.roundToDouble());
    final room = end - start - (shownTo - shownFrom);
    if (room < 0) {
      return start == shownFrom;
    }
    final kept = (room / 3).floorToDouble();
    return start + kept <= shownFrom && end - kept >= shownTo;
  }

  /// Presents every slot's tiles on [texture], from [origin] in the device
  /// pixels of [view] — what of them it holds, the rest of it clear — drawn
  /// for [drawnFor], where it stands in the box.
  void _layAt(
    Offset origin,
    ScreenTexture texture,
    GpuGridLay lay,
    RenderObject view, {
    required Rect drawnFor,
  }) {
    final screen = _screen;
    final number = screen._laysMade + 1;
    final rows = [
      for (final slot in screen._slots)
        if (slot._laid.isNotEmpty) (slot, slot._laid),
    ];
    for (final (slot, tiles) in rows) {
      final standing = slot._standing = slot.getTransformTo(this);
      slot._laidIn(number, [
        for (final (:picture, :from, :onto) in tiles)
          (
            picture: picture,
            from: from,
            onTheBox: MatrixUtils.transformRect(standing, onto),
            since: number,
          ),
      ]);
    }
    final laid = _laidOn(rows, origin, texture, view);
    final frames = screen._framesNow;
    screen._laysMade = number;
    texture.present(
      (next) => lay.lay(next, (0, 0, texture.width, texture.height), laid),
      drawnFor: (at: drawnFor, lay: number, frames: frames),
      upWithin: upWithin,
    );
  }

  /// 🗣️a-block-edge-hover-jumps-its-pictures-near-the-cursor (H121, 유저
  /// 2026-12-03: 「블록 엣지에 호버할때 해당 블록에서 커서랑 가까운 일부 그림이
  /// 1프레임정도 위치가 튀엇다가 돌아와」) — Q2 「(다) 엔진 화면이 그 프레임에
  /// 새 그림을 보인다」, Q3 「(가) 상한까지만 기다린다」 (2026-12-04): A LAY
  /// IS UP IN THE FRAME THAT LAID IT WHERE THE GPU FINISHES IT WITHIN THIS
  /// ([ScreenTexture.present]'s `upWithin`), and the rows draw nothing of it
  /// themselves there ([_RenderGridScreenSlot._showsUp]). Past it, the frame
  /// goes up once the GPU has finished, the rows drawing meanwhile what it
  /// lacks — the one frame the user saw jump, its words a little bolder:
  /// Flutter's are not the engine's. 🔬Surface Pro 11, S5_BA cut 352, every
  /// row shown (검증 12-04 05:0x): a lay's GPU time 1.2–1.6 ms at the
  /// median and 2.9–3.3 ms at the 95th over a block edge's hover and drag,
  /// a scroll and a zoom — inside this; 12.6–26.4 ms at the 95th in the
  /// seconds after a file opened, its spans baked for the first time —
  /// past it. Kept under half a 120 Hz frame (8.3 ms): the frame waits for
  /// all the GPU was handed before the lay, so a busy GPU or a slow device
  /// (구형 기기 방침) costs it this and no more.
  /// ↩️Till 2026-12-04 a lay waited for none of it (card
  /// the-grid-lay-waits-on-the-ui-thread, 관제 2026-11-12: the canvas's law
  /// of that day, 「UI 가 GPU 를 16 ms 넘게 기다리지 않는다」, taken unmeasured
  /// — and before that, wholly, at the GPU's own pace).
  static const Duration upWithin = Duration(milliseconds: 4);

  /// The next page's turn laid ahead on [texture] by [lay]
  /// ([_GridScreen._ahead]), drawn where the turn's move will stand the
  /// view: what each row lays there ([_rowsAhead]) — null where the rows
  /// say no turn ([_saidAhead]), or the texture has no surface for it now.
  _LaidAhead? _layAhead(ScreenTexture texture, GpuGridLay lay) {
    final view = owner!.rootNode!;
    final toView = getTransformTo(view);
    final shown = _inView(toView, _shownRect());
    final said = shown.isEmpty ? null : _saidAhead(_screen._slots);
    if (said == null) {
      return null;
    }
    final (:axis, :along, tiles: _) = said.values.first;
    // After the turn the box stands [moved] back in the view: what shows at
    // a point of the window then shows that far on from it now.
    final moved = offsetAlong(axis, along: along, across: 0);
    final window = EngineScreenTexture.windowOf(texture, shown);
    final origin =
        window.topLeft +
        MatrixUtils.transformPoint(toView, moved) -
        MatrixUtils.transformPoint(toView, Offset.zero);
    final number = _screen._laysMade + 1;
    final (:laying, :rows, :held) = _rowsAhead(this, said, number);
    final laid = _laidOn(laying, origin, texture, view);
    final at = MatrixUtils.inverseTransformRect(toView, window).shift(moved);
    final drawn = texture.drawAhead(
      (next) => lay.lay(next, (0, 0, texture.width, texture.height), laid),
      // A turn moves the box and its rows together: their frames stand on
      // it where they stand now.
      drawnFor: (at: at, lay: number, frames: _screen._framesNow),
    );
    if (!drawn) {
      for (final picture in held) {
        picture.letGo();
      }
      return null;
    }
    for (final MapEntry(key: slot, value: row) in rows.entries) {
      slot._laidIn(number, row.parts);
    }
    _screen._laysMade = number;
    return (
      axis: axis,
      along: along,
      texture: texture,
      at: at,
      lay: number,
      rows: rows,
      held: held,
    );
  }

  /// What of this box the view shows, in its own pixels: its bounds within
  /// the clip each ancestor lays over it — in that ancestor's own pixels
  /// ([RenderObject.describeApproximatePaintClip]) — and the view's own.
  Rect _shownRect() {
    var shown = Offset.zero & size;
    RenderObject child = this;
    for (var above = parent; above != null; above = above.parent) {
      final clip = above.describeApproximatePaintClip(child);
      if (clip != null) {
        shown = shown.intersect(
          MatrixUtils.inverseTransformRect(getTransformTo(above), clip),
        );
      }
      child = above;
    }
    return shown.intersect(
      MatrixUtils.inverseTransformRect(getTransformTo(child), child.paintBounds),
    );
  }
}

/// What a frame of a grid's screen was drawn for: where the box stood,
/// which lay of the rows' tiles it shows ([_GridScreen._laysMade]), and
/// where the rows' frames stood on the box as it was laid — null where no
/// row said ([_GridScreen._framesNow]).
typedef _LaidFor = ({Rect at, int lay, TimelineGridScreenFrames? frames});

/// How a grid's screen box stands in the view, and what of it the view
/// shows in the view's device pixels ([_RenderGridScreen._seen]).
typedef _Seen = ({Matrix4 toView, Rect shown});

/// What a row laid on its grid's screen — the part [from] of [picture],
/// [onTheBox] — and the lay of the screen it was first laid with there
/// ([_RenderGridScreenSlot._sinceLaid]).
typedef _LaidOnTheBox = ({
  TimelineGridTilePicture picture,
  Rect from,
  Rect onTheBox,
  int since,
});

/// What the frame laid ahead holds of one row
/// ([_RenderGridScreen._layAhead]): its tiles, whole, as the row will lay
/// them — each the lay it was drawn as — and the parts of them drawn, as
/// the row's clip cut them, all on the screen's box.
typedef _RowAhead = ({List<_LaidOnTheBox> tiles, List<_LaidOnTheBox> parts});

/// A frame laid ahead of a turn ([_GridScreen._ahead]): the move [along]
/// [axis] it is laid for, the [texture] it is drawn on, where it stands in
/// the box after that move and the lay it was drawn as, what it holds of
/// each row, and the pictures it holds till it is up or let go of.
typedef _LaidAhead = ({
  Axis axis,
  double along,
  ScreenTexture texture,
  Rect at,
  int lay,
  Map<_RenderGridScreenSlot, _RowAhead> rows,
  List<TimelineGridTilePicture> held,
});

/// Rows and the tiles each lays, in its own pixels ([_laidOn]).
typedef _RowsLaying =
    List<(_RenderGridScreenSlot, List<TimelineGridScreenTile>)>;

/// What [rows] lay on [texture] from [origin] in the device pixels of
/// [view]: what of them it holds. One way for a lay
/// ([_RenderGridScreen._layAt]) and a lay ahead ([_RenderGridScreen
/// ._layAhead]).
List<GpuGridLaid> _laidOn(
  _RowsLaying rows,
  Offset origin,
  ScreenTexture texture,
  RenderObject view,
) {
  final (width, height) = (texture.width, texture.height);
  final laid = <GpuGridLaid>[];
  for (final (slot, tiles) in rows) {
    final slotToView = slot.getTransformTo(view);
    for (final (:picture, :from, :onto) in tiles) {
      final at = MatrixUtils.transformRect(slotToView, onto).shift(-origin);
      if (at.right <= 0 || at.bottom <= 0 || at.left >= width) {
        continue;
      }
      if (at.top >= height) {
        continue;
      }
      laid.add((
        picture: picture.picture,
        from: (from.left, from.top, from.right, from.bottom),
        onto: (at.left, at.top, at.right, at.bottom),
      ));
    }
  }
  return laid;
}

/// What each row that lays among [slots] says it lays where the next
/// page's turn stands it ([TimelineGridScreenLaying.laysAhead]) — null
/// where none says, one that says cannot say yet (its tiles not baked),
/// or they say different turns.
Map<_RenderGridScreenSlot, TimelineGridScreenAhead>? _saidAhead(
  Iterable<_RenderGridScreenSlot> slots,
) {
  final said = <_RenderGridScreenSlot, TimelineGridScreenAhead>{};
  for (final slot in slots) {
    if (slot._aheadOf case final says?
        when slot._lays && slot.attached && slot.hasSize) {
      final ahead = says();
      if (ahead == null) {
        return null;
      }
      said[slot] = ahead;
    }
  }
  final first = said.values.firstOrNull;
  if (first == null ||
      first.along == 0 ||
      said.values.any(
        (ahead) => ahead.axis != first.axis || ahead.along != first.along,
      )) {
    return null;
  }
  return said;
}

/// What the rows of [box] lay ahead, as its lay [number]: what each row
/// [said] says, cut by its clip and held till the frame is up or let go of
/// — and on the box, as the rows ask of the frame up once it is
/// ([_RowAhead]) —, and what each row that says nothing lays now: a frame
/// laid ahead holds every row, as every lay does.
({
  _RowsLaying laying,
  Map<_RenderGridScreenSlot, _RowAhead> rows,
  List<TimelineGridTilePicture> held,
})
_rowsAhead(
  _RenderGridScreen box,
  Map<_RenderGridScreenSlot, TimelineGridScreenAhead> said,
  int number,
) {
  final laying = <(_RenderGridScreenSlot, List<TimelineGridScreenTile>)>[];
  final rows = <_RenderGridScreenSlot, _RowAhead>{};
  final held = <TimelineGridTilePicture>[];
  for (final slot in box._screen._slots) {
    final ahead = said[slot];
    if (ahead == null) {
      if (slot._laid.isNotEmpty) {
        laying.add((slot, slot._laid));
      }
      continue;
    }
    final rects = slot._clip?.rectsIn(slot.size);
    final parts = [
      for (final tile in ahead.tiles)
        if (rects == null)
          tile
        else
          for (final rect in rects)
            ?_RenderGridScreenSlot._within(tile, rect),
    ];
    for (final part in parts) {
      part.picture.hold();
      held.add(part.picture);
    }
    laying.add((slot, parts));
    final toBox = slot.getTransformTo(box);
    _LaidOnTheBox onTheBox(TimelineGridScreenTile tile) => (
      picture: tile.picture,
      from: tile.from,
      onTheBox: MatrixUtils.transformRect(toBox, tile.onto),
      since: number,
    );
    rows[slot] = (
      tiles: [for (final tile in ahead.tiles) onTheBox(tile)],
      parts: [for (final part in parts) onTheBox(part)],
    );
  }
  return (laying: laying, rows: rows, held: held);
}

/// A grid's screen in the frame's layers, asked what it shows
/// ([_RenderGridScreen._composited]) as every frame's scene is built — once
/// every row the frame paints has laid what it lays. So it is added to every
/// scene, retained in none.
class _ScreenLayer extends TextureLayer {
  _ScreenLayer(this._box)
    : super(
        rect: Rect.zero,
        textureId: 0,
        filterQuality: FilterQuality.none,
      );

  final _RenderGridScreen _box;

  ({Rect at, int id})? _shown;

  @override
  Rect get rect => _shown?.at ?? Rect.zero;

  @override
  int get textureId => _shown?.id ?? 0;

  @override
  bool get alwaysNeedsAddToScene => true;

  /// What of the frame up the rows cover with what they draw themselves,
  /// cut out of it as it was last added ([_RenderGridScreen._shownPart]):
  /// null where it was added whole, or not at all.
  Path? _shownOnly;

  /// 🚨SHOWN AS EVERY SCREEN OF THE ENGINE'S IS
  /// ([EngineScreenTexture.shownOver]) — the texture in the app, and in a
  /// test, which shows none, the screen read back. ↩️It added the texture
  /// itself (`super.addToScene`): a capture of a test — the guide's
  /// pictures (`test/guide_shots`) — showed every block a row laid here
  /// with no body, its words alone over the panel (card
  /// guide-shots-show-the-timeline-with-no-blocks, 유저 2026-11-30: 「대사의
  /// se블록이 비어있는데? 흰색이아니고?」).
  @override
  void addToScene(ui.SceneBuilder builder) {
    final shown = _shown = _box._composited();
    _shownOnly = null;
    if (shown == null) {
      return;
    }
    final only = _shownOnly = _box._shownPart(shown.at);
    if (only != null) {
      builder.pushClipPath(only);
    }
    EngineScreenTexture.shownOver(shown.at, shown.id).addToScene(builder);
    if (only != null) {
      builder.pop();
    }
  }
}

/// What a row draws itself of what it laid and the frame up does not show
/// ([TimelineGridScreenLaying.drawItself]), under all else the row paints
/// ([_RenderGridScreenSlot.paint]) — shown where the frame up does not
/// show all the row laid as the scene is built, once the screen has laid
/// the rows' tiles ([_RenderGridScreenSlot._showsUp]), and DRAWN only
/// there, the first scene that shows it. So it is added to every scene,
/// retained in none.
///
/// 🗣️F-658 (유저 2026-12-08): 「콘티패널 줌 조작할때 낮은줌에서 특히
/// 느리고 … 극한으로 성능 좋게」. ↩️The row drew it as it painted, and was
/// painted a second time as the frame up shows it — the scene showed one
/// of the two (H121-Q3, 12-04). A zoom step lays every span anew, so every
/// row drew all of its own and threw it away: the GPU finishes a lay
/// within the bound nearly always (H121's measure, 2.9–3.3 ms at the 95th
/// over a zoom). 🔬Surface Pro 11, the user's OP, profile (검증 12-08):
/// paint 34–55 ms of a 55–71 ms zoom frame, its top stack the CPU's
/// pictures of the grid's shapes (`paintTimelineGridShapes`).
///
/// AN OPACITY, WHOLE OR NONE, as Flutter hides what an `Opacity` of 0
/// holds — what a region holding the grid (`StillRaster`) reads of a layer
/// and draws again — over a [PictureLayer] of what it drew. ↩️A layer of
/// its own kind: the region vouched for no such layer, and a row that drew
/// itself took the dock's image down with it
/// (`a_drag_keeps_the_docks_image_the_docks_size_test`, 12-04).
class _DrawnItselfLayer extends OpacityLayer {
  _DrawnItselfLayer(this._slot, this._bounds);

  final _RenderGridScreenSlot _slot;

  /// Where the row paints, in this layer's pixels.
  final Rect _bounds;

  /// What the row handed to be drawn ([TimelineGridScreenLaying
  /// .drawItself]), each under the transform it was handed in.
  final List<({Float64List transform, void Function(Canvas) draw})> _draws =
      [];

  @override
  int get alpha => _slot._showsUp ? 0 : 255;

  @override
  bool get alwaysNeedsAddToScene => true;

  @override
  void addToScene(ui.SceneBuilder builder) {
    if (alpha == 0) {
      engineLayer = null;
      return;
    }
    if (firstChild == null) {
      append(PictureLayer(_bounds)..picture = _drawn());
    }
    super.addToScene(builder);
  }

  ui.Picture _drawn() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    for (final (:transform, :draw) in _draws) {
      canvas
        ..save()
        ..transform(transform);
      draw(canvas);
      canvas.restore();
    }
    return recorder.endRecording();
  }
}

/// A row's place on its grid's screen ([TimelineGridScreenHost]): what the
/// row under it paints may lay tiles there ([laying]), drawing nothing of
/// their spans itself.
///
/// Its own layer, so a row painting again is a paint of this slot alone —
/// what it lays is on the screen as that frame's scene is built.
class TimelineGridScreenSlot extends SingleChildRenderObjectWidget {
  const TimelineGridScreenSlot({super.key, this.clip, required super.child});

  /// The clip the row is drawn within, where one stands between it and its
  /// grid's screen — which is not under that clip, so the slot lays the
  /// row's tiles within it ([TimelineGridScreenClip.rectsIn]).
  final TimelineGridScreenClip? clip;

  /// Where the row being painted lays its tiles — null where none does:
  /// no screen over its grid, none open yet, or one that has not what the
  /// view shows of the row on it ([_GridScreen.laysFor]). A row then draws
  /// its cells itself.
  static TimelineGridScreenLaying? get laying {
    if (_debugLaying case final laying?) {
      return laying;
    }
    final slot = _RenderGridScreenSlot._painting;
    return slot != null && slot._lays ? slot : null;
  }

  /// Draws [draw] for what the row being painted laid, by [shown] — what
  /// [TimelineGridScreenLaying.lay] answered of it: nowhere where the frame
  /// up shows it, where the scene shows it where it does not
  /// ([TimelineGridScreenLaying.drawItself]), and on [canvas] as the row
  /// paints where it laid none (null).
  static void drawItselfWhere(
    bool? shown,
    Canvas canvas,
    void Function(Canvas canvas) draw,
  ) {
    switch (shown) {
      case true:
        break;
      case false:
        laying!.drawItself(canvas, draw);
      case null:
        draw(canvas);
    }
  }

  /// A slot on no screen, for a row a test paints by hand: it takes the
  /// row's tiles as a slot on a screen takes them — its own
  /// [TimelineGridScreenLaying.lay], held till the row paints through it
  /// again ([TimelineGridScreenDebugSlot.paintThrough]).
  /// ↩️A test laid them through a laying of its own, which took a tile
  /// without holding it: the store's letting go of a tile the row had laid
  /// freed it there, where the screen keeps it till the row paints again
  /// (관제 2026-11-15 —
  /// a-grid-row-paints-its-cells-on-a-canvas-beside-its-tiles).
  ///
  /// Its frame up shows what the row lays where [shownUp] — else, as a
  /// screen whose GPU has not finished the lay, it shows none of it, and
  /// what the row draws itself of it is drawn on the canvas it paints: a
  /// slot on no screen builds no scene to draw it in
  /// ([TimelineGridScreenLaying.drawItself]).
  @visibleForTesting
  static TimelineGridScreenDebugSlot debugSlot({bool shownUp = true}) =>
      _RenderGridScreenSlot(null, null, debugShownUp: shownUp);

  /// Whether the scene shows what [slot]'s row drew itself of what it laid:
  /// the frame up does not show all of it yet ([_RenderGridScreenSlot
  /// ._showsUp]).
  @visibleForTesting
  static bool debugShowsWhatItDrewItself(RenderObject slot) =>
      slot is _RenderGridScreenSlot &&
      slot._drawnItselfTill != null &&
      !slot._showsUp;

  static TimelineGridScreenLaying? _debugLaying;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGridScreenSlot(_GridScreenScope.of(context), clip);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderGridScreenSlot)
        .._showOn(_GridScreenScope.of(context))
        .._clipBy(clip);
}

/// A clip of rects, as a row's cells are clipped to the stretches of it
/// they show: a path for the clip over the row's own drawing, and the rects
/// it is made of for its tiles on the screen under it, which a path cannot
/// tell ([TimelineGridScreenSlot.clip]).
abstract class TimelineGridScreenClip extends CustomClipper<Path> {
  const TimelineGridScreenClip({super.reclip});

  /// The rects of the clip, in the row's own pixels.
  List<Rect> rectsIn(Size size);

  @override
  Path getClip(Size size) {
    final path = Path();
    for (final rect in rectsIn(size)) {
      path.addRect(rect);
    }
    return path;
  }
}

/// What a row lays its tiles on, while it paints.
abstract interface class TimelineGridScreenLaying {
  /// Lays [tile] on the screen this paint, and every paint of the screen
  /// till the row paints again — holding its picture till then — and
  /// answers whether the frame up already shows it: that part of that
  /// picture, where the row lays it on the screen's box. Where it does
  /// not, the row draws that itself as well, till a frame up does.
  ///
  /// 🚨WHAT IS LAID, NOT WHAT IT IS CALLED (card a-zoom-in-frame-lays-a-
  /// rows-cells-off-its-end-line, 검증/서피스 11-24): an Alt+wheel step in,
  /// and for a frame a row's cells stood as wide as before it, from where
  /// the step scrolled the axis to — ~170 px short of the end line. A part
  /// was told by a name the row gave it (`of`, a span's frames), and a
  /// step that kept a span's frames laid it anew under its old name: the
  /// row took the frame up, laid at the width before the step, as showing
  /// it — and that frame went up at the box's place, which the scroll had
  /// moved. An edit's span baked anew, and a band baked again, went the
  /// same way.
  ///
  /// 🚨WHAT A ROW STOPS DRAWING IS ON THE FRAME UP, or the row goes on
  /// drawing it (card a-fast-vertical-timeline-scroll-paints-row-pictures-
  /// a-notch-behind-their-labels, 관제 2026-11-25 08:1x): the frame up is
  /// the one the GPU finished last ([ScreenTexture.present]). ↩️A span the
  /// row drew while its tile was rastered stopped being drawn in the paint
  /// its tile came in, and stood on no frame till the GPU finished the one
  /// that laid it: 🧪the dialogue's ground gone under its words · the cell
  /// bars gone beside their numbers, as a fast scroll came to rest.
  bool lay(TimelineGridScreenTile tile);

  /// Tells where the row's frames stand ([TimelineGridScreenFrames]) — said
  /// before it lays: a frame up laid where they stood otherwise is shown
  /// stretched to them while a zoom is under way, and what the row lays is
  /// up where that shows it ([_GridScreen._stretchOf]). A row that says
  /// nothing is shown by the frames the others say.
  void framesStand(TimelineGridScreenFrames frames);

  /// Draws [draw] — what the row draws itself of what it laid where [lay]
  /// answered the frame up does not show it — on [canvas], as it stands
  /// now, where the scene shows it: drawn as the frame's scene is built,
  /// once the screen has laid, and only where the frame up does not show
  /// all the row laid by then ([_DrawnItselfLayer], F-658).
  ///
  /// 🚨UNDER ALL ELSE THE ROW PAINTS, AND WITHIN NO CUT BUT ITS OWN: [draw]
  /// is drawn beneath the row's paint, on the transform [canvas] had — so
  /// a row hands only what it draws first, and [draw] cuts itself. The
  /// cells' substrate is their row's first paint (its `CustomPaint`'s
  /// painter); a band is alone in its slot (`EngineWaveBand.layOn`).
  ///
  /// ⛔What nothing was laid for — a span cold in its store, a band the
  /// engine made no picture of — the row draws as it paints: no frame up
  /// will ever show it.
  void drawItself(Canvas canvas, void Function(Canvas canvas) draw);

  /// Tells what the row lays where the next page's turn will stand it —
  /// asked after its paint, in the quiet between held frames, where the
  /// screen lays that page ahead ([TimelineGridScreenHost
  /// .layTheNextPageAhead]): null where it cannot say yet.
  void laysAhead(TimelineGridScreenAhead? Function() ahead);
}

/// A slot on no screen that a test paints a row through by hand
/// ([TimelineGridScreenSlot.debugSlot]).
abstract interface class TimelineGridScreenDebugSlot {
  /// Paints a row through the slot — [paint] paints it — as a paint of the
  /// slot does, letting go of what it laid before: answers what it lays
  /// now, held till it paints again or [letGo].
  List<TimelineGridScreenTile> paintThrough(void Function() paint);

  /// What the row, at its last paint, said it lays where its next page's
  /// turn stands it ([TimelineGridScreenLaying.laysAhead]) — asked now.
  TimelineGridScreenAhead? get debugSaidAhead;

  /// How many drawings the row's last paint handed the slot to draw itself
  /// ([TimelineGridScreenLaying.drawItself]) — on this slot, drawn as it
  /// painted, as a screen's are where its scene shows them.
  int get debugDrawsHanded;

  /// Lets go of what the row laid.
  void letGo();
}

class _RenderGridScreenSlot extends RenderProxyBox
    implements TimelineGridScreenLaying, TimelineGridScreenDebugSlot {
  _RenderGridScreenSlot(this._screen, this._clip, {bool debugShownUp = true})
    : _debugShownUp = debugShownUp;

  /// What a slot on no screen answers of the frame up
  /// ([TimelineGridScreenSlot.debugSlot]).
  final bool _debugShownUp;

  /// The slot whose row is painting.
  static _RenderGridScreenSlot? _painting;

  _GridScreen? _screen;
  TimelineGridScreenClip? _clip;

  /// A clip that moves lays its row's tiles again — as the row's own
  /// clip ([ClipPath]) clips again.
  void _clipBy(TimelineGridScreenClip? clip) {
    final was = _clip;
    if (identical(clip, was)) {
      return;
    }
    if (attached) {
      rebindListener(was, clip, markNeedsPaint);
    }
    _clip = clip;
    if (clip == null ||
        was == null ||
        clip.runtimeType != was.runtimeType ||
        clip.shouldReclip(was)) {
      markNeedsPaint();
    }
  }

  void _showOn(_GridScreen? screen) {
    if (identical(screen, _screen)) {
      return;
    }
    if (attached) {
      _leave();
      screen?.slotCame(this);
    }
    _screen = screen;
    markNeedsPaint();
  }

  /// What the row laid in its last paint.
  final List<TimelineGridScreenTile> _laid = [];

  /// What the row's last paint laid, each on the screen's box, and the lay
  /// of the screen it was first laid with there: on the frame up once that
  /// lay is ([_layUp]).
  List<_LaidOnTheBox> _laidSince = [];

  /// Whether the row's last paint laid what the frame up does not show —
  /// and so drew it itself as well, till a frame up does.
  bool _drawsWhatIsNotUp = false;

  /// Whether the row's last paint laid its tiles on the screen: the answer
  /// it was given as it painted ([_GridScreen._answers]) — false till it
  /// has painted on a screen that shows.
  bool _lays = false;

  /// Where the row stood on the screen's box when the screen last laid its
  /// tiles ([_RenderGridScreen._layAt]), asked of it as every frame's scene
  /// is built ([_RenderGridScreen._aRowMoved]).
  Matrix4? _standing;

  /// Where the row's frames stand on the screen's box, as its last paint
  /// said ([framesStand]) — null where it said nothing.
  TimelineGridScreenFrames? _frames;

  /// What each lay of the screen laid of the row, on the box — kept from
  /// the frame up's on ([_laidIn]): what a frame up shown stretched shows
  /// of it ([_upShowsStretched]).
  final Map<int, List<_LaidOnTheBox>> _laidBy = {};

  /// [parts] are what the screen's lay [number] laid of the row.
  void _laidIn(int number, List<_LaidOnTheBox> parts) {
    final up = _screen?._layUp ?? 0;
    _laidBy
      ..removeWhere((lay, _) => lay < up)
      ..[number] = parts;
  }

  /// How the frame up showed what the row's last paint found up — by what
  /// stretch, none where as laid — and the lay that shows all that paint
  /// laid: null where it found none of it up ([_RenderGridScreen
  /// ._stretchShown]).
  ({_Stretch? by, int lay, int before})? _foundUpBy;

  /// The stretch the frame up is shown by in the paint under way, taken
  /// once a paint that lays ([_GridScreen._stretchOf]).
  ({_Stretch? by})? _stretchThisPaint;

  /// How the screen's box stands in the view in the paint under way,
  /// taken once a paint that lays ([_RenderGridScreen._upHolds]).
  _Seen? _seen;

  @override
  bool get isRepaintBoundary => true;

  // A slot that comes paints, and so does one that comes back — what it
  // laid was let go as it went ([detach]). ↩️Left to its layout: a slot moved
  // to another parent with the constraints it had is not laid out again, and
  // showed nothing (타임라인/콘티 리뷰 2026-11-09 H).
  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _screen?.slotCame(this);
    _clip?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  void detach() {
    _clip?.removeListener(markNeedsPaint);
    _leave();
    _letGo();
    super.detach();
  }

  /// Lets go of what the row laid.
  void _letGo() {
    for (final (:picture, from: _, onto: _) in _laid) {
      picture.letGo();
    }
    _laid.clear();
    _drawnItself.clear();
    _drawnItselfTill = null;
    _drawingItself = null;
  }

  void _leave() {
    final screen = _screen;
    _lays = false;
    // Laid on that screen, by its count: on another, or back on it, the
    // row's parts are laid anew.
    _laidSince = [];
    _laidBy.clear();
    _frames = null;
    screen?._unheld.remove(this);
    screen?._aheadUp.remove(this);
    if (screen != null && screen._slots.remove(this)) {
      screen._rowChanged();
    }
  }

  /// The rects of [_clip] in the paint under way: asked once a paint that
  /// lays, not once a tile (타임라인/콘티 리뷰 2026-11-09 I).
  List<Rect>? _clipRects;

  @override
  bool lay(TimelineGridScreenTile tile) {
    final rects = _clipRects ??= _clip?.rectsIn(size);
    final parts = rects == null
        ? [tile]
        : [for (final rect in rects) ?_within(tile, rect)];
    final up = _isUp(tile, parts);
    for (final part in parts) {
      part.picture.hold();
      _laid.add(part);
      if (!up) {
        _drawnItself.add(part.onto);
      }
    }
    return up;
  }

  @override
  void framesStand(TimelineGridScreenFrames frames) {
    final box = _screen?._box;
    if (box == null) {
      return;
    }
    final toTheBox = _toTheBox ??= getTransformTo(box);
    final (:axis, :zero, :extent) = frames;
    double onTheBox(double along) => partAlong(
      axis,
      MatrixUtils.transformPoint(
        toTheBox,
        offsetAlong(axis, along: along, across: 0),
      ),
    );
    final from = onTheBox(zero);
    _frames = (axis: axis, zero: from, extent: onTheBox(zero + extent) - from);
  }

  /// What of the row its last paint drew itself over what it laid — the
  /// parts the frame up did not show ([lay]), in the row's own pixels: the
  /// frame up is not shown under them ([_RenderGridScreen._shownPart]).
  final List<Rect> _drawnItself = [];

  /// The lay whose frame up shows all the row's last paint laid — the one
  /// to come as it painted — where that paint drew some of it itself
  /// ([_drawsWhatIsNotUp]); null where it drew none of it.
  int? _drawnItselfTill;

  /// What the row's paint under way, or its last, draws itself of what it
  /// laid ([drawItself]) — under its paint ([paint]); null where it draws
  /// none of it.
  _DrawnItselfLayer? _drawingItself;

  @override
  void drawItself(Canvas canvas, void Function(Canvas canvas) draw) {
    assert(
      _drawsWhatIsNotUp,
      'what a row draws itself here is what it laid and the frame up does '
      'not show — what nothing was laid for, it paints as it paints: no '
      'frame up will ever show it, and this drawing goes once one does',
    );
    final drawing = _drawingItself;
    if (drawing == null) {
      // A slot on no screen, a test's ([TimelineGridScreenSlot.debugSlot]):
      // no scene is built to draw it in.
      debugDrawsHanded += 1;
      draw(canvas);
      return;
    }
    drawing._draws.add((transform: canvas.getTransform(), draw: draw));
  }

  /// The frame up shows all the row's last paint laid ([_showsUp]): what it
  /// drew itself of it goes — as a paint again leaves it, asking nothing
  /// and laying nothing again.
  void _keepItAsUp() {
    _drawingItself?.remove();
    _drawingItself = null;
    _drawnItself.clear();
    _drawsWhatIsNotUp = false;
    _drawnItselfTill = null;
  }

  /// Whether the frame up shows all the row's last paint laid, which drew
  /// some of it itself: the scene shows none of what it drew itself
  /// ([_DrawnItselfLayer]) — up in the very frame that laid it, where the
  /// GPU finished it within [_RenderGridScreen.upWithin].
  bool get _showsUp {
    final till = _drawnItselfTill;
    final up = _screen?._layUp;
    return till != null && up != null && up >= till;
  }

  /// What of the row the scene shows its last paint drew itself
  /// ([_drawnItself]) — none once the frame up shows it all ([_showsUp]).
  List<Rect> get _drawnItselfShown => _showsUp ? const [] : _drawnItself;

  /// Whether the frame up shows [tile], laid as [parts] — where the frame
  /// is shown as laid, laid there since a lay it shows; where it is shown
  /// stretched, the picture it laid stretched to where the row lays it now
  /// ([_upShowsStretched]) — and the frame up, as shown, has what the view
  /// shows of them. A slot on no screen answers as a test made it
  /// ([TimelineGridScreenSlot.debugSlot]).
  bool _isUp(TimelineGridScreenTile tile, List<TimelineGridScreenTile> parts) {
    final screen = _screen;
    if (screen == null) {
      _drawsWhatIsNotUp |= !_debugShownUp;
      return _debugShownUp;
    }
    final since = _sinceLaid(tile, screen);
    final up = screen._up;
    final box = screen._box;
    var shows = false;
    if (up != null && box != null) {
      final (:by) = _stretchThisPaint ??= (
        by: screen._stretchOf(up, now: _frames),
      );
      final toTheBox = _toTheBox ??= getTransformTo(box);
      final onTheBox = [
        for (final part in parts)
          MatrixUtils.transformRect(toTheBox, part.onto),
      ];
      // And laid where it holds them as they stand now: a lay since which
      // the row was not on its pixels.
      shows =
          (by == null
              ? up.lay >= since
              : _upShowsStretched(parts, onTheBox, by, up.lay)) &&
          _RenderGridScreen._upHolds(
            _seen ??= box._seen(),
            _stretched(by, up.at),
            onTheBox,
          );
      if (shows) {
        _foundUpBy ??= (by: by, lay: up.lay, before: screen._laysMade + 1);
      }
    }
    if (!shows) {
      _drawsWhatIsNotUp = true;
    }
    return shows;
  }

  /// Whether the frame up laid [lay], shown stretched by [stretch], shows
  /// each of [parts] where the row lays it on the box now — [onTheBox].
  bool _upShowsStretched(
    List<TimelineGridScreenTile> parts,
    List<Rect> onTheBox,
    _Stretch stretch,
    int lay,
  ) {
    final laid = _laidBy[lay];
    if (laid == null) {
      return false;
    }
    for (var at = 0; at < parts.length; at += 1) {
      if (!_showsStretched(laid, parts[at], onTheBox[at], stretch)) {
        return false;
      }
    }
    return true;
  }

  /// 🚨ⓒ (관제 12-08 18:0x, F-658): A PART IS UP WHERE THE FRAME UP,
  /// STRETCHED, SHOWS ITS PICTURE WITHIN A PIXEL OF WHERE THE ROW LAYS IT —
  /// every point of what the row lays from the picture, laid there from the
  /// same picture ([laid], on the box), the two within [_shownStretchedWithin]
  /// of each other along the axis and alike across it. Past it the row draws
  /// that part itself: an edge a stretch moves further than the frame law's
  /// rounding, a part of the picture the frame up laid elsewhere or not at
  /// all — the edges a step out leaves bare.
  static bool _showsStretched(
    List<_LaidOnTheBox> laid,
    TimelineGridScreenTile part,
    Rect onTheBox,
    _Stretch stretch,
  ) {
    final axis = stretch.axis;
    final (from, to) = (startAlong(axis, part.from), endAlong(axis, part.from));
    final (start, end) = (startAlong(axis, onTheBox), endAlong(axis, onTheBox));
    if (to <= from || end <= start) {
      return false;
    }
    // Where the row lays a point of the picture, along the axis.
    double rowAt(double at) =>
        start + (at - from) * (end - start) / (to - from);
    double startOf(_LaidOnTheBox was) => startAlong(axis, was.onTheBox);
    final over = [
      for (final was in laid)
        if (identical(was.picture, part.picture) &&
            _alikeAcross(axis, was.from, part.from) &&
            _alikeAcross(axis, was.onTheBox, onTheBox))
          was,
    ]..sort((a, b) => startOf(a).compareTo(startOf(b)));
    const within = _shownStretchedWithin;
    var shown = start;
    for (final was in over) {
      final (wasFrom, wasTo) = (
        startAlong(axis, was.from),
        endAlong(axis, was.from),
      );
      final (wasStart, wasEnd) = (
        _stretchedAlong(stretch, startAlong(axis, was.onTheBox)),
        _stretchedAlong(stretch, endAlong(axis, was.onTheBox)),
      );
      if (wasTo <= wasFrom || wasEnd <= shown + within) {
        continue;
      }
      if (wasStart >= end - within) {
        break;
      }
      if (wasStart > shown + within) {
        return false;
      }
      // Where the frame up, stretched, shows a point of the picture.
      double upAt(double at) =>
          wasStart + (at - wasFrom) * (wasEnd - wasStart) / (wasTo - wasFrom);
      final (lo, hi) = (math.max(from, wasFrom), math.min(to, wasTo));
      if (hi <= lo ||
          (upAt(lo) - rowAt(lo)).abs() > within ||
          (upAt(hi) - rowAt(hi)).abs() > within) {
        return false;
      }
      shown = wasEnd;
    }
    return shown >= end - within;
  }

  /// A pixel of the box's: ⓒ ⑴ — a tile's ends, stretched, within it of
  /// where the frame law lays them, or the row draws the tile itself. Its
  /// inner edges stand within the law's own rounding of their boundaries
  /// ([_GridScreen._stretchOf]).
  static const double _shownStretchedWithin = 1;

  /// Whether [a] and [b] stand alike across [axis] — within a hair, as a
  /// transform to the box lands.
  static bool _alikeAcross(Axis axis, Rect a, Rect b) =>
      (startAcross(axis, a) - startAcross(axis, b)).abs() < 1e-6 &&
      (endAcross(axis, a) - endAcross(axis, b)).abs() < 1e-6;

  /// The lay of [screen] that [tile] was first laid with where it stands on
  /// the screen's box — by this paint, or the one before — or the lay to
  /// come where neither laid it there.
  int _sinceLaid(TimelineGridScreenTile tile, _GridScreen screen) {
    final onTheBox = MatrixUtils.transformRect(
      _toTheBox ??= getTransformTo(screen._box),
      tile.onto,
    );
    for (final laid in _laidSince) {
      if (_isLaid(laid, tile, onTheBox)) {
        return laid.since;
      }
    }
    var since = screen._laysMade + 1;
    // Of the frame laid ahead first: up since the turn put it up.
    final ahead = screen._aheadUp[this]?.tiles ?? const <_LaidOnTheBox>[];
    for (final laid in [...ahead, ..._laidBefore]) {
      if (_isLaid(laid, tile, onTheBox)) {
        since = laid.since;
        break;
      }
    }
    _laidSince.add((
      picture: tile.picture,
      from: tile.from,
      onTheBox: onTheBox,
      since: since,
    ));
    return since;
  }

  /// Whether [laid] is [tile] standing [onTheBox]: the same picture, the
  /// same part of it, at the same place on the screen's box.
  ///
  /// ON THE BOX, not on the row: a frame up stands at the box's place, and
  /// a scroll that crosses into another window of frames lays the row's box
  /// elsewhere and its cells where they stood
  /// (`TimelineFrameGeometry.windowedAt`) — taken as something else, every
  /// crossing would draw a frame of every row's cells. Within a hair: the
  /// window's origin is taken off the cells and added back, which is not
  /// exact for every origin — the hair
  /// `TimelineFrameGeometry.laysPiecesOutAs` tells the same by.
  static bool _isLaid(
    _LaidOnTheBox laid,
    TimelineGridScreenTile tile,
    Rect onTheBox,
  ) {
    final at = laid.onTheBox;
    return identical(laid.picture, tile.picture) &&
        laid.from == tile.from &&
        (at.left - onTheBox.left).abs() < 1e-6 &&
        (at.top - onTheBox.top).abs() < 1e-6 &&
        (at.right - onTheBox.right).abs() < 1e-6 &&
        (at.bottom - onTheBox.bottom).abs() < 1e-6;
  }

  /// [_laidSince] as the paint before this one left it.
  List<_LaidOnTheBox> _laidBefore = const [];

  /// How the row stands on the screen's box in the paint under way: taken
  /// once a paint that lays, as the clip's rects are ([_clipRects]).
  Matrix4? _toTheBox;

  /// What of [tile] lies within [rect] of the row: that part of its
  /// picture onto that part of the row — null where none does.
  static TimelineGridScreenTile? _within(
    TimelineGridScreenTile tile,
    Rect rect,
  ) {
    final (:picture, :from, :onto) = tile;
    final part = onto.intersect(rect);
    if (part.width <= 0 || part.height <= 0) {
      return null;
    }
    double x(double at) =>
        from.left + (at - onto.left) * from.width / onto.width;
    double y(double at) =>
        from.top + (at - onto.top) * from.height / onto.height;
    return (
      picture: picture,
      from: Rect.fromLTRB(
        x(part.left),
        y(part.top),
        x(part.right),
        y(part.bottom),
      ),
      onto: part,
    );
  }

  /// 🗣️a-block-edge-hover-jumps-its-pictures-near-the-cursor-Q3 (유저
  /// 2026-12-04, 「(가) 상한까지만 기다린다」): WHAT A ROW DRAWS ITSELF OF
  /// WHAT IT LAID LIES UNDER ITS PAINT ([drawItself]), and the scene shows
  /// it where the frame up does not show all it laid as it is built
  /// ([_DrawnItselfLayer]): the row paints before the screen lays what it
  /// laid ([_RenderGridScreen._composited]), so whether that lay is up in
  /// this frame is not known as it paints. Laid first, as what is drawn
  /// first: whether the row hands it anything is known once it has painted.
  /// ↩️Painted twice — as drawn, and as the frame up shows it — till F-658
  /// (its layer says why).
  @override
  void paint(PaintingContext context, Offset offset) {
    final drawing = _DrawnItselfLayer(this, offset & size);
    context.addLayer(drawing);
    _paintRow(() => super.paint(context, offset), drawingItself: drawing);
    if (_drawnItselfTill == null || drawing._draws.isEmpty) {
      drawing.remove();
      _drawingItself = null;
    }
  }

  /// The row under the slot painted by [paint], laying its tiles here, and
  /// what it draws itself of them on [drawingItself] where it is painted
  /// into a scene. What it laid before is let go, and what it asked of the
  /// engine is handed over as it is done ([AppGpuGridBatch.handOver]).
  void _paintRow(void Function() paint, {_DrawnItselfLayer? drawingItself}) {
    _letGo();
    _drawingItself = drawingItself;
    debugDrawsHanded = 0;
    _clipRects = null;
    _toTheBox = null;
    _seen = null;
    _stretchThisPaint = null;
    _foundUpBy = null;
    _frames = null;
    _laidBefore = _laidSince;
    _laidSince = [];
    _drawsWhatIsNotUp = false;
    final screen = _screen;
    screen?._rowChanged();
    _lays = screen?._answers(this) ?? false;
    _aheadOf = null;
    final outer = _painting;
    _painting = this;
    try {
      paint();
    } finally {
      _painting = outer;
    }
    AppGpuGridBatch.handOver();
    if (screen?._aheadUp.remove(this) case final ahead? when _lays) {
      _hideWhatTheFrameAheadHeldBeside(ahead.parts, screen!);
    }
    if (_drawsWhatIsNotUp && _lays && screen != null) {
      _drawnItselfTill = screen._laysMade + 1;
    }
  }

  /// What the row says it lays where the next page's turn stands it
  /// ([laysAhead]), told by its last paint.
  TimelineGridScreenAhead? Function()? _aheadOf;

  @override
  void laysAhead(TimelineGridScreenAhead? Function() ahead) =>
      _aheadOf = ahead;

  /// 🚨WHAT THE FRAME LAID AHEAD HOLDS OF THE ROW AND THE ROW DID NOT LAY
  /// AGAIN, THE FRAME UP DOES NOT SHOW ([_RenderGridScreen._shownPart]): it
  /// was laid of the row as it stood before the turn, and a part of it the
  /// row lays otherwise now — an edit, a clip moved — would stand where the
  /// row has nothing, or something else.
  void _hideWhatTheFrameAheadHeldBeside(
    List<_LaidOnTheBox> parts,
    _GridScreen screen,
  ) {
    final toTheBox = _toTheBox ?? getTransformTo(screen._box);
    final laid = <TimelineGridScreenTile>[
      for (final part in _laid)
        (
          picture: part.picture,
          from: part.from,
          onto: MatrixUtils.transformRect(toTheBox, part.onto),
        ),
    ];
    Matrix4? fromTheBox;
    for (final part in parts) {
      if (laid.any((again) => _isLaid(part, again, again.onto))) {
        continue;
      }
      fromTheBox ??= Matrix4.tryInvert(toTheBox);
      if (fromTheBox == null) {
        return;
      }
      _drawnItself.add(MatrixUtils.transformRect(fromTheBox, part.onTheBox));
      _drawsWhatIsNotUp = true;
    }
  }

  @override
  List<TimelineGridScreenTile> paintThrough(void Function() paint) {
    final outer = TimelineGridScreenSlot._debugLaying;
    TimelineGridScreenSlot._debugLaying = this;
    try {
      _paintRow(paint);
    } finally {
      TimelineGridScreenSlot._debugLaying = outer;
    }
    return [..._laid];
  }

  @override
  TimelineGridScreenAhead? get debugSaidAhead => _aheadOf?.call();

  @override
  int debugDrawsHanded = 0;

  @override
  void letGo() => _letGo();
}
