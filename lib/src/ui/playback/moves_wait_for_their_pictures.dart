import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;

import '../canvas/after_frame_once.dart';

/// Where a playhead stands, or goes: place [at] of [scope] — a frame of a
/// cut on the canvas, a page of the document a viewer shows.
typedef PicturePlace = ({Object scope, int at});

/// Puts the picture of a place drawn ahead up, the playhead standing there
/// by now.
typedef PutUp = void Function();

/// 🚨★★★A PLAYHEAD THAT STANDS GOES TO A PLACE WITH ITS PICTURE (유저
/// 2026-11-18, the-standing-canvas-composes-a-frame-twice-before-its-
/// picture-Q1 = B 「임시 그리기를 뺀다」; 11-15 「재생헤드는 바꼈는데 화면이
/// 이전그림인 순간이 있는게 어긋나는거지」): a move of the playhead to a place
/// whose picture is not there leaves it standing on the place it shows —
/// and lands, all of it together, once the picture is. 🗣️Q2 = none 「따로
/// 표시하지 않는다」: standing where it was is the sign that it waits.
///
/// The law a run keeps (`playheadWay`, 유저 2026-10-15 F-365-Q1 「직전
/// 프레임에 서서 기다린다」), with its exception: where the place it stands
/// on shows no picture either — a cut a command opened, a file just opened
/// — there is nothing to stand on, and the move lands at once, the screen
/// waiting on the place itself. So does every move where nothing shows the
/// places ([shownBy]), or nothing stands ([PicturePlace] null).
///
/// 🚨A MOVE WAITS FOR ITS OWN MAKING, NOT FOR EVER: what it made lands it,
/// there or not — a picture its maker could not lay is the screen's to
/// wait on then. ↩️A screen that asked for its frame again for as long as
/// the frame would not come never came back (🔬2026-11-11,
/// `FramePictureView`).
///
/// 🗣️F-617 (유저 2026-11-19): 「법을 그냥 타임라인 플립이랑 똑같이 준비안되면
/// 이전 재생헤드에 서고 이전 그림 보여주게 통일」 — ONE law for the canvas
/// ([StandsWithItsPicture], its frames) and a viewer's pages
/// (`MediaRun.moves`). ↩️It was the canvas's alone, written
/// against its frame store.
class MovesWaitForTheirPictures {
  MovesWaitForTheirPictures({
    required PicturePlace? Function() stood,
    required bool Function(PicturePlace place) isThere,
    required Future<void> Function(
      PicturePlace place, {
      required bool Function() givenUp,
    })
    make,
    Future<PutUp>? Function(PicturePlace place)? drawAhead,
  }) : _stood = stood,
       _isThere = isThere,
       _make = make,
       _drawAhead = drawAhead ?? _drawsNoneAhead;

  /// The line alone, of a screen no playhead moves: nothing stands, and no
  /// move of it waits.
  MovesWaitForTheirPictures.ofNoPlayhead()
    : this(
        stood: () => null,
        isThere: (_) => true,
        make: (_, {required givenUp}) async {},
      );

  /// Where the playhead stands now — null where it stands nowhere.
  final PicturePlace? Function() _stood;

  /// Whether every picture a screen standing on a place shows is there, or
  /// will not come.
  final bool Function(PicturePlace place) _isThere;

  /// Makes a place's pictures at once, at the front of the line —
  /// answering once they are made, or given up: no longer wanted where
  /// [givenUp] says so.
  final Future<void> Function(
    PicturePlace place, {
    required bool Function() givenUp,
  })
  _make;

  /// Draws a place on the screen that will show it, unseen ([_drawing]):
  /// ends once the screen has it, with what puts it up — null where there is
  /// nothing to wait for, or its pictures are not there.
  final Future<PutUp>? Function(PicturePlace place) _drawAhead;

  static Future<PutUp>? _drawsNoneAhead(PicturePlace _) => null;

  /// The screens that stand on the playhead's place, showing its pictures.
  final Set<Object> _screens = Set.identity();

  /// The move that waits for its pictures, null while none does.
  _Move? _waiting;

