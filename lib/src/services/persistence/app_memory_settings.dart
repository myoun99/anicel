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

  static const Object _unset = Object();

  AppMemorySettings copyWith({
    Object? allowanceBytes = _unset,
    int? undoSteps,
  }) => AppMemorySettings(
    allowanceBytes: identical(allowanceBytes, _unset)
        ? this.allowanceBytes
        : allowanceBytes as int?,
    undoSteps: undoSteps ?? this.undoSteps,
  );

  Map<String, dynamic> toJson() => {
    'allowanceBytes': allowanceBytes,
    'undoSteps': undoSteps,
  };

  /// A stored allowance is a stranger's number: anything that is not a
  /// positive whole number of bytes reads as the automatic one — and a step
  /// count outside [fewestUndoSteps]..[mostUndoSteps], as the default.
  static AppMemorySettings fromJson(Map<String, dynamic> json) {
    final bytes = json['allowanceBytes'];
    final steps = json['undoSteps'];
    return AppMemorySettings(
      allowanceBytes: bytes is int && bytes > 0 ? bytes : null,
      undoSteps:
          steps is int && steps >= fewestUndoSteps && steps <= mostUndoSteps
          ? steps
          : HistoryManager.defaultMaxEntries,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AppMemorySettings &&
      other.allowanceBytes == allowanceBytes &&
      other.undoSteps == undoSteps;

  @override
  int get hashCode => Object.hash(allowanceBytes, undoSteps);
}

/// The app-wide memory settings, on the same idiom as [AppSave.settings].
abstract final class AppMemory {
  static final ValueNotifier<AppMemorySettings> settings =
      ValueNotifier<AppMemorySettings>(const AppMemorySettings());
}
