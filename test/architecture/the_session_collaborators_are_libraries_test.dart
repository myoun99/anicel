// THE SESSION'S COLLABORATORS ARE LIBRARIES, AND THIS IS WHAT MAKES THAT
// TRUE.
//
// `EditorSessionManager` used to be one class in forty files: each
// collaborator was a `part of` the session library, held a `_session` field
// and reached into the host's PRIVATE names. A `part` splits a file, not a
// class — so nothing could be said about the coupling, because every name
// was in scope everywhere and the compiler had no opinion.
//
// G0 (round 8, 2026-09-06) made them libraries. Each one takes the ROLES it
// needs by constructor (`ProjectAccess`, `SelectionAccess`, `ChangeSink`,
// `FrameIds`, `TimelineAccess`) plus the siblings it names, and the compiler
// now enforces the boundary: a private field of one collaborator cannot be
// touched from another file at all.
//
// These three tests are what keep it that way. Without them the cheapest fix
// for any future coupling is the one that put us here — add a `part`, reach
// in, move on.
//
// It is an instrument, so here is what it looks like when it lies:
//   - it reads DIRECTIVE LINES textually, so a `part` written inside a block
//     comment counts -> a violation nobody can execute
//   - it looks for `SessionInternals` by the AST, so one declared in
//     a `part` of the roles file (there is none) would be invisible
//   - it says nothing about what a collaborator does with a role once it has
//     one: this is a boundary test, not a design test
import 'dart:io';

import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_ledger.dart';

const _host = 'lib/src/ui/editor_session_manager.dart';
const _sessionDir = 'lib/src/ui/session';
const _rolesFile = 'lib/src/ui/session/session_roles.dart';

/// The collaborators that are STILL parts of the session library, with the
/// reason each one could not leave in G0.
///
/// An entry that no longer matches anything FAILS: a ledger that keeps paid
/// debts on it stops being read. It is EMPTY as of G4-2 (2026-09-08), when
/// the composite tree found its owner and `editing_stack_map.dart` took its
/// roles by constructor like everything else — so the ledger now says what
/// it always meant to: the session library has no parts.
const _stillParts = <String, String>{};

/// The files under `session/` that name the session ON PURPOSE.
///
/// ⛔A COLLABORATOR may never be here. This is the one that is not a
/// collaborator: a UI wiring function that takes the session as an
/// argument, which is the composition root's job, not a collaborator's.
const _mayNameTheSession = <String, String>{
  'session_legend_callbacks.dart':
      'A free function that WIRES a session into the timeline legend. It '
      'takes the session as a parameter — it does not hold one.',
  'session_row_button_presses.dart':
      'The rail rows\' buttons WIRED to a session, built by the two hosts '
      'that draw rails (the timeline tab, the storyboard tab), for the '
      'length of a press — the session never constructs it or keeps one '
      '(↩️the SE mixer their speaker opened built one too, until F-577).',
  'tab_rail_wiring.dart':
      'The rail\'s view and its verbs WIRED from a session into a tab host '
      '— made by the workspace for the two tabs it builds, read when made, '
      'like the presses it hands on (tests-hand-roll-the-tab-hosts-Q1 b, '
      '2026-10-25). The session never constructs it or keeps one.',
  'session_row_pictures.dart':
      'A free function that WIRES a session and the panels\' picture store '
      'into the big rows\' pictures (I-187) — made by the workspace, which '
      'holds the store, once for the rails it builds. It takes the session '
      'as a parameter; the session never constructs it or keeps one.',
};

