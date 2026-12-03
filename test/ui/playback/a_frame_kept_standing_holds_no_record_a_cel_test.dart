// 🚨A FRAME KEPT STANDING HOLDS NO RECORD A CEL (card
// conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file, A2,
// 12-03). A reading is kept for every frame the walk signs — on a
// storyboard of 1,500 cuts, the film's every frame as conte play begins —
// and a record each of the cels it read was 17.4 of the 61.9 MB the UI
// isolate's live heap grew by over ten seconds of that play, beside the
// lists that held them (Surface Pro 11, 12-03). Its cels are one list and
// what they were read at another (`_CelsAsRead`); what each stands for, the
// frames' own tests (a_frame_key_is_read_once_while_its_tree_stands_test
// .dart).
//
// Pinned by the reading's shape, not by a heap's count: a record type back
// among what it keeps brings a record a cel back with it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final source = File(
    'lib/src/ui/playback/frame_pictures.dart',
  ).readAsStringSync();

  test('a frame\'s reading keeps its cels as they were read', () {
    final reading = RegExp(
      r'typedef _Stood = \(\{(.*?)\}\);',
      dotAll: true,
    ).firstMatch(source);

    expect(reading, isNotNull, reason: '⛔premise: the reading is a record');
    expect(reading!.group(1), contains('_CelsAsRead cels'));
  });

  test('what it keeps of them is lists of keys and of numbers — no record',
      () {
    final kept = RegExp(
      r'final class _CelsAsRead \{(.*?)\n\}',
      dotAll: true,
    ).firstMatch(source);

    expect(kept, isNotNull, reason: '⛔premise: they are kept as one');
    final fields = RegExp(
      r'^  (?:late )?final (.+?) _\w+(?: = .*)?;$',
      multiLine: true,
    ).allMatches(kept!.group(1)!).map((field) => field.group(1)).toList();
    expect(fields, ['List<BrushFrameKey>', 'List<int>']);
  });
}
