import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/source_ledger.dart';

/// 🚨A FRAME IS READ BY THE EXPORT THAT MADE IT (`GpuShown.export`) — its
/// bytes read back, converted for a writer, laid over — and not by the
/// export the app has when the reading comes (`appGpuExportKernels`).
///
/// 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「장치를 잃으면 앱은 꺼지지
/// 않고 새 장치를 열어 사본으로 되살린다」 — and 🗣️유저 2026-12-01 (card
/// the-screen-stands-again-but-the-apps-own-pictures-do-not): 「고쳣으면
/// 메시지안뜨고 알아서 재개하는 방향성아닌가?」. A writer comes to a frame
/// after a wait, and the app may stand on the next engine by then: the
/// app's export is that engine's, and a job of it that names the frame is
/// refused (「a job on one engine named what another engine made」).
/// ↩️A getter of the app's export of now (`appGpuExport`) had a dozen
/// readers — a still's bytes, a PNG's rows, a film's NV12, a GIF's cut, a
/// PSD's rows, a bake's ink, a panel's picture (관제 2026-12-01 09:51:
/// 「남은 자리가 이것 하나인지 grep 으로 세어 같이 닫을 것」).
///
/// ⛔SO THIS SCANS THE SOURCE: the two exports are one in every test that
/// never lets an engine go, which is nearly every test. Who asks for the
/// app's is listed, with what it MAKES of it.
void main() {
  test('no file asks for the app\'s export but those the ledger names, as '
      'often as it says — and each it names still asks', () {
    final found = <String, List<int>>{};
    for (final file in dartFilesUnder('lib')) {
      final asks = _asksForTheApps(file.readAsStringSync());
      if (asks.isNotEmpty) {
        found[libPath(file)] = asks;
      }
    }
    expectCountsMatchLedger(
      {for (final MapEntry(:key, :value) in found.entries) key: value.length},
      {
        for (final MapEntry(:key, value: (count, _)) in _asksTheApps.entries)
          key: count,
      },
      grew:
          'what reads a frame, converts it or lays over it asks the frame '
          '— `frame.export` — which is the export that made it: '
          '`appGpuExportKernels` speaks of whichever engine the app has '
          'by then. Where a frame is MADE of it, the file goes in the '
          'ledger, with what it makes',
      paidOff: 'these ask for it so no more — take them off the list',
      hits: found,
    );
  });

  test('a shot asks for no engine of the app\'s: its tools\' is the one '
      'its target is opened on', () {
    // ⛔A SCAN, BECAUSE NO RUN TELLS THE TWO APART: shot again on the
    // next engine, a target opened on the app's engine of the moment
    // comes out the same picture — after an engine opened on the UI
    // thread with no word, where none was open (`appGpuEngine`).
    final shots = codeOfLines(
      File('lib/src/ui/frame_shots.dart').readAsStringSync(),
    );
    expect(
      shots,
      contains('ScreenTexture.surfaceOfAShot('),
      reason: '⛔premise: the shot opens its target here',
    );
    expect(RegExp(r'\bappGpuEngine\b').allMatches(shots), isEmpty);
  });

  test('every ledger entry says why', () {
    expectEveryEntrySaysWhy({
      for (final MapEntry(:key, value: (_, why)) in _asksTheApps.entries)
        key: why,
    });
  });

  test('the scan counts an ask where it is one — the getter that was '
      'there too — not the set\'s own line, an import that shows it, or '
      'a comment that names it', () {
    const planted = '''
import '../native/app_gpu_engine.dart'
    show KeptOnTheAppsEngine, appGpuExportKernels;

/// Asks [appGpuExportKernels].
final appGpuExportKernels = AppKernels<GpuExport>(GpuExport.new);
GpuExport get appGpuExport => appGpuExportKernels.kept;
Future<void> lay() async {
  final export = await appGpuExportKernels.ready; // appGpuExport
  appGpuExport.read(frame);
}
''';
    expect(_asksForTheApps(planted), [6, 6, 8, 9]);
  });
}

/// Who asks for the app's export, how often, and what it makes of it.
const _asksTheApps = <String, (int, String)>{
  'lib/src/native/app_kernels_ahead.dart': (
    1,
    'the launch compiles the export\'s passes ahead on the engine it '
        'opens: no frame is named',
  ),
  'lib/src/services/media/animated_png_writer.dart': (
    1,
    'filters rows of bytes it is handed, which are no engine\'s: the '
        'export it asks once is the one every row goes through',
  ),
  'lib/src/ui/export/export_frame_renderer.dart': (
    2,
    'makes a film\'s frame and what is drawn over one — each a frame of '
        'the export it asks, laid by that export in the same closure',
  ),
  'lib/src/ui/export/frames_of_pictures.dart': (
    1,
    'makes the frame a page the app draws for itself is laid on',
  ),
  'lib/src/ui/frame_shots.dart': (
    1,
    'a shot makes its frame — on the engine its tools are of, or the '
        'engine refuses it by name and it is shot again on the next',
  ),
};

/// The lines of [source] that ask for the app's export — the set
/// (`appGpuExportKernels`) or a getter of it (`appGpuExport`), once for
/// each time they do: not where the set is declared, shown by an import,
/// or named in a comment.
List<int> _asksForTheApps(String source) {
  final code = codeOfLines(
    source
        .replaceAll('\r\n', '\n')
        .replaceAllMapped(
          RegExp('^import [^;]*;', multiLine: true),
          (directive) => '\n' * '\n'.allMatches(directive[0]!).length,
        ),
  );
  final ask = RegExp(r'(?<!final )\bappGpuExport(Kernels)?\b');
  return [
    for (final (index, line) in code.split('\n').indexed)
      for (final _ in ask.allMatches(line)) index + 1,
  ];
}
