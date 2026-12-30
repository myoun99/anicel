import 'dart:io';

import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/ui/dialogs/unread_cel_window.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/cels_kept_in_a_file.dart';

/// 그대로 쓰기 of the cels of a frame that read and are not what was saved
/// ([CelsNotAsSaved.takeAsTheyRead]): each made the cel's own, an edit to
/// save — and where one of them would not read this moment, the rest are,
/// that one is told still, and the window hears that it did not take.
void main() {
  const canvas = CanvasSize(width: 64, height: 64);
  BrushFrameKey key(String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(frame)),
  );
  final one = key('one');
  final two = key('two');

  late BrushFrameStore store;
  late HistoryManager history;
  late int toldOfAnEdit;
  late CelsNotAsSaved cels;

  setUp(() {
    store = BrushFrameStore();
    history = HistoryManager();
    toldOfAnEdit = 0;
    history.addListener(() => toldOfAnEdit += 1);
    cels = CelsNotAsSaved(
      BrushFrameEditingCoordinator(
        initialFrameKey: one,
        frameStore: store,
        sessionStore: BrushFrameEditSessionStore(canvasSize: canvas),
        historyPolicy: const BrushHistoryPolicy(),
      ),
      [one, two],
      history: history,
    );
  });

  /// Both kept in a file, told not to be as saved; answers their files.
  Map<BrushFrameKey, String> kept() {
    final refs = keepInAFile(store, {
      one: aCelOfManyColours(canvas, 1),
      two: aCelOfManyColours(canvas, 2),
    });
    store
      ..tellNotAsSaved(one)
      ..tellNotAsSaved(two);
    expect(store.dirtyCelKeysSinceSave, isEmpty, reason: '⛔premise');
    return {
      for (final MapEntry(key: cel, value: ref) in refs.entries)
        cel: ref.filePath,
    };
  }

  test('each is the cel\'s own, and the project hears once that it has an '
      'edit to save', () {
    kept();
    expect(cels.takeAsTheyRead(), isTrue);

    expect(store.dirtyCelKeysSinceSave, {one, two});
    expect(store.anyCelIsNotAsSaved, isFalse);
    expect(toldOfAnEdit, 1);
    expect(history.canUndo, isFalse, reason: 'no step is made of it');
  });

  test('🚨one that would not read this moment is told still, and the window '
      'hears it — the other is taken', () {
    File(kept()[two]!).deleteSync();
    // ⛔Mutation: one that took answered for them all → the window goes, and
    // the other is thought kept.
    expect(cels.takeAsTheyRead(), isFalse);

    expect(store.dirtyCelKeysSinceSave, {one});
    expect(store.isNotAsSaved(one), isFalse);
    expect(store.isNotAsSaved(two), isTrue);
    expect(toldOfAnEdit, 1);
  });

  test('none of them read, nothing changed and nothing is told', () {
    kept().values.map(File.new).forEach((file) => file.deleteSync());
    expect(cels.takeAsTheyRead(), isFalse);
    expect(store.dirtyCelKeysSinceSave, isEmpty);
    expect(toldOfAnEdit, 0);
  });
}
