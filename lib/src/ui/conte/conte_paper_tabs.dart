import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../core/point_bounds.dart' show boxRound;
import '../../models/conte/conte_page_tabs.dart';
import '../theme/app_theme.dart';
import '../widgets/hover_wash.dart';
import '../widgets/owning_axis_grip.dart';
import '../widgets/paints_within.dart';

/// A handle as it stands on screen.
typedef ConteTabShown = ({ConteTab tab, Rect at});

/// What a press on a handle does ([ContePaperTabs]).
typedef ConteTabHooks = ({
  void Function(ConteTab tab, DragDownDetails details) onTake,

  /// The hand moved, over the panel the handles are on.
  void Function(DragUpdateDetails details, RenderBox panel) onCarry,

  /// The hand is off it — having moved or not.
  VoidCallback onDrop,
});

/// THE HANDLES of the paper on screen — the cuts' and the panels'
/// ([conteTabsOf]) — in ONE layer over the pen's: what a handle does, its
/// place, the pointer over it, the hand holding it, is painted here and
/// nowhere else.
///
/// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper-Q4): 「왼쪽
/// 위아래가 슈퍼타원인 느낌 … 누르는 자리도 손잡이에 딱 맞게하고」 · 「층
/// 나눠서 곱하기로해서 살짝 반투명하게하고싶어. 호버하면 불투명하게. 이런거
/// 층 제대로 나눠야 가벼우니까」 — a pointer moving over the handles paints
/// this layer alone, never the paper: the handle under it, over the handles
/// at rest ([HoverWash]). ↩️The handles were painted again for it, in a
/// picture the dock's image holds, and the whole dock was taken again for
/// every handle a pointer came to (2027-01-02).
///
/// ⛔Black at a share of its strength, not `BlendMode.multiply`: over a
/// ground the two are the same picture for a grey, and a blend mode would
/// have to read the ground back.
///
/// ONE recogniser for them all, and it is the layer's: the handle taken
/// moves to another cell, another page, under the hand that carries it, and
/// a handle's own would go with the widget it was on.
class ContePaperTabs extends StatefulWidget {
  const ContePaperTabs({
    super.key,
    required this.tabs,
    required this.scale,
    required this.held,
    required this.hooks,
  });

  final List<ConteTabShown> tabs;

  /// The screen's pixels a point of the page takes.
  final double scale;

  /// What the hand holds — null for none.
  final ConteTabOf? held;

  final ConteTabHooks hooks;

  @override
  State<ContePaperTabs> createState() => _ContePaperTabsState();
}

class _ContePaperTabsState extends State<ContePaperTabs> {
  final ValueNotifier<ConteTabOf?> _hovered = ValueNotifier(null);

  @override
  void dispose() {
    _hovered.dispose();
    super.dispose();
  }

  void _down(DragDownDetails details) {
    if (tabAt(widget.tabs, details.localPosition) case final tab?) {
      widget.hooks.onTake(tab, details);
    }
  }

  void _carry(DragUpdateDetails details) => widget.hooks.onCarry(
    details,
    context.findRenderObject()! as RenderBox,
  );

  /// What the handle [of] wears under the pointer — while a hand carries one,
  /// none.
  Wash? _washOf(ConteTabOf of) {
    final shown = widget.held == null
        ? widget.tabs.where((shown) => shown.tab.of == of).firstOrNull
        : null;
    return shown == null
        ? null
        : (
            rect: shown.at,
            decoration: _Handle(_Handle.underThePointer, widget.scale),
          );
  }

  @override
  Widget build(BuildContext context) => PaintsWithin(
    box: widget.tabs.map((shown) => shown.at).fold(Rect.zero, boxRound),
    child: MouseRegion(
      hitTestBehavior: HitTestBehavior.deferToChild,
      cursor: widget.held == null
          ? SystemMouseCursors.grab
          : SystemMouseCursors.grabbing,
      onHover: (event) =>
          _hovered.value = tabAt(widget.tabs, event.localPosition)?.of,
      onExit: (_) => _hovered.value = null,
      child: OwningAxisGrip(
        axis: Axis.vertical,
        behavior: HitTestBehavior.deferToChild,
        configure: (recognizer) => recognizer
          ..onDown = _down
          ..onUpdate = _carry
          ..onEnd = ((_) => widget.hooks.onDrop())
          ..onCancel = widget.hooks.onDrop,
        child: CustomPaint(
          size: Size.infinite,
          painter: _TabsPainter(
            tabs: widget.tabs,
            scale: widget.scale,
            held: widget.held,
            accent: AppColors.accent,
          ),
          child: HoverWash<ConteTabOf>(hover: _hovered, washOf: _washOf),
        ),
      ),
    ),
  );
}

/// The handle of [tabs] at [position] — the visible one and no wider.
ConteTab? tabAt(List<ConteTabShown> tabs, Offset position) => tabs
    .where((shown) => shown.at.contains(position))
    .firstOrNull
    ?.tab;

/// A handle's plate and the two bars on it.
typedef _Coat = ({Color plate, Color bars});

/// A handle in its [coat], in the box it is laid in, at [scale] of the
/// screen's pixels a point of the page.
@immutable
class _Handle extends Decoration {
  const _Handle(this.coat, this.scale);

  final _Coat coat;
  final double scale;

  static const _Coat resting = (
    plate: Color(0x26000000),
    bars: Color(0x80000000),
  );

  /// Opaque: laid over the handle at rest, none of that shows.
  static const _Coat underThePointer = (
    plate: Color(0xFFC3CBD1),
    bars: Color(0xFF4C555D),
  );

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _HandlePainter(this);

  @override
  bool operator ==(Object other) =>
      other is _Handle && other.coat == coat && other.scale == scale;

  @override
  int get hashCode => Object.hash(coat, scale);
}

class _HandlePainter extends BoxPainter {
  _HandlePainter(this._handle);

  final _Handle _handle;

  /// The corner of the plate, and its two bars: how wide, how thick and how
  /// far apart — in the page's points.
  static const double _corner = 7;
  static const Size _bar = Size(4, 1);
  static const double _barsApart = 3;

  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final _Handle(:coat, :scale) = _handle;
    final at = offset & configuration.size!;
    final plate = AppShapes.containerRadius(
      BorderRadius.horizontal(left: Radius.circular(_corner * scale)),
    );
    final fill = Paint()..color = coat.plate;
    canvas.drawPath(plate.getOuterPath(at), fill);
    final off = (_bar.height + _barsApart) / 2 * scale;
    fill.color = coat.bars;
    for (final by in [-off, off]) {
      canvas.drawRect(
        Rect.fromCenter(
          center: at.center.translate(0, by),
          width: _bar.width * scale,
          height: _bar.height * scale,
        ),
        fill,
      );
    }
  }
}

/// The handles at rest, and the one a hand holds.
class _TabsPainter extends CustomPainter {
  const _TabsPainter({
    required this.tabs,
    required this.scale,
    required this.held,
    required this.accent,
  });

  final List<ConteTabShown> tabs;
  final double scale;
  final ConteTabOf? held;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final resting = _Handle(_Handle.resting, scale);
    for (final (:tab, :at) in tabs) {
      paintWash(canvas, (
        rect: at,
        decoration: tab.of == held
            ? _Handle((plate: accent, bars: Colors.white), scale)
            : resting,
      ));
    }
  }

  @override
  bool hitTest(Offset position) => tabAt(tabs, position) != null;

  @override
  bool shouldRepaint(_TabsPainter old) =>
      old.scale != scale ||
      old.held != held ||
      old.accent != accent ||
      !listEquals(old.tabs, tabs);
}
