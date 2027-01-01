import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/one_pass_at_a_time.dart';
import '../models/bitmap_surface.dart';
import '../models/brush_frame_key.dart';
import '../models/standing_place.dart';
import 'history_places.dart';
import 'history_step_scope.dart';
import 'cels_ahead.dart';
import 'command.dart';
import 'memory_pressure_budget.dart';
import 'persistence/volatile_scratch_files.dart';
import 'undo_surface_snapshot.dart';
import 'wait_window.dart';

/// The undo byte budget for THIS machine — physical RAM/8, clamped.
///
/// 유저 확정 (2026-09-07, `undo-commands-audit-Q3` = `ram8`): the undo
/// stack was the last budget in the app still assuming a desktop while
/// the cel store beside it already scaled with the machine
/// (`deviceScaledHotCelBudget`, RAM/4). Two fixed budgets on a 2GB tablet
/// reserved 45% of it between them.
///
/// RAM/8 rather than the store's RAM/4 because the two must SUM to
/// something a small machine survives, and of the pair the store is the
/// one feeding the screen. It is also GIMP's number for the same job
/// (`undo-size`, physical memory / 8).
///
/// ⚠️The ceiling is today's fixed value, so this can only ever LOWER a
/// machine's budget, never raise one. The floor is two full-canvas 4000²
/// transforms (64 MiB each, measured 2026-09-07) — below that the stack
/// cannot hold one edit and its predecessor, which is not a budget but an
/// off switch.
int deviceScaledUndoByteBudget({required int? physicalMemoryBytes}) =>
    deviceScaledBudget(
      physicalMemoryBytes: physicalMemoryBytes,
      divisor: 8,
      floor: 128 * 1024 * 1024,
      ceiling: HistoryManager.retainedByteBudget,
    );

/// The undo/redo stacks. A [ChangeNotifier] so stack-state consumers (the
/// app bar's undo/redo buttons) can subscribe directly: brush strokes
/// execute here from the canvas WITHOUT a session notify, so nothing else
/// would ever tell them a stroke landed.
class HistoryManager extends ChangeNotifier {
  HistoryManager({int maxEntries = defaultMaxEntries})
    : assert(maxEntries > 0),
      _maxEntries = maxEntries;

  /// Undo-depth cap. The stack previously grew for the whole session —
  /// brush strokes land here at drawing speed, so long sessions pinned
  /// thousands of command objects (an accumulation source behind the
  /// progressive brush lag). Deep enough that nobody undoes past it in
  /// practice; the brush coordinator's own bitmap history is far shorter
  /// anyway.
  ///
  /// ↩️The cap every history had, till a person could set it — this is
  /// now its default ([maxEntries]).
  static const int defaultMaxEntries = 200;

  /// Byte cap for the surface snapshots the stack's [RetainedBytesCommand]
  /// entries retain (R19 P3b): undo pixels are bounded even when every
  /// entry is a full-canvas fill — the deepest entries fall off first,
  /// PS-style, and the newest entry always survives.
  ///
  /// ⚠️Now the CEILING rather than the number every machine gets: the
  /// session sets [byteBudget] from RAM ([deviceScaledUndoByteBudget]),
  /// and a machine that will not say how much it has keeps this.
  ///
  /// ⛔It bounded nothing until 2026-09-07. Three of the five commands
  /// that hold pixels misreported their weight — one by 2048× — so the
  /// sweep below never had a total worth sweeping, and the only real
  /// bound on undo pixels was [defaultMaxEntries].
  static const int retainedByteBudget = 512 * 1024 * 1024;

  /// 🚨WHERE PRESSURE PUTS IT. [respondToMemoryPressure] drops the live
  /// budget straight to this and sweeps at once.
  ///
  /// ⚠️A DROP, not the cel store's halving, and deliberately so: an
  /// over-budget cel COOLS (its bytes survive in the cold tier, and
  /// promoting it back costs a decode), while an over-budget undo entry is
  /// DELETED. That asymmetry is why the store can afford a gentle cut and
  /// this cannot afford to keep the bytes at all.
  ///
  /// ⚠️This number is MY judgement, not a measurement (2026-08-27). What is
  /// measured is that the old behaviour was wrong: the stack held its full
  /// 512 MB through a memory warning while the store beside it halved, and
  /// a MOVE retains a PRE and a POST full-canvas surface per confirm — on a
  /// 4000×4000 cel that is 128 MB a transform, so the third or fourth one
  /// crosses half a gigabyte. That is exactly where the user's iPhone died
  /// (「세번째, 네번째 변형쯤에서 말없이 앱 종료됨」).
  ///
  /// ⛔It is not a device-class check. 유저 방침: 구형 기기에서도 돌아야 하고
  /// 「최소 사양을 올려 해결」은 내가 고를 안이 아니다 — so the answer is to
  /// hold less when the OS says to, on every device.
  static const int retainedByteBudgetUnderPressure = 64 * 1024 * 1024;

  /// How many steps the undo stack holds — the oldest fall off past it.
  ///
  /// 🗣️undo-history-limit-is-settable-Q1 (유저 2026-12-04, through 관제:
  /// 「1번으로하자」 — 「횟수 칸 하나」): the memory tab sets it. Lowered,
  /// the steps past it fall off at once, by the code a push past it falls
  /// off by ([_dropPastTheCap]) — not a second way out of the stack.
  int get maxEntries => _maxEntries;
  int _maxEntries;
  set maxEntries(int value) {
    assert(value > 0);
    _maxEntries = value;
    if (_dropPastTheCap()) {
      _revision += 1;
      notifyListeners();
    }
  }

  /// The cap in force. Lowered by [respondToMemoryPressure], never raised —
  /// and the lowers-only guard is now [MemoryPressureBudget]'s, the same
  /// object `BrushFrameStore` holds. This class used to describe that
  /// sharing in a comment while keeping its own copy of the code.
  final MemoryPressureBudget _budget = MemoryPressureBudget.droppingTo(
    normal: retainedByteBudget,
    underPressure: retainedByteBudgetUnderPressure,
  );

  final List<Command> _undoStack = <Command>[];
  final List<Command> _redoStack = <Command>[];

  /// 🚨★★★I-41 — where each entry was made ([HistoryPlaces]): the first
  /// undo walks there, the next one takes the edit back.
  final HistoryPlaces places = HistoryPlaces();

  /// 🗣️F-551-Q1 — the wait window each entry stood behind as it was first
  /// taken: its undo and redo stand behind the same ([stepBehind]).
  final StepWindows windows = StepWindows();

  /// The step the next undo takes back, or null with none.
  Command? get lastStep => _undoStack.lastOrNull;

  /// [step] ends in a move that has just landed, and the next undo takes it
  /// back from there at once ([HistoryPlaces.leftHere]). A step done or
  /// undone meanwhile is the user's next move: it stands as it was made.
  ///
  /// 🗣️F-350 (유저 2026-10-12): 「한번에 바로 삭제해야하는데」. ↩️The conte's
  /// paper wrote a panel and then stood on it, and the first undo only
  /// walked back to where the user had stood before (검증 2026-12-30).
  void leftTheUserHere(Command step) {
    if (identical(lastStep, step)) {
      places.leftHere(step);
    }
  }

