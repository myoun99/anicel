import 'dart:math' as math;

import '../../models/kept_span.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/export_cel_naming.dart';
import '../../models/export_overrides.dart';
import '../../models/export_spec.dart' show ExportScopeKind;
import '../../models/layer_kind.dart';
import '../../models/project.dart';
import '../../models/se_audio_spans.dart';
import '../../models/layer.dart';
import '../../models/storyboard_timeline_layout.dart';
import '../../models/track.dart';
import '../../services/project_lookup.dart'
    show cutPositionOf, firstTrackRead;
import '../playback/audio_playback_schedule.dart' show ScheduledAudioClip;

// The size/naming values moved to the model layer (EX1 — the export spec
// serializes them); re-exported here so plan consumers keep one import.
export '../../models/export_cel_naming.dart';
export '../../models/export_size_mode.dart';

/// Which frames the export window covers: the active cut, every cut of the
/// active cut's track in storyboard order, or a subrange of the active cut.
enum ExportRange { activeCut, allCuts, frameRange }

/// One composited output frame: [cut]'s local [frameIndex]. A negative
/// [frameIndex] is a frame of [cut]'s LEADING GAP (empty space before the
/// cut, played and exported as black): -1 is the gap frame right before
/// local 0, -leadingGapFrames the gap's first.
class ExportFrameTask {
  const ExportFrameTask({required this.cut, required this.frameIndex});

  final Cut cut;
  final int frameIndex;

  /// Renders as a black frame instead of compositing [cut].
  bool get isGap => frameIndex < 0;
}

/// Pads the first digit run in [name] to [digits] ('1' → '0001', 'a12b' →
/// 'a0012b' at 4). Runs already at least [digits] wide and names without
/// digits are unchanged.
String padFrameNumber(String name, int digits) {
  if (digits <= 0) {
    return name;
  }
  final match = RegExp(r'\d+').firstMatch(name);
  if (match == null) {
    return name;
  }
  final run = match.group(0)!;
  if (run.length >= digits) {
    return name;
  }
  return name.replaceRange(match.start, match.end, run.padLeft(digits, '0'));
}

/// The cuts the chosen range covers, in play order. [ExportRange.frameRange]
/// is a subrange of the active cut, so it resolves to the active cut alone;
/// [ExportRange.allCuts] follows the playback all-cuts scope (every cut of
/// the track containing the active cut, the first track read
/// ([firstTrackRead]) as fallback).
List<Cut> resolveExportCuts({
  required Project project,
  required CutId activeCutId,
  required ExportRange range,
}) {
  final location = cutPositionOf(project, activeCutId);
  final activeTrack = location?.track ?? firstTrackRead(project);
  if (activeTrack == null) {
    return const [];
  }
  if (range == ExportRange.allCuts) {
    return activeTrack.cuts;
  }
  return location == null ? const [] : [location.cut];
}

/// The cuts a per-cut document tab — Cels, Timesheet, Envelope — writes
/// under [scope]: the cut the window stands on, or the project's TICKED
/// cuts in play order.
///
/// ★The cut checks ([ExportProjectOverrides.cutIncluded]) belong to the
/// PROJECT scope. The grid that ticks them is shown under that scope alone,
/// so under the cut scope a tick is a switch nobody can see — and the cut
/// stood on is written whatever its tick says.
///
/// 🗣️유저 2026-10-05: 「출력은 정상적으로 됬는데 같은 겸용컷에서 타임시트랑
/// 컷봉투 출력하려니 컷 없다고 뜨는데 이거뭐지?」 — measured across every
/// tab, cut and scope: the cut was unticked in the grid, and three places
/// each decided for themselves what that meant. The Cels plan had asked the
/// tick under the project scope only since 2026-09-09; the Timesheet
/// (2026-07-21) and the Envelope (2026-08-06) still asked it always and
/// wrote nothing for the cut the window stood on.
List<Cut> exportCutsInScope({
  required Project project,
  required CutId activeCutId,
  required ExportScopeKind scope,
  required ExportProjectOverrides? overrides,
}) {
  if (scope == ExportScopeKind.cut) {
    return resolveExportCuts(
      project: project,
      activeCutId: activeCutId,
      range: ExportRange.activeCut,
    );
  }
  return [
    for (final cut in resolveExportCuts(
      project: project,
      activeCutId: activeCutId,
      range: ExportRange.allCuts,
    ))
      if (overrides == null || overrides.cutIncluded(cut.id)) cut,
  ];
}

