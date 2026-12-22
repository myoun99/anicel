import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../native/app_gpu_engine.dart';
import '../diagnostics/memory_census.dart';
import '../editor_session_manager.dart';
import '../text/app_strings.dart';
import '../text/text_measure.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icon_button.dart';
import '../widgets/drag_value_label.dart';
import '../widgets/field_slider.dart';
import '../widgets/settings_rows.dart' show settingsHelpTooltip;
import '../session/cache_budgets.dart';
import '../../services/persistence/app_memory_settings.dart';

/// Preferences ▸ Memory: what this app is holding in RAM, live.
///
/// 유저 2026-08-28: 「이 앱이 쓰는 메모리의 총합. 그리고 추가적으로 거기서
/// 어떤항목이 얼만큼 차지하는지도 보여주고」 and 「라이브로(위아래 봉이
/// 늘어나고 줄어드는 실시간)」.
///
/// ⚠️THE TWO TOTALS ARE DIFFERENT ON PURPOSE, and that was the user's own
/// question: 「os합이랑 우리가 쓰는 합이랑 다르다면 os합 보여주고 우리가쓰는
/// 합 보여주고 그 합 안에서 항목 나눠서 보여줌」. They cannot be made equal —
/// the process holds the Flutter engine, Skia, the Dart heap, the binary
/// and the embedded typefaces, none of which this app allocates. So the
/// bar shows the WHOLE process, splits it into what we can account for and
/// what we cannot, and breaks items out inside ours.
///
/// 🗣️TWO COLUMNS WHERE THE GPU HAS MEMORY OF ITS OWN (유저 2026-11-16,
/// vram-in-use-shown-in-the-memory-tab, on a screenshot: 「막대가 vram막대
/// 표시되는거맞나? … 외장gpu면 영역 제대로 나눠서 왼쪽에 RAM, 오른쪽에 VRAM
/// … 기기 메모리는 그리고 RAM 설정이니까 제대로 RAM 항목안에」 — Q3 「C · 칸마다
/// 내역, 허용치로 묶음」, Q5 「C-1 · 이름 옆에 막대」, drawn before it was built
/// and built as drawn). The RAM and the VRAM are ONE column shape, row for
/// row — 「ram의 앱 허용치랑 vram의 os 예산 중 … 행/열 느낌이라던가 막대의
/// ui라던가 너무 다르잖아 … 최대한 통일감」: the device's whole, the ceiling on
/// a bar of that scale, what this app uses, the live bar, its legend, what
/// is left, and the holdings in the two groups the allowance draws
/// ([_MemoryColumn]) — the VRAM's under the RAM's in a window too narrow
/// for the two ([_ByRoom]). One column where the GPU shares the RAM
/// ([MemoryCensus.gpuMemoryIsRam]); Q4: where the OS says nothing of the
/// GPU's memory (Android, Linux) the VRAM column stands all the same, its
/// OS figures 「—」.
class MemorySettingsSection extends StatefulWidget {
  const MemorySettingsSection({
    super.key,
    required this.session,
    required this.openSessions,
  });

  final EditorSessionManager session;

  /// Every open project — the census adds them all up (I-7).
  final Iterable<EditorSessionManager> openSessions;

  @override
  State<MemorySettingsSection> createState() => _MemorySettingsSectionState();
}

class _MemorySettingsSectionState extends State<MemorySettingsSection> {
  /// Slow enough to read, fast enough to watch a cache fill. The audio
  /// monitor's 33ms is for a meter you play against; this is a number you
  /// look at.
  static const Duration _interval = Duration(milliseconds: 500);

  Timer? _timer;
  MemoryCensus? _census;

  /// The largest process total seen while this panel has been open — the
  /// RAM's live bar's ceiling.
  ///
  /// ⛔A bar scaled to the CURRENT total can only ever be full, so it would
  /// never move; scaled to the device's RAM it would never leave the
  /// bottom. A high-water mark is the only scale on which the thing the
  /// user asked to watch — growing and shrinking — is visible.
  int _peakBytes = 1;

  /// The same for the VRAM's live bar: the most of the GPU's own memory
  /// this app was seen to use — or to hold in the rows that name it, where
  /// the OS says no use.
  int _videoPeakBytes = 1;