  /// Where the next undo's edit was made, or null when nothing says.
  StandingPlace? get undoPlace =>
      _undoStack.isEmpty ? null : places.of(_undoStack.last);

  /// Where the next undo's edit found the user ([HistoryPlaces.foundAt]).
  StandingPlace? get undoFound =>
      _undoStack.isEmpty ? null : places.foundAt(_undoStack.last);

  /// Where the next redo's edit was made, or null when nothing says.
  ///
  /// ⚠️A walk back never says: it is not an edit, so nothing ever stamps
  /// it — which is what keeps a redo from walking to a walk.
  StandingPlace? get redoPlace =>
      _redoStack.isEmpty ? null : places.of(_redoStack.last);

  /// Whether the next undo — or, with [undo] false, the next redo — is a
  /// step a band's move wrote ([carriesTheBand]).
  bool nextCarriesTheBand({required bool undo}) =>
      switch ((undo ? _undoStack : _redoStack).lastOrNull) {
        final step? => carriesTheBand(step),
        null => false,
      };

  /// Whether the next redo walks back ([WalkBack]): no edit, but the user
  /// standing elsewhere once it is taken.
  bool get redoWalksBack => _redoStack.lastOrNull is WalkBack;

  /// Leaves the way back on the redo side — the undo that walked to an edit
  /// calls this, so the redo that answers it walks back (「리두대칭」).
  ///
  /// ⚠️It clears nothing: a walk is not an edit, and the redo stack under
  /// it is still the user's to take.
  ///
  /// One way back at a time: it takes the place of one the last walk left
  /// (card F-624 ②). The user walked off that one's place on their own
  /// before this walk, so it leads where they no longer were. ↩️Each walk
  /// to the same edit stacked one more, and the redos after the edit's
  /// walked the user to each place in turn.
  void leaveWalkBack(WalkBack step) {
    if (redoWalksBack) {
      _redoStack.removeLast();
    }
    _redoStack.add(step);
    _revision += 1;
    notifyListeners();
  }

  /// Whether there is an undo — a gesture's line still being written is
  /// one ([HistoryGestures]): the undo puts it up and takes it back.
  bool get canUndo => _undoStack.isNotEmpty || gestures._holding != null;

  bool get canRedo => _redoStack.isNotEmpty;

  /// What the ↶ button shows: [canUndo] — but as it stood before the step
  /// filed last, while that one is still to be told what it changed
  /// ([_toBeTold]): told it changed nothing it goes, and a button lit for
  /// it would have blinked (🗣️유저 2026-08-12: 「한프레임 보이는건
  /// 무조건걸리고 싫어」).
  ///
  /// ⛔Not what a press asks: a step not told yet is undone as any other.
  bool get showsUndo => _toBeTold?.couldUndo ?? canUndo;

  /// What the ↷ button shows: [canRedo], as [showsUndo] is [canUndo] —
  /// the steps the last edit let go of may come back with it.
  bool get showsRedo => canRedo || (_toBeTold?.undone.isNotEmpty ?? false);

  int get undoCount => _undoStack.length;

  int get redoCount => _redoStack.length;

  /// The cap in force, which the session sets from the machine's RAM
  /// ([deviceScaledUndoByteBudget]). Assigning states a new normal;
  /// pressure lowers it separately and is never raised by that act.
  int get byteBudget => _budget.bytes;

  /// 🚨★★★**AND THE PARKING ROOM'S CEILING, FROM THIS ONE CALL.** A
  /// parked payload is this budget spent somewhere else — it is in the
  /// 휘발성 room precisely because RAM had no space for it — so the room
  /// may weigh what the stack was allowed to weigh, and the two numbers
  /// must not be settable apart. 유저 확정 2026-09-10.
  ///
  /// ⛔Pressure does NOT come through here. [_budget] alone drops when the
  /// OS says RAM is tight; the room is not RAM, and shedding history to
  /// relieve memory it was never holding would be the ceiling answering a
  /// question that was not asked of it.
  set byteBudget(int value) {
    _budget.bytes = value;
    VolatileScratchFiles.allow(this, value);
  }

  /// Bytes the snapshot entries currently report — BOTH stacks
  /// (accumulation-guard oracle).
  ///
  /// 🚨REDO COUNTS. [_step] moves an entry between the stacks without
  /// changing what it holds, so a version of this that only walked
  /// [_undoStack] watched half a gigabyte leave the books by being
  /// undone — and a memory warning arriving right then freed nothing,
  /// because by the budget's own reckoning there was nothing to free.
  int get retainedBytes =>
      retainedBytesOf(_undoStack, undone: false) +
      retainedBytesOf(gestures._held, undone: false) +
      retainedBytesOf(_redoStack, undone: true);

  /// Collects everything executed inside [body] into ONE undo entry.
  ///
  /// ⑨ needs it: deleting a row SELECTION is several coordinator verbs, and
  /// each already knows how to compose its own cascade (a folder dissolves,
  /// a base takes its riders with it). Asking them to hand commands back
  /// instead of running them would mean rewriting every one of those
  /// branches; wrapping the executor leaves them intact and still gives the
  /// user what they did — one gesture, one undo.
  ///
  /// Nesting is a no-op (the outermost group wins), so a verb that groups
  /// internally stays safe to call from inside one.
  ///
  /// A [body] that throws did nothing: what it had done so far is undone, and
  /// what it threw goes on to the caller. 🐛2026-12-22 (상담): it was left as
  /// it stood with no undo of it — a sheet that could not be laid had renamed
  /// its cut and changed its length.
  void runAsOneStep(String description, void Function() body) {
    if (_group != null) {
      body();
      return;
    }
    _landTheHand();
    final group = <Command>[];
    _groupsStep = gestures.stepUnderWay ?? group;
    _group = group;
    (Object, StackTrace)? thrown;
    final List<Object> made;
    try {
      // Caught inside the run, which says what the writes made besides.
      made = _made.run(() {
        try {
          body();
        } on Object catch (error, stack) {
          thrown = (error, stack);
        }
      });
    } finally {
      _group = null;
      _groupsStep = null;
    }
    // Already executed: this files them as one entry rather than running
    // anything a second time.
    final step = oneStepOf(description, group);
    if (thrown case (final error, final stack)?) {
      if (step != null) {
        _made
          ..keep(step, made)
          ..undo(step);
        dropPayloadsOf([step]);
      }
      Error.throwWithStackTrace(error, stack);
    }
    if (step != null) {
      _file(step, made);
    }
  }

  /// Executes [commands] as ONE undo entry, folded the one way
  /// [oneStepOf] folds — and does nothing at all when there are none: no
  /// undo step for a no-op.
  void executeAsOneStep(String description, List<Command> commands) {
    final step = oneStepOf(description, commands);
    if (step != null) {
      execute(step);
    }
  }

