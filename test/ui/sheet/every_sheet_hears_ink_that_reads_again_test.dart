import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/viewer_ink_keys.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/ui/conte/conte_ink.dart';
import 'package:anicel/src/ui/conte/conte_picture_ink.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_ink.dart';
import 'package:anicel/src/ui/media/viewer_ink.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_controller.dart';
import 'package:anicel/src/ui/timesheet/timesheet_ink_controller.dart';

import '../../helpers/cels_kept_in_a_file.dart';

/// 🔬2026-12-23, on the canvas: the row stood on stayed drawn as nothing
/// once its cel's file was back — a read writes nothing, and its panel
/// heard of writes alone. EVERY SHEET'S INK HEARS A CEL THAT READS AGAIN,
/// through the one listener they share ([SheetInkController]).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final key = viewerInkPageKey('carried', 0);

  final sheets =
      <String, SheetInkController<Object?> Function(BrushFrameStore store)>{
        'the timesheet': (store) => TimesheetInkController(store: store),
        'the conte': (store) => ConteInkController(rowStore: store),
        'the envelope': (store) => CutEnvelopeInkController(store: store),
        'the conte\'s pictures': (store) => ContePictureInkController(
          cels: store,
        ),
        'a viewer': (store) => ViewerInkController(store: store),
      };

  /// [key]'s ink kept in a file of [store]'s that is away, and asked for:
  /// how to bring it back.
  void Function() awayAndAskedFor(BrushFrameStore store) {
    const size = defaultCelTileSize;
    final path = keepInAFile(store, {
      key: BitmapSurface(
        canvasSize: const CanvasSize(width: size, height: size),
        tileSize: size,
        tiles: {
          TileCoord(x: 0, y: 0): BitmapTile(
            size: size,
            pixels: Uint8List(size * size * 4)
              ..fillRange(0, size * size * 4, 0xFF),
          ),
        },
      ),
    })[key]!.filePath;
    final away = File(path).renameSync('$path.away');
    expect(
      () => store.bakedSurfaceOrNull(key),
      throwsA(isA<CelUnreadableNow>()),
      reason: '⛔premise: it would not read',
    );
    return () => away.renameSync(path);
  }

  bool heard(ValueListenable<int> word) =>
      // ignore: invalid_use_of_protected_member
      (word as ValueNotifier<int>).hasListeners;

  for (final MapEntry(key: name, value: make) in sheets.entries) {
    test('🚨ink of $name whose file was away tells its windows once it '
        'reads, and a store that outlives the panel tells it no more', () {
      final store = BrushFrameStore();
      addTearDown(store.dispose);
      final controller = make(store);
      final back = awayAndAskedFor(store);
      var told = 0;
      controller.addListener(() => told += 1);

      back();
      expect(store.bakedSurfaceOrNull(key), isNotNull);
      expect(told, 1);

      controller.dispose();
      expect(heard(store.refusedThisMomentMoved), isFalse);
      expect(heard(store.celPixelRevision), isFalse);
    });
  }

  testWidgets('🚨ink read in the middle of a build tells its windows once '
      'the frame is done, and none that is gone by then', (tester) async {
    for (final goesMeanwhile in [false, true]) {
      final store = BrushFrameStore();
      addTearDown(store.dispose);
      final controller = ViewerInkController(store: store);
      final back = awayAndAskedFor(store);
      final told = <bool>[];
      var building = false;
      controller.addListener(() => told.add(building));
      back();

      await tester.pumpWidget(
        Builder(
          key: UniqueKey(),
          builder: (_) {
            building = true;
            expect(store.bakedSurfaceOrNull(key), isNotNull);
            building = false;
            if (goesMeanwhile) {
              controller.dispose();
            }
            return const SizedBox();
          },
        ),
      );

      expect(tester.takeException(), isNull);
      expect(told, goesMeanwhile ? isEmpty : [false]);
      if (!goesMeanwhile) {
        controller.dispose();
      }
    }
  });
}
