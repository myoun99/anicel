import 'package:flutter/material.dart';

import '../panels/panel_collapsed_scope.dart';
import '../playback/transport_column.dart';
import 'timeline_command_bar.dart';

/// A frame panel's FRAME — the timeline's, the bar a gap shows with no
/// panel, and the conte's: the [transport] down the left edge of all of it,
/// and beside it the command bar over the [body].
///
/// 🗣️I-228 (유저 2026-12-24): 「일단 줄은 늘리고싶지않아. 가로로 긴 화면이라
/// 세로로 짧을거라 거기서 세로로 좁아지면 캔버스 그림이 확연하게 작아져.
/// 그래서 일단 왼쪽의 재생영역 좌우길이 줄여서 최대한 컴팩트하게」 — the
/// transport left the bar's row for the panel's edge, and the row holds that
/// many more of the panel's own buttons.
///
/// Folded, the panel is its bar alone (유저 확정, 2026-08-10: 「접으면
/// 버튼행만 남는다」) and has no height to stand a column in: the transport
/// is at the head of the bar then, as it was for every panel from F-491 to
/// I-228. It stands itself by the same fold (`FramePanelTransport`).
///
/// ⚠️The [body] keeps its place in the tree through a fold: the conte's
/// panel stays built for the rows it hands the folded row.
class FramePanelFrame extends StatelessWidget {
  const FramePanelFrame({
    super.key,
    required this.transport,
    required this.leading,
    required this.cluster,
    required this.body,
  });

  final Widget? transport;

  /// [TimelineCommandBar.leading].
  final Widget? leading;

  /// [TimelineCommandBar.cluster].
  final Widget cluster;

  final Widget body;

  @override
  Widget build(BuildContext context) {
    final folded = PanelCollapsedScope.of(context);
    final column = folded ? null : transport;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: column == null ? 0 : TransportColumn.width,
          child: column,
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TimelineCommandBar(
                transport: folded ? transport : null,
                leading: leading,
                cluster: cluster,
              ),
              Expanded(child: body),
            ],
          ),
        ),
      ],
    );
  }
}
