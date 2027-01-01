import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/cel_photo.dart';
import 'package:anicel/src/models/media_reference.dart';
import 'package:anicel/src/models/transform_pose.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/media/sheet_photo_edits.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_offset.dart';
import 'package:anicel/src/ui/session/sheet_photo_hold.dart';
import 'package:anicel/src/ui/sheet/sheet_photo_boxes.dart';

import '../../helpers/cel_text_fixture.dart';

/// Card a-photo-on-a-moved-sheet-picture-is-grabbed-where-it-shows: a photo
/// is taken, dragged, scaled and turned where it SHOWS, however far its view
/// is laid from where the view would stand of itself — a picture's layer
/// moved across the paper, a sheet stretched wider than its ink and panned.
/// What a pen draws there had it since F-737 (`DrawThroughTransform`).
void main() {
  const key = celTextTestKey;
  const size = CanvasSize(width: 64, height: 32);

  /// A photo of a cel, its view standing at [viewport] and laid by [laid].
  Future<({SheetPhotoHold hold, List<CelPhoto> Function() photos})> pump(
    WidgetTester tester,
    CanvasViewport viewport,
    Matrix4? laid,
  ) async {
    final store = BrushFrameStore()
      ..storeBakedSurface(
        key,
        drawingOf({}).withPhotos([
          CelPhoto(
            id: 1,
            reference: MediaReference(
              assetPath: 'C:/pool/photo.png',
              pose: TransformPose(center: CanvasPoint(x: 200, y: 150)),
              pictureSize: size,
            ),
          ),
        ]),
      );
    final hold = SheetPhotoHold(
      edits: SheetPhotoEdits(() => [store]),
      history: HistoryManager(),
    );
    addTearDown(hold.dispose);
    List<CelPhoto> photos() => store.bakedSurfaceOrNull(key)!.photos;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 300,
              child: SheetPhotoBoxes(
                hold: hold,
                keyPrefix: 'test',
                windows: [
                  (
                    id: 'w',
                    key: key,
                    photosNow: photos,
                    canvasSize: const CanvasSize(width: 400, height: 300),
                    viewport: viewport,
                    laid: laid,
                    owns: (_) => true,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return (hold: hold, photos: photos);
  }

  for (final (name, viewport, laid) in [
    ('as its viewport stands it', CanvasViewport(), null),
    (
      'moved far to the right',
      CanvasViewport(panX: -600),
      Matrix4.translationValues(600, 0, 0),
    ),
    (
      'moved far down and to the left',
      CanvasViewport(panX: 900, panY: -700),
      Matrix4.translationValues(-900, 700, 0),
    ),
    (
      'stretched, its left edge far off the panel',
      CanvasViewport(panX: -1000),
      Matrix4.identity()
        ..translateByDouble(2600, 0, 0, 1)
        ..scaleByDouble(3, 1, 1, 1),
    ),
    (
      'turned about a point far off the panel',
      CanvasViewport(panX: 1000, panY: -1000),
      Matrix4.identity()
        ..translateByDouble(-650, -1050, 0, 1)
        ..rotateZ(math.pi / 2),
    ),
  ]) {
    testWidgets('🚨a photo is held where it shows, its view laid $name', (
      tester,
    ) async {
      final (:hold, :photos) = await pump(tester, viewport, laid);
      TransformPose pose() => photos().single.reference.pose;
      Offset shown(CanvasPoint pixel) {
        final at = viewport.canvasToViewportOffset(pixel);
        return laid == null ? at : MatrixUtils.transformPoint(laid, at);
      }

      Future<void> drag(CanvasPoint from, CanvasPoint to) async {
        final hand = await tester.startGesture(
          shown(from),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        await hand.moveTo(shown(to));
        await tester.pump();
        await hand.up();
        await tester.pump();
      }

      expect(
        (Offset.zero & const Size(400, 300)).contains(
          shown(CanvasPoint(x: 200, y: 150)),
        ),
        isTrue,
        reason: '⛔premise: it shows on the panel',
      );

      await drag(CanvasPoint(x: 200, y: 150), CanvasPoint(x: 190, y: 160));
      expect(hold.held, (key: key, id: 1), reason: 'taken');
      expect(pose().center.x, closeTo(190, 1e-6));
      expect(pose().center.y, closeTo(160, 1e-6));

      await drag(CanvasPoint(x: 222, y: 176), CanvasPoint(x: 206, y: 168));
      expect(pose().scaleX, lessThan(0.9), reason: 'its corner scales it');

      await drag(CanvasPoint(x: 190, y: 120), CanvasPoint(x: 220, y: 160));
      expect(
        pose().rotationDegrees.abs(),
        greaterThan(10),
        reason: 'beside it a drag turns it',
      );
    });
  }

  testWidgets('a view laid flat shows no photo to hold, and takes no press', (
    tester,
  ) async {
    final (:hold, photos: _) = await pump(
      tester,
      CanvasViewport(),
      Matrix4.diagonal3Values(0, 1, 1),
    );
    expect(tester.takeException(), isNull);
    await tester.tapAt(const Offset(0, 150), kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(hold.held, isNull);
  });
}
