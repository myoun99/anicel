import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuInk, GpuRefused;

import 'app_gpu_engine.dart';
import 'engine_cel_pixels.dart';
import 'engine_floods.dart';
import 'engine_frame_tools.dart';
import 'engine_selection_masks.dart';
import 'engine_strokes.dart';
import 'engine_tile_ledger.dart';

/// Every set of kernels the app compiles ahead of its first use, off this
/// isolate, the app held behind its wait window till all are through
/// ([appEngineGetsReady]; 🗣️유저 2026-11-25 Q17): what a hand needs all at
/// once, the engine compiling on as many threads as the device has cores
/// (`CompilerTurn`, rust/src/device.rs), then the rest one after another,
/// so that a set asked for by what needs it now — a frame with an effect
/// chain — finds the most of the engine's threads free; a grid's, which no
/// row waits for, comes behind what a hand needs ([appGpuGridKernels]).
///
/// ↩️All one after another till 2026-11-13, the engine compiling one at a
/// time. 🗣️유저 2026-11-13
/// (the-wait-window-stands-seven-seconds-on-the-surface-Q1, 「고친 사본을
/// 묶는다 — 디스크 캐시 + 나란히 컴파일」): the app's wait window stands as
/// long as what a hand needs takes to compile, and nothing a hand needs
/// waits for another of them.
///
/// 🗣️관제 2026-11-10 18:14 (gpu-canonical-store ⑦): 「선 = UI 스레드가 직접
/// 하는 커널 컴파일 0개(시작 · S5 열기)」 — 🔬eleven kernels were, 15.2–15.5 s
/// of a stopped UI as S5 opened, Surface Pro 11.
///
/// In the order a launch meets them: the scan that finds a cel's ink — a
/// selection may be made before the canvas comes —, the frame's own —
/// nothing is shown on the canvas till they are there —, then what a hand
/// on the canvas would else compile at its first press — a pen's stroke, a
/// colour verb and a selection's lift, a paste and a float carried by a
/// map or a mesh, the bucket's fill, a blur brush's stroke —, then the
/// grids' (their rows draw themselves meanwhile), the effect chains' — and
/// the engine's pace, which their lens blur and plug-ins cut their work by
/// (`GpuComposite.compileChains`) — (a frame that names one waits,
/// [FrameKernelsToCome]), the kernels a blur
/// stroke goes by strips with (it goes a pass a dispatch meanwhile), the
/// export's (a file written meanwhile compiles what it asks, where it
/// asks) and the fold's (the ledger folds no tile till they are there,
/// [appGpuFoldKernels]).
///
/// 🗣️관제 2026-11-11 04:09 (④): 「첫 획 · 첫 들어올리기에서도 UI 스레드가
/// 직접 하는 커널 컴파일 0, `ink_box` 포함」. 🔬Surface Pro 11, 11-11: the
/// scan was in no list, and compiled where a selection was first made
/// (0.16–0.62 s of a stopped UI at any time of a launch); ↩️the blur
/// brush's ten went with the stroke's three, ahead of all a lift needs —
/// 🔬7.1–7.4 s of them on the Surface, where all a hand needs is 0.96–1.22 s.
///
/// Till what a hand needs is compiled, the passes a composite compiles
/// apart for the plans on screen wait ([GpuEngine.whileCompilesApartWait]):
/// 🗣️관제 2026-11-11 06:00 「선은 첫 획 · 첫 들어올리기의 멈춤 자체다 … 손이
/// 쓰는 커널 → composite 전용 패스」. 🔬Each of them a second of the one
/// compiler, asked for as the canvas first shows, they stood between every
/// two of a hand's kernels: a stroke was ready 2.2–2.6 s after the canvas
/// came and a lift 3.5 s (Surface Pro 11, 11-11 05:59). A frame on screen
/// runs on the pass that takes any plan meanwhile, as it does till its own
/// is compiled. ⛔The effect chains' are not held: a frame that waits for
/// one is not on screen yet.
///
/// 🗣️관제 2026-11-11 06:42: 「블러 브러시도 손이 쓰는 도구라 같은 선이
/// 걸린다」 · 「`ink_box` 컴파일은 12 ms 다. 풀 패스 둘 앞에 두면 첫 캔버스가
/// 얼마 늦는지 재서, 무시할 크기면 앞으로 옮겨라」. 🔬Surface Pro 11, 06:41:
/// a selection made as the frame's own compiled waited 0.2–1.5 s for the
/// scan behind them; a blur stroke before the list was through stopped the
/// app 7.0–10.1 s (`EngineStrokes.warmBlurStrips`).
Future<void> compileAppKernelsAhead() => _lettingTheAppGo(_compileAhead);

