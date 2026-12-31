import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/keys_as_saved.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/a_cel_of_one_tile.dart';

/// The key a cel moved since it was saved was saved by
/// ([KeysAsSaved]): the one it had as the file was written, through any
/// number of moves, a save that lands or fails, and moves made while one
/// runs.
void main() {
  BrushFrameKey on(String row) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: LayerId(row),
    pictureId: const PictureId.first(FrameId('cel')),
  );
  final a = on('a');
  final b = on('b');
  final c = on('c');

  const canvas = CanvasSize(width: 256, height: 256);

  late KeysAsSaved keys;
  setUp(() => keys = KeysAsSaved());

  test('one never moved is under its own key', () {
    expect(keys.of(a), a);
    expect(keys.asASaveBegins(), isEmpty);
  });

  test('one moved, and moved again, is under the first', () {
    keys
      ..moved(a, b)
      ..moved(b, c);

    expect(keys.of(c), a);
    expect(keys.asASaveBegins(), {c: a});
  });

  test('one moved back is under its own', () {
    keys
      ..moved(a, b)
      ..moved(b, a);

    expect(keys.of(a), a);
    expect(keys.asASaveBegins(), isEmpty);
  });

  test('two that change places are each under the other\'s', () {
    keys
      ..moved(a, c)
      ..moved(b, a)
      ..moved(c, b);

    expect(keys.asASaveBegins(), {a: b, b: a});
  });

  test('🚨a save that landed has each under the key it had as it began: '
      'only a move made while it ran is one away from the file', () {
    keys.moved(a, b);
    expect(keys.asASaveBegins(), {b: a});
    keys.moved(b, c);
    expect(keys.of(c), a, reason: 'the file is the one from before yet');

    keys.written();

    expect(keys.of(c), b);
    expect(keys.of(b), b);
  });

  test('🚨one moved back while the save ran is under the key the save '
      'wrote', () {
    keys
      ..moved(a, b)
      ..asASaveBegins()
      ..moved(b, a);
    expect(keys.of(a), a);

    keys.written();

    expect(keys.of(a), b);
  });

  test('🚨a save that failed changed nothing: the next is told of the moves '
      'before it and since', () {
    keys
      ..moved(a, b)
      ..asASaveBegins()
      ..moved(b, c);

    expect(keys.asASaveBegins(), {c: a});

    keys.moved(c, a);
    expect(keys.asASaveBegins(), isEmpty);
  });

  test('another file\'s cels are under their own', () {
    keys
      ..moved(a, b)
      ..asASaveBegins()
      ..moved(b, c)
      ..clear();

    expect(keys.of(c), c);
    expect(keys.of(b), b);
  });

  test('a store given another file\'s cels asks each by its own key', () {
    final store = BrushFrameStore()
      ..storeBakedSurface(a, aCelOfManyColours(canvas, 1))
      ..rekeyFrames([(a, b)]);
    expect(store.keyAsSavedOf(b), a, reason: '⛔premise: it was moved');

    store.restoreFromFile(const {});

    expect(store.keyAsSavedOf(b), b);
  });

  test('🚨a cel one was moved over is under its own again once the move is '
      'taken back, a save between them or not', () {
    for (final saved in [false, true]) {
      final store = BrushFrameStore()
        ..storeBakedSurface(a, aCelOfManyColours(canvas, 1))
        ..storeBakedSurface(b, aCelOfManyColours(canvas, 2));
      final laid = store.rekeyFrames([(a, b)]);
      expect(store.keyAsSavedOf(b), a, reason: '⛔premise: it was moved');
      if (saved) {
        store.bakedSnapshotForSave();
      }

      laid.takeBack();

      expect(store.keyAsSavedOf(a), a, reason: 'saved between: $saved');
      expect(store.keyAsSavedOf(b), b, reason: 'saved between: $saved');
    }
  });
}
