import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show ServicesBinding;

import '../../models/app_language.dart';
import '../../services/input/wintab_pen_service.dart';
import '../../services/persistence/app_accent_settings_store.dart';
import '../../services/persistence/app_camera_path_settings_store.dart';
import '../../services/persistence/app_canvas_scrollbar_settings_store.dart';
import '../../services/persistence/app_clip_import_settings_store.dart';
import '../../services/persistence/app_frame_count_settings_store.dart';
import '../../services/persistence/app_camera_look_settings_store.dart';
import '../../services/persistence/app_frame_grid_settings_store.dart';
import '../../services/persistence/app_gpu_settings_store.dart';
import '../../services/persistence/app_onion_skin_settings_store.dart';
import '../../services/persistence/app_pixel_verb_settings_store.dart';
import '../../services/persistence/app_layer_color_settings_store.dart';
import '../../services/persistence/app_input_settings_store.dart';
import '../../services/persistence/app_language_settings_store.dart';
import '../../services/persistence/app_save_settings.dart';
import '../../services/persistence/app_save_settings_store.dart';
import '../../services/persistence/app_sheet_laying_settings_store.dart';
import '../../services/persistence/app_memory_settings_store.dart';
import '../../services/persistence/app_memory_settings.dart';
import '../../services/persistence/app_ui_scale_store.dart';
import '../../services/persistence/app_workspace_colors_store.dart';
import '../../services/persistence/audio_sync_settings_store.dart';
import '../../services/persistence/usage_stats_store.dart';
import '../../services/usage_stats/aptabase_client.dart';
import '../../services/usage_stats/usage_stats.dart';
import '../../models/app_input_settings.dart';
import '../../models/audio_sync_settings.dart';
import '../color/color_hex.dart';
import '../text/app_strings.dart';
import '../../models/app_accents.dart';
import '../../models/camera_path_settings.dart';
import '../../models/clip_import_settings.dart';
import '../../models/app_frame_count_settings.dart';
import '../../models/app_camera_look_settings.dart';
import '../../models/app_canvas_scrollbar_settings.dart';
import '../../models/app_frame_grid_settings.dart';
import '../../models/app_gpu_settings.dart';
import '../../models/onion_skin_settings.dart';
import '../../models/pixel_verb_settings.dart';
import '../../models/sheet_laying_settings.dart';
import '../../models/layer_color_settings.dart';
import '../theme/app_theme.dart' show AppColors;
import '../../models/app_workspace_colors.dart';
import '../ui_scale.dart';