  final ValueNotifier<int?> _waitsFor = ValueNotifier<int?>(null);

  /// The place a move waits for the pictures of — of [waiting]'s scope:
  /// where the playhead goes once they are there; null while none waits.
  ValueListenable<int?> get waitsFor => _waitsFor;

  /// The move that waits: where it was asked from, and where it goes —
  /// null while none waits.
  ({PicturePlace from, PicturePlace to})? get waiting => switch (_waiting) {
    final move? => (from: move.from, to: move.to),
    null => null,
  };

  /// [screen] stands on the playhead's place and shows its pictures — a
  /// move waits for them from now on.
  void shownBy(Object screen) => _screens.add(screen);

  /// [screen] no longer shows them: a move that waits lands where no other
  /// screen does, and no step in line is shown one at a time any more.
  ///
  /// ⚠️Told as a screen is built anew or goes, and what stands on the
  /// playhead's place is built again as it moves: the move lands once the
  /// frame is built. ↩️It landed there and then, and asked the frame it was
  /// in for builds of what that had been past already (2026-12-27: a run
  /// begun while a move waited).
  void noLongerShownBy(Object screen) {
    _screens.remove(screen);
    if (_screens.isEmpty) {
      _letGoOfWhatGoesByThePlace();
      _unshown.ask(() {
        if (_waiting != null && _screens.isEmpty) {
          _landTheOneWaiting();
        }
      });
    }
  }

  final AfterFrameOnce _unshown = AfterFrameOnce();

  /// Whether a press on the screen is held for the place a move waits for:
  /// it draws there once the move lands, from its first point (🗣️11-15 ①
  /// (나), as TVPaint does), and no other move goes under it meanwhile —
  /// the playhead never moves under a pen (R15-⑤).
  bool get holdsPresses => _line.any((asked) => asked.kind == _Asked.stroke);

  /// Whether a press that comes now goes after what is in line — all of it
  /// but the steps, which go with the press.
  ///
  /// ⛔Not one the line itself hands on: it is its turn.
  bool get holdsWhatComes =>
      !_doing && _line.any((asked) => asked.kind != _Asked.step);

  /// A press came on the screen: the steps in line go with it — the pen
  /// draws on the place it came on, or the one a move waits for, and the
  /// playhead does not walk on from under it once it is up. ⛔But a step
  /// something that stays was asked after: that was asked of the place the
  /// step goes to.
  void aPressCame() {
    while (_line.isNotEmpty && _line.last.kind == _Asked.step) {
      _line.removeLast();
    }
  }

  /// The press handed on to the screen is still down: no step asked under it
  /// walks on.
  ///
  /// ↩️Every press handed on let the steps go, one long up with it: a step
  /// asked AFTER the stroke was dropped as one asked under it — Ctrl+S and
  /// Ctrl+Z with it, unsaid (card a-save-leaves-out-strokes-still-held-and-
  /// says-nothing, 2026-12-26).
  void aPressDrawsOn() => _letGoOfTheSteps();

  /// 🚨THE ONE LINE of all that is asked while a move waits, a press is held
  /// or more is in line, in the order it was asked — each what it is
  /// ([_Asked]), and done in its turn ([_doTheNext]).
  ///
  /// ↩️The strokes held were kept beside it and handed on before all of it,
  /// whatever came between them: a stroke drawn after an undo was the one
  /// the undo took back (card an-undo-pressed-between-two-quick-strokes-is-
  /// lost-while-a-frame-comes, 2026-12-27).
  final List<_InLine> _line = [];

  /// Whether what waits for no picture is in line: every move lands at once
  /// till it is done.
  bool get _hurries => _line.any((asked) => asked.kind == _Asked.hurried);

  void _letGoOfTheSteps() =>
      _line.removeWhere((asked) => asked.kind == _Asked.step);

  /// The places are gone, and with them what was asked of one: a key would
  /// act on whatever is stood on instead.
  void _letGoOfWhatGoesByThePlace() => _line.removeWhere(
    (asked) => switch (asked.kind) {
      _Asked.step || _Asked.key => true,
      _Asked.stroke || _Asked.hurried => false,
    },
  );