/// What [compileAppKernelsAhead] compiles, on the engine it opens.
Future<void> _compileAhead() async {
  final engine = await openAppGpuEngine();
  final tools = await engine.whileCompilesApartWait(() async {
    final opened = appEngineFrameTools;
    await Future.wait<void>([
      // The ledger's scan is its own; the engine keeps the kernel it is
      // made of (`Kernels`, rust/src/device.rs), so one compiled here is
      // every ledger's.
      GpuInk.opening(engine).then((scan) => scan.free()),
      opened,
      EngineStrokes.warm(),
      EngineCelPixels.warm(),
      appGpuStampLandingKernels.warm(),
      EngineFloods.warm(),
      EngineSelectionMasks.warm(),
      EngineStrokes.warmBlurs(),
    ]);
    return opened;
  });
  await appGpuGridKernels.warm();
  await tools.composite.compileChains();
  await EngineStrokes.warmBlurStrips();
  await appGpuExportKernels.warm();
  await appGpuFoldKernels.warm();
  // A rest that came before these folded nothing, and none comes again
  // while a project is only looked at
  // (`EngineTileLedger.theFoldKernelsCame`).
  EngineTileLedger.opened?.theFoldKernelsCame();
}

/// [readied], the app let go as it ends ([appEngineGetsReady]).
Future<void> _lettingTheAppGo(Future<void> Function() readied) async {
  try {
    await readied();
  } finally {
    // The list is compiled — or will not be, which whoever asked for it
    // hears: the app is let go either way. Held on, it could not be saved
    // from.
    _getsReady.value = false;
  }
}

/// Whether the app still gets ready what it needs of its engine: from a
/// launch's word that it does ([holdTheAppForItsEngine]) till all
/// [compileAppKernelsAhead] compiles is compiled, or will not be.
///
/// 🗣️gpu-canonical-store-Q15 (유저 2026-11-11): 「준비가 끝난 뒤에 그림을
/// 띄운다 — 그때까지 고리」 · 「애초에 타임라인같은거도 포함해서 고리띄우고
/// 모든 조작 막음. 서피스에서 느린건 해당문제 차차 속도 빠르게해서 개선」 —
/// ONE fact for all that hold the app meanwhile: a frame keeps its picture
/// from the screen (`FramePictureView`), the app stands behind its one wait
/// window, which takes the editor's input
/// (`HomePage._waitForTheEngineBehindTheWindow` — what the 「고리」 of
/// these words came to, 🗣️유저 2026-11-11 채팅: 「그거 공용창 띄워서 입력
/// 막게하는게 베스트」), and the windows a launch opens of itself wait, a
/// handed file's door among them ([onceTheAppIsLetGo],
/// 🗣️gpu-canonical-store-Q17 · Q18).
///
/// 🗣️유저 2026-11-25 (card the-galaxy-tab-canvas-went-slow-on-build-1095
/// Q17, 「전부 끝낸 뒤 연다」): ready is ALL [compileAppKernelsAhead]
/// compiles — what a hand needs, then the grids', the effect chains', the
/// blur brush's strips, the export's and the fold's —, so no compile of
/// that list shares the cores with the app once it is let go. A plan's own
/// composite passes are no part of it: what they are is known once the
/// picture is. ⚠️The wait window stands longer at a first launch, and at
/// the first after an update that changes the kernels — the Galaxy Tab's
/// how long is not measured yet; 🔬on the Surface Pro 11 the strips alone
/// were 7 s and more (11-11) —; a launch after it reads them from the disk
/// (`appShaderFolder`).
///
/// ↩️Till then (🗣️관제 2026-11-11 08:25: 「「준비가 끝난」 = 손이 쓰는 커널
/// 전부, 블러 묶음 넷까지(그래야 고리가 걷힌 뒤 어느 도구도 안 멈춘다) … 띠
/// 여섯은 가벼운 길이 같은 그림을 그리니 기다리지 않는다」) the app was let go
/// once what a hand needs was compiled, the rest compiling behind it.
/// 🔬Surface Pro 11, 11-11 07:17: ready 1.20–1.79 s after the canvas could
/// first show (7.1–7.6 s into a launch).
///
/// False where no launch said so: a test's app compiles nothing ahead and
/// is held for nothing.
ValueListenable<bool> get appEngineGetsReady => _getsReady;
final ValueNotifier<bool> _getsReady = ValueNotifier(false);

/// A launch's word, before its first frame, that it compiles its kernels
/// ahead ([compileAppKernelsAhead]): the app is held from that frame on
/// ([appEngineGetsReady]), till that list lets it go.
void holdTheAppForItsEngine() => _getsReady.value = true;

/// Once the app is let go ([appEngineGetsReady]) — at once where it is
/// held for nothing.
///
/// 🗣️유저 2026-11-11, gpu-canonical-store-Q17 「시작할 때 뜨는 창도 준비가
/// 끝난 뒤에 띄운다」 · Q18 「열기도 준비가 끝난 뒤에 시작한다」 — a window
/// no hand on the editor asked for, a launch's own or a handed file's door,
/// waits for this (`HomePage._windowsMayOpen`).
Future<void> onceTheAppIsLetGo() {
  if (!_getsReady.value) {
    return Future.value();
  }
  final letGo = Completer<void>();
  void heard() {
    if (!_getsReady.value) {
      _getsReady.removeListener(heard);
      letGo.complete();
    }
  }

  _getsReady.addListener(heard);
  return letGo.future;
}

