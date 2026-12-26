import 'dart:math' as math;

import 'package:collection/collection.dart' show mergeSort;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:gpu_engine/gpu_engine.dart'
    show GpuAllocatorBlocks, GpuCompositeVariant, GpuHeldChains, GpuScreen;

import '../../core/caught_errors.dart';
import '../../core/home_folded.dart';
import '../../core/press_aftermath.dart';
import '../../core/stroke_by_the_span.dart';
import '../../core/the_longest.dart';
import '../../models/app_gpu_settings.dart';
import '../../models/app_input_settings.dart';
import '../../models/pen_trials.dart';
import '../../native/app_gpu_engine.dart' show appGpuEngineOpen;
import '../../native/beneath_the_window.dart';
import '../../native/engine_tile_ledger.dart';
import '../../native/out_of_flutters_hands.dart' show surfacesGoing;
import '../../native/qa_memory.dart';
import '../../native/screen_texture.dart'
    show ScreenFinish, ScreenLong, ScreenTexture;
import '../../services/memory_allowance.dart';
import '../../services/runtime_path_report.dart';
import '../diagnostics/memory_census.dart';
import '../canvas/tile_picture_budget.dart';
import '../editor_session_manager.dart';
import '../layout/device_grid_audit.dart';
import '../layout/top_strip_bottom.dart';
import '../raster_watch.dart';
import '../screen_canary.dart';
import '../session/editor_app_settings.dart';
import '../widgets/app_icon_button.dart';
import 'debug_type.dart';
import 'engine_stages.dart';
import 'frame_stats.dart';
import 'frame_stats_readout.dart';
import 'input_inspector.dart';
import 'measurement_mode.dart';
import 'pointer_clock.dart';
import 'repaint_cause.dart';
import 'screen_asked.dart';
import 'screen_check.dart';
import 'stroke_steps.dart';

/// Hosts the debug window above the whole app.
///
/// Installed from `MaterialApp.builder`, which is the only level that is
/// above every route AND below the `Navigator` — dialogs, popovers and
/// dropdown routes live in the Navigator's overlay, so a wrapper under
/// [HomePage] would be covered by exactly the surfaces a measurement run
/// wants to see past.
///
/// The app itself is passed through as a captured child, so this widget
/// rebuilding never rebuilds the app under it: `Element.updateChild`
/// short-circuits on an identical child widget instance.
class DebugWindowHost extends StatelessWidget {
  const DebugWindowHost({super.key, required this.child});

  /// The key of the place the window stands in — what a test reads where
  /// it is laid by.
  static const Key placeKey = ValueKey<String>('debug-window-place');

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      textDirection: TextDirection.ltr,
      children: <Widget>[
        child,
        // Below the top strip on purpose: an instrument that covers the
        // SETTINGS button is one the user cannot switch off.
        // 🧪the-debug-window-keeps-the-open-file-submenu-shut (검증/메인PC
        // 2026-12-18, Galaxy Tab): the strip stands under the status bar,
        // and a top of 44 counted from the screen's edge laid the head over
        // the lower half of the PROJECT and SETTINGS buttons — pressed
        // there, neither opened. ↩️It was `top: 44`.
        Positioned.fill(
          top: topStripBottomOf(context),
          child: RepaintBoundary(
            key: placeKey,
            child: ValueListenableBuilder<bool>(
              valueListenable: MeasurementMode.debugWindow,
              builder: (context, visible, _) => visible
                  ? const DebugWindow()
                  : const SizedBox.shrink(),
            ),
          ),
        ),
      ],
    );
  }
}

/// 🔬EVERYTHING THE APP MEASURES, ON ONE SCREEN (Settings ▸ Debug ▸ Debug
/// Window): a head that names the bottleneck, then the frame's time, the
/// app's memory, the pointer and the strokes, the engine's places, the
/// shaders and what the app runs on.
///
/// 🗣️유저 2026-11-24 (card one-debug-window-shows-everything): 「하나하나
/// 추가할 빠에 뭐든 화면에 보이게 싹 다 넣은 디버그 창을 만드는 게 확실하지
/// 않나 — 측정 빠졌네가 반복되는 게 훤히 보인다」 and 「그냥 프로들 하는
/// 것처럼 디버그창 만들면 안되나? 입력인스펙터랑 엔진 그리기 확인창 싹
/// 합치면서 알기쉽게」; Q1 the draft (a head line, graphs and bars, one
/// screen), Q2 one switch.
///
/// ★EVERY SUM SHOWS ITS PARTS AND THE REST — a frame's time and the app's
/// memory alike. What no part names stands as 「rest」, so the first photo
/// says where to cut next, instead of a build that adds the line that was
/// missing.
///
/// Pointer events pass through all but its head, so the canvas under it
/// is drawn on while it measures.
class DebugWindow extends StatefulWidget {
  const DebugWindow({super.key});

  /// Every open project, for the census — pushed by the editor that holds
  /// them (`HomePage`), as a viewer pushes its bytes: the window sits above
  /// every route, where no project is in reach. None before it does.
  static Iterable<EditorSessionManager> Function()? openSessions;

  /// The app's settings, for the head's switch that is kept between runs —
  /// pushed as [openSessions] is. None before it does.
  static EditorAppSettings? appSettings;

  /// The key every column's lines stand under — what a test reads them by,
  /// apart from the head's and the bars' words, which say figures of
  /// theirs again.
  static const Key linesKey = ValueKey<String>('debug-window-lines');

  @override
  State<DebugWindow> createState() => _DebugWindowState();
}

class _DebugWindowState extends State<DebugWindow> {
  /// What the window shows while paused — null while it follows.
  DebugReading? _held;

  DebugReading _read(FrameStatsSnapshot? stats) {
    final sessions =
        DebugWindow.openSessions?.call() ?? const <EditorSessionManager>[];
    // Read once: each ask of the engine's blocks begins its next read.
    final blocks = appGpuEngineOpen.value?.allocatorBlocks;
    return (
      stats: stats,
      census: collectMemoryCensus(sessions),
      blocks: blocks,
      budgets: budgetLines(sessions),
      stroke: StrokeByTheSpan.lines(),
      press: PressAftermath.lines(),
      caught: CaughtErrors.lines(),
      stages: EngineStages.summary,
      clocked: appGpuEngineOpen.value?.clocked ?? false,
      paths: collectRuntimePathReport(),
      engine: [...engineLines(blocks: blocks), RepaintCause.bakeLine()],
    );
  }

