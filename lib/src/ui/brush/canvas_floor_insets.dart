import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';

import '../../models/pasteboard_bounds.dart';
import '../canvas/canvas_capsule.dart' show CanvasCapsule;
import 'canvas_view_commands.dart';

/// One rail column's vertical extent, in the floor's own coordinates.
typedef CanvasFloorBand = ({double top, double bottom});

/// THE SIDE COLUMNS LYING ON THE FLOOR, as what floats beside them asks: how
/// far in from the two sides it stands ([sides]).
///
/// ★One law for all of it (유저, R4 2026-08-08: 「가로스크롤바나 알약은 그냥
/// 양옆에서 펼치든말든 중앙에 두고싶어」): a column opening moves nothing it
/// does not cover, and what it would cover stands past it.
///
/// 🐛(card the-view-pill-goes-under-the-side-panels-on-a-narrow-window,
/// 2026-12-26) The brush's bar and the vertical scrollbar each asked this in
/// their own words, and the view pill, the scrollbar across and the warning
/// asked nothing: in half a tablet's screen the pill's ends lay under the
/// panels on either side.
@immutable
class CanvasSideRails {
  const CanvasSideRails({
    this.cover = EdgeInsets.zero,
    this.left,
    this.right,
  });

  static const CanvasSideRails none = CanvasSideRails();

  /// See [CanvasFloorInsets.insets].
  final EdgeInsets cover;

  /// WHERE down its side each column is, for a rail panel keeps the height it
  /// was left at: an open rail covers a band and not an edge. Stepping aside
  /// for the whole edge is what made the vertical scrollbar drift inward
  /// beside a short panel that was nowhere near it (유저, R3 #5).
  final CanvasFloorBand? left;
  final CanvasFloorBand? right;

