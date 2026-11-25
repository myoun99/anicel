import 'package:flutter/material.dart';

import 'editor_panel_body.dart';
import 'editor_panel_header.dart';

/// A panel's content shell: flush body on the shared panel surface, with
/// an optional [EditorPanelHeader] toolbar when the panel has [trailing]
/// controls. The hosting TAB names the panel, so the frame renders no
/// title of its own (a title bar here would just repeat the tab right
/// below it); [title] only keys the frame for tests.
class EditorPanelFrame extends StatelessWidget {
  const EditorPanelFrame({
    super.key,
    required this.title,
    required this.child,
    this.trailing,
    this.bodyPadding = defaultBodyPadding,
    this.bodyScrolls = true,
    this.bodyLane = false,
  });

  final String title;
  final Widget child;
  final Widget? trailing;
  final EdgeInsetsGeometry bodyPadding;

  /// The inset a body is read at where its panel names none.
  static const EdgeInsets defaultBodyPadding = EdgeInsets.all(10);

  /// See [EditorPanelBody.scrollable]: false for a panel that owns its own
  /// scrolling, so the two never stack.
  final bool bodyScrolls;

  /// See [EditorPanelBody.lane]: the scrolling body keeps an always-shown
  /// bar in a lane of its own.
  final bool bodyLane;

  /// ⛔NO GROUND OF ITS OWN: it stands on the dock's, which the sheet under
  /// the panel paints (`EditorPanelTabs`, [LiveSheet.ground]) — a fill here
  /// would lie over that sheet and hide every hover laid on it (card
  /// an-ink-well-repaints-its-material-for-a-hover-it-lays-no-ink-for,
  /// 2026-11-25). ↩️It filled itself with the same surface.
  @override
  Widget build(BuildContext context) {
    final trailing = this.trailing;
    return KeyedSubtree(
      key: ValueKey<String>('editor-panel-frame-$title'),
      child: trailing == null
          ? EditorPanelBody(
              padding: bodyPadding,
              scrollable: bodyScrolls,
              lane: bodyLane,
              debugLabel: 'body:$title',
              child: child,
            )
          : LayoutBuilder(
              builder: (context, constraints) {
                final hasBoundedHeight = constraints.hasBoundedHeight;
                final maxHeight = hasBoundedHeight
                    ? constraints.maxHeight
                          .clamp(0.0, double.infinity)
                          .toDouble()
                    : double.infinity;
                final headerHeight = hasBoundedHeight
                    ? EditorPanelHeader.height.clamp(0.0, maxHeight).toDouble()
                    : EditorPanelHeader.height;
                final body = EditorPanelBody(
                  padding: bodyPadding,
                  scrollable: bodyScrolls,
                  lane: bodyLane,
                  debugLabel: 'body:$title',
                  child: child,
                );

                return Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      height: headerHeight,
                      // The header is its own ZONE — a SIBLING of the
                      // body, not a wrapper around it. Its controls and
                      // the panel's content change for entirely
                      // different reasons, so one bake over both means
                      // pressing a button re-bakes the whole panel.
                      // Siblings keep their own dirty bits, so the split
                      // costs no bookkeeping and nothing can go stale.
                      //
                      // The zone itself lives INSIDE [EditorPanelHeader]
                      // and not here: the header scrolls its controls
                      // when a panel is squeezed, and a viewport is a
                      // repaint boundary — so a bake wrapped around the
                      // header finds one and pays full price. The
                      // enforcement test caught exactly that, the first
                      // time this was written from the outside.
                      child: EditorPanelHeader(trailing: trailing),
                    ),
                    if (hasBoundedHeight)
                      SizedBox(
                        height: (maxHeight - headerHeight)
                            .clamp(0.0, double.infinity)
                            .toDouble(),
                        child: body,
                      )
                    else
                      body,
                  ],
                );
              },
            ),
    );
  }
}
