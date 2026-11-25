// Fills a project with copies of its own cuts until it holds N — the big
// working environment F-534 measures.
//
// 🗣️F-534 (유저 2026-11-01): 「1500컷을 … 채워넣고(한 컷 복제해도 결과가
// 똑같이 테스트 된다면 그렇게해도됨.) … 그냥 s5_ba 최신파일 보면 컷
// 두개있는데, 그거 두개 복제해서 1500개 채워도 될듯? 그 컷들 충분히
// 무거우니까.」 The copies are made by the app's own 복제 — the cut verb a
// person presses (`CutVerbs.duplicateActiveCut`): the same new row and cel
// ids, the same attach remaps, the same pictures and handwriting carried —
// and written by the app's own save, the one a person's Ctrl+S runs. A
// copier of its own here would be a second duplicate to keep in step with
// the first; the file it made would measure that copier.
//
// ⛔NOT `cut_scale_project.dart`, beside it: that one writes EMPTY default
// cuts, for the timeline's length alone. This one copies real, drawn cuts.
//
// Run with:
//   flutter test tool/cut_clone_project.dart \
//     --dart-define=SOURCE=E:/anicel-f534/S5_BA.anicel \
//     --dart-define=CUTS=20,40 --dart-define=OUT=E:/anicel-f534
//
// ⚠️SOURCE is never written: it is opened, copied from in memory, and each
// file is saved under OUT as `<source name>-<N>cuts.anicel`. Point it at a
// COPY all the same (F-534: 「원본이 아니라 사본으로」). The source's cuts
// are copied in turn — the first, the second … the last, the first again
// — until the project holds N (N at least the cuts it has). The tool
// prints each source cut row by row, so what the copies hold is on the
// screen beside what was asked for.
//
// `flutter test`, not `dart run`, for the reason `cut_scale_project.dart`
// gives: the model chain reaches `dart:ui`. It lives under tool/ so CI's
// bare `flutter test` never walks it. Each file is read back before the
// tool says it is done: opened as the app opens a project, each cut made
// the one worked on, its cut count checked, and its size printed beside
// the others'.
//
// This is a dev tool only: lib/ and test/ do not import it.
// ignore_for_file: avoid_print
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart'
    show anicelProjectSuffix;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart'
    show ProjectFileRead, SaveAsked, readProjectFile;

// The app as the test suite runs it — its engine on the first adapter, its
// own temp and Documents home — which `flutter test` gives files under
// test/ alone. Called, not copied, so the tool runs the app the way every
// test of it does.
import '../test/flutter_test_config.dart' show testExecutable;

/// The project whose cuts are copied, e.g.
/// `--dart-define=SOURCE=E:/anicel-f534/S5_BA.anicel`.
const String _sourceDefine = String.fromEnvironment('SOURCE');

/// Comma-separated cut counts, e.g. `--dart-define=CUTS=20,40`.
const String _cutsDefine = String.fromEnvironment('CUTS');

/// Where the files land, e.g. `--dart-define=OUT=E:/anicel-f534`.
const String _outDefine = String.fromEnvironment('OUT');

Future<void> main() => testExecutable(_fillEach);