/// Ordered composite frames for the chosen range. Every cut plays at least
/// one frame (same floor playback uses). For [ExportRange.frameRange] the
/// 0-based inclusive [rangeStartFrame]/[rangeEndFrame] are clamped to the
/// active cut; a reversed range is empty.
///
/// [includeGaps] adds each cut's leading gap as black-frame tasks
/// (negative frame indexes) so the output matches all-cuts playback
/// frame for frame — video wants this, a PNG sequence skips the gaps.
/// Single-cut ranges never include a gap (single-cut playback doesn't
/// play one either).
List<ExportFrameTask> buildExportFramePlan({
  required Project project,
  required CutId activeCutId,
  required ExportRange range,
  int? rangeStartFrame,
  int? rangeEndFrame,
  bool includeGaps = false,
}) {
  final cuts = resolveExportCuts(
    project: project,
    activeCutId: activeCutId,
    range: range,
  );

  final plan = <ExportFrameTask>[];
  for (final cut in cuts) {
    final duration = math.max(1, cut.duration);
    final kept = range == ExportRange.frameRange
        ? KeptSpan(
            length: duration,
            inFrame: rangeStartFrame,
            outFrame: rangeEndFrame,
          )
        : KeptSpan(length: duration);
    if (includeGaps && range == ExportRange.allCuts) {
      for (var gap = -cut.leadingGapFrames; gap < 0; gap += 1) {
        plan.add(ExportFrameTask(cut: cut, frameIndex: gap));
      }
    }
    for (
      var frameIndex = kept.first;
      frameIndex <= kept.last;
      frameIndex += 1
    ) {
      plan.add(ExportFrameTask(cut: cut, frameIndex: frameIndex));
    }
  }
  return plan;
}

/// The [count] frames [project]'s timeline holds just before [plan]'s first,
/// on its track's axis ([cutSpansOf]): the cut's own earlier frames, its
/// leading gap, the cuts before it — fewer where the track begins sooner,
/// none for a plan that starts at the track's start.
///
/// What a movie whose writer puts a frame of sound before the mix fills it
/// from (`SoundBefore`, video_export_service.dart; 유저 2026-11-10, board
/// an-mp4-reopened-loses-its-first-9-ms-of-sound-Q2: 「범위 앞에 소리가 있으면
/// 그 소리」): these frames' mix is what the timeline sounds like up to the
/// plan's first frame, so a range written alone is handed the past it has
/// inside the whole film.
///
/// ⚠️A cut written alone has no leading gap in its plan
/// ([buildExportFramePlan]); it has one here, because the timeline does.
List<ExportFrameTask> exportFramesBefore(
  List<ExportFrameTask> plan,
  int count, {
  required Project project,
}) {
  final first = plan.firstOrNull;
  if (first == null) {
    return const [];
  }
  // Where the plan begins, on the track's axis.
  final begins = _onTheTrack(
    trackAxisOf(project),
    first.cut,
    first.frameIndex,
  );
  if (begins == null) {
    return const [];
  }
  final end = begins.frame;
  return [
    for (final placed in cutSpansOf(begins.track))
      for (
        var frame = math.max(
          end - count,
          placed.startFrame - placed.cut.leadingGapFrames,
        );
        frame < math.min(end, placed.endFrame);
        frame += 1
      )
        ExportFrameTask(cut: placed.cut, frameIndex: frame - placed.startFrame),
  ];
}