  @override
  void initState() {
    super.initState();
    _sample();
    _timer = Timer.periodic(_interval, (_) => _sample());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _sample() {
    if (!mounted) {
      return;
    }
    final census = collectMemoryCensus(widget.openSessions);
    setState(() {
      _census = census;
      _peakBytes = math.max(_peakBytes, census.footprintBytes);
      _videoPeakBytes = math.max(
        _videoPeakBytes,
        census.videoMemory?.used ?? census.videoTrackedBytes,
      );
    });
  }

  /// [bytes] in megabytes, 「—」 where nothing says it.
  static String _mb(int? bytes) => bytes == null
      ? '—'
      : '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';

  /// 🗣️memory-tab-moves-undo-and-playback-cache-to-a-top-row-Q2 (유저
  /// 2026-12-05, A): 「RAM도 정확한 이름으로」 — the four rows whose names said
  /// other than what they count were renamed to it: 「그림 원본」 (the drawn
  /// pixels and their records, beside 「그림 캐시」), 「참조 동영상 프레임」
  /// (its decoded pictures, not the file), 「그 밖(엔진·Dart·글꼴)」 (the
  /// rest of the process, the project's Dart memory with it) and its VRAM
  /// twin 「그 밖(엔진·드라이버)」, and the group 「앱 허용치 안」 beside
  /// 「앱 허용치 밖」. ↩️「그림」 · 「참조 동영상」 · 「엔진·폰트·프레임워크」 ·
  /// 「엔진·드라이버·프레임워크」 · 「앱 허용치가 천장을 거는 것」.
  ///
  /// With each name what the row counts, said on its hover (🗣️F-696-Q1,
  /// 유저 2026-12-14 「툴팁도 a로」 — every name of the tab, as 「재생 캐시」's).
  ({String label, String? help}) _namedFor(String id) {
    final strings = AppText.strings;
    return switch (id) {
      'drawings' => (
        label: strings.memoryItemDrawings,
        help: strings.memoryItemDrawingsHelp,
      ),
      'sheetInk' => (
        label: strings.memoryItemSheetInk,
        help: strings.memoryItemSheetInkHelp,
      ),
      'undo' => (
        label: strings.memoryItemUndo,
        help: strings.memoryItemUndoHelp,
      ),
      // 🗣️memory-tab-moves-undo-and-playback-cache-to-a-top-row-Q1 (유저
      // 2026-12-05, B 「그림 캐시」): 「아래줄만 그림캐시로」 — the top row's
      // seconds stay 「재생 캐시」. ↩️「프레임 이미지」.
      'framePictures' => (
        label: strings.memoryItemFramePictures,
        help: strings.memoryItemFramePicturesHelp,
      ),
      'brushTips' => (
        label: strings.memoryItemBrushTips,
        help: strings.memoryItemBrushTipsHelp,
      ),
      'panelRasters' => (
        label: strings.memoryItemPanelRasters,
        help: strings.memoryItemPanelRastersHelp,
      ),
      'viewerPages' => (
        label: strings.memoryItemViewerPages,
        help: strings.memoryItemViewerPagesHelp,
      ),
      'imageCache' => (
        label: strings.memoryItemImageCache,
        help: strings.memoryItemImageCacheHelp,
      ),
      'storyboardThumbnails' => (
        label: strings.memoryItemStoryboardThumbnails,
        help: strings.memoryItemStoryboardThumbnailsHelp,
      ),
      'sheetImages' => (
        label: strings.memoryItemSheetImages,
        help: strings.memoryItemSheetImagesHelp,
      ),
      'textImages' => (
        label: strings.memoryItemTextImages,
        help: strings.memoryItemTextImagesHelp,
      ),
      'strokePreviews' => (
        label: strings.memoryItemStrokePreviews,
        help: strings.memoryItemStrokePreviewsHelp,
      ),
      'timelineTiles' => (
        label: strings.memoryItemTimelineTiles,
        help: strings.memoryItemTimelineTilesHelp,
      ),
      'moviePictures' => (
        label: strings.memoryItemMoviePictures,
        help: strings.memoryItemMoviePicturesHelp,
      ),
      'movieDecoders' => (
        label: strings.memoryItemMovieDecoders,
        help: strings.memoryItemMovieDecodersHelp,
      ),
      'tileImages' => (
        label: strings.memoryItemTileImages,
        help: strings.memoryItemTileImagesHelp,
      ),
      'engineScratch' => (
        label: strings.memoryItemEngineScratch,
        help: strings.memoryItemEngineScratchHelp,
      ),
      'gpuInSystem' => (
        label: strings.memoryItemGpuInSystem,
        help: strings.memoryItemGpuInSystemHelp,
      ),
      _ => (label: id, help: null),
    };
  }

  /// A column's holdings as its rows, and [rest] — what no row names — last
  /// among them, named [restLabel] and said by [restHelp].
  List<_Holding> _holdings(
    List<MemoryCensusItem> items,
    String restLabel,
    String restHelp,
    int? rest,
  ) => [
    for (final item in items)
      (
        id: item.id,
        named: _namedFor(item.id),
        bytes: item.bytes,
        pinned: item.detail,
      ),
    (
      id: null,
      named: (label: restLabel, help: restHelp),
      bytes: rest,
      pinned: null,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final strings = AppText.strings;
    final census = _census;
    // ⛔The layout is the same whether or not a sample has landed: the
    // space is reserved and only the numbers change (the app's no-UI-that-
    // pops-into-existence rule).
    final footprint = census?.footprintBytes ?? 0;
    final tracked = census?.trackedBytes ?? 0;
    final untracked = census?.untrackedBytes ?? 0;
    final device = census?.deviceBytes;
    final automatic = widget.session.automaticAllowance;
    final shared =
        census?.gpuMemoryIsRam ??
        texturesAreInTheRamFigure(appGpuVideoMemory);
    // ONE label width for the ceilings of both columns, so their bars start
    // and end where each other's do.
    final ceilingLabels = TextStyle(fontSize: 12, color: AppColors.textDim);
    final ceilingLabelWidth = TextMeasure(
      context,
      DefaultTextStyle.of(context).style.merge(ceilingLabels),
    ).widest([
      strings.memoryAllowance,
      if (!shared) strings.memoryBudget,
    ]).ceilToDouble();

    return ValueListenableBuilder<AppMemorySettings>(
      valueListenable: AppMemory.settings,
      builder: (context, memory, _) {
        final chosen = memory.allowanceBytes;
        final ram = _MemoryColumn(
          column: 'memory-ram',
          keyPrefix: 'memory',
          heading: strings.memoryRam,
          subheading: shared
              ? (
                  label: strings.memoryRamSharedWithGpu,
                  help: strings.memoryRamSharedWithGpuHelp,
                )
              : null,
          total: (
            label: strings.memoryDeviceTotal,
            help: strings.memoryDeviceTotalHelp,
          ),
          totalBytes: device,
          ceiling: _CeilingRow(
            named: (
              label: strings.memoryAllowance,
              help: strings.memoryAllowanceHelp,
            ),
            labelStyle: ceilingLabels,
            labelWidth: ceilingLabelWidth,
            bar: _AllowanceBar(
              allowanceBytes: chosen ?? automatic,
              floorBytes: CacheBudgets.floors.total,
              // An unknown device (no engine: tests, host runs) scales to
              // twice the automatic allowance.
              scaleBytes: device ?? automatic * 2,
              totalBytes: footprint,
              trackedBytes: tracked,
              // The allowance alone: the undo steps beside it stand.
              onChosen: (bytes) => widget.session.setMemorySettings(
                AppMemory.settings.value.copyWith(allowanceBytes: bytes),
              ),
            ),
            // ⛔The button is always there and goes inert at the automatic
            // allowance rather than appearing when a value is chosen — no
            // UI that pops into existence.
            button: AppIconButton(
              keyValue: 'memory-allowance-automatic',
              tooltip: strings.memoryAllowanceAutomatic,
              size: AppIconButtonSize.dense,
              icon: const Icon(Icons.settings_backup_restore),
              onPressed: chosen != null
                  ? () => widget.session.setMemorySettings(
                      AppMemory.settings.value.copyWith(allowanceBytes: null),
                    )
                  : null,
              resets: true,
            ),
          ),
          used: (
            label: strings.memoryProcessTotal,
            help: strings.memoryProcessTotalHelp,
          ),
          usedBytes: footprint,
          trackedBytes: tracked,
          peakBytes: _peakBytes,
          rest: (
            label: strings.memoryUntracked,
            help: strings.memoryUntrackedHelp,
          ),
          restBytes: untracked,
          availableHelp: strings.memoryAvailableHelp,
          availableBytes: census?.availableBytes,
          holdings: _holdings(
            census?.items ?? const [],
            strings.memoryUntracked,
            strings.memoryUntrackedHelp,
            untracked,
          ),
          format: _mb,
        );
        final Widget body;
        if (shared) {
          body = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: ram.cells(),
          );
        } else {
          final video = census?.videoMemory;
          final videoTracked = census?.videoTrackedBytes ?? 0;
          final videoUntracked = census?.videoUntrackedBytes;
          final budget = video?.budget;
          final used = video?.used;
          final vram = _MemoryColumn(
            column: 'memory-vram',
            keyPrefix: 'memory-vram',
            heading: strings.memoryVram,
            total: (
              label: strings.memoryDeviceVram,
              help: strings.memoryDeviceVramHelp,
            ),
            totalBytes: video?.total,
            ceiling: _CeilingRow(
              named: (
                label: strings.memoryBudget,
                help: strings.memoryBudgetHelp,
              ),
              labelStyle: ceilingLabels,
              labelWidth: ceilingLabelWidth,
              bar: _BudgetBar(
                budgetBytes: budget,
                scaleBytes: video?.total ?? budget ?? _videoPeakBytes,
                totalBytes: used ?? videoTracked,
                trackedBytes: videoTracked,
              ),
            ),
            used: (
              label: strings.memoryGpuTotal,
              help: strings.memoryGpuTotalHelp,
            ),
            usedBytes: used,
            trackedBytes: videoTracked,
            peakBytes: _videoPeakBytes,
            rest: (
              label: strings.memoryVramUntracked,
              help: strings.memoryVramUntrackedHelp,
            ),
            restBytes: videoUntracked,
            availableHelp: strings.memoryVramAvailableHelp,
            availableBytes: budget == null || used == null
                ? null
                : math.max(0, budget - used),
            holdings: _holdings(
              census?.videoItems ?? const [],
              strings.memoryVramUntracked,
              strings.memoryVramUntrackedHelp,
              videoUntracked,
            ),
            format: _mb,
          );
          // 🗣️ROWS, NOT TWO COLUMNS SIDE BY SIDE (유저 2026-11-16: 「행/열
          // 느낌」): a row of the RAM's and the VRAM's stand in one table
          // row, as tall as the taller — a label that wraps on one side
          // moves both, and the rows stay level all the way down.
          final left = ram.cells();
          final right = vram.cells();
          assert(left.length == right.length, 'the columns are one shape');
          // The ceilings' bars stand level where one side's name breaks and
          // the other's does not ([_CeilingRow]).
          Widget inRow(int row, Widget cell) => row == _MemoryColumn.ceilingRow
              ? TableCell(
                  verticalAlignment: TableCellVerticalAlignment.middle,
                  child: cell,
                )
              : cell;
          body = _ByRoom(
            sideBySide: Table(
              columnWidths: const {
                0: FlexColumnWidth(),
                1: FixedColumnWidth(_columnGap * 2 + 1),
                2: FlexColumnWidth(),
              },
              children: [
                for (var row = 0; row < left.length; row++)
                  TableRow(
                    children: [
                      inRow(row, left[row]),
                      const _Rule(),
                      inRow(row, right[row]),
                    ],
                  ),
              ],
            ),
            stacked: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [...left, const SizedBox(height: 24), ...right],
            ),
          );
        }
        return SingleChildScrollView(
          key: const ValueKey<String>('memory-settings-section'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [_settingsRow(memory), body],
          ),
        );
      },
    );
  }

