import 'package:flutter/foundation.dart';

import '../../core/telling.dart';
import '../../models/cut_id.dart';
import '../../models/layer_id.dart';
import '../../models/timeline_id.dart';
import '../../services/project_lookup.dart' show CelOnRow;
import '../timeline/frame_ruler_view.dart';
import '../timeline/layer_rail_window.dart' show LayerRailId;
import '../timeline/timeline_zoom_limits.dart' show TimelineZoomLimits;

/// WHERE THIS PROJECT'S PANELS WERE LEFT — the conte's zoom, and how far each
/// frame panel is scrolled along both of its axes (F-267, 유저 2026-10-01:
/// 「콘티패널,타임라인패널 스크롤상태, 콘티패널, 그리고 각 컷들 줌 상태도
/// 프로젝트 파일에 기록해서 다시 열면 그대로 열리도록」) — and how they write
/// a frame (F-354).
///
/// 🗣️H78 (유저 2026-11-24): 「타임라인별로 스크롤상태, 줌상태 별도기억,
/// 내부컷도 마찬가지」 — each timeline keeps the conte's scroll and zoom of
/// its own, and each cut the timeline panel's and the sheet's scroll
/// ([PanelAxes]), as each cut kept its zoom already (`TimelineZoomMemory`,
/// F-253). ↩️One scroll a panel, for every cut and every timeline: a cut or
/// a timeline opened showed the panels where the last one was left.
///
/// The PROJECT's, as `TimelineZoomMemory` and the canvas framing are (I-7, a
/// project per tab). ↩️The window held these, one set for every tab: a
/// project came on screen at the zoom and the scroll the last one was left
/// at, and a save of a tab behind wrote down the one in front. Saved beside
/// the project, not in it (`ProjectResume`) — zooming and scrolling are not
/// edits.
class PanelViewMemory {
  /// Memory for the panels of a project whose cut open [cut] and whose
  /// timeline open [timeline] say — what each rail's scroll is kept by.
  PanelViewMemory({
    required CutId? Function() cut,
    required TimelineId? Function() timeline,
  }) {
    String scopeOf(String rail) => switch (rail) {
      LayerRailId.storyboard => timeline()?.value ?? '',
      _ => cut()?.value ?? '',
    };
    frameAxisOffsets = PanelAxes._(scopeOf);
    layerAxisOffsets = PanelAxes._(scopeOf);
    _conteZooms = PanelAxes._(scopeOf, rest: defaultStoryboardPixelsPerFrame);
  }

  /// The conte's zoom, in pixels a frame — the open timeline's, which the
  /// conte shows end to end: each timeline's its own notifier (H78), kept
  /// as its axes are ([PanelAxes]) — so what listens to one hears that
  /// timeline's zoom steps, never the zoom of another opened.
  ///
  /// ↩️One notifier for every timeline, set to the open one's on every
  /// change of the session's: a timeline opened was a zoom change of the one
  /// the conte stood on, which a panel listening to it could not tell from
  /// a step (F-658 — a step that builds no panel).
  ValueNotifier<double> get storyboardPixelsPerFrame =>
      _conteZooms[LayerRailId.storyboard]!;

  /// Every timeline's conte zoom, by place.
  late final PanelAxes _conteZooms;

  /// What any timeline's conte zoom moving says — for what binds once and
  /// reads [storyboardPixelsPerFrame] afresh when told.
  Listenable get storyboardZoomChanges => _conteZooms.changes;

  /// 80% on the bar — a zoom on one of its steps, so the first nudge moves
  /// the number with the zoom (F-403, [TimelineZoomLimits.clamped]).
  /// ↩️The same zoom read 40% from F-403 to F-491; 8 pixels a frame before
  /// it: 33.3% then, between two steps now.
  static const double defaultStoryboardPixelsPerFrame =
      400 * TimelineZoomLimits.referencePixelsPerFrame / 1000;

  /// How the frame rulers count ([FrameRulerView]: frames, seconds+frames
  /// or pages, I-81) — the DISPLAY (초+코마 표시) that writes a frame's
  /// place and a length: the rulers, the block words, and every list that
  /// names a frame (`ProjectAccess.framePlaceLabel`).
  ///
  /// 🗣️F-354 (유저 2026-10-13): 「초+코마 표시 설정한게 저장되도록. 파일안에.
  /// 열렸을때 같은상태 유지하고싶어서」 — so it is the project's, saved beside
  /// it as the zoom is. ↩️It was the window's (`EditorAppSettings`), one
  /// for every tab and forgotten at every restart; before that, until F-284
  /// (유저 2026-10-04: 「이런 표기는 초+코마 표기로 바꾼거에 대응하도록 법
  /// 통일」), the workspace's — where the lists the session's verbs write
  /// could not read it. The session holds this, so they still can.
  final ValueNotifier<FrameRulerView> rulerView = ValueNotifier(
    FrameRulerView.frames,
  );

