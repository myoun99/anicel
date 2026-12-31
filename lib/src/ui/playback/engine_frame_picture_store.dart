import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show ChangeNotifier, Listenable, visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart';

import '../../core/once_a_microtask.dart';
import '../../core/one_pass_at_a_time.dart';
import '../../core/pin_counts.dart';
import '../../core/telling.dart';
import '../../models/layer_effect.dart'
    show FxPluginRunsTold, ResolvedLayerEffect;
import '../../native/app_gpu_engine.dart' show EnginePictures;
import '../../native/engine_chain_holds.dart';
import '../../native/engine_frame_tools.dart';
import '../canvas/fx_plugin_stages.dart';
import '../debug/picture_writes.dart';
import '../../services/playback/let_go_wanted_latest.dart';
import '../canvas/canvas_layer_stack_view.dart';
import 'stacked_frame_picture.dart' show FramePictureKey;

/// 🚨★★★A FRAME'S ONE PICTURE, ON THE ENGINE (one-picture-per-frame; D7-2-Q3
/// =a, 유저 2026-10-24 — 「쓸데없는 소재를 만들고 싶지 않은 것 … 극한으로
/// 성능 개선 + 법 통일까지가 목표」; flip lane ⓑ-1): the frame composited by
/// the engine and kept where it stands ([EngineStackScreen]) — an edit is
/// composed INTO it, never a new picture beside it — and shown through a
/// screen's camera ([show]).
///
/// Its listeners are told each time what it shows changes.
///
/// 🚨HELD BY WHOEVER SHOWS IT ([hold]): the store lets a picture go when
/// its budget or an edit says, while a screen may be showing it. Its frame
/// is freed once the store has let it go and every hold is released.
class EngineFramePicture extends ChangeNotifier {
  EngineFramePicture._(this._screen);

  final EngineStackScreen _screen;
  int _holds = 0;
  bool _gone = false;

  /// The bytes it keeps on the GPU ([EngineStackScreen.bytes]).
  int get bytes => _screen.bytes;

  /// Whether the store has let it go: no edit is composed into it again.
  bool get gone => _gone;

  /// The screen the picture is kept on: what a view shows it from, alone
  /// ([EngineStackScreen.show]) or with others over it
  /// ([EngineStackScreen.showStack]).
  EngineStackScreen get screen => _screen;

  /// 🚨WHAT ITS PLUG-INS' STEPS TOLD as it was made and as each was composed
  /// in since — told again each time it is shown, as the frame it is shown
  /// for ([tellAs]): a picture handed back with no run tells how its steps
  /// went, as a step kept past its recording does (`_Stage.takeKept`), card
  /// a-cached-failed-picture-loses-its-mark's law (`FxPluginOutcomes`).
  /// ↩️Only its making told until 2026-11-12: a frame given back by an
  /// undo — a cel joined onto another and split again, an earlier
  /// effect's value — showed what was told of the picture it had been
  /// (float-warp-resamples-in-the-c-engine (2) C, 관제 「계열 전부를 한
  /// 법으로」).
  FxPluginRunsTold _told = const {};

  /// A hold on the picture by one that shows it; balanced by [release].
  EngineFramePicture hold() {
    _holds += 1;
    return this;
  }

  /// Tells each of [steps] — the plug-in steps of the frame it is shown for
  /// (`pluginStepsOf`), whose key is this picture's — how the step worn at
  /// its place went here, where one did: its run, the frame's, is who hears
  /// ([FxPluginRunsTold]).
  ///
  /// 🚨THE ONE IT IS SHOWN FOR, NOT THE ONE IT WAS MADE FOR (card the-first-
  /// stroke-on-a-frame-come-to-runs-its-plugins-once ③, 2026-11-25): a run
  /// equal to another makes one picture and fails alike, so a picture kept
  /// from either is told to the one that asks ([FxPluginRun.==]). ↩️Told by
  /// the runs that made it as it was held ([hold]), a picture of two frames
  /// told the frame it was made at, and the header of the other never
  /// greyed.
  void tellAs(List<ResolvedLayerEffect> steps) {
    for (final step in steps) {
      if (_told[step.worn] case final failed?) {
        step.run?.tell(failed: failed);
      }
    }
  }

  void release() {
    assert(_holds > 0, 'a release with no hold');
    _holds -= 1;
    _freedIfUnheld();
  }

  /// Whether one besides the one writing into it shows it: who writes into
  /// a picture shows it.
  bool get isShownByAnother => _holds > 1;

  /// Why a step composed into it did not go in — null while every one has:
  /// the store let go of it then, and it holds no frame (F-509 — who shows
  /// it shows the frame as it stands, never the picture without the step;
  /// [EngineFramePictureStore.patch]). Its listeners are told.
  (Object, StackTrace)? get failed => _failed;
  (Object, StackTrace)? _failed;