  void _pause(DebugReading now) =>
      setState(() => _held = _held == null ? now : null);

  void _reset() {
    FrameStats.reset();
    FrameStats.forgetTheLongest();
    EngineStages.forget();
    ScreenAsked.forget();
    RepaintCause.forget();
    setState(() => _held = null);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<FrameStatsSnapshot?>(
      valueListenable: FrameStats.latest,
      builder: (context, stats, _) {
        final reading = _held ?? _read(stats);
        return DefaultTextStyle(
          style: _DebugText.style,
          child: Column(
            key: const ValueKey<String>('debug-window'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Head(
                reading: reading,
                paused: _held != null,
                onPause: () => _pause(reading),
                onReset: _reset,
              ),
              // ⛔No line is cut, on any screen: the columns are laid at
              // their own height, at the least the Galaxy Tab's width, and a
              // window too small for them shows them made smaller. The
              // pointer passes through to the canvas everywhere but the
              // inspector's panel, which takes it, as its card did, for
              // its own buttons.
              Expanded(
                child: LayoutBuilder(
                  builder: (context, room) => FittedBox(
                    key: const ValueKey<String>('debug-window-body'),
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topLeft,
                    child: SizedBox(
                      width: math.max(room.maxWidth, _DebugText.leastWidth),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: IgnorePointer(
                              child: _TimeColumn(reading: reading),
                            ),
                          ),
                          Expanded(
                            child: IgnorePointer(
                              child: _MemoryColumn(reading: reading),
                            ),
                          ),
                          SizedBox(
                            width: _DebugText.inputWidth,
                            child: _SystemColumn(reading: reading),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// One reading of everything the window shows — held whole while paused.
typedef DebugReading = ({
  FrameStatsSnapshot? stats,
  MemoryCensus census,
  GpuAllocatorBlocks? blocks,
  EngineStagesSummary? stages,
  bool clocked,
  List<RuntimePathEntry> paths,
  List<String> engine,
  List<String> budgets,
  List<String> stroke,
  List<String> press,
  List<String> caught,
});

/// The window's type and colours: white on near-black, theme-independent,
/// because it has to stay legible over the canvas, over a panel, and in a
/// photo someone reads numbers off — in the window's one type
/// ([DebugType.line]).
abstract final class _DebugText {
  static TextStyle get style =>
      DebugType.line.copyWith(color: const Color(0xFFFFFFFF));
  static const TextStyle heading = TextStyle(
    color: Color(0xFF80D8FF),
    fontWeight: FontWeight.w600,
  );
  static const Color panel = Color(0xC0101112);
  static const Color rest = Color(0xFF616161);
  static const Color budget = Color(0xFFFF5252);
  static const List<Color> parts = <Color>[
    Color(0xFF4FC3F7),
    Color(0xFFFFB74D),
    Color(0xFF81C784),
    Color(0xFFE57373),
    Color(0xFFBA68C8),
    Color(0xFFFFF176),
    Color(0xFF4DB6AC),
    Color(0xFFA1887F),
  ];

  /// The input column's width: the inspector's panel, whose width is its
  /// own ([InputInspectorPanel.width]), in the column's margins.
  static const double inputWidth = InputInspectorPanel.width + 20;

  /// The narrowest the window lays its columns in: the Galaxy Tab's
  /// screen, 1579 logical pixels (관제 2026-11-24: 「갤탭 한 화면에 잘림
  /// 없이」). A narrower or shorter window shows the same, made smaller.
  static const double leastWidth = 1579;

  static String ms(double millis) => millis.toStringAsFixed(1);
  static String mb(int bytes) => (bytes / (1 << 20)).toStringAsFixed(1);
}

/// One named part of a sum, in its unit.
typedef DebugPart = ({String name, double value});

/// The head: what the bottleneck is, against the frame's budget, and the
/// window's own controls.
class _Head extends StatelessWidget {
  const _Head({
    required this.reading,
    required this.paused,
    required this.onPause,
    required this.onReset,
  });

  final DebugReading reading;
  final bool paused;
  final VoidCallback onPause;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: _DebugText.panel,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Row(
          children: [
            Expanded(
              child: Text(
                bottleneckWords(reading.stats),
                style: _DebugText.heading,
                maxLines: 1,
                overflow: TextOverflow.clip,
              ),
            ),
            AppIconButton(
              keyValue: 'debug-window-pause',
              tooltip: paused ? 'Follow' : 'Pause',
              size: AppIconButtonSize.micro,
              isSelected: paused,
              onPressed: onPause,
              icon: Icon(paused ? Icons.play_arrow : Icons.pause),
            ),
            AppIconButton(
              keyValue: 'debug-window-reset',
              tooltip: 'Reset',
              size: AppIconButtonSize.micro,
              onPressed: onReset,
              icon: const Icon(Icons.restart_alt),
            ),
            // ⛔Not a file: the app's container holds three tenants and
            // the memory tab explains each (memory_census.dart's record);
            // a fourth for a dump would be a tenant nobody accounts for.
            // The clipboard carries it to a message as well.
            AppIconButton(
              keyValue: 'debug-window-copy',
              tooltip: 'Copy',
              size: AppIconButtonSize.micro,
              onPressed: () => Clipboard.setData(
                ClipboardData(text: everyLine(reading).join('\n')),
              ),
              icon: const Icon(Icons.copy),
            ),
            // The repaint tint rides the window's head (Q2).
            ValueListenableBuilder<bool>(
              valueListenable: MeasurementMode.showRepaints,
              builder: (context, tinted, _) => AppIconButton(
                keyValue: 'debug-window-repaints',
                tooltip: 'Show Repaints',
                size: AppIconButtonSize.micro,
                isSelected: tinted,
                onPressed: () => MeasurementMode.showRepaints.value = !tinted,
                icon: const Icon(Icons.flare_outlined),
              ),
            ),
            // So does the composite's window (유저 2026-11-25 Q15).
            ValueListenableBuilder<bool>(
              valueListenable: MeasurementMode.tentWindow,
              builder: (context, windowed, _) => AppIconButton(
                keyValue: 'debug-window-tent-window',
                tooltip: 'Tent Window',
                size: AppIconButtonSize.micro,
                isSelected: windowed,
                onPressed: () => MeasurementMode.tentWindow.value = !windowed,
                icon: const Icon(Icons.grid_view),
              ),
            ),
            // So does the composite's variant (유저 2026-11-26 Q1): each
            // press the next, back to none.
            ValueListenableBuilder<GpuCompositeVariant>(
              valueListenable: MeasurementMode.compositeVariant,
              builder: (context, variant, _) => AppIconButton(
                keyValue: 'debug-window-composite-variant',
                tooltip: 'Composite Variant: ${variant.name}',
                size: AppIconButtonSize.micro,
                isSelected: variant != GpuCompositeVariant.none,
                onPressed: () => MeasurementMode.compositeVariant.value =
                    GpuCompositeVariant.values[(variant.index + 1) %
                        GpuCompositeVariant.values.length],
                icon: const Icon(Icons.science_outlined),
              ),
            ),
            // And whether a quick stroke is bent between its points (유저
            // 2026-12-25, F-749).
            ValueListenableBuilder<bool>(
              valueListenable: MeasurementMode.bentStrokes,
              builder: (context, bent, _) => AppIconButton(
                keyValue: 'debug-window-bent-strokes',
                tooltip: 'Bend Quick Strokes',
                size: AppIconButtonSize.micro,
                isSelected: bent,
                onPressed: () => MeasurementMode.bentStrokes.value = !bent,
                icon: const Icon(Icons.gesture),
              ),
            ),
            // And whether a stroke's steps are seen beneath the window (유저
            // 2026-12-22, 「마스터엔 별도로 착지시키거나 가능한가. pc에서 그거로
            // 사용하게」): the one of them kept between runs.
            ValueListenableBuilder<AppGpuSettings>(
              valueListenable: AppGpu.settings,
              builder: (context, settings, _) => AppIconButton(
                keyValue: 'debug-window-beneath-the-window',
                tooltip: 'Strokes Beneath the Window',
                size: AppIconButtonSize.micro,
                isSelected: settings.beneathTheWindow,
                onPressed: () => DebugWindow.appSettings?.setGpuSettings(
                  settings.copyWith(
                    beneathTheWindow: !settings.beneathTheWindow,
                  ),
                ),
                icon: const Icon(Icons.flip_to_back),
              ),
            ),
            // And whether a pen's line goes by its tablet's own reports (유저
            // 2026-12-26, 「뭐든 극한으로해서」): kept between runs as well, and
            // here in the builds made on this machine alone.
            if (PenTrials.here())
              ValueListenableBuilder<AppInputSettings>(
                valueListenable: AppInput.settings,
                builder: (context, settings, _) => AppIconButton(
                  keyValue: 'debug-window-pen-by-its-reports',
                  tooltip: "Pen by the Tablet's Own Reports",
                  size: AppIconButtonSize.micro,
                  isSelected: settings.penTrials.byItsReports,
                  onPressed: () => DebugWindow.appSettings?.setInputSettings(
                    settings.copyWith(
                      penTrials: settings.penTrials.copyWith(
                        byItsReports: !settings.penTrials.byItsReports,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.sensors),
                ),
              ),
            // And whether the cursor goes along with a pen from its first
            // point on, had where that one is.
            if (PenTrials.here())
              ValueListenableBuilder<AppInputSettings>(
                valueListenable: AppInput.settings,
                builder: (context, settings, _) => AppIconButton(
                  keyValue: 'debug-window-cursor-along-pen',
                  tooltip: 'Cursor Along with the Pen',
                  size: AppIconButtonSize.micro,
                  isSelected: settings.penTrials.cursorAlong,
                  onPressed: () => DebugWindow.appSettings?.setInputSettings(
                    settings.copyWith(
                      penTrials: settings.penTrials.copyWith(
                        cursorAlong: !settings.penTrials.cursorAlong,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.near_me),
                ),
              ),
            AppIconButton(
              keyValue: 'debug-window-close',
              tooltip: 'Close',
              size: AppIconButtonSize.micro,
              onPressed: () => MeasurementMode.debugWindow.value = false,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      ),
    );
  }
}

/// A frame's parts on average, in milliseconds: Flutter's four, which add
/// to its latency's mean ([FrameStatsSnapshot.frameMean]).
List<DebugPart> framePartsOf(FrameStatsSnapshot stats) => [
  (name: 'build wait', value: stats.frameMean.buildWait),
  (name: 'UI build', value: stats.frameMean.build),
  (name: 'raster wait', value: stats.frameMean.rasterWait),
  (name: 'raster', value: stats.frameMean.raster),
];

/// An engine screen frame's parts on average, in milliseconds — its draw,
/// its finish told part by part where the finishes said theirs, and its
/// show ([FrameStatsSnapshot.screenMean]).
List<DebugPart> screenPartsOf(FrameStatsSnapshot stats) {
  final screen = stats.screenMean;
  if (screen == null) {
    return const [];
  }
  return [
    (name: 'engine draw', value: screen.draw),
    (name: 'engine finish', value: screen.finish),
    (name: 'engine show', value: screen.show),
  ];
}

/// A finish's parts on average, in milliseconds, and what none of them
/// names ([FrameStatsSnapshot.finishMean]).
List<DebugPart> finishPartsOf(FrameStatsSnapshot stats) {
  final finish = stats.finishMean;
  if (finish == null) {
    return const [];
  }
  final named =
      finish.queued + finish.polled + finish.heard + finish.together;
  final parts = finishPartsNamed(
    queued: finish.queued,
    polled: finish.polled,
    heard: finish.heard,
    together: finish.together,
  );
  return [
    for (final (name, value) in parts) (name: name, value: value),
    (name: 'rest', value: math.max(0, finish.whole - named)),
  ];
}

/// The head's line: the part that takes most of a frame, against the
/// display's budget — every part of a frame's latency and of an engine
/// frame's way up, the finish by its own parts where they were said.
String bottleneckWords(FrameStatsSnapshot? stats) {
  if (stats == null) {
    return 'BOTTLENECK  —';
  }
  final finish = finishPartsOf(stats);
  final parts = [
    ...framePartsOf(stats),
    for (final part in screenPartsOf(stats))
      if (part.name != 'engine finish' || finish.isEmpty) part,
    ...finish.map((part) => (name: 'finish ${part.name}', value: part.value)),
  ];
  final most = parts.reduce((a, b) => b.value > a.value ? b : a);
  final budget = 1000 / math.max(1, stats.displayHertz);
  final times = most.value / budget;
  return 'BOTTLENECK  ${most.name} ${_DebugText.ms(most.value)} ms — '
      '${times.toStringAsFixed(1)}× the ${_DebugText.ms(budget)} ms budget '
      'at ${stats.displayHertz.toStringAsFixed(0)} Hz';
}

/// The census's lines: the RAM's sum, each holder with its parts, and the
/// rest — then the GPU's memory, where it is apart.
List<String> memoryLines(MemoryCensus census) => [
  'MEMORY  app ${_DebugText.mb(census.footprintBytes)} MB  '
      'counted ${_DebugText.mb(census.trackedBytes)}  '
      'rest ${_DebugText.mb(census.untrackedBytes)}',
  ...mappingLines(census.mappings),
  for (final item in census.items) ...itemLines(item),
  'VRAM    ${switch (census.videoMemory) {
    null => '—',
    (:final used, :final budget, total: _) =>
      'used ${_DebugText.mb(used)} MB'
          '${budget == null ? '' : ' / ${_DebugText.mb(budget)}'}  '
          'counted ${_DebugText.mb(census.videoTrackedBytes)}  '
          'rest ${_DebugText.mb(census.videoUntrackedBytes ?? 0)}',
  }}',
  for (final item in census.videoItems) ...itemLines(item),
];

/// The engine's allocator's row ([GpuEngine.allocatorBlocks]): what it has
/// taken of the GPU's memory in blocks — what the driver bills —, what of
/// them it has handed out, the rest, which no picture is in, and how many
/// blocks those are. The row stands where none was said (⛔없다가 생기는 UI
/// 금지): no engine open, none read yet, an allocator that keeps none.
///
/// 🗣️F-627 (브러시/렌더링 2026-12-01 04:53 · 관제 04:55): 🔬a Galaxy Tab
/// S9's driver billed 0.8 to 1.2 GB past what the census counted, and the
/// first thing to rule in or out is the blocks' unused share.
String blocksLine(GpuAllocatorBlocks? blocks) => switch (blocks) {
  null => 'GPU blocks  —',
  (:final reserved, :final allocated, :final blocks, views: _) =>
    'GPU blocks  taken ${_DebugText.mb(reserved)} MB  '
        'handed out ${_DebugText.mb(allocated)}  '
        'unused ${_DebugText.mb(reserved - allocated)}  '
        'in $blocks',
};

/// The engine's shaders' heap of views, on the engine's row
/// ([GpuAllocatorBlocks]): the most it has had given out at once, of all
/// it holds — none said where no blocks were read, or the device makes no
/// such heap.
///
/// 🔬an-empty-project-already-holds-1-8-gb (브러시/렌더링
/// 2026-12-12): the engine made the heap smaller than wgpu's default
/// (rust/src/device.rs `VIEWS`), and one run out refuses the next bind
/// group — this is what a heavy file's work is read by against it. On the
/// engine's row, not a row of its own: the memory column at its longest
/// fills the Galaxy Tab's height, and the blocks' row its width.
String viewsWords(GpuAllocatorBlocks? blocks) => switch (blocks?.views) {
  null => 'views —',
  (:final most, :final held) => 'views $most/$held',
};

/// Whose the app's memory is, mapping by mapping, where the OS keeps that
/// account ([MemoryCensus.mappings]): how long the engine's read took, then
/// a row for each mapping it names — [mappingsNamed] rows, whatever it
/// said, so they stand where they stood (⛔없다가 생기는 UI 금지). A name
/// keeps its end, where a path says its file, to the room of a row on the
/// Galaxy Tab (🗣️관제 2026-11-24: 「갤탭 한 화면에 잘림 없이」) — the
/// engine names a mapping as the OS does, at any length.
///
/// 🗣️The user's home in a name is written `~` ([homeFolded]) before the
/// name is cut, so the cut keeps the folders under it — card
/// the-failed-copy-picker-and-file-errors-show-the-users-folder-Q1 = c
/// (유저 2026-12-15: 「디버그창만 접음」): a file the app maps from the
/// user's own folders names the user on a window sent as a picture.
List<String> mappingLines(String? said) {
  final parts = said?.split('  ') ?? const <String>[];
  final read = parts.lastOrNull;
  final timed = read?.startsWith('read ') ?? false;
  final named = timed ? parts.take(parts.length - 1).toList() : parts;
  return [
    ' maps   ${timed ? read : '—'}',
    for (var at = 0; at < mappingsNamed; at += 1)
      '  ${at < named.length ? _endOf(homeFolded(named[at])) : '—'}',
  ];
}

/// How many mappings the engine names: its `MAPPINGS_NAMED`
/// (native/memory/src/lib.rs).
const int mappingsNamed = 4;

/// A mapping's `name MiB` with the name cut to its last [_nameRoom]
/// characters.
String _endOf(String mapping) {
  final at = mapping.lastIndexOf(' ');
  final name = at < 0 ? mapping : mapping.substring(0, at);
  final kept = name.length <= _nameRoom
      ? name
      : '…${name.substring(name.length - _nameRoom + 1)}';
  return at < 0 ? kept : '$kept${mapping.substring(at)}';
}

const int _nameRoom = 40;

/// A holder's lines: its sum, then its parts [partsALine] to a line under
/// it — as many lines as it has parts for, whatever they hold, so its rows
/// stand where they stood (⛔없다가 생기는 UI 금지) and none runs past its
/// column on the Galaxy Tab's screen (관제 2026-11-24: 「잘림 없음」).
List<String> itemLines(MemoryCensusItem item) => [
  '  ${item.id} ${_DebugText.mb(item.bytes)}',
  for (var at = 0; at < item.parts.length; at += partsALine)
    '      ${[
      for (final part in item.parts.skip(at).take(partsALine))
        '${part.name} ${_DebugText.mb(part.bytes)}',
    ].join(' · ')}',
];

/// How many of a holder's parts a line of [itemLines] says.
const int partsALine = 3;

/// The ceilings the census's holders are kept under, as the memory tab's
/// allowance set them (`EditorSessionManager._applyCacheBudgets`): the
/// frames played ahead — every open project's own share, in all —, the
/// canvas's tile pictures and the engine's slots of them, the undo, and
/// the factor the allowance scales the device's laws by. 🗣️관제 2026-11-24
/// (H74, a cut on the Galaxy Tab played with frames missing): whether a
/// budget or a cost is short is read beside what the holders hold.
List<String> budgetLines(Iterable<EditorSessionManager> sessions) {
  String mb(int bytes) => _DebugText.mb(bytes);
  final playback = sessions.fold(
    0,
    (sum, session) =>
        sum + session.playbackRig.playbackCache.playbackCacheByteBudget,
  );
  final undo = sessions.firstOrNull?.historyManager.byteBudget;
  return [
    'BUDGET  playback ${sessions.isEmpty ? '—' : mb(playback)}  '
        'tiles ${mb(TilePictureBudget.instance.byteBudget)}  '
        'undo ${undo == null ? '—' : mb(undo)} MB  '
        'allowance ×${MemoryAllowance.factor.value.toStringAsFixed(2)}',
  ];
}

/// How many of the submits an engine [told] of
/// (`GpuEngine.unfinishedSubmits`) the GPU has not said it finished: the
/// lines that end so. The finished it tells before them, each with how
/// long it was out, are none of these — ↩️every line was counted, and the
/// one finished it told read as a submit not finished.
int unfinishedIn(String told) =>
    told.split('\n').where((line) => line.endsWith(' unfinished')).length;

/// One submit an engine [told] of (`GpuEngine.unfinishedSubmits`): where
/// in the engine it was made — its file's last two parts and its line —
/// and how long it was out, in microseconds; null while the GPU has not
/// said it finished it.
typedef SubmitTold = ({String place, int? outMicros});

final RegExp _submitTold = RegExp(
  r'^submit #\d+ at -?\d+ (\S+) dispatches=\d+ groups=\d+ '
  r'(?:unfinished|heard=\+(-?\d+) (?:done|last-done))$',
);

/// The submits [told] of, as it tells them — a line that is none is left
/// out.
List<SubmitTold> submitsIn(String told) => [
  for (final line in told.split('\n'))
    if (_submitTold.firstMatch(line) case final said?)
      (
        place: _lastTwoParts(said.group(1)!),
        outMicros: switch (said.group(2)) {
          final out? => int.parse(out),
          null => null,
        },
      ),
];

String _lastTwoParts(String place) {
  final parts = place.split(RegExp(r'[/\\]'));
  return parts.length <= 2
      ? place
      : parts.sublist(parts.length - 2).join('/');
}

/// How many of the longest a line of the window shows, how many places
/// of an engine's submits, and how long a place is shown at most — its
/// tail, where the file and the line are: what a row holds, and fits
/// its column with (the_debug_window_fits_the_galaxy_tab_test.dart).
const int longestShown = 3;
const int placesShown = 2;
const int placeShown = 24;

/// The lines of the longest frames since the window's reset
/// ([FrameStats.forgetTheLongest]) — eight, each there whatever was told,
/// `—` where nothing was:
/// - the pointer's longest waits to be dealt with, milliseconds each and
///   when it was stamped ([PointerClock.longestWaits]);
/// - Flutter's longest builds, as much, and when each began — what its
///   frames held the UI's thread ([FrameStats.longestBuilds]);
/// - Flutter's longest rasters, as much;
/// - the screens' longest finishes, as much;
/// - of the longest of those, the submits its engine had heard finished,
///   the longest out first, each its place and milliseconds out;
/// - its finish part by part, and its engine's submits not finished then
///   ([longestFinishIn]);
/// - the most submits the engine was behind, and when;
/// - how many of those were made at each place.
///
/// 🗣️관제 2026-12-01 (cards the-first-stroke-on-a-cel-just-moved-to-
/// stalls-a-fifth-of-a-second, a-transform-drag-over-folder-rows-draws-a-
/// frame-in-a-third-of-a-second): what tells a stall of Flutter's own
/// from one the GPU was at the engine's work through — a raster as long
/// with no screen's frame as long beside it is Flutter's own.
List<String> longestLines() {
  String each<T>(TheLongest<T> longest, int Function(T one) at) =>
      longest.all.isEmpty
      ? '—'
      : longest.all
            .take(longestShown)
            .map((one) => '${_ms(one.micros)}@${_clock(at(one.what))}')
            .join('  ');
  final ups = ScreenTexture.longestUps.all;
  return [
    ' long   input  ${each(PointerClock.longestWaits, (one) => one.atMicros)}',
    ' long   build  ${each(FrameStats.longestBuilds, (one) => one.atMicros)}',
    ' long   raster ${each(FrameStats.longestRasters, (one) => one.atMicros)}',
    ' long   screen ${each(ScreenTexture.longestUps, (one) => one.atMicros)}',
    '        ${longestOutIn(ups.firstOrNull?.what.submits ?? '')}',
    '        ${longestFinishIn(ups.firstOrNull?.what)}',
    ..._behindMostTold(),
  ];
}

/// What the screens' longest frame ([longest]) took to finish, part by
/// part as its finish said them ([ScreenFinish]) — the engine's queue,
/// the GPU, hearing so, the canvas's other pictures —, then how many of
/// its engine's submits were not finished as it went up: `—` where no
/// frame was told, and its parts `—` where its finish said none.
///
/// 🔬브러시/렌더링 2026-12-08 (card a-conte-scrub-over-a-cut-ol-reset-
/// the-gpu-driver-on-the-main-pc): a conte scrub's longest frame had a
/// submit out 41 ms whose GPU work took 6 — and what the rest was, its
/// queue on the engine's thread, the driver's wait or the hearing, the
/// finish already kept and this window did not say.
@visibleForTesting
String longestFinishIn(ScreenLong? longest) {
  if (longest == null) {
    return '—';
  }
  final parts = switch (longest.up.went) {
    null => 'finish —',
    final went => [
      for (final (name, micros) in finishPartsNamed(
        queued: went.queued,
        polled: went.polled,
        heard: went.heard,
        together: went.together,
      ))
        '$name ${_ms(micros)}',
    ].join('  '),
  };
  return '$parts  unfinished ${unfinishedIn(longest.submits)}';
}

/// The submits [told] says the engine heard finished, the longest out
/// first — of two as long, the one told first: each its place and the
/// milliseconds it was out.
@visibleForTesting
String longestOutIn(String told) {
  final finished = [
    for (final submit in submitsIn(told))
      if (submit.outMicros case final out?) (place: submit.place, out: out),
  ];
  mergeSort(finished, compare: (a, b) => b.out.compareTo(a.out));
  return finished.isEmpty
      ? '—'
      : finished
            .take(placesShown)
            .map((submit) => '${_tail(submit.place)} +${_ms(submit.out)}')
            .join('  ');
}

/// The most submits the engine was behind ([FrameStats.behindMost]) and
/// when, then — a row of its own — how many of those not finished then
/// were made at each place: the place of the most first, and of two of
/// as many the one told first.
List<String> _behindMostTold() {
  final most = FrameStats.behindMost.all.firstOrNull;
  if (most == null) {
    return const [' behind most —', '        —'];
  }
  final madeAt = <String, int>{};
  for (final submit in submitsIn(most.what.submits)) {
    if (submit.outMicros == null) {
      madeAt.update(submit.place, (count) => count + 1, ifAbsent: () => 1);
    }
  }
  final places = madeAt.entries.toList();
  mergeSort(places, compare: (a, b) => b.value.compareTo(a.value));
  return [
    ' behind most ${most.micros}@${_clock(most.what.atMicros)}',
    '        ${places.isEmpty ? '—' : [
          for (final MapEntry(:key, :value) in places.take(placesShown))
            '${_tail(key)}×$value',
        ].join('  ')}',
  ];
}

/// [place] as a row shows it: its last [placeShown] characters, where
/// its file and line are.
String _tail(String place) => place.length <= placeShown
    ? place
    : place.substring(place.length - placeShown);

/// [micros] in whole milliseconds.
String _ms(int micros) => '${(micros / 1000).round()}';

/// [micros] since 1970 as this machine's clock reads, within its hour:
/// `MM:SS.mmm` — what tells one row's frame from another's, and a
/// stall from what the hand did then.
String _clock(int micros) {
  final at = DateTime.fromMicrosecondsSinceEpoch(micros);
  String two(int part) => '$part'.padLeft(2, '0');
  return '${two(at.minute)}:${two(at.second)}'
      '.${'${at.millisecond}'.padLeft(3, '0')}';
}

/// What the engine says of itself and keeps count of that no other line
/// shows: its adapter, whether its device went and why, the waits past
/// their limit, the submits not finished; what it says the frames'
/// pictures hold by its own count — their pages made, every screen, every
/// chain held — beside the census's holders of them; the slots of the
/// app's ledger, the strokes' dabs and the screens' shows in all, the OS's
/// ceiling for the app; the screens open, and how many were opened and
/// freed in all; and the watches: the raster thread, the screen's pixel,
/// the surfaces on the device grid. 🗣️관제 2026-11-24 (the card's
/// list of what nothing showed): 「기본이 싣는 것」 — every one is loaded,
/// and only the test seams of one thread's contract stay out.
///
/// 🗣️관제 2026-12-01 (card the-first-stroke-on-a-cel-just-moved-to-stalls-
/// a-fifth-of-a-second): a release run with this window shut stalled at
/// a first stroke, and whether a screen was opened in it could not be
/// counted — the engine's own tally of its surfaces runs only while this
/// window times it. The screens' comings are counted at each, timed or
/// not ([ScreenTexture.comingsInAll]): read here before and after, the
/// window opened once the stall is over.
List<String> engineLines({GpuAllocatorBlocks? blocks}) {
  final engine = appGpuEngineOpen.value;
  final unfinished = unfinishedIn(engine?.unfinishedSubmits ?? '');
  final limit = QaMemory.appMemoryLimitBytes;
  final grid = DeviceGridAudit.sweep();
  final (:opened, :freed) = ScreenTexture.comingsInAll;
  String mb(int? bytes) => bytes == null ? '—' : _DebugText.mb(bytes);
  return [
    if (engine == null) 'ENGINE  —',
    if (engine != null) ...[
      'ENGINE  ${engine.adapterName}  ${viewsWords(blocks)}',
      ' state  gone ${engine.isGone ? engine.wentBy.name : 'no'}  '
          'late waits ${engine.waitsPastTheirLimit}  '
          'unfinished $unfinished',
    ],
    ' says   picture pages ${mb(engine?.pictureBytes)}  '
        'screens ${mb(GpuScreen.liveBytes)}  '
        'chains held ${mb(GpuHeldChains.liveBytes)} MB',
    ' ledger slots ${EngineTileLedger.opened?.slotCount ?? '—'}  '
        'dabs ${StrokeSteps.dabsCounted}  '
        'screens shown ${ScreenAsked.shows}  '
        'app limit ${limit == null ? '—' : '${mb(limit)} MB'}',
    ' screens open ${opened - freed}  opened $opened  freed $freed  '
        'surfaces going $surfacesGoing',
    ...longestLines(),
    ' watch  raster ${RasterWatch.stood.value == null ? 'drawing' : 'stood'}  '
        'pixel ${ScreenCanary.notSaid.value == null ? 'said' : 'not said'}  '
        'beneath ${BeneathTheWindow.inAWord}  '
        'grid on ${grid.onGrid} off ${grid.violations.length} '
        'unmeasured ${grid.unmeasurable}',
  ];
}

/// Every line the window shows, as text — what its copy button takes:
/// the head's, then each column's as the column says it, the inspector's
/// panel's as it writes them ([InputInspectorPanel.textLines]) — and the
/// newest stroke point by point, which no column shows
/// ([InputInspector.strokeLines]).
List<String> everyLine(DebugReading reading) => [
  bottleneckWords(reading.stats),
  ...timeLines(reading),
  ...memoryColumnLines(reading),
  ...systemLines(reading.paths),
  ...InputInspectorPanel.textLines(),
  ...reading.press,
  ...reading.caught,
  ...cacheLines(reading),
  ...InputInspector.strokeLines(),
];

/// The time column's lines: the frame clock's, the screens', the GPU's,
/// the playback warmer's, the engine's places, then the engine's own.
List<String> timeLines(DebugReading reading) {
  final stats = reading.stats;
  return [
    if (stats == null) ...FrameStatsLines.none,
    if (stats != null) ...[
      ...FrameStatsLines.frame(stats),
      ...FrameStatsLines.screen(stats),
      ...FrameStatsLines.gpu(stats),
      ...FrameStatsLines.warm(stats),
    ],
    ...EngineStages.lines(reading.stages, clocked: reading.clocked),
    ...reading.engine,
  ];
}

/// The memory column's lines: the census's, what the newest stroke did by
/// the span — counted with this window shut too ([StrokeByTheSpan]) —,
/// then the pointer and the strokes.
List<String> memoryColumnLines(DebugReading reading) {
  final stats = reading.stats;
  return [
    ...memoryLines(reading.census),
    blocksLine(reading.blocks),
    ...reading.budgets,
    ...reading.stroke,
    if (stats != null) ...FrameStatsLines.stroke(stats),
  ];
}

/// Flutter's caches and the surfaces out of its hands — under the input
/// inspector's panel, at the system column's foot.
///
/// ↩️They stood at the memory column's foot until F-642's three span rows
/// (d047a617b, 2026-12-04) ran that column 8 px past the Galaxy Tab's
/// screen (관제 2026-11-24: 「갤탭 한 화면에 잘림 없이」); the system
/// column had the room. Under the panel, not over it: they come with the
/// first frame's figures, and the panel's buttons do not move when they
/// do.
List<String> cacheLines(DebugReading reading) => [
  if (reading.stats case final stats?) ...FrameStatsLines.caches(stats),
];

/// What the app runs on: the report Preferences ▸ System shows
/// ([collectRuntimePathReport] — the same code), a line each.
List<String> systemLines(List<RuntimePathEntry> paths) => [
  'SYSTEM',
  for (final entry in paths)
    '  ${entry.subsystem}: ${entry.active}'
        '${entry.isPrimary ? '' : '  (fallback)'}',
];

/// A column's backdrop and margins.
class _Column extends StatelessWidget {
  const _Column({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    // The backdrop takes no pointer: a column's ground is not a control,
    // and what passes it reaches the canvas under the window.
    return Padding(
      padding: const EdgeInsets.all(4),
      child: Stack(
        children: [
          const Positioned.fill(
            child: IgnorePointer(child: ColoredBox(color: _DebugText.panel)),
          ),
          Padding(
            // Less above and below than beside: the three columns fill the
            // Galaxy Tab's screen, and the strips' pills took 2 px more of it
            // (F-750, 2026-12-25).
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            ),
          ),
        ],
      ),
    );
  }
}

/// Lines of text, each its own row — one line each where they are figures
/// laid to fit ([wraps] false), each wrapped where they are words a report
/// says as they come.
class _Lines extends StatelessWidget {
  const _Lines(this.lines, {this.wraps = false});

  final List<String> lines;
  final bool wraps;

  @override
  Widget build(BuildContext context) {
    return Column(
      key: DebugWindow.linesKey,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in lines)
          if (wraps)
            Text(line)
          else
            Text(
              line,
              maxLines: 1,
              overflow: TextOverflow.clip,
              softWrap: false,
            ),
      ],
    );
  }
}

/// A sum's parts in a reading of the frame statistics.
typedef _PartsOf = List<DebugPart> Function(FrameStatsSnapshot stats);

/// The frame's time: the graph of the window's frames, a frame's parts as
/// bars that add up, the frame clock's and the screens' lines, the GPU and
/// the shaders, and the engine's places.
class _TimeColumn extends StatelessWidget {
  const _TimeColumn({required this.reading});

  final DebugReading reading;

  @override
  Widget build(BuildContext context) {
    final stats = reading.stats;
    final budget = stats == null ? 0.0 : 1000 / math.max(1, stats.displayHertz);
    return _Column(
      children: [
        SizedBox(
          height: 64,
          width: double.infinity,
          child: CustomPaint(
            painter: _FrameGraph(
              frames: stats?.frameTotals ?? const [],
              screens: stats?.screenTotals ?? const [],
              budget: budget,
            ),
          ),
        ),
        for (final (title, partsOf) in const <(String, _PartsOf)>[
          ('FRAME', framePartsOf),
          ('SCREEN', screenPartsOf),
          ('FINISH', finishPartsOf),
        ])
          _SumBar(
            title: title,
            parts: stats == null ? const [] : partsOf(stats),
            budget: budget,
          ),
        _Lines(timeLines(reading)),
      ],
    );
  }
}

/// The app's memory: the census, every holder with its parts and the rest,
/// as a bar and as lines — then the pointer, the strokes and the caches.
class _MemoryColumn extends StatelessWidget {
  const _MemoryColumn({required this.reading});

  final DebugReading reading;

  @override
  Widget build(BuildContext context) {
    final census = reading.census;
    return _Column(
      children: [
        _BytesBar(
          items: census.items,
          whole: census.footprintBytes,
        ),
        _Lines(memoryColumnLines(reading)),
      ],
    );
  }
}

/// What the app runs on and what the platform delivers: the runtime path
/// report, the probe of whether Flutter shows the bytes the engine wrote,
/// the input inspector's panel — its size its own (canvas base,
/// 2026-11-24: 「바깥 틀 없음 · 폭 560 × 26줄」) — and Flutter's caches
/// ([cacheLines]).
class _SystemColumn extends StatelessWidget {
  const _SystemColumn({required this.reading});

  final DebugReading reading;

  @override
  Widget build(BuildContext context) {
    return _Column(
      children: [
        IgnorePointer(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Lines(systemLines(reading.paths), wraps: true),
              const ScreenCheck(),
            ],
          ),
        ),
        const InputInspectorPanel(),
        // What came after the newest press ([PressAftermath]), its rows
        // always there — over the caches, which come with the first
        // frame's figures, so they do not move when those do.
        IgnorePointer(child: _Lines(reading.press)),
        // The errors caught and gone on past ([CaughtErrors], F-655-Q1),
        // their rows always there, under the press's for the same reason.
        IgnorePointer(child: _Lines(reading.caught)),
        IgnorePointer(child: _Lines(cacheLines(reading))),
      ],
    );
  }
}

/// A sum as a bar of its parts, against the frame's budget, and its parts
/// in words under it — the row always there, its parts none till said.
class _SumBar extends StatelessWidget {
  const _SumBar({
    required this.title,
    required this.parts,
    required this.budget,
  });

  final String title;
  final List<DebugPart> parts;
  final double budget;

  @override
  Widget build(BuildContext context) {
    final whole = parts.fold(0.0, (sum, part) => sum + part.value);
    final words = parts.isEmpty
        ? '—'
        : '${_DebugText.ms(whole)} ms = ${[
            for (final part in parts) '${part.name} ${_DebugText.ms(part.value)}',
          ].join(' + ')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$title  $words', maxLines: 1, overflow: TextOverflow.clip, softWrap: false),
        SizedBox(
          height: 8,
          width: double.infinity,
          child: CustomPaint(
            painter: _BarPainter(
              values: [for (final part in parts) part.value],
              scale: math.max(whole, budget) * 1.1,
              mark: budget,
            ),
          ),
        ),
        const SizedBox(height: 3),
      ],
    );
  }
}

/// The RAM's sum as a bar of its holders, the rest grey at its end.
class _BytesBar extends StatelessWidget {
  const _BytesBar({required this.items, required this.whole});

  final List<MemoryCensusItem> items;
  final int whole;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: SizedBox(
        height: 8,
        width: double.infinity,
        child: CustomPaint(
          painter: _BarPainter(
            values: [for (final item in items) item.bytes.toDouble()],
            scale: whole.toDouble(),
            restUpTo: whole.toDouble(),
          ),
        ),
      ),
    );
  }
}

