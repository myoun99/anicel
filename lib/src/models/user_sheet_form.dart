import 'package:flutter/foundation.dart' show listEquals;

import 'sheet_paper.dart' show SheetPaperFormat;
import 'sheet_template.dart';
import 'timesheet_info.dart' show TimesheetHeaderField;

/// A COMPANY'S OWN TIMESHEET PAPER (🗣️I-197, 유저 2026-12-07): its picture,
/// laid under the sheet in place of the form we draw (「불러온 서식은 우리
/// 레이어 층에 맞게 용지 서식쪽 층 바꿔치기하는느낌해서 바닥에 깔수있도록」),
/// and the numbers fitted onto it by dragging (I-197-Q3), which lay our
/// values on its cells as an XDTS Viewer sheet's lay them on its own
/// ([SheetTemplate]).
///
/// The bodies stand from the paper's left at [marginLeftMm] and from its top
/// at [bodyTopMm]; the header's boxes, the memo and the logo are measured
/// from the bodies' left edge at the paper's top, as a template's are from
/// its margin's corner.
final class UserSheetForm implements SheetTemplate {
  const UserSheetForm({
    required this.id,
    required this.name,
    required this.picture,
    required this.paperFormat,
    required this.bodyAmount,
    required this.marginLeftMm,
    required this.bodyTopMm,
    required this.bodyHeightMm,
    required this.bodyHMarginMm,
    required this.headerHeightMm,
    required this.keyColAmount,
    required this.keyColWidthMm,
    required this.lastKeyColWidthMm,
    required this.dialogColWidthMm,
    required this.cellsColAmount,
    required this.cellsColWidthMm,
    required this.cameraColAmount,
    required this.cameraColWidthMm,
    required this.rowHeightMm,
    required this.secondHeightMm,
    this.infoOriginLeftMm = 0,
    this.infoOriginTopMm = 0,
    this.infoTitleHeightMm = 0,
    this.infoBodyHeightMm = 0,
    this.info = const [],
    this.memo = _nowhere,
    this.logo = _nowhere,
  });

  /// What the library, the projects that print on it and a cut's choice
  /// know it by — kept through a rename.
  final String id;

  /// What the list of papers says.
  final String name;

  /// The picture of its paper, as it lies under the sheet: the page of its
  /// scan or of its PDF it was fitted on, made a picture once.
  final String picture;

  @override
  final SheetPaperFormat paperFormat;

  @override
  final int bodyAmount;

  @override
  final double marginLeftMm;

  /// The paper's top: the header, the memo and the logo stand from it.
  @override
  double get marginTopMm => 0;

  @override
  final double bodyTopMm;

  @override
  final double bodyHeightMm;

  @override
  final double bodyHMarginMm;

  @override
  final double headerHeightMm;

  @override
  final int keyColAmount;

  @override
  final double keyColWidthMm;

  @override
  final double lastKeyColWidthMm;

  @override
  final double dialogColWidthMm;

  @override
  final int cellsColAmount;

  @override
  final double cellsColWidthMm;

  @override
  final int cameraColAmount;

  @override
  final double cameraColWidthMm;

  @override
  final double rowHeightMm;

  @override
  final double secondHeightMm;

  @override
  final double infoOriginLeftMm;

  @override
  final double infoOriginTopMm;

  @override
  final double infoTitleHeightMm;

  @override
  final double infoBodyHeightMm;

  @override
  final List<SheetInfoBox> info;

  @override
  final SheetDataField memo;

  @override
  final SheetDataField logo;

  /// Its columns side by side — the paper is printed, so a body is as wide
  /// as the columns fitted on it.
  @override
  double get bodyWidthMm =>
      keyColAmount * keyColWidthMm +
      lastKeyColWidthMm +
      dialogColWidthMm +
      cellsColAmount * cellsColWidthMm +
      cameraColAmount * cameraColWidthMm;

  /// A body's three seconds of 24 rows, as a Japanese sheet's.
  @override
  int get frameLength => bodyAmount * 72;

  @override
  bool get totalOverCurrent => true;

  @override
  SheetDataField? get overlapLength => null;

  /// Every value it holds but its header's boxes, a list.
  Object get _values => (
    id,
    name,
    picture,
    paperFormat,
    bodyAmount,
    marginLeftMm,
    bodyTopMm,
    bodyHeightMm,
    bodyHMarginMm,
    headerHeightMm,
    keyColAmount,
    keyColWidthMm,
    lastKeyColWidthMm,
    dialogColWidthMm,
    cellsColAmount,
    cellsColWidthMm,
    cameraColAmount,
    cameraColWidthMm,
    rowHeightMm,
    secondHeightMm,
    infoOriginLeftMm,
    infoOriginTopMm,
    infoTitleHeightMm,
    infoBodyHeightMm,
    memo,
    logo,
  );

  @override
  bool operator ==(Object other) =>
      other is UserSheetForm &&
      other._values == _values &&
      listEquals(other.info, info);