  /// What this machine sets on the tab, on one row above the columns: how
  /// many steps the undo history keeps ([AppMemorySettings.undoSteps]) and
  /// how many seconds on from the playhead playback's pictures are made
  /// ([AppMemorySettings.aheadSeconds]) — each a number dragged, or typed
  /// on its pencil and held to its range.
  ///
  /// 🗣️memory-tab-moves-undo-and-playback-cache-to-a-top-row (유저
  /// 2026-12-05): 「실행취소랑 재생캐시랑 이 메모리쪽 상단에 새롭게 줄
  /// 만들어서 거기다 두도록. 아래쪽 메모리항목은 그냥 메모리 얼마나 쓰는지
  /// 보는곳임」 · 「위쪽줄에다가 재생캐시 10초 이런식이 확실하지않을까」 ·
  /// 「둘다 드래그가능한 숫자ui에, +랑 - 말고 연필버튼만 딱 두도록. 물론
  /// 연필로 수정할땐 최소/최대치 클램핑」. ↩️Each stood beside its holding's
  /// row as a bar with its ± (undo-history-limit-is-settable-Q1 · conte-view-
  /// playback-costs-three-times-the-cpu-on-a-1500-cut-file Q5, 12-04), and
  /// the bar squeezed the 프레임 이미지 label to a letter a line.
  ///
  /// The seconds are named 재생 캐시: they set how far ahead the pictures a
  /// run shows are made, never further (the 1500-cut file's Q4: 「언제나
  /// N초 앞까지만」).
  Widget _settingsRow(AppMemorySettings memory) {
    final strings = AppText.strings;
    void land(AppMemorySettings next) => widget.session.setMemorySettings(next);
    final undoSteps = _MemorySetting(
      keyValue: 'memory-undo-steps',
      label: strings.memoryItemUndo,
      help: strings.memoryUndoStepsHelp,
      value: memory.undoSteps,
      fewest: AppMemorySettings.fewestUndoSteps,
      most: AppMemorySettings.mostUndoSteps,
      readout: (steps) =>
          strings.memoryUndoStepsTemplate.replaceAll('{n}', '$steps'),
      unitsPerPixel: 1,
      // ⛔On release, as the allowance lands: a lower count lets the oldest
      // steps go for good, so a drag down and back up would have lost the
      // ones it passed.
      onLanded: (steps) =>
          land(AppMemory.settings.value.copyWith(undoSteps: steps)),
    );
    final playbackCache = _MemorySetting(
      keyValue: 'memory-playback-cache',
      label: strings.memoryPlaybackCache,
      // 🗣️F-696 (유저 2026-12-12): 「메모리의 재생캐시에 호버하면 뭔지 뜨게.
      // 설명이 툴팁으로 없으니 뭔지 모르겠음」.
      help: strings.memoryPlaybackCacheHelp,
      value: memory.aheadSeconds,
      fewest: AppMemorySettings.fewestAheadSeconds,
      most: AppMemorySettings.mostAheadSeconds,
      readout: (seconds) => strings.memoryPlaybackCacheTemplate.replaceAll(
        '{n}',
        '$seconds',
      ),
      unitsPerPixel: 1 / 4,
      // On release too: every landing applies every budget again.
      onLanded: (seconds) =>
          land(AppMemory.settings.value.copyWith(aheadSeconds: seconds)),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: _ByRoom(
        sideBySide: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: undoSteps),
            const SizedBox(width: _columnGap * 2 + 1),
            Expanded(child: playbackCache),
          ],
        ),
        stacked: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [undoSteps, playbackCache],
        ),
      ),
    );
  }
}

