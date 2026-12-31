import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/cels_ahead.dart';
import 'package:anicel/src/services/command.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/undo_surface_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️Card an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-
/// read-Q4 a (유저 2026-12-18: 「기록에서 되살리기 버튼 + 초기화는 그 셀 기록을
/// 끊음」): the history lets go of a cel begun again — and of every step that
/// would meet it, or a cel it traded with, other than as it left it — and
/// answers what its steps last left of a cel, where it holds that in RAM.
void main() {
  const size = defaultCelTileSize;
  const canvas = CanvasSize(width: 2 * size, height: size);

  BrushFrameKey cel(String id) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(id)),
  );

  final x = cel('x');
  final y = cel('y');
  final z = cel('z');

  BitmapSurface picture(int fill) => BitmapSurface(
    canvasSize: canvas,
    tileSize: size,
    tiles: {
      TileCoord(x: 0, y: 0): BitmapTile(
        size: size,
        pixels: BitmapTile.blank(size: size).pixels
          ..fillRange(0, size * size * 4, fill),
      ),
    },
  );

  _Stroke stroke(BrushFrameKey on, int from, int to, [String? name]) =>
      _Stroke(
    on,
    name ?? 'stroke',
    before: UndoSurfaceSnapshot(
      key: on,
      snapshot: picture(from),
      sharedWith: null,
    ),
    after: UndoSurfaceSnapshot(
      key: on,
      snapshot: picture(to),
      sharedWith: null,
    ),
  );

  /// The steps each way, oldest first: [taken], then [undone] of them
  /// undone again — the redo stack's nearest first.
  HistoryManager historyOf(List<Command> taken, {int undone = 0}) {
    final history = HistoryManager();
    taken.forEach(history.execute);
    for (var i = 0; i < undone; i += 1) {
      history.undo();
    }
    return history;
  }

  /// The steps [history] would undo, oldest first — each undone and
  /// redone again, the history left as it was.
  List<String> undoable(HistoryManager history) {
    final from = _ran.length;
    var undone = 0;
    for (; history.canUndo; undone += 1) {
      history.undo();
    }
    final names = _ran.sublist(from).reversed.toList();
    for (var i = 0; i < undone; i += 1) {
      history.redo();
    }
    return names;
  }

  /// The steps [history] would redo, nearest first — each redone and
  /// undone again.
  List<String> redoable(HistoryManager history) {
    final from = _ran.length;
    var redone = 0;
    for (; history.canRedo; redone += 1) {
      history.redo();
    }
    final names = _ran.sublist(from).toList();
    for (var i = 0; i < redone; i += 1) {
      history.undo();
    }
    return names;
  }

  group('cutStepsOf', () {
    test('lets go of the cel\'s steps each way, and no other cel\'s', () {
      final history = historyOf([
        stroke(x, 0, 1, 'x1'),
        stroke(y, 0, 1, 'y1'),
        stroke(x, 1, 2, 'x2'),
        stroke(z, 0, 1, 'z1'),
        stroke(x, 2, 3, 'x3'),
      ], undone: 2);
      expect(undoable(history), ['x1', 'y1', 'x2'], reason: '⛔premise');
      expect(redoable(history), ['z1', 'x3'], reason: '⛔premise');

      history.cutStepsOf(x);

      expect(undoable(history), ['y1']);
      expect(redoable(history), ['z1']);
    });

    test('🚨a step let go of takes every step past it of a cel it traded '
        'with — they would meet it as the cut one left it — and a nearer '
        'one of that cel stands', () {
      final history = historyOf([
        stroke(y, 0, 1, 'y-old'),
        stroke(z, 0, 1, 'z-old'),
        _Trade(x, y, 'trade'),
        stroke(y, 1, 2, 'y-new'),
      ]);

      history.cutStepsOf(x);

      // ⛔Mutation: no closure (only steps of x) → y-old stays, to be undone
      // onto a y the trade left.
      expect(undoable(history), ['z-old', 'y-new']);
    });

    test('a step that changed the document too takes every step past it', () {
      final history = historyOf([
        stroke(z, 0, 1, 'z-old'),
        _Resize([x], 'resize'),
        stroke(z, 1, 2, 'z-new'),
      ]);

      history.cutStepsOf(x);

      // ⛔Mutation: a document step cut as a picture step → z-old stays,
      // undone past a document the resize no longer takes back.
      expect(undoable(history), ['z-new']);
    });

    test('a step of many parts, one of which changed the document, takes '
        'every step past it too', () {
      final history = HistoryManager();
      history.execute(stroke(z, 0, 1, 'z-old'));
      history.executeAsOneStep('stroke and resize', [
        stroke(x, 0, 1),
        _Resize([x]),
      ]);
      history.execute(stroke(z, 1, 2, 'z-new'));

      history.cutStepsOf(x);

      // ⛔Mutation: a composite counted pictures-only whatever its parts →
      // z-old stays.
      expect(undoable(history), ['z-new']);
    });

    test('the redo stack the same way, from its nearest', () {
      final history = historyOf([
        _Trade(x, y, 'trade'),
        stroke(y, 1, 2, 'y-later'),
        stroke(z, 1, 2, 'z-later'),
      ], undone: 3);
      expect(redoable(history), ['trade', 'y-later', 'z-later']);

      history.cutStepsOf(x);

      expect(redoable(history), ['z-later']);
    });

    test('a cel named as the store names it — a 겸용 row\'s is its '
        'group\'s', () {
      final history = historyOf([stroke(x, 0, 1, 'x1')]);

      history.cutStepsOf(y, canonical: (key) => key == y ? x : key);

      expect(undoable(history), isEmpty);
    });

    test('tells its listeners once it lets go of a step, and not when it '
        'has none to', () {
      final history = historyOf([stroke(y, 0, 1, 'y1')]);
      var told = 0;
      history.addListener(() => told += 1);
      final revision = history.revision;

      history.cutStepsOf(x);
      expect((told, history.revision), (0, revision));

      history.cutStepsOf(y);
      expect(told, 1);
      expect(history.revision, isNot(revision));
    });
  });

  // 🗣️-Q5 a (유저 2026-12-18): the way on past a step whose copy is gone.
  group('letGoOfWhatIsLeft', () {
    for (final undo in [true, false]) {
      test('lets go of every step left to ${undo ? 'undo' : 'redo'}, whatever '
          'its cel, and of none the other way — and says so', () {
        final history = historyOf([
          stroke(x, 0, 1, 'x1'),
          _Resize([y], 'resize'),
          stroke(z, 0, 1, 'z1'),
          stroke(x, 1, 2, 'x2'),
        ], undone: 2);
        expect(undoable(history), ['x1', 'resize'], reason: '⛔premise');
        expect(redoable(history), ['z1', 'x2'], reason: '⛔premise');
        final revision = history.revision;
        var told = 0;
        history.addListener(() => told += 1);

        history.letGoOfWhatIsLeft(undo: undo);

        expect(told, 1);
        expect(history.revision, isNot(revision));
        expect((history.canUndo, history.canRedo), (!undo, undo));
        expect(undoable(history), undo ? isEmpty : ['x1', 'resize']);
        expect(redoable(history), undo ? ['z1', 'x2'] : isEmpty);
      });
    }
  });

  group('heldPictureOf', () {
    void samePicture(BitmapSurface? actual, int fill) {
      expect(actual, isNotNull);
      expect(
        actual!.tiles[TileCoord(x: 0, y: 0)]!.pixels,
        picture(fill).tiles[TileCoord(x: 0, y: 0)]!.pixels,
      );
    }

    test('is the after of the nearest step of it taken', () {
      final history = historyOf([stroke(x, 0, 1), stroke(y, 0, 5)]);
      samePicture(history.heldPictureOf(x), 1);
      expect(history.hasStepsOf(x), isTrue);
    });

    test('is the before of the nearest step of it undone', () {
      final history = historyOf([stroke(x, 0, 1), stroke(x, 1, 2)], undone: 1);
      samePicture(history.heldPictureOf(x), 1);
    });

    test('of a cel whose every step is undone, its steps are there still', () {
      final history = historyOf([stroke(x, 0, 1)], undone: 1);
      // ⛔Mutation (검증/메인PC 12-18 q1): the taken steps alone asked →
      // the greyed way says 「no step of it」 where its copy is on disk.
      expect(history.hasStepsOf(x), isTrue);
      samePicture(history.heldPictureOf(x), 0);
    });

    test('🚨where the nearest taken step leaves no picture of its own, the '
        'before of the nearest undone — the cel as it stands', () {
      final history = historyOf([
        stroke(x, 0, 1),
        _Wall(x, picture(7)),
        stroke(x, 1, 2),
      ], undone: 1);
      // ⛔Mutation (검증/메인PC 12-18 q2): the taken side's answer final
      // → null, though the stroke undone holds the cel as it is.
      samePicture(history.heldPictureOf(x), 1);
    });

    test('🚨of a step of many parts, the part that left it so — the last as '
        'taken, the first as undone', () {
      final taken = HistoryManager()
        ..executeAsOneStep('two', [stroke(x, 0, 1), stroke(x, 1, 2)]);
      // ⛔Mutation: the first part asked → 1.
      samePicture(taken.heldPictureOf(x), 2);

      final undone = HistoryManager()
        ..executeAsOneStep('two', [stroke(x, 0, 1), stroke(x, 1, 2)])
        ..undo();
      samePicture(undone.heldPictureOf(x), 0);
    });

    test('⛔not a part that changed it without a picture kept, nor one that '
        'changes the document — the cel as it is not', () {
      final traded = HistoryManager()
        ..executeAsOneStep('stroke then trade', [
          stroke(x, 0, 1),
          _Trade(x, y),
        ]);
      expect(traded.heldPictureOf(x), isNull);

      final walled = historyOf([stroke(x, 0, 1), _Wall(x, picture(7))]);
      // ⛔Mutation: any picture-restoring part asked → 7, the picture the
      // wall cut, not the cel.
      expect(walled.heldPictureOf(x), isNull);
      expect(walled.hasStepsOf(x), isTrue);
    });

    test('none where no step puts a picture on it', () {
      final history = historyOf([stroke(y, 0, 1)]);
      expect(history.heldPictureOf(x), isNull);
      expect(history.hasStepsOf(x), isFalse);
    });

    test('names the cel as the store does', () {
      final history = historyOf([stroke(x, 0, 3)]);
      samePicture(
        history.heldPictureOf(y, canonical: (key) => key == y ? x : key),
        3,
      );
      expect(
        history.hasStepsOf(y, canonical: (key) => key == y ? x : key),
        isTrue,
      );
    });
  });
}

