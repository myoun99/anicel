import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../text/full_width_numerals.dart';

import '../../models/canvas_size.dart';
import '../../models/export_cel_naming.dart';
import '../../models/export_format_selection.dart';
import '../../models/export_size_mode.dart';
import '../../models/export_spec.dart';
import '../../models/layer_mark.dart';
import '../../models/layer_process.dart';
import '../theme/app_theme.dart';
import '../timeline/layer_label_controls.dart'
    show layerStepLabel;
import '../widgets/app_window.dart';
import '../widgets/number_pad_field.dart';
import '../widgets/value_hands.dart' show ValuePencil;
import '../text/app_strings.dart';
import '../text/label_words_scope.dart';
import '../text/model_vocabulary.dart' show LayerMarkWords;
import '../text/pixel_size_label.dart';
import '../text/text_measure.dart';
import '../input/control_press_claim.dart';
import '../widgets/ellipsis_text.dart';
import '../widgets/field_slider.dart';
import '../widgets/icon_button_box.dart' show resetWearsAccent;
import '../widgets/panel_flyout.dart';
import '../widgets/pill_strip.dart';
import '../widgets/settings_rows.dart' show settingsHelpTooltip;

/// Compact building blocks of the export window's settings column (v10):
/// one accordion grammar, pill strips, and the shared Format module.
/// Everything is stateless and callback-driven — the dialog owns the spec.

const exportModuleGap = 6.0;

/// A settings-column accordion: `Title — value summary` when collapsed,
/// title + optional Reset chip when open. Selection/emphasis is color
/// only (no checkmarks — house rule).
class ExportAccordion extends StatelessWidget {
  const ExportAccordion({
    super.key,
    required this.title,
    required this.summary,
    required this.expansion,
    required this.child,
    this.reset,
  });

  final String title;
  final String summary;

  /// Whether the module is open, and what opens or closes it — ONE value,
  /// because they are answered by one state key and the dialog used to
  /// write that key twice per accordion.
  final ({bool expanded, VoidCallback onToggle}) expansion;

  final Widget child;

  /// Non-null shows the header Reset chip (disabled while the module sits
  /// at its defaults — the v10 Reset grammar). Enabled-ness and the action
  /// travel together because neither means anything alone.
  final ({bool enabled, VoidCallback onTap})? reset;

  bool get expanded => expansion.expanded;
  VoidCallback get onToggle => expansion.onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dim = theme.colorScheme.onSurfaceVariant;
    return Container(
      decoration: ShapeDecoration(
        shape: AppShapes.container(
          5,
          side: BorderSide(color: theme.dividerColor),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ControlPressClaim(
            onPressed: onToggle,
            child: InkWell(
              mouseCursor: AppCursors.press,
              onTap: silentPress(onToggle),
              child: Container(
                color: AppColors.washUp.withValues(alpha: 0.5),
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: EllipsisText(
                        // A module holding nothing yet says only its name —
                        // not a dash with nothing after it.
                        expanded || summary.isEmpty
                            ? title
                            : '$title — $summary',
                        maxLines: 1,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: expanded ? null : dim,
                          fontWeight: expanded
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ),
                    if (reset != null) ...[
                      ExportResetChip(
                        enabled: reset!.enabled,
                        onPressed: reset!.onTap,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Icon(
                      expanded ? Icons.expand_more : Icons.chevron_right,
                      size: 14,
                      color: dim,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(7, 6, 7, 7),
              child: child,
            ),
        ],
      ),
    );
  }
}

/// 「초기화」 at the head of a module, and of the Cels list's rules — and
/// the cut grid's 「전부」, which puts every cut back in: off — dim, taking
/// no press — while there is nothing to put back, and lit in the accent
/// while there is ([resetWearsAccent], I-176).
class ExportResetChip extends StatelessWidget {
  const ExportResetChip({
    super.key,
    required this.enabled,
    this.onPressed,
    this.label,
  });

  final bool enabled;
  final VoidCallback? onPressed;

  /// The chip's word — 「초기화」 when null.
  final String? label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = resetWearsAccent(resets: true, live: enabled)
        ? AppColors.accent
        : theme.disabledColor.withValues(alpha: 0.4);
    return ControlPressClaim(
      onPressed: enabled ? onPressed : null,
      child: InkWell(
        mouseCursor: AppCursors.press,
        onTap: silentPress(enabled ? onPressed : null),
        customBorder: AppShapes.container(AppShapes.wellRadius),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: ShapeDecoration(
            shape: AppShapes.container(
              AppShapes.wellRadius,
              side: BorderSide(
                color: enabled ? theme.dividerColor : Colors.transparent,
              ),
            ),
          ),
          child: Text(
            label ?? AppText.strings.commonReset,
            style: theme.textTheme.labelSmall?.copyWith(color: color),
          ),
        ),
      ),
    );
  }
}

/// A row name of the settings column — every name a row there can give, so
/// the column of names is as wide as the widest of them in the program's
/// language ([ExportModuleRow.captionWidthIn]): a row that shows only for
/// one format or inside a folded accordion counts as much as one that
/// shows, so no row moves another's control when it comes.
enum ExportCaption {
  format,
  codec,
  bitrate,
  quality,
  compression,
  channels,
  alpha,
  background,
  gifPalette,
  gifColors,
  gifDither,
  gifLoop,
  image,
  paper,
  size,
  layerFx,
  cameraLook,
  target,
  file,
  folders,
  projectFolderName,
  cutFolderName,
  nameParts,
  prefix,
  suffix;

  String wordsIn(AppStrings strings) => switch (this) {
    format => strings.exFormat,
    codec => strings.exCodec,
    bitrate => strings.exBitrate,
    quality => strings.exQuality,
    compression => strings.exCompression,
    channels => strings.exChannels,
    alpha => strings.exAlpha,
    background => strings.exBackground,
    gifPalette => strings.exGifPalette,
    gifColors => strings.exGifColors,
    gifDither => strings.exGifDither,
    gifLoop => strings.exGifLoop,
    image => strings.exImage,
    paper => strings.exPaperLabel,
    size => strings.exSize,
    layerFx => strings.exApplyLayerFx,
    cameraLook => strings.cameraLookLabel,
    target => strings.exTarget,
    file => strings.exFileLabel,
    folders => strings.exFolders,
    projectFolderName => strings.exProject,
    cutFolderName => strings.exCut,
    nameParts => strings.exNameParts,
    prefix => strings.exPrefix,
    suffix => strings.exSuffix,
  };
}

class ExportModuleRow extends StatelessWidget {
  const ExportModuleRow({
    super.key,
    required this.caption,
    required this.child,
    this.help,
  }) : _holds = _RowHolds.control;

  /// A row whose control is a strip of pills: beside its caption where the
  /// strip's words fit there, under it where they do not — every pill as
  /// wide as its word either way.
  ///
  /// 🗣️F-486 (유저 2026-10-27): 「출력창 버튼들 자동맞춤해서 글자에 맞게
  /// 되도록」 — beside 「Papier」 the cut envelope's 「Taille du plan · Feuille
  /// réelle」 both gave their words up.
  const ExportModuleRow.strip({
    super.key,
    required this.caption,
    required PillStrip strip,
    this.help,
  }) : child = strip,
       _holds = _RowHolds.strip;

  /// A row whose control is buttons that list values ([PanelFlyoutButton])
  /// — whole, as [ExportModuleRow.strip]'s pills are: beside the caption
  /// where they fit there, under it where they do not (F-486) — each
  /// button as wide as the widest of its choices, so a pick moves nothing.
  ///
  /// ↩️They stood beside the caption whatever room was left, and the
  /// format's two buttons ran past the column's edge once its widest name
  /// was 「Camera quality」 (F-652-Q3): the column is as wide as its widest
  /// name (F-486-Q1).
  /// 🗣️I-201 (유저 2026-12-08): 「XDTS Viewer B4 3초 … 길어지는거
  /// 문제없음」 — 「XDTS Viewer Ponoc 6 sec」 gave its end up beside
  /// 「Paper」 (실측 12-08, the app's faces), and a row that went under its
  /// caption for the label it held would come back beside it for a
  /// shorter one picked.
  ExportModuleRow.buttons({
    super.key,
    required this.caption,
    required List<PanelFlyoutButton> buttons,
    this.help,
  }) : child = _ListButtons(buttons),
       _holds = _RowHolds.buttons;

  final ExportCaption caption;
  final Widget child;

  /// What the row does, as a tooltip on its name ([settingsHelpTooltip]) —
  /// null where the name says it on its own.
  ///
  /// 🗣️I-153 (유저 2026-11-04): 「이름지정 이게 무슨기능이었지? …
  /// 툴팁으로 무슨내용인지 이름지정 호버하면 뜨게하도록. 폴더도 마찬가지」.
  final String? help;

  /// What [child] is, and so how it stands beside the caption or under it
  /// ([ExportModuleRow.strip], [ExportModuleRow.buttons]).
  final _RowHolds _holds;

  /// The column of row names: as wide as the widest name the column can
  /// give ([ExportCaption]) where this [context] lays text out, so every
  /// control starts at one x and every name is whole.
  ///
  /// 🗣️F-486-Q1 (유저 2026-10-27): 「칸 이름만 맞춘다」. ↩️54 in every
  /// language — the Korean's longest (「폴더 생성」, 「이름 지정」) — so
  /// 「ビットレート」 and 「Channels」 gave their ends up.
  static double captionWidthIn(BuildContext context) {
    final words = TextMeasure(
      context,
      DefaultTextStyle.of(context).style.merge(_wordStyleOf(Theme.of(context))),
    );
    final strings = AppText.strings;
    return ExportCaption.values
        .map((caption) => words.size(caption.wordsIn(strings)).width)
        .reduce(math.max);
  }

  static TextStyle? _wordStyleOf(ThemeData theme) =>
      theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      );

  @override
  Widget build(BuildContext context) {
    final words = SizedBox(
      width: captionWidthIn(context),
      child: EllipsisText(
        caption.wordsIn(AppText.strings),
        maxLines: 1,
        style: _wordStyleOf(Theme.of(context)),
      ),
    );
    final name = settingsHelpTooltip(help, words);
    Widget beside(Widget control) => Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [name, Expanded(child: control)],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: switch (_holds) {
        _RowHolds.control => beside(child),
        _RowHolds.strip => Wrap(
          runSpacing: _underGap,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [name, child],
        ),
        _RowHolds.buttons => LayoutBuilder(
          builder: (context, constraints) {
            final buttons = child as _ListButtons;
            final control = Align(
              alignment: Alignment.centerLeft,
              child: buttons,
            );
            return captionWidthIn(context) + buttons.widestIn(context) <=
                    constraints.maxWidth
                ? beside(control)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: _underGap,
                    children: [name, control],
                  );
          },
        ),
      },
    );
  }

  /// The room between a caption and the control laid under it.
  static const double _underGap = 3;
}

