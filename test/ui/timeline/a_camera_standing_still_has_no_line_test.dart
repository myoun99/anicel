import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/key_mark.dart' show KeyMark;
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/ui/canvas/flip_hud_controller.dart';
import 'package:anicel/src/ui/canvas/flip_hud_model.dart';
import 'package:anicel/src/ui/canvas/flip_hud_overlay.dart';
import 'package:anicel/src/ui/canvas/flip_hud_rows.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/scale_lane_form.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show timelineJoiningLineWidth;
import 'package:anicel/src/ui/timeline/timeline_frame_span_layout.dart';
import 'package:anicel/src/ui/timeline/timeline_lane_rows.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart';

/// 🗣️유저 2026-12-01: 「카메라지시란에 6f랑 15f랑 선이 이어져있거든?
/// 멈춘구간은 선 안긋도록」 · 「타임라인행도 끊도록 통일하자」 — the camera
/// keyed on 1f · 6f · 15f · 24f, panning 1f–6f, standing still 6f–15f and
/// panning on 15f–24f: a line over each pan, none over the stop, on the
/// timesheet's CAM column and on the camera row, one question
/// (`cameraMoves`) asked by both.
void main() {
  CameraPose at(double x) => CameraPose(center: CanvasPoint(x: x, y: 0));

  // Frames 0 · 5 · 14 · 23 are the sheet's 1f · 6f · 15f · 24f.
  final screenshot = {0: at(0), 5: at(40), 14: at(40), 23: at(80)};
  final pans = {0: at(0), 5: at(40), 14: at(80)};

  CutCamera keyed(Map<int, CameraPose> poses) => CutCamera(keyframes: poses);

  PropertyLaneRow cameraLane(Map<int, CameraPose> poses) => cameraUnionHeader(
    keyed(poses).track,
    defById: CameraInstructionSet.standard.defById,
  );

  group('the timesheet\'s CAM column', () {
    List<TimesheetCellKind> kindsOf(Map<int, CameraPose> poses) {
      final document = TimesheetDocument.fromCut(
        cut: Cut(
          id: const CutId('cut'),
          name: '1',
          duration: 24,
          canvasSize: const CanvasSize(width: 1920, height: 1080),
          layers: const [],
          camera: keyed(poses),
        ),
        projectName: 'P',
        fps: 24,
        pageSeconds: 6,
        instructionDefById: CameraInstructionSet.standard.defById,
      );
      return [
        for (final cell in document.columns
            .firstWhere((column) => column.kind == TimesheetColumnKind.camera)
            .cells)
          cell.kind,
      ];
    }

    List<int> rowsOf(List<TimesheetCellKind> kinds, TimesheetCellKind kind) => [
      for (final (row, each) in kinds.indexed)
        if (each == kind) row,
    ];

    test('🎯a line down each stretch it pans along, none down the one it '
        'stands still along — its four keys all written', () {
      final kinds = kindsOf(screenshot);

      expect(rowsOf(kinds, TimesheetCellKind.cameraKey), [0, 5, 14, 23]);
      expect(rowsOf(kinds, TimesheetCellKind.cameraSpan), [
        for (var row = 1; row < 5; row += 1) row,
        for (var row = 15; row < 23; row += 1) row,
      ]);
    });

    test('⛔전제: keys that move all the way are joined all the way', () {
      expect(rowsOf(kindsOf(pans), TimesheetCellKind.cameraSpan), [
        for (var row = 1; row < 14; row += 1)
          if (row != 5) row,
      ]);
    });
  });

  group('the camera row', () {
    test('its lane runs its line where its words are — a run to each stretch '
        'of moves, none over the stop', () {
      final lane = cameraLane(screenshot);

      expect(timelineKeysLineStretches(lane), [
        (first: 0, last: 5),
        (first: 14, last: 23),
      ]);
      expect([for (final word in lane.stretchWords) (word.from, word.to)], [
        (0, 5),
        (14, 23),
      ]);
    });

    test('moves that meet are one run, as the line was before a stop broke '
        'it', () {
      expect(timelineKeysLineStretches(cameraLane(pans)), [
        (first: 0, last: 14),
      ]);
    });

    test('a camera that never moves has its marks and no line', () {
      expect(
        timelineKeysLineStretches(cameraLane({2: at(9), 8: at(9)})),
        isEmpty,
      );
    });

    // 🗣️Q1 (유저 2026-12-02): 「키 행 전부」 · 「이걸 fx의 기본 규칙으로」.
    // ↩️Every other lane ran its first key to its last: the words were the
    // camera's.
    test('🎯a layer\'s transform header and its lanes break where they stand '
        'still too', () {
      final track = keyed(screenshot).track;
      final union = transformUnionHeader(track: track, expanded: false);
      expect(timelineKeysLineStretches(union), [
        (first: 0, last: 5),
        (first: 14, last: 23),
      ]);
      final position = transformPropertyLanes(
        track,
        scaleForm: const TwoScales(),
      ).firstWhere((lane) => lane.laneId == 'position');
      expect(timelineKeysLineStretches(position), [
        (first: 0, last: 5),
        (first: 14, last: 23),
      ]);
    });

    test('a lane that says no line runs its first key to its last', () {
      const lane = PropertyLaneRow(
        laneId: 'said-nothing',
        label: '',
        keyMarks: {0: KeyMark.linear, 5: KeyMark.linear, 9: KeyMark.linear},
      );
      expect(timelineKeysLineStretches(lane), [(first: 0, last: 9)]);
    });

    test('a ring stands on the run it is on alone', () {
      final spans = timelineUnionKeyMarkerSpans(
        keyPrefix: 'timeline',
        layer: Layer(
          id: const LayerId('camera'),
          name: 'Camera',
          kind: LayerKind.camera,
          frames: const [],
        ),
        lane: const PropertyLaneRow(
          laneId: 'transform-group',
          label: '',
          keyMarks: {
            0: KeyMark.linear,
            5: KeyMark.mixed,
            9: KeyMark.mixed,
            14: KeyMark.linear,
            23: KeyMark.linear,
          },
          keyLineStretches: [(first: 0, last: 5), (first: 14, last: 23)],
        ),
        crossExtent: 28,
        axis: Axis.horizontal,
      );
      expect(
        [
          for (final span in spans.cast<TimelineFrameSpan>())
            if (span.child case final TimelineLaneKeysLine line) line.rings,
        ],
        [
          [(cell: 5, band: 1.0)],
          <({int cell, double band})>[],
        ],
        reason: 'the ring on 9 stands on no run',
      );
    });

    test('🎯on the timeline: a line span over each run, under the words and '
        'the marks', () {
      final spans = timelineUnionKeyMarkerSpans(
        keyPrefix: 'timeline',
        layer: Layer(
          id: const LayerId('camera'),
          name: 'Camera',
          kind: LayerKind.camera,
          frames: const [],
        ),
        lane: cameraLane(screenshot),
        crossExtent: 28,
        axis: Axis.horizontal,
      ).cast<TimelineFrameSpan>();

      final lines = [
        for (final span in spans)
          if (span.child is TimelineLaneKeysLine) span,
      ];
      expect([for (final line in lines) line.placement], const [
        TimelineFrameSpanPlacement(startIndex: 0, endIndexExclusive: 6),
        TimelineFrameSpanPlacement(startIndex: 14, endIndexExclusive: 24),
      ]);
      expect(
        spans.take(2),
        lines,
        reason: 'UNDER the words and the marks',
      );
      expect({for (final line in lines) line.child.key}, hasLength(2));
    });
  });

  group('the flip window', () {
    final scheme = ColorScheme.fromSeed(seedColor: Colors.blue);

    /// The joining lines the frame window paints for [row].
    List<(Offset, Offset)> joins(FlipHudRow row) {
      final canvas = TestRecordingCanvas();
      FlipHudPainter(
        snapshot: FlipHudSnapshot(
          rows: [row],
          rowIndex: 0,
          frameIndex: 5,
          frameCount: 12,
        ),
        axis: FlipHudAxis.frame,
        frameStep: true,
        colorScheme: scheme,
        baseTextStyle: const TextStyle(fontSize: 11),
      ).paint(canvas, FlipHudMetrics.sizeFor(FlipHudAxis.frame));
      bool joining(Paint paint) =>
          (paint.strokeWidth - timelineJoiningLineWidth).abs() < 1e-6;
      return [
        for (final call in canvas.invocations)
          if (call.invocation.memberName == #drawLine &&
              joining(call.invocation.positionalArguments[2] as Paint))
            (
              call.invocation.positionalArguments[0] as Offset,
              call.invocation.positionalArguments[1] as Offset,
            ),
      ];
    }

    FlipHudRow cameraRow(Map<int, CameraPose> poses) {
      final union = cameraLane(poses);
      return flipHudLayerRow(
        Layer(
          id: const LayerId('camera'),
          name: 'Camera',
          kind: LayerKind.camera,
          frames: const [],
        ),
        withRuns: true,
        celNameAt: (_, _) => null,
        spanDefById: null,
        unionKeys: [
          for (final frame in union.keyedFrames) flipHudKeyRun(union, frame),
        ],
        keyLineStretches: union.keyLineStretches,
      );
    }

    // The screenshot's camera, small enough for the window's slots.
    final small = {1: at(0), 3: at(40), 7: at(40), 9: at(80)};

    test('🎯the camera row draws a line over each run, none over the stop', () {
      final lines = joins(cameraRow(small));

      expect(lines, hasLength(2));
      const cell = FlipHudMetrics.frameCellWidth;
      final [(pan, panEnd), (onward, onwardEnd)] = lines;
      expect(panEnd.dx - pan.dx, closeTo(2 * cell, 1e-6));
      expect(onward.dx - panEnd.dx, closeTo(4 * cell, 1e-6), reason: 'stop');
      expect(onwardEnd.dx - onward.dx, closeTo(2 * cell, 1e-6));
    });

    test('⛔전제: a row that says nothing runs its first key to its last', () {
      final row = cameraRow(small);
      expect(
        joins(
          FlipHudRow(
            name: row.name,
            kind: row.kind,
            runs: row.runs,
            holdsDrawings: false,
          ),
        ),
        hasLength(1),
      );
    });

    test('a camera lane twirled down carries what its lane says', () {
      const lane = PropertyLaneRow(
        laneId: 'position',
        label: 'Position',
        keyMarks: {0: KeyMark.linear, 9: KeyMark.linear},
        keyLineStretches: [],
      );
      expect(
        flipHudLaneRow(
          lane,
          kind: LayerKind.camera,
          withRuns: true,
        ).keyLineStretches,
        isEmpty,
      );
    });
  });
}