  /// Lands what a hand is in the middle of — the stroke the pen is drawing —
  /// as a step of its own, before an edit is written (the session's).
  ///
  /// 🗣️「남긴다 — 거둬 간 자리까지 그린 획을 그대로 착지」 (유저), and
  /// 「하나하나가 소중하니까」: an edit by another hand can take the cel from
  /// under the pen — its layer deleted, its row hidden — and the canvas then
  /// lets the stroke go with no step to bring it back by. 🔬검증/메인PC
  /// 2027-01-02: a layer's 🗑 pressed under the pen, and a row's eye — no ink,
  /// and none once it was undone.
  ///
  /// ⛔Asked here and not at the doors that edit: every one of them writes
  /// through this history, and the next one will.
  ///
  /// ⛔Not of what the canvas lands itself ([changesAnyPicture]): a fill the
  /// engine finishes late would cut the stroke drawn after it short.
  void Function()? onBeforeAnEdit;
  bool _handLanding = false;

  void _landTheHand() {
    final land = onBeforeAnEdit;
    if (land == null || _handLanding) {
      return;
    }
    _handLanding = true;
    try {
      gestures._beside(land);
    } finally {
      _handLanding = false;
    }
  }

  List<Command>? _group;

  /// The step [_group] goes into: its own, or the line's it was begun under.
  Object? _groupsStep;

  /// What a gesture that writes across many events needs of this stack
  /// while the hand is down — see [HistoryGestures].
  late final HistoryGestures gestures = HistoryGestures._(this);

  void _changed() {
    _revision += 1;
    notifyListeners();
  }

  /// Files [step], which has run and [made] what it made: into the line of
  /// the gesture under way where there is one ([HistoryGestures]), and
  /// otherwise onto the stack.
  void _file(Command step, List<Object> made) {
    _made.keep(step, made);
    if (!gestures._takeIn(step)) {
      _push(step);
    }
  }

  /// 🚨How each step is run against the project behind this history, and
  /// what a step made that its own undo does not take back
  /// ([HistoryStepScope]) — the session's (F-343). Null in a history no
  /// project stands behind.
  HistoryStepScope? get scope => _made.scope;
  set scope(HistoryStepScope? value) => _made.scope = value;
  final _MadeBySteps _made = _MadeBySteps();

  void execute(Command command) {
    final group = _group;
    if (group != null) {
      command.execute();
      group.add(command);
      return;
    }
    if (!changesAnyPicture(command)) {
      _landTheHand();
    }
    _file(command, _made.run(command.execute));
  }

  /// [command] onto the stack — [underWay] where it was an undo already, as
  /// the line of a gesture ([canUndo]).
  void _push(Command command, {bool underWay = false}) {
    places.stamp(command);
    windows.stamp(command);
    final couldUndo = underWay || _undoStack.isNotEmpty;
    _undoStack.add(command);
    gestures._pushed += 1;
    gestures._pushedAt[command] = gestures._pushed;
    _dropPastTheCap();
    // ⚠️The cast is not ceremony — see [_parkDeepEnd].
    final told = command is TidiesOnceTold
        ? (command as TidiesOnceTold).toldAfter
        : null;
    if (told == null) {
      _anEdit();
    } else {
      _anEdit(toBeTold: (step: command, couldUndo: couldUndo));
      unawaited(told.then((_) => _onceTold(command)));
    }
    _trimRetainedBytes();
    _revision += 1;
    notifyListeners();
  }

  /// The oldest steps past [maxEntries] off the deep end, PS-style — and
  /// whatever they parked with them. Whether any fell.
  bool _dropPastTheCap() {
    final fallen = _undoStack.length - _maxEntries;
    if (fallen <= 0) {
      return false;
    }
    dropPayloadsOf(_undoStack.getRange(0, fallen));
    _undoStack.removeRange(0, fallen);
    return true;
  }

  /// The step filed last, while what it changed is still to be told
  /// ([TidiesOnceTold.toldAfter]), with how the history stood without it:
  /// whether there was an undo, and the undone steps it let go of — given
  /// back where it turns out to be no edit ([_onceTold]), let go of for good
  /// at anything that moves the history on ([_letTheUndoneGo]).
  ///
  /// ⚠️The undone steps are not on the books ([retainedBytes]): they are RAM
  /// for the few frames till the tiles are told, and were within the budget
  /// as they stood on the redo side. ⏳The oldest step, where the cap let go
  /// of it for this one ([maxEntries]), is not among what comes back.
  ({Command step, bool couldUndo, List<Command> undone})? _toBeTold;

  /// The undone steps kept for a step that is still to be told, let go of.
  void _letTheUndoneGo() {
    dropPayloadsOf(_toBeTold?.undone ?? const []);
    _toBeTold = null;
  }

  /// [step]'s tiles, handed to it at pen-up, are told: it takes the told
  /// picture in its after's place ([TidiesOnceTold]) — and where that says
  /// it changed nothing, it goes, and the history stands as it stood
  /// without it ([_toBeTold]).
  ///
  /// Only as this stack's top, with nothing undone and no gesture's line
  /// being written: the one place its after is no other step's before, so
  /// that nothing but the cel and it holds what it lets go.
  ///
  /// 🗣️관제 2026-11-24 (card the-start-of-every-stroke-stalls-on-the-galaxy-
  /// tab ③-1 ㉠): 「되돌리기 단계는 안 만든다」 — a step that is not the top
  /// by then keeps its picture as it was taken.
  ///
  /// 🗣️F-666 (유저 2026-12-08: 「지우개로 아무것도 없는곳 지워도 …」): a stroke
  /// that changes nothing is no edit — no step of it, and the redo before it
  /// stands. One known so at pen-up makes none
  /// (`BrushStrokeHistoryCommand.of`); pen-up never waits for the GPU
  /// (유저 12-08: 「gpu가 기다리게된다하면 오히려 안좋아지잖아」), so one known
  /// so later goes here (card a-stroke-told-the-same-keeps-its-undo-step).
  void _onceTold(Command step) {
    final shown = (showsUndo, showsRedo);
    var undone = const <Command>[];
    if (_toBeTold case final waited? when identical(waited.step, step)) {
      undone = waited.undone;
      _toBeTold = null;
    }
    final goes = _tidiedToNothing(step);
    if (goes) {
      dropPayloadsOf([_undoStack.removeLast()]);
      _redoStack.addAll(undone);
    } else {
      dropPayloadsOf(undone);
    }
    // ⚠️Told at every pen-up, and said only where it shows: whoever hears
    // this history works at each word of it.
    if (goes || (showsUndo, showsRedo) != shown) {
      _changed();
    }
  }

  /// Has [step] take the told picture where it may ([_onceTold]): whether
  /// it turns out to have changed nothing.
  bool _tidiedToNothing(Command step) {
    if (!identical(_undoStack.lastOrNull, step) ||
        _redoStack.isNotEmpty ||
        gestures._held.isNotEmpty) {
      return false;
    }
    final tidies = step as TidiesOnceTold..tidyAfter();
    return tidies.changedNothing && _made.nothingBy(step);
  }

