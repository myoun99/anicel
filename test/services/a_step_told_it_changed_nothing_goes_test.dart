import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/cache_invalidation_executor.dart';
import 'package:anicel/src/services/canvas_selection.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/command.dart';
import 'package:anicel/src/services/commands/brush_lift_move_history_command.dart';
import 'package:anicel/src/services/commands/cel_snapshot_step.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/history_step_scope.dart';
import 'package:anicel/src/services/undo_surface_snapshot.dart';

import '../helpers/brush_canvas_fixture.dart';

/// 🚨★A STEP TOLD IT CHANGED NOTHING GOES, AND THE HISTORY STANDS AS IT STOOD
/// WITHOUT IT (card a-stroke-told-the-same-keeps-its-undo-step).
///
/// 🗣️F-666 (유저 2026-12-08): a stroke that changes nothing is no edit — no
/// step of it, and the redo before it stands. Known so at pen-up it makes no
/// step (`BrushStrokeHistoryCommand.of`); pen-up never waits for the GPU
/// (유저 12-08), so another is told so a few frames later, its step filed.
///
/// What a stroke is told, the engine says
/// (`a_told_tile_is_the_tile_it_was_told_the_same_as_test`); what the history
/// does with it is here.
void main() {
  /// Everything a listener of [history] sees of its two buttons, from now on.
  List<(bool, bool)> shownBy(HistoryManager history) {
    final shown = [(history.showsUndo, history.showsRedo)];
    history.addListener(
      () => shown.add((history.showsUndo, history.showsRedo)),
    );
    return shown;
  }

  Future<void> tell(_Told step, {required bool nothing}) async {
    step.changedNothing = nothing;
    step.telling.complete();
    await pumpEventQueue();
  }

  group('told it changed nothing', () {
    test('it goes, the steps undone before it are back to be redone, and '
        'neither button blinked', () async {
      final history = HistoryManager();
      final first = _Parked();
      final second = _Parked();
      history
        ..execute(first)
        ..execute(second)
        ..undo()
        ..undo();
      final shown = shownBy(history);
      final step = _Told();

      history.execute(step);

      expect(
        (history.canUndo, history.canRedo),
        (true, false),
        reason: 'a press answers for the step, told or not',
      );
      await tell(step, nothing: true);

      expect((history.undoCount, history.redoCount), (0, 2));
      expect(step.drops, 1, reason: 'it leaves the stack as every step does');
      expect(step.undone, 0, reason: 'nothing to take back: no undo of it ran');
      expect([first.drops, second.drops], [0, 0]);
      expect(shown.toSet(), {(false, true)}, reason: 'at every word of it');
      expect(shown.length, greaterThan(1), reason: 'LIVENESS: words were said');

      history.redo();
      expect([first.ran, second.ran], [2, 1], reason: 'the nearest first');
      history.redo();
      expect([first.ran, second.ran], [2, 2]);
    });

    test('undone and redone before it was told, it goes all the same', () async {
      final history = HistoryManager();
      final step = _Told();
      history
        ..execute(step)
        ..undo()
        ..redo();

      await tell(step, nothing: true);

      expect((history.undoCount, history.redoCount), (0, 0));
    });

    test('a step of many parts goes where every part of it changed nothing',
        () async {
      for (final (others, goes) in <(List<Command> Function(), bool)>[
        (() => [_Told(changedNothing: true)..telling.complete()], true),
        (() => [_Told()..telling.complete()], false),
        // One that cannot say changed something: the frame a stroke drew on.
        (() => [_Parked()], false),
      ]) {
        final history = HistoryManager();
        final step = _Told();
        history.executeAsOneStep('One hand', [...others(), step]);

        await tell(step, nothing: true);

        expect(history.undoCount, goes ? 0 : 1);
      }
    });

    test('it stays where a step stands above it, one was undone above it, or '
        "a gesture's line is being written", () async {
      for (final (above, undo, redo) in <(
        void Function(HistoryManager history),
        int,
        int,
      )>[
        ((history) => history.execute(_Parked()), 2, 0),
        ((history) => history
          ..execute(_Parked())
          ..undo(), 1, 1),
        ((history) {
          history.gestures.open('a gesture');
          history.execute(_Parked());
        }, 1, 0),
      ]) {
        final history = HistoryManager();
        final step = _Told();
        history.execute(step);
        above(history);

        await tell(step, nothing: true);

        expect((history.undoCount, history.redoCount), (undo, redo));
        expect(step.drops, 0);
      }
    });

    test('it stays where it made what its own undo leaves behind', () async {
      final history = HistoryManager()..scope = _Makes();
      final step = _Told();
      history.execute(step);

      await tell(step, nothing: true);

      expect(history.undoCount, 1);
    });
  });

  test('told it changed something it stays, what was undone before it is gone '
      'for good, and the buttons move as it is told', () async {
    final history = HistoryManager();
    final before = _Parked();
    history
      ..execute(before)
      ..undo();
    final step = _Told();
    history.execute(step);
    expect((history.showsUndo, history.showsRedo), (false, true));
    expect(before.drops, 0, reason: '⛔premise: kept till it is told');
    final shown = shownBy(history);

    await tell(step, nothing: false);

    expect((history.undoCount, history.redoCount), (1, 0));
    expect(before.drops, 1);
    expect(shown, [(false, true), (true, false)], reason: 'said, and once');
  });

  test('⛔told it changed something where no button moves, nothing is said: '
      'whoever hears the history works at each word', () async {
    final history = HistoryManager()..execute(_Parked());
    final step = _Told();
    history.execute(step);
    final shown = shownBy(history);

    await tell(step, nothing: false);

    expect(shown, [(true, false)]);
  });

  test("a gesture's line let go of shows its undo as it did while it was "
      'written', () async {
    final history = HistoryManager();
    final line = history.gestures.open('a gesture');
    final step = _Told();
    history.execute(step);
    final shown = shownBy(history);

    line.close();

    expect(history.undoCount, 1);
    expect(shown.toSet(), {(true, false)});
  });

  group('what was undone before a step still to be told is let go of', () {
    for (final (name, moved) in <(
      String,
      void Function(HistoryManager history),
    )>[
      ('as another step is filed', (history) => history.execute(_Parked())),
      ('as the history is cleared', (history) => history.clear()),
      (
        'under memory pressure',
        (history) => history.respondToMemoryPressure(),
      ),
      (
        "as a cel's steps are let go of",
        (history) => history.cutStepsOf(_cel),
      ),
      (
        'as what is left to undo is let go of',
        (history) => history.letGoOfWhatIsLeft(undo: true),
      ),
    ]) {
      test(name, () async {
        final history = HistoryManager();
        final before = _Parked();
        history
          ..execute(before)
          ..undo();
        final step = _Told();
        history.execute(step);

        moved(history);

        expect(before.drops, 1);
        expect(history.showsRedo, isFalse);
        await tell(step, nothing: true);
        expect(history.redoCount, 0, reason: 'and never back');
        expect(before.drops, 1, reason: 'let go of once');
      });
    }

    test('as its tab closes', () async {
      final history = HistoryManager();
      final before = _Parked();
      history
        ..execute(before)
        ..undo();
      final step = _Told();
      history
        ..execute(step)
        ..dispose();

      expect(before.drops, 1);
      await tell(step, nothing: true);
    });
  });

  group('a pair of pictures is one', () {
    const size = CanvasSize(width: 16, height: 16);
    BitmapTile tile() => BitmapTile.blank(size: 8);
    BitmapSurface of(Map<TileCoord, BitmapTile> tiles) =>
        BitmapSurface(canvasSize: size, tileSize: 8, tiles: tiles);
    final here = TileCoord(x: 0, y: 0);
    final there = TileCoord(x: 1, y: 0);
    final one = tile();
    final under = of({here: one});
    bool isOne(BitmapSurface after) =>
        UndoSurfacePair(key: _cel, before: under, after: after)
            .holdsOnePicture;

    test('where the after keeps the very tiles of the before, each in its '
        'place', () {
      expect(isOne(under), isTrue);
      expect(isOne(of({here: one})), isTrue, reason: 'another hold of them');
      // ⛔Alike in every pixel, and not one tile: to know they are alike is
      // to read them, which waits for the GPU.
      expect(isOne(of({here: tile()})), isFalse);
      expect(isOne(of({there: one})), isFalse, reason: 'in another place');
      expect(isOne(of({})), isFalse);
      expect(isOne(of({here: one, there: tile()})), isFalse);
    });

    test('⛔not while a half is let go of: nothing says so then', () {
      final pair = UndoSurfacePair(
        key: _cel,
        before: under,
        after: of({here: one}),
      );
      pair.before.drop();
      expect(pair.holdsOnePicture, isFalse);
    });
  });

  test('a step that kept no picture changed nothing', () {
    expect(_LandedNothing().changedNothing, isTrue);
  });

  test('a move that left every pixel and moved its selection changed '
      'something: its undo puts the selection back', () {
    CanvasSelectionRegion regionAt(double left) => CanvasSelectionRegion.shape(
      CanvasSelectionShape([
        CanvasPoint(x: left, y: 0),
        CanvasPoint(x: left + 8, y: 0),
        CanvasPoint(x: left + 8, y: 8),
        CanvasPoint(x: left, y: 8),
      ]),
    );
    final coordinator = BrushCanvasFixture.createCoordinator(
      frameKeys: BrushCanvasFixture.createFrameKeys(),
    );
    for (final (left, nothing) in [(0.0, true), (40.0, false)]) {
      final move = BrushLiftMoveHistoryCommand(
        coordinator: coordinator,
        frameKey: coordinator.activeFrameKey,
        // Erases where the cel holds nothing: no pixel of it moves.
        landingDabs: [
          BrushDab(
            center: CanvasPoint(x: 4, y: 4),
            color: 0xFF000000,
            size: 4,
            opacity: 1,
            flow: 1,
            hardness: 1,
            pressure: 1,
            sequence: 0,
            erase: true,
          ),
        ],
        regionBefore: regionAt(0),
        readRegion: () => regionAt(left),
        restoreRegion: (_) {},
      )..execute();

      expect(
        move.surfaces!.holdsOnePicture,
        isTrue,
        reason: '⛔premise: no pixel moved',
      );
      expect(move.changedNothing, nothing);
    }
  });
}

