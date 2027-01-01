import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/gestures.dart'
    show GestureBinding, PointerDownEvent, PointerEvent;
import 'package:flutter/services.dart' show HardwareKeyboard, SystemNavigator;
import 'package:gpu_engine/gpu_engine.dart' show GpuEngine;

import '../core/press_aftermath.dart';

import 'dialogs/app_confirm_dialog.dart';
import 'widgets/app_window.dart' show AppWindowActionEmphasis;
import 'dialogs/app_progress_dialog.dart' show runWithAppProgress;
import 'dialogs/behind_the_wait_window.dart' show stepBehindTheWaitWindow;
import 'dialogs/unread_cel_window.dart'
    show takePastAnUnreadPicture, wayToLetStepsGo;
import 'text/place_lines.dart' show refusedPlaceLine;
import 'dialogs/first_run_settings_window.dart' show showFirstRunSettings;
import 'dialogs/pen_trial_canvas.dart';
import 'dialogs/launch_notice_window.dart' show showLaunchNoticeIfDue;
import 'dialogs/usage_stats_question.dart' show askUsageStatsIfUnanswered;
import '../services/cel_layer_preset_library.dart';
import '../services/flutter_test_run.dart';
import '../controllers/default_project_helpers.dart';
import '../models/brush_frame_key.dart';
import '../models/frame.dart' show InbetweenMark;
import '../models/project.dart';
import '../native/app_kernels_ahead.dart';
import '../native/device_battery.dart';
import '../native/drawing_engines.dart';
import '../native/engine_refusals.dart';
import '../native/engine_tile_ledger.dart';
import '../native/handed_files.dart';
import '../native/lost_screen.dart';
import '../native/mac_quit_question.dart';
import '../native/vm_low_memory.dart';
import '../native/windows_file_window.dart';
import '../services/brush_live_stroke_rasterizer.dart';
import '../services/brush_preset_file_service.dart';
import '../services/brush_tip_library_service.dart';
import '../services/font_library_service.dart';
import '../services/fx_plugins/installed_fx_plugins.dart';
import '../services/fx_preset_library.dart';
import '../services/layer_color_preset_library.dart';
import '../services/motion_preset_library.dart';
import '../services/sheet_form_library.dart';
import '../services/last_stroke_slot.dart';
import '../services/launch_notice.dart';
import '../services/memory_pressure_budget.dart';
import '../services/persistence/app_language_settings_store.dart';
import '../services/persistence/failed_save_copies.dart';
import '../services/persistence/folder_grant.dart'
    show FolderGrant, handedPaths;
import '../services/persistence/save_failure.dart' show SaveFailure;
import '../services/persistence/photo_picker.dart' show PhotoPicker;
import '../services/persistence/app_accent_settings_store.dart';
import '../services/persistence/app_camera_path_settings_store.dart';
import '../services/persistence/app_canvas_scrollbar_settings_store.dart';
import '../services/persistence/app_frame_count_settings_store.dart';
import '../services/persistence/app_camera_look_settings_store.dart';
import '../services/persistence/app_clip_import_settings_store.dart';
import '../services/persistence/app_frame_grid_settings_store.dart';
import '../services/persistence/app_onion_skin_settings_store.dart';
import '../services/persistence/app_pixel_verb_settings_store.dart';
import '../services/persistence/app_layer_color_settings_store.dart';
import '../services/persistence/app_ui_scale_store.dart';
import '../services/persistence/app_workspace_colors_store.dart';
import '../services/persistence/app_input_settings_store.dart';
import '../services/persistence/app_save_settings.dart';
import '../services/persistence/app_save_settings_store.dart';
import '../services/persistence/app_sheet_laying_settings_store.dart';
import '../services/persistence/app_gpu_settings_store.dart';
import '../services/persistence/app_memory_settings_store.dart';
import '../services/persistence/recent_projects.dart';
import '../services/persistence/recent_projects_store.dart';
import '../services/persistence/audio_sync_settings_store.dart';
import '../services/persistence/usage_stats_store.dart';
import '../services/persistence/versioned_settings_file.dart'
    show settingsFilesLanded;
import '../services/usage_stats/aptabase_client.dart';
import '../services/persistence/autosave_clock.dart';
import '../services/persistence/session_scratch.dart';
import '../services/persistence/anicel_project_archive.dart'
    show projectDisplayName;
import '../services/persistence/project_autosave_service.dart';
import '../services/color_palette_file_service.dart';
import '../services/project_repository.dart';
import 'brush/brush_library_keys.dart';
import 'brush/brush_preset_library.dart' show handBeforeTheLibrary;
import 'brush/brush_tool_state.dart';
import 'brush/brush_value_group.dart';
import 'brush/confirm_verb.dart';
import 'brush/history_verbs.dart';
import 'brush/temporary_tool.dart';
import 'brush/paint_tool_state_notifier.dart';
import 'brush/tool_press.dart';
import 'brush/transform_tool_options.dart';
import 'color/palette_file_import.dart' show paletteShelf;
import 'debug/debug_window.dart';
import 'debug/input_inspector.dart';
import 'input/contact_census.dart';
import 'input/hand_at_rest.dart';
import 'input/one_pointer_shows_the_cursor.dart';
import 'input/warmer_hand.dart';
import '../services/input/pencil_interaction_service.dart';
import 'media/media_pool_keys.dart' show actPastThePool, poolTakesKey;
import 'shortcuts/touch_shortcuts.dart';
import 'brush/canvas_selection_commands.dart';
import 'canvas/canvas_selection_pill.dart' show SelectionNudgeWay;
import 'selection_nudge_press.dart';
import 'brush/canvas_traces.dart';
import 'brush/selection_in_hand.dart';
import 'brush/cel_text_commands.dart';
import 'brush/canvas_view_commands.dart';
import 'cut_command_group.dart' show landCanvasAdjust, newCutPress;
import 'dialogs/fx_preset_window.dart' show fxPresetShelf;
import 'dialogs/inner_layer_preset_window.dart' show innerLayerPresetShelf;
import 'dialogs/layer_color_preset_window.dart' show layerColorPresetShelf;
import 'dialogs/motion_preset_window.dart' show motionPresetShelf;
import 'dialogs/preset_file_doors.dart' show PresetShelf, PresetShelvesScope;
import 'dialogs/sheet_form_doors.dart' show sheetFormShelf;
import 'editor_session_manager.dart';
import 'editor_workspace.dart';
import 'gpu_started_again_message.dart';
import 'menu/editor_top_strip.dart';
import 'menu/mac_menu_bar.dart';
import 'menu/project_open_door.dart';
import 'panels/workspace_layout_store.dart';
import 'panels/workspace_panels_menu.dart';
import 'playback/output_at_rest.dart';
import 'playback/playback_actuation_gate.dart';
import 'playback/playback_stillness.dart';
import 'playback/playback_transport_controls.dart'
    show playOrStop, skipToStart, toggleLoop, toggleVoiceRecordingWithFeedback;
import 'shortcuts/brush_actions.dart';
import 'shortcuts/editor_action_registry.dart';
import 'shortcuts/panel_actions.dart';
import 'shortcuts/editor_key_funnel.dart';
import 'shortcuts/editor_key_holds.dart';
import 'shortcuts/editor_shortcut_bindings.dart';
import 'shortcuts/editor_shortcut_scope.dart';
import 'shortcuts/panel_keys.dart';
import 'shortcuts/shortcut_file_import.dart' show shortcutPresetShelf;
import 'shortcuts/shortcut_settings_store.dart';
import 'timeline/frame_panel_transport.dart' show panelTransportFor;
import 'timeline/instance_editor_commands.dart'
    show autoNameWithWindow, editOnPanel;
import 'timeline/layer_name_commands.dart' show deleteRowSelectionWithDialog;
import 'timeline/marker_commands.dart' show editRulerMarkerAtPlayhead;
import 'timeline/merge_layer_rows.dart';
import 'timeline/frame_pill_windows.dart' show showTimelineCommaCountDialog;
import 'timeline/timeline_bar_menus.dart';
import 'timeline/toolbar_panel_context.dart';
import 'layout/strip_room.dart';
import 'layout/strips_over_canvas.dart';
import 'text/app_strings.dart';
import 'theme/app_theme.dart' show AppColors;
import 'theme/strip_ground.dart';
import 'text/label_words_scope.dart';
import 'dialogs/label_words_window.dart';
import 'text/word_bake.dart' show BakedWords;
import 'canvas/flip_hud_controller.dart' show FlipHudController;
import 'canvas/presses_elsewhere_go_after.dart';
import 'canvas/stroke_in_flight.dart';
import 'layout/device_grid_safe_area.dart';
import 'session/app_clipboard.dart';
import 'session/editor_app_settings.dart';
import 'lost_screen_evidence.dart';
import 'lost_screen_restart.dart';
import 'open_projects.dart';
import 'panels/inner_layer_hands.dart' show stepInnerLayer;
import 'raster_watch.dart';
import 'screen_canary.dart';
import 'session/project_file_door.dart' show SaveAsked;
import 'timeline/timeline_layer_nav.dart' show TimelineLayerNavCommands;
import 'workspace/workspace_bar_commands.dart';
import 'workspace/workspace_door_commands.dart';
import 'timeline/memo_token.dart' show ByList;
import 'sliced_value_listenable_builder.dart' show SlicedListenableBuilder;
import 'widgets/cursor_notice.dart';
import 'widgets/panel_flyout.dart' show pressFlyoutRow;

