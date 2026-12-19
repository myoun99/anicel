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

/// [row], an SE row of a track, with [lines] over the [duration] frames from
/// [start] on — both on the track's own axis — and nothing else there: what
/// a sheet's dialog column says of one cut. What lies outside stays, a
/// sound that comes in from the cut before keeping the part before.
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
  required int start,
  required int duration,
  required FrameId Function() nextFrameId,
}) {
  final end = start + duration;
  final there = [
    for (final MapEntry(key: at, value: exposure)
        in ghostFreeTimeline(row).entries)
      if (row.frameById(exposure.frameId!) case final frame?
          when at < end && at + exposure.length! > start)
        (
          frame: frame,
          start: math.max(at, start),
          end: math.min(at + exposure.length!, end),
        ),
  ];
  DialogueReader.hold();
  final kept = [
    for (final block in there)
      if (lines.any(
        (line) =>
            start + line.start == block.start &&
            start + line.start + line.length == block.end &&
            _says(block.frame, line),
      ))
        block,
  ];

  var laid = row;
  var from = start;
  for (final until in [...kept, (frame: null, start: end, end: end)]) {
    if (until.start > from) {
      laid = seRowClearedOver(
        laid,
        start: from,
        end: until.start,
        newFrameId: nextFrameId,
      );
    }
    from = until.end;
  }

  final moved = [
    for (final block in there)
      if (!kept.contains(block)) block.frame,
  ];
  final frames = {for (final frame in laid.frames) frame.id: frame};
  final clips = [...laid.audioClips];
  final timeline = {...laid.timeline};
  for (final line in lines) {
    if (kept.any((block) => block.start == start + line.start)) {
      continue;
    }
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
    timeline[start + line.start] = TimelineExposure.drawing(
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