/// What an [ExportModuleRow] holds.
enum _RowHolds { control, strip, buttons }

/// [buttons] in a row, [_gap] apart ([ExportModuleRow.buttons]) — each
/// giving its label's end up only where the row is narrower than the
/// button alone, as a button laid bare gives it up.
class _ListButtons extends StatelessWidget {
  const _ListButtons(this.buttons);

  final List<PanelFlyoutButton> buttons;

  static const double _gap = 4;

  /// How wide the row stands with each button holding the widest of its
  /// label and its choices.
  double widestIn(BuildContext context) {
    double widestOf(PanelFlyoutButton button) => [
      button.label,
      for (final row in flyoutRowsOf(button.entriesBuilder())) row.label,
    ].map((label) => button.widthHolding(context, label)).reduce(math.max);
    return buttons.map(widestOf).fold(0.0, (sum, width) => sum + width) +
        _gap * (buttons.length - 1);
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: _gap,
    children: [for (final button in buttons) Flexible(child: button)],
  );
}

/// How the export names a colour label in a button or a summary: the
/// plate's two abbreviations as one reading (「원화 작감」), 「라벨 없음」 for
/// none. The rail's plate writes the same two texts in its two columns.
String exportCelLabelText(LayerMark label) => label.isNone
    ? AppText.strings.tlLayerMarkNone
    : label.abbreviationFor(AppText.language, LabelWordsScope.onScreen);

/// The 선택 filters that are on, read as one line — 「기준 · 어태치」,
/// 「어태치 · 시트」 — for a preset's summary. A dash when none is on (the
/// export then writes only what 추가 adds).
String exportCelFilterSummary(CelsExportSpec spec) {
  final strings = AppText.strings;
  final on = [
    if (spec.base) strings.exSelBase,
    if (spec.attach) strings.exSelAttach,
    if (spec.sheetOnly) strings.exSelSheet,
  ];
  return on.isEmpty ? '—' : on.join(' · ');
}

/// A labelled row offering one pill per VALUE of a choice.
///
/// 🚨ONE LAW FOR EVERY PICKER ROW (the audit's clone scan, round 8): a
/// pill keyed `<keyPrefix>-<keyOf(value)>`, labelled from [labelOf],
/// shown selected by comparing the value with [selected], and selecting
/// it on tap. Seven rows across the export, import and text-cel windows
/// spelled that out by hand, and the key naming and selection-by-colour
/// were promises each of them kept on its own.
///
/// ⛔[enabledFor] refuses a VALUE, it does not hide it: the pill keeps its
/// place and loses its tap (「없다가 생기는 UI 금지」).
class ExportChoiceRow<T> extends StatelessWidget {
  const ExportChoiceRow({
    super.key,
    required this.caption,
    required this.keyPrefix,
    required this.values,
    required this.selected,
    required this.keyOf,
    required this.labelOf,
    required this.onSelect,
    this.enabledFor,
  });

  final ExportCaption caption;

  /// The pills are keyed `<keyPrefix>-<keyOf(value)>` — tests reach for
  /// those strings, so the prefix is part of the row's contract.
  final String keyPrefix;

  final List<T> values;
  final T selected;
  final String Function(T value) keyOf;
  final String Function(T value) labelOf;
  final ValueChanged<T> onSelect;

  /// Null offers every value.
  final bool Function(T value)? enabledFor;

  @override
  Widget build(BuildContext context) => ExportModuleRow.strip(
    caption: caption,
    strip: PillStrip(
      items: [
        for (final value in values)
          PillItem(
            keyValue: '$keyPrefix-${keyOf(value)}',
            label: labelOf(value),
            selected: value == selected,
            onTap: enabledFor?.call(value) == false
                ? null
                : () => onSelect(value),
          ),
      ],
    ),
  );
}


/// What the Format module offers in a tab: the LINEUP (v10 — every pill
/// shows), with per-pill enablement + reason from the machine's actual
/// video encoders. A grayed pill says why on hover; nothing fails only at
/// Export. Every still is written wherever the app runs.
/// ↩️A still could stand off too — JPG on a machine without the C engine's
/// encoder — until the connection round put the encoder in the engine the
/// app ships with (connection-round-checklist H, 관제 2026-11-08 08:23:
/// a switch that only ever answers 「on」 goes with its premise).
class ExportFormatCapabilities {
  const ExportFormatCapabilities({
    required this.stills,
    this.video = const {},
    this.videoEnabled,
    this.videoReason,
  });

