import '../models/brush_frame_key.dart';
import 'cels_ahead.dart';

abstract class Command {
  String get description;

  void execute();

  void undo();
}

/// Commands that retain SURFACE SNAPSHOTS as their undo payload (R19
/// P3b) report their approximate weight so the history stack can
/// byte-trim its deep end — a run of full-canvas fills at 8000² retains
/// ~256MB per entry, which the entry-count cap alone would never bound.
abstract interface class RetainedBytesCommand {
  /// 🚨★★★**WHICH SIDE IS LIVE CHANGES THE ANSWER, and the entry cannot
  /// know it on its own.** An entry that holds a BEFORE and an AFTER owes
  /// only the half the cel is not currently showing: applied, the cel is
  /// the after and the before is what nobody else holds; undone, the cel
  /// has been put back to the before and it is the AFTER that is held by
  /// this entry alone.
  ///
  /// It reported the before either way, so a stroke that only CREATED
  /// tiles — every stroke reaching fresh paper — billed almost nothing
  /// once undone while holding every tile it had made. 🧪Measured on 40
  /// such strokes: **11.5 MiB billed while applied, 18.5 MiB actually
  /// pinned once undone.**
  ///
  /// ⚠️Only the stacks know, so only they may answer: [undone] is true
  /// exactly for the REDO stack. ⛔Commands that hold one payload rather
  /// than a pair ignore it, and say so where they implement this.
  int estimatedRetainedBytes({required bool undone});
}

/// What a RUN of commands weighs, with [undone] saying which side of each
/// pair the cel is currently showing. Both callers are the same question
/// asked of a different list — a composite's children, and each of the
/// history stacks — so they are the same code.
int retainedBytesOf(Iterable<Command> commands, {required bool undone}) =>
    commands.whereType<RetainedBytesCommand>().fold(
      0,
      (sum, command) => sum + command.estimatedRetainedBytes(undone: undone),
    );

/// Commands that can move their undo payload to the run's 휘발성 room
/// instead of being deleted when the byte budget is exceeded.
///
/// 🚨★★★**PARK EVERY SURFACE THE ENTRY HOLDS, not only the one it is
/// BILLED for.** Those are two different questions and this is the
/// dangerous place to conflate them. An entry is billed for its
/// pre-surface alone, because a stroke's post-surface IS the next
/// stroke's pre-surface and charging both counted a neighbour's bytes
/// twice. But that same sharing means a pre-surface let go on its own
/// frees NOTHING — the tiles stay alive through the previous entry's
/// post. So the bill names one surface and the park names all of them,
/// and [HistoryManager] parks a contiguous deep PREFIX so both ends of
/// every shared tile go together.
abstract interface class ParkableCommand {
  /// False = the room refused, and the bytes are still in RAM.
  Future<bool> parkPayload();

  /// The entry is leaving the stack: anything it parked is now
  /// unreachable, so the room takes it back.
  ///
  /// ⚠️Without this, every entry the budget ever shed after parking would
  /// leave a file behind until the run ended — a store that grows for as
  /// long as the session does, which is the shape of the problem this
  /// tier exists to solve.
  void dropPayload();
}

/// Commands whose after picture holds tiles pen-up handed over, their ink
/// still to be told (`BitmapTile.inkTold`): told the same as the tile it
/// landed on, or empty, a tile is that one's pixels held again — and the
/// step takes the told picture in its after's place, with its cel
/// (`BrushFrameEditingCoordinator.takeToldTidied`).
///
/// 🗣️관제 2026-11-24 (card the-start-of-every-stroke-stalls-on-the-galaxy-
/// tab ③-1 ㉠): asked by the history alone, of its top step while nothing is
/// undone and no gesture's line is being written — the one place a step's
/// after is no other step's before (`HistoryManager._onceTold`). No
/// step is made of it — and a step told it changed nothing at all
/// ([changedNothing]) goes from the history with it.
abstract interface class TidiesOnceTold {
  /// When the tiles of this step's after whose ink is still to be told are
  /// told — null where none is.
  Future<void>? get toldAfter;

