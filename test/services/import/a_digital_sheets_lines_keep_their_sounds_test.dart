import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/import/digital_sheet.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/import/digital_sheet_lines.dart';
import 'package:flutter_test/flutter_test.dart';

/// A SHEET'S DIALOG COLUMN LAID ON A TRACK'S SE ROW, over its one cut: a
/// line that is there already keeps its block, a line that moved takes its
/// sound along, and nothing outside the cut is touched.
void main() {
  Frame said(String id, String words, {String? speaker}) => Frame(
    id: FrameId(id),
    duration: 1,
    name: words.isEmpty ? null : words,
    seName: speaker,
  );

  Layer rowOf(Map<int, (Frame, int)> blocks, {List<String> heard = const []}) =>
      Layer(
        id: const LayerId('s1'),
        name: 'S1',
        kind: LayerKind.se,
        frames: {for (final (frame, _) in blocks.values) frame}.toList(),
        timeline: {
          for (final MapEntry(key: at, value: (frame, length))
              in blocks.entries)
            at: TimelineExposure.drawing(frame.id, length: length),
        },
        audioClips: [
          for (final id in heard)
            AudioClip(filePath: '$id.wav', frameId: FrameId(id)),
        ],
      );

  DigitalSheetLine line(int start, int length, String speaker, String words) =>
      (start: start, length: length, speaker: speaker, words: words);

  SheetLinesLaid lay(Layer row, List<DigitalSheetLine> lines) {
    var made = 0;
    return laySheetLines(
      row,
      lines,
      start: 100,
      duration: 48,
      nextFrameId: () => FrameId('new${made += 1}'),
    );
  }

  Map<int, (String, int)> blocksOf(Layer row) => {
    for (final MapEntry(key: at, value: exposure) in row.timeline.entries)
      at: ('${exposure.frameId!.value}', exposure.length!),
  };

  test('🎯a new line is a block with its speaker and its words, at the cut\'s '
      'own place on the track', () {
    final laid = lay(rowOf({}), [line(6, 12, 'TARO', 'ハロー')]).row;
    expect(blocksOf(laid), {106: ('new1', 12)});
    final frame = laid.frames.single;
    expect((frame.seName, frame.name), ('TARO', 'ハロー'));
  });

  test('🎯a line that is there is left as it is — its whole length too, where '
      'it runs on past the cut', () {
    final row = rowOf({
      106: (said('a', 'ハロー', speaker: 'TARO'), 12),
      140: (said('b', 'ワア'), 30),
    }, heard: ['a', 'b']);
    final laid = lay(row, [line(6, 12, 'TARO', 'ハロー'), line(40, 8, '', 'ワア')]);
    expect(laid.row, row);
    expect(laid.soundsLost, isEmpty);
  });

  test('🎯one that moved takes its drawing, and the sound on it, along', () {
    final row = rowOf({106: (said('a', 'ハロー'), 12)}, heard: ['a']);
    final laid = lay(row, [line(20, 10, '', 'ハロー')]);
    expect(blocksOf(laid.row), {120: ('a', 10)});
    expect(laid.row.audioClips.single.filePath, 'a.wav');
    expect(laid.soundsLost, isEmpty);
  });

  test('🚨what the sheet has not goes, and a sound that goes with it is told', () {
    final row = rowOf({
      90: (said('before', 'マエ'), 20),
      115: (said('gone', 'キエル'), 10),
      148: (said('after', 'アト'), 10),
    }, heard: ['before', 'gone', 'after']);
    final laid = lay(row, [line(30, 6, '', 'アラタ')]);
    expect(blocksOf(laid.row), {
      90: ('before', 10),
      130: ('new1', 6),
      148: ('after', 10),
    }, reason: 'the cut before and the cut after keep theirs');
    expect(laid.soundsLost, ['gone.wav']);
  });

  test('a line of another speaker is another line', () {
    final row = rowOf({106: (said('a', 'ハロー', speaker: 'TARO'), 12)});
    final laid = lay(row, [line(6, 12, 'JIRO', 'ハロー')]).row;
    expect(laid.frames.single.seName, 'JIRO');
  });
}