/// Lays every SE layer's audio clips onto the exported video's timeline,
/// in FRAMES on the export plan's own axis (frame 0 = the first exported
/// frame).
///
/// [plan] lists the exported frames in output order (contiguous per cut),
/// exactly what [VideoExportService] encodes — so a clip's offset is just
/// its position within its cut's block. Clips starting before the exported
/// range seek into the source instead of delaying; clips starting at or
/// past their cut's exported end are silent and dropped. Durations cap at
/// the cut's exported block, matching canvas playback (SE audio never
/// bleeds into the next cut); shorter sources simply end early (the mixer
/// plays silence past a source's last sample).
///
/// The result is the SAME schedule shape playback consumes — the export
/// mix renders through the same mixer, which is the whole point: what the
/// preview played is what the file holds.
/// One span, trimmed into the exported window [audibleStart, audibleEnd)
/// — or null when the window closed before it opened. The row's sound is
/// read at the frames the trimmed span sounds and its filters over the
/// span, as playback reads them ([ScheduledAudioClip.ofSpan]).
ScheduledAudioClip? _trimmedExportClip(
  SeAudioSpan span, {
  required _ExportWindow at,
  required Layer row,
}) {
  if (at.audibleEnd <= at.audibleStart) {
    return null;
  }
  return ScheduledAudioClip.ofSpan(
    span,
    startFrame: at.audibleStart,
    endFrameExclusive: at.audibleEnd,
    // The clip's offset trim seeks past the skipped file head on top of
    // any range clipping.
    clippedLead: at.audibleStart - at.spanExportStart,
    row: row,
  );
}

/// Where one span lands in the exported timeline: where the span begins
/// and the window it is trimmed into.
typedef _ExportWindow = ({
  int spanExportStart,
  int audibleStart,
  int audibleEnd,
});

/// One exported block: the frames of one cut, in plan order.
typedef _ExportBlock = ({int start, int end, int firstFrameIndex, Cut cut});

/// The block starting at [blockStart]: every following task that is still
/// the same cut belongs to it.
_ExportBlock _blockAt(int blockStart, List<ExportFrameTask> plan) {
  final cut = plan[blockStart].cut;
  var blockEnd = blockStart;
  while (blockEnd < plan.length && plan[blockEnd].cut.id == cut.id) {
    blockEnd += 1;
  }
  return (
    start: blockStart,
    end: blockEnd,
    firstFrameIndex: plan[blockStart].frameIndex,
    cut: cut,
  );
}

/// Legacy path: cut-owned SE layers (test fixtures; production cuts no
/// longer carry SE rows). Ends clamp at the cut's exported block.
Iterable<ScheduledAudioClip> _cutOwnedSpans(_ExportBlock block) sync* {
  for (final layer in block.cut.layers) {
    if (layer.kind != LayerKind.se || layer.muted) {
      continue;
    }
    for (final span in seAudioSpans(layer)) {
      final offsetFrames =
          block.start + (span.startFrame - block.firstFrameIndex);
      if (offsetFrames >= block.end) {
        continue;
      }
      final clip = _trimmedExportClip(
        span,
        at: (
          spanExportStart: offsetFrames,
          audibleStart: math.max(block.start, offsetFrames),
          audibleEnd: math.min(block.end, offsetFrames + span.lengthFrames),
        ),
        row: layer,
      );
      if (clip != null) {
        yield clip;
      }
    }
  }
}