/// The names of the steps run, either way, in turn.
final _ran = <String>[];

/// A stroke on [cel]: its picture kept before and after.
final class _Stroke extends Command
    implements ChangesOnlyPictures, PictureRestoringCommand {
  _Stroke(
    this.cel,
    this.description, {
    required this.before,
    required this.after,
  });

  final BrushFrameKey cel;
  final UndoSurfaceSnapshot before;
  final UndoSurfaceSnapshot after;

  @override
  final String description;

  @override
  void execute() => _ran.add(description);

  @override
  void undo() => _ran.add(description);

  @override
  void readCelsFirst(CelsReadFirst cels, {required bool undo}) {}

  @override
  void visitCels(void Function(BrushFrameKey cel) visit) => visit(cel);

  @override
  void readAhead(SnapshotsPutBack cels, {required bool undo}) =>
      cels.readSnapshot(cel, undo ? before : after, () => null);

  @override
  void dropReadAhead() {}

  @override
  void visitHeldTiles(HeldTileVisitor visit, {required bool undone}) {}
}

/// Pictures traded between two cels, kept as no snapshot.
final class _Trade extends Command implements ChangesOnlyPictures {
  _Trade(this.from, this.to, [this.description = 'trade']);

  final BrushFrameKey from;
  final BrushFrameKey to;