  /// What an edit does to the history around it — the first step of a
  /// gesture's line as much as an entry pushed. The steps undone before it
  /// go — kept aside where what it changed is still [toBeTold]
  /// ([_toBeTold]).
  void _anEdit({({Command step, bool couldUndo})? toBeTold}) {
    _letTheUndoneGo();
    // ⚠️REDO GOES FIRST, and the order is not cosmetic any more: a new
    // edit throws the redo stack away, so trimming before the clear
    // measured bytes that were about to leave on their own — and now
    // that the trim SPILLS rather than deletes, it would have written
    // those bytes to disk on the way out.
    if (toBeTold == null) {
      dropPayloadsOf(_redoStack);
    } else {
      _toBeTold = (
        step: toBeTold.step,
        couldUndo: toBeTold.couldUndo,
        undone: List.of(_redoStack),
      );
    }
    _redoStack.clear();
    // A fresh entry is fresh evidence that the room may be writable
    // again — the same re-arming `BrushFrameStore` does on a new edit.
    _spillStoodDown = false;
  }

  /// 🚨THE OS SAID MEMORY IS TIGHT — and this stack used to be deaf to it.
  ///
  /// `didHaveMemoryPressure` already reached `BrushFrameStore`, which halves
  /// its cel budget and cools at once. The undo stack, holding up to half a
  /// gigabyte of full-canvas surface snapshots beside it, heard nothing and
  /// kept every byte. On iOS the warning is the last thing before the kill.
  ///
  /// ⛔The newest entry always survives, exactly as the budget sweep
  /// guarantees: pressure must not cost you the undo you are about to press.
  void respondToMemoryPressure() {
    if (!_budget.respondToMemoryPressure()) {
      return; // Pressure only ever lowers.
    }
    _letTheUndoneGo();
    // ⚠️THE RELIEF IS NO LONGER INSTANT, and that is the trade the room
    // buys: an over-budget entry is now WRITTEN OUT rather than deleted,
    // so the bytes come back a spill pass later instead of on this line.
    // `BrushFrameStore` already answers pressure that way for cels, and
    // the alternative here is to keep the one behaviour this round
    // exists to remove — losing the user's history at the exact moment
    // the app is most likely to die with their drawing in it.
    _trimRetainedBytes();
  }

  /// 🚨★★★**OVER BUDGET NOW MEANS "MOVE IT", NOT "LOSE IT".** The
  /// over-budget end of the stack used to be DELETED and the user's older
  /// edits simply stopped being undoable. Of the tools the audit read,
  /// none answers a byte ceiling that way — they all page the payload out
  /// (유저 확정 2026-09-07, `cold-tier`). Deleting is what happens when
  /// the room refuses, and only then.
  void _trimRetainedBytes() {
    if (retainedBytes <= _budget.bytes) {
      return;
    }
    if (_spillStoodDown) {
      // The room already refused during this run, so there is nowhere to
      // put these bytes and the old answer is the only one left.
      _shedOverBudget();
      return;
    }
    _scheduleSpill();
  }

  /// The spill passes: one at a time, and another once one ends with the
  /// budget still exceeded.
  ///
  /// ↩️`BrushFrameStore`'s cooling is this same shape, and the two were kept
  /// apart on purpose till a third background pass appeared: two
  /// occurrences merge on the third (3의 규칙 — 중복 제거는 의도 다음이다).
  /// Four more were found already written (card
  /// one-in-flight-the-rest-in-the-next, 2026-11-13); all six are
  /// [OnePassAtATime] now.
  late final _spilling = OnePassAtATime(
    due: () =>
        !_disposed && !_spillStoodDown && retainedBytes > _budget.bytes,
    pass: _spillAPass,
  );

  void _scheduleSpill() => unawaited(_spilling.ask());

