import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/conte/conte_ink_keys.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/envelope/cut_envelope_ink_keys.dart';
import 'package:anicel/src/models/exposure_memo.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_ink_keys.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/viewer_ink_keys.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/conte/conte_ink.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_ink.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_tab_host.dart';
import 'package:anicel/src/ui/session/unread_cels_read_again.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_controller.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_layer.dart';
import 'package:anicel/src/ui/sheet/sheet_windows.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timesheet/timesheet_ink_controller.dart';
import 'package:anicel/src/ui/timesheet_tab_host.dart';

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_screen_shows_ink.dart';
import '../../helpers/cels_kept_in_a_file.dart';
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/conte_book.dart';
import '../../helpers/device_viewport.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/sheet_photo_drops.dart';
import '../../helpers/the_tree_goes_first.dart';

/// 🚨Card sheet-and-viewer-writing-that-would-not-read-is-not-read-again:
/// a sheet's handwriting whose kept bytes would not read is what a cel on
/// the canvas is (유저 2026-12-18, -Q6 a) — told of on the panel, read again
/// by the app, and an edit of it asked about as it begins. ↩️It stood blank
/// with no word, a stroke over it went as it landed, and with the brush off
/// ink kept in the project file threw in the build and took every other
/// cell's with it.
///
/// On every sheet, and kept either way: a stretch of the project file, or
/// parked in the run's room.
void main() {
  const pill = ValueKey<String>('unread-cels-pill');
  const words = ValueKey<String>('unread-cels-pill-words');
  const window = ValueKey<String>('unread-cel-window');
  const cancel = ValueKey<String>('unread-cel-cancel');

  final sheets =
      <
        ({
          String name,
          Project Function() project,
          BrushFrameStore Function(EditorSessionManager session) store,
          SheetInkController<Null> Function(BrushFrameStore store) ink,
          Widget Function(
            WidgetTester tester,
            EditorSessionManager session,
            SheetInkController<Null> ink,
            ValueNotifier<BrushToolState> tool, {
            required bool drawing,
          })
          host,
        })
      >[
        (
          name: 'the timesheet',
          project: createDefaultProject,
          store: (session) => session.renderCaches.timesheetInkStore,
          ink: (store) => TimesheetInkController(store: store),
          host: (tester, session, ink, tool, {required drawing}) =>
              TimesheetTabHost(
                session: session,
                viewport: CanvasViewport(),
                inkController: ink as TimesheetInkController,
                brushToolState: tool,
                brushAllowed: drawing,
                onBrushAllowedChanged: (_) {},
              ),
        ),
        (
          name: 'the conte',
          project: _twoWrittenBlocks,
          store: (session) => session.renderCaches.conteInkRowStore,
          ink: (store) => ConteInkController(rowStore: store),
          host: (tester, session, ink, tool, {required drawing}) =>
              ConteTabHost(
                session: session,
                thumbnails: null,
                viewport: seedFromRender(
                  tester,
                  onConteBody(session, CanvasViewport()),
                ),
                inkController: ink as ConteInkController,
                brushToolState: tool,
                brushAllowed: drawing,
              ),
        ),
        (
          name: 'the envelope',
          project: createDefaultProject,
          store: (session) => session.renderCaches.envelopeInkStore,
          ink: (store) => CutEnvelopeInkController(store: store),
          host: (tester, session, ink, tool, {required drawing}) =>
              CutEnvelopeTabHost(
                session: session,
                inkController: ink as CutEnvelopeInkController,
                brushToolState: tool,
                brushAllowed: drawing,
                onBrushAllowedChanged: (_) {},
              ),
        ),
      ];

  /// The two ways a cel's bytes are kept: [cels] kept so in [store], and
  /// the file each then stands in.
  final kept =
      <
        String,
        String Function(BrushFrameStore store, BrushFrameKey of) Function(
          BrushFrameStore store,
          Map<BrushFrameKey, CanvasSize> cels,
        )
      >{
        'the project file': (store, cels) {
          final refs = keepInAFile(store, _inkOf(cels));
          return (_, of) => refs[of]!.filePath;
        },
        'the run\'s room': (store, cels) {
          parkCold(store, _inkOf(cels));
          return (store, of) => store.bakedSnapshotForSave().cold[of]!.filePath;
        },
      };

  for (final sheet in sheets) {
    /// The sheet up over [session], a controller of its own over the
    /// session's store.
    Future<SheetInkController<Null>> up(
      WidgetTester tester,
      EditorSessionManager session, {
      required bool drawing,
      CanvasTool tool = CanvasTool.brush,
    }) async {
      final ink = sheet.ink(sheet.store(session));
      addTearDown(ink.dispose);
      final inHand = ValueNotifier<BrushToolState>(
        BrushToolState.defaults.copyWith(tool: tool),
      );
      addTearDown(inHand.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            key: UniqueKey(),
            body: ListenableBuilder(
              listenable: Listenable.merge([session, ink]),
              builder: (context, _) =>
                  sheet.host(tester, session, ink, inHand, drawing: drawing),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return ink;
    }

    /// A session whose sheet holds ink in its biggest window — [key] — and
    /// in [other], where the sheet has a second one, [key]'s file away till
    /// [back].
    Future<
      ({
        EditorSessionManager session,
        BrushFrameStore store,
        SheetWindow at,
        BrushFrameKey? other,
        void Function() back,
      })
    >
    away(WidgetTester tester, String where) async {
      await tester.binding.setSurfaceSize(const Size(1000, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      theTreeGoesFirst(tester);
      final session = EditorSessionManager(initialProject: sheet.project());
      addTearDown(session.dispose);

      // A look at the sheet with its pen on, for the windows it lays: read
      // off a controller that goes with it, so the one under test has shown
      // none of them.
      await up(tester, session, drawing: true);
      final layer = tester.widget<SheetInkLayer>(find.byType(SheetInkLayer));
      double area(SheetWindow window) =>
          window.documentRect.width * window.documentRect.height;
      final windows = [
        for (final window in layer.windows)
          if (window.refusal == null) window,
      ]..sort((a, b) => area(b).compareTo(area(a)));
      CanvasSize sizeOf(SheetWindow window) =>
          layer.sessionStateFor(window).canvasState.currentSurface.canvasSize;
      final at = windows.first;
      final other = windows.length > 1 ? windows[1] : null;
      final cels = {
        at.key: sizeOf(at),
        if (other != null) other.key: sizeOf(other),
      };
      await tester.pumpWidget(const SizedBox());

      final store = sheet.store(session);
      final path = kept[where]!(store, cels)(store, at.key);
      final gone = File(path).renameSync('$path.away');
      void back() {
        if (gone.existsSync()) {
          gone.renameSync(path);
        }
      }

      addTearDown(back);
      return (
        session: session,
        store: store,
        at: at,
        other: other?.key,
        back: back,
      );
    }

    /// A drag across the middle of [window].
    Future<void> drag(
      WidgetTester tester,
      SheetWindow window,
      PointerDeviceKind kind,
    ) async {
      final rect = window.documentRect;
      final reach = Offset(rect.width / 4, rect.height / 4);
      final gesture = await tester.startGesture(
        sheetPaperOnScreen(tester, rect.center - reach),
        kind: kind,
      );
      await tester.pump();
      for (var step = 1; step <= 4; step += 1) {
        await gesture.moveTo(
          sheetPaperOnScreen(tester, rect.center + reach * (step / 2 - 1)),
        );
        await tester.pump();
      }
      await gesture.up();
      await tester.pumpAndSettle();
    }

    for (final where in kept.keys) {
      testWidgets('🚨${sheet.name}, the brush off: ink kept in $where that '
          'would not read is told of on the panel, every other window\'s '
          'shown — and it is back, the pill gone, once it reads', (
        tester,
      ) async {
        final (:session, :store, :at, :other, :back) = await away(
          tester,
          where,
        );
        await up(tester, session, drawing: false);

        // ⛔Mutation: surfaceFor letting the refusal out → the screens'
        // build throws, and no window shows any ink.
        expect(tester.takeException(), isNull);
        expect(store.isRefusedThisMoment(at.key), isTrue, reason: '⛔premise');
        expect(aScreenShowsInkOf(tester, at.key), isFalse);
        if (other != null) {
          expect(aScreenShowsInkOf(tester, other), isTrue, reason: 'the rest');
        }
        expect(find.byKey(pill), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(words)).data,
          AppText.strings.unreadCelsOnTheCanvasTemplate.replaceAll(
            '{count}',
            '1',
          ),
        );

        back();
        await tester.runAsync(() => store.readAgain(at.key));
        await tester.pumpAndSettle();
        expect(aScreenShowsInkOf(tester, at.key), isTrue, reason: 'back');
        expect(find.byKey(pill), findsNothing);
      });

      for (final (tool, kind) in [
        (CanvasTool.brush, PointerDeviceKind.stylus),
        (CanvasTool.eraser, PointerDeviceKind.stylus),
        (CanvasTool.shape, PointerDeviceKind.mouse),
      ]) {
        testWidgets('🚨${sheet.name}, ${tool.name}: a mark over ink kept in '
            '$where that would not read is refused as it begins, the window '
            'up over it — and lands once it reads', (tester) async {
          final (:session, :store, :at, other: _, :back) = await away(
            tester,
            where,
          );
          await up(tester, session, drawing: true, tool: tool);
          expect(find.byKey(pill), findsOneWidget, reason: 'told of here too');
          expect(find.byKey(window), findsNothing, reason: '⛔premise');

          await drag(tester, at, kind);
          expect(tester.takeException(), isNull);
          expect(find.byKey(window), findsOneWidget);
          expect(session.historyManager.undoCount, 0);
          expect(
            store.isCelCold(at.key) || store.isCelFileBacked(at.key),
            isTrue,
            reason: 'the ink is as it was kept — nothing written to it',
          );
          await tester.tap(find.byKey(cancel));
          await tester.pumpAndSettle();
          expect(find.byKey(window), findsNothing);

          back();
          await tester.runAsync(() => store.readAgain(at.key));
          await tester.pumpAndSettle();
          final before = store.bakedSurfaceOrNull(at.key)!;
          expect(before.tiles.length, greaterThan(1), reason: '⛔premise');
          await drag(tester, at, kind);
          expect(find.byKey(window), findsNothing);
          expect(session.historyManager.undoCount, 1, reason: '⛔CONTROL');
          final after = store.bakedSurfaceOrNull(at.key)!;
          expect(after, isNot(same(before)), reason: 'marked');
          expect(
            after.tiles.keys,
            containsAll(before.tiles.keys),
            reason: 'on the ink that was there, not on nothing',
          );
        });
      }
    }
  }

  group('the app', () {
    setUp(() => UnreadCelsReadAgain.byItself = true);
    tearDown(() => UnreadCelsReadAgain.byItself = false);

    // Every store the session keeps cels in, not the sheets' three: a store
    // left out is one whose ink stands unread for good.
    testWidgets('🚨reads the ink of every sheet again by itself', (
      tester,
    ) async {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      final caches = session.renderCaches;
      final cut = session.requireActiveCut.id;
      final keys = {
        for (final key in [
          conteInkRowKey(cut, 'ink-0'),
          envelopeInkBoxKey(cut, 'episode'),
          timesheetInkPageKey(cut, 0),
          viewerInkPageKey('carried', 0),
        ])
          caches.sheetInkStoreFor(key)!: key,
      };
      expect(
        keys.keys,
        unorderedEquals(caches.sheetInkStores),
        reason: '⛔premise: a key in every sheet\'s store',
      );
      final backs = <void Function()>[];
      for (final MapEntry(key: store, value: key) in keys.entries) {
        final path = keepInAFile(
          store,
          _inkOf({key: const CanvasSize(width: 256, height: 256)}),
        )[key]!.filePath;
        final gone = File(path).renameSync('$path.away');
        backs.add(() => gone.renameSync(path));
        expect(
          () => store.bakedSurfaceOrNull(key),
          throwsA(isA<CelUnreadableNow>()),
        );
      }

      for (final back in backs) {
        back();
      }
      // ⛔Mutation: the drawings' store alone → no pass is set.
      await tester.pump(const Duration(seconds: 2));
      expect(
        await settleAsync(
          tester,
          () => keys.keys.every((store) => store.celsRefusedThisMoment.isEmpty),
        ),
        isTrue,
      );
      await tester.pump(const Duration(seconds: 2));
    });
  });
}

/// A picture of many colours on each of [cels], at its size.
Map<BrushFrameKey, BitmapSurface> _inkOf(Map<BrushFrameKey, CanvasSize> cels) =>
    {
      for (final (seed, MapEntry(:key, value: size)) in cels.entries.indexed)
        key: _allOver(aCelOfManyColours(size, seed)),
    };

/// [ink] with its one tile all over its paper: a window shows a slice of it
/// alone, and an eraser that crosses bare paper leaves no step.
BitmapSurface _allOver(BitmapSurface ink) => ink.putTiles([
  for (var y = 0; y * ink.tileSize < ink.canvasSize.height; y += 1)
    for (var x = 0; x * ink.tileSize < ink.canvasSize.width; x += 1)
      (coord: TileCoord(x: x, y: y), tile: ink.tiles.values.single),
]);

/// One cut whose conte row has two blocks, each with handwriting.
Project _twoWrittenBlocks() => Project(
  id: const ProjectId('ink-project'),
  name: 'Ink',
  createdAt: DateTime.utc(2026, 12, 27),
  tracks: [
    Track(
      id: const TrackId('t'),
      name: 'Video',
      cuts: [
        Cut(
          id: const CutId('c'),
          name: 'c',
          duration: 12,
          canvasSize: const CanvasSize(width: 640, height: 360),
          layers: [
            Layer(
              id: const LayerId('c-sb'),
              name: 'SB',
              kind: LayerKind.storyboard,
              frames: [
                for (var block = 0; block < 2; block += 1)
                  Frame(id: FrameId('c-$block'), duration: 1),
              ],
              timeline: {
                for (var block = 0; block < 2; block += 1)
                  block * 6: TimelineExposure.drawing(
                    FrameId('c-$block'),
                    length: 6,
                    memo: ExposureMemo(inkId: 'ink-$block'),
                  ),
              },
            ),
          ],
        ),
      ],
    ),
  ],
);
