import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/sheet_sources.dart' show celColumnsAcrossOf;
import '../../models/timesheet_info.dart';
import '../../models/timesheet_sheet_kind.dart';
import '../../models/user_sheet_form.dart';
import '../../services/sheet_form_library.dart';
import '../widgets/app_tooltip.dart';
import '../widgets/number_pad_field.dart';
import '../widgets/value_hands.dart' show ValuePencil;
import '../widgets/app_window.dart';
import '../widgets/panel_flyout.dart';
import 'dialog_verb.dart';
import '../text/app_strings.dart';
import '../text/full_width_numerals.dart';
import '../widgets/pill_strip.dart';
import 'preset_file_doors.dart' show PresetShelf;
import 'sheet_form_doors.dart';
import 'sheet_form_fitting_window.dart' show SheetFormFitting;
import 'work_and_cut_setting_field.dart';

/// What the 「타임시트 서식」 window answers: the work's sheet format and the
/// paper of the cut the sheet shows — null in the gap, where there is no
/// cut to set it on — and whether it writes its fixed lines (`cutFixedText`
/// — null where none was picked, its `to` null for the format's; F-542).
typedef TimesheetFormat = ({
  TimesheetInfo info,
  TimesheetSheet? kind,
  ({bool? to})? cutFixedText,
});

/// 「타임시트 서식」: how the paper timesheet prints — the paper the cut on
/// the sheet prints on, which header boxes it carries, the stretch lines and
/// the fixed lines. Pops the edited [TimesheetFormat], or null when cancelled.
///
/// ⛔The work's words are not here: its title, episode and staff are set in
/// the work's settings (`WorkSettingsWindow`, 유저 09-25 「작품명/화수는
/// 이제 타임시트패널같은곳에서 편집안하게 … 해당 설정은 프로젝트 설정쪽에」).
/// The sheet's own format stays with the sheet's panel (유저 09-25: 「이거는
/// 버튼둬서 바꿀수있게. 타임시트 서식 변경? 뭐 이런 버튼 둬서 창 열어서
/// 관련된거 편집하는창」).
///
/// Every choice is the export window's pill (유저 09-25: 「시트나 머리칸이나
/// 이런 설정 토글은 기존 출력창의 토글같은거 버튼 재사용해서 알기쉽게」):
/// the header boxes are one strip with several on at once, and each yes/no
/// is one [TogglePill]. The paper alone is a list (🗣️F-647 ②, 2026-12-04:
/// 「리스트팝오버로 뜨도록」) — six sheets, ours and the XDTS Viewer's, and
/// under them the company papers this device keeps (I-197-Q4).
class TimesheetFormatWindow extends StatefulWidget {
  const TimesheetFormatWindow({
    super.key,
    required this.initialInfo,
    this.sheet,
    this.papers,
    this.fitting,
    this.shelves = const [],
  });

  final TimesheetInfo initialInfo;

  /// The company papers this device keeps (I-197) — listed under the app's
  /// own, each picked, sent out or taken away from its row. Null keeps none
  /// (a window built without the app's, a test's).
  final SheetFormLibrary? papers;

  /// How a picture or a PDF picked to make a paper of is read and its
  /// sample written (I-197-Q2 · Q4). Null fits none.
  final SheetFormFitting? fitting;

  /// Where the preset files it brings in go, by what each holds.
  final List<PresetShelf> shelves;

  /// The cut the sheet shows: the paper it chose, the cel rows of each of
  /// its blocks and the frames a second it counts — what decides which
  /// papers it can print on ([sheetKindRefusal]) and which leave rows off
  /// ([TimesheetSheetRowsLeftOff.celRowsLeftOff]) — the words that say
  /// which cut, and the fixed text it keeps (null for the format's). Null
  /// in the gap.
  final ({
    TimesheetSheet kind,
    ({int action, int cel}) celRows,
    int fps,
    String words,
    bool? fixedText,
  })?
  sheet;

  @override
  State<TimesheetFormatWindow> createState() => _TimesheetFormatWindowState();
}

class _TimesheetFormatWindowState extends State<TimesheetFormatWindow> {
  late final Set<TimesheetHeaderField> _hiddenFields = {
    ...widget.initialInfo.hiddenFields,
  };
  late final _StretchLine _actionLine = _StretchLine(
    widget.initialInfo.exposureBarThreshold,
    suggested: TimesheetInfo.defaultExposureBarThreshold,
  );
  late final _StretchLine _cellLine = _StretchLine(
    widget.initialInfo.cellExposureBarThreshold,
    suggested: TimesheetInfo.defaultCellExposureBarThreshold,
  );
  late TimesheetSheet? _kind = widget.sheet?.kind;
  late bool _fixedText = widget.initialInfo.sheetFixedText;
  late bool _shortBooks = widget.initialInfo.sheetBookNamesShortened;
  late bool _logo = widget.initialInfo.sheetLogo;