  /// 🚨★★★**A SPILL PASS OUTLIVES THE OBJECT THAT STARTED IT.** It awaits
  /// a background isolate, and the editor can be torn down in between —
  /// the pass then came back to a disposed [ChangeNotifier] and threw
  /// where nobody was catching (found by the session-level pressure pin,
  /// 2026-09-08). Everything the pass touches on the way back asks this
  /// first.
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    // ⛔The room gets its files back: nobody can reach this history again,
    // so anything it parked is unreachable bytes on the user's disk until
    // the run ends — and (F-505) what it kept in memory, whoever still
    // holds a closed tab.
    _emptyStacks();
    VolatileScratchFiles.forget(this);
    super.dispose();
  }

  /// ⛔Set when a pass could not move the bytes — either the room refused
  /// or nothing left on the stacks can move — and cleared by a new entry.
  /// Without it the next pass is an infinite loop: the pass gives up
  /// BECAUSE the budget is still exceeded, which is the very condition the
  /// next one is begun on.
  bool _spillStoodDown = false;

  /// Completes when no spill pass is running (tests).
  Future<void> drainSpilling() => _spilling.settled();

  Future<bool> _spillAPass() async {
    final before = retainedBytes;
    // REDO PARKS FIRST. A redo entry is work the user already stepped
    // back from, and the next execute() throws the whole stack away in
    // any case — spending RAM on it while a real undo goes to disk is the
    // wrong trade.
    final moved =
        await _parkDeepEnd(_redoStack) && await _parkDeepEnd(_undoStack);
    if (moved && retainedBytes < before) {
      return true; // Progress; whether more is needed is the next pass's.
    }
    _spillStoodDown = true;
    _shedOverBudget();
    return false;
  }

  /// Parks [stack] from its DEEP end while the budget is exceeded,
  /// leaving the top entry resident. False = the room refused.
  ///
  /// 🚨★★★**A CONTIGUOUS PREFIX, NOT THE HEAVIEST ENTRY.** Entry n's
  /// post-surface IS entry n+1's pre-surface, so an entry that lets go on
  /// its own frees nothing at all — the tiles stay alive through its
  /// neighbour. Parking from one end means every shared tile has both of
  /// its holders inside the parked run.
  ///
  /// ⛔The top entry stays in RAM: it is the one the user is about to
  /// press, and reading a payload back is synchronous.
  Future<bool> _parkDeepEnd(List<Command> stack) async {
    var index = 0;
    while (!_disposed &&
        retainedBytes > _budget.bytes &&
        index < stack.length - 1) {
      final command = stack[index];
      // ⚠️The cast is not ceremony: [Command] and [ParkableCommand] are
      // unrelated types, so an `is` check cannot promote between them.
      if (command is ParkableCommand &&
          !await (command as ParkableCommand).parkPayload()) {
        return false;
      }
      index += 1;
    }
    return true;
  }

  /// ⛔THE LAST RESORT, and it used to be the first: entries whose bytes
  /// have nowhere to go are dropped from the deep end.
  void _shedOverBudget() {
    var total = retainedBytes;
    if (_disposed || total <= _budget.bytes) {
      return;
    }
    // 🚨THE READ-AHEAD COPIES GO BEFORE ANY ENTRY DOES. Each is only a
    // head start on a step, and the file it was read from is still in the
    // room; an entry dropped here is history the user cannot get back.
    dropReadAheadOf([..._undoStack, ..._redoStack]);
    total = retainedBytes;
    if (total <= _budget.bytes) {
      return;
    }
    final entriesBefore = _undoStack.length + _redoStack.length;
    // REDO SHEDS FIRST, for the same reason it parks first.
    total -= _shed(_redoStack, total - _budget.bytes, keep: 0, undone: true);
    if (total > _budget.bytes) {
      // ⛔The newest entry always survives: pressure must not cost you the
      // undo you are about to press.
      _shed(_undoStack, total - _budget.bytes, keep: 1, undone: false);
    }
    // 🚨HERE, not at each caller: this is the only place an entry leaves
    // the stacks without the user asking, and a spill pass that ends in a
    // shed reaches it from a microtask nobody else is watching.
    if (_undoStack.length + _redoStack.length != entriesBefore) {
      _revision += 1;
      notifyListeners();
    }
  }

  /// Drops entries from [stack]'s deep end until [excess] bytes are gone,
  /// never leaving fewer than [keep]. Returns the bytes released.
  ///
  /// 🚨★★★**A DROP THAT FREES NOTHING DOES NOT HAPPEN.** The walk stops
  /// at the last entry that actually gave bytes back, so a deep end made
  /// of PARKED entries — which report zero because their bytes are a file
  /// now — is never deleted. Without that, a stack the spill had done its
  /// job on was exactly the stack this would erase: it would walk the
  /// whole parked run collecting nothing, reach the bottom, and take the
  /// user's entire history with it to free not one byte.
  ///
  /// Entries BELOW one that pays are still dropped — a stack cannot lose
  /// its middle, or an undo would skip a step and restore a picture that
  /// was never on screen.
  static int _shed(
    List<Command> stack,
    int excess, {
    required int keep,
    required bool undone,
  }) {
    var released = 0;
    var dropCount = 0;
    var worthDropping = 0;
    var worthReleasing = 0;
    while (released < excess && stack.length - dropCount > keep) {
      final command = stack[dropCount];
      if (command is RetainedBytesCommand) {
        released += (command as RetainedBytesCommand).estimatedRetainedBytes(
          undone: undone,
        );
      }
      dropCount += 1;
      if (released > worthReleasing) {
        worthReleasing = released;
        worthDropping = dropCount;
      }
    }
    if (worthDropping > 0) {
      dropPayloadsOf(stack.getRange(0, worthDropping));
      stack.removeRange(0, worthDropping);
    }
    return worthReleasing;
  }

  /// Called before undo/redo touches the stacks (R16-①): the selection
  /// layer adopts a PENDING move session into history first, so an undo
  /// never pops out from under an unadopted coordinator entry. The hook
  /// may execute() a fresh command; the stacks re-check after it runs.
  VoidCallback? onBeforeUndoRedo;

  /// Whether [onBeforeUndoRedo] would adopt something RIGHT NOW.
  ///
  /// Asked by a step that WAITED behind its wait window ([stepBehind]):
  /// work the user began after pressing — a lift, an open transform box — is
  /// theirs, and a late step that adopted it would land it out from under
  /// their hand.
  bool Function()? pendingBeforeUndoRedo;

  /// Counts every change to the stacks — a push, a step, a clear, a shed.
  ///
  /// A step that waited ([pendingBeforeUndoRedo]) is honoured only while
  /// this has not moved: one applied over a history that moved on would
  /// undo something the user never asked to undo.
  int get revision => _revision;
  int _revision = 0;

  /// What the next undo — or, with [undo] false, the next redo — would put
  /// back on each cel [wants], read BEFORE the step is taken, so the
  /// pictures it will show can be made ready first. Empty when the step
  /// puts back no snapshot.
  ///
  /// ⚠️A parked payload comes back through a synchronous disk read here,
  /// one step early instead of inside the step, and stays provisional
  /// until the step adopts it ([UndoSurfaceSnapshot.readAhead]) — which is
  /// why WHEN this runs cannot make a step put back the wrong picture.
  Map<BrushFrameKey, CelStep> readAhead({
    required bool undo,
    required bool Function(BrushFrameKey key) wants,
  }) {
    final cels = CelsAhead(wants: wants);
    _next<PictureRestoringCommand>(undo: undo)?.readAhead(cels, undo: undo);
    // What came back is RAM again, and the budget says whether it stays.
    _trimRetainedBytes();
    return cels.cels;
  }

  /// What the next undo — or redo, with [undo] false — stands behind: the
  /// wait window its first run stood behind ([windows]), with what it works
  /// out off the UI thread before it is taken ([WorksAheadCommand]). Null
  /// where it stood behind none.
  StepBehind? stepBehind({required bool undo}) {
    final next = (undo ? _undoStack : _redoStack).lastOrNull;
    final window = next == null ? null : windows.of(next);
    if (window == null) {
      return null;
    }
    final ahead = _next<WorksAheadCommand>(undo: undo)?.workAhead(undo: undo);
    return (window: window, ahead: ahead);
  }

  /// The next undo — or redo, with [undo] false — when it is a [T].
  T? _next<T>({required bool undo}) {
    final next = (undo ? _undoStack : _redoStack).lastOrNull;
    // ⚠️The cast is not ceremony — see [_parkDeepEnd].
    return next is T ? next as T : null;
  }

  /// Every tile an entry DEEPER than the next step holds alone, with where
  /// it lies (undo-held-tile-pictures, stage 2): the pictures worth keeping
  /// are the screen's and the next step's each way, and each stack's top IS
  /// that next step, so it is left out.
  void visitDeepHeldTiles(HeldTileVisitor visit) {
    for (var i = 0; i < _undoStack.length - 1; i += 1) {
      final command = _undoStack[i];
      // ⚠️The cast is not ceremony — see [_parkDeepEnd].
      if (command is PictureRestoringCommand) {
        (command as PictureRestoringCommand).visitHeldTiles(
          visit,
          undone: false,
        );
      }
    }
    for (var i = 0; i < _redoStack.length - 1; i += 1) {
      final command = _redoStack[i];
      if (command is PictureRestoringCommand) {
        (command as PictureRestoringCommand).visitHeldTiles(
          visit,
          undone: true,
        );
      }
    }
  }

  void undo() => _step(
    from: _undoStack,
    to: _redoStack,
    apply: _made.undo,
    nothingToDo: 'No commands to undo.',
  );

  void redo() => _step(
    from: _redoStack,
    to: _undoStack,
    apply: _made.redo,
    nothingToDo: 'No commands to redo.',
  );

  /// Moves one command between the stacks: refuse when there is none,
  /// let the hook run, RE-CHECK, then apply it and hand it to the other
  /// stack.
  ///
  /// ⛔THE SECOND CHECK IS THE POINT, and it reads as redundant until you
  /// know why: [onBeforeUndoRedo] may `execute()` a fresh command, which
  /// pushes to undo and CLEARS redo. So the stack this step was about can
  /// be empty by the time the hook returns, and popping it then is a
  /// range error on a press the user is allowed to make.
  ///
  /// ⚠️The empty stack THROWS on entry but RETURNS after the hook — the
  /// first is a caller that asked for something impossible, the second is
  /// the hook doing its job.
  ///
  /// A gesture's line still being written goes up first
  /// ([HistoryGestures.putUp]): the step is taken of it, whole.
  void _step({
    required List<Command> from,
    required List<Command> to,
    required void Function(Command command) apply,
    required String nothingToDo,
  }) {
    gestures.putUp();
    if (from.isEmpty) {
      throw StateError(nothingToDo);
    }
    onBeforeUndoRedo?.call();
    if (from.isEmpty) {
      return;
    }
    // 🚨The step reads every cel it puts back FIRST, still on its stack
    // ([ReadsCelsFirst]): one that would not read stops it here, none of it
    // taken and none of it gone — and the app's window asks of the cel and
    // takes the step again once it reads (an-edit-can-start-from-an-empty-
    // cel-when-its-room-file-misses-a-read-Q3 a, 유저 2026-12-17: 「취소는
    // 아무것도 안 바꾼다」). ↩️It was taken off its stack and then stopped:
    // gone from both stacks (card ⓐ, 공통 12-17), and once kept, half of a
    // step over many cels taken (ⓐ-2, 12-18).
    if (from.last case final ReadsCelsFirst reads) {
      reads.readCelsFirst(
        CelsReadFirst(),
        undo: identical(from, _undoStack),
      );
    }
    final command = from.removeLast();
    apply(command);
    // A walk back is spent by the redo that takes it — it is not an edit,
    // so there is nothing for an undo to take back.
    if (command is! WalkBack) {
      to.add(command);
      places.stamp(command);
    }
    _revision += 1;
    // The bytes did not move anywhere, but the budget may have been
    // lowered by pressure since the last push — and nothing else runs
    // between one Ctrl+Z and the next.
    _trimRetainedBytes();
    notifyListeners();
  }

  void clear() {
    _emptyStacks();
    _spillStoodDown = false;
    _revision += 1;
    notifyListeners();
  }

  /// An edit of the project that made no step — a cel mended through its
  /// window, which no undo takes back — told as a step is: whoever hears
  /// this has work to save. ↩️Told nowhere, a project closed after one went
  /// without a word of it (저장 2026-12-25).
  void noteAnEditWithNoStep() {
    _revision += 1;
    notifyListeners();
  }

  /// 🚨[cel]'s steps let go of, each way — a cel begun again on a picture
  /// none of its steps leads back to: 🗣️an-edit-can-start-from-an-empty-
  /// cel-when-its-room-file-misses-a-read-Q4 a (유저 2026-12-18: 「초기화는
  /// 그 셀 기록을 끊음」), so its 「실행 취소로 돌아오지 않습니다」 is so.
  /// [canonical] names a cel as the store does — a 겸용 row's cel is its
  /// group's.
  ///
  /// Each stack is walked from the step nearest the cel as it stands: a
  /// step let go of takes along every step past it of the cels it put a
  /// picture on ([ReadsCelsFirst.visitCels]) — taken, a step past it would
  /// meet those cels as the one let go of left them, not as it left them,
  /// and put back a picture made against the wrong one (a parked picture
  /// is put together of the cel as it stands) — and, where it changed the
  /// document too ([changesOnlyPictures]), every step past it at all. A
  /// nearer step of those cels stands: it meets them as it left them.
  void cutStepsOf(
    BrushFrameKey cel, {
    BrushFrameKey Function(BrushFrameKey key)? canonical,
  }) {
    _letTheUndoneGo();
    final named = canonical ?? (BrushFrameKey key) => key;
    final cut = [
      ..._cutOf(_undoStack, named(cel), named),
      ..._cutOf(_redoStack, named(cel), named),
    ];
    if (cut.isEmpty) {
      return;
    }
    dropPayloadsOf(cut);
    _revision += 1;
    notifyListeners();
  }

  /// Every step left to undo — or, with [undo] false, to redo — let go of,
  /// the document as it stands: the next of them stops on a copy that is
  /// gone ([CelKeptIn.history]), and none past it is reached but through it.
  ///
  /// 🗣️an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-
  /// read-Q5 a (유저 2026-12-18): 「그 걸음과 그보다 오래된 걸음을 기록에서
  /// 버린다(그림은 지금 그대로)」. ↩️The press asked of the same picture each
  /// time, and undo never moved again.
  void letGoOfWhatIsLeft({required bool undo}) {
    _letTheUndoneGo();
    final left = undo ? _undoStack : _redoStack;
    dropPayloadsOf(left);
    left.clear();
    _changed();
  }

  /// The steps [stack] lets go of with [cel] ([cutStepsOf]), taken off it.
  static List<Command> _cutOf(
    List<Command> stack,
    BrushFrameKey cel,
    BrushFrameKey Function(BrushFrameKey key) named,
  ) {
    final cels = {cel};
    final cut = <Command>[];
    for (var at = stack.length - 1; at >= 0; at -= 1) {
      final step = stack[at];
      final its = _celsOf(step, named);
      if (!its.any(cels.contains)) {
        continue;
      }
      if (!changesOnlyPictures(step)) {
        cut.addAll(stack.sublist(0, at + 1));
        stack.removeRange(0, at + 1);
        return cut;
      }
      cels.addAll(its);
      cut.add(stack.removeAt(at));
    }
    return cut;
  }

  static Set<BrushFrameKey> _celsOf(
    Command step,
    BrushFrameKey Function(BrushFrameKey key) named,
  ) {
    final cels = <BrushFrameKey>{};
    // ⚠️The cast is not ceremony — see [_parkDeepEnd].
    if (step is ReadsCelsFirst) {
      (step as ReadsCelsFirst).visitCels((cel) => cels.add(named(cel)));
    }
    return cels;
  }

  /// [cel]'s picture as its steps last left it, where the step holds it in
  /// RAM ([UndoSurfaceSnapshot.heldHere]): the after of the nearest step of
  /// it taken, else — none taken, or that one leaves no picture of its own
  /// (a wall, a resize) — the before of the nearest undone, the cel as it
  /// stands either way; null where the step asked holds it on disk, works
  /// it out rather than holding it, or no step puts a picture on it. What the window of a cel whose picture would not
  /// read puts back with 기록에서 되살리기 (-Q4 a).
  ///
  /// Of a step of many parts, the part that left the cel so — the last to
  /// put a picture on it as the step was taken — is the one asked, and
  /// only one that changes nothing but pictures and keeps them as
  /// snapshots ([ChangesOnlyPictures], [PictureRestoringCommand]): its walk
  /// is its before one way and its after the other. ⛔Not another's: a
  /// resize's names no picture of its redo, a wall's names the one before
  /// its cut either way — the cel as it is not.
  BitmapSurface? heldPictureOf(
    BrushFrameKey cel, {
    BrushFrameKey Function(BrushFrameKey key)? canonical,
  }) {
    final named = canonical ?? (BrushFrameKey key) => key;
    final at = named(cel);
    bool touches(Command step) => _celsOf(step, named).contains(at);
    for (final (stack, undo) in [(_undoStack, false), (_redoStack, true)]) {
      final nearest = stack.reversed.where(touches).firstOrNull;
      if (nearest == null) {
        continue;
      }
      final part = _partsOf(nearest, undo: undo).lastWhere(touches);
      if (part is! ChangesOnlyPictures || part is! PictureRestoringCommand) {
        continue;
      }
      final last = _LastSnapshotOf(at, named);
      // ⚠️The cast is not ceremony — see [_parkDeepEnd].
      (part as PictureRestoringCommand).readAhead(last, undo: undo);
      if (last.snapshot?.heldHere case final held?) {
        return held;
      }
    }
    return null;
  }

  /// [step]'s parts in the order it is taken — backwards for an [undo] —
  /// a part of many parts taken apart in turn.
  static Iterable<Command> _partsOf(Command step, {required bool undo}) sync* {
    if (step is! CompositeCommand) {
      yield step;
      return;
    }
    for (final part in undo ? step.commands.reversed : step.commands) {
      yield* _partsOf(part, undo: undo);
    }
  }

  /// Whether any step, either way, puts a picture on [cel] — what a
  /// greyed 기록에서 되살리기 says: no step of it, or none holding it in RAM
  /// ([heldPictureOf]).
  bool hasStepsOf(
    BrushFrameKey cel, {
    BrushFrameKey Function(BrushFrameKey key)? canonical,
  }) {
    final named = canonical ?? (BrushFrameKey key) => key;
    return [..._undoStack, ..._redoStack].any(
      (step) => _celsOf(step, named).contains(named(cel)),
    );
  }

  /// Every entry let go of, and what each parked in the room with it.
  void _emptyStacks() {
    gestures._drop();
    _letTheUndoneGo();
    dropPayloadsOf(_undoStack);
    dropPayloadsOf(_redoStack);
    _undoStack.clear();
    _redoStack.clear();
  }
}

