// 🚨A FRAME KEPT STANDING HOLDS NO TREE (card
// conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file, 관제
// 12-03 14:0x: 「스탠드 항목에 트리 필드가 없다는 것을 시험이 본다」). A
// reading is kept for every frame the walk signs — on a storyboard of 1,500
// cuts, the film's every frame as conte play begins — and the tree each was
// read from was most of what the readings held: 80 of the 109 MB the UI
// isolate's heap grew by over ten seconds of that play (Surface Pro 11,
// 12-03). The frame in the making holds its tree for its making alone
// (`FramePictures._treeInTheMaking`; how long, a_frame_key_is_read_once_
// while_its_tree_stands_test.dart).
//
// Pinned by the reading's shape, not by a heap's count: a field of the tree
// back on the record brings every frame's tree back with it.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a frame\'s reading kept under the stamp has no field of a tree', () {
    final source = File(
      'lib/src/ui/playback/frame_pictures.dart',
    ).readAsStringSync();
    final reading = RegExp(
      r'typedef _Stood = \(\{(.*?)\}\);',
      dotAll: true,
    ).firstMatch(source);

    expect(reading, isNotNull, reason: '⛔premise: the reading is a record');
    final fields = reading!.group(1)!;
    expect(fields, contains('FramePictureKey key'), reason: '⛔premise');
    expect(fields, isNot(contains('CompositeNode')));
  });
}