  /// The layers whose cels the layer panel holds shut under them.
  final ValueNotifier<Set<LayerId>> shutCels = ValueNotifier(const {});

  /// The cels whose inner layers it holds shut under them.
  final ValueNotifier<Set<CelOnRow>> shutInnerLayers = ValueNotifier(const {});

  /// Where each frame grid's FRAME axis is scrolled to, in pixels at that
  /// grid's own zoom, by rail ([LayerRailId]) — the open cut's or the open
  /// timeline's ([PanelAxes]): the grid and its folded row read the one
  /// fact (F-143), and a save writes every one.
  late final PanelAxes frameAxisOffsets;

  /// Where each frame panel's LAYER axis is scrolled to — the timeline's
  /// rows, the sheet's columns, the conte's rows — in pixels, by rail as
  /// [frameAxisOffsets] is: the panel is born there, and a save writes it.
  late final PanelAxes layerAxisOffsets;

  /// The conte zoom of every timeline zoomed away from the default, by its
  /// id, as a save writes them — one at the default opens there anyway.
  Map<String, double> get conteZooms => {
    for (final MapEntry(:key, value: zoom)
        in _conteZooms.awayFromRest.entries)
      key.substring(key.indexOf('@') + 1): zoom,
  };

  /// Each timeline's conte zoom [saved] names, put back — a timeline opened
  /// later shows its own.
  void standAtConteZooms(Map<String, double> saved) => _conteZooms.standAt({
    for (final MapEntry(key: timeline, value: zoom) in saved.entries)
      PanelAxes._keyOf(LayerRailId.storyboard, timeline): zoom,
  });

  void dispose() {
    rulerView.dispose();
    shutCels.dispose();
    shutInnerLayers.dispose();
    frameAxisOffsets._dispose();
    layerAxisOffsets._dispose();
    _conteZooms._dispose();
  }
}

/// ONE VIEW VALUE OF EVERY FRAME PANEL, kept apart for each place a panel
/// shows (H78): an axis — the timeline panel's and the sheet's for each cut,
/// the conte's for each timeline — or the conte's zoom, for each timeline.
/// `[rail]` is the value of the place open now — its own notifier, so a
/// panel born on it (keyed by its cut, its timeline) stands where that
/// place was left and moves no other place's, and a panel that listens to
/// it hears its own place alone.
final class PanelAxes {
  PanelAxes._(this._scopeOf, {this.rest = 0});

  /// The place [rail]'s value is kept for now — a cut's id or a timeline's.
  final String Function(String rail) _scopeOf;

  /// Where a place nobody moved stands, and what a save leaves unwritten —
  /// an axis at its start, a zoom at its default.
  final double rest;

  /// Every value kept, by [_keyOf].
  final Map<String, ValueNotifier<double>> _axes = {};

  /// Told whenever any place's value moves ([changes]).
  final Telling _changes = Telling();

  /// Any place's value moving — for what binds once and reads the open
  /// place's afresh.
  Listenable get changes => _changes;

  /// How a value is named in the map and in a save: its rail, then its
  /// place — `timeline@cut-3`, `storyboard@timeline-1`.
  static String _keyOf(String rail, String scope) => '$rail@$scope';

  /// The value named [key], born at [rest].
  ValueNotifier<double> _kept(String key) => _axes.putIfAbsent(
    key,
    () => ValueNotifier<double>(rest)..addListener(_changes.tell),
  );

  /// [rail]'s value for the place open now — at [rest] where it was never
  /// moved — or null for a rail there is none of.
  ValueNotifier<double>? operator [](String rail) =>
      LayerRailId.values.contains(rail)
      ? _kept(_keyOf(rail, _scopeOf(rail)))
      : null;

  /// Each rail's value for the places open now.
  Iterable<ValueNotifier<double>> get values => [
    for (final rail in LayerRailId.values) this[rail]!,
  ];

  /// What a save writes: every value kept away from [rest], by rail and
  /// place — one at rest has nothing to say.
  Map<String, double> get awayFromRest => {
    for (final MapEntry(:key, value: kept) in _axes.entries)
      if (kept.value != rest) key: kept.value,
  };

  /// Each value [saved] names, put back where it was — a place opened
  /// later is born there.
  void standAt(Map<String, double> saved) {
    for (final MapEntry(:key, value: value) in saved.entries) {
      final at = key.indexOf('@');
      if (at > 0 && LayerRailId.values.contains(key.substring(0, at))) {
        _kept(key).value = value;
      }
    }
  }

  void _dispose() {
    for (final kept in _axes.values) {
      kept.dispose();
    }
    _changes.dispose();
  }
}