  /// ⛔Not of one freed already: let go of and held by none, it has no
  /// listener left to tell ([_freedIfUnheld]).
  void _failedBy(Object error, StackTrace stack) {
    if (_failed != null || (_gone && _holds == 0)) {
      return;
    }
    _failed = (error, stack);
    notifyListeners();
  }

  /// Ends once the GPU has laid [frame] into it ([EngineStackScreen.compose]).
  Future<void> _composed(
    StackedFrame frame, {
    ui.Rect? changed,
    EngineChainHolds? holds,
  }) => _screen.compose(frame, changed: changed, holds: holds);

  void _written() => notifyListeners();

  /// Laid before it is handed to anyone: no one to tell.
  Future<void> _composedOver(
    EngineFramePicture film,
    StackedFrame frame, {
    required ui.Rect fresh,
    EngineChainHolds? holds,
  }) => _screen.composeOver(
    frame,
    over: (film: film._screen, fresh: fresh),
    holds: holds,
  );

  /// Laid as [lay] asks, before it is handed to anyone: over [film] where
  /// it is laid over one that is there, and for the canvas it stands for,
  /// if any ([EngineStackScreen.composeOver]) — a part at a time where
  /// [next] is asked what of it goes now. Ends with whether it was laid.
  Future<bool> _laidAs(
    _Lay<Object> lay,
    EngineFramePicture? film, {
    required NextPart Function()? next,
    required PartsPace pace,
  }) {
    final fresh = lay.over?.fresh;
    final over = fresh == null || film == null
        ? null
        : (film: film._screen, fresh: fresh);
    if (next != null) {
      return _screen.composeByParts(
        lay.frame,
        next: next,
        pace: pace,
        over: over,
        holds: lay.holds,
        standing: lay.standing,
      );
    }
    return _laidWhole(lay, over).then((_) => true);
  }

  Future<void> _laidWhole(
    _Lay<Object> lay,
    ({EngineStackScreen film, ui.Rect fresh})? over,
  ) {
    if (over != null) {
      return _screen.composeOver(
        lay.frame,
        over: over,
        holds: lay.holds,
        standing: lay.standing,
      );
    }
    return _screen.compose(
      lay.frame,
      holds: lay.holds,
      standing: lay.standing,
    );
  }

  void _letGo() {
    _gone = true;
    _freedIfUnheld();
  }

  void _freedIfUnheld() {
    if (_gone && _holds == 0) {
      _screen.free();
      dispose();
    }
  }
}

/// What a store has of the tools it lays with, from before they are asked
/// for till it lets go of them ([EngineFramePictureStore.letGoWithItsTools]):
/// ONE object, so what is still on its way with the last ones — their
/// opening and its word that it is through, a lay and its word that it
/// waits — comes to nothing of the next.
final class _Tools {
  EngineFrameTools? open;
  Future<EngineFrameTools>? opening;

  /// Whether [opening] is done, whatever it came to.
  bool through = false;

  /// Whether the lay on its way with them waits for kernels.
  bool waitsForKernels = false;
}

/// A write into the picture of [from] on its way to [to]
/// ([EngineFramePictureStore.patchThrough]): the [frame], laid at [rect] in
/// world pixels.
typedef WriteThrough<K> = ({K from, K to, StackedFrame frame, ui.Rect rect});

/// The frames' pictures on the engine, each under the identity of what it
/// shows ([K]): laid whole once ([lay]), then composed again where it
/// changed ([patch]), let go of by the playback budget's one order
/// ([enforceBudget]).
class EngineFramePictureStore<K extends Object> {
  /// Pictures laid with [tools], once they are there: a store is made
  /// before the engine is open, and what it is asked for waits for it.
  ///
  /// [openAlready] answers them where they are open by now, with no turn to
  /// wait: a store made after the engine opened paints from its first frame.
  ///
  /// [part] is how long what is handed to the engine at once may take of a
  /// frame no screen waits for ([PartsPace]).
  EngineFramePictureStore({
    required Future<EngineFrameTools> Function() tools,
    EngineFrameTools? Function()? openAlready,
    Duration part = const Duration(milliseconds: 16),
  }) : _open = tools,
       _openAlready = openAlready,
       _pace = PartsPace(part: part);

  final PartsPace _pace;

  final Future<EngineFrameTools> Function() _open;
  final EngineFrameTools? Function()? _openAlready;
  _Tools _its = _Tools();

  /// What a picture is laid with — null until the engine is open.
  EngineFrameTools? get toolsOpen => _its.open ??= _openAlready?.call();