  /// Whether the first in line is being done: what it asks is asked in its
  /// turn — a move it makes is its own, and leaves those after it in line.
  /// It is till what the act left to a microtask is done too: a button's
  /// undo waits for its own lift to be heard everywhere.
  bool _doing = false;

  final AfterFrameOnce _goesOn = AfterFrameOnce();

  /// 🚨WHAT CAME FIRST GOES FIRST (card a-save-leaves-out-strokes-still-
  /// held-and-says-nothing, 2026-12-26): [act] once the presses held are on
  /// the screen and what is in line is done — now, where there are none. A
  /// save, the app closing, a press elsewhere: what would write the project
  /// down, let it go or change it under a stroke the hand has already drawn.
  ///
  /// 🚨NO PICTURE IS WAITED FOR meanwhile: the move that waits lands as it
  /// stands, the screen waiting on the place itself — the way one lands
  /// whose picture could not be made. It is a frame or two, and never for
  /// ever: a canvas that stood held its strokes for as long as it stood, and
  /// a save that waited for its picture would have waited with them.
  ///
  /// ⚠️Unlike a step it stays in line whatever comes after: nobody is told
  /// that a save they asked for was not made.
  void afterWhatCameFirst(VoidCallback act) {
    if (_doing || _line.isEmpty) {
      act();
      return;
    }
    _hurry(act);
  }

  /// [run], which takes the screen from the place the playhead stands on:
  /// after what came first ([afterWhatCameFirst]), and after the move that
  /// waits too — it is run from where that goes, and shows pictures of its
  /// own.
  ///
  /// ↩️A run begun by its button while a move waited went from the place the
  /// move left, and the move landed under it.
  void beforeARun(VoidCallback run) {
    // A move its landing makes may wait in its place ([_lands]).
    while (_waiting != null) {
      _landTheOneWaiting();
    }
    afterWhatCameFirst(run);
  }

  void _hurry(VoidCallback act, {bool Function()? screenIsLaidOut}) {
    _line.add((
      kind: _Asked.hurried,
      act: act,
      screenIsLaidOut: screenIsLaidOut,
    ));
    _landTheOneWaiting();
  }

  /// A press is held on its way, and [handOn] hands it on in its turn: after
  /// what came first, and after a frame, in which what it goes to is laid
  /// out. It waits for no picture, as nothing does that may take the project
  /// from under a stroke ([afterWhatCameFirst]) — but one on a screen that
  /// stands [onThePlace] the playhead does, which waits for the place's
  /// picture with it. One on a screen, there or not, says whether that
  /// [screenIsLaidOut] for where it stands ([_doTheNext]).
  void aPressIsHeld(
    VoidCallback handOn, {
    bool Function()? screenIsLaidOut,
    bool onThePlace = false,
  }) {
    if (!onThePlace) {
      _hurry(handOn, screenIsLaidOut: screenIsLaidOut);
      return;
    }
    aPressCame();
    _line.add((
      kind: _Asked.stroke,
      act: handOn,
      screenIsLaidOut: screenIsLaidOut,
    ));
    _goOnAfterTheFrame();
  }

