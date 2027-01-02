import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../models/canvas_size.dart';
import '../../models/conte/conte_page_marks.dart'
    show
        conteActionWordsDrop,
        conteDialogueWords,
        conteInkArgb,
        conteLengthWords,
        conteNameWords;
import '../../models/conte/conte_sheet_layout.dart';
import '../../models/conte/conte_sheet_source.dart';
import '../../models/conte/conte_words.dart';
import '../canvas/picture_up_view.dart' show PaperViews;
import '../editor_session_manager.dart';
import '../effective_device_pixel_ratio.dart';
import '../sheet/sheet_hover.dart' show SheetHoverLook;
import '../sheet/sheet_image_cache.dart' show SheetImageLookup;
import '../sheet/sheet_ink_layer.dart' show SheetInkScreens;
import '../sheet/sheet_ink_strokes.dart';
import '../sheet/sheet_playhead.dart'
    show SheetPlayheadPainter, sheetPlayheadMoves;
import '../sheet/sheet_presses.dart';
import '../sheet/sheet_strata.dart';
import '../sheet/sheet_text_edit_layer.dart';
import '../sheet/sheet_windows.dart' show SheetInkWindow, sheetInkAbovePicture;
import '../sheet_painting.dart'
    show
        SheetPictureLookup,
        SheetPictureOverInk,
        SheetTextStyle,
        sheetLineTops,
        sheetWordsBox,
        sheetWordsBox;
import '../text/canvas_letter_faces.dart';
import '../sliced_value_listenable_builder.dart'
    show SlicedValueListenableScope;
import '../timeline/memo_token.dart' show ByIdentity;
import '../timeline/timeline_drag_preview.dart' show TimelineDragPreview;
import '../widgets/tick_layer.dart' show TickLayer;
import 'conte_fonts.dart';
import 'conte_ink.dart';
import 'conte_page_painter.dart';
import 'conte_picture_ink.dart';
import 'conte_picture_live.dart';
import 'conte_words_in.dart';

/// One page of the conte's book on the panel — every layer in the page's
/// own space under [views], the panel's views moved to where the page
/// lies in the stack (F-201): its printed strata, its cells' presses, its
/// ACTION editing and the pictures drawing live.
///
/// ⛔The pen is not here. One ink layer lies over every page on screen
/// (`ConteInkLayer`), its windows moved to their pages — a layer per page
/// would take every press for the page on top.
class ConteBookPage extends StatelessWidget {
  const ConteBookPage({
    super.key,
    required this.page,
    required this.source,
    required this.views,
    required this.session,
    required this.pictureFor,
    this.picturesMadeOf,
    required this.onSelectCell,
    required this.onNameCut,
    required this.onLengthOf,
    required this.onDialogue,
    required this.wordsRefusalOf,
    required this.onWords,
    required this.drawing,
    this.inkWindows = const [],
    this.inkStrokes,
    this.imageFor,
    this.imageRepaint,
    this.picturesLanded,
    this.inkController,
    this.pictures = const [],
    this.cels,
    this.picturesOverInk = const [],
    this.playheadPlace,
  });

  final ContePageLayout page;
  final ConteSheetSource source;

  /// The panel's views, moved to where this page lies: the pictures that
  /// draw live go by the one as it is, and what the page prints and takes
  /// presses on by the one those pictures stand at ([PaperViews]).
  final PaperViews views;
  final EditorSessionManager session;

  /// A cell's picture at the size its window shows it.
  final SheetPictureLookup pictureFor;

  /// What those pictures are made of ([ContePagePainter.picturesMadeOf]).
  final List<Object?> Function()? picturesMadeOf;

  /// A cell's press: its cut, its storyboard row and its frame.
  final ValueChanged<ContePlacedCell> onSelectCell;

  /// A press on a cut's name.
  final ValueChanged<ContePlacedCell> onNameCut;

  /// A press on a length of the TIME column: the cell's own panel's, or its
  /// whole cut's, where the cut's total prints.
  final void Function(ContePlacedCell cell, {required bool whole}) onLengthOf;

