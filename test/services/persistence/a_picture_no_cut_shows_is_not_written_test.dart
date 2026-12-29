import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/services/brush_frame_store.dart' show CelRead;
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart'
    show parseAnicelZipLayoutFile;
import 'package:anicel/src/services/persistence/anicel_project_archive.dart'
    show anicelCelEntryName, isAnicelCelEntryName;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/draw_on_current_frame.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️keep-every-save-light-and-every-file-small-Q1 (유저 2026-12-03,
/// 「열 때 걷고, 세션 중 저장도 안 쓴다」): a picture no cut shows any more
/// — a duplicate undone, a cut deleted — is not written by the session's
/// saves, and the next open lets go of it. 🔬One duplicate, a delete and two
/// undos at 352 cuts had written 478 cels, 175 MB, that the file kept for
/// good.
///
/// ⚠️What the saves keep is a picture whose bytes are in that file alone:
/// an undo or a redo after the save still has to show it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late String path;
  final sessions = <EditorSessionManager>[];

  setUp(() {
    root = Directory.systemTemp.createTempSync('anicel-unowned-pictures');
    path = '${root.path.replaceAll(r'\', '/')}/project.anicel';
  });

  tearDown(() {
    for (final session in sessions) {
      session.dispose();
    }
    sessions.clear();
    deleteTempQuietly(root);
  });

  Future<void> save(EditorSessionManager s) =>
      s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);

  Set<String> celsInTheFile() => {
    for (final entry in parseAnicelZipLayoutFile(path).entries)
      if (isAnicelCelEntryName(entry.name)) entry.name,
  };

  List<Cut> cutsOf(EditorSessionManager s) => [
    for (final track in s.repository.requireProject().tracks) ...track.cuts,
  ];

  /// The key of [cut]'s one drawing.
  BrushFrameKey celOf(EditorSessionManager s, Cut cut) {
    final row = cut.layers.firstWhere((layer) => layer.frames.isNotEmpty);
    return s.brushFrameKeyForCut(
      cut,
      row.id,
      PictureId.first(row.frames.first.id),
    );
  }

  /// [key]'s picture as the store answers it, tile by tile — a look, which
  /// leaves the store as it found it: a cel kept in the file stays there,
  /// and a copy of it keeps its bytes.
  Map<Object, List<int>> pictureOf(EditorSessionManager s, BrushFrameKey key) {
    final surface = s.renderCaches.brushFrameStore.bakedSurfaceOrNull(
      key,
      read: CelRead.look,
    );
    return {
      for (final MapEntry(key: at, value: tile)
          in surface?.tiles.entries ?? const <Never>[])
        at: tile.pixels,
    };
  }

  /// A project of one cut with one drawing, saved to [path] and opened
  /// from it — every cel kept in the file, as a real open keeps it.
  Future<EditorSessionManager> aSavedDrawing() async {
    final first = EditorSessionManager(initialProject: createDefaultProject());
    sessions.add(first);
    drawOnCurrentFrame(first);
    await save(first);
    final s = await openedSession(path);
    sessions.add(s);
    return s;
  }

  /// [s]'s one cut duplicated: the copy's cut.
  Cut duplicated(EditorSessionManager s) {
    final before = {for (final cut in cutsOf(s)) cut.id};
    s.selectCut(cutsOf(s).first.id);
    s.cutVerbs.duplicateActiveCut();
    return cutsOf(s).singleWhere((cut) => !before.contains(cut.id));
  }

  Cut cutNamed(EditorSessionManager s, CutId id) =>
      cutsOf(s).singleWhere((cut) => cut.id == id);

  test('🎯a duplicate undone is not written — the file holds the cels it '
      'held — and a redo after the save shows the picture it copied, which '
      'the save after it writes', () async {
    final s = await aSavedDrawing();
    final source = celOf(s, cutsOf(s).single);
    final picture = pictureOf(s, source);
    final held = celsInTheFile();
    final copy = celOf(s, duplicated(s));
    expect(pictureOf(s, copy), picture, reason: '⛔premise: it copied');
    s.undo();
    expect(cutsOf(s), hasLength(1), reason: '⛔premise: the copy is undone');

    await save(s);

    expect(celsInTheFile(), held);
    expect(
      s.renderCaches.brushFrameStore.dirtyCelKeysSinceSave,
      contains(copy),
      reason: 'the copy stays unsaved: the save that brings its cut back '
          'writes it',
    );
    s.redo();
    expect(pictureOf(s, copy), picture);
    await save(s);
    expect(celsInTheFile(), {...held, anicelCelEntryName(copy)});
    final reopened = await openedSession(path);
    sessions.add(reopened);
    expect(pictureOf(reopened, copy), picture);
    expect(pictureOf(reopened, source), picture);
  });

  test('🚨a copy left unwritten whose source is drawn on and saved is '
      'written then — its bytes leave with the source\'s old entry — and a '
      'redo still shows the picture it copied', () async {
    final s = await aSavedDrawing();
    final sourceCut = cutsOf(s).single;
    final source = celOf(s, sourceCut);
    final picture = pictureOf(s, source);
    final copy = celOf(s, duplicated(s));
    expect(
      s.renderCaches.brushFrameStore.isCelFileBacked(copy),
      isTrue,
      reason: '⛔premise: the copy keeps its source\'s bytes in the file',
    );
    s.undo();
    await save(s);
    expect(
      celsInTheFile(),
      isNot(contains(anicelCelEntryName(copy))),
      reason: '⛔premise: left unwritten',
    );

    // The source drawn on, saved, and drawn on and saved again: the bytes
    // its old entry left are written over.
    for (final at in [CanvasPoint(x: 40, y: 40), CanvasPoint(x: 80, y: 20)]) {
      inkCel(
        s,
        source,
        canvasSize: sourceCut.canvasSize,
        at: at,
        size: 30,
      );
      await save(s);
    }

    expect(celsInTheFile(), contains(anicelCelEntryName(copy)));
    s.redo();
    expect(pictureOf(s, copy), picture);
    final reopened = await openedSession(path);
    sessions.add(reopened);
    expect(
      pictureOf(reopened, celOf(reopened, cutNamed(reopened, source.cutId))),
      isNot(picture),
      reason: '⛔premise: the source changed',
    );
  });

  test('a whole write leaves out a duplicate undone whose picture is in RAM '
      'alone, and tells it lost to no one — the save after a redo writes '
      'it', () async {
    final s = await aSavedDrawing();
    final source = celOf(s, cutsOf(s).single);
    // Used, not looked at: the source comes into RAM, and its copy is made
    // of the picture there.
    s.renderCaches.brushFrameStore.bakedSurfaceOrNull(source);
    final picture = pictureOf(s, source);
    final copy = celOf(s, duplicated(s));
    expect(
      s.renderCaches.brushFrameStore.isCelFileBacked(copy),
      isFalse,
      reason: '⛔premise: the copy\'s picture is in RAM alone',
    );
    s.undo();
    path = '${root.path.replaceAll(r'\', '/')}/saved as.anicel';

    await save(s);

    expect(celsInTheFile(), isNot(contains(anicelCelEntryName(copy))));
    expect(s.projectDoor.celsLostToAMissingFile, isEmpty);
    s.redo();
    await save(s);
    expect(celsInTheFile(), contains(anicelCelEntryName(copy)));
    final reopened = await openedSession(path);
    sessions.add(reopened);
    expect(pictureOf(reopened, copy), picture);
  });

  test('a deleted cut\'s picture stays in the file through the session\'s '
      'saves — an undo after them shows it — and goes at the next open, '
      'whose first save takes its name out', () async {
    final s = await aSavedDrawing();
    final copyCut = duplicated(s);
    final copy = celOf(s, copyCut);
    final picture = pictureOf(s, copy);
    await save(s);
    expect(
      celsInTheFile(),
      contains(anicelCelEntryName(copy)),
      reason: '⛔premise: a cut a cut shows is written',
    );
    s.selectCut(copyCut.id);
    s.cutVerbs.deleteActiveCut();
    expect(cutsOf(s), hasLength(1), reason: '⛔premise: deleted');

    await save(s);

    expect(celsInTheFile(), contains(anicelCelEntryName(copy)));
    s.undo();
    expect(pictureOf(s, copy), picture);
    s.redo();
    await save(s);
    final reopened = await openedSession(path);
    sessions.add(reopened);
    expect(
      reopened.renderCaches.brushFrameStore.fileCelKeys,
      isNot(contains(copy)),
      reason: 'the open lets go of what no cut shows',
    );
    await save(reopened);
    expect(celsInTheFile(), isNot(contains(anicelCelEntryName(copy))));
    expect(
      pictureOf(reopened, celOf(reopened, cutsOf(reopened).single)),
      picture,
      reason: 'the cut that stays keeps its own',
    );
  });

  test('🚨a Save As carries a saved picture no cut shows, read into RAM or '
      'not — the session reads from no file but the one it saved to, so '
      'the saves after it can stay in place', () async {
    final s = await aSavedDrawing();
    final copyCut = duplicated(s);
    final copy = celOf(s, copyCut);
    await save(s);
    final store = s.renderCaches.brushFrameStore;
    // Used, not looked at: the saved copy comes into RAM, clean.
    store.bakedSurfaceOrNull(copy);
    final picture = pictureOf(s, copy);
    final inRam = store.bakedSnapshotForSave();
    expect(
      {...inRam.hot.keys, ...inRam.cold.keys},
      contains(copy),
      reason: '⛔premise: in RAM',
    );
    expect(
      store.dirtyCelKeysSinceSave,
      isNot(contains(copy)),
      reason: '⛔premise: saved',
    );
    s.selectCut(copyCut.id);
    s.cutVerbs.deleteActiveCut();
    path = '${root.path.replaceAll(r'\', '/')}/saved as.anicel';

    await save(s);

    expect(celsInTheFile(), contains(anicelCelEntryName(copy)));
    expect(store.filesReadFrom, {path});
    s.undo();
    expect(pictureOf(s, copy), picture);
  });

  /// 🗣️-Q3 (유저 2026-12-03, 「행 · 그림도 같은 법으로」 — 「지우고
  /// 저장한건 사라져야 정상임. 살릴 이유가없음」): a picture its row lets go
  /// of, and a deleted row's, as a deleted cut's.
  group('a row', () {
    /// The row of [cel]'s cut that [cel] names — null where it is gone.
    Layer? rowOf(EditorSessionManager s, BrushFrameKey cel) =>
        cutNamed(s, cel.cutId).layers.byId(cel.layerId);

    /// [s]'s one drawing, its row the active one.
    BrushFrameKey theDrawing(EditorSessionManager s) {
      final cel = celOf(s, cutsOf(s).single);
      s.selectLayer(cel.layerId);
      return cel;
    }

    /// [cel] gone at the open after [s]'s next save, and out of the file at
    /// that open's first save.
    Future<void> expectGoneAtTheNextOpen(
      EditorSessionManager s,
      BrushFrameKey cel,
    ) async {
      await save(s);
      final reopened = await openedSession(path);
      sessions.add(reopened);
      expect(
        reopened.renderCaches.brushFrameStore.fileCelKeys,
        isNot(contains(cel)),
        reason: 'the open lets go of what no row lists',
      );
      await save(reopened);
      expect(celsInTheFile(), isNot(contains(anicelCelEntryName(cel))));
    }

    test('🎯a picture its row let go of — its last block deleted — stays in '
        'the file through the session\'s saves, an undo after them shows '
        'it, and it goes at the next open', () async {
      final s = await aSavedDrawing();
      final cel = theDrawing(s);
      final picture = pictureOf(s, cel);
      s.cells.deleteCellAtCurrentFrame();
      expect(
        [for (final Frame(:id) in rowOf(s, cel)!.frames) id],
        isNot(contains(cel.pictureId.cel)),
        reason: '⛔premise: the row lists it no more (F-136)',
      );

      await save(s);

      expect(celsInTheFile(), contains(anicelCelEntryName(cel)));
      s.undo();
      expect(pictureOf(s, cel), picture);
      s.redo();
      await expectGoneAtTheNextOpen(s, cel);
    });

    test('🎯a picture drawn and let go of before a save is not written',
        () async {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      sessions.add(s);
      drawOnCurrentFrame(s);
      final cel = theDrawing(s);
      s.cells.deleteCellAtCurrentFrame();
      expect(
        [for (final Frame(:id) in rowOf(s, cel)!.frames) id],
        isNot(contains(cel.pictureId.cel)),
        reason: '⛔premise: the row lists it no more (F-136)',
      );

      await save(s);

      expect(celsInTheFile(), isNot(contains(anicelCelEntryName(cel))));
    });

    test('a deleted row\'s picture stays in the file through the session\'s '
        'saves — an undo after them shows it — and goes at the next open',
        () async {
      final s = await aSavedDrawing();
      final cel = theDrawing(s);
      final picture = pictureOf(s, cel);
      s.layerVerbs.deleteActiveLayer();
      expect(rowOf(s, cel), isNull, reason: '⛔premise: deleted');

      await save(s);

      expect(celsInTheFile(), contains(anicelCelEntryName(cel)));
      s.undo();
      expect(pictureOf(s, cel), picture);
      s.redo();
      await expectGoneAtTheNextOpen(s, cel);
    });
  });
}