/// The room on each side of the rule between the RAM and the VRAM.
const double _columnGap = 28;

/// The tab's two columns [sideBySide] where there is room for the two, and
/// [stacked], the second under the first, where there is not.
///
/// 🚨preferences-input-names-squeeze-on-a-phone (12-22, measured on phones
/// 375 and 411 wide): side by side there a column was 111 to 217 wide, and
/// 「24455.1MB」 left 「Device memory」 beside it less than a word.
class _ByRoom extends StatelessWidget {
  const _ByRoom({required this.sideBySide, required this.stacked});

  final Widget sideBySide;
  final Widget stacked;

  /// The least the two stand side by side in — the longest words beside the
  /// widest figures still whole (the_settings_read_on_a_phone_test).
  static const double _least = 560;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        constraints.maxWidth >= _least ? sideBySide : stacked,
  );
}

/// The rule between the RAM and the VRAM, a row's height each — one line
/// down the table.
class _Rule extends StatelessWidget {
  const _Rule();

  @override
  Widget build(BuildContext context) => TableCell(
    verticalAlignment: TableCellVerticalAlignment.fill,
    child: Center(
      child: SizedBox(
        width: 1,
        height: double.infinity,
        child: ColoredBox(color: AppColors.hairline),
      ),
    ),
  );
}

