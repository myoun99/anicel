// 🚨A RECORD IS NEVER ASKED ITS IDENTITY (H108, 2026-11-30).
//
// A record has no identity the language promises, and the AOT compiler
// unboxes one into its fields and boxes it again where it likes — so
// `identical(a, b)` of the very record says no in a profile or release
// build, while the JIT every test runs in says yes. Measured on the
// Surface in profile: the transform box asked whether the resample on its
// way was the one it had begun, by `identical` of a record, and the answer
// was always no — the preview never came up (fixed as an object,
// 8a7591d31). The scan that followed found nine more of the shape: a
// plugin replaced or removed stayed listed with its files gone, a sound's
// windows read never landed, a folder's latest picture was listed among
// its own older ones, and five places did again at every turn what they
// had done already.
//
// What asks identity holds an OBJECT (a class); what a value answers is
// asked by its key — an id, a place.
//
// ⚖️NOT IN test/architecture (관제 2026-11-30: the main PC's landing gate
// timed it out at 5 min — every landing runs that folder). It resolves the
// types of every file under lib/ that calls `identical(` — 329 of them:
// 🔬22 s under `dart` on the Surface, 2.3 of them the first file, ~60 ms
// each after (11-30), 45 s in the tester. No ratchet there resolves types
// to ride on: the others parse only. It reads `lib` by name, so a lane that
// changes lib/ runs it in its affected run, and the wide run runs it.
// 🔬On the main PC it is slower (12-01): 89-124 s under `dart`, 3:00 in
// the tester through the queue — and ~75 s of the `dart` run is the
// analyzer building the element model of all the 330 import, kept in
// memory only: a second pass over the same 330 in the same collection took
// 14 s. The files asked are not what costs.
//
// It is an instrument, so here is what it looks like when it lies:
//   - it reads the analyzer's STATIC types: a record held as `Object`, a
//     type parameter or `dynamic` and handed to `identical` is not seen
//     (on the day this was written one was, `_foldRevisions<T>` called
//     with a record — fixed by place)
//   - only files that spell `identical(` are resolved, which is every file
//     the question can be asked in
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';

void main() {
  test(
    'no identical() under lib/ is handed a record',
    () async {
      final asking = [
        for (final file in dartFilesUnder('lib'))
          if (file.readAsStringSync().contains('identical(')) file.absolute,
      ];
      expect(asking, isNotEmpty, reason: '⛔the scan measured nothing');
      final collection = AnalysisContextCollection(
        includedPaths: [for (final file in asking) file.path],
        sdkPath: _dartSdkBesideThisTester(),
      );
      final offenders = <String>[];
      for (final file in asking) {
        final unit = await collection
            .contextFor(file.path)
            .currentSession
            .getResolvedUnit(file.path);
        if (unit is! ResolvedUnitResult) {
          fail('${libPath(file)} did not resolve: $unit');
        }
        final calls = _Identicals();
        unit.unit.accept(calls);
        for (final call in calls.handedARecord) {
          final line = unit.lineInfo.getLocation(call.offset).lineNumber;
          offenders.add('${libPath(file)}:$line  ${call.toSource()}');
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            'A record asked its identity: AOT says no to the very one. '
            'Hold an object where identity is the question, or ask the '
            'record\'s key.\n${offenders.join('\n')}',
      );
    },
    // ⚖️15 MIN, FROM WHAT WAS MEASURED (2026-12-01, card
    // the-record-identity-scan-times-out-in-the-wide-check — the 5 min
    // before it said nothing of why, and the wide run went red on it).
    // The scan is one thread wanting ~3 min of the main PC's CPU: 3:00
    // through the queue with the machine half busy beside it, its tester's
    // CPU 3:06. A crowd only thins its core — 2:12 to 4:36 in five of
    // master_check's six runs of it, past 5 min in the sixth (a bake shared
    // the machine), twice in the wide run (CPU 3:31 when cut) and in a
    // lane's affected run that took 3:09 alone on the same tree. 15 min
    // held it down to a fifth of a core; a hang is as red at 15 as at 5.
    // ↩️30 since 2026-12-24 (card the-record-identity-scan-runs-past-its-
    // limit-in-a-crowd): its CPU has grown to 4:29, and a lane's affected
    // run, among others', cut it at 15 — 5:53 alone on the same tree.
    timeout: const Timeout(Duration(minutes: 30)),
  );
}

/// The Dart SDK the analyzer reads `dart:` from. `flutter test` runs this
/// in the engine's tester, which is no Dart SDK — Flutter keeps its own at
/// `bin/cache/dart-sdk`, beside the artifacts the tester is one of. Null
/// under `dart`, which the analyzer finds by itself.
String? _dartSdkBesideThisTester() {
  for (var at = File(Platform.resolvedExecutable).parent;
      at.parent.path != at.path;
      at = at.parent) {
    final sdk = Directory('${at.path}${Platform.pathSeparator}dart-sdk');
    if (at.path.endsWith('${Platform.pathSeparator}cache') &&
        sdk.existsSync()) {
      return sdk.path;
    }
  }
  return null;
}

class _Identicals extends RecursiveAstVisitor<void> {
  final List<MethodInvocation> handedARecord = [];

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.methodName.name == 'identical' &&
        node.target == null &&
        node.argumentList.arguments.any(
          (a) => a.argumentExpression.staticType is RecordType,
        )) {
      handedARecord.add(node);
    }
    super.visitMethodInvocation(node);
  }
}
