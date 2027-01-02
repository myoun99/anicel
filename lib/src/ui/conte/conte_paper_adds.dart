import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/point_bounds.dart' show boxRound;
import '../../models/canvas_point.dart';
import '../../models/canvas_viewport.dart';
import '../../models/conte/conte_page_adds.dart';
import '../../models/conte/conte_page_tabs.dart' show conteTabWidth;
import '../../models/conte/conte_sheet_layout.dart';
import '../../models/cut_id.dart';
import '../input/control_press_claim.dart';
import '../sheet/sheet_hover.dart' show SheetHoverSpot;
import '../shortcuts/editor_action_icons.dart' show editorActionIcon;
import '../shortcuts/editor_action_registry.dart' show EditorActionIds;
import '../shortcuts/editor_shortcut_scope.dart' show editorActionLabel;
import '../text/app_strings.dart';
import '../theme/app_theme.dart';
import '../widgets/app_tooltip.dart';
import '../widgets/hover_wash.dart' show HoverWash, Wash;
import '../widgets/paints_within.dart';

/// The ＋ of one page of the conte's paper: a cut's in the left margin, on
/// the line between two cuts, and a panel's at the foot of the box its cut
/// is numbered in ([conteAddsOf]).
///
/// 🗣️유저 2026-12-29: 「브러시허용켜도 +는 존재하고 조작가능」 — they lie over
/// the pen's layer, and a press begun on one is its own. They are the
/// panel's, on no print: 「물론 인쇄에는 +같은거 안나오게」.
class ContePaperAdds extends StatefulWidget {
  const ContePaperAdds({
    super.key,
    required this.page,
    required this.adds,
    required this.view,
    required this.onAddCut,
    required this.onAddPanel,
  });

  final ContePageLayout page;
  final ContePageAdds adds;

  /// Where the page stands on screen.
  final CanvasViewport view;

  /// Puts a cut after [after] — before the film's first where it is null.
  final ValueChanged<CutId?> onAddCut;
  final ValueChanged<CutId> onAddPanel;

  /// The circle, in the page's points.
  static const double _circle = 18;

  /// Where the margin a cut's ＋ stands in ends: the handles beside the
  /// numbers' boxes and the pictures are given their own width
  /// ([conteTabWidth]), so no ＋ lies over one.
  double get _marginEnd => page.metrics.marginX - conteTabWidth;

  /// Every ＋ of the page, by its name.
  Map<String, _Add> _standing() {
    final m = page.metrics;
    final zoom = view.zoom;
    final tall = m.rowHeight * conteEndShare * zoom;
    return {
      for (final (:after, :y) in adds.cuts)
        'conte-add-cut-after-${after ?? ''}': (
          label: editorActionLabel(EditorActionIds.cutNew),
          place: _across(0, _marginEnd, y).inflateDown(tall),
          reach: (m.bodyRight - _marginEnd / 2) * zoom,
          onPressed: () => onAddCut(after == null ? null : CutId(after)),
        ),
      for (final band in adds.panels)
        'conte-add-panel-${band.cutId}': (
          label: AppText.strings.conteAddPanel,
          place: _across(
            m.cutColumnLeft,
            math.min(m.cutColumnRight, m.pictureLeft - conteTabWidth),
            band.cutRect.bottom,
          ).above(tall),
          reach: null,
          onPressed: () => onAddPanel(CutId(band.cutId)),
        ),
    };
  }

  /// The line at [y] of the page from [left] to [right], on screen.
  _Line _across(double left, double right, double y) {
    final from = view.canvasToViewport(CanvasPoint(x: left, y: y));
    final to = view.canvasToViewport(CanvasPoint(x: right, y: y));
    return _Line(from.x, to.x, from.y);
  }

  @override
  State<ContePaperAdds> createState() => _ContePaperAddsState();
}

/// One ＋ as it stands on screen, what it puts in, and — a cut's — how far
/// from its middle the line the cut goes in on runs, shown under the
/// pointer.
typedef _Add = ({
  String label,
  Rect place,
  double? reach,
  VoidCallback onPressed,
});