/// 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「장치를 잃으면 앱은 꺼지지
/// 않고 새 장치를 열어 사본으로 되살린다」 — the app's engine, its device
/// gone, let go and another opened BY THE LAUNCH'S OWN PATH (관제 2026-11-11
/// 22:3x: 「간 엔진을 내려놓고 시작 때와 같은 길(`holdTheAppForItsEngine` →
/// `compileAppKernelsAhead`)로 새 엔진을 열어 커널을 컴파일한다. 준비 창 ·
/// 입력 막음 · 걷힘이 시작 때의 그 코드 그대로다 — 새 창 · 새 상태를 만들지
/// 않는다」): the app is held as a launch holds it, behind its one wait
/// window ([appEngineGetsReady]) — from before the engine is let go, so
/// nothing is asked of a screen in between —, what stood on the gone
/// engine is let go ([letTheGoneAppGpuEngineGo]), and the list a launch
/// compiles ahead is asked for on the next, which lets the app go as it
/// lets a launch.
///
/// Ends as the app is let go: on the next engine — or on none, where one
/// would not open, which the app's engine says ([appGpuEngineOpen]) and
/// the list's error, ending at the door every error ends at
/// (`EngineRefusals`), as a launch's does.
///
///
/// 🚨AN ENGINE THAT WOULD NOT OPEN IS ASKED FOR AGAIN, THE APP HELD ALL
/// THE WHILE — each [openAskedAgainApart], till [openAskedAgainFor]
/// after the first ask —, and none stands only once the last is
/// refused. 🗣️유저 2026-12-01 (card the-screen-stands-again-but-the-
/// apps-own-pictures-do-not): 「고쳣으면 메시지안뜨고 알아서 재개하는
/// 방향성아닌가?」. 🔬The Surface, a driver reset, 12-01 16:22: the one
/// ask, ten seconds after the reset, was refused in 1.28 s, and the app
/// stood on no engine for the rest of the run — its canvas and its
/// brush's preview never came back. ↩️Asked once, as a launch asks: no
/// one had decided that (관제 2026-11-11 22:3x gave it the launch's
/// path, and a launch asks once).
///
/// ⚠️BETWEEN FRAMES, as the letting go is.
Future<void> openTheAppsEngineAgain() {
  holdTheAppForItsEngine();
  letTheGoneAppGpuEngineGo();
  unawaited(_lettingTheAppGo(_compileAheadOnAnEngineAskedAgain));
  return onceTheAppIsLetGo();
}

/// How far apart the app asks again for an engine that would not open in
/// place of one whose device went, and for how long after the first ask
/// ([openTheAppsEngineAgain]) — the wait window stands that long, and one
/// ask more, before the app says no engine stands.
///
/// 🗣️관제 2026-12-01 16:51: 「10초 · 1초 간격: 네 수로 먼저 짓는다 — 관제가
/// 정한 것이고 … 상한만 유저에게 카드로 올렸다(이 카드 Q6 — 10초 추천 ·
/// 30초 · 지금대로 한 번). 답이 다르게 오면 수 하나를 바꾼다」. 🔬Ten
/// seconds by the one run there is: Windows had the screen standing again
/// 6.5 s after that reset (16:22:02 → 16:22:08.6).
const Duration openAskedAgainApart = Duration(seconds: 1);
const Duration openAskedAgainFor = Duration(seconds: 10);

/// [_compileAhead], the engine asked for again where it would not open
/// ([openTheAppsEngineAgain]) — as another of the app's, the refusal one
/// keeps forgotten ([forgetTheAppsEngineWouldNotOpen]). The last
/// refusal is thrown on, as the one ask's was.
///
/// ⛔A refusal with an engine open is not an opening's: a kernel's, or
/// that device gone as it was made ready — a device that goes again,
/// which is told (`EngineRefusals.openAnotherApart`).
Future<void> _compileAheadOnAnEngineAskedAgain() async {
  var mayAskAgain = true;
  final till = Timer(openAskedAgainFor, () => mayAskAgain = false);
  try {
    while (true) {
      try {
        return await _compileAhead();
      } on GpuRefused {
        if (appGpuEngineOpen.value != null) {
          rethrow;
        }
        await Future<void>.delayed(openAskedAgainApart);
        if (!mayAskAgain) {
          rethrow;
        }
      }
      forgetTheAppsEngineWouldNotOpen();
    }
  } finally {
    till.cancel();
  }
}

/// Test seam: the app let go, as [compileAppKernelsAhead] lets it.
@visibleForTesting
void debugLetTheAppGo() => _getsReady.value = false;
