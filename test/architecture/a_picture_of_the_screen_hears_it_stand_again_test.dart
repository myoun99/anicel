import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/source_ledger.dart';

/// 🚨THE SCREEN STOOD AGAIN IN A CONTEXT MADE ANEW (board
/// the-screen-stands-again-but-the-apps-own-pictures-do-not, 검증
/// 2026-11-26 — 관제: 「문 하나(LostScreen.stoodAgain) + 소스 스캔 래칫」): a
/// picture made in the screen's context before draws empty after. Every
/// file that makes one, or keeps one, hears the stand through the one door
/// — `LostScreen.stoodAgain`, or what is built on it: the look of a holder
/// with no lifetime (`ScreenStandsSeen`) and the hearing of a render
/// object or a widget's state (`DrawnAgainWhenTheScreenStands`,
/// `ShownAgainWhenTheScreenStands`) — or is on the ledger with why it
/// keeps nothing a screen shows after.
///
/// ⚠️A SCAN, so it sees what it is told to look for: the calls that make a
/// picture ([_makes], and the door `pictureOf` where its file imports it),
/// and a picture kept in a field or a collection ([_keeps]). A holder that
/// keeps one some other way is the reviewer's to see.
void main() {
  test('every file that makes or keeps a picture of the screen hears it '
      'stand again, or says why it keeps none past it', () {
    final found = <String>{};
    final hits = <String, List<String>>{};
    final hearing = <String>[];
    for (final file in dartFilesUnder('lib')) {
      final code = codeOfLines(file.readAsStringSync());
      final why = [
        if (_makes.hasMatch(code)) 'makes',
        if (_door.hasMatch(code) && code.contains('sync_image_upload.dart'))
          'the door',
        if (_keeps.hasMatch(code)) 'keeps',
      ];
      if (why.isEmpty) {
        continue;
      }
      final path = libPath(file);
      if (_hears.hasMatch(code)) {
        hearing.add(path);
        continue;
      }
      found.add(path);
      hits[path] = why;
    }
    expect(
      hearing,
      isNotEmpty,
      reason: '⛔premise: the holders that hear it are seen',
    );
    expectSetMatchesLedger(
      found,
      _ledger.keys,
      unledgered: 'makes or keeps a picture of the screen and does not hear '
          'it stand again — hear it (LostScreen.stoodAgain), or ledger why '
          'nothing it makes outlives the stand',
      paidOff: 'is ledgered and makes or keeps no picture, or hears the '
          'stand now — take it off the ledger',
      hits: hits,
    );
    expectEveryEntrySaysWhy(_ledger);
  });
}

final _hears = RegExp(
  r'LostScreen\.stoodAgain|ScreenStandsSeen|DrawnAgainWhenTheScreenStands|'
  'ShownAgainWhenTheScreenStands',
);

final _makes = RegExp(
  r'toImageSync\(|\.toImage\(|uploadRawRgba\(|'
  r'decodeImageFromPixels(?:Sync)?\(|rasterPicture\(|'
  r'instantiateImageCodec\(|decodeImageFromList\(|\.asImage\(\)|'
  r'pictureOfTile\(|chainedPictureOf\(|'
  r'decodeStraightRgbaImage(?:OnAWorker)?\(',
);

final _door = RegExp(r'\bpictureOf\(');

final _keeps = RegExp(
  r'ui\.(?:Image|Picture|ImageShader)\??\s+_\w+\s*[;=]|'
  r'\b(?:List|Map|Set|Queue|Lru|BakeOnceLru|Expando|HeldPictures)<[^;(]*'
  r'\bui\.(?:Image|Picture)\b',
);

const _aDoor =
    'a door: what it makes is its caller\'s to keep, and the keepers hear '
    'the stand';
const _page =
    'renders a page for the shown rasters, which keep it and hear the stand';
const _export =
    'one export render\'s, let go with it — a stand mid-render is its '
    'failure to say, not a picture left on screen';
const _inTheCall = 'made, read back or drawn, and let go inside the call';
const _tile =
    'draws one period of a pattern for the `RepeatedTile` that keeps it, '
    'which draws it again once the screen stands again';

const _ledger = <String, String>{
  'lib/src/services/brush_tip_image_codec.dart':
      'decodes a tip file and reads it back to bytes — $_inTheCall',
  'lib/src/services/import/cel_picture.dart':
      'a probe of the widest upload, disposed — $_inTheCall',
  'lib/src/services/import/raster_cel_import.dart':
      'an import rasters and reads back; the cel keeps bytes — $_inTheCall',
  'lib/src/services/media/straight_rgba_document.dart': _page,
  'lib/src/services/media/video_viewer_document.dart': _page,
  'lib/src/services/media/viewer_document.dart': _page,
  'lib/src/ui/media/audio_viewer_document.dart': _page,
  'lib/src/services/straight_rgba_image.dart': 'the upload $_aDoor',
  'lib/src/ui/canvas/ants_strip.dart': _tile,
  'lib/src/ui/canvas/paper_background.dart': _tile,
  'lib/src/ui/canvas/chained_picture.dart': 'the chain\'s $_aDoor',
  'lib/src/ui/canvas/raster_picture.dart': 'the raster $_aDoor',
  'lib/src/ui/frame_shots.dart':
      'pictures a frame the engine made for whoever it hands it to — '
      '$_aDoor',
  'lib/src/ui/brush/tool_cursor_look.dart':
      'a cursor drawn and read back to bytes — $_inTheCall',
  'lib/src/ui/canvas/surface_paint/surface_paint_pass.dart':
      'a region rastered at 100% and drawn inside the one paint — '
      '$_inTheCall',
  'lib/src/ui/debug/screen_check.dart':
      'a debug check reading its own pattern back — $_inTheCall',
  'lib/src/ui/gpu_fences.dart': 'a one-pixel fence — $_inTheCall',
  'lib/src/ui/playback/paper_under_ink.dart':
      'the paper under a sheet\'s ink read back to bytes, and let go of — '
      '$_inTheCall',
  'lib/src/ui/screen_canary.dart':
      'a one-pixel ask of the screen\'s context — $_inTheCall',
  'lib/src/ui/text/canvas_letter_plate.dart':
      'a plate rastered and read back into its bytes — $_inTheCall',
  'lib/src/ui/canvas/deferred_image_disposal.dart':
      'keeps a picture only to dispose of it past the frames still drawing '
      'it',
  'lib/src/ui/export/export_dialog.dart': _export,
  'lib/src/ui/timesheet/paint_timesheet_page.dart':
      'draws a page with the pictures it is handed — $_inTheCall',
  'lib/src/ui/export/export_frame_renderer.dart': _export,
  'lib/src/ui/export/export_timesheet_render.dart': _export,
  'lib/src/ui/export/offscreen_raster.dart': _export,
  'lib/src/ui/export/sheet_ink_picture.dart': _export,
  'lib/src/ui/export/sheet_strata_rows.dart': _export,
  'lib/src/ui/sheet/sheet_image_cache.dart':
      'its own pictures are an export run\'s (SheetImageRun), let go with it; '
      'the screen\'s are the shown rasters\'',
  'lib/src/ui/storyboard_cut_blocks_painter.dart':
      'a paint\'s list of what the thumbnail store keeps; the store hears '
      'the stand',
};
