import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/frame.dart' show InbetweenMark;
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

/// 🗣️F-662 (유저 2026-12-06): 「싱크어태치행 있는 애니메이션레이어를 이미지로
/// 바꿀때 다른 싱크행의 중간나누기 점 마크가 그대로 남아있음. 그리고 애초에
/// 이미지행에 중간나누기 마크 버튼 활성화되서 눌러지는데 버그맞지?」
///
/// One answer for both: an image row's one cel has nothing in between
/// ([LayerKind.takesInbetweenMarks]). Its ○ ● are dark, and the write puts
/// down the marks a row turned into one carried — which its synced attach
/// row was only ever showing.
void main() {
  EditorSessionManager session() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    return s;
  }

  /// The row [id] as the timeline shows it — a synced row as its mirror.
  Layer shown(EditorSessionManager s, LayerId id) =>
      s.layers.firstWhere((row) => row.id == id);

  List<int> dotsOf(Layer row) => row.timeline[0]!.breakdownOffsets;

  InbetweenMark? headOf(Layer row) =>
      row.frameById(row.timeline[0]!.frameId!)?.headMark;

  /// A drawing row with a 4-long block — a dot on its third cell, its head
  /// marked — and a synced attach row over it, the row stood on.
  ({LayerId row, LayerId mirror}) aMarkedRowWithAMirror(
    EditorSessionManager s,
  ) {
    s.createDrawingAtCurrentFrame();
    final row = s.activeLayerId!;
    s.edgeDrag.beginExposureEdgeDrag(
      layerId: row,
      blockStartIndex: 0,
      edge: TimelineBlockEdge.end,
    );
    s.edgeDrag.updateExposureEdgeDrag(3);
    s.edgeDrag.endExposureEdgeDrag();
    s.selectFrameIndex(2);
    s.layerMarks.toggleMarkAtCurrentFrame(InbetweenMark.two);
    s.selectFrameIndex(0);
    s.layerMarks.toggleMarkAtCurrentFrame(InbetweenMark.one);
    s.folders.addAttachedLayer(AttachedPlacement.above);
    final mirror = s.layers.firstWhere(
      (each) => each.attachedToLayerId == row,
    );
    s.selectLayer(row);
    s.selectFrameIndex(2);
    expect(dotsOf(shown(s, row)), [2], reason: 'premise: the dot');
    expect(headOf(shown(s, row)), InbetweenMark.one, reason: 'premise');
    expect(dotsOf(shown(s, mirror.id)), [2], reason: 'premise: mirrored');
    return (row: row, mirror: mirror.id);
  }

  void turnIntoAnImage(EditorSessionManager s, LayerId row) {
    expect(
      s.layerSwitches.canChangeLayerKind(row, LayerKind.image),
      isTrue,
      reason: 'premise: the type button offers the image',
    );
    s.layerSwitches.changeLayerKind(row, LayerKind.image);
    expect(shown(s, row).kind, LayerKind.image, reason: 'premise');
  }

  test('🎯a row turned into an image puts its marks down — and its synced '
      'attach row, which only showed them, shows none', () {
    final s = session();
    final rows = aMarkedRowWithAMirror(s);

    turnIntoAnImage(s, rows.row);

    expect(dotsOf(shown(s, rows.row)), isEmpty, reason: 'the image');
    expect(headOf(shown(s, rows.row)), isNull, reason: "the image's head");
    expect(dotsOf(shown(s, rows.mirror)), isEmpty, reason: 'its sync row');
  });

  test('🎯on an image row the ○ ● and 자동추가 are dark, and a press marks '
      'nothing', () {
    final s = session();
    final rows = aMarkedRowWithAMirror(s);
    turnIntoAnImage(s, rows.row);
    final pill = TimelineToolbarPanelContext(s);

    expect(pill.canToggleMark, isFalse);
    expect(pill.canMarkEvery, isFalse);
    pill.toggleMark(InbetweenMark.two);
    pill.markEvery(1, InbetweenMark.one);

    expect(dotsOf(shown(s, rows.row)), isEmpty);
    expect(headOf(shown(s, rows.row)), isNull);
  });

  test("…and the undo gives the row back its dot, its drawing's head mark "
      'and its sync row the dot it shows', () {
    final s = session();
    final rows = aMarkedRowWithAMirror(s);
    turnIntoAnImage(s, rows.row);

    s.undo();

    expect(shown(s, rows.row).kind, LayerKind.animation, reason: 'premise');
    expect(dotsOf(shown(s, rows.row)), [2]);
    expect(headOf(shown(s, rows.row)), InbetweenMark.one);
    expect(dotsOf(shown(s, rows.mirror)), [2]);
  });
}