/// What `SessionInternals` carried: the MEASURED remainder of the
/// coupling, after the roles took what they could name and the siblings took
/// what belonged to another collaborator.
///
/// ⛔This number only fell. It started at 117 when the interface was first
/// generated (G0-2, 2026-09-06), stood at 82 after the sibling promotion,
/// and reached 56 when G3's four clusters landed (the rows and their drags,
/// the cut/track surface, the media pool, the audio and SE rows); every
/// member left is either a host verb with no owner yet or one of the nine
/// edges that would close a construction CYCLE if injected — those are
/// named in the tool's REFUSED list. 51 → 49 (2026-09-16, ARCH-session-state's
/// first family): the onion skin's settings and layer set moved into
/// `OnionSkin`, the collaborator that plans with them, and the two getters
/// that handed them over left with them. 49 → 47 (2026-09-23, the second
/// family): the scrub's two flags moved into `FrameScrub`, which raises and
/// drops them, and `CutUnderPlayhead` — whose only read of the role was one
/// of them — now takes that flag instead of the role. 47 → 43 (2026-09-24,
/// the third family): the two opacity drag previews and the master bar's
/// resting value moved into `OpacityVerbs`, which writes all three — and
/// `OpacityVerbs`, whose only reads of the role were these, no longer takes
/// it at all. 43 → 39 (2026-09-25, the fourth and fifth families): the
/// block drag in flight moved into `DrawingBlockMoveDragVerbs`, which starts
/// and closes it (↩️that drag went whole, 2026-10-24); the selection-interaction flag became what it always stood
/// for — `RangeSelections`' own count of holds, which nothing had listened
/// to; and the SE solo set moved into `VisibilitySolo`, whose toggle is its
/// one writer — `VisibilitySolo`, whose only read of the role this was, no
/// longer takes it, and the playback rig takes the set by constructor
/// (↩️the set went whole with its one door, the S row's mixer — F-577).
/// 39 → 38 (2026-09-25, other-track-s-row-fx-and-mixer): the transform
/// switch's writer moved into `EffectsAndFx`, its one caller, which finds a
/// row the way every fx switch does — the host's copy asked the active
/// track alone, so another track's S row could not be switched. It was
/// `EffectsAndFx`'s only read of the role, so it no longer takes it.
/// 38 → 37 (2026-09-25, the sixth family): the transition row's own drag
/// preview channel went — its grips and moves publish on the one channel
/// the SE rows use, in their two forms (the cut's, the track's), so the
/// session holds no second one (transition-row-open-in-the-cut).
/// 37 → 36 (2026-09-26, the seventh family): the listenable of the row you
/// stand on moved into `Standing`, beside its one writer
/// (`publishCurrentRow`); the rails and the canvas read it there.
/// 36 → 35 (2026-09-26, the eighth family): the reveal tick moved into
/// `RangeSelections`, beside its one writer (`revealSelection`), which
/// releases it; the rails' hosts read it there.
/// 35 → 34 (2026-09-27, the ninth family): whether the active cut shows a
/// row moved into `ActiveCutSpan`, beside the row list it asks. It was one
/// of the cycle edges — the span reads what `ActiveCutControllers` builds —
/// so its two askers take the QUESTION as a closure, the way the
/// controllers already take the span's frame count.
/// 34 → 31 (2026-09-27, the tenth family): three members nobody asked
/// through the role — the delete subject (the session keeps it, the panels
/// and tests read it there), the lane-group reset and the SE window (two
/// second names for their owners' verbs, deleted: callers say
/// `session.laneVerbs` and `session.trackSe`).
/// 31 → 29 (same day, the same family): two more nobody asked — the census
/// above had counted a DOC COMMENT naming `_internals.x` as a call. The
/// playback follow is the session's own listener, and the ＋'s answer was a
/// second name for `CellInstances.canCreateInstance` (deleted).
/// 29 → 24 (2026-09-27, the eleventh family): what the canvas publishes for
/// ONE collaborator lives in that collaborator — the marquee's two hooks in
/// `RangeSelections`, the pixel-verb canvas and its subject in `CellVerbs`
/// (the workspace hangs them there, as it hangs `projectDoor.toolChoice`) —
/// and the fx-drop question is a sibling `LayerRowDrag` takes by
/// constructor, which leaves it naming no internals at all.
/// 24 → 22 (same family): two session methods ONE collaborator asked —
/// the range's empty runs (a second name for the model's
/// `emptyGapsBetween`, which the other walkers already call; deleted, and
/// `CellInstances` names no internals now either) and the drawing-start
/// status, which only a status-text chain nobody read any more asked
/// (`currentCellStatusText` and two siblings had no caller; deleted whole).
/// 22 → 20 (2026-09-27, the twelfth family): the app settings are a
/// sibling `PlaybackRig` and `ProjectSettings` take by constructor — the
/// only thing either asked, so neither names internals now — and the cut
/// reorder planner, stateless and asked only by `CutVerbs`, is theirs.
/// 20 → 17 (2026-09-27, the thirteenth family): the readings BESIDE their
/// kin. The anchor at a frame joins the pose at a frame in the timeline
/// role; whether the playhead stands in a gap joins the gap it reads in the
/// selection role; and the opacity at a frame was a second name for the
/// model's `resolveOpacityTrackAt` — the lane rows already call that, so
/// `LaneVerbs` does too and the session's copy is gone.
/// 17 → 13 (same day, the fourteenth family): the four doors onto where
/// the user stands that `RangeSelections` passes through — whether a row is
/// selected, standing on a row, selecting a layer, selecting a V row. Both
/// `Standing` and `RowSelection` hold the selections, so it takes the four
/// as CLOSURES (the ninth family's cure for a cycle edge). The session's
/// `rowIsSelected` was then a second name for `RowSelection.rowIsSelected`
/// and went; the three doors stay the session's, since they settle the last
/// edit before they move you (I-41).
/// 13 → 11 (same day, the fifteenth family): the two track writes a row's
/// lanes commit. The lane MOVE spelled the camera-or-layer routing of the
/// lane verbs' funnel again inline, so it commits through that funnel now;
/// the layer write then had one asker and moved into `LaneVerbs`, and the
/// camera write — `Camera`'s own — comes in as a closure (the camera holds
/// the lane move, which holds the verbs). The session's camera forwarder
/// went with it; tests name `session.camera` and `session.laneVerbs`.
/// 11 → 9 (same day, the sixteenth family): the two notifiers — the drag
/// preview channel and the editing frame cursor — are SIBLINGS, plain
/// objects the session owns, and every collaborator that published on them
/// takes the notifier itself by constructor (the edge and range-move drags
/// through their roles records). The active cut's controllers, the cut
/// move, the movie-end drag and the lane move name no internals now.
/// 9 → 5 (2026-09-28, the seventeenth family): the kind toggle's target was
/// a second name for the active layer (since the July extraction, with no
/// reason written) and went — its two askers read `activeLayer`; a stroke
/// in flight IS the session's `brushInputActive` notifier, handed to the
/// scrub and to `Standing`; and the two plain answers — whether the session
/// is disposed, the row the user stands on — come in as questions
/// (closures), since a bool and a getter cannot be handed over as objects
/// (the lane verbs' preview drop, which arrived meanwhile, asks the same).
/// The lane verbs, the scrub, the layer switches and the storyboard cursor
/// name no internals now.
/// 5 → 4 (same day, the eighteenth family): the brush store key of a cel
/// is a PROJECT answer — the session derived it from the project alone
/// (`brushFrameKeyIn`) — and seventeen collaborators asked it, so it is a
/// member of `ProjectAccess`, the role they all hold. Thirteen of them held
/// internals for nothing else and name none now; the picture carry and the
/// editing stack map take the project role in its place.
/// 4 → 0 (same day, the nineteenth family) — PAID OFF, and the interface is
/// deleted: the block start a move commits at is the SE window's own answer
/// and moved into `TrackSeDisplay`, which every asker but one already held
/// (the block shift takes it now); the live editing coordinator is a SIBLING
/// the canvas fills in, `PixelEditing`, beside `LiveStrokeLanding`; the V
/// row's track-cut select comes to `Standing` as a question (it selects cuts
/// and parks the playhead, which are the session's); and a block move's
/// eligibility joined `standsDownFromRetime` — one law's two halves, which
/// the role generator had sorted into `ChangeSink` — in a role of their
/// own, `RetimeLaw`. The range selections held `ChangeSink` for that one
/// question alone and no longer take it.
const _paidOffInterface = 'SessionInternals';