void _fillEach() {
  // A plain `test`, so the binding the app's frames and prerender ask for
  // is made here, as a `testWidgets` would make it.
  TestWidgetsFlutterBinding.ensureInitialized();
  test('writes one .anicel per cut count, filled with copies of its '
      'cuts', () async {
    final counts = [
      for (final field in _cutsDefine.split(','))
        if (field.trim().isNotEmpty) int.parse(field.trim()),
    ];
    expect(
      _sourceDefine.isNotEmpty && _outDefine.isNotEmpty && counts.isNotEmpty,
      isTrue,
      reason:
          'Usage: flutter test tool/cut_clone_project.dart '
          '--dart-define=SOURCE=<.anicel> --dart-define=CUTS=20,40 '
          '--dart-define=OUT=<dir>',
    );
    final source = File(_sourceDefine);
    expect(source.existsSync(), isTrue, reason: 'No file at $_sourceDefine');
    final out = Directory(_outDefine)..createSync(recursive: true);
    expect(
      _sameFile(source.parent.path, out.path) &&
          counts.any((count) => _outPath(source, out, count) == source.path),
      isFalse,
      reason: 'OUT would write over SOURCE',
    );

    final written = <({int cuts, int bytes, int cels})>[];
    for (final count in counts) {
      final path = _outPath(source, out, count);
      final clock = Stopwatch()..start();
      await _fill(source.path, count, path);
      final read = await readProjectFile(path);
      final cuts = _cutsOf(read.project);
      expect(cuts.length, count, reason: '$path reads back short');
      _openEachCut(read);
      final cels = cuts.fold(0, (sum, cut) => sum + _celsOf(cut));
      for (final cut in cuts.take(4)) {
        print(
          '  read back: cut ${cut.name} ${cut.layers.length} rows '
          '${_celsOf(cut)} cels',
        );
      }
      final bytes = File(path).lengthSync();
      written.add((cuts: count, bytes: bytes, cels: cels));
      print(
        '$path  $count cuts  $cels cels  '
        '${(bytes / (1 << 20)).toStringAsFixed(1)} MB  '
        '${(clock.elapsedMilliseconds / 1000).toStringAsFixed(1)} s',
      );
    }
    for (final file in written) {
      print(
        '${file.cuts} cuts: '
        '${(file.bytes / file.cuts / (1 << 20)).toStringAsFixed(2)} MB a cut',
      );
    }
  }, timeout: Timeout.none);
}

String _outPath(File source, Directory out, int count) {
  final name = source.uri.pathSegments.last;
  final stem = name.endsWith(anicelProjectSuffix)
      ? name.substring(0, name.length - anicelProjectSuffix.length)
      : name;
  return '${out.path}${Platform.pathSeparator}'
      '$stem-${count}cuts$anicelProjectSuffix';
}

bool _sameFile(String a, String b) =>
    File(a).absolute.path.toLowerCase() == File(b).absolute.path.toLowerCase();

List<Cut> _cutsOf(Project project) => [
  for (final track in project.tracks) ...track.cuts,
];

int _celsOf(Cut cut) =>
    cut.layers.fold(0, (sum, layer) => sum + layer.frames.length);

/// [sourcePath] opened as a project is opened, its cuts copied by 복제 in
/// turn until it holds [count], and saved to [path] as a person saves.
Future<void> _fill(String sourcePath, int count, String path) async {
  final read = await readProjectFile(sourcePath);
  final session = EditorSessionManager(initialProject: read.project);
  try {
    session.projectDoor.settle(read);
    final originals = _cutsOf(read.project);
    expect(
      count,
      greaterThanOrEqualTo(originals.length),
      reason: 'The source already holds ${originals.length} cuts',
    );
    _describe(originals);
    var made = originals.length;
    while (made < count) {
      session.selectCut(originals[made % originals.length].id);
      session.cutVerbs.duplicateActiveCut();
      made += 1;
    }
    await session.projectDoor.saveProjectToFile(
      path,
      asked: SaveAsked.byAPerson,
    );
  } finally {
    session.dispose();
  }
}

/// [read] opened as the app opens a project, and each of its cuts made the
/// one worked on — the file the tool wrote is one the app works in.
void _openEachCut(ProjectFileRead read) {
  final session = EditorSessionManager(initialProject: read.project);
  try {
    session.projectDoor.settle(read);
    for (final cut in _cutsOf(read.project)) {
      session.selectCut(cut.id);
      expect(session.activeCutOrNull?.id, cut.id, reason: 'cut ${cut.name}');
    }
  } finally {
    session.dispose();
  }
}

/// What each source cut holds, row by row — so the card can say how the
/// copied cuts compare with the make-up the user described.
void _describe(List<Cut> cuts) {
  for (final cut in cuts) {
    print('cut ${cut.name}: ${cut.layers.length} rows, '
        '${_celsOf(cut)} cels, ${cut.duration} frames');
    for (final layer in cut.layers) {
      print('  ${_rowOf(layer)}');
    }
  }
}

String _rowOf(Layer layer) => [
  layer.kind.name,
  ?layer.mark.process?.name,
  if (layer.attachedToLayerId != null) 'attached',
  '"${layer.name}"',
  '${layer.frames.length} cels',
].join(' ');
