import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../models/app_language.dart';
import '../../models/canvas_size.dart';
import '../../models/canvas_viewport.dart';
import '../../models/media_asset.dart' show mediaAssetKindForPath;
import '../../models/sheet_form_fitting.dart';
import '../../models/sheet_paint_layer.dart';
import '../../models/sheet_paper.dart';
import '../../models/timesheet_document.dart';
import '../../models/timesheet_info.dart' show TimesheetHeaderField;
import '../../models/timesheet_sheet_kind.dart' show CompanySheet;
import '../../models/timesheet_words.dart';
import '../../models/user_sheet_form.dart';
import '../../models/xdts_viewer_sheet.dart';
import '../../services/media/media_byte_source.dart' show HoldMediaBytes;
import '../../services/media/viewer_document.dart';
import '../../services/sheet_form_library.dart';
import '../brush/brush_canvas_panel.dart' show CanvasTransportBand;
import '../brush/brush_edit_cache_invalidation_sink.dart';
import '../brush/sheet_canvas_panel.dart';
import '../media/open_viewer_document.dart';
import '../sheet_painting.dart' show paintSheetImageIn;
import '../text/app_face.dart';
import '../text/app_strings.dart';
import '../text/typed_text.dart';
import '../theme/app_theme.dart';
import '../timesheet/cut_sheet_document.dart' show sampleSheetDocument;
import '../timesheet/paint_timesheet_page.dart';
import '../timesheet/timesheet_document_painter.dart'
    show TimesheetDocumentLayout;
import '../timesheet/timesheet_words_in.dart';
import '../widgets/app_icon_button.dart';
import '../widgets/app_window.dart';
import '../widgets/drawn_again_when_the_screen_stands.dart';
import '../widgets/field_slider.dart';
import '../widgets/panel_flyout.dart';
import '../widgets/pill_strip.dart';
import 'dialog_verb.dart';
import 'sheet_form_fit_overlay.dart';

/// What 「서식 맞추기」 reads with: the bytes of the picture it is handed
/// ([hold] — the project's road to a file as it lies, I-197-Q2) and the
/// language its sample cut is written in ([notation] — the sheet's, as
/// every sheet prints in it).
typedef SheetFormFitting = ({HoldMediaBytes hold, AppLanguage notation});

/// Opens 「서식 맞추기」 on [source] — a picture or a PDF picked to make a
/// paper of, or the picture a kept paper was fitted on — called
/// [sourceName], read as [fitting] says. Fitted from [form] where it
/// is a kept paper's (「다시 맞추기…」), from the viewer's A3 sheet where it
/// is new; saved into [papers].
Future<void> showSheetFormFitting(
  BuildContext context, {
  required SheetFormLibrary papers,
  required SheetFormFitting fitting,
  required String source,
  required String sourceName,
  UserSheetForm? form,
}) => showDialog<void>(
  context: context,
  builder: (_) => SheetFormFittingWindow(
    papers: papers,
    fitting: fitting,
    source: source,
    sourceName: sourceName,
    form: form,
  ),
);

/// 「서식 맞추기」 (🗣️I-197-Q4, 유저 2026-12-09: 「그림대로」): a company's
/// paper — its picture, the page of it stood on — with our cells laid over
/// it, dragged onto its own by their handles, the numbers beside it
/// (I-197-Q3: 「그림 위에서 끌어 맞추기(숫자는 옆에)」). A handle held lights
/// the bars it moves; at rest they are grey (the legend's opacity bar's
/// law, R4 #6).
///
/// The paper is the sheet panels' ([SheetCanvasPanel]) — its pill, its
/// scrollbars, its 1:1, a PDF's pages turned under it — laid in the paper's
/// pixels at the timesheet's dpi: the picture kept is the page stood on,
/// made that size once (I-197-Q2: 「그림 + PDF」).
///
/// ⚠️A 「번호 폭」 bar stands among the drawn ones: the dialogue's start
/// handle moves the frame numbers' width, which the drawing gave no bar.
class SheetFormFittingWindow extends StatefulWidget {
  const SheetFormFittingWindow({
    super.key,
    required this.papers,
    required this.fitting,
    required this.source,
    required this.sourceName,
    this.form,
  });

