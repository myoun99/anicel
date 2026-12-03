import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🐞유저 2026-12-02: 「콘티패널에서 트랜지션레이어 빈공간 선택범위하고
/// 다른곳 콘티레이어 블록 클릭하면 선택범위 안풀리고 로컬에서는 제대로
/// 풀리네 … 진짜 몇번째 만나는건지 모를정도의 비통일이 또 아직도 또
/// 발생했네」 — T10 (「클릭하고 떼면 뭐든 비우게」): a tap lets go whatever
/// selection is live, and the law has one door
/// (`RangeSelections.clearTimelineSelections`). Each panel host hands its
/// rows' taps that door, never a narrower one: a row's tap letting go of
/// its own kind alone is how the conte panel's taps left another row's band
/// standing.
///
/// The ruler's press is one of them (`onScrubPress` — 유저 2026-12-01, card
/// scrub-lets-the-frame-selection-go: a scrub lets the selections go).
///
/// The hosts are named here by their paths, so a change under them runs
/// this scan (`affected_tests`).
void main() {
  for (final (path, atLeast) in [
    ('lib/src/ui/storyboard_tab_host.dart', 5),
    ('lib/src/ui/timeline_tab_host.dart', 3),
  ]) {
    test('🎯$path hands every tap the one door', () {
      final source = File(path).readAsStringSync();
      final taps = RegExp(
        r'\b(onClear|onTapClear|onScrubPress):\s*([^,]+),',
      ).allMatches(source).toList();
      expect(
        taps.length,
        greaterThanOrEqualTo(atLeast),
        reason: '⛔전제: the scan finds the taps',
      );
      expect(
        [
          for (final tap in taps)
            if (tap.group(2)!.trim() != '_session.clearTimelineSelections')
              '${tap.group(1)}: ${tap.group(2)!.trim()}',
        ],
        isEmpty,
      );
    });
  }
}
