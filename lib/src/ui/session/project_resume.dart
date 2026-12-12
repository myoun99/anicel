import '../../models/cut_id.dart';
import '../../models/layer_id.dart';
import '../../models/layer_sections.dart' show TimelineSection;
import '../../models/playback_mode.dart';
import '../../services/persistence/anicel_project_archive.dart'
    show anicelObjectMapField;
import '../timeline/frame_ruler_view.dart';
import '../timeline/lane_graph.dart'
    show LaneGraph, LaneGraphMode, LaneGraphsView;
import 'media_file_views.dart' show MediaFileView;

/// Where the work stood when the project was saved — the cut, the row and
/// the frame in front of the person, and what their tools were holding —
/// so opening the project picks it up there (F-123).
///
/// 유저 2026-09-13: 「저장시 마지막으로 고른 툴 상태(무슨 브러시인지, 무슨
/// 지우개인지, 채우기툴에서 뭐 골라져있는지 등)와 액티브컷,액티브레이어,인덱스
/// 를 저장해서 열 때 반영되도록. 존재안하는게 있으면 해당 분야만 초기값으로」.
///
/// ⛔Kept BESIDE the project, never in it: moving the playhead or picking a
/// tool is not an edit, and a field in the project would mark the film
/// unsaved for it — the reason the media grants and fingerprints live beside
/// it too.
///
/// 🚨EVERY PART ANSWERS FOR ITSELF. A file from before this existed, a cut
/// deleted since, a value nobody can read — each part that cannot be read
/// comes back as "nothing saved here", and only that part falls back.
/// What reads the tools part of a [ProjectResume] at each save and puts it
/// back on open — installed on the door by the workspace, which holds the
/// tools and the preset library the door cannot reach (F-123).
typedef ToolChoiceBridge = ({
  Map<String, Object?> Function() read,
  void Function(Map<String, Object?> saved) resume,
});

class ProjectResume {
  const ProjectResume({
    this.cutId,
    this.layerId,
    this.frameIndex = 0,
    this.tools = const {},
    this.playbackMode,
    this.timelineZoom = const {},
    this.conteZooms = const {},
    this.frameAxisOffsets = const {},
    this.layerAxisOffsets = const {},
    this.rulerView = FrameRulerView.frames,
    this.laneGraphs = LaneGraphsView.none,
    this.bigRows = const {},
    this.hiddenSections = const {},
    this.pinnedSections = const {},
    this.conteWordsHidden = false,
    this.mediaFileViews = const {},
  });

  static const ProjectResume none = ProjectResume();

  final CutId? cutId;
  final LayerId? layerId;

  /// The playhead within [cutId], counted from its first frame.
  final int frameIndex;

  /// What the tools were holding, as the tool side wrote it — carried here,
  /// read there.
  final Map<String, Object?> tools;

  /// What a run does at a frame whose picture is not made yet — a project
  /// setting kept here, beside the project and not in it, as the playback
  /// quality whose seat it took was (유저 답 playback-quality-undo-Q1
  /// 「언두 안 됨 — 보기 설정처럼(저장은 됨)」): picking one is no edit, so no
  /// undo step takes it back and nothing marks the film unsaved, and the
  /// file still keeps it. Null when the file says nothing.
  final PlaybackMode? playbackMode;

  /// The timeline zoom each cut was left at (F-253 → F-267, 유저 2026-10-01:
  /// 「프로젝트와 같이 저장되도록」) — a cut nobody zoomed is not here.
  final Map<CutId, double> timelineZoom;

  /// The conte's zoom each timeline was left at, by its id (F-267 → H78) —
  /// one the conte never showed is not here.
  final Map<String, double> conteZooms;

  /// How far each frame panel was scrolled along its frames, by rail and
  /// the place it shows — the cut, for the timeline panel and the sheet,
  /// the timeline, for the conte (`PanelAxes`, H78) — in pixels at that
  /// panel's zoom (F-267); one left at its start is not here.
  final Map<String, double> frameAxisOffsets;

  /// How far each frame panel was scrolled along its layers — the
  /// timeline's rows, the sheet's columns, the conte's rows — by rail and
  /// place as [frameAxisOffsets], in pixels (F-267); one left at its start
  /// is not here.
  final Map<String, double> layerAxisOffsets;

