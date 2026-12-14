import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/bitmap_surface.dart' show defaultCelTileSize;
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_frame_store.dart' show CelRead;
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/services/commands/brush_stroke_history_command.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/opened_session.dart';
import '../../helpers/project_scratch_folder.dart';

/// 🗣️a-drawing-is-gone-after-save-and-reopen (유저 2026-12-14:
/// 「CSM14의 컷98의 B+1의 2번 프레임에서 그림 그리고 저장하면
/// 다시열었을때 사라져있어. 이경우만 안되는건지 다른곳도 저장안되는건지는
/// 모르겟는데」 · 「컷98은 컷95랑 겸용컷이라서 그쪽이 문제있을지도」 ·
/// 「해당건 최대한 근본적/구조적으로 해결해줘」): a stroke on any row is
/// there when the file is opened again — a linked cut's and its canonical's,
/// a cut linked to none, a drawing row and the row attached to it, the
/// first frame and the second — and after the link is undone
/// (독립시키기), and after the cut is deleted and the delete undone.
///
/// Drawn the way the canvas draws: the playhead stood on the cut, the row
/// and the frame; the stroke on the key the canvas host edits
/// (`activeBrushEditorSelection` — the host's `resolvedActiveFrameKey`
/// with no key handed it), filed as the canvas files it
/// (`BrushStrokeHistoryCommand` in one step with the auto frame's). The
/// cuts are made by the verbs the app makes them by (겸용컷 생성 among
/// them): a linked cut's own drawings join its base rows, and its attached
/// row alone lists their mirrors — as CSM_14's cut 98 did, whose B+1 lost
/// its stroke.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const rows = ['drawing', 'attached'];
  const cuts = ['canonical', 'member', 'alone'];
  final places = [
    for (final cut in cuts)
      for (final row in rows)
        for (final frame in [0, 1]) (cut: cut, row: row, frame: frame),
  ];

  /// The row of [cut] that plays [role]: its first drawing row, or the row
  /// attached to that.
  LayerId rowOf(Cut cut, String role) {
    final drawing = cut.layers.firstWhere(
      (row) => row.kind.acceptsBrushInput && row.attachedToLayerId == null,
    );
    return role == 'drawing'
        ? drawing.id
        : cut.layers.firstWhere((row) => row.attachedToLayerId == drawing.id).id;
  }

  /// Each cut's paper: a few tiles, so a stroke and a save are quick.
  const small = CanvasSize(width: 320, height: 180);

  /// A project made by the app's verbs: a cut with two drawings and a row
  /// attached to them; a cut linked to it (겸용컷) with two drawings of its
  /// own; and a cut linked to none, laid the same — each by its name.
  (EditorSessionManager, Map<String, CutId>) made() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    void twoDrawings() {
      s.selectLayer(rowOf(s.requireActiveCut, 'drawing'));
      for (final frame in [0, 1]) {
        s.selectFrameIndex(frame);
        s.createDrawingAtCurrentFrame();
      }
    }

    s.cutVerbs.resizeActiveCutCanvas(small);
    final canonical = s.requireActiveCut.id;
    twoDrawings();
    s.folders.addAttachedLayer(AttachedPlacement.above);
    s.cutVerbs.createLinkedCutFromActiveCut(name: 'member');
    final member = s.requireActiveCut.id;
    twoDrawings();
    s.cutVerbs.createCut(name: 'alone', canvasSize: small);
    final alone = s.requireActiveCut.id;
    twoDrawings();
    s.folders.addAttachedLayer(AttachedPlacement.above);
    return (s, {'canonical': canonical, 'member': member, 'alone': alone});
  }

  /// The key the canvas edits with the playhead on [place].
  BrushFrameKey? standOn(
    EditorSessionManager s,
    Map<String, CutId> ids,
    ({String cut, String row, int frame}) place,
  ) {
    s.selectCut(ids[place.cut]!);
    s.selectLayer(rowOf(s.requireActiveCut, place.row));
    s.selectFrameIndex(place.frame);
    return s.editingCanvas.activeBrushEditorSelection?.toBrushFrameKey();
  }

  /// The pixels [key]'s cel shows ink on — each tile's bytes read once,
  /// where they lie (`BitmapTile.readPixels`).
  ///
  /// ↩️Each byte was read through `pixels`, a copy of the whole tile per
  /// call: a test took 81–159 s on the trunk's wide run and three timed
  /// out, and the copies' garbage slowed the strokes after them (card
  /// the-linked-rows-save-pin-takes-minutes-and-went-flaky — 29 s alone
  /// for one test, the four now 2 s).
  int inkOn(EditorSessionManager s, BrushFrameKey key) {
    final surface = s.renderCaches.brushFrameStore.bakedSurfaceOrNull(
      key,
      read: CelRead.look,
    );
    if (surface == null) {
      return 0;
    }
    var inked = 0;
    for (final tile in surface.tiles.values) {
      tile.readPixels((_, view) {
        for (var alpha = 3; alpha < view.length; alpha += 4) {
          if (view[alpha] != 0) {
            inked += 1;
          }
        }
      });
    }
    return inked;
  }

  /// The ink each place shows, stood on as the canvas stands — -1 where
  /// the canvas would edit no cel.
  Map<String, int> inkOfEvery(
    EditorSessionManager s,
    Map<String, CutId> ids,
  ) => {
    for (final place in places)
      '$place': switch (standOn(s, ids, place)) {
        final key? => inkOn(s, key),
        null => -1,
      },
  };

  /// A stroke across [place] at a height of its [round], as the canvas
  /// lands one on pen up.
  void strokeOn(
    EditorSessionManager s,
    Map<String, CutId> ids,
    ({String cut, String row, int frame}) place,
    int round,
  ) {
    final key = standOn(s, ids, place)!;
    final size = s.requireActiveCut.canvasSize;
    final coordinator = BrushFrameEditingCoordinator(
      initialFrameKey: key,
      frameStore: s.renderCaches.brushFrameStore,
      sessionStore: BrushFrameEditSessionStore(
        canvasSize: size,
        tileSize: defaultCelTileSize,
      ),
      historyPolicy: const BrushHistoryPolicy(),
    );
    s.pixelEditing.coordinator = coordinator;
    var sequence = 0;
    final stroke = BrushStrokeHistoryCommand.of(
      coordinator: coordinator,
      strokeData: BrushStrokeCommitData(
        sourceDabs: [
          for (var x = 0.0; x < size.width; x += 24)
            BrushDab(
              center: CanvasPoint(x: x, y: size.height * (0.2 + 0.3 * round)),
              color: 0xFF2244CC,
              size: 12,
              opacity: 1,
              flow: 1,
              hardness: 1,
              tipShape: BrushTipShape.round,
              pressure: 1,
              sequence: sequence++,
            ),
        ],
      ),
      cacheInvalidationSink: s.renderCaches.cacheInvalidationHub,
    );
    s.historyManager.executeAsOneStep(BrushStrokeHistoryCommand.label, [
      ?s.autoFrame.takeAutoFrameForStroke(),
      ?stroke,
    ]);
  }

  late String path;

  setUp(() {
    final folder = Directory.systemTemp.createTempSync('linked-rows');
    deleteAfterSessionEnds(folder);
    path = '${folder.path.replaceAll(r'\', '/')}/linked.anicel';
  });

  /// Strokes on every place, [then] done to the project, strokes again;
  /// saved and opened again — every place shows what it showed.
  Future<void> drawnThenSavedAndOpened(
    void Function(EditorSessionManager s, Map<String, CutId> ids)? then,
  ) async {
    final (s, ids) = made();
    for (final place in places) {
      strokeOn(s, ids, place, 0);
    }
    final before = inkOfEvery(s, ids);
    expect(before.values, everyElement(greaterThan(0)), reason: '⛔premise');
    if (then != null) {
      then(s, ids);
      expect(
        inkOfEvery(s, ids),
        before,
        reason: 'what was done lost no drawing',
      );
    }
    for (final place in places) {
      strokeOn(s, ids, place, 1);
    }
    final drawn = inkOfEvery(s, ids);
    await s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
    s.dispose();

    final again = await openedSession(path);
    addTearDown(again.dispose);
    expect(inkOfEvery(again, ids), drawn);
  }

  test('🎯a stroke on every row — a linked cut\'s and its canonical\'s, a '
      'cut linked to none; a drawing row and the row attached to it; the '
      'first frame and the second — is there when the file is opened '
      'again', () => drawnThenSavedAndOpened(null));

  test('and after the linked cut is made independent (독립시키기)', () {
    return drawnThenSavedAndOpened(
      (s, ids) => s.cutVerbs.unlinkCuts([ids['member']!]),
    );
  });

  test('and after the linked cut is deleted and the delete undone', () {
    return drawnThenSavedAndOpened((s, ids) {
      s.selectCut(ids['member']!);
      s.cutVerbs.deleteActiveCut();
      s.undo();
    });
  });

  test('an open that only saves keeps them: what it reads it does not let '
      'go of', () async {
    final (s, ids) = made();
    for (final place in places) {
      strokeOn(s, ids, place, 0);
    }
    final drawn = inkOfEvery(s, ids);
    await s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
    s.dispose();

    final opened = await openedSession(path);
    await opened.projectDoor.saveProjectToFile(
      path,
      asked: SaveAsked.byAPerson,
    );
    opened.dispose();

    final again = await openedSession(path);
    addTearDown(again.dispose);
    expect(inkOfEvery(again, ids), drawn);
  });
}