/// The APP-level settings, restored once and persisted on every set:
/// language, accents, workspace colors, input, save, the A/V offset and the
/// onion skin's pegs.
///
/// 🚨ONE per app, shared by every open project (I-7, 유저 2026-09-26: 여러
/// 프로젝트를 탭으로). The shell builds it, restores it once and hands it to
/// each session; a restore per session would re-read every file and write
/// the app-wide values back over a change whose save had not landed yet.
/// A session built without one — a test — makes its own, unpersisted.
///
/// The LIVE values do not live here. They sit on the app-wide notifiers
/// ([AppText.settings], [AppColors.accentSettings],
/// [AppWorkspaceColors.settings], [AppInput.settings], [AppSave.settings]) so
/// that widgets holding no session still read them, and they outlive any one
/// session. What this object owns is the other half: the injectable STORES and
/// the restore/persist path into them.
///
/// [EditorSessionManager] delegates to it. ⛔The A/V-offset pair stopped
/// being forwarded (G3, 2026-09-07): callers say
/// `session.appSettings.audioSyncSettings`. The rest still forward —
/// callers of `setLanguageSettings` and the others see no
/// difference.
class EditorAppSettings {
  EditorAppSettings({
    AppLanguageSettingsStore? languageSettingsStore,
    AppAccentSettingsStore? accentSettingsStore,
    AppWorkspaceColorsStore? workspaceColorsStore,
    AppInputSettingsStore? inputSettingsStore,
    AppSaveSettingsStore? saveSettingsStore,
    AppMemorySettingsStore? memorySettingsStore,
    AppGpuSettingsStore? gpuSettingsStore,
    AudioSyncSettingsStore? audioSyncSettingsStore,
    AppUiScaleStore? uiScaleStore,
    AppOnionSkinSettingsStore? onionSkinSettingsStore,
    AppFrameGridSettingsStore? frameGridSettingsStore,
    AppCameraLookSettingsStore? cameraLookSettingsStore,
    AppCanvasScrollbarSettingsStore? canvasScrollbarSettingsStore,
    AppFrameCountSettingsStore? frameCountSettingsStore,
    AppCameraPathSettingsStore? cameraPathSettingsStore,
    AppCameraPathSettingsStore? fxPathSettingsStore,
    AppPixelVerbSettingsStore? pixelVerbSettingsStore,
    AppSheetLayingSettingsStore? sheetLayingSettingsStore,
    AppClipImportSettingsStore? clipImportSettingsStore,
    AppLayerColorSettingsStore? layerColorSettingsStore,
    UsageStatsStore? usageStatsStore,
    AptabaseClient? usageStatsClient,
    Iterable<String> Function()? deviceLanguageTags,
  }) : _languageSettingsStore = languageSettingsStore,
       _deviceLanguageTags =
           deviceLanguageTags ?? AppText.deviceLanguageTags,
       _accentSettingsStore = accentSettingsStore,
       _workspaceColorsStore = workspaceColorsStore,
       _inputSettingsStore = inputSettingsStore,
       _saveSettingsStore = saveSettingsStore,
       _memorySettingsStore = memorySettingsStore,
       _gpuSettingsStore = gpuSettingsStore,
       _audioSyncSettingsStore = audioSyncSettingsStore,
       _uiScaleStore = uiScaleStore,
       _onionSkinSettingsStore = onionSkinSettingsStore,
       _frameGridSettingsStore = frameGridSettingsStore,
       _cameraLookSettingsStore = cameraLookSettingsStore,
       _canvasScrollbarSettingsStore = canvasScrollbarSettingsStore,
       _frameCountSettingsStore = frameCountSettingsStore,
       _cameraPathSettingsStore = cameraPathSettingsStore,
       _fxPathSettingsStore = fxPathSettingsStore,
       _pixelVerbSettingsStore = pixelVerbSettingsStore,
       _sheetLayingSettingsStore = sheetLayingSettingsStore,
       _clipImportSettingsStore = clipImportSettingsStore,
       _layerColorSettingsStore = layerColorSettingsStore,
       _usageStatsStore = usageStatsStore,
       _usageStatsClient = usageStatsClient;

  /// Starts every restore, in the order the session started them in.
  ///
  /// Each is fired and not awaited (a missing or corrupt file yields the
  /// defaults), so the session is usable before any of them land.
  void restore() {
    languageRestored = _restoreLanguageSettings();
    unawaited(languageRestored);
    unawaited(_restoreAccentSettings());
    unawaited(_restoreWorkspaceColors());
    unawaited(_restoreInputSettings());
    unawaited(_restoreSaveSettings());
    unawaited(_restoreMemorySettings());
    unawaited(_restoreGpuSettings());
    unawaited(_restoreAudioSyncSettings());
    unawaited(_restoreOnionSkinSettings());
    unawaited(_restoreFrameGridSettings());
    unawaited(_restoreCameraLookSettings());
    unawaited(_restoreCanvasScrollbarSettings());
    unawaited(_restoreFrameCountSettings());
    unawaited(_restoreCameraPathSettings());
    unawaited(_restoreFxPathSettings());
    unawaited(_restorePixelVerbSettings());
    unawaited(_restoreSheetLayingSettings());
    unawaited(_restoreClipImportSettings());
    unawaited(_restoreLayerColorSettings());
    unawaited(usageStats.restore());
  }

  // --- Usage statistics (I-70) ----------------------------------------------

  /// Injectable persistence; null (tests) keeps the answer in memory.
  final UsageStatsStore? _usageStatsStore;

