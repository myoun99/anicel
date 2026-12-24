import 'package:flutter/material.dart';

import '../../models/project_frame_rate.dart';
import '../../models/working_panel.dart';
import '../editor_session_manager.dart';
import '../panels/panel_sill.dart';
import '../playback/shown_pace_readout.dart';
import '../sliced_value_listenable_builder.dart' show SlicedListenableBuilder;
import 'frame_panel_transport.dart' show paceRunFor;

/// A frame panel's own controls on its group's sill: the pace of its run,
/// then [turn] — the timeline's ⇄ X-sheet; the conte has none.
///
/// 🗣️I-228-Q2 (유저 2026-12-24): 「오른쪽의 재생속도/x시트전환을 문턱
/// 오른쪽정렬. 즉 접기버튼왼쪽에 오게 내리자. 얘네는 공간부족해지면 그냥
/// 잘려도되.」 — so the tab that wears this gives its sill up to the tabs
/// (`EditorPanelTab.sillGivesWay`). ↩️They stood in the bar's right group:
/// the pace between the cut's name and the zoom (I-208-Q1 b, 2026-12-09), the
/// turn after the fit.
class FramePanelSill extends StatelessWidget {
  const FramePanelSill({
    super.key,
    required this.session,
    required this.panel,
    this.turn,
  });

  final EditorSessionManager session;
  final WorkingPanel panel;
  final Widget? turn;

  /// The pace's words — the size the zoom writes in on the bar above.
  static const TextStyle _paceStyle = TextStyle(fontSize: 12);

  /// Between the pace and what stands after it.
  static const double _breath = 4;

  @override
  Widget build(BuildContext context) => PanelSill(
    keyValue: panel.name,
    actions: [
      Padding(
        padding: const EdgeInsets.only(right: _breath),
        child: SlicedListenableBuilder<ProjectFrameRate>(
          listenable: session,
          slice: () => session.projectSettings.projectFrameRate,
          builder: (context, rate) => ShownPaceReadout(
            run: paceRunFor(panel, session),
            rate: rate,
            style: _paceStyle,
          ),
        ),
      ),
      ?turn,
    ],
  );
}
