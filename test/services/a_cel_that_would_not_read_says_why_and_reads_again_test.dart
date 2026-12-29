import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/caught_errors.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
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

import '../helpers/cels_kept_in_a_file.dart';
import '../helpers/cels_parked_cold.dart';

/// 🚨Card an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read
/// (12-16, the base lane): a cel whose kept bytes would not read says why —
/// its file held this moment, or gone — wherever it is kept, the run's room
/// or the project file; is read again by the hand's asking, tried as a save
/// tries a held file; and is begun again on nothing by it (-Q2's 다시 읽기
/// · 초기화). A read that takes it for none meanwhile is heard.
void main() {
  const canvasSize = CanvasSize(width: 8, height: 8);
  const tileSize = 128;
  const cel = BrushFrameKey(
    projectId: ProjectId('project'),
    trackId: TrackId('track'),
    cutId: CutId('cut'),
    layerId: LayerId('layer'),
    pictureId: PictureId.first(FrameId('frame')),
  );

  /// The cel's picture: one colour over the whole canvas.
  BitmapSurface inked() => BitmapSurface(
    canvasSize: canvasSize,
    tileSize: tileSize,
    tiles: {
      TileCoord(x: 0, y: 0): BitmapTile(
        size: tileSize,
        pixels: Uint8List.fromList([
          for (var at = 0; at < tileSize * tileSize; at += 1)
            ...const [0x30, 0x60, 0x90, 0xFF],
        ]),
      ),
    },
  );

  /// The cel parked in the run's room: [store], its park, and the park
  /// taken away a moment — a volume that blinked — and how to bring it back.
  ({BrushFrameStore store, File park, void Function() back}) parkedAway() {
    final store = BrushFrameStore();
    parkCold(store, {cel: inked()});
    final park = File(store.bakedSnapshotForSave().cold[cel]!.filePath);
    final away = park.renameSync('${park.path}.away');
    return (store: store, park: park, back: () => away.renameSync(park.path));
  }

  BrushFrameEditingCoordinator over(BrushFrameStore store) =>
      BrushFrameEditingCoordinator(
        initialFrameKey: cel,
        frameStore: store,
        sessionStore: BrushFrameEditSessionStore(
          canvasSize: canvasSize,
          tileSize: tileSize,
        ),
        historyPolicy: const BrushHistoryPolicy(),
      );

  BrushDab dab({required int x, required int y}) => BrushDab(
    center: CanvasPoint(x: x.toDouble(), y: y.toDouble()),
    color: 0xFF000000,
    size: 2,
    opacity: 1,
    flow: 1,
    hardness: 1,
    tipShape: BrushTipShape.round,
    pressure: 1,
    sequence: 0,
  );

  /// The [channel]th byte of the cel's stored picture at ([x], [y]) — 0,
  /// red; 3, alpha — or 0 where the cel holds none there.
  int byteAt(
    BrushFrameStore store, {
    required int x,
    required int y,
    int channel = 0,
  }) {
    final tile = store.bakedSurfaceOrNull(cel)!.tiles[TileCoord(x: 0, y: 0)];
    return tile?.pixels[tile.byteOffsetForPixel(x: x, y: y) + channel] ?? 0;
  }

  int redAt(BrushFrameStore store, {required int x, required int y}) =>
      byteAt(store, x: x, y: y);

  /// Refused as unread for [why], its bytes kept in [keptIn] — what the
  /// window says of it (공통's four: the project file or the run's room,
  /// gone or busy).
  Matcher unreadAs(CelReadMiss why, CelKeptIn keptIn) =>
      isA<CelUnreadableNow>()
          .having((miss) => miss.why, 'why', why)
          .having((miss) => miss.keptIn, 'keptIn', keptIn);

  /// The cel kept by [family] — parked in the run's room, or a stretch of
  /// the project file — its file away a moment, and how to bring it back.
  ({BrushFrameStore store, void Function() back}) awayIn(String family) {
    final store = BrushFrameStore();
    final String path;
    if (family == 'room') {
      parkCold(store, {cel: inked()});
      path = store.bakedSnapshotForSave().cold[cel]!.filePath;
    } else {
      path = keepInAFile(store, {cel: inked()})[cel]!.filePath;
    }
    final away = File(path).renameSync('$path.away');
    return (store: store, back: () => away.renameSync(path));
  }

  /// Back, the cel is as it was kept: none of it hot or dirty for a save,
  /// and every byte of its picture.
  void untouched(BrushFrameStore store, void Function() back) {
    back();
    final save = store.bakedSnapshotForSave();
    expect(save.hot.containsKey(cel), isFalse, reason: 'no hot picture');
    expect(save.dirtyTicks.containsKey(cel), isFalse, reason: 'not dirty');
    expect(
      store.bakedSurfaceOrNull(cel)!.tiles[TileCoord(x: 0, y: 0)]!.pixels,
      inked().tiles[TileCoord(x: 0, y: 0)]!.pixels,
      reason: 'every byte of the picture',
    );
  }

  // 🔬Each family × each way into an edit (검증/메인PC's probes, 12-16 —
  // D:/anicel-qa/mut1216): the guard's pins went green with a blank
  // session planted by the screen's asking or by a frame chosen, and a
  // stretch of the file threw its own error out of the screen's asking.
  for (final family in ['room', 'file']) {
    final keptIn = family == 'room'
        ? CelKeptIn.runsRoom
        : CelKeptIn.projectFile;
    group('a cel kept in the $family whose file is gone', () {
      test('🚨is told so, and its first stroke refused', () {
        final (:store, :back) = awayIn(family);
        expect(
          () => store.bakedSurfaceOrNone(cel),
          throwsA(unreadAs(CelReadMiss.gone, keptIn)),
        );
        final coordinator = over(store);
        expect(
          () => coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]),
          throwsA(unreadAs(CelReadMiss.gone, keptIn)),
        );
        expect(
          () => coordinator.restoreSurfaceSnapshot(cel, inked()),
          throwsA(unreadAs(CelReadMiss.gone, keptIn)),
        );
        untouched(store, back);
      });

      test('🚨shown as nothing to the screen that asks — and a stroke after '
          'refused', () {
        final (:store, :back) = awayIn(family);
        final coordinator = over(store);
        expect(
          coordinator.activeSessionState.canvasState.currentSurface
              .holdsNothing,
          isTrue,
        );
        expect(
          () => coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]),
          throwsA(unreadAs(CelReadMiss.gone, keptIn)),
        );
        expect(
          () => coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]),
          throwsA(unreadAs(CelReadMiss.gone, keptIn)),
          reason: 'the second stroke too',
        );
        untouched(store, back);
      });

      // ⚠️Each its own stroke: a size adopted lets the sessions go, so a
      // blank one planted by the choice would be gone by a stroke after
      // both (base lane's mutant M13, 12-16).
      test('🚨chosen — a stroke after refused; its canvas adopted there '
          'and back — a stroke after refused', () {
        final (:store, :back) = awayIn(family);
        final coordinator = over(store)..selectFrame(cel);
        expect(
          () => coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]),
          throwsA(unreadAs(CelReadMiss.gone, keptIn)),
          reason: 'chosen',
        );
        coordinator
          ..adoptCanvasSize(const CanvasSize(width: 16, height: 16))
          ..adoptCanvasSize(canvasSize);
        expect(
          () => coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]),
          throwsA(unreadAs(CelReadMiss.gone, keptIn)),
          reason: 'its canvas adopted there and back',
        );
        untouched(store, back);
      });
    });
  }

  test('🚨a cut read whole for a resize\'s undo, one of its cels gone, is '
      'refused by the same miss — named, before any is written', () {
    final (:store, :back) = awayIn('room');
    addTearDown(back);
    expect(
      () => store.bakedSurfacesForCut(cel.cutId),
      throwsA(unreadAs(CelReadMiss.gone, CelKeptIn.runsRoom)),
    );
  });

  test('what such a cel is shown as is one while it stands, and follows the '
      'canvas to a new size', () {
    final (:store, :back) = awayIn('room');
    addTearDown(back);
    final coordinator = over(store);
    final first = coordinator.activeSessionState;
    expect(identical(coordinator.activeSessionState, first), isTrue);
    coordinator.adoptCanvasSize(const CanvasSize(width: 16, height: 16));
    expect(
      coordinator.activeSessionState.canvasState.currentSurface.canvasSize,
      const CanvasSize(width: 16, height: 16),
    );
  });

  test('🚨asked meanwhile, then read: the next asking is the picture, and a '
      'stroke lands on it', () {
    final (:store, :back) = awayIn('room');
    final coordinator = over(store);
    expect(
      coordinator.activeSessionState.canvasState.currentSurface.holdsNothing,
      isTrue,
    );
    back();
    expect(
      coordinator.activeSessionState.canvasState.currentSurface.holdsNothing,
      isFalse,
    );
    coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]);
    expect(redAt(store, x: 1, y: 1), lessThan(0x30), reason: 'it landed');
    expect(redAt(store, x: 6, y: 6), 0x30, reason: 'on the picture');
  });

  test('once read, a restore is taken again', () {
    final (:store, :back) = awayIn('room');
    final coordinator = over(store);
    expect(
      () => coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]),
      throwsA(isA<CelUnreadableNow>()),
    );
    back();
    coordinator.restoreSurfaceSnapshot(cel, coordinator.currentSurfaceOf(cel));
  });

  test(
    '🚨a park held by another this moment is told as busy',
    () {
      final (:store, :park, :back) = parkedAway();
      back();
      final held = park.openSync(mode: FileMode.append)
        ..lockSync(FileLock.exclusive);
      addTearDown(held.closeSync);
      expect(
        () => store.bakedSurfaceOrNone(cel),
        throwsA(unreadAs(CelReadMiss.busy, CelKeptIn.runsRoom)),
      );
    },
    skip: Platform.isWindows ? false : 'a lock refuses a read on Windows',
  );

  // The window's four (공통, card an-export-goes-out-without-a-cel-it-
  // could-not-read-a-moment): the room or the project file, gone or busy
  // — the two gone in the families above, a park busy just before.
  test(
    '🚨a stretch of the project file held by another this moment is told '
    'as busy, and as the project file\'s',
    () {
      final store = BrushFrameStore();
      final file = File(keepInAFile(store, {cel: inked()})[cel]!.filePath);
      final held = file.openSync(mode: FileMode.append)
        ..lockSync(FileLock.exclusive);
      addTearDown(held.closeSync);
      expect(
        () => store.bakedSurfaceOrNone(cel),
        throwsA(unreadAs(CelReadMiss.busy, CelKeptIn.projectFile)),
      );
    },
    skip: Platform.isWindows ? false : 'a lock refuses a read on Windows',
  );

  test('a read that takes a park that would not read for none meanwhile is '
      'heard — the debug window says why the picture was missing', () {
    CaughtErrors.forget();
    addTearDown(CaughtErrors.forget);
    final (:store, park: _, back: _) = parkedAway();
    expect(store.bakedSurfaceOrNull(cel), isNull);
    expect(
      CaughtErrors.lines().join('\n'),
      contains('CelUnreadableNow'),
    );
  });

  test('🚨read again (다시 읽기): false while the park is gone — the edit '
      'still refused; once it reads, true, and the edit and the restore '
      'land on the picture', () async {
    final (:store, park: _, :back) = parkedAway();
    final coordinator = over(store);
    expect(
      () => coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]),
      throwsA(isA<CelUnreadableNow>()),
    );

    expect(await coordinator.readAgain(cel), isFalse);
    expect(
      () => coordinator.restoreSurfaceSnapshot(cel, inked()),
      throwsA(isA<CelUnreadableNow>()),
      reason: 'nothing of it changed',
    );

    back();
    expect(await coordinator.readAgain(cel), isTrue);
    coordinator.restoreSurfaceSnapshot(cel, inked());
    coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]);
    expect(redAt(store, x: 1, y: 1), lessThan(0x30), reason: 'it landed');
    expect(redAt(store, x: 6, y: 6), 0x30, reason: 'on the picture');
  });

  test('🚨read again once the hand drew on it: its session stands as the hand '
      'left it', () async {
    final (:store, park: _, :back) = parkedAway();
    final coordinator = over(store);
    expect(
      () => coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]),
      throwsA(isA<CelUnreadableNow>()),
    );
    back();
    coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]);
    final drawnOn = coordinator.sessionStore.sessionOrNull(cel);
    expect(drawnOn, isNotNull, reason: '⛔premise');

    // The app's own pass, come to a cel the hand read meanwhile.
    expect(await coordinator.readAgain(cel), isTrue);

    expect(
      identical(coordinator.sessionStore.sessionOrNull(cel), drawnOn),
      isTrue,
      reason: 'begun anew, it has lost the steps it kept to undo by',
    );
    expect(redAt(store, x: 1, y: 1), lessThan(0x30), reason: 'it landed');
  });

  test(
    '🚨read again tries a held park again as a save tries a held file — '
    'one let go a moment later reads',
    () async {
      final (:store, :park, :back) = parkedAway();
      back();
      final held = park.openSync(mode: FileMode.append)
        ..lockSync(FileLock.exclusive);
      final coordinator = over(store);
      expect(
        () => coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]),
        throwsA(unreadAs(CelReadMiss.busy, CelKeptIn.runsRoom)),
      );
      Timer(const Duration(milliseconds: 100), held.closeSync);

      expect(await coordinator.readAgain(cel), isTrue);
      expect(redAt(store, x: 6, y: 6), 0x30);
    },
    skip: Platform.isWindows ? false : 'a lock refuses a read on Windows',
  );

  test('🚨begun again on nothing (초기화): the picture let go — an edit lands '
      'on nothing, and the park coming back brings none of it', () {
    final (:store, park: _, :back) = parkedAway();
    final coordinator = over(store);
    expect(
      () => coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]),
      throwsA(isA<CelUnreadableNow>()),
    );

    coordinator.startBlank(cel);
    expect(store.isCelParked(cel), isFalse, reason: 'its park let go');
    coordinator.restoreSurfaceSnapshot(cel, coordinator.currentSurfaceOf(cel));
    expect(
      coordinator.activeSessionState.canvasState.currentSurface.holdsNothing,
      isTrue,
    );
    coordinator.commitSourceStroke(sourceDabs: [dab(x: 1, y: 1)]);
    back();

    expect(
      byteAt(store, x: 1, y: 1, channel: 3),
      greaterThan(0),
      reason: 'it landed',
    );
    expect(
      byteAt(store, x: 6, y: 6, channel: 3),
      0,
      reason: 'nothing of the picture',
    );
    expect(store.isCelFileBacked(cel), isFalse);
  });
}