/// Whether the block ENDING at [endIndex] runs straight on into the one
/// starting there, on the TRACK axis.
///
/// Contiguous = the next block's first exported frame sits exactly where
/// the previous cut ended on the track: back-to-back cuts, or a leading
/// gap the plan exports as black frames (the next task's frameIndex is
/// then the negative gap index, offsetting its cut's track start back to
/// the gap's first frame). A gap the plan SKIPS breaks the run — the
/// exported timeline collapsed it.
///
/// 🚨SYMMETRIC on purpose: BOTH blocks must be on [track] and both must
/// have a place on it. That is what lets the same question answer "does
/// this run continue?" looking forward and "did a run already reach me?"
/// looking back — one predicate, asked at two indices, rather than two
/// spellings of contiguity that could disagree.
bool _blocksContiguous(
  int endIndex, {
  required List<ExportFrameTask> plan,
  required Track track,
  required TrackAxis axis,
}) {
  if (endIndex <= 0 || endIndex >= plan.length) {
    return false;
  }
  final prevTask = plan[endIndex - 1];
  final nextTask = plan[endIndex];
  // Where the previous cut ends, and where the next block begins.
  final prevEnd = _onTheTrack(axis, prevTask.cut, prevTask.cut.duration);
  final nextStart = _onTheTrack(axis, nextTask.cut, nextTask.frameIndex);
  return prevEnd != null &&
      nextStart != null &&
      identical(prevEnd.track, track) &&
      identical(nextStart.track, track) &&
      prevTask.frameIndex == prevTask.cut.duration - 1 &&
      nextStart.frame == prevEnd.frame;
}

/// Where [cut]'s frame [frameIndex] stands on its track's axis
/// ([trackAxisOf]): the track that holds the cut, and the frame there —
/// null for a cut no track holds. ONE answer for each route that lays the
/// plan on the track: the frames before it ([exportFramesBefore]), a
/// block's sounds ([_trackOwnedSpans]) and where two blocks meet
/// ([_blocksContiguous]).
({Track track, int frame})? _onTheTrack(
  TrackAxis axis,
  Cut cut,
  int frameIndex,
) {
  final track = axis.trackByCutId[cut.id];
  final start = axis.startByCutId[cut.id];
  return track == null || start == null
      ? null
      : (track: track, frame: start + frameIndex);
}

/// Where the contiguous run starting at [block] ends in the plan: block
/// after block, for as long as each runs straight on into the next.
int _runEndFrom(
  _ExportBlock block, {
  required List<ExportFrameTask> plan,
  required Track track,
  required TrackAxis axis,
}) {
  var runEnd = block.end;
  while (_blocksContiguous(runEnd, plan: plan, track: track, axis: axis)) {
    final nextCutId = plan[runEnd].cut.id;
    while (runEnd < plan.length && plan[runEnd].cut.id == nextCutId) {
      runEnd += 1;
    }
  }
  return runEnd;
}

/// Whether this block is the one that lays the span reaching [exportPos]:
/// the block it STARTS in, or — only at a run start, where nothing before
/// it could have laid the span — a block it spills into from earlier.
///
/// ⚠️ONCE, and only once: a span crossing three blocks is laid by the
/// first of them and runs to its true end, so the two questions have to be
/// asked together or a spill-in gets a second copy.
bool _spanIsLaidAt(
  _ExportBlock block, {
  required int exportPos,
  required int lengthFrames,
  required bool isRunStart,
}) {
  if (exportPos >= block.start && exportPos < block.end) {
    return true;
  }
  return isRunStart &&
      exportPos < block.start &&
      exportPos + lengthFrames > block.start;
}

/// Track-owned SE rows: spans sit on the track's global axis and may
/// cross cut boundaries. Each span is laid ONCE — at the block where it
/// starts, or a run-start block it spills into — and runs to its true
/// end, clamped where the exported sequence stops being contiguous with
/// the track (a frame-subrange boundary, a skipped cut).
Iterable<ScheduledAudioClip> _trackOwnedSpans(
  _ExportBlock block, {
  required List<ExportFrameTask> plan,
  required TrackAxis axis,
}) sync* {
  final window = _onTheTrack(axis, block.cut, block.firstFrameIndex);
  if (window == null) {
    return;
  }
  final track = window.track;
  final windowTrackStart = window.frame;
  final runEnd = _runEndFrom(block, plan: plan, track: track, axis: axis);
  // A run STARTS here unless the block before it ran straight into this
  // one — the same contiguity, asked backwards. ⛔No `block.start == 0`
  // case: index zero has no block before it, which _blocksContiguous
  // already answers.
  final isRunStart = !_blocksContiguous(
    block.start,
    plan: plan,
    track: track,
    axis: axis,
  );

  for (final layer in track.seLayers) {
    if (layer.muted) {
      continue;
    }
    for (final span in seAudioSpans(layer)) {
      final exportPos = block.start + (span.startFrame - windowTrackStart);
      if (!_spanIsLaidAt(
        block,
        exportPos: exportPos,
        lengthFrames: span.lengthFrames,
        isRunStart: isRunStart,
      )) {
        continue;
      }
      final clip = _trimmedExportClip(
        span,
        at: (
          spanExportStart: exportPos,
          audibleStart: math.max(block.start, exportPos),
          audibleEnd: math.min(runEnd, exportPos + span.lengthFrames),
        ),
        row: layer,
      );
      if (clip != null) {
        yield clip;
      }
    }
  }
}