class _ContePaperAddsState extends State<ContePaperAdds> {
  /// The ＋ under the pointer, by its name.
  final ValueNotifier<String?> _hover = ValueNotifier(null);

  @override
  void dispose() {
    _hover.dispose();
    super.dispose();
  }

  /// What a hovered ＋ wears, on a layer of its own over them all
  /// ([HoverWash]): a page has many, and the pointer is on one. ↩️Each was
  /// built again for it, in the paper's own picture.
  Widget _washed(Wash? Function(_Add add) washOf) => Positioned.fill(
    child: HoverWash<String>(
      hover: _hover,
      washOf: (name) {
        final add = widget._standing()[name];
        return add == null ? null : washOf(add);
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.addGlyph(enabled: true);
    final circle = ContePaperAdds._circle * widget.view.zoom;
    final standing = widget._standing();
    return Stack(
      children: [
        // On a layer as large as they stand over. ↩️In the picture of the
        // panel's own, which a still region held whole for them, over the
        // pages' live layers.
        Positioned.fill(
          child: PaintsWithin(
            box: standing.values
                .map((add) => add.place)
                .fold(Rect.zero, boxRound),
            child: Stack(
              children: [
                for (final MapEntry(key: name, value: add) in standing.entries)
                  Positioned.fromRect(
                    key: ValueKey<String>(name),
                    rect: add.place,
                    child: SheetHoverSpot(
                      name: name,
                      hover: _hover,
                      cursor: AppCursors.press,
                      child: _Plus(add: add, circle: circle, ink: ink),
                    ),
                  ),
              ],
            ),
          ),
        ),
        // The line from the circle on, and the circle's lift.
        _washed(
          (add) => switch (add.reach) {
            null => null,
            final reach => (
              rect:
                  add.place.center.translate(circle / 2, -1) &
                  Size(reach - circle / 2, 2),
              decoration: BoxDecoration(color: ink),
            ),
          },
        ),
        _washed(
          (add) => (
            rect: Rect.fromCircle(
              center: add.place.center,
              radius: circle / 2,
            ),
            decoration: ShapeDecoration(
              shape: AppShapes.iconButton,
              color: ink.withValues(alpha: _Plus.lift),
            ),
          ),
        ),
      ],
    );
  }
}

/// A line across the paper as it stands on screen.
class _Line {
  const _Line(this.left, this.right, this.y);

  final double left;
  final double right;
  final double y;

  /// The box [tall] high with this line through its middle.
  Rect inflateDown(double tall) =>
      Rect.fromLTRB(left, y - tall / 2, right, y + tall / 2);

  /// The box [tall] high that stands on this line.
  Rect above(double tall) => Rect.fromLTRB(left, y - tall, right, y);
}

/// One ＋: a circle, as every icon button of the app is
/// ([AppShapes.iconButton]), in the accent every ＋ wears
/// ([AppColors.addGlyph]).
class _Plus extends StatelessWidget {
  const _Plus({required this.add, required this.circle, required this.ink});

  final _Add add;
  final double circle;
  final Color ink;

  /// How much of [ink] the circle holds over the paper, and how much under a
  /// pointer.
  static const double _rest = 0.16;
  static const double _hovered = 0.36;

  /// The ink a wash lays over the circle at [_rest] for it to hold
  /// [_hovered] — over the glyph, which is that ink, none is seen.
  static const double lift = (_hovered - _rest) / (1 - _rest);

  /// The circle and the glyph in it.
  Widget _face() => Center(
    child: SizedBox.square(
      dimension: circle,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: AppShapes.iconButton,
          color: Color.alphaBlend(ink.withValues(alpha: _rest), Colors.white),
        ),
        child: Icon(
          editorActionIcon(EditorActionIds.cutNew),
          size: circle * 0.8,
          color: AppColors.addGlyph(enabled: true),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => AppTooltip(
    message: add.label,
    child: ControlPressClaim(
      onPressed: add.onPressed,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: silentPress(add.onPressed),
        child: DragHeldClaim(
          child: Semantics(button: true, label: add.label, child: _face()),
        ),
      ),
    ),
  );
}
