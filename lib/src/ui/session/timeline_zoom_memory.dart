import 'package:flutter/foundation.dart';

import '../../core/telling.dart';
import '../../models/cut_id.dart';
import '../timeline/timeline_zoom_limits.dart' show TimelineZoomLimits;

/// THE TIMELINE ZOOM EACH CUT WAS LEFT AT (F-253, 유저 2026-10-01:
/// 「타임라인패널의 줌 상태는 컷마다 기억하도록. 지금 한번 바꾸면 컷마다
/// 다른컷에서 바꾼 값 따라가니」).
///
/// View state, like [RailView]. It lives with the SESSION for RailView's
/// reason (I-7, a project per tab): it names CUT IDS, which are the
/// project's — every new project's first cut has the same one — so a map
/// the window kept would hand one project's zoom to another.
///
/// ↩️It was session-only, never saved. 유저 2026-10-01, the same evening
/// (F-253 → F-267): 「잘 작동하는데 프로젝트와 같이 저장되도록」. So a save
/// writes it beside the project and an open puts it back
/// (`ProjectResume.timelineZoom`) — beside, not in, as the resume point is:
/// zooming is not an edit.
///
/// A cut nobody zoomed has no entry: it opens at the default, not at the
/// zoom another cut was left at — that following was the report.
///
/// 🚨EACH CUT'S ZOOM IS ITS OWN NOTIFIER ([of]), as each timeline's conte
/// zoom is (`PanelViewMemory.storyboardPixelsPerFrame`, H78) — so what
/// listens to one hears that cut's zoom steps, never the zoom of another
/// opened. ↩️The workspace held one notifier for every cut, set to the open
/// cut's on every change of the session's: since the grids hear their zoom
/// themselves (`LaidZoom`, F-658), a cut opened was a zoom step of the cut
/// they stood on — anchored on that cut's scroll, which came back doubled
/// from a cut at twice the zoom (12-10, master red on H78's pin).
class TimelineZoomMemory {
  final Map<CutId?, ValueNotifier<double>> _byCut = {};

  /// Told whenever any cut's zoom moves ([changes]).
  final Telling _changes = Telling();

  /// [cut]'s zoom, in pixels a frame — born at the zoom to work at where
  /// nobody zoomed it (F-403; 200% on the bar since F-491). With no cut,
  /// one of no cut's, which no save writes.
  ValueNotifier<double> of(CutId? cut) => _byCut.putIfAbsent(
    cut,
    () => ValueNotifier<double>(TimelineZoomLimits.referencePixelsPerFrame)
      ..addListener(_changes.tell),
  );

  /// Any cut's zoom moving — for what binds once and reads the open cut's
  /// afresh.
  Listenable get changes => _changes;

  /// Every cut's zoom away from the default, as a save writes it — one at
  /// the default has nothing to say.
  Map<CutId, double> get byCut => {
    for (final MapEntry(key: cut, value: zoom) in _byCut.entries)
      if (cut != null &&
          zoom.value != TimelineZoomLimits.referencePixelsPerFrame)
        cut: zoom.value,
  };

  void dispose() {
    for (final zoom in _byCut.values) {
      zoom.dispose();
    }
    _changes.dispose();
  }
}
