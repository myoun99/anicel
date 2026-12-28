import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart'
    show LicenseRegistry, TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show SystemChrome, SystemUiMode, rootBundle;
import 'package:gpu_engine/gpu_engine.dart' show GpuEngine;

import 'src/models/app_language.dart';
import 'src/models/app_workspace_colors.dart';
import 'src/native/app_kernels_ahead.dart';
import 'src/native/device_battery.dart';
import 'src/core/caught_errors.dart';
import 'src/native/engine_refusals.dart';
import 'src/native/engine_tile_ledger.dart';
import 'src/native/launch_splash.dart';
import 'src/native/lost_screen.dart';
import 'src/native/qa_pen_points.dart';
import 'src/services/persistence/app_support_path.dart';
import 'src/services/brush_live_stroke_rasterizer.dart';
import 'src/services/crate_licences.dart';
import 'src/services/licence_entry.dart';
import 'src/services/input/pen_sidecars.dart';
import 'src/services/pdf/pdf_render_service.dart';
import 'src/services/persistence/app_documents.dart' show AppStorage;
import 'src/services/persistence/app_ui_scale_store.dart';
import 'src/services/persistence/app_window_store.dart';
import 'src/services/persistence/app_language_settings_store.dart';
import 'src/services/persistence/app_workspace_colors_store.dart';
import 'src/native/window_full_screen.dart';
import 'src/native/window_place.dart';
import 'src/native/windows_file_window.dart';
import 'src/ui/debug/engine_stages.dart';
import 'src/ui/debug/frame_stats.dart';
import 'src/ui/debug/playhead_trace.dart';
import 'src/ui/debug/debug_window.dart';
import 'src/ui/debug/repaint_cause.dart';
import 'src/ui/effective_device_pixel_ratio.dart';
import 'src/ui/home_page.dart';
import 'src/ui/layout/device_grid_audit.dart';
import 'src/ui/raster_watch.dart';
import 'src/ui/stand_watch.dart';
import 'src/ui/screen_canary.dart';
import 'src/ui/shortcuts/keyboard_ime_switch.dart';
import 'src/services/diagnostics/memory_black_box.dart';
import 'src/ui/theme/app_scroll_behavior.dart';
import 'src/ui/text/app_strings.dart';
import 'src/ui/text/framework_words.dart';
import 'src/ui/theme/app_theme.dart';
import 'src/ui/theme/app_colors_rederive.dart';
import 'src/ui/ui_scale.dart';
import 'src/ui/ui_scale_binding.dart';

