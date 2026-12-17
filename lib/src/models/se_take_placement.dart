import 'dart:collection';

import 'audio_clip.dart';
import 'frame.dart';
import 'frame_id.dart';
import 'layer.dart';
import 'media_asset.dart';
import 'timeline_empty_gaps.dart';
import 'timeline_exposure.dart';

/// A landed take (REC1-B): the SE row's next state and the id of the new
/// instance carrying the recording.
class SeTakePlacement {
  const SeTakePlacement({required this.layer, required this.takeFrameId});

  final Layer layer;
  final FrameId takeFrameId;
}

/// Plans landing a recorded take on an SE row, tape-style: the take wins
/// every frame it covers, existing blocks lose exactly the overlap.
///
/// The row's axis is whatever [layer] itself uses — track-global for
/// track SE lanes, cut-local for cut-owned rows; the planner never maps.
///
/// Overlap policy (user decision, 07-22):
///  - a block fully inside the take span is REMOVED (its instance and
///    audio links garbage-collect when nothing else references them —
///    the sound file itself stays in the media pool);
///  - a block the take runs into loses its head, and its sound keeps
///    playing from the matching point INSIDE the file
///    ([AudioClip.offsetFrames] grows by the trimmed frames);
///  - a block the take starts inside keeps its head part; a remainder
///    past the take's end survives as a NEW instance (the head keeps the
///    original frame, so the tail needs its own to carry its own offset);
///  - a head-trimmed block whose instance is SHARED by other blocks
///    (footsteps reuse) also gets a new instance — bumping the shared
///    clip would shift every sibling's sound.
///
/// Ghost exposures are derived material and pass through untouched.
/// Breakdown offsets are a drawing-row concept and no SE row carries
/// them; trims go through [TimelineExposure.copyWith]'s normalization.
///
/// [newFrameId] mints ids for split/shared remainders. [name] and [seName]
/// write the new instance's dialogue and name tag — a placed sound's file
/// name and 「SE」, where a recorded take leaves both empty — and
/// [offsetFrames] is how far into the file its sound starts. Returns null
/// when [lengthFrames] < 1.
SeTakePlacement? planSeTakePlacement({
  required Layer layer,
  required int startFrame,
  required int lengthFrames,
  required String filePath,
  required FrameId takeFrameId,
  required FrameId Function() newFrameId,
  bool takeClipped = false,
  String? name,
  String? seName,
  int offsetFrames = 0,
}) {
  if (lengthFrames < 1 || startFrame < 0) {
    return null;
  }
  final cleared = seRowClearedOver(
    layer,
    start: startFrame,
    end: startFrame + lengthFrames,
    newFrameId: newFrameId,
  );
  return SeTakePlacement(
    layer: cleared.copyWith(
      frames: [
        ...cleared.frames,
        Frame(id: takeFrameId, duration: 1, name: name, seName: seName),
      ],
      timeline: SplayTreeMap.of(cleared.timeline)
        ..[startFrame] = TimelineExposure.drawing(
          takeFrameId,
          length: lengthFrames,
        ),
      audioClips: [
        ...cleared.audioClips,
        AudioClip(
          filePath: filePath,
          frameId: takeFrameId,
          offsetFrames: offsetFrames,
          clipped: takeClipped,
        ),
      ],
    ),
    takeFrameId: takeFrameId,
  );
}

/// [layer], an SE row, with the frames from [start] to [end] (exclusive)
/// cut out of its sounds the way tape is cut — what a take landing there
/// clears ([planSeTakePlacement]), and what a window of a track's rows
/// leaves outside (`TrackSeWindow.cutOut`, I-227): a block inside goes, a
/// block the range cuts keeps the part outside, its sound playing from
/// the matching point inside the file. An instance no block exposes any
/// more goes with its clips; [newFrameId] mints the ones a part needs of
/// its own.
Layer seRowClearedOver(
  Layer layer, {
  required int start,
  required int end,
  required FrameId Function() newFrameId,
}) {
  final splice = _TakeSplice(
    layer: layer,
    takeStart: start,
    takeEnd: end,
    newFrameId: newFrameId,
  );
  for (final entry in layer.timeline.entries) {
    splice.place(entry.key, entry.value);
  }
  final nextTimeline = splice.timeline;
  final referenced = <FrameId>{
    for (final exposure in nextTimeline.values)
      if (exposure.isDrawing && !exposure.ghost && exposure.frameId != null)
        exposure.frameId!,
  };
  return layer.copyWith(
    frames: [
      for (final frame in layer.frames)
        if (referenced.contains(frame.id)) frame,
      ...splice.clonedFrames,
    ],
    timeline: nextTimeline,
    audioClips: [
      for (final clip in layer.audioClips)
        if (referenced.contains(clip.frameId))
          if (splice.offsetBumps[clip.frameId] case final trimmed?)
            clip.copyWith(offsetFrames: clip.offsetFrames + trimmed)
          else
            clip,
      ...splice.clonedClips,
    ],
  );
}

/// The name tag a placed sound's block carries — the word a timesheet
/// writes for a sound, not a character's name (유저 2026-09-11: 「블록의
/// 이름을 SE(SE 고정. 타임시트에 캐릭터가 아니라 사운드 작성시 진짜로
/// SE라고 씀)」).
const placedSoundNameTag = 'SE';

