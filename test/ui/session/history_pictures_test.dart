import 'dart:ui' as ui;

import 'package:anicel/src/controllers/default_project_helpers.dart';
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
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/cels_ahead.dart';
import 'package:anicel/src/services/command.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/undo_surface_snapshot.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/bitmap_tile_image_cache.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/canvas/shown_cels.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/history_pictures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🚨★★★A STEP LANDS AT THE PRESS, AND ITS PICTURES ARE MADE AHEAD
/// (undo-held-tile-pictures, stage 1 — and the one door, 2026-09-17: a
/// tile pictures itself inside the paint that shows it, so no step ever
/// waits and no frame on the way is blank). The whole-canvas measurement
/// is `undo_into_the_room_is_whole_test`; these pin the warm-ahead, each
/// against the mutation that turns it red.
void main() {
  late BitmapTileImageCache cache;
  late ShownCels shown;
  late HistoryManager history;
  late HistoryPictures pictures;
  late BitmapSurface next;
  var applied = 0;

  void apply() => applied += 1;

  /// A canvas showing [_key] whole, and a step that would put [next] back
  /// on it, whose pictures nobody has made yet.
  void aStepNotReady() {
    cache = BitmapTileImageCache();
    shown = ShownCels(cache: cache)
      ..show(Object(), _key.cel, pictured: ShownCels.asItIs);
    final now = _surfaceOf([1, 2]);
    next = _surfaceOf([3, 4]);
    _givePictures(cache, now);
    history = HistoryManager()..execute(_PutsBack(now: now, next: next));
    pictures = HistoryPictures(history: history, shown: shown);
    applied = 0;
    // The values, not the variables: a test that sets up twice must not
    // tear the second one down twice.
    final madeHistory = history;
    final madePictures = pictures;
    addTearDown(() {
      madePictures.dispose();
      madeHistory.dispose();
    });
  }

  bool pictured(BitmapSurface surface) =>
      surface.tiles.values.every((tile) => cache.heldFor(tile) != null);

  Future<void> letTheWarmRun(WidgetTester tester) async {
    for (var i = 0; i < 4; i += 1) {
      await tester.pump();
    }
  }

  testWidgets('a step whose pictures are not made yet lands at the press — '
      'the paint that shows it makes them', (tester) async {
    aStepNotReady();

    pictures.step(undo: true, apply: apply);

    // ⛔Mutation: wait for the pictures → the press holds for nothing, and
    // every headless test's undo with it.
    expect(applied, 1);
  });

  testWidgets('after a step lands, the NEXT one is warmed while the user '
      'looks at this one', (tester) async {
    cache = BitmapTileImageCache();
    shown = ShownCels(cache: cache)
      ..show(Object(), _key.cel, pictured: ShownCels.asItIs);
    final now = _surfaceOf([1, 2]);
    final first = _surfaceOf([3, 4]);
    final second = _surfaceOf([5, 6]);
    _givePictures(cache, now);
    _givePictures(cache, first);
    history = HistoryManager()
      ..execute(_PutsBack(now: first, next: second))
      ..execute(_PutsBack(now: now, next: first));
    pictures = HistoryPictures(history: history, shown: shown);
    addTearDown(() {
      pictures.dispose();
      history.dispose();
    });

    pictures.step(undo: true, apply: history.undo);
    expect(history.undoCount, 1);
    expect(pictured(second), isFalse, reason: 'premise: not made yet');
    await letTheWarmRun(tester);

    // ⛔Mutation: no warm after a landing → the next step's pictures are
    // made in the paint that shows it, all at once, instead of ahead.
    expect(pictured(second), isTrue);
    pictures.step(undo: true, apply: history.undo);
    expect(history.undoCount, 0);
  });

  testWidgets('the warm makes pictures only for cels a canvas paints', (
    tester,
  ) async {
    cache = BitmapTileImageCache();
    shown = ShownCels(cache: cache); // Nothing shown.
    final now = _surfaceOf([1, 2]);
    next = _surfaceOf([3, 4]);
    history = HistoryManager()
      ..execute(_PutsBack(now: now, next: next))
      ..execute(_PutsBack(now: now, next: next));
    pictures = HistoryPictures(history: history, shown: shown);
    addTearDown(() {
      pictures.dispose();
      history.dispose();
    });

    pictures.step(undo: true, apply: history.undo);
    await letTheWarmRun(tester);

    // ⛔Mutation: warm every cel → pictures nobody draws are made and held.
    expect(pictured(next), isFalse);
  });

  testWidgets('🚨the warm makes none for a canvas that draws no picture — '
      'its steps are read ahead all the same', (tester) async {
    cache = BitmapTileImageCache();
    shown = ShownCels(cache: cache)
      // The drawing canvas: the engine lays its frame from the tiles.
      ..show(Object(), _key.cel, pictured: null);
    final now = _surfaceOf([1, 2]);
    final first = _surfaceOf([3, 4]);
    final second = _surfaceOf([5, 6]);
    final deep = _PutsBack(now: first, next: second);
    history = HistoryManager()
      ..execute(deep)
      ..execute(_PutsBack(now: now, next: first));
    pictures = HistoryPictures(history: history, shown: shown);
    addTearDown(() {
      pictures.dispose();
      history.dispose();
    });

    pictures.step(undo: true, apply: history.undo);
    await letTheWarmRun(tester);

    // ⛔Mutation: warmed as a canvas that draws the cel's own tiles →
    // pictures nobody draws are made and held (the case above this one's
    // twin, where `asItIs` makes them).
    expect(pictured(second), isFalse);
    // ⛔Mutation: a canvas that draws none counted as showing nothing → its
    // next step is read at the press.
    expect(deep.readAheads, greaterThan(0));
  });

  testWidgets('the sheet ink view says which cel it paints, while it paints '
      'it', (tester) async {
    final store = BrushFrameEditSessionStore(
      canvasSize: const CanvasSize(width: 64, height: 64),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: InteractiveBrushEditCanvasView(
          celNow: () => store.getOrCreate(_key).canvasState.currentSurface,
          layerId: _key.layerId,
          pictureId: _key.pictureId,
          inputSettings: () => BrushToolState.defaults.toInputSettings(),
          onSourceStrokeCommitted: (_) {},
        ),
      ),
    );

    // ⛔Mutation: no registration → the warm never makes this cel's next
    // step ahead of the press.
    expect(ShownCels.instance.isShown(_key), isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(ShownCels.instance.isShown(_key), isFalse);
  });

  testWidgets('the session undoes THROUGH the pictures, and the step lands '
      'at the press', (tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final canvas = Object();
    ShownCels.instance.show(canvas, _key.cel, pictured: ShownCels.asItIs);
    addTearDown(() => ShownCels.instance.hide(canvas));
    final now = _surfaceOf([7, 8]);
    _givePictures(BitmapTileImageCache.instance, now);
    session.historyManager.execute(
      _PutsBack(now: now, next: _surfaceOf([9, 10])),
    );
    final before = session.historyManager.undoCount;

    session.undo();

    expect(session.historyManager.undoCount, before - 1);
  });

  testWidgets('🗣️F-569: a session nobody undoes in lets go of the pictures '
      'only its deep entries hold, from its first change', (tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final canvas = Object();
    ShownCels.instance.show(canvas, _key.cel, pictured: ShownCels.asItIs);
    addTearDown(() => ShownCels.instance.hide(canvas));
    final held = [
      for (final fill in [11, 12, 13]) _surfaceOf([fill]),
    ];
    for (final surface in held) {
      _givePictures(BitmapTileImageCache.instance, surface);
      session.historyManager.execute(_Holds(surface));
    }
    await tester.pump();

    bool pictured(BitmapSurface surface) => surface.tiles.values.every(
      (tile) => BitmapTileImageCache.instance.heldFor(tile) != null,
    );
    // ⛔Mutation: the pictures built at the first step → all three kept.
    expect(pictured(held[0]), isFalse, reason: 'deep');
    expect(pictured(held[1]), isFalse, reason: 'deep');
    expect(pictured(held[2]), isTrue, reason: 'the next undo');
  });

  testWidgets('a deep entry\'s pictures stay where a cel still holds its '
      'tiles', (tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final canvas = Object();
    ShownCels.instance.show(canvas, _key.cel, pictured: ShownCels.asItIs);
    addTearDown(() => ShownCels.instance.hide(canvas));
    final held = [
      for (final fill in [21, 22, 23]) _surfaceOf([fill]),
    ];
    for (final surface in held) {
      _givePictures(BitmapTileImageCache.instance, surface);
      session.historyManager.execute(_Holds(surface));
    }
    session.renderCaches.brushFrameStore.storeBakedSurface(_key, held[0]);
    await tester.pump();

    bool pictured(BitmapSurface surface) => surface.tiles.values.every(
      (tile) => BitmapTileImageCache.instance.heldFor(tile) != null,
    );
    expect(pictured(held[1]), isFalse, reason: '⛔premise: deep, let go');
    expect(pictured(held[0]), isTrue, reason: 'the cel holds it');
  });

  // 🗣️uniform-tiles-take-a-pool-slot-each (관제 2026-11-16): a tile of one
  // colour shares its colour's picture, which a cel may be showing through
  // another tile of it.
  testWidgets("🚨a deep entry's tile of one colour keeps its colour's "
      'picture — a tile of its own beside it lets its own go', (tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    final canvas = Object();
    ShownCels.instance.show(canvas, _key.cel, pictured: ShownCels.asItIs);
    addTearDown(() => ShownCels.instance.hide(canvas));
    final colour = BitmapTile.ofOneColour(size: _tile, word: 0xFF0A0B0C);
    final own = _surfaceOf([31]).tiles.values.single;
    final deep = BitmapSurface(
      canvasSize: const CanvasSize(width: 2 * _tile, height: _tile),
      tileSize: _tile,
      tiles: {TileCoord(x: 0, y: 0): colour, TileCoord(x: 1, y: 0): own},
    );
    for (final surface in [deep, _surfaceOf([32]), _surfaceOf([33])]) {
      _givePictures(BitmapTileImageCache.instance, surface);
      session.historyManager.execute(_Holds(surface));
    }
    await tester.pump();

    final cache = BitmapTileImageCache.instance;
    expect(cache.heldFor(own), isNull, reason: '⛔premise: deep, let go');
    expect(cache.heldFor(colour), isNotNull, reason: "its colour's");
  });
}