  /// 🚨EVERY STEP PRESSED IS A STEP TAKEN, ONE AT A TIME (유저 2026-11-18
  /// 14:02, as TVPaint's flip keys: 「빠르게 세 번 누르면 하나씩 하나씩
  /// 바뀌어 기다리면 누른 만큼 움직여 있다」): a step of the playhead from
  /// where it stands — a frame, a block — [walk]s now where no move waits.
  /// Where one does, it is in line, and taken where the moves before it
  /// land, each once the place it lands on is shown: the place it is
  /// counted from is that one. A move to a place ([moveToPlace], not a
  /// step's) leaves no step in line.
  ///
  /// 🗣️Q4 = 1 (11-18 14:05, 「누르고 있는 동안은 그림이 오는 속도로 걷고,
  /// 떼면 그 자리에 선다」): a [repeated] step — a key held, the OS's repeats
  /// of it — is not lined up. One that comes while a move waits goes; the
  /// next after the move lands takes the step after it.
  ///
  /// ↩️A step was counted from the place stood on: two pressed within one
  /// wait asked for the same place, and went one.
  ///
  /// A press that acts where the playhead stands is a step of its own —
  /// the cell a double click opens where the press before it moved
  /// (`activateCellOnDoubleTap`): taken in its turn, on the place that
  /// press lands on, never on the one stood on while it waits.
  ///
  /// 🗣️Q6 = turn (유저 2026-11-18 「차례를 기다린다」): so is every key —
  /// what the shortcut funnel acts on (`HomePage._invokeAction`), on the
  /// place the move before it lands on.
  ///
  /// 🚨AND A KEY THAT IS NO STEP [stays] IN LINE whatever comes after it: an
  /// undo, a delete, a paste, a tool. ↩️A pen on the canvas took them out
  /// with the steps, unsaid: a stroke, Ctrl+Z and a stroke again, quick
  /// behind a flip, left the stroke taken back where it was (관제 2026-12-27
  /// on Q6's cost, 「펜 · 클릭 같은 「다른 자리로」 누름은 지금처럼 줄을
  /// 비운다」: it was said of the steps — the user is told, and may say no).
  ///
  /// A step asked while a press is held is taken after it, on the place it
  /// is drawn on ([afterWhatCameFirst]'s order, at the pictures' pace).
  void inTurn(
    VoidCallback walk, {
    required bool repeated,
    bool stays = false,
  }) {
    if (_waiting == null && (_doing || _line.isEmpty)) {
      walk();
      return;
    }
    if (!repeated) {
      _line.add((
        kind: stays ? _Asked.key : _Asked.step,
        act: walk,
        screenIsLaidOut: null,
      ));
      _goOnAfterTheFrame();
    }
  }

  /// Does what is next in line, where no move waits.
  void _doTheNext() {
    if (_waiting != null || _line.isEmpty) {
      return;
    }
    _doing = true;
    try {
      _doTheFirstAndWhatGoesWithIt();
    } finally {
      scheduleMicrotask(() => _doing = false);
      _goOnAfterTheFrame();
    }
  }

  /// Does the first in line — and with a press on a screen those right
  /// behind it, as quick as the hand made them: but one whose screen is not
  /// laid out any more, moved by the one before it, which goes a frame later.
  void _doTheFirstAndWhatGoesWithIt() {
    var onAScreen = _doTheFirst();
    while (onAScreen &&
        _waiting == null &&
        (_line.firstOrNull?.screenIsLaidOut?.call() ?? false)) {
      onAScreen = _doTheFirst();
    }
  }

  /// Does the first in line — and says whether it was a press on a screen.
  bool _doTheFirst() {
    final first = _line.removeAt(0);
    first.act();
    return first.screenIsLaidOut != null;
  }

  /// The next in line, once the frame the one before it landed on is built:
  /// each step's place is shown. Where a move waits, its landing goes on.
  void _goOnAfterTheFrame() {
    if (_waiting != null || _line.isEmpty) {
      return;
    }
    _goesOn.ask(_doTheNext);
    if (_hurries) {
      // A window out of sight — minimized, and closed from the taskbar — is
      // given no frame it does not force.
      SchedulerBinding.instance.scheduleForcedFrame();
    }
  }

