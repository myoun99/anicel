@Tags(['impeller'])
library;

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/sheet_paint_layer.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/models/timesheet_sheet_kind.dart';
import 'package:anicel/src/ui/effective_device_pixel_ratio.dart';
import 'package:anicel/src/ui/text/app_face.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';
import 'package:anicel/src/ui/timesheet/timesheet_strata.dart';
import 'package:anicel/src/ui/timesheet/timesheet_words_in.dart';
import 'package:anicel/src/ui/widgets/static_raster.dart';

import '../../helpers/app_faces.dart';

/// 🚨THE PANEL SHOWS AN XDTS SHEET'S O.L AS THE PAGE PRINTED WHOLE: its
/// grey multiplied into the form's green rules under it, not laid over
/// them (I-162, 유저 2026-11-05: 「xdts의 해당 서식에서 보는거랑 똑같은
/// 화면」).
///
/// 🗣️the-ol-grey-covers-the-camera-rules-on-screen (관제 2026-12-13): the
/// screen measured before anything was changed. On Impeller — what the
/// app runs on, but Android 9 and under and Vivante GPUs — a stratum is
/// not baked apart ([StaticRaster.capturePays]): the form and the values
/// paint in place onto one surface, in order, as the page printed whole
/// paints them on its one canvas, so the grey's blends reach the rules.
/// A stratum baked apart from the form (Skia's bake) lays it over them —
/// 3,609 of the 3,686 pixels where the mark lies over a rule here came
/// out the bare grey.
void main() {
  setUpAll(loadTheAppFaces);

  const cutId = CutId('cut');

  // From frame 10 of its track, 30 frames: an O.L from 6 to 14 crosses
  // its start (4 frames of のりしろ, an O.L of 8 told), one from 37 to 43
  // its end.
  final document = TimesheetDocument.fromCut(
    cutStartFrame: 10,
    transitionSpans: const [
      (start: 6, length: 8, mark: CameraInstructionMarkType.ol),
      (start: 37, length: 6, mark: CameraInstructionMarkType.ol),
    ],
    cut: Cut(
      id: cutId,
      name: '12',
      duration: 30,
      canvasSize: const CanvasSize(width: 1920, height: 1080),
      metadata: const CutMetadata(
        sheetKind: TimesheetSheetKind.xdtsA3SixSeconds,
      ),
      layers: [
        Layer(
          id: const LayerId('cel'),
          name: 'A',
          kind: LayerKind.animation,
          frames: [
            Frame(id: const FrameId('1'), duration: 1),
            Frame(id: const FrameId('2'), duration: 1),
          ],
          timeline: const {
            0: TimelineExposure.drawing(FrameId('1'), length: 6),
            6: TimelineExposure.drawing(FrameId('2'), length: 6),
          },
        ),
      ],
    ),
    projectName: 'P',
    fps: 24,
  );
  final layout = TimesheetDocumentLayout(document: document);
  final words = timesheetWordsIn(AppLanguage.ja);
  const view = Size(240, 400);

  /// The view on the start's O.L at the viewer's own pixels: the camera
  /// block's first rows, ten pixels in from its corner.
  final viewport = () {
    final form = document.xdtsForm!;
    final unit = TimesheetDocumentLayout.rowHeight / form.rowHeight;
    final page = layout.pageRect(0);
    final left = form.bodyLeft(0) + form.cameraLeft - 10;
    final top = form.rowsTop + form.rowTop(0) - 10;
    return CanvasViewport(
      panX: -(page.left / unit + left),
      panY: -(page.top / unit + top),
      zoom: 1 / unit,
    );
  }();

  const shotKey = ValueKey<String>('shot');

  /// [sheet] in the view, read back as the screen shows it.
  Future<Uint8List> shot(WidgetTester tester, Widget sheet) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: shotKey,
            child: SizedBox.fromSize(size: view, child: sheet),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final shown =
        tester.renderObject<RenderRepaintBoundary>(find.byKey(shotKey));
    return (await tester.runAsync(() async {
      final image = await shown.toImage();
      final data =
          await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return data!.buffer.asUint8List();
    }))!;
  }

  /// The page printed whole in the view — every stratum the panel shows,
  /// in order on one canvas — of its values [parts] alone where named.
  Widget whole({Set<TimesheetContentPart>? parts}) => Builder(
    builder: (context) => CustomPaint(
      painter: TimesheetDocumentPainter(
        document: document,
        layout: layout,
        face: appFaceOf(DefaultTextStyle.of(context).style),
        viewport: viewport,
        effectiveRatio: EffectiveDevicePixelRatio.of(context),
        layers: {
          ...SheetStratum.form.layers,
          ...SheetStratum.content.layers,
        },
        contentParts: parts,
        words: words,
        cutId: cutId,
      ),
      child: const SizedBox.expand(),
    ),
  );

  testWidgets('the panel\'s strata show what the page printed whole '
      'shows — the grey multiplied into the rules under it', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(800, 600);
    addTearDown(tester.view.reset);
    expect(
      StaticRaster.capturePays,
      isFalse,
      reason: 'the premise: on Impeller the strata paint in place',
    );
    final drag = ValueNotifier<TimelineDragPreview?>(null);
    addTearDown(drag.dispose);
    final panel = await shot(
      tester,
      TimesheetStrata(
        layout: layout,
        viewport: viewport,
        words: words,
        dragPreview: drag,
        cutId: cutId,
      ),
    );
    final page = await shot(tester, whole());
    final bare = await shot(
      tester,
      whole(
        parts: {
          for (final part in TimesheetContentPart.values)
            if (part != TimesheetContentPart.overlaps) part,
        },
      ),
    );
    bool same(Uint8List a, Uint8List b, int at) =>
        a[at] == b[at] &&
        a[at + 1] == b[at + 1] &&
        a[at + 2] == b[at + 2] &&
        a[at + 3] == b[at + 3];
    var overRules = 0;
    final wrong = <String>[];
    for (var at = 0; at < panel.length; at += 4) {
      final white =
          bare[at] == 255 && bare[at + 1] == 255 && bare[at + 2] == 255;
      if (!same(page, bare, at) && !white) {
        overRules += 1;
      }
      if (!same(panel, page, at)) {
        final x = at ~/ 4 % view.width.toInt();
        final y = at ~/ 4 ~/ view.width.toInt();
        wrong.add('($x, $y)');
      }
    }
    expect(
      overRules,
      greaterThan(1000),
      reason: 'the premise: the mark lies over the form\'s rules in view',
    );
    expect(wrong.take(8), isEmpty, reason: '${wrong.length} pixels');
  });
}
