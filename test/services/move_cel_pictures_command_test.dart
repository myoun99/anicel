import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/cels_a_step_names.dart';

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
import 'package:anicel/src/services/commands/move_cel_pictures_command.dart';

/// F-330 · I-98: a swap trades two cels' PICTURES and leaves the cels.
void main() {
  const canvasSize = CanvasSize(width: 8, height: 8);
  const tileSize = 4;

  BrushFrameKey key(String layer, String frame) => BrushFrameKey(
    projectId: const ProjectId('project'),
    trackId: const TrackId('track'),
    cutId: const CutId('cut'),
    layerId: LayerId(layer),
    pictureId: PictureId.first(FrameId(frame)),
  );

  final a = key('base', 'b1');
  final b = key('rider', 'mirror-b1');
  final c = key('rider', 'mirror-b2');
  final d = key('base', 'b2');

  BrushFrameEditingCoordinator coordinator() => BrushFrameEditingCoordinator(
    initialFrameKey: a,
    frameStore: BrushFrameStore(),
    sessionStore: BrushFrameEditSessionStore(
      canvasSize: canvasSize,
      tileSize: tileSize,
    ),
    historyPolicy: const BrushHistoryPolicy(retainedSessionLimit: 8),
  );

  /// Paints [red] over the cel's top-left tile.
  void seed(BrushFrameEditingCoordinator target, BrushFrameKey cel, int red) {
    final bytes = Uint8List(tileSize * tileSize * 4);
    for (var pixel = 0; pixel < tileSize * tileSize; pixel += 1) {
      bytes.setRange(pixel * 4, pixel * 4 + 4, [red, 0, 0, 255]);
    }
    target.restoreSurfaceSnapshot(
      cel,
      BitmapSurface(
        canvasSize: canvasSize,
        tileSize: tileSize,
        tiles: {
          TileCoord(x: 0, y: 0): BitmapTile(size: tileSize, pixels: bytes),
        },
      ),
    );
  }

  /// The red of the cel's first pixel — 0 for an empty cel.
  int redOf(BrushFrameEditingCoordinator target, BrushFrameKey cel) {
    final tile = target.currentSurfaceOf(cel).tileAt(TileCoord(x: 0, y: 0));
    return tile == null ? 0 : tile.readPixels((_, view) => view[0]);
  }

  test('each cel of a pair takes the other\'s picture, and undo trades '
      'them back', () {
    final target = coordinator();
    seed(target, a, 10);
    seed(target, b, 20);
    seed(target, c, 30);
    seed(target, d, 40);
    final command = MoveCelPicturesCommand(
      coordinator: target,
      moves: [(a, b), (b, a), (c, d), (d, c)],
    );

    command.execute();
    expect([for (final cel in [a, b, c, d]) redOf(target, cel)], [
      20,
      10,
      40,
      30,
    ]);

    command.undo();
    expect([for (final cel in [a, b, c, d]) redOf(target, cel)], [
      10,
      20,
      30,
      40,
    ]);
  });

  // 🗣️-Q4 a (유저 2026-12-18: 「초기화는 그 셀 기록을 끊음」).
  test('names to the history every cel it hangs a picture on, each way', () {
    final target = coordinator();
    seed(target, a, 10);
    seed(target, b, 20);
    seed(target, c, 30);
    final command = MoveCelPicturesCommand(
      coordinator: target,
      moves: [(a, b), (b, a), (c, d)],
    )..execute();

    expect(celsItNames(command), {a, b, c, d});
    for (final undo in [true, false]) {
      expect(
        celsItNames(command),
        containsAll(celsItsFirstReadNames(command, undo: undo)),
      );
    }
  });

  test('an empty cel trades too: the drawn one empties, the empty one is '
      'drawn', () {
    final target = coordinator();
    seed(target, a, 10);

    MoveCelPicturesCommand(
      coordinator: target,
      moves: [(a, b), (b, a)],
    ).execute();

    expect(redOf(target, a), 0);
    expect(redOf(target, b), 10);
  });

  test('a turn of three: each picture goes on, the last comes round — and '
      'undo turns them back', () {
    final target = coordinator();
    seed(target, a, 10);
    seed(target, b, 20);
    seed(target, c, 30);
    final command = MoveCelPicturesCommand(
      coordinator: target,
      moves: [(a, b), (b, c), (c, a)],
    );

    command.execute();
    expect([for (final cel in [a, b, c]) redOf(target, cel)], [30, 10, 20]);

    command.undo();
    expect([for (final cel in [a, b, c]) redOf(target, cel)], [10, 20, 30]);
  });

  /// Every cel whose picture [target]'s store keeps in hand.
  Set<BrushFrameKey> keptBy(BrushFrameEditingCoordinator target) =>
      target.frameStore.bakedSnapshotForSave().hot.keys.toSet();

  // Card a-picture-written-over-is-kept-for-the-undo (2026-12-31).
  test('🎯a cel that takes a picture and gives none has the one it kept '
      'back with the undo, each time round', () {
    final target = coordinator();
    seed(target, a, 10);
    seed(target, b, 20);
    seed(target, c, 30);
    seed(target, d, 40);
    final command = MoveCelPicturesCommand(
      coordinator: target,
      moves: [(a, b), (b, a), (c, d)],
    );

    for (final _ in [1, 2]) {
      command.execute();
      expect([for (final cel in [a, b, d]) redOf(target, cel)], [20, 10, 30]);

      command.undo();
      expect([for (final cel in [a, b, c, d]) redOf(target, cel)], [
        10,
        20,
        30,
        40,
      ]);
      expect(keptBy(target), {a, b, c, d}, reason: 'nothing left aside');
    }
  });

  test('what is told of a picture goes where the picture goes, each way', () {
    final target = coordinator();
    for (final cel in [a, b, c, d]) {
      seed(target, cel, 10);
    }
    target.frameStore
      ..tellNotAsSaved(a)
      ..tellNotAsSaved(d);
    List<BrushFrameKey> told() => [
      for (final cel in [a, b, c, d])
        if (target.frameStore.isNotAsSaved(cel)) cel,
    ];
    final command = MoveCelPicturesCommand(
      coordinator: target,
      moves: [(a, b), (b, a), (c, d)],
    )..execute();

    expect(told(), [b]);

    command.undo();
    expect(told(), [a, d]);
  });

  test('a trade where each cel gives its own keeps nothing beside the '
      'two', () {
    final target = coordinator();
    seed(target, a, 10);
    seed(target, b, 20);

    MoveCelPicturesCommand(
      coordinator: target,
      moves: [(a, b), (b, a)],
    ).execute();

    expect(keptBy(target), {a, b});
  });

  test('🚨two pictures for one cel are refused before any is hung', () {
    final target = coordinator();
    seed(target, a, 10);
    seed(target, b, 20);
    seed(target, c, 30);

    expect(
      MoveCelPicturesCommand(
        coordinator: target,
        moves: [(a, b), (b, c), (d, c)],
      ).execute,
      throwsStateError,
    );
    expect([for (final cel in [a, b, c]) redOf(target, cel)], [10, 20, 30]);
  });

  test('a cel named twice gives its picture once — the second move would '
      'give it again', () {
    final target = coordinator();
    seed(target, a, 10);
    seed(target, b, 20);

    MoveCelPicturesCommand(
      coordinator: target,
      moves: [(a, b), (b, a), (b, a), (a, a)],
    ).execute();

    expect(redOf(target, a), 20);
    expect(redOf(target, b), 10);
  });
}