/// What a GESTURE needs of its [HistoryManager] while the hand is down: one
/// entry from its first step, put up when it is over ([open], [line]).
///
/// 🗣️a-gesture-at-the-history-cap-does-not-fold-Q1 (유저 2026-11-19):
/// 「스트로크랑 똑같은 도구인데 스트로크는 dab당 언두 줄 차지하지않잖아.
/// 걸음당 여러줄 차지하는게 버그아닌가? 그런거 전부 동작하나에 1줄로 하는게
/// 근본적인 구조해결아닌가?」 — a gesture is ONE entry however many events
/// it writes across, as a stroke is one however many dabs it lays: its
/// steps go into its [HistoryLine] while it is under way, and the line goes
/// up as one entry when it is over. The stack never holds them one by one,
/// so nothing falls off the deep end under a gesture but the one entry it
/// costs, and there is nothing to fold after it. It is
/// [HistoryManager.runAsOneStep]'s group, held across events.
///
/// ↩️Each step went on the stack as it was written and the gesture folded
/// them on release (`foldSince`, 038c8e0a6): with the stack at its depth
/// cap the fold could not find where the gesture began, and every step had
/// pushed an old entry out — 24 stamps in one drag were 24 undos, and 24
/// old entries gone (서피스 실측, 11-19).
///
/// Its own object because the stack does not care whether a gesture is
/// under way — the verbs took [HistoryManager] past the six hundred lines
/// the class ratchet holds it to (2026-09-26). The same library, so it
/// works the stack directly rather than through a wider surface.
class HistoryGestures {
  HistoryGestures._(this._history);

