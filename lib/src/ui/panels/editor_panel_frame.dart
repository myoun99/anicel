import 'package:flutter/material.dart';

import 'editor_panel_body.dart';

/// A panel's content shell: flush body on the shared panel surface. The
/// hosting TAB names the panel, so the frame renders no title of its own
/// (a title bar here would just repeat the tab right below it); [title]
/// only keys the frame for tests.
///
/// 🗣️I-212 (유저 2026-12-10): 「패널에서 진짜 버튼 적은데 그거 넣기위해서
/// 한 줄 차지하는게있음 … 설정버튼 안에 넣고, 이런건 문턱에」 — a panel's
/// controls stand on its tab's sill (`PanelSill`). ↩️A header row over the
/// body held them (`EditorPanelHeader`, `trailing`), and went with the last
/// panel that wore one.
class EditorPanelFrame extends StatelessWidget {
  const EditorPanelFrame({
    super.key,
    required this.title,
    required this.child,
    this.bodyPadding = defaultBodyPadding,
    this.bodyScrolls = true,
    this.bodyLane = false,
  });

  final String title;
  final Widget child;
  final EdgeInsetsGeometry bodyPadding;

  /// The inset a body is read at where its panel names none.
  static const EdgeInsets defaultBodyPadding = EdgeInsets.all(10);

  /// See [EditorPanelBody.scrollable]: false for a panel that owns its own
  /// scrolling, so the two never stack.
  final bool bodyScrolls;

  /// See [EditorPanelBody.lane]: the scrolling body keeps its bar in a lane
  /// of its own.
  final bool bodyLane;

  /// ⛔NO GROUND OF ITS OWN: it stands on the dock's, which the sheet under
  /// the panel paints (`EditorPanelTabs`, `LiveSheet.ground`) — a fill here
  /// would lie over that sheet and hide every hover laid on it (card
  /// an-ink-well-repaints-its-material-for-a-hover-it-lays-no-ink-for,
  /// 2026-11-25). ↩️It filled itself with the same surface.
  @override
  Widget build(BuildContext context) => KeyedSubtree(
    key: ValueKey<String>('editor-panel-frame-$title'),
    child: EditorPanelBody(
      padding: bodyPadding,
      scrollable: bodyScrolls,
      lane: bodyLane,
      debugLabel: 'body:$title',
      child: child,
    ),
  );
}
