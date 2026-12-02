import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

/// 🗣️유저 2026-12-01 (a-cut-of-a-selected-conte-row-takes-the-frame):
/// 「콘티레이어만 레이어 선택하고 잘라내기버튼으로 레이어 삭제안되는데.
/// 프레임이 대상이 되버림. 레이어 선택했는데도. 이거 버그맞지? 일반행이랑
/// 통일안된부분같은데」 — 「콘티패널에서 눌럿어」.
///
/// A conte row selected on the conte panel is the cut's layer under the
/// playhead (I-73), and the pill's cut and copy there take it as they take
/// any selected row — the rows its Delete takes — never the frame under it.
void main() {
  const trackId = TrackId('t1');
  final conteRow = LayerRowAddress(trackConteRowId(trackId));
  final over = LayerRowAddress(trackConteRowId(trackId, seat: 1));

  Layer drawn(String id, {String? ridesOn, LayerKind? kind}) => Layer(
    id: LayerId(id),
    name: id,
    kind: kind ?? LayerKind.storyboard,
    attachedToLayerId: ridesOn == null ? null : LayerId(ridesOn),
    attachedPlacement: AttachedPlacement.above,
    attachedMode: AttachedMode.free,
    frames: [Frame(id: FrameId('$id-0'), duration: 1, strokes: const [])],
    timeline: {0: TimelineExposure.drawing(FrameId('$id-0'), length: 6)},
  );

  /// A cut of twelve frames: a drawing row, its conte and a row riding it.
  Cut conteCut(String id) => Cut(
    id: CutId(id),
    name: id,
    duration: 12,
    canvasSize: const CanvasSize(width: 640, height: 360),
    layers: [
      drawn('$id-cel', kind: LayerKind.animation),
      drawn('$id-conte'),
      drawn('$id-over', ridesOn: '$id-conte'),
    ],
  );

  /// Cuts `a` and `b` on one track, stood on [row] at frame 17 — cut `b`'s
  /// sixth — on the conte panel, with [selected] selected.
  EditorSessionManager standing(
    LayerRowAddress row, {
    required List<LayerRowAddress> selected,
  }) {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('conte-rows'),
        name: 'Conte rows',
        createdAt: DateTime.utc(2026, 12, 1),
        tracks: [
          Track(id: trackId, name: 'V1', cuts: [conteCut('a'), conteCut('b')]),
        ],
      ),
    );
    addTearDown(session.dispose);
    session.standOnRow(
      row,
      panel: WorkingPanel.storyboard,
      globalFrameIndex: 17,
    );
    session.rowSelectionVerbs.rowSelection.value = selected;
    return session;
  }

  List<Layer> layersOf(EditorSessionManager session, String cut) => session
      .repository
      .requireProject()
      .tracks
      .single
      .cuts
      .firstWhere((one) => one.id == CutId(cut))
      .layers;

  List<String> rowsOf(EditorSessionManager session, String cut) => [
    for (final layer in layersOf(session, cut))
      '${layer.id.value} ${layer.timeline.keys.join(',')}',
  ];

  /// [cut]'s rows by name and keys, bottom → top — what a paste put down,
  /// whatever ids it minted.
  List<String> shapeOf(EditorSessionManager session, String cut) => [
    for (final layer in layersOf(session, cut))
      '${layer.name} ${layer.timeline.keys.join(',')}',
  ];

  bool holdsFrames(EditorSessionManager session) =>
      session.clipboard.copiedFrameStatusText != 'Copy: -';

  for (final (name, row) in [('the conte', conteRow), ('a row on it', over)]) {
    test('🎯$name selected on the conte panel: the pill\'s cut lifts the '
        'rows its Delete takes, and holds them — the frame under it stays', () {
      final deleted = standing(row, selected: [row]);
      StoryboardToolbarPanelContext(deleted).deleteSelectionSubject();
      expect(
        rowsOf(deleted, 'b'),
        isNot(rowsOf(standing(row, selected: [row]), 'b')),
        reason: '⛔전제: Delete takes a row there',
      );

      final cut = standing(row, selected: [row]);
      final panel = StoryboardToolbarPanelContext(cut);
      expect(panel.canCutRun, isTrue);
      panel.cutRun();

      expect(rowsOf(cut, 'b'), rowsOf(deleted, 'b'));
      expect(rowsOf(cut, 'a'), rowsOf(deleted, 'a'), reason: 'its cut\'s');
      expect(cut.layerClipboard.hasLayerClipboard, isTrue);
      expect(holdsFrames(cut), isFalse);
      expect(cut.cutClipboard.holdsCuts, isFalse);
    });

    test('$name selected on the conte panel: the pill\'s copy takes it, and '
        'not the frame under it', () {
      final session = standing(row, selected: [row]);

      StoryboardToolbarPanelContext(session).copyFrame();

      expect(session.layerClipboard.hasLayerClipboard, isTrue);
      expect(holdsFrames(session), isFalse);
    });
  }

  // 🗣️a-cut-of-a-selected-conte-row-takes-the-frame-Q1 = a (유저 12-01:
  // 「둘다 추천대로」): the conte panel's paste puts rows down as the
  // timeline's does.
  for (final (name, row) in [('the conte', conteRow), ('a row on it', over)]) {
    test('🎯$name copied on the conte panel: its paste lands the rows there, '
        'as the timeline\'s paste does from the same place', () {
      EditorSessionManager pasted(
        ToolbarPanelContext Function(EditorSessionManager) panelOf,
      ) {
        final session = standing(row, selected: [row]);
        StoryboardToolbarPanelContext(session).copyFrame();
        final panel = panelOf(session);
        expect(panel.canPasteIndependentFrame, isTrue);
        panel.pasteIndependentFrame();
        return session;
      }

      final onConte = pasted(StoryboardToolbarPanelContext.new);
      final onTimeline = pasted(TimelineToolbarPanelContext.new);
      expect(
        rowsOf(onConte, 'b').length,
        greaterThan(rowsOf(standing(row, selected: [row]), 'b').length),
        reason: 'rows came down in the cut',
      );
      expect(shapeOf(onConte, 'b'), shapeOf(onTimeline, 'b'));
      expect(holdsFrames(onConte), isFalse);
    });
  }

  test('with no row selected the conte panel\'s copy is still the frame '
      'axis\'s, as it was', () {
    final session = standing(conteRow, selected: const []);

    StoryboardToolbarPanelContext(session).copyFrame();

    expect(session.layerClipboard.hasLayerClipboard, isFalse);
    expect(
      holdsFrames(session) || session.cutClipboard.holdsCuts,
      isTrue,
      reason: 'the block under the cursor, or the cut it stands on',
    );
  });
}