  /// The cut's own fixed text as picked — null until one is, so saving
  /// leaves it as it stands.
  ({bool? to})? _cutFixedText;

  @override
  void dispose() {
    _actionLine.n.dispose();
    _cellLine.n.dispose();
    super.dispose();
  }

  void _submit() {
    // 🚨★★★copyWith, NOT a fresh TimesheetInfo. Building one from scratch
    // listed the fields this dialog edits and silently dropped every field
    // it does not — `staff` and `logoAssetPath` both default to empty, so
    // opening this window and pressing save WIPED the production staff and
    // the logo. Nothing said so; they simply were not there afterwards.
    //
    // ⛔A re-construction cannot be made safe by remembering to add the
    // next field: remembering is the part that failed. `copyWith` carries
    // what it was not asked about ([[make-the-invariant-unrepresentable]]).
    final format = (
      info: widget.initialInfo.copyWith(
        hiddenFields: {..._hiddenFields},
        exposureBarThreshold: () => _actionLine.threshold,
        cellExposureBarThreshold: () => _cellLine.threshold,
        sheetFixedText: _fixedText,
        sheetBookNamesShortened: _shortBooks,
        sheetLogo: _logo,
      ),
      kind: _kind,
      cutFixedText: _cutFixedText,
    );
    Navigator.of(context).pop(format);
  }

