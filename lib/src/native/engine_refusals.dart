import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:gpu_engine/gpu_engine.dart'
    show GpuDeviceWent, GpuEngine, GpuRefused;

import '../core/telling.dart';
import '../services/diagnostics/gpu_loss_log.dart';
import 'app_gpu_engine.dart'
    show
        appGpuEngineIsGone,
        appGpuEngineLossLines,
        appGpuEngineOpen,
        appGpuEngineOpeningsRefused,
        appGpuEngineWaitsPastTheirLimit,
        appGpuEngineWentBy,
        isTheAppsEngine;
import 'app_kernels_ahead.dart' show openTheAppsEngineAgain;

/// 🚨A JOB THE GRAPHICS DEVICE REFUSED IS TOLD — ONCE A CAUSE, A RUN.
///
/// 🗣️gpu-canonical-store-Q14 (유저 2026-11-11): 「공통 알림 창으로 한 번
/// 알린다」 — 「실패가 처음 났을 때 공통 알림 창(닫기 버튼)을 한 번 띄운다 …
/// 같은 실행에서 같은 까닭으로는 다시 띄우지 않는다. 획이 사라진 경우와
/// 캔버스가 멈춘 경우 둘 다 같은 창이다」. ↩️Till then a refusal reached the
/// console alone: a stroke was gone, or the canvas stood on the picture it
/// showed, and nothing said whether the app had stopped.
///
/// ONE home. A refusal is thrown as what it is ([GpuRefused]) and ends
/// where every error of the app's ends — reported to Flutter by what caught
/// it (a paint, a pen's lift, a frame's making) or uncaught, on its way out
/// of a future — and both doors are watched here ([install]). ⛔Nothing
/// that catches one says so itself: a catch that told would be a second
/// place to forget.
///
/// 🚨AND A JOB PAST WHAT A PAGE HOLDS IS ONE CAUSE, OF ITS OWN WORDS
/// ([RefusalTold.tooLarge]; card a-tall-wave-warp-is-refused-by-the-
/// engine-and-blanks-the-canvas, 1.0.2). ↩️It was told as any refusal is —
/// 「저장한 뒤 앱을 다시 시작해 주세요」 — and a restart draws nothing more of
/// an effect whose value asks for more than the device takes at once.
///
/// A cause is the refusal's own type, named by what threw it — the engine's
/// answer, room for tiles (`TileRoomRefused`), a read back
/// (`GpuReadFailed`). A refusal comes again at every stroke and frame once
/// it starts, and its cause is told once.
///
/// 🚨A DEVICE THAT IS GONE IS ONE CAUSE, whatever is refused for it
/// ([appGpuEngineIsGone]): the driver took it away, and every job of every
/// type is refused from then on — a read back, a landing, a frame. ↩️By
/// type alone that one cause was told once a type.
///
/// 🚨AND THE APP OPENS ANOTHER ENGINE FOR IT, IN PLACE OF TELLING A
/// REFUSAL. 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「장치를 잃으면 앱은
/// 꺼지지 않고 새 장치를 열어 사본으로 되살린다」. The first refusal heard of
/// a device that is gone is where the app learns that it went (관제
/// 2026-11-11 22:3x: 「방아쇠는 거절을 듣는 한 곳이 「장치가 갔다」를 처음 들을
/// 때」): after the turn it is heard in, the app lets that engine go and
/// opens another behind the launch's wait window
/// ([openTheAppsEngineAgain]), and once it stands on it says that the
/// device started again, and why as far as anything says
/// ([openedAnother], [wentBy]) — 🗣️유저 2026-11-11
/// (a-lost-gpu-device-keeps-the-unsaved-tiles-Q1): 「그래픽 장치가 다시
/// 시작되었다고 알린다」 · 「그래픽장치가 왜 다시시작되었는지는 알수있게」.
/// What is refused while it does is that one loss, and said by no window —
/// and so is what the engine let go of refuses after it stands on the
/// next, a job on it that ended late ([GpuRefused.ofAGoneDevice]). Each
/// device that goes is one such opening (관제 2026-11-13 10:11: 「두
/// 번째 손실은 새 사건이다」).
///
/// ⚖️BUT NOT WITHIN [openAnotherApart] OF THE LAST OPENING. A device that
/// goes again that soon is told as a refusal is — Q14's sentence, 「저장한 뒤
/// 앱을 다시 시작해 주세요」 — and the app stays on the engine that is gone,
/// which it can still be saved from. What took a device may take the next
/// the same way, with no hand in it — a job of this app's that hangs it,
/// run again by the frame the canvas stands on — and each turn of that is
/// a wait window over every input; and Windows counts a device's hangs: by
/// default it stops the whole machine at the sixth where five came, each
/// recovered from, within one minute (Microsoft Learn, "Timeout detection
/// and recovery", `TdrLimitCount` · `TdrLimitTime`; read 2026-11-13).
/// 🗣️a-lost-gpu-device-keeps-the-unsaved-tiles-Q2 (유저 2026-11-13): 「1분
/// 안에 또 꺼지면 되살리지 않는다」 — the bound and its minute, built
/// before they were asked of, as the user chose them.
///
/// And where no engine stands in the place of the one let go — none would
/// open, asked for as long as the app asks ([openTheAppsEngineAgain]), or
/// its device went as it was made ready — that is told as a refusal is,
/// the same cause, and what each ask was refused by is written with it
/// ([appGpuEngineLossLines]).
abstract final class EngineRefusals {
  /// Tells a cause the first time it is heard this run: the shell shows
  /// its window at each telling (`HomePage`).
  ///
  /// 🚨TOLD AFTER THE TURN IT IS HEARD IN: an error ends wherever it is
  /// thrown, in a paint too, and no window can be asked for there.
  static Listenable get told => _told;
  static final Telling _told = Telling();
  static final Set<Object> _causes = {};