  /// How the frame panels count a frame (초+코마 표시 · 페이지, F-354 · I-81 —
  /// `PanelViewMemory.rulerView`): a view setting kept here as the zooms
  /// are. Turning it is no edit, and the file still keeps it; a file that
  /// says nothing counts frames.
  final FrameRulerView rulerView;

  /// The header graphs standing open — how tall, plotting what, enlarged or
  /// not, their pen up or not, their transform box shown or not, their snap
  /// on or not — and the lanes pinned to them (I-89 ③): a
  /// view setting kept here as the zooms are (유저 답 F-360-Q1 「보기 설정처럼
  /// — 저장은 되고 언두는 안 됨」). Turning one is no edit, so no undo step
  /// takes it back and nothing marks the film unsaved, and the file still
  /// keeps it.
  final LaneGraphsView laneGraphs;

  /// The layer rows standing big (I-187, `RailView.bigRowIds`) — 🗣️유저
  /// 2026-12-01 「언두로는 기록안되게(tvp도 그럼). 대신 상태로는 저장되게」: a
  /// view setting kept here as the graphs are. Standing one up is no edit,
  /// and the file still keeps it; a file that says nothing stands none.
  final Set<LayerId> bigRows;

  /// The SE and camera sections the frame panels hide (the timeline
  /// toolbar's toggles, `RailView.hiddenSections`) — 🗣️H77 (유저
  /// 2026-11-24 「se나 카메라 섹션 표시 상태가 파일에? 기억되도록」): a view
  /// setting kept here as the zooms are. Hiding one is no edit, and the file
  /// still keeps it; a file that says nothing shows every section.
  final Set<TimelineSection> hiddenSections;

  /// The SE and camera sections pinned to the top of the rows
  /// (`RailView.pinnedSections`, F-689) — a view setting kept here as
  /// [hiddenSections] is: pinning one is no edit, and the file still keeps
  /// it; a file that says nothing pins none.
  final Set<TimelineSection> pinnedSections;

  /// Whether the conte panel's words row is hidden (`RailView
  /// .conteWordsShown`, I-219) — a view setting kept here as
  /// [hiddenSections] is: hiding it is no edit, and the file still keeps
  /// it; a file that says nothing shows it.
  final bool conteWordsHidden;

  /// The page and the framing each file was left at in the viewers, by the
  /// file's path (F-382, `MediaFileViews`) — a view kept here as the zooms
  /// are: looking at a reference is no edit, and the file still keeps it. A
  /// file nobody turned or framed is not here.
  final Map<String, MediaFileView> mediaFileViews;

  Map<String, Object?> toJson() => {
    if (cutId != null) 'cutId': cutId!.value,
    if (layerId != null) 'layerId': layerId!.value,
    if (frameIndex > 0) 'frameIndex': frameIndex,
    if (tools.isNotEmpty) 'tools': tools,
    if (playbackMode != null) 'playbackMode': playbackMode!.name,
    if (timelineZoom.isNotEmpty)
      'timelineZoom': {
        for (final entry in timelineZoom.entries) entry.key.value: entry.value,
      },
    if (conteZooms.isNotEmpty) 'conteZooms': conteZooms,
    if (frameAxisOffsets.isNotEmpty) 'frameAxisOffsets': frameAxisOffsets,
    if (layerAxisOffsets.isNotEmpty) 'layerAxisOffsets': layerAxisOffsets,
    if (rulerView != FrameRulerView.frames)
      'frameRuler': rulerView.jsonValue,
    if (laneGraphs.open.isNotEmpty)
      'laneGraphs': {
        for (final MapEntry(:key, value: graph) in laneGraphs.open.entries)
          key: {
            if (graph.extent != null) 'extent': graph.extent,
            if (graph.mode != LaneGraphMode.value) 'mode': graph.mode.name,
            if (graph.enlarged) 'enlarged': true,
            if (graph.pen) 'pen': true,
            if (!graph.transformBox) 'transformBox': false,
            if (graph.snap) 'snap': true,
          },
      },
    if (laneGraphs.pinned.isNotEmpty) 'pinnedLanes': [...laneGraphs.pinned],
    if (bigRows.isNotEmpty) 'bigRows': [for (final row in bigRows) row.value],
    if (hiddenSections.isNotEmpty)
      'hiddenSections': [for (final section in hiddenSections) section.name],
    if (pinnedSections.isNotEmpty)
      'pinnedSections': [for (final section in pinnedSections) section.name],
    if (conteWordsHidden) 'conteWordsHidden': true,
    if (mediaFileViews.isNotEmpty)
      'mediaFileViews': {
        for (final MapEntry(key: path, value: view) in mediaFileViews.entries)
          path: view.toJson(),
      },
  };