/// The room a column keeps at its right for the ceiling's button — the
/// allowance's back-to-automatic; the budget's, none — so every figure and
/// both bars end where the ceiling's bar does.
final double _buttonSlot = AppIconButtonSize.dense.maxWidth;

/// A name on the tab, and what it counts — said on its hover
/// ([_helpedName]).
typedef _Named = ({String label, String? help});

/// One row of a column's holdings: a census row, or what no row names
/// (`id` null), its bytes null where nothing says them, and what of it is
/// on screen now — null where the row counts no such part.
typedef _Holding = ({String? id, _Named named, int? bytes, int? pinned});

/// [named]'s label in [style], what it counts said on its hover
/// ([settingsHelpTooltip]) — the hover the text's own, wherever the row
/// stretches it (🗣️F-696 「재생캐시에 호버하면 뭔지 뜨게」 · F-696-Q1 「툴팁도
/// a로」, every name of the tab alike).
Widget _helpedName(_Named named, TextStyle style) => Align(
  alignment: AlignmentDirectional.centerStart,
  child: settingsHelpTooltip(named.help, Text(named.label, style: style)),
);

/// ONE MEMORY'S COLUMN — the RAM's or the VRAM's, the same shape row for
/// row (see [MemorySettingsSection]): its cells, which the section stands
/// beside the other column's, one table row each.
class _MemoryColumn {
  const _MemoryColumn({
    required this.column,
    required this.keyPrefix,
    required this.heading,
    this.subheading,
    required this.total,
    required this.totalBytes,
    required this.ceiling,
    required this.used,
    required this.usedBytes,
    required this.trackedBytes,
    required this.peakBytes,
    required this.rest,
    required this.restBytes,
    required this.availableHelp,
    required this.availableBytes,
    required this.holdings,
    required this.format,
  });

  /// What its cells' keys begin with: `<column>-cell-<row>`.
  final String column;

  /// What the keys of the bars and the marks in it begin with.
  final String keyPrefix;

  final String heading;
  final _Named? subheading;

  /// The device's whole of this memory.
  final _Named total;
  final int? totalBytes;

  final _CeilingRow ceiling;

  /// What this app uses of it, and the part of that the rows name.
  final _Named used;
  final int? usedBytes;
  final int trackedBytes;
  final int peakBytes;

  /// What no row names.
  final _Named rest;
  final int? restBytes;

  /// What is left to take, said as this memory's OS says it — the RAM's
  /// and the VRAM's are different questions under one name.
  final String availableHelp;
  final int? availableBytes;
  final List<_Holding> holdings;

  final String Function(int?) format;

  /// Where the [ceiling] stands among [cells].
  static const int ceilingRow = 2;

  /// The column's rows, top to bottom, the holdings last — each keyed
  /// `<column>-cell-<row>`.
  List<Widget> cells() {
    final strings = AppText.strings;
    Widget slotted(Widget row) => Padding(
      padding: EdgeInsets.only(right: _buttonSlot),
      child: row,
    );
    final under = [
      for (final holding in holdings)
        if (holding.id != null && CacheBudgetLine.covers(holding.id!))
          holding,
    ];
    final outside = [
      for (final holding in holdings)
        if (holding.id == null || !CacheBudgetLine.covers(holding.id!))
          holding,
    ];
    final rows = <Widget>[
      _ColumnHeading(heading: heading, subheading: subheading),
      slotted(
        _TotalRow(named: total, value: format(totalBytes), emphasis: true),
      ),
      ceiling,
      const SizedBox(height: 10),
      slotted(
        _TotalRow(named: used, value: format(usedBytes), emphasis: true),
      ),
      const SizedBox(height: 6),
      slotted(
        _LiveBar(
          key: ValueKey<String>('$keyPrefix-live-bar'),
          trackedBytes: trackedBytes,
          // Where the OS says no use, what the rows name is all the bar
          // knows (Q4: 「아는 만큼만」).
          totalBytes: usedBytes ?? trackedBytes,
          peakBytes: peakBytes,
        ),
      ),
      const SizedBox(height: 6),
      // The legend both bars share: the accent is what we can name, the
      // grey is the rest (memory-usage-panel ④ — 「회색바는 뭐지?」).
      slotted(
        _TotalRow(
          named: (
            label: strings.memoryTracked,
            help: strings.memoryTrackedHelp,
          ),
          value: format(trackedBytes),
          mark: _MarkColor.accent,
          markKey: '$keyPrefix-legend-tracked',
        ),
      ),
      slotted(
        _TotalRow(
          named: rest,
          value: format(restBytes),
          mark: _MarkColor.grey,
          markKey: '$keyPrefix-legend-untracked',
        ),
      ),
      slotted(
        _TotalRow(
          named: (label: strings.memoryAvailable, help: availableHelp),
          value: format(availableBytes),
        ),
      ),
      // ↩️What sits outside the allowance was ONE SENTENCE under the
      // legend (유저 2026-09-16, memory-allowance-Q2: 「셀 수 없는게 밖에
      // 있으니 그 부분을 문장으로 제대로 알기쉽게 간략하게 설명해두기」)
      // till the holdings were grouped by it (Q3 「C · 칸마다 내역,
      // 허용치로 묶음」, 2026-11-16): the names stand in the group they
      // head. ⛔Still read off [CacheBudgetLine.covers], never written by
      // hand (유저 09-16: 「낡지않을구조로」) — a holder that gains a ceiling
      // moves group on its own. In the VRAM's column too: the allowance
      // ceilings its pictures as well.
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _HoldingGroup(
            keyValue: '$keyPrefix-under-allowance',
            title: (
              label: strings.memoryUnderAllowance,
              help: strings.memoryUnderAllowanceHelp,
            ),
            holdings: under,
            ofBytes: trackedBytes,
            format: format,
          ),
          _HoldingGroup(
            keyValue: '$keyPrefix-outside-allowance',
            title: (
              label: strings.memoryOutsideAllowance,
              help: strings.memoryOutsideAllowanceHelp,
            ),
            holdings: outside,
            ofBytes: trackedBytes,
            format: format,
          ),
        ],
      ),
    ];
    return [
      for (final (row, cell) in rows.indexed)
        KeyedSubtree(key: ValueKey<String>('$column-cell-$row'), child: cell),
    ];
  }
}