  /// The told picture taken in its after's place, where its cel still
  /// stands at that after — nothing otherwise.
  void tidyAfter();

  /// Whether the step, its told picture taken ([tidyAfter]), turns out to
  /// have changed nothing: what it stood on is what it left.
  ///
  /// ⛔Asked of the tiles, never of their pixels: a tile the engine alone
  /// holds says those by waiting for the GPU.
  bool get changedNothing;
}

/// What a step works out off the UI thread before it is taken, hearing
/// through its `report` how much is done, from 0 to 1 — for the wait window
/// the step stands behind (`StepWindows`) to hold up while it runs.
typedef WorkAhead =
    Future<void> Function(void Function(double done) report);

/// A press, as the door that stands it behind the wait window takes it: the
/// `step` it takes and the work it has `ahead` of it — none when the step
/// works out what it lands as it is taken.
typedef PressedStep = ({WorkAhead? ahead, void Function() step});

/// Commands whose step has work it can do AHEAD of it, off the UI thread.
///
/// 🗣️a-resize-redo-moves-every-cel-on-the-ui-thread-Q1 (유저 2026-10-22:
/// 「다시 하기도 대기 창 뒤에서 옮긴다」): a redo that runs a resize again
/// moves every cel of the cut, as the first run did behind its wait window.
abstract interface class WorksAheadCommand {
  /// What the next [Command.undo] — or, with [undo] false, the next run of
  /// [Command.execute] — works out ahead; null when there is nothing.
  WorkAhead? workAhead({required bool undo});
}

/// Parks a RUN of commands — the composite's children and, one entry at a
/// time, the history stacks.
///
/// ⚠️A partial park counts as a refusal: an entry stops holding RAM only
/// when everything it holds has moved, so half of it on disk is the cost
/// of a write with none of the benefit.
Future<bool> parkPayloadsOf(Iterable<Command> commands) async {
  var parked = true;
  for (final command in commands.whereType<ParkableCommand>()) {
    if (!await command.parkPayload()) {
      parked = false;
    }
  }
  return parked;
}

/// Gives the room back everything a RUN of commands parked.
void dropPayloadsOf(Iterable<Command> commands) {
  for (final command in commands.whereType<ParkableCommand>()) {
    command.dropPayload();
  }
}

/// Commands whose undo or redo reads cels as it is taken.
///
/// 🚨★★★**A STEP READS EVERY CEL BEFORE IT WRITES ANY.** A cel that would
/// not read this moment stops the step (`CelUnreadableNow`), and the app's
/// window asks of it and takes the step again once it reads — 🗣️an-edit-
/// can-start-from-an-empty-cel-when-its-room-file-misses-a-read-Q3 a (유저
/// 2026-12-17: 「취소는 아무것도 안 바꾼다」). A step over many cels that
/// stopped on its third had written its first two: half a step, and taken
/// again it measured the cels it had already changed (card ⓐ, 공통 12-18).
/// The history asks this of a step before it takes it; a composite asks it
/// of every child, in the order it takes them, before any child is taken.
abstract interface class ReadsCelsFirst {
  /// Reads into [cels] every cel the next [Command.undo] — or, with [undo]
  /// false, the next redo — reads or refuses, as strictly as that step
  /// does, and changes nothing of the document: a cel that would not read
  /// throws `CelUnreadableNow` here.
  void readCelsFirst(CelsReadFirst cels, {required bool undo});

  /// Visits every cel the step puts a picture on, its undo's and its
  /// redo's alike — reading none: what the history lets go of with a cel
  /// begun again (`HistoryManager.cutStepsOf`).
  void visitCels(void Function(BrushFrameKey cel) visit);
}

/// A step that changes nothing of the document but its cels' pictures — a
/// stroke, a pixel verb, a trade of pictures: one the history may let go of
/// from the middle of a stack, as no other step leans on what it did but a
/// step of the same cels (`HistoryManager.cutStepsOf`).
abstract interface class ChangesOnlyPictures implements ReadsCelsFirst {}