const _cel = BrushFrameKey(
  projectId: ProjectId('p'),
  trackId: TrackId('t'),
  cutId: CutId('c'),
  layerId: LayerId('l'),
  pictureId: PictureId.first(FrameId('f')),
);

/// A step that cannot say it changed nothing, its payload in the room.
class _Parked implements Command, ParkableCommand {
  int ran = 0;
  int undone = 0;
  int drops = 0;

  @override
  String get description => 'a step';

  @override
  void execute() => ran += 1;

  @override
  void undo() => undone += 1;

  @override
  Future<bool> parkPayload() async => true;

  @override
  void dropPayload() => drops += 1;
}

/// A step whose tiles are told as [telling] completes.
class _Told extends _Parked implements TidiesOnceTold {
  _Told({this.changedNothing = false});

  final Completer<void> telling = Completer();

  @override
  bool changedNothing;

  @override
  Future<void>? get toldAfter => telling.future;

  @override
  void tidyAfter() {}
}

/// A step of a cel that landed nothing on it, and so holds no pair.
class _LandedNothing with CelSnapshotStep {
  @override
  UndoSurfacePair? get surfaces => null;

  @override
  BrushFrameEditingCoordinator get coordinator => throw UnimplementedError();

  @override
  CacheInvalidationSink? get cacheInvalidationSink => null;
}

/// A project every step of which makes something its undo leaves behind.
class _Makes implements HistoryStepScope {
  @override
  Object? execute(void Function() write) {
    write();
    return 1;
  }

  @override
  void undo(void Function() write, List<Object> made) => write();

  @override
  Object? redo(void Function() write) {
    write();
    return 1;
  }
}
