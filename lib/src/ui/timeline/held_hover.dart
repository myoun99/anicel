import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// A HOVER A PRESS HOLDS: [at] is what a hovering pointer stands on — none
/// once it leaves — held where it stood while a press is down, so the drag
/// leaves it there; let go, the pointer's next hover moves it again, and a
/// pointer that left meanwhile takes it along. A pointer that does not
/// hover — a finger — never writes one: its press holds what was there,
/// and there was nothing.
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
  /// ([moved]). None with no hovering pointer, and none from a press until
  /// it lets go somewhere: the pointer moved meanwhile, unheard.
  T? Function()? _standing;

  /// Whether a press is down — what holds [at] still.
  bool _pressed = false;

  /// Whether a hovering pointer is over the hover's region.
  bool _over = false;

  /// A pointer hovering over the region, on what [standing] answers: [at]
  /// follows it, unless a press holds it — and then [standing] is not
  /// asked.
  void hoverAt(T? Function() standing) {
    _over = true;
    _standing = standing;
    if (!_pressed) {
      _at.value = standing();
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
    if (_over && !_pressed && standing != null) {
      _at.value = standing();
    }
  }

  /// The hovering pointer left the region: [at] goes with it, unless a
  /// press holds it — then it goes as the press lets go ([letGo]).
  void left() {
    _over = false;
    _standing = null;
    if (!_pressed) {
      _at.value = null;
    }
  }

  /// A press went down: [at] stands where it stood.
  void pressed() {
    _pressed = true;
    _standing = null;
  }

  /// The press let go, wherever it ended — at [standing], where it is
  /// known: [at] follows the next hover, or the next move under the
  /// pointer ([moved]), and goes at once if the pointer is no longer over
  /// the region.
  void letGo([T? Function()? standing]) {
    _pressed = false;
    _standing = standing;
    if (!_over) {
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
/// press anywhere in the region holds it (down, to up or cancel).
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

  /// How to ask, from now on, what stands under the pointer at [local]:
  /// from the point it is still at, through this region as it is built
  /// when asked.
  K? Function() _standingAt(Offset local) {
    final still = local - _scrolled();
    return () => mounted ? widget.at(still + _scrolled()) : null;
  }

  @override
  Widget build(BuildContext context) {
    final hover = widget.hover;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => hover.pressed(),
      onPointerUp: (event) => hover.letGo(_standingAt(event.localPosition)),
      onPointerCancel: (_) => hover.letGo(),
      child: MouseRegion(
        hitTestBehavior: HitTestBehavior.translucent,
        onEnter: (event) => hover.hoverAt(_standingAt(event.localPosition)),
        onHover: (event) => hover.hoverAt(_standingAt(event.localPosition)),
        onExit: (_) => hover.left(),
        child: widget.child,
      ),
    );
  }
}
