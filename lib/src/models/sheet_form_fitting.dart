import 'dart:math' as math;
import 'dart:ui' show Offset, Rect;

import 'sheet_paper.dart' show SheetPaperFormat;
import 'sheet_template.dart';
import 'timesheet_info.dart' show TimesheetHeaderField;
import 'user_sheet_form.dart';
import 'xdts_sheet_form.dart';

/// A NUMBER OF A COMPANY'S PAPER that the 「서식 맞추기」 window sets: a bar
/// beside the picture, and what a handle on it changes (🗣️I-197-Q3, 유저
/// 2026-12-09: 「그림 위에서 끌어 맞추기(숫자는 옆에)」) — one of the
/// numbers every paper has ([SheetFormNumber]) or a header box's width
/// ([SheetFormBoxWidth]), as many as the paper has boxes.
///
/// ⚠️Each is read and written through the form's one spelling ([key], as
/// [UserSheetForm.toJson] writes it) rather than a second list of its
/// fields, which a number added later would have to remember to join.
sealed class SheetFormValue {
  /// Its name in the form's spelling, step by step: a place's own number
  /// after the place's, as `memo.left` is the memo's left, and a box's
  /// after its place in the list, as `info.2.width` is the third's width.
  String get key;

  /// Whether it counts columns rather than measuring millimetres.
  bool get counts;

  /// The least it may be.
  double get floor;

  /// The most its bar reaches on [paper] — what the drags may still pass,
  /// the bar stopping at its end.
  double ceilingOn(SheetPaperFormat paper);

  /// Its value on [form].
  double of(UserSheetForm form);

  /// [form] with this number at [value] — whole for a count, a hundredth of
  /// a millimetre for a length (finer than a pixel of the viewer's 250dpi:
  /// a sheet's 4.25 mm row stays one), and never below [floor].
  UserSheetForm on(UserSheetForm form, double value);
}

/// [value]'s number on [form], read along its [SheetFormValue.key].
double _valueOn(SheetFormValue value, UserSheetForm form) {
  Object? json = form.toJson();
  for (final step in value.key.split('.')) {
    json = switch (json) {
      final List<Object?> list => list[int.parse(step)],
      final Map<String, Object?> map => map[step],
      _ => null,
    };
  }
  return (json! as num).toDouble();
}

/// [form] with [value]'s number at [to] ([SheetFormValue.on]).
UserSheetForm _formWith(SheetFormValue value, UserSheetForm form, double to) {
  final kept = math.max(to, value.floor);
  final written = value.counts
      ? kept.round()
      : (kept * 100).round() / 100;
  Object? into(Object? json, List<String> path) => switch ((json, path)) {
    (_, []) => written,
    (final List<Object?> list, [final step, ...final rest]) => [
      ...list,
    ]..[int.parse(step)] = into(list[int.parse(step)], rest),
    (final Map<String, Object?> map, [final step, ...final rest]) => {
      ...map,
      step: into(map[step], rest),
    },
    _ => json,
  };
  return UserSheetForm.fromJson(
    into(form.toJson(), value.key.split('.'))! as Map<String, Object?>,
  )!;
}

/// A number every paper has ([SheetFormValue]).
enum SheetFormNumber implements SheetFormValue {
  left('left'),
  top('top'),
  height('height'),
  gap('gap'),
  actions('actions', counts: true),
  actionWidth('actionWidth'),
  frameNumberWidth('frameNumberWidth'),
  dialogueWidth('dialogueWidth'),
  cells('cells', counts: true),
  cellWidth('cellWidth'),
  cameras('cameras', counts: true),
  cameraWidth('cameraWidth'),
  head('head'),
  row('row'),
  second('second'),
  infoLeft('infoLeft'),
  infoTop('infoTop'),
  infoTitle('infoTitle'),
  infoBody('infoBody'),
  memoLeft('memo.left'),
  memoTop('memo.top'),
  memoWidth('memo.width'),
  memoHeight('memo.height'),
  logoLeft('logo.left'),
  logoTop('logo.top'),
  logoWidth('logo.width'),
  logoHeight('logo.height');

  const SheetFormNumber(this.key, {this.counts = false});

  @override
  final String key;

  @override
  final bool counts;

  @override
  double of(UserSheetForm form) => _valueOn(this, form);

  @override
  UserSheetForm on(UserSheetForm form, double value) =>
      _formWith(this, form, value);