/// The name tag and the words a placed sound's block is born with: what
/// [entry]'s preset says ([MediaPreset.seName] · [MediaPreset.dialogue]),
/// else [placedSoundNameTag] and [named] — the name the placement names
/// what it makes with ([mediaAssetNameFor]). On an SE row a block's words
/// are its frame's name.
({String seName, String words}) placedSoundBlockOf(
  MediaAsset? entry, {
  required String named,
}) => (
  seName: entry?.preset.seName ?? placedSoundNameTag,
  words: entry?.preset.dialogue ?? named,
);

/// The first of [rows], in their own order — the one order every panel
/// draws — with no block anywhere in [startFrame, startFrame +
/// lengthFrames): where a placed sound goes (유저 2026-09-11, 미디어 배치
/// 라운드 6: 「SE1부터 시작해서 뒤든 앞이든 겹치지 않는, 공간이 존재하는
/// 기존 SE행」). Null when every row is taken there — the caller makes a new
/// one. "Free" is [emptyGapsBetween]'s answer, the one the range create
/// already asks.
Layer? firstSeRowFreeFor(
  Iterable<Layer> rows, {
  required int startFrame,
  required int lengthFrames,
}) {
  for (final row in rows) {
    final gaps = emptyGapsBetween(row, startFrame, startFrame + lengthFrames);
    if (gaps.length == 1 &&
        gaps.single.startIndex == startFrame &&
        gaps.single.length == lengthFrames) {
      return row;
    }
  }
  return null;
}

/// Splicing a take into an SE row, block by block, the way tape is cut.
///
/// A block either misses the take entirely, is wholly covered by it, has
/// the take land INSIDE it (head plus a remainder), or is trimmed at one
/// end. Only three of those need a new instance, and which three is the
/// whole of this class.
class _TakeSplice {
  _TakeSplice({
    required this.layer,
    required this.takeStart,
    required this.takeEnd,
    required this.newFrameId,
  }) {
    // Sharing detection uses the row BEFORE the edit: an instance is
    // shared when more than one real block exposes it.
    for (final exposure in layer.timeline.values) {
      final frameId = exposure.frameId;
      if (exposure.isDrawing && !exposure.ghost && frameId != null) {
        _referenceCounts[frameId] = (_referenceCounts[frameId] ?? 0) + 1;
      }
    }
  }

  final Layer layer;
  final int takeStart;
  final int takeEnd;
  final FrameId Function() newFrameId;

  final _referenceCounts = <FrameId, int>{};
  final timeline = SplayTreeMap<int, TimelineExposure>();
  final clonedFrames = <Frame>[];
  final clonedClips = <AudioClip>[];

  /// Unshared head-trims: the instance's own clips slide into the file.
  final offsetBumps = <FrameId, int>{};

  void place(int blockStart, TimelineExposure exposure) {
    final length = exposure.length;
    if (!exposure.isDrawing || exposure.ghost || length == null) {
      timeline[blockStart] = exposure;
      return;
    }
    final blockEnd = blockStart + length;
    if (blockEnd <= takeStart || blockStart >= takeEnd) {
      timeline[blockStart] = exposure;
      return;
    }
    if (blockStart >= takeStart && blockEnd <= takeEnd) {
      return; // Fully covered: the take erased it.
    }
    final frameId = exposure.frameId;
    if (blockStart < takeStart) {
      // The head part keeps its instance and offset as-is; when the take
      // lands strictly INSIDE, what is left past it becomes a remainder.
      timeline[blockStart] = exposure.copyWith(length: takeStart - blockStart);
      if (blockEnd > takeEnd && frameId != null) {
        _addRemainder(
          sourceFrameId: frameId,
          source: exposure,
          remainderLength: blockEnd - takeEnd,
          trimmedFrames: takeEnd - blockStart,
        );
      }
      return;
    }
    // Head-trim: the block starts inside the take and survives past it.
    final trimmed = takeEnd - blockStart;
    if (frameId != null && (_referenceCounts[frameId] ?? 0) > 1) {
      // SHARED, so the surviving tail cannot move the instance everyone
      // else is reading — it gets one of its own.
      _addRemainder(
        sourceFrameId: frameId,
        source: exposure,
        remainderLength: blockEnd - takeEnd,
        trimmedFrames: trimmed,
      );
      return;
    }
    timeline[takeEnd] = exposure.copyWith(length: blockEnd - takeEnd);
    if (frameId != null) {
      offsetBumps[frameId] = trimmed;
    }
  }

  /// The remainder of a block past the take's end, carried by a fresh
  /// instance whose clips start [trimmedFrames] further into their files.
  void _addRemainder({
    required FrameId sourceFrameId,
    required TimelineExposure source,
    required int remainderLength,
    required int trimmedFrames,
  }) {
    final remainderId = newFrameId();
    clonedFrames.add(
      layer.frameById(sourceFrameId)!.copyWith(id: remainderId),
    );
    for (final clip in layer.audioClips) {
      if (clip.frameId == sourceFrameId) {
        clonedClips.add(
          clip.copyWith(
            frameId: remainderId,
            offsetFrames: clip.offsetFrames + trimmedFrames,
          ),
        );
      }
    }
    timeline[takeEnd] = source.copyWith(
      frameId: remainderId,
      length: remainderLength,
    );
  }
}
