import 'dart:ui' show PictureRecorder;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/timeline/timeline_cel_content_source.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_geometry.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';

/// 🗣️F-658-Q3 (유저 2026-12-08 「칸마다 진짜 그림을 빠르게 — 구조로」): A ROW
/// READS A CELL ONCE, HOWEVER IT IS ZOOMED.
///
/// A zoom step repaints a kept painter (R28 #4,
/// `zoom_does_not_rebuild_rows_test`), and what a cell is — its exposure,
/// its cel's name, whether its cel holds a picture — is the painter's
/// layer's and its resolvers', never the zoom's. ↩️Those were read once a
/// paint pass, so every step read every cell of every row again for the
/// tiles it bakes at the new size (🔬the conte view on this Surface,
/// 12-09: 1.5 ms of a step's 29 for the models, 0.8 more for what the cels
/// hold).
void main() {
  // A row writes its words through the baked words, which read the view's
  // pixel ratio.
  TestWidgetsFlutterBinding.ensureInitialized();
  const cell = 24.0;
  const frames = 400;

  // A block every ten frames, named, across the whole axis.
  final blocks = Layer(
    id: const LayerId('blocks'),
    name: 'A',
    frames: [
      for (var i = 0; i < frames ~/ 10; i += 1)
        Frame(id: FrameId('c$i'), duration: 1, name: '${i + 1}'),
    ],
    timeline: {
      for (var i = 0; i < frames ~/ 10; i += 1)
        i * 10: TimelineExposure.drawing(FrameId('c$i'), length: 6),
    },
  );

  /// How often each of the row's answers was asked for.
  final asked = {'exposure': 0, 'cel': 0, 'holds': 0};
  late bool holdsAPicture;
  late ValueNotifier<int> revision;
  late ValueNotifier<TimelineFrameGeometry> geometry;
  late TimelineRowCellsPainter painter;

  setUp(() {
    asked.updateAll((_, _) => 0);
    holdsAPicture = true;
    revision = ValueNotifier(0);
    geometry = ValueNotifier(
      const TimelineFrameGeometry(
        frameCellExtent: cell,
        frameStartIndex: 0,
        frameEndIndexExclusive: 40,
      ),
    );
    painter = TimelineRowCellsPainter(
      layer: blocks,
      geometry: geometry,
      crossAxisExtent: 28,
      exposureStateForLayer: (layer, frameIndex) {
        asked['exposure'] = asked['exposure']! + 1;
        return timelineOwnCelsStateAt(layer, frameIndex);
      },
      celForLayer: (layer, frameIndex) {
        asked['cel'] = asked['cel']! + 1;
        return timelineOwnCelAt(layer, frameIndex);
      },
      celContent: TimelineCelContentSource(
        hasContent: (_, _) {
          asked['holds'] = asked['holds']! + 1;
          return holdsAPicture;
        },
        cannotRead: (_, _) => false,
        revision: CelContentRevision.everyRow(revision),
      ),
      colorScheme: const ColorScheme.dark(),
      baseTextStyle: const TextStyle(fontSize: 11),
    );
  });

  tearDown(() {
    revision.dispose();
    geometry.dispose();
  });

  void paint() {
    final frames = geometry.value;
    painter.paintWords(
      Canvas(PictureRecorder()),
      Size(
        (frames.frameEndIndexExclusive - frames.frameStartIndex) *
            frames.frameCellExtent,
        28,
      ),
    );
  }

  void standAt(int from, int to, {double extent = cell}) =>
      geometry.value = TimelineFrameGeometry(
        frameCellExtent: extent,
        frameStartIndex: from,
        frameEndIndexExclusive: to,
      );

  test('🎯a zoom step asks no cell anything again — its paper laid at the '
      'new size', () {
    paint();
    expect(
      asked.values,
      everyElement(greaterThan(0)),
      reason: '⛔전제: a paint asks every one of them — $asked',
    );
    final before = Map.of(asked);
    final paperBefore = painter.substrateIn(0, 40).paper.first.rect;

    standAt(0, 40, extent: 7);
    paint();

    expect(asked, before, reason: 'the step read its cells again');
    expect(
      painter.substrateIn(0, 40).paper.first.rect.width,
      closeTo(paperBefore.width * 7 / cell, 1e-6),
      reason: 'not vacuous: the paper is laid at the new size',
    );
  });

  test('what a cel holds is read again once the cels\' revision moves — the '
      'block wears the new answer', () {
    paint();
    final drawn = painter.resolvedCellStyleFor(0).background;
    final holdsBefore = asked['holds']!;

    holdsAPicture = false;
    revision.value += 1;
    paint();

    expect(asked['holds'], greaterThan(holdsBefore));
    expect(
      painter.resolvedCellStyleFor(0).background,
      isNot(drawn),
      reason: 'an unworked block wears another paper',
    );
  });

  test('a cell farther from where the row stands than its window is let go '
      'of — and read again, once, when the row comes back', () {
    paint();
    final first = asked['exposure']!;

    // One window on, then back: within reach, nothing was let go of.
    standAt(40, 80);
    paint();
    final oneOn = asked['exposure']!;
    expect(oneOn, greaterThan(first), reason: '⛔전제: [40, 80) was read');
    standAt(0, 40);
    paint();
    expect(
      asked['exposure'],
      oneOn,
      reason: 'a window\'s width away is still near — nothing asked again',
    );

    // Five windows on, then back: the first window was let go of.
    standAt(200, 240);
    paint();
    final far = asked['exposure']!;
    standAt(0, 40);
    paint();

    expect(
      asked['exposure']! - far,
      greaterThan(0),
      reason: 'a painter keeps no cell it stood windows away from',
    );
  });
}