  /// Where the statistics go; null sends under the release's App Key —
  /// which no build but a release has, so nothing leaves a test.
  final AptabaseClient? _usageStatsClient;

  /// Whether this device sends usage statistics, and the sending — ONE
  /// answer the question at launch and Preferences' switch both give
  /// (I-70). The shell reports the launch and each return to the app to it.
  late final UsageStats usageStats = UsageStats(
    store: _usageStatsStore,
    client: _usageStatsClient,
    locale: () => languageSettings.value.programLanguage.languageCode,
    osLocale: _platformLanguageTag,
    settings: _usageSettings,
  );

  /// The settings a usage-statistics day carries, as Preferences shows
  /// them: the UI scale's label, the accent's HEX, autosave's minutes or
  /// `off`, the drawing cursor's name.
  ///
  /// 🗣️I-70-Q8 (유저 2026-10-29 19:5x): 「정한 목록만」 — these four, and one
  /// more only by its name, with the usage question's words and the site's
  /// privacy policy changed beside it. ⛔Never Preferences whole: a path
  /// setting carries the PC's user name.
  static Map<String, Object> _usageSettings() => {
    'uiScale': AppUiScale.label(AppUiScale.stop.value),
    'accent': colorHexOf(AppColors.accentSettings.value.accent.toARGB32()),
    'autosave': switch (AppSave.settings.value.periodicSnapshotMinutes) {
      null => 'off',
      final minutes => '${minutes}min',
    },
    'drawingCursor': AppInput.settings.value.drawingCursor.name,
  };

  /// The device's own language, as the platform names it (`ko-KR`,
  /// `zh-Hans-CN`) — for the usage statistics (유저 2026-10-29 09:1x).
  /// Through the binding's dispatcher, which a test can set, rather than
  /// [PlatformDispatcher.instance], which it cannot.
  static String _platformLanguageTag() =>
      ServicesBinding.instance.platformDispatcher.locale.toLanguageTag();

  // --- Frame grid (block frame lines, 2026-09-24) ---------------------------

  /// Injectable persistence; null (tests) keeps the in-memory defaults.
  final AppFrameGridSettingsStore? _frameGridSettingsStore;

  /// The LIVE value lives app-wide on [AppFrameGridSettings.settings] — every
  /// grid host's law reads it there; the session only restores/persists.
  Future<void> _restoreFrameGridSettings() async {
    await _restore(
      AppFrameGridSettings.settings,
      _frameGridSettingsStore?.load,
      const AppFrameGridSettings(),
    );
  }

  void setFrameGridSettings(AppFrameGridSettings settings) => _publish(
    AppFrameGridSettings.settings,
    settings,
    _frameGridSettingsStore?.save,
  );

  // --- Camera look (F-652-Q2, 2026-12-05) -----------------------------------

  /// Injectable persistence; null (tests) keeps the in-memory defaults.
  final AppCameraLookSettingsStore? _cameraLookSettingsStore;

  /// The LIVE value lives app-wide on [AppCameraLookSettings.settings] — the
  /// camera reads it there; the session only restores/persists.
  Future<void> _restoreCameraLookSettings() async {
    await _restore(
      AppCameraLookSettings.settings,
      _cameraLookSettingsStore?.load,
      const AppCameraLookSettings(),
    );
  }

  void setCameraLookSettings(AppCameraLookSettings settings) => _publish(
    AppCameraLookSettings.settings,
    settings,
    _cameraLookSettingsStore?.save,
  );

  // --- Canvas scroll bars (the-canvas-scrollbars-can-be-hidden, 2026-12-24) -

  /// Injectable persistence; null (tests) keeps the in-memory defaults.
  final AppCanvasScrollbarSettingsStore? _canvasScrollbarSettingsStore;

  /// The LIVE value lives app-wide on [AppCanvasScrollbarSettings.settings]
  /// — every canvas panel reads it there; the session only
  /// restores/persists.
  Future<void> _restoreCanvasScrollbarSettings() async {
    await _restore(
      AppCanvasScrollbarSettings.settings,
      _canvasScrollbarSettingsStore?.load,
      const AppCanvasScrollbarSettings(),
    );
  }