  final SheetFormLibrary papers;
  final SheetFormFitting fitting;
  final String source;
  final String sourceName;
  final UserSheetForm? form;

  @override
  State<SheetFormFittingWindow> createState() => _SheetFormFittingWindowState();
}

class _SheetFormFittingWindowState extends State<SheetFormFittingWindow>
    with ShownAgainWhenTheScreenStands<SheetFormFittingWindow> {
  late UserSheetForm _form =
      widget.form ??
      paperStartingFrom(
        XdtsViewerSheet.a3SixSeconds,
        id: SheetFormLibrary.mintPaperId(),
        name: widget.sourceName,
        picture: widget.source,
        paperFormat: SheetPaperFormat.a3,
      );
  late final TextEditingController _name = TextEditingController(
    text: _form.name,
  );
  final BrushEditCacheInvalidationSink _cacheInvalidationSink =
      BrushEditCacheInvalidationSink();

  ViewerDocument? _document;
  int _page = 0;

  /// The page stood on at the paper's pixels — what is kept.
  ui.Image? _picture;

  /// Which ask for [_picture] is the latest: a turn or a paper of another
  /// size while one renders asks again.
  int _asked = 0;

  /// The handle held — whose bars are lit — and what it is dragged from:
  /// the paper as it stood at the press, and where on it the press was. A
  /// drag moves the handle's line by as much as the pointer went, never to
  /// the pointer: the mark stands off its line, and a press anywhere on it
  /// would have jumped the line there.
  ({SheetFormGrip handle, UserSheetForm form, Offset from})? _held;

  void _drag(Offset to) {
    if (_held case (:final handle, :final form, :final from)) {
      _set(handle.draggedBy(form, to - from));
    }
  }

  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void dispose() {
    _asked += 1;
    _name.dispose();
    _picture?.dispose();
    unawaited(_document?.dispose());
    super.dispose();
  }

  Future<void> _open() async {
    final kind = mediaAssetKindForPath(widget.source);
    final document = kind == null
        ? null
        : await openViewerDocument(
            kind,
            widget.source,
            hold: widget.fitting.hold,
            soundPeaks: (_) async => null,
          );
    if (!mounted) {
      unawaited(document?.dispose());
      return;
    }
    setState(() => _document = document);
    await _render();
  }

  /// The paper's pixels at the timesheet's dpi.
  SheetPaper get _paper => CompanySheet(_form).paper;

  /// Makes the page stood on a picture the paper's size.
  /// The page's picture was made in the screen's context, which went:
  /// made again in the new one.
  @override
  void drawAgainOnTheNewScreen() => unawaited(_render());

  Future<void> _render() async {
    final document = _document;
    if (document == null || document.pageCount == 0) {
      return;
    }
    final ask = ++_asked;
    final pixels = _paper.pixelSize;
    final image = await document.renderPage(
      _page,
      width: pixels.width,
      height: pixels.height,
    );
    if (!mounted || ask != _asked) {
      image.dispose();
      return;
    }
    setState(() {
      _picture?.dispose();
      _picture = image;
    });
  }

  void _set(UserSheetForm form) => setState(() => _form = form);

  /// [_form] with its value of [key] — the form's spelling — at [value].
  UserSheetForm _with(String key, Object value) =>
      UserSheetForm.fromJson({..._form.toJson(), key: value})!;

  void _setPaper(SheetPaperFormat paper) {
    _set(_with('paper', paper.name));
    unawaited(_render());
  }

  void _turnTo(int page) {
    setState(() => _page = page);
    unawaited(_render());
  }

  Future<void> _save() async {
    final picture = _picture;
    if (picture == null || _saving) {
      return;
    }
    setState(() => _saving = true);
    final png = await picture.toByteData(format: ui.ImageByteFormat.png);
    final typed = _name.text.trim();
    if (png != null) {
      await widget.papers.keep(
        _with('name', typed.isEmpty ? widget.sourceName : typed),
        picture: png.buffer.asUint8List(),
      );
    }
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, screen) {
      final room = AppWindow.screenShare(screen);
      return AppWindow(
        windowKey: const ValueKey<String>('sheet-form-fitting-window'),
        title: AppText.strings.sheetFormFitTitle,
        titleIcon: Icons.grid_on,
        width: room.width,
        height: room.height,
        scrollBody: false,
        bodyPadding: EdgeInsets.zero,
        onClose: () => Navigator.of(context).pop(),
        actions: saveActions(
          context,
          prefix: 'sheet-form-fitting',
          onSave: () => unawaited(_save()),
        ),
        body: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: _numbersWidth, child: _numbers()),
            const VerticalDivider(width: 1),
            Expanded(child: _sheet()),
          ],
        ),
      );
    },
  );

  static const double _numbersWidth = 300;

  /// The numbers beside the picture — the drawing's order, each group under
  /// its name.
  Widget _numbers() {
    final strings = AppText.strings;
    return SingleChildScrollView(
      primary: false,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          AppWindowField(
            label: strings.commonNameField,
            child: TextField(
              key: const ValueKey<String>('sheet-form-fitting-name'),
              controller: _name,
              inputFormatters: typedText(),
            ),
          ),
          AppWindowField(
            label: strings.sheetFormPaperSize,
            child: Align(
              alignment: Alignment.centerLeft,
              child: _paperButton(),
            ),
          ),
          AppWindowField(
            label: strings.sheetFormBodies,
            child: PillStrip(
              items: [
                for (final bodies in const [1, 2])
                  PillItem(
                    keyValue: 'sheet-form-fitting-bodies-$bodies',
                    label: '$bodies',
                    selected: _form.bodyAmount == bodies,
                    onTap: () => _set(_with('bodies', bodies)),
                  ),
              ],
            ),
          ),
          _group(strings.sheetFormBodyGroup, const [
            SheetFormNumber.left,
            SheetFormNumber.top,
            SheetFormNumber.height,
            SheetFormNumber.gap,
          ]),
          _group(strings.sheetFormColumnsGroup, const [
            SheetFormNumber.actions,
            SheetFormNumber.actionWidth,
            SheetFormNumber.frameNumberWidth,
            SheetFormNumber.dialogueWidth,
            SheetFormNumber.cells,
            SheetFormNumber.cellWidth,
            SheetFormNumber.cameras,
            SheetFormNumber.cameraWidth,
          ]),
          _group(strings.sheetFormRowsGroup, const [
            SheetFormNumber.head,
            SheetFormNumber.row,
            SheetFormNumber.second,
          ]),
          _header(),
          _group(strings.sheetFormMemoGroup, const [
            SheetFormNumber.memoLeft,
            SheetFormNumber.memoTop,
            SheetFormNumber.memoWidth,
            SheetFormNumber.memoHeight,
          ]),
          _group(strings.sheetFormLogoGroup, const [
            SheetFormNumber.logoLeft,
            SheetFormNumber.logoTop,
            SheetFormNumber.logoWidth,
            SheetFormNumber.logoHeight,
          ]),
        ],
      ),
    );
  }

  /// The paper's format, from the formats a sheet prints on — by its name
  /// alone, as the sheets name theirs (B4 the viewer's, I-162).
  Widget _paperButton() {
    return PanelFlyoutButton(
      key: const ValueKey<String>('sheet-form-fitting-paper'),
      label: _form.paperFormat.label,
      entriesBuilder: () => SheetPaperFormat.values.asFlyoutValueChoices(
        current: _form.paperFormat,
        choiceOf: (paper) => PanelFlyoutChoice(
          key: 'sheet-form-fitting-paper-${paper.name}',
          label: paper.label,
        ),
        onPicked: _setPaper,
      ),
    );
  }

  /// The header's numbers, then a row a box — the value it takes, its
  /// width and its taking away — and the adding of one (🗣️I-197-Q5
  /// 「칸마다 들어갈 값을 고른다」).
  Widget _header() {
    final strings = AppText.strings;
    return AppWindowField(
      label: strings.sheetFormHeaderGroup,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          for (final number in const [
            SheetFormNumber.infoLeft,
            SheetFormNumber.infoTop,
            SheetFormNumber.infoTitle,
            SheetFormNumber.infoBody,
          ])
            _bar(number),
          for (var box = 0; box < _form.info.length; box += 1) _boxRow(box),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey<String>('sheet-form-fitting-box-add'),
              onPressed: () => _set(_form.withBoxAdded()),
              icon: Icon(
                Icons.add,
                size: 16,
                color: AppColors.addGlyph(enabled: true),
              ),
              label: Text(strings.sheetFormBoxAdd),
            ),
          ),
        ],
      ),
    );
  }

  /// Header box [box]'s row: the value it takes, its width, its taking
  /// away.
  Widget _boxRow(int box) => Row(
    spacing: 4,
    children: [
      PanelFlyoutButton(
        key: ValueKey<String>('sheet-form-fitting-box$box-field'),
        label: _boxValue(_form.info[box].field),
        entriesBuilder: () =>
            <TimesheetHeaderField?>[
              ...TimesheetHeaderField.values,
              null,
            ].asFlyoutValueChoices(
              current: _form.info[box].field,
              choiceOf: (field) => PanelFlyoutChoice(
                key: 'sheet-form-fitting-box$box-${field?.name ?? 'none'}',
                label: _boxValue(field),
              ),
              onPicked: (field) => _set(_form.withBoxField(box, field)),
            ),
      ),
      Expanded(child: _bar(SheetFormBoxWidth(box))),
      AppIconButton(
        keyValue: 'sheet-form-fitting-box$box-remove',
        tooltip: AppText.strings.sheetFormBoxRemove,
        icon: const Icon(Icons.delete_outline),
        onPressed: () => _set(_form.withoutBox(box)),
      ),
    ],
  );

  /// What a header box takes, by name — 「없음」 for none.
  static String _boxValue(TimesheetHeaderField? field) => switch (field) {
    null => AppText.strings.sheetFieldNone,
    final field => AppText.strings.sheetField(field),
  };

  Widget _group(String label, List<SheetFormNumber> numbers) =>
      AppWindowField(
        label: label,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [for (final number in numbers) _bar(number)],
        ),
      );

  /// [number]'s bar — lit while the handle held moves it.
  Widget _bar(SheetFormValue number) {
    final ceiling = number.ceilingOn(_form.paperFormat);
    final floor = number.floor;
    final value = number.of(_form).clamp(floor, ceiling);
    final lit = _held?.handle.changes.contains(number) ?? false;
    return FieldSlider(
      key: ValueKey<String>('sheet-form-fitting-${number.key}'),
      label: switch (number) {
        SheetFormNumber() => AppText.strings.sheetFormNumber(number),
        SheetFormBoxWidth() => AppText.strings.sheetFormBoxWidth,
      },
      value: value,
      min: floor,
      max: ceiling,
      divisions: number.counts
          ? (ceiling - floor).round()
          : ((ceiling - floor) * 10).round(),
      unit: number.counts ? '' : ' mm',
      restingAccent: lit ? null : _resting,
      onChanged: (to) => _set(number.on(_form, to)),
    );
  }

  /// A bar's colour at rest — grey, as the legend's opacity bar's.
  static Color get _resting => AppColors.textDim;

  /// The sample cut printed on the paper as it is fitted (🗣️I-197-Q4) —
  /// in the notation language, headed by the paper's name.
  TimesheetDocument _sample() {
    final strings = AppStrings.of(widget.fitting.notation);
    return sampleSheetDocument(
      _form,
      words: (
        name: strings.sheetFormSampleName,
        dialogue: strings.sheetFormSampleDialogue,
        memo: strings.sheetFormSampleMemo,
      ),
    );
  }

  /// The picture with our cells over it, the handles on them.
  Widget _sheet() {
    final picture = _picture;
    final paper = _paper;
    final extent = paper.extent;
    final document = _document;
    final whole = Offset.zero & extent;
    return SheetCanvasPanel(
      key: ValueKey<CanvasSize>(paper.pixelSize),
      cacheInvalidationSink: _cacheInvalidationSink,
      sheetSize: extent,
      viewport: null,
      unframedFit: whole,
      fitFocusRect: whole,
      viewLimit: whole,
      documentName: widget.sourceName,
      oneToOneOnPill: true,
      drawingOn: false,
      transport: document == null
          ? null
          : CanvasTransportBand.ofPages(
              context,
              keyPrefix: 'sheet-form-fitting',
              page: (
                index: _page,
                count: document.pageCount,
                spell: (index) => '${index + 1}/${document.pageCount}',
              ),
              onTurnTo: _turnTo,
            ),
      content: (context, views) => Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              key: const ValueKey<String>('sheet-form-fitting-picture'),
              painter: SheetFormPicturePainter(
                picture: picture,
                viewport: views.shown,
                paper: whole,
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                key: const ValueKey<String>('sheet-form-fitting-sample'),
                painter: SheetFormSamplePainter(
                  sheet: _sample(),
                  words: timesheetWordsIn(widget.fitting.notation),
                  face: appFaceOf(DefaultTextStyle.of(context).style),
                  viewport: views.shown,
                  paper: whole,
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: SheetFormFitLines(
                  form: _form,
                  viewport: views.shown,
                  dpi: paper.dpi,
                ),
              ),
            ),
          ),
          for (final handle in sheetFormGrips(_form))
            SheetFormFitHandle(
              handle: handle,
              form: _form,
              viewport: views.shown,
              dpi: paper.dpi,
              held: _held?.handle == handle,
              onHeld: (at) => setState(
                () => _held = (handle: handle, form: _form, from: at),
              ),
              onDragged: _drag,
              onLetGo: () => setState(() => _held = null),
            ),
        ],
      ),
    );
  }
}