  final HistoryManager _history;

  /// Every entry the history has pushed, ever — what a line counts what was
  /// pushed since it began by ([HistoryLine.adopt]).
  int _pushed = 0;

  /// When each entry was pushed, as [_pushed] counted it.
  final Expando<int> _pushedAt = Expando('pushed at');

  /// The line whose steps are not up yet — null while none holds any.
  HistoryLine? _holding;

  /// The line every step filed now goes into, whoever files it: the
  /// gesture [open], until it closes.
  HistoryLine? _open;

  /// The line a [HistoryLine.write] is writing into, while it runs.
  HistoryLine? _writing;

  /// The steps a line holds, not up yet.
  List<Command> get _held => _holding?._steps ?? const [];

  /// How many steps a line holds, not up yet — what a test counts a hold's
  /// grabs by, as [HistoryManager.undoCount] counts what is up.
  @visibleForTesting
  int get heldSteps => _held.length;

  /// Runs [body] as ONE entry — a gesture that writes many rows in ONE
  /// event (the legend's twirl-all), so it needs no line: the synchronous
  /// run [HistoryManager.runAsOneStep] groups before anything is filed.
  void runAsOneStep(String description, void Function() body) =>
      _history.runAsOneStep(description, body);

  /// A gesture called [description] whose line takes EVERY step filed from
  /// now until it closes ([HistoryLine.close]) — a span where nothing but
  /// the gesture writes: a press on a rail and the sweep after it, a stroke
  /// across a sheet's cells, an import or a bake behind the wait window.
  ///
  /// ⛔It must close on every way out — a line left open takes everything
  /// written after it into one entry.
  ///
  /// [ofAStroke] for the line of a stroke itself: what lands it before
  /// another hand's edit ([_beside]) still goes into it.
  HistoryLine open(String description, {bool ofAStroke = false}) {
    final line = HistoryLine._(this, description, ofAStroke: ofAStroke);
    _open = line;
    return line;
  }

  /// The step being written now, whole or not — a line's, or a group's
  /// ([HistoryManager.runAsOneStep]): what is written under the same one is
  /// one thing the user did. Null while each command is a step of its own.
  ///
  /// The outermost: a line opened inside a group files into the group.
  Object? get stepUnderWay => _history._groupsStep ?? _writing ?? _open;

  /// What lands the work held over a sheet, by the ink that is up
  /// ([landHeld]) — each says what it still waits for, null for nothing.
  final Set<Future<void>? Function()> _heldBy = {};

  /// [lands] is asked as a save is, until it is let go of.
  void holds(Future<void>? Function() lands) => _heldBy.add(lands);

  void letsGo(Future<void>? Function() lands) => _heldBy.remove(lands);

  /// Lands what every hand over a sheet holds, now — and done once what is
  /// still worked out of it has landed too: a save asks, so what a hand has
  /// done so far is in the file.
  Future<void> landHeld() =>
      Future.wait([for (final lands in [..._heldBy]) ?lands()]);

  /// A line called [description] that takes only what its own
  /// [HistoryLine.write] writes — a HOLD ([HistoryRun]), which lasts while
  /// other hands write: one of theirs puts the line's steps so far up first,
  /// so the stack keeps the order things were done in.
  HistoryLine line(String description) => HistoryLine._(this, description);

