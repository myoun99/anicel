import 'dart:convert';

import 'package:anicel/src/core/read_each_once.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/timeline_run_behavior.dart';
import 'package:flutter_test/flutter_test.dart';

/// Card a-cut-holds-four-thousand-objects-on-the-dart-heap (12-02): after
/// the one read held each id once, a file still read a value many rows and
/// blocks share as an object of its own each time — a row's mark (138 in
/// S5_BA's 168 rows), a block's end mark (62) and ghost stamp (60), a row's
/// or a drawing's name (115). Read in one read ([OneRead]), each is held
/// once.
void main() {
  // [json] as a file holds it: fresh from the bytes each time it is read.
  Map<String, dynamic> read(Map<String, dynamic> json) =>
      jsonDecode(jsonEncode(json)) as Map<String, dynamic>;

  (T, T) twice<T>(T Function() reader) => (reader(), reader());

  void heldOnce<T>(String what, T Function() reader) {
    final (apart, again) = twice(reader);
    expect(apart, again, reason: '⛔premise: $what reads the same value');
    expect(
      identical(apart, again),
      isFalse,
      reason: '⛔premise: read outside a read, $what is its own each time',
    );
    final (first, second) = OneRead().reading(() => twice(reader));
    expect(identical(first, second), isTrue, reason: '$what held once');
    expect(first, apart);
  }

  test('🎯a read holds one mark for each a row bears — a stage\'s and a '
      'paper\'s', () {
    heldOnce(
      'a stage\'s mark',
      () => LayerMark.fromJson(read({'process': 'conte'})),
    );
    final paper =
        const LayerMark.paper(LayerProcess.conte).toJson()
            as Map<String, dynamic>;
    heldOnce('a paper\'s mark', () => LayerMark.fromJson(read(paper)));
  });

  test('a read holds one end mark and one ghost stamp for each a block '
      'bears', () {
    final edge = const TimelineRunEdgeMark(
      mode: TimelineRunEdgeMode.hold,
    ).toJson();
    heldOnce('an end mark', () => TimelineRunEdgeMark.fromJson(read(edge)));
    final ghost = const TimelineRunEdgeGhost(
      side: TimelineRunEdgeSide.end,
      mode: TimelineRunEdgeMode.hold,
    ).toJson();
    heldOnce(
      'a ghost stamp',
      () => TimelineRunEdgeGhost.fromJson(read(ghost)),
    );
  });

  test('a read holds one string for each name a row or a drawing bears', () {
    final row = Layer(
      id: const LayerId('a-row'),
      name: 'BOOK',
      frames: const [],
    ).toJson();
    heldOnce('a row\'s name', () => Layer.fromJson(read(row)).name);
    final drawing = Frame(
      id: const FrameId('a-drawing'),
      duration: 1,
      strokes: const [],
      name: 'A1',
      seName: 'くさ',
    ).toJson();
    heldOnce('a drawing\'s name', () => Frame.fromJson(read(drawing)).name);
    heldOnce(
      'a drawing\'s SE name',
      () => Frame.fromJson(read(drawing)).seName,
    );
  });
}