/// The page kept, stretched over the paper, through the view.
class SheetFormPicturePainter extends CustomPainter {
  SheetFormPicturePainter({
    required this.picture,
    required this.viewport,
    required this.paper,
  });

  final ui.Image? picture;
  final CanvasViewport viewport;
  final Rect paper;

  @override
  void paint(Canvas canvas, Size size) {
    final image = picture;
    if (image == null) {
      return;
    }
    canvas
      ..save()
      ..translate(viewport.panX, viewport.panY)
      ..scale(viewport.zoom);
    paintSheetImageIn(canvas, image, paper, FilterQuality.medium);
    canvas.restore();
  }

  @override
  bool shouldRepaint(SheetFormPicturePainter old) =>
      old.picture != picture || old.viewport != viewport;
}

/// The sample cut over the picture, through the view (🗣️I-197-Q4) — its
/// values alone, as a sheet prints them on this paper
/// ([paintTimesheetPage], the export's own painting): the picture is the
/// paper.
class SheetFormSamplePainter extends CustomPainter {
  SheetFormSamplePainter({
    required this.sheet,
    required this.words,
    required this.face,
    required this.viewport,
    required this.paper,
  });

  final TimesheetDocument sheet;
  final TimesheetWords words;
  final TextStyle face;
  final CanvasViewport viewport;
  final Rect paper;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..translate(viewport.panX, viewport.panY)
      ..scale(viewport.zoom)
      ..translate(paper.left, paper.top);
    paintTimesheetPage(
      canvas,
      document: sheet,
      layout: TimesheetDocumentLayout(document: sheet),
      pageIndex: 0,
      words: words,
      face: face,
      width: paper.width,
      height: paper.height,
      layers: const {SheetPaintLayer.content},
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(SheetFormSamplePainter old) =>
      old.sheet != sheet ||
      old.viewport != viewport ||
      old.face != face ||
      old.words != words;
}