  /// Moves the playhead to [to]: [land] now, where the screen has its
  /// pictures or nothing shows them; once it has, else ([_make],
  /// [_drawAhead]). The move after replaces it. [to] null is a place nothing
  /// stands for, landed at once.
  void moveToPlace(PicturePlace? to, VoidCallback land) {
    if (_lands && to != null && _isThere(to)) {
      // The landing's own ([_lands]): it has waited already.
      land();
      return;
    }
    if (!_doing && !_lands) {
      _letGoOfTheSteps();
      if (holdsPresses) {
        return;
      }
    }
    final stood = _stood();
    if (stood == null ||
        to == null ||
        _screens.isEmpty ||
        _hurries ||
        !_isThere(stood)) {
      _letGoOfTheOneWaiting();
      land();
      return;
    }
    final waiting = _waiting;
    // Asked again, as a hand held on a frame does at each of its moves.
    if (waiting != null && waiting.from == stood && waiting.to == to) {
      waiting.land = land;
      // Its pictures may be there by another's making meanwhile.
      if (!waiting.made && _isThere(to)) {
        waiting.made = true;
        _goesToTheScreen(waiting);
      }
      return;
    }
    final there = _isThere(to);
    final move = _Move(from: stood, to: to, land: land, made: there);
    if (!there) {
      _waitFor(move);
      unawaited(
        _make(
          to,
          givenUp: () => !identical(_waiting, move),
        ).whenComplete(() {
          move.made = true;
          _goesToTheScreen(move);
        }),
      );
    } else if (_drawing != null || _drawnIsToShow) {
      _waitFor(move);
    } else {
      final drawn = to == stood ? null : _drawAhead(to);
      if (drawn == null) {
        _letGoOfTheOneWaiting();
        land();
      } else {
        _waitFor(move);
        _landOnceDrawn(move, drawn);
      }
    }
  }

  void _waitFor(_Move move) {
    _waiting = move;
    _waitsFor.value = move.to.at;
  }

  /// The move being drawn on the screen, unseen ([_drawAhead]): it lands once
  /// the screen has it, whatever was asked for meanwhile.
  ///
  /// 🚨WHAT IS BEING DRAWN IS SHOWN, AND THE NEWEST ASKED GOES AFTER IT — as
  /// frames go up on a screen (`LaidWhole`). A hand quicker than the GPU
  /// would have each move let go of the one before it, and the playhead would
  /// stand till the hand did.
  _Move? _drawing;

  /// Whether a move that was drawn has landed in no frame of the app's yet:
  /// the screen has one frame drawn ahead at a time, and draws the next once
  /// that one shows.
  bool _drawnIsToShow = false;

  final AfterFrameOnce _drawnShows = AfterFrameOnce();

  /// [move], its pictures made, is drawn on the screen and lands with that —
  /// at once, where the screen has nothing to wait for — while it is the one
  /// that waits, and as soon as the screen draws it.
  void _goesToTheScreen(_Move move) {
    if (!identical(_waiting, move) || _drawing != null || _drawnIsToShow) {
      return;
    }
    final drawn = _drawAhead(move.to);
    if (drawn == null) {
      _landTheOneWaiting();
    } else {
      _landOnceDrawn(move, drawn);
    }
  }

  /// [move] lands as [drawn] ends, and its picture goes up there and then:
  /// between the app's frames, as every picture goes up, so that the one
  /// frame made next draws the playhead on the picture it shows.
  ///
  /// ↩️The paint that was handed the frame put it up, and what is drawn by
  /// the playhead hears of a picture that goes up in a paint once that frame
  /// is made: 🔬all 1227 pictures drawn ahead stood a frame of the app's,
  /// 5–6 ms, under the playhead of the frame left (main PC, 2026-12-29).
  void _landOnceDrawn(_Move move, Future<PutUp> drawn) {
    _drawing = move;
    unawaited(
      drawn.then((putUp) {
        if (!identical(_drawing, move)) {
          return;
        }
        _drawing = null;
        // A window out of sight is given no frame to show it in.
        _drawnIsToShow = SchedulerBinding.instance.framesEnabled;
        _drawnShows.ask(() {
          _drawnIsToShow = false;
          if (_waiting case final newest? when newest.made) {
            _goesToTheScreen(newest);
          }
        });
        final landed = switch (_waiting) {
          final newest? when !identical(newest, move) => _landOnTheWay(
            move,
            to: newest,
          ),
          _ => _landTheOneWaiting(),
        };
        // Its landing may stand elsewhere: past the end of the cut.
        if (landed && _stood()?.at == move.to.at) {
          putUp();
        }
      }),
    );
  }

