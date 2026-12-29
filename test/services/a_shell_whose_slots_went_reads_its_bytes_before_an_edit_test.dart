import 'dart:typed_data';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/persistence/busy_file.dart';
import 'package:anicel/src/ui/dialogs/unread_cel_window.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/a_picture_kept_nowhere.dart';
import '../helpers/cels_parked_cold.dart';
import '../helpers/os_file_modes.dart';
import '../helpers/shells_with_no_bytes.dart';

/// 🚨검증/서피스 12-18 16:24 (card an-edit-can-start-from-an-empty-cel-when-
/// its-room-file-misses-a-read — rel f0d5f158f, the run's room held by
/// lockroom.ps1): a cel shown before is a shell on the engine, and a tile
/// of it whose slot the engine let go reads its cel's kept bytes again.
/// With those held, the read threw 「a shell of a cel that has moved on was
/// read」 out of a frame's weighing, unheard, and out of a stroke — gone with
/// no window; 기록에서 되살리기 put such a picture back, and the cel stood
/// white. Here what reads them says it would not read, and an edit asks
/// before it begins.
void main() {
  const canvasSize = CanvasSize(
    width: defaultCelTileSize,
    height: defaultCelTileSize,
  );
  final origin = TileCoord(x: 0, y: 0);
  const cel = BrushFrameKey(
    projectId: ProjectId('p'),
    trackId: TrackId('t'),
    cutId: CutId('c'),
    layerId: LayerId('l'),
    pictureId: PictureId.first(FrameId('f')),
  );

  BitmapSurface ink() {
    final pixels = Uint8List(defaultCelTileSize * defaultCelTileSize * 4);
    for (var i = 0; i < pixels.length; i += 4) {
      pixels[i] = (i ~/ 4) % 251;
      pixels[i + 3] = 255;
    }
    return BitmapSurface(
      canvasSize: canvasSize,
      tileSize: defaultCelTileSize,
      tiles: {origin: BitmapTile(size: defaultCelTileSize, pixels: pixels)},
    );
  }

  Matcher unreadAs(CelReadMiss why, CelKeptIn keptIn) =>
      isA<CelUnreadableNow>()
          .having((miss) => miss.why, 'why', why)
          .having((miss) => miss.keptIn, 'keptIn', keptIn);

  late ShellsWithNoBytes engine;
  late BrushFrameStore store;
  late BrushFrameEditingCoordinator coordinator;

  /// The cel parked in the run's room, looked at and let go — its shell
  /// kept —, then used as that shell: hot, its one tile holding no bytes
  /// here. Answers the shell.
  Future<BitmapSurface> shown() async {
    engine = ShellsWithNoBytes();
    store = BrushFrameStore(shells: engine);
    parkCold(store, {cel: ink()});
    final looked = (await store.lookAhead(cel, canvasSize: canvasSize))!;
    store.keepShellOf(
      cel,
      looked,
      canvasSize: canvasSize,
      revision: store.sourceRevisionOf(cel),
    );
    final shell = engine.made.last;
    expect(
      store.bakedSurfaceOrNull(cel),
      same(shell),
      reason: '⛔premise: the use took the shell',
    );
    expect(
      shell.tiles[origin]!.hasItsBytesHere,
      isFalse,
      reason: '⛔premise: no bytes here',
    );
    coordinator = BrushFrameEditingCoordinator(
      initialFrameKey: cel,
      frameStore: store,
      sessionStore: BrushFrameEditSessionStore(
        canvasSize: canvasSize,
        tileSize: defaultCelTileSize,
      ),
      historyPolicy: const BrushHistoryPolicy(),
    );
    expect(
      coordinator.whyAnEditOfItIsRefused(cel),
      isNull,
      reason: '⛔premise: shown, it reads',
    );
    return shell;
  }

  /// The engine lets go of every slot of it, and its park is held — as
  /// lockroom.ps1 holds the run's room. Answers how to let go.
  void Function() slotsGoneAndTheRoomHeld() {
    engine
      ..slots = false
      ..whole = false;
    final held = holdUnread(
      store.bakedSnapshotForSave().cold[cel]!.filePath,
    );
    var let = false;
    void letGo() {
      if (!let) {
        let = true;
        held();
      }
    }

    addTearDown(letGo);
    return letGo;
  }

  test('🚨a tile of it read again says it would not read — busy, in the '
      'run\'s room: the cel has not moved on', () async {
    final shell = await shown();
    slotsGoneAndTheRoomHeld();
    // ⛔Mutation: read as none → 「a shell of a cel that has moved on was
    // read」, a StateError no reader of a picture hears.
    expect(
      () => shell.tiles[origin]!.readPixels((_, _) {}),
      throwsA(unreadAs(CelReadMiss.busy, CelKeptIn.runsRoom)),
    );
  }, skip: nothingIsHeldHere);

  test('🚨an edit of it is refused before it begins — and begins once '
      'the room reads', () async {
    await shown();
    final letGo = slotsGoneAndTheRoomHeld();

    // ⛔Mutation: the session stands, so nothing asked → the stroke reads
    // the tile mid-way and is gone with no window.
    expect(
      coordinator.whyAnEditOfItIsRefused(cel),
      unreadAs(CelReadMiss.busy, CelKeptIn.runsRoom),
    );

    letGo();
    expect(coordinator.whyAnEditOfItIsRefused(cel), isNull);
  }, skip: nothingIsHeldHere);

  test('🚨so is an edit of one pasted of a project closed since: its bytes '
      'are kept nowhere any more, and it is told gone — of this '
      'cel', () async {
    await shown();
    store.storeBakedSurface(cel, aPictureKeptNowhere(ink()));
    // The one engine, which holds no slot of it.
    engine
      ..slots = false
      ..whole = false;

    // ⛔Mutation: thrown as an error with no cel in it → the edit's asking
    // comes apart, and the pen-down draws nothing with no window.
    expect(
      coordinator.whyAnEditOfItIsRefused(cel),
      unreadAs(CelReadMiss.gone, CelKeptIn.runsRoom),
    );
  });

  test('🚨다시 읽기 of it does not read while the room is held — and '
      'reads once it is let go', () async {
    await shown();
    final letGo = slotsGoneAndTheRoomHeld();

    // ⛔Mutation: in hand taken as read → true, the window down over a
    // black canvas with no word (검증/서피스 12-18 19:59, 2/2).
    final reads = engine.readsOfTheKept;
    expect(await store.readAgain(cel), isFalse);
    expect(store.readsAgainOf(cel), 0, reason: 'nothing read anew');
    expect(
      engine.readsOfTheKept - reads,
      BusyFile.tries,
      reason: 'tried as a held file is — its room stands, held',
    );
    expect(
      coordinator.whyAnEditOfItIsRefused(cel),
      unreadAs(CelReadMiss.busy, CelKeptIn.runsRoom),
      reason: 'what the edit asks, it answered',
    );

    letGo();
    expect(await store.readAgain(cel), isTrue);
    expect(store.readsAgainOf(cel), 1);
    expect(coordinator.whyAnEditOfItIsRefused(cel), isNull);
  }, skip: nothingIsHeldHere);

  test('nothing is read where every slot stands, the room held or not',
      () async {
    await shown();
    slotsGoneAndTheRoomHeld();
    engine
      ..slots = true
      ..whole = true;
    final reads = engine.readsOfTheKept;

    expect(coordinator.whyAnEditOfItIsRefused(cel), isNull);
    expect(engine.readsOfTheKept, reads, reason: 'its slots are read');
  });

  test('🚨기록에서 되살리기 does not put back a held picture that would not '
      'read now — greyed, the history holding it on disk', () async {
    final shell = await shown();
    final history = _Holding(shell);
    addTearDown(history.dispose);
    final unread = UnreadCelsOfAnEdit(
      coordinator,
      {
        cel: CelUnreadableNow(
          cel,
          why: CelReadMiss.busy,
          keptIn: CelKeptIn.runsRoom,
        ),
      },
      history: history,
    );
    expect(unread.heldPictures, {cel: shell}, reason: '⛔premise: it reads');

    final letGo = slotsGoneAndTheRoomHeld();
    // ⛔Mutation: held, so put back → the cel white till the room reads,
    // and its next stroke gone with no word.
    expect(unread.heldPictures, isNull);
    expect(unread.historyHasStepsOfThem, isTrue, reason: 'on disk, not none');

    letGo();
    expect(unread.heldPictures, {cel: shell});
  }, skip: nothingIsHeldHere);
}

/// A history whose steps hold [_picture] of every cel, in RAM.
final class _Holding extends HistoryManager {
  _Holding(this._picture);

  final BitmapSurface _picture;

  @override
  BitmapSurface? heldPictureOf(
    BrushFrameKey cel, {
    BrushFrameKey Function(BrushFrameKey key)? canonical,
  }) => _picture;

  @override
  bool hasStepsOf(
    BrushFrameKey cel, {
    BrushFrameKey Function(BrushFrameKey key)? canonical,
  }) => true;
}
