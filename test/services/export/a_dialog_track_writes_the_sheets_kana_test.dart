import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/xdts_sheet_half.dart';
import 'package:anicel/src/services/dialogue_reader.dart';
import 'package:anicel/src/services/export/xdts_builder.dart';

/// The DIALOG track's first-frame values of a cut whose one SE row holds
/// [frames], each one frame after the last.
List<String> _dialogLines(List<Frame> frames) {
  final content = buildXdtsContent(
    half: XdtsSheetHalf.genga,
    cut: Cut(
      id: const CutId('kana'),
      name: '1',
      duration: frames.length * 2,
      canvasSize: const CanvasSize(width: 640, height: 360),
      layers: [
        Layer(
          id: const LayerId('se'),
          name: 'S1',
          kind: LayerKind.se,
          frames: frames,
          timeline: {
            for (var index = 0; index < frames.length; index += 1)
              index * 2: TimelineExposure.drawing(
                frames[index].id,
                length: 2,
              ),
          },
        ),
      ],
    ),
    cutLabel: '1',
    unnamedMark: InbetweenMark.one,
  );
  final json =
      jsonDecode(content.split('\n').skip(1).join('\n'))
          as Map<String, dynamic>;
  final timeTable =
      (json['timeTables'] as List<dynamic>).single as Map<String, dynamic>;
  final dialog = (timeTable['fields'] as List<dynamic>)
      .cast<Map<String, dynamic>>()
      .firstWhere((field) => field['fieldId'] == 3);
  return [
    for (final entry
        in (((dialog['tracks'] as List<dynamic>).single
                    as Map<String, dynamic>)['frames']
                as List<dynamic>)
            .cast<Map<String, dynamic>>())
      if (((entry['data'] as List<dynamic>).single
              as Map<String, dynamic>)['values']
          case [_, final String line])
        line,
  ];
}

void main() {
  test('🚨the XDTS file writes a line as the printed sheet does — in kana, '
      'a hand\'s reading over the draft (I-217)', () {
    final letGoes = DialogueReader.debugLetGoes;
    expect(
      _dialogLines([
        Frame(id: const FrameId('d'), duration: 2, name: '今日は良い天気ですね'),
        Frame(
          id: const FrameId('h'),
          duration: 2,
          name: '一人',
          seReading: (kana: 'ひとり', line: '一人'),
        ),
        Frame(id: const FrameId('k'), duration: 2, name: 'やめて'),
      ]),
      ['きょうはよいてんきですね', 'ひとり', 'やめて'],
    );
    expect(
      DialogueReader.debugLetGoes - letGoes,
      1,
      reason: 'its lines are read with the dictionary loaded once',
    );
  });
}