  /// The papers the cut prints on, in one list — ours and the XDTS
  /// Viewer's (I-162) — the one the sheet prints on now named on the
  /// button. A paper the cut cannot print on keeps its row, off, and says
  /// why ([sheetKindRefusal]); in the gap the list does not open.
  ///
  /// 🗣️F-647 ② (유저 2026-12-04): 「시트 길이랑 뷰어용지랑 다른항목인데,
  /// 애초에 서식을 고른다는거에서 같은 항목이니 시트 용지? 서식 설정이라는
  /// 거에서 리스트팝오버로 뜨도록. 우리앱은 Anicel 3초 Anicel 6초 이런식?」.
  /// ↩️Two pill strips, 시트 길이 and XDTS 뷰어 용지, one choice across both.
  ///
  /// 🗣️F-647-Q1 (유저 2026-12-04 → `paper-dpi`): each paper says its
  /// format and dpi beside its name — 「Anicel 6초 (A3 150dpi)」 — the
  /// app's measure of a sheet (F-294), the same whatever the cut.
  Widget _paper() {
    final sheet = widget.sheet;
    final chosen = _kind;
    final printed = sheet == null || chosen == null
        ? TimesheetSheetKind.sixSeconds
        : sheetKindFor(chosen, celColumns: celColumnsAcrossOf(sheet.celRows), fps: sheet.fps);
    final strings = AppText.strings;
    String nameOf(TimesheetSheet kind) =>
        '${strings.sheetKindName(kind)} (${kind.paper.name})';
    PanelFlyoutChoice choiceOf(TimesheetSheet kind) {
      final refusal = sheet == null
          ? null
          : sheetKindRefusal(
              kind,
              celColumns: celColumnsAcrossOf(sheet.celRows),
              fps: sheet.fps,
            );
      return PanelFlyoutChoice(
        key: 'timesheet-format-paper-${switch (kind) {
          TimesheetSheetKind(:final jsonValue) => jsonValue,
          CompanySheet(:final form) => 'form-${form.id}',
        }}',
        label: nameOf(kind),
        enabled: refusal == null,
        warning: sheet == null || refusal == null
            ? null
            : strings.sheetKindRefused(refusal, celColumns: celColumnsAcrossOf(sheet.celRows)),
      );
    }

    return PanelFlyoutButton(
      key: const ValueKey<String>('timesheet-format-paper'),
      label: nameOf(printed),
      enabled: sheet != null,
      entriesBuilder: () => [
        ..._paperOrder.asFlyoutValueChoices(
          current: printed,
          choiceOf: choiceOf,
          onPicked: (kind) => setState(() => _kind = kind),
        ),
        ..._companyPapers(printed, nameOf),
      ],
    );
  }

  /// What [paper]'s row warns of where the cut's rows overflow it — 「n행이
  /// 용지에 안 들어감」, the 「타임시트 서식」 button's warning
  /// (🗣️I-197-Q8, 유저 2026-12-10: 「서식 버튼이 빨개지고 툴팁으로」 — 「서식
  /// 창 용지 목록의 그 회사 용지 행에도 같은 경고」).
  String? _rowsLeftOffOn(TimesheetSheet paper) {
    final rows = widget.sheet?.celRows;
    final leftOff = rows == null ? 0 : paper.celRowsLeftOff(rows);
    return leftOff == 0 ? null : AppText.strings.sheetRowsLeftOff(leftOff);
  }

  /// The company papers under the app's own (🗣️I-197-Q4 「그림대로」): their
  /// heading, a row each — picked by its body, sent out or taken away from
  /// its ▸ — and the row that brings one in. The paper the cut prints on
  /// keeps a row of its own where this device keeps no paper of its id (a
  /// project from another device, a paper taken away since): it is the
  /// cut's own copy (I-197-Q1).
  ///
  /// ⚠️The heading and the bringing row stand with no paper kept too:
  /// 「없다가 생기는 UI 금지」.
  List<PanelFlyoutEntry> _companyPapers(
    TimesheetSheet printed,
    String Function(TimesheetSheet kind) nameOf,
  ) {
    final papers = widget.papers;
    final fitting = widget.fitting;
    final kept = papers?.forms ?? const <UserSheetForm>[];
    final chosen = switch (printed) {
      CompanySheet(:final form) => form,
      _ => null,
    };
    final strings = AppText.strings;
    // [kept] is the paper as the device keeps it, which its ▸ asks for: the
    // one the row shows is on its picture's path, and the library knows a
    // picture by its name alone ([SheetFormLibrary.paperOf]).
    PanelFlyoutItem row(CompanySheet paper, {UserSheetForm? kept}) {
      final form = paper.form;
      final key = 'timesheet-format-paper-form-${form.id}';
      return PanelFlyoutItem(
        keyValue: key,
        label: nameOf(paper),
        selected: form.id == chosen?.id,
        warning: _rowsLeftOffOn(paper),
        onSelected: () => setState(() => _kind = paper),
        submenuBuilder: papers == null || fitting == null || kept == null
            ? null
            : () => [
                PanelFlyoutItem(
                  keyValue: '$key-refit',
                  label: strings.sheetFormRefit,
                  icon: Icons.grid_on,
                  onSelected: () => unawaited(
                    refitSheetForm(context, papers, kept, fitting: fitting),
                  ),
                ),
                PanelFlyoutItem(
                  keyValue: '$key-export',
                  label: strings.sheetFormExport,
                  icon: Icons.upload_file_outlined,
                  onSelected: () =>
                      unawaited(exportSheetForm(context, papers, kept)),
                ),
                PanelFlyoutItem(
                  keyValue: '$key-delete',
                  label: strings.commonDelete,
                  icon: Icons.delete_outline,
                  danger: true,
                  onSelected: () => unawaited(papers.remove(kept.id)),
                ),
              ],
      );
    }

    return [
      PanelFlyoutHeader(strings.sheetFormsMine),
      if (chosen != null && !kept.any((form) => form.id == chosen.id))
        row(CompanySheet(chosen)),
      for (final form in kept) row(papers!.paperOf(form), kept: form),
      const PanelFlyoutDivider(),
      PanelFlyoutItem(
        keyValue: 'timesheet-format-paper-import',
        label: strings.sheetFormImport,
        icon: Icons.file_open_outlined,
        enabled: papers != null && fitting != null,
        onSelected: () => unawaited(
          pickSheetFormFiles(
            context,
            papers!,
            fitting: fitting!,
            shelves: widget.shelves,
          ),
        ),
      ),
    ];
  }

  /// Ours first, the shorter sheet before the longer, then the viewer's.
  static final List<TimesheetSheet> _paperOrder = [
    TimesheetSheetKind.threeSeconds,
    TimesheetSheetKind.sixSeconds,
    for (final kind in TimesheetSheetKind.values)
      if (kind.xdts != null) kind,
  ];

  void _toggleField(TimesheetHeaderField field) => setState(() {
    if (!_hiddenFields.remove(field)) {
      _hiddenFields.add(field);
    }
  });

  /// The header's boxes, and after them the logo's — the one that is off
  /// until it is put in ([TimesheetInfo.sheetLogo]).
  Widget _headerBoxes() => PillStrip(
    items: [
      for (final field in TimesheetHeaderField.values)
        PillItem(
          keyValue: 'timesheet-format-visible-${field.name}',
          label: AppText.strings.sheetField(field),
          selected: !_hiddenFields.contains(field),
          onTap: () => _toggleField(field),
        ),
      PillItem(
        keyValue: 'timesheet-format-visible-logo',
        label: AppText.strings.sheetFormLogoGroup,
        selected: _logo,
        onTap: () => setState(() => _logo = !_logo),
      ),
    ],
  );

  /// One block's stretch line, [label]led: whether it is drawn, and from
  /// how long a run. The ACTION and CELL blocks each have one, set apart
  /// (F-430).
  Widget _stretchLine(String label, String keyValue, _StretchLine line) {
    final strings = AppText.strings;
    return AppWindowField(
      label: label,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TogglePill(
              keyValue: keyValue,
              on: line.on,
              words: (
                on: strings.sheetStretchLineOn,
                off: strings.sheetStretchLineOff,
              ),
              onChanged: (on) => setState(() => line.on = on),
            ),
            const SizedBox(width: 12),
            // The threshold keeps its place while the line is off, refusing
            // input rather than leaving (「없다가 생기는 UI 금지」) — it used
            // to appear only once the line was switched on.
            AppTooltip(
              message: strings.sheetStretchLineHelp,
              child: SizedBox(
                width: 72 + ValuePencil.reach,
                child: NumberPadField(
                  keyValue: '$keyValue-threshold',
                  controller: line.n,
                  enabled: line.on,
                  prefixText: 'N  ',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Whether a page writes its fixed lines: the whole work's and the cut's,
  /// as the conte's window sets its own (F-542).
  Widget _fixedTextField() {
    final strings = AppText.strings;
    return FixedTextSettingField(
      work: TogglePill(
        keyValue: 'timesheet-format-fixed-text',
        on: _fixedText,
        words: (on: strings.conteOutlineOn, off: strings.conteOutlineOff),
        onChanged: (on) => setState(() => _fixedText = on),
      ),
      keyValue: 'timesheet-format-cut-fixed-text',
      cutWords: widget.sheet?.words,
      picked: _cutFixedText,
      stands: widget.sheet?.fixedText,
      onPicked: (on) => setState(() => _cutFixedText = (to: on)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppText.strings;
    return AppWindow(
      windowKey: const ValueKey<String>('timesheet-format-window'),
      title: strings.sheetFormatTitle,
      titleIcon: Icons.description_outlined,
      onClose: () => Navigator.of(context).pop(),
      width: 460,
      // ⛔The body does NOT bring its own scroller. `AppWindow` already
      // scrolls it, and it applies the body padding OUTSIDE that scroller —
      // so the window's bar lands on 12px of dead padding, while a bar
      // belonging to a scroller in HERE would lie across the right edge of
      // every field and swallow the taps that focus them.
      body: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            AppWindowField(
              label: strings.sheetPaper,
              child: Align(alignment: Alignment.centerLeft, child: _paper()),
            ),
            AppWindowField(
              label: strings.sheetVisibleBoxes,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _headerBoxes(),
              ),
            ),
            _stretchLine(
              strings.sheetStretchLineAction,
              'timesheet-format-stretch-line-action',
              _actionLine,
            ),
            _stretchLine(
              strings.sheetStretchLineCell,
              'timesheet-format-stretch-line-cell',
              _cellLine,
            ),
            AppWindowField(
              label: strings.sheetBookNamesShortened,
              child: Align(
                alignment: Alignment.centerLeft,
                child: TogglePill(
                  keyValue: 'timesheet-format-book-names-shortened',
                  on: _shortBooks,
                  words: (
                    on: strings.conteOutlineOn,
                    off: strings.conteOutlineOff,
                  ),
                  onChanged: (on) => setState(() => _shortBooks = on),
                ),
              ),
            ),
            _fixedTextField(),
          ],
        ),
      ),
      actions: saveActions(
        context,
        prefix: 'timesheet-format',
        onSave: _submit,
      ),
    );
  }
}

/// One block's stretch line as the window edits it: whether it is drawn
/// ([on]) and the run it starts past ([n]) — kept while the line is off,
/// so switching it back on brings the same N back.
class _StretchLine {
  _StretchLine(int? threshold, {required this.suggested})
    : on = threshold != null,
      n = TextEditingController(text: '${threshold ?? suggested}');

  bool on;
  final TextEditingController n;

  /// The N a line switched on starts from when its field holds none.
  final int suggested;

  /// The threshold the work keeps: null when the line is off.
  int? get threshold =>
      on ? (halfWidthInt(n.text) ?? suggested).clamp(1, 999) : null;
}