  /// A press on the DIALOGUE column by a cell's rows: on one of the lines it
  /// writes, or on a cell that writes none.
  final void Function(ContePlacedCell cell, ConteDialogueLine? line) onDialogue;

  /// Why a cell with no block takes no words — null where it takes them.
  final String? Function(ContePlacedCell cell) wordsRefusalOf;

  /// Words typed in a cell.
  final void Function(ContePlacedCell cell, String words) onWords;

  /// Whether the sheet takes ink now — its windows show the surfaces the
  /// pen draws on ([SheetInkController.shownSurfaceFor]).
  final bool drawing;

  /// The windows this page's ink shows through, in its own space: the
  /// pen's own while it is on, which take a stroke where no block has been
  /// written on yet ([conteInkWindows]).
  final List<SheetInkWindow> inkWindows;

  /// The strokes in flight on [inkWindows], which the pen's views write
  /// ([ConteInkLayer]) and this page's ink screens show.
  final SheetInkStrokes? inkStrokes;

  /// A media image by its asset path — the logo, the cover's picture.
  final SheetImageLookup? imageFor;

  /// Says a media image [imageFor] had no answer for has landed.
  final Listenable? imageRepaint;

  /// Says a cell's picture has landed.
  final Listenable? picturesLanded;

  /// The sheet's saved ink; null prints none.
  final ConteInkController? inkController;

  /// The pictures of this page the brush draws into, drawn live while it
  /// is on — each in this page's own space.
  final List<ContePicture> pictures;

  /// The cels those pictures draw into.
  final ContePictureInkController? cels;

  /// This page's pictures and where each shows its cut's canvas, brush on
  /// or off: the page's printed ink shows nowhere there (F-216).
  final List<SheetPictureOverInk> picturesOverInk;

  /// The two ends of the cell the playhead stands on — its CUT and TIME
  /// columns across its rows (F-711), where that cell is on this page —
  /// read as it moves ([SheetPlayheadPainter]); none lays no wash.
  final List<Rect> Function()? playheadPlace;

  @override
  Widget build(BuildContext context) {
    final paper = Stack(
      fit: StackFit.expand,
      children: [
        _strata(context),
        // Over the page and under its ink: the pictures the brush draws
        // into, composited live while it is on — where the brush off prints
        // them, the picture stratum, so the switch moves no pixel (F-215).
        if (pictures.isNotEmpty)
          KeyedSubtree(
            key: const ValueKey<String>('conte-live-pictures'),
            child: _livePictures(context),
          ),
      ],
    );
    return Stack(
      children: [
        // Its ink over them, the brush on or off (F-215): the pen's views
        // lie over every page (`ConteInkLayer`).
        if (_inkScreens(paper) case final screens?)
          Positioned.fill(
            key: const ValueKey<String>('conte-ink-screens'),
            child: screens,
          )
        else
          Positioned.fill(child: paper),
        if (playheadPlace case final place?) _playhead(context, place),
        // Under the ink window: reachable exactly when the brush is off
        // (the switch doubles as the edit-mode switch, the timesheet's
        // header-edit rule).
        Positioned.fill(
          child: SheetPresses(
            key: const ValueKey<String>('conte-cell-tap-layer'),
            presses: _presses(),
            viewport: views.shown,
          ),
        ),
        Positioned.fill(
          child: SheetTextEditLayer(
            targets: _actionTargets(),
            viewport: views.shown,
            fieldKey: 'conte-action-field',
            barrierKey: 'conte-action-edit-barrier',
          ),
        ),
      ],
    );
  }

