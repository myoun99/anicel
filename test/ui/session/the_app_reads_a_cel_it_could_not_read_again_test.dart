import 'dart:io';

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
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/cel_content_notes.dart';
import 'package:anicel/src/ui/dialogs/unread_cel_window.dart'
    show UnreadPictures;
import 'package:anicel/src/ui/session/unread_cels_read_again.dart';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/cels_parked_cold.dart';

/// 🗣️an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read-Q6
/// a (유저 2026-12-18): a cel a screen could not read is read again by the
/// app every two seconds while any is noted — one that reads has its note
/// taken back, and nothing is set while none is noted.
void main() {
  BrushFrameKey cel(String id) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('l'),
    pictureId: PictureId.first(FrameId(id)),
  );

  late BrushFrameStore store;
  late UnreadableCels noted;
  late _Pictures pictures;
  setUp(() {
    store = BrushFrameStore();
    noted = UnreadableCels(store);
    pictures = _Pictures(store);
  });
  tearDown(() {
    noted.dispose();
    store.dispose();
  });

  testWidgets('nothing is set while no cel is noted', (tester) async {
    final again = UnreadCelsReadAgain(
      noted: noted,
      stores: [store],
      unread: pictures,
    );
    await tester.pump(const Duration(seconds: 10));

    expect(again.isSet, isFalse);
    expect(pictures.asked, isEmpty);
    again.dispose();
  });

  testWidgets('a noted cel is read again two seconds on, and its note '
      'taken back once it reads', (tester) async {
    final again = UnreadCelsReadAgain(
      noted: noted,
      stores: [store],
      unread: pictures,
    );
    noted.note(cel('a'));
    await tester.pump(const Duration(milliseconds: 1999));
    expect(pictures.asked, isEmpty, reason: 'not before two seconds');

    pictures.reads.add(cel('a'));
    await tester.pump(const Duration(milliseconds: 1));

    expect(pictures.asked, [cel('a')]);
    expect(noted.has(cel('a')), isFalse);
    expect(again.isSet, isFalse, reason: 'none noted: nothing set again');
    again.dispose();
  });

  testWidgets('one that still would not read is read again every two '
      'seconds, its note standing', (tester) async {
    final again = UnreadCelsReadAgain(
      noted: noted,
      stores: [store],
      unread: pictures,
    );
    noted.note(cel('a'));
    for (var pass = 0; pass < 3; pass += 1) {
      await tester.pump(const Duration(seconds: 2));
    }

    expect(pictures.asked, [cel('a'), cel('a'), cel('a')]);
    expect(noted.has(cel('a')), isTrue);

    pictures.reads.add(cel('a'));
    await tester.pump(const Duration(seconds: 2));
    expect(noted.has(cel('a')), isFalse);
    await tester.pump(const Duration(seconds: 10));
    expect(pictures.asked, hasLength(4), reason: 'and then no more');
    again.dispose();
  });

  testWidgets('each noted cel is read in a pass, the one that reads let go '
      'of alone', (tester) async {
    final again = UnreadCelsReadAgain(
      noted: noted,
      stores: [store],
      unread: pictures,
    );
    noted
      ..note(cel('a'))
      ..note(cel('b'));
    pictures.reads.add(cel('b'));
    await tester.pump(const Duration(seconds: 2));

    expect(pictures.asked, unorderedEquals([cel('a'), cel('b')]));
    expect((noted.has(cel('a')), noted.has(cel('b'))), (true, false));
    again.dispose();
  });

  /// [key] parked in the store's room with its file away a moment, read
  /// once so the store knows (⛔premise). Answers how to bring it back.
  void Function() refused(BrushFrameKey key) {
    parkCold(store, {key: _inked()});
    final park = File(store.bakedSnapshotForSave().cold[key]!.filePath);
    final away = park.renameSync('${park.path}.away');
    void back() {
      if (away.existsSync()) {
        away.renameSync(park.path);
      }
    }

    addTearDown(back);
    expect(store.bakedSurfaceOrNull(key), isNull);
    expect(store.isRefusedThisMoment(key), isTrue, reason: '⛔premise');
    return back;
  }

  group('a cel the store could not read this moment is said so till', () {
    test('a read of it reads', () {
      final key = cel('a');
      refused(key)();
      expect(store.bakedSurfaceOrNull(key), isNotNull);
      expect(store.isRefusedThisMoment(key), isFalse);
      expect(store.celsRefusedThisMoment, isEmpty);
    });

    test('its kept bytes go — drawn anew', () {
      final key = cel('a');
      refused(key);
      store.storeBakedSurface(key, _inked());
      expect(store.isRefusedThisMoment(key), isFalse);
    });

    test('the whole store is replaced', () {
      final key = cel('a');
      refused(key);
      final moved = store.refusedThisMomentMoved.value;
      parkCold(store, const {});
      expect(store.isRefusedThisMoment(key), isFalse);
      expect(store.refusedThisMomentMoved.value, greaterThan(moved));
    });
  });

  testWidgets('🚨a cel whose kept bytes would not read is read again too, '
      'till it reads', (tester) async {
    final key = cel('a');
    final back = refused(key);
    final again = UnreadCelsReadAgain(
      noted: noted,
      stores: [store],
      unread: pictures..byTheStore = true,
    );

    await tester.runAsync(() async {
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(() => Future<void>.delayed(
      const Duration(milliseconds: 300),
    ));
    expect(pictures.asked, [key]);
    expect(store.isRefusedThisMoment(key), isTrue, reason: 'still away');

    back();
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(() => Future<void>.delayed(
      const Duration(milliseconds: 300),
    ));

    expect(pictures.asked, [key, key]);
    expect(store.isRefusedThisMoment(key), isFalse);
    expect(again.isSet, isFalse, reason: 'it read: nothing set again');
    again.dispose();
  });

  testWidgets('🚨a cel the store comes to refuse once it is up is heard — '
      'a pass set with no note', (tester) async {
    final again = UnreadCelsReadAgain(
      noted: noted,
      stores: [store],
      unread: pictures..byTheStore = true,
    );
    expect(again.isSet, isFalse, reason: '⛔premise: none to read');

    refused(cel('a'));
    // ⛔Mutation: the store's mark unheard → nothing set till a screen
    // notes one, and a cel only the store could not read stays blank.
    expect(again.isSet, isTrue);
    again.dispose();
  });

  testWidgets('🚨every store it was given is heard, and none once it is let '
      'go of', (tester) async {
    final first = BrushFrameStore();
    final last = BrushFrameStore();
    addTearDown(first.dispose);
    addTearDown(last.dispose);
    final again = UnreadCelsReadAgain(
      noted: noted,
      stores: [first, store, last],
      unread: pictures..byTheStore = true,
    );
    expect(again.isSet, isFalse, reason: '⛔premise: none to read');
    refused(cel('a'));
    expect(again.isSet, isTrue, reason: 'of the one between');

    again.dispose();
    // ⚠️Not of [store]: its own notes ([noted]) hear it besides.
    for (final each in [first, last]) {
      expect(
        // ignore: invalid_use_of_protected_member
        (each.refusedThisMomentMoved as ValueNotifier<int>).hasListeners,
        isFalse,
      );
    }
  });

  testWidgets('one another reader read meanwhile is told of all the same, '
      'once', (tester) async {
    final key = cel('a');
    final back = refused(key);
    final again = UnreadCelsReadAgain(
      noted: noted,
      stores: [store],
      unread: pictures..byTheStore = true,
    );
    back();
    expect(store.bakedSurfaceOrNull(key), isNotNull);
    expect(
      store.celsRefusedThisMoment,
      isEmpty,
      reason: '⛔premise: unread no more',
    );

    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(() => Future<void>.delayed(
      const Duration(milliseconds: 300),
    ));

    // ⛔Mutation: those unread now alone → what was drawn without it, a
    // cut's thumbnail, is never told that it reads.
    expect(pictures.asked, [key]);
    await tester.pump(const Duration(seconds: 10));
    expect(pictures.asked, [key]);
    expect(again.isSet, isFalse);
    again.dispose();
  });

  testWidgets('let go of, it reads nothing more', (tester) async {
    final again = UnreadCelsReadAgain(
      noted: noted,
      stores: [store],
      unread: pictures,
    );
    noted.note(cel('a'));
    again.dispose();
    await tester.pump(const Duration(seconds: 10));

    expect(pictures.asked, isEmpty);
  });
}

/// The session's answer to a read again, as a test says it: [reads] read.
BitmapSurface _inked() => BitmapSurface(
  canvasSize: const CanvasSize(width: 256, height: 256),
  tileSize: 128,
  tiles: {
    TileCoord(x: 0, y: 0): BitmapTile(
      size: 128,
      pixels: BitmapTile.blank(size: 128).pixels
        ..fillRange(0, BitmapTile.bytesFor(128), 0x7F),
    ),
  },
);

final class _Pictures implements UnreadPictures {
  _Pictures(this._store);

  final BrushFrameStore _store;

  /// Whether a read again is the store's own, as the session's is where
  /// no canvas is up.
  bool byTheStore = false;

  final Set<BrushFrameKey> reads = {};
  final List<BrushFrameKey> asked = [];

  @override
  Map<BrushFrameKey, String> namesOf(Iterable<BrushFrameKey> cels) => {
    for (final cel in cels) cel: '${cel.pictureId.cel}',
  };

  @override
  Future<bool> readAgain(BrushFrameKey cel) async {
    asked.add(cel);
    return byTheStore ? _store.readAgain(cel) : reads.contains(cel);
  }
}
