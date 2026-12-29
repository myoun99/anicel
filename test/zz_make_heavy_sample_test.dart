// NEVER TO LAND. Makes the heavy sample the devices are measured on: made
// up whole, no line of anybody's work in it.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart' show defaultCelTileSize;
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_history_policy.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/services/brush_frame_edit_session_store.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('makes it', () async {
    const size = CanvasSize(width: 2436, height: 1524);
    final bare = createDefaultProject();
    final s = EditorSessionManager(
      initialProject: bare.copyWith(
        tracks: [
          for (final track in bare.tracks)
            track.copyWith(
              cuts: [for (final cut in track.cuts) cut.copyWith(canvasSize: size)],
            ),
        ],
      ),
    );
    addTearDown(s.dispose);
    expect(s.requireActiveCut.canvasSize, size);
    final random = math.Random(63);
    var cels = 0;

    void ink(int row) {
      final on = s.editingCanvas.activeBrushEditorSelection!;
      final colour = 0xFF000000 | random.nextInt(0xFFFFFF);
      final dabs = <BrushDab>[];
      void dab(double x, double y, double across, int colour) => dabs.add(
        BrushDab(
          center: CanvasPoint(x: x, y: y),
          color: colour,
          size: across,
          opacity: 1,
          flow: 1,
          hardness: 1,
          pressure: 1,
          sequence: dabs.length,
        ),
      );
      // A painted patch: whole behind every eighth row, small on the rest.
      final wide = row % 8 == 0 ? 2436.0 : 240.0 + random.nextInt(700);
      final high = row % 8 == 0 ? 1524.0 : 200.0 + random.nextInt(500);
      final left = random.nextDouble() * (2436 - wide);
      final top = random.nextDouble() * (1524 - high);
      for (var y = top; y <= top + high; y += 70) {
        for (var x = left; x <= left + wide; x += 70) {
          dab(x, y, 110, colour);
        }
      }
      // And lines across it, as a drawing's are.
      for (var line = 0; line < 14; line += 1) {
        var x = random.nextDouble() * 2436, y = random.nextDouble() * 1524;
        var way = random.nextDouble() * 2 * math.pi;
        for (var step = 0; step < 260; step += 1) {
          dab(x, y, 4, 0xFF202020);
          way += (random.nextDouble() - 0.5) * 0.2;
          x += 2 * math.cos(way);
          y += 2 * math.sin(way);
        }
      }
      BrushFrameEditingCoordinator(
        initialFrameKey: s.brushFrameKeyForCut(
          s.requireActiveCut,
          on.layerId,
          on.frameId,
        ),
        frameStore: s.renderCaches.brushFrameStore,
        sessionStore: BrushFrameEditSessionStore(
          canvasSize: size,
          tileSize: defaultCelTileSize,
        ),
        historyPolicy: const BrushHistoryPolicy(),
      ).commitSourceStroke(sourceDabs: dabs);
      cels += 1;
    }

    for (var row = 0; row < 62; row += 1) {
      final image = row % 5 < 2;
      s.selectFrameIndex(0);
      s.layerStack.addLayerOfKind(
        image ? LayerKind.image : LayerKind.animation,
      );
      final id = s.activeLayer!.id;
      ink(row);
      if (!image) {
        for (final frame in [8, 16]) {
          s.selectFrameIndex(frame);
          s.createDrawingAtCurrentFrame();
          ink(row);
        }
      }
      if (row == 20 || row == 45) {
        s.layerSwitches.setLayerBlendMode(id, LayerBlendMode.multiply);
      }
      if (row % 13 == 6) {
        s.opacityVerbs.setLayerOpacity(layerId: id, opacity: 0.6);
      }
    }
    // The row that is drawn on, empty, on top of them all.
    s.selectFrameIndex(0);
    s.layerStack.addLayerOfKind(LayerKind.animation);
    final path = Platform.environment['HEAVY_OUT']!;
    await s.projectDoor.saveProjectToFile(path, asked: SaveAsked.byAPerson);
    final layers = s.requireActiveCut.layers;
    // ignore: avoid_print
    print(
      '[heavy] rows=${layers.length} drawn=62 cels=$cels '
      'cut=${s.requireActiveCut.duration} '
      'kinds=${{for (final l in layers) l.kind.name: layers.where((o) => o.kind == l.kind).length}} '
      'bytes=${File(path).lengthSync()}',
    );
    expect(File(path).lengthSync(), greaterThan(1 << 20));
  }, timeout: const Timeout(Duration(minutes: 20)));
}
