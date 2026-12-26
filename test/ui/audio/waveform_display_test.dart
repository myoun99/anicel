import 'dart:typed_data';

import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/audio_clip.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/audio/audio_peaks_extractor.dart';
import 'package:anicel/src/ui/audio/waveform_painter.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_exposure_state.dart';
import 'package:anicel/src/ui/timeline/timeline_orientation.dart';
import 'package:anicel/src/ui/timeline/timeline_panel.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';

import '../../helpers/a_hand_held.dart';

/// One second of audio at half amplitude → 24 frames at 24 fps.
final _peaks = AudioPeaks(
  bucketsPerSecond: 80,
  peaks: Float32List.fromList(List.filled(80, 0.5)),
);

/// SE layer with a 12-frame entry carrying a frame-linked sound: the block
/// IS the window — the waveform starts at the block start and clips to the
/// block's 12 frames (the file itself is 24 frames long).
Layer _seLayer() => Layer(
  id: const LayerId('wave-se'),
  name: 'S1',
  kind: LayerKind.se,
  frames: [Frame(id: const FrameId('wave-f'), duration: 12)],
  timeline: {0: const TimelineExposure.drawing(FrameId('wave-f'), length: 12)},
  audioClips: [
    AudioClip(filePath: 'voice.wav', frameId: const FrameId('wave-f')),
  ],
);

void main() {
  testWidgets('timeline SE row draws the clip waveform on its cells, so '
      'nothing over them answers a press — R10 R3 took the strip\'s context '
      'menu, and the strip went into the cells', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TimelinePanel(
            layers: [_seLayer()],
            activeLayer: ValueNotifier(null),
            frameCursor: ValueNotifier<int>(0),
            playbackFrameCount: 48,
            exposureStateForLayer: (_, _) =>
                TimelineCellExposureState.uncovered,
            onSelectLayer: (_) {},
            onSelectFrame: (_) {},
            onAddLayer: () {},
            onToggleLayerVisibility: (_) {},
            onLayerOpacityChanged: (_, _) {},
            onToggleLayerTimesheet: (_) {},
            onLayerMarkSelected: (_, _) {},
            orientation: TimelineOrientation.horizontal,
            projectFrameRate: ProjectFrameRate.fps24,
            // Classic zoom: this file's pixel oracles assume 48 px/frame.
            pixelsPerFrame: 48,
            audioPeaksFor: (path) => path == 'voice.wav' ? _peaks : null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final strip = find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint &&
          widget.painter is TimelineRowCellsPainter &&
          (widget.painter! as TimelineRowCellsPainter).layer.id ==
              const LayerId('wave-se'),
    );
    final cells = tester.widget<CustomPaint>(strip).painter!;
    // The block is the window: [0, 12) of the 24-frame file at 48 px/frame.
    expect(
      [
        for (final (:peaks, :view)
            in (cells as TimelineRowCellsPainter).wavesIn(0, 24, 1))
          (identical(peaks, _peaks), view.along0, view.length),
      ],
      [(true, 0, 12 * 48)],
    );
    expect(
      find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is WaveformPainter,
      ),
      findsNothing,
      reason: 'the wave is the cells\' — a strip over them draws it twice',
    );

    // The row is wider than the viewport — press a visible spot near its
    // left edge instead of the (offscreen) center.
    await longPressAt(tester, tester.getTopLeft(strip) + const Offset(30, 10));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('audio-clip-menu-remove')),
      findsNothing,
    );
    await tester.tapAt(
      tester.getTopLeft(strip) + const Offset(30, 10),
      buttons: kSecondaryButton,
    );
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<String>), findsNothing);
  });

  testWidgets('the storyboard SE row paints the TRACK layer\'s waveform '
      'clamped at the block (cut ends no longer clip)', (tester) async {
    final project = Project(
      id: const ProjectId('wave-project'),
      name: 'Wave',
      createdAt: DateTime.utc(2026, 7, 8),
      tracks: [
        Track(
          id: const TrackId('wave-track'),
          name: 'Video',
          // SE rows are TRACK-owned: the 12-frame block windows the
          // 24-frame file regardless of the cut's 12-frame duration.
          seLayers: [_seLayer()],
          cuts: [
            Cut(
              id: const CutId('wave-cut'),
              name: 'Wave Cut',
              duration: 12,
              canvasSize: const CanvasSize(width: 640, height: 360),
              layers: const [],
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoryboardPanel(
            project: project,
            stoodCut: ValueNotifier<CutId?>(const CutId('wave-cut')),
            pixelsPerFrame: 8,
            projectFrameRate: ProjectFrameRate.fps24,
            audioPeaksFor: (path) => path == 'voice.wav' ? _peaks : null,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final strip = find.byKey(
      const ValueKey<String>('storyboard-audio-clip-wave-se-0-b0'),
    );
    expect(strip, findsOneWidget);
    expect(tester.getSize(strip).width, moreOrLessEquals(12 * 8));
  });
}