  /// What [toolsOpen] waits for, opened the first time it is asked: a
  /// session laying nothing opens no engine. In no one's zone — what the
  /// store waits for once is not the first asker's to hold, as a test's
  /// fake clock would, for ever.
  Future<EngineFrameTools> get tools {
    final its = _its;
    return its.opening ??= Zone.root.run<Future<EngineFrameTools>>(
      () => _open().then((opened) => its.open = opened).whenComplete(() {
        its.through = true;
        _waits.tell();
      }),
    );
  }

  /// Whether [toolsOpen] is still to come: not open yet, nor found unable
  /// to open — what was asked of the store then heard why ([_noEngine]),
  /// and nothing waits for tools that will not come.
  bool get toolsAreToCome => toolsOpen == null && !_its.through;

  /// Whether the lay on its way waits for kernels still to be compiled
  /// ([FrameKernelsToCome]) — and with it every lay behind it, one at a
  /// time as they go: what a screen that draws nothing of its frame till
  /// its picture is there marks its place by (`FrameWaitMark`).
  bool get waitsForKernels => _its.waitsForKernels;

  /// Tells when the engine keeps this store's frames from the screen, or no
  /// more: [toolsAreToCome] or [waitsForKernels] has changed.
  ///
  /// ⛔Not for a screen to hear from [tools] itself: that future is in no
  /// one's zone, and its error goes to no listener of another zone's
  /// ([Zone.inSameErrorZone]) — a screen under a test's zone never heard
  /// that the engine would not open (🔬2026-11-11, the pin hung).
  Listenable get waits => _waits;
  final Telling _waits = Telling();

  /// Tells that every picture went with the tools it was laid with
  /// ([letGoWithItsTools]): a screen that shows one, or stands on a screen
  /// of those tools, lets go of it and asks for its frame again.
  Listenable get wentWithItsTools => _went;
  final Telling _went = Telling();

  /// Tells that a picture was laid into the store, or let go of — once the
  /// code on its way is through: a screen lets go of one in its paint,
  /// where a bar that hears it may not be painted again. What a bar that
  /// counts the frames whose pictures are there hears (the green band,
  /// `FramePictures.standingMoved`): every picture made comes in here, the
  /// walk's, a canvas's and a move's alike (the-screen-shows-a-frame-the-
  /// green-band-leaves-empty).
  ///
  /// ⛔Not a picture handed to another key, nor one a step was written
  /// into ([move], [patch]): that goes with an edit of a cel, which the
  /// cels tell — told here, a stroke would tell it at every step.
  Listenable get laidOrLetGo => _laidOrLetGo;
  final Telling _laidOrLetGo = Telling();
  late final _laidOrLetGoTold = OnceAMicrotask(_laidOrLetGo.tell);

  final _Held<K> _entries = _Held<K>();
  final PinCounts<K> _pins = PinCounts<K>();
  final List<_Lay<K>> _lays = [];
  int _clock = 0;

  /// Whether [key]'s picture is there — asked by a warmer and a ready bar
  /// over frames no screen draws now, so unlike [peek] it is no use of the
  /// picture: what the budget lets go of last among equals is what a
  /// screen drew last.
  bool holds(K key) => _entries.containsKey(key);

  /// Whether a picture held stands on [frame] for a screen
  /// ([FramePictureKey.standingOn]) — none where the keys are not frames'.
  bool holdsOneStandingOn(K frame) => _entries.standsOn(frame);

  /// The bytes [key]'s picture keeps, or null where there is none — what a
  /// warmer's walk weighs the window by; no use of the picture either.
  int? bytesOf(K key) => _entries[key]?.picture.bytes;

  /// The picture of [key], or null when there is none yet.
  EngineFramePicture? peek(K key) {
    final entry = _entries[key];
    if (entry == null) {
      return null;
    }
    entry.lastUsed = ++_clock;
    return entry.picture;
  }

  /// Lays [key]'s picture of [frame], composited whole on the engine.
  ///
  /// Lays wait their turn, one at a time; [shownNow] goes to the front —
  /// the frame on screen before any made ahead of it.
  ///
  /// 🗣️F-529 (유저 2026-11-01): 「어차피 화면 모든 프레임 바뀌니까 허용하고
  /// 굽던거 버리고 다시굽는게 맞지않을까」 — [gone] says the one asking has no
  /// use for it any more, and a lay all who asked for it are gone from is not
  /// made when its turn comes: it answers null. One no screen waits for goes
  /// to the engine a part at a time and is asked so between two of them
  /// ([_Lay.next], [EngineStackScreen.composeByParts]).
  ///
  /// [over] lays it over the picture of a film, where that is there when
  /// its turn comes: composited where it is fresh alone, in world pixels,
  /// and the film's elsewhere as it is ([EngineStackScreen.composeOver]).
  ///
  /// [holds] says where its chains' puts are held, if anywhere — for
  /// [standing] ([EngineStackScreen.compose]); one asked for meanwhile is
  /// laid for the first who asked.
  Future<EngineFramePicture?> lay(
    K key,
    StackedFrame frame, {
    bool shownNow = false,
    bool Function() gone = _stays,
    ({K film, ui.Rect fresh})? over,
    EngineChainHolds? holds,
    Object? standing,
  }) {
    final there = peek(key);
    if (there != null) {
      return Future.value(there);
    }
    for (final queued in _lays) {
      if (queued.key == key && !queued.givenUp.isSo) {
        queued.askers.add(gone);
        if (shownNow) {
          queued.shownNow = true;
          _lays
            ..remove(queued)
            ..insert(0, queued);
        }
        return queued.done.future;
      }
    }
    final lay = _Lay<K>(key, frame, over, holds, standing)
      ..askers.add(gone)
      ..shownNow = shownNow;
    if (shownNow) {
      _lays.insert(0, lay);
    } else {
      _lays.add(lay);
    }
    // Its turn, where none is on its way: asked while one is, it waits in
    // the line, at the front where the screen asked for it ([_turns]).
    _aTurn();
    return lay.done.future;
  }

