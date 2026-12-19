import 'dart:async';

import 'package:anicel/src/native/encoder_patience.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🚨A BUSY MOVIE ENCODER IS WAITED FOR, ONE THAT HAS STOPPED IS GIVEN UP,
/// AND THE APP HAS ITS TURNS MEANWHILE ([untilTheEncoderIsDone]; 관제
/// 2026-12-19, card an-android-movie-export-dies-when-the-encoder-is-busy-
/// for-a-tenth-of-a-second) — the law alone, its naps counted and not
/// slept. The export over a real writer is `qa_video_encoder_test.dart`.
void main() {
  /// What the wait says of [steps], the last of them said for ever, how
  /// often it asked and how often it gave the app a turn.
  Future<({bool said, int asks, int turns})> waited(
    List<EncoderStep> steps, {
    bool Function(int turns)? leaveOff,
  }) async {
    var asks = 0;
    var turns = 0;
    final said = await runZoned(
      () => untilTheEncoderIsDone(() {
        asks += 1;
        return steps[asks <= steps.length ? asks - 1 : steps.length - 1];
      }, leaveOff: leaveOff == null ? null : () => leaveOff(turns)),
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, run) {
          turns += 1;
          expect(duration, const Duration(milliseconds: 1));
          return parent.createTimer(zone, Duration.zero, run);
        },
      ),
    );
    return (said: said, asks: asks, turns: turns);
  }

  const still = EncoderStep.still;
  const moving = EncoderStep.moving;

  test('one that is ready is not waited for', () async {
    expect(await waited([EncoderStep.done]), (said: true, asks: 1, turns: 0));
  });

  test('one that refuses is not asked again', () async {
    expect(await waited([still, EncoderStep.refused]), (
      said: false,
      asks: 2,
      turns: 1,
    ));
  });

  test('🎯one that is busy is waited for, a turn of the app\'s between every '
      'two asks', () async {
    expect(
      await waited([...List.filled(400, still), EncoderStep.done]),
      (said: true, asks: 401, turns: 400),
    );
  });

  test('one that has stopped is given up, after ten seconds of naps', () async {
    expect(await waited([still]), (said: false, asks: 10001, turns: 10000));
  });

  test('🚨and what moves starts the count again: a slow one is never given '
      'up', () async {
    final slow = List.filled(9000, still);
    expect(
      await waited([...slow, moving, ...slow, moving, EncoderStep.done]),
      (said: true, asks: 18003, turns: 18002),
    );
  });

  test('a wait nobody needs any more is left off, nothing refused', () async {
    expect(
      await waited([still], leaveOff: (turns) => turns == 3),
      (said: true, asks: 4, turns: 3),
    );
  });
}
