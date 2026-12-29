import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/canvas_point.dart';
import '../../models/canvas_viewport.dart';
import '../../models/conte/conte_page_adds.dart';
import '../../models/conte/conte_page_tabs.dart' show conteTabWidth;
import '../../models/conte/conte_sheet_layout.dart';
import '../../models/cut_id.dart';
import '../input/control_press_claim.dart';
import '../shortcuts/editor_action_icons.dart' show editorActionIcon;
import '../shortcuts/editor_action_registry.dart' show EditorActionIds;
import '../shortcuts/editor_shortcut_scope.dart' show editorActionLabel;
import '../text/app_strings.dart';
import '../theme/app_theme.dart';
import '../widgets/app_tooltip.dart';

/// The ＋ of one page of the conte's paper: a cut's in the left margin, on
/// the line between two cuts, and a panel's at the foot of the box its cut
/// is numbered in ([conteAddsOf]).
///
/// 🗣️유저 2026-12-29: 「브러시허용켜도 +는 존재하고 조작가능」 — they lie over
/// the pen's layer, and a press begun on one is its own. They are the
/// panel's, on no print: 「물론 인쇄에는 +같은거 안나오게」.
class ContePaperAdds extends StatelessWidget {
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

  @override
  Widget build(BuildContext context) {
    final m = page.metrics;
    final zoom = view.zoom;
    final tall = m.rowHeight * conteEndShare * zoom;
    return Stack(
      children: [
        for (final (:after, :y) in adds.cuts)
          _Plus(
            key: ValueKey<String>('conte-add-cut-after-${after ?? ''}'),
            label: editorActionLabel(EditorActionIds.cutNew),
            place: _across(0, _marginEnd, y).inflateDown(tall),
            circle: _circle * zoom,
            // The line the cut goes in on, shown under the pointer.
            reach: (m.bodyRight - _marginEnd / 2) * zoom,
            onPressed: () => onAddCut(after == null ? null : CutId(after)),
          ),
        for (final band in adds.panels)
          _Plus(
            key: ValueKey<String>('conte-add-panel-${band.cutId}'),
            label: AppText.strings.conteAddPanel,
            place: _across(
              m.cutColumnLeft,
              math.min(m.cutColumnRight, m.pictureLeft - conteTabWidth),
              band.cutRect.bottom,
            ).above(tall),
            circle: _circle * zoom,
            onPressed: () => onAddPanel(CutId(band.cutId)),
          ),
      ],
    );
  }

  /// The line at [y] of the page from [left] to [right], on screen.
  _Line _across(double left, double right, double y) {
    final from = view.canvasToViewport(CanvasPoint(x: left, y: y));
    final to = view.canvasToViewport(CanvasPoint(x: right, y: y));
    return _Line(from.x, to.x, from.y);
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
class _Plus extends StatefulWidget {
  const _Plus({
    super.key,
    required this.label,
    required this.place,
    required this.circle,
    required this.onPressed,
    this.reach,
  });

  final String label;
  final Rect place;
  final double circle;
  final VoidCallback onPressed;

  /// How far from its middle the line under it runs, or null for none.
  final double? reach;

  @override
  State<_Plus> createState() => _PlusState();
}

class _PlusState extends State<_Plus> {
  bool _hovered = false;

  void _hover(bool on) => setState(() => _hovered = on);

  @override
  Widget build(BuildContext context) {
    final ink = AppColors.addGlyph(enabled: true);
    final _Plus(:circle, :place, :reach) = widget;
    return Positioned.fromRect(
      rect: place,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (reach != null)
            Positioned(
              left: place.width / 2,
              top: place.height / 2 - 1,
              width: reach,
              height: 2,
              child: IgnorePointer(
                child: ColoredBox(color: _hovered ? ink : Colors.transparent),
              ),
            ),
          Positioned.fill(
            child: AppTooltip(
              message: widget.label,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                onEnter: (_) => _hover(true),
                onExit: (_) => _hover(false),
                child: ControlPressClaim(
                  onPressed: widget.onPressed,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: silentPress(widget.onPressed),
                    child: Semantics(
                      button: true,
                      label: widget.label,
                      child: Center(
                        child: SizedBox.square(
                          dimension: circle,
                          child: DecoratedBox(
                            decoration: ShapeDecoration(
                              shape: AppShapes.iconButton,
                              color: Color.alphaBlend(
                                ink.withValues(alpha: _hovered ? 0.36 : 0.16),
                                Colors.white,
                              ),
                            ),
                            child: Icon(
                              editorActionIcon(EditorActionIds.cutNew),
                              size: circle * 0.8,
                              color: ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
