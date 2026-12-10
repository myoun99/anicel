part of '../xsheet_timeline_grid.dart';

/// THE FRAME SCROLL — the frame axis the X-sheet scrolls down: its
/// controller kept in step with the owner, the effective offset, the
/// activity watch, how many frames are rendered and visible, and the
/// windowed frame geometry it publishes — as its own object.
///
/// 🚨A collaborator carved out of `_XSheetTimelineGridState` (the audit's
/// SRP cut, 2026-09-02). It reaches the State through `_state` and
/// rebuilds through `_rebuild`.
class _XSheetGridFrameScroll {
  _XSheetGridFrameScroll(this._state);

  final _XSheetTimelineGridState _state;

  TimelineFrameGeometry _baseFrameGeometry() => TimelineFrameGeometry(
    frameCellExtent: _state._metrics.frameCellWidth,
    frameStartIndex: 0,
    frameEndIndexExclusive: renderedFrameCount,
    viewExtentPx: _state._frameViewportExtent,
  );

  TimelineFrameGeometry _windowedFrameGeometryValue() =>
      _baseFrameGeometry().windowedAt(_state._frameWindowBucket.value);

  void handleFrameWindowBucket() {
    _state._windowedFrameGeometry.value = _windowedFrameGeometryValue();
  }

  /// The frames as laid, and their window — what every column follows (see
  /// [_state._windowedFrameGeometry]) and every column's box is as long as
  /// ([_state._frameGeometry]). Published by the sheet where it lays out
  /// and where a zoom step lays the frames — above the columns and the
  /// frame-number rail both, so a step builds no column (F-658 ③).
  /// ↩️The columns published it as they were built.
  ///
  /// EVERY kind takes the windowed one now: the sparse columns' span
  /// overlays are placed by [TimelineFrameSpanLayout] at layout time, so a
  /// window sliding under them carries them along.
  void publishFrameGeometry() {
    _state._frameGeometry.value = _baseFrameGeometry();
    _state._windowedFrameGeometry.value = _windowedFrameGeometryValue();
  }

  /// Render extent (UI-R12 #16 contract) — the follower's
  /// ([TimelineFrameAxisFollower.renderedFrameCount]).
  int get renderedFrameCount => _state._frameAxis.renderedFrameCount;

  double get _totalFrameContentHeight =>
      timelineFrameEdge(renderedFrameCount, _state._metrics.frameCellWidth);

  double effectiveFrameScrollOffset({
    required double requestedOffset,
    required double viewportExtent,
  }) {
    // Same offset policy as the horizontal grid, transposed to y.
    return resolveTimelineHorizontalOffset(
      requestedOffset: requestedOffset,
      totalContentWidth: _totalFrameContentHeight,
      viewportWidth: viewportExtent,
    ).effectiveOffset;
  }

}