/// The editor shell: a slim top menu strip (menu bar + quick actions —
/// the AppBar retired so the editor keeps the vertical space) plus the
/// dockable-panel workspace. Every panel's WIRING lives in its own host
/// file (timeline_tab_host.dart, storyboard_tab_host.dart,
/// editor_canvas_area.dart) so parallel work on different panels stays in
/// different files; the workspace only owns the dock layout and shared
/// panel view state.
/// An app-side store, or null under `flutter test`: FLUTTER_TEST keeps
/// widget tests off the developer's saved files (UI-R10 #7 / UI-R22 #5).
T? _unlessTesting<T>(T Function() make) =>
    underFlutterTest ? null : make();

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    this.initialProject,
    this.onRepositoryCreated,
    this.layoutStore,
    this.presetFileService,
    this.tipLibraryService,
    this.paletteService,
    this.fontLibraryService,
    this.fxPlugins,
    this.sheetForms,
    this.fxPresets,
    this.layerColorPresets,
    this.celLayerPresets,
    this.motionPresets,
    this.languageSettingsStore,
    this.launchNotice,
    this.usageStatsStore,
    this.usageStatsClient,
    this.battery,
    this.handedAtLaunch = const [],
    this.firstLaunch = false,
  });

  final Project? initialProject;
  final void Function(ProjectRepository repository)? onRepositoryCreated;

  /// Where the workspace saves its layout. Null lets the workspace decide —
  /// its own store in the app, none under FLUTTER_TEST — so a test that
  /// measures the save hands one in here (the only road to it: every
  /// workspace test pumps HomePage).
  final WorkspaceLayoutStore? layoutStore;

  /// Where the workspace's preset library loads from. Null lets the
  /// workspace decide — the app's own file, or under FLUTTER_TEST the run's
  /// own sandbox ([BrushPresetFileService.defaultBrushPresetFilePath]), so
  /// each run starts from the built-in library — and a test that measures
  /// applying a preset hands one in here, the same road as [layoutStore].
  final BrushPresetFileService? presetFileService;

  /// Where the workspace's tip library loads from — the presets reference
  /// tips by id and load after them, so a test that seeds presets seeds
  /// this too, on its own directory.
  final BrushTipLibraryService? tipLibraryService;

  /// Where the palettes load from — null keeps the app's own, and none
  /// under FLUTTER_TEST; a test that reads the first one hands one in on its
  /// own file.
  final ColorPaletteFileService? paletteService;

  /// Where the fonts this device was brought are kept — a test that brings
  /// one hands in a library on its own directory.
  final FontLibraryService? fontLibraryService;

  /// The fx plugins this device has installed — null keeps the app's own;
  /// a test that installs one hands in a list on its own directory, which
  /// stays its to let go of.
  final InstalledFxPlugins? fxPlugins;

  /// The company papers this device keeps — null keeps the app's own, as
  /// [fxPlugins] says.
  final SheetFormLibrary? sheetForms;

  /// The fx presets this device keeps — null keeps the app's own, as
  /// [fxPlugins] says.
  final FxPresetLibrary? fxPresets;

  /// The layer colour presets this device keeps — null keeps the app's own,
  /// as [fxPlugins] says.
  final LayerColorPresetLibrary? layerColorPresets;

  /// The inner layer presets this device keeps — null keeps the app's own,
  /// as [fxPlugins] says.
  final CelLayerPresetLibrary? celLayerPresets;

  /// The ways of moving this device keeps — null keeps the app's own, as
  /// [fxPlugins] says.
  final MotionPresetLibrary? motionPresets;

  /// Where the program language is restored from, beside the two services
  /// above. Null reads the saved file outside tests and nothing inside them.
  final AppLanguageSettingsStore? languageSettingsStore;

  /// What this build says at launch ([showLaunchNoticeIfDue]). Null opens
  /// the bundled notice on the saved file outside tests, and nothing inside
  /// them — a test that measures the launch hands one in.
  final LaunchNotice? launchNotice;

  /// Where the usage statistics' answer is restored from (I-70), beside
  /// [languageSettingsStore]: null reads the saved file outside tests and
  /// nothing inside them — where nothing is asked at launch either, as no
  /// notice is shown ([launchNotice]); a test that measures the question
  /// hands one in.
  final UsageStatsStore? usageStatsStore;

  /// Where the usage statistics go. Null sends under the release's App Key,
  /// which no test has — a test that measures what a launch sends hands one
  /// in, with [usageStatsStore].
  final AptabaseClient? usageStatsClient;

  /// The device's battery for the top strip's end ([DeviceBattery.shown],
  /// which the app hands in) — null on a device without one, and in a test
  /// that does not hand one in.
  final ValueListenable<BatteryReading>? battery;

  /// The files the OS opened the app with — its launch arguments, which is
  /// how Windows' 「연결 프로그램」 and a double-click in the Explorer hand a
  /// file over (`open-door-windows-open-with`), and Linux's file managers.
  final List<String> handedAtLaunch;

  /// Whether the app never ran on this machine (`settingsRoomIsEmpty`, read
  /// by `main` before the launch wrote anything) — the launch then opens
  /// the first launch's settings window (I-144).
  final bool firstLaunch;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  // ── the projects open in this window (I-7) ──────────────────────────

  /// The projects open in this window, one tab each — see [OpenProjects].
  late final OpenProjects _projects;

  /// The project on screen. Everything this shell does to 「the project」 —
  /// a key, a save, an undo — it does to this one.
  EditorSessionManager get _session => _projects.active;

  /// What this shell hangs on each open project, by project — see
  /// [_ProjectHooks].
  final Map<EditorSessionManager, _ProjectHooks> _hooks = {};

  /// Sessions closed while their tab was still on screen, waiting for the
  /// frame that takes them off it ([_letGo]) — and, as the window closes,
  /// every one it had open.
  final Set<EditorSessionManager> _goingAway = {};

  /// The project the per-screen objects were last pointed at
  /// ([_followProjectOnScreen]).
  EditorSessionManager? _onScreen;

  /// The run's failed copies — ONE list, handed to every open project
  /// ([EditorSessionManager.failedSaveCopies]).
  final FailedSaveCopies _failedSaveCopies = FailedSaveCopies();

  /// What the last copy put in hand — ONE clipboard for every open project
  /// (I-7, 유저 2026-09-26: 「탭사이에 복사나 붙여넣기 뭐든 가능. 앱 전체에
  /// 하나」).
  final AppClipboard _clipboard = AppClipboard();

  /// The fx plugins this device has installed (I-132) — ONE for every open
  /// project, as the clipboard is: a plugin installed in one tab is in
  /// every tab's Fx list.
  late final InstalledFxPlugins _fxPlugins =
      widget.fxPlugins ?? InstalledFxPlugins();

  /// The company papers this device keeps (I-197) — ONE for every open
  /// project, as [_fxPlugins] is: a paper fitted in one tab is in every
  /// tab's list of papers.
  late final SheetFormLibrary _sheetForms =
      widget.sheetForms ?? SheetFormLibrary();

  /// The fx presets this device keeps (I-224) — ONE for every open project,
  /// as [_sheetForms] is: a preset kept in one tab is in every tab's Fx list.
  late final FxPresetLibrary _fxPresets =
      widget.fxPresets ?? FxPresetLibrary();

  /// The layer colour presets this device keeps — one for every open
  /// project, as [_fxPresets] is.
  late final LayerColorPresetLibrary _layerColorPresets =
      widget.layerColorPresets ?? LayerColorPresetLibrary();

  /// The inner layer presets this device keeps — one for every open
  /// project, as [_fxPresets] is.
  late final CelLayerPresetLibrary _celLayerPresets =
      widget.celLayerPresets ?? CelLayerPresetLibrary();

  /// The ways of moving this device keeps — one for every open project, as
  /// [_fxPresets] is.
  late final MotionPresetLibrary _motionPresets =
      widget.motionPresets ?? MotionPresetLibrary();

  /// The tool a temporary hold sprang from — the app's, beside the tool
  /// ([ToolHoldMemory]).
  final ToolHoldMemory _toolHold = ToolHoldMemory();

  /// The app's settings — ONE for every open project, restored once here
  /// (I-7; see [EditorAppSettings]). FLUTTER_TEST keeps widget tests off the
  /// developer's saved files.
  late final EditorAppSettings _appSettings = EditorAppSettings(
    // Language + accent settings persist app-side (UI-R10 #7 / UI-R22 #5).
    languageSettingsStore:
        widget.languageSettingsStore ??
        _unlessTesting(AppLanguageSettingsStore.new),
    accentSettingsStore: _unlessTesting(AppAccentSettingsStore.new),
    inputSettingsStore: _unlessTesting(AppInputSettingsStore.new),
    saveSettingsStore: _unlessTesting(AppSaveSettingsStore.new),
    memorySettingsStore: _unlessTesting(AppMemorySettingsStore.new),
    gpuSettingsStore: _unlessTesting(AppGpuSettingsStore.new),
    audioSyncSettingsStore: _unlessTesting(AudioSyncSettingsStore.new),
    // R28 #9: the pasteboard color, on the accents' app-state idiom.
    workspaceColorsStore: _unlessTesting(AppWorkspaceColorsStore.new),
    // R11: the UI scale's WRITE half only — it is RESTORED in `main()`
    // before the first frame, because a late restore would lay the window
    // out at 100% and then jump.
    uiScaleStore: _unlessTesting(AppUiScaleStore.new),
    onionSkinSettingsStore: _unlessTesting(AppOnionSkinSettingsStore.new),
    frameGridSettingsStore: _unlessTesting(AppFrameGridSettingsStore.new),
    cameraLookSettingsStore: _unlessTesting(AppCameraLookSettingsStore.new),
    canvasScrollbarSettingsStore: _unlessTesting(
      AppCanvasScrollbarSettingsStore.new,
    ),
    frameCountSettingsStore: _unlessTesting(AppFrameCountSettingsStore.new),
    cameraPathSettingsStore: _unlessTesting(AppCameraPathSettingsStore.new),
    fxPathSettingsStore: _unlessTesting(AppCameraPathSettingsStore.ofFx),
    pixelVerbSettingsStore: _unlessTesting(AppPixelVerbSettingsStore.new),
    sheetLayingSettingsStore: _unlessTesting(AppSheetLayingSettingsStore.new),
    clipImportSettingsStore: _unlessTesting(AppClipImportSettingsStore.new),
    layerColorSettingsStore: _unlessTesting(AppLayerColorSettingsStore.new),
    usageStatsStore: _usageStatsStore,
    usageStatsClient: widget.usageStatsClient,
  )..restore();

  /// Where the usage statistics' answer is kept — restored by the app's
  /// settings, and what the question at launch is asked of
  /// ([_showLaunchWindows]).
  late final UsageStatsStore? _usageStatsStore =
      widget.usageStatsStore ?? _unlessTesting(UsageStatsStore.new);
  final WorkspacePanelsMenuController _panelsMenu =
      WorkspacePanelsMenuController();

  /// The active canvas tool, hoisted here so the tool shortcuts and the
  /// workspace's tool/brush panels drive one notifier. Paint tools keep
  /// per-tool settings memory (R11-④: the brush and the eraser each
  /// remember their own preset/settings). A press brings a tool once the
  /// canvas has landed what its box holds (F-615-Q2).
  late final PaintToolStateNotifier _brushTool = PaintToolStateNotifier(
    handBeforeTheLibrary,
    landsFirst: _selection.landPendingMoveThen,
  );

  /// The transform tool's options, hoisted beside [_brushTool] for the same
  /// reason: a tool shortcut presses a transform MODE (유저 2026-09-13:
  /// 「그냥 변형이 아니라 일반변형에 컨트롤+t로 연결하고 … 자유변형을
  /// 컨트롤+y로」), so the notifier lives where the shortcuts land.
  ///
  /// P3a (it holds which resampler a transform commit runs through): session
  /// state, deliberately NOT a [BrushToolState] field — everything there
  /// other than the tool itself forwards into `BrushShape`, which is what a
  /// saved brush preset serialises, so the bit would follow every preset
  /// around for no reason. Blend is the default: smoothing is what a
  /// transform is expected to do everywhere else in the industry, and the
  /// argmax is the deliberate choice for two-value work.
  final ValueNotifier<TransformToolOptions> _transformOptions = ValueNotifier(
    TransformToolOptions.defaults,
  );

  /// The colour wheel's spare (background) slot; the foreground IS the brush
  /// colour, so it rides [_brushTool] and only the spare needs a home.
  ///
  /// Shell-owned like the tool itself, and for the same reason: the colour
  /// button is on the TOP STRIP, which the shell mounts. It sat in the
  /// workspace while the swatch was the tool rail's bottom control, and
  /// nothing in the workspace reads a colour any more.
  final ValueNotifier<int> _colorWheelBackground = ValueNotifier(0xFFFFFFFF);

  /// When a first launch's settings window has closed — the program language
  /// is picked there ([EditorAppSettings.firstRunPicked]).
  final Completer<void> _firstRunPicked = Completer<void>();

  /// The palettes + recent colours (P4 → I-131), persisted app-side — which
  /// is itself an argument for it living here rather than beside a panel.
  final ValueNotifier<ColorPaletteState> _colorPalette = ValueNotifier(
    ColorPaletteState.starter(AppText.strings.paletteNumbered(1)),
  );
  ColorPaletteFileService? _paletteService;

  void _setColorPalette(ColorPaletteState next) {
    // `withRecentColor` hands back the SAME object when the colour is already
    // the newest, which is the common case: draw two strokes without changing
    // colour and the second has nothing to record. The notifier already knew
    // to stay quiet; the file write did not, so a palette JSON was being
    // written on every stroke commit.
    if (identical(next, _colorPalette.value)) {
      return;
    }
    _colorPalette.value = next;
    unawaited(_paletteService?.save(next));
  }

  /// The workspace's place: what stands in it finds there what is handed
  /// down to it ([PresetShelvesScope]), and so must a key that presses a
  /// row of its bars ([_act]).
  ///
  /// 🔬A key's row was built in this page's own place, over the shelves, so
  /// the key of a preset window threw where the row opened it (12-20).
  final GlobalKey _workspaceKey = GlobalKey(debugLabel: 'workspace');

  /// Where the app keeps each kind of preset a preset file brings
  /// ([PresetShelf]) — the one list of them: a new kind is a line here.
  List<PresetShelf> _presetShelves() => [
    paletteShelf(_colorPalette, _setColorPalette),
    shortcutPresetShelf(_shortcuts),
    sheetFormShelf(_session.sheetForms),
    fxPresetShelf(_session.fxPresets),
    layerColorPresetShelf(_session.layerColorPresets),
    innerLayerPresetShelf(_session.celLayerPresets),
    motionPresetShelf(_session.motionPresets),
    labelWordsShelf(_session.projectSettings),
  ];

  /// The work on screen's 「색 라벨 설정」 — the label list's gear.
  void _openLabelWords() => unawaited(
    showLabelWordsWindow(
      context,
      settings: _session.projectSettings,
      workName: _session.repository.requireProject().name,
      shelves: _presetShelves,
    ),
  );

  /// Recent colours record on COMMITTED work (P4): the colour actually drawn
  /// with, not every wheel drag sample. That is why it hangs off the history
  /// manager rather than off [_brushTool].
  void _recordRecentColor() {
    _setColorPalette(
      _colorPalette.value.withRecentColor(_brushTool.value.color),
    );
  }

  /// The canvas rotate/flip channel (P8): the R/Shift+R/H shortcuts call
  /// in here; the mounted canvas panel binds the viewport handlers.
  final CanvasViewCommands _canvasViewCommands = CanvasViewCommands();

  /// D13: the canvas panel's subtree key — the actuation gate's
  /// navigation hole reads its on-screen rect at event time (pan/zoom
  /// keep working during playback; everything else still stops).
  final GlobalKey _canvasNavigationRegionKey = GlobalKey(
    debugLabel: 'canvas-navigation-region',
  );

  /// The selection channel (P9): Ctrl+D, Enter and Escape call in here.
  /// The WINDOW's; what it shows is the project on screen's
  /// ([CanvasSelectionDocument]).
  final CanvasSelectionCommands _canvasSelectionCommands =
      CanvasSelectionCommands();

  /// The selection the window's verbs reach — the canvas's above, or a
  /// sheet's.
  late final SelectionInHand _selection = SelectionInHand(
    _canvasSelectionCommands,
  );

  /// Each viewer's selection channel, by its tab: where the cut's polygon
  /// trace is tapped out on a page, as the canvas's is on the window's.
  ///
  /// 🗣️F-380 (유저 2026-10-17): 「뷰어패널에서 잘라내기쓸때 개미행렬 라이브가
  /// 안보임. 법 통일해서 보이도록」 — a viewer handed its canvas panel no
  /// channel, so a polygon's taps landed nowhere: no vertex, no band, no
  /// ring, no cut. ⚠️Each its own, not the canvas's: that one shows the
  /// project's selection, and a trace on a page is not the canvas's. Up
  /// here because the window's verbs ask after it ([_traces]).
  final Map<String, CanvasSelectionCommands> _viewerSelections = {
    EditorWorkspace.mediaViewerTabId: CanvasSelectionCommands(),
    EditorWorkspace.mediaViewerSubTabId: CanvasSelectionCommands(),
  };

  /// Every canvas's polygon trace, as 확정, ↶ ↷ and Escape ask after the
  /// one the user is in the middle of.
  late final CanvasTraces _traces = CanvasTraces([
    ..._viewerSelections.values,
  ], inHand: _selection);

  /// The text tool's channel (R9-rest): the keys, a step of history about
  /// to be taken and a project going off screen reach the text the canvas
  /// is holding through here. The WINDOW's, as the selection's is.
  final CelTextCommands _canvasTextCommands = CelTextCommands();

  /// The last drawing action, which 확정 lays down again. Shell-owned
  /// because it outlives a project (유저: 「프로그램을 닫을 때까지」).
  final LastStrokeSlot _lastStroke = LastStrokeSlot();

  /// 확정 — Enter here, and the rail's ↵ and 적용 in the workspace.
  late final ConfirmVerb _confirm = ConfirmVerb(
    selection: _selection,
    traces: _traces,
    text: _canvasTextCommands,
    lastStroke: _lastStroke,
    tool: _brushTool,
    transformOptions: _transformOptions,
    canvasAdjust: () => _session.canvasAdjust,
    landCanvasAdjust: () => landCanvasAdjust(context, _session),
  );

  /// Undo and redo — the keys, the finger taps and a mapped button here,
  /// the rail's ↶ ↷ in the workspace. The census is [_contacts]. Made
  /// for the project on screen ([_followProjectOnScreen]).
  late HistoryVerbs _history;

  /// The ↑/↓ layer-nav channel (UI-R20 #14): the arrows that cross the
  /// frame axis walk the timeline's DISPLAYED layer rows, selection or no
  /// selection (F-86); the workspace binds the handler (it owns the row
  /// filter view state).
  final TimelineLayerNavCommands _timelineLayerNav = TimelineLayerNavCommands();
  final WorkspaceBarCommands _workspaceBar = WorkspaceBarCommands();

  /// The one door (F-282) as the top strip's 「파일 열기」 · 「폴더 열기」
  /// reach it: the workspace binds it, holding what the door hands files to.
  final WorkspaceDoorCommands _workspaceDoor = WorkspaceDoorCommands();

  /// The flip HUD's state (R10 hand-feel): shown while a one-finger flip
  /// is live. Shell-owned like the nav channel above — a live-drag verb
  /// parked in a panel's State is how a release silently fails to land.
  final FlipHudController _flipHud = FlipHudController();

  /// The customizable shortcut bindings (P1): registry defaults + the
  /// user's persisted overrides. Persistence is disabled under
  /// FLUTTER_TEST like the workspace layout.
  late final EditorShortcutBindings _shortcuts = EditorShortcutBindings(
    store: _unlessTesting(ShortcutSettingsStore.new),
  )..sheet = _flipHud;

  /// The brush library as the keys reach it (I-56): the workspace says what
  /// it holds, the bindings make rows of it, and a brush action presses
  /// through it.
  late final BrushLibraryKeys _brushKeys = BrushLibraryKeys()
    ..addListener(_showBrushesToShortcuts);

  /// The panels' own buttons and menus as the keys press them (I-40): each
  /// panel binds what it shows while it is mounted (PanelKeysBinding).
  final PanelKeys _panelKeys = PanelKeys();

  void _showBrushesToShortcuts() => _shortcuts.setBrushActions(
    brushActionsOf(_brushKeys.groups, _brushKeys.presets),
  );

  /// What the brush in hand reads on the engine before its first dab,
  /// once the hand rests from picking it
  /// ([BrushLiveStrokeRasterizer.readyTheReadsOf]) — every surface draws
  /// with the one brush in hand ([_brushTool]).
  void _readyTheReads() => BrushLiveStrokeRasterizer.readyTheReadsOf(
    () => _brushTool.value.toInputSettings(),
  );

  /// The workspace's panels as rows of the shortcut list (I-40) — told
  /// whenever the panels' menu changes, and when the program language does:
  /// a panel's row wears the panel's own name.
  void _showPanelsToShortcuts() =>
      _shortcuts.setPanelActions(panelActionsOf(_panelsMenu.entries));

  /// A language switch builds the shell again: the words read as it is
  /// built — a dock's tab names among them — are the new language's.
  ///
  /// ↩️The key layer built it again: it made the whole editor anew for
  /// every change of the bindings, and a switch renames the panels' rows
  /// ([_showPanelsToShortcuts]) — so did a brush added to the library. The
  /// layer is one widget the export window lays too, and hands its child
  /// through (I-127).
  void _relabel() {
    if (mounted) {
      setState(() {});
    }
  }

  /// The top strip as it is on screen — and as a KEY presses it: a menu
  /// row's action is pressed among this same strip's rows
  /// ([EditorTopStrip.menuRows]), so a key and its row cannot be handed
  /// different things.
  EditorTopStrip _topStrip() => EditorTopStrip(
    projects: _projects,
    onCloseProject: (session) => unawaited(_closeProject(session)),
    panelsMenu: _panelsMenu,
    door: _workspaceDoor,
    keyRoad: _keyRoad,
    brushTool: _brushTool,
    battery: widget.battery,
  );

  /// The keys that are HELD (I-15) — 「이동」 on Space and the eyedropper's
  /// Alt — taken on the same road as every shortcut; see [EditorKeyHolds].
  /// The window's: it follows the stroke of the project on screen.
  late final EditorKeyHolds _keyHolds = EditorKeyHolds(
    bindings: _shortcuts,
    temporaryTool: TemporaryTool.over(_brushTool, memory: _toolHold),
    strokeLive: _session.brushInputActive,
  );

  /// The road every key the shell binds runs down — the shell's layer and a
  /// window that edits over it (the cel export, I-127) lay the same one.
  late final EditorKeyRoad _keyRoad = (
    bindings: _shortcuts,
    onHoldKey: _keyHolds.engage,
    invoke: _invokeAction,
  );

  /// 🚨F-1: THE autosave trigger. The clock's rule (count from the last
  /// snapshot, hold a fire until the pen lifts) lives in the clock rather
  /// than here, because a policy held as fields on a State is a policy
  /// nothing can test.
  ///
  /// ONE clock for every open project (I-7): a tick saves each one that
  /// needs it — autosave is the app's setting, so a tab behind the one on
  /// screen follows it too.
  ///
  /// 🗣️a-restart-save-with-strokes-lost-keeps-the-project-file-Q1 (유저
  /// 2026-12-02): 「화면이 간 뒤에는 자동 저장을 멈춘다」 — once the
  /// screen's device went ([LostScreen]) the clock writes no project file:
  /// the same reset takes the canvas engine's device, and a tick there could
  /// write the picture a stroke landed on into the file, unsaid. The work
  /// goes the loss's question's ways alone ([keepTheWorkOfALostScreen]),
  /// which keep such a project aside. ⛔One fact, not a flag of its own: a
  /// tick reads [LostScreen.hasGone] when it comes due — a fire held for a
  /// stroke as much as one on time.
  late final AutosaveClock _autosaveClock = AutosaveClock(
    onSnapshot: () {
      if (LostScreen.hasGone) {
        return;
      }
      for (final session in _projects.sessions) {
        // A stroke held for its frame is no edit yet: asked first, this
        // finds nothing to save.
        session.standsWithItsPicture.afterWhatCameFirst(
          () => unawaited(_hooks[session]?.autosave.saveNow()),
        );
      }
    },
  );

  /// Whether a contact is down, and every way it learns that one is over.
  final ContactCensus _contacts = ContactCensus();

  /// When the app may say what nobody asked it.
  late final HandAtRest _handAtRest = HandAtRest(
    anyDown: () => _contacts.anyDown,
  );

  /// The sound output every open project keeps, let go while nobody is at
  /// the app.
  late final OutputAtRest _outputAtRest = OutputAtRest(
    inUse: () =>
        _contacts.anyDown ||
        _projects.sessions.any(
          // Any player on the one output: a viewer has no run of its own.
          (session) =>
              session.playbackRig.audioDeviceTransport.output?.isPlaying ??
              false,
        ),
    letGo: () {
      for (final session in _projects.sessions) {
        session.playbackRig.audioDeviceTransport.letGoAtRest();
      }
    },
    openAgain: () {
      for (final session in _projects.sessions) {
        session.playbackRig.audioDeviceTransport.openAhead();
      }
    },
  );

  /// What the hand does, told to the warmer of the project on screen.
  late final WarmerHand _warmerHand = WarmerHand(
    () => _onScreen?.playbackRig.prerenderScheduler,
  );

  /// The system's one cursor, the pointer's that moved last (F-562).
  final OnePointerShowsTheCursor _cursorOwner = OnePointerShowsTheCursor();

  /// PEN-12 #5: the DESKTOP exit gate — the window's close button lands
  /// in the same confirm dialog as the Android back button (the OS asks
  /// the framework before tearing the window down).
  AppLifecycleListener? _lifecycle;

  // NO whole-page session setState: rebuilding the app bar and every dock
  // and panel on every session notify was the editing jank's biggest
  // multiplier. Each panel host subscribes to the session itself; the app
  // bar's undo/redo buttons carry their own ListenableBuilder below.
  //
  // ⚠️The one whole-page rebuild left is a project TAB changing (I-7): the
  // workspace is handed another session, and that is a new screen.
  @override
  void initState() {
    super.initState();
    // PICK-4: the recent-projects list, read once so the File menu has
    // something to show on the first open.
    //
    // Unguarded, unlike the stores below: `RecentProjectsStore` redirects
    // itself to a per-process temp file under FLUTTER_TEST, so a widget test
    // that opens a project gets its own list rather than the developer's.
    // Sync, because the menu reads this while BUILDING.
    AppRecent.projects.value = RecentProjectsStore().load();
    unawaited(_fxPlugins.load());
    unawaited(_sheetForms.load());
    unawaited(_fxPresets.load());
    unawaited(_layerColorPresets.load());
    unawaited(_celLayerPresets.load());
    unawaited(_motionPresets.load());
    // Before anything is made that is named in the program language: on a
    // first launch, that language is picked in the first settings window
    // ([EditorAppSettings.languageDecided]).
    if (widget.firstLaunch) {
      _appSettings.firstRunPicked = _firstRunPicked.future;
    }
    _projects = OpenProjects(
      first: widget.initialProject ?? newUntitledProject(),
      openSession: _openSession,
      letGo: _letGo,
      landsFirst: _selection.landPendingMoveThen,
      languageDecided: _appSettings.languageDecided,
    )..addListener(_followProjectOnScreen);
    // The debug window's census adds up every open project, and sits
    // above every route, where none is in reach.
    DebugWindow.openSessions = () => _projects.sessions;
    DebugWindow.appSettings = _appSettings;
    _pointAtProjectOnScreen();
    widget.onRepositoryCreated?.call(_session.repository);
    unawaited(_shortcuts.restore());
    _panelsMenu.addListener(_showPanelsToShortcuts);
    AppText.settings.addListener(_showPanelsToShortcuts);
    _brushTool.addListener(_readyTheReads);
    _readyTheReads();
    AppText.settings.addListener(_relabel);
    _paletteService =
        widget.paletteService ?? _unlessTesting(ColorPaletteFileService.new);
    // The starter is named as it is made, in the language decided.
    unawaited(
      _appSettings.languageDecided.then((_) async {
        final palette = await _paletteService?.loadOrDefaults(
          starterName: AppText.strings.paletteNumbered(1),
        );
        if (palette != null && mounted) {
          _colorPalette.value = palette;
        }
      }),
    );
    // Apple Pencil double-tap (PEN-5): honor the user's SYSTEM Pencil
    // preference — the switch actions toggle brush↔eraser; the palette/
    // ink-attribute actions stay no-ops for now (no matching surface).
    PencilInteractionService.instance.onPencilTap = (action) {
      switch (action) {
        case PencilTapAction.switchEraser || PencilTapAction.switchPrevious:
          _invokeAction(
            _brushTool.value.tool == CanvasTool.eraser
                ? EditorActionIds.toolBrush
                : EditorActionIds.toolEraser,
          );
        case PencilTapAction.showColorPalette ||
            PencilTapAction.showInkAttributes ||
            PencilTapAction.ignore:
          break;
      }
    };
    // SAVE-1: the autosave clock follows the LIVE policy — on/off and the
    // interval; the settings notifier is the one source.
    _syncAutosaveClock();
    AppSave.settings.addListener(_syncAutosaveClock);
    // The one answer a launch owes the app container: the room of every run
    // that is no longer here goes, whole, now. 유저 확정 2026-09-10 — there
    // is no recovery to hold anything back for, because a room only ever
    // held the cels that had COOLED and handing back part of a drawing is
    // worse than handing back none.
    //
    // ⛔**AND THIS RUN'S OWN ROOM IS NOT BUILT HERE.** It used to be, so a
    // launch that staged nothing still left a locked, empty room behind;
    // `stagedFolder`/`volatileFolder` build it at the first real use
    // instead ([SessionScratch.ensureThisRunsFolder]).
    // What a Save As was still handing over when its run ended comes out
    // of that run's room first — the launch asks about each
    // ([_askAboutLeftSaves]).
    _leftSaves = SessionScratch.takeSavesLeftByRunsThatEnded();
    unawaited(SessionScratch.deleteFoldersOfRunsThatEnded());
    GestureBinding.instance.pointerRouter.addGlobalRoute(_noteUserActivity);
    HardwareKeyboard.instance.addHandler(_warmerHand.heardKey);
    HardwareKeyboard.instance.addHandler(_handAtRest.heardKey);
    HardwareKeyboard.instance.addHandler(_outputAtRest.heardKey);
    for (final (said, hear) in _saidOfTheDevice) {
      said.addListener(hear);
    }
    // Gone before this shell listened — a reset during the launch.
    scheduleMicrotask(_keepTheWorkOfALostScreen);
    // A launch is held from before its first frame. `runApp` builds the
    // tree, then draws it: asked between the two — a microtask of that
    // build — the window is in the first frame. ⛔A post-frame callback
    // opens it a frame late, over an editor shown one frame without it.
    scheduleMicrotask(_waitForTheEngineBehindTheWindow);
    _cursorOwner.listen();
    _lifecycle = AppLifecycleListener(
      onExitRequested: _handleExitRequested,
      onInactive: _letGoOfEverythingPressed,
      // Every way the app can stop being in front of the user, because the
      // platforms disagree about which of these they send and in what
      // order — and on mobile the process may simply never wake up again.
      // F-1: no lifecycle snapshot any more — see the note by
      // [_noteUserActivity]. The exit GATE stays: leaving with unsaved
      // work still asks.
    );
    // The memory warning and coming back to the app — heard HERE since
    // I-7: both are for every open project, and the workspace that used to
    // hear them is the window's, not a project's.
    WidgetsBinding.instance.addObserver(this);
    // What the OS opened the app with goes through the one door, as a drop
    // on the window does — after the first frame, once the workspace that
    // holds the door has bound it ([_openHanded]).
    final handed = widget.handedAtLaunch;
    if (handed.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _openHanded(handedPaths(handed)),
      );
    }
    // And what the platform hands the running app, while this window is
    // here — a second Anicel's files, another app's share ([HandedFiles]).
    HandedFiles.listen(_openHanded);
    // And the photos a window handed over while Android closed the app
    // behind it (I-189) — the app starts again with nothing to answer the
    // window to, so they come in as a launch's files do.
    unawaited(PhotoPicker.lostPhotos().then(_openLostPhotos));
    final launchNotice =
        widget.launchNotice ?? _unlessTesting(LaunchNotice.new);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _showLaunchWindows(launchNotice),
    );
    // I-70: this launch, to the usage statistics (nothing while they are
    // off) — once the saved language is back: the events name it.
    unawaited(
      _appSettings.languageRestored.then(
        (_) => _appSettings.usageStats.reportLaunch(),
      ),
    );
    // 🪦No tool-switch guard, and no hook to announce one.
    //
    // R26 #13 put one here: the transform tool refused to be SELECTED with
    // nothing to transform. 유저 확정 08-13 (피드백 ⑦) moved that refusal
    // onto the edit — "변형툴 선택은 허용으로 하고, 편집하려할때만
    // 거부하도록" — and it refuses quietly there, because a notice per tap
    // on an empty layer is a nag rather than an answer. The gate was also
    // answering for the cel that was active at the moment of the switch,
    // which went stale the instant the user moved to another layer
    // (피드백 ⑥); the live predicate cannot. Nothing installed a guard after
    // that, so the notifier's seam and the notice hook this line wired went
    // too (2026-09-16).
  }

  /// When a window may open over the editor that no hand on it asked for —
  /// a launch's own, a handed file's door — ONE answer for both:
  ///
  /// - the saved language is back ([EditorAppSettings.languageRestored]):
  ///   each is written in the program language as it opens, and the launch
  ///   knocks in the first frame, before the language the app was left in
  ///   has been read (F-170). ↩️A handed file knocked at once: a file
  ///   nothing opens was refused in English under a Japanese list of it
  ///   (서피스 AI 실기 2026-10-23, card open-door-windows-open-with);
  /// - the app is let go ([onceTheAppIsLetGo]): none stands over the window
  ///   it waits for its engine behind
  ///   ([_waitForTheEngineBehindTheWindow]), each after it, in its order.
  ///   🗣️유저 2026-11-11, gpu-canonical-store-Q17 「시작할 때
  ///   뜨는 창도 준비가 끝난 뒤에 띄운다」 · Q18 「열기도 준비가 끝난 뒤에
  ///   시작한다」.
  Future<void> _windowsMayOpen() =>
      Future.wait([_appSettings.languageRestored, onceTheAppIsLetGo()]);

  /// [handed] through the one door, once its windows may open
  /// ([_windowsMayOpen]): the door says what it did in notices, and opens
  /// a project behind a window of its own.
  void _openHanded(FutureOr<List<FolderGrant>> handed) => unawaited(
    _windowsMayOpen().then((_) => _workspaceDoor.openHanded(handed)),
  );

  /// The photos Android handed back at the start of a run
  /// ([PhotoPicker.lostPhotos]), through the one door as handed files go.
  void _openLostPhotos(List<FolderGrant> lost) {
    if (lost.isNotEmpty && mounted) {
      _openHanded(lost);
    }
  }

  /// What a launch opens, one window after the other: on the machine's
  /// first launch its settings ([HomePage.firstLaunch]), then the usage
  /// statistics' question if it was never answered, then this build's
  /// [notice] if it is due — after the first frame, and once they may
  /// ([_windowsMayOpen]).
  ///
  /// 🗣️유저 2026-10-29 (I-144): 「순서를 첫설정창, 사용통계창, 안내창으로
  /// 하자, 안내창이 텍스트가 많아서 지치니까 지치기전에 … 수락하게하려고」.
  /// ↩️08:1x put the question after the notice (「따로 묻는 작은 창」, which
  /// stays its own window).
  ///
  /// ⚠️Each is opened from its store, as `_unlessTesting` hands them out: a
  /// test that hands neither in sees neither, and one that measures the
  /// launch hands its own in.
  void _showLaunchWindows(LaunchNotice? notice) => unawaited(
    _windowsMayOpen().then((_) async {
      try {
        await _askAboutLeftSaves();
        if (widget.firstLaunch && mounted) {
          await showFirstRunSettings(
            context,
            _session,
            paper: PenTrialCanvas(
              brushToolState: _brushTool,
              colorBackground: _colorWheelBackground,
              toolHold: _toolHold,
            ),
          );
        }
      } finally {
        // The language is picked — or no window will pick it, and what
        // waits for it goes on in the one there is.
        _firstRunPicked.complete();
      }
      if (_usageStatsStore != null && mounted) {
        await askUsageStatsIfUnanswered(context, _appSettings.usageStats);
      }
      if (notice != null && mounted) {
        await showLaunchNoticeIfDue(context, notice);
      }
    }),
  );

  /// R9-rest: this device's font library is about to let go of [files].
  /// Every open project that carries one of them — in front or behind —
  /// takes its bytes first ([ProjectFonts.holdBytesOf]): a font registered
  /// with a project stays the project's, whatever the device's list does.
  Future<void> _keepFontFiles(Set<String> files) => Future.wait([
    for (final session in _projects.sessions)
      session.projectFonts.holdBytesOf(files),
  ]);

  /// Makes a session for [project] and hangs this shell's hooks on it — the
  /// one way a project comes to be open ([OpenProjects.open] and
  /// [OpenProjects.prepare] call it).
  EditorSessionManager _openSession(Project project) {
    EngineTileLedger.aProjectOpens();
    late final EditorSessionManager session;
    session = EditorSessionManager(
      initialProject: project,
      appSettings: _appSettings,
      frameworkImageCache: PaintingBinding.instance.imageCache,
      failedSaveCopies: _failedSaveCopies,
      appClipboard: _clipboard,
      fxPlugins: _fxPlugins,
      sheetForms: _sheetForms,
      fxPresets: _fxPresets,
      layerColorPresets: _layerColorPresets,
      celLayerPresets: _celLayerPresets,
      motionPresets: _motionPresets,
      // The library the workspace lists its fonts from, so a project is
      // saved with the files a person sees in that list.
      fontLibrary: widget.fontLibraryService,
      // ONE FILE, ONE WRITER — see [ProjectFile.isOpenElsewhere].
      fileIsOpenElsewhere: (path) {
        final bound = _projects.boundTo(path);
        return bound != null && !identical(bound, session);
      },
      fillANewProject: (project, fill, {required named}) =>
          _projects.fillANewProject(project, fill, named: named),
    );
    _hooks[session] = _ProjectHooks(
      session,
      autosave: ProjectAutosaveService(
        // Stands down while a manual save runs: a tick that started its own
        // write inside one would be a SECOND writer appending to the same
        // archive, which tears the tail both of them are extending — and
        // stands down for a session the user closed WITHOUT saving, so the
        // way down cannot put back what they just threw away.
        isDirty: () =>
            session.projectFile.hasUnsavedChanges &&
            !session.projectFile.autosaveShouldStandDown,
        // 🚨★★★**THE TICK SAVES THE PROJECT FILE — the same writer the Save
        // button uses, minus the window nobody is watching.**
        //
        // 유저 2026-09-07, on being asked what happens to 「저장 안 하고 닫기
        // = 버리기」: 「기존 결정대로 자동저장이 파일갱신. 그게 싫으면 자동
        // 저장 off하면된다고 말했는데 안바꿧나보네」. So the discard rule is
        // not abolished, it is the OFF position of a switch the user owns:
        // autosave on and the file follows the work every n minutes;
        // autosave off and the file changes on an explicit save alone.
        saveProject: (path) => _saveOnTheClock(session, path),
        // Only called once needsProjectFile says a real file exists.
        projectPath: () => session.projectFile.placeToSave!,
        // PEN-12 #8: a NEVER-SAVED project snapshots nowhere — instead of
        // piling files into hidden app-data dirs for a document with no
        // identity yet, the first dirty pass asks the user to pick a real
        // file (OpenToonz-style).
        needsProjectFile: () => session.projectFile.placeToSave == null,
        onUnsavedProject: () => _askForAPlace(session),
        onFailed: (error) => _tellWhatTheClockCouldNotSave(session, error),
      ),
    )..hang(this);
    return session;
  }

  /// Takes this shell's hooks off [session] and lets it go — once nothing
  /// on screen is showing it.
  ///
  /// ⚠️A tab closed while it was ON SCREEN is still the workspace's session
  /// until the rebuild this frame makes, and the workspace takes its own
  /// hooks off in that rebuild: disposing it now would have the workspace
  /// unhook from a disposed session. So it goes after the frame — and after
  /// any save the clock began before the tab closed ([ProjectFile
  /// .saveSettled]). A window that is closing lets every one go the same
  /// way ([dispose]).
  void _letGo(EditorSessionManager session) {
    _hooks.remove(session)?.unhang(this);
    if (!mounted) {
      session.dispose();
      return;
    }
    _goingAway.add(session);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await session.projectFile.saveSettled;
      if (_goingAway.remove(session)) {
        session.dispose();
        // The row, the frame that showed it and the shell's hooks let go of
        // it before this: what the VM collects now takes its cels' tiles
        // (🗣️F-627-Q4 — [VmLowMemory] has the answer and why). Asked at a
        // tab's close, not in a session's teardown — a session is made and
        // let go of where no tab closes too.
        unawaited(VmLowMemory.tell());
      }
    });
  }

  /// Points what the shell keeps for the project ON SCREEN at the one that
  /// is there now — and rebuilds, because the workspace and the strip show
  /// it.
  ///
  /// 🚨Before it points anything, the canvas LANDS what it was holding in
  /// the project going behind: a lift or an open box is that project's, and
  /// once the selection shows the next project's document a landing would
  /// write its region there. The same move an undo makes first (R16-①).
  void _followProjectOnScreen() {
    // Rebuilt either way: a tab added behind, or one closed, changes the
    // row even when the project on screen stays.
    final changed = _pointAtProjectOnScreen();
    setState(() {});
    if (changed) {
      // What waited for this project to be on screen says itself now.
      _hooks[_session]?.sayWhatWaited(this);
      unawaited(_warnIfProjectFileVanished(_session));
    }
  }

  /// [_followProjectOnScreen]'s pointing, without the rebuild — the first
  /// project is pointed at before there is anything to rebuild. Whether
  /// the project on screen changed.
  bool _pointAtProjectOnScreen() {
    final session = _session;
    if (identical(session, _onScreen)) {
      return false;
    }
    if (_onScreen != null) {
      _selection.confirmPendingMove();
      // R9-rest: and a text in hand lands on the project it was set in.
      _canvasTextCommands.landNow();
    }
    _onScreen = session;
    _canvasSelectionCommands.document = session.canvasSelection;
    _history = HistoryVerbs(
      selection: _selection,
      traces: _traces,
      text: _canvasTextCommands,
      session: session,
      contactIsDown: () => _contacts.anyAtWork,
      behindTheWaitWindow: (behind, step) =>
          stepBehindTheWaitWindow(context, behind, step),
      pastAnUnreadPicture: (take, {required undo}) => takePastAnUnreadPicture(
        context,
        take,
        unread: session.unreadPictures,
        pastAGoneStep: wayToLetStepsGo(
          undo: undo,
          letGo: () => session.historyManager.letGoOfWhatIsLeft(undo: undo),
        ),
      ),
    );
    _keyHolds.strokeLive = session.brushInputActive;
    return true;
  }

  /// PEN-12 #8: [session], never saved, asked where it is to go — on its
  /// own canvas (`NeverSavedPill`), on screen or behind another, and once
  /// the hand rests ([HandAtRest]): a tick held for a stroke comes due at
  /// its lift, and the next stroke may begin where the pill comes up.
  void _askForAPlace(EditorSessionManager session) =>
      _handAtRest.say(session.projectFile.askForAPlace);

  /// A notice or a question about [session] that no press asked for — the
  /// clock's: once the hand rests ([HandAtRest]), and [session] is on
  /// screen ([_sayOnScreen]).
  void _sayAbout(EditorSessionManager session, Future<void> Function() say) =>
      _handAtRest.say(() => _sayOnScreen(session, say));

  /// A notice or a question about [session], with [session] on screen.
  ///
  /// 🚨★★★A PROJECT SPEAKS WHEN IT IS ON SCREEN (I-7). A tab behind the one
  /// in front can fail a save on the clock, finish a take, lose its file —
  /// and a window about it over another project's canvas would leave the
  /// person guessing which one it means. So it waits for its tab, and is
  /// said the moment that tab is shown ([_followProjectOnScreen]).
  void _sayOnScreen(EditorSessionManager session, Future<void> Function() say) {
    if (!mounted) {
      return;
    }
    if (identical(session, _session)) {
      unawaited(say());
      return;
    }
    _hooks[session]?.waiting.add(say);
  }

  void _showVoiceRecordingNotice(EditorSessionManager session) {
    final message = session.voiceRecording.voiceRecordingNotice.value;
    if (message == null) {
      return;
    }
    _sayOnScreen(
      session,
      () => showAppNotice(
        context,
        title: AppText.strings.commonNotice,
        message: message,
      ),
    );
  }

  /// SAVE-1: follows the live policy. F-1 made the CLOCK the only trigger,
  /// so the policy is one number — [_autosaveClock] gets the interval (or
  /// stands down on null) and that is the whole sync.
  ///
  /// ⛔Each project's service is made ONCE, with the project
  /// ([_openSession]), and never rebuilt here: nothing in it is
  /// settings-derived (five closures reading live session state), and this
  /// listener fires on ANY settings change — a rebuild here dropped the
  /// in-flight `_writing` guard with it, so a tick mid-write plus a
  /// recordings-folder pick equalled two concurrent writers racing for the
  /// same archive.
  void _syncAutosaveClock() {
    final settings = AppSave.settings.value;
    final minutes = settings.periodicSnapshotMinutes;
    _autosaveClock.configure(
      interval: minutes == null ? null : Duration(minutes: minutes),
    );
  }

  /// ⛔F-1 (유저 2026-08-26): the LIFECYCLE snapshot is gone — 「앱 떠날때,
  /// 손 멈출때 스냅샷 기능 삭제. 심플하게 명시적저장 / n분주기 자동저장만
  /// 남김」.
  ///
  /// It used to fire on inactive/hidden/paused/detach and was the cheapest
  /// trigger by a distance (nobody is drawing on the way out). ⚠️On mobile
  /// it was also the ONLY warning the OS gives before it stops the
  /// process, so what an OS kill now costs is the work since the last
  /// tick. That is the price of 「심플하게」 and it was taken knowingly;
  /// it is written here rather than in a commit message so the next reader
  /// finds it where the hole is.
  ///
  /// ⛔Do not quietly put it back. If it should return it returns as the
  /// user's call, not as a fix for a bug report that is really this.

  /// Any pointer activity — the clock only wants to know about the PEN;
  /// the warmer of the project on screen, about every hand ([WarmerHand]).
  ///
  /// Watched through the global pointer route rather than a [Listener]
  /// wrapped around the app: a global route OBSERVES events without
  /// joining hit testing, so nothing about how input reaches the canvas
  /// changes. This repo cares about that path more than most.
  void _noteUserActivity(PointerEvent event) {
    if (event is PointerDownEvent) {
      PressAftermath.pressed();
    }
    _contacts.note(event);
    _autosaveClock.noteActivity(strokeInFlight: _contacts.anyDown);
    _warmerHand.heard(event, down: _contacts.anyDown);
    _handAtRest.heard();
    _outputAtRest.heard();
    // What the undo door will be told is down, where a screenshot can read
    // it (F-232). ⛔Built only while the inspector is shown: this runs on
    // every pointer event, a stroke's moves included.
    if (InputInspector.visible.value) {
      InputInspector.pin('census', 'census ${_contacts.held}');
    }
  }

  /// The window lost the OS's focus — a notification took it, another app
  /// came forward. Whatever is PRESSED in it will be let go somewhere else,
  /// where this window never hears it: a pen lifted over the other window,
  /// a key released in it. So what is pressed here lets go NOW — a pointer
  /// still down is cancelled (a stroke in flight ends the way a cancelled
  /// one does), and every held key's hold ends.
  ///
  /// 🗣️F-232 (유저 2026-09-30): 「클로드 통해서 오는 윈도우 알림이 발생하면
  /// 언두가 안먹기시작하는거같음 … 그상태에서 환경설정창 열어도 언두
  /// 되기시작」. Measured: a pen down when the window loses focus, whose
  /// lift never comes back, leaves a stroke in flight for good — and a
  /// stroke in flight refuses every undo (I-41's walk) and holds the
  /// autosave clock ([_noteUserActivity]).
  ///
  /// ⛔Not the lifecycle SNAPSHOT that F-1 took out (above): nothing is
  /// saved here. It only lets go of input.
  void _letGoOfEverythingPressed() {
    _contacts.letGoOfEverything();
    _keyHolds.letGoOfEverything();
  }

  /// The OS says memory is tight: EVERY open project stands its caches
  /// down — hot cels halve and cool, playback re-runs its budget — the tabs
  /// behind the one on screen as much as it (I-7) — until the app next
  /// comes back to the front ([didChangeAppLifecycleState], F-504).
  @override
  void didHaveMemoryPressure() {
    for (final session in _projects.sessions) {
      session.respondToMemoryPressure();
    }
    // The drawing engines are the process's, not a project's: the
    // scratch buffers, and the GPU ledger's pages nobody holds, hear the
    // warning here too.
    DrawingEngines.respondToMemoryPressure();
  }

  /// 🚨★★★**COMING BACK IS WHEN THE FILE MAY HAVE GONE.**
  ///
  /// 유저 2026-08-31, having lost 94 cels: 「이 문제 발생시 **해결법이
  /// 없기때문**」. A save turns every clean cel into a ref into the project
  /// file and drops its cold blob, so deleting that file — in Explorer, in
  /// the Files app, in Drive — takes those pixels with it. The app only
  /// found out at the next save, by which time the recycle bin had usually
  /// been emptied and the person had done an hour of work on a project
  /// that could no longer be written whole.
  ///
  /// What CAN be recovered is the FILE, and only while it is still in a
  /// trash somewhere — which is exactly the window this notice exists to
  /// open. ⚠️It no longer says the bytes are unrecoverable, because since
  /// the session started holding the file open that depends on the
  /// platform: on POSIX an `unlink` leaves our handle readable and a save
  /// carries those cels into a new file, on Windows the file can only
  /// vanish while nothing is held and then it does lose them. The app
  /// reports the MEASURED answer after a save instead, by count.
  ///
  /// 🚨This notice is HALF the answer. It opens the restore window; the
  /// other half is [ensureUnsavedWorkSettled] refusing to let the session
  /// close in silence, because closing the app is when a POSIX session's
  /// last descriptor on those bytes goes.
  ///
  /// The observer was already here for memory pressure; resuming is the
  /// moment a person comes back from the file manager they just used. With
  /// a project per tab (I-7) it asks for the project on SCREEN — a tab
  /// behind it is asked when it is shown, which is when its person comes
  /// back to it.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        // F-504: in front again, no memory warning stands — every open
        // project's caches are at the allowance once more
        // ([MemoryPressureBudget.liftEveryWarning]), and its warmer looks
        // again in the room that came back.
        MemoryPressureBudget.liftEveryWarning();
        for (final session in _projects.sessions) {
          session.playbackLineMoved();
        }
        unawaited(_warnIfProjectFileVanished(_session));
        // I-70: a day the app is in front on is a day it was used — a run
        // that crossed midnight UTC, or a send that failed earlier today.
        unawaited(_appSettings.usageStats.reportResume());
      // ⚖️INACTIVE IS STILL IN FRONT for the hourly `in_use` (2026-10-29,
      // this lane): what stops it is what 관제 relayed — 「paused / hidden /
      // minimized」 — and inactive is a desktop window whenever another one
      // has the focus (the reference beside the canvas), and every return
      // passes through it on the way to resumed.
      case AppLifecycleState.hidden ||
          AppLifecycleState.paused ||
          AppLifecycleState.detached:
        unawaited(_appSettings.usageStats.reportAway());
      // Another window has the front — where the picture of the last copy
      // may be asked for ([OutgoingCopy]).
      case AppLifecycleState.inactive:
        unawaited(_clipboard.outgoing.putOut());
    }
  }

  /// Said ONCE per disappearance, not once per resume: a person who has
  /// read it and chosen to carry on must not be asked again every time
  /// they alt-tab.
  Future<void> _warnIfProjectFileVanished(EditorSessionManager session) async {
    final vanished = await session.projectFile.hasVanishedByNow();
    // Asked for after the disk has answered: its tab may have closed.
    final hooks = _hooks[session];
    if (hooks == null) {
      return;
    }
    if (!vanished) {
      // Back again — restored from a trash, or re-synced. The next
      // disappearance is worth saying out loud too.
      hooks.toldProjectFileVanished = false;
      return;
    }
    if (hooks.toldProjectFileVanished || !mounted) {
      return;
    }
    hooks.toldProjectFileVanished = true;
    await showAppNotice(
      context,
      windowKey: const ValueKey<String>('project-file-vanished-notice'),
      title: AppText.strings.commonNotice,
      message: AppText.strings.projectFileVanished,
    );
  }

  /// What is said of the screen, the graphics device and the engine, and
  /// what this shell does of each — heard while it stands.
  late final List<(Listenable, VoidCallback)> _saidOfTheDevice = [
    (EngineRefusals.told, _sayWhatTheEngineRefused),
    (EngineRefusals.openedAnother, _sayTheDeviceStartedAgain),
    (LostScreen.went, _keepTheWorkOfALostScreen),
    (RasterWatch.stood, _noteTheRasterStood),
    (ScreenCanary.notSaid, _noteThePixelNotSaid),
    (LostScreen.stoodAgain, _noteTheScreenStoodAgain),
    (BakedWords.instance.bakedAgain, _noteTheWordsBakedAgain),
    (appEngineGetsReady, _waitForTheEngineBehindTheWindow),
  ];

  /// A job the graphics device refused, said in the common window — once a
  /// cause ([EngineRefusals]), over whichever project is on screen: the
  /// device is every project's.
  ///
  /// 🗣️gpu-canonical-store-Q14 (유저 2026-11-11): 「공통 알림 창으로 한 번
  /// 알린다」 · 「획이 사라진 경우와 캔버스가 멈춘 경우 둘 다 같은 창이다」.
  void _sayWhatTheEngineRefused() {
    if (LostScreen.hasGone) {
      return;
    }
    final at = EngineRefusals.toldAt;
    unawaited(
      showAppNotice(
        context,
        windowKey: const ValueKey<String>('gpu-refused-notice'),
        title: AppText.strings.commonNotice,
        message: switch (EngineRefusals.toldOf) {
          RefusalTold.aJob => AppText.strings.gpuRefusedNotice,
          RefusalTold.tooLarge => AppText.strings.gpuTooLargeNotice,
        },
        details: [
          if (at != null)
            NoticeDetails(
              [
                refusedPlaceLine(
                  at.of,
                  from: at.frame,
                  to: at.frame,
                  framePlace: _session.framePlaceLabel,
                ),
              ],
              heading: AppText.strings.refusedFrameHeading,
              open: true,
            ),
        ],
      ),
    );
  }

  /// 🗣️a-lost-gpu-leaves-the-window-unpainted-Q1 (유저 2026-11-16): 「윈도
  /// 창으로 알리고 저장하고 다시 시작할지 묻는다」 — once the screen's own
  /// device went ([LostScreen]), Windows' window asks, and saves and starts
  /// Anicel again on its answer ([keepTheWorkOfALostScreen]).
  ///
  /// ⛔And the engine's two notices are not said meanwhile
  /// ([_sayWhatTheEngineRefused], [_sayTheDeviceStartedAgain]). The same
  /// reset takes the canvas engine's device, and they would come up as
  /// Windows' windows over that question — one saying 「you can go on
  /// working」 of a screen that draws no more. Q1's window is the one the
  /// user chose for this loss.
  void _keepTheWorkOfALostScreen() {
    if (!LostScreen.hasGone || !mounted || _keepsTheWorkOfALostScreen) {
      return;
    }
    // H63: what the app was doing, before the save changes it.
    LostScreenEvidence.noteOnce(_projects.active);
    _keepsTheWorkOfALostScreen = true;
    unawaited(
      keepTheWorkOfALostScreen(
        context,
        () => _projects.sessions,
      ).whenComplete(() => _keepsTheWorkOfALostScreen = false),
    );
  }

  /// H63: the thread that draws the screen stood ([RasterWatch]) — what
  /// the app was doing is written, and nothing is asked
  /// ([LostScreenEvidence.noteTheRasterStoodOnce]).
  void _noteTheRasterStood() =>
      LostScreenEvidence.noteTheRasterStoodOnce(_projects.active);

  /// And so is a pixel the screen's context did not say back
  /// ([ScreenCanary], [LostScreenEvidence.noteThePixelNotSaidOnce]).
  void _noteThePixelNotSaid() =>
      LostScreenEvidence.noteThePixelNotSaidOnce(_projects.active);

  /// And so is a screen that stood again in a context made anew
  /// ([LostScreen.stoodAgain], [LostScreenEvidence.noteTheScreenStoodAgainOnce])
  /// — nothing is asked: the screen goes on (step two of board
  /// a-real-gpu-reset-went-unheard-on-the-main-pc). ⚠️What the GPU held
  /// before it, the app's own images among it, is not made again here yet
  /// (that card, 11-23 17:44): this is the step that shows whether the
  /// engine stands again in the app at all.
  void _noteTheScreenStoodAgain() =>
      LostScreenEvidence.noteTheScreenStoodAgainOnce(_projects.active);

  /// And so are its words, once they were baked again in the context made
  /// anew ([BakedWords.bakedAgain],
  /// [LostScreenEvidence.noteTheWordsBakedAgainOnce]).
  void _noteTheWordsBakedAgain() =>
      LostScreenEvidence.noteTheWordsBakedAgainOnce();

  /// Whether the question stands now: asked once a loss — heard by the
  /// listener, or found by the launch's own look — and again at the app
  /// window's X once it was taken down ([_handleExitRequested]).
  bool _keepsTheWorkOfALostScreen = false;

  /// The graphics device started again and the app stands on another
  /// engine: said in the common window, with why the device went as far as
  /// anything says ([EngineRefusals.openedAnother], told once the wait
  /// window is down — [gpuStartedAgainMessage]).
  ///
  /// 🗣️유저 2026-11-11 (a-lost-gpu-device-keeps-the-unsaved-tiles-Q1):
  /// 「그래픽 장치가 다시 시작되었다고 알린다」 · 「그래픽장치가 왜
  /// 다시시작되었는지는 알수있게」.
  void _sayTheDeviceStartedAgain() {
    if (LostScreen.hasGone) {
      return;
    }
    unawaited(
      showAppNotice(
        context,
        windowKey: const ValueKey<String>('gpu-started-again-notice'),
        title: AppText.strings.commonNotice,
        message: gpuStartedAgainMessage(
          AppText.strings,
          EngineRefusals.wentBy,
        ),
      ),
    );
  }

  /// The app behind its one wait window while it gets its engine ready
  /// ([appEngineGetsReady]), as it is behind it for an open or a save: the
  /// window takes every pointer and key of the editor under it, and goes
  /// the moment the app is let go.
  ///
  /// 🗣️유저 2026-11-11 (채팅, 관제 13:49 전달): 「준비안된화면, 캔버스든
  /// 타임라인이든 구분안두고 그냥 여는중? 뭐 그런 로딩 안내창있잖아. 그거
  /// 공용창 띄워서 입력 막게하는게 베스트라고생각해」 — the window says what
  /// gpu-canonical-store-Q15 asked a ring to (「그때까지 고리」 · 「모든 조작
  /// 막음」). ↩️For the hours between, a ring of the editor's own stood at
  /// the window's middle (gpu-canonical-store-Q16: 「창 한가운데 하나」) over
  /// an editor that turned its keys and pointers back itself.
  ///
  /// ⛔What no window takes — the pencil's double tap, which comes by no
  /// route — is turned back at the funnel ([_invokeAction]).
  void _waitForTheEngineBehindTheWindow() {
    if (!appEngineGetsReady.value) {
      return;
    }
    unawaited(
      runWithAppProgress<void>(
        context: context,
        title: AppText.strings.launchStageApp,
        runningLabel: AppText.strings.launchProgressRunning,
        windowKey: const ValueKey<String>('launch-progress-dialog'),
        task: (_) => onceTheAppIsLetGo(),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    DebugWindow.openSessions = null;
    DebugWindow.appSettings = null;
    // The pan flag is app-wide: a shell that goes away must not keep it.
    _keyHolds.dispose();
    PencilInteractionService.instance.onPencilTap = null;
    HandedFiles.listen(null);
    AppSave.settings.removeListener(_syncAutosaveClock);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_noteUserActivity);
    HardwareKeyboard.instance.removeHandler(_warmerHand.heardKey);
    HardwareKeyboard.instance.removeHandler(_handAtRest.heardKey);
    HardwareKeyboard.instance.removeHandler(_outputAtRest.heardKey);
    for (final (said, hear) in _saidOfTheDevice) {
      said.removeListener(hear);
    }
    _cursorOwner.dispose();
    _autosaveClock.dispose();
    _handAtRest.dispose();
    _outputAtRest.dispose();
    _lifecycle?.dispose();
    // Every open project goes with the window — AFTER the frame, as a
    // closed tab's does ([_letGo]): the canvas lands a box left open as it
    // unmounts, a frame later, and that landing writes to the project's
    // history (a-box-left-open-lands-after-its-history-is-gone).
    // ↩️They were let go here at once, any closed one still waiting
    // included, on the reading that no frame was coming. But a window's
    // tree goes down INSIDE a frame, and what its widgets defer runs at
    // that frame's end — the landing did, on a history already gone.
    _projects
      ..removeListener(_followProjectOnScreen)
      ..dispose();
    _appSettings.dispose();
    _letGoOfOwnShelves();
    _panelsMenu.removeListener(_showPanelsToShortcuts);
    _panelsMenu.dispose();
    _brushTool.dispose();
    _transformOptions.dispose();
    _lastStroke.dispose();
    _colorWheelBackground.dispose();
    _colorPalette.dispose();
    AppText.settings.removeListener(_showPanelsToShortcuts);
    AppText.settings.removeListener(_relabel);
    _brushKeys.dispose();
    _shortcuts.dispose();
    _flipHud.dispose();
    super.dispose();
  }

  /// The device's libraries this shell made itself: one handed to it is its
  /// giver's.
  void _letGoOfOwnShelves() {
    if (widget.fxPlugins == null) {
      _fxPlugins.dispose();
    }
    if (widget.sheetForms == null) {
      _sheetForms.dispose();
    }
    if (widget.fxPresets == null) {
      _fxPresets.dispose();
    }
    if (widget.layerColorPresets == null) {
      _layerColorPresets.dispose();
    }
    if (widget.celLayerPresets == null) {
      _celLayerPresets.dispose();
    }
    if (widget.motionPresets == null) {
      _motionPresets.dispose();
    }
  }

  /// Dispatches one registry action — the single funnel every shortcut
  /// lands in (menu items call the same session APIs directly).
  /// 🚨T28-c's consuming half for BOUND actuations. Returns true when the
  /// actuation's whole job was to stop playback.
  ///
  /// ⛔It stops here rather than at each action, and there is exactly one
  /// exception it does NOT need: the playback toggle. Stopping is what that
  /// key was going to do anyway, so being consumed and being obeyed look the
  /// same from the outside.
  ///
  /// ⚠️It asks the SAME object the gate asks — 「누가 재생 중인가」 has one
  /// answer or the two halves of one law disagree: a bound key would walk a
  /// frame while the media viewer was still running its own timer.
  bool _consumedByPlayback() {
    final transports = _session.playbackRig.transports;
    if (!transports.value) {
      return false;
    }
    transports.stopAll();
    return true;
  }

  void _invokeAction(String actionId) {
    // 🗣️gpu-canonical-store-Q15 (유저 2026-11-11): 「모든 조작 막음」 — what
    // runs into the funnel past the window the app waits behind
    // ([_waitForTheEngineBehindTheWindow]), which takes the editor's keys
    // and pointers — the pencil's double tap comes by no route — is turned
    // back while the app gets its engine ready, by the fact the window is
    // up for.
    if (appEngineGetsReady.value) {
      return;
    }
    // 🚨T28-c — 「재생 중 첫 작동은 정지이고, **정지일 뿐이다**」.
    //
    // This funnel is where every BOUND actuation arrives: key bindings and
    // multi-finger touch shortcuts both come through here, so one check
    // covers both and no action needs to know about playback. The pointer
    // half is [PlaybackActuationGate]'s `AbsorbPointer`; between them, the
    // first actuation of any kind stops and does nothing else.
    //
    // ⚠️A bound KEY pressed during playback never gets here any more: the
    // gate's own `Focus` node eats it on the way up (2026-09-08). This
    // guard covers every OTHER entrance to the funnel — a control the D13
    // hole let through, a menu item — where the law is the same and the
    // gate has not already answered.
    // 🪦It used to be the key half too, and could not be: the gate's
    // `HardwareKeyboard` handler stops playback BEFORE focus dispatch, so
    // the question below was already answered 「아니오」 by the time a key
    // arrived. The comment here named a `_consumedActuation` that never
    // existed.
    // 🚨R6q3: a view ZOOM passes while the canvas run plays — the funnel half
    // of the pass-through the gate's key half makes, through the SAME
    // predicate, so a zoom key and a bound touch gesture answer alike.
    final definition = _shortcuts.definitionFor(actionId);
    final zoomPasses = viewZoomPassesPlayback(
      zoomsView: definition?.zoomsView ?? false,
      canvasRun: _session.playbackRig.playback,
    );
    if (!zoomPasses && _consumedByPlayback()) {
      return;
    }
    _actInTurn(actionId, definition);
  }

  /// 🗣️Q6 = turn (the-standing-canvas-composes-a-frame-twice-before-its-
  /// picture, 유저 2026-11-18 「차례를 기다린다」): what a key does, it does
  /// in its turn — pressed while a move waits for its frame, once the move
  /// lands, on the frame it lands on, after the steps pressed before it; a
  /// key held is not lined up (Q4 = 1). A step on the sheet leaves the line
  /// with a pen that comes down after it, and nothing else does
  /// ([StandsWithItsPicture.inTurn]). What [_invokeAction] asks before this
  /// answers the press itself: the window the app waits behind, and a run
  /// it stops.
  ///
  /// ⚠️A SAVE's turn waits for no picture, and no press or move after it
  /// takes it out of the line: what it writes stands nowhere, and one that
  /// was dropped says so to nobody (card a-save-leaves-out-strokes-still-
  /// held-and-says-nothing, 2026-12-26).
  void _actInTurn(String actionId, EditorActionDefinition? definition) {
    final moves = _session.standsWithItsPicture;
    void act() {
      if (mounted) {
        _act(actionId, definition);
      }
    }

    switch (actionId) {
      case EditorActionIds.fileSave || EditorActionIds.fileSaveAs:
        moves.afterWhatCameFirst(act);
      default:
        moves.inTurn(
          act,
          repeated: EditorShortcutManager.actsForARepeat,
          stays: definition?.sheetMove == null,
        );
    }
  }

  /// What [actionId] does, in its turn ([_invokeAction]) — asked of the
  /// media pool first: what it picked is what the hand selected last, since
  /// a press elsewhere, and a key that acts there, lets go of it.
  void _act(String actionId, EditorActionDefinition? definition) {
    if (!poolTakesKey(_session.mediaPoolPicks, actionId)) {
      actPastThePool(
        _session,
        actionId,
        () => _actOnThePanels(actionId, definition),
      );
    }
  }

  /// What [actionId] does where the pool did not take it ([_act]).
  void _actOnThePanels(String actionId, EditorActionDefinition? definition) {
    // 🗣️I-19 (유저 2026-09-13): 「툴 자체에 설정할수도있고 툴 내부의 세부툴도
    // 설정가능하게」 — a tool action presses what its rail button or tile
    // presses, through the one [pressTool]; a colour edit action runs its
    // row's verb behind the gate that row opens behind.
    if (definition?.toolPress case final press?) {
      pressTool(
        press,
        tool: _brushTool,
        transform: _transformOptions,
      );
      return;
    }
    // 🗣️I-56 (유저 2026-10-01): 「브러시 그룹이나 브러시에도 단축키」 — a brush
    // action presses what the brush's row or the group's tab does.
    if (definition?.brushPress case final press?) {
      _brushKeys.press(press);
      return;
    }
    // 🗣️I-40 (유저 2026-09-18): 「버튼 전수감사해서 숏컷리스트에 등록.
    // 타임라인 버튼같은거나. 설정의 패널 열기 닫기같은거든 뭐든 모든 버튼」 —
    // a row of a menu is pressed AS the row: built the way its menu builds
    // it, and pressed only where the menu would let it be. The rows are the
    // top strip's, the timeline bar's and the rail legend's — the bar's and
    // the legend's those of the panel being worked in, as every key on them
    // speaks to it. ↩️And a panel's own menu, the brush library's ⋯, until
    // F-580 took its rows off the shortcut list.
    if (definition?.menuRow ?? false) {
      pressFlyoutRow([
        ..._topStrip().menuRows(context),
        if (_workspaceKey.currentContext case final place?)
          ...TimelineBarMenus(
            session: _session,
            panel: _workingPanel,
          ).rows(place),
        // The rail legend's, as that panel's header opens them — counted
        // on the rows it shows (RailLegends).
        ..._session.railLegends.rowsOf(_session.workingPanel),
      ], actionId);
      return;
    }
    // …and a button of a panel is pressed AS the button: the callback it
    // holds, on a panel a key reaches.
    if (definition?.panelButton ?? false) {
      _panelKeys.press(actionId, _brushTool.value.tool);
      return;
    }
    // 🗣️I-31: a blend action picks what the strip's blend chooser picks, and
    // only where that chooser can — a tool that composites nothing keeps the
    // brush's blend untouched, and the eraser stays the erase blend.
    if (definition?.blendMode case final mode?) {
      final state = _brushTool.value;
      if (state.blendIsAChoice) {
        _brushTool.value = state.withActiveBlendMode(mode);
      }
      return;
    }
    switch (actionId) {
      // 🗣️F-241 (유저 2026-09-29): 「이전/다음 프레임, 이전/다음 블록, 위/아래
      // 레이어 이렇게 개편」 — the six moves are MEANINGS. Which way the
      // sheet runs is answered before they get here: a key arrives already
      // turned to the timeline's reading (`SheetTurnedActivator`), and so
      // does the canvas flip (`CanvasViewportGestureLayer._updateFlip`) —
      // both through `FlipHudController.timelineArrowFor`.
      // ↩️Four direction actions (F-28's Ctrl+arrows) and a walker here
      // resolved the axis for them; 「이전프레임이랑 왼쪽으로 한걸음이랑
      // 똑같은데 … 싹 삭제」.
      //
      // R5: and the rails bring it back into view. These are the moves that
      // happen WITHOUT a pointer, so they are the ones that could walk the
      // selection off screen (user, 2026-08-09).
      case EditorActionIds.brushSizeUp:
        _stepBrushSize(1);
      case EditorActionIds.brushSizeDown:
        _stepBrushSize(-1);
      case EditorActionIds.framePrevious:
        _stepThePlayhead(_session.frameVerbs.selectPreviousFrame);
      case EditorActionIds.frameNext:
        _stepThePlayhead(_session.frameVerbs.selectNextFrame);
      // ↩️With a live canvas selection the arrows used to NUDGE it instead —
      // PS arbitration (R16-③). 유저 2026-09-12: 「선택툴 선택한채로
      // 화살표키누르면 그림 이동되는데 왜 멋대로 넣은거지? 기능부터 잔존코드
      // 싹 삭제」 (F-86).
      case EditorActionIds.drawingPrevious:
        _stepThePlayhead(() => _session.frameVerbs.flipRow(forward: false));
      case EditorActionIds.drawingNext:
        _stepThePlayhead(() => _session.frameVerbs.flipRow(forward: true));
      // 🗣️F-261: the transport's buttons, pressed by key on the panel being
      // worked in — the panel the flip follows (유저 2026-10-02: 「콘티패널에
      // 포커스있으면 플립이 콘티패널기준 작동 … 그거랑 동일하게 법 통일해서
      // 재생」). ↩️The play key played the active cut whichever panel it was.
      //
      // 🚨T28: play or stop, and nothing in between — the button's own press.
      // (A middle branch used to resume a paused transport — a state that no
      // longer exists.) Its STOP half is never reached from here: the gate
      // every bound actuation passes first (T28-c, [_consumedByPlayback])
      // has already stopped a running transport, so a key only ever plays —
      // the mutation campaign found that arm unreachable.
      case EditorActionIds.playbackToggle:
        final transport = panelTransportFor(_session.workingPanel, _session);
        playOrStop(
          _session.playbackRig.playback,
          scope: transport.scope,
          startFrame: transport.startFrame,
          selected: transport.selected,
        );
      case EditorActionIds.playbackToStart:
        final transport = panelTransportFor(_session.workingPanel, _session);
        skipToStart(
          _session.playbackRig.playback,
          scope: transport.scope,
          onSkipToStart: transport.skipToStart,
        );
      case EditorActionIds.playbackLoopToggle:
        toggleLoop(_session.playbackRig.playback);
      case EditorActionIds.voiceRecordToggle:
        unawaited(toggleVoiceRecordingWithFeedback(context, _session));
      case EditorActionIds.undo:
        _history.undo();
      case EditorActionIds.redo:
        _history.redo();
      case EditorActionIds.onionSkinToggle:
        _session.onionSkin.toggleOnionSkin();
      case EditorActionIds.cameraViewToggle:
        _session.cameraViewMode.toggle();
      case EditorActionIds.regionFold:
        _panelsMenu.toggleRegionFolded();
      // The film verbs, pressed by key — each through the button it names on
      // the panel being worked in (I-19), behind the very gate that button
      // reads: a key that fires on a row with nothing to do is a no-op, not
      // an error.
      case EditorActionIds.frameNewDrawing:
        final panel = _workingPanel;
        if (panel.canCreateInstance) {
          panel.createInstance();
        }
      case EditorActionIds.frameBlankExposure:
        final panel = _workingPanel;
        if (panel.canBlankExposure) {
          panel.blankExposure();
        }
      // F-455: the cut pill's ＋ by key — its button's own press, which
      // opens no window where it has no place for a cut (I-100).
      case EditorActionIds.cutNew:
        newCutPress(context, _session)?.call();
      // I-130: ○ and ● by key — their buttons' presses.
      case EditorActionIds.frameToggleMarkOne:
        final panel = _workingPanel;
        if (panel.canToggleMark) {
          panel.toggleMark(InbetweenMark.one);
        }
      case EditorActionIds.frameToggleMarkTwo:
        final panel = _workingPanel;
        if (panel.canToggleMark) {
          panel.toggleMark(InbetweenMark.two);
        }
      // I-186: the marker button's press, in the colour its caret picked.
      case EditorActionIds.frameBlockMarker:
        final panel = _workingPanel;
        if (panel.canToggleMarker) {
          panel.toggleMarker();
        }
      case EditorActionIds.timelinePushBlocks:
        final row = _workingPanel.shiftCurrentRow;
        if (_session.blockShift.canPushBlocks(currentRow: row)) {
          _session.blockShift.pushBlocks(1, currentRow: row);
        }
      case EditorActionIds.timelinePullBlocks:
        final row = _workingPanel.shiftCurrentRow;
        if (_session.blockShift.canPullBlocks(currentRow: row)) {
          _session.blockShift.pullBlocks(1, currentRow: row);
        }
      case EditorActionIds.timelineZoomIn:
        _workspaceBar.zoomStep(_session.workingPanel, zoomIn: true);
      case EditorActionIds.timelineZoomOut:
        _workspaceBar.zoomStep(_session.workingPanel, zoomIn: false);
      case EditorActionIds.timelineZoomFit:
        _workspaceBar.zoomFit(_session.workingPanel);
      case EditorActionIds.rulerMarkerEdit:
        unawaited(editRulerMarkerAtPlayhead(context, _session));
      case EditorActionIds.timelineOrientationToggle:
        _workspaceBar.toggleOrientation(_session.workingPanel);
      case EditorActionIds.canvasRotateCcw:
        _canvasViewCommands.rotateStep(clockwise: false);
      case EditorActionIds.canvasRotateCw:
        _canvasViewCommands.rotateStep(clockwise: true);
      case EditorActionIds.canvasFlipHorizontal:
        _canvasViewCommands.toggleFlipHorizontal();
      case EditorActionIds.canvasFlipVertical:
        _canvasViewCommands.toggleFlipVertical();
      case EditorActionIds.canvasStraighten:
        _canvasViewCommands.resetRotation();
      case EditorActionIds.canvasFit:
        _canvasViewCommands.fit();
      case EditorActionIds.canvasResetView:
        _canvasViewCommands.resetView();
      // 🗣️The selection tool's selection and nothing else, as its button
      // (유저 2026-10-14, I-40: 「선택해제 버튼/기능은 대상은 오직 선택도구의
      // 선택한것만이야. 프레임이나 레이어 선택범위 작동한건 대상이아니야」).
      // ↩️For a day it let go of the timeline's selections too, after the
      // button's five kinds — the button was wrong, not the key.
      case EditorActionIds.selectionDeselect:
        _selection.selected.deselect();
      case EditorActionIds.selectionInvertInCanvas:
        _invertSelection(InvertReach.canvas);
      case EditorActionIds.selectionInvert:
        _invertSelection(InvertReach.pasteboard);
      // I-200: the selection pill's ▲▼◀▶, by key — the press's one door.
      case EditorActionIds.selectionNudgeUp:
        unawaited(pressSelectionNudge(context, _session, SelectionNudgeWay.up));
      case EditorActionIds.selectionNudgeDown:
        unawaited(
          pressSelectionNudge(context, _session, SelectionNudgeWay.down),
        );
      case EditorActionIds.selectionNudgeLeft:
        unawaited(
          pressSelectionNudge(context, _session, SelectionNudgeWay.left),
        );
      case EditorActionIds.selectionNudgeRight:
        unawaited(
          pressSelectionNudge(context, _session, SelectionNudgeWay.right),
        );
      case EditorActionIds.layerUp:
        _timelineLayerNav.step(-1);
        _session.revealSelection();
      case EditorActionIds.layerDown:
        _timelineLayerNav.step(1);
        _session.revealSelection();
      case EditorActionIds.innerLayerUp:
        stepInnerLayer(_session, up: true);
      case EditorActionIds.innerLayerDown:
        stepInnerLayer(_session, up: false);
      case EditorActionIds.confirm:
        _confirm.confirm();
      case EditorActionIds.selectionTransformCancel:
        _abandonPolygonOrCancelTransform();
      // The comma set row (UI-R17 #7): current block or whole selection —
      // this panel's 1/2/3/4/N buttons, pressed by key.
      case EditorActionIds.timelineComma1:
        _setCommaByKey(1);
      case EditorActionIds.timelineComma2:
        _setCommaByKey(2);
      case EditorActionIds.timelineComma3:
        _setCommaByKey(3);
      case EditorActionIds.timelineComma4:
        _setCommaByKey(4);
      case EditorActionIds.timelineCommaN:
        final panel = _workingPanel;
        if (panel.canSetComma) {
          unawaited(
            showTimelineCommaCountDialog(context, _session, panel: panel),
          );
        }
      // 🗣️F-261: the shared pill's Edit, pressed by key — its button's door
      // on the panel being worked in, behind the gate that button reads. A
      // timeline turned to its X-sheet previews down the page: the sheet's
      // direction is the one answer the arrows and the flip read (F-28).
      case EditorActionIds.editInstance:
        final panel = _workingPanel;
        if (panel.canEditInstance) {
          unawaited(
            editOnPanel(
              context,
              _session,
              panel: panel,
              previewAxis: _flipHud.framesRunAlong(horizontal: true)
                  ? Axis.horizontal
                  : Axis.vertical,
            ),
          );
        }
      // I-18: 자동 이름 지정, pressed by key — the shared pill's button on the
      // panel being worked in, behind the gate that button reads.
      case EditorActionIds.editAutoName:
        final panel = _workingPanel;
        if (panel.canAutoName) {
          unawaited(autoNameWithWindow(context, _session, panel: panel));
        }
      // 🗣️I-19: the shared pill's own buttons, pressed by key — through the
      // very getters the buttons fire, so a key cannot act where its button
      // is dim.
      case EditorActionIds.editCut:
        _workingPanel.cutPress?.call();
      case EditorActionIds.editCopy:
        _workingPanel.copyPress?.call();
      case EditorActionIds.editPasteLinked:
        _workingPanel.pasteLinkedPress?.call();
      case EditorActionIds.editPasteIndependent:
        _workingPanel.pasteIndependentPress?.call();
      case EditorActionIds.editUnlink:
        _workingPanel.unlinkPress?.call();
      case EditorActionIds.editDuplicate:
        _workingPanel.duplicatePress?.call();
      case EditorActionIds.editMerge:
        if (_workingPanel.canMerge) {
          unawaited(
            mergeSelectionSubject(
              context,
              _session,
              _workingPanel.mergeSubject,
            ),
          );
        }
      case EditorActionIds.editDelete:
        // R9-rest: the thing in hand first — Delete takes a text held by
        // its box off its cel, and only with none in hand is it the
        // panel's delete (the frames and rows selected there). A photo
        // held on a sheet (I-97-Q3) is taken off its cel as its pill's
        // delete takes it — ahead of the text: any press of a tool past
        // the photo lets go of it, so one still held is the last thing
        // the hand took.
        final photo = _session.sheetPhotoHold;
        if (photo.held != null) {
          photo.delete();
        } else if (_canvasTextCommands.holdsText) {
          _canvasTextCommands.deleteText();
        } else {
          _workingPanel
              .deletePress(
                onDeleteRowSelection: () =>
                    unawaited(deleteRowSelectionWithDialog(context, _session)),
              )
              ?.call();
        }
      case EditorActionIds.layerVisibilitySolo:
        _session.visibilitySolo.toggleLayerVisibilitySolo();
      case EditorActionIds.canvasZoomIn:
        _canvasViewCommands.zoomStep(zoomIn: true);
      case EditorActionIds.canvasZoomOut:
        _canvasViewCommands.zoomStep(zoomIn: false);
    }
  }

  /// The panel a key speaks to: the one being worked in — the one last
  /// touched (유저 2026-09-24: 「마지막으로 만진 패널 … 입구같은거나 규칙/법
  /// 완벽하게 통일」). A key presses the button that panel shows.
  ///
  /// ↩️It was the cut timeline's whatever panel you were in (09-13, the
  /// context every bound film verb spoke to then — a session's pick, not a
  /// ruling: the order was 「여러 단축키 기존 버튼에 연결」), so the
  /// storyboard's own pill and its keys answered differently.
  ToolbarPanelContext get _workingPanel =>
      workingPanelContextOf(_session, waitIn: context);

  /// A 1/2/3/4 key: that button, on the panel being worked in.
  void _setCommaByKey(int comma) {
    final panel = _workingPanel;
    if (panel.canSetComma) {
      panel.setComma(comma);
    }
  }

  /// 선택 반전 by key, whatever tool is in hand (I-40-Q8) — out to
  /// [reach]'s wall of the cut on screen — of the sheet a selection is on —
  /// as its button in the Select tool's settings does; nothing without
  /// either to take the wall from.
  void _invertSelection(InvertReach reach) {
    final hand = _selection.selected;
    final wall = hand.itsWall?.call() ?? _session.activePasteboardOrNull;
    if (wall != null) {
      hand.invertSelection(pasteboard: wall, reach: reach);
    }
  }

  /// One step of the playhead — a frame, a block — [walk]ed, and the rails
  /// bring it into view: in its turn, as every key is ([_invokeAction]).
  void _stepThePlayhead(VoidCallback walk) {
    walk();
    _session.revealSelection();
  }

  /// One step of the size bar's ± from the keys, where the bar would take
  /// it: the tool in hand's size, and nothing on a tool with none.
  void _stepBrushSize(int direction) {
    final state = _brushTool.value;
    if (!state.supports(ToolParameter.size)) {
      return;
    }
    final size = BrushValueBars.steppedSize(state.activeSize, direction);
    if (size != null) {
      _brushTool.value = state.withActiveSize(size);
    }
  }

  void _abandonPolygonOrCancelTransform() {
    // I-97-Q4: Escape lets go of a photo held on a sheet, as a press past
    // its cell does — first: any press of a tool past the photo lets go of
    // it, so one still held is the last thing the hand took.
    final photo = _session.sheetPhotoHold;
    if (photo.held != null) {
      photo.letGo();
      return;
    }
    // I-79: Escape closes a canvas being adjusted on the canvas — its ✕.
    if (_session.canvasAdjust.isOpen) {
      _session.canvasAdjust.end();
      return;
    }
    if (_traces.open case final trace?) {
      trace.abandonTrace();
      return;
    }
    // A mask's 「作成」 still waiting for its shape is let go of, as the
    // outline half traced for it is above.
    if (_session.maskDrawing.now != null) {
      _session.maskDrawing.letGo();
      return;
    }
    // R9-rest: Esc lets go of a text held by its box — what a click away
    // does (the press table 유저 took on 2026-10-06). Held by its letters
    // the key is the field's, and lets go of those.
    if (_canvasTextCommands.holdsText) {
      _canvasTextCommands.confirm();
      return;
    }
    _selection.now.cancelTransform();
  }

  /// The editor, under the one word every bar and rail row in it holds
  /// still for (F-587, [PlaybackStillness]): the run of the project on
  /// screen.
  @override
  Widget build(BuildContext context) => PlaybackStillness(
    playing: _session.playbackRig.playback.isActiveListenable,
    // The work on screen's own label words, for every label it writes.
    child: LabelWordsScope(
      changes: Listenable.merge([_session, _session.historyManager]),
      read: () => _session.projectSettings.labelWords,
      openSettings: _openLabelWords,
      child: PressesElsewhereGoAfter(
        moves: _session.standsWithItsPicture,
        child: StripRoom.ofWindow(child: _editor(context)),
      ),
    ),
  );

  Widget _editor(BuildContext context) {
    final ground = StripGround.worn;
    // PEN-11: the Android back button must never silently kill the
    // editor — back asks first and only an explicit Close exits (the
    // task-manager "close all" can't be intercepted; the autosave
    // sidecar is the shield there). Desktop/iPad have no system back,
    // so this never fires for them.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          unawaited(_confirmSystemExit());
        }
      },
      child: Scaffold(
        // Under a tablet's status bar and a phone's cutouts lies the strips'
        // own ground, so the strips reach the screen's edges (F-750) — or
        // the canvas, which covers the whole page.
        backgroundColor: ground.colour ?? AppColors.backdrop,
        // PEN-8 #1: keep the editor out of the notch and the side cutouts —
        // desktop insets are zero, so this is a tablet-only effect.
        //
        // The BOTTOM inset is deliberately not honoured (유저 확정, 프로크리
        // ·카리페그처럼): on iPad that inset is the home-indicator strip, and
        // it was costing a band of canvas on every tablet while desktop —
        // where the padding is zero — showed nothing. The indicator draws
        // over the bottom dock instead, the way it does in Procreate.
        //
        // The app-level shortcut layer (P1): the manager stands bare-letter
        // shortcuts down while a text field has focus; the bindings notifier
        // rebuilds the map live as the user re-records keys.
        body: EditorShortcutScope(
          bindings: _shortcuts,
          child: PanelKeysScope(
            keys: _panelKeys,
            // Kept out here while the strips have a ground, and by the pills
            // alone where the canvas runs under them ([StripsOverCanvas]).
            child: DeviceGridSafeArea(
              left: ground == StripGround.laid,
              top: ground == StripGround.laid,
              right: ground == StripGround.laid,
              bottom: false,
              child: EditorKeyFunnel(
                road: _keyRoad,
                child: PlaybackActuationGate(
                  // 🚨T28-c — the whole editor behind ONE gate: while
                  // playing, the first actuation stops and is consumed.
                  //
                  // ⛔Inside `Shortcuts` AND above the editor's `FocusScope`,
                  // both deliberately. Inside `Shortcuts`, so a key that
                  // stopped playback is eaten rather than followed. ABOVE the
                  // scope, because key dispatch walks UPWARD from the primary
                  // focus — with no field focused the scope IS that focus, so
                  // a gate mounted under it is never consulted at all. It sat
                  // there until 2026-09-08 and the consuming half was dead:
                  // 실측 — pressing `.` during playback stopped the transport
                  // AND stepped a frame.
                  transports: _session.playbackRig.transports,
                  navigationRegion: (
                    key: _canvasNavigationRegionKey,
                    transport: _session.playbackRig.playback,
                  ),
                  child: FocusScope(
                    autofocus: true,
                    // Multi-finger touch shortcuts (R11-⑨) fire through the SAME
                    // action funnel as key bindings; the layer only observes raw
                    // touches, so drawing and pinch navigation are untouched.
                    child: TouchShortcutLayer(
                      // T28-c at the gesture's first contact — see the
                      // field; the funnel's own check comes too late here.
                      playing: _session.playbackRig.transports,
                      onGesture: (gesture) {
                        final actionId = _shortcuts.actionIdForTouchGesture(
                          gesture,
                        );
                        if (actionId != null) {
                          _invokeAction(actionId);
                        }
                      },
                      // The pen program's diagnosis overlay (Settings ▸ Input
                      // Inspector) — inert until toggled, observes raw events
                      // only (never a gesture-arena participant).
                      // R26 #35/#13: the shared cursor-notice surface wraps
                      // the whole editor, so any refusal anywhere prints
                      // next to the pointer.
                      child: CursorNoticeOverlay(
                        child: InputInspectorHost(
                          child: StripsOverCanvas(
                            // The top strip: two popover buttons and the
                            // work's name. The seven-menu bar it replaced
                            // is gone — every command it carried now lives
                            // on the surface that shows its result, and
                            // undo/redo/export went with them. As tall as
                            // the side strips are wide, so the buttons sit
                            // on the same grid as the rail's.
                            //
                            // The SAME ground as the tool rail, because they
                            // are the same thing: inert chrome.
                            strip: Material(
                              type: ground.colour == null
                                  ? MaterialType.transparency
                                  : MaterialType.canvas,
                              color: ground.colour,
                              // ↩️A hairline ended it, as one ended each side
                              // strip (유저, R4 #1): the strips' ground is told
                              // from the canvas by its tone now, and none of
                              // the three has a line (F-750-Q2's drawing).
                              //
                              // What the strip shows of the open
                              // projects is their TABS. A tab opened,
                              // closed or brought on screen rebuilds
                              // this page ([_followProjectOnScreen]);
                              // what a PROJECT changes of its own tab
                              // is its name, by its own save — every
                              // one of them, a tab behind this one
                              // too. 🚨F-244: the strip rebuilt on
                              // every notify, and so on every commit —
                              // the release frame's whole build phase
                              // on the user's own cut. The flyouts (the
                              // panels' checks, the export gate) build
                              // their entries when they open; the floor
                              // switch and the brush bars hear their
                              // own.
                              child: SlicedListenableBuilder<Object>(
                                listenable: Listenable.merge(
                                  _projects.sessions,
                                ),
                                slice: () => ByList([
                                  for (final session
                                      in _projects.sessions)
                                    projectTabLabel(_projects, session),
                                ]),
                                // The app's menus and, on a Mac, the
                                // screen's: one place for both.
                                builder: (context, _) => MacMenuBar(
                                  invoke: _invokeAction,
                                  child: _topStrip(),
                                ),
                              ),
                            ),
                            canvas: PresetShelvesScope(
                              shelves: _presetShelves,
                              child: EditorWorkspace(
                                key: _workspaceKey,
                                session: _session,
                                onOpenProjects: _openProjectPicks,
                                projects: _projects,
                                layoutStore: widget.layoutStore,
                                presetFileService: widget.presetFileService,
                                tipLibraryService: widget.tipLibraryService,
                                fontLibraryService:
                                    widget.fontLibraryService,
                                keepFontFiles: _keepFontFiles,
                                panelsMenu: _panelsMenu,
                                topStripBattery: widget.battery != null,
                                brushTool: _brushTool,
                                transformOptions: _transformOptions,
                                colorBackground: _colorWheelBackground,
                                colorPalette: _colorPalette,
                                onColorPaletteChanged: _setColorPalette,
                                canvasViewCommands: _canvasViewCommands,
                                canvasNavigationRegionKey:
                                    _canvasNavigationRegionKey,
                                canvasSelectionCommands:
                                    _canvasSelectionCommands,
                                selectionInHand: _selection,
                                viewerSelections: _viewerSelections,
                                canvasTraces: _traces,
                                canvasTextCommands: _canvasTextCommands,
                                lastStroke: _lastStroke,
                                toolHold: _toolHold,
                                confirm: _confirm,
                                history: _history,
                                layerNav: _timelineLayerNav,
                                barCommands: _workspaceBar,
                                doorCommands: _workspaceDoor,
                                flipHud: _flipHud,
                                brushKeys: _brushKeys,
                                onInvokeAction: _invokeAction,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }


  /// The gate, and then the ONE thing that has to happen between 「yes」 and
  /// the process going away.
  ///
  /// 🚨★★★**BOTH DOORS, ONE ANSWER.** The back button and the window's
  /// close button are two entrances to the same departure, and the room
  /// this run keeps in the app container has to go through whichever one
  /// is used. Hanging it off only the desktop path is how a folder per
  /// launch accumulates on the platform nobody was watching.
  ///
  /// ⛔It is NOT hung inside [_showExitDialog]: that one is「ask」, and a
  /// question that also deletes things is a question no caller can reuse.
  Future<bool> _mayLeaveForGood() async {
    if (!await _showExitDialog()) {
      return false;
    }
    SessionScratch.deleteThisRunsFolder();
    return true;
  }

  /// PEN-11: the back-button exit gate. Dirty sessions call out the
  /// unsaved work; Close is the only way out.
  Future<void> _confirmSystemExit() async {
    if (await _closing()) {
      await SystemNavigator.pop();
    }
  }

  /// PEN-12 #5: the desktop window-close request routes through the SAME
  /// gate — Cancel keeps the window open.
  ///
  /// ⛔Not once the screen's device went ([LostScreen]): the gate's window
  /// would be drawn on a screen that draws no more. The X asks the loss's
  /// own question again instead — a-lost-gpu-leaves-the-window-unpainted-Q5
  /// (유저 2026-11-18, read by 관제 as the card's dismiss): [닫기] takes it
  /// down, and the X brings it back.
  ///
  /// 🚨An exit granted tells the engine the app goes ([GpuEngine.theAppGoes])
  /// before the app does: macOS and Linux shut the engine down — its isolate,
  /// then the VM — with no plugin told, and a kernel the engine still
  /// compiles would tell a gone isolate, which ends the process (card
  /// a-closing-app-waits-out-the-kernels-it-compiles-ahead). ⛔Not at the
  /// back-button gate ([_confirmSystemExit]): an Android app that leaves
  /// may keep its isolate, and what it waits for would never come.
  ///
  /// 🚨And a file window standing over the app is put down before any of it
  /// ([WindowsFileWindow.putDown]): the gate's own window could not be
  /// pressed under one, and an exit granted under one never came.
  Future<AppExitResponse> _handleExitRequested() async {
    await WindowsFileWindow.putDown();
    if (LostScreen.hasGone) {
      _keepTheWorkOfALostScreen();
      return AppExitResponse.cancel;
    }
    if (!await _closing()) {
      return AppExitResponse.cancel;
    }
    GpuEngine.theAppGoes();
    return AppExitResponse.exit;
  }

  /// Whether the app may close ([_mayLeaveForGood]) — and when it may, its
  /// usage statistics' `app_away` written down first (I-70-Q11, 유저
  /// 2026-10-29: 「닫을때도 보내게」): a closing window may not live to
  /// report the lifecycle's hidden. And every setting changed is in its file
  /// ([settingsFilesLanded]): one still on its way ends with the process.
  Future<bool> _closing() async {
    if (!await _mayLeaveForGood()) {
      return false;
    }
    await _appSettings.usageStats.reportAway();
    await settingsFilesLanded();
    return true;
  }

  bool _exitDialogOpen = false;

  /// What Save As was handing over when a run before this one ended
  /// ([SessionScratch.takeSavesLeftByRunsThatEnded]), till each is asked
  /// about.
  List<String> _leftSaves = const [];

  /// Each project file a run that ended was still saving, asked about in
  /// turn: 「열겠습니까? 예 / 아니오」 — 예 opens it with no place
  /// ([ProjectOpenDoor.openWithoutAPlace], -Q2 유저 2026-11-26: 「저장 안 된
  /// 새 프로젝트처럼 연다」), and 아니오 throws it away.
  ///
  /// 🗣️a-picker-over-the-app-crashes-the-gles-raster-on-1103-Q1 (유저
  /// 2026-11-25): 「앱죽으면 권고대로. 열겟습니까? 예 아니오. 아니오하면
  /// 버리게?」 — two buttons, and no 「pick a place again」. The question
  /// stands till it is answered ([askUntilAnswered]): walking away from it
  /// is neither answer. First of the launch's windows — 저장 2026-11-25, not
  /// the user's: Q1 said what is asked, not where in the line; it is work,
  /// and the three after it are the app's.
  Future<void> _askAboutLeftSaves() async {
    final left = _leftSaves;
    _leftSaves = const [];
    for (final path in left) {
      if (!mounted) {
        return;
      }
      final open = await askUntilAnswered(
        context,
        ConfirmQuestion(
          keys: confirmDialogKeys('left-save'),
          title: AppText.strings.leftSaveTitle,
          message: AppText.strings.leftSaveAsk(projectDisplayName(path)),
        ),
        accept: ConfirmChoice(AppText.strings.commonYes),
        decline: ConfirmChoice(
          AppText.strings.commonNo,
          emphasis: AppWindowActionEmphasis.danger,
        ),
      );
      if (open == false) {
        SessionScratch.discardLeftSave(path);
      } else if (open == true && mounted) {
        await ProjectOpenDoor(_projects).openWithoutAPlace(context, path);
      }
    }
  }

  /// Asks about every open project that has something to lose, each with
  /// its own tab on screen — the window closing closes all of them (I-7).
  /// Cancel on any one of them keeps the window open.
  Future<bool> _showExitDialog() async {
    if (_exitDialogOpen) {
      return false;
    }
    // R26 #43: a project with nothing to lose just closes — the prompt
    // exists to protect work. ⚠️"Nothing to lose" is no longer only the
    // dirty flag: a saved cel lives as a ref into the `.anicel`, so a
    // clean session whose file has gone is asked too. The predicate is
    // [ProjectFile.wouldLoseWork], one for every tear-down.
    //
    // The question itself lives in [ensureUnsavedWorkSettled] now, shared
    // with a tab's close button — which closes a project just as surely as
    // this one.
    _exitDialogOpen = true;
    try {
      for (final session in _projects.sessions) {
        if (!mounted) {
          return false;
        }
        if (!await _settleWithItOnScreen(session)) {
          return false;
        }
      }
      return true;
    } finally {
      _exitDialogOpen = false;
    }
  }

  /// [ensureUnsavedWorkSettled] for [session], asked with [session] on
  /// screen when there is anything to ask (A PROJECT SPEAKS WHEN IT IS ON
  /// SCREEN — see [_sayAbout]). One with nothing to lose is not brought
  /// forward just to be let go.
  ///
  /// 🗣️F-615-Q2 (유저 2026-11-19, 「착지하고 나서 바꾼다」): the project on
  /// screen going away takes its box away too, so what the box holds lands
  /// FIRST — behind 확정's window where it lands on many cels — and the
  /// question asks about the project with it: a save keeps it. ↩️The
  /// question came first, and the tab's close landed the range on the UI
  /// thread as the shell followed the next tab (`confirmPendingMove`), into
  /// a project already saved and on its way out (F-615-Q1's round).
  ///
  /// The strokes held for their frame come before that: drawn, they are
  /// work the question asks about
  /// ([StandsWithItsPicture.afterWhatCameFirst]). So are the line the pen is
  /// in the middle of, a fill let go of and a text not set yet, landed as a
  /// save a person asks for lands them ([LiveStrokeLanding.landAll]). ↩️Till
  /// 2026-12-29 they were counted by nobody: a project with nothing else to
  /// lose closed on them without a word.
  ///
  /// A quit the Mac asked for with its window put away has it back before
  /// anything here waits for a frame or a hand ([MacQuitQuestion.asked]).
  Future<bool> _settleWithItOnScreen(EditorSessionManager session) async {
    if (identical(session, _session)) {
      if (_canvasSelectionCommands.transformActive) {
        MacQuitQuestion.asked();
      }
      final landed = Completer<void>();
      session.standsWithItsPicture.afterWhatCameFirst(() async {
        await session.liveStrokeLanding.landAll();
        _selection.landPendingMoveThen(landed.complete);
      });
      await landed.future;
      if (!mounted) {
        return false;
      }
    }
    if (!session.projectFile.wouldLoseWork()) {
      return true;
    }
    MacQuitQuestion.asked();
    if (!identical(session, _session)) {
      await _projects.activate(session);
      // The question waits for the frame that shows its project.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) {
        return false;
      }
    }
    return ensureUnsavedWorkSettled(context, session);
  }

  /// Project files the one door was handed (F-247, F-282) — opened, dropped
  /// on the window, picked through the media panel's ＋: through the Open
  /// door the Recent rows use too, one after another, each in a tab of its
  /// own.
  ///
  /// The OS hands one whenever it likes: strokes held for their frame are
  /// drawn on the project they were drawn for first, as a tab's press has
  /// it (`PressesElsewhereGoAfter`).
  Future<void> _openProjectPicks(List<ProjectPick> picks) async {
    final drawn = Completer<void>();
    _session.standsWithItsPicture.afterWhatCameFirst(drawn.complete);
    await drawn.future;
    if (mounted) {
      await ProjectOpenDoor(_projects).openAll(context, picks);
    }
  }

  /// A tab's close button: the same question the window asks, for that
  /// project, and then the tab goes — leaving an untitled project when it
  /// was the last ([OpenProjects.close]).
  Future<void> _closeProject(EditorSessionManager session) async {
    if (_exitDialogOpen) {
      return;
    }
    _exitDialogOpen = true;
    try {
      if (!await _settleWithItOnScreen(session) || !mounted) {
        return;
      }
      _projects.close(session, fresh: newUntitledProject);
    } finally {
      _exitDialogOpen = false;
    }
  }

  /// [session] saved on the clock into [path] — without the pictures that
  /// would not read, nobody there to be asked of them, and the person told
  /// which. Once of each while it stays unread, as a save that failed is
  /// ([ProjectAutosaveService.onFailed]): the project stays unsaved for
  /// them, so every tick tries them again, and would say it as often.
  ///
  /// 🗣️a-cel-pasted-into-another-project-loses-its-picture-once-its-source-
  /// closes-Q1 a (유저 2026-12-23): 「자동 저장은 물을 수 없으니 빼고 저장한 뒤
  /// 빠진 그림의 이름을 알립니다」.
  Future<void> _saveOnTheClock(
    EditorSessionManager session,
    String path,
  ) async {
    final leftOut = <BrushFrameKey>{};
    await session.projectDoor.saveProjectToFile(
      path,
      // The clock, not a person — so the pen is left alone, and what would
      // not read is left out with nobody asked: it can put up no window.
      asked: SaveAsked.byTheClock,
      onLeftOut: (miss) => leftOut.add(miss.cel),
    );
    final hooks = _hooks[session];
    if (hooks == null) {
      return;
    }
    final told = hooks.toldLeftOutOnTheClock;
    hooks.toldLeftOutOnTheClock = leftOut;
    if (leftOut.every(told.contains)) {
      return;
    }
    _sayAbout(
      session,
      () async => tellWhatTheSaveCouldNotCarry(
        context,
        session,
        leftOut: leftOut,
      ),
    );
  }

  /// The clock's save failed: said the way a person's is, at that moment —
  /// why, and the failed copy the work went to (유저 2026-09-23,
  /// whole-write-temp-beside-the-file). The service tells once per run of
  /// failures, so a file that stays locked is not announced every tick.
  /// A project behind the one on screen says it when it is shown.
  void _tellWhatTheClockCouldNotSave(
    EditorSessionManager session,
    Object error,
  ) {
    _sayAbout(session, () async {
      if (error is SaveFailure) {
        await showSaveFailure(context, session, error);
      } else {
        showFileError(context, error);
      }
    });
  }
}

/// What the shell hangs on ONE open project, held so it can be taken off
/// again when the project closes (I-7) — and what the shell keeps for it:
/// its autosave, the questions it has already asked, and what it has to
/// say once it is on screen.
final class _ProjectHooks {
  _ProjectHooks(this.session, {required this.autosave});

  final EditorSessionManager session;

  /// Autosave (P3): dirty-session snapshots into the project's file. The
  /// service decides WHETHER; the shell's one clock decides WHEN.
  final ProjectAutosaveService autosave;

  /// Whether the vanished-file notice was said for the current
  /// disappearance — see `_warnIfProjectFileVanished`.
  bool toldProjectFileVanished = false;

  /// The pictures the last save on the clock went without, told already —
  /// see `_saveOnTheClock`.
  Set<BrushFrameKey> toldLeftOutOnTheClock = const {};

  /// What came up while the project was behind another — said when it is
  /// on screen, in the order it came.
  final List<Future<void> Function()> waiting = [];

  VoidCallback? _voiceNotice;

  void hang(_HomePageState shell) {
    final history = session.historyManager;
    // R16-①: undo/redo over a PENDING move session adopts it into history
    // first — an undo never pops out from under the unadopted lift.
    //
    // R9-rest: and a text in hand lands the same way — as it is shown, at
    // once — so the step taken is the one the user is looking at.
    //
    // F-377: and a photo held on a sheet is let go of, its grabs folded
    // into their one step — the undo got here because none of them was
    // left to take back (`HistoryVerbs`), and a document stepped under a
    // hold would leave its fold nothing whole to fold.
    history.onBeforeUndoRedo = () {
      shell._selection.confirmPendingMove();
      shell._canvasTextCommands.landNow();
      session.sheetPhotoHold.letGo();
    };
    // I-41: and a walk lands the text in hand the same way, at its door,
    // before the walk moves the canvas ([HistoryPlaces.onLeave]) — made
    // where it was held, on its own cel. ⛔Not the selection's lift: a
    // move carries it (F-86).
    history.places.onLeave = shell._canvasTextCommands.landNow;
    // ...and a step that WAITED behind the wait window asks first whether
    // there is anything to adopt: work begun after the press is the user's.
    history.pendingBeforeUndoRedo = () =>
        shell._selection.isOpen ||
        shell._canvasTextCommands.holdsAnything;
    history.addListener(shell._recordRecentColor);
    // F-615-Q2: a run takes the canvas once what its box holds has landed —
    // and the move of the playhead that waits. The stroke the pen is drawing
    // on it is held so too: a run draws on nothing, and took the line with
    // it. ⛔Not a sheet's: the run does not take that from under the pen.
    session.playbackRig.playback.landsBeforeARun = (start) {
      if (session.canvasStroke.value != StrokeInFlight.none) {
        session.landTheStrokeInFlight();
      }
      session.standsWithItsPicture.beforeARun(
        () => shell._selection.landPendingMoveThen(start),
      );
    };
    // REC1-B: takes the TRANSPORT finishes (stop pressed mid-take) report
    // through this channel — the toggle button was not the caller, so its
    // snackbar path never runs.
    _voiceNotice = () => shell._showVoiceRecordingNotice(session);
    session.voiceRecording.voiceRecordingNotice.addListener(_voiceNotice!);
  }

  void unhang(_HomePageState shell) {
    session.historyManager.removeListener(shell._recordRecentColor);
    if (_voiceNotice case final notice?) {
      session.voiceRecording.voiceRecordingNotice.removeListener(notice);
    }
    waiting.clear();
  }

  /// Says, in order, what waited for this project to be on screen.
  void sayWhatWaited(_HomePageState shell) {
    final said = [...waiting];
    waiting.clear();
    unawaited(() async {
      for (final say in said) {
        if (!shell.mounted) {
          return;
        }
        await say();
      }
    }());
  }
}

/// R26 #43's answers live in [UnsavedWorkChoice] now, shared with the
// window's gate and a tab's close button.
