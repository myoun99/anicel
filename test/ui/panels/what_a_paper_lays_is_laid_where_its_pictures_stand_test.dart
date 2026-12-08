import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/ui/canvas/picture_up_view.dart';
import 'package:anicel/src/ui/conte/conte_book_page.dart';
import 'package:anicel/src/ui/conte/conte_ink.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/conte/conte_page_painter.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_edit_layer.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_overlay.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_painter.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_paper.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/sheet/sheet_text_edit_layer.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';
import 'package:anicel/src/ui/timesheet/timesheet_header_edit_layer.dart';
import 'package:anicel/src/ui/timesheet/timesheet_ink_layer.dart';
import 'package:anicel/src/ui/timesheet/timesheet_paper.dart';
import 'package:anicel/src/ui/timesheet/timesheet_strata.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/until_the_panel_pictures_land.dart';

/// A picture up on the paper that stands 30 px right and 20 px down of
/// the view as it is — a frame drawn for a view the paper has left.
final class _APictureLeftBehind implements StandingPicture {
  @override
  CanvasViewport standingFor(CanvasViewport now) =>
      now.translated(dx: 30, dy: 20);
}

/// 🚨★★★WHAT A PANEL'S PAPER LAYS IS LAID WHERE ITS PICTURES STAND
/// ([PaperWithItsPictures]); the pen and what is dropped on it, at the view
/// as it is — the main canvas's family, on paper.
///
/// 🗣️F-673 (유저 2026-12-09): 「타임시트용지패널이나 콘티용지패널이나
/// 컷봉투패널등 캔버스 베이스패널에 그린 잉크가 패널 줌 조작할때마다 위치가
/// 크게 흔들림.」 — the paper and its words were laid at the view as it was,
/// the ink's picture where it was drawn, a frame or more behind.
void main() {
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(theme: buildAppTheme(), home: const HomePage()),
    );
    await tester.pumpAndSettle();
  }

  /// Opens the sheets' [tab], its brush on — or [off] — and leaves a
  /// picture behind on its paper, found through [paper]: the paper's view
  /// as it is.
  Future<CanvasViewport> leaveAPictureOn(
    WidgetTester tester,
    String tab,
    Finder paper, {
    bool off = false,
  }) async {
    await tester.tap(find.byKey(ValueKey<String>(switch (tab) {
      'timesheet' => 'panel-tab-timesheet',
      _ => 'timeline-mode-$tab-button',
    })));
    await tester.pumpAndSettle();
    if (!off) {
      await tester.tap(
        find.byKey(ValueKey<String>('$tab-brush-toggle-button')),
      );
      await tester.pumpAndSettle();
    }
    final clock = PictureUpViewScope.paperOf(tester.element(paper.first));
    expect(clock, isNotNull, reason: '⛔premise: $tab finds its clock');
    clock!.clock
      ..carriedBy(_APictureLeftBehind())
      ..moved();
    await tester.pump();
    return clock.view;
  }

  Iterable<T> paintedBy<T extends CustomPainter>(WidgetTester tester) => [
    for (final paint in tester.widgetList<CustomPaint>(
      find.byType(CustomPaint),
    )) ...[paint.painter, paint.foregroundPainter],
  ].whereType<T>();

  /// The conte's prints land before its test ends: one still laid then is
  /// never freed (until_the_panel_pictures_land.dart says why).
  Future<void> untilTheContesPrintsLand(WidgetTester tester) =>
      untilThePanelPicturesLand(
        tester,
        tester.widget<ConteTabHost>(find.byType(ConteTabHost)).thumbnails!,
      );

  testWidgets("the timesheet's paper, its words and its playhead stand with "
      'its pictures; its pen at the view as it is', (tester) async {
    await pumpApp(tester);
    final papers = find.byType(TimesheetPaper);
    await leaveAPictureOn(tester, 'timesheet', papers);

    final views = tester.widget<TimesheetPaper>(papers).views;
    expect(views.shown, views.live.translated(dx: 30, dy: 20));
    expect(tester.widget<TimesheetStrata>(find.byType(TimesheetStrata))
        .viewport, views.shown);
    expect(tester.widget<TimesheetHeaderEditLayer>(
      find.byType(TimesheetHeaderEditLayer),
    ).viewport, views.shown);
    expect(paintedBy<TimesheetPlayheadPainter>(tester).single.viewport,
        views.shown);
    expect(tester.widget<TimesheetInkLayer>(find.byType(TimesheetInkLayer))
        .viewport, views.live);
  });

  testWidgets("the conte's pages and their words stand with its pictures; "
      'its pen at the view as it is', (tester) async {
    await pumpApp(tester);
    final pages = find.byType(ConteBookPage);
    final live = await leaveAPictureOn(tester, 'conte', pages);

    final views = [
      for (final page in tester.widgetList<ConteBookPage>(pages)) page.views,
    ];
    expect(views, isNotEmpty, reason: '⛔premise: a page is on screen');
    for (final page in views) {
      expect(page.shown, page.live.translated(dx: 30, dy: 20));
    }
    final painted = paintedBy<ContePagePainter>(tester);
    expect(painted, isNotEmpty);
    for (final painter in painted) {
      expect([for (final page in views) page.shown],
          contains(painter.viewport));
    }
    expect(tester.widget<SheetTextEditLayer>(
      find.descendant(
        of: pages.first,
        matching: find.byType(SheetTextEditLayer),
      ),
    ).viewport, tester.widget<ConteBookPage>(pages.first).views.shown);
    expect(tester.widget<ConteInkLayer>(find.byType(ConteInkLayer)).viewport,
        live);
    await untilTheContesPrintsLand(tester);
  });

  testWidgets("the conte's cells take their taps where its pictures stand", (
    tester,
  ) async {
    await pumpApp(tester);
    final pages = find.byType(ConteBookPage);
    await leaveAPictureOn(tester, 'conte', pages, off: true);

    Rect through(CanvasViewport view, Rect paper) {
      final from = view.canvasToViewport(
        CanvasPoint(x: paper.left, y: paper.top),
      );
      final to = view.canvasToViewport(
        CanvasPoint(x: paper.right, y: paper.bottom),
      );
      return Rect.fromPoints(Offset(from.x, from.y), Offset(to.x, to.y));
    }
    var tapped = 0;
    for (var index = 0; index < pages.evaluate().length; index += 1) {
      final page = tester.widget<ConteBookPage>(pages.at(index));
      final standing = [
        for (final cell in page.page.cells)
          through(page.views.shown, cell.pictureRect),
      ];
      for (final tap in tester.widgetList<Positioned>(
        find.descendant(
          of: find.descendant(
            of: pages.at(index),
            matching: find.byKey(
              const ValueKey<String>('conte-cell-tap-layer'),
            ),
          ),
          matching: find.byType(Positioned),
        ),
      )) {
        tapped += 1;
        expect(standing, contains(
          Rect.fromLTWH(tap.left!, tap.top!, tap.width!, tap.height!),
        ));
      }
    }
    expect(tapped, isPositive, reason: '⛔premise: a cell takes taps');
    await untilTheContesPrintsLand(tester);
  });

  testWidgets("the envelope's paper and its words stand with its pictures; "
      'its pen at the view as it is', (tester) async {
    await pumpApp(tester);
    final papers = find.byType(CutEnvelopePaper);
    await leaveAPictureOn(tester, 'envelope', papers);

    final views = tester.widget<CutEnvelopePaper>(papers).views;
    expect(views.shown, views.live.translated(dx: 30, dy: 20));
    final painted = paintedBy<CutEnvelopePainter>(tester);
    expect(painted, isNotEmpty);
    for (final painter in painted) {
      expect(painter.viewport, views.shown);
    }
    expect(tester.widget<CutEnvelopeEditLayer>(
      find.byType(CutEnvelopeEditLayer),
    ).viewport, views.shown);
    expect(tester.widget<CutEnvelopeInkOverlay>(
      find.byType(CutEnvelopeInkOverlay),
    ).viewport, views.live);
  });
}