  @override
  final String description;

  @override
  void execute() => _ran.add(description);

  @override
  void undo() => _ran.add(description);

  @override
  void readCelsFirst(CelsReadFirst cels, {required bool undo}) {}

  @override
  void visitCels(void Function(BrushFrameKey cel) visit) {
    visit(from);
    visit(to);
  }
}

/// A step that changes the document and the pictures of [cels].
final class _Resize extends Command implements ReadsCelsFirst {
  _Resize(this.cels, [this.description = 'resize']);

  final List<BrushFrameKey> cels;

  @override
  final String description;

  @override
  void execute() => _ran.add(description);

  @override
  void undo() => _ran.add(description);

  @override
  void readCelsFirst(CelsReadFirst cels, {required bool undo}) {}

  @override
  void visitCels(void Function(BrushFrameKey cel) visit) => cels.forEach(visit);
}

/// A wall's move: the document changed, and what it cut of [cel] kept and
/// read either way — the picture before the cut, not the cel as it is.
final class _Wall extends Command
    implements ReadsCelsFirst, PictureRestoringCommand {
  _Wall(this.cel, BitmapSurface cut)
    : _cut = UndoSurfaceSnapshot(key: cel, snapshot: cut, sharedWith: null);

  final BrushFrameKey cel;
  final UndoSurfaceSnapshot _cut;

  @override
  String get description => 'wall';

  @override
  void execute() => _ran.add(description);

  @override
  void undo() => _ran.add(description);

  @override
  void readCelsFirst(CelsReadFirst cels, {required bool undo}) {}

  @override
  void visitCels(void Function(BrushFrameKey cel) visit) => visit(cel);

  @override
  void readAhead(SnapshotsPutBack cels, {required bool undo}) =>
      cels.readSnapshot(cel, _cut, () => null);

  @override
  void dropReadAhead() {}

  @override
  void visitHeldTiles(HeldTileVisitor visit, {required bool undone}) {}
}
