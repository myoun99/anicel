import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../core/signed_memo.dart';
import '../models/app_language.dart';
import '../models/cel_number_letters.dart' show celNumberReadsNow;
import '../models/cut.dart';
import '../models/layer_id.dart';
import '../models/layer_link_registry.dart';
import '../services/camera_pose_resolver.dart' show cameraPoseSeenThrough;
import '../services/playback/cut_frame_composite_signature.dart'
    show computeCutFrameCompositeSignature;
import 'timeline/memo_token.dart' show ByList;

/// Whether every signature a small picture is kept by is read anew as it is
/// handed out, so an input of the composite that moves past what it is kept
/// under throws in whichever test moves it — as `debugCheckFrameStanding`
/// does for the canvas's frame. Set by the tests' config.
@visibleForTesting
bool debugCheckPanelSignatures = false;

/// What a cut's small pictures are drawn from, a frame at a time
/// ([StoryboardCutThumbnailStore], of a panel's picture).
///
/// 🚨★READ OFF WHAT DRAWS THEM, NOT A LIST OF THE ROWS' FIELDS. What a
/// composite comes to read, its signature says, for playback paints from the
/// same one ([computeCutFrameCompositeSignature]). ↩️It was spelled by hand,
/// field by field, and each the list lacked left a cut's pictures as they
/// were: the camera's work, a row's transform, its exposures (R4-⑩), its
/// clip and its folder, what a cel number writes (F-781) — and till
/// 2027-01-02 a row's fx switch, its matte, what its fx are read by, a
/// reference's own fx, a row attached, and the camera's switch (card
/// a-small-picture-of-a-cut-stays-as-it-was).
final class PanelSignatures {
  PanelSignatures({required this.links});

  /// The link table a row's pictures are found by, as it is now.
  final LayerLinkRegistry Function() links;

  /// The frame of [cut] a picture asked for at [frameIndex] shows: the last
  /// it has, past its end.
  static int frameShown(Cut cut, int frameIndex) =>
      frameIndex.clamp(0, math.max(0, cut.duration - 1));

  /// What [cut]'s picture at [frameIndex] is drawn from, the cut drawn on
  /// [generation] times: its composite there ([frameShown]), the pose its
  /// camera is seen through, and where the pictures its rows show are kept
  /// ([homeOf]).
  Object of(Cut cut, int frameIndex, {required int generation}) =>
      (_drawnAt(cut, frameIndex, generation), _homesOf(cut));

  /// Where the pictures [row] of [cut] shows are kept: its link group's home,
  /// or its own.
  Object homeOf(Cut cut, LayerId row) =>
      links().homeOf(cutId: cut.id, layerId: row);

  /// [homeOf] each row of [cut], read once per cut INSTANCE and link table:
  /// links are made and parted beside the cuts, and not always with one
  /// edited.
  Object _homesOf(Cut cut) => _homes.resolve(
    cut,
    links(),
    () => ByList([for (final row in cut.layers) homeOf(cut, row.id)]),
  );

  final SignedMemo<LayerLinkRegistry, Object> _homes = SignedMemo(
    'homes of a cut\'s rows',
    same: identical,
  );

  /// [_read]'s answers per cut INSTANCE, by the frame each was asked at, with
  /// what they read that is no part of the cut: how often it was drawn on,
  /// and how a cel number writes now. A cut is immutable — an edit is a new
  /// instance — so an instance's move only with those two, and the generation
  /// carries the pixel edits no model does: a stroke leaves the cut as it was.
  /// ⚡I-22: at the ten-minute floor every panel of the film is asked for on
  /// every paint, and each ask read the cut's whole layer stack again. An
  /// answer kept reads nothing of its cut: a step of a drag asks every cut by
  /// the window.
  final SignedMemo<(int, AppLanguage), Map<int, Object>> _kept = SignedMemo(
    'panel signatures',
  );

  /// How many were read off a composite — the cost [_kept] keeps off every
  /// paint.
  int get readings => _readings;
  int _readings = 0;

  Object _drawnAt(Cut cut, int frameIndex, int generation) {
    final byFrame = _kept.resolve(
      cut,
      (generation, celNumberReadsNow()),
      () => {},
    );
    final kept = byFrame[frameIndex];
    if (kept == null) {
      _readings += 1;
      return byFrame[frameIndex] = _read(cut, frameIndex, generation);
    }
    assert(
      !debugCheckPanelSignatures || kept == _read(cut, frameIndex, generation),
      'The small picture of ${cut.id} at $frameIndex is kept under what it no '
      'longer shows: something it is drawn from moved past what _kept reads.',
    );
    return kept;
  }

  static Object _read(Cut cut, int frameIndex, int generation) {
    final shown = frameShown(cut, frameIndex);
    return (
      computeCutFrameCompositeSignature(
        cut: cut,
        frameIndex: shown,
        // The generation says it of them all.
        revisionOf: (_, _) => 0,
      ),
      cameraPoseSeenThrough(cut, shown),
      generation,
    );
  }
}