  final List<ExportStillFormat> stills;
  final Map<ExportVideoContainer, List<ExportVideoCodec>> video;

  /// Null = every pair in the lineup is writable (the EX2 behavior); its
  /// answer null = the machine has not said yet.
  final bool? Function(ExportVideoContainer container, ExportVideoCodec codec)?
  videoEnabled;
  final String? Function(
    ExportVideoContainer container,
    ExportVideoCodec codec,
  )?
  videoReason;

  bool get hasVideo => video.isNotEmpty;

  List<ExportVideoCodec> codecsFor(ExportVideoContainer container) =>
      video[container] ?? const [];

  bool? _answerFor(ExportVideoContainer container, ExportVideoCodec codec) {
    final answer = videoEnabled;
    return answer == null ? true : answer(container, codec);
  }

  /// Whether the pair is there to be picked: not while the machine has not
  /// said yet.
  bool isVideoEnabled(ExportVideoContainer container, ExportVideoCodec codec) =>
      _answerFor(container, codec) ?? false;

  /// A container pill stays live while ANY of its codecs does.
  bool isContainerEnabled(ExportVideoContainer container) =>
      codecsFor(container).any((codec) => isVideoEnabled(container, codec));

  /// Whether a pick already on the pair stays on it: till the machine says
  /// it cannot write it. An answer still on its way moves no pick.
  bool keepsVideo(ExportVideoContainer container, ExportVideoCodec codec) =>
      _answerFor(container, codec) ?? true;

  String? reasonFor(ExportVideoContainer container, ExportVideoCodec codec) =>
      videoReason?.call(container, codec);
}

/// The shared Format module (v10: 포맷·코덱·세부가 한 몸). Renders the
/// grouped Video/Image picker plus the detail rows the current choice
/// needs; [capabilities] filters what the build can actually write.
class ExportFormatModule extends StatelessWidget {
  const ExportFormatModule({
    super.key,
    required this.selection,
    required this.capabilities,
    required this.enabled,
    required this.onChanged,
    this.keyPrefix = 'export-format',
  });

  final ExportFormatSelection selection;
  final ExportFormatCapabilities capabilities;
  final bool enabled;
  final ValueChanged<ExportFormatSelection> onChanged;

  /// What its controls' keys start with: a tab with two of these — the
  /// Cels tab's cels and its film (I-151) — tells them apart by it.
  final String keyPrefix;

  static String summarize(ExportFormatSelection selection) {
    if (selection.isVideo) {
      // A container with one way of packing says itself: 「GIF」, not
      // 「GIF · GIF」.
      return ExportVideoCodec.codecsFor(selection.container).length > 1
          ? '${selection.container.label} · ${selection.videoCodec.label}'
          : selection.container.label;
    }
    final channels = selection.effectiveChannels == ExportChannels.rgba
        ? 'RGBA'
        : 'RGB';
    if (selection.stillFormat == ExportStillFormat.jpg) {
      return 'JPG · ${selection.jpgQuality}';
    }
    return '${selection.stillFormat.label} · $channels';
  }

  void _change(ExportFormatSelection next) {
    if (enabled) {
      onChanged(next);
    }
  }

  /// 형식: what the file is, picked from the app's one value list as the
  /// codec is — first 동영상 or 이미지 where the tab writes both, then the
  /// format beside it.
  ///
  /// 🗣️I-117 (유저 2026-10-21): 「형식 많아질테니 형식고르는건 기본적으로
  /// 출력창에서 코덱 고르듯이 리스트팝오버로. 동영상이랑 이미지 둘다있으면
  /// 먼저 둘중하나 리스트팝오버로 고르고, 그 옆에 해당에 맞는 팝오버 버튼
  /// 뜸」. ↩️Two pill rows, 「동영상」 MP4 · MOV and 「이미지」 PNG · JPG · PSD —
  /// seven still formats do not fit one.
  ///
  /// The format button stands whichever kind is chosen: what it lists is
  /// what changes. A tab that writes one kind only — the Cels tab's movie
  /// (I-151) — has no kind to choose.
  Widget _formatRow() => ExportModuleRow.buttons(
    caption: ExportCaption.format,
    buttons: [
      if (capabilities.hasVideo && capabilities.stills.isNotEmpty)
        _kindButton(),
      if (selection.isVideo) _containerButton() else _stillButton(),
    ],
  );

  static String _kindLabel(ExportMediaKind kind) => switch (kind) {
    ExportMediaKind.video => AppText.strings.exVideo,
    ExportMediaKind.still => AppText.strings.exImage,
  };

  /// Whether [kind] has a format this build can write.
  bool _kindWritable(ExportMediaKind kind) => switch (kind) {
    ExportMediaKind.video => capabilities.video.keys.any(
      capabilities.isContainerEnabled,
    ),
    ExportMediaKind.still => capabilities.stills.isNotEmpty,
  };

  PanelFlyoutButton _kindButton() => PanelFlyoutButton(
    key: ValueKey<String>('$keyPrefix-kind'),
    label: _kindLabel(selection.kind),
    enabled: enabled,
    entriesBuilder: () => ExportMediaKind.values.asFlyoutValueChoices(
      current: selection.kind,
      choiceOf: (kind) => PanelFlyoutChoice(
        key: '$keyPrefix-kind-${kind.jsonValue}',
        label: _kindLabel(kind),
        enabled: _kindWritable(kind),
        warning: _kindWritable(kind)
            ? null
            : AppText.strings.exNotInThisBuild,
      ),
      onPicked: (kind) => _change(_withKind(kind)),
    ),
  );

  /// [kind], landing on the format that kind last stood on — or, for a
  /// movie whose container is off in this build, the first one that is on.
  ExportFormatSelection _withKind(ExportMediaKind kind) {
    if (kind == ExportMediaKind.video) {
      final container =
          capabilities.isContainerEnabled(selection.container) ||
              capabilities.keepsVideo(
                selection.container,
                selection.videoCodec,
              )
          ? selection.container
          : capabilities.video.keys.firstWhere(
              capabilities.isContainerEnabled,
              orElse: () => selection.container,
            );
      return _withContainer(container);
    }
    return selection.copyWith(kind: kind);
  }

  /// The containers. Choosing one lands on that container's first WRITABLE
  /// codec when the current one is off there — picking MOV must not leave a
  /// codec selected that MOV cannot hold.
  PanelFlyoutButton _containerButton() => PanelFlyoutButton(
    key: ValueKey<String>('$keyPrefix-file'),
    label: selection.container.label,
    enabled: enabled,
    entriesBuilder: () => capabilities.video.keys.asFlyoutValueChoices(
      current: selection.container,
      choiceOf: (container) {
        final writable = capabilities.isContainerEnabled(container);
        return PanelFlyoutChoice(
          key: '$keyPrefix-container-${container.jsonValue}',
          label: container.label,
          enabled: writable,
          warning: writable
              ? null
              : capabilities.reasonFor(
                  container,
                  capabilities.codecsFor(container).first,
                ),
        );
      },
      onPicked: (container) => _change(_withContainer(container)),
    ),
  );

  /// [container], with the codec moved to that container's first WRITABLE
  /// one when the selected codec is off there — picking MOV must not
  /// leave a codec selected that MOV cannot hold.
  ExportFormatSelection _withContainer(ExportVideoContainer container) {
    final next = selection.copyWith(
      kind: ExportMediaKind.video,
      container: container,
    );
    if (capabilities.keepsVideo(container, next.videoCodec)) {
      return next;
    }
    for (final codec in capabilities.codecsFor(container)) {
      if (capabilities.isVideoEnabled(container, codec)) {
        return next.copyWith(videoCodec: codec);
      }
    }
    return next;
  }

