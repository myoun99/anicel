import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte/conte_ink_keys.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/exposure_memo.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/settle_async.dart';

/// 🚨Card an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-read
/// (12-16, 검증/메인PC's reading — 관제: 「③에서 잘라내기를 맨 앞에」): a copy
/// read a cel whose picture would not read as none, and its clip carried
/// the cel empty; a 잘라내기 then lifted the original — the picture nowhere
/// but in the undo. A take of such a cel takes nothing now, from any
/// board: the project as it was, every picture where it was — and so of a
/// block whose handwriting on the conte would not read, which a copy
/// takes by value as it takes a cel's picture (`conteHandwritingShownBy`).
const _v = TrackId('v');
const _a = LayerId('unread-a');
const _b = LayerId('unread-b');
const _canvas = CanvasSize(
  width: defaultCelTileSize,
  height: defaultCelTileSize,
);

/// [id] holding [cels] one after another, two frames each — each block
/// writing on the conte under `ink-<cel>`.
Layer _row(LayerId id, List<String> cels) => Layer(
  id: id,
  name: id.value,
  frames: [
    for (final cel in cels)
      Frame(id: FrameId(cel), duration: 2, name: cel),
  ],
  timeline: {
    for (final (index, cel) in cels.indexed)
      index * 2: TimelineExposure.drawing(
        FrameId(cel),
        length: 2,
        memo: ExposureMemo(inkId: 'ink-$cel'),
      ),
  },
);

/// Cut 1 — row A drawing a1 then a2, row B b1 — and cut 2 after it, bare.
EditorSessionManager _session() {
  Cut cut(String id, List<Layer> layers) => Cut(
    id: CutId(id),
    name: id,
    duration: 4,
    canvasSize: _canvas,
    layers: layers,
  );
  final session = EditorSessionManager(
    initialProject: Project(
      id: const ProjectId('unread-take'),
      name: 'Unread take',
      createdAt: DateTime.utc(2026, 12, 16),
      tracks: [
        Track(
          id: _v,
          name: 'V',
          cuts: [
            cut('unread-cut-1', [
              _row(_a, ['a1', 'a2']),
              _row(_b, ['b1']),
            ]),
            cut('unread-cut-2', [_row(const LayerId('unread-c'), const [])]),
          ],
        ),
      ],
    ),
  );
  addTearDown(session.dispose);
  return session;
}

/// A picture of one tile, its bytes salted by [seed].
BitmapSurface _ink(int seed) {
  final pixels = Uint8List(defaultCelTileSize * defaultCelTileSize * 4);
  for (var i = 0; i < pixels.length; i += 1) {
    pixels[i] = (i * 31 + seed) & 0xFF;
  }
  return BitmapSurface(
    canvasSize: _canvas,
    tileSize: defaultCelTileSize,
    tiles: {
      TileCoord(x: 0, y: 0): BitmapTile(
        size: defaultCelTileSize,
        pixels: pixels,
      ),
    },
  );
}

/// What would not read a moment — a volume that blinked: in the store it
/// is kept in, under its key, and how to bring it back.
typedef _Away = ({
  BrushFrameStore store,
  BrushFrameKey key,
  void Function() back,
});

/// [key] parked cold in [store] among [parked], and its park away a moment.
_Away _parkedAway(
  BrushFrameStore store,
  BrushFrameKey key,
  Map<BrushFrameKey, BitmapSurface> parked,
) {
  parkCold(store, parked);
  final path = store.bakedSnapshotForSave().cold[key]!.filePath;
  final away = File(path).renameSync('$path.away');
  return (store: store, key: key, back: () => away.renameSync(path));
}

/// Every drawing of cut 1 parked cold, and a1's park away a moment.
_Away _a1Away(EditorSessionManager s) {
  final cut = s.repository.requireProject().tracks.single.cuts.first;
  final store = s.renderCaches.brushFrameStore;
  final keys = [
    for (final (row, cel) in [(_a, 'a1'), (_a, 'a2'), (_b, 'b1')])
      s.brushFrameKeyForCut(cut, row, PictureId.first(FrameId(cel))),
  ];
  return _parkedAway(store, keys.first, {
    for (final (index, key) in keys.indexed) key: _ink(index + 1),
  });
}

