import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/argb_channels.dart';
import '../../core/progress_share.dart';
import '../../core/screens_turn.dart';
import '../../models/bitmap_surface.dart';
import '../../models/brush_frame_key.dart';
import '../../models/pixel_verb_settings.dart';
import '../bitmap_surface_geometry.dart' show rememberInkOf;
import '../brush_frame_editing_coordinator.dart';
import '../cache_invalidation_executor.dart';
import '../canvas_selection.dart' show SelectionMaskOptions;
import '../canvas_selection_region.dart';
import '../cel_pixel_overwrite.dart';
import '../cel_source_effect_pass.dart';
import '../cels_ahead.dart' show CelsReadFirst;
import '../cel_pixel_region.dart';
import '../command.dart';

/// One cel a pixel verb acts on, with the region ALREADY restated in that
/// cel's own artwork space.
///
/// 🚨The region is frozen here, at the moment the command is built, and
/// never re-read from the session. A command that asked the live selection
/// again on the way back would restore whatever happened to be selected at
/// undo time — recolour, deselect, draw a new marquee somewhere else, press
/// Ctrl+Z, and the wrong pixels come back.
class CelPixelTarget {
  const CelPixelTarget({required this.key, this.region});

  final BrushFrameKey key;

  /// Null = the whole drawing, pasteboard included.
  final CanvasSelectionRegion? region;
}