  PanelFlyoutButton _stillButton() => PanelFlyoutButton(
    key: ValueKey<String>('$keyPrefix-file'),
    label: selection.stillFormat.label,
    enabled: enabled,
    entriesBuilder: () => capabilities.stills.asFlyoutValueChoices(
      current: selection.stillFormat,
      choiceOf: (still) => PanelFlyoutChoice(
        key: '$keyPrefix-still-${still.jsonValue}',
        label: still.label,
      ),
      onPicked: (still) => _change(
        selection.copyWith(kind: ExportMediaKind.still, stillFormat: still),
      ),
    ),
  );

  /// The codec, picked from the app's one value list.
  ///
  /// 🗣️video-export-speed-Q1 (유저 2026-10-09): 「코덱을 팝오버로 보여서
  /// 그중에 고르게하도록」. ↩️It was a pill strip, and MOV's six shared the
  /// settings column's row at some 30px each — every name cut to an
  /// ellipsis (실측 10-05).
  Widget _codecRow(List<ExportVideoCodec> codecs) => _flyoutRow(
    ExportCaption.codec,
    PanelFlyoutButton(
      key: ValueKey<String>('$keyPrefix-codec'),
      label: selection.videoCodec.label,
      enabled: enabled,
      entriesBuilder: () => codecs.asFlyoutValueChoices(
        current: selection.videoCodec,
        choiceOf: (codec) {
          final writable = capabilities.isVideoEnabled(
            selection.container,
            codec,
          );
          return PanelFlyoutChoice(
            key: '$keyPrefix-codec-${codec.jsonValue}',
            label: codec.label,
            enabled: writable,
            warning: writable
                ? null
                : capabilities.reasonFor(selection.container, codec),
          );
        },
        onPicked: (codec) => _change(selection.copyWith(videoCodec: codec)),
      ),
    ),
  );

  /// A row whose control is one value picked from a list — the codec, and
  /// a GIF's palette and dither.
  Widget _flyoutRow(ExportCaption caption, PanelFlyoutButton button) =>
      ExportModuleRow.buttons(caption: caption, buttons: [button]);

  void _changeGif(ExportGifSettings gif) =>
      _change(selection.copyWith(gif: gif));

  static String _gifPaletteLabel(ExportGifReduction reduction) =>
      switch (reduction) {
        ExportGifReduction.octree => AppText.strings.exGifOctree,
        ExportGifReduction.neural => AppText.strings.exGifNeural,
        ExportGifReduction.blackWhite => AppText.strings.exGifBlackWhite,
      };

  /// A kernel goes by the names of who made it, in every language.
  static String _gifDitherLabel(ExportGifDither dither) => switch (dither) {
    ExportGifDither.none => AppText.strings.commonNone,
    ExportGifDither.floydSteinberg => 'Floyd–Steinberg',
    ExportGifDither.stucki => 'Stucki',
    ExportGifDither.atkinson => 'Atkinson',
  };

  /// A GIF's own rows (I-152, 유저 2026-11-03: 「색처리든 뭐든 gif에대한
  /// 세부설정가능한거 두고싶어」): how its palette is found and how large it
  /// is — black and white is two whatever is asked, so it asks no count —
  /// how what the palette cannot say is spread, and how many times it plays.
  List<Widget> _gifRows() {
    final gif = selection.gif;
    return [
      _flyoutRow(
        ExportCaption.gifPalette,
        PanelFlyoutButton(
          key: ValueKey<String>('$keyPrefix-gif-palette'),
          label: _gifPaletteLabel(gif.reduction),
          enabled: enabled,
          entriesBuilder: () => ExportGifReduction.values.asFlyoutChoices(
            current: gif.reduction,
            keyPrefix: '$keyPrefix-gif-palette-',
            labelOf: _gifPaletteLabel,
            onPicked: (reduction) =>
                _changeGif(gif.copyWith(reduction: reduction)),
          ),
        ),
      ),
      if (gif.reduction.takesColorCount)
        ExportModuleRow(
          caption: ExportCaption.gifColors,
          child: FieldSlider(
            key: ValueKey<String>('$keyPrefix-gif-colors'),
            value: gif.colors.toDouble(),
            min: exportGifFewestColors.toDouble(),
            max: exportGifMostColors.toDouble(),
            divisions: exportGifMostColors - exportGifFewestColors,
            onChanged: enabled
                ? (next) => _changeGif(gif.copyWith(colors: next.round()))
                : null,
          ),
        ),
      _flyoutRow(
        ExportCaption.gifDither,
        PanelFlyoutButton(
          key: ValueKey<String>('$keyPrefix-gif-dither'),
          label: _gifDitherLabel(gif.dither),
          enabled: enabled,
          entriesBuilder: () => ExportGifDither.values.asFlyoutChoices(
            current: gif.dither,
            keyPrefix: '$keyPrefix-gif-dither-',
            labelOf: _gifDitherLabel,
            onPicked: (dither) => _changeGif(gif.copyWith(dither: dither)),
          ),
        ),
      ),
      ExportModuleRow(
        caption: ExportCaption.gifLoop,
        child: FieldSlider(
          key: ValueKey<String>('$keyPrefix-gif-loop'),
          value: gif.plays.toDouble(),
          min: 0,
          max: exportGifMostPlays.toDouble(),
          divisions: exportGifMostPlays,
          valueTextBuilder: _gifPlaysText,
          onChanged: enabled
              ? (next) => _changeGif(gif.copyWith(plays: next.round()))
              : null,
        ),
      ),
    ];
  }

  /// Zero plays FOREVER, so the bar's low end is a word, as the bitrate's
  /// automatic is.
  static String _gifPlaysText(double plays, String derived) => plays <= 0
      ? AppText.strings.exGifForever
      : AppText.strings.exGifPlays(plays.round());

  /// Zero is AUTO — the encoder picks — so the bar's low end is a word,
  /// not a number.
  static String _bitrateText(double mbps, String derived) =>
      mbps <= 0 ? AppText.strings.exBitrateAuto : derived;

  Widget _bitrateRow() => ExportModuleRow(
    caption: ExportCaption.bitrate,
    child: FieldSlider(
      key: ValueKey<String>('$keyPrefix-bitrate'),
      value: selection.videoBitrateMbps.clamp(0, 50).toDouble(),
      min: 0,
      max: 50,
      divisions: 50,
      unit: ' Mb',
      valueTextBuilder: _bitrateText,
      onChanged: enabled
          ? (next) =>
                _change(selection.copyWith(videoBitrateMbps: next.round()))
          : null,
    ),
  );

  Widget _channelsRow() => ExportChoiceRow<ExportChannels>(
    caption: ExportCaption.channels,
    keyPrefix: '$keyPrefix-channels',
    values: ExportChannels.values,
    selected: selection.effectiveChannels,
    keyOf: (channels) => channels.jsonValue,
    labelOf: (channels) => channels.name.toUpperCase(),
    onSelect: (channels) => _change(selection.copyWith(channels: channels)),
    enabledFor: (_) => enabled,
  );

