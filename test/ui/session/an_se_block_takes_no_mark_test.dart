import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/frame.dart' show Frame, InbetweenMark;
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/services/project_repository.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/layer_marks.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

/// 🗣️F-634 (유저 2026-12-01): 「se레이어 블록에 중간나누기 마크
/// 찍을수있는데 못찍도록. 이유는 se레이어는 셀이 아님.」
///
/// The axis is the user's — 「셀이 아님」 — so a row takes a mark where its
/// blocks are cels ([LayerKind.takesInbetweenMarks]), whatever its name,
/// and the write puts down a mark any other row was handed.
void main() {
  // An S block's name tag is laid out by the frames painted ahead.
  TestWidgetsFlutterBinding.ensureInitialized();

  LayerMarks marksOf(EditorSessionManager s) => s.layerMarks;

  final panels = <String, ToolbarPanelContext Function(EditorSessionManager)>{
    'the timeline': TimelineToolbarPanelContext.new,
    'the conte panel': StoryboardToolbarPanelContext.new,
  };

  EditorSessionManager session() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    return s;
  }

  Layer sRow(EditorSessionManager s, LayerId id) =>
      s.activeTrack.seLayers.firstWhere((row) => row.id == id);

  bool unmarked(Layer row) =>
      row.timeline.values.every((entry) => entry.breakdownMarks.isEmpty);

  /// Stands inside a 4-long block of the track's first S row, past its head.
  LayerId standInAnSBlock(EditorSessionManager s) {
    final s1 = s.activeTrack.seLayers.first.id;
    s.selectLayer(s1);
    s.selectFrameIndex(0);
    s.seEntries.createSeEntryAtCurrentFrame(name: 'a', lengthFrames: 4);
    s.selectFrameIndex(2);
    return s1;
  }

  for (final MapEntry(key: panel, value: pill) in panels.entries) {
    test('🎯on $panel, inside an S row\'s block the ○ ● and 자동추가 are '
        'dark, and a press marks nothing', () {
      final s = session();
      final s1 = standInAnSBlock(s);

      expect(pill(s).canToggleMark, isFalse);
      expect(pill(s).canMarkEvery, isFalse);
      pill(s).toggleMark(InbetweenMark.two);
      pill(s).markEvery(1, InbetweenMark.one);

      expect(unmarked(sRow(s, s1)), isTrue);
    });
  }

  test('the rows that take marks today: the drawing rows whose blocks are '
      'cels — not the S row, nor the direction row, which wears none, nor '
      'an image row, whose one cel has nothing in between (F-662)', () {
    expect(
      {
        for (final kind in LayerKind.values)
          if (kind.takesInbetweenMarks) kind,
      },
      {LayerKind.animation, LayerKind.storyboard},
    );
  });

  test('⛔전제: the same press inside a drawing row\'s block marks it', () {
    final s = session();
    s.createDrawingAtCurrentFrame();
    final a = s.activeLayerId!;
    s.edgeDrag.beginExposureEdgeDrag(
      layerId: a,
      blockStartIndex: 0,
      edge: TimelineBlockEdge.end,
    );
    s.edgeDrag.updateExposureEdgeDrag(3);
    s.edgeDrag.endExposureEdgeDrag();
    s.selectFrameIndex(2);

    expect(marksOf(s).canToggleMarkAtCurrentFrame, isTrue);
    marksOf(s).toggleMarkAtCurrentFrame(InbetweenMark.two);
    expect(s.requireActiveCut.layers.byId(a)!.timeline[0]!.breakdownOffsets, [
      2,
    ]);
  });

  test('🎯whatever hands a mark to a row whose blocks are no cels — an S '
      'row, a direction row — the write puts it down; a drawing row keeps '
      'its own', () {
    TimelineExposure marked(String cel) => TimelineExposure.drawing(
      FrameId(cel),
      length: 4,
      breakdownMarks: const {2: InbetweenMark.two},
    );
    // The drawing that block shows, its head marked too (I-185).
    List<Frame> withHeadMarked(Layer row, String cel) => [
      ...row.frames,
      Frame(id: FrameId(cel), duration: 4, headMark: InbetweenMark.one),
    ];
    final project = createDefaultProject();
    final track = project.tracks.first;
    final cut = track.cuts.first;
    final drawing = cut.layers.firstWhere(
      (row) => row.kind == LayerKind.animation,
    );
    final direction = cut.layers.firstWhere(
      (row) => row.kind == LayerKind.instruction,
    );
    final se = track.seLayers.first;
    final handed = project.copyWith(
      tracks: [
        track.copyWith(
          seLayers: [
            se.copyWith(
              timeline: {0: marked('se')},
              frames: withHeadMarked(se, 'se'),
            ),
            ...track.seLayers.skip(1),
          ],
          cuts: [
            cut.copyWith(
              layers: [
                for (final row in cut.layers)
                  if (row.id == drawing.id || row.id == direction.id)
                    row.copyWith(
                      timeline: {0: marked(row.id.value)},
                      frames: withHeadMarked(row, row.id.value),
                    )
                  else
                    row,
              ],
            ),
            ...track.cuts.skip(1),
          ],
        ),
        ...project.tracks.skip(1),
      ],
    );

    final written = ProjectRepository(initialProject: handed).requireProject();

    final writtenTrack = written.tracks.first;
    final rows = writtenTrack.cuts.first.layers;
    expect(unmarked(writtenTrack.seLayers.first), isTrue, reason: 'S row');
    expect(unmarked(rows.byId(direction.id)!), isTrue, reason: 'direction');
    expect(rows.byId(drawing.id)!.timeline[0]!.breakdownOffsets, [2]);
    InbetweenMark? headOf(Layer row, String cel) =>
        row.frameById(FrameId(cel))?.headMark;
    expect(headOf(writtenTrack.seLayers.first, 'se'), isNull, reason: 'S');
    expect(
      headOf(rows.byId(direction.id)!, direction.id.value),
      isNull,
      reason: 'direction',
    );
    expect(
      headOf(rows.byId(drawing.id)!, drawing.id.value),
      InbetweenMark.one,
      reason: 'a drawing row keeps its drawing\'s head mark',
    );
  });
}