  void setCanvasScrollbarSettings(AppCanvasScrollbarSettings settings) =>
      _publish(
        AppCanvasScrollbarSettings.settings,
        settings,
        _canvasScrollbarSettingsStore?.save,
      );

  // --- Frame count entry (I-24-open-entry, 2026-10-01) ----------------------

  /// Injectable persistence; null (tests) keeps the in-memory defaults.
  final AppFrameCountSettingsStore? _frameCountSettingsStore;

  /// The LIVE value lives app-wide on [AppFrameCountSettings.settings] — the
  /// count window opens on it; the session only restores/persists.
  Future<void> _restoreFrameCountSettings() async {
    await _restore(
      AppFrameCountSettings.settings,
      _frameCountSettingsStore?.load,
      const AppFrameCountSettings(),
    );
  }

  void setFrameCountSettings(AppFrameCountSettings settings) => _publish(
    AppFrameCountSettings.settings,
    settings,
    _frameCountSettingsStore?.save,
  );

  /// Keeps the way a count was just switched to be typed — what every
  /// count window opens on next, across a restart too. 🗣️I-24-open-entry-Q1
  /// (유저 2026-10-01): 「마지막에 쓴 방식으로 연다」. One writer for every
  /// window that holds a count field (the count windows, an SE block's, a
  /// ruler marker's).
  void rememberFrameCountEntry(FrameCountEntry entry) => setFrameCountSettings(
    AppFrameCountSettings.settings.value.copyWith(lastEntry: entry),
  );

  // --- Camera path (I-89 ④) -------------------------------------------------

  /// Injectable persistence; null (tests) keeps the in-memory defaults.
  final AppCameraPathSettingsStore? _cameraPathSettingsStore;

  /// The LIVE value lives app-wide on [CameraPathSettings.settings] — the
  /// canvas draws by it; the session only restores/persists.
  Future<void> _restoreCameraPathSettings() async {
    await _restore(
      CameraPathSettings.settings,
      _cameraPathSettingsStore?.load,
      const CameraPathSettings(),
    );
  }

  void setCameraPathSettings(CameraPathSettings settings) => _publish(
    CameraPathSettings.settings,
    settings,
    _cameraPathSettingsStore?.save,
  );

  /// The same, of the fx's paths ([CameraPathSettings.ofFx]).
  final AppCameraPathSettingsStore? _fxPathSettingsStore;

  Future<void> _restoreFxPathSettings() => _restore(
    CameraPathSettings.ofFx,
    _fxPathSettingsStore?.load,
    const CameraPathSettings(),
  );

  void setFxPathSettings(CameraPathSettings settings) => _publish(
    CameraPathSettings.ofFx,
    settings,
    _fxPathSettingsStore?.save,
  );

  // --- Pixel verbs (I-13) ---------------------------------------------------

  /// Injectable persistence; null (tests) keeps the in-memory defaults.
  final AppPixelVerbSettingsStore? _pixelVerbSettingsStore;

  /// The LIVE value lives app-wide on [PixelVerbSettings.settings] — a verb
  /// reads it at its press; the session only restores/persists.
  Future<void> _restorePixelVerbSettings() async {
    await _restore(
      PixelVerbSettings.settings,
      _pixelVerbSettingsStore?.load,
      const PixelVerbSettings(),
    );
  }

  void setPixelVerbSettings(PixelVerbSettings settings) => _publish(
    PixelVerbSettings.settings,
    settings,
    _pixelVerbSettingsStore?.save,
  );

  // --- Laying a digital timesheet -------------------------------------------

  /// Injectable persistence; null (tests) keeps the in-memory defaults.
  final AppSheetLayingSettingsStore? _sheetLayingSettingsStore;

  /// The LIVE value lives app-wide on [SheetLayingSettings.settings] — the
  /// import window offers it; the session only restores/persists.
  Future<void> _restoreSheetLayingSettings() => _restore(
    SheetLayingSettings.settings,
    _sheetLayingSettingsStore?.load,
    const SheetLayingSettings(),
  );

