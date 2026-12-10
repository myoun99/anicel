import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_ledger.dart';

/// 🗣️a-measured-app-makes-no-sound (유저 2026-12-08: 「앞으로 앱 켜서 뭐
/// 확인할때 se행은 뮤트해줘. 컴 쓰는데 그거때문에 소리나네」): a run a
/// session starts makes no sound — its output is mixed, metered and handed
/// to the device as silence (`audio_device`'s `runs_silent` says why
/// there, and its tests hold the silence).
///
/// ⛔A behaviour test cannot hold the switch itself — this suite starts no
/// app. The switch is a name two files must spell alike: the launch that
/// sets it and the output that reads it.
void main() {
  test('drive.ps1 launch sets the switch by the name the sound output '
      'reads, and the output reads it as it opens', () {
    final drive = File('tool/qa/drive.ps1').readAsStringSync();
    expect(drive, contains(r"$env:ANICEL_SILENT = '1'"));

    final device = codeOfLines(
      File(
        'packages/gpu_engine/rust/native/audio_device/src/lib.rs',
      ).readAsStringSync(),
    );
    expect(
      _rustFunction(device, 'fn runs_silent()'),
      contains('var_os("ANICEL_SILENT")'),
    );
    expect(
      _rustFunction(device, 'fn playback_render('),
      contains('heard_unless(runs_silent(), render)'),
    );
  });
}

/// The Rust function [signature] begins, in [code], to the first line that
/// closes it at the margin. ⚠️Not `sourceBodyOf`: it reads a lifetime's
/// quote (`'static`) as a string's.
String _rustFunction(String code, String signature) {
  final start = code.indexOf(signature);
  expect(start, isNot(-1), reason: 'premise: $signature is in the file');
  final end = code.indexOf(RegExp(r'^\}', multiLine: true), start);
  return code.substring(start, end);
}