const _key = BrushFrameKey(
  projectId: ProjectId('p'),
  trackId: TrackId('t'),
  cutId: CutId('c'),
  layerId: LayerId('l'),
  pictureId: PictureId.first(FrameId('f')),
);

const _tile = 8;

/// A tile a fill, each of bytes of its own — its first byte one past the
/// fill: no tile of one colour, whose picture is its colour's
/// (`BitmapTile.pixelsKey`).
BitmapSurface _surfaceOf(List<int> fills) => BitmapSurface(
  canvasSize: CanvasSize(width: _tile * fills.length, height: _tile),
  tileSize: _tile,
  tiles: {
    for (var i = 0; i < fills.length; i += 1)
      TileCoord(x: i, y: 0): BitmapTile(
        size: _tile,
        pixels: BitmapTile.blank(size: _tile).pixels
          ..fillRange(0, BitmapTile.bytesFor(_tile), fills[i])
          ..[0] = fills[i] + 1,
      ),
  },
);

void _givePictures(BitmapTileImageCache cache, BitmapSurface surface) {
  for (final entry in surface.tiles.entries) {
    cache.adoptDecoded(entry.value, _solid());
  }
}

ui.Image _solid() {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    const Rect.fromLTWH(0, 0, 8, 8),
    Paint()..color = const Color(0xFF3366CC),
  );
  final picture = recorder.endRecording();
  final image = picture.toImageSync(_tile, _tile);
  picture.dispose();
  return image;
}

