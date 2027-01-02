@TestOn('windows')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/bash_executable.dart';
import '../helpers/project_scratch_folder.dart';

/// 관제 2027-01-02: `end_tree` (tool/end_tree.sh) is the one place of the
/// landing's tools that could end another's processes. Asked here of a made
/// up table of processes, with what ends one written down and nothing ended —
/// so that what is wrong in it can be tried as well.
void main() {
  test('🚨it ends the process, what that started and what those started — and '
      'none whose number only begins or ends alike', () {
    final folder = Directory.systemTemp.createTempSync('a_tree_of_processes');
    deleteAfterSessionEnds(folder);
    final root = folder.path.replaceAll('\\', '/');
    // number: who started it, and its number in Windows.
    const table = {
      1: (1, 9001),
      12: (1, 9012), // the one to end
      34: (12, 9034), // started by it
      56: (34, 9056), // and by that
      120: (1, 9120), // begins alike
      112: (1, 9112), // ends alike
      78: (120, 9078), // theirs
      79: (112, 9079),
      80: (1, 9080), // beside it
      9012: (1, 9999), // wears another's Windows number
    };
    for (final MapEntry(key: pid, value: (parent, windows)) in table.entries) {
      final at = Directory('$root/proc/$pid')..createSync(recursive: true);
      File('${at.path}/ppid').writeAsStringSync('$parent\n');
      File('${at.path}/winpid').writeAsStringSync('$windows\n');
    }
    final law = File('tool/end_tree.sh').readAsStringSync();
    expect(law, contains('/proc/'), reason: 'premise');
    final asked = File('$root/asked.sh')
      ..writeAsStringSync('''
kill() { echo "kill \$*" >>"$root/ended"; }
pkill() { echo "pkill \$*" >>"$root/ended"; }
taskkill() { echo "taskkill \$*" >>"$root/ended"; }
cd "$root" || exit 9
${law.replaceAll('/proc/', 'proc/')}
end_tree 12
''');
    // `cut -d/ -f3` reads /proc/<pid>/ppid; the table stands one word nearer.
    final text = asked.readAsStringSync();
    expect(text, contains('cut -d/ -f3'), reason: 'premise');
    asked.writeAsStringSync(
      text.replaceAll('cut -d/ -f3', 'cut -d/ -f2').replaceAll('\r\n', '\n'),
    );

    final ran = Process.runSync(bashExecutable, [asked.path]);
    expect(ran.exitCode, 0, reason: '${ran.stderr}');
    final ended = File('$root/ended').readAsLinesSync();
    Set<String> numbersOf(String verb) => {
      for (final line in ended)
        if (line.startsWith('$verb ')) line.split(' ').last,
    };
    expect(numbersOf('kill'), {'12', '34', '56'});
    expect(numbersOf('pkill'), {'12', '34', '56'});
    expect(numbersOf('taskkill'), {'9012', '9034', '9056'});
    expect(
      ended.where((line) => line.startsWith('kill -KILL')).last,
      'kill -KILL 12',
      reason: 'the one that starts them goes last',
    );
  });
}
