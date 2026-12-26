import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/engine_tile_ledger.dart';

import '../helpers/dart_sources.dart';

/// 🚨WHAT THE ENGINE REFUSES IS THROWN BY NAME ([GpuRefused]), wherever it
/// is met: the app says a job its graphics device refused by that name
/// alone (`EngineRefusals`, 🗣️gpu-canonical-store-Q14, 유저 2026-11-11:
/// 「공통 알림 창으로 한 번 알린다」), so a refusal thrown bare is one never
/// said.
void main() {
  test('the engine\'s library throws nothing as a bare state error', () {
    final library = File(
      'packages/gpu_engine/lib/gpu_engine.dart',
    ).readAsStringSync();
    expect(
      'throw GpuRefused(_lastError())'.allMatches(library),
      isNotEmpty,
      reason: '⛔premise: the library is read',
    );
    expect('StateError('.allMatches(library), isEmpty);
  });

  // ⚠️By its source: past both budgets a store falls short only where the
  // driver refuses a page, which no test has one do.
  test('room the device has not for tiles asked of it is a refusal, and a '
      'cause of its own', () {
    final ledger = File(
      'lib/src/native/engine_tile_ledger.dart',
    ).readAsStringSync();
    // One place makes the room and refuses for want of it
    // (`_allPlaced`), told by each that asks it what it was short of:
    // a landing, a store, a landing finished unwaited.
    expect(
      'throw TileRoomRefused('.allMatches(ledger),
      hasLength(1),
      reason: 'one place refuses for want of room',
    );
    expect(
      'throw TileRoomRefused(refused(placed))'.allMatches(ledger),
      hasLength(1),
    );
    for (final short in [
      'the device lands ',
      'the device stores ',
      'the device puts ',
    ]) {
      expect(
        RegExp(
          r"\(\w+\) =>\s*'" + RegExp.escape(short),
        ).hasMatch(ledger),
        isTrue,
        reason: short,
      );
    }
    expect(TileRoomRefused('none'), isA<GpuRefused>());
    expect(TileRoomRefused('none'), isNot(isA<GpuReadFailed>()));
  });

  // ⚠️The engine's own words, by its source; as they come from it, `the_
  // canvas_says_a_frame_the_engine_refused_test.dart` has them read.
  test('a job past what a page holds is read as one, and a refusal of the job '
      'itself apart from one of a device that is gone or a thing freed', () {
    final refusals = [
      for (final file in filesUnder(
        'packages/gpu_engine/rust/src/kernels/composite',
      ))
        ...RegExp(
          r'fail\(format!\("([^"]*a page holds[^"]*)"',
        ).allMatches(file.readAsStringSync()).map((said) => said[1]!),
    ];
    expect(refusals, hasLength(3), reason: '⛔premise: the engine is read');
    for (final said in refusals) {
      expect(GpuRefused(said).ofMoreThanAPage, isTrue, reason: said);
    }
    for (final (words, more, itself) in [
      (
        'a body handed over unwaited failed: step 0 runs on 51983 tiles; '
            'a page holds 32767',
        true,
        true,
      ),
      ('a row reads 9000 tiles at once; a page holds 2048', true, true),
      ('no room', false, true),
      ('the graphics device is gone', false, false),
      ('a plan was asked after it was freed', false, false),
    ]) {
      final other = GpuRefused(words);
      expect(other.ofMoreThanAPage, more, reason: words);
      expect(other.ofTheJobItself, itself, reason: words);
    }
  });

  test('a refusal met on the isolate a device opens on comes back as one', () {
    expect(
      GpuEngine.opening(_noDevice),
      throwsA(
        isA<GpuRefused>().having((error) => error.message, 'why', 'no device'),
      ),
    );
  });
}

/// An opener the device refuses, as `GpuEngine.onFlutterAdapter` is where
/// Flutter gives no adapter.
GpuEngine _noDevice() => throw GpuRefused('no device');
