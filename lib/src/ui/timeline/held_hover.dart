import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// How a writer of a [HeldHover] asks what stands under a pointer at a
/// GLOBAL point: from where that point is in the writer's own content, so
/// what it answers moves as that content moves under a still pointer
/// ([HeldHover.moved]).
typedef HoverStanding<T> = T? Function() Function(Offset globalPosition);

/// A HOVER A PRESS ON THE RULER HOLDS: [at] is what a hovering pointer
/// stands on — none once it leaves. A press on the ruler holds it where it
/// stood, so the drag leaves it there; let go, the pointer's next hover
/// moves it again, and a pointer that left meanwhile takes it along. A
/// press anywhere else lets it follow the hand, as a hover does. A pointer
/// that does not hover — a finger — never writes one: its press holds
/// what was there, and there was nothing.
///
/// 🗣️I-209 (유저 2026-12-09) gave the ruler this law: 「룰러 클릭시작해서
/// 드래그할때는 같이 안따라옴. 마지막 클릭했던 자리에 이 호버 텍스트표시가
/// 남아있음」. 🗣️I-211 (유저 2026-12-10): 「프레임 영역의 한 칸에도 호버시
/// 강조색칠하는건 어떻지? … 컷블록에 호버하면 썸네일의 배경의 검정부분
/// 호버색되는게 있으니 그런거 법 통일하면서?」 — so every hover of the
/// frames is this one: a grid's frame under the pointer, over its ruler or
/// its frame area (`TimelineFrameScrub.frameHover`, I-211-Q1), written by
/// the area's region ([HeldHoverRegion]) or by the strip that maps its own
/// pointer (the scrub); the cut row's hovered cut is read off it.
/// 🗣️F-701 (유저 2026-12-12): 「규칙 나눠서 룰러 드래그중엔 지금처럼
/// 강조텍스트 누른자리 멈추고, 프레임쪽 드래그(선택범위 작동)이면 호버색이랑
/// 강조텍스트 움직이도록」 — what holds it is where the press began: the
/// ruler's ([pressed]); the frame area's drag follows ([followTo]).
/// ↩️Every press of the region held it too, until then.
///
/// ⛔Its listeners are painters, never a build: a hover moves no row and no
/// panel. 🔬I-211's census: a ruler hover crossing a frame built nothing
/// and painted its writing alone; a cut block's, heard by a builder, built
/// the block's buttons again and painted 26 render objects of its row.
final class HeldHover<T extends Object> {
  /// [moves] is what moves what it stands over under a still pointer — a
  /// grid's scrolls and zoom: heard here, once for every writer, it asks
  /// again where the pointer stands ([moved]).
  ///
  /// 🔬↩️The ruler's strip and the frame area's region each heard the
  /// grid's moves and asked the one hover again, so either asking was
  /// never missed: a mutant that turned one off went unnoticed (I-211,
  /// 2026-12-10).
  HeldHover({Listenable? moves}) : _moves = moves {
    _moves?.addListener(moved);
  }

  final Listenable? _moves;

  /// What the pointer stands on; null with no hovering pointer there.
  ValueListenable<T?> get at => _at;
  final ValueNotifier<T?> _at = ValueNotifier<T?>(null);

  /// How to ask what the pointer stands on NOW — from where it is still,
  /// so a scroll, a zoom or the rows laid again under it answer anew
  /// ([moved]). None with no hovering pointer, and none from a press on
  /// the ruler until it lets go somewhere: the pointer moved meanwhile,
  /// unheard.
  T? Function()? _standing;

  /// Whether a press on the ruler is down — what holds [at] still.
  bool _pressed = false;

  /// How the writer a hovering pointer is over asks what stands under it
  /// ([HoverStanding]) — none with no hovering pointer over one. A drag
  /// is followed through it, over whichever writer it is on ([followTo]).
  HoverStanding<T>? _over;

  /// A pointer hovering at [globalPosition] over the writer that asks by
  /// [over]: [at] follows it, unless a press on the ruler holds it — and
  /// then it is not asked.
  void hoverAt(HoverStanding<T> over, Offset globalPosition) {
    _over = over;
    final standing = over(globalPosition);
    _standing = standing;
    if (!_pressed) {
      _at.value = standing();
    }
  }

  /// A press that began on the frames moved to [globalPosition]: [at]
  /// follows it as a hover does, over whichever writer it is on now —
  /// the area it began in, another, or the ruler (F-701). Off them all,
  /// or with no hovering pointer (a finger), it is nothing.
  ///
  /// 🚨Heard from the press, not the hover: a pointer with a button down
  /// hovers nothing (`MouseRegion.onHover`), and its moves go where it was
  /// pressed — the writer it is over hears it enter and leave, no more.
  void followTo(Offset globalPosition) {
    final over = _over;
    if (over != null) {
      hoverAt(over, globalPosition);
    }
  }

