import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/cel_looks.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_frame_renderer.dart';
import 'package:anicel/src/ui/export/export_plan.dart';
import 'package:anicel/src/ui/panel_pictures.dart';

import '../../helpers/cels_kept_in_a_file.dart';
import '../../helpers/cels_parked_cold.dart';

/// 🗣️an-export-goes-out-without-a-cel-it-could-not-read-a-moment-Q1 (유저
/// 2026-12-16): 「투명하게 공개하고 선택지 주는게 중요… 해당 상황 메시지로
/// 알리고, 거기에 다시 읽기 시도하는 버튼 두고, 뺀 채로 내보내는 버튼 둠」.
/// An export's frame of a cel whose bytes would not read this moment stops
/// with why — where it was kept, and whether its file is there — for the
/// window to ask (공통's `UnreadCelsOfARun`); a run that leaves it out
/// draws it as a cel with nothing in it. ↩️1.0.0 went on without it,
/// telling no one; and a cel a screen had noted unreadable was drawn by no
/// export after.
///
/// A movie's picture is kept nowhere: its own question
/// (`a_reference_movie_shows_its_picture_test.dart`).
void main() {
  const keptSomewhere = [CelKeptIn.projectFile, CelKeptIn.runsRoom];
  const tileSide = defaultCelTileSize;
  const canvasSize = CanvasSize(width: tileSide, height: tileSide);
  const cutId = CutId('cut');
  const under = LayerId('under');
  const over = LayerId('over');
  const drawing = FrameId('f1');

  /// A cel of one tile, opaque, its red [red].
  BitmapSurface ink(int red) {
    final pixels = Uint8List(tileSide * tileSide * 4);
    for (var i = 0; i < pixels.length; i += 4) {
      pixels[i] = red;
      pixels[i + 3] = 255;
    }
    return BitmapSurface(
      canvasSize: canvasSize,
      tileSize: tileSide,
      tiles: {
        TileCoord(x: 0, y: 0): BitmapTile(size: tileSide, pixels: pixels),
      },
    );
  }

  Layer row(LayerId id) => Layer(
    id: id,
    name: id.value,
    frames: [Frame(id: drawing, duration: 1)],
    timeline: const {0: TimelineExposure.drawing(drawing, length: 1)},
  );

  EditorSessionManager session() => EditorSessionManager(
    initialProject: Project(
      id: const ProjectId('project'),
      name: 'Project',
      cameraSize: canvasSize,
      tracks: [
        Track(
          id: const TrackId('track'),
          name: 'Track',
          cuts: [
            Cut(
              id: cutId,
              name: 'Cut',
              duration: 1,
              canvasSize: canvasSize,
              layers: [row(under), row(over), createCameraLayer(cutId: cutId)],
            ),
          ],
        ),
      ],
      createdAt: DateTime.utc(2026),
    ),
  );

  BrushFrameKey celOf(EditorSessionManager s, LayerId layer) =>
      s.brushFrameKeyForCut(
        s.requireActiveCut,
        layer,
        const PictureId.first(drawing),
      );

  /// The red of the frame's first pixel, the canvas through [renderer].
  Future<int> redOf(
    EditorSessionManager s,
    ExportFrameRenderer renderer,
  ) async {
    final image = await renderer.renderComposite(
      ExportFrameTask(cut: s.requireActiveCut, frameIndex: 0),
      ExportSizeMode.canvas,
    );
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      return bytes!.getUint8(0);
    } finally {
      image.dispose();
    }
  }

  ExportFrameRenderer rendererOf(
    EditorSessionManager s, {
    Set<BrushFrameKey> leaveOut = const {},
  }) => ExportFrameRenderer(
    session: s,
    ground: const ui.Color(0x00000000),
    leaveOut: leaveOut,
  );

  /// [s]'s cels kept in [keptIn] — the row under red 40, the one over red
  /// 200 — and the file the one over is kept in.
  File keep(EditorSessionManager s, CelKeptIn keptIn) {
    final store = s.renderCaches.brushFrameStore;
    final cels = {celOf(s, under): ink(40), celOf(s, over): ink(200)};
    return switch (keptIn) {
      CelKeptIn.runsRoom => () {
        parkCold(store, cels);
        return File(
          store.bakedSnapshotForSave().cold[celOf(s, over)]!.filePath,
        );
      }(),
      CelKeptIn.projectFile => File(
        keepInAFile(store, cels)[celOf(s, over)]!.filePath,
      ),
      // Neither keeps a cel of its own.
      CelKeptIn.history || CelKeptIn.movie =>
        throw ArgumentError.value(keptIn),
    };
  }

  for (final keptIn in keptSomewhere) {
    testWidgets('🚨a cel kept in the ${keptIn.name} that would not read '
        'stops the frame with where it was kept and why — and, read again, is '
        'drawn by the export after, whatever a screen noted', (tester) async {
      await tester.runAsync(() async {
        final s = session();
        addTearDown(s.dispose);
        final file = keep(s, keptIn);
        final away = file.renameSync('${file.path}.away');
        addTearDown(() {
          if (away.existsSync()) {
            away.renameSync(file.path);
          }
        });

        await expectLater(
          redOf(s, rendererOf(s)),
          throwsA(
            isA<CelUnreadableNow>()
                .having((miss) => miss.cel, 'cel', celOf(s, over))
                .having((miss) => miss.keptIn, 'kept in', keptIn)
                .having((miss) => miss.why, 'why', CelReadMiss.gone),
          ),
        );
        away.renameSync(file.path);

        expect(
          await redOf(s, rendererOf(s)),
          200,
          reason: 'the next export draws it: no note a screen keeps leaves '
              'it out of a file unasked',
        );
      });
    });
  }

  // Card the-export-preview-shows-a-frame-without-saying-a-picture-is-
  // missing (검증/서피스 2026-12-26): the note was taken back as a file's
  // frame began and the frame drawn a wait later, by when the canvas behind
  // the window had noted the cel again — and the frame went without it,
  // telling no one.
  group('🚨while a screen notes the cel unreadable again whenever the note is '
      'taken back,', () {
    /// [cel] noted now, and again the moment its note goes.
    void aScreenKeepsNoting(EditorSessionManager s, BrushFrameKey cel) {
      final noted = s.renderCaches.layerFrameImageCache.unreadable;
      void again() {
        if (!noted.has(cel)) {
          noted.note(cel);
        }
      }

      noted.revision.addListener(again);
      addTearDown(() => noted.revision.removeListener(again));
      again();
      expect(noted.has(cel), isTrue, reason: '⛔premise');
    }

    /// The red of the first pixel of [s]'s frame as a page prints it — or
    /// as a panel shows it [onScreen].
    Future<int> redPrinted(
      EditorSessionManager s, {
      bool onScreen = false,
    }) async {
      final image = await PanelPictures(
        session: s,
        leavingOut: onScreen ? null : const {},
      ).render(s.requireActiveCut, 0, width: tileSide);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return bytes!.getUint8(0);
    }

    for (final (name, red) in [
      ('an export\'s frame', (EditorSessionManager s) => redOf(s, rendererOf(s))),
      ('a page\'s panel', redPrinted),
    ]) {
      testWidgets('$name stops with why it does not read, and is made of it '
          'once it does', (tester) async {
        await tester.runAsync(() async {
          final s = session();
          addTearDown(s.dispose);
          final file = keep(s, CelKeptIn.runsRoom);
          final away = file.renameSync('${file.path}.away');
          addTearDown(() {
            if (away.existsSync()) {
              away.renameSync(file.path);
            }
          });
          aScreenKeepsNoting(s, celOf(s, over));

          await expectLater(
            red(s),
            throwsA(
              isA<CelUnreadableNow>().having(
                (miss) => miss.cel,
                'cel',
                celOf(s, over),
              ),
            ),
          );
          away.renameSync(file.path);
          expect(await red(s), 200);
        });
      });
    }

    testWidgets('a page\'s panel is not cut from the picture the canvas made '
        'without it', (tester) async {
      await tester.runAsync(() async {
        final s = session();
        addTearDown(s.dispose);
        keep(s, CelKeptIn.runsRoom);
        aScreenKeepsNoting(s, celOf(s, over));
        final cut = s.requireActiveCut;
        final pictures = s.playbackRig.framePictures;
        final nodes = s.editingCanvas
            .stackAt(cut: cut, frameIndex: 0, drawingLayerId: null)
            .nodes;
        final shown = panelFrame(cut, 0);
        await pictures.makeShown(nodes, shown, shouldAbort: () => false);
        expect(
          pictures.store.holds(pictures.keyOfStack(nodes, shown)),
          isTrue,
          reason: '⛔premise: the canvas\'s, made without the cel',
        );

        expect(await redPrinted(s), 200);
      });
    });

    testWidgets('a page\'s panel leaves the canvas no picture of its own, and '
        'a panel on screen goes on without the cel', (tester) async {
      await tester.runAsync(() async {
        final s = session();
        addTearDown(s.dispose);
        keep(s, CelKeptIn.runsRoom);
        aScreenKeepsNoting(s, celOf(s, over));
        final cut = s.requireActiveCut;
        final pictures = s.playbackRig.framePictures;
        final nodes = s.editingCanvas
            .stackAt(cut: cut, frameIndex: 0, drawingLayerId: null)
            .nodes;

        expect(await redPrinted(s), 200);
        expect(
          pictures.store.holds(pictures.keyOfStack(nodes, panelFrame(cut, 0))),
          isFalse,
          reason: 'one with the cel is not the canvas\'s, which is without',
        );
        expect(await redPrinted(s, onScreen: true), 40);
      });
    });

    testWidgets('it is read off this thread for a file, ahead of the drawing '
        'as every cel is, and not for a screen', (tester) async {
      await tester.runAsync(() async {
        final s = session();
        addTearDown(s.dispose);
        keep(s, CelKeptIn.runsRoom);
        final cel = celOf(s, over);
        aScreenKeepsNoting(s, cel);
        final cut = s.requireActiveCut;
        final shown = panelFrame(cut, 0);
        final nodes = s.editingCanvas
            .stackAt(cut: cut, frameIndex: 0, drawingLayerId: null)
            .nodes;
        for (final forAFile in [true, false]) {
          final looks = CelLooks(
            s.renderCaches.brushFrameStore,
            forAFile: forAFile,
          );
          addTearDown(looks.letGo);
          await s.playbackRig.framePictures.readInStack(
            nodes,
            shown,
            looks: looks,
          );
          expect(looks.holds(cel, canvasSize: cut.canvasSize), forAFile);
        }
      });
    });
  });

  testWidgets('🚨a cel the run leaves out is drawn as one with nothing in it '
      '— and a picture made without it is not one made of it', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final s = session();
      addTearDown(s.dispose);
      final file = keep(s, CelKeptIn.runsRoom);
      final away = file.renameSync('${file.path}.away');

      expect(
        await redOf(s, rendererOf(s, leaveOut: {celOf(s, over)})),
        40,
        reason: 'the row under, the one left out drawn of nothing',
      );
      away.renameSync(file.path);
      expect(
        await redOf(s, rendererOf(s, leaveOut: {celOf(s, over)})),
        40,
        reason: 'left out whether or not it reads',
      );
      expect(
        await redOf(s, rendererOf(s)),
        200,
        reason: 'a run that leaves nothing out is handed no picture made '
            'without it',
      );
    });
  });

  // 🚨A linked cel (겸용) is kept under the cel it is linked to: told by the
  // name its row asks it by, the run leaves it out by that name — told by
  // the name it is kept by, the run asked again for every frame.
  for (final keptIn in keptSomewhere) {
    testWidgets('🚨a linked cel kept in the ${keptIn.name} that would not '
        'read is told by the name its row asks it by, and left out by it', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final s = session();
        addTearDown(s.dispose);
        final store = s.renderCaches.brushFrameStore;
        final asked = celOf(s, over);
        final keptBy = BrushFrameKey(
          projectId: asked.projectId,
          trackId: asked.trackId,
          cutId: asked.cutId,
          layerId: const LayerId('kept-by'),
          pictureId: const PictureId.first(drawing),
        );
        store.setLinkResolver((cel) => cel == asked ? keptBy : cel);
        final cels = {celOf(s, under): ink(40), keptBy: ink(200)};
        final file = File(switch (keptIn) {
          CelKeptIn.runsRoom => () {
            parkCold(store, cels);
            return store.bakedSnapshotForSave().cold[keptBy]!.filePath;
          }(),
          CelKeptIn.projectFile => keepInAFile(store, cels)[keptBy]!.filePath,
          // Neither keeps a cel of its own.
          CelKeptIn.history || CelKeptIn.movie =>
            throw ArgumentError.value(keptIn),
        });
        final away = file.renameSync('${file.path}.away');
        addTearDown(() {
          if (away.existsSync()) {
            away.renameSync(file.path);
          }
        });

        await expectLater(
          redOf(s, rendererOf(s)),
          throwsA(
            isA<CelUnreadableNow>().having((miss) => miss.cel, 'cel', asked),
          ),
        );
        expect(await redOf(s, rendererOf(s, leaveOut: {asked})), 40);
        away.renameSync(file.path);
        expect(
          await redOf(s, rendererOf(s)),
          200,
          reason: '⛔CONTROL: the row draws the cel it is linked to',
        );
      });
    });
  }
}