/// Parts laid end to end, coloured in turn: past them, up to [restUpTo],
/// the rest in grey; across them at [mark], the budget.
class _BarPainter extends CustomPainter {
  const _BarPainter({
    required this.values,
    required this.scale,
    this.mark,
    this.restUpTo,
  });

  final List<double> values;
  final double scale;
  final double? mark;
  final double? restUpTo;

  @override
  void paint(Canvas canvas, Size size) {
    if (scale <= 0) {
      return;
    }
    double x(double value) => size.width * value / scale;
    var at = 0.0;
    for (var i = 0; i < values.length; i++) {
      final paint = Paint()
        ..color = _DebugText.parts[i % _DebugText.parts.length];
      canvas.drawRect(
        Rect.fromLTWH(x(at), 0, x(values[i]), size.height),
        paint,
      );
      at += values[i];
    }
    final rest = restUpTo;
    if (rest != null && rest > at) {
      canvas.drawRect(
        Rect.fromLTRB(x(at), 0, x(rest), size.height),
        Paint()..color = _DebugText.rest,
      );
    }
    final budget = mark;
    if (budget != null && budget > 0) {
      canvas.drawRect(
        Rect.fromLTWH(x(budget) - 1, 0, 2, size.height),
        Paint()..color = _DebugText.budget,
      );
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.scale != scale ||
      old.mark != mark ||
      old.restUpTo != restUpTo ||
      !listEquals(old.values, values);
}

/// The window's frames, oldest first: each frame's latency a bar, each
/// engine screen frame's way up a line over them, the budget across.
class _FrameGraph extends CustomPainter {
  const _FrameGraph({
    required this.frames,
    required this.screens,
    required this.budget,
  });

  final List<double> frames;
  final List<double> screens;
  final double budget;

  @override
  void paint(Canvas canvas, Size size) {
    final top = [budget * 2, ...frames, ...screens].reduce(math.max);
    if (top <= 0) {
      return;
    }
    double y(double millis) => size.height * (1 - millis / top);
    if (frames.isNotEmpty) {
      final width = size.width / frames.length;
      final bar = Paint()..color = _DebugText.parts[0];
      for (var i = 0; i < frames.length; i++) {
        canvas.drawRect(
          Rect.fromLTRB(i * width, y(frames[i]), (i + 1) * width, size.height),
          bar,
        );
      }
    }
    if (screens.length > 1) {
      final step = size.width / (screens.length - 1);
      final line = Path()..moveTo(0, y(screens.first));
      for (var i = 1; i < screens.length; i++) {
        line.lineTo(i * step, y(screens[i]));
      }
      canvas.drawPath(
        line,
        Paint()
          ..color = _DebugText.parts[1]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
    canvas.drawRect(
      Rect.fromLTWH(0, y(budget) - 0.5, size.width, 1),
      Paint()..color = _DebugText.budget,
    );
  }

  @override
  bool shouldRepaint(_FrameGraph old) =>
      old.budget != budget ||
      !listEquals(old.frames, frames) ||
      !listEquals(old.screens, screens);
}
