import 'dart:collection';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/xdts_sheet_half.dart';
import 'package:anicel/src/services/export/tdts_builder.dart';
import 'package:anicel/src/services/export/xdts_builder.dart';

/// 🗣️I-161-Q12 (유저 2026-11-07): 「TDTS 를 더한다」 — one file of a cut's
/// sheet, its ACTION block (원화) in field 0 and its CELL block (동화) in
/// field 4, in the shape of the user's own 66 TDTS sheets (card
/// a-timesheet-exports-as-tdts). The fixture is made here, never a sample.
void main() {
  Layer cel(
    String id,
    List<(String name, int start, int length)> drawings, {
    LayerProcess process = LayerProcess.key,
  }) => Layer(
    id: LayerId(id),
    name: id,
    mark: LayerMark(process: process),
    frames: [
      for (final (name, _, length) in drawings)
        Frame(id: FrameId('$id$name'), duration: length, name: name),
    ],
    timeline: {
      for (final (name, start, length) in drawings)
        start: TimelineExposure.drawing(FrameId('$id$name'), length: length),
    },
  );

  Cut cutOf(List<Layer> rows) => Cut(
    id: const CutId('tdts-cut'),
    name: '12',
    duration: 12,
    canvasSize: const CanvasSize(width: 64, height: 36),
    metadata: const CutMetadata(scene: '3'),
    layers: [
      ...rows,
      Layer(
        id: const LayerId('se'),
        name: 'S1',
        kind: LayerKind.se,
        frames: [
          Frame(id: const FrameId('se-f'), duration: 4, name: 'あい'),
        ],
        timeline: {
          2: const TimelineExposure.drawing(FrameId('se-f'), length: 4),
        },
      ),
      Layer(
        id: const LayerId('cam'),
        name: 'CAM',
        kind: LayerKind.instruction,
        frames: const [],
        timeline: const {},
        instructions: SplayTreeMap.of({
          0: const InstructionEvent(instructionId: 'pan', length: 6),
        }),
      ),
    ],
  );

  final both = cutOf([
    cel('A', [('1', 0, 3), ('2', 5, 4)]),
    cel('B', [('1', 0, 12)]),
    cel(
      'a',
      [('1', 0, 2), ('2', 2, 2), ('3', 4, 2)],
      process: LayerProcess.inbetween,
    ),
  ]);

  String tdtsOf(Cut cut) => buildTdtsContent(
    cut: cut,
    cutLabel: cut.name,
    episode: 'EP',
    unnamedMark: InbetweenMark.one,
  );

  Map<String, dynamic> jsonOf(String content) =>
      jsonDecode(content.substring(content.indexOf('\n') + 1))
          as Map<String, dynamic>;

  Map<String, dynamic> sheetOf(String content) =>
      (jsonOf(content)['timeSheets'] as List).single as Map<String, dynamic>;

  Map<String, dynamic> tableOf(String content) =>
      (sheetOf(content)['timeTables'] as List).single as Map<String, dynamic>;

  /// Each track of [fieldId] in [table]'s fields: its frames as written.
  List<List<Map<String, dynamic>>> tracksOf(
    Map<String, dynamic> table,
    int fieldId,
  ) => [
    for (final track
        in ((table['fields'] as List).cast<Map<String, dynamic>>().singleWhere(
                  (field) => field['fieldId'] == fieldId,
                )['tracks']
                as List)
            .cast<Map<String, dynamic>>())
      (track['frames'] as List).cast<Map<String, dynamic>>(),
  ];

  /// What a track says: each frame it writes on, with its values joined
  /// (a record compares a list by identity).
  List<(int, String)> said(List<Map<String, dynamic>> frames) => [
    for (final frame in frames)
      (
        frame['frame'] as int,
        (((frame['data'] as List).first as Map<String, dynamic>)['values']
                as List<Object?>)
            .join(' '),
      ),
  ];

  test('the file is the TDTS identifier line, then its JSON at version 11',
      () {
    final content = tdtsOf(both);

    expect(content.split('\n').first, 'toeiDigitalTimeSheet Save Data');
    expect(jsonOf(content)['version'], 11);
  });

  test('🎯field 0 is the ACTION block as the XDTS 原画 file writes it, field '
      '4 the CELL block as the 動画 file does — one file of both', () {
    final table = tableOf(tdtsOf(both));
    List<List<(int, String)>> xdtsTracks(XdtsSheetHalf half) => [
      for (final track in tracksOf(
        // An XDTS holds its one table at the top.
        (jsonOf(
                  buildXdtsContent(
                    cut: both,
                    half: half,
                    cutLabel: both.name,
                    unnamedMark: InbetweenMark.one,
                  ),
                )['timeTables']
                as List)
            .single as Map<String, dynamic>,
        xdtsFieldCell,
      ))
        said(track),
    ];

    final action = [for (final track in tracksOf(table, 0)) said(track)];
    final cell = [for (final track in tracksOf(table, 4)) said(track)];

    expect(action, xdtsTracks(XdtsSheetHalf.genga));
    expect(cell, xdtsTracks(XdtsSheetHalf.douga));
    expect(action, hasLength(2), reason: 'A and B');
    expect(cell.single, [
      (0, '1'),
      (2, '2'),
      (4, '3'),
      (6, 'SYMBOL_NULL_CELL'),
    ]);
  });

  test('a value is one data item of id 0 in font colour 0, with no ring', () {
    final table = tableOf(tdtsOf(both));

    for (final fieldId in [0, 4]) {
      for (final track in tracksOf(table, fieldId)) {
        for (final frame in track) {
          expect(frame['data'], [
            {
              'fontColorId': 0,
              'id': 0,
              'values': ((frame['data'] as List).single as Map)['values'],
            },
          ]);
        }
      }
    }
  });

  test('the headers name fields 0 to 5; the dialog and camerawork fields '
      'are named and not written (a-timesheet-exports-as-tdts-Q1)', () {
    final table = tableOf(tdtsOf(both));

    expect(table['timeTableHeaders'], [
      {'fieldId': 0, 'names': ['A', 'B']},
      {'fieldId': 1, 'names': <String>[]},
      {'fieldId': 2, 'names': <String>[]},
      {'fieldId': 3, 'names': ['S1']},
      {'fieldId': 4, 'names': ['a']},
      {'fieldId': 5, 'names': ['CAM']},
    ]);
    expect([for (final field in table['fields'] as List) (field as Map)['fieldId']], [
      0,
      4,
    ]);
  });

  test('a block with no rows writes no field', () {
    final table = tableOf(
      tdtsOf(
        cutOf([
          cel('A', [('1', 0, 12)]),
        ]),
      ),
    );

    expect([for (final field in table['fields'] as List) (field as Map)['fieldId']], [
      0,
    ]);
  });

  test('the sheet is a fresh one: the cut, its episode and scene, the '
      'samples\' colours and an empty work slip of seven columns', () {
    final content = tdtsOf(both);
    final header = sheetOf(content)['header'] as Map<String, dynamic>;
    final table = tableOf(content);
    final slip = header['workSlip'] as Map<String, dynamic>;

    expect(sheetOf(content)['free'], isEmpty);
    expect(header['cut'], '12');
    expect(header['episode'], 'EP');
    expect(header['scene'], '3');
    expect(header['showHeadDummy'], false);
    expect(header['timeTableFontColors'], tdtsFontColors);
    expect(slip['memo'], '');
    expect(slip['processes'], hasLength(3));
    expect([
      for (final work in slip['works'] as List)
        ((work as Map)['tracks'] as List).length,
    ], [7, 7]);
    expect(table['duration'], 12);
    expect(table['name'], '12');
    expect(table['headDummykomas'], 24);
    expect(table['footDummykomas'], 24);
    expect(table['color'], 0);
  });
}