  /// Gives up every lay all who asked for it are gone from: the steps of the
  /// one on its way run no further than is on its way to the GPU, and the next
  /// in the line begins. Asked for again, a lay given up is another's.
  ///
  /// 🚨NOT WHILE A HAND MOVES A VALUE (관제 2026-12-31, card a-tamabokes-
  /// radius-dragged-shows-its-last-picture-seconds-late): each value passed
  /// over is unwanted by the time its picture is laid, and is shown as it
  /// comes ([FramePictures.giveUpWhatNobodyWaitsFor] says when). One no
  /// screen asked for is given up between two of its parts all the same
  /// ([_Lay.next]): the hand waits behind it.
  void giveUpTheUnwanted() {
    for (final lay in _lays) {
      if (lay.unwanted) {
        lay.givenUp.giveUp();
      }
    }
  }

  /// Keeps [screen] as [key]'s picture — [key]'s frame laid on it already,
  /// by a screen that drew the frame as it stands — and answers it: what a
  /// [lay] of [key] would lay, laid once. Null, keeping nothing, where
  /// [key] has a picture or one is on its way: one picture a key.
  ///
  /// 🔬F-620 (S5_BA cut 352, 2026-11-19): a value dragged in a cel number's
  /// box composed the frame twice a value — on the screen that stands, and
  /// again as the picture of its key.
  EngineFramePicture? keepLaid(K key, EngineStackScreen screen) {
    if (_entries.containsKey(key) || _lays.any((lay) => lay.key == key)) {
      return null;
    }
    final picture = EngineFramePicture._(screen);
    _entries.hold(key, _Entry(picture)..lastUsed = ++_clock);
    _laidOrLetGoTold.ask();
    return picture;
  }

  /// Composes [frame] into the picture of [from] where it changed —
  /// [rect], in world pixels — and moves it to [to]: from here on [to]
  /// answers with it, and [from] no longer. [from] may be [to] — a stroke's
  /// next step. A frame over another world than the picture's is composed
  /// whole, over its own: a stroke past the page grows it.
  ///
  /// 🚨★★★IN PLACE, NEVER OVER — the display buffer's two lessons (F-104, 유저
  /// 2026-09-12 「페이스트 보드에 이전 프레임의 그림이 남아있음」; F-287, 유저
  /// 실기 10-04 · 10-05 · 10-12: two multiply rows went darker with every
  /// stroke above them). The engine composes each tile [rect] meets anew
  /// from the frame's rows, on nothing — nothing of what the tile held is
  /// under it.
  ///
  /// Answers false where there is no picture under [from]. [holds] says
  /// where its chains' puts are held, if anywhere.
  ///
  /// 🚨A PICTURE ANOTHER SCREEN SHOWS STAYS WHAT IT IS ON ITS WAY TO ANOTHER
  /// KEY: there [from] goes on answering with it, and [to] with a copy of
  /// it, composed where it changed. Two frames that stack alike are one
  /// picture — every page of nothing stacks nothing —, and the step of a
  /// pen on the one showed on the other (`FramePictureKey.standingOn`'s
  /// law; a stroke across two conte cells, 2026-11-09).
  bool patch({
    required K from,
    required K to,
    required ui.Rect rect,
    required StackedFrame frame,
    EngineChainHolds? holds,
  }) {
    final entry = _entries[from];
    if (entry == null) {
      return false;
    }
    _stepTaken(
      entry,
      _stepped(entry.picture, from, to, frame, rect, holds),
      from: from,
      to: to,
    );
    return true;
  }