List<ScheduledAudioClip> buildExportAudioPlan({
  required List<ExportFrameTask> plan,
  Project? project,
}) {
  // THE walk, so the export axis and the playback axis cannot drift.
  final axis = trackAxisOf(project);
  final clips = <ScheduledAudioClip>[];
  var blockStart = 0;
  while (blockStart < plan.length) {
    final block = _blockAt(blockStart, plan);
    clips.addAll(_cutOwnedSpans(block));
    clips.addAll(_trackOwnedSpans(block, plan: plan, axis: axis));
    blockStart = block.end;
  }
  return clips;
}

/// Names the files a cel export writes, and keeps them UNIQUE.
///
/// 🚨Uniqueness is per RUN, not per cut or per label: two labels can hold
/// a cel of the same name and a flat naming puts them in one folder, so
/// the second write would silently replace the first. The bump (`_2`,
/// `_3`, …) is what the user sees instead of a missing file.
///
/// It takes the [base] rather than deriving it: the label planner spells
/// the base (`celGroupFileBase`) and this class owns only the folder, the
/// extension and the bump. A second, per-cel planner used to spell it
/// differently; it went unused once cels became label groups and was
/// removed with the frame-name rule (2026-09-09).
class ExportCelFileNamer {
  ExportCelFileNamer({required this.naming, required this.fileExtension});

  final ExportCelNaming naming;
  final String fileExtension;
  final Set<String> _used = <String>{};

  /// [cutName] is the export's reading of the cut — a 겸용 group joins its
  /// names — which is why it arrives as text rather than as the cut.
  String uniqueFileName({
    required String projectName,
    required String cutName,
    required String layerName,
    required String base,
  }) => _unused(
    _foldersOf(projectName, cutName, layerName),
    base,
    fileExtension,
  );

  /// A cut's DOCUMENT — its timesheet, its cut envelope — under the same
  /// rule: behind the project's and the cut's folders (a document is no
  /// layer's, so the layer's folder is not one of them), with the
  /// [extension] its own format writes, and never a name a cel of the run
  /// has taken.
  String uniqueDocumentName({
    required String projectName,
    required String cutName,
    required String base,
    required String extension,
  }) => _unused(_foldersOf(projectName, cutName), base, extension);

  /// The folders the naming rule makes, as the path a file name starts
  /// with ([ExportCelNamingFolders]).
  String _foldersOf(String projectName, String cutName, [String? layerName]) {
    final folder = [
      ?naming.projectFolderOf(projectName),
      ?naming.cutFolderOf(cutName),
      if (layerName != null) ?naming.layerFolderOf(layerName),
    ].join('/');
    return folder.isEmpty ? '' : '$folder/';
  }

  /// `[folders][base].[extension]`, bumped (`_2`, `_3`…) past every name
  /// the run has handed out ([bumpedOutputName]).
  String _unused(String folders, String base, String extension) {
    final name = claimedOutputName(
      '$base.$extension',
      _used,
      keyOf: (name) => '$folders$name',
    );
    return '$folders$name';
  }
}