  @override
  int get hashCode => Object.hash(_values, Object.hashAll(info));

  static const SheetDataField _nowhere = (
    leftMm: 0,
    topMm: 0,
    widthMm: 0,
    heightMm: 0,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'picture': picture,
    'paper': paperFormat.name,
    'bodies': bodyAmount,
    'left': marginLeftMm,
    'top': bodyTopMm,
    'height': bodyHeightMm,
    'gap': bodyHMarginMm,
    'head': headerHeightMm,
    'actions': keyColAmount,
    'actionWidth': keyColWidthMm,
    'frameNumberWidth': lastKeyColWidthMm,
    'dialogueWidth': dialogColWidthMm,
    'cells': cellsColAmount,
    'cellWidth': cellsColWidthMm,
    'cameras': cameraColAmount,
    'cameraWidth': cameraColWidthMm,
    'row': rowHeightMm,
    'second': secondHeightMm,
    'infoLeft': infoOriginLeftMm,
    'infoTop': infoOriginTopMm,
    'infoTitle': infoTitleHeightMm,
    'infoBody': infoBodyHeightMm,
    'info': [
      for (final box in info)
        {'label': box.label, 'width': box.widthMm, 'field': box.field?.name},
    ],
    'memo': _placeToJson(memo),
    'logo': _placeToJson(logo),
  };

  /// This form fitted on the picture called [picture] — the library's name
  /// for its copy, or the pool's for a cut's (I-197-Q1).
  ///
  /// ⚠️Through the form's one spelling ([toJson] · [fromJson]) rather than
  /// a second list of its thirty numbers, which a number added later would
  /// have to remember to join.
  UserSheetForm withPicture(String picture) =>
      UserSheetForm.fromJson({...toJson(), 'picture': picture})!;

  /// The form [json] holds — null for one that names no file or no paper
  /// this build has, or lays out no body.
  static UserSheetForm? fromJson(Object? json) {
    if (json is! Map) {
      return null;
    }
    final picture = json['picture'];
    final paper = _paperOf(json['paper']);
    final id = json['id'];
    if (picture is! String || paper == null || id is! String) {
      return null;
    }
    final bodies = _int(json['bodies']);
    if (bodies < 1) {
      return null;
    }
    return UserSheetForm(
      id: id,
      name: json['name'] is String ? json['name']! as String : '',
      picture: picture,
      paperFormat: paper,
      bodyAmount: bodies,
      marginLeftMm: _mm(json['left']),
      bodyTopMm: _mm(json['top']),
      bodyHeightMm: _mm(json['height']),
      bodyHMarginMm: _mm(json['gap']),
      headerHeightMm: _mm(json['head']),
      keyColAmount: _int(json['actions']),
      keyColWidthMm: _mm(json['actionWidth']),
      lastKeyColWidthMm: _mm(json['frameNumberWidth']),
      dialogColWidthMm: _mm(json['dialogueWidth']),
      cellsColAmount: _int(json['cells']),
      cellsColWidthMm: _mm(json['cellWidth']),
      cameraColAmount: _int(json['cameras']),
      cameraColWidthMm: _mm(json['cameraWidth']),
      rowHeightMm: _mm(json['row']),
      secondHeightMm: _mm(json['second']),
      infoOriginLeftMm: _mm(json['infoLeft']),
      infoOriginTopMm: _mm(json['infoTop']),
      infoTitleHeightMm: _mm(json['infoTitle']),
      infoBodyHeightMm: _mm(json['infoBody']),
      info: [
        if (json['info'] case final List<Object?> boxes)
          for (final box in boxes)
            ?_boxOf(box),
      ],
      memo: _placeOf(json['memo']),
      logo: _placeOf(json['logo']),
    );
  }

  static SheetPaperFormat? _paperOf(Object? json) {
    for (final format in SheetPaperFormat.values) {
      if (json == format.name) {
        return format;
      }
    }
    return null;
  }

  static int _int(Object? json) => json is num ? json.toInt() : 0;

  static double _mm(Object? json) => json is num ? json.toDouble() : 0;

  static SheetInfoBox? _boxOf(Object? json) {
    if (json is! Map) {
      return null;
    }
    final named = json['field'];
    for (final field in [...TimesheetHeaderField.values, null]) {
      if (named == field?.name) {
        return (
          label: json['label'] is String ? json['label']! as String : '',
          widthMm: _mm(json['width']),
          field: field,
        );
      }
    }
    return null;
  }

  static Map<String, Object?> _placeToJson(SheetDataField place) => {
    'left': place.leftMm,
    'top': place.topMm,
    'width': place.widthMm,
    'height': place.heightMm,
  };

  static SheetDataField _placeOf(Object? json) => json is Map
      ? (
          leftMm: _mm(json['left']),
          topMm: _mm(json['top']),
          widthMm: _mm(json['width']),
          heightMm: _mm(json['height']),
        )
      : _nowhere;
}