  /// Whether a still that keeps alpha keeps its colour straight or
  /// multiplied by it (I-214-Q1 = 1, 유저 2026-12-10 「알파 형식 공통 곧은/미리
  /// 곱한 알파」).
  Widget _alphaRow() => ExportChoiceRow<ExportAlphaKind>(
    caption: ExportCaption.alpha,
    keyPrefix: '$keyPrefix-alpha',
    values: ExportAlphaKind.values,
    selected: selection.alphaKind,
    keyOf: (kind) => kind.jsonValue,
    labelOf: (kind) => switch (kind) {
      ExportAlphaKind.straight => AppText.strings.exAlphaStraight,
      ExportAlphaKind.premultiplied => AppText.strings.exAlphaPremultiplied,
    },
    onSelect: (kind) => _change(selection.copyWith(alphaKind: kind)),
    enabledFor: (_) => enabled,
  );

  Widget _backgroundRow() => ExportModuleRow.strip(
    caption: ExportCaption.background,
    strip: PillStrip(
      items: [
        PillItem(
          keyValue: '$keyPrefix-bg-white',
          label: AppText.strings.exWhite,
          selected: selection.backgroundArgb == 0xFFFFFFFF,
          onTap: enabled
              ? () => _change(selection.copyWith(backgroundArgb: 0xFFFFFFFF))
              : null,
        ),
        PillItem(
          keyValue: '$keyPrefix-bg-black',
          label: AppText.strings.exBlack,
          selected: selection.backgroundArgb == 0xFF000000,
          onTap: enabled
              ? () => _change(selection.copyWith(backgroundArgb: 0xFF000000))
              : null,
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final codecs = selection.isVideo
        ? capabilities.codecsFor(selection.container)
        : const <ExportVideoCodec>[];
    final showChannels = selection.offersAlpha;
    final showBackground =
        selection.isStill && selection.effectiveChannels == ExportChannels.rgb;
    final showBitrate = selection.isVideo && selection.videoCodec.takesBitrate;
    final showGif =
        selection.isVideo && selection.container == ExportVideoContainer.gif;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _formatRow(),
        if (selection.isVideo && codecs.length > 1) _codecRow(codecs),
        if (showBitrate) _bitrateRow(),
        if (showGif) ..._gifRows(),
        if (selection.isStill)
          ExportStillFormatRows(
            keyPrefix: keyPrefix,
            image: selection,
            onChanged: enabled ? _change : null,
          ),
        if (showChannels) _channelsRow(),
        if (selection.offersAlphaKind) _alphaRow(),
        if (showBackground) _backgroundRow(),
      ],
    );
  }
}

/// A still format's own rows — what its file is packed by: a JPG's quality,
/// a PNG's deflate level, a TGA's run-length switch, a TIFF's compression,
/// a WebP lossless or lossy and its quality — ONE set wherever a still is
/// written, a cel or a paper document, as the JPG's quality was alone
/// ([ExportQualityRow]).
///
/// 🗣️I-214-Q1 = 1 (유저 2026-12-10 「업계에 흔한 것만」): TGA compressed or not,
/// TIFF none / LZW / Deflate, PNG fast ↔ small — every one loses nothing —
/// and WebP lossless / lossy + quality (-Q2 = 1, libwebp). A lossless
/// WebP's quality row stays, unasked, where the lossy one asks it: the row
/// is there for both, as every row is (no UI that pops into existence).
class ExportStillFormatRows extends StatelessWidget {
  const ExportStillFormatRows({
    super.key,
    required this.keyPrefix,
    required this.image,
    required this.onChanged,
  });

  /// Leads each row's key: `-quality`, `-png-level`, `-tga-rle-…`,
  /// `-tiff-…`, `-webp-…` and `-webp-quality`.
  final String keyPrefix;
  final ExportFormatSelection image;

  /// Null while the window is busy.
  final ValueChanged<ExportFormatSelection>? onChanged;

  @override
  Widget build(BuildContext context) {
    final changed = onChanged;
    return switch (image.stillFormat) {
      ExportStillFormat.jpg => ExportQualityRow(
        keyValue: '$keyPrefix-quality',
        quality: image.jpgQuality,
        onChanged: changed == null
            ? null
            : (quality) => changed(image.copyWith(jpgQuality: quality)),
      ),
      ExportStillFormat.png => ExportModuleRow(
        caption: ExportCaption.compression,
        child: FieldSlider(
          key: ValueKey<String>('$keyPrefix-png-level'),
          value: image.pngLevel.toDouble(),
          min: exportPngFastest.toDouble(),
          max: exportPngSmallest.toDouble(),
          divisions: exportPngSmallest - exportPngFastest,
          onChanged: changed == null
              ? null
              : (next) => changed(image.copyWith(pngLevel: next.round())),
        ),
      ),
      ExportStillFormat.tga => ExportChoiceRow<bool>(
        caption: ExportCaption.compression,
        keyPrefix: '$keyPrefix-tga-rle',
        values: const [true, false],
        selected: image.tgaRunLength,
        keyOf: (on) => on ? 'on' : 'off',
        labelOf: (on) =>
            on ? AppText.strings.commonOn : AppText.strings.commonOff,
        onSelect: (on) => changed?.call(image.copyWith(tgaRunLength: on)),
        enabledFor: (_) => changed != null,
      ),
      ExportStillFormat.tiff => ExportChoiceRow<ExportTiffCompression>(
        caption: ExportCaption.compression,
        keyPrefix: '$keyPrefix-tiff',
        values: ExportTiffCompression.values,
        selected: image.tiffCompression,
        keyOf: (compression) => compression.jsonValue,
        labelOf: (compression) => switch (compression) {
          ExportTiffCompression.none => AppText.strings.commonNone,
          ExportTiffCompression.lzw => 'LZW',
          ExportTiffCompression.deflate => 'Deflate',
        },
        onSelect: (compression) =>
            changed?.call(image.copyWith(tiffCompression: compression)),
        enabledFor: (_) => changed != null,
      ),
      ExportStillFormat.webp => _webpRows(changed),
      ExportStillFormat.psd ||
      ExportStillFormat.bmp => const SizedBox.shrink(),
    };
  }

  /// A WebP's two rows: lossless or lossy, and the lossy one's quality —
  /// the row there for both, asked only of the lossy.
  Widget _webpRows(ValueChanged<ExportFormatSelection>? changed) => Column(
    mainAxisSize: MainAxisSize.min,
    // At the module's own edge, as every row of it stands. ↩️Centred till
    // 12-12: the compression row, a strip as wide as its words, stood in
    // from the others (card the-webp-compression-row-sits-indented,
    // 검증/서피스's I-214 판정).
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ExportChoiceRow<bool>(
        caption: ExportCaption.compression,
        keyPrefix: '$keyPrefix-webp',
        values: const [false, true],
        selected: image.webpLossy,
        keyOf: (lossy) => lossy ? 'lossy' : 'lossless',
        labelOf: (lossy) => lossy
            ? AppText.strings.exWebpLossy
            : AppText.strings.exWebpLossless,
        onSelect: (lossy) => changed?.call(image.copyWith(webpLossy: lossy)),
        enabledFor: (_) => changed != null,
      ),
      ExportQualityRow(
        keyValue: '$keyPrefix-webp-quality',
        quality: image.webpQuality,
        onChanged: changed == null || !image.webpLossy
            ? null
            : (quality) => changed(image.copyWith(webpQuality: quality)),
      ),
    ],
  );
}

/// 품질: a lossy file's quality, 1–100 — ONE row wherever a JPG or a lossy
/// WebP is written, a cel or a paper document.
class ExportQualityRow extends StatelessWidget {
  const ExportQualityRow({
    super.key,
    required this.keyValue,
    required this.quality,
    required this.onChanged,
  });

  final String keyValue;
  final int quality;

  /// Null while the window is busy.
  final ValueChanged<int>? onChanged;