Future<void> main(List<String> handedAtLaunch) async {
  // FIRST, before anything reaches for a platform channel. The pen
  // sidecars do: PencilInteractionService installs a handler on
  // `qa_pen/ios`, and a MethodChannel needs the binding's messenger to
  // exist. That call is iOS-ONLY — every other platform returns before
  // touching the channel — so binding late cost nothing on Windows,
  // Android, macOS or Linux, and stopped the app dead at a white screen
  // on iPad and iPhone. CI could not see it either: it builds for iOS,
  // it does not launch there.
  //
  // [AnicelBinding] rather than [WidgetsFlutterBinding]: it is the same
  // binding plus the UI scale in the root device matrix.
  AnicelBinding.ensureInitialized();
  // 🚨WHERE THE APP'S OWN FOLDER IS, before anything below asks it: on
  // Android the platform says it (`filesDir`) — the environment names none,
  // and the fallback was `code_cache`, which every update of the app empties
  // (board android-settings-live-in-the-code-cache, 2026-11-16). ↩️It was
  // left unawaited further down, when it only answered the documents home.
  await AppStorage.ensureInitialized();
  // 🚨★★★**BEFORE ANY STORE READS ANYTHING.** The settings moved into a
  // room of their own (`<container>/Settings/`), and a store that resolved
  // its path first would find nothing, write a default, and hand the user
  // a factory-fresh app whose real settings were sitting one folder up.
  // ⛔The migration never deletes and never overwrites — every step is a
  // rename into a name that does not exist yet — so the worst a failure
  // here can do is leave an entry at the old address for the next launch
  // to try again. See [migrateSettingsIntoTheirRoom].
  migrateSettingsIntoTheirRoom();
  // Each version has a room of its own (-Q7, 12-10): a raised one starts on
  // a copy of the room before it — and so, after the copy, is no first
  // launch. See [copyThePreviousVersionsSettings].
  copyThePreviousVersionsSettings();
  // Asked before this launch writes a setting of its own (I-144-Q4).
  final firstLaunch = settingsRoomIsEmpty();
  // The language, AWAITED here and not left to the session's restore: the
  // launch splash says what the launch is doing in the app's own language
  // (I-106, 2026-10-21), and it says it before the session exists. One
  // small file read; the session's restore then lands on the same value.
  //
  // 🚨THE DEVICE'S WHERE NONE IS SAVED, HERE TOO (F-157, 유저 2026-09-17:
  // 「앱 기본 언어 설정값, 디바이스? 의 언어 설정 기준으로」). ↩️Till
  // 2026-11-11 only a saved choice was spoken here, and the device's came
  // with the session's restore: on a device that reads Japanese the splash
  // stood in English, and so did the window the app waits for its engine
  // behind, which reads its words at the first frame
  // (gpu-canonical-store-Q15) — 9 s of it on a Surface Pro 11 (검증/서피스
  // 2026-11-11 20:12).
  AppText.settings.value =
      await AppLanguageSettingsStore().load() ??
      AppLanguageSettings.ofDevice(AppText.deviceLanguageTags());
  await LaunchSplash.preparing(AppText.strings);
  // The ground a new project is made on, AWAITED like the language: the
  // first untitled project is made as the home page starts and COPIES the
  // ground the settings hold then. 🔬Left to the session's restore, it
  // landed after that project — saved ff2e7d32, the launch's project wore
  // the built-in ff141517 and every later one the saved (board
  // the-first-untitled-project-misses-the-saved-ground-colour, 2026-11-16,
  // the profile app on Windows). One small file read; the restore then
  // lands on the same value.
  AppWorkspaceColors.settings.value =
      await AppWorkspaceColorsStore().load() ?? const AppWorkspaceColors();
  // Full screen on the platforms that have an OS strip to give up (유저
  // 확정, 프로크리·카리페그처럼): the clock and the battery cost a band of
  // canvas across the top, and a drawing app is the case the immersive
  // modes exist for. Sticky, so an edge swipe still brings the bars back
  // for a moment instead of stranding the user.
  //
  // Android hides the status AND navigation bars; iOS hides the status bar
  // (its home indicator is not ours to remove — that needs
  // `prefersHomeIndicatorAutoHidden` natively, and even then it only
  // fades). Desktop has no system overlays, so this is a no-op there.
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky));
  // The pen sidecars (PEN-2/PEN-4): Wintab follows the input settings;
  // the macOS/Linux channel streams start on their platform. Absent
  // drivers/handlers stay permanently idle.
  PenSidecars.bind();
  // I-19 ④: on Windows the IME listens only while a text field holds the
  // keyboard, so a Japanese or Korean input mode cannot swallow a shortcut.
  // Once, for the app's lifetime — see the class.
  KeyboardImeSwitch.install();
  // 🚨AWAITED, BEFORE THE FIRST FRAME (I-103-Q1): the top strip keeps
  // a place for the battery on a device that has one and never on one that
  // has not — a place that came a frame later would be UI popping into
  // existence. One question to the OS.
  await DeviceBattery.watch();
  // The bundled fonts are OFL: their license must SHIP with the binary that
  // redistributes them, not just sit in the repo — the About dialog's license
  // page surfaces these entries (THIRD_PARTY.md).
  //
  // ⚠️The first two families are the APP's (BIZ UDPGothic · 나눔고딕, 유저
  // 확정 2026-08-28) — the UI's, and since 2026-09-25 the conte PDF's too,
  // which embeds the same files. The other two are the Chinese UIs' (유저
  // 2026-11-05, gpu-int-spec-word-bake-Q2 · 2026-12-20, I-230-Q1).
  LicenseRegistry.addLicense(() async* {
    yield licenceEntry(const [
      'BIZ UDPGothic',
    ], await rootBundle.loadString('assets/fonts/OFL-BIZUDPGothic.txt'));
    yield licenceEntry(const [
      'Nanum Gothic',
    ], await rootBundle.loadString('assets/fonts/OFL-NanumGothic.txt'));
    yield licenceEntry(const [
      'Noto Sans SC',
    ], await rootBundle.loadString('assets/fonts/OFL-NotoSansSC.txt'));
    yield licenceEntry(const [
      'Noto Sans TC',
    ], await rootBundle.loadString('assets/fonts/OFL-NotoSansTC.txt'));
    // PDFium binaries bundle at build time (pdfrx native assets); their
    // license requires the notice to ship with binary redistributions —
    // pub's automatic NOTICES only covers the Dart packages, not the
    // downloaded engine itself.
    yield licenceEntry(const [
      'PDFium',
    ], await rootBundle.loadString('assets/licenses/LICENSE-PDFium.txt'));
    // RNNoise, ported line for line into the GPU engine's denoiser
    // (native/audio_denoise): BSD-3-Clause asks binary distributions to
    // reproduce its notice. It is not a registry crate, so
    // rust_crates.json below never lists it — and the C it was before
    // shipped without this entry (connection-round-checklist H, 관제
    // 2026-11-08 06:15 ⓔ).
    yield licenceEntry(const [
      'RNNoise',
    ], await rootBundle.loadString('assets/licenses/LICENSE-RNNoise.txt'));
    // zstd's BSD-3 asks a binary to reproduce its notice, and the engine's
    // compressor is a port of it (packages/gpu_engine/rust/native/compress,
    // whose LICENSE this is — 관제 2026-11-08, connection-round-checklist).
    yield licenceEntry(const [
      'Zstandard',
    ], await rootBundle.loadString('assets/licenses/LICENSE-zstd.txt'));
    // IPADIC, the dictionary the engine drafts a dialogue's reading from
    // (I-217, packages/gpu_engine/rust/native/reading): NAIST's licence asks
    // that its notice go with every copy, the ICOT terms within it — not a
    // registry crate, so rust_crates.json never lists it.
    yield licenceEntry(const [
      'IPADIC',
    ], await rootBundle.loadString('assets/licenses/LICENSE-IPADIC.txt'));
    // FreeBSD msun's sine, cosine and exponential, ported into the app's
    // Dart (lib/src/core/alike_maths.dart) so every device works them out
    // alike: Sun's notice asks to be preserved — the engine's `libm` crate
    // carries it in its own text below, the Dart port in this one.
    yield licenceEntry(const [
      'fdlibm',
    ], await rootBundle.loadString('assets/licenses/LICENSE-fdlibm.txt'));
    // libwebp's encoder, compiled into the GPU engine from its own C for
    // the lossy WebP the export writes (packages/gpu_engine/rust/native/
    // image_encode/libwebp, I-214-Q2 = 1): its BSD-3 asks a binary to
    // reproduce the notice, and Google's patent grant comes with it.
    yield licenceEntry(const ['libwebp'], [
      await rootBundle.loadString('assets/licenses/LICENSE-libwebp.txt'),
      await rootBundle.loadString('assets/licenses/PATENTS-libwebp.txt'),
    ].join('\n\n'));
    // The dxcompiler.dll the GPU engine compiles its DX12 shaders with ships
    // beside it on Windows: one entry for the three licence texts its zip
    // carries, since the zip does not say which file each covers
    // (packages/gpu_engine/rust/build.rs, LICENCES).
    yield licenceEntry(const [
      'DirectX Shader Compiler',
    ], [
      await rootBundle.loadString('assets/licenses/LICENSE-DXC-LLVM.txt'),
      await rootBundle.loadString('assets/licenses/LICENSE-DXC-MIT.txt'),
      await rootBundle.loadString('assets/licenses/LICENSE-DXC-MS.txt'),
    ].join('\n\n'));
    // FFmpeg's libavcodec and libavutil, the ProRes decoder the engine loads
    // on Windows and Android (packages/gpu_engine/rust/native/video/
    // build.rs): the LGPL asks for its text and the way to the source, which
    // the notice names — the release the build fetches them from — and the
    // IJG's credit, for the libjpeg IDCT the decoder is built with (card
    // a-prores-mov-does-not-open-on-windows).
    yield licenceEntry(const [
      'FFmpeg',
    ], [
      await rootBundle.loadString('assets/licenses/NOTICE-FFmpeg.txt'),
      await rootBundle.loadString(
        'assets/licenses/LICENSE-FFmpeg-LGPL-2.1.txt',
      ),
    ].join('\n\n'));
    // The registry crates the GPU engine's library carries, on every target
    // it is built for: one entry a licence text, naming each crate under it
    // (tool/crate_notices.dart writes the file from the engine's lock, and
    // test/every_crate_the_engine_ships_is_noticed_test.dart holds it there).
    // ⚠️Shown before the app links the engine (the connection round): a
    // notice shown early costs nothing, one left for later can be forgotten
    // (관제 2026-11-07, connection-round-checklist A 📜).
    yield* Stream.fromIterable(crateLicenceEntries(
      await rootBundle.loadString('assets/licenses/rust_crates.json'),
    ));
  });
  // Probe PDFium once at startup (loads the bundled library, ~ms): the
  // import window and Preferences > System then have a settled answer
  // instead of probing mid-flow. Absence is a reported state, not an
  // error.
  unawaited(PdfRenderService.ensureAvailable());
  // Settings ▸ Frame Stats. HERE and not inside the `ListenableBuilder`
  // below: that builder re-runs on every accent change, and registering
  // a timings callback there would stack a duplicate each time. The
  // recorder is inert until the switch is on — it costs one bool per
  // frame batch.
  FrameStats.install();
  PlayheadTrace.install();
  EngineStages.install();
  RepaintCause.install();
  // Inert until `DeviceGridAudit.strict` is set — the per-frame cost while
  // it is off is one bool. HERE for the same reason as the two above: a
  // persistent frame callback cannot be removed, so registering it
  // anywhere that re-runs would stack duplicates.
  DeviceGridAudit.install();
  // 🗣️gpu-canonical-store-Q14 (유저 2026-11-11): 「공통 알림 창으로 한 번
  // 알린다」 — the two doors an error ends at, watched for a job the
  // graphics device refused from before anything is asked of it. HERE for
  // the reason of the three above: wrapped anywhere that re-runs, a door
  // would tell once a wrap.
  EngineRefusals.install();
  // 🗣️F-655-Q1: the errors the app goes on past, kept for the debug
  // window from the first frame — here, for the same reason.
  CaughtErrors.install();
  // Windows' file window on a thread of its own, from the first one asked
  // for (the-app-stands-while-windows-builds-its-file-window). After the
  // plugins were registered, which put their own there.
  WindowsFileWindow.install();
  // The screen's own device going, heard from the runner from before the
  // first frame (a-lost-gpu-leaves-the-window-unpainted): what the shell
  // does then reads it whenever the shell is up to.
  LostScreen.listen();
  // And every picture the screen held recorded again once it stands in a
  // context made anew (the-screen-stands-again-but-the-apps-own-pictures-
  // do-not, 2026-11-26): each holder lets go of its own images where it
  // hears it, and a picture recorded before still draws them — so every
  // render object paints again, as a palette switch has it paint.
  LostScreen.stoodAgain.addListener(rederiveEverything);
  // And the thread that draws the screen standing in the driver, which no
  // device says (a-real-gpu-reset-went-unheard-on-the-main-pc): every
  // frame handed over is watched from the first. HERE for the reason of
  // the installs above — its frame callback cannot be removed.
  RasterWatch.install();
  // And the app's thread and the engine's under a hand, in a build made on
  // this machine (the-app-halts-for-two-seconds-just-after-the-pen-is-down).
  StandWatch.install();
  // And the screen's own context, asked for a pixel while the screen rests
  // (Q1 of that card): what stops with no frame handed over is heard by
  // neither of the two above.
  ScreenCanary.install();
  // AWAITED, unlike every other settings restore. The rest land late and
  // the app repaints; this one decides how large the window's contents are
  // laid out, so restoring it after the first frame would show 100% and
  // then jump. One small file read, before a frame that costs far more.
  //
  // A failure here is a default, not a crash: `load` swallows a missing or
  // corrupt file and returns null.
  final storedStop = await AppUiScaleStore().load();
  if (storedStop != null) {
    AppUiScale.stop.value = storedStop;
  } else {
    // ⛔FIRST RUN ONLY (유저 2026-08-31, I-11: 「초기값은 첫 실행 때만
    // 정해짐」). `load` returns null exactly when no settings file exists,
    // so a stored scale — even one equal to the default — is never
    // reconsidered. The branch structure IS the guarantee: there is no path
    // from here that can overwrite a value the user chose.
    AppUiScale.stop.value = AppUiScale.firstRunStopHere();
  }
  // AWAITED like the scale, and for its reason (I-103-Q2: 「다음 실행 때도
  // 기억한다」): a window the last run left full screen opens full screen,
  // rather than opening and then jumping — and where it stood (I-116),
  // put back first so full screen comes back to it. One small file,
  // and on a desktop two calls to its runner.
  final window = AppWindowStore();
  await WindowPlace.restore(window);
  await WindowFullScreen.restore(window);
  // Read BEFORE this launch starts writing its own: an entry with no END
  // means the app died in the middle of that work, and a memory kill
  // leaves nothing else behind — no exception, no crash report, nothing
  // in App Store Connect. Read once, then the page is turned, so a kill
  // is reported at the next launch and not at every launch after it.
  MemoryBlackBox.lastUnfinished = MemoryBlackBox.unfinishedEntry();
  MemoryBlackBox.reset();
  LaunchSplash.drawing(AppText.strings);
  // 🗣️gpu-canonical-store-Q15 (유저 2026-11-11): 「준비가 끝난 뒤에 그림을
  // 띄운다 — 그때까지 고리」 · 「타임라인같은거도 포함해서 고리띄우고 모든 조작
  // 막음」 — said before the first frame, so that frame is held already;
  // the list asked for below lets the app go ([appEngineGetsReady]).
  holdTheAppForItsEngine();
  // 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「RAM 에 사본을 두고 앱을
  // 유지한다」 — what the engine alone holds is copied here whenever the
  // hand rests, from this launch's first landing on.
  EngineTileLedger.copiesAtRest = true;
  // 🗣️F-610-Q5 (유저 2026-11-19, 채팅): 「압축은 일단 중복줄이면서 하는데
  // 결국은 3번대로 하자. 결과가 제일 좋으니까. 할수있는거 다하면서」 — the
  // engine's tiles are folded a rest after they come, and after the
  // hand's last landing; the pages no tile lies on then go back.
  EngineTileLedger.foldsAtRest = true;
  // 🗣️유저 2026-11-20 (a-transform-drag-over-folder-rows-draws-a-frame-in-
  // a-third-of-a-second-Q1 = b): 「손을 떼면 바로 놓는다」 — the buffers the
  // engine's composes run in are let go a rest after the last compose, the
  // rest the hand's landings are taken to rest by.
  GpuEngine.restsAfter = EngineTileLedger.rest;
  // 🗣️관제 2026-12-16 11:26 (card the-first-stroke-after-launch-holds-one-
  // screen-61-ms-on-the-surface): 「설계 그대로 가세요」 — the paper of the
  // brush in hand goes on the engine once the hand rests from picking it,
  // not at its first dab — and its tips, since they are kept past 256 a side.
  BrushLiveStrokeRasterizer.readsAtRest = true;
  runApp(
    AnicelApp(handedAtLaunch: handedAtLaunch, firstLaunch: firstLaunch),
  );
  // ↩️F-178 (유저 2026-09-24) asked for the microphone here, once at launch:
  // 「ios에서 녹음누르면 권한묻는데 그게아니라 앱 실행시로 못하나?」. 🗣️I-133
  // (유저 2026-10-26) took it back: 「앞으로는 앱 키고 이 허용을 체크해야
  // 권한묻도록」 — ⛔nothing asks at launch; the OS first hears of the
  // microphone when Preferences ▸ Audio ▸ Allow microphone is turned on.
  // The GPU engine the frame grids' tiles are drawn and shown on, opened
  // off this isolate once the first frame is on the screen (관제 2026-11-08
  // 20:54: 「장치는 첫 프레임 뒤에」): till it is open every row draws its
  // cells itself.
  // ↩️Asked once the first frame was BUILT (a post-frame callback), it was
  // open before that frame was rastered in 4 of 5 launches (🔬main PC,
  // profile, 11-09). The first frame was no later for it — run to first
  // raster 623 ms there, 652 with no open, 622 opened after the raster
  // (medians of five) — so it waits for the raster, which costs nothing.
  // Its kernels are compiled behind it, off this isolate too
  // ([compileAppKernelsAhead]).
  unawaited(
    WidgetsBinding.instance.waitUntilFirstFrameRasterized.then(
      (_) => compileAppKernelsAhead(),
    ),
  );
  // On Windows the reader of the OS's points is on the window before
  // anything touches it, not from the first datum on: it is what turns off
  // the touchpad's panning, which loses a finger's strokes to a stall
  // (panning.rs) — and a finger's first word is its press.
  if (defaultTargetPlatform == TargetPlatform.windows) {
    unawaited(
      WidgetsBinding.instance.waitUntilFirstFrameRasterized.then(
        (_) => QaPenPoints.start(),
      ),
    );
  }
}