  /// [frame] composed where it changed, at [rect], for the picture of
  /// [from] on its way to [to]: into [picture] — or over it, where that
  /// stays for another screen ([patch]). Answers the picture it is in.
  EngineFramePicture _stepped(
    EngineFramePicture picture,
    K from,
    K to,
    StackedFrame frame,
    ui.Rect rect,
    EngineChainHolds? holds,
  ) {
    if (from == to || !picture.isShownByAnother) {
      PictureWrites.wrote(PictureWrite.inPlace);
      _watched(picture, picture._composed(frame, changed: rect, holds: holds));
      return picture;
    }
    PictureWrites.wrote(PictureWrite.copied);
    final copy = _aPicture().._told = picture._told;
    try {
      _watched(
        copy,
        copy._composedOver(picture, frame, fresh: rect, holds: holds),
      );
    } on Object {
      copy._letGo();
      rethrow;
    }
    return copy;
  }

  /// [composed], a step of [picture]'s: where it did not go in, [picture]
  /// is let go of under every key that answers with it — none answers
  /// with a picture a step is missing from — and it says why to who shows
  /// it ([EngineFramePicture.failed]). The step was handed to the engine,
  /// which says so once the GPU is through ([GpuScreen.compose]).
  void _watched(EngineFramePicture picture, Future<void> composed) {
    unawaited(
      composed.then<void>(
        (_) {},
        onError: (Object error, StackTrace stack) {
          // Told before it is let go of: let go of and held by none, it is
          // freed there.
          picture._failedBy(error, stack);
          final under = [
            for (final MapEntry(:key, :value) in _entries.entries)
              if (identical(value.picture, picture)) key,
          ];
          under.forEach(letGo);
        },
      ),
    );
  }

  /// [made], the picture a step of [entry]'s is in, answers to [to].
  void _stepTaken(
    _Entry entry,
    EngineFramePicture made, {
    required K from,
    required K to,
  }) {
    if (identical(made, entry.picture)) {
      made._written();
      _moved(entry, from: from, to: to);
    } else {
      _answers(to, _Entry(made)..lastUsed = ++_clock);
    }
  }

  /// [patch] of a frame that waits for its plugins: composed in once they
  /// have run, the picture as it is meanwhile — the frame, where it changed,
  /// and from and to the keys, [into] says at each round, where it says any and a
  /// picture is under `from` then (↩️what it was: `FramePictureView._writeThrough`).
  /// Answers the key it went in under: none where it did not.
  Future<K?> patchThrough({
    required WriteThrough<K>? Function() into,
    EngineChainHolds? holds,
  }) async {
    ({K from, K to, _Entry entry})? at;
    // Its plug-ins' steps run first: nothing goes in until they have
    // (🗣️I-132-Q34 a).
    FxPluginRunsTold? told;
    final made = await FxPluginStages.recordedThrough<EngineFramePicture?>(
      () {
        final asked = into();
        final entry = asked == null ? null : _entries[asked.from];
        if (asked == null || entry == null) {
          at = null;
          return null;
        }
        final (:from, :to, :frame, :rect) = asked;
        at = (from: from, to: to, entry: entry);
        return _stepped(entry.picture, from, to, frame, rect, holds);
      },
      discard: (made) {
        if (!identical(made, at?.entry.picture)) {
          made?._letGo();
        }
      },
      told: (heard) => told = heard,
    );
    final went = at;
    if (made == null || went == null) {
      return null;
    }
    final (:from, :to, :entry) = went;
    made._told = {...made._told, ...?told};
    _stepTaken(entry, made, from: from, to: to);
    return to;
  }

  /// Moves the picture of [from] to [to] as it is — the caller vouches that
  /// it is [to]'s: a stroke that lands moves the frame it was drawn on,
  /// every step of it composed in already (one-picture-per-frame ②-4).
  /// Answers false where there is no picture under [from].
  bool move({required K from, required K to}) {
    final entry = _entries[from];
    if (entry == null) {
      return false;
    }
    _moved(entry, from: from, to: to);
    return true;
  }

  /// [entry] answers to [to] and not [from] from here on; the picture [to]
  /// answered with before is let go — nothing could ask for it again.
  void _moved(_Entry entry, {required K from, required K to}) {
    _entries.drop(from);
    _answers(to, entry);
  }

  void _answers(K key, _Entry entry) {
    final there = _entries.hold(key, entry);
    there?.picture._letGo();
  }

  /// The bytes the pictures keep on the GPU — the tiles they made
  /// ([madeBytes]) and those none weighs ([unownedBytes]): what the
  /// playback's line keeps within, and has room past.
  int get estimatedBytes => madeBytes + unownedBytes;

  /// 🗣️유저 2026-11-18 (F-610-Q2 「같은 타일은 한 벌만」): pictures made of
  /// the same hold one tile, weighed by the picture that made it. That one
  /// let go while others hold the tile, no picture weighs it: the engine
  /// counts it ([EnginePictures.unownedPictureBytes]), and the line sees
  /// every byte its pictures keep. ⚠️The count is every store's — another
  /// document's orphans too —, so the line may let go sooner than it must,
  /// never hold past itself.
  int get unownedBytes => EnginePictures.unownedPictureBytes;