List<String> _dartFilesUnder(String dir) => [
  for (final f in Directory(dir).listSync().whereType<File>())
    if (f.path.endsWith('.dart')) f.uri.pathSegments.last,
];

void main() {
  test("the session's collaborators are libraries, not parts", () {
    final hostSource = File(_host).readAsStringSync();
    final parts = [
      for (final line in hostSource.split('\n'))
        if (line.startsWith("part '")) line.trim(),
    ];
    expect(
      parts.length,
      lessThanOrEqualTo(_stillParts.length),
      reason:
          'the session library grew a `part` back. What is there:\n'
          '${parts.join('\n')}',
    );

    final partOf = <String>[];
    for (final name in _dartFilesUnder(_sessionDir)) {
      final source = File('$_sessionDir/$name').readAsStringSync();
      if (source.split('\n').any((l) => l.startsWith('part of'))) {
        partOf.add(name);
      }
    }
    expectSetMatchesLedger(
      partOf,
      _stillParts.keys,
      unledgered:
          'a file under $_sessionDir is `part of` the session and is not on '
          'the ledger.',
      paidOff: 'a ledger entry is paid and should be deleted.',
    );
  });

  test('no collaborator imports the session', () {
    final offenders = <String>[];
    for (final name in _dartFilesUnder(_sessionDir)) {
      final source = File('$_sessionDir/$name').readAsStringSync();
      final namesTheHost = source
          .split('\n')
          .any((l) => l.contains('editor_session_manager.dart'));
      if (namesTheHost && !_mayNameTheSession.containsKey(name)) {
        offenders.add(name);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'a collaborator imported `editor_session_manager.dart`. It takes '
          'the ROLES it needs by constructor instead — importing the host is '
          'how the private reach-in comes back.',
    );
    for (final allowed in _mayNameTheSession.keys) {
      expect(
        File('$_sessionDir/$allowed').existsSync(),
        isTrue,
        reason: '$allowed is on the ledger but no longer exists — delete it.',
      );
    }
  });

  test('SessionInternals is paid off, and stays gone', () {
    final unit = parseString(
      content: File(_rolesFile).readAsStringSync(),
      featureSet: FeatureSet.latestLanguageVersion(),
      throwIfDiagnostics: false,
    ).unit;
    final internals = unit.declarations
        .whereType<ClassDeclaration>()
        .where((c) => c.namePart.typeName.lexeme == _paidOffInterface)
        .toList();

    expect(
      internals,
      isEmpty,
      reason:
          '$_paidOffInterface came back. ⛔A host name a collaborator needs '
          'is either a ROLE, a SIBLING it takes by constructor, or code that '
          'moves INTO the collaborator — the grab-bag was counted down from '
          '117 to nothing and deleted (2026-09-28).',
    );
  });
}
