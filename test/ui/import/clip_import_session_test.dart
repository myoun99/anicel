import 'dart:async' show unawaited;
import 'dart:io';
import 'dart:math' show max;
import 'dart:typed_data';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/material.dart'
    show
        BuildContext,
        Builder,
        MaterialApp,
        Scaffold,
        SizedBox,
        Text,
        TextButton,
        ValueKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/models/attached_layer_resolve.dart'
    show attachedMirrorCelId;
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/clip_import_settings.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/native/app_file.dart';
import 'package:anicel/src/native/tile_blocks.dart';
import 'package:anicel/src/services/diagnostics/memory_black_box.dart';
import 'package:anicel/src/services/import/clip_container.dart';
import 'package:anicel/src/services/persistence/provider_documents.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/menu/project_open_door.dart';
import 'package:anicel/src/ui/open_projects.dart';
import 'package:anicel/src/ui/session/clip_import_door.dart';
import 'package:anicel/src/ui/widgets/pill_strip.dart' show PillStrip;

import '../../helpers/a_bake_drawn.dart';
import '../../helpers/a_memory_log_held.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/wait_window.dart';
import '../../services/import/clip_test_builder.dart';

/// A CLIP STUDIO file opens AS A PROJECT (card `csp-clip-import-analysis`)
/// — read, planned, born as a session, and every picture baked into it.
///
/// The file is built here, database and blocks, the way the format notes
/// lay it out: the samples are work files and stay out of the repository.
/// The CLIP STUDIO door itself — named so `tool/mutation_run.dart` has a
/// suite to run for it.
ClipImportDoor clipDoorOf(EditorSessionManager session) => session.clipDoor;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('qa_clip_session_'));
  tearDown(() => deleteTempQuietly(temp));

  const uuidA = '0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0';
  const uuidBg = '11112222-3333-4444-5555-666677778888';

  /// A picture 64 × 64 whose square [from] … [to] (both ways) is [colour],
  /// opaque; the rest is clear.
  Uint8List square(int from, int to, (int, int, int) colour) =>
      blockRecordsBytes({
        0: colourBlock((x, y) {
          final inside = x >= from && x < to && y >= from && y < to;
          return inside ? (colour.$1, colour.$2, colour.$3, 255) : (0, 0, 0, 0);
        }),
      });

  /// A `ResizableImageInfo` that doubles a picture across.
  Uint8List doubledAcross() {
    final data = ByteData(184)
      ..setFloat64(40, 2)
      ..setFloat64(48, 1);
    return data.buffer.asUint8List();
  }

  /// A file: BG under an animation folder A whose cel 「1」 is a folder of
  /// two layers and whose cel 「2」 is one — on two timelines, the first
  /// keying 1 then 2, the second 2 alone; a shooting frame 200 × 100.
  ///
  /// [troubled] puts three more layers on top that cannot all be drawn: a
  /// grey one, a dropped picture its transform doubles, and one whose
  /// blocks the file does not hold.
  ///
  /// [strokes] puts a vector layer 「lines」 on top instead, moved to (30, 40)
  /// and beside its strokes a render whose blocks the file does not hold, as
  /// the one sample with vectors keeps. Its strokes ([_Strokes.held]): one 0
  /// … 40 across at its row 10, six across, and one record of a kind not
  /// drawn — and after it a record cut short, for [_Strokes.cut].
  ///
  /// [papered] puts a paper 0x204060 under BG.
  ///
  /// [masked] gives BG a mask that is on, standing 5 across from BG's
  /// top-left: it hides all it covers, and past its edges shows all — its
  /// blocks held, or not in the file.
  ///
  /// [clearBg] leaves BG's picture with no ink.
  ///
  /// [piled] puts so many plain layers more on top, each a picture of its
  /// own.
  ///
  /// [faded] sets the layer under the top one in cel 「1」 at half.
  ///
  /// [bgAt] is where BG's top-left stands.
  ///
  /// [then] is said to the database last, each line of its own.
  String writeClip({
    bool troubled = false,
    _Strokes? strokes,
    bool papered = false,
    _Masked? masked,
    bool clearBg = false,
    int piled = 0,
    bool faded = false,
    (int, int) bgAt = (120, 50),
    List<String> then = const [],
  }) {
    final attribute = offscreenAttributeBytes(
      width: 64,
      height: 64,
      columns: 1,
      rows: 1,
    );
    final externals = <String, List<int>>{
      externalId(1): square(0, clearBg ? 0 : 10, (200, 0, 0)),
      externalId(2): square(0, 4, (0, 0, 200)),
      externalId(3): square(0, 6, (0, 200, 0)),
      externalId(4): square(0, 8, (200, 200, 200)),
      externalId(5): square(0, 2, (9, 9, 9)),
      externalId(6): blockRecordsBytes({0: null}),
      externalId(20): [
        ...vectorStrokeBytes([(0, 10, 1), (40, 10, 1)], radius: 3),
        ...vectorStrokeBytes([(0, 0, 1)], flags: 2),
      ],
      externalId(21): [
        ...vectorStrokeBytes([(0, 10, 1), (40, 10, 1)], radius: 3),
        ...Uint8List(8),
      ],
      externalId(30): blockRecordsBytes({0: Uint8List(256 * 256)}),
      // Timeline one, A: 「1」 at tick 0, 「2」 at tick 12 (frame 6 — two
      // ticks a frame at 30 fps), to tick 24 (frame 12). BG throughout.
      externalId(10): trackDataBytes(
        cmtDocumentBytes(
          clipTrackSpec([
            clipNodeSpec(
              time: [0, 24],
              motion: [0, 24],
              keys: [0, 12],
              cels: ['1', '2'],
            ),
          ]),
        ),
      ),
      externalId(11): trackDataBytes(
        cmtDocumentBytes(
          clipTrackSpec([clipNodeSpec(time: [0, 24], motion: [0, 24])]),
        ),
      ),
      // Timeline two, A: 「2」 alone over its six frames.
      externalId(12): trackDataBytes(
        cmtDocumentBytes(
          clipTrackSpec([
            clipNodeSpec(
              time: [0, 12],
              motion: [0, 12],
              keys: [0],
              cels: ['2'],
            ),
          ]),
        ),
      ),
    };
    final database = clipDatabaseBytes(temp, (db) {
      db
        ..execute(clipSchema)
        ..execute(
          'INSERT INTO Canvas(MainId, CanvasWidth, CanvasHeight, '
          'CanvasRootFolder, CropFrameInnerWidth, CropFrameInnerHeight, '
          'CropFrameCropOffsetX, CropFrameCropOffsetY, '
          'CropFrameInnerOffsetX, CropFrameInnerOffsetY) '
          'VALUES (1, 300, 200, 1, 200, 100, 10, -5, 0, 0)',
        );
      final layer = db.prepare(
        'INSERT INTO Layer(MainId, LayerName, LayerType, LayerFolder, '
        'LayerVisibility, LayerOpacity, LayerComposite, LayerUuid, '
        'LayerOffsetX, LayerOffsetY, LayerFirstChildIndex, LayerNextIndex, '
        'LayerRenderMipmap, AnimationFolder) '
        'VALUES (?, ?, ?, ?, 1, 256, ?, ?, ?, ?, ?, ?, ?, ?)',
      );
      // The layer chained on top of A, if any.
      final onTopOfA = troubled
          ? 8
          : strokes != null
          ? 11
          : piled > 0
          ? 1001
          : 0;
      // id, name, type, folder, composite, uuid, x, y, child, next,
      // render, animation.
      // The root's bottom layer.
      final bottom = papered ? 12 : 2;
      for (final row in <List<Object?>>[
        [1, '', 256, 1, 0, '', 0, 0, bottom, 0, 0, 0],
        if (papered) [12, 'paper', 1584, 0, 0, '', 0, 0, 0, 2, 0, 0],
        [2, 'BG', 1, 0, 0, uuidBg, bgAt.$1, bgAt.$2, 0, 3, 100, 0],
        [3, 'A', 0, 1, 2, uuidA, 0, 0, 4, onTopOfA, 0, 1],
        [4, '1', 0, 1, 0, '', 0, 0, 5, 7, 0, 0],
        [5, 'under', 1, 0, 0, '', 0, 0, 0, 6, 101, 0],
        [6, 'top', 1, 0, 0, '', 0, 0, 0, 0, 102, 0],
        [7, '2', 1, 0, 0, '', 20, 30, 0, 0, 103, 0],
        if (troubled) ...[
          [8, 'grey', 1, 0, 0, '', 0, 0, 0, 9, 105, 0],
          [10, 'lost', 1, 0, 0, '', 0, 0, 0, 0, 106, 0],
        ],
        if (strokes != null) [11, 'lines', 1, 0, 0, '', 30, 40, 0, 0, 107, 0],
        // Each is next to the one before it, the last to none.
        for (var at = piled; at > 0; at -= 1)
          [
            ...[1000 + at, 'more $at', 1, 0, 0, '', 0, 0, 0],
            ...[(1001 + at) % (1001 + piled), 2000 + at, 0],
          ],
      ]) {
        layer.execute(row);
      }
      layer.close();
      if (faded) {
        db.execute('UPDATE Layer SET LayerOpacity = 128 WHERE MainId = 5');
      }
      if (papered) {
        db.execute(
          'UPDATE Layer SET DrawColorMainRed = ?, DrawColorMainGreen = ?, '
          'DrawColorMainBlue = ? WHERE MainId = 12',
          [0x20202020, 0x40404040, 0x60606060],
        );
      }
      if (masked != null) {
        db
          ..execute('ALTER TABLE Layer ADD COLUMN LayerLayerMaskMipmap INTEGER')
          ..execute('ALTER TABLE Layer ADD COLUMN LayerMaskOffsetX INTEGER')
          ..execute(
            'UPDATE Layer SET LayerVisibility = 3, LayerLayerMaskMipmap = 108, '
            'LayerMaskOffsetX = 5 WHERE MainId = 2',
          )
          ..execute('''
            INSERT INTO Mipmap(MainId, BaseMipmapInfo) VALUES (108, 208);
            INSERT INTO MipmapInfo(MainId, ThisScale, Offscreen, NextIndex)
              VALUES (208, 100, 308, 0);
          ''')
          ..execute(
            'INSERT INTO Offscreen(MainId, Attribute, BlockData) '
            'VALUES (308, ?, ?)',
            [
              offscreenAttributeBytes(
                width: 64,
                height: 64,
                columns: 1,
                rows: 1,
                colourChannels: 0,
                fill: 1,
              ),
              externalId(masked == _Masked.held ? 30 : 96),
            ],
          );
      }
      if (strokes != null) {
        db.execute('''
          INSERT INTO Mipmap(MainId, BaseMipmapInfo) VALUES (107, 207);
          INSERT INTO MipmapInfo(MainId, ThisScale, Offscreen, NextIndex)
            VALUES (207, 100, 307, 0);
        ''');
        db.execute(
          'INSERT INTO Offscreen(MainId, Attribute, BlockData) '
          'VALUES (307, ?, ?)',
          [attribute, externalId(98)],
        );
        if (strokes == _Strokes.none) {
          // A vector layer by its render type alone: no stroke at all.
          db.execute(
            'UPDATE Layer SET DrawToRenderOffscreenType = 10 '
            'WHERE MainId = 11',
          );
        } else {
          db.execute(
            'INSERT INTO VectorObjectList(MainId, CanvasId, LayerId, '
            'VectorData) VALUES (1, 1, 11, ?)',
            [
              Uint8List.fromList(
                externalId(switch (strokes) {
                  _Strokes.lost => 97,
                  _Strokes.cut => 21,
                  _ => 20,
                }).codeUnits,
              ),
            ],
          );
        }
      }
      if (troubled) {
        db
          ..execute(
            'INSERT INTO Layer(MainId, LayerName, LayerType, LayerFolder, '
            'LayerVisibility, LayerOpacity, LayerComposite, LayerOffsetX, '
            'LayerOffsetY, LayerNextIndex, ResizableOriginalMipmap, '
            'ResizableImageInfo, DrawToRenderOffscreenType) '
            "VALUES (9, 'scan', 0, 0, 1, 256, 0, 0, 0, 10, 104, ?, 20)",
            [doubledAcross()],
          )
          ..execute('''
            INSERT INTO Mipmap(MainId, BaseMipmapInfo) VALUES
              (104, 204), (105, 205), (106, 206);
            INSERT INTO MipmapInfo(MainId, ThisScale, Offscreen, NextIndex)
              VALUES (204, 100, 304, 0), (205, 100, 305, 0),
              (206, 100, 306, 0);
          ''');
        final offscreens = db.prepare(
          'INSERT INTO Offscreen(MainId, Attribute, BlockData) '
          'VALUES (?, ?, ?)',
        );
        offscreens
          ..execute([304, attribute, externalId(5)])
          ..execute([
            305,
            offscreenAttributeBytes(
              width: 64,
              height: 64,
              columns: 1,
              rows: 1,
              colourChannels: 0,
            ),
            externalId(6),
          ])
          // Blocks the file does not hold.
          ..execute([306, attribute, externalId(99)])
          ..close();
      }
      db.execute('''
        INSERT INTO Mipmap(MainId, BaseMipmapInfo) VALUES
          (100, 200), (101, 201), (102, 202), (103, 203);
        INSERT INTO MipmapInfo(MainId, ThisScale, Offscreen, NextIndex) VALUES
          (200, 100, 300, 0), (201, 100, 301, 0), (202, 100, 302, 0),
          (203, 100, 303, 0);
        INSERT INTO AnimationCutBank(MainId, FirstTimeLine, CurrentIndex)
          VALUES (1, 40, 0);
        INSERT INTO TimeLine(MainId, NextTimeLine, TimeLineName, FrameRate,
          StartFrame, EndFrame, FirstTrack) VALUES
          (40, 41, 'one', 30.0, 0, 12, 50),
          (41, 0, 'two', 30.0, 0, 6, 52);
      ''');
      final offscreen = db.prepare(
        'INSERT INTO Offscreen(MainId, Attribute, BlockData) VALUES (?, ?, ?)',
      );
      for (var i = 0; i < 4; i += 1) {
        offscreen.execute([300 + i, attribute, externalId(1 + i)]);
      }
      for (var at = 1; at <= piled; at += 1) {
        db.execute('''
          INSERT INTO Mipmap(MainId, BaseMipmapInfo)
            VALUES (${2000 + at}, ${3000 + at});
          INSERT INTO MipmapInfo(MainId, ThisScale, Offscreen, NextIndex)
            VALUES (${3000 + at}, 100, ${4000 + at}, 0);
        ''');
        offscreen.execute([4000 + at, attribute, externalId(2)]);
      }
      offscreen.close();
      final track = db.prepare(
        'INSERT INTO Track(MainId, TrackNextIndex, TrackKind, '
        'LayerUuidWithTrack, TrackActionMixer2) VALUES (?, ?, ?, ?, ?)',
      );
      final a = clipUuidBytes(uuidA);
      final bg = clipUuidBytes(uuidBg);
      track
        ..execute([50, 51, 2000, a, externalId(10)])
        ..execute([51, 0, 2001, bg, externalId(11)])
        ..execute([52, 0, 2000, a, externalId(12)])
        ..close();
      then.forEach(db.execute);
    });
    final path = '${temp.path}${Platform.pathSeparator}scene.clip';
    File(path).writeAsBytesSync(
      clipFileBytes(database: database, externals: externals),
    );
    return path;
  }

  /// How many pixels of layer [number] of [layerId]'s cel [frameId] in [cut]
  /// carry ink — 0 when nothing was baked there.
  int inked(
    EditorSessionManager session,
    Cut cut,
    LayerId layerId,
    FrameId frameId, {
    int number = 1,
  }) {
    final surface = session.renderCaches.brushFrameStore.bakedSurfaceOrNull(
      session.brushFrameKeyForCut(cut, layerId, PictureId.at(frameId, number)),
    );
    if (surface == null) {
      return 0;
    }
    var count = 0;
    for (final tile in surface.tiles.values) {
      final bytes = tile.pixels;
      for (var p = 3; p < bytes.length; p += 4) {
        if (bytes[p] != 0) {
          count += 1;
        }
      }
    }
    return count;
  }

  test('🎯a .clip opens AS the project: every timeline a 겸용 cut, its rate, '
      'its shooting frame the camera, and every picture baked', () async {
    final read = await readClipProject(
      (path: writeClip(), celLayers: ClipCelLayersAs.attachRows),
    );
    expect(read, isNotNull, reason: 'the file reads');
    final session = EditorSessionManager(initialProject: read!.project);
    addTearDown(session.dispose);
    final progress = <double>[];
    // What the next launch says of a kill in it is one line, written first.
    final warnings = await MemoryLogHeld().seenWaitedFor(
      () => session.clipDoor.bake(read, onProgress: progress.add),
      begun: () => progress.isNotEmpty,
    );

    expect(
      [for (final warning in warnings) warning.key],
      ['clipCelLayers'],
      reason: '🚨every picture DECODED — a seek that lands anywhere else '
          'arrives as a warning, not a throw',
    );
    expect(progress, [0.25, 0.5, 0.75, 1.0], reason: 'four pictures');
    expect(
      session.projectFile.hasUnsavedChanges,
      isTrue,
      reason: 'a conversion is unsaved — nothing on disk holds it',
    );
    expect(session.projectFile.path, isNull);
    final project = session.repository.requireProject();
    expect(project.name, 'scene');
    expect(project.fps, 30);
    expect(
      (project.cameraSize.width, project.cameraSize.height),
      (200, 100),
      reason: 'the shooting frame is the project\'s frame',
    );
    expect(session.canUndo, isFalse, reason: 'an open is not an edit');
    final [one, two] = project.tracks.single.cuts;
    expect((one.name, one.duration, two.name, two.duration), (
      'one',
      12,
      'two',
      6,
    ));
    for (final cut in [one, two]) {
      final pose = cut.camera.keyframeAt(0)!;
      expect(
        (pose.center.x, pose.center.y, pose.scale),
        (150.0 + 10, 100.0 - 5, 1.0),
        reason: 'every cut\'s camera stands on the frame\'s centre',
      );
    }

    Layer row(Cut cut, String name, {LayerKind? kind}) =>
        cut.layers.singleWhere(
          (layer) => layer.name == name && (kind == null || layer.kind == kind),
        );
    final base = row(one, 'A', kind: LayerKind.animation);
    final cel1 = base.frames.firstWhere((cel) => cel.name == '1').id;
    final cel2 = base.frames.firstWhere((cel) => cel.name == '2').id;
    final a1 = row(one, 'A-1');
    final bg = row(one, 'BG');

    expect(inked(session, one, base.id, cel1), 6 * 6, reason: 'top');
    expect(inked(session, one, base.id, cel2), 8 * 8, reason: 'cel 2');
    expect(
      inked(session, one, a1.id, attachedMirrorCelId(a1.id, cel1)),
      4 * 4,
      reason: 'the layer under the top one, on the attach row',
    );
    expect(inked(session, one, bg.id, bg.frames.single.id), 10 * 10);
    expect(
      inked(session, two, row(two, 'A', kind: LayerKind.animation).id, cel2),
      8 * 8,
      reason: 'the second cut shows the same cel — one bank, linked',
    );
  });

  test('🎯asked for in the cels, a cel\'s layers are baked each in its own '
      'picture of the one cel, and no row stands beside', () async {
    final opened = await openedClip(
      writeClip(),
      celLayers: ClipCelLayersAs.innerLayers,
    );
    final session = opened!.session;
    addTearDown(session.dispose);

    expect(opened.warnings, isEmpty);
    final cut = session.repository.requireProject().tracks.single.cuts.first;
    expect([
      for (final layer in cut.layers)
        if (layer.attachedToLayerId != null) layer.name,
    ], isEmpty);
    final base = cut.layers.singleWhere(
      (layer) => layer.name == 'A' && layer.kind == LayerKind.animation,
    );
    final cel1 = base.frames.firstWhere((cel) => cel.name == '1').id;
    final cel2 = base.frames.firstWhere((cel) => cel.name == '2').id;
    expect(inked(session, cut, base.id, cel1), 4 * 4, reason: 'the lower');
    expect(inked(session, cut, base.id, cel1, number: 2), 6 * 6);
    expect(inked(session, cut, base.id, cel2), 8 * 8);
  });

  test('🎯a layer inside a cel at half is baked half as strong on a row of '
      'the cels — which stands whole — and whole in the cel, its place at '
      'half', () async {
    final clip = writeClip(faded: true);
    Future<({int alpha, double opacity})> strongest(
      ClipCelLayersAs celLayers,
    ) async {
      final session = (await openedClip(clip, celLayers: celLayers))!.session;
      addTearDown(session.dispose);
      final cut = session.repository.requireProject().tracks.single.cuts.first;
      final base = cut.layers.singleWhere(
        (layer) => layer.name == 'A' && layer.kind == LayerKind.animation,
      );
      final cel = base.frames.firstWhere((cel) => cel.name == '1');
      final (row, picture, opacity) = switch (celLayers) {
        ClipCelLayersAs.attachRows => () {
          final under = cut.layers.singleWhere((layer) => layer.name == 'A-1');
          return (
            under.id,
            PictureId.first(attachedMirrorCelId(under.id, cel.id)),
            under.opacity,
          );
        }(),
        ClipCelLayersAs.innerLayers => (
          base.id,
          PictureId.first(cel.id),
          cel.layers.layers.first.laying.opacity,
        ),
      };
      final surface = session.renderCaches.brushFrameStore.bakedSurfaceOrNull(
        session.brushFrameKeyForCut(cut, row, picture),
      )!;
      var alpha = 0;
      for (final tile in surface.tiles.values) {
        for (var at = 3; at < tile.pixels.length; at += 4) {
          alpha = max(alpha, tile.pixels[at]);
        }
      }
      return (alpha: alpha, opacity: opacity);
    }

    expect(await strongest(ClipCelLayersAs.attachRows), (
      alpha: 128,
      opacity: 1.0,
    ));
    expect(await strongest(ClipCelLayersAs.innerLayers), (
      alpha: 255,
      opacity: 0.5,
    ));
  });

  /// A is a folder row over the rows of its cels one way, and the row of its
  /// cels the other (유저 2027-01-02: 「이너레이어로 임포트하면 … 폴더를 만들
  /// 이유가 없어졌어」) — and CLIP STUDIO shows one picture of it.
  group('🎯an animation folder shows the same whichever way its cels\' layers '
      'come in', () {
    const a = 3;
    const cel = 4;
    const top = 6;
    const multiply = 2;
    const passing = 30;
    String laidBy(int composite, int layer) =>
        'UPDATE Layer SET LayerComposite = $composite WHERE MainId = $layer';

    Future<WallDrawn> shown(
      WidgetTester tester,
      ClipCelLayersAs celLayers,
      List<String> then,
    ) async {
      // BG under A's corner, and past it.
      final clip = writeClip(bgAt: (3, 3), then: [laidBy(0, a), ...then]);
      final session = (await tester.runAsync(
        () => openedClip(clip, celLayers: celLayers),
      ))!.session;
      final cut = session.repository.requireProject().tracks.single.cuts.first;
      final drawn = await wallDrawn(tester, session, cut, 0);
      session.dispose();
      return drawn;
    }

    for (final (how, then) in [
      ('laid normally, which keeps a multiply in it', [laidBy(multiply, top)]),
      (
        'laid normally, which a cel laid by a multiply meets nothing in',
        [laidBy(multiply, top), laidBy(multiply, cel)],
      ),
      (
        'passing through, as its cel does, a multiply that reaches BG',
        [laidBy(multiply, top), laidBy(passing, cel), laidBy(passing, a)],
      ),
      ('laid by a multiply', [laidBy(multiply, a)]),
      ('at half', ['UPDATE Layer SET LayerOpacity = 128 WHERE MainId = $a']),
      (
        'in a colour',
        [
          'ALTER TABLE Layer ADD COLUMN DrawColorEnable INTEGER',
          'UPDATE Layer SET DrawColorEnable = 1, DrawColorMainRed = 0, '
              'DrawColorMainGreen = 0, DrawColorMainBlue = ${0xC0C0C0C0} '
              'WHERE MainId = $a',
        ],
      ),
      (
        'clipped to BG',
        [
          'ALTER TABLE Layer ADD COLUMN LayerClip INTEGER',
          'UPDATE Layer SET LayerClip = 1 WHERE MainId = $a',
        ],
      ),
      ('hidden', ['UPDATE Layer SET LayerVisibility = 0 WHERE MainId = $a']),
    ]) {
      testWidgets(how, (tester) async {
        final plain = await shown(tester, ClipCelLayersAs.attachRows, []);
        final inRows = await shown(tester, ClipCelLayersAs.attachRows, then);
        final inCels = await shown(tester, ClipCelLayersAs.innerLayers, then);

        expect(inRows.rgba, isNot(plain.rgba), reason: '⛔전제: it shows');
        expect(inCels.rgba, inRows.rgba);
      });
    }
  });

  /// The door every .clip opens through, whichever way it is handed: the
  /// menu's 「파일 열기」, a drop on the window, a Recent row.
  ///
  /// 🗣️유저 2026-12-31: 「이너레이어 안쓰는사람은 기존이랑 동작 전혀 다른게
  /// 없도록」 → 「클튜파일 열때마다 묻는창이 확실해보이긴해」.
  group('the open door asks where a cel\'s layers come in', () {
    late OpenProjects projects;
    late BuildContext window;

    Future<void> stand(WidgetTester tester) async {
      projects = OpenProjects(
        first: createDefaultProject(),
        openSession: (project) => EditorSessionManager(initialProject: project),
        letGo: (session) => session.dispose(),
      );
      addTearDown(projects.dispose);
      addTearDown(
        () => ClipImportSettings.settings.value = const ClipImportSettings(),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              window = context;
              return const SizedBox();
            },
          ),
        ),
      );
    }

    final asking = find.byKey(const ValueKey<String>('clip-open-window'));
    Finder button(String key) => find.byKey(ValueKey<String>('clip-open-$key'));

    /// [paths] handed to the door, up to the window that asks.
    Future<void> hand(WidgetTester tester, List<String> paths) async {
      unawaited(
        ProjectOpenDoor(projects).openAll(window, [
          for (final path in paths)
            (path: path, folderBookmark: null, placed: false),
        ]),
      );
      await tester.pumpAndSettle();
      expect(asking, findsOneWidget);
    }

    /// Which answer the window stands on.
    String picked(WidgetTester tester) => [
      for (final item
          in tester
              .widget<PillStrip>(
                find.descendant(of: asking, matching: find.byType(PillStrip)),
              )
              .items)
        if (item.selected) item.keyValue,
    ].single;

    /// The attach rows of the project in front, and how many layers its cel
    /// `1` holds.
    ({String rows, int layers}) held() {
      final cut = projects.active.repository
          .requireProject()
          .tracks
          .single
          .cuts
          .first;
      final cel = cut.layers
          .singleWhere(
            (layer) => layer.name == 'A' && layer.kind == LayerKind.animation,
          )
          .frames
          .firstWhere((cel) => cel.name == '1');
      return (
        rows: [
          for (final layer in cut.layers)
            if (layer.attachedToLayerId != null) layer.name,
        ].join(' '),
        layers: cel.layers.layers.length,
      );
    }

    testWidgets('🎯every time, on rows until another is picked and on what was '
        'picked last from then on — Enter opens', (tester) async {
      await stand(tester);
      final path = writeClip();

      await hand(tester, [path]);
      expect(picked(tester), 'clip-open-attachRows');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settleBehindTheWaitWindow(
        tester,
        () => projects.sessions.length == 2,
      );
      expect(held(), (rows: 'A-1', layers: 1));

      await hand(tester, [path]);
      expect(picked(tester), 'clip-open-attachRows');
      await tester.tap(button('innerLayers'));
      await tester.pump();
      await tester.tap(button('submit'));
      await settleBehindTheWaitWindow(
        tester,
        () => projects.sessions.length == 3,
      );
      expect(held(), (rows: '', layers: 2));

      await hand(tester, [path]);
      expect(picked(tester), 'clip-open-innerLayers');
      await tester.tap(button('cancel'));
      await tester.pumpAndSettle();
    });

    testWidgets('🎯several at once are asked of once, for them all', (
      tester,
    ) async {
      await stand(tester);
      final path = writeClip();

      await hand(tester, [path, path]);
      await tester.tap(button('innerLayers'));
      await tester.pump();
      await tester.tap(button('submit'));
      await settleBehindTheWaitWindow(
        tester,
        () => projects.sessions.length == 2,
      );
      expect(held(), (rows: '', layers: 2));
      await settleBehindTheWaitWindow(
        tester,
        () => projects.sessions.length == 3,
      );
      expect(held(), (rows: '', layers: 2));
      expect(asking, findsNothing);
    });

    testWidgets('🎯backed out of, nothing opens and nothing is kept', (
      tester,
    ) async {
      await stand(tester);

      await hand(tester, [writeClip()]);
      await tester.tap(button('innerLayers'));
      await tester.pump();
      await tester.tap(button('cancel'));
      await tester.pumpAndSettle();

      expect(asking, findsNothing);
      expect(projects.sessions, hasLength(1));
      expect(ClipImportSettings.settings.value, const ClipImportSettings());
    });
  });

  testWidgets('🚨the open window\'s Cancel stops the bake after the pictures in '
      'hand, and no tab opens — card clip-import-hangs-on-three-samples: it '
      'went grey and the window stood until the import ended', (tester) async {
    // More than are ever in hand at once (eight): each worker reads its own
    // picture, so as many as there are turns come back together.
    final path = writeClip(piled: 20);
    MemoryBlackBox.reset();
    final projects = OpenProjects(
      first: createDefaultProject(),
      openSession: (project) => EditorSessionManager(initialProject: project),
      letGo: (session) => session.dispose(),
    );
    addTearDown(projects.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => ProjectOpenDoor(projects).open(context, (
                path: path,
                folderBookmark: null,
                placed: false,
              )),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    final told = watchTheBar(tester);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('clip-open-submit')));
    await tester.pump();
    // A local file has no wait to stop, so the first to hear it is the bake.
    await tester.tap(find.byKey(const ValueKey<String>('app-progress-cancel')));
    await pumpPastTheWaitWindow(tester);

    // The bar's first half is the file read; its second the bake
    // (F-608-Q2).
    expect(
      [
        for (final fraction in told)
          if (fraction > 0.5) fraction,
      ],
      allOf(isNotEmpty, hasLength(lessThanOrEqualTo(8))),
      reason: 'the pictures in hand, of 24, then the stop',
    );
    expect(told, contains(0.5), reason: 'the database read whole');
    expect(
      projects.sessions,
      hasLength(1),
      reason: 'the session the bake filled was in no tab, and was dropped',
    );
    expect(
      find.byKey(const ValueKey<String>('clip-import-warnings-notice')),
      findsNothing,
      reason: 'a stop says nothing',
    );
    expect(
      MemoryBlackBox.unfinishedEntry(),
      isNull,
      reason: 'a stop is not a kill',
    );
  });

  /// F-608-Q2 (유저 2026-11-17: 「내려받는중에 퍼센테이지가 조금이라도
  /// 안느는게 문제」).
  test('the read crosses on the road production takes — a worker of its '
      'own — and the bar hears its database come in', () async {
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = true);
    final told = <double>[];

    final read = await readClipProject(
      (path: writeClip(), celLayers: ClipCelLayersAs.attachRows),
      isCancelled: () => false,
      onRead: told.add,
    );

    expect(read, isNotNull);
    expect(told, isNotEmpty);
    expect(told.first, 0);
  });

  /// F-608 (유저 2026-11-23, a Galaxy Tab: 「퍼센테이지도안뜨고」): a .clip
  /// in a document with no filesystem path is copied in before its database
  /// is read, and the copy told the bar nothing.
  test('🎯a .clip from a document is ONE bar — the copy fills its first '
      'half, the database read the rest, and it never runs back', () async {
    final clip = writeClip();
    const uri = 'content://drive/doc/clip';
    ProviderDocuments.remember(
      ProviderDocument(
        uri: uri,
        name: 'Drive.clip',
        length: File(clip).lengthSync(),
      ),
    );
    ProviderDocuments.debugChannel = (method, arguments) async {
      if (method != 'copyDocument') {
        return null;
      }
      File(clip).copySync(arguments['destinationPath']! as String);
      return {'status': 'granted'};
    };
    addTearDown(ProviderDocuments.debugReset);
    final told = <double>[];

    final read = await readClipProject(
      (path: uri, celLayers: ClipCelLayersAs.attachRows),
      isCancelled: () => false,
      onRead: told.add,
    );

    expect(read, isNotNull);
    expectOneBar(told, [0, 0.5]);
    expect(told.last, greaterThan(0.5), reason: 'the database came in too');
  });

  test('a picture lands where it stands on the canvas', () async {
    final opened = await openedClip(writeClip());
    final session = opened!.session;
    addTearDown(session.dispose);
    final cut = session.repository.requireProject().tracks.single.cuts.first;
    final base = cut.layers.singleWhere(
      (layer) => layer.name == 'A' && layer.kind == LayerKind.animation,
    );
    final cel2 = base.frames.firstWhere((cel) => cel.name == '2').id;
    final surface = session.renderCaches.brushFrameStore.bakedSurfaceOrNull(
      session.brushFrameKeyForCut(cut, base.id, PictureId.first(cel2)),
    )!;

    // BG stands at (120, 50): its 10 × 10 square of ink, 120 … 129 across,
    // reaches over the first tile's edge at 128 into the second column, and
    // stays in the first row.
    final bg = cut.layers.singleWhere((layer) => layer.name == 'BG');
    final bgSurface = session.renderCaches.brushFrameStore.bakedSurfaceOrNull(
      session.brushFrameKeyForCut(
        cut,
        bg.id,
        PictureId.first(bg.frames.single.id),
      ),
    )!;
    expect(
      {for (final coord in bgSurface.tiles.keys) (coord.x, coord.y)},
      {(0, 0), (1, 0)},
    );

    // Cel 「2」 stands at (20, 30): its 8 × 8 square covers 20 … 27, 30 … 37,
    // inside the first tile.
    final tile = surface.tiles.values.single;
    int alphaAt(int x, int y) => tile.pixels[(y * 128 + x) * 4 + 3];
    expect(alphaAt(20, 30), 255);
    expect(alphaAt(27, 37), 255);
    expect(alphaAt(19, 30), 0);
    expect(alphaAt(28, 38), 0);
  });

  // Card opening-a-clip-stalls-the-ui-at-its-two-ends: the worker that
  // decodes a picture reads it, into memory of the process's allocator —
  // no list the collector is told of, here or there.
  test('🚨each picture is read where it is decoded, and what was read is '
      'given back', () async {
    final clip = writeClip();
    final lengths = {
      for (final place in ClipContainer.at(clip).externals.values)
        place.length,
    };
    final before = {
      for (final length in lengths)
        length: (
          laid: TileBlocks.debugLaid(length),
          held: TileBlocks.debugHeld(length),
        ),
    };

    final opened = await openedClip(clip);
    addTearDown(opened!.session.dispose);

    final read = [
      for (final length in lengths)
        if (TileBlocks.debugLaid(length) > before[length]!.laid) length,
    ];
    expect(read, isNotEmpty, reason: 'the pictures\' blocks');
    for (final length in read) {
      expect(TileBlocks.debugHeld(length), before[length]!.held);
    }
  });

  // Card the-app-halts-for-two-seconds-just-after-the-pen-is-down: a file in
  // the cloud comes down inside a read, and the isolate that reads at once
  // stands for it.
  test('the file is read at once by workers alone', () async {
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = true);
    final clip = writeClip();
    final here = <String>[];
    AppFile.debugWaitsHere = here.add;
    addTearDown(() => AppFile.debugWaitsHere = null);
    ClipContainer.at(clip);
    expect(here, contains(clip), reason: 'premise: this isolate is heard');

    here.clear();
    final opened = await openedClip(clip);
    addTearDown(opened!.session.dispose);
    expect(here, isNot(contains(clip)));
  });

  test('a picture with no ink leaves its cel as one never drawn on — '
      'nothing baked, and no picture of it kept for the screen', () async {
    final opened = await openedClip(writeClip(clearBg: true));
    final session = opened!.session;
    addTearDown(session.dispose);
    final cut = session.repository.requireProject().tracks.single.cuts.first;
    final bg = cut.layers.singleWhere((layer) => layer.name == 'BG');
    final key = session.brushFrameKeyForCut(
      cut,
      bg.id,
      PictureId.first(bg.frames.single.id),
    );
    final store = session.renderCaches.brushFrameStore;

    expect(store.bakedSurfaceOrNull(key), isNull);
    expect(
      store.displayCacheOrNull(key),
      isNull,
      reason: 'the store drops an empty picture it is given, but keeps the '
          'screen\'s copy of it — so an empty one is never given',
    );
  });

  // 🗣️clip-cels-cut-at-the-canvas-Q1 (유저 2026-11-17): 「벽까지 담는다 —
  // 앱의 다른 셀과 같은 자리」.
  test('🎯a picture past the paper is kept on the pasteboard, as the app\'s '
      'other cels are', () async {
    // BG stands at (-30, 50): its 10 × 10 square of ink, -30 … -21 across,
    // lies wholly left of the paper.
    final opened = await openedClip(writeClip(bgAt: (-30, 50)));
    final session = opened!.session;
    addTearDown(session.dispose);
    final cut = session.repository.requireProject().tracks.single.cuts.first;
    final bg = cut.layers.singleWhere((layer) => layer.name == 'BG');
    final store = session.renderCaches.brushFrameStore;
    final surface = store.bakedSurfaceOrNull(
      session.brushFrameKeyForCut(
        cut,
        bg.id,
        PictureId.first(bg.frames.single.id),
      ),
    )!;

    expect(store.pasteboardReach, PasteboardReach.whole);
    expect(surface.tiles.keys, [TileCoord(x: -1, y: 0)]);
    // The tile left of the paper: its column 128 + x is the canvas's x.
    int alphaAt(int x, int y) =>
        surface.tiles.values.single.pixels[(y * 128 + 128 + x) * 4 + 3];
    expect(alphaAt(-30, 50), 255);
    expect(alphaAt(-21, 59), 255);
    expect(alphaAt(-31, 50), 0);
  });

  test('what cannot be drawn is said by where its drawing lands — a grey '
      'layer, a picture its transform doubles, blocks the file does not '
      'hold', () async {
    final opened = await openedClip(writeClip(troubled: true));
    final session = opened!.session;
    addTearDown(session.dispose);

    expect(
      [
        for (final warning in opened.warnings)
          (warning.key, namedIn(warning)),
      ],
      unorderedEquals([
        ('clipCelLayers', 'A'),
        ('clipNotColour', drawingPlaceIn(session, 'grey')),
        ('clipTransform', drawingPlaceIn(session, 'scan')),
        ('celUnreadable', drawingPlaceIn(session, 'lost')),
      ]),
    );
    final cut = session.repository.requireProject().tracks.single.cuts.first;
    final scan = cut.layers.singleWhere((layer) => layer.name == 'scan');
    expect(
      inked(session, cut, scan.id, scan.frames.single.id),
      2 * 2,
      reason: 'the doubled picture still lands, at its move',
    );
  });

  test('🎯a layer\'s mask that is on is baked into its picture where the '
      'mask stands — and nothing said (보드 the-clip-import-leaves-masks-and-'
      'locks-unsaid)', () async {
    final opened = await openedClip(writeClip(masked: _Masked.held));
    final session = opened!.session;
    addTearDown(session.dispose);

    expect([for (final warning in opened.warnings) warning.key], [
      'clipCelLayers',
    ]);
    final cut = session.repository.requireProject().tracks.single.cuts.first;
    final bg = cut.layers.singleWhere((layer) => layer.name == 'BG');
    expect(
      inked(session, cut, bg.id, bg.frames.single.id),
      5 * 10,
      reason: 'its square 120 … 129 across, the mask over 125 … — five '
          'columns left of it',
    );
  });

  test('a mask whose blocks the file does not hold is said, and the picture '
      'comes in whole', () async {
    final opened = await openedClip(writeClip(masked: _Masked.lost));
    final session = opened!.session;
    addTearDown(session.dispose);

    expect(
      [
        for (final warning in opened.warnings)
          (warning.key, namedIn(warning)),
      ],
      unorderedEquals([
        ('clipCelLayers', 'A'),
        ('layerMaskNotApplied', drawingPlaceIn(session, 'BG')),
      ]),
    );
    final cut = session.repository.requireProject().tracks.single.cuts.first;
    final bg = cut.layers.singleWhere((layer) => layer.name == 'BG');
    expect(inked(session, cut, bg.id, bg.frames.single.id), 10 * 10);
  });

  test('F-370: the paper under every row opens as the project\'s '
      'paper', () async {
    final opened = await openedClip(writeClip(papered: true));
    final session = opened!.session;
    addTearDown(session.dispose);

    expect(
      session.repository.requireProject().background,
      const ProjectBackground.color(0xFF204060),
    );
  });

  test('F-370-Q2: a file with no paper opens with none — its sheet open, '
      'as CLIP STUDIO shows it', () async {
    final opened = await openedClip(writeClip());
    final session = opened!.session;
    addTearDown(session.dispose);

    final paper = session.repository.requireProject().background;
    expect(paper.none, isTrue);
    expect(paper.paintedArgb, 0x00000000, reason: 'nothing paints for it');
  });

  test('🎯a vector layer is drawn from its strokes, where its offset puts '
      'them — the render it keeps without blocks is not refused for it '
      '(6-1 item 8: 「벡터 레이어는 래스터로 그려 넣는다」)', () async {
    final opened = await openedClip(writeClip(strokes: _Strokes.held));
    final session = opened!.session;
    addTearDown(session.dispose);

    expect(
      [
        for (final warning in opened.warnings)
          (warning.key, namedIn(warning)),
      ],
      unorderedEquals([
        ('clipCelLayers', 'A'),
        ('clipVector', 'lines'),
        ('clipVectorUnread', drawingPlaceIn(session, 'lines')),
      ]),
      reason: 'drawn with a round pen is said, and the record it does not '
          'draw; 「could not be read」 is not',
    );
    final cut = session.repository.requireProject().tracks.single.cuts.first;
    final lines = cut.layers.singleWhere((layer) => layer.name == 'lines');
    final surface = session.renderCaches.brushFrameStore.bakedSurfaceOrNull(
      session.brushFrameKeyForCut(
        cut,
        lines.id,
        PictureId.first(lines.frames.single.id),
      ),
    )!;
    final tile = surface.tiles.values.single;
    int alphaAt(int x, int y) => tile.pixels[(y * 128 + x) * 4 + 3];
    // Stored 0 … 40 across at row 10, moved by (30, 40): 30 … 70 at row 50.
    expect(alphaAt(50, 49), closeTo(255, 1));
    expect(alphaAt(50, 45), 0, reason: 'six across, not more');
    expect(alphaAt(20, 9), 0, reason: 'not where it is stored');
  });

  test('strokes the file does not hold are said by where the drawing '
      'lands, and the layer stays, empty', () async {
    final opened = await openedClip(writeClip(strokes: _Strokes.lost));
    final session = opened!.session;
    addTearDown(session.dispose);

    expect(
      [
        for (final warning in opened.warnings)
          (warning.key, namedIn(warning)),
      ],
      unorderedEquals([
        ('clipCelLayers', 'A'),
        ('clipVector', 'lines'),
        ('celUnreadable', drawingPlaceIn(session, 'lines')),
      ]),
    );
    final cut = session.repository.requireProject().tracks.single.cuts.first;
    final lines = cut.layers.singleWhere((layer) => layer.name == 'lines');
    expect(inked(session, cut, lines.id, lines.frames.single.id), 0);
  });

  test('strokes that would not read are said by where the drawing lands, '
      'and the layer stays, empty — the rest of the file comes in', () async {
    final opened = await openedClip(writeClip(strokes: _Strokes.cut));
    final session = opened!.session;
    addTearDown(session.dispose);

    expect(
      [
        for (final warning in opened.warnings)
          (warning.key, namedIn(warning)),
      ],
      unorderedEquals([
        ('clipCelLayers', 'A'),
        ('clipVector', 'lines'),
        ('celUnreadable', drawingPlaceIn(session, 'lines')),
      ]),
    );
    final cut = session.repository.requireProject().tracks.single.cuts.first;
    final lines = cut.layers.singleWhere((layer) => layer.name == 'lines');
    expect(inked(session, cut, lines.id, lines.frames.single.id), 0);
  });

  test('a vector layer with no stroke is an empty picture — not one 「that '
      'could not be read」 for the render it keeps without blocks', () async {
    final opened = await openedClip(writeClip(strokes: _Strokes.none));
    final session = opened!.session;
    addTearDown(session.dispose);

    expect(
      [
        for (final warning in opened.warnings)
          (warning.key, namedIn(warning)),
      ],
      unorderedEquals([('clipCelLayers', 'A'), ('clipVector', 'lines')]),
    );
    final cut = session.repository.requireProject().tracks.single.cuts.first;
    final lines = cut.layers.singleWhere((layer) => layer.name == 'lines');
    expect(inked(session, cut, lines.id, lines.frames.single.id), 0);
  });

  test('🎯a sound the file holds comes in CARRIED — on the track\'s SE row, '
      'its bytes the project\'s, the copy taken out gone, nothing to undo '
      '(유저 10-09: 「소리도 가져오게 못하나? 단일파일안에있을거아냐」)', () async {
    const uuidVoice = '99990000-aaaa-bbbb-cccc-ddddeeeeffff';
    const object = 'aaaa1111-2222-3333-4444-555566667777';
    const bank = 'bbbb1111-2222-3333-4444-555566667777';
    final mp3 = [0x49, 0x44, 0x33, 4, 0, 0, 0, 0, 0, 0, 1, 2, 3];
    final database = clipDatabaseBytes(temp, (db) {
      db
        ..execute(clipSchema)
        ..execute('ALTER TABLE Layer ADD COLUMN AudioLayer INTEGER')
        ..execute('ALTER TABLE Layer ADD COLUMN FirstLayerObject INTEGER')
        ..execute(
          'CREATE TABLE LayerObject(_PW_ID INTEGER PRIMARY KEY, '
          'MainId INTEGER, LayerId INTEGER, ObjectUuid TEXT, '
          'BankItemUuid TEXT, ObjectName TEXT, ObjectNext INTEGER)',
        )
        ..execute(
          'CREATE TABLE CanvasItem(_PW_ID INTEGER PRIMARY KEY, '
          'MainId INTEGER, ItemUuid TEXT, ItemType TEXT, '
          'ItemFileExtension TEXT, ItemBinaryMainIndex INTEGER)',
        )
        ..execute(
          'CREATE TABLE CanvasItemBinary(_PW_ID INTEGER PRIMARY KEY, '
          'MainId INTEGER, ItemBinaryData TEXT)',
        )
        ..execute(
          'INSERT INTO Canvas(MainId, CanvasWidth, CanvasHeight, '
          'CanvasRootFolder) VALUES (1, 64, 32, 1)',
        )
        ..execute(
          'INSERT INTO Layer(MainId, LayerName, LayerType, LayerFolder, '
          "LayerFirstChildIndex) VALUES (1, '', 256, 1, 2)",
        )
        ..execute(
          'INSERT INTO Layer(MainId, LayerName, LayerType, LayerFolder, '
          'LayerVisibility, LayerUuid, AudioLayer, FirstLayerObject) '
          "VALUES (2, 'voice', 8720, 0, 1, '$uuidVoice', 1, 10)",
        )
        ..execute(
          'INSERT INTO LayerObject(MainId, LayerId, ObjectUuid, '
          'BankItemUuid, ObjectName, ObjectNext) '
          "VALUES (10, 2, '$object', '$bank', 'take.mp3', 0)",
        )
        ..execute(
          'INSERT INTO CanvasItem(MainId, ItemUuid, ItemType, '
          'ItemFileExtension, ItemBinaryMainIndex) '
          "VALUES (20, '$bank', 'Audio', 'mp3', 30)",
        )
        ..execute(
          'INSERT INTO CanvasItemBinary(MainId, ItemBinaryData) '
          "VALUES (30, '${externalId(5)}')",
        )
        ..execute('''
          INSERT INTO AnimationCutBank(MainId, FirstTimeLine, CurrentIndex)
            VALUES (1, 40, 0);
          INSERT INTO TimeLine(MainId, NextTimeLine, TimeLineName, FrameRate,
            StartFrame, EndFrame, FirstTrack) VALUES
            (40, 0, 'one', 24.0, 0, 48, 50);
        ''');
      final track = db.prepare(
        'INSERT INTO Track(MainId, TrackNextIndex, TrackKind, '
        'LayerUuidWithTrack, TrackActionMixer2) VALUES (?, ?, ?, ?, ?)',
      );
      track
        ..execute([50, 0, 4001, clipUuidBytes(uuidVoice), externalId(6)])
        ..close();
    });
    final path = '${temp.path}${Platform.pathSeparator}voiced.clip';
    File(path).writeAsBytesSync(
      clipFileBytes(
        database: database,
        externals: {
          externalId(5): mp3,
          // The sound from the clip's head, its own speed, at its level.
          externalId(6): trackDataBytes(
            cmtDocumentBytes(
              clipTrackSpec([
                CmtSpec(
                  'ActionNodeClip',
                  'null',
                  children: [
                    ...clipNodeSpec(time: [0, 120], motion: [0, 120]).children,
                    const CmtSpec(
                      'AnimInfo',
                      'null',
                      children: [
                        CmtSpec(
                          'Param',
                          'Int32',
                          value: 3,
                          attributes: {'Name': 'AudioPlayer', 'Tag': object},
                        ),
                        CmtSpec(
                          'Param',
                          'Double',
                          value: 100,
                          attributes: {'Name': 'AudioVolume'},
                        ),
                      ],
                    ),
                  ],
                ),
              ]),
            ),
          ),
        },
      ),
    );

    File(path).setLastModifiedSync(DateTime(2026, 9, 2, 8, 15));

    final opened = await openedClip(path);
    final session = opened!.session;
    addTearDown(session.dispose);

    final project = session.repository.requireProject();
    // A track keeps two SE rows at least; the sound's is the one it plays on.
    final row = project.tracks.single.seLayers.singleWhere(
      (layer) => layer.audioClips.isNotEmpty,
    );
    final clip = row.audioClips.single;
    expect(clip.filePath, endsWith('/take.mp3'), reason: 'called as it was');
    expect((clip.offsetFrames, clip.gain), (0, 1.0));
    final asset = session.mediaPool.mediaAssets.singleWhere(
      (asset) => asset.path == clip.filePath,
    );
    expect(asset.carriedAs, isNotNull, reason: 'carried, as a recording is');
    expect(
      (asset.sourcePath, asset.carriedAs!.modified),
      (path, DateTime(2026, 9, 2, 8, 15)),
      reason: 'taken out of the .clip, with its date — not the moment the '
          'copy was taken out (F-589)',
    );
    expect(session.projectFile.projectHoldsMediaBytes(clip.filePath), isTrue);
    expect(
      File(clip.filePath).existsSync(),
      isFalse,
      reason: 'the copy taken out goes once the project holds its bytes',
    );
    expect(session.historyManager.canUndo, isFalse, reason: 'not an edit');
    expect(
      [for (final warning in opened.warnings) warning.key],
      isNot(contains('clipSound')),
    );
  });

  test('🎯a 2D camera folder\'s move is its folder\'s transform — its keys '
      'where the pan needs them — and the cut\'s camera the frame it shoots, '
      'still (유저 10-13: 「카메라폴더는 그냥 폴더에 트랜스폼 움직이는걸로 … '
      '이름은 카메라폴더 이름 그대로」)', () async {
    const uuidCamera = '22223333-4444-5555-6666-777788889999';
    // At rest on the shooting frame: the frame's own size, its centre
    // (100, 50) placed on the frame's centre (320, 180).
    final rest = ByteData(184)
      ..setFloat64(40, 1)
      ..setFloat64(48, 1)
      ..setFloat64(64, 320)
      ..setFloat64(72, 180)
      ..setFloat64(80, 100)
      ..setFloat64(88, 50);
    final database = clipDatabaseBytes(temp, (db) {
      db
        ..execute(clipSchema)
        ..execute(
          'ALTER TABLE Layer ADD COLUMN Camera2DResizableImageInfo BLOB',
        )
        ..execute(
          'INSERT INTO Canvas(MainId, CanvasWidth, CanvasHeight, '
          'CanvasRootFolder, CropFrameInnerWidth, CropFrameInnerHeight, '
          'CropFrameCropOffsetX, CropFrameCropOffsetY, '
          'CropFrameInnerOffsetX, CropFrameInnerOffsetY) '
          'VALUES (1, 640, 360, 1, 200, 100, 0, 0, 0, 0)',
        )
        ..execute(
          'INSERT INTO Layer(MainId, LayerName, LayerType, LayerFolder, '
          "LayerFirstChildIndex) VALUES (1, '', 256, 1, 2)",
        )
        ..execute('''
          INSERT INTO AnimationCutBank(MainId, FirstTimeLine, CurrentIndex)
            VALUES (1, 40, 0);
          INSERT INTO TimeLine(MainId, NextTimeLine, TimeLineName, FrameRate,
            StartFrame, EndFrame, FirstTrack) VALUES
            (40, 0, 'one', 24.0, 0, 12, 50);
        ''');
      db.prepare(
          'INSERT INTO Layer(MainId, LayerName, LayerType, LayerFolder, '
          'LayerVisibility, LayerUuid, LayerFirstChildIndex, '
          'Camera2DResizableImageInfo) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        )
        ..execute([
          2,
          'camera',
          512,
          1,
          1,
          uuidCamera,
          0,
          rest.buffer.asUint8List(),
        ])
        ..close();
      db.prepare(
          'INSERT INTO Track(MainId, TrackNextIndex, TrackKind, '
          'LayerUuidWithTrack, TrackActionMixer2) VALUES (?, ?, ?, ?, ?)',
        )
        ..execute([50, 0, 2005, clipUuidBytes(uuidCamera), externalId(6)])
        ..close();
    });
    final path = '${temp.path}${Platform.pathSeparator}panned.clip';
    File(path).writeAsBytesSync(
      clipFileBytes(
        database: database,
        externals: {
          // Ticks at 60 a second on 24 fps: the clip is frames 0 … 12, and
          // tick 27.5 frame 11. Across from x 100 to 210; the rest held.
          externalId(6): trackDataBytes(
            cmtDocumentBytes(
              clipTrackSpec([
                const CmtSpec(
                  'ActionNodeClip',
                  'null',
                  children: [
                    CmtSpec(
                      'TimeClip',
                      'null',
                      children: [
                        CmtSpec('Start', 'Double', value: 0),
                        CmtSpec('End', 'Double', value: 30),
                        CmtSpec('Rate', 'Double', value: 60),
                      ],
                    ),
                    CmtSpec(
                      'MotionClip',
                      'null',
                      children: [
                        CmtSpec('Start', 'Double', value: 0),
                        CmtSpec('End', 'Double', value: 30),
                      ],
                    ),
                    CmtSpec(
                      'AnimInfo',
                      'null',
                      children: [
                        CmtSpec(
                          'FCurve',
                          'null',
                          attributes: {'Type': 'ImagePosition', 'Axis': 'X'},
                          children: [
                            CmtSpec('Frame', 'Double[]', value: [0, 27.5]),
                            CmtSpec('Value', 'Double[]', value: [100, 210]),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ]),
            ),
          ),
        },
      ),
    );

    final opened = await openedClip(path);
    final session = opened!.session;
    addTearDown(session.dispose);

    final project = session.repository.requireProject();
    expect(
      (project.cameraSize.width, project.cameraSize.height),
      (200, 100),
      reason: 'the frame it shoots is the project\'s camera',
    );
    final cut = project.tracks.single.cuts.single;
    expect(
      [
        for (final MapEntry(key: frame, value: pose)
            in cut.camera.keyframes.entries)
          (frame, pose.center),
      ],
      [(0, CanvasPoint(x: 320, y: 180))],
      reason: 'CLIP STUDIO\'s own camera does not move',
    );
    final folder = cut.layers.singleWhere((layer) => layer.name == 'camera');
    expect(folder.kind, LayerKind.folder);
    final transform = folder.transformTrack;
    expect(
      {
        for (final MapEntry(key: frame, value: key)
            in transform.anchorPoint.keys.entries)
          frame: key.value,
      },
      {0: CanvasPoint(x: 100, y: 180), 11: CanvasPoint(x: 210, y: 180)},
      reason: 'a pan: its ends, on the point the camera stands at',
    );
    expect(
      transform.position.keys.values.single.value,
      CanvasPoint(x: 320, y: 180),
      reason: 'the frame\'s point its pivot is',
    );
  });

  test('a file that is not a CLIP STUDIO file is not one', () async {
    final path = '${temp.path}${Platform.pathSeparator}not.clip';
    File(path).writeAsStringSync('nothing in particular');

    expect(await openedClip(path), isNull);
  });
}

/// What the vector layer of [writeClip] holds: its strokes, strokes the file
/// does not hold, strokes whose last record is cut short, or none at all.
enum _Strokes { held, lost, cut, none }

/// Whether the file of [writeClip] holds the blocks of BG's mask.
enum _Masked { held, lost }