  /// The bytes of the tiles the pictures made — each picture's own
  /// ([EngineFramePicture.bytes]), a tile many of them hold counted once.
  /// What the memory census sums store by store, the tiles no picture
  /// weighs counted once beside them.
  int get madeBytes {
    var total = 0;
    for (final entry in _entries.values) {
      total += entry.picture.bytes;
    }
    return total;
  }

  /// Lets go of pictures until at or under [maxBytes], by the playback
  /// budget's one order ([letGoWantedLatest]): the ones wanted LATEST first
  /// ([wantedAt]), never one pinned.
  bool enforceBudget({
    required int maxBytes,
    int? Function(K key)? wantedAt,
    int? laterThan,
  }) => letGoWantedLatest(
    entries: [
      for (final entry in _entries.entries)
        // ⛔A pinned picture is ON SCREEN: letting it go puts the very
        // picture the canvas draws back on the cold path (A6).
        if (!_pins.isPinned(entry.key)) entry,
    ],
    heldBytes: estimatedBytes,
    maxBytes: maxBytes,
    wantedAt: (entry) => wantedAt?.call(entry.key),
    lastUsed: (entry) => entry.value.lastUsed,
    bytesOf: (entry) => entry.value.picture.bytes,
    letGo: (entry) => letGo(entry.key),
    laterThan: laterThan,
  );

  /// Lets go of [key]'s picture.
  void letGo(K key) {
    final gone = _entries.drop(key);
    if (gone != null) {
      gone.picture._letGo();
      _laidOrLetGoTold.ask();
    }
  }

  /// Lets go of [key]'s picture as [letGo] does, unless a screen holds it
  /// ([retainPin]) — as the budget never lets one go ([enforceBudget]).
  void letGoUnpinned(K key) {
    if (!_pins.isPinned(key)) {
      letGo(key);
    }
  }

  /// [letGoUnpinned] for every key [dead] says none will ask for again.
  void letGoUnpinnedWhere(bool Function(K key) dead) =>
      _entries.keys.where(dead).toList().forEach(letGoUnpinned);

  /// Declares a holder of [key]'s picture — one the screen draws. Balanced
  /// by [releasePin]; counts nest.
  void retainPin(K key) => _pins.retain(key);

  void releasePin(K key) => _pins.release(key);

  /// Whether a screen holds [key]'s picture ([retainPin]).
  bool isPinned(K key) => _pins.isPinned(key);

  /// The bytes of every pinned key's picture — what the screen holds.
  int get pinnedBytes {
    var total = 0;
    for (final key in _pins.keys) {
      total += _entries[key]?.picture.bytes ?? 0;
    }
    return total;
  }

  void dispose() => _letGoOfAll();

  /// Lets go of every picture, and answers the lays waiting with none.
  void _letGoOfAll() {
    for (final lay in _lays) {
      lay.done.complete(null);
    }
    _lays.clear();
    for (final entry in _entries.values) {
      entry.picture._letGo();
    }
    if (_entries.isNotEmpty) {
      _entries.clear();
      _laidOrLetGoTold.ask();
    }
  }

  /// 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「장치를 잃으면 앱은 꺼지지
  /// 않고 새 장치를 열어 사본으로 되살린다」 — the tools the pictures were
  /// laid with went with their engine, and the pictures with them: every
  /// one is let go of, the lays waiting answered with none, and what is
  /// asked from here on waits for the tools asked for anew ([tools]) — as
  /// a store does before its engine is open. Told to who shows a picture
  /// ([wentWithItsTools]), and to who waits ([waits]).
  ///
  /// ⚠️A lay on its way on those tools is answered here, and lets go of
  /// what it laid when it comes ([_lay]).
  void letGoWithItsTools() {
    _letGoOfAll();
    _its = _Tools();
    _went.tell();
    _waits.tell();
  }

  /// The engine would not open: every lay asked for hears why.
  void _noEngine(Object error, StackTrace stack) {
    for (final lay in _lays) {
      lay.done.completeError(error, stack);
    }
    _lays.clear();
  }

  /// A turn of the lays once the tools are open, in no one's zone as
  /// [tools] is: a lay asked from under a test's fake clock would stand at
  /// the front, its awaits never run, and every lay behind it wait for ever.
  void _aTurn() {
    final its = _its;
    Zone.root.run(
      () => unawaited(
        tools.then(
          (_) => _turns.ask(),
          onError: (Object error, StackTrace stack) {
            // Why tools let go of since would not open is no word on the
            // next ones ([letGoWithItsTools]).
            if (identical(its, _its)) {
              _noEngine(error, stack);
            }
          },
        ),
      ),
    );
  }