  /// A column of each kind but the cameras, which a paper may lack; half a
  /// millimetre for a width or a row; nothing for a place or a gap.
  @override
  double get floor => switch (this) {
    actions || cells => 1,
    cameras || left || top || gap || head => 0,
    infoLeft || infoTop || memoLeft || memoTop || logoLeft || logoTop => 0,
    _ => 0.5,
  };

  /// Twelve columns of a kind, a paper's width or height for a place, a
  /// tenth of its width for a column and of its height for a header row.
  @override
  double ceilingOn(SheetPaperFormat paper) => switch (this) {
    actions || cells => 12,
    cameras => 6,
    left ||
    gap ||
    infoLeft ||
    memoLeft ||
    memoWidth ||
    logoLeft ||
    logoWidth => paper.widthMm,
    top ||
    height ||
    infoTop ||
    memoTop ||
    memoHeight ||
    logoTop ||
    logoHeight => paper.heightMm,
    second => paper.heightMm / 3,
    infoTitle || infoBody => paper.heightMm / 10,
    head || row => 20,
    actionWidth ||
    frameNumberWidth ||
    dialogueWidth ||
    cellWidth ||
    cameraWidth => paper.widthMm / 10,
  };
}

/// The width of the header's box [box] — the paper's [box]th, from the
/// left ([SheetFormValue]).
final class SheetFormBoxWidth implements SheetFormValue {
  const SheetFormBoxWidth(this.box);

  final int box;

  @override
  String get key => 'info.$box.width';

  @override
  bool get counts => false;

  @override
  double get floor => 0.5;

  /// Half the paper's width.
  @override
  double ceilingOn(SheetPaperFormat paper) => paper.widthMm / 2;

  @override
  double of(UserSheetForm form) => _valueOn(this, form);

  @override
  UserSheetForm on(UserSheetForm form, double value) =>
      _formWith(this, form, value);

  @override
  bool operator ==(Object other) =>
      other is SheetFormBoxWidth && other.box == box;

  @override
  int get hashCode => Object.hash(SheetFormBoxWidth, box);
}

/// A GRIP ON THE PICTURE: one of the handles every paper has
/// ([SheetFormHandle]) or a header box's right edge ([SheetFormBoxEdge]), as
/// many as the paper has boxes — each where the numbers put it, moving the
/// [changes] it stands for.
sealed class SheetFormGrip {
  /// Its name among the grips, the same while the form changes.
  String get id;

  /// The numbers it moves — the bars lit while it is held.
  Set<SheetFormValue> get changes;

  /// Whether it stands on an edge's top, a column's grip — or on its left,
  /// a row's — rather than at a corner.
  bool get onTheTop;
  bool get onTheLeft;

  /// Where it stands on [form]'s paper, in millimetres from its corner.
  Offset at(UserSheetForm form);

  /// [form] with this grip dragged by [by] — millimetres on its paper, from
  /// the form the press found: each number it moves goes by as much as the
  /// pointer went along it — never to where a line's printed pixel stands
  /// ([at]), whose rounding would ride into the number.
  UserSheetForm draggedBy(UserSheetForm form, Offset by);
}

/// The grips [form] has, in the order a press ties between them: the
/// handles ([SheetFormHandle.on]), then each header box's edge.
List<SheetFormGrip> sheetFormGrips(UserSheetForm form) => [
  ...SheetFormHandle.on(form),
  for (var box = 0; box < form.info.length; box += 1) SheetFormBoxEdge(box),
];

