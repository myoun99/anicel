import 'package:flutter/foundation.dart';

import '../../../models/layer.dart';
import '../../timeline/timeline_drag_preview.dart';
import 'editor_drag_session.dart';

/// A block marker dragged along its row (I-186-Q3): from the cell [from] —
/// on the panel's axis, as the press found it — by whole frames.
///
/// 🗣️유저 2026-12-04: 「다른 블록으로도」 — 「빈곳으로 커서 가면 마지막위치에
/// 마커 멈춰있다가 가능해지면 바뀌는느낌」. So it stands on the last cell the
/// hand passed that can take it, and stays there over one that cannot.
class BlockMarkerDrag implements EditorDragSession {
  /// Always begins: a press on a marker is a drag of it.
  BlockMarkerDrag({
    required this.from,
    required Layer? Function(int to) movedTo,
    required ({Layer shown, Layer? global}) Function(Layer row) formsOf,
    required ValueNotifier<TimelineDragPreview?> preview,
    required void Function(int to) commit,
  }) : _at = from,
       _movedTo = movedTo,
       _formsOf = formsOf,
       _preview = preview,
       _commit = commit;

  /// The cell the hand took it from.
  final int from;

  /// The cell it stands on now: the last the hand passed that can take it.
  /// The commit reads THIS, never [_preview].
  int _at;

  /// The row with the marker moved to a cell — null where that cell cannot
  /// take it.
  final Layer? Function(int to) _movedTo;

  /// The row's two preview forms: what its timeline row shows, and its
  /// track's own where it has one (`TrackSeDisplay.previewFormsOf`).
  final ({Layer shown, Layer? global}) Function(Layer row) _formsOf;

  final ValueNotifier<TimelineDragPreview?> _preview;
  final void Function(int to) _commit;

  @override
  void update(int cumulativeDelta) {
    final to = from + cumulativeDelta;
    final moved = _movedTo(to);
    if (moved == null || to == _at) {
      return;
    }
    _at = to;
    if (to == from) {
      _preview.value = null;
      return;
    }
    final forms = _formsOf(moved);
    _preview.value = ExposureEdgeDragPreview(
      previewLayer: forms.shown,
      globalPreviewLayer: forms.global,
    );
  }

  @override
  void commit() {
    _preview.value = null;
    if (_at != from) {
      _commit(_at);
    }
  }

  @override
  void cancel() {
    _preview.value = null;
  }
}