  /// Lands [move], [to] being asked for since: that one waits on, from where
  /// this one stands — and says whether it landed.
  bool _landOnTheWay(_Move move, {required _Move to}) {
    if (_stood()?.scope != move.from.scope) {
      return false;
    }
    _lands = true;
    try {
      move.land();
    } finally {
      _lands = false;
    }
    if (_stood() case final stood? when identical(_waiting, to)) {
      to.from = stood;
    }
    return true;
  }

  /// Lands the move that waits, and the steps in line walk on from where it
  /// does — where it lands: one whose scope was left meanwhile does not,
  /// and no step is counted from where it would have. Says whether it
  /// landed.
  bool _landTheOneWaiting() {
    final waiting = _waiting;
    _letGoOfTheOneWaiting();
    if (waiting == null) {
      return false;
    }
    if (_stood()?.scope == waiting.from.scope) {
      _lands = true;
      try {
        waiting.land();
      } finally {
        _lands = false;
      }
      return true;
    }
    _letGoOfWhatGoesByThePlace();
    return false;
  }

  /// Whether the move that waited is landing: a move it makes — the row it
  /// seats, the frame it stands on, each by its own door — is its own. No
  /// press held refuses it, it leaves the steps in line, and where its
  /// pictures are there it waits for nothing more: what the landing does
  /// after it stands where it went.
  ///
  /// ↩️The press held for the landing refused it: an undo that walks to its
  /// edit (I-41), a stroke right behind it, left the playhead where it was
  /// and the stroke on the frame left — on none, where that had no cel
  /// (card the-stroke-right-after-a-two-finger-undo-is-lost-now-and-then,
  /// 2026-12-28).
  ///
  /// ↩️One that landed as it was drawn had its own frame wait for the frame
  /// that shows the drawing ([_drawnIsToShow]): a panel put on the conte's
  /// paper was filed as made on the frame left, and the first undo only
  /// walked back there (검증 2026-12-31, card
  /// the-conte-paper-is-edited-on-the-paper).
  bool _lands = false;

  /// No move waits, and what is in line goes on.
  void _letGoOfTheOneWaiting() {
    _waiting = null;
    _drawing = null;
    _waitsFor.value = null;
    _goOnAfterTheFrame();
  }

  /// Lets go of the move that waits, unlanded, and of the steps in line —
  /// the places it went among are gone (a viewer's document changed).
  void letGo() {
    _letGoOfWhatGoesByThePlace();
    _letGoOfTheOneWaiting();
  }

  /// Lets go of the move that waits — its making may answer after this —
  /// of what is in line, and of [waitsFor].
  void dispose() {
    _waiting = null;
    _drawing = null;
    _line.clear();
    _waitsFor.dispose();
  }
}

/// What is in line, by how it waits and what it goes with.
enum _Asked {
  /// A step of the playhead — and a press's own act where it stands: it goes
  /// at the pictures' pace, and out of the line with a press on the screen
  /// or a move to a place that comes after it.
  step,

  /// What a key does where the playhead stands by its turn: it goes at the
  /// pictures' pace, and stays whatever comes after it.
  key,

  /// A press on a screen that stands on the playhead's place, held: handed
  /// on to it at the pictures' pace.
  stroke,

  /// What waits for no picture, and stays whatever comes after: a save, the
  /// app closing, a press elsewhere.
  hurried,
}

/// One in line: what it is, what it does in its turn, and — a press's on a
/// screen — whether that is laid out for where it stands.
typedef _InLine = ({
  _Asked kind,
  VoidCallback act,
  bool Function()? screenIsLaidOut,
});

/// A move of the playhead that waits for its place's pictures.
final class _Move {
  _Move({
    required this.from,
    required this.to,
    required this.land,
    required this.made,
  });

  /// The place stood on as it was asked, or where a move before it landed
  /// since: it lands only from its scope.
  PicturePlace from;

  /// The place it goes to.
  final PicturePlace to;

  /// Whether its pictures are there, or will not come: nothing more is made
  /// for it.
  bool made;

  /// What the move does once they are there — the last asked for it.
  VoidCallback land;
}
