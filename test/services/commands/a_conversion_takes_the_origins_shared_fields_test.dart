import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte/conte_camera_room.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/drawing_guide.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timesheet_sheet_kind.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/commands/cut_command_coordinator.dart';
import 'package:anicel/src/services/editing/editing_session_state.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/project_lookup.dart';
import 'package:anicel/src/services/project_repository.dart';

/// 🗣️유저 2026-12-17 04:37 (a-duplicated-or-pasted-cut-drops-its-drawing-
/// guides-Q1 = a): 「원본 것으로 (그림처럼 원본 승리)」 — two cuts drawn
/// apart and then made one 겸용 (「兼用カットに変換」) come out sharing the
/// origin's guides, colour label, sheet, conte room, fixed lines and staff,
/// as a 겸용 made of the origin starts with them.
void main() {
  const origin = CutId('origin');
  const target = CutId('target');
  const targetSibling = CutId('target-sibling');

  final mirror = CutGuides(
    guides: [
      DrawingGuide(
        id: const GuideId('mirror'),
        name: 'Mirror',
        shape: SymmetryShape(
          axis: GuideAxis(
            origin: CanvasPoint(x: 50, y: 50),
            angleDegrees: 90,
          ),
          lineCount: 2,
        ),
      ),
    ],
    activeSymmetryId: const GuideId('mirror'),
  );

  const dressed = CutMetadata(
    mark: LayerMark(process: LayerProcess.key),
    staff: {'key': 'Origin'},
    sheetKind: TimesheetSheetKind.threeSeconds,
    conteCameraRoom: ConteCameraRoom.grows,
    conteFixedText: false,
    sheetFixedText: false,
  );

  Cut cut(CutId id, {CutGuides? guides, CutMetadata? metadata}) => Cut(
    id: id,
    name: id.value,
    layers: [Layer(id: LayerId('a-${id.value}'), name: 'A', frames: const [])],
    duration: 12,
    canvasSize: const CanvasSize(width: 100, height: 100),
    guides: guides,
    metadata: metadata ?? const CutMetadata(),
  );

  LayerLinkMember member(CutId cutId) => LayerLinkMember(
    trackId: const TrackId('t'),
    cutId: cutId,
    layerId: LayerId('a-${cutId.value}'),
  );

  ProjectRepository repositoryOf(
    List<Cut> cuts, {
    List<LayerLinkMember> linked = const [],
  }) => ProjectRepository(
    initialProject: Project(
      id: const ProjectId('p'),
      name: 'P',
      createdAt: DateTime.utc(2026, 12, 18),
      tracks: [Track(id: const TrackId('t'), name: 'V', cuts: cuts)],
      linkRegistry: LayerLinkRegistry(
        groups: [
          if (linked.isNotEmpty)
            LayerLinkGroup(id: 'link-a', members: linked),
        ],
      ),
    ),
  );

  void convert(ProjectRepository repository, HistoryManager history) =>
      CutCommandCoordinator(
        repository: repository,
        editingSession: EditingSessionState(activeCutId: origin),
        historyManager: history,
        brushFrameStore: BrushFrameStore(),
      ).convertCutToLinked(originCutId: origin, targetCutId: target);

  Cut cutIn(ProjectRepository repository, CutId id) =>
      requireCut(repository.requireProject(), id);

  /// Each field a 겸용 pair shares, as [of] reads it.
  List<Object?> shared(Cut of) => [
    of.guides,
    of.metadata.mark,
    of.metadata.staff,
    of.metadata.sheetKind,
    of.metadata.conteCameraRoom,
    of.metadata.conteFixedText,
    of.metadata.sheetFixedText,
  ];

  test('the target takes the origin\'s guides, label, sheet, conte room, '
      'fixed lines and staff — and one undo gives it its own back', () {
    final repository = repositoryOf([
      cut(origin, guides: mirror, metadata: dressed),
      cut(target),
    ]);
    final history = HistoryManager();
    final own = shared(cutIn(repository, target));
    expect(
      own,
      isNot(shared(cutIn(repository, origin))),
      reason: '⛔전제: the two answer apart',
    );

    convert(repository, history);
    expect(
      shared(cutIn(repository, target)),
      shared(cutIn(repository, origin)),
    );
    expect(cutIn(repository, target).guides, mirror);
    expect(
      cutIn(repository, origin).metadata,
      dressed,
      reason: 'the origin wins — it keeps its own',
    );

    history.undo();
    expect(shared(cutIn(repository, target)), own);

    history.redo();
    expect(
      shared(cutIn(repository, target)),
      shared(cutIn(repository, origin)),
    );
  });

  test('a plain origin takes a dressed target\'s away — the origin\'s '
      '"none" is an answer too', () {
    final repository = repositoryOf([
      cut(origin),
      cut(target, guides: mirror, metadata: dressed),
    ]);

    convert(repository, HistoryManager());

    expect(shared(cutIn(repository, target)), shared(cut(origin)));
  });

  test('a target 겸용 already brings its family — its sibling takes the '
      'origin\'s too (F-398)', () {
    final repository = repositoryOf(
      [
        cut(origin, guides: mirror, metadata: dressed),
        cut(target),
        cut(targetSibling),
      ],
      linked: [member(target), member(targetSibling)],
    );

    convert(repository, HistoryManager());

    expect(
      shared(cutIn(repository, targetSibling)),
      shared(cutIn(repository, origin)),
    );
  });
}