  @override
  Widget build(BuildContext context) {
    final changed = onChanged;
    return ExportModuleRow(
      caption: ExportCaption.quality,
      child: FieldSlider(
        key: ValueKey<String>(keyValue),
        value: quality.clamp(1, 100).toDouble(),
        min: 1,
        max: 100,
        divisions: 99,
        onChanged: changed == null ? null : (next) => changed(next.round()),
      ),
    );
  }
}

/// What a PAPER DOCUMENT is written as — a timesheet's pages, a cut
/// envelope, the conte's page images: any still, JPG at a quality
/// ([paperDocumentFormat]; 유저 2026-10-05: 「시트 그리고 png말고 jpg도
/// 추가」 · I-117, 10-21: 「새 출력형식으로서 BMP TGA TIFF WEBP」, and a PSD
/// of its strata). Every still is written wherever the app runs, as in the
/// Format module's list ([ExportFormatCapabilities]).
///
/// A document that has a format which is no picture — the timesheet's
/// digital sheet, the conte's PDF — offers it in the same list ([before] ·
/// [after]), and the picture formats are marked only while a picture is
/// what is written ([pictured]).
class ExportPaperFormatModule extends StatelessWidget {
  const ExportPaperFormatModule({
    super.key,
    required this.keyPrefix,
    required this.caption,
    required this.image,
    required this.onImageChanged,
    this.pictured = true,
    this.before = const [],
    this.after = const [],
  });

  /// Leads every key of the module: the list's button `<keyPrefix>-file`,
  /// its rows `-png`, `-jpg` …, and `-quality`.
  final String keyPrefix;
  final ExportCaption caption;
  final ExportFormatSelection image;

  /// A picture format, picked — or its quality, moved. Null while the
  /// window is busy.
  final ValueChanged<ExportFormatSelection>? onImageChanged;
  final bool pictured;
  final List<PillItem> before;
  final List<PillItem> after;

  static String summarize(ExportFormatSelection image) =>
      image.stillFormat == ExportStillFormat.jpg
      ? 'JPG · ${image.jpgQuality}'
      : image.stillFormat.label;

  /// The format the button names: the picture's while a picture is written,
  /// else the [before] or [after] format standing.
  String get _shown {
    if (pictured) {
      return image.stillFormat.label;
    }
    for (final item in [...before, ...after]) {
      if (item.selected) {
        return item.label;
      }
    }
    return image.stillFormat.label;
  }

  /// One list, as the Format module's is (I-117, 유저 2026-10-21: 「형식
  /// 고르는건 기본적으로 출력창에서 코덱 고르듯이 리스트팝오버로」) — the
  /// formats that are no picture where they stood, [before] and [after] the
  /// pictures. ↩️A pill strip: PNG · JPG between them.
  ///
  /// [before] and [after] come as the window's pills ([PillItem]), so they
  /// keep the window's law for a press while an export runs — their own
  /// dead [PillItem.onTap] — and are listed as they are. Every row is then
  /// one value of the app's one picker ([PanelFlyoutValueChoices]).
  List<PanelFlyoutEntry> _entries() {
    final changed = onImageChanged;
    ({String key, String label, bool current, VoidCallback? pick}) listed(
      PillItem item,
    ) => (
      key: item.keyValue,
      label: item.label,
      current: item.selected,
      pick: item.onTap,
    );
    final rows = [
      for (final item in before) listed(item),
      for (final format in ExportStillFormat.values)
        (
          key: '$keyPrefix-${format.jsonValue}',
          label: format.label,
          current: pictured && image.stillFormat == format,
          pick: changed == null
              ? null
              : () => changed(image.copyWith(stillFormat: format)),
        ),
      for (final item in after) listed(item),
    ];
    return rows.asFlyoutValueChoices(
      current: rows.where((row) => row.current).firstOrNull,
      choiceOf: (row) => PanelFlyoutChoice(
        key: row.key,
        label: row.label,
        enabled: row.pick != null,
      ),
      onPicked: (row) => row.pick?.call(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final changed = onImageChanged;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExportModuleRow.buttons(
          caption: caption,
          buttons: [
            PanelFlyoutButton(
              key: ValueKey<String>('$keyPrefix-file'),
              label: _shown,
              enabled: changed != null,
              entriesBuilder: _entries,
            ),
          ],
        ),
        if (pictured)
          ExportStillFormatRows(
            keyPrefix: keyPrefix,
            image: image,
            onChanged: changed,
          ),
      ],
    );
  }
}

/// The Scope module: Cut/Project pills plus an optional tab-specific body
/// (Sequence's in/out fields, the Cels cut grid).
class ExportScopeModule extends StatelessWidget {
  const ExportScopeModule({
    super.key,
    required this.scope,
    required this.enabled,
    required this.onChanged,
    this.child,
  });

  final ExportScopeKind scope;
  final bool enabled;
  final ValueChanged<ExportScopeKind> onChanged;
  final Widget? child;

  static String summarize(ExportScopeKind scope) =>
      scope == ExportScopeKind.cut
      ? AppText.strings.exCut
      : AppText.strings.exProject;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExportChoiceRow<ExportScopeKind>(
          caption: ExportCaption.target,
          keyPrefix: 'export-scope',
          values: ExportScopeKind.values,
          selected: scope,
          keyOf: (kind) => kind.jsonValue,
          labelOf: (kind) => kind == ExportScopeKind.cut
              ? AppText.strings.exCut
              : AppText.strings.exProject,
          onSelect: onChanged,
          enabledFor: (_) => enabled,
        ),
        if (child != null) ...[const SizedBox(height: 1), child!],
      ],
    );
  }
}

/// The Size module with the v10 coupling: a project scope forces the
/// camera frame (per-cut canvases cannot make one movie), so the canvas is
/// only offered under the cut scope.
///
/// Picked from the app's one value list, as the codec is
/// (video-export-speed-Q1, 유저 2026-10-09: 「이 방식은 다른곳에서도
/// 쓸수있으면 쓰게하고싶음」). ↩️It was a pill strip, and its two answers —
/// a word and a size each — were cut to an ellipsis in every language (실측
/// 10-09, the app's own faces).
class ExportSizeModule extends StatelessWidget {
  const ExportSizeModule({
    super.key,
    required this.sizeMode,
    required this.cameraSize,
    required this.canvasSizes,
    required this.projectScope,
    required this.enabled,
    required this.onChanged,
    this.keyPrefix = 'export-size',
  });

  final ExportSizeMode sizeMode;
  final CanvasSize cameraSize;
  final Set<CanvasSize> canvasSizes;
  final bool projectScope;
  final bool enabled;
  final ValueChanged<ExportSizeMode> onChanged;

  /// What its keys are named under — `<prefix>`, `<prefix>-<mode>`: the
  /// cels' size is `export-size`, the film's its own (F-616).
  final String keyPrefix;

  static String summarize(ExportSizeMode mode) =>
      mode == ExportSizeMode.camera
      ? AppText.strings.exSizeCamera
      : AppText.strings.exSizeCanvas;