  /// The resume point [json] holds; any part it does not hold readably is
  /// left at its "nothing saved" value.
  static ProjectResume fromJson(Map<String, Object?> json) {
    final cutId = json['cutId'];
    final layerId = json['layerId'];
    final frameIndex = json['frameIndex'];
    return ProjectResume(
      cutId: cutId is String && cutId.isNotEmpty ? CutId(cutId) : null,
      layerId: layerId is String && layerId.isNotEmpty
          ? LayerId(layerId)
          : null,
      frameIndex: frameIndex is int && frameIndex > 0 ? frameIndex : 0,
      tools: anicelObjectMapField(json['tools']),
      playbackMode: PlaybackMode.values
          .where((mode) => mode.name == json['playbackMode'])
          .firstOrNull,
      timelineZoom: {
        for (final MapEntry(:key, :value)
            in _positiveByName(json['timelineZoom']).entries)
          CutId(key): value,
      },
      conteZooms: _positiveByName(json['conteZooms']),
      frameAxisOffsets: _positiveByName(json['frameAxisOffsets']),
      layerAxisOffsets: _positiveByName(json['layerAxisOffsets']),
      rulerView: FrameRulerView.fromJson(json['frameRuler']),
      laneGraphs: LaneGraphsView(
        open: {
          for (final MapEntry(:key, :value)
              in anicelObjectMapField(json['laneGraphs']).entries)
            if (key.isNotEmpty && value is Map)
              key: _laneGraph(anicelObjectMapField(value)),
        },
        pinned: {
          if (json['pinnedLanes'] case final List<Object?> keys)
            for (final key in keys)
              if (key is String && key.isNotEmpty) key,
        },
      ),
      bigRows: {
        if (json['bigRows'] case final List<Object?> rows)
          for (final row in rows)
            if (row is String && row.isNotEmpty) LayerId(row),
      },
      hiddenSections: _sectionsNamed(json['hiddenSections']),
      pinnedSections: _sectionsNamed(json['pinnedSections']),
      conteWordsHidden: json['conteWordsHidden'] == true,
      mediaFileViews: {
        for (final MapEntry(:key, :value)
            in anicelObjectMapField(json['mediaFileViews']).entries)
          if (MediaFileView.fromJson(value) case final view?
              when key.isNotEmpty)
            key: view,
      },
    );
  }

  /// The sections a list of their names names — none where [saved] is no
  /// list, and no name it cannot read.
  static Set<TimelineSection> _sectionsNamed(Object? saved) => {
    if (saved case final List<Object?> names)
      for (final section in TimelineSection.values)
        if (names.contains(section.name)) section,
  };

  /// The header graph [json] holds — a part it does not hold readably
  /// stands as on a graph nobody has sized, plotted, enlarged, taken the
  /// pen up in, hidden the transform box of or turned the snap on in.
  static LaneGraph _laneGraph(Map<String, Object?> json) => LaneGraph(
    extent: _positive(json['extent']),
    mode:
        LaneGraphMode.values
            .where((mode) => mode.name == json['mode'])
            .firstOrNull ??
        LaneGraphMode.value,
    enlarged: json['enlarged'] == true,
    pen: json['pen'] == true,
    transformBox: json['transformBox'] != false,
    snap: json['snap'] == true,
  );

  /// [value] as a zoom or an offset can be read back: a finite number above
  /// zero — at zero, or anything else, nothing was saved.
  static double? _positive(Object? value) => switch (value) {
    final num number when number.isFinite && number > 0 => number.toDouble(),
    _ => null,
  };

  /// The named [_positive] numbers the map [json] holds.
  static Map<String, double> _positiveByName(Object? json) => {
    for (final MapEntry(:key, :value) in anicelObjectMapField(json).entries)
      if (_positive(value) case final number? when key.isNotEmpty)
        key: number,
  };
}