  /// The lays, ONE AT A TIME: one asked for while another is on its way
  /// waits for it, at the front of the line where the screen asked for it
  /// ([lay]), and is given up there where its askers left it meanwhile.
  ///
  /// 🔬F-620 (S5_BA cut 352, Surface Pro 11, 2026-11-20): kept by hand with
  /// a flag on the lay, a lay the screen asked for went to the front past
  /// the one on its way and was laid beside it. A blur's value dragged on
  /// the timeline laid the frame at each value, about six at once on the
  /// engine (37 lays' 27.7 s from ask to laid, in a drag of 4.8 s), none
  /// given up, each value on the canvas 0.5–0.9 s late.
  late final _turns = OnePassAtATime(
    due: () => _lays.isNotEmpty,
    pass: _layTheFirst,
  );

  /// Whether a lay is on its way: its screen is freed only once it ends,
  /// let go of meanwhile or not ([_lay]) — a test ends after it.
  @visibleForTesting
  bool get debugIsLaying => _turns.onItsWay;

  /// One turn: the lay at the front laid, answered with what is there, or
  /// given up — [dispose] answers them all. The turns end where the tools
  /// they were asked with were let go of since ([letGoWithItsTools]): every
  /// lay in the line was asked after, of the ones asked for anew, and its
  /// turn comes with them ([_aTurn]).
  ///
  /// ⚠️A lay stays in [_lays] until it is done: the same key asked for
  /// meanwhile waits on it, not laid a second time over it. A key a
  /// picture moved to meanwhile ([move]) answers with it, before its turn
  /// and in it ([_lay]): one picture a key.
  Future<bool> _layTheFirst() async {
    if (toolsOpen == null) {
      return false;
    }
    final lay = _lays.first;
    final there = lay.unwanted ? null : peek(lay.key);
    if (there != null || lay.unwanted) {
      lay.done.complete(there);
      _lays.remove(lay);
      return true;
    }
    await _lay(lay);
    return true;
  }

  /// Lays [lay]'s picture, its plug-ins' steps run first: the turn of the
  /// lays behind it comes once it is done.
  ///
  /// One given up between two of its parts answers null where all who asked
  /// for it are gone, as one is whose turn came too late — and else stays in
  /// the line, behind what it gave way to: its turn comes again.
  Future<void> _lay(_Lay<K> lay) async {
    final its = _its;
    final picture = _aPicture();
    var waitsOn = false;
    // Asked of the lay as it stands, and of the line: one a screen waits for
    // goes before it.
    final next = lay.shownNow
        ? null
        : () => identical(_lays.firstOrNull, lay) ? lay.next : NextPart.none;
    try {
      final composed = await FxPluginStages.recordedThrough<Future<bool>>(
        () => _composedAs(lay, picture, next: next),
        discard: (round) => round.ignore(),
        goesOn: next == null ? null : (round) => round,
        told: (told) => picture._told = told,
        waitsForKernels: (waits) {
          its.waitsForKernels = waits;
          _waits.tell();
        },
        givenUp: lay.givenUp,
      );
      // 🚨ANSWERED ONCE THE GPU HAS LAID IT (the-ui-thread-never-enters-
      // the-driver B1-a, 2026-11-15): the engine lays it with this isolate
      // waiting for none of it, and a picture it did not lay is let go of
      // here and its askers hear why — as from a lay that threw where it
      // was asked, which each notes not to ask again at that content
      // (`FramePictures.noteFailureAt`). 🗣️관제 2026-11-15 05:09: 「메모리가
      // 없을 때는 드물지 않다」 — kept as laid, it was a wrong picture no one
      // would bake again. ⚠️The next lay waits for this one's GPU with it
      // (🔬main PC, S5_BA cut 352: a compose's submit to its done 0.75 ms
      // at the median, 3.7 ms at p90).
      final isLaid = await composed;
      // ↩️Held over the one that moved to its key while it was laid, that
      // one was no key's and never let go of: a whole picture kept for good
      // (2026-12-30, a stroke landed while its frame was laid ahead).
      final there = peek(lay.key);
      if (lay.done.isCompleted || there != null) {
        picture._letGo();
      } else if (!isLaid) {
        picture._letGo();
        waitsOn = !lay.unwanted;
        if (!waitsOn) {
          lay.done.complete(null);
        }
      } else {
        _entries.hold(lay.key, _Entry(picture)..lastUsed = ++_clock);
        _laidOrLetGoTold.ask();
      }
      if (!waitsOn && !lay.done.isCompleted) {
        lay.done.complete(there ?? picture);
      }
    } on StepsGivenUp {
      picture._letGo();
      if (!lay.done.isCompleted) {
        lay.done.complete(null);
      }
    } on Object catch (error, stack) {
      picture._letGo();
      if (!lay.done.isCompleted) {
        lay.done.completeError(error, stack);
      }
    } finally {
      if (!waitsOn) {
        _lays.remove(lay);
      }
    }
  }

