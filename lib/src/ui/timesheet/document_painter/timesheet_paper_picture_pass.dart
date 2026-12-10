part of '../timesheet_document_painter.dart';

/// What lays a page's form under its values: the viewer's lines
/// ([_XdtsFormPass]) or a company's picture ([_PaperPicturePass]).
abstract interface class _PageForm {
  void paintPage(Canvas canvas, int pageIndex);
}

/// A COMPANY'S PAPER UNDER THE SHEET (🗣️I-197, 유저 2026-12-07: 「불러온
/// 서식은 우리 레이어 층에 맞게 용지 서식쪽 층 바꿔치기하는느낌해서 바닥에
/// 깔수있도록」): its picture over the whole page, in the form's stratum
/// where the viewer's lines are drawn on its sheets — the values land on
/// its cells by the numbers fitted on it ([UserSheetForm]).
class _PaperPicturePass implements _PageForm {
  _PaperPicturePass(this._page, this._paper);

  final _XdtsPage _page;
  final UserSheetForm _paper;

  /// Page [pageIndex]'s paper, once its picture is read.
  @override
  void paintPage(Canvas canvas, int pageIndex) {
    final image = _page._painter.imageFor?.call(_paper.picture);
    if (image == null) {
      return;
    }
    final form = _page.form;
    final page = Rect.fromLTWH(
      0,
      0,
      form.pageWidth.toDouble(),
      form.pageHeight.toDouble(),
    );
    _page.on(
      canvas,
      pageIndex,
      () => paintSheetImageIn(canvas, image, page, FilterQuality.high),
    );
  }
}