/// A step that would put [next] back on [_key] over [now], read ahead the
/// way the real ones are. It changes nothing itself: what the tests count
/// is the gate calling `apply`.
class _PutsBack implements Command, PictureRestoringCommand {
  _PutsBack({required this.now, required this.next});

  final BitmapSurface now;
  final BitmapSurface next;

  late final UndoSurfaceSnapshot _snapshot = UndoSurfaceSnapshot(
    key: _key,
    snapshot: next,
    sharedWith: null,
  );

  @override
  String get description => 'puts back';

  @override
  void execute() {}

  @override
  void undo() {}

  /// How many times it was read ahead.
  int readAheads = 0;

  @override
  void readAhead(SnapshotsPutBack cels, {required bool undo}) {
    readAheads += 1;
    cels.readSnapshot(_key, _snapshot, () => now);
  }

  @override
  void dropReadAhead() => _snapshot.dropReadAhead();

  @override
  void visitHeldTiles(HeldTileVisitor visit, {required bool undone}) {}
}

/// A step that holds [surface]'s tiles on its undo side, as a stroke holds
/// the tiles it replaced.
class _Holds implements Command, PictureRestoringCommand {
  _Holds(this.surface);

  final BitmapSurface surface;

  @override
  String get description => 'holds';

  @override
  void execute() {}

  @override
  void undo() {}

  @override
  void readAhead(SnapshotsPutBack cels, {required bool undo}) {}

  @override
  void dropReadAhead() {}

  @override
  void visitHeldTiles(HeldTileVisitor visit, {required bool undone}) {
    if (!undone) {
      surface.tiles.forEach(visit);
    }
  }
}
