import '../../services/brush_stroke_commit_data.dart';
import '../../services/commands/brush_stroke_history_command.dart';
import '../../services/history_manager.dart';
import '../../services/last_stroke_slot.dart';
import 'sheet_stroke_across.dart';
import 'sheet_windows.dart';

/// The last stroke drawn on a sheet, in each window it was kept in — told to
/// the app's [LastStrokeSlot], and laid there again as one step (확정:
/// 「일반상태=마지막 스트로크 재입력」, 유저 2026-09-24).
final class SheetLastStroke implements LaysAStrokeAgain {
  SheetLastStroke({
    required SheetStrokeGround ground,
    required bool Function() underWay,
    required HistoryGestures Function() history,
    required void Function(SheetWindow window, BrushStrokeCommitData stroke)
    commit,
  }) : _ground = ground,
       _underWay = underWay,
       _history = history,
       _commit = commit;

  final SheetStrokeGround _ground;

  /// Whether a stroke is being drawn on the sheet now.
  final bool Function() _underWay;
  final HistoryGestures Function() _history;
  final void Function(SheetWindow window, BrushStrokeCommitData stroke)
  _commit;

  /// Null on a sheet whose app keeps none.
  LastStrokeSlot? slot;

  /// What the stroke under way has landed so far, by the window's id.
  final Map<String, BrushStrokeCommitData> _landing = {};

  Map<String, BrushStrokeCommitData> _last = const {};

  /// [stroke] landed in [window], cut to what the window keeps.
  void landed(SheetWindow window, BrushStrokeCommitData stroke) =>
      _landing[window.id] = stroke.withoutPromotion();

  /// The stroke is down whole.
  void ended() {
    if (_landing.isEmpty) {
      return;
    }
    _last = Map.of(_landing);
    _landing.clear();
    slot?.holdOf(this, [..._last.values]);
  }

  /// Whether [window] takes ink now — one that takes none any more says why,
  /// as it does to a stroke.
  bool _takesInk(SheetWindow window) {
    if (window.refusal case final why?) {
      _ground.refuse(why);
      return false;
    }
    return _ground.mayMark(window);
  }

  /// The sheet shows other boxes than it did, [before].
  void windowsMoved(List<SheetWindow> before) {
    if ((_kept(before) != null) != canLayAgain) {
      slot?.standsOtherwise(this);
    }
  }

  /// The sheet's ink is taken away.
  void gone() => slot?.letGoOf(this);

  /// The boxes the last stroke was kept in, of [windows] — null where one
  /// of them is not there: it is laid whole or not at all.
  List<SheetWindow>? _kept(List<SheetWindow> windows) {
    final there = [
      for (final window in windows)
        if (_last.containsKey(window.id)) window,
    ];
    return there.isEmpty || there.length < _last.length ? null : there;
  }

  @override
  bool get canLayAgain => _kept(_ground.strokeWindows) != null;

  @override
  void layAgain() {
    final windows = _kept(_ground.strokeWindows);
    // A pen down on the sheet has its own line open.
    if (windows == null || _underWay() || !windows.every(_takesInk)) {
      return;
    }
    final line = _history().open(BrushStrokeHistoryCommand.label);
    try {
      for (final window in windows) {
        _commit(window, _last[window.id]!);
      }
    } finally {
      line.close();
    }
  }
}
