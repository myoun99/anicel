import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/brush_frame_key.dart';
import '../../models/canvas_size.dart';
import '../../models/cut_id.dart';
import '../../models/frame_id.dart';
import '../../models/layer_id.dart';
import '../../models/pasteboard_bounds.dart';
import '../../models/project_id.dart';
import '../../models/track_id.dart';
import '../../services/brush_frame_store.dart';
import '../../services/brush_preset_defaults.dart';
import '../brush/brush_canvas_panel.dart';
import '../brush/brush_edit_cache_invalidation_sink.dart';
import '../brush/brush_tool_state.dart';
import '../effective_device_pixel_ratio.dart';
import '../layout/device_grid.dart';
import '../sheet/sheet_ink_controller.dart' show InkPlaneSlot;

/// White paper to try the pen on, as large as it is given room.
///
/// 🗣️유저 2026-12-20 (the-first-run-window-tries-the-pen): 「첫설정창
/// 오른쪽에 임시캔버스(창 닫으면 저장안하고 사라짐. 진짜 테스트용 …) 둬서
/// 필압같은거 제대로 먹히고있나 설정하는창. 캔버스 베이스 패널로서?」
///
/// 🚨THE DRAWING CANVAS'S OWN PANEL, over a cel of this widget's own. A
/// stroke here goes the road one on the canvas goes — the tablet service,
/// the pressure curve, the brush, the engine — or a pen that draws here
/// would say nothing of one that draws there. ⛔So no small painter of its
/// own in its place.
///
/// What is drawn stands in a store no project, undo or save knows of, and
/// goes with this widget.
class PenTrialCanvas extends StatefulWidget {
  const PenTrialCanvas({super.key});

  @override
  State<PenTrialCanvas> createState() => _PenTrialCanvasState();
}

class _PenTrialCanvasState extends State<PenTrialCanvas> {
  /// The one cel there is — no project's.
  static const BrushFrameKey _cel = BrushFrameKey(
    projectId: ProjectId('pen-trial'),
    trackId: TrackId('pen-trial'),
    cutId: CutId('pen-trial'),
    layerId: LayerId('pen-trial'),
    frameId: FrameId('pen-trial'),
  );

  /// How wide the brush is at a full press, in logical pixels: wide enough
  /// that a light press and a heavy one are two widths at a glance.
  static const double _brushWidth = 14;

  final InkPlaneSlot _paper = InkPlaneSlot(
    store: BrushFrameStore(),
    initialFrameKey: _cel,
  );
  final BrushEditCacheInvalidationSink _sink = BrushEditCacheInvalidationSink();

  /// The app's own Hard Round, whose width the pen's pressure says.
  final ValueNotifier<BrushToolState> _brush = ValueNotifier(
    BrushToolState.defaults.withPreset(
      defaultBrushPresets.first,
      tool: CanvasTool.brush,
    ),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _brush.value = _brush.value.copyWith(
      size: _brushWidth * EffectiveDevicePixelRatio.of(context),
    );
  }

  @override
  void dispose() {
    _brush.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final grid = DeviceGrid.of(context);
    final ratio = grid.ratio;
    return LayoutBuilder(
      builder: (context, room) {
        // A pixel of the paper to a pixel of the screen, as a canvas nobody
        // has framed stands, and paper to every edge of the room.
        int pixels(double side) =>
            math.max(1, (grid.clearance(side) * ratio).round());
        _paper.syncTo(
          CanvasSize(
            width: pixels(room.maxWidth),
            height: pixels(room.maxHeight),
          ),
        );
        final paper = _paper.size!;
        return BrushCanvasPanel(
          coordinator: _paper.coordinator,
          availableFrameKeys: const [_cel],
          cacheInvalidationSink: _sink,
          canvasSize: paper,
          brushToolState: _brush,
          // The view stops at the paper's edges, so it is white whatever
          // the fingers do at 100%.
          viewLimit: paper.canvasRect,
          allowViewRotation: false,
          panbars: CanvasPanbars.none,
          pill: false,
        );
      },
    );
  }
}
