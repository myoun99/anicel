// 🚨WHAT THE APP DECLARES, ITS `main` REACHES (board
// `the-nobody-calls-it-sweep-misses-classes`, 2026-12-22).
//
// F-737's fix was a widget that wraps a row its transform moved far. It
// landed, its test was green and the news told of it — and nothing in the
// app built it: only the test did. This asks of every public top-level
// declaration under lib/ whether `main` names it, or something `main`
// reaches does.
//
// The reading is `tool/refactor/unreferenced.dart`'s, and it errs one way:
// it goes by names, so two of one name are alive together. What it says is
// never reached is not.
//
// A `debug…` one is a test's own door into the app, by its name, and is not
// asked about; a private one is the analyzer's to tell.
@TestOn('vm')
library;

import 'package:flutter_test/flutter_test.dart';

import '../../tool/refactor/unreferenced.dart';
import '../helpers/source_ledger.dart';

/// Reached by nothing but tests on the day this was written, or by one
/// another of these. ⛔Nothing new goes in: wire it into the app, or put it
/// under test/. One that goes, or is wired in, comes off.
const _onlyTestsReach = <String>{
  'lib/src/models/brush_tip_mask.dart · alphaByteOnUnit',
  'lib/src/models/conte_group.dart · storyboardLayersOfCut',
  'lib/src/models/conte_group.dart · conteHeadRowAt',
  'lib/src/models/layer_effect.dart · resolvedEffectsSpreadPixels',
  'lib/src/models/layer_effect.dart · effectParameterValueAt',
  'lib/src/models/rgba_color.dart · RgbaColor',
  'lib/src/models/timeline_repeat.dart · runEdgeBehaviorAt',
  'lib/src/native/gpu_engine_asset.dart · gpuEngineAsset',
  'lib/src/native/qa_audio_native.dart · QaAudioNative',
  'lib/src/services/audio/audio_mixer_reference.dart · audioBusToFloat',
  'lib/src/services/audio/audio_peaks_extractor.dart · peaksFromSamples',
  'lib/src/services/audio/conform_pcm_codec.dart · ConformAudio',
  'lib/src/services/audio/conform_pcm_codec.dart · encodeConform',
  'lib/src/services/audio/conform_pcm_codec.dart · decodeConform',
  'lib/src/services/bitmap_tile_rgba.dart · readRgbaColorFromBitmapTile',
  'lib/src/services/bitmap_tile_rgba.dart · writeRgbaColorToBitmapTile',
  'lib/src/services/brush_commit_result_apply.dart · '
      'applyBrushCommitResultToBitmapSurface',
  'lib/src/services/brush_commit_result_revert.dart · '
      'revertBrushCommitResultOnBitmapSurface',
  'lib/src/services/brush_dab_dirty_region.dart · '
      'dirtyTileSetForBrushDabSequence',
  'lib/src/services/brush_stroke_blend.dart · blendSeparableChannel',
  'lib/src/services/brush_stroke_blend.dart · dualViewAlpha',
  'lib/src/services/brush_stroke_blend.dart · dualViewLevel',
  'lib/src/services/camera_frame_corners.dart · cameraFrameShownAt',
  'lib/src/services/canvas_selection.dart · transformShape',
  'lib/src/services/canvas_selection.dart · transformStampDabQuad',
  'lib/src/services/canvas_surface_state_brush_commit.dart · '
      'commitBrushDabSequenceToCanvasSurfaceState',
  'lib/src/services/commands/add_cut_command.dart · AddCutCommand',
  'lib/src/services/commands/add_frame_command.dart · AddFrameCommand',
  'lib/src/services/import/raster_cel_import.dart · fitPlacement',
  'lib/src/services/persistence/anicel_incremental_writer.dart · '
      'parseAnicelZipLayout',
  'lib/src/services/persistence/anicel_incremental_writer.dart · '
      'recoverAnicelZipLayout',
  'lib/src/services/persistence/anicel_project_archive.dart · '
      'AnicelArchiveContents',
  'lib/src/services/persistence/anicel_project_archive.dart · '
      'buildAnicelProjectEntry',
  'lib/src/services/persistence/anicel_project_archive.dart · '
      'buildAnicelProjectJsonBytes',
  'lib/src/services/persistence/anicel_project_archive.dart · '
      'buildAnicelArchiveBytes',
  'lib/src/services/persistence/anicel_project_archive.dart · '
      'parseAnicelArchiveBytes',
  'lib/src/services/persistence/app_documents.dart · '
      'ensuredAppDocumentsDirectory',
  'lib/src/services/persistence/file_type_groups.dart · allPickerUtis',
  'lib/src/services/persistence/media_blob_codec.dart · mediaBytesReader',
  'lib/src/services/playback/cut_frame_composite_spans.dart · '
      'computeCutFrameCompositeSpans',
  'lib/src/services/playback/playback_frame_mapping.dart · '
      'resolveTrackStackPositions',
  'lib/src/services/project_lookup.dart · projectArchivedMediaPaths',
  'lib/src/services/resample/resample_kernel.dart · kResampleOutsideToken',
  'lib/src/services/tile_origin.dart · tileOriginOffset',
  'lib/src/services/tile_origin.dart · surfaceInkWorldRect',
  'lib/src/ui/export/ae_keyframe_data.dart · buildAeTransformKeyframeData',
  'lib/src/ui/export/ae_keyframe_data.dart · bakeCameraAeSamples',
  'lib/src/ui/shortcuts/editor_action_icons.dart · actionIdsWithAFace',
  'lib/src/ui/text/cel_number_paint.dart · celNumberLayoutOf',
  'lib/src/ui/text/se_name_tag_paint.dart · seNameTagLaid',
  'lib/src/ui/timeline/lane_span_keys_shift.dart · laneSpanKeysShifted',
  'lib/src/ui/timeline/property_lane_model.dart · resolveLaneSpanHead',
  'lib/src/ui/timeline/reference_lane_policy.dart · '
      'referenceLaneSelectionOrder',
  'lib/src/ui/timeline/se_name_tag_lane_policy.dart · '
      'seNameTagLaneSelectionOrder',
  'lib/src/ui/timeline/se_name_tag_lane_policy.dart · seNameTagLaneKeyFrames',
  'lib/src/ui/timeline/timeline_cell_style.dart · timelineDrawingStartColor',
  'lib/src/ui/timeline/timeline_cell_style.dart · '
      'timelineTextOnLightGroundColor',
  'lib/src/ui/timeline/timeline_cell_style.dart · '
      'timelineTextGroundLuminanceCrossover',
  'lib/src/ui/timeline/timeline_cell_style.dart · timelineGroundIsLight',
  'lib/src/ui/timeline/timeline_drag_preview.dart · laneEditInFlight',
  'lib/src/ui/timeline/timeline_grid_tile_store.dart · '
      'timelineGridSubstrateOps',
  'lib/src/ui/timeline/timeline_visible_range.dart · TimelineVisibleRanges',
  'lib/src/ui/timeline/timeline_visible_range.dart · '
      'calculateVisibleIndexRange',
  'lib/src/ui/timeline/timeline_visible_range.dart · '
      'calculateTimelineVisibleRanges',
  'lib/src/ui/timeline/transform_lane_editing.dart · '
      'transformTrackWithLaneSpanKeysShifted',
  'lib/src/ui/timeline/transform_lane_editing.dart · transformLaneKeyFrames',
  'lib/src/ui/timesheet/cut_sheet_document.dart · cutsTdtsContent',
  'lib/src/ui/widgets/axis_gesture_detector.dart · AxisGestureDetector',
};

