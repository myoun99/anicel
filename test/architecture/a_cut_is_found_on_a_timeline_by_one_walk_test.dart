import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/project_scratch_folder.dart';

/// 🚨ONE WALK FINDS A CUT BY ITS ID (card conte-view-playback-costs-three-
/// times-the-cpu-on-a-1500-cut-file, 2026-12-03).
///
/// The session's cut stood in, the layer and timeline controllers' cut and
/// the storyboard legend's rows each walked the timeline's tracks and their
/// cuts by hand to find one cut — four spellings of the walk
/// `cutPositionOf` · `cutPositionOnCurrentTimeline`
/// (`lib/src/models/cut_position.dart`) make once a project. The first was
/// asked of every frame a conte run signs, over 1500 cuts.
///
/// ⛔A behaviour test cannot hold this: a walk written by hand finds the
/// right cut. What gives one away is its shape — a loop over a project's
/// tracks, one over that track's cuts inside it, and the id compared there —
/// so that is what is scanned for.
///
/// ↩️It saw the id compared as a [CutId] alone, over a project named
/// without a call: the conte paper's pictures and the export's conte
/// cells compared the id's string, the first over
/// `repository.requireProject().tracks`, and walked every cut a picture
/// (card conte-paper-scans-every-cut-for-each-picture, 2026-12-13).
void main() {
  /// The files under [root] that walk a project's tracks for a cut's id by
  /// hand.
  List<String> walkersUnder(String root) => [
    for (final file in dartFilesUnder(root))
      if (_walksByHand(file.readAsLinesSync()))
        file.path.replaceAll(r'\', '/'),
  ];

  test('nothing under lib/ walks the tracks for a cut by its id but the one '
      'walk', () {
    expect(
      walkersUnder('lib'),
      isEmpty,
      reason:
          'a cut by its id is `cutPositionOnCurrentTimeline(project, id)` — '
          'or, across every timeline, `cutPositionOf`',
    );
  });

  test('🚨the scan sees a walk written by hand when there is one', () {
    final planted = Directory.systemTemp.createTempSync('anicel-cut-walk');
    deleteAfterSessionEnds(planted);
    File('${planted.path}/by_hand.dart').writeAsStringSync(
      'Cut? find(Project project, CutId id) {\n'
      '  for (final track in project.tracks) {\n'
      '    for (final cut in track.cuts) {\n'
      '      if (cut.id == id) {\n'
      '        return cut;\n'
      '      }\n'
      '    }\n'
      '  }\n'
      '  return null;\n'
      '}\n',
    );
    File('${planted.path}/by_its_string.dart').writeAsStringSync(
      'Cut? find(String id) {\n'
      '  for (final track in session.repository.requireProject().tracks) {\n'
      '    for (final cut in track.cuts) {\n'
      '      if (cut.id.value == id) {\n'
      '        return cut;\n'
      '      }\n'
      '    }\n'
      '  }\n'
      '  return null;\n'
      '}\n',
    );
    File('${planted.path}/a_track_by_its_id.dart').writeAsStringSync(
      'Track? find(Project project, TrackId id) {\n'
      '  for (final track in project.tracks) {\n'
      '    if (track.id == id) {\n'
      '      return track;\n'
      '    }\n'
      '  }\n'
      '  return null;\n'
      '}\n',
    );

    final at = planted.path.replaceAll(r'\', '/');
    expect(walkersUnder(planted.path).toSet(), {
      '$at/by_hand.dart',
      '$at/by_its_string.dart',
    });
  });
}

/// A loop over a project's tracks — the project named or asked for.
final _tracksLoop = RegExp(
  r'^\s*for \(final \w+ in [\w.()]*\.tracks(OfEveryTimeline)?\) \{\s*$',
);

/// A loop over a track's cuts, naming the cut.
final _cutsLoop = RegExp(r'^\s*for \(final (\w+) in \w+\.cuts\) \{\s*$');

/// An id compared — the id or its string — naming whose.
final _idCompared = RegExp(r'^\s*if \((\w+)\.id(\.value)? == ');

/// Whether [lines] hold a loop over tracks, a loop over its cuts on the
/// next line, and that cut's id compared on the line after.
bool _walksByHand(List<String> lines) {
  for (var at = 0; at + 2 < lines.length; at += 1) {
    if (!_tracksLoop.hasMatch(lines[at])) {
      continue;
    }
    final cut = _cutsLoop.firstMatch(lines[at + 1])?.group(1);
    final compared = _idCompared.firstMatch(lines[at + 2])?.group(1);
    if (cut != null && compared == cut) {
      return true;
    }
  }
  return false;
}