  /// What [told] was told of last, for the shell to say.
  static RefusalTold get toldOf => _toldLast.of;

  /// What was being made as that was refused, where what reported it said
  /// ([FailureOfAPlace]) — null where it did not: a stroke's landing.
  ///
  /// 🚨THE WINDOW NAMES IT (card a-tall-wave-warp-is-refused-by-the-engine-
  /// and-blanks-the-canvas, 검증/메인PC 2026-12-25): the walk ahead makes
  /// every cut's frames, and a file whose third cut is refused put the
  /// window up as it opened, over a first cut that was drawn as it should
  /// be — which read as if that one were not.
  static RefusedPlace? get toldAt => _toldLast.at;

  static _Told _toldLast = _aJobOfNoPlace;
  static const _Told _aJobOfNoPlace = (of: RefusalTold.aJob, at: null);

  /// The cause of every refusal once the app's device is gone.
  static const Object _deviceGone = #deviceGone;

  /// Tells that the app stands on another engine, opened in place of one
  /// whose device went ([wentBy] says why): the shell says so at each
  /// telling (`HomePage`).
  static Listenable get openedAnother => _openedAnother;
  static final Telling _openedAnother = Telling();

  /// Why the device of the engine last let go went, as far as anything
  /// says ([GpuDeviceWent]).
  static GpuDeviceWent get wentBy => _wentBy;
  static GpuDeviceWent _wentBy = GpuDeviceWent.unsaid;

  /// How long after it opened another engine the app opens none more.
  static const Duration openAnotherApart = Duration(minutes: 1);

  /// Test seam: the clock [openAnotherApart] is read by.
  @visibleForTesting
  static DateTime Function()? debugClockOverride;

  static DateTime _now() => (debugClockOverride ?? DateTime.now)();

  /// How the app opens another engine in place of one that is gone.
  static Future<void> Function() _openAnother = openTheAppsEngineAgain;

