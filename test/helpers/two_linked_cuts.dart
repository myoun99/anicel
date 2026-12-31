import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';

import 'a_cel_of_one_tile.dart';
import 'a_session_of_painted_rows.dart' show redOf, standUpTheCanvasOn;
import 'conte_track_fixture.dart';
import 'opened_session.dart';
import 'project_scratch_folder.dart';

/// The film of [conteTrackProject] with a drawing on its first cut's first
/// row, and a linked cut of it beside it ([two]) that shows the same cel —
/// parted, drawn on and linked again by the verbs the menus press.
///
/// ⚠️The drawing is NAMED: one with no name is its cut's own (F-278), and
/// the linked cut would show another in its place.
class TwoLinkedCuts {
  TwoLinkedCuts()
    : s = EditorSessionManager(initialProject: conteTrackProject()) {
    addTearDown(s.dispose);
    row = cutOf(one).layers.first.id;
    s.selectGlobalFrame(1);
    s.selectLayer(row);
    s.createDrawingAtCurrentFrame();
    s.frameVerbs.renameSelectedFrame('A');
    cel = rowOf(one).frames.single.id;
    inOne = s.brushFrameKeyForCut(cutOf(one), row, PictureId.first(cel));
    standUpTheCanvasOn(s, inOne);
    paint(inOne, shared);
    final before = {for (final cut in _cuts) cut.id};
    s.selectTrackRow(conteTrackId);
    StoryboardToolbarPanelContext(s)
      ..copyFrame()
      ..pasteLinkedFrame();
    two = _cuts.singleWhere((cut) => !before.contains(cut.id)).id;
    rowInTwo = there(row);
    inTwo = s.brushFrameKeyForCut(cutOf(two), rowInTwo, PictureId.first(cel));
    expect(shown(), (shared, shared), reason: '⛔premise: linked');
    expect(
      [
        for (final cut in [one, two])
          for (final block in rowOf(cut).timeline.values) block.frameId,
      ],
      [cel, cel],
      reason: '⛔premise: each cut shows it',
    );
  }

  /// The cuts of [made], in a session that opened the file it was saved to.
  TwoLinkedCuts._opened(this.s, TwoLinkedCuts made) {
    addTearDown(s.dispose);
    two = made.two;
    row = made.row;
    rowInTwo = made.rowInTwo;
    cel = made.cel;
    inOne = made.inOne;
    inTwo = made.inTwo;
    s.selectCut(one);
    standUpTheCanvasOn(s, inOne);
  }

  static const one = CutId('cut-1');

  /// The red the linked cel holds, and what [drawApart] draws.
  static const shared = 10;
  static const drawnApart = 200;

  final EditorSessionManager s;
  late final CutId two;
  late final LayerId row;
  late final LayerId rowInTwo;
  late final FrameId cel;
  late final BrushFrameKey inOne;
  late final BrushFrameKey inTwo;

  Iterable<Cut> get _cuts =>
      s.repository.requireProject().tracks.expand((track) => track.cuts);

  Cut cutOf(CutId id) => _cuts.singleWhere((cut) => cut.id == id);

  bool stands(CutId id) => _cuts.any((cut) => cut.id == id);

  /// The first row of the cut [id]: the one the cel is on.
  Layer rowOf(CutId id) => cutOf(id).layers.first;

  /// The second cut's row linked with the first one's [row].
  LayerId there(LayerId row) => s.repository
      .requireProject()
      .linkRegistry
      .counterpartIn(cutId: one, layerId: row, targetCutId: two)!;

  bool get linked => s.repository.requireProject().linkRegistry.groups.any(
    (group) => group.contains(cutId: one, layerId: row),
  );

  void paint(BrushFrameKey key, int red) =>
      s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
        key,
        aCelFilled(cutOf(one).canvasSize, [red, 0, 0, 255]),
      );

  /// What the cel shows in each cut.
  (int, int) shown() => (redOf(s, inOne), redOf(s, inTwo));

  void part() => s.cutVerbs.unlinkCuts([two]);

  /// Parted, and the second cut's own copy drawn over.
  void drawApart() {
    part();
    paint(inTwo, drawnApart);
    expect(shown(), (shared, drawnApart), reason: '⛔premise: parted');
  }

  /// The first cut's drawings the second one's, by the re-link window.
  void linkAgain() {
    s.selectCut(one);
    s.cutVerbs.convertActiveCutToLinked(two);
  }

  /// Saved, and opened again: nothing of the run that made them is left.
  Future<TwoLinkedCuts> reopened() async {
    final directory = Directory.systemTemp.createTempSync('anicel-apart');
    deleteAfterSessionEnds(directory);
    final path = '${directory.path}${Platform.pathSeparator}a.anicel';
    await s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
    return TwoLinkedCuts._opened(await openedSession(path), this);
  }

  /// The drawings the re-link window says are replaced.
  Future<List<String>> saidReplaced() async {
    s.selectCut(one);
    final told = await s.cutVerbs.convertToLinkedCutPreviewData(two);
    return told!.replacedDrawings;
  }
}