  void setSheetLayingSettings(SheetLayingSettings settings) => _publish(
    SheetLayingSettings.settings,
    settings,
    _sheetLayingSettingsStore?.save,
  );

  // --- Opening a CLIP STUDIO file -------------------------------------------

  /// Injectable persistence; null (tests) keeps the in-memory defaults.
  final AppClipImportSettingsStore? _clipImportSettingsStore;

  /// The LIVE value lives app-wide on [ClipImportSettings.settings] — the
  /// open door offers it; the session only restores/persists.
  Future<void> _restoreClipImportSettings() => _restore(
    ClipImportSettings.settings,
    _clipImportSettingsStore?.load,
    const ClipImportSettings(),
  );

  void setClipImportSettings(ClipImportSettings settings) => _publish(
    ClipImportSettings.settings,
    settings,
    _clipImportSettingsStore?.save,
  );

  // --- Layer colour (a-row-shows-in-one-colour) -----------------------------

  /// Injectable persistence; null (tests) keeps the in-memory defaults.
  final AppLayerColorSettingsStore? _layerColorSettingsStore;

  /// The LIVE value lives app-wide on [LayerColorSettings.settings] — the
  /// button reads it at its press; the session only restores/persists.
  Future<void> _restoreLayerColorSettings() async {
    await _restore(
      LayerColorSettings.settings,
      _layerColorSettingsStore?.load,
      const LayerColorSettings(),
    );
  }

  void setLayerColorSettings(LayerColorSettings settings) => _publish(
    LayerColorSettings.settings,
    settings,
    _layerColorSettingsStore?.save,
  );

  // --- Onion skin (F-150) ---------------------------------------------------

  /// Injectable persistence; null (tests) keeps the in-memory defaults.
  final AppOnionSkinSettingsStore? _onionSkinSettingsStore;

  /// The LIVE peg settings, one value for every open project.
  ///
  /// 🚨★★★F-150 (유저 2026-09-16): 「어니언 패널에서 세팅한 값이 **세션으로서
  /// 저장안됨. 세션이라기보다 유저설정?**」 — so it restores and persists here,
  /// beside the accents, through the same [_publish] the other seven use.
  ///
  /// ↩️The live value used to stay on `OnionSkin`, the object that plans with
  /// it (ARCH-session-state's first family, 2026-09-16), and was handed over
  /// here to persist. That held while one session ran per app. With a
  /// session per open project (I-7, 유저 2026-09-26) a user setting kept per
  /// session is one copy per tab, and the last one saved wins the file — so
  /// the value lives here, once, and `OnionSkin` plans with THIS notifier.
  /// The layer set it ghosts is the project's and stayed there.
  final ValueNotifier<OnionSkinSettings> onionSkinSettings =
      ValueNotifier<OnionSkinSettings>(const OnionSkinSettings());

  Future<void> _restoreOnionSkinSettings() async {
    await _restore(
      onionSkinSettings,
      _onionSkinSettingsStore?.load,
      const OnionSkinSettings(),
    );
  }

  void setOnionSkinSettings(OnionSkinSettings settings) => _publish(
    onionSkinSettings,
    settings,
    _onionSkinSettingsStore?.save,
  );
  // --- UI scale (R11) -------------------------------------------------------

  /// Injectable persistence; null (tests) keeps the in-memory default.
  final AppUiScaleStore? _uiScaleStore;