void main() {
  test('main reaches every public declaration under lib/', () {
    expectSetMatchesLedger(
      {
        for (final each in unreachedDeclarations('.'))
          if (!each.isPrivate && !each.name.startsWith('debug')) each.id,
      },
      _onlyTestsReach,
      unledgered:
          'The app never reaches these: main names none of them, and neither '
          'does anything it reaches. A fix that only its test calls is not '
          'in the app — wire it in, or delete it.',
      paidOff: 'Reached now, or gone: take these off the ledger.',
    );
  });

  group('the reading', () {
    Set<String> unreached(Map<String, String> sources) => {
      for (final each in unreachedIn(sources)) each.name,
    };

    test('a class is not kept by its own words, a comment or a string', () {
      expect(
        unreached({
          'lib/main.dart': '''
/// Starts the app; [Commented] is only told of.
void main() {
  // Commented()
  print('Quoted');
  Used().run();
}
''',
          'lib/src/a.dart': '''
/// Built by nobody.
class Own {
  const Own();
  Own copy() => const Own();
}
class Commented {}
class Quoted {}
class Used {
  void run() {}
}
''',
        }),
        {'Own', 'Commented', 'Quoted'},
      );
    });

    test('nor by a State of its own, nor by another nobody reaches', () {
      expect(
        unreached({
          'lib/main.dart': 'void main() => run(const Shown());',
          'lib/src/a.dart': '''
void run(Object app) {}
class Shown extends StatefulWidget {
  const Shown();
  State<Shown> createState() => _ShownState();
}
class _ShownState extends State<Shown> {}
class Unwired extends StatefulWidget {
  State<Unwired> createState() => _UnwiredState();
}
class _UnwiredState extends State<Unwired> {}
int first() => second();
int second() => first();
''',
        }),
        {'Unwired', '_UnwiredState', 'first', 'second'},
      );
    });

    test('a tear-off, a type, a prefix and an interpolation are uses', () {
      expect(
        unreached({
          'lib/main.dart': r'''
import 'src/a.dart' as a;
void main() {
  a.byPrefix();
  [1].map(tornOff);
  final Typed? typed = null;
  print('$written ${typed}');
  final unlike = Object();
  unlike.member;
}
''',
          'lib/src/a.dart': '''
void byPrefix() {}
int tornOff(int value) => value;
typedef Typed = int;
const written = 1;
const member = 2;
''',
        }),
        {'member'},
      );
    });

    test('an extension is used by a member of it, a part by its library', () {
      expect(
        unreached({
          'lib/main.dart': 'void main() => 1.doubled + entry();',
          'lib/src/a.dart': '''
part 'b.dart';
extension Doubling on int {
  int get doubled => this * 2;
}
extension Halving on int {
  int get halved => this ~/ 2;
}
int entry() => _inThePart();
''',
          'lib/src/b.dart': '''
part of 'a.dart';
int _inThePart() => 1;
''',
          'lib/src/c.dart': 'int _inThePart() => 1;',
        }),
        {'Halving', '_inThePart'},
      );
    });

    test('a VM entry point is reached from outside', () {
      expect(
        unreached({
          'lib/main.dart': 'void main() {}',
          'lib/src/a.dart': '''
@pragma('vm:entry-point')
void called() => helper();
void helper() {}
''',
        }),
        isEmpty,
      );
    });
  });
}