  /// Puts up what a line holds as its one entry, now — asked as an undo or
  /// a redo is pressed, so the step taken is the gesture's, whole.
  void putUp() {
    final line = _holding;
    if (line == null) {
      return;
    }
    _holding = null;
    final steps = List.of(line._steps);
    line._steps.clear();
    // Already executed, as a group's are: this files them, it runs nothing
    // a second time.
    final step = oneStepOf(line.description, steps)!;
    _history._push(step, underWay: true);
    _history.windows.fold(step, steps);
    _history._made.fold(step, steps);
  }

  /// Takes [step] into the line it belongs to — the one writing, or the one
  /// open. False when it belongs to none: whatever a line held goes up
  /// first, and the step after it.
  bool _takeIn(Command step) {
    final line = _writing ?? _open;
    if (line == null) {
      putUp();
      return false;
    }
    if (!identical(_holding, line)) {
      putUp();
      _holding = line;
      _history._anEdit();
    }
    _history.windows.stamp(step);
    line._steps.add(step);
    _history._trimRetainedBytes();
    _history._changed();
    return true;
  }

  /// Runs [body], and files its steps beside the line being written rather
  /// than into it: they are another hand's — but into a stroke's own line,
  /// which closes as the stroke lands.
  void _beside(void Function() body) {
    final (open, writing) = (_open, _writing);
    final aside = open != null && !open._ofAStroke;
    if (aside) {
      _open = null;
    }
    _writing = null;
    try {
      body();
    } finally {
      if (aside) {
        _open = open;
      }
      _writing = writing;
    }
  }

  int _writeInto(HistoryLine line, void Function() body) {
    final before = identical(_holding, line) ? line._steps.length : 0;
    final writing = _writing;
    _writing = line;
    try {
      body();
    } finally {
      _writing = writing;
    }
    return identical(_holding, line) ? line._steps.length - before : 0;
  }

  void _takeBack(HistoryLine line, int steps) {
    if (!identical(_holding, line)) {
      return;
    }
    for (var left = steps; left > 0 && line._steps.isNotEmpty; left -= 1) {
      // Read first, still on the line, as a step of the history is.
      if (line._steps.last case final ReadsCelsFirst reads) {
        reads.readCelsFirst(CelsReadFirst(), undo: true);
      }
      final step = line._steps.removeLast();
      _history._made.undo(step);
      dropPayloadsOf([step]);
    }
    if (line._steps.isEmpty) {
      _holding = null;
    }
    _history._changed();
  }

  bool _adopt(HistoryLine line) {
    final stack = _history._undoStack;
    final top = stack.lastOrNull;
    if (top == null ||
        _pushed != line._since + 1 ||
        _pushedAt[top] != _pushed ||
        _holding != null) {
      return false;
    }
    stack.removeLast();
    _holding = line;
    line._steps.add(top);
    _history._changed();
    return true;
  }

  void _close(HistoryLine line) {
    if (identical(_open, line)) {
      _open = null;
    }
    if (identical(_holding, line)) {
      putUp();
    }
  }

  /// Lets go of what a line holds without putting it up — the history is
  /// emptied under it.
  void _drop() {
    final line = _holding;
    if (line == null) {
      return;
    }
    _holding = null;
    dropPayloadsOf(line._steps);
    line._steps.clear();
  }
}

/// One gesture's ONE entry while it is under way ([HistoryGestures]): the
/// steps it has written, not up yet.
final class HistoryLine {
  HistoryLine._(this._gestures, this.description, {bool ofAStroke = false})
    : _since = _gestures._pushed,
      _ofAStroke = ofAStroke;

  final HistoryGestures _gestures;

  /// What the entry is called once it is up.
  final String description;

  /// Whether it is a stroke's own ([HistoryGestures.open]).
  final bool _ofAStroke;

  /// The steps written into this line and not up yet.
  final List<Command> _steps = [];

  /// Every entry pushed before this line began ([adopt]).
  final int _since;

  /// The steps this line holds: written, not taken back, not up yet.
  int get written => identical(_gestures._holding, this) ? _steps.length : 0;

  /// Runs [body], and takes what it files into this line — the line's own
  /// steps. How many it wrote.
  int write(void Function() body) => _gestures._writeInto(this, body);

  /// Takes the newest [steps] back and FORGETS them — undone, and not
  /// handed to redo: a gesture withdrawing its own latest write while it is
  /// still under way (F-182, 유저 09-25: 「레이어 라벨 버튼 드래그 일괄조작,
  /// 원래 위치로 돌아가면 원복하도록」 — the rail swipe's cursor drawing back
  /// over rows it painted; F-377, a hold's grab taken back). A redo of
  /// something the hand already took back would be a step the user never
  /// made.
  void takeBack(int steps) => _gestures._takeBack(this, steps);

  /// Takes the ONE entry another hand filed since this line began into it,
  /// as its first step — where it is all that was filed, and still on top.
  /// Whether it did.
  bool adopt() => _gestures._adopt(this);

  /// Puts what the line holds up as ONE entry, and ends it.
  void close() => _gestures._close(this);
}

/// What each step of a [HistoryManager] made that its own undo does not
/// take back, and the [HistoryStepScope] every step runs in — its own
/// object for the class ratchet's reason, as [HistoryGestures] is.
final class _MadeBySteps {
  HistoryStepScope? scope;

  final Expando<List<Object>> _of = Expando('made by a step');

  /// Runs a new step's [write]; what it made is [keep]'s to file.
  List<Object> run(void Function() write) {
    final scope = this.scope;
    if (scope == null) {
      write();
      return const [];
    }
    return [?scope.execute(write)];
  }

  /// Files [made] as what [step] made — nothing, when it made nothing.
  void keep(Command step, List<Object> made) =>
      _of[step] = made.isEmpty ? null : made;

  /// Whether [step] made nothing its own undo leaves behind.
  bool nothingBy(Command step) => _of[step] == null;

  void undo(Command step) {
    final scope = this.scope;
    if (scope == null) {
      step.undo();
      return;
    }
    scope.undo(step.undo, _of[step] ?? const []);
  }

  /// The step done again — and what it made this time is what it made.
  void redo(Command step) {
    final scope = this.scope;
    if (scope == null) {
      step.execute();
      return;
    }
    keep(step, [?scope.redo(step.execute)]);
  }

  /// [folded] made what each step of [run], the steps it folds, made.
  void fold(Command folded, List<Command> run) =>
      keep(folded, [for (final step in run) ...?_of[step]]);
}

/// The last snapshot a step's walk puts back on [_cel]
/// ([HistoryManager.heldPictureOf]) — reading none: no picture is put
/// together, no cel asked.
final class _LastSnapshotOf implements SnapshotsPutBack {
  _LastSnapshotOf(this._cel, this._named);

  final BrushFrameKey _cel;
  final BrushFrameKey Function(BrushFrameKey key) _named;
  UndoSurfaceSnapshot? snapshot;

  @override
  void readSnapshot(
    BrushFrameKey key,
    UndoSurfaceSnapshot? snapshot,
    BitmapSurface? Function() live,
  ) {
    if (snapshot != null && _named(key) == _cel) {
      this.snapshot = snapshot;
    }
  }
}