/// A HANDLE ON THE PICTURE (I-197-Q4 「그림대로」): the first body's four
/// corners, the second body's left, each column kind's start and its first
/// column's end, the first row and the last, and the memo's and the logo's
/// top-left corner, which moves the place, and its bottom-right, which
/// sizes it (I-197-Q4 「다 조절할수 있어야함. 메모란이랑 헤더도」), and the
/// header's top-left corner, its title row's bottom and its own (I-197-Q5
/// 「머리칸도 끌어 맞춤」) — each where the numbers put it, moving the
/// [changes] it stands for.
///
/// A kind's start that is the kind before it's end moves that kind: the
/// dialogue's start the frame numbers' width (the ACTION columns before
/// them are counted, not dragged), the CELL block's start the dialogue's
/// width — one handle, which is the dialogue's end — and the camera
/// block's start how many CELL columns fit before it; the body's right
/// edge, how many camera columns.
enum SheetFormHandle implements SheetFormGrip {
  corner({SheetFormNumber.left, SheetFormNumber.top}),
  rightTop({SheetFormNumber.cameras, SheetFormNumber.top}),
  rightBottom({SheetFormNumber.cameras, SheetFormNumber.height}),
  leftBottom({SheetFormNumber.left, SheetFormNumber.height}),
  secondBody({SheetFormNumber.gap}),
  actionWidth({SheetFormNumber.actionWidth}),
  dialogueStart({SheetFormNumber.frameNumberWidth}),
  dialogueEnd({SheetFormNumber.dialogueWidth}),
  cellWidth({SheetFormNumber.cellWidth}),
  cameraStart({SheetFormNumber.cells}),
  cameraWidth({SheetFormNumber.cameraWidth}),
  firstRow({SheetFormNumber.head}),
  lastRow({SheetFormNumber.row, SheetFormNumber.second}),
  memoCorner({SheetFormNumber.memoLeft, SheetFormNumber.memoTop}),
  memoSize({SheetFormNumber.memoWidth, SheetFormNumber.memoHeight}),
  logoCorner({SheetFormNumber.logoLeft, SheetFormNumber.logoTop}),
  logoSize({SheetFormNumber.logoWidth, SheetFormNumber.logoHeight}),
  infoCorner({SheetFormNumber.infoLeft, SheetFormNumber.infoTop}),
  infoTitleLine({SheetFormNumber.infoTitle}),
  infoBottom({SheetFormNumber.infoBody});

  const SheetFormHandle(this.changes);

  @override
  String get id => name;

  @override
  final Set<SheetFormNumber> changes;

  @override
  bool get onTheTop => switch (this) {
    actionWidth ||
    dialogueStart ||
    dialogueEnd ||
    cellWidth ||
    cameraStart ||
    cameraWidth => true,
    _ => false,
  };

  @override
  bool get onTheLeft => switch (this) {
    firstRow || lastRow || infoTitleLine || infoBottom => true,
    _ => false,
  };

  /// The handles [form] has: the second body's where it has two bodies, a
  /// kind's first column's end where it has a column of the kind.
  static List<SheetFormHandle> on(UserSheetForm form) => [
    for (final handle in values)
      if (switch (handle) {
        secondBody => form.bodyAmount > 1,
        cameraWidth => form.cameraColAmount > 0,
        _ => true,
      })
        handle,
  ];

  @override
  Offset at(UserSheetForm form) {
    final g = _Body(form);
    return switch (this) {
      corner => Offset(g.left, g.top),
      rightTop => Offset(g.right, g.top),
      rightBottom => Offset(g.right, g.bottom),
      leftBottom => Offset(g.left, g.bottom),
      secondBody => Offset(g.secondLeft, g.top),
      actionWidth => Offset(g.actionRight, g.top),
      dialogueStart => Offset(g.dialogueLeft, g.top),
      dialogueEnd => Offset(g.cellsLeft, g.top),
      cellWidth => Offset(g.cellRight, g.top),
      cameraStart => Offset(g.cameraLeft, g.top),
      cameraWidth => Offset(g.cameraRight, g.top),
      firstRow => Offset(g.left, g.rowsTop),
      lastRow => Offset(g.left, g.rowsBottom),
      memoCorner => g.memo.topLeft,
      memoSize => g.memo.bottomRight,
      logoCorner => g.logo.topLeft,
      logoSize => g.logo.bottomRight,
      infoCorner => Offset(g.infoLeft, g.infoTop),
      infoTitleLine => Offset(g.infoLeft, g.infoTitleBottom),
      infoBottom => Offset(g.infoLeft, g.infoBottom),
    };
  }

  @override
  UserSheetForm draggedBy(UserSheetForm form, Offset by) => switch (this) {
    corner => _by(
      _by(form, SheetFormNumber.left, by.dx),
      SheetFormNumber.top,
      by.dy,
    ),
    rightTop => _by(_camerasBy(form, by.dx), SheetFormNumber.top, by.dy),
    rightBottom => _by(
      _camerasBy(form, by.dx),
      SheetFormNumber.height,
      by.dy,
    ),
    leftBottom => _by(
      _by(form, SheetFormNumber.left, by.dx),
      SheetFormNumber.height,
      by.dy,
    ),
    secondBody => _by(form, SheetFormNumber.gap, by.dx),
    actionWidth => _by(form, SheetFormNumber.actionWidth, by.dx),
    dialogueStart => _by(form, SheetFormNumber.frameNumberWidth, by.dx),
    dialogueEnd => _by(form, SheetFormNumber.dialogueWidth, by.dx),
    cellWidth => _by(form, SheetFormNumber.cellWidth, by.dx),
    cameraStart => _by(
      form,
      SheetFormNumber.cells,
      by.dx / form.cellsColWidthMm,
    ),
    cameraWidth => _by(form, SheetFormNumber.cameraWidth, by.dx),
    firstRow => _by(form, SheetFormNumber.head, by.dy),
    lastRow => _rowsBy(form, by.dy),
    // A place's corner or its size: its numbers across, then down, as
    // [changes] names them.
    memoCorner || memoSize || logoCorner || logoSize || infoCorner => _by(
      _by(form, changes.first, by.dx),
      changes.last,
      by.dy,
    ),
    infoTitleLine => _by(form, SheetFormNumber.infoTitle, by.dy),
    infoBottom => _by(form, SheetFormNumber.infoBody, by.dy),
  };

