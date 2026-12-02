// THE TWO CONTROLLERS THE ACTIVE CUT OWNS, AND THE ONE PLACE THEY ARE
// REPLACED.
//
// Its own object since round 8 (G2, 2026-09-07). Every other collaborator
// reads `layerController` and `timelineController`; exactly one thing
// WRITES them, and it writes both at once because they are one fact — the
// cut this session is editing. Keeping the pair and their rebuild apart
// is what let a caller hold a controller across a cut switch.
//
// ⛔What is NOT here is the session's REACTION to a rebuild: unseating a
// stranded verb row, republishing the drawn row, republishing the part of
// a track-global lane span this cut can see. Those touch the standing row
// and the selection, and `Standing` reads the controllers, so a rebuild
// that reached back out for them could not be built at all. They arrive
// as [onRebuilt].

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'dart:math' as math;

import '../../controllers/layer_controller.dart';
import '../../controllers/timeline_controller.dart';
import '../../models/cut_id.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import 'session_roles.dart';

/// The active cut's layer and timeline controllers, and the rebuild that
/// replaces them together.
class ActiveCutControllers {
  ActiveCutControllers({
    required ProjectAccess project,
    required SelectionAccess selection,
    required TimelineAccess timeline,
    required ValueNotifier<int> editingFrameCursor,
    required int Function(CutId? cut) ownFrameCount,
    required LayerId? Function(LayerId? seat) rowTheActiveCutLandsOn,
    required List<Layer> Function() trackSeDisplayLayers,
    required Layer Function() trackTransitionDisplayLayer,
    required void Function() onRebuilt,
  }) : _project = project,
       _selection = selection,
       _timeline = timeline,
       _editingFrameCursor = editingFrameCursor,
       _ownFrameCount = ownFrameCount,
       _rowTheActiveCutLandsOn = rowTheActiveCutLandsOn,
       _trackSeDisplayLayers = trackSeDisplayLayers,
       _trackTransitionDisplayLayer = trackTransitionDisplayLayer,
       _onRebuilt = onRebuilt;

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final TimelineAccess _timeline;
  final ValueNotifier<int> _editingFrameCursor;
  final int Function(CutId? cut) _ownFrameCount;

  /// `ActiveCutSpan.rowACutSwitchLandsOn` of the active cut, asked LAZILY for
  /// the reason the display rows below are: the span reads the controllers
  /// built here.
  final LayerId? Function(LayerId? seat) _rowTheActiveCutLandsOn;

  /// Read LAZILY, not held: the display rows are another collaborator's,
  /// and that collaborator reads the controllers built here.
  final List<Layer> Function() _trackSeDisplayLayers;
  final Layer Function() _trackTransitionDisplayLayer;
  final void Function() _onRebuilt;

  static const FrameId _frameId = FrameId('default-frame');

  late LayerController layerController;
  late TimelineController timelineController;

  /// A frame index that exists in the active cut — or in [cut], where it is
  /// about to open: one of its own frames ([ownFrameCountOf]). The
  /// playhead's landing after a run and the controller's own start index are
  /// the same question, so they read one answer.
  int clampedFrameIndex(int frameIndex, {CutId? cut}) {
    final count = _ownFrameCount(cut ?? _timeline.editingSession.activeCutId);
    return frameIndex.clamp(0, math.max(0, count - 1));
  }

  void rebuild({LayerId? preferredActiveLayerId, int preferredFrameIndex = 0}) {
    final activeCutId = _timeline.editingSession.activeCutId;
    final initialActiveLayerId = _rowTheActiveCutLandsOn(
      preferredActiveLayerId,
    );

    layerController = LayerController(
      repository: _project.repository,
      historyManager: _project.historyManager,
      cutId: activeCutId,
      frameId: _frameId,
      initialActiveLayerId: initialActiveLayerId,
      trackSeDisplayLayers: _trackSeDisplayLayers,
      trackTransitionDisplayLayer: _trackTransitionDisplayLayer,
    );
    timelineController = TimelineController(
      repository: _project.repository,
      historyManager: _project.historyManager,
      cutId: activeCutId,
      initialFrameIndex: clampedFrameIndex(preferredFrameIndex),
      // Track-SE mutations shift to the global axis inside the controller;
      // reads keep flowing through the cut-local display clones.
      frameOffsetForLayer: _project.rowAxisOffset,
      trackSeLayers: () => _selection.activeTrack.seLayers,
    );
    _editingFrameCursor.value = timelineController.currentFrameIndex;
    _onRebuilt();
  }
}
