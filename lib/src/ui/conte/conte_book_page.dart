import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../models/canvas_size.dart';
import '../../models/conte/conte_page_adds.dart' show conteEndShare;
import '../../models/conte/conte_page_marks.dart'
    show conteActionWordsDrop, conteDialogueWords, conteInkArgb;
import '../../models/conte/conte_sheet_layout.dart';
import '../../models/conte/conte_sheet_source.dart';
import '../../models/conte/conte_words.dart';
import '../../models/cut_id.dart';
import '../canvas/picture_up_view.dart' show PaperViews;
import '../canvas/viewport_canvas_transform.dart' show rectOnScreen;
import '../editor_session_manager.dart';
import '../effective_device_pixel_ratio.dart';
import '../input/control_press_claim.dart';
import '../sheet/sheet_image_cache.dart' show SheetImageLookup;
import '../sheet/sheet_ink_layer.dart'
    show
        SheetInkScreens,
        SheetInkStrokes,
        SheetInkWindow,
        sheetInkAbovePicture;
import '../sheet/sheet_playhead.dart'
    show SheetPlayheadPainter, sheetPlayheadMoves;
import '../sheet/sheet_strata.dart';
import '../sheet/sheet_text_edit_layer.dart';
import '../sheet_painting.dart'
    show SheetPictureLookup, SheetPictureOverInk, sheetLineTops;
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

  /// A press on a cut's name, at the head of its first cell's CUT box.
  final ValueChanged<ContePlacedCell> onNameCut;

  /// A press on a length of the TIME column: the cell's own panel's, or its
  /// whole cut's, where the cut's total prints.
  final void Function(ContePlacedCell cell, {required bool whole}) onLengthOf;

  /// A press on the DIALOGUE column by a cell's rows: on one of the lines it
  /// writes, or on a cell that writes none.
  final void Function(ContePlacedCell cell, ConteDialogueLine? line) onDialogue;

  /// Why a cell with no block takes no words.
  final String Function(ContePlacedCell cell) wordsRefusalOf;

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
    return Stack(
      children: [
        _strata(context),
        // Over the page and under its ink: the pictures the brush draws
        // into, composited live while it is on — where the brush off prints
        // them, the picture stratum, so the switch moves no pixel (F-215).
        if (pictures.isNotEmpty)
          Positioned.fill(
            key: const ValueKey<String>('conte-live-pictures'),
            child: _livePictures(context),
          ),
        // Its ink over them, the brush on or off (F-215): the pen's views
        // lie over every page (`ConteInkLayer`). Keyed: the pictures come
        // and go before it with the switch, and it stays.
        if (_inkScreens() case final screens?)
          Positioned.fill(
            key: const ValueKey<String>('conte-ink-screens'),
            child: screens,
          ),
        if (playheadPlace case final place?) _playhead(context, place),
        // Under the ink window: reachable exactly when the brush is off
        // (the switch doubles as the edit-mode switch, the timesheet's
        // header-edit rule).
        _cellTaps(),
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

  /// This page's ink as it shows ([SheetInkScreens]) — yielding to its
  /// pictures where they show their cuts' canvases (F-216) — or null with
  /// no ink to show.
  Widget? _inkScreens() {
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
      onCommitted: (text) => session.conteWords.write(
        cutId: CutId(cell.cutId),
        cellIndex: cell.cellIndex,
        words: text,
      ),
      refusal: cell.source.frameId == null ? wordsRefusalOf(cell) : null,
    );
  }

  /// Each cell's picture and its part of the CUT column, which go to it, and
  /// over them what opens a window: the cut's name ([_nameTap]) and its
  /// lengths ([_lengthTaps]) — claimed presses of their own.
  ///
  /// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper):
  /// 「컷이름누르면 컷이름 변경가능하고」 · 「초던 컷이름이던 누르면 창뜸」.
  /// ↩️Both went to the cell and no more (F-753, -Q1 = a of the TIME
  /// column); the windows' presses go there as well.
  ///
  /// 🗣️F-753 (유저 2026-12-26): 「콘티용지패널, 컷 번호 써져있는 칸 눌러도
  /// 해당컷으로 이동하게. 그림칸 눌러서 이동하는거랑 법/규칙 통일」, and
  /// 「시간 칸도 간다」 (-Q1 = a: the words' column, blank or not, takes no
  /// press of this) — one press for all. ⚠️Mine: a column is the cell's
  /// beside its own rows, as the playhead washes it (F-711), so the number is
  /// the cut's first cell.
  ///
  /// 🚨H24 (2026-09-15): the canvas surface under the sheet takes the arena
  /// on the first movement, and one tap recogniser over the whole page lost
  /// its tap to it the moment a finger wobbled. A cell fires from its claim
  /// instead — the timesheet's header boxes' law — and not for a press the
  /// canvas turned into a pan or a pinch.
  ///
  /// ⚠️REVERSED, so where two pictures overlap (a cell that encroaches with a
  /// horizontal camera move) the EARLIER cell is on top and takes the press,
  /// as the page-wide layer's first-match loop gave it.
  ///
  /// A cell of the paper, not a button: a press that drags pans at once,
  /// on the picture as on the cell's words ([PressFire.upInsideOrPan], H53 ·
  /// F-214 「픽쳐칸도 똑같음」).
  Positioned _cellTaps() {
    return Positioned.fill(
      child: PressFireScope(
        fireOn: PressFire.upInsideOrPan,
        child: Stack(
          key: const ValueKey<String>('conte-cell-tap-layer'),
          children: [
            for (final cell in page.cells.reversed) ...[
              _cellTap(cell, cell.rowEnds(page.metrics).cut),
              if (_showsName(cell)) _nameTap(cell),
              ..._lengthTaps(cell),
              ..._dialogueTaps(cell),
              _cellTap(cell, cell.pictureRect),
            ],
          ],
        ),
      ),
    );
  }

  bool _showsName(ContePlacedCell cell) => cell.cellIndex == 0;

  double get _endHeight => page.metrics.rowHeight * conteEndShare;

  /// The head of the CUT box, where the name prints ([conteEndShare]).
  Positioned _nameTap(ContePlacedCell cell) {
    final box = cell.rowEnds(page.metrics).cut;
    return _tap(
      Rect.fromLTWH(box.left, box.top, box.width, _endHeight),
      () => onNameCut(cell),
    );
  }

  /// The cell's TIME box: its panel's length, and where its cut's total
  /// prints under it the cut's, at the box's foot ([conteEndShare]). A cut of
  /// one panel prints one length, the cut's.
  Iterable<Positioned> _lengthTaps(ContePlacedCell cell) sync* {
    final box = cell.rowEnds(page.metrics).time;
    final cut = source.cutById(cell.cutId);
    if (!cut.tellsItsPanels) {
      yield _tap(box, () => onLengthOf(cell, whole: true));
      return;
    }
    final foot = cell.cellIndex == cut.cells.length - 1
        ? box.bottom - _endHeight
        : box.bottom;
    yield _tap(
      Rect.fromLTRB(box.left, box.top, box.right, foot),
      () => onLengthOf(cell, whole: false),
    );
    if (foot < box.bottom) {
      yield _tap(
        Rect.fromLTRB(box.left, foot, box.right, box.bottom),
        () => onLengthOf(cell, whole: true),
      );
    }
  }

  /// The cell's rows of the DIALOGUE column: each line it writes, from its
  /// own head to the next's, or the one it would write.
  ///
  /// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper): 「대사도
  /// 누르면 대사창열리는데」. ⚖️Mine: in the cell's own rows alone, though its
  /// words run on under them — there they are over the next cell's.
  Iterable<Positioned> _dialogueTaps(ContePlacedCell cell) sync* {
    final m = page.metrics;
    final box = Rect.fromLTRB(
      cell.dialogueRect.left,
      m.rowTop(cell.rowOnPage),
      cell.dialogueRect.right,
      m.rowTop(cell.rowOnPage + cell.rowSpan),
    );
    final lines = conteLinesIn(source, cell);
    if (lines.length < 2) {
      yield _tap(box, () => onDialogue(cell, lines.firstOrNull));
      return;
    }
    final tops = sheetLineTops(
      conteDialogueWords(source, cell),
      conteTextStyleIn(source.fontFamily),
    );
    for (final (index, line) in lines.indexed) {
      final top = index == 0 ? box.top : tops[index];
      final foot = index + 1 < lines.length ? tops[index + 1] : box.bottom;
      if (top < box.bottom) {
        yield _tap(
          Rect.fromLTRB(box.left, top, box.right, math.min(foot, box.bottom)),
          () => onDialogue(cell, line),
        );
      }
    }
  }

  Positioned _cellTap(ContePlacedCell cell, Rect place) =>
      _tap(place, () => onSelectCell(cell));

  Positioned _tap(Rect place, VoidCallback onPressed) => Positioned.fromRect(
    rect: _onScreen(place),
    child: ControlPressClaim(
      onPressed: onPressed,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: silentPress(onPressed),
      ),
    ),
  );

  /// [documentRect] where the page stands on screen ([views]).
  Rect _onScreen(Rect documentRect) =>
      rectOnScreen(views.shown, documentRect);

  Positioned _strata(BuildContext context) {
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
    return Positioned.fill(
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
      child: SlicedValueListenableScope<TimelineDragPreview?, Object>(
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
      ),
    );
  }
}