/// The handwriting a1's block writes on cut 1's conte parked cold, and its
/// park away a moment — every cel's picture as it is.
_Away _a1sHandwritingAway(EditorSessionManager s) {
  final cut = s.repository.requireProject().tracks.single.cuts.first;
  final key = conteInkRowKey(cut.id, 'ink-a1');
  return _parkedAway(s.renderCaches.conteInkRowStore, key, {key: _ink(1)});
}

void main() {
  for (final (holding, away) in [
    ('a cel that would not read', _a1Away),
    ('a block whose handwriting would not read', _a1sHandwritingAway),
  ]) {
    for (final lifted in [false, true]) {
      final verb = lifted ? '잘라내기' : 'copy';

      /// The take off [board] refused by the miss, and — what missed back —
      /// the project as it was and what missed whole.
      void takesNothing(
        EditorSessionManager s,
        ToolbarPanelContext board,
      ) {
        final (:store, :key, :back) = away(s);
        final before = s.repository.requireProject();
        expect(
          () => lifted ? board.cutRun() : board.copyFrame(),
          throwsA(isA<CelUnreadableNow>()),
        );
        back();
        expect(
          identical(s.repository.requireProject(), before),
          isTrue,
          reason: 'nothing lifted, nothing written',
        );
        expect(
          store.bakedSurfaceOrNull(key)!.tiles[TileCoord(x: 0, y: 0)]!.pixels,
          _ink(1).tiles[TileCoord(x: 0, y: 0)]!.pixels,
          reason: 'what missed, every byte',
        );
      }

      test('🚨the frame board: a $verb of a band holding $holding takes '
          'nothing', () {
        final s = _session();
        s.standOnRow(const LayerRowAddress(_a), frameIndex: 0);
        s.updateFrameRangeSelectionDrag(
          layerId: _a,
          anchorIndex: 0,
          headIndex: 3,
          spanRows: const [LayerRowAddress(_a)],
        );
        takesNothing(s, TimelineToolbarPanelContext(s));
      });

      test('🚨the row board: a $verb of a row holding $holding takes '
          'nothing', () {
        final s = _session();
        s.rowSelectionVerbs.beginRowSelection(const LayerRowAddress(_a));
        takesNothing(s, TimelineToolbarPanelContext(s));
        expect(s.layerClipboard.hasLayerClipboard, isFalse);
      });

      test('🚨the cut board: a $verb of a cut holding $holding takes '
          'nothing', () {
        final s = _session();
        s.selectGlobalFrame(1);
        s.selectTrackRow(_v);
        takesNothing(s, StoryboardToolbarPanelContext(s));
        expect(s.cutClipboard.holdsCuts, isFalse);
      });
    }
  }


  // 🗣️-Q3 a (유저 2026-12-17: 「다시 읽기 = 마저 한다 · 버튼 둘(취소 · 다시
  // 읽기)」): pressed where the wait window stands, the take that stopped
  // asks of the picture — and read again, it is carried to its end. Every
  // board, a band of one block (a step taken under way) and of more.
  group('pressed where the wait window stands', () {
    /// [s]'s board [panel] made over a widget it presses through.
    Future<ToolbarPanelContext> boardOf(
      WidgetTester tester,
      EditorSessionManager s,
      ToolbarPanelContext Function(EditorSessionManager, BuildContext) panel,
    ) async {
      late BuildContext waitIn;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              waitIn = context;
              return const SizedBox();
            },
          ),
        ),
      );
      return panel(s, waitIn);
    }

    ToolbarPanelContext timeline(EditorSessionManager s, BuildContext c) =>
        TimelineToolbarPanelContext(s, waitIn: c);
    ToolbarPanelContext storyboard(EditorSessionManager s, BuildContext c) =>
        StoryboardToolbarPanelContext(s, waitIn: c);

    /// Row A's band from its first frame to [head].
    void Function(EditorSessionManager) bandTo(int head) => (s) {
      s.standOnRow(const LayerRowAddress(_a), frameIndex: 0);
      s.updateFrameRangeSelectionDrag(
        layerId: _a,
        anchorIndex: 0,
        headIndex: head,
        spanRows: const [LayerRowAddress(_a)],
      );
    };

    Finder way(String key) => find.byKey(ValueKey<String>('unread-cel-$key'));

    for (final (board, pick, panel, holds) in [
      (
        'the frame board, a band of one block',
        bandTo(1),
        timeline,
        (EditorSessionManager s) => s.clipboard.bankedRowLayerIds.isNotEmpty,
      ),
      (
        'the frame board, a band of two',
        bandTo(3),
        timeline,
        (EditorSessionManager s) => s.clipboard.bankedRowLayerIds.isNotEmpty,
      ),
      (
        'the row board',
        (EditorSessionManager s) => s.rowSelectionVerbs.beginRowSelection(
          const LayerRowAddress(_a),
        ),
        timeline,
        (EditorSessionManager s) => s.layerClipboard.hasLayerClipboard,
      ),
      (
        'the cut board',
        (EditorSessionManager s) => s
          ..selectGlobalFrame(1)
          ..selectTrackRow(_v),
        storyboard,
        (EditorSessionManager s) => s.cutClipboard.holdsCuts,
      ),
    ]) {
      for (final (holding, away, named) in [
        (
          'a cel that would not read',
          _a1Away,
          () => 'unread-cut-1 · ${_a.value} · a1 · 1',
        ),
        (
          'a block whose handwriting would not read',
          _a1sHandwritingAway,
          () => '${AppText.strings.panelConte} · unread-cut-1 · a1 · 1',
        ),
      ]) {
        for (final lifted in [false, true]) {
          final verb = lifted ? '잘라내기' : 'copy';

          /// A [verb] off [board] of what holds [holding], pressed: the
          /// window up over the press, and nothing taken while it asks.
          Future<({_Away away, Project before})> asked(
            WidgetTester tester,
            EditorSessionManager s,
          ) async {
            final press = await boardOf(tester, s, panel);
            pick(s);
            // The frames a pick stands on warmed while every picture reads:
            // what reaches past the miss here is the press, and only it.
            await tester.runAsync(
              () => s.playbackRig.prerenderScheduler.untilQuiet(),
            );
            final gone = away(s);
            final before = s.repository.requireProject();
            await tester.runAsync(
              () async => (lifted ? press.cutPress : press.copyPress)!(),
            );
            expect(
              await settleAsync(
                tester,
                () => way('read-again').evaluate().isNotEmpty,
              ),
              isTrue,
              reason: 'the window asks of it',
            );
            expect(way('cancel'), findsOneWidget, reason: 'its two ways');
            expect(
              find.textContaining(named()),
              findsOneWidget,
              reason: 'the picture named as every such window names it',
            );
            expect(
              identical(s.repository.requireProject(), before),
              isTrue,
              reason: 'nothing lifted while it asks',
            );
            expect(holds(s), isFalse, reason: 'nothing taken');
            return (away: gone, before: before);
          }

          testWidgets('🚨$board: a $verb holding $holding asks — and read '
              'again once it is back, the $verb is carried to its end', (
            tester,
          ) async {
            final s = _session();
            final (:away, :before) = await asked(tester, s);

            away.back();
            await tester.tap(way('read-again'));
            expect(
              await settleAsync(tester, () => holds(s)),
              isTrue,
              reason: 'the $verb carried on to its end',
            );
            expect(
              away.store.readsAgainOf(away.key),
              1,
              reason: 'read again where it is kept',
            );
            expect(
              await settleAsync(
                tester,
                () => way('read-again').evaluate().isEmpty,
              ),
              isTrue,
              reason: 'the window gone',
            );
            expect(
              identical(s.repository.requireProject(), before),
              !lifted,
              reason: lifted ? 'what it held lifted' : 'a copy changes nothing',
            );
          });

          testWidgets('$board: a $verb holding $holding, cancelled at the '
              'window, takes nothing', (tester) async {
            final s = _session();
            final (:away, :before) = await asked(tester, s);

            await tester.tap(way('cancel'));
            expect(
              await settleAsync(tester, () => way('cancel').evaluate().isEmpty),
              isTrue,
            );
            away.back();
            expect(identical(s.repository.requireProject(), before), isTrue);
            expect(holds(s), isFalse);
          });
        }
      }
    }
  });
}
