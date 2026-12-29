import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/cels_a_step_names.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pixel_verb_settings.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/canvas_selection.dart'
    show CanvasSelectionShape;
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/cel_pixel_overwrite.dart' show CelPixelVerb;
import 'package:anicel/src/services/commands/cel_pixel_overwrite_command.dart';

void main() {
  const canvasSize = CanvasSize(width: 8, height: 8);
  const tileSize = 4;

  BrushFrameKey key(String frameId) => BrushFrameKey(
    projectId: const ProjectId('project'),
    trackId: const TrackId('track'),
    cutId: const CutId('cut'),
    layerId: const LayerId('layer'),
    pictureId: PictureId.first(FrameId(frameId)),
  );

  BrushFrameEditingCoordinator coordinator() => BrushFrameEditingCoordinator(
    initialFrameKey: key('frame-a'),
    frameStore: BrushFrameStore(),
    sessionStore: BrushFrameEditSessionStore(
      canvasSize: canvasSize,
      tileSize: tileSize,
    ),
    historyPolicy: const BrushHistoryPolicy(
      retainedSessionLimit: 4,
    ),
  );

  /// Paints [rgba] over every pixel of the cel's top-left tile.
  void seed(
    BrushFrameEditingCoordinator target,
    BrushFrameKey frameKey,
    List<int> rgba,
  ) {
    final bytes = Uint8List(tileSize * tileSize * 4);
    for (var pixel = 0; pixel < tileSize * tileSize; pixel += 1) {
      bytes.setRange(pixel * 4, pixel * 4 + 4, rgba);
    }
    target.restoreSurfaceSnapshot(
      frameKey,
      BitmapSurface(
        canvasSize: canvasSize,
        tileSize: tileSize,
        tiles: {
          TileCoord(x: 0, y: 0): BitmapTile(
            size: tileSize,
            pixels: bytes,
          ),
        },
      ),
    );
  }

  List<int> pixelAt(
    BrushFrameEditingCoordinator target,
    BrushFrameKey frameKey,
    int x,
    int y,
  ) {
    final surface = target.currentSurfaceOf(frameKey);
    final tile = surface.tileAt(TileCoord(x: x ~/ tileSize, y: y ~/ tileSize));
    if (tile == null) {
      return const [0, 0, 0, 0];
    }
    final offset = ((y % tileSize) * tileSize + (x % tileSize)) * 4;
    return tile.readPixels(
      (_, view) => List<int>.from(view.sublist(offset, offset + 4)),
    );
  }

  CanvasSelectionRegion rect(double l, double t, double r, double b) =>
      CanvasSelectionRegion.shape(
        CanvasSelectionShape([
          CanvasPoint(x: l, y: t),
          CanvasPoint(x: r, y: t),
          CanvasPoint(x: r, y: b),
          CanvasPoint(x: l, y: b),
        ]),
      );

  test('one step recolours every named cel and one undo brings them back', () {
    final target = coordinator();
    final cels = [key('frame-a'), key('frame-b'), key('frame-c')];
    for (final cel in cels) {
      seed(target, cel, [0, 0, 0, 255]);
    }

    final command = CelPixelOverwriteCommand.replaceColour(
      coordinator: target,
      targets: [for (final cel in cels) CelPixelTarget(key: cel)],
      argb: 0xFFCC2200,
    );

    command.execute();
    for (final cel in cels) {
      expect(pixelAt(target, cel, 1, 1), [0xCC, 0x22, 0x00, 255]);
    }

    command.undo();
    for (final cel in cels) {
      expect(pixelAt(target, cel, 1, 1), [0, 0, 0, 255]);
    }
  });

  // 🗣️-Q4 a (유저 2026-12-18: 「초기화는 그 셀 기록을 끊음」).
  test('names to the history the cels its run changed — not one it left '
      'alone', () {
    final target = coordinator();
    final drawn = key('frame-a');
    final empty = key('frame-b');
    seed(target, drawn, [0, 0, 0, 255]);
    final command = CelPixelOverwriteCommand.replaceColour(
      coordinator: target,
      targets: [CelPixelTarget(key: drawn), CelPixelTarget(key: empty)],
      argb: 0xFFCC2200,
    )..execute();

    expect(celsItNames(command), {drawn});
    expect(celsItNames(command), celsItsFirstReadNames(command, undo: true));
  });

  test('flat cels make the whole step cost a few bytes', () {
    final target = coordinator();
    final cels = [key('frame-a'), key('frame-b'), key('frame-c')];
    for (final cel in cels) {
      seed(target, cel, [0, 0, 0, 255]);
    }

    final command = CelPixelOverwriteCommand.replaceColour(
      coordinator: target,
      targets: [for (final cel in cels) CelPixelTarget(key: cel)],
      argb: 0xFFCC2200,
    );
    command.execute();

    // Three bytes per cel — the point of the recipe. A surface-snapshot
    // undo would have retained three whole tiles, twice over.
    expect(command.estimatedRetainedBytes(undone: false), 9);
  });

  test('a cel with nothing under the region is left alone', () {
    final target = coordinator();
    final drawn = key('frame-a');
    final empty = key('frame-b');
    seed(target, drawn, [0, 0, 0, 255]);

    final command = CelPixelOverwriteCommand.replaceColour(
      coordinator: target,
      targets: [CelPixelTarget(key: drawn), CelPixelTarget(key: empty)],
      argb: 0xFF00FF00,
    );
    command.execute();

    expect(pixelAt(target, drawn, 0, 0), [0, 255, 0, 255]);
    // Only the drawn cel is in the payload.
    expect(command.estimatedRetainedBytes(undone: false), 3);
    expect(target.currentSurfaceOf(empty).tiles, isEmpty);
  });

  test('a region confines the pass to the pixels it covers', () {
    final target = coordinator();
    final cel = key('frame-a');
    seed(target, cel, [0, 0, 0, 255]);

    CelPixelOverwriteCommand.replaceColour(
      coordinator: target,
      targets: [CelPixelTarget(key: cel, region: rect(0, 0, 2, 2))],
      argb: 0xFFFF0000,
    ).execute();

    expect(pixelAt(target, cel, 0, 0), [255, 0, 0, 255]);
    expect(pixelAt(target, cel, 1, 1), [255, 0, 0, 255]);
    expect(pixelAt(target, cel, 3, 3), [0, 0, 0, 255]);
  });

  test('redo re-runs the pass instead of restoring a stored surface', () {
    final target = coordinator();
    final cel = key('frame-a');
    seed(target, cel, [10, 20, 30, 255]);

    final command = CelPixelOverwriteCommand.replaceColour(
      coordinator: target,
      targets: [CelPixelTarget(key: cel)],
      argb: 0xFF010203,
    );

    command.execute();
    command.undo();
    command.execute();
    expect(pixelAt(target, cel, 2, 2), [1, 2, 3, 255]);

    command.undo();
    expect(pixelAt(target, cel, 2, 2), [10, 20, 30, 255]);
  });

  test('undo uses the region the pass ran with, not the live selection', () {
    final target = coordinator();
    final cel = key('frame-a');
    seed(target, cel, [0, 0, 0, 255]);

    final command = CelPixelOverwriteCommand.replaceColour(
      coordinator: target,
      targets: [CelPixelTarget(key: cel, region: rect(0, 0, 2, 2))],
      argb: 0xFFFF0000,
    );
    command.execute();
    command.undo();

    // The frozen region is why this holds: the command carries its own
    // copy, so nothing the user selects afterwards can move it.
    expect(pixelAt(target, cel, 0, 0), [0, 0, 0, 255]);
    expect(pixelAt(target, cel, 3, 3), [0, 0, 0, 255]);
  });

  test('clearing pixels keeps the colour bytes and undoes exactly', () {
    final target = coordinator();
    final cel = key('frame-a');
    seed(target, cel, [10, 20, 30, 200]);

    final command = CelPixelOverwriteCommand.clearPixels(
      coordinator: target,
      targets: [CelPixelTarget(key: cel)],
    );

    command.execute();
    expect(pixelAt(target, cel, 1, 1), [10, 20, 30, 0]);

    command.undo();
    expect(pixelAt(target, cel, 1, 1), [10, 20, 30, 200]);
  });

  test('the same physical cel named twice is acted on once', () {
    final target = coordinator();
    final cel = key('frame-a');
    seed(target, cel, [0, 0, 0, 255]);

    final command = CelPixelOverwriteCommand.replaceColour(
      coordinator: target,
      targets: [CelPixelTarget(key: cel), CelPixelTarget(key: cel)],
      argb: 0xFF112233,
    );
    command.execute();
    command.undo();

    // A second pass would have recorded 0x112233 as "the original" and
    // undo would have stopped there.
    expect(pixelAt(target, cel, 1, 1), [0, 0, 0, 255]);
    expect(command.estimatedRetainedBytes(undone: false), 3);
  });

  /// 🗣️I-13 — what the colour edit list's knobs hold reaches the step
  /// through [CelPixelOverwriteCommand.forVerb], the one place a verb
  /// becomes what the pass runs with.
  group('the knobs the list turns (I-13)', () {
    CelPixelOverwriteCommand ran(
      BrushFrameEditingCoordinator target,
      List<BrushFrameKey> cels,
      CelPixelVerb verb,
      PixelVerbSettings settings,
    ) => CelPixelOverwriteCommand.forVerb(
      coordinator: target,
      targets: [for (final cel in cels) CelPixelTarget(key: cel)],
      verb: verb,
      argb: 0xFF000000,
      settings: settings,
    )..execute();

    test('2치화 cuts at its knob: at or over it opaque, under it empty, the '
        'colour kept — and one undo brings the soft edges back', () {
      final target = coordinator();
      final under = key('frame-a');
      final over = key('frame-b');
      seed(target, under, [10, 20, 30, 127]);
      seed(target, over, [10, 20, 30, 128]);

      final command = ran(
        target,
        [under, over],
        CelPixelVerb.binarize,
        const PixelVerbSettings(binarizeThreshold: 128),
      );
      expect(pixelAt(target, under, 1, 1), [10, 20, 30, 0]);
      expect(pixelAt(target, over, 1, 1), [10, 20, 30, 255]);

      command.undo();
      expect(pixelAt(target, under, 1, 1), [10, 20, 30, 127]);
      expect(pixelAt(target, over, 1, 1), [10, 20, 30, 128]);
    });

    test('the cut is the knob\'s, to the byte: at 127 the alpha one under '
        'half goes the other way', () {
      final target = coordinator();
      final cel = key('frame-a');
      seed(target, cel, [10, 20, 30, 127]);

      ran(
        target,
        [cel],
        CelPixelVerb.binarize,
        const PixelVerbSettings(binarizeThreshold: 127),
      );
      expect(pixelAt(target, cel, 1, 1), [10, 20, 30, 255]);
    });

    test('색 삭제 reaches as far as ITS knob, to the byte, and 색 유지 by its '
        'own', () {
      final target = coordinator();
      final cel = key('frame-a');
      // Two off black in every channel.
      seed(target, cel, [2, 2, 2, 255]);

      ran(target, [cel], CelPixelVerb.deleteColour, const PixelVerbSettings());
      expect(
        pixelAt(target, cel, 1, 1)[3],
        255,
        reason: 'at 0 — the row before it had a knob — two off is not the '
            'colour',
      );
      ran(
        target,
        [cel],
        CelPixelVerb.deleteColour,
        const PixelVerbSettings(deleteColourTolerance: 1),
      );
      expect(pixelAt(target, cel, 1, 1)[3], 255, reason: 'nor at 1');

      final reached = ran(
        target,
        [cel],
        CelPixelVerb.deleteColour,
        const PixelVerbSettings(deleteColourTolerance: 2),
      );
      expect(pixelAt(target, cel, 1, 1)[3], 0, reason: 'at 2 it is');
      reached.undo();

      final keptByTheOther = ran(
        target,
        [cel],
        CelPixelVerb.keepColour,
        const PixelVerbSettings(deleteColourTolerance: 2),
      );
      expect(
        pixelAt(target, cel, 1, 1)[3],
        0,
        reason: '⛔색 삭제\'s reach is not 색 유지\'s: at its own 0 the pixel '
            'is not the colour, so it is not kept',
      );
      keptByTheOther.undo();

      ran(
        target,
        [cel],
        CelPixelVerb.keepColour,
        const PixelVerbSettings(keepColourTolerance: 2),
      );
      expect(pixelAt(target, cel, 1, 1)[3], 255);
    });
  });

  // 🗣️I-164 (유저 2026-11-05): the colour edit list's preview — 「누르면
  // 프리뷰로 보임」.
  test('the preview is the press\'s own pass: the bytes execute lands, on '
      'every cel it would touch, written on none', () {
    final target = coordinator();
    final under = key('frame-a');
    final empty = key('frame-b');
    final over = key('frame-c');
    seed(target, under, [10, 20, 30, 100]);
    seed(target, over, [10, 20, 30, 200]);
    final command = CelPixelOverwriteCommand.forVerb(
      coordinator: target,
      targets: [
        for (final cel in [under, empty, over]) CelPixelTarget(key: cel),
      ],
      verb: CelPixelVerb.binarize,
      argb: 0xFF000000,
      settings: const PixelVerbSettings(binarizeThreshold: 128),
    );

    final shown = command.preview();

    expect(
      shown.keys,
      {under, over},
      reason: 'a cel the pass would not touch is not shown as touched',
    );
    expect(pixelAt(target, under, 1, 1), [10, 20, 30, 100], reason: 'no write');
    List<int> shownAt(BrushFrameKey cel) {
      final tile = shown[cel]!.tileAt(TileCoord(x: 0, y: 0))!;
      return tile.readPixels((_, view) => List<int>.from(view.sublist(20, 24)));
    }

    command.execute();
    for (final cel in [under, over]) {
      expect(shownAt(cel), pixelAt(target, cel, 1, 1), reason: '$cel');
    }
    expect(shownAt(under)[3], 0, reason: '⛔premise: under the cut, emptied');
  });
}
