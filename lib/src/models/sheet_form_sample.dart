import 'camera_instruction.dart';
import 'camera_pose.dart';
import 'canvas_point.dart';
import 'canvas_size.dart';
import 'cut.dart';
import 'cut_camera.dart';
import 'cut_id.dart';
import 'cut_metadata.dart';
import 'frame.dart';
import 'frame_id.dart';
import 'layer.dart';
import 'layer_id.dart';
import 'layer_kind.dart';
import 'layer_mark.dart';
import 'layer_process.dart';
import 'timeline_exposure.dart';
import 'timesheet_sheet_kind.dart';
import 'user_sheet_form.dart';
import 'xdts_sheet_form.dart';

/// The words a sample sheet writes: a speaker and a line in the SE column,
/// and the page's memo — in the language the sheet is written in.
typedef SheetSampleWords = ({String name, String dialogue, String memo});

/// THE CUT A COMPANY'S PAPER IS SHOWN WITH WHILE IT IS FITTED (🗣️I-197-Q4,
/// 유저 2026-12-09: 「미리보기로 액션란 se란 카메라란같은곳에 써줘서
/// 알기쉽게하기. 각 블록당 1개 넣으면되고 좌우로는 해당 칸에 전부 넣기 … se는
/// 12코마부터 18코마까지 내용은 이름 대사」): every column of every block —
/// each ACTION and CELL column, the SE column and each camera column — with
/// one entry a body, the SE's from frame 12 to 18, so the paper shows where
/// each kind of value prints on it. It prints as any cut does, beside the
/// cuts' own (`sampleSheetDocument`, its SE rows the track's).
({Cut cut, List<Layer> seLayers}) sheetFormSample(
  UserSheetForm form, {
  required SheetSampleWords words,
}) {
  final starts = [
    for (var body = 0; body < form.bodyAmount; body += 1)
      body * XdtsSheetForm.bodyRows,
  ];
  const cutId = CutId('sample');
  final cut = Cut(
    id: cutId,
    name: '1',
    duration: starts.length * XdtsSheetForm.bodyRows,
    canvasSize: _canvas,
    metadata: CutMetadata(
      sheetKind: CompanySheet(form),
      pageNotes: [words.memo],
    ),
    camera: _sampleCamera(starts),
    layers: [
      for (var column = 0; column < form.keyColAmount; column += 1)
        _sampleCels(starts, 'action', _letter(column), LayerMark.none),
      for (var column = 0; column < form.cellsColAmount; column += 1)
        _sampleCels(
          starts,
          'cel',
          _letter(column),
          const LayerMark(process: LayerProcess.inbetween),
        ),
      for (var column = 1; column < form.cameraColAmount; column += 1)
        _sampleCameraWriting(starts, column),
      Layer(
        id: LayerId('${cutId.value}-camera'),
        name: 'Camera',
        kind: LayerKind.camera,
        frames: const [],
      ),
    ],
  );
  return (cut: cut, seLayers: [_sampleSe(starts, words)]);
}

// A cel's run, and where the SE's line and a camera's writing stand in a
// body: frame 12 is the twelfth, the eleventh after the body's first.
const _celRun = 6;
const _seFrom = 11;
const _seRun = 7;
const _cameraFrom = 24;
const _cameraRun = 12;

/// A drawing column of [block] named [name]: cel 1 at each body's start.
Layer _sampleCels(
  List<int> starts,
  String block,
  String name,
  LayerMark mark,
) => _onceABody(
  starts,
  Layer(
    id: LayerId('sample-$block-$name'),
    name: name,
    mark: mark,
    frames: [Frame(id: FrameId('sample-$block-$name'), duration: 1, name: '1')],
  ),
  run: _celRun,
);

/// The SE row: the speaker's line from frame 12 to 18 of each body.
Layer _sampleSe(List<int> starts, SheetSampleWords words) => _onceABody(
  starts,
  Layer(
    id: const LayerId('sample-se'),
    name: 'SE',
    kind: LayerKind.se,
    frames: [
      Frame(
        id: const FrameId('sample-se-line'),
        duration: _seRun,
        name: words.dialogue,
        seName: words.name,
      ),
    ],
  ),
  from: _seFrom,
  run: _seRun,
);

/// [row], its one frame shown in each body [from] its first frame on, for
/// [run] frames.
Layer _onceABody(
  List<int> starts,
  Layer row, {
  int from = 0,
  required int run,
}) => row.copyWith(
  timeline: {
    for (final start in starts)
      start + from: TimelineExposure.drawing(row.frames.single.id, length: run),
  },
);

/// The first camera column is the cut's camera: a key a camera run apart
/// in each body.
CutCamera _sampleCamera(List<int> starts) => CutCamera(
  keyframes: {
    for (final start in starts) ...{
      start + _cameraFrom: _pose,
      start + _cameraFrom + _cameraRun: _pose,
    },
  },
);

/// The other camera columns: a camera writing each, in each body.
Layer _sampleCameraWriting(List<int> starts, int column) => Layer(
  id: LayerId('sample-camera-$column'),
  name: 'CAM ${column + 1}',
  kind: LayerKind.instruction,
  frames: const [],
  instructions: {
    for (final start in starts)
      start + _cameraFrom: const InstructionEvent(
        instructionId: 'pan',
        length: _cameraRun,
        valueA: 'A',
        valueB: 'B',
      ),
  },
);

/// The [column]th column's name — A, B, … as a sheet heads its columns.
String _letter(int column) => String.fromCharCode(0x41 + column % 26);

const CanvasSize _canvas = CanvasSize(width: 1920, height: 1080);

final CameraPose _pose = CameraPose(center: CanvasPoint(x: 960, y: 540));