  /// How far in from the floor's two sides a thing standing from [top] to
  /// [bottom] keeps: the margin off the side, or off the column that is
  /// beside it — and [clear] of what stands on the edges.
  EdgeInsets sides({
    required double top,
    required double bottom,
    EdgeInsets clear = EdgeInsets.zero,
  }) {
    double side(CanvasFloorBand? band, double cover, double clear) {
      final beside = band != null && band.bottom > top && band.top < bottom;
      return math.max((beside ? cover : 0) + CanvasCapsule.margin, clear);
    }

    return EdgeInsets.only(
      left: side(left, cover.left, clear.left),
      right: side(right, cover.right, clear.right),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CanvasSideRails &&
      other.cover == cover &&
      other.left == left &&
      other.right == right;

  @override
  int get hashCode => Object.hash(cover, left, right);
}

/// Where a thing [length] long starts that holds the middle of an edge [run]
/// long: there, or as near it as [sides] leave — at their left one where
/// they leave less than its length.
double middleBetween(
  EdgeInsets sides, {
  required double run,
  required double length,
}) => math.max(
  sides.left,
  math.min((run - length) / 2, run - sides.right - length),
);

/// An edge of the canvas.
enum CanvasEdge {
  left,
  right,
  top,
  bottom;

  /// Whether what stands on it stands up along it.
  bool get upright => this == left || this == right;
}

/// What stands on an [edge] of the canvas's floor, where it stands
/// ([CanvasFloorInsets.edgePills]) — the brush's values on the drawing
/// (I-34), the verbs that act on what is selected (I-228), and the strips'
/// own pills where they lie on the canvas (`StripGround`).
///
/// ★Seated before anything is laid out ([rect], `BrushBarGround.rectOf`),
/// for framing is read before the layout: whatever panel lies on the floor
/// stands it in the one place, and frames its first frame by it (F-607).
/// ↩️Each panel seated it as it was laid out and told the floor which side
/// of the rail it had stood on.
///
/// 🗣️the-brush-values-pill-stands-anywhere-Q1 (유저 2026-12-24): 「스크롤바나
/// 다른 알약이랑 겹치면 그거보다 패널쪽으로 파고들어서 오른쪽세로스크롤바로
/// 얘기하면 세로스크롤바/브러시바 가 되도록」 — so it keeps the edge, and what
/// it would lie over steps in past it ([CanvasEdgePills.clearOf]).
///
/// The same place round the same widget is the same pill: a floor built
/// again with what it had tells the panel lying there nothing new.
class CanvasEdgePill {
  const CanvasEdgePill({
    required this.name,
    required this.edge,
    required this.rect,
    required this.floor,
    required this.child,
  });

  /// Which pill it is, whatever else comes to stand on the floor or goes.
  final String name;

  final CanvasEdge edge;

  /// Where it stands on a floor of [floor] size.
  final Rect rect;
  final Size floor;

  /// What stands there — null for what the floor's own panel does not draw:
  /// a strip's pills, which the workspace lays over it.
  final Widget? child;

  static const double _margin = CanvasCapsule.margin;

  /// The band it takes of its edge: itself and the margin past it, from the
  /// floor's edge in — the one side of these insets that is not zero.
  EdgeInsets get band => _bandTo(_margin);

  /// [band], with [apart] past it.
  EdgeInsets _bandTo(double apart) => switch (edge) {
    CanvasEdge.left => EdgeInsets.only(left: rect.right + apart),
    CanvasEdge.right => EdgeInsets.only(
      right: floor.width - rect.left + apart,
    ),
    CanvasEdge.top => EdgeInsets.only(top: rect.bottom + apart),
    CanvasEdge.bottom => EdgeInsets.only(
      bottom: floor.height - rect.top + apart,
    ),
  };

  /// How far in from the floor's edges a thing that would stand at [thing]
  /// stands to be [apart] from it: past it where the two meet, nothing where
  /// they do not.
  ///
  /// ⚠️Half a pixel short of [apart]: a thing standing exactly that far
  /// away is clear, whatever its place was rounded to.
  EdgeInsets _clearOf(Rect thing, double apart) =>
      thing.inflate(apart - 0.5).overlaps(rect)
      ? _bandTo(apart)
      : EdgeInsets.zero;

  /// The pill for the box of its [rect]: an edge shorter than the pill gets
  /// the whole pill, smaller — never one that overflows, and never one
  /// missing a control: the page strip's law on this edge, and the page
  /// turner's under the bars. Null with no [child].
  Widget? get fitted => switch (child) {
    final child? => FittedBox(fit: BoxFit.scaleDown, child: child),
    null => null,
  };

  @override
  bool operator ==(Object other) =>
      other is CanvasEdgePill &&
      other.name == name &&
      other.edge == edge &&
      other.rect == rect &&
      other.floor == floor &&
      other.child == child;

  @override
  int get hashCode => Object.hash(name, edge, rect, floor, child);
}

/// Everything that stands on the canvas's edges, from the edges in: the one
/// told first keeps its edge, and whatever would lie on it steps in past it
/// — the next one here as the scrollbars and the view pill do.
///
/// 🗣️I-228 (유저 2026-12-24): 「브러시 바나 스크롤바랑 겹치면 그보다 더 바깥쪽
/// (패널쪽)이 되게」 — so from a panel out: the shared pill, the brush's bar,
/// the scrollbar.
///
/// 🗣️F-750 (유저 2026-12-26): 「띠 없음이면 막는게 없으면 공간 다 쓰게.」 —
/// and before them all the strips' own pills where they lie on the canvas:
/// what would lie on one steps in past it, and beside none of them has the
/// whole edge. ↩️The width of a strip was kept from everything, down the
/// whole of each side.
class CanvasEdgePills {
  const CanvasEdgePills(this.standing);

  static const CanvasEdgePills none = CanvasEdgePills([]);

  final List<CanvasEdgePill> standing;

  static const double _margin = CanvasCapsule.margin;

  /// These, and [pill] after them where there is one.
  CanvasEdgePills and(CanvasEdgePill? pill) =>
      pill == null ? this : CanvasEdgePills([...standing, pill]);

  /// How deep of each edge they stand, together ([CanvasEdgePill.band]).
  EdgeInsets get band =>
      standing.fold(EdgeInsets.zero, (deep, pill) => _deeper(deep, pill.band));

  /// How far in from the floor's edges a thing stands to be [apart] from
  /// them all, [placed] being where it stands that far in — asked again of
  /// where it stepped to, for stepping past one may bring it onto another.
  ///
  /// And no further in than that takes: what it stepped in from an edge is
  /// given back where the steps it took after leave no need of it — each
  /// edge asked once, so it ends. ↩️A right panel that came down past the
  /// corner's one button still stood aside from it (F-750: 「막는게 없으면
  /// 공간 다 쓰게」).
  EdgeInsets clearOf(
    Rect Function(EdgeInsets clear) placed, {
    double apart = _margin,
  }) {
    var clear = EdgeInsets.zero;
    for (var step = 0; step < standing.length; step += 1) {
      for (final pill in standing) {
        clear = _deeper(clear, pill._clearOf(placed(clear), apart));
      }
    }
    for (final edge in CanvasEdge.values) {
      final less = _without(edge, clear);
      if (less != clear &&
          standing.every(
            (pill) => pill._clearOf(placed(less), apart) == EdgeInsets.zero,
          )) {
        clear = less;
      }
    }
    return clear;
  }

  static EdgeInsets _without(CanvasEdge edge, EdgeInsets clear) =>
      switch (edge) {
        CanvasEdge.left => clear.copyWith(left: 0),
        CanvasEdge.right => clear.copyWith(right: 0),
        CanvasEdge.top => clear.copyWith(top: 0),
        CanvasEdge.bottom => clear.copyWith(bottom: 0),
      };

  /// Where a thing [height] tall stands that would stand [own] in from the
  /// floor's sides and up from its bottom: there, and further in where it
  /// would lie on one of these.
  EdgeInsets seat(EdgeInsets own, double height) {
    final floor = standing.firstOrNull?.floor;
    if (floor == null) {
      return own;
    }
    final clear = clearOf((clear) {
      final at = _deeper(own, clear);
      final foot = floor.height - at.bottom;
      return Rect.fromLTRB(at.left, foot - height, floor.width - at.right, foot);
    });
    return _deeper(own, clear).copyWith(top: 0);
  }

  /// What lies on the floor's bottom edge under a transport, past what
  /// covers that edge: the collapsed row, or what stands there over it.
  double underTransport({
    required EdgeInsets cover,
    required EdgeInsets overlay,
  }) => math.max(overlay.bottom, band.bottom - _margin - cover.bottom);

  /// How far down the floor the view pill's band starts: under what covers
  /// the top edge and what lies over it there, the collapsed row, and under
  /// what stands on it where the pill stands [below] that.
  double overViewPill({
    required EdgeInsets cover,
    required EdgeInsets overlay,
    required bool below,
  }) {
    final top = cover.top + overlay.top;
    return below ? math.max(top, band.top - _margin) : top;
  }

  static EdgeInsets _deeper(EdgeInsets a, EdgeInsets b) => EdgeInsets.fromLTRB(
    math.max(a.left, b.left),
    math.max(a.top, b.top),
    math.max(a.right, b.right),
    math.max(a.bottom, b.bottom),
  );

  @override
  bool operator ==(Object other) =>
      other is CanvasEdgePills && listEquals(other.standing, standing);

  @override
  int get hashCode => Object.hashAll(standing);
}

/// How much of the canvas FLOOR is covered by the panels floating on it —
/// and what stands on its edges ([edgePills]).
///
/// The canvas is the app's bottom layer now: it fills everything but the top
/// strip and the two tool strips, and every panel — the always-open timeline,
/// a column opened from a rail — lies ON it rather than beside it. Nobody
/// shrinks the canvas any more, so nothing in the canvas's own layout can tell
/// it which of its edges are hidden.
///
/// This is that answer, published by the shell around the floor dock and read
/// by the canvas panel lying there, whichever host mounted it
/// (`BrushCanvasPanel`). Two properties make it the right shape for the job:
///
///  * A panel that is NOT on the floor — the conte in the bottom panel, a
///    timesheet in a rail column — is not under this widget at all, so it
///    reads null and keeps the arithmetic it has always had. Being the floor
///    is a question about WHERE you are, and inherited scope is exactly that
///    question.
///  * Swapping which panel lies on the floor (the top strip's canvas/viewer
///    switch) needs no wiring: the new occupant reads the same value from the
///    same place.
///
/// What to do with it is settled in [canvasVisibleRect]: the verbs that FRAME
/// the artwork deflate by these edges, the ones that describe the SURFACE do
/// not.
class CanvasFloorInsets extends InheritedWidget {
  const CanvasFloorInsets({
    super.key,
    required this.insets,
    this.strips = EdgeInsets.zero,
    this.groundGone = EdgeInsets.zero,
    this.leftRailBand,
    this.rightRailBand,
    this.overlay = EdgeInsets.zero,
    this.edgePills = CanvasEdgePills.none,
    this.viewPillBelow,
    this.viewCommands,
    required super.child,
  });

  /// The edges of the floor covered by panels floating over it.
  ///
  /// A band that is only half covered still costs the whole edge here,
  /// because framing cannot put half a picture behind a panel.
  ///
  /// The PANELS only. A panel's own capsules are added where framing reads
  /// the window (`BrushCanvasPanel._framingInsets`): the pill, the transport
  /// and the edge pills are cover there, the panbars float on the drawing.
  /// ↩️None was until 2026-09-30 — a capsule hiding a corner of the artwork
  /// was the price of not spending a strip of the screen on idle chrome.
  /// The user took that back for the pill (「판정을 알약까지 포함해서
  /// 판정」) and then for the page strip that stood on the left edge
  /// (F-346).
  final EdgeInsets insets;

  /// What the window's safe area keeps of the floor's edges, where the floor
  /// runs under it — nothing while the strips stand on a ground of their
  /// own, for the floor starts where that ends (`StripGround`). The strips'
  /// pills are among [edgePills].
  ///
  /// ★Everything that floats over the floor is laid in the box these leave,
  /// as it is laid in the whole floor beside a ground: so [insets],
  /// [rails], [overlay] and [edgePills] are all said in
  /// that box, and only the canvas itself, and what frames it, know of the
  /// floor past it.
  final EdgeInsets strips;

  /// What the floor gained at its edges as the ground went from under the
  /// strips — nothing while they have one. ⚠️Not [strips]: the pills stand
  /// further in with none (`StripGround.margin`), so the box they leave has
  /// its middle elsewhere on the screen.
  ///
  /// What one looks at is held to the middle of the box this leaves, which
  /// is where it was through the user's switch
  /// (`_CanvasPanelViewport._reanchorAfterBoxChange`).
  final EdgeInsets groundGone;

  /// See [CanvasSideRails.left] and [CanvasSideRails.right].
  final CanvasFloorBand? leftRailBand;
  final CanvasFloorBand? rightRailBand;

  /// What floats over the floor asks of the columns on it.
  CanvasSideRails get rails => CanvasSideRails(
    cover: insets,
    left: leftRailBand,
    right: rightRailBand,
  );

  /// ⑩ (user, 2026-08-12): 「캔버스 패널 가로 스크롤바가 간편 오버레이와
  /// 겹치니 스크롤바를 더 위로」.
  ///
  /// How much floats over the floor's bottom edge, or its top one under a
  /// region there, without framing the artwork — the collapsed row, which is
  /// drawn on the drawing with no ground of its own.
  ///
  /// ↩️The bottom edge's alone until 2026-12-25: with the region at the top
  /// the view pill lay on the row (the-view-pill-lies-on-the-folded-row-
  /// with-the-panel-on-top).
  ///
  /// ⚠️Deliberately NOT part of [insets]. That one deflates the window the
  /// artist looks through, and adding this to it would shift the picture
  /// every time the panel folded. A control that must not be buried asks
  /// this instead — the same distinction [rails] draws for a side
  /// column: where something IS, versus what the framing owes it.
  final EdgeInsets overlay;

  /// What stands on the edges of whichever panel lies on the floor: the
  /// brush's values (I-34, 유저 2026-10-18: 「캔버스 패널의 왼쪽 중앙 알약
  /// 만들어서 거기로 이동」), but where the workspace stands them on the top
  /// strip or not at all — and before them the shared pill of a frame panel,
  /// opened (I-228). Before those the strips' own pills, where they lie on
  /// the canvas (`StripGround`).
  ///
  /// 🗣️I-157 (유저 2026-11-04): 「배경에 있는 패널에선 다 브러시사이즈 알약
  /// 보이도록. 배경에 깔린 타임시트용지던 뭐던」 — so the floor says it, as it
  /// says its cover: the canvas, the main viewer and a canvas-base panel
  /// laid there from the top strip stand the same pill, and the same panel
  /// docked in a rail stands none. ↩️The canvas's tab handed it to its own
  /// panel, and nothing else on the floor had one.
  ///
  /// It is cover to framing, as the page strip that stood on the left edge
  /// was (F-346).
  final CanvasEdgePills edgePills;

  /// Whether the view pill stood below [edgePills] when it was last laid out
  /// on this floor (`_PanelBoxLayout`) — the floor's to keep: whichever panel
  /// lies here reads it and tells it. How wide the view pill stands is known
  /// only as it is laid out, and framing is read before that.
  ///
  /// 🗣️F-607 ② (유저 2026-11-16): 「타임시트패널 전환할때 팬이 오른쪽으로
  /// 튕기는느낌? 1프레임?」 — a panel that kept such an answer itself framed
  /// its first frame without it and stood again a frame later.
  ///
  /// Null where nothing keeps it — a floor built by hand: the panel keeps
  /// its own then (`BrushCanvasPanel`).
  final ValueNotifier<bool>? viewPillBelow;

  /// What the view keys drive — handed to whichever panel lies on this
  /// floor, which binds its presses (`CanvasViewCommands`): the canvas, the
  /// main viewer, a sheet laid there from the top strip; the same panel
  /// docked in a rail is not under this widget and takes none.
  ///
  /// 🗣️F-623 (유저 2026-11-19): 「바닥에 깔린 패널에 단축키 적용되도록 …
  /// 바닥에 깔린 타임시트패널이나 콘티패널같은데서 적용되도록」 — said once
  /// here, as [edgePills] is, so a panel laid on the floor needs no wiring.
  /// ↩️The editor's canvas was handed it down its constructors, wherever it
  /// stood, and nothing else on the floor had it.
  final CanvasViewCommands? viewCommands;

  /// The cover for the floor [context] sits on, or null when it is not the
  /// floor at all.
  static CanvasFloorInsets? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CanvasFloorInsets>();

  @override
  bool updateShouldNotify(CanvasFloorInsets oldWidget) =>
      oldWidget.insets != insets ||
      oldWidget.strips != strips ||
      oldWidget.groundGone != groundGone ||
      oldWidget.leftRailBand != leftRailBand ||
      oldWidget.rightRailBand != rightRailBand ||
      oldWidget.overlay != overlay ||
      oldWidget.edgePills != edgePills ||
      oldWidget.viewPillBelow != viewPillBelow ||
      !identical(oldWidget.viewCommands, viewCommands);
}

/// The stage's outer two surfaces, published ONCE by the shell for the
/// canvas panels that stand in the project's room.
///
/// 유저, R4 #2: 캔버스 베이스 패널들 배경색 통일하고싶어. 캔버스패널에서
/// 배경색 정하잖아. 그거 그대로 따라가게. 즉 바꾸면 바뀌게.
///
/// ↩️Reversed for those very panels on 2026-10-03 (F-272: 「그냥 검정색
/// 고정/통일」): a canvas-base panel lies on black and reads nothing here
/// (`BrushCanvasPanel.canvasBase`). The drawing floor is who this speaks to.
///
/// ⛔Deliberately NOT a parameter threaded to each host. It effectively was:
/// the drawing floor dug the values out of the session and passed them down,
/// and the timesheet, the conte, the cut envelope and the media viewer each
/// quietly took `BrushCanvasPanel`'s constant defaults instead — four canvas
/// panels sitting on hard black while the floor followed the project, and a
/// fifth would have joined them. The same lesson `CanvasPillSide` was built
/// on: when five widgets need one fact about WHERE THEY ARE, the shell says
/// it once rather than five constructors remembering to ask.
///
/// The paper is not here. It belongs to the CUT being shown, so a sheet panel
/// and the drawing floor legitimately disagree about it; these two are the
/// room the work is being done in, and there is only one room.
class CanvasStageColors extends InheritedWidget {
  const CanvasStageColors({
    super.key,
    required this.backdropArgb,
    required this.pasteboardArgb,
    this.backdropNone = false,
    this.pasteboardNone = false,
    this.pasteboardSize = PasteboardSize.three,
    this.pasteboardInUse = true,
    required super.child,
  });

  /// The floor everything lies on, beyond where the pasteboard stops.
  final int backdropArgb;

  /// The working surface around the stage — RGBA, so thinning it reveals the
  /// backdrop.
  final int pasteboardArgb;

  /// Whether each plane is ABSENT (F-114) — a checkerboard where it would
  /// be — while its colour above stays kept for the next pick.
  final bool backdropNone;
  final bool pasteboardNone;

  /// The pasteboard's size and whether it is there at all (I-109), as the
  /// project keeps them — the size stays kept while it is off, as a colour
  /// does while its plane is none.
  final PasteboardSize pasteboardSize;
  final bool pasteboardInUse;

  /// How far the pasteboard reaches past the paper — where its plane is
  /// laid, and the wall every picture on the floor stands behind.
  PasteboardReach get pasteboardReach =>
      PasteboardReach.of(size: pasteboardSize, inUse: pasteboardInUse);

  static CanvasStageColors? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CanvasStageColors>();

  @override
  bool updateShouldNotify(CanvasStageColors oldWidget) =>
      oldWidget.backdropArgb != backdropArgb ||
      oldWidget.pasteboardArgb != pasteboardArgb ||
      oldWidget.backdropNone != backdropNone ||
      oldWidget.pasteboardNone != pasteboardNone ||
      oldWidget.pasteboardSize != pasteboardSize ||
      oldWidget.pasteboardInUse != pasteboardInUse;
}

// ⛔`CanvasPillSide` is gone (유저, R3 #6). It answered "which top CORNER
// does the pill take", and the answer is now neither: 알약은 상단중앙. A
// centred pill needs no rule about which hand the strip is under, so the
// InheritedWidget that carried the answer had nothing left to say.
