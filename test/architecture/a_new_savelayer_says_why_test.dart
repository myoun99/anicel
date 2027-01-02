// 🚨A saveLayer SAYS WHY IT IS ONE (유저 2026-08-28, board `savelayer-ledger`,
// Q-savelayer-scope = 1: the code stays, the law is written and a ledger is
// hung on it).
//
// THE LAW: pixels somebody SAMPLES or KEEPS are a `ui.Image`; a finished
// picture that only has an alpha, a blend or a filter laid over it as one is
// a `saveLayer`. A layer is a buffer as large as what it goes around and a
// pass of its own on the GPU, made again every time it is painted — so a new
// one is asked what it is for before it is there.
@TestOn('vm')
library;

import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/source_ledger.dart';

/// What each `saveLayer` of a file is for, in the order they stand in it. One
/// that goes takes its line with it.
const _whys = <String, List<String>>{
  'lib/src/ui/camera/under_the_cameras_dim.dart': [
    'the lines a painter draws past the camera\'s frame are darkened in '
        'their own colours: black over them would lie on the canvas between '
        'them as well, which is dimmed already',
  ],
  'lib/src/ui/canvas/flip_hud_overlay.dart': [
    'the column is drawn whole, then both its ends are eaten away by a '
        'gradient: over the canvas itself the gradient would eat the artwork',
    'the rail likewise: its wash and its labels, faded across and at its ends',
  ],
  'lib/src/ui/canvas/selection_ants_painter.dart': [
    'the outline under the hand and its copies are one outline round them '
        'all: each one\'s inside takes out the lines of the others that '
        'cross it, and over the canvas itself would take the artwork',
  ],
  'lib/src/ui/canvas/surface_paint/surface_paint_pass.dart': [
    'a stroke that erases as it is drawn clears the cel\'s pixels alone, not '
        'the paper and the panel under them (R14)',
    'a colour matrix does not ride a coordinate laid through a shader: '
        'Impeller takes it otherwise than on an image (10-28)',
  ],
  'lib/src/ui/color/color_square_panel.dart': [
    'three colours laid over one another share one edge: on the panel itself '
        'each would cut its own, and the lowest would show in it (F-757)',
  ],
  'lib/src/ui/text/canvas_letter_passes.dart': [
    'the colour\'s own alpha, round the hard letters: a paint\'s alpha is '
        'taken before its filter, and would be read as cover (10-07)',
    'letters drawn as cover come down through one filter, whole or not at '
        'all: a cliff at half, which no paint of theirs makes',
  ],
  'lib/src/ui/timesheet/document_painter/timesheet_xdts_logo_pass.dart': [
    'the logo\'s darkness is cut to the logo\'s own alpha before it lies on '
        'the sheet: on the sheet itself the cut would take the sheet',
    'the logo as every sheet prints an image, through a filter or a blend '
        'that print has no paint for',
  ],
};

void main() {
  test('a saveLayer is in the ledger, with what it is a layer for', () {
    final found = <String, List<int>>{};
    for (final file in dartFilesUnder('lib')) {
      final lines = codeOfLines(file.readAsStringSync()).split('\n');
      for (final (index, line) in lines.indexed) {
        for (final _ in _saveLayer.allMatches(line)) {
          (found[libPath(file)] ??= []).add(index + 1);
        }
      }
    }
    expectCountsMatchLedger(
      {for (final MapEntry(:key, :value) in found.entries) key: value.length},
      {for (final MapEntry(:key, :value) in _whys.entries) key: value.length},
      grew: 'a new saveLayer: is it a finished picture that only has an alpha, '
          'a blend or a filter laid over it as one? Then write here what for. '
          'Pixels that are sampled or kept are a ui.Image instead',
      paidOff: 'a saveLayer is gone: its line goes from the ledger too',
      hits: found,
    );
  });

  test('each of its lines says something', () {
    expectEveryEntrySaysWhy({
      for (final MapEntry(key: path, value: whys) in _whys.entries)
        for (final (index, why) in whys.indexed) '$path #${index + 1}': why,
    });
  });

  test('what it looks for is what the app calls it', () {
    expect(_saveLayer.hasMatch('      _canvas.saveLayer(rect, paint);'), isTrue);
    expect(_saveLayer.hasMatch('    ..saveLayer('), isTrue);
    expect(_saveLayer.hasMatch(codeOf('  /// a `saveLayer(` a group')), isFalse);
  });
}

/// A call of `Canvas.saveLayer`.
final _saveLayer = RegExp(r'\bsaveLayer\s*\(');
