import 'dart:collection';
import 'dart:convert';

import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/camera_moves.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/import/import_warning.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_document.dart'
    show sheetArtistMark;
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/xdts_sheet_half.dart';
import 'package:anicel/src/services/export/digital_sheet_terms.dart';
import 'package:anicel/src/services/export/tdts_builder.dart'
    show tdtsFileIdentifier;
import 'package:anicel/src/services/export/xdts_builder.dart'
    show xdtsFieldCamerawork;
import 'package:anicel/src/services/import/digital_sheet_reader.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timesheet/cut_sheet_document.dart';
import 'package:flutter_test/flutter_test.dart';

/// THE CAMERA ROW AND THE TRANSITION ROW ARE ON A DIGITAL SHEET AS ON THE
/// PRINTED ONE, the camera in the numbers Clip Studio writes one in (🗣️유저
/// 2026-12-19: 「xdts/tdts는 임포트 익스포트 다시한번 확인해서 다 가능하게.
/// 카메라지시 반영까지」, card a-digital-timesheet-comes-in-and-goes-out-
/// whole). ↩️The direction rows alone reached the files.
void main() {
  const cut301 = CutId('301');
  const cut302 = CutId('302');

  CameraPose pose(double x, double y, {double scale = 1, double turn = 0}) =>
      CameraPose(
        center: CanvasPoint(x: x, y: y),
        scale: scale,
        rotationDegrees: turn,
      );

  /// A cut of a cel row and a book over it, a memo on each side.
  Cut cut(CutId id, {required CutCamera camera, bool cameraOnSheet = true}) =>
      Cut(
        id: id,
        name: id.value,
        duration: 24,
        canvasSize: const CanvasSize(width: 800, height: 600),
        metadata: const CutMetadata(
          memo: '一',
          rightMemo: '右',
        ),
        layers: [
          for (final (name, kind, process) in [
            ('A', LayerKind.animation, LayerProcess.key),
            ('BOOK', LayerKind.image, LayerProcess.art),
          ])
            Layer(
              id: LayerId('$name-$id'),
              name: name,
              kind: kind,
              mark: LayerMark(process: process),
              frames: [
                Frame(id: FrameId('$name-$id-1'), duration: 1, name: '1'),
              ],
              timeline: {
                0: TimelineExposure.drawing(
                  FrameId('$name-$id-1'),
                  length: 24,
                ),
              },
            ),
          Layer(
            id: LayerId('camera-$id'),
            name: 'Camera',
            frames: const [],
            timeline: const {},
            kind: LayerKind.camera,
            onTimesheet: cameraOnSheet,
          ),
        ],
        camera: camera,
      );

  /// Two 24-frame cuts, an O.L over frames 18..29 and an F.O over the last
  /// six: 301 is drawn for 30 frames and so is 302, from the O.L's start.
  /// 301's camera pans over its frames 2 to 6, and from there pulls back as
  /// it turns, till 10.
  EditorSessionManager session({
    bool cameraOnSheet = true,
    bool transitionsOnSheet = true,
    Map<int, CameraPose> later = const {},
  }) {
    final s = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2026),
        cameraSize: const CanvasSize(width: 640, height: 360),
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 'T',
            cuts: [
              cut(
                cut301,
                cameraOnSheet: cameraOnSheet,
                camera: CutCamera(
                  keyframes: {
                    2: pose(400, 300),
                    6: pose(440, 300),
                    10: pose(440, 300, scale: 2, turn: 30),
                    ...later,
                  },
                ),
              ),
              cut(cut302, camera: CutCamera.empty()),
            ],
          ),
        ],
      ),
    );
    addTearDown(s.dispose);
    s.transitions.updateTransitionInstructions({
      18: const InstructionEvent(instructionId: 'ol', length: 12),
      42: const InstructionEvent(instructionId: 'fo', length: 6),
    });
    if (!transitionsOnSheet) {
      s.layerSwitches.toggleLayerTimesheet(s.activeTrack.transitionLayer.id);
    }
    s.selectCut(cut301);
    return s;
  }

  /// The camerawork field of a sheet's [table]: each track by its name, what
  /// it writes by the frame.
  Map<String, Map<int, List<String>>> cameraworksIn(
    Map<String, dynamic> table,
  ) {
    Map<String, dynamic>? fieldIn(String list) => (table[list] as List)
        .cast<Map<String, dynamic>>()
        .where((field) => field['fieldId'] == xdtsFieldCamerawork)
        .firstOrNull;
    final names = (fieldIn('timeTableHeaders')?['names'] as List?) ?? const [];
    final tracks = ((fieldIn('fields')?['tracks'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    for (final track in tracks) {
      final frames = [
        for (final frame in track['frames'] as List) (frame as Map)['frame'],
      ];
      expect(frames.toSet(), hasLength(frames.length), reason: 'each once');
    }
    return {
      for (final name in names) name as String: {},
      for (final track in tracks)
        names[track['trackNo'] as int] as String: {
          for (final frame
              in (track['frames'] as List).cast<Map<String, dynamic>>())
            frame['frame'] as int:
                (((frame['data'] as List).single as Map)['values'] as List)
                    .cast<String>(),
        },
    };
  }

  String xdtsOf(EditorSessionManager s, CutId id) => cutXdtsContent(
    s,
    cut: s.cutById(id)!,
    half: XdtsSheetHalf.genga,
    cutStartFrame: id == cut301 ? 0 : 24,
  );

  String tdtsOf(EditorSessionManager s, CutId id) => cutsTdtsContent(
    s,
    cuts: [s.cutById(id)!],
    cutStartFrameOf: (cut) => cut.id == cut301 ? 0 : 24,
  );

  Map<String, dynamic> jsonOf(String file) =>
      jsonDecode(file.substring(file.indexOf('\n') + 1))
          as Map<String, dynamic>;

  ({
    Map<String, Map<int, List<String>>> xdts,
    Map<String, Map<int, List<String>>> tdts,
  })
  written(EditorSessionManager s, CutId id) => (
    xdts: cameraworksIn(
      ((jsonOf(xdtsOf(s, id))['timeTables'] as List).single as Map)
          .cast<String, dynamic>(),
    ),
    tdts: cameraworksIn(
      ((((jsonOf(tdtsOf(s, id))['timeSheets'] as List).single
                      as Map)['timeTables']
                  as List)
              .single
          as Map).cast<String, dynamic>(),
    ),
  );

  testWidgets('🎯the camera\'s moves stand under its own name: the Toei\'s word '
      'where each starts, and on every frame where it stands', (tester) async {
    final s = session();
    final (:xdts, :tdts) = written(s, cut301);

    const frame = ['320.0', '180.0'];
    expect(xdts['Camera'], {
      2: ['PAN', '400.0', '300.0', '100.0', '0.0', ...frame],
      3: ['SYMBOL_HYPHEN', '410.0', '300.0', '100.0', '0.0', ...frame],
      4: ['SYMBOL_HYPHEN', '420.0', '300.0', '100.0', '0.0', ...frame],
      5: ['SYMBOL_HYPHEN', '430.0', '300.0', '100.0', '0.0', ...frame],
      // The key both moves stand on is the second's; a frame that shows
      // twice as much is 200%.
      6: ['Rotate TB', '440.0', '300.0', '100.0', '0.0', ...frame],
      7: ['SYMBOL_HYPHEN', '440.0', '300.0', '125.0', '7.5', ...frame],
      8: ['SYMBOL_HYPHEN', '440.0', '300.0', '150.0', '15.0', ...frame],
      9: ['SYMBOL_HYPHEN', '440.0', '300.0', '175.0', '22.5', ...frame],
      10: ['SYMBOL_HYPHEN', '440.0', '300.0', '200.0', '30.0', ...frame],
    });
    expect(
      tdts['Camera'],
      {
        for (final MapEntry(key: at, value: values) in xdts['Camera']!.entries)
          at: [
            switch (values.first) {
              'PAN' => '12',
              'Rotate TB' => '25',
              final lasting => lasting,
            },
            ...values.skip(1),
          ],
      },
      reason: 'the TDTS names a term by its place',
    );
    expect(written(s, cut302).xdts.keys, isNot(contains('Camera')));
  });

  // 🗣️유저 2026-12-25 (「그렇게 하자」): 「시트의 카메라란이 파일로 나간
  // 것이라 구간마다」. ↩️「이어지면 한 줄로」 (12-24).
  testWidgets('🎯a move that goes on through a key is called again on it', (
    tester,
  ) async {
    final s = session(
      later: {14: pose(440, 300, scale: 3, turn: 40)},
    );
    final (:xdts, :tdts) = written(s, cut301);
    Map<int, String> wordsOf(Map<int, List<String>> camera) => {
      for (final MapEntry(key: frame, value: values) in camera.entries)
        if (values.first != 'SYMBOL_HYPHEN') frame: values.first,
    };
    expect(wordsOf(xdts['Camera']!), {
      2: 'PAN',
      6: 'Rotate TB',
      10: 'Rotate TB',
    });
    expect(wordsOf(tdts['Camera']!), {2: '12', 6: '25', 10: '25'});
    expect(
      xdts['Camera']!.keys,
      [for (var frame = 2; frame <= 14; frame += 1) frame],
      reason: 'each frame of it, with where the camera stands',
    );
  });

  testWidgets('a move that runs on past the sheet is on it to its last frame', (
    tester,
  ) async {
    final s = session(
      later: {
        20: pose(440, 300, scale: 2, turn: 30),
        40: pose(500, 300, scale: 2, turn: 30),
      },
    );
    final (:xdts, :tdts) = written(s, cut301);
    for (final sheet in [xdts, tdts]) {
      expect(sheet['Camera']!.keys.where((frame) => frame >= 20), [
        for (var frame = 20; frame < 30; frame += 1) frame,
      ]);
    }
  });

  testWidgets('🎯an O.L is on the sheets of both its cuts, from each one\'s own '
      'first drawn frame, and a fade on its own', (tester) async {
    final s = session();
    final row = s.activeTrack.transitionLayer.name;
    Map<int, List<String>> lasting(int start, int length, String word) => {
      for (var frame = start; frame < start + length; frame += 1)
        frame: [if (frame == start) word else 'SYMBOL_HYPHEN'],
    };
    expect(written(s, cut301).xdts[row], lasting(18, 12, 'OL'));
    expect(written(s, cut302).xdts[row], {
      ...lasting(0, 12, 'OL'),
      ...lasting(24, 6, 'FO'),
    });
    expect(written(s, cut302).tdts[row], {
      ...lasting(0, 12, '4'),
      ...lasting(24, 6, '1'),
    });
  });

  testWidgets('🎯a screen change the Toei\'s program does not know is told of '
      'both its cuts, while its row is on the sheet', (tester) async {
    Set<ImportWarning> told(EditorSessionManager s, CutId id) => cutXdtsMisses(
      s,
      cut: s.cutById(id)!,
      cutStartFrame: id == cut301 ? 0 : 24,
    );
    const changes = {
      18: InstructionEvent(instructionId: null, length: 12, text: 'ワイプ風'),
      42: InstructionEvent(instructionId: 'fo', length: 6),
    };
    final s = session();
    s.transitions.updateTransitionInstructions(changes);
    for (final id in [cut301, cut302]) {
      expect(told(s, id), {xdtsTermToeiLacks(id.value, 'ワイプ風')});
    }

    final bare = session(transitionsOnSheet: false);
    bare.transitions.updateTransitionInstructions(changes);
    expect(told(bare, cut302), isEmpty);
  });

  testWidgets('a row taken off the timesheet is off the files', (tester) async {
    final bare = session(cameraOnSheet: false, transitionsOnSheet: false);
    final (:xdts, :tdts) = written(bare, cut301);
    expect(xdts, isEmpty);
    expect(tdts, {'1': isEmpty, '2': isEmpty}, reason: 'a fresh sheet\'s');
  });

  // 🗣️F-731 (유저 2026-12-20): 「tdts의 화수/서브타이틀칸엔 화수랑 타이틀을
  // 붙여서 쓰게하고 … 결과적으로 시트에 작업자로 표시되는 칸의 글자가
  // 들어가야함」.
  testWidgets('🎯a TDTS writes the episode, the title and the worker its '
      'printed sheet does — the project\'s name for a work with no title', (
    tester,
  ) async {
    final s = session();
    Map<String, dynamic> sheet() =>
        ((jsonOf(tdtsOf(s, cut301))['timeSheets'] as List).single as Map)
            .cast<String, dynamic>();
    (Object?, Object?) written() => (
      (sheet()['header'] as Map)['episode'],
      ((sheet()['timeTables'] as List).single as Map)['operatorName'],
    );
    expect(written(), ('P', ''));

    s.repository.updateProject(
      (project) => project.copyWith(
        timesheetInfo: project.timesheetInfo.copyWith(
          episode: '5',
          title: '題',
        ),
      ),
    );
    s.cutVerbs.setCutStaffName(cut301, sheetArtistMark, '甲');
    final printed = cutSheetDocument(
      s,
      cut: s.cutById(cut301)!,
      cutStartFrame: 0,
    );
    expect((printed.episode, printed.title, printed.artist), ('5', '題', '甲'));
    expect(written(), ('5 題', '甲'));
  });

  testWidgets('a TDTS has the cut\'s memos as one, the left\'s first', (
    tester,
  ) async {
    final table =
        ((jsonOf(tdtsOf(session(), cut301))['timeSheets'] as List).single
            as Map)['timeTables'] as List;
    expect((table.single as Map)['direction'], '一\n右');
  });

  testWidgets('🎯laid back on their cuts they change nothing, the words of a '
      'turn among them', (tester) async {
    final s = session();
    final before = s.repository.requireProject();
    for (final id in [cut301, cut302]) {
      for (final file in [xdtsOf(s, id), tdtsOf(s, id)]) {
        final sheet = readDigitalSheets(file, half: XdtsSheetHalf.genga)!.single.single;
        expect(sheet.cameraworks, isNotEmpty);
        if (file.startsWith(tdtsFileIdentifier)) {
          expect(sheet.books, [(boundary: 1, label: 'BOOK1')]);
          expect(sheet.memo, isNotEmpty);
        }
        s.digitalSheets.lay(sheet, cutId: id);
      }
    }
    expect(s.repository.requireProject(), before);
  });

  test('every move the camera row names has a word of the Toei\'s', () {
    CameraMove move(String term, {bool turning = false}) =>
        (from: 0, to: 12, term: term, turning: turning);
    expect(
      SplayTreeMap<String, String>.of({
        'zoom in': digitalSheetTermOfMove(move('tu')),
        'zoom out': digitalSheetTermOfMove(move('tb')),
        'pan': digitalSheetTermOfMove(move('pan')),
        'turning in': digitalSheetTermOfMove(move('tu', turning: true)),
        'turning out': digitalSheetTermOfMove(move('tb', turning: true)),
        'turning pan': digitalSheetTermOfMove(move('pan', turning: true)),
        'turn alone': digitalSheetTermOfMove(move(cameraTurnTerm)),
      }),
      {
        'zoom in': 'TU',
        'zoom out': 'TB',
        'pan': 'PAN',
        'turning in': 'Rotate TU',
        'turning out': 'Rotate TB',
        'turning pan': 'PAN',
        'turn alone': 'PAN',
      },
    );
    for (final turning in [false, true]) {
      for (final term in ['tu', 'tb', 'pan']) {
        expect(
          digitalSheetTerms,
          contains(digitalSheetTermOfMove(move(term, turning: turning))),
        );
      }
    }
  });
}