/// A pixel verb of the colour edit list ([CelPixelVerb]) as one undoable
/// step across every cel the scope ladder named.
///
/// ⛔RETAINS RECIPES, NOT SURFACES. Every other pixel command on the stack
/// keeps a pre-surface and a post-surface ([BrushStrokeHistoryCommand]),
/// which is right for a stroke — it changes a handful of tiles — and wrong
/// here: a pass over a frame-range selection touches every tile of every
/// cel it names, so snapshots would retain tens of megabytes and push the
/// rest of the session's history off the byte budget. See
/// [overwriteCelPixels] for what a recipe costs instead (three bytes for
/// line art).
///
/// Redo re-runs the forward pass rather than restoring a post-surface: the
/// pass is deterministic, so the second run produces the same pixels and
/// the same recipe as the first.
class CelPixelOverwriteCommand
    implements
        Command,
        RetainedBytesCommand,
        WorksAheadCommand,
        ChangesOnlyPictures {
  CelPixelOverwriteCommand({
    required this.coordinator,
    required this.targets,
    required this.channel,
    required Uint8List value,
    required this.description,
    this.selector,
    this.threshold = 0,
    this.options = SelectionMaskOptions.none,
    this.cacheInvalidationSink,
  }) : _value = Uint8List.fromList(value),
       assert(
         value.length == channel.byteCount,
         'value must carry exactly the channel bytes.',
       );

  /// The ONE place a verb becomes a channel, a value, a selector and a cut.
  ///
  /// ⛔Five verbs, one translation. 색 삭제 and 픽셀 삭제 are both alpha
  /// writes of zero and differ only in which pixels they take, so anything
  /// deciding that per call site would be deciding it five times.
  ///
  /// [argb]'s alpha is deliberately dropped throughout — 색 변환 keeps the
  /// drawing's own shape (유저 확정: "RGB만 쓰는거 ok"), and the colour verbs
  /// COMPARE against RGB, where a swatch's own transparency means nothing.
  ///
  /// [settings] is what the list's knobs hold (I-13): 2치화's cut and the
  /// colour verbs' reach, each read only by the verbs it is for.
  factory CelPixelOverwriteCommand.forVerb({
    required BrushFrameEditingCoordinator coordinator,
    required List<CelPixelTarget> targets,
    required CelPixelVerb verb,
    required int argb,
    PixelVerbSettings settings = const PixelVerbSettings(),
    SelectionMaskOptions options = SelectionMaskOptions.none,
    CacheInvalidationSink? cacheInvalidationSink,
  }) => CelPixelOverwriteCommand(
    coordinator: coordinator,
    targets: targets,
    channel: verb.channel,
    // ⚠️Exhaustive on the VERB, not on its channel — the line above already
    // says why: this factory is where a VERB becomes a channel, a value and
    // a selector, so the value is the verb's answer and not the channel's.
    // Switching on the channel instead would demand a case here for every
    // channel that exists, including ones no verb has, and each of those
    // cases would be unreachable — a false alarm the next author has to
    // work out. Adding a sixth VERB is what must stop here, and does.
    value: switch (verb) {
      CelPixelVerb.replaceTargetColour ||
      CelPixelVerb.replaceColour => Uint8List.fromList([
        argbRed(argb),
        argbGreen(argb),
        argbBlue(argb),
      ]),
      CelPixelVerb.binarize => Uint8List.fromList([255]),
      CelPixelVerb.clearPixels ||
      CelPixelVerb.deleteColour ||
      CelPixelVerb.keepColour => Uint8List.fromList([0]),
    },
    selector: verb.selectorFor(
      // 대상 색 변환's current colour is what it writes; what it picks by is
      // the target its row keeps.
      verb == CelPixelVerb.replaceTargetColour ? settings.targetColour : argb,
      tolerance: switch (verb) {
        CelPixelVerb.replaceTargetColour => settings.replaceTargetTolerance,
        CelPixelVerb.deleteColour => settings.deleteColourTolerance,
        CelPixelVerb.keepColour => settings.keepColourTolerance,
        CelPixelVerb.replaceColour ||
        CelPixelVerb.clearPixels ||
        CelPixelVerb.binarize => 0,
      },
    ),
    threshold: switch (verb) {
      CelPixelVerb.binarize => settings.binarizeThreshold,
      CelPixelVerb.replaceTargetColour ||
      CelPixelVerb.replaceColour ||
      CelPixelVerb.clearPixels ||
      CelPixelVerb.deleteColour ||
      CelPixelVerb.keepColour => 0,
    },
    description: switch (verb) {
      CelPixelVerb.replaceTargetColour => 'Replace target colour',
      CelPixelVerb.replaceColour => 'Replace colour',
      CelPixelVerb.clearPixels => 'Clear pixels',
      CelPixelVerb.binarize => 'Binarize',
      CelPixelVerb.deleteColour => 'Delete colour',
      CelPixelVerb.keepColour => 'Keep colour',
    },
    options: options,
    cacheInvalidationSink: cacheInvalidationSink,
  );

  /// 색 변환 — [forVerb] with the verb spelled out, kept because the call
  /// sites read better and the tests aim at it.
  factory CelPixelOverwriteCommand.replaceColour({
    required BrushFrameEditingCoordinator coordinator,
    required List<CelPixelTarget> targets,
    required int argb,
    SelectionMaskOptions options = SelectionMaskOptions.none,
    CacheInvalidationSink? cacheInvalidationSink,
  }) => CelPixelOverwriteCommand.forVerb(
    coordinator: coordinator,
    targets: targets,
    verb: CelPixelVerb.replaceColour,
    argb: argb,
    options: options,
    cacheInvalidationSink: cacheInvalidationSink,
  );

  /// 픽셀 비우기: the cel keeps its exposure and its colour bytes, and
  /// loses its coverage.
  factory CelPixelOverwriteCommand.clearPixels({
    required BrushFrameEditingCoordinator coordinator,
    required List<CelPixelTarget> targets,
    SelectionMaskOptions options = SelectionMaskOptions.none,
    CacheInvalidationSink? cacheInvalidationSink,
  }) => CelPixelOverwriteCommand.forVerb(
    coordinator: coordinator,
    targets: targets,
    verb: CelPixelVerb.clearPixels,
    argb: 0,
    options: options,
    cacheInvalidationSink: cacheInvalidationSink,
  );

  final BrushFrameEditingCoordinator coordinator;
  final List<CelPixelTarget> targets;
  final CelPixelChannel channel;

  /// Which pixels the pass takes, beyond coverage — null takes them all.
  /// See [celPixelParticipates] for why a colour selector is safe on an
  /// alpha write and an alpha-reading one would not be.
  final CelColorKey? selector;

  /// 2치화's cut, or 0 — [overwriteCelPixels]' threshold. The forward pass
  /// reads it; the undo does not, since a recipe is assigned as it is.
  final int threshold;
  final SelectionMaskOptions options;
  final CacheInvalidationSink? cacheInvalidationSink;
  final Uint8List _value;

  @override
  final String description;

  /// What the forward pass ACTUALLY did, in the order it did it: which row
  /// it went through, and what that cel's pixels were.
  ///
  /// 🚨Not a map keyed by cel. Undo has to replay the very target the
  /// forward pass used, because the region rides on the target: with two
  /// linked rows carrying different poses, walking `targets.reversed` would
  /// reach the OTHER row first and restore the recipe through a region it
  /// was never measured against.
  final List<({CelPixelTarget target, CelPixelRestore restore})> _applied = [];

  @override
  /// ⛔[undone] changes nothing here: a recipe is not a pair. It records
  /// what the pixels WERE, and redo re-runs the forward pass rather than
  /// restoring a stored post-surface — so the same bytes ride either stack.
  int estimatedRetainedBytes({required bool undone}) {
    var total = 0;
    for (final entry in _applied) {
      total += entry.restore.estimatedRetainedBytes;
    }
    return total;
  }

  /// Each cel the step reads, read as it reads it — every cel the targets
  /// reach for a redo ([_forwardPasses]), every cel it changed for an undo
  /// — before [execute] clears what it measured or any cel is written.
  /// ↩️Each was read as the step came to it, after the cels before it were
  /// written: a cel that would not read stopped half a step, and taken again
  /// a redo measured the cels it had already changed, their pixels gone
  /// from its undo (card ⓐ-2, 공통 12-18).
  @override
  void readCelsFirst(CelsReadFirst cels, {required bool undo}) {
    final reached = undo
        ? [for (final entry in _applied) entry.target]
        : _celsReached();
    for (final CelPixelTarget(:key) in reached) {
      cels.read(key, () => coordinator.currentSurfaceOf(key));
    }
  }

  /// The cels its last run changed — what its undo puts back, and its redo
  /// changes again.
  @override
  void visitCels(void Function(BrushFrameKey cel) visit) {
    for (final entry in _applied) {
      visit(entry.target.key);
    }
  }

  @override
  void execute() {
    // Cleared first: a redo measures the cels again rather than trusting
    // the values it happens to be holding. The pass is deterministic, so
    // the second reading equals the first — but only because it IS a
    // reading, and a stale recipe would quietly outlive a canvas resize.
    _applied.clear();
    for (final (:target, :surface, :restore) in _forwardPasses()) {
      _applied.add((target: target, restore: restore));
      _inkKnown(surface);
      coordinator.restoreSurfaceSnapshot(
        target.key,
        surface,
        cacheInvalidationSink: cacheInvalidationSink,
      );
    }
    _ahead = null;
  }

  /// What [execute] would leave each target's cel as, written nowhere — by
  /// the row each target names, a cel two rows reach shown on both as the
  /// first one's pass lands it once. A cel the pass would not touch is left
  /// out.
  ///
  /// 🗣️I-164 (유저 2026-11-05): the colour edit list's preview — 「누르면
  /// 프리뷰로 보임」. ★THE PRESS'S OWN PASS, so what shows is what lands.
  Map<BrushFrameKey, BitmapSurface> preview() {
    final byCel = {
      for (final (:target, :surface, restore: _) in _forwardPasses())
        coordinator.frameStore.canonicalKeyOf(target.key): surface,
    };
    return {
      for (final target in targets)
        target.key: ?byCel[coordinator.frameStore.canonicalKeyOf(target.key)],
    };
  }

  /// The forward pass over each cel [targets] reach, as it stands — taken
  /// as it is walked, so [execute] lands each before the next is read; the
  /// pass [workAhead] worked out for a cel, where it was worked out from
  /// these very pixels.
  Iterable<
    ({CelPixelTarget target, BitmapSurface surface, CelPixelRestore restore})
  >
  _forwardPasses() sync* {
    for (final target in _celsReached()) {
      final before = coordinator.currentSurfaceOf(target.key);
      final result =
          _taken(target, before, undo: false) ?? _forwardPass(target, before);
      final restore = result.restore;
      if (restore == null) {
        // Nothing under the region — an empty cel, or a selection that
        // missed this row's drawing entirely. 없는 곳엔 아무 동작 안 함.
        continue;
      }
      yield (target: target, surface: result.surface, restore: restore);
    }
  }

  /// [targets], each cel once: a cel already reached through another row
  /// is done. The region of the FIRST row that reached it is the one that
  /// applies; a linked pair with different poses is the only way that can
  /// even be noticed, and stack order is the tiebreak everywhere else too.
  Iterable<CelPixelTarget> _celsReached() sync* {
    final done = <BrushFrameKey>{};
    for (final target in targets) {
      if (done.add(coordinator.frameStore.canonicalKeyOf(target.key))) {
        yield target;
      }
    }
  }

  /// The forward pass over [before] — [target]'s cel as it stands.
  _Pass _forwardPass(CelPixelTarget target, BitmapSurface before) =>
      _forwardBy(overwriteCelPixels, target, before);

  /// [_forwardPass] by [by]: waited for, or told ([workAhead]).
  T _forwardBy<T>(
    _Overwrites<T> by,
    CelPixelTarget target,
    BitmapSurface before,
  ) {
    passesHere += 1;
    return by(
      surface: before,
      channel: channel,
      walk: celPixelWalkFor(
        surface: before,
        region: target.region,
        options: options,
      ),
      value: _value,
      selector: selector,
      threshold: threshold,
    );
  }

  /// [restore] put back over [current] — [target]'s cel as it stands.
  _Pass _undoPass(
    CelPixelTarget target,
    BitmapSurface current,
    CelPixelRestore restore,
  ) => _undoBy(overwriteCelPixels, target, current, restore);

  /// [_undoPass] by [by]: waited for, or told ([workAhead]).
  T _undoBy<T>(
    _Overwrites<T> by,
    CelPixelTarget target,
    BitmapSurface current,
    CelPixelRestore restore,
  ) {
    passesHere += 1;
    return by(
      surface: current,
      channel: channel,
      walk: celPixelWalkFor(
        surface: current,
        region: target.region,
        options: options,
      ),
      restore: restore,
      // The SAME selector: an alpha write preserves RGB, so it picks
      // exactly the pixels the forward pass picked and the recipe's
      // positional walk lines up. A colour write's picks no pixel of the
      // walk either way ([celPixelParticipates]).
      selector: selector,
    );
  }

  /// How many passes this command has made where it was taken — none that
  /// [workAhead] worked out and the step took.
  @visibleForTesting
  int passesHere = 0;

  /// What [workAhead] last worked out: the passes of the step — [undo]'s,
  /// or the forward one's — by the cel each was worked out for, with the
  /// very pixels it was worked out from. Let go of by the step.
  ({bool undo, Map<BrushFrameKey, _Worked> by})? _ahead;

  /// The pass [workAhead] worked out for [target]'s cel, taken — where it
  /// was worked out for this direction from [from], these very pixels.
  /// ⛔So an answer can go stale, and never wrong: a cel drawn on or kept
  /// anew since is passed where it is taken, as it always was.
  _Pass? _taken(
    CelPixelTarget target,
    BitmapSurface from, {
    required bool undo,
  }) {
    final ahead = _ahead;
    if (ahead == null || ahead.undo != undo) {
      return null;
    }
    final worked = ahead.by.remove(
      coordinator.frameStore.canonicalKeyOf(target.key),
    );
    return worked != null && identical(worked.from, from) ? worked.made : null;
  }

  /// Each cel's pass — the step's, or with [undo] its undo's — worked out
  /// AHEAD of it, one cel at a time with the screen's turn after each
  /// ([theScreensTurn]), how many of the cels are done told to `report`:
  /// the step lands each where it would have worked it out ([_taken]). A
  /// cel kept in a file is thawed first, on a worker
  /// ([BrushFrameStore.thawAhead]), all of them set off at once.
  ///
  /// 🗣️F-615 (유저 2026-11-19): 「여러 블록 색 삭제할때 진행창이 멈춤. 항상
  /// 하듯이 ui안멈추게 뒤에서 돌게?하고 대상 프레임 수에 맞춰서 몇퍼센트인지
  /// 표시」 — what it reaches told cel by cel, a cel two rows reach once.
  /// 🔬S5_BA cut 352, every drawing row over its 36 frames — 85 cels: the
  /// thaw 374 ms, the pass 1,482 ms (a cel's 7 ms by the median, 171 at
  /// most), the landing about 375 — every one in a single turn of the UI
  /// isolate behind a window that could not draw.
  ///
  /// ⛔The pass is the engine's (`overwriteCelPixels`), whose tiles only
  /// this isolate reaches, so it is not a worker's; the thaw is. 🚨It is
  /// told, not waited for (`overwriteCelPixelsOnceTold`, card
  /// the-ui-isolate-still-waits-for-the-gpu-in-places W3): a cel's turn
  /// stood for the GPU twice. ⚠️What is not worked ahead — a step the work
  /// ahead did not reach, the preview — still waits where it is taken
  /// (the card's -Q1 law: what is read in the turn it is asked waits).
  @override
  WorkAhead? workAhead({required bool undo}) => (report) async {
    final by = <BrushFrameKey, _Worked>{};
    _ahead = (undo: undo, by: by);
    final cels = undo
        ? [for (final entry in _applied.reversed) entry]
        : [
            for (final target in _celsReached())
              (target: target, restore: null),
          ];
    final store = coordinator.frameStore;
    final canvasSize = coordinator.sessionStore.canvasSize;
    final thawed = [
      for (final (:target, restore: _) in cels)
        store.thawAhead(target.key, canvasSize: canvasSize),
    ];
    for (final (index, (:target, :restore)) in cels.indexed) {
      await thawed[index];
      final from = coordinator.currentSurfaceOf(target.key);
      final made = await (restore == null
          ? _forwardBy(overwriteCelPixelsOnceTold, target, from)
          : _undoBy(overwriteCelPixelsOnceTold, target, from, restore));
      // Its ink known here, ahead: the step finds it so ([_inkKnown]).
      _inkKnown(made.surface);
      by[store.canonicalKeyOf(target.key)] = (from: from, made: made);
      report(doneShare(index + 1, cels.length));
      await theScreensTurn();
    }
  };

  @override
  void undo() {
    for (final entry in _applied.reversed) {
      final target = entry.target;
      final current = coordinator.currentSurfaceOf(target.key);
      final result =
          _taken(target, current, undo: true) ??
          _undoPass(target, current, entry.restore);
      _inkKnown(result.surface);
      coordinator.restoreSurfaceSnapshot(
        target.key,
        result.surface,
        cacheInvalidationSink: cacheInvalidationSink,
      );
    }
    _ahead = null;
  }
}

