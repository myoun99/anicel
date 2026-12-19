import 'dart:math' as math;

import '../../models/audio_clip.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/import/digital_sheet.dart';
import '../../models/layer.dart';
import '../../models/se_take_placement.dart' show seRowClearedOver;
import '../../models/timeline_exposure.dart';
import '../../models/timeline_repeat.dart' show ghostFreeTimeline;
import '../dialogue_reader.dart';

/// A track's SE row with a sheet's lines on it ([laySheetLines]).
typedef SheetLinesLaid = ({
  Layer row,

  /// The sounds no block of it plays any more, by their files.
  List<String> soundsLost,
});

/// A stretch of a track's own axis, [end] not in it.
typedef TrackFrames = ({int start, int end});

/// The frames whose lines a sheet that runs over [sheet] says anew, laid on
/// a cut that stood over [cut] and was drawn for [drawn]: the cut's own, and
/// of the のりしろ it shares with the cuts beside it what both reach.
///
/// 🚨NOT EVERY FRAME THE SHEET RUNS OVER: one longer than the cut reaches
/// where the cut after it stood, whose lines stay where they are on the
/// track (🗣️유저 2026-07-26: 「컷 길이는 V트랙 조절이고 오디오는 오디오 트랙
/// 조절, 독립적인 글로벌 트랙 — 컷을 민다고 오디오는 안 바뀐다」). ↩️They
/// were cleared as the cut's, and the next cut lost its dialogue (a mutant
/// that cleared further still lived, 2026-12-20).
TrackFrames framesSaidAnew({
  required TrackFrames cut,
  required TrackFrames drawn,
  required TrackFrames sheet,
}) => (
  start: math.min(cut.start, math.max(drawn.start, sheet.start)),
  end: math.max(cut.end, math.min(drawn.end, sheet.end)),
);

typedef _Block = ({Frame frame, int start, int end});

/// [row], an SE row of a track, with [lines] over the frames of [over] — on
/// the track's own axis — and nothing else on those of [anew]
/// ([framesSaidAnew]): what a sheet's dialog column says of one cut. What
/// lies outside stays but where a new line is laid over it, a sound that
/// comes in from the cut before keeping the part before.
///
/// 🚨A LINE THAT IS THERE ALREADY IS NOT LAID AGAIN, SO IT KEEPS ITS SOUND.
/// A sheet holds a line's words and no file: a block as long, where the
/// sheet has it, saying the same, is left as it is — with its whole length
/// where it runs past the sheet's end — and one that moved takes its drawing
/// along, which its sound is on. The words are compared as the sheet writes
/// them, in kana ([sheetDialogueOf]), so a line of kanji stays one.
SheetLinesLaid laySheetLines(
  Layer row,
  List<DigitalSheetLine> lines, {
  required ({TrackFrames sheet, TrackFrames anew}) over,
  required FrameId Function() nextFrameId,
}) {
  final (:sheet, :anew) = over;
  final there = <_Block>[
    for (final MapEntry(key: at, value: exposure)
        in ghostFreeTimeline(row).entries)
      if (row.frameById(exposure.frameId!) case final frame?)
        (frame: frame, start: at, end: at + exposure.length!),
  ];
  DialogueReader.hold();
  bool isAt(_Block block, DigitalSheetLine line) =>
      sheet.start + line.start == math.max(block.start, sheet.start) &&
      sheet.start + line.start + line.length == math.min(block.end, sheet.end);
  final kept = [
    for (final block in there)
      if (lines.any((line) => isAt(block, line) && _says(block.frame, line)))
        block,
  ];
  final fresh = [
    for (final line in lines)
      if (!kept.any((block) => isAt(block, line))) line,
  ];
  final moved = [
    for (final block in there)
      if (!kept.contains(block) &&
          math.max(block.start, anew.start) <
              math.min(block.end, anew.end))
        block.frame,
  ];

  var laid = row;
  for (final gap in [
    ..._between(kept, anew),
    for (final line in fresh)
      (
        start: sheet.start + line.start,
        end: sheet.start + line.start + line.length,
      ),
  ]) {
    laid = seRowClearedOver(
      laid,
      start: gap.start,
      end: gap.end,
      newFrameId: nextFrameId,
    );
  }

  final frames = {for (final frame in laid.frames) frame.id: frame};
  final clips = [...laid.audioClips];
  final timeline = {...laid.timeline};
  for (final line in fresh) {
    final same = moved.indexWhere((frame) => _says(frame, line));
    final frame = same >= 0
        ? moved.removeAt(same)
        : Frame(
            id: nextFrameId(),
            duration: 1,
            name: line.words.isEmpty ? null : line.words,
            seName: line.speaker.isEmpty ? null : line.speaker,
          );
    if (!frames.containsKey(frame.id)) {
      frames[frame.id] = frame;
      clips.addAll(_soundsOf(row, frame.id));
    }
    timeline[sheet.start + line.start] = TimelineExposure.drawing(
      frame.id,
      length: line.length,
    );
  }
  DialogueReader.letGo();

  return (
    row: laid.copyWith(
      frames: frames.values.toList(),
      timeline: timeline,
      audioClips: clips,
    ),
    soundsLost: [
      for (final block in there)
        if (!frames.containsKey(block.frame.id))
          for (final clip in _soundsOf(row, block.frame.id)) clip.filePath,
    ],
  );
}

/// What of [stretch] no block of [kept], in their order, stands on.
Iterable<TrackFrames> _between(List<_Block> kept, TrackFrames stretch) sync* {
  var from = stretch.start;
  for (final block in kept) {
    if (block.start > from && from < stretch.end) {
      yield (start: from, end: math.min(block.start, stretch.end));
    }
    from = math.max(from, block.end);
  }
  if (from < stretch.end) {
    yield (start: from, end: stretch.end);
  }
}

/// Whether [frame]'s block is [line], as a sheet writes it.
bool _says(Frame frame, DigitalSheetLine line) {
  final words = celNumberOf(frame.name) ?? '';
  return (frame.seName ?? '') == line.speaker &&
      (words == line.words ||
          words.isNotEmpty &&
              sheetDialogueOf(words, frame.seReading) == line.words);
}

Iterable<AudioClip> _soundsOf(Layer row, FrameId frame) =>
    row.audioClips.where((clip) => clip.frameId == frame);