/// Whether [step] changes nothing but cels' pictures — itself, or every
/// command folded into it ([oneStepOf]).
bool changesOnlyPictures(Command step) =>
    step is ChangesOnlyPictures ||
    (step is CompositeCommand && step.commands.every(changesOnlyPictures));

/// Whether [step] puts pictures on cels — itself, or any command folded into
/// it ([oneStepOf]): what the canvas lands, not what a hand edits under it
/// (`HistoryManager.onBeforeAnEdit`).
bool changesAnyPicture(Command step) =>
    step is ChangesOnlyPictures ||
    (step is CompositeCommand && step.commands.any(changesAnyPicture));

/// A command a band's move writes that leaves the document as it found it
/// — pictures traded among cels (F-330): the band went where they went, so
/// a step that holds one lets the band go when it is undone or redone, as
/// a step that moved blocks does (`EditorSessionManager._stepHistory`).
///
/// 🗣️F-660 (유저 2026-12-08): 「언두하고 동일한 동작 다시하면 … 언두에 따라
/// 매번 바뀌는거같은데」 — ↩️undone, such a step put the pictures back and
/// left the band on the cels they had gone to, and the same hand again
/// grabbed outside it or carried two rows of three (검증/서피스 12-08, both
/// panels alike). The history's tidy-up let the band go only where the
/// document moved, which keeps it past a brush stroke's undo (F-152).
abstract interface class CarriedByTheBand {}

/// Whether [step] holds a [CarriedByTheBand] — itself, or a command folded
/// into it ([oneStepOf]).
bool carriesTheBand(Command step) =>
    step is CarriedByTheBand ||
    (step is CompositeCommand && step.commands.any(carriesTheBand));

/// [commands] as ONE undo step — THE answer to 「these writes are one
/// step」: nothing when there are none, the command itself when there is
/// one, a [CompositeCommand] when there are several. A caller that runs
/// the step goes through `HistoryManager.executeAsOneStep`; this is for
/// one that hands it on.
///
/// 🚨one-step-of-many-commands (2026-09-29): sixteen sites wrote this fold
/// out by hand as `length == 1 ? single : CompositeCommand(...)`, five
/// more as an `if` ladder or a head with followers, and a dozen wrapped
/// even a lone write — one question, answered at thirty call sites. The
/// composite's constructor is private to this function now, so a second
/// answer cannot be written.
Command? oneStepOf(String description, List<Command> commands) =>
    switch (commands) {
      [] => null,
      [final only] => only,
      _ => CompositeCommand._(description: description, commands: commands),
    };