  /// Another being opened now — till the app stands on it, or on none —
  /// and when one was last opened.
  ///
  /// 🚨THE MINUTE IS COUNTED FROM AN ENGINE THAT OPENED, not from the ask
  /// for one: Q2's 「1분 안에 또 꺼지면」 is of a device that goes again
  /// after one was opened in its place (관제 2026-12-01 16:51: 「되살아난
  /// 직후에 또 꺼지는 경우의 법이다 … 시계는 선 때에 찍는다」). ↩️Stamped
  /// as the app asked: an opening that was refused, no device made,
  /// counted as one — one value answering both 「was a device opened」
  /// and 「did the app ask」.
  ///
  /// ⚠️AN ENGINE WHOSE DEVICE WENT AS IT WAS MADE READY COUNTS: that is
  /// a device gone again. The app stays on it, gone, and every refusal
  /// after would open the next — a wait window and a device at each,
  /// which is what the minute is there to stop.
  static Future<void>? _opening;
  static DateTime? _openedAnotherAt;

  /// Watches both doors, for the app's lifetime: `main`, once — each still
  /// hears what it heard. [openAnother] is how the app opens another
  /// engine: the launch's own path, but for a test that stands in for it.
  ///
  /// ⛔SECOND: `CaughtErrors.install` wraps the same two doors (F-655).
  /// Two, so not merged (3의 규칙, CLAUDE.md 절대명령 1); a third merges the
  /// three.
  static void install({
    Future<void> Function() openAnother = openTheAppsEngineAgain,
  }) {
    _openAnother = openAnother;
    final reported = FlutterError.onError;
    FlutterError.onError = (details) {
      _hear(
        details.exception,
        at: details is FailureOfAPlace ? details.place : null,
      );
      reported?.call(details);
    };
    final uncaught = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      _hear(error);
      return uncaught?.call(error, stack) ?? false;
    };
  }

  /// The app on an engine whose device is not gone, as far as one opens:
  /// the one being opened now awaited, or — the app's own gone — another
  /// opened in its place as a refusal heard of it opens one ([_hear]).
  /// Within [openAnotherApart] of the last opening none is, and the app
  /// stays on the gone one, as a refusal leaves it.
  ///
  /// For what cannot wait to hear a refusal: Q1's save once the screen's
  /// device went (a-lost-gpu-leaves-the-window-unpainted) — a reset takes
  /// the whole adapter, the canvas engine's device with the screen's, and
  /// a save reads the drawings back from that engine.
  static Future<void> standOnAnEngineNotGone() async {
    if (_opening == null && appGpuEngineIsGone) {
      _openAnotherIfMay();
    }
    await _opening;
  }

  /// Whether work of [engine] a refusal ended may be done again, whole:
  /// the app stands on another engine than [engine] — one opened in its
  /// place where [engine] is the app's and gone, as a refusal heard of it
  /// opens one ([standOnAnEngineNotGone]). Not where [engine] is the
  /// app's and stands, nor where none stands in its place: the refusal
  /// is the work's own to tell.
  ///
  /// 🚨WORK OF ONE ENGINE IS DONE AGAIN ON THE NEXT, NOT GONE ON WITH
  /// THERE (card the-screen-stands-again-but-the-apps-own-pictures-do-
  /// not, 관제 2026-12-01 09:51: 「샷이 그림 · 도구 · 표적을 한 엔진에서
  /// 잡고」 — 🗣️유저 2026-12-01: 「고쳣으면 메시지안뜨고 알아서 재개하는
  /// 방향성아닌가?」): what it made before the app let its engine go is
  /// that engine's, and a job of the next that names it is refused
  /// (`GpuEngine`: 「a job on one engine named what another engine
  /// made」). ↩️A frame's shot waited between the picture it took and the
  /// tools it asked for, and showed the one engine's picture on the
  /// other's target: a conte cell's picture in flight as the app opened
  /// another engine was refused, and stood stale till its next edit
  /// (🔬the Surface's probe, 12-01: one such refusal at every opening).
  static Future<bool> anotherStandsFor(GpuEngine engine) async {
    if (isTheAppsEngine(engine)) {
      await standOnAnEngineNotGone();
    }
    return !isTheAppsEngine(engine);
  }

  static void _hear(Object error, {RefusedPlace? at}) {
    if (error is! GpuRefused || _opening != null) {
      return;
    }
    if (!appGpuEngineIsGone) {
      // 🚨A GONE DEVICE'S REFUSAL HEARD WHILE THE APP STANDS ON ONE THAT IS
      // NOT IS THE ENGINE LET GO'S, AND TOLD OF NO MORE (board
      // a-late-refusal-of-a-let-go-engine-shows-the-restart-window,
      // 2026-11-17): a job on it that ends after the app opened the next —
      // an import's cut, a bake, a save's read — was told as a refusal of
      // the app's, its window asking for a restart after the app had said
      // it started again. The app opens no engine but its own, so a device
      // gone under one it stands on makes that one gone.
      if (!error.ofAGoneDevice) {
        if (appGpuEngineWaitsPastTheirLimit > 0 && _causes.add(_lateGpu)) {
          _write('the GPU did not finish what the engine sent it');
        }
        if (error.ofAFreedHandle && _causes.add(_freedAsked)) {
          _write('the app asked of what it had freed', [error.message]);
        }
        final tooLarge = error.ofMoreThanAPage;
        _tellOnce(
          tooLarge ? RefusalTold.tooLarge : error.runtimeType,
          'the GPU refused a job, its device standing',
          first: ['${error.runtimeType}: ${error.message}'],
          says: (
            of: tooLarge ? RefusalTold.tooLarge : RefusalTold.aJob,
            at: at,
          ),
        );
      }
    } else if (!_openAnotherIfMay()) {
      _tellTheDeviceGone();
    }
  }

  /// 🚨WHAT THE ENGINE HAD SENT THE GPU IS WRITTEN WHEREVER THE APP HEARS
  /// THAT THE GPU STOPPED — once a cause ([_causes]), as a cause is told
  /// once: it comes again at every frame once it starts.
  ///
  /// 🗣️H63 (관제 2026-11-18): the next real reset is to leave its own
  /// evidence ([GpuLossLog]). ↩️Till 2026-11-22 it was written only as the
  /// app let a gone engine go ([_letGoAndOpenAnother]) — board
  /// a-real-gpu-reset-went-unheard-on-the-main-pc: a wait past its limit
  /// with the device standing ([_lateGpu]), and a device gone that the app
  /// stays on ([_tellTheDeviceGone]), left none.
  static void _write(String title, [List<String> first = const []]) =>
      GpuLossLog.write(title, [...first, ...appGpuEngineLossLines]);

  /// The cause a wait past its limit is written by, its device standing
  /// — at the first refusal heard once the engine says one was
  /// ([appGpuEngineWaitsPastTheirLimit]), which is that wait's own or one
  /// beside it: a refusal's words do not say it of every path (a body
  /// handed over unwaited carries none). Told by its type, as every
  /// refusal of a device that stands is.
  static const Object _lateGpu = #lateGpu;

  /// The cause what the app asked of a handle it had freed is written by
  /// ([GpuRefused.ofAFreedHandle]) — its first, named, once a run: the
  /// window that tells the refusal names nothing, and where no console is
  /// (a tablet) the file is all that says which.
  ///
  /// 🗣️관제 2026-11-26 (board every-freed-handle-is-refused-by-name — 「1104 를
  /// 받는 쪽(갤탭)은 콘솔이 없어, 창이 떠도 어느 손잡이인지 알 길이 파일뿐」):
  /// since every handle the engine hands out refuses so once freed, a
  /// second free the app had hidden is told, where it was read on freed
  /// memory before.
  static const Object _freedAsked = #freedAsked;

  /// No engine stands in the place of the one whose device went — the app
  /// stays on it, or stands on none: told as a refusal is, and what the
  /// app's engine had sent the GPU written ([_write]) — once, the one
  /// cause.
  static void _tellTheDeviceGone() => _tellOnce(
    _deviceGone,
    "the canvas engine's device went, and none stands in its place",
  );

  /// Opens another engine in place of the app's gone one, after the turn —
  /// unless the last opened within [openAnotherApart]: answers whether it
  /// does.
  static bool _openAnotherIfMay() {
    if (!_mayOpenAnother) {
      return false;
    }
    final opened = Completer<void>();
    _opening = opened.future;
    scheduleMicrotask(() => opened.complete(_letGoAndOpenAnother()));
    return true;
  }

  /// Tells [cause] — what it [says] — the first time it is heard this run,
  /// and writes it ([_write]) under [title] — [first] ahead of what the
  /// engine had sent.
  ///
  /// 🚨A WINDOW TOLD IS A LOSS WRITTEN (board a-lost-gpu-device-keeps-the-
  /// unsaved-tiles, 캔버스 베이스 2026-12-08, of F-658): the user saw the
  /// refusal's window while zooming the conte panel, and the main PC held
  /// no block of it and no reset of its driver (관제). ↩️A refusal of a
  /// device that stands was written only where a wait had passed its limit
  /// ([_lateGpu]) or a freed handle was asked ([_freedAsked]); any other
  /// told its window and left nothing to say which job it was.
  static void _tellOnce(
    Object cause,
    String title, {
    List<String> first = const [],
    _Told says = _aJobOfNoPlace,
  }) {
    if (_causes.add(cause)) {
      _write(title, first);
      scheduleMicrotask(() {
        _toldLast = says;
        _told.tell();
      });
    }
  }

  static bool get _mayOpenAnother {
    final last = _openedAnotherAt;
    return last == null || _now().difference(last) >= openAnotherApart;
  }

  /// ⚠️After the turn the refusal was heard in — a paint's, where no box
  /// may be marked and no window asked for ([openTheAppsEngineAgain] does
  /// both).
  static Future<void> _letGoAndOpenAnother() async {
    // Asked of the engine that is gone, before it is the app's no more.
    final by = appGpuEngineWentBy;
    // H63: and what it had not finished, which goes with it. A frame's job
    // waits on this engine far oftener than the runner's watch asks of the
    // screen's device (each 100 ms), so this loss may be heard first — and
    // once it is let go, what the screen's loss writes is of the next.
    _write("the canvas engine's device went");
    try {
      await _openAnother();
    } finally {
      _opening = null;
    }
    // Asked of the app's engine, not of what opened it: none is open
    // where one would not open, and one may be gone as it was made ready.
    if (appGpuEngineOpen.value != null) {
      _openedAnotherAt = _now();
    }
    if (appGpuEngineOpen.value == null || appGpuEngineIsGone) {
      _tellTheDeviceGone();
      return;
    }
    // What the asks before the one that opened it were refused by, which
    // no window says ([appGpuEngineLossLines] has each).
    if (appGpuEngineOpeningsRefused > 0) {
      _write('the next engine was refused before it stood');
    }
    // The device that went is the app's no more: one that goes after it
    // is another, and a cause of its own.
    _causes.remove(_deviceGone);
    _wentBy = by;
    _openedAnother.tell();
  }

  /// Test seam: no cause told and no engine opened, as a launch finds it.
  @visibleForTesting
  static void debugForget() {
    _causes.clear();
    _opening = null;
    _openedAnotherAt = null;
    _wentBy = GpuDeviceWent.unsaid;
    _toldLast = _aJobOfNoPlace;
    _openAnother = openTheAppsEngineAgain;
  }
}

/// What the window of a refusal says of it.
typedef _Told = ({RefusalTold of, RefusedPlace? at});

/// What was being made as the graphics device refused it: a frame [of] a
/// cut, as its name is written — or, where it is no [frame], the file called
/// so.
typedef RefusedPlace = ({String of, int? frame});

/// A failure reported with what was being made as it came: a refusal's place
/// in the window that tells it ([EngineRefusals.toldAt]).
class FailureOfAPlace extends FlutterErrorDetails {
  const FailureOfAPlace({
    required super.exception,
    required this.place,
    super.stack,
    super.library,
    super.context,
  });

  final RefusedPlace place;
}

/// What a refusal told to the person is of ([EngineRefusals.toldOf]).
enum RefusalTold {
  /// A job the device did not do, or a device that is gone: what the hand
  /// did last may be lost, and a restart is the way on.
  aJob,

  /// A job past what the device takes at once
  /// ([GpuRefused.ofMoreThanAPage]): nothing is lost, and what asks for it
  /// is the way on.
  tooLarge,
}
