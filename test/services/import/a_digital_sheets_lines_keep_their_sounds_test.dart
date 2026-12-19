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

  /// [lines] laid by a sheet of frames 100 to 148 — on a cut that stood there,
  /// or had the frames of [anew].
  SheetLinesLaid lay(
    Layer row,
    List<DigitalSheetLine> lines, {
    TrackFrames anew = (start: 100, end: 148),
  }) {
    var made = 0;
    return laySheetLines(
      row,
      lines,
      over: (sheet: (start: 100, end: 148), anew: anew),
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

  // 🗣️유저 2026-07-26: 「컷을 민다고 오디오는 안 바뀐다」 — ↩️a sheet longer than
  // its cut cleared the lines of the cut after it.
  test('🚨a sheet longer than its cut leaves the lines of the cut after where '
      'they are, all but what a line of its own is laid over', () {
    final row = rowOf({
      106: (said('gone', 'キエル'), 6),
      126: (said('next', 'ツギ'), 6),
      140: (said('over', 'ウエ'), 12),
    }, heard: ['gone', 'next', 'over']);
    final laid = lay(row, [
      line(44, 4, '', 'アラタ'),
    ], anew: (start: 100, end: 124));
    expect(blocksOf(laid.row), {
      126: ('next', 6),
      140: ('over', 4),
      144: ('new2', 4),
      148: ('new1', 4),
    }, reason: 'cut as tape is, its two parts outside the new line');
    expect(laid.soundsLost, ['gone.wav']);
  });

  test('a line the cut after has where the sheet says the same is left to it', () {
    final row = rowOf({126: (said('next', 'ツギ'), 6)}, heard: ['next']);
    final laid = lay(row, [
      line(26, 6, '', 'ツギ'),
    ], anew: (start: 100, end: 124));
    expect(laid.row, row);
  });

  test('a cut the sheet makes shorter loses the lines of its end', () {
    final row = rowOf({150: (said('end', 'オワリ'), 6)}, heard: ['end']);
    final laid = lay(row, const [], anew: (start: 100, end: 160));
    expect(blocksOf(laid.row), isEmpty);
    expect(laid.soundsLost, ['end.wav']);
  });

  test('a cut that had no frames yet has no line to lose, not the one that runs '
      'in from the cut before', () {
    final row = rowOf({90: (said('before', 'マエ'), 20)}, heard: ['before']);
    final laid = lay(row, [
      line(30, 6, '', 'マエ'),
    ], anew: (start: 100, end: 100));
    expect(blocksOf(laid.row), {90: ('before', 20), 130: ('new1', 6)});
  });

  test('🎯what a sheet says anew: the cut\'s own frames, and of the のりしろ what '
      'both reach', () {
    const cut = (start: 100, end: 124);
    const drawn = (start: 94, end: 130);
    for (final (sheet, anew) in [
      (drawn, drawn),
      ((start: 100, end: 148), (start: 100, end: 130)),
      ((start: 100, end: 112), cut),
      ((start: 90, end: 126), (start: 94, end: 126)),
    ]) {
      expect(
        framesSaidAnew(cut: cut, drawn: drawn, sheet: sheet),
        anew,
        reason: '$sheet',
      );
    }
  });

  test('a line of another speaker is another line', () {
    final row = rowOf({106: (said('a', 'ハロー', speaker: 'TARO'), 12)});
    final laid = lay(row, [line(6, 12, 'JIRO', 'ハロー')]).row;
    expect(laid.frames.single.seName, 'JIRO');
  });
}
