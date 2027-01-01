// The first lift compiles the kernels and the pool's: tens of seconds on a
// machine this busy.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pixel_clipboard_verb.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/engine_stamp_pictures.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart'
    show CelPixelVerb;
import 'package:anicel/src/services/persistence/open_project_file.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/app_clipboard.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/poll_until.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/the_apps_engine_let_go.dart';

/// 🗣️유저 2027-01-01 (card places-that-act-on-one-of-several-picked, of a
/// clip that held one picture of its own and pointed at the others'):
/// 「일단 한장만 따로들고 나머지 원래그림 가리키는게 전혀 통일안되서
/// 별로고, 복사한 당시를 따로 드는게 직관적인 복사라고 생각하는데」.
///
/// So every picture a pixel copy takes is held one way, and is the picture
/// as it was copied whatever becomes of its cel, its project and the engine
/// since ([PixelBoard.hold]).
///
/// ⚠️Pictures of many colours ([aCelOfManyColours]): a tile of one colour
/// keeps no bytes, and would read whatever became of them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const frames = 3;
  late AppClipboard clipboard;
  late Directory folder;
  final open = <EditorSessionManager>{};

  setUp(() {
    clipboard = AppClipboard();
    folder = Directory.systemTemp.createTempSync('qa_pixel_clip_');
  });
  tearDown(() async {
    for (final session in open) {
      session.dispose();
    }
    open.clear();
    OpenProjectFile.instance.releaseAll();
    deleteTempQuietly(folder);
  });

  EditorSessionManager sessionOn(Project project) {
    final session = EditorSessionManager(
      initialProject: project,
      appClipboard: clipboard,
    );
    open.add(session);
    return session;
  }

  List<BrushFrameKey> celsOf(EditorSessionManager session, LayerId row) => [
    for (final cel in shownRow(session, row).frames)
      session.brushFrameKeyForCut(
        session.requireActiveCut,
        row,
        PictureId.first(cel.id),
      ),
  ];

  void draw(EditorSessionManager session, BrushFrameKey key, int seed) =>
      session.pixelEditing.coordinator!.restoreSurfaceSnapshot(
        key,
        aCelOfManyColours(session.requireActiveCut.canvasSize, seed),
      );

  /// A project whose one row holds [frames] pictures, each its own of
  /// [seed] and on.
  ({EditorSessionManager session, LayerId row}) project(int seed) {
    final session = sessionOn(createDefaultProject());
    final row = drawingRow(session, [1, 2]);
    standUpTheCanvasOn(session, celsOf(session, row).first);
    for (final (at, key) in celsOf(session, row).indexed) {
      draw(session, key, seed + at);
    }
    return (session: session, row: row);
  }

  Uint8List picture(EditorSessionManager session, BrushFrameKey key) => session
      .pixelEditing
      .coordinator!
      .currentSurfaceOf(key)
      .tileAt(TileCoord(x: 0, y: 0))!
      .readPixels((_, pixels) => Uint8List.fromList(pixels));

  List<Uint8List> pictures(EditorSessionManager session, LayerId row) => [
    for (final key in celsOf(session, row)) picture(session, key),
  ];

  void board(
    EditorSessionManager session,
    LayerId row,
    PixelClipboardVerb verb,
  ) {
    sweep(session, row, from: 0, to: frames - 1);
    session.pixelVerbs.pixelClipboardVerbStep(verb).step();
  }

  Future<String> saved(EditorSessionManager session, String name) async {
    final path = '${folder.path.replaceAll(r'\', '/')}/$name.anicel';
    await patiently(
      session.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson),
    );
    return path;
  }

  Future<void> close(EditorSessionManager session) async {
    final store = session.renderCaches.brushFrameStore;
    open.remove(session);
    session.dispose();
    await patiently(store.drainTiering());
  }

  /// [into]'s row pasted over: every cel of it is the one copied there.
  void pasted(
    ({EditorSessionManager session, LayerId row}) into,
    List<Uint8List> copied,
  ) {
    expect(pictures(into.session, into.row), isNot(copied));
    board(into.session, into.row, PixelClipboardVerb.pasteAbove);
    expect(pictures(into.session, into.row), copied);
  }

  final since =
      <String, Future<void> Function(EditorSessionManager from, LayerId row)>{
        'nothing': (from, row) async {},
        'its pictures cleared': (from, row) async {
          sweep(from, row, from: 0, to: frames - 1);
          from.pixelVerbs.pixelVerbStep(CelPixelVerb.clearPixels).step();
        },
        'cleared, undone and redone': (from, row) async {
          sweep(from, row, from: 0, to: frames - 1);
          from.pixelVerbs.pixelVerbStep(CelPixelVerb.clearPixels).step();
          from.historyManager
            ..undo()
            ..redo()
            ..undo();
        },
        'its pictures drawn over': (from, row) async {
          for (final key in celsOf(from, row)) {
            draw(from, key, 9);
          }
        },
        'its row gone': (from, row) async {
          from
            ..selectLayer(row)
            ..layerVerbs.deleteActiveLayer();
        },
        'its cut gone': (from, row) async {
          final cut = from.requireActiveCut.id;
          from.cutVerbs.createCut();
          from
            ..selectCut(cut)
            ..cutVerbs.deleteActiveCut();
        },
        'its project closed': (from, row) => close(from),
        'its project closed and the engine lost': (from, row) async {
          await close(from);
          theAppsEngineLostAndLetGo();
        },
      };
  for (final MapEntry(key: what, value: happens) in since.entries) {
    test('🚨$what since, what was copied goes whole into another '
        'project', () async {
      final from = project(1);
      final copied = pictures(from.session, from.row);
      await saved(from.session, 'from');
      final store = from.session.renderCaches.brushFrameStore;
      await patiently(store.drainTiering());
      store.letGoOfBytesTheEngineHolds();
      board(from.session, from.row, PixelClipboardVerb.copy);
      // Else its tiles keep their own, and read whole whatever goes.
      expect(
        [for (final held in clipboard.pixels.heldPictures) held.keptTileBytes],
        List.filled(frames, 0),
        reason: '⛔premise: its bytes are the file\'s alone',
      );

      await happens(from.session, from.row);

      pasted(project(5), copied);
      // And again: a paste leaves the board as full as it was.
      pasted(project(5), copied);
    });
  }

  test('🚨copied, its project saved, closed and opened again, it goes whole '
      'into the one opened', () async {
    final from = project(1);
    final copied = pictures(from.session, from.row);
    board(from.session, from.row, PixelClipboardVerb.copy);
    for (final (at, key) in celsOf(from.session, from.row).indexed) {
      draw(from.session, key, 5 + at);
    }
    final path = await saved(from.session, 'copied');
    await close(from.session);

    final again = await patiently(openedSession(path, make: sessionOn));
    standUpTheCanvasOn(again, celsOf(again, from.row).first);

    pasted((session: again, row: from.row), copied);
  });

  test('however many it took, they are held one way — no bytes and no '
      'picture of their own, a paste nor what goes out to the other programs '
      'leaving either', () async {
    final from = project(1);
    for (final many in [1, frames]) {
      sweep(from.session, from.row, from: 0, to: many - 1);
      from.session.pixelVerbs
          .pixelClipboardVerbStep(PixelClipboardVerb.copy)
          .step();
      final pieces = clipboard.pixels.clip!.pieces;
      expect(pieces, hasLength(many));
      void heldOneWay(String when) => expect(
        [
          for (final piece in pieces)
            (
              piece.image.bytesHere,
              EngineStampPictures.debugHolds(piece.image),
              EngineStampPictures.debugMakesAgain(piece.image),
            ),
        ],
        List.filled(many, (0, false, true)),
        reason: '$many copied, $when',
      );
      heldOneWay('copied');

      final out = clipboard.pixels.piece!.image;
      expect(await patiently(EngineStampPictures.rgbaOnceTold(out)), isNotEmpty);
      heldOneWay('gone out');

      final into = project(5);
      board(into.session, into.row, PixelClipboardVerb.pasteAbove);
      heldOneWay('pasted');
    }
  });

  test('a cel shown by two blocks is two of the clip, one piece — cut off '
      'its cel once', () {
    final (:session, :row) = project(1);
    session
      ..selectLayer(row)
      ..selectFrameIndex(0)
      ..copyFrameAtCurrentFrame()
      ..selectFrameIndex(frames)
      ..pasteLinkedFrameAtCurrentFrame();
    expect(
      shownRow(session, row).timeline[frames]!.frameId,
      shownRow(session, row).timeline[0]!.frameId,
      reason: '⛔premise: linked',
    );
    final steps = session.historyManager.undoCount;

    sweep(session, row, from: 0, to: frames);
    session.pixelVerbs.pixelClipboardVerbStep(PixelClipboardVerb.cut).step();

    final clip = clipboard.pixels.clip!;
    expect(clip.pieces, hasLength(frames));
    expect(clip.rows.single, hasLength(frames + 1));
    expect(clip.rows.single.last.single, same(clip.rows.single.first.single));
    expect(session.historyManager.undoCount, steps + 1);
  });
}
