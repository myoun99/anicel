import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderStack;

import '../../models/canvas_point.dart';
import '../../models/canvas_viewport.dart';
import '../../models/sheet_form_fitting.dart';
import '../../models/user_sheet_form.dart';
import '../../models/viewport_point.dart';
import '../../models/xdts_sheet_form.dart';
import '../input/control_press_claim.dart';
import '../theme/app_theme.dart';

/// The paper's pixels a millimetre of it takes at [dpi].
double _pixelsPerMm(int dpi) => dpi / 25.4;

/// Where the paper's point ([x], [y]) — in the pixels it is laid in —
/// stands on the screen [viewport] shows.
Offset _shownAt(CanvasViewport viewport, double x, double y) {
  final point = viewport.canvasToViewport(CanvasPoint(x: x, y: y));
  return Offset(point.x, point.y);
}

/// OUR CELLS OVER A COMPANY'S PICTURE (I-197-Q4 「그림대로」), as the sheet
/// will lay them: every body's frame, its head, its columns and its rows,
/// in the accent — the bodies' frames, the head and the seconds strong,
/// the rest faint — read off the very numbers that print
/// ([XdtsSheetForm]), so a line here is where a value will land.
///
/// Drawn on the screen through [viewport], at a screen pixel whatever the
/// zoom, over a paper laid in its pixels at [dpi].
class SheetFormFitLines extends CustomPainter {
  SheetFormFitLines({
    required this.form,
    required this.viewport,
    required this.dpi,
  });

  final UserSheetForm form;
  final CanvasViewport viewport;
  final int dpi;

  @override
  void paint(Canvas canvas, Size size) {
    final sheet = XdtsSheetForm(form, columns: 0);
    for (var body = 0; body < form.bodyAmount; body += 1) {
      _paintBody(canvas, sheet, body);
    }
    _paintPlaces(canvas, sheet);
    _paintHeader(canvas, sheet);
  }

  /// Where the sheet's pixel ([x], [y]) stands on the screen.
  Offset _at(int x, int y) {
    final toPaper = dpi / XdtsSheetForm.dpi;
    return _shownAt(viewport, x * toPaper, y * toPaper);
  }

  /// A body's edges, a second's line and a block's start.
  static Paint get _strong => Paint()
    ..color = AppColors.accent
    ..strokeWidth = 2;

  /// A row's line, a column's, and the places' outlines.
  static Paint get _faint => Paint()
    ..color = AppColors.accent.withValues(alpha: 0.55)
    ..strokeWidth = 1;

  /// Body [body]'s rows, columns and edges.
  void _paintBody(Canvas canvas, XdtsSheetForm sheet, int body) {
    final strong = _strong;
    final faint = _faint;
    final top = sheet.bodyTop;
    final bottom = sheet.bodyTop + sheet.bodyHeight;
    final rowsTop = sheet.rowsTop;
    final left = sheet.bodyLeft(body);
    final right = left + sheet.bodyWidth;
    void across(int y, Paint paint) =>
        canvas.drawLine(_at(left, y), _at(right, y), paint);
    void down(int x, Paint paint) =>
        canvas.drawLine(_at(left + x, top), _at(left + x, bottom), paint);
    for (var row = 0; row < XdtsSheetForm.bodyRows; row += 1) {
      final second = (row + 1) % XdtsSheetForm.rowsPerSecond == 0;
      across(rowsTop + sheet.rowBottom(row), second ? strong : faint);
    }
    for (var column = 1; column <= sheet.keyColumns; column += 1) {
      down(column * sheet.keyColWidth, faint);
    }
    for (var column = 1; column <= sheet.cellsColumns; column += 1) {
      down(sheet.cellsLeft + column * sheet.cellsColWidth, faint);
    }
    for (var column = 1; column < form.cameraColAmount; column += 1) {
      down(sheet.cameraLeft + column * sheet.cameraColWidth, faint);
    }
    down(sheet.dialogLeft, strong);
    down(sheet.cellsLeft, strong);
    down(sheet.cameraLeft, strong);
    across(rowsTop, strong);
    canvas.drawRect(
      Rect.fromPoints(_at(left, top), _at(right, bottom)),
      strong..style = PaintingStyle.stroke,
    );
  }

  /// The memo's place and the logo's, where their handles stand.
  void _paintPlaces(Canvas canvas, XdtsSheetForm sheet) {
    final faint = _faint..style = PaintingStyle.stroke;
    for (final place in [sheet.memo, sheet.logo]) {
      canvas.drawRect(
        Rect.fromPoints(
          _at(place.left, place.top),
          _at(place.left + place.width, place.top + place.height),
        ),
        faint,
      );
    }
  }

  /// The header: its boxes side by side, each with its title row.
  void _paintHeader(Canvas canvas, XdtsSheetForm sheet) {
    final faint = _faint..style = PaintingStyle.stroke;
    for (final place in sheet.info) {
      final right = place.left + place.width;
      canvas
        ..drawRect(
          Rect.fromPoints(
            _at(place.left, sheet.infoTop),
            _at(right, sheet.infoBottom),
          ),
          faint,
        )
        ..drawLine(
          _at(place.left, sheet.infoTitleBottom),
          _at(right, sheet.infoTitleBottom),
          faint,
        );
    }
  }

  @override
  bool shouldRepaint(SheetFormFitLines old) =>
      old.form != form || old.viewport != viewport || old.dpi != dpi;
}