/// A column's name — RAM, VRAM — and, where the GPU shares the RAM, that
/// it does.
class _ColumnHeading extends StatelessWidget {
  const _ColumnHeading({required this.heading, this.subheading});

  final String heading;
  final _Named? subheading;

  @override
  Widget build(BuildContext context) {
    final subheading = this.subheading;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            heading,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.75,
              color: AppColors.text,
            ),
          ),
          if (subheading != null) ...[
            const SizedBox(width: 8),
            settingsHelpTooltip(
              subheading.help,
              Text(
                subheading.label,
                style: TextStyle(fontSize: 11, color: AppColors.textDim),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Which colour a legend mark takes — the same ones the bars draw with.
enum _MarkColor {
  accent,
  grey,
  allowance;

  Color get resolved => switch (this) {
    _MarkColor.accent => AppColors.accent,
    _MarkColor.grey => AppColors.hairline,
    _MarkColor.allowance => AppColors.textDim,
  };
}

/// One total line: a label, its figure, and — for the rows the bars fill —
/// the legend mark that ties it to a colour there.
class _TotalRow extends StatelessWidget {
  const _TotalRow({
    required this.named,
    required this.value,
    this.emphasis = false,
    this.mark,
    this.markKey,
  });

  final _Named named;
  final String value;
  final bool emphasis;

  /// The colour in the bars this row is the legend of.
  final _MarkColor? mark;
  final String? markKey;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: emphasis ? 13 : 12,
      color: emphasis ? AppColors.text : AppColors.textDim,
      fontWeight: emphasis ? FontWeight.w600 : FontWeight.w400,
    );
    final mark = this.mark;
    final markKey = this.markKey;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          if (mark != null) ...[
            _MarkDot(
              key: markKey == null ? null : ValueKey<String>(markKey),
              color: mark,
            ),
            const SizedBox(width: 6),
          ],
          Expanded(child: _helpedName(named, style)),
          Text(value, style: style),
        ],
      ),
    );
  }
}

/// A legend mark before a row's label: a dot of the colour it names in the
/// bars. ↩️The allowance's ring stood before its name too, the outline's
/// legend, till the two columns were made one shape (유저 2026-11-16:
/// 「앱 허용치앞엔 동그라미있고」 — Q5 「C-1」 has none).
class _MarkDot extends StatelessWidget {
  const _MarkDot({super.key, required this.color});

  final _MarkColor color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 8,
    height: 8,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.resolved,
      ),
    ),
  );
}

/// A ceiling's row, the same in both columns: its name in a column as wide
/// as the widest of the two, its bar, and the slot for its button — kept
/// where it has none, so the bars end together. Where the column is too
/// narrow for both, the name takes half and its words break: the bar is
/// what a hand drags (a phone 375 wide left a French one none of it, and
/// the row ran over).
class _CeilingRow extends StatelessWidget {
  const _CeilingRow({
    required this.named,
    required this.labelStyle,
    required this.labelWidth,
    required this.bar,
    this.button,
  });

  final _Named named;
  final TextStyle labelStyle;
  final double labelWidth;
  final Widget bar;
  final Widget? button;

  static const double _gap = 8;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          SizedBox(
            width: math.min(
              labelWidth,
              (constraints.maxWidth - _gap - _buttonSlot) / 2,
            ),
            child: _helpedName(named, labelStyle),
          ),
          const SizedBox(width: _gap),
          Expanded(child: bar),
          SizedBox(
            width: _buttonSlot,
            child: button == null ? null : Center(child: button),
          ),
        ],
      ),
    ),
  );
}