class AnicelApp extends StatelessWidget {
  const AnicelApp({
    super.key,
    this.handedAtLaunch = const [],
    this.firstLaunch = false,
  });

  /// The files the OS opened the app with ([HomePage.handedAtLaunch]).
  final List<String> handedAtLaunch;

  /// Whether the app never ran on this machine ([HomePage.firstLaunch]).
  final bool firstLaunch;

  @override
  Widget build(BuildContext context) {
    // The theme rides the LIVE accent settings (UI-R22 #5). ↩️Not the input
    // settings: their rebuild re-derived nothing but a whole-app theme lerp
    // (auto-frame-toggle-hitch, 2026-09-29 — see [buildAppTheme]).
    // Their palette (I-143) and accent (F-508) are read past the theme too,
    // so a switch of either rebuilds and repaints everything
    // ([AppColorsRederive]).
    return AppColorsRederive(child: _themed());
  }

  Widget _themed() {
    return ListenableBuilder(
      listenable: Listenable.merge([
        AppColors.accentSettings,
        // The UI scale has TWO halves and this is the widget one: the
        // binding rescales the root matrix, and this rebuild carries the
        // matching MediaQuery down (see
        // [EffectiveDevicePixelRatioScope]). Both hang off the same
        // notifier so they cannot land a frame apart.
        AppUiScale.stop,
        // 🚨THE PROGRAM LANGUAGE, because the FONT depends on it
        // ([AppTypography.familyFor]): 한자는 일본과 중국이 코드포인트를
        // 공유하면서 자형이 다르므로, 언어가 바뀌면 얼굴도 바뀌어야 한다.
        // ⛔Without this the theme would keep the face it was built with and
        // the setting would look like it did nothing.
        AppText.settings,
      ]),
      builder: (context, _) => MaterialApp(
        title: 'Anicel',
        localizationsDelegates: frameworkWordsIn(AppText.language),
        theme: buildAppTheme(),
        // ⛔No lerp: what reads [AppColors] lands at once, so a lerping theme
        // showed both palettes for 200 ms (I-143).
        themeAnimationDuration: Duration.zero,
        // ONE scrollbar in the app, and this is where it is installed.
        // It has to be the App's and not a wrapper below it: dialogs,
        // popup menus and dropdown routes are children of the Navigator's
        // overlay rather than of [HomePage], and most of the surfaces that
        // had no bar of their own live exactly there.
        scrollBehavior: const AppScrollBehavior(),
        // Above every route and below the Navigator: the measurement
        // readouts have to outrank dialogs and popovers, which are the
        // Navigator's children.
        // Inside the builder so the scope sits ABOVE the Navigator:
        // dialogs and popup routes are the Navigator's children, not
        // [HomePage]'s, and a route built outside the scope would fall
        // back to MediaQuery — the exact wrong grid this source exists to
        // replace.
        // ⛔NOT because "MaterialApp is what inserts MediaQuery": it is
        // not. `MaterialApp` never introduces its own — the `View` widget
        // does — so mounting above `MaterialApp` would have worked too,
        // and that is where a live UI scale will want to live (inside the
        // `ListenableBuilder` above). Moving it there is fine; moving it
        // BELOW the Navigator is not.
        builder: (context, child) => EffectiveDevicePixelRatioScope(
          uiScale: AppUiScale.drawn,
          child: DebugWindowHost(
            child: child ?? const SizedBox.shrink(),
          ),
        ),
        home: _home(),
      ),
    );
  }

  Widget _home() => HomePage(
    battery: DeviceBattery.shown,
    handedAtLaunch: handedAtLaunch,
    firstLaunch: firstLaunch,
  );
}