  /// [form] with [number] moved by [by].
  static UserSheetForm _by(
    UserSheetForm form,
    SheetFormValue number,
    double by,
  ) => number.on(form, number.of(form) + by);

  /// [form] with as many more camera columns as fit in [by].
  static UserSheetForm _camerasBy(UserSheetForm form, double by) =>
      _by(form, SheetFormNumber.cameras, by / form.cameraColWidthMm);

  /// [form] with its rows stretched — a row and a second alike — so its
  /// last row ends [by] lower: the span from the first row's top to the
  /// last's bottom is two seconds and the third's rows
  /// ([XdtsSheetForm.rowBottom]).
  static UserSheetForm _rowsBy(UserSheetForm form, double by) {
    final span =
        (XdtsSheetForm.bodySeconds - 1) * form.secondHeightMm +
        XdtsSheetForm.rowsPerSecond * form.rowHeightMm;
    final scale = math.max(span + by, 0) / span;
    return SheetFormNumber.second.on(
      SheetFormNumber.row.on(form, form.rowHeightMm * scale),
      form.secondHeightMm * scale,
    );
  }
}

/// The right edge of the header's box [box], which sizes it
/// ([SheetFormGrip]).
final class SheetFormBoxEdge implements SheetFormGrip {
  const SheetFormBoxEdge(this.box);

  final int box;

  @override
  String get id => 'box$box';

  @override
  Set<SheetFormValue> get changes => {SheetFormBoxWidth(box)};

  @override
  bool get onTheTop => true;

  @override
  bool get onTheLeft => false;

  @override
  Offset at(UserSheetForm form) {
    final g = _Body(form);
    return Offset(g.boxRight(box), g.infoTop);
  }

  @override
  UserSheetForm draggedBy(UserSheetForm form, Offset by) =>
      SheetFormHandle._by(form, SheetFormBoxWidth(box), by.dx);

  @override
  bool operator ==(Object other) =>
      other is SheetFormBoxEdge && other.box == box;

  @override
  int get hashCode => Object.hash(SheetFormBoxEdge, box);
}

/// THE HEADER'S BOXES, made the company paper's (🗣️I-197-Q5 「머리칸도 끌어
/// 맞춤」 — 「칸마다 들어갈 값을 고른다」): which value each box takes, and
/// a box added or taken away — through the form's one spelling, as its
/// numbers are.
extension SheetFormBoxes on UserSheetForm {
  /// This form with its box [box] taking [field]'s value — none for null.
  UserSheetForm withBoxField(int box, TimesheetHeaderField? field) =>
      _withBoxes((boxes) => boxes[box] = {...boxes[box], 'field': field?.name});

  /// This form with a box more at the right: as wide as the last, taking
  /// the first value no box takes yet — the last's when every one is.
  UserSheetForm withBoxAdded() {
    final taken = {for (final box in info) box.field};
    final field = TimesheetHeaderField.values.firstWhere(
      (field) => !taken.contains(field),
      orElse: () => info.lastOrNull?.field ?? TimesheetHeaderField.cut,
    );
    return _withBoxes(
      (boxes) => boxes.add({
        'label': '',
        'width': info.isEmpty ? _newBoxWidthMm : info.last.widthMm,
        'field': field.name,
      }),
    );
  }

  /// This form without its box [box].
  UserSheetForm withoutBox(int box) =>
      _withBoxes((boxes) => boxes.removeAt(box));

  /// A box's width where there is none to copy.
  static const double _newBoxWidthMm = 30;

  UserSheetForm _withBoxes(void Function(List<Map<String, Object?>>) edit) {
    final json = toJson();
    final boxes = [
      for (final box in json['info']! as List<Object?>)
        {...box! as Map<String, Object?>},
    ];
    edit(boxes);
    return UserSheetForm.fromJson({...json, 'info': boxes})!;
  }
}