/// The allowance — what the app's caches may hold between them — on the
/// device's own scale: the bar is the device's memory, what the process
/// uses fills it (grey the whole process, accent the part we can name),
/// and the allowance is the outline over that, set by dragging it
/// ([FieldSlider.ceiling]). The button beside it moves it back to
/// automatic ([_CeilingRow]).
///
/// 🗣️THREE TIERS (유저 2026-09-11): 「디바이스의 메모리를 제일 큰 기준으로
/// 보여주고, 그 안에 앱이 사용하기로 허가된 메모리 … 그러고 실제 사용하는
/// 메모리」 — the device, the allowance inside it, what is used inside that.
///
/// 🗣️F-480 (유저 2026-10-27): 「비율이 고정슬라이더가 아니라 변동슬라이더 …
/// 고정값으로. 그렇게 하고 밑, 두번째 슬라이더랑 내용적으로 같아지니 내용
/// 서로 합쳐서 통합」. ↩️The allowance had a slider of its own, on a scale
/// whose middle was about a quarter of the device (exponential), with the
/// three tiers on a bar under it.
///
/// ⚠️On a desktop the fill is a sliver of the bar — which is the answer to
/// "where does this app stand on this machine", and the reason the live
/// bar below keeps its own high-water scale: this one could never show a
/// cache filling.
///
/// ⛔The value lands on RELEASE, not on every tick of the drag: a new
/// allowance re-budgets every cache, and dragging down would cool cels to
/// disk once per frame. The bar follows the hand on its own until then.
class _AllowanceBar extends StatelessWidget {
  const _AllowanceBar({
    required this.allowanceBytes,
    required this.floorBytes,
    required this.scaleBytes,
    required this.totalBytes,
    required this.trackedBytes,
    required this.onChosen,
  });

  final int allowanceBytes;

  /// The least the allowance can be set to — every budget line's floor.
  final int floorBytes;

  /// The whole bar: the device's memory.
  final int scaleBytes;

  /// What the whole process uses, and the part of it we can name.
  final int totalBytes;
  final int trackedBytes;

  final ValueChanged<int> onChosen;

  static const double _mb = 1024 * 1024;

  @override
  Widget build(BuildContext context) {
    final floor = floorBytes / _mb;
    final max = scaleBytes > floorBytes ? scaleBytes / _mb : floor * 2;
    final value = (allowanceBytes / _mb).clamp(floor, max).toDouble();
    return FieldSlider.ceiling(
      key: const ValueKey<String>('memory-allowance-slider'),
      max: max,
      floor: floor,
      value: value,
      levels: _levels(totalBytes, trackedBytes),
      color: _MarkColor.allowance.resolved,
      // The bar writes its own digits (F-34); in megabytes they read the
      // way the rows beside it do.
      unit: 'MB',
      // Nothing previews the drag but the bar itself (see above).
      onChanged: (_) {},
      onChangeEnd: (mb) => onChosen((mb * _mb).round()),
    );
  }
}

/// What a ceiling's bar fills, in megabytes: the whole use in grey, the
/// part the rows name in the accent over it.
List<FieldSliderLevel> _levels(int totalBytes, int trackedBytes) => [
  (value: totalBytes / _AllowanceBar._mb, color: _MarkColor.grey.resolved),
  (value: trackedBytes / _AllowanceBar._mb, color: _MarkColor.accent.resolved),
];

/// The VRAM's ceiling — the budget the OS gives this process in the GPU's
/// own memory, past which it moves the process's pictures out to the RAM
/// (F-569) — as the allowance is drawn ([_AllowanceBar]): the bar is the
/// adapter's own memory, the use fills it, the budget is the outline. Set
/// by the OS, not by the hand ([FieldSlider.setElsewhere]); 「—」 where the
/// OS says none (Q4).
class _BudgetBar extends StatelessWidget {
  const _BudgetBar({
    required this.budgetBytes,
    required this.scaleBytes,
    required this.totalBytes,
    required this.trackedBytes,
  });

  final int? budgetBytes;

  /// The whole bar: the adapter's own memory, where the OS says it.
  final int scaleBytes;

  final int totalBytes;
  final int trackedBytes;

  @override
  Widget build(BuildContext context) {
    const mb = _AllowanceBar._mb;
    final budget = budgetBytes;
    final max = math.max(scaleBytes, 1) / mb;
    return FieldSlider.ceiling(
      key: const ValueKey<String>('memory-budget-bar'),
      max: max,
      floor: 0,
      value: budget == null ? 0 : math.min(budget / mb, max),
      levels: _levels(totalBytes, trackedBytes),
      color: _MarkColor.allowance.resolved,
      unit: 'MB',
      restingText: budget == null ? '—' : null,
      setElsewhere: true,
      onChanged: null,
    );
  }
}

/// The bar 유저 asked to watch: the whole use against the high-water mark,
/// with the accounted-for part filled in the accent.
class _LiveBar extends StatelessWidget {
  const _LiveBar({
    super.key,
    required this.trackedBytes,
    required this.totalBytes,
    required this.peakBytes,
  });

  final int trackedBytes;
  final int totalBytes;
  final int peakBytes;