  EngineFramePicture _aPicture() {
    final EngineFrameTools(:composite, :letters) = toolsOpen!;
    return EngineFramePicture._(EngineStackScreen(composite, letters));
  }

  Future<bool> _composedAs(
    _Lay<K> lay,
    EngineFramePicture picture, {
    required NextPart Function()? next,
  }) {
    final over = lay.over;
    return picture._laidAs(
      lay,
      over == null ? null : _entries[over.film]?.picture,
      next: next,
      pace: _pace,
    );
  }
}

bool _stays() => false;

final class _Entry {
  _Entry(this.picture);

  final EngineFramePicture picture;
  int lastUsed = 0;
}

/// A store's pictures by key, read as a map is and written through [hold],
/// [drop] and [clear] alone: those count, as they go, the frames a picture
/// held stands on for a screen ([FramePictureKey.standingOn]) — what
/// [standsOn] answers by.
///
/// 🔬↩️That was a walk over every picture held, for every frame a playback
/// walk weighs that is not held — the frames still to come past the
/// window. The Surface Pro 11, the 1500-cut test file's conte played, the
/// walk at rest (2026-12-04): 17% of the UI isolate's samples, a pass over
/// some 6,000 pictures for each of thousands of frames (card
/// conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file).
final class _Held<K extends Object> {
  final Map<K, _Entry> _entries = {};
  final Map<K, int> _standing = {};

  _Entry? operator [](K key) => _entries[key];
  bool containsKey(K key) => _entries.containsKey(key);
  bool get isNotEmpty => _entries.isNotEmpty;
  Iterable<K> get keys => _entries.keys;
  Iterable<_Entry> get values => _entries.values;
  Iterable<MapEntry<K, _Entry>> get entries => _entries.entries;

  /// Whether a picture held stands on [frame] for a screen.
  bool standsOn(K frame) => _standing.containsKey(frame);

  /// [key]'s picture is [entry] from here on; answers the entry it had.
  _Entry? hold(K key, _Entry entry) {
    final there = _entries[key];
    _entries[key] = entry;
    if (there == null) {
      _count(key, 1);
    }
    return there;
  }

  /// [key] holds no picture from here on; answers the entry it had.
  _Entry? drop(K key) {
    final gone = _entries.remove(key);
    if (gone != null) {
      _count(key, -1);
    }
    return gone;
  }

  void clear() {
    _entries.clear();
    _standing.clear();
  }

  void _count(K key, int by) {
    final frame = switch (key) {
      final FramePictureKey standing when standing.standingFor != null =>
        standing.ofTheFrame as K,
      _ => null,
    };
    if (frame == null) {
      return;
    }
    final now = (_standing[frame] ?? 0) + by;
    if (now == 0) {
      _standing.remove(frame);
    } else {
      _standing[frame] = now;
    }
  }
}

/// What a lay comes to, in no one's zone as the turns are: askers of the
/// one picture wait on it together, and it is not the first asker's clock
/// to hold. A failure goes as a value and each asker's reading throws it:
/// an error does not cross into a zone other than its own.
final class _LayAnswer {
  final Completer<EngineFramePicture? Function()> _read = Zone.root.run(
    Completer<EngineFramePicture? Function()>.new,
  );

  bool get isCompleted => _read.isCompleted;

  Future<EngineFramePicture?> get future => _read.future.then((read) => read());

  void complete(EngineFramePicture? picture) => _read.complete(() => picture);

  void completeError(Object error, StackTrace stack) =>
      _read.complete(() => Error.throwWithStackTrace(error, stack));
}

final class _Lay<K> {
  _Lay(this.key, this.frame, this.over, this.holds, this.standing);

  final K key;
  final StackedFrame frame;
  final ({K film, ui.Rect fresh})? over;
  final EngineChainHolds? holds;
  final Object? standing;

  /// Each asker's word on whether it still wants the picture.
  final List<bool Function()> askers = [];
  final _LayAnswer done = _LayAnswer();

  /// Its steps' word on whether anyone waits for them still
  /// ([EngineFramePictureStore.giveUpTheUnwanted]).
  final GpuGivenUp givenUp = GpuGivenUp();

  /// Whether a screen waits for it: it goes to the engine whole.
  bool shownNow = false;

  /// Whether every one who asked for it is gone.
  bool get unwanted => askers.every((gone) => gone());

  /// What of it goes to the engine now.
  NextPart get next => unwanted
      ? NextPart.none
      : shownNow
      ? NextPart.rest
      : NextPart.one;
}
