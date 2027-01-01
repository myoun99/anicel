import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/source_ledger.dart';

/// 🚨WHICH OF A CEL'S PICTURES A WORK IS OF HAS ONE ANSWER
/// (`StandingCelLayers`; card inner-layers-are-proven-from-every-side,
/// 관제 2026-12-31: 「둘로 답하는 곳이 다시 생기면 빨개지는 구조 시험」).
///
/// A cel holds a picture for each of its layers, and a place that names the
/// first by itself is right in every cel of one layer — in every project
/// there was before them, and in every test of one. ↩️A plug-in's input, a
/// frame copied out and a merge of rows each read the first alone, and a
/// press left the canvas drawing into another layer than the panel lit.
///
/// So the places that name a cel's first picture are counted here, each
/// with why the first is the right one; and what a hand works in is asked of
/// the one [StandingCelLayers] a session has.
void main() {
  /// [line], its `//` comment apart.
  String code(String line) {
    final comment = line.indexOf('//');
    return comment < 0 ? line : line.substring(0, comment);
  }

  /// How many lines of code hold [written], by file of lib.
  Map<String, int> linesWriting(String written) {
    final lines = <String, int>{};
    for (final file in dartFilesUnder('lib')) {
      final holding = file.readAsLinesSync().where(
        (line) => code(line).contains(written),
      );
      if (holding.isNotEmpty) {
        lines[libPath(file)] = holding.length;
      }
    }
    return lines;
  }

  test('🚨a cel\'s first picture is named by itself where there is no other '
      'to mean', () {
    const why = {
      // The name itself, and a cel no row lists, which says of no layers.
      'lib/src/models/frame_id.dart': 2,
      'lib/src/models/cel_pictures.dart': 1,
      // Sheets', viewers' and the trial canvas's ink: one picture a box.
      'lib/src/models/conte/conte_ink_keys.dart': 1,
      'lib/src/models/envelope/cut_envelope_ink_keys.dart': 1,
      'lib/src/models/timesheet_ink_keys.dart': 1,
      'lib/src/models/viewer_ink_keys.dart': 1,
      'lib/src/ui/conte/conte_ink.dart': 1,
      'lib/src/ui/dialogs/pen_trial_canvas.dart': 1,
      'lib/src/ui/envelope/cut_envelope_ink.dart': 1,
      'lib/src/ui/timesheet/timesheet_ink_controller.dart': 1,
      // A sheet's paper, laid beneath its ink as one picture of no cel.
      'lib/src/ui/playback/paper_under_ink.dart': 1,
      // Keys of nothing, for a controller that stands on no cel yet.
      'lib/src/ui/brush/main_canvas_brush_host.dart': 1,
      // No cel's: the rows a fill on a sheet reads, named to be drawn.
      'lib/src/ui/sheet/sheet_fill.dart': 1,
      // A picture a step was laid over, kept where no row lists it.
      'lib/src/services/brush_frame_store.dart': 1,
      // One of nothing, and a cel its cut lists no more.
      'lib/src/ui/conte/conte_picture_ink.dart': 2,
      // A cel born here, of the one layer.
      'lib/src/services/import/clip_import_planner.dart': 2,
      'lib/src/services/import/psd_expand_import.dart': 1,
      'lib/src/ui/session/layer_merging.dart': 1,
      'lib/src/ui/session/tvpp_import_door.dart': 1,
      // Two cels born here, and what a file shows: laid in the layer a cel
      // is born with, another put in once it is rasterized
      // (`askThenRasterize`).
      'lib/src/ui/session/project_import_doors.dart': 3,
      // Files of before, whose cels hold one.
      'lib/src/services/persistence/direction_rows_linked_on_open.dart': 2,
      // The names a file gives the pictures, a cel's own among them.
      'lib/src/services/persistence/cel_layers_as_rows.dart': 3,
      'lib/src/services/persistence/cel_names_in_file.dart': 1,
      // The cel's own name, its layers handed beside it (`celAsItself`).
      'lib/src/ui/export/export_frame_renderer.dart': 1,
      'lib/src/ui/session/cels_in_one.dart': 1,
      'lib/src/ui/session/editing_canvas.dart': 1,
      'lib/src/ui/session/session_row_pictures.dart': 1,
      // A cel of one layer, asked just before.
      'lib/src/services/canvas_color_sampler.dart': 1,
      'lib/src/ui/session/cel_layer_preset_verbs.dart': 1,
    };
    expectCountsMatchLedger(
      linesWriting('PictureId.first('),
      why,
      grew:
          'names a cel\'s first picture by itself: ask '
          '`StandingCelLayers.pictureIn` for the one a hand works in, '
          '`picturesOf` for them all, or `celLayersShown` for those that '
          'show — or say here why the first is the one.',
      paidOff: 'names it no more: take it off the list here.',
    );
  });

  // An undo of a write that leaves the hand's layer out puts the next stroke
  // in another (상담 2027-01-01).
  test('🚨a cel that stays is given other layers by the one step that keeps '
      'where the hand stands in it', () {
    expect(linesWriting('rowWithLayersHung('), {
      // The law, and a cut read with a row so.
      'lib/src/models/cel_pictures.dart': 2,
      // The step.
      'lib/src/ui/session/standing_cel_layers.dart': 1,
      // Shown while a hand is on it, and written by nobody.
      'lib/src/ui/session/cel_layer_verbs.dart': 1,
      'lib/src/ui/timeline/timeline_drag_preview.dart': 1,
    });
  });

  test('🚨a session keeps one answer to which layer is stood on', () {
    expect(linesWriting('= StandingCelLayers('), {
      'lib/src/ui/editor_session_manager.dart': 1,
    });
  });
}
