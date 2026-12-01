import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/camera_path_settings.dart';
import '../../models/project_frame_rate.dart' show countNumbersOf;
import '../text/app_strings.dart';
import '../timeline/frame_ruler_view.dart';
import '../widgets/drag_value_label.dart';
import '../widgets/frame_count_field.dart' show countNumbersJoined;
import '../widgets/panel_flyout.dart';
import '../widgets/pill_strip.dart';

/// The list of how the canvas shows a camera's path, opened under the
/// camera row's path button ([anchorContext]) — what it writes is [write]'s;
/// its counts of frames read as the rulers read a length ([rulerView]) at
/// the project's [countingBase].
///
/// 🗣️④-Q1 (유저 2026-10-12): 「카메라 경로표시 설정은 카메라 레이어에
/// 두고싶어. 거기에 버튼으로서. 카메라는 지금 비지블이랑 불투명도가 어차피
/// 글로벌이라서 이 경로도 글로벌 취급」. ↩️It was first meant for the
/// canvas's ⚙, which does not stand on a wide floor (유저 확정 2026-08-13:
/// 「설정에 있는거 다 빼 … 바닥에 깔려있는 메인뷰어랑 캔버스패널만」).
Future<void> showCameraPathSettings(
  BuildContext anchorContext,
  ValueChanged<CameraPathSettings> write, {
  required ValueListenable<FrameRulerView> rulerView,
  required int countingBase,
}) => showPanelFlyout(
  anchorContext,
  entries: cameraPathSettingsRows(
    write,
    rulerView: rulerView,
    countingBase: countingBase,
  ),
);

/// How the canvas shows a camera's path (I-89 ④), as rows of a list: what
/// it shows, how much of it, the frames apart its time crosses stand and
/// how far around the playhead it reaches — each written through
/// [onChanged].
///
/// Each row reads the live value ([CameraPathSettings.settings]) at its
/// press, so a list left open never writes back a value it opened on.
List<PanelFlyoutEntry> cameraPathSettingsRows(
  ValueChanged<CameraPathSettings> onChanged, {
  required ValueListenable<FrameRulerView> rulerView,
  required int countingBase,
}) {
  final strings = AppText.strings;
  final counts = _CountRows(rulerView, countingBase);
  return [
    PanelFlyoutHeader(strings.cameraPath),
    _choices<CameraPathShow>(
      'camera-path-show',
      {
        CameraPathShow.off: strings.cameraPathOff,
        CameraPathShow.space: strings.cameraPathSpace,
        CameraPathShow.spaceAndTime: strings.cameraPathSpaceTime,
      },
      (settings) => settings.show,
      (show) => onChanged(_now.copyWith(show: show)),
    ),
    _choices<CameraPathRange>(
      'camera-path-range',
      {
        CameraPathRange.allKeys: strings.cameraPathAllKeys,
        CameraPathRange.aroundPlayhead: strings.cameraPathAroundPlayhead,
      },
      (settings) => settings.range,
      (range) => onChanged(_now.copyWith(range: range)),
    ),
    counts.row(
      'camera-path-tick-every',
      strings.cameraPathTickEvery,
      (settings) => settings.tickEvery,
      (frames) => onChanged(_now.copyWith(tickEvery: frames)),
    ),
    counts.row(
      'camera-path-around',
      strings.cameraPathAround,
      (settings) => settings.around,
      (frames) => onChanged(_now.copyWith(around: frames)),
    ),
  ];
}

CameraPathSettings get _now => CameraPathSettings.settings.value;

/// One of [labels] to choose, the [chosen] one tinted.
PanelFlyoutRow _choices<T extends Enum>(
  String keyValue,
  Map<T, String> labels,
  T Function(CameraPathSettings settings) chosen,
  ValueChanged<T> choose,
) => PanelFlyoutRow(
  keyValue: keyValue,
  listenable: CameraPathSettings.settings,
  builder: (_) => PillStrip(
    items: [
      for (final MapEntry(key: value, value: label) in labels.entries)
        PillItem(
          keyValue: '$keyValue-${value.name}',
          label: label,
          selected: chosen(_now) == value,
          onTap: () => choose(value),
        ),
    ],
  ),
);

/// The rows that each give a count of frames, read as every length reads
/// on the rulers' [rulerView] at [countingBase] — the bare count, or its
/// seconds and its koma in boxes of their own ([countNumbersOf]), as the
/// end line's row is.
///
/// 🗣️R27 #3 (유저): 「프레임이라고 해서 뒤에 f붙이지마. 그냥 숫자만」.
/// ↩️These read `12f` in either view — the key labels' `13f` (a FRAME, the
/// user's own 「프레임이름+f」), not a length's notation.
class _CountRows {
  const _CountRows(this.rulerView, this.countingBase);

  final ValueListenable<FrameRulerView> rulerView;
  final int countingBase;

  /// A count of frames, one at least, named [label]: what [read] says,
  /// turned by a drag, its steps and its pencil into [write].
  PanelFlyoutRow row(
    String keyValue,
    String label,
    int Function(CameraPathSettings settings) read,
    ValueChanged<int> write,
  ) => PanelFlyoutRow(
    keyValue: '$keyValue-row',
    label: label,
    listenable: Listenable.merge([CameraPathSettings.settings, rulerView]),
    builder: (_) => Row(
      mainAxisSize: MainAxisSize.min,
      children: countNumbersJoined([
        for (final number in countNumbersOf(
          read(_now),
          inSeconds: rulerView.value.seconds,
          countingBase: countingBase,
        ))
          DragValueLabel(
            keyValue: '$keyValue${number.keySuffix}',
            text: '${number.value}',
            unitsPerPixel: 1 / 8,
            width: 40,
            digitsOnly: true,
            steps: true,
            onDragDelta: (units) => write(
              math.max(1, read(_now) + (units * number.unit).round()),
            ),
            onEditSubmit: (text) {
              final typed = int.tryParse(text.trim());
              if (typed != null) {
                write(math.max(1, number.countOf(typed)));
              }
            },
          ),
      ]),
    ),
  );
}