  /// What [mode] is called here: the frame it writes, and its size.
  String _labelOf(ExportSizeMode mode) {
    final strings = AppText.strings;
    return switch (mode) {
      ExportSizeMode.camera => strings.exCameraTemplate.replaceAll(
        '{size}',
        pixelSizeLabel(cameraSize.width, cameraSize.height),
      ),
      ExportSizeMode.canvas =>
        canvasSizes.length == 1
            ? strings.exCanvasTemplate.replaceAll(
                '{size}',
                pixelSizeLabel(
                  canvasSizes.first.width,
                  canvasSizes.first.height,
                ),
              )
            : strings.exCanvasPerCut,
    };
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: PanelFlyoutButton(
      key: ValueKey<String>(keyPrefix),
      label: _labelOf(sizeMode),
      enabled: enabled,
      entriesBuilder: () =>
          [
            ExportSizeMode.camera,
            if (!projectScope) ExportSizeMode.canvas,
          ].asFlyoutValueChoices(
            current: sizeMode,
            choiceOf: (mode) => PanelFlyoutChoice(
              key: '$keyPrefix-${mode.jsonValue}',
              label: _labelOf(mode),
            ),
            onPicked: onChanged,
          ),
    ),
  );
}

/// A lone file's name: typed alone, with the extension its format gives it
/// standing beside the field, fixed.
///
/// 🗣️F-221 (유저 2026-10-06): 「이름칸은 확장자랑 텍스트가 같이있는데 확장자는
/// 따로 나눠서 편집불가하게 그냥 띄우기만하고, 이름만 딱 있도록. 그렇게
/// 설정한대로 내보낼때 이름 지정되는 방식이지」.
///
/// 🗣️F-404 (유저 2026-10-19): the field opens EMPTY, and what the file is
/// called while it stays so shows faintly behind it — 「텍스트로 인식안되는데
/// 아무것도 안써져있으면 뒤에 흐리게 텍스트 보이게하는거」.
class ExportFileNameModule extends StatelessWidget {
  const ExportFileNameModule({
    super.key,
    required this.controller,
    required this.ghost,
    required this.extension,
    required this.enabled,
    required this.onChanged,
  });

  final TextEditingController controller;

  /// What the file is called while nothing is typed — the name the run
  /// writes then, shown behind the empty field.
  final String ghost;

  /// The format's own, without its dot.
  final String extension;
  final bool enabled;

  /// The name was typed on: what shows it elsewhere reads it again.
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppWindowTextField(
      label: AppText.strings.exFileLabel,
      fieldKey: const ValueKey<String>('export-file-name-field'),
      controller: controller,
      enabled: enabled,
      hint: ghost,
      onChanged: (_) => onChanged(),
      trailing: Text(
        '.$extension',
        key: const ValueKey<String>('export-file-extension'),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Sequence numbering: `<base>_0001.<ext>` — the base the name typed for
/// the sequence, as its film's is ([ExportFileNameModule], F-404), and what
/// the stills are called meanwhile behind it.
class ExportSequenceNamingModule extends StatelessWidget {
  const ExportSequenceNamingModule({
    super.key,
    required this.naming,
    required this.ghost,
    required this.enabled,
    required this.onChanged,
    required this.onNamed,
    required this.baseNameController,
  });

  final ExportSequenceNaming naming;

  /// The base the stills are numbered under while none is typed.
  final String ghost;
  final bool enabled;
  final ValueChanged<ExportSequenceNaming> onChanged;

  /// The name was typed on: what shows it elsewhere reads it again.
  final VoidCallback onNamed;
  final TextEditingController baseNameController;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: AppWindowTextField(
            label: AppText.strings.exBaseName,
            fieldKey: const ValueKey<String>('export-naming-base-field'),
            controller: baseNameController,
            enabled: enabled,
            hint: ghost,
            onChanged: (_) => onNamed(),
          ),
        ),
        const SizedBox(width: 8),
        _DigitsField(
          keyValue: 'export-naming-digits-field',
          digits: naming.digits,
          enabled: enabled,
          onChanged: (digits) => onChanged(naming.copyWith(digits: digits)),
        ),
      ],
    );
  }
}

/// How many digits a name's number is written in: one box wherever it is
/// asked, as wide as its number and the pencil beside it.
class _DigitsField extends StatefulWidget {
  const _DigitsField({
    required this.digits,
    required this.enabled,
    required this.onChanged,
    required this.keyValue,
  });

  final int digits;
  final bool enabled;
  final ValueChanged<int> onChanged;
  final String keyValue;

  @override
  State<_DigitsField> createState() => _DigitsFieldState();
}

class _DigitsFieldState extends State<_DigitsField> {
  late final TextEditingController _controller = TextEditingController(
    text: '${widget.digits}',
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 64 + ValuePencil.reach,
      child: AppWindowField(
        label: AppText.strings.exDigits,
        child: NumberPadField(
          keyValue: widget.keyValue,
          controller: _controller,
          enabled: widget.enabled,
          onChanged: (value) {
            final parsed = halfWidthInt(value);
            if (parsed != null) {
              widget.onChanged(parsed);
            }
          },
        ),
      ),
    );
  }
}

/// What a kind is called wherever the window names it — its pill in
/// 「내보낼 종류」 and its prefix field in the naming module.
String exportCelKindLabel(ExportCelKind kind) => switch (kind) {
  ExportCelKind.cel => AppText.strings.exCels,
  // The conte ROW's word (콘티), not the sheet panel's (콘티 용지): the kind
  // is the row's drawings, written as cels are.
  ExportCelKind.conte => AppText.strings.tlKindStoryboard,
  // The 미술 LABEL's own word — the kind is the rows that wear it (H103-Q5,
  // 유저 2026-11-30: 「이름을 「미술」로 되돌린다」). ↩️The image row's word,
  // while the kind was the image rows (F-578-Q4).
  ExportCelKind.art => layerStepLabel(LayerProcess.art),
  ExportCelKind.direction => AppText.strings.exSelDirection,
  ExportCelKind.timesheet => AppText.strings.panelTimesheet,
  ExportCelKind.envelope => AppText.strings.panelEnvelope,
  ExportCelKind.video => AppText.strings.exVideo,
};

/// A name's two fields — what goes before it and what after
/// ([ExportNameAffix]) — the window's, as the suffix's is, so a preset or a
/// reset can write them ([show]).
class ExportAffixFields {
  final TextEditingController prefix = TextEditingController();
  final TextEditingController suffix = TextEditingController();

  /// Sets both fields to [affix].
  void show(ExportNameAffix affix) {
    prefix.text = affix.prefix;
    suffix.text = affix.suffix;
  }

  void dispose() {
    prefix.dispose();
    suffix.dispose();
  }
}

/// The folders whose names take a prefix and a suffix.
enum _NamedFolder { project, cut }

/// Cel-file naming: the CSP-style options ported into the module grammar.
class ExportCelNamingModule extends StatelessWidget {
  const ExportCelNamingModule({
    super.key,
    required this.naming,
    required this.enabled,
    required this.onChanged,
    required this.suffixController,
    required this.prefixControllers,
    required this.projectFolderFields,
    required this.cutFolderFields,
    this.cutFolderHeld = false,
    this.prefixKinds = ExportCelKind.values,
  });

  final ExportCelNaming naming;
  final bool enabled;
  final ValueChanged<ExportCelNaming> onChanged;
  final TextEditingController suffixController;

  /// One field a kind ([ExportCelNaming.prefixOf]) — the window's, as the
  /// suffix's is, so a preset or a reset can write them.
  final Map<ExportCelKind, TextEditingController> prefixControllers;

  /// The project's and the cut's folder names' fields
  /// ([ExportCelNaming.projectFolderName] · [ExportCelNaming.cutFolderName]).
  final ExportAffixFields projectFolderFields;
  final ExportAffixFields cutFolderFields;

  /// Whether the cut folder is made whatever [naming] says
  /// ([CelsExportSpec.cutFolderHeld]): its pill reads chosen and takes no
  /// tap, and says why. [naming] keeps the user's own pick for when the
  /// hold lets go.
  final bool cutFolderHeld;