  @override
  Widget build(BuildContext context) {
    final ceiling = peakBytes <= 0 ? 1 : peakBytes;
    final wholeFraction = (totalBytes / ceiling).clamp(0.0, 1.0);
    final trackedFraction = (trackedBytes / ceiling).clamp(0.0, 1.0);
    return SizedBox(
      height: 18,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return Stack(
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: AppColors.hairline),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: width * wholeFraction,
                child: ColoredBox(color: AppColors.hairline),
              ),
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: width * trackedFraction,
                child: ColoredBox(color: AppColors.accent),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// One group of a column's holdings — those the allowance ceilings, or
/// those outside it — under its name and its sum, largest first.
class _HoldingGroup extends StatelessWidget {
  const _HoldingGroup({
    required this.keyValue,
    required this.title,
    required this.holdings,
    required this.ofBytes,
    required this.format,
  });

  final String keyValue;
  final _Named title;
  final List<_Holding> holdings;
  final int ofBytes;
  final String Function(int?) format;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: 11.5, color: AppColors.textDim);
    var sum = 0;
    for (final holding in holdings) {
      sum += holding.bytes ?? 0;
    }
    final rows = [...holdings]
      ..sort((a, b) => (b.bytes ?? -1).compareTo(a.bytes ?? -1));
    return Column(
      key: ValueKey<String>(keyValue),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 2),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: AppColors.hairline)),
            ),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Row(
                children: [
                  Expanded(child: _helpedName(title, style)),
                  Text(format(sum), style: style),
                ],
              ),
            ),
          ),
        ),
        for (final holding in rows)
          _ItemRow(
            named: holding.named,
            bytes: holding.bytes,
            pinned: holding.pinned,
            ofBytes: ofBytes,
            pinnedLabel: AppText.strings.memoryPinned,
            format: format,
          ),
      ],
    );
  }
}

/// One holding, with its share of the tracked total — and what of it is on
/// screen now ([pinned]) on a line of its own under its bytes.
///
/// ⛔That line is there at zero too: one that came once playback starts
/// would be UI that pops into existence. ↩️Till 12-22 it stood beside the
/// bytes and only above zero: 「152.0MB  (120.0MB shown on screen)」 left
/// 「Picture cache」 less than a word on a phone, and hardly one in the
/// window a desktop opens (preferences-input-names-squeeze-on-a-phone).
class _ItemRow extends StatelessWidget {
  const _ItemRow({
    required this.named,
    required this.bytes,
    required this.pinned,
    required this.ofBytes,
    required this.pinnedLabel,
    required this.format,
  });

  final _Named named;
  final int? bytes;
  final int? pinned;
  final int ofBytes;
  final String pinnedLabel;
  final String Function(int?) format;

  @override
  Widget build(BuildContext context) {
    final bytes = this.bytes ?? 0;
    final share = ofBytes <= 0 ? 0.0 : (bytes / ofBytes).clamp(0.0, 1.0);
    final figures = TextStyle(fontSize: 12, color: AppColors.textDim);
    final pinned = this.pinned;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: _helpedName(
                  named,
                  TextStyle(fontSize: 12, color: AppColors.text),
                ),
              ),
              Text(format(this.bytes), style: figures),
            ],
          ),
          if (pinned != null)
            Text(
              '(${format(pinned)} $pinnedLabel)',
              style: figures,
              textAlign: TextAlign.end,
            ),
          const SizedBox(height: 2),
          SizedBox(
            height: 3,
            child: LayoutBuilder(
              builder: (context, constraints) => Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: constraints.maxWidth * share,
                  child: ColoredBox(color: AppColors.accent),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One number this machine sets on the tab's top row: its name, and the
/// number with its unit ([readout]) — dragged ([DragValueLabel]), or typed
/// on its pencil, and held to [fewest]..[most] either way. A drag shows
/// where it has reached and lands once, on release ([onLanded]).
class _MemorySetting extends StatefulWidget {
  const _MemorySetting({
    required this.keyValue,
    required this.label,
    required this.value,
    required this.fewest,
    required this.most,
    required this.readout,
    required this.unitsPerPixel,
    required this.onLanded,
    this.help,
  });

  final String keyValue;
  final String label;

  /// What [label] means, said on its hover ([settingsHelpTooltip]).
  final String? help;
  final int value;
  final int fewest;
  final int most;
  final String Function(int value) readout;
  final double unitsPerPixel;
  final ValueChanged<int> onLanded;

  @override
  State<_MemorySetting> createState() => _MemorySettingState();
}

class _MemorySettingState extends State<_MemorySetting> {
  /// Where a drag has taken the number and not yet landed it — null between
  /// drags.
  int? _dragged;

  int _held(num value) => value.round().clamp(widget.fewest, widget.most);

  void _land() {
    final dragged = _dragged;
    if (dragged == null) {
      return;
    }
    setState(() => _dragged = null);
    widget.onLanded(dragged);
  }

  void _typed(String text) {
    final typed = int.tryParse(text.trim());
    setState(() => _dragged = null);
    if (typed != null) {
      widget.onLanded(_held(typed));
    }
  }

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: AppColors.text,
    );
    // As wide as the widest number it says, so a drag moves no pencil.
    final width = TextMeasure(
      context,
      DefaultTextStyle.of(context).style.merge(style),
    ).widest([widget.readout(widget.fewest), widget.readout(widget.most)]);
    return Row(
      children: [
        Expanded(
          child: _helpedName((label: widget.label, help: widget.help), style),
        ),
        DragValueLabel(
          keyValue: widget.keyValue,
          text: widget.readout(_dragged ?? widget.value),
          textStyle: style,
          textAlign: TextAlign.right,
          width: width.ceilToDouble(),
          unitsPerPixel: widget.unitsPerPixel,
          digitsOnly: true,
          signed: false,
          onDragDelta: (units) => setState(
            () => _dragged = _held((_dragged ?? widget.value) + units),
          ),
          onOperationEnd: _land,
          onEditSubmit: _typed,
        ),
      ],
    );
  }
}
