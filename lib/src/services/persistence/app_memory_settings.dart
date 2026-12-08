import 'package:flutter/foundation.dart';

import '../history_manager.dart';

/// How much memory the app's caches may hold between them, when a person
/// has said so — and how many steps the undo history keeps.
///
/// 🗣️유저 2026-09-11: 「앱이 사용하기로 허가된 메모리? 유저가 커스텀하는?
/// … 유저가 메모리 한계 설정할수있게」. Null is the automatic allowance —
/// every cache on its own device law, which is what the app did before
/// anyone could choose.
///
/// App state, not project state: a machine's memory must not travel inside
/// a `.anicel`.
@immutable
class AppMemorySettings {
  const AppMemorySettings({
    this.allowanceBytes,
    this.undoSteps = HistoryManager.defaultMaxEntries,
    this.aheadSeconds = defaultAheadSeconds,
  });

  /// The allowance a person chose, or null for the automatic one.
  final int? allowanceBytes;

  /// How many steps the undo history keeps ([HistoryManager.maxEntries]).
  ///
  /// 🗣️undo-history-limit-is-settable-Q1 (유저 2026-12-04, through 관제:
  /// 「1번으로하자」): 「메모리 탭의 「실행취소 기록」 줄 옆에 단계 수 칸(기본
  /// 200)을 둔다. 기록 메모리는 지금처럼 허용치 슬라이더가 맡는다」.
  ///
  /// ⚖️Kept with the allowance, in this machine's file — not carried by the
  /// settings that leave as one file (I-142-Q2's 「기계에 묶인」 memory
  /// budget): the option chosen says what the steps cost, objects held in
  /// this machine's memory, and the tab they are set on is this machine's
  /// memory (공통 2026-12-04, the call mine).
  final int undoSteps;

  /// The fewest and the most steps [undoSteps] takes. ⚖️1 to 1000 is
  /// Photoshop's range for its history states (공통 2026-12-04, the
  /// reference mine: the answer named no range).
  static const int fewestUndoSteps = 1;
  static const int mostUndoSteps = 1000;

  /// How many seconds on from the playhead playback's pictures are made
  /// ahead — never further, played or standing, the room left or not.
  ///
  /// 🗣️conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file
  /// Q4 (유저 2026-12-04): 「언제나 N초 앞까지만」 · Q5: 「환경설정 ▸ 메모리에
  /// 「앞서 만들기(초)」 칸 — 기계마다」 — the option chosen: 「기본 10초.
  /// 구형 태블릿은 줄이고 PC 는 늘린다」. ↩️The walk made as far as the room
  /// held: 🔬on the Surface Pro 11, the 1500-cut test file's conte played
  /// filled some 6,000 frames ahead — 9 s at 3.9 cores, mostly let go
  /// unshown when the run stopped (12-04 12:20).
  final int aheadSeconds;

  /// The default [aheadSeconds], and its fewest and most. ⚖️300 s is about
  /// what the room held of the 1500-cut file on the Surface — the walk as it
  /// was — and 1 s a picture's making ahead of a run (캔버스 베이스 2026-12-04,
  /// the call mine: the answer named no range).
  static const int defaultAheadSeconds = 10;
  static const int fewestAheadSeconds = 1;
  static const int mostAheadSeconds = 300;

  static const Object _unset = Object();

  AppMemorySettings copyWith({
    Object? allowanceBytes = _unset,
    int? undoSteps,
    int? aheadSeconds,
  }) => AppMemorySettings(
    allowanceBytes: identical(allowanceBytes, _unset)
        ? this.allowanceBytes
        : allowanceBytes as int?,
    undoSteps: undoSteps ?? this.undoSteps,
    aheadSeconds: aheadSeconds ?? this.aheadSeconds,
  );

  Map<String, dynamic> toJson() => {
    'allowanceBytes': allowanceBytes,
    'undoSteps': undoSteps,
    'aheadSeconds': aheadSeconds,
  };

  /// A stored allowance is a stranger's number: anything that is not a
  /// positive whole number of bytes reads as the automatic one — and a step
  /// count outside [fewestUndoSteps]..[mostUndoSteps], or seconds outside
  /// [fewestAheadSeconds]..[mostAheadSeconds], as the default.
  static AppMemorySettings fromJson(Map<String, dynamic> json) {
    final bytes = json['allowanceBytes'];
    final steps = json['undoSteps'];
    final ahead = json['aheadSeconds'];
    return AppMemorySettings(
      allowanceBytes: bytes is int && bytes > 0 ? bytes : null,
      undoSteps:
          steps is int && steps >= fewestUndoSteps && steps <= mostUndoSteps
          ? steps
          : HistoryManager.defaultMaxEntries,
      aheadSeconds:
          ahead is int &&
              ahead >= fewestAheadSeconds &&
              ahead <= mostAheadSeconds
          ? ahead
          : defaultAheadSeconds,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AppMemorySettings &&
      other.allowanceBytes == allowanceBytes &&
      other.undoSteps == undoSteps &&
      other.aheadSeconds == aheadSeconds;

  @override
  int get hashCode => Object.hash(allowanceBytes, undoSteps, aheadSeconds);
}

/// The app-wide memory settings, on the same idiom as [AppSave.settings].
abstract final class AppMemory {
  static final ValueNotifier<AppMemorySettings> settings =
      ValueNotifier<AppMemorySettings>(const AppMemorySettings());
}