/// A GRIP ON THE PICTURE ([SheetFormGrip]) where [viewport] shows it:
/// a square at a corner, a shield over a column's edge, an arrow beside a
/// row's — held, ringed. A press on it is its own and the paper under it
/// does not move (「컨트롤 위에서 시작한 제스처는 그 컨트롤의 것」,
/// [DragVerbClaim]). [onHeld] is told where on the paper — in millimetres
/// — the press is, and [onDragged] where the pointer is as it goes.
class SheetFormFitHandle extends StatelessWidget {
  const SheetFormFitHandle({
    super.key,
    required this.handle,
    required this.form,
    required this.viewport,
    required this.dpi,
    required this.held,
    required this.onHeld,
    required this.onDragged,
    required this.onLetGo,
  });

  final SheetFormGrip handle;
  final UserSheetForm form;
  final CanvasViewport viewport;
  final int dpi;
  final bool held;
  final ValueChanged<Offset> onHeld;
  final ValueChanged<Offset> onDragged;
  final VoidCallback onLetGo;

  /// The box a handle answers presses in, round its point.
  static const double reach = 28;

  /// The handle's mark.
  static const double size = 12;

  /// Where [mm] on the paper stands on the screen.
  Offset _onScreen(Offset mm) {
    final perMm = _pixelsPerMm(dpi);
    return _shownAt(viewport, mm.dx * perMm, mm.dy * perMm);
  }

  /// Where on the paper, in millimetres, the screen point [local] — in the
  /// box the handles stand in — is.
  Offset _onPaper(Offset local) {
    final perMm = _pixelsPerMm(dpi);
    final point = viewport.viewportToCanvas(
      ViewportPoint(x: local.dx, y: local.dy),
    );
    return Offset(point.x / perMm, point.y / perMm);
  }

  /// Where [of]'s mark stands on the screen: off the edge it moves, its tip
  /// on it — over a column's, left of a row's.
  Offset _markOf(SheetFormGrip of) => _onScreen(of.at(form)).translate(
    of.onTheLeft ? -size / 2 : 0,
    of.onTheTop ? -size / 2 : 0,
  );

  /// Whether a press at [point] on the screen is this handle's: in [reach]
  /// of its mark — a round reach, so the nearest mark's box always holds
  /// the press — and nearer it than any other handle's, the earlier
  /// handle's where two are as near. At the fit the marks crowd — the last row's arrow and the body's
  /// corner nearly meet — and a press takes the mark it is nearest, never
  /// whichever was laid over the other.
  bool _takes(Offset point) {
    final grips = sheetFormGrips(form);
    final mine = (point - _markOf(handle)).distance;
    bool beats(SheetFormGrip other) {
      final theirs = (point - _markOf(other)).distance;
      return grips.indexOf(other) < grips.indexOf(handle)
          ? theirs > mine
          : theirs >= mine;
    }

    return mine <= reach / 2 &&
        grips.every((other) => other == handle || beats(other));
  }

  @override
  Widget build(BuildContext context) {
    final mark = _markOf(handle);
    final corner = mark - const Offset(reach / 2, reach / 2);
    // The stage the handles stand in, asked as the pointer moves: what the
    // view maps is that box's.
    Offset local(Offset global) =>
        context.findAncestorRenderObjectOfType<RenderStack>()?.globalToLocal(
          global,
        ) ??
        global;
    return Positioned(
      left: corner.dx,
      top: corner.dy,
      width: reach,
      height: reach,
      child: DragVerbClaim(
        child: Listener(
          key: ValueKey<String>('sheet-form-handle-${handle.id}'),
          onPointerDown: (event) => onHeld(_onPaper(local(event.position))),
          onPointerMove: (event) => onDragged(_onPaper(local(event.position))),
          onPointerUp: (_) => onLetGo(),
          onPointerCancel: (_) => onLetGo(),
          child: CustomPaint(
            painter: _HandleMark(
              handle: handle,
              held: held,
              takes: (at) => _takes(corner + at),
            ),
          ),
        ),
      ),
    );
  }
}

class _HandleMark extends CustomPainter {
  _HandleMark({required this.handle, required this.held, required this.takes});

  final SheetFormGrip handle;
  final bool held;

  /// Whether a press at a point of the box is this handle's.
  final bool Function(Offset at) takes;

  @override
  bool hitTest(Offset position) => takes(position);

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    if (held) {
      canvas.drawCircle(
        centre,
        size.shortestSide / 2,
        Paint()..color = AppColors.accent.withValues(alpha: 0.3),
      );
    }
    const half = SheetFormFitHandle.size / 2;
    final fill = Paint()..color = AppColors.accent;
    final Path path;
    if (handle.onTheTop) {
      // A shield, its tip down on the column's edge.
      path = Path()
        ..moveTo(centre.dx - half, centre.dy - half)
        ..lineTo(centre.dx + half, centre.dy - half)
        ..lineTo(centre.dx + half, centre.dy + half / 3)
        ..lineTo(centre.dx, centre.dy + half)
        ..lineTo(centre.dx - half, centre.dy + half / 3)
        ..close();
    } else if (handle.onTheLeft) {
      // An arrow, its tip right on the row's edge.
      path = Path()
        ..moveTo(centre.dx - half, centre.dy - half)
        ..lineTo(centre.dx + half / 3, centre.dy - half)
        ..lineTo(centre.dx + half, centre.dy)
        ..lineTo(centre.dx + half / 3, centre.dy + half)
        ..lineTo(centre.dx - half, centre.dy + half)
        ..close();
    } else {
      // A square, at a corner.
      path = Path()
        ..addRect(Rect.fromCenter(center: centre, width: 10, height: 10));
    }
    canvas.drawPath(path, fill);
  }

  @override
  bool shouldRepaint(_HandleMark old) =>
      old.handle != handle || old.held != held;
}