  /// Publishes [next] on [live] and persists it through [save] — and does
  /// NOTHING when the value is already there.
  ///
  /// ⛔SEVEN SETTINGS WROTE THIS WALK OUT. The unchanged guard is not an
  /// optimization: these notifiers are app-wide, so firing on a value
  /// that did not change rebuilds the whole app, and the write behind it
  /// is a disk touch per step of a slider drag.
  ///
  /// 🚨F-191 (유저 2026-09-27): 「필압곡선이나 속도곡선이 앱 재기동하면
  /// 초기화」. ↩️The guard asked the LIVE notifier whether the value was
  /// already there — and a slider previews its drag through that very
  /// notifier, so by the release the value WAS there, the commit found
  /// nothing to do, and the file never heard of it. What the app draws
  /// from and what the file holds are two answers, and one notifier cannot
  /// give both: the notifier fires only on a change by itself, and the
  /// save now asks [_held].
  ///
  /// ⚠️THE SAVE IS UNAWAITED ON PURPOSE — a settings write must not make
  /// the caller wait on the disk, and the notifier has already published
  /// what the app draws from. [save] is null in tests (no store injected),
  /// which keeps the in-memory defaults.
  void _publish<T>(
    ValueNotifier<T> live,
    T next,
    Future<void> Function(T value)? save,
  ) {
    live.value = next;
    if (save == null || (_held.containsKey(live) && _held[live] == next)) {
      return;
    }
    _held[live] = next;
    unawaited(save(next));
  }

  /// What each store HOLDS, by the notifier it feeds: the value it loaded
  /// at restore or was last handed to save. Nothing here for a store that
  /// has not been read or written yet — its first commit writes.
  final Map<ValueNotifier<Object?>, Object?> _held = {};

  /// A store's value back from disk: live, and held — [_publish]'s guard
  /// asks the latter.
  void _restored<T>(ValueNotifier<T> live, T? restored) {
    if (restored == null) {
      return;
    }
    live.value = restored;
    _held[live] = restored;
  }

  /// What [load] reads ([_restored]) — or, where its store holds nothing,
  /// [defaults], as the app starts with, and nothing held: the first commit
  /// writes, as at the start. With no [load] (a test), the live value stays.
  ///
  /// 🗣️I-142-Q3 (유저 2026-10-29): 「전부 갈아끼운다」 — a settings file
  /// that put a setting back at its defaults puts the app back at them.
  /// ↩️Nothing read kept the live value: read again after such a file, a
  /// setting changed since stayed changed (the hands-on verify's accent
  /// colour, 10-29), and so did whatever the session held of it — a commit
  /// back to that value was then never written.
  Future<void> _restore<T>(
    ValueNotifier<T> live,
    Future<T?> Function()? load,
    T defaults,
  ) async {
    if (load == null) {
      return;
    }
    final restored = await load();
    if (restored != null) {
      _restored(live, restored);
      return;
    }
    live.value = defaults;
    _held.remove(live);
  }

  /// ⚠️**Persist only — there is no `_restoreUiScale` above.** Every other
  /// setting here restores asynchronously and the app repaints when it
  /// lands; the UI scale decides how large the window's contents are laid
  /// out, so a late restore would show 100% and then jump. `main()` awaits
  /// it before `runApp` instead. This half stays here so the WRITE path
  /// looks like its neighbours.
  ///
  /// Snapped on the way in: the value has to be one the settings row can
  /// show as selected.
  void setUiScale(double stop) =>
      _publish(AppUiScale.stop, AppUiScale.snap(stop), _uiScaleStore?.save);

  /// The UI scale read again from its file — the one read after `main()`'s:
  /// a settings file's put in place (I-142), where the jump the start avoids
  /// is what was asked for.
  Future<void> rereadUiScale() =>
      _restore(
        AppUiScale.stop,
        _uiScaleStore?.load,
        AppUiScale.firstRunStopHere(),
      );

  // --- Language settings (UI-R10 #7) ----------------------------------------

  /// Injectable persistence; null (tests) keeps the in-memory defaults.
  final AppLanguageSettingsStore? _languageSettingsStore;

  /// The program + notation languages — a value-only channel (widgets
  /// subscribe where they read strings; no whole-session notify).
  ///
  /// The notifier itself lives app-wide on [AppText.settings], so canvas
  /// widgets that hold no session still read the chosen language; this is
  /// that same object, not a copy.
  ValueNotifier<AppLanguageSettings> get languageSettings => AppText.settings;

  /// The PROGRAM-language string table, read at call time — for session
  /// verbs that produce user-facing messages and for widgets that already
  /// hold the session.
  AppStrings get uiStrings =>
      AppStrings.of(languageSettings.value.programLanguage);