/// The folders a naming rule makes, each by its own name — null where it
/// makes none: the project's and the cut's in what they wear around their
/// names ([ExportCelNaming.cutFolderName]), a layer's as it is.
///
/// The ONE spelling of them: the run's paths ([ExportCelFileNamer]) and the
/// Cels board's folder columns ask here, so a column cannot name a folder
/// the run does not make (I-153).
extension ExportCelNamingFolders on ExportCelNaming {
  String? projectFolderOf(String projectName) => projectFolder
      ? sanitizeExportFileComponent(projectFolderName.around(projectName))
      : null;

  String? cutFolderOf(String cutName) => cutFolder
      ? sanitizeExportFileComponent(cutFolderName.around(cutName))
      : null;

  String? layerFolderOf(String layerName) =>
      layerFolder ? sanitizeExportFileComponent(layerName) : null;
}

/// [name] as the [bump]-th output to wear it: `shot.png` becomes
/// `shot_2.png`, and a folder `CUT1` becomes `CUT1_2` — a folder's name has
/// no extension, whatever dots it holds ([isFolder]).
///
/// The ONE bump of the exports. A run gives it to the second file its own
/// naming rule calls the same ([ExportCelFileNamer]); the export window
/// gives it to the second output of one name among those that leave for one
/// place together (several jobs of a queue, handed over in one window).
String bumpedOutputName(String name, int bump, {required bool isFolder}) {
  final dot = isFolder ? -1 : name.lastIndexOf('.');
  return dot <= 0
      ? '${name}_$bump'
      : '${name.substring(0, dot)}_$bump${name.substring(dot)}';
}

/// [name] as [taken] lets it stand — itself, or its first bump
/// ([bumpedOutputName]) [taken] does not hold — held in [taken] from now on
/// by [keyOf] of it: where it goes and how the disk tells names apart.
String claimedOutputName(
  String name,
  Set<String> taken, {
  required String Function(String name) keyOf,
  bool isFolder = false,
}) {
  var claimed = name;
  for (var bump = 2; !taken.add(keyOf(claimed)); bump += 1) {
    claimed = bumpedOutputName(name, bump, isFolder: isFolder);
  }
  return claimed;
}

/// Makes a cut/layer name safe as a file-name component: characters Windows
/// forbids become '_', trailing dots/spaces are trimmed, and an empty result
/// falls back to 'untitled'.
String sanitizeExportFileComponent(String value) {
  final sanitized = value
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_')
      .replaceAll(RegExp(r'[. ]+$'), '')
      .trim();
  return sanitized.isEmpty ? 'untitled' : sanitized;
}

/// What an export is called while nobody has named it: what it covers —
/// [cut]'s name when it is of one cut; when it is of the whole (no [cut]),
/// the work's title and its episode as 작품 설정 holds them, joined by `_`
/// (AMMI + OP → AMMI_OP). The title is the one the paper forms print
/// (`TimesheetInfo.titleOr` — the project's name while the work has none),
/// and it stands alone while there is no episode.
///
/// 🗣️F-404 (유저 2026-10-19): 「시퀀스에서 범위 컷이면 파일 고스트텍스트를
/// 컷이름으로. 범위 프로젝트면 고스트텍스트 지금처럼 작품명_화수명으로.
/// 이미지는 기본적으로 현재컷이 대상인거니 고스트텍스트 컷이름. 콘티용지는
/// 범위 기본 프로젝트니 고스트텍스트를 똑같이 작품명_화수명으로」.
/// 🗣️F-404-Q1 (유저 2026-10-20): 「작품 설정의 작품명_화수로」. ↩️작품명_화수명
/// was read as the project's name — the name of the file it is saved as.
String unnamedExportName(Project project, {Cut? cut}) {
  final work = project.timesheetInfo;
  return sanitizeExportFileComponent(
    cut?.name ??
        [
          work.titleOr(project.name),
          if (work.episode.isNotEmpty) work.episode,
        ].join('_'),
  );
}