  /// What the pointer stands on moved under it, the pointer still: [at]
  /// asks again — a hover follows the pointer, not the pointer's last
  /// event. Held by a press, it stays where it stood.
  ///
  /// 🚨No pointer event comes of it: a scroll, a zoom or the rows laid
  /// again move the frames under a pointer that did not move, and a
  /// `MouseRegion` hears no hover then. ↩️Asked only at the pointer's
  /// events, the hovered cell rode the content away under a still pointer
  /// until the next move of the mouse.
  void moved() {
    final standing = _standing;
    if (_over != null && !_pressed && standing != null) {
      _at.value = standing();
    }
  }

  /// The hovering pointer left the writer it was over: [at] goes with it,
  /// unless a press on the ruler holds it — then it goes as the press lets
  /// go ([letGo]).
  void left() {
    _over = null;
    _standing = null;
    if (!_pressed) {
      _at.value = null;
    }
  }

  /// A press went down on the ruler: [at] stands where it stood.
  void pressed() {
    _pressed = true;
    _standing = null;
  }

  /// The press on the ruler let go, wherever it ended: [at] follows the
  /// next hover, and goes at once if the pointer is over no writer.
  void letGo() {
    _pressed = false;
    if (_over == null) {
      _at.value = null;
    }
  }

  void dispose() {
    _moves?.removeListener(moved);
    _at.dispose();
  }
}

/// Where a [HeldHover] is written from: [hover] is what [at] names where
/// the pointer hovers — region-local, null where there is nothing — and a
/// press in the region lets it follow the hand to wherever it is dragged
/// ([HeldHover.followTo], F-701).
///
/// [scrolled] is how far its content is scrolled now, so the hover asks
/// again where a still pointer stands as its moves come ([HeldHover]'s
/// `moves`) — and here, when the region is built again: the rows laid anew
/// under the pointer.
///
/// It decides nothing of where a press lands: it hears its whole box — the
/// hover and the press alike — and tells the render objects above it just
/// what its child took (`HitTestBehavior.translucent`).
///
/// ⛔No `opaque: false`. A `MouseRegion` that is not opaque tells the render
/// objects ABOVE it that nothing was hit, whatever its child took — so
/// every listener over the rows that defers to its child misses the press.
/// 🔬F-667's big rows wore it, and the rows' count of the hands in them
/// (`RowBerths.counting`) stopped hearing a press on the cells: a cut
/// switch with a hand on a row's cells kept the rows' elements (master red,
/// 2026-12-08).
///
/// ⛔Nor deferring to its child: a translucent layer on top — a press
/// layer over a row with nothing under it that is hit — takes the point
/// and tells its parents nothing was, so a region that defers hears no
/// hover there. 🔬The conte's camera row: its press layer hid the frame
/// area's hover from the region over it (I-211, 2026-12-10).
class HeldHoverRegion<K extends Object> extends StatefulWidget {
  const HeldHoverRegion({
    super.key,
    required this.hover,
    required this.at,
    this.scrolled,
    required this.child,
  });

  final HeldHover<K> hover;

  /// What stands at a point of the region, region-local — null where
  /// nothing does.
  final K? Function(Offset local) at;

  /// How far the region's content is scrolled under its viewport, now — a
  /// still pointer's region-local point moves by just this. None on a
  /// region that does not scroll.
  final Offset Function()? scrolled;

  final Widget child;

  @override
  State<HeldHoverRegion<K>> createState() => _HeldHoverRegionState<K>();
}

class _HeldHoverRegionState<K extends Object>
    extends State<HeldHoverRegion<K>> {
  @override
  void didUpdateWidget(HeldHoverRegion<K> old) {
    super.didUpdateWidget(old);
    // Built again — the rows, the frames it reads may stand elsewhere
    // under the pointer.
    widget.hover.moved();
  }

  Offset _scrolled() => widget.scrolled?.call() ?? Offset.zero;

  /// How to ask, from now on, what stands under the pointer at
  /// [globalPosition] ([HoverStanding]): from the point of this region it
  /// is still at, through the region as it is built when asked.
  K? Function() _standingAt(Offset globalPosition) {
    final box = mounted ? context.findRenderObject() as RenderBox? : null;
    if (box == null || !box.attached) {
      return () => null;
    }
    final still = box.globalToLocal(globalPosition) - _scrolled();
    return () => mounted ? widget.at(still + _scrolled()) : null;
  }

  @override
  Widget build(BuildContext context) {
    final hover = widget.hover;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerMove: (event) => hover.followTo(event.position),
      child: MouseRegion(
        hitTestBehavior: HitTestBehavior.translucent,
        onEnter: (event) => hover.hoverAt(_standingAt, event.position),
        onHover: (event) => hover.hoverAt(_standingAt, event.position),
        onExit: (_) => hover.left(),
        child: widget.child,
      ),
    );
  }
}
