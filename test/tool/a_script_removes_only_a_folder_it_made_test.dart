import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';

/// 🚨A SCRIPT REMOVES WHOLE ONLY A FOLDER IT MADE (관제 2027-01-01, card
/// a-hook-test-began-removing-the-users-appdata): a test set `LOCALAPPDATA`
/// to a folder of its own and removed it at its end. The line that set it
/// was taken out and the one that removed it stayed, and seven minutes of
/// the user's own AppData went — the analyzer's cache, which stood first —
/// before somebody read `rm`'s complaints.
///
/// So a folder removed by a variable is one the same file made with
/// `mktemp -d`, or lies under such a one. What a tool removes besides is
/// named here with why it is the tool's to remove; a test removes nothing
/// besides.
void main() {
  /// By script, each variable it removes whole and has not made.
  const named = <String, Map<String, String>>{
    'tool/apple_release.sh': {
      'opened': 'the app opened beside its archive, under the round\'s folder',
      'out': 'the round\'s own folder, by its number, made anew',
      'old': 'all but the three newest rounds, by their numbers',
    },
    'tool/bake_dxil.sh': {
      'bake': 'build/dxil_bake, as it is written in the file',
      'release': 'the dxil folder of the release build it bakes into',
      'kept': 'files of build/shaders_here this bake did not write',
    },
    'tool/build_floor.sh': {
      'folder': 'one build\'s fingerprint beside the crates\' folder',
    },
    'tool/cargo_turn.sh': {
      'SHARED_TARGET': 'the crates\' build folder, where its drive is full',
      'TURN': 'the turn this run holds, or one whose holder is gone',
      'at': 'the landing\'s checkout, where it is no checkout any more',
    },
    'tool/flutter_engine/lay_android.sh': {
      'beside': 'the folder it lays in, before the move',
      'place': 'the engine\'s folder of this version, laid anew',
    },
    'tool/lane.sh': {
      'd': 'a lane\'s folder that git lists no more and that has no .git',
      'p': 'the worktree of the lane dropped or landed',
      'left': 'a gates\' folder whose land is gone',
      'GATES_IN': 'this land\'s gates\' folder, by its own number',
      'out': 'the gates\' words, read by now',
      'turn': 'a land\'s turn whose holder is gone',
      '1': 'a turn this run holds, or one whose holder is gone',
      'one': 'the turn of landing what is firm, held by this run',
      'note': 'the build/ of a lane that is gone, as the note beside it says',
    },
    'tool/msix_pack.sh': {
      'out': 'build/windows/msix, as it is written in the file',
    },
    'tool/run.sh': {
      'CACHE': 'exes of its own that no tool has run for days',
    },
    'tool/shed_idle_builds.sh': {
      'tree': 'what stands in the build/ of a worktree git lists',
    },
  };

  /// A name the machine gives: one of these is never named above.
  const machines = {
    'LOCALAPPDATA', 'APPDATA', 'USERPROFILE', 'HOME', 'TEMP', 'TMP', //
    'TMPDIR', 'XDG_CACHE_HOME', 'FLUTTER_ROOT', 'PWD', 'OLDPWD',
  };

  final given = RegExp(
    r'(?:^|[\s;(])(\w+)="?(?:(\$\(mktemp -d\b)|\$\{?(\w+)\}?/)?',
  );
  final removes = RegExp(
    r'\brm\s+(?:-\w+\s+)*(?:-\w*[rR]\w*|--recursive)\s+([^;&|]*)',
  );
  final found = RegExp(r'\bfind\s+("?\$\S+)\s.*(?:-delete|\brm\s+-\w*r)');
  final variable = RegExp(r'\$\{?(\w+)');

  Set<String> removedUnmade(String script) {
    final made = <String>{};
    final unmade = <String>{};
    final lines = script.replaceAll(RegExp(r'\\\r?\n\s*'), ' ').split('\n');
    for (final line in lines) {
      // A note; or a case of the guard's test, whose words it only reads.
      if (line.trimLeft().startsWith('#') || line.startsWith('n "')) continue;
      for (final it in given.allMatches(line)) {
        it[2] != null || made.contains(it[3])
            ? made.add(it[1]!)
            : made.remove(it[1]);
      }
      for (final it in [
        ...removes.allMatches(line),
        ...found.allMatches(line),
      ]) {
        for (final word in it[1]!.split(RegExp(r'\s+'))) {
          final name = variable.firstMatch(word)?[1];
          if (name != null && !made.contains(name)) unmade.add(name);
        }
      }
    }
    return unmade;
  }

  test('what each removes besides is named, and nothing else is', () {
    final scripts = [
      for (final folder in ['tool', '.githooks'])
        for (final file in filesUnder(folder))
          if (file.path.endsWith('.sh') || folder == '.githooks') file,
    ];
    expect(scripts.length, greaterThan(40), reason: '⛔premise');
    expect({
      for (final script in scripts)
        if (removedUnmade(script.readAsStringSync()) case final names
            when names.isNotEmpty)
          script.path.replaceAll(r'\', '/'): names,
    }, named.map((path, names) => MapEntry(path, names.keys.toSet())));
  });

  test('no test is named, and no name the machine gives', () {
    expect(named.keys.where((path) => path.endsWith('_test.sh')), isEmpty);
    expect(
      named.values.expand((names) => names.keys).where(machines.contains),
      isEmpty,
    );
  });

  test('the one that did it is seen, and the ways that are its own are '
      'not', () {
    const trap = "trap 'rm -rf \"\$LOCALAPPDATA\" \"\$own\"' EXIT";
    const makes = 'LOCALAPPDATA="\$(mktemp -d)"';
    expect(removedUnmade('own=\$(mktemp -d)\n$trap'), {'LOCALAPPDATA'});
    expect(removedUnmade('own=\$(mktemp -d)\nexport $makes\n$trap'), isEmpty);
    expect(
      removedUnmade('own=\$(mktemp -d)\n$trap\nexport $makes'),
      {'LOCALAPPDATA'},
      reason: 'made after is not made yet',
    );
    expect(removedUnmade('T=\$(mktemp -d)\nT=\$1\nrm -rf "\$T"'), {'T'});
    expect(removedUnmade('T=\$(mktemp -d)\nU="\$T/a"\nrm -r "\$U"'), isEmpty);
    expect(removedUnmade(r'rm -f -r ${HOME}'), {'HOME'});
    expect(removedUnmade(r'rm -f "$HOME/a"'), isEmpty);
    expect(
      removedUnmade('find "\$X/b" -type f \\\n  -exec rm -rf {} +'),
      {'X'},
    );
    expect(removedUnmade(r'# rm -rf "$HOME"'), isEmpty);
    expect(removedUnmade(r'''n "a case" 'rm -rf "$X"' remove'''), isEmpty);
  });
}