  /// The ends of the cell the playhead stands on, washed over everything
  /// the page shows there — its ink too — as the timesheet washes its row:
  /// the sheets' one playhead layer ([SheetPlayheadPainter]), on a tick
  /// layer, repainted alone as the playhead moves. It takes no press. The
  /// picture and the words between the ends stay clear (F-711).
  ///
  /// 🗣️conte-paper-follows-the-active-cut-and-the-playhead Q2 (유저
  /// 2026-12-14): 「타임시트처럼 위에 반투명으로 덮는다」. The paper still
  /// marks no cell being WORKED on (유저 2026-09-25, [_strata]) — this is
  /// where the playhead stands, the timesheet's row. Drawn live as the
  /// timesheet's is (a-row-pick-breaks-the-timeline-dock-image, 12-18 —
  /// [TickLayer.alwaysLive]).
  Widget _playhead(BuildContext context, List<Rect> Function() place) =>
      Positioned.fill(
        child: IgnorePointer(
          child: TickLayer.heard(
            alwaysLive: true,
            child: CustomPaint(
              key: const ValueKey<String>('conte-playhead-overlay'),
              painter: SheetPlayheadPainter(
                placeOf: place,
                paper: Size(page.metrics.pageWidth, page.metrics.pageHeight),
                facts: ByIdentity(page),
                viewport: views.shown,
                effectiveRatio: EffectiveDevicePixelRatio.of(context),
                repaint: sheetPlayheadMoves(session),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );

  /// This page's ink as it shows over [paper] ([SheetInkScreens]) —
  /// yielding to its pictures where they show their cuts' canvases (F-216) —
  /// or null with no ink to show.
  Widget? _inkScreens(Widget paper) {
    final ink = inkController;
    final strokes = inkStrokes;
    if (ink == null || strokes == null) {
      return null;
    }
    return SheetInkScreens(
      windows: inkWindows,
      keyPrefix: 'conte',
      views: views,
      surfaceOf: (window) =>
          ink.shownSurfaceFor(null, window.key, drawing: drawing),
      strokes: strokes,
      inkChanges: ink,
      above: [for (final over in picturesOverInk) sheetInkAbovePicture(over)],
      imageFor: imageFor,
      imageRepaint: imageRepaint,
      photoHold: session.sheetPhotoHold,
      paper: paper,
      drawnOn: drawing,
    );
  }

  Widget _livePictures(BuildContext context) => ContePictureLive(
    // A picture that refuses the pen shows what it prints.
    pictures: [
      for (final picture in pictures)
        if (picture.window.refusal == null) picture,
    ],
    session: session,
    surfaceOf: (picture) => cels!
        .sessionStateFor(
          picture.window.plane! as CanvasSize,
          picture.window.key,
        )
        .canvasState
        .currentSurface,
    strokes: inkStrokes!,
    views: views,
    effectiveRatio: EffectiveDevicePixelRatio.of(context),
    paper: ui.Size(page.metrics.pageWidth, page.metrics.pageHeight),
    fontFamily: source.fontFamily,
  );

  /// The ACTION column's in-place targets: a tap on a cell's ACTION edits it
  /// on the paper (유저 2026-09-25: 「액션은 콘티프리뷰에서 해당 칸 누르면
  /// 텍스트 편집할수있게하고, 데이터는 … 해당 콘티블록에 저장」).
  ///
  /// The words land on the exposure that opens the cell — the memo is
  /// block-owned, so it travels with every move and copy, and a linked or
  /// same-named block keeps its own (「같은 이름의 콘티블록이랑 링크된다고
  /// 해도 내용물은 독립」: a link shares the drawing, never the timeline's
  /// entries). A cell with no block has nowhere to keep them, and a tap on
  /// it says why (유저 2026-10-30: 「콘티레이어 없을때 콘티용지의
  /// 내용칸쪽 누르면 반응없는데 제대로 콘티레이어 있어야한다는 메시지? …
  /// 그거 뜨도록」).
  List<SheetTextTarget> _actionTargets() => [
    for (final cell in page.cells) _actionTarget(cell),
  ];

  /// The printed words: the notation language's, as the timesheet's are.
  ConteWords get _words =>
      conteWordsIn(session.languageSettings.value.notationLanguage);

  /// [cell]'s ACTION target: the cell's own rows of the column — its words
  /// flow past them on paper, but a tap below belongs to the cell there —
  /// from under its fixed lines, which no one types into (I-93): the field
  /// types where the page prints the words after them
  /// ([conteActionWordsDrop]).
  SheetTextTarget _actionTarget(ContePlacedCell cell) {
    final rect = cell.actionRect;
    final bottom = page.metrics.rowTop(cell.rowOnPage + cell.rowSpan);
    // ⚠️Mine: fixed lines that outrun the rows leave the field no height,
    // never one upside down.
    final top = math.min(
      rect.top + conteActionWordsDrop(cell, words: _words),
      bottom - 8,
    );
    return SheetTextTarget(
      keyValue: 'conte-action-edit-${cell.cutId}-${cell.cellIndex}',
      box: Rect.fromLTRB(rect.left, top, rect.right, bottom),
      textRect: Rect.fromLTRB(
        rect.left + 4,
        top + 4,
        rect.right - 4,
        bottom - 4,
      ),
      text: cell.source.action,
      style: conteTextStyle(
        source.wordsSize,
        color: const Color(conteInkArgb),
        family: source.fontFamily,
      ),
      onCommitted: (words) => onWords(cell, words),
      refusal: cell.source.frameId == null ? wordsRefusalOf(cell) : null,
    );
  }

  /// Each cell's picture and its parts of the CUT and TIME columns, which go
  /// to it, and over them what opens a window: the cut's name ([_name]) and
  /// the lengths ([_lengths]), buttons as large as their words, and the
  /// lines of the DIALOGUE column ([_dialogue]).
  ///
  /// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper):
  /// 「컷이름누르면 컷이름 변경가능하고」 · 「초던 컷이름이던 누르면 창뜸」.
  /// 🗣️F-756 (유저 2026-12-30): 「제대로 클릭한게아니라 아래쪽 멀리 클릭해도
  /// 컷번호변경뜨는데 버튼은 제대로 컷번호만 버튼으로. 초수변경도 똑같음 …
  /// 초수를 클릭해야 뜨게」. ↩️The name took the head of its box, three tenths
  /// of a row, and the lengths the whole TIME box between them.
  ///
  /// 🗣️F-753 (유저 2026-12-26): 「콘티용지패널, 컷 번호 써져있는 칸 눌러도
  /// 해당컷으로 이동하게. 그림칸 눌러서 이동하는거랑 법/규칙 통일」, and
  /// 「시간 칸도 간다」 (-Q1 = a: the words' column, blank or not, takes no
  /// press of this) — one press for all. ⚠️Mine: a column is the cell's
  /// beside its own rows, as the playhead washes it (F-711), so the number is
  /// the cut's first cell.
  ///
  /// ⚠️REVERSED, so where two pictures overlap (a cell that encroaches with a
  /// horizontal camera move) the EARLIER cell is on top and takes the press,
  /// as the page-wide layer's first-match loop gave it.
  List<SheetPress> _presses() {
    final style = conteTextStyleIn(source.fontFamily);
    return [
      for (final cell in page.cells.reversed) ...[
        for (final (part, at) in [
          ('cut', cell.rowEnds(page.metrics).cut),
          ('time', cell.rowEnds(page.metrics).time),
        ])
          _cell(cell, part, at),
        ?_name(cell, style),
        ..._lengths(cell, style),
        ..._dialogue(cell, style),
        _cell(cell, 'picture', cell.pictureRect),
      ],
    ];
  }

  /// [part] of [cell], [at] its place: a press there goes to the cell.
  SheetPress _cell(ContePlacedCell cell, String part, Rect at) => (
    name: 'conte-$part-of-${_named(cell)}',
    at: at,
    look: null,
    onPressed: () => onSelectCell(cell),
  );

  static String _named(ContePlacedCell cell) =>
      '${cell.cutId}-${cell.cellIndex}';

  /// The name of the cut [cell] opens, where it prints.
  SheetPress? _name(ContePlacedCell cell, SheetTextStyle style) {
    final band = page.cutBands
        .where((band) => band.cutId == cell.cutId && band.showsNumber)
        .firstOrNull;
    if (cell.cellIndex > 0 || band == null) {
      return null;
    }
    return sheetButton(
      'conte-name-of-${_named(cell)}',
      sheetWordsBox(conteNameWords(band), style),
      within: band.cutRect,
      onPressed: () => onNameCut(cell),
    );
  }

  /// The lengths [cell]'s TIME box prints: its panel's, and its cut's under
  /// the last — two buttons that part midway between the two numbers (F-756,
  /// 유저 2026-12-30: 「제대로 둘이 버튼 나누게」). A cut of one panel prints one
  /// length, the cut's.
  Iterable<SheetPress> _lengths(ContePlacedCell cell, SheetTextStyle style) {
    final (:panel, :cut) = conteLengthWords(page, source, cell);
    final own = panel == null ? null : sheetWordsBox(panel, style);
    final whole = cut == null ? null : sheetWordsBox(cut, style);
    final box = cell.rowEnds(page.metrics).time;
    final part = own == null || whole == null
        ? null
        : (own.bottom + whole.top) / 2;
    return [
      if (own != null)
        sheetButton(
          'conte-panel-length-of-${_named(cell)}',
          own,
          within: Rect.fromLTRB(
            box.left,
            box.top,
            box.right,
            part ?? box.bottom,
          ),
          onPressed: () => onLengthOf(cell, whole: false),
        ),
      if (whole != null)
        sheetButton(
          'conte-cut-length-of-${_named(cell)}',
          whole,
          within: Rect.fromLTRB(
            box.left,
            part ?? box.top,
            box.right,
            box.bottom,
          ),
          onPressed: () => onLengthOf(cell, whole: true),
        ),
    ];
  }

  /// The cell's rows of the DIALOGUE column: each line it writes, from its
  /// own head to the next's, or the one it would write — and its words where
  /// they run on under its rows, over the cells below.
  ///
  /// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper): 「대사도
  /// 누르면 대사창열리는데」. 🗣️유저 2027-01-02
  /// (what-changed-since-1-0-1-without-being-asked-Q1): words that ran over
  /// open their own line, and where a cell below writes its own over them,
  /// that one's. ↩️They opened the line of the cell they ran over, or a new
  /// one there.
  Iterable<SheetPress> _dialogue(
    ContePlacedCell cell,
    SheetTextStyle style,
  ) sync* {
    final m = page.metrics;
    final box = Rect.fromLTRB(
      cell.dialogueRect.left,
      m.rowTop(cell.rowOnPage),
      cell.dialogueRect.right,
      m.rowTop(cell.rowOnPage + cell.rowSpan),
    );
    final lines = conteLinesIn(source, cell);
    final heads = [
      box.top,
      if (lines.length > 1) ..._headsAfterTheFirst(cell, lines, style),
    ];
    for (final (index, top) in heads.indexed) {
      final line = lines.elementAtOrNull(index);
      final foot = heads.elementAtOrNull(index + 1) ?? box.bottom;
      SheetPress pressed(String where, double from, double to) => (
        name: 'conte-dialogue-$index-$where-${_named(cell)}',
        at: Rect.fromLTRB(box.left, from, box.right, to),
        look: SheetHoverLook.cell,
        onPressed: () => onDialogue(cell, line),
      );
      if (top < box.bottom) {
        yield pressed('of', top, math.min(foot, box.bottom));
      }
      for (final (part, (from, to)) in _overTheCellsBelow(
        cell,
        math.max(top, box.bottom),
        heads.elementAtOrNull(index + 1) ?? _wordsDown(cell, style)?.$2,
        style,
      ).indexed) {
        yield pressed('over$part-of', from, to);
      }
    }
  }

  /// Where each of [lines] after the first begins down the paper: as many
  /// rows on as the ones before it were typed in. ↩️A row each, so the second
  /// row of a line opened the line after it.
  Iterable<double> _headsAfterTheFirst(
    ContePlacedCell cell,
    List<ConteDialogueLine> lines,
    SheetTextStyle style,
  ) sync* {
    final tops = sheetLineTops(conteDialogueWords(source, cell), style);
    var row = 0;
    for (final line in lines.take(lines.length - 1)) {
      row += '\n'.allMatches(line.printed).length + 1;
      yield tops[row];
    }
  }

  /// How far down the DIALOGUE column [cell]'s words stand; null where it
  /// writes none.
  (double, double)? _wordsDown(ContePlacedCell cell, SheetTextStyle style) {
    final words = conteDialogueWords(source, cell);
    if (words.text.isEmpty) {
      return null;
    }
    final box = sheetWordsBox(words, style);
    return (box.top, box.bottom);
  }

  /// The stretches of [from] to [to] of the DIALOGUE column no cell after
  /// [cell] on the page writes its own words over.
  List<(double, double)> _overTheCellsBelow(
    ContePlacedCell cell,
    double from,
    double? to,
    SheetTextStyle style,
  ) {
    var left = [if (to != null && from < to) (from, to)];
    for (final below in page.cells.skip(page.cells.indexOf(cell) + 1)) {
      if (left.isEmpty) {
        break;
      }
      if (_wordsDown(below, style) case (final top, final foot)) {
        left = [
          for (final (from, to) in left) ...[
            if (from < top) (from, math.min(to, top)),
            if (foot < to) (math.max(from, foot), to),
          ],
        ];
      }
    }
    return left;
  }

  Widget _strata(BuildContext context) {
    ContePagePainter painterOf(
      SheetStratum stratum, {
      ValueListenable<TimelineDragPreview?>? dragPreview,
      List<SheetPictureOverInk> picturesOverInk = const [],
      List<Listenable?> repaint = const [],
    }) => ContePagePainter(
      page: page,
      source: source,
      words: _words,
      // No outline marks the cell being worked on (유저 2026-09-25:
      // 「포커스기능 없애자 … 해당 칸 강조색 실루엣한다던가」) — the sheet
      // is paper, and paper shows no focus.
      pictureFor: pictureFor,
      picturesMadeOf: picturesMadeOf,
      imageFor: imageFor,
      viewport: views.shown,
      effectiveRatio: EffectiveDevicePixelRatio.of(context),
      layers: stratum.layers,
      picturesOverInk: picturesOverInk,
      dragPreview: dragPreview,
      // Every stratum prints words, and the sheet's face arriving in the
      // engine sets them anew (I-215).
      repaint: Listenable.merge([...repaint, CanvasLetterFaces.changes]),
    );
    // The sheet page is the timesheet's answer applied to its sibling. A
    // `RepaintBoundary` here stopped the page being re-RECORDED, which was
    // never the cost — the raster thread still replayed the whole display
    // list every frame the app produced, for any reason, including the pen
    // moving over the canvas in another panel.
    //
    // The surrounding `Stack` already clips `Clip.hardEdge`, so each bake's
    // own clip is a no-op and the pixels do not move.
    //
    // 🚨sheet-prints-only-its-drags: the channel is handed on SLICED to
    // what the page prints of it ([conteDragPrint]). Heard whole, a lane
    // value scrubbed on the timeline repainted the numbers every step —
    // with the bake standing, a capture a step.
    return SlicedValueListenableScope<TimelineDragPreview?, Object>(
      valueListenable: session.dragPreview,
      slice: (preview) => conteDragPrint(source, preview),
      builder: (context, printed) {
        final committed = conteDragPrint(source, null);
        return SheetStrata(
          sheet: 'conte',
          painters: {
            SheetStratum.form: painterOf(SheetStratum.form),
            // F-88: the numbers this page prints follow a cut-length
            // drag, so the channel is both a VALUE the paint reads and a
            // reason to repaint. A landed logo — nothing the painter
            // compares changes for it.
            SheetStratum.content: painterOf(
              SheetStratum.content,
              dragPreview: printed,
              repaint: [printed, imageRepaint],
            ),
            // A landed thumbnail or cover picture, likewise. Each picture is
            // laid where its live composite shows it, by the map of its
            // cut's canvas (F-215).
            SheetStratum.picture: painterOf(
              SheetStratum.picture,
              picturesOverInk: picturesOverInk,
              repaint: [picturesLanded, imageRepaint],
            ),
          },
          // ⚠️A stratum stands down while it changes on every step — the
          // numbers while a drag re-prints them (F-88): capturing costs a
          // full paint PLUS a full copy a step.
          liveNow: (stratum) =>
              stratum == SheetStratum.content &&
              printed.slice != committed,
          liveChanges: printed,
        );
      },
    );
  }
}