  /// When the saved program language is back — what a window that opens by
  /// itself waits for, to be written in it (`HomePage._windowsMayOpen`). A
  /// session that never restores has nothing to wait for.
  Future<void> languageRestored = Future<void>.value();

  /// When a first launch's settings window has closed — the program language
  /// is picked there (`showFirstRunSettings`); at once on any other launch.
  Future<void> firstRunPicked = Future<void>.value();

  /// The program language DECIDED — the saved one back, and a first launch's
  /// pick: what anything that WRITES words in it as it makes them waits for
  /// (brush-preset-names-language-Q1: 「만들 때 그 언어로 적는다」).
  ///
  /// 🚨the-defaults-are-made-before-the-first-run-picks-the-language
  /// (검증/메인PC 12-18): 日本語 picked in a fresh Galaxy Tab install's first
  /// settings window, and the brush library and the untitled project stood
  /// in the device's Korean. ↩️They waited for [languageRestored] alone, or
  /// for nothing.
  Future<void> get languageDecided =>
      Future.wait([languageRestored, firstRunPicked]);

  /// The device's preferred languages, in its own order — injectable
  /// because a test that read the operating system would pass or fail by
  /// the machine it ran on.
  final Iterable<String> Function() _deviceLanguageTags;

  Future<void> _restoreLanguageSettings() async {
    final store = _languageSettingsStore;
    if (store == null) {
      return;
    }
    // 🚨F-157 (유저 2026-09-17): 「앱 기본 언어 설정값, 디바이스? 의 언어
    // 설정 기준으로. 즉 앱컨테이너 설정에 language_settings.json 파일이
    // 없을때 … 표기언어 기본값은 지금처럼 일본어 그대로」. No saved choice
    // means the device's language for the program; the notation keeps its
    // default. ⛔Nothing is written down: the file is the user's choice, so
    // a device that changes its language is followed until they make one.
    final loaded = await store.load();
    if (loaded != null) {
      _restored(languageSettings, loaded);
      return;
    }
    languageSettings.value = AppLanguageSettings.ofDevice(
      _deviceLanguageTags(),
    );
  }

  void setLanguageSettings(AppLanguageSettings settings) =>
      _publish(languageSettings, settings, _languageSettingsStore?.save);

  // --- Accent settings (UI-R22 #5) ------------------------------------------

  /// Injectable persistence; null (tests) keeps the in-memory defaults.
  final AppAccentSettingsStore? _accentSettingsStore;

  /// The LIVE accents live app-wide on [AppColors.accentSettings] (the
  /// theme root rebuilds off it); the session only restores/persists.
  Future<void> _restoreAccentSettings() async {
    await _restore(
      AppColors.accentSettings,
      _accentSettingsStore?.load,
      const AppAccentSettings(),
    );
  }

  void setAccentSettings(AppAccentSettings settings) =>
      _publish(AppColors.accentSettings, settings, _accentSettingsStore?.save);

  // --- Workspace colors (R28 #9) --------------------------------------------

  /// Injectable persistence; null (tests) keeps the in-memory defaults.
  final AppWorkspaceColorsStore? _workspaceColorsStore;

  /// The app-level workspace colors are the NEW-PROJECT DEFAULTS now
  /// (R3b): the pasteboard itself became project data — it prints, so it
  /// travels with the project (R28 #9 reversed by the user, 2026-07-29).
  /// This restore keeps the stored default alive for the next project.
  Future<void> _restoreWorkspaceColors() async {
    await _restore(
      AppWorkspaceColors.settings,
      _workspaceColorsStore?.load,
      const AppWorkspaceColors(),
    );
  }

  /// Remembers a pasteboard choice as the app-level default for the NEXT
  /// project, which is all that remains of the old app-state pasteboard
  /// after the R3b promotion. No-op when unchanged.
  ///
  /// The PROJECT's own pasteboard is written by the session's
  /// `setPasteboard`, which is the undoable half of the same verb.
  void rememberPasteboardDefault(int argb) => _publish(
    AppWorkspaceColors.settings,
    AppWorkspaceColors.settings.value.copyWith(pasteboardArgb: argb),
    _workspaceColorsStore?.save,
  );