  /// The kinds whose files the tab writes, each asked its prefix — every
  /// kind on the Cels tab; the Simple Cels tab writes no document (I-220).
  final List<ExportCelKind> prefixKinds;

  /// How many prefix fields share a line of the settings column.
  static const int _prefixesPerLine = 3;

  /// 접두사: a field for every kind of [prefixKinds], empty for none.
  /// ⚠️Not trimmed: a prefix is whatever was typed, and what leads a file's
  /// name is usually one character.
  Widget _prefixFields() {
    Widget field(ExportCelKind kind) => Expanded(
      child: AppWindowTextField(
        label: exportCelKindLabel(kind),
        fieldKey: ValueKey<String>('export-cel-prefix-${kind.jsonValue}'),
        controller: prefixControllers[kind],
        enabled: enabled,
        onChanged: (value) => onChanged(naming.withPrefix(kind, value)),
      ),
    );
    final kinds = prefixKinds;
    return Column(
      children: [
        for (var first = 0; first < kinds.length; first += _prefixesPerLine)
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var at = first; at < first + _prefixesPerLine; at += 1) ...[
                if (at > first) const SizedBox(width: 8),
                // A short last line keeps the fields' width: an empty seat
                // where a kind would be.
                if (at < kinds.length)
                  field(kinds[at])
                else
                  const Expanded(child: SizedBox.shrink()),
              ],
            ],
          ),
      ],
    );
  }

  /// Three names the file can carry and the same three the folders can, as
  /// two multi-select strips. A [cutHeldBecause] holds the cut's pill
  /// chosen, untappable, with that as its tooltip.
  PillStrip _names({
    required String keyPrefix,
    required ({bool project, bool cut, bool layer}) chosen,
    required ExportCelNaming Function(String which) toggled,
    String? cutHeldBecause,
  }) {
    final strings = AppText.strings;
    PillItem item(String which, String label, bool selected, [String? held]) =>
        PillItem(
          keyValue: '$keyPrefix-$which',
          label: label,
          selected: selected || held != null,
          onTap: enabled && held == null
              ? () => onChanged(toggled(which))
              : null,
          tooltip: held,
        );
    return PillStrip(
      items: [
        item('project', strings.exProject, chosen.project),
        item('cut', strings.exCut, chosen.cut, cutHeldBecause),
        item('layer', strings.exLayer, chosen.layer),
      ],
    );
  }

  /// Whose the suffix is: what the user types, or each label's own
  /// ([ExportCelSuffix]).
  PillStrip _suffixChoice() {
    final strings = AppText.strings;
    return PillStrip(
      items: [
        for (final (from, label) in [
          (ExportCelSuffix.custom, strings.exSelCustom),
          (ExportCelSuffix.label, strings.exSuffixLabel),
        ])
          PillItem(
            keyValue: 'export-cel-suffix-${from.name}',
            label: label,
            selected: naming.suffixFrom == from,
            onTap: enabled
                ? () => onChanged(naming.copyWith(suffixFrom: from))
                : null,
          ),
      ],
    );
  }

  /// [folder]'s prefix and suffix, on a row of their own under 「폴더 생성」.
  ///
  /// 🗣️I-153 (유저 2026-11-04): 「폴더생성에서 컷이나 프로젝트 누르면
  /// 아래에 접두 접미사 텍스트 지정할수있도록」 — the row keeps its seat and
  /// its fields open when the folder is made (「없다가 생기는 UI 금지」).
  Widget _folderNameRow(_NamedFolder folder) {
    final strings = AppText.strings;
    final (caption, fields, affix, made) = switch (folder) {
      _NamedFolder.project => (
        ExportCaption.projectFolderName,
        projectFolderFields,
        naming.projectFolderName,
        naming.projectFolder,
      ),
      _NamedFolder.cut => (
        ExportCaption.cutFolderName,
        cutFolderFields,
        naming.cutFolderName,
        naming.cutFolder || cutFolderHeld,
      ),
    };
    ExportCelNaming named(ExportNameAffix to) => switch (folder) {
      _NamedFolder.project => naming.copyWith(projectFolderName: to),
      _NamedFolder.cut => naming.copyWith(cutFolderName: to),
    };
    Widget field(
      String side,
      TextEditingController controller,
      ExportNameAffix Function(String typed) typed,
    ) => Expanded(
      child: AppWindowTextField(
        label: side == 'prefix' ? strings.exPrefix : strings.exSuffix,
        fieldKey: ValueKey<String>('export-cel-folder-${folder.name}-$side'),
        controller: controller,
        enabled: enabled && made,
        onChanged: (value) => onChanged(named(typed(value))),
      ),
    );
    return ExportModuleRow(
      caption: caption,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          field(
            'prefix',
            fields.prefix,
            (typed) => affix.copyWith(prefix: typed),
          ),
          const SizedBox(width: 8),
          field(
            'suffix',
            fields.suffix,
            (typed) => affix.copyWith(suffix: typed),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Top to bottom the way the file is built: the folder it lands in, the
    // name it gets, what each kind's name starts with, then the digits and
    // suffix (유저 2026-09-09: 「젤 위에 폴더 생성, 이름 지정, 자릿수/접미사」).
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ExportModuleRow.strip(
          caption: ExportCaption.folders,
          help: AppText.strings.exFoldersTip,
          strip: _names(
            keyPrefix: 'export-cel-folder',
            chosen: (
              project: naming.projectFolder,
              cut: naming.cutFolder,
              layer: naming.layerFolder,
            ),
            toggled: (which) => switch (which) {
              'project' =>
                naming.copyWith(projectFolder: !naming.projectFolder),
              'cut' => naming.copyWith(cutFolder: !naming.cutFolder),
              _ => naming.copyWith(layerFolder: !naming.layerFolder),
            },
            cutHeldBecause: cutFolderHeld
                ? AppText.strings.exCutFolderHeld
                : null,
          ),
        ),
        _folderNameRow(_NamedFolder.project),
        _folderNameRow(_NamedFolder.cut),
        ExportModuleRow.strip(
          caption: ExportCaption.nameParts,
          help: AppText.strings.exNamePartsTip,
          strip: _names(
            keyPrefix: 'export-cel-include',
            chosen: (
              project: naming.includeProjectName,
              cut: naming.includeCutName,
              layer: naming.includeLayerName,
            ),
            toggled: (which) => switch (which) {
              'project' => naming.copyWith(
                includeProjectName: !naming.includeProjectName,
              ),
              'cut' => naming.copyWith(includeCutName: !naming.includeCutName),
              _ => naming.copyWith(
                includeLayerName: !naming.includeLayerName,
              ),
            },
          ),
        ),
        ExportModuleRow(
          caption: ExportCaption.prefix,
          child: _prefixFields(),
        ),
        ExportModuleRow.strip(
          caption: ExportCaption.suffix,
          help: AppText.strings.exSuffixTip,
          strip: _suffixChoice(),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            _DigitsField(
              keyValue: 'export-cel-digits-field',
              digits: naming.frameDigits,
              enabled: enabled,
              onChanged: (digits) =>
                  onChanged(naming.copyWith(frameDigits: digits)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AppWindowTextField(
                label: AppText.strings.exSuffix,
                fieldKey: const ValueKey<String>('export-cel-suffix-field'),
                controller: suffixController,
                // Its seat stays, locked, where the labels say the suffix:
                // what was typed is there for when they no longer do.
                enabled:
                    enabled && naming.suffixFrom == ExportCelSuffix.custom,
                onChanged: (value) =>
                    onChanged(naming.copyWith(suffix: value.trim())),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