/// [surface] — a cel a pass made, about to land — with its ink known.
///
/// The landing asks whether the cel still shows anything — the block's
/// tint (`BrushFrameStore.celHasRenderableContent`) — and a tile the
/// engine made reads itself back to answer. Asked here, the answer is the
/// tile's own from now on ([BitmapTile.hasInk]). A tile a pass on the
/// engine landed knows its own already — the pass folds each one's box
/// (`Passed::land`, rust/src/kernels/cel_pixel/mod.rs) —, so the scan asks
/// only what is left: a tile the walk passed by, a cel's tile on another
/// grid. 🔬F-615: a delete that
/// cleared S5_BA's 85 cels read them back in the landing, 310 of its 722
/// ms.
/// 🚨IN ONE SCAN ([rememberInkOf]), never a tile at a time: a cel left
/// clear has no tile that answers early, and each read its bytes back by
/// itself — 🔬픽셀 비우기 over a 5000² cel filled whole read 1,600 tiles
/// back, 1.2 s of its 1.6 s ahead (card whole-canvas-pixel-verbs-are-slow-
/// on-a-5000-canvas, 2026-12-04, the desktop's VM).
/// 🚨WHEREVER THE PASS WAS MADE — worked out ahead or where the step is
/// taken: a press on one block works nothing out ahead
/// (`takeBehindTheWaitWindow`), and ↩️till 2026-12-04 its landing alone
/// read the tiles one by one (검증/서피스, a Surface Pro 11: ten cels
/// cleared behind the window went 1.1–1.3 s → 0.37–0.43 s a cel with the
/// scan ahead, and one cleared at once stood 1.06–1.23 s as before).
void _inkKnown(BitmapSurface surface) {
  rememberInkOf([surface]);
  surface.showsSomething;
}

/// A pass over one cel: the cel as it leaves it, and the recipe that
/// undoes it — null where it touched nothing.
typedef _Pass = ({BitmapSurface surface, CelPixelRestore? restore});

/// The pass's road: [overwriteCelPixels], waited for, or
/// [overwriteCelPixelsOnceTold], told.
typedef _Overwrites<T> =
    T Function({
      required BitmapSurface surface,
      required CelPixelChannel channel,
      required CelPixelWalk walk,
      Uint8List? value,
      CelPixelRestore? restore,
      CelColorKey? selector,
      int threshold,
    });

/// A pass [CelPixelOverwriteCommand.workAhead] worked out: what it [made]
/// of the very pixels it was worked out [from].
typedef _Worked = ({BitmapSurface from, _Pass made});