  // --- Input settings (UI-R22 #6) -------------------------------------------

  /// Injectable persistence; null (tests) keeps the in-memory defaults.
  final AppInputSettingsStore? _inputSettingsStore;

  Future<void> _restoreInputSettings() async {
    // The Wintab guard decides WHEN the tablet path went dead; persisting
    // that demotion is this side's half. Without it the dead choice
    // reloads on the next launch — with no working pointer to undo it.
    WintabPenService.instance.persistSettings = setInputSettings;
    await _restore(
      AppInput.settings,
      _inputSettingsStore?.load,
      const AppInputSettings(),
    );
  }

  void setInputSettings(AppInputSettings settings) =>
      _publish(AppInput.settings, settings, _inputSettingsStore?.save);

  // --- Save settings (SAVE-1) -----------------------------------------------

  /// Injectable persistence; null (tests) keeps the in-memory defaults.
  final AppSaveSettingsStore? _saveSettingsStore;

  Future<void> _restoreSaveSettings() async {
    await _restore(
      AppSave.settings,
      _saveSettingsStore?.load,
      const AppSaveSettings(),
    );
  }

  void setSaveSettings(AppSaveSettings settings) =>
      _publish(AppSave.settings, settings, _saveSettingsStore?.save);

  // --- Memory settings (the memory tab's allowance) ------------------------

  /// Injectable persistence; null (tests) keeps the in-memory defaults.
  final AppMemorySettingsStore? _memorySettingsStore;

  Future<void> _restoreMemorySettings() async {
    await _restore(
      AppMemory.settings,
      _memorySettingsStore?.load,
      const AppMemorySettings(),
    );
  }

  void setMemorySettings(AppMemorySettings settings) =>
      _publish(AppMemory.settings, settings, _memorySettingsStore?.save);

  // --- GPU choice (connection-round-checklist-Q4) ---------------------------

  /// Injectable persistence; null (tests) keeps the in-memory defaults.
  final AppGpuSettingsStore? _gpuSettingsStore;

  /// The first restore is also what this run's engine was made with: the
  /// runner read the same file before Dart ran ([AppGpu.startedWith]).
  Future<void> _restoreGpuSettings() async {
    await _restore(
      AppGpu.settings,
      _gpuSettingsStore?.load,
      const AppGpuSettings(),
    );
    AppGpu.noteStartedWith(AppGpu.settings.value.preference);
  }

  void setGpuSettings(AppGpuSettings settings) =>
      _publish(AppGpu.settings, settings, _gpuSettingsStore?.save);

  // --- A/V offset (audio program 2D) ----------------------------------------

  /// Injectable persistence; null (tests) keeps the in-memory defaults.
  final AudioSyncSettingsStore? _audioSyncSettingsStore;

  /// The user's A/V offset — the residual correction for THIS machine's
  /// output path (screen pipeline, Bluetooth, an AV receiver). App state,
  /// not project state: a rig's delay must not travel inside a `.anicel`.
  final ValueNotifier<AudioSyncSettings> audioSyncSettings =
      ValueNotifier<AudioSyncSettings>(AudioSyncSettings.defaults);

  Future<void> _restoreAudioSyncSettings() async {
    await _restore(
      audioSyncSettings,
      _audioSyncSettingsStore?.load,
      AudioSyncSettings.defaults,
    );
  }

  void setAudioSyncSettings(AudioSyncSettings settings) =>
      _publish(audioSyncSettings, settings, _audioSyncSettingsStore?.save);

  /// [languageSettings] is NOT disposed here: it lives on [AppText],
  /// app-wide, and outlives this object (as the accent settings do). The
  /// A/V offset, the peg settings and the usage statistics' switch are this
  /// object's own, so they go.
  void dispose() {
    audioSyncSettings.dispose();
    onionSkinSettings.dispose();
    usageStats.dispose();
  }
}
