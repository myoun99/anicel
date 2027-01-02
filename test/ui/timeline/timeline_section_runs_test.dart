import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_section_policy.dart';
import 'package:anicel/src/ui/timeline/timeline_section_runs.dart';

Layer _layer(String id, LayerKind kind) => Layer(
  id: LayerId(id),
  name: id,
  kind: kind,
  frames: const [],
  timeline: const {},
);

void main() {
  const metrics = TimelineGridMetrics.defaults;

  group('timelineSectionRuns', () {
    test('groups consecutive rows by section; lanes join their layer', () {
      final camera = _layer('cam', LayerKind.camera);
      final rows = buildTimelineDisplayRows(
        layers: [
          _layer('cel-a', LayerKind.animation),
          _layer('se-1', LayerKind.se),
          _layer('se-2', LayerKind.se),
          camera,
        ],
        expandedLayerIds: {camera.id},
        lanesForLayer: (layer) => layer.kind == LayerKind.camera
            ? const [
                PropertyLaneRow(
                  laneId: 'position',
                  label: 'Position',
                  keyMarks: {},
                ),
              ]
            : const [],
      );

      final runs = timelineSectionRuns(rows);

      expect(runs, [
        const TimelineSectionRun(
          section: TimelineSection.drawing,
          startRowIndex: 0,
          rowCount: 1,
        ),
        const TimelineSectionRun(
          section: TimelineSection.se,
          startRowIndex: 1,
          rowCount: 2,
        ),
        // Camera layer row + its expanded lane row.
        const TimelineSectionRun(
          section: TimelineSection.camera,
          startRowIndex: 3,
          rowCount: 2,
        ),
      ]);
    });

    test('a hidden section contributes no rows and no run at all', () {
      final rows = buildTimelineDisplayRows(
        layers: [
          _layer('cel-a', LayerKind.animation),
          _layer('se-1', LayerKind.se),
          _layer('cam', LayerKind.camera),
        ],
        expandedLayerIds: const {},
        lanesForLayer: (_) => const [],
        hiddenSections: const {TimelineSection.se},
      );

      final runs = timelineSectionRuns(rows);

      expect(rows, hasLength(2));
      expect(runs.map((run) => run.section), [
        TimelineSection.drawing,
        TimelineSection.camera,
      ]);
      final edges = timelineRowEdgesOf(rows, metrics);
      expect(edges.total, metrics.layerRowHeight * 2);
      expect(
        timelineSectionRunExtent(runs[1], edges),
        metrics.layerRowHeight,
      );
    });

    // A drawing row riding the direction row or the camera, and a direction
    // row in a drawing folder, stand among rows of another section
    // (`SectionPlaces`). By its own kind each cut that section's bracket in
    // two — two brackets of one key —, and hid without the rows it stands by.
    group('a row is in the section it stands in, whatever its kind', () {
      final stack = [
        _layer('cel', LayerKind.animation),
        _layer('told', LayerKind.instruction).copyWith(
          folderId: const LayerId('folder'),
        ),
        _layer('folder', LayerKind.folder),
        _layer('se', LayerKind.se),
        _layer('under', LayerKind.instruction),
        _layer('on-direction', LayerKind.animation).copyWith(
          attachedToLayerId: const LayerId('under'),
        ),
        _layer('on-camera', LayerKind.animation).copyWith(
          attachedToLayerId: const LayerId('cam'),
          attachedPlacement: AttachedPlacement.below,
        ),
        _layer('cam', LayerKind.camera),
      ];
      List<TimelineDisplayRow> rows([
        Set<TimelineSection> hidden = const {},
      ]) => buildTimelineDisplayRows(
        layers: stack.reversed.toList(),
        stack: stack,
        expandedLayerIds: {const LayerId('on-camera')},
        lanesForLayer: (_) => const [
          PropertyLaneRow(laneId: 'position', label: 'Position', keyMarks: {}),
        ],
        hiddenSections: hidden,
      );

      test('one run a section', () {
        expect(
          [
            for (final run in timelineSectionRuns(rows()))
              (run.section, run.rowCount),
          ],
          [
            (TimelineSection.camera, 5),
            (TimelineSection.se, 1),
            (TimelineSection.drawing, 3),
          ],
        );
      });

      test('it hides and shows with it', () {
        List<String> shown(TimelineSection hidden) => [
          for (final row in rows({hidden}))
            if (!row.isLane) row.layer.id.value,
        ];
        expect(shown(TimelineSection.camera), ['se', 'folder', 'told', 'cel']);
        expect(shown(TimelineSection.drawing), [
          'cam',
          'on-camera',
          'on-direction',
          'under',
          'se',
        ]);
      });
    });
  });
}
