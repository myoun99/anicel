import 'dart:math' as math;

import 'package:flutter/foundation.dart';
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
import '../brush/brush_canvas_panel.dart';
import '../brush/brush_edit_cache_invalidation_sink.dart';
import '../brush/brush_tool_state.dart';
import '../brush/temporary_tool.dart' show ToolHoldMemory;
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
/// 🗣️And with the tool IN HAND, as every panel that is drawn in has it
/// (유저 2026-12-22): 「첫설정창 입력테스트는 기존 재료 다 그대로 …
/// 켜져있는 브러시 그대로 사용하면되고 그런거 싹 다」. ↩️It held a brush and
/// a width of its own, which nobody had asked for: what it showed was not
/// what the canvas draws.
///
/// What is drawn stands in a store no project, undo or save knows of, and
/// goes with this widget.
class PenTrialCanvas extends StatefulWidget {
  const PenTrialCanvas({
    super.key,
    required this.brushToolState,
    required this.colorBackground,
    required this.toolHold,
  });

  /// See [BrushCanvasPanel.brushToolState].
  final ValueListenable<BrushToolState> brushToolState;

  /// See [BrushCanvasPanel.colorBackground].
  final ValueListenable<int> colorBackground;

  /// See [BrushCanvasPanel.toolHold].
  final ToolHoldMemory toolHold;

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
    pictureId: PictureId.first(FrameId('pen-trial')),
  );

  final InkPlaneSlot _paper = InkPlaneSlot(
    store: BrushFrameStore(),
    initialFrameKey: _cel,
  );
  final BrushEditCacheInvalidationSink _sink = BrushEditCacheInvalidationSink();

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
          brushToolState: widget.brushToolState,
          colorBackground: widget.colorBackground,
          toolHold: widget.toolHold,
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
