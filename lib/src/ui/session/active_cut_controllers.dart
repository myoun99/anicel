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

  LayerController get layerController => _rows!;
  LayerController? _rows;
  late TimelineController timelineController;

  /// The row each cut was last stood on, replayed on the way back in (user
  /// request 2026-07-26). SESSION view state on purpose: hanging it on the
  /// Cut would make picking a layer a document edit — an undo entry and a
  /// dirty file per click.
  ///
  /// Kept as the rows of a cut are [rebuild]t, the one place there is where
  /// they give way to another's. Stale ids need no cleanup: a row its cut no
  /// longer has falls back to the top one (`ActiveCutSpan
  /// .rowACutSwitchLandsOn`).
  ///
  /// ↩️The doors out of a cut kept it, and two of them did: one left by making
  /// another, or by deleting it, came back on its top row (card a-cut-left-
  /// by-making-another-forgets-its-row, 2026-12-27).
  ///
  /// SE rows are recorded like any other: what the timeline shows for them
  /// is a cut-local PROJECTION of the track layer, so "the row this cut was
  /// left on" can name one, and the id is the same in every cut — a cut
  /// left on S1 comes back on S1 for free.
  final Map<CutId, LayerId> _rowsLeft = {};

  /// The row [cut] was left on, or null for one never stood in.
  LayerId? rowLeftIn(CutId cut) => _rowsLeft[cut];

  /// Whether these are still the rows of the cut stood in before the one
  /// stood in now: a command or a step moved into another, and no [rebuild]
  /// has followed it yet.
  bool get areOfTheCutLeft =>
      layerController.lastSeat.cut != _timeline.editingSession.activeCutId;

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
    if (_rows?.lastSeat case (cut: final cut?, row: final row?)) {
      _rowsLeft[cut] = row;
    }

    _rows = LayerController(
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
