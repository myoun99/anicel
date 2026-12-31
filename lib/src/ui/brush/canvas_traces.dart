import 'package:flutter/foundation.dart';

import 'canvas_selection_commands.dart';
import 'selection_in_hand.dart';

/// EVERY CANVAS'S POLYGON TRACE, as the window's verbs ask after one: the
/// canvas's, on the window's channel, each viewer's, on its own, and a
/// sheet's while it is up ([SelectionInHand]).
///
/// 🗣️F-380 (유저 2026-10-17): 「뷰어패널에서 잘라내기쓸때 개미행렬 라이브가
/// 안보임. 법 통일해서 보이도록」 — a viewer's trace is tapped out on a
/// channel of its own, and 확정 (Enter, the rail's ↵, the tool settings'
/// 닫기), ↶ ↷ and Escape asked the canvas's alone: with a trace open in a
/// viewer, Enter laid the last stroke down again on the canvas.
///
/// Which trace is the verbs' own law: the thing the user is in the MIDDLE
/// of (`HistoryVerbs`), the newest thing a confirm can be closing
/// (`ConfirmVerb`) — of the traces open, the one last added to or taken
/// back from ([CanvasSelectionCommands.traceTouchedAt]).
class CanvasTraces {
  CanvasTraces(this._own, {this.inHand})
    : changes = Listenable.merge([..._own, ?inHand]);

  final List<CanvasSelectionCommands> _own;

  /// The canvas's and the sheets', which come and go.
  final SelectionInHand? inHand;

  /// Everything [open] and [toRedo] depend on.
  final Listenable changes;

  /// The open trace the user is in the middle of — a polygon being tapped
  /// out, or a shape waiting for its angle (I-190-Q5) — or null.
  CanvasSelectionCommands? get open =>
      _newest((channel) => channel.hasOpenTrace);

  /// The trace a redo puts a vertex back on, or null.
  CanvasSelectionCommands? get toRedo =>
      _newest((channel) => channel.canRedoPolygonPoint);

  CanvasSelectionCommands? _newest(
    bool Function(CanvasSelectionCommands channel) holds,
  ) {
    CanvasSelectionCommands? newest;
    for (final channel in [..._own, ...?inHand?.all].where(holds)) {
      if (newest == null || channel.traceTouchedAt > newest.traceTouchedAt) {
        newest = channel;
      }
    }
    return newest;
  }
}