/// Several commands as ONE undo step: executes in order, undoes in
/// reverse. For flows where one user action legitimately touches two
/// stores (e.g. adding an instruction also writes its memo shorthand into
/// the cut note) without splitting the undo. Made by [oneStepOf] alone.
/// ⚠️It is a [RetainedBytesCommand] because WRAPPING MUST NOT HIDE
/// WEIGHT. A composite that did not report simply vanished from the byte
/// budget along with everything inside it, and one of the steps that
/// becomes one wraps a brush stroke — so the entries the budget most
/// needed to see were the ones it could not.
class CompositeCommand
    implements
        Command,
        RetainedBytesCommand,
        ParkableCommand,
        PictureRestoringCommand,
        WorksAheadCommand,
        TidiesOnceTold,
        ReadsCelsFirst {
  CompositeCommand._({required this.description, required this.commands});

  @override
  final String description;

  final List<Command> commands;

  @override
  int estimatedRetainedBytes({required bool undone}) =>
      retainedBytesOf(commands, undone: undone);

  /// ⚠️For the same reason the weight forwards: a composite that did not
  /// forward would be an entry the spill could never move, so the budget
  /// would fall back to DELETING exactly the entries that wrap a stroke.
  @override
  Future<bool> parkPayload() => parkPayloadsOf(commands);

  @override
  void dropPayload() => dropPayloadsOf(commands);

  /// Every child read first, in the order the step takes them, before any
  /// is taken: a child that stops on a cel that would not read stops the
  /// whole step, none of it taken — and a later one reads what an earlier
  /// one writes from no file ([CelsReadFirst]).
  @override
  void readCelsFirst(CelsReadFirst cels, {required bool undo}) {
    for (final command in _taken(undo).whereType<ReadsCelsFirst>()) {
      command.readCelsFirst(cels, undo: undo);
    }
  }

  @override
  void visitCels(void Function(BrushFrameKey cel) visit) {
    for (final command in commands.whereType<ReadsCelsFirst>()) {
      command.visitCels(visit);
    }
  }

  /// In the order the step runs the children: a later one leans on what an
  /// earlier one put back, and [CelsAhead] carries that along.
  @override
  void readAhead(SnapshotsPutBack cels, {required bool undo}) {
    for (final command in _taken(undo).whereType<PictureRestoringCommand>()) {
      command.readAhead(cels, undo: undo);
    }
  }

  /// The children in the order the step takes them: last first for an
  /// undo.
  Iterable<Command> _taken(bool undo) => undo ? commands.reversed : commands;

  @override
  void dropReadAhead() => dropReadAheadOf(commands);

  /// The children's, in the order the step runs them, as [readAhead] — each
  /// a share of the report. ⚠️One worked out before an earlier child's step
  /// is taken can go stale, never wrong: each is taken only for the very
  /// picture it was worked out from.
  @override
  WorkAhead? workAhead({required bool undo}) {
    final aheads = [
      for (final command in _taken(undo).whereType<WorksAheadCommand>())
        ?command.workAhead(undo: undo),
    ];
    if (aheads.isEmpty) {
      return null;
    }
    return (report) async {
      for (final (index, ahead) in aheads.indexed) {
        await ahead((done) => report((index + done) / aheads.length));
      }
    };
  }

  @override
  void visitHeldTiles(HeldTileVisitor visit, {required bool undone}) {
    for (final command in commands.whereType<PictureRestoringCommand>()) {
      command.visitHeldTiles(visit, undone: undone);
    }
  }

  /// The children's, for the weight's reason: a composite that did not
  /// forward would keep the tiles pen-up handed over in a stroke's after
  /// whenever the stroke was the second write of its step.
  @override
  Future<void>? get toldAfter {
    final told = [
      for (final command in commands.whereType<TidiesOnceTold>())
        ?command.toldAfter,
    ];
    return told.isEmpty ? null : Future.wait(told);
  }

  @override
  void tidyAfter() {
    for (final command in commands.whereType<TidiesOnceTold>()) {
      command.tidyAfter();
    }
  }

  /// Every child did: one that cannot say — a frame made, a note written —
  /// changed something.
  @override
  bool get changedNothing => commands.every(
    (command) =>
        command is TidiesOnceTold &&
        (command as TidiesOnceTold).changedNothing,
  );

  @override
  void execute() => _allOrNone(
    commands,
    take: (command) => command.execute(),
    takeBack: (command) => command.undo(),
  );

  @override
  void undo() => _allOrNone(
    commands.reversed,
    take: (command) => command.undo(),
    takeBack: (command) => command.execute(),
  );

  /// Every one of [each] taken — or, where one throws, none: the ones taken
  /// before it are taken back, last first, and what it threw goes on. The
  /// rows of a move stood written with their pictures left behind, and no
  /// step to undo it by (관제 2027-01-01).
  static void _allOrNone(
    Iterable<Command> each, {
    required void Function(Command command) take,
    required void Function(Command command) takeBack,
  }) {
    final taken = <Command>[];
    try {
      for (final command in each) {
        take(command);
        taken.add(command);
      }
    } on Object {
      taken.reversed.forEach(takeBack);
      rethrow;
    }
  }
}