/// The first body of a form, in millimetres from its paper's corner.
class _Body {
  _Body(UserSheetForm form) : _sheet = XdtsSheetForm(form, columns: 0);

  final XdtsSheetForm _sheet;

  static double _mm(int pixels) => pixels * 25.4 / XdtsSheetForm.dpi;

  int get _left => _sheet.bodyLeft(0);

  double get left => _mm(_left);
  double get top => _mm(_sheet.bodyTop);
  double get right => _mm(_left + _sheet.bodyWidth);
  double get bottom => _mm(_sheet.bodyTop + _sheet.bodyHeight);
  double get secondLeft => _mm(_sheet.bodyLeft(1));
  double get actionRight => _mm(_left + _sheet.keyColWidth);

  /// Where the frame numbers start — the ACTION columns' end.
  double get framesLeft =>
      _mm(_left + _sheet.keyBlockWidth - _sheet.lastKeyColWidth);
  double get dialogueLeft => _mm(_left + _sheet.dialogLeft);
  double get cellsLeft => _mm(_left + _sheet.cellsLeft);
  double get cellRight =>
      _mm(_left + _sheet.cellsLeft + _sheet.cellsColWidth);
  double get cameraLeft => _mm(_left + _sheet.cameraLeft);
  double get cameraRight =>
      _mm(_left + _sheet.cameraLeft + _sheet.cameraColWidth);
  double get rowsTop => _mm(_sheet.rowsTop);

  /// The header's left, its top, its title row's bottom and its bottom.
  double get infoLeft => _mm(_sheet.infoLeft);
  double get infoTop => _mm(_sheet.infoTop);
  double get infoTitleBottom => _mm(_sheet.infoTitleBottom);
  double get infoBottom => _mm(_sheet.infoBottom);

  /// The right edge of the header's box [box].
  double boxRight(int box) {
    final place = _sheet.info[box];
    return _mm(place.left + place.width);
  }

  /// The memo's place and the logo's, as the sheet prints them.
  Rect get memo => _rectOf(_sheet.memo);
  Rect get logo => _rectOf(_sheet.logo);

  static Rect _rectOf(XdtsPixelRect place) => Rect.fromLTWH(
    _mm(place.left),
    _mm(place.top),
    _mm(place.width),
    _mm(place.height),
  );

  /// The last row's bottom ([XdtsSheetForm.rowBottom]).
  double get rowsBottom =>
      _mm(_sheet.rowsTop + _sheet.rowBottom(XdtsSheetForm.bodyRows - 1));
}

/// A new paper on the picture called [picture], fitted first as [template]
/// is — the viewer's sheet of its format, the A3 one for a format it has
/// none of — to be dragged onto the picture from there.
UserSheetForm paperStartingFrom(
  SheetTemplate template, {
  required String id,
  required String name,
  required String picture,
  required SheetPaperFormat paperFormat,
}) => UserSheetForm(
  id: id,
  name: name,
  picture: picture,
  paperFormat: paperFormat,
  bodyAmount: template.bodyAmount,
  marginLeftMm: template.marginLeftMm,
  bodyTopMm: template.marginTopMm + template.bodyTopMm,
  bodyHeightMm: template.bodyHeightMm,
  bodyHMarginMm: template.bodyHMarginMm,
  headerHeightMm: template.headerHeightMm,
  keyColAmount: template.keyColAmount,
  keyColWidthMm: template.keyColWidthMm,
  lastKeyColWidthMm: template.lastKeyColWidthMm,
  dialogColWidthMm: template.dialogColWidthMm,
  cellsColAmount: template.cellsColAmount,
  cellsColWidthMm: template.cellsColWidthMm,
  cameraColAmount: template.cameraColAmount,
  cameraColWidthMm: template.cameraColWidthMm,
  rowHeightMm: template.rowHeightMm,
  secondHeightMm: template.secondHeightMm,
  infoOriginLeftMm: template.infoOriginLeftMm,
  infoOriginTopMm: template.marginTopMm + template.infoOriginTopMm,
  infoTitleHeightMm: template.infoTitleHeightMm,
  infoBodyHeightMm: template.infoBodyHeightMm,
  info: template.info,
  memo: _down(template.memo, template.marginTopMm),
  logo: _down(template.logo, template.marginTopMm),
);

SheetDataField _down(SheetDataField place, double by) => (
  leftMm: place.leftMm,
  topMm: place.topMm + by,
  widthMm: place.widthMm,
  heightMm: place.heightMm,
);
