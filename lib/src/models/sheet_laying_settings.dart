import 'package:flutter/foundation.dart';

/// What becomes of the rows of a cut a digital timesheet laid on it does
/// not name — Clip Studio's three, asked where there is one (관제
/// 2026-12-19, the program itself: 「何もしない · 非表示にする · 削除する」).
enum RowsNotOnSheet { leave, hide, delete }

/// What a digital timesheet was last laid with — a user preference, one for
/// every open project.
///
/// 🗣️(판단 = 관제, 유저가 맡김 2026-12-20, 클튜 기준): the rows the sheet
/// does not name are left alone until the person says otherwise, and what
/// they said last is what the next sheet is offered.
class SheetLayingSettings {
  const SheetLayingSettings({this.rowsNotOnSheet = RowsNotOnSheet.leave});

  final RowsNotOnSheet rowsNotOnSheet;

  Map<String, dynamic> toJson() => {'rowsNotOnSheet': rowsNotOnSheet.name};

  /// What was saved — a word no build of this age knows reads as the
  /// constructor's default, the one place it is written.
  factory SheetLayingSettings.fromJson(Map<String, dynamic> json) =>
      switch (RowsNotOnSheet.values.asNameMap()[json['rowsNotOnSheet']]) {
        final said? => SheetLayingSettings(rowsNotOnSheet: said),
        null => const SheetLayingSettings(),
      };

  @override
  bool operator ==(Object other) =>
      other is SheetLayingSettings && other.rowsNotOnSheet == rowsNotOnSheet;

  @override
  int get hashCode => rowsNotOnSheet.hashCode;

  /// The LIVE app-wide value (the pixel verbs' idiom): the import window
  /// offers it and a pick there turns it, and the session restores and
  /// persists it.
  static final ValueNotifier<SheetLayingSettings> settings =
      ValueNotifier<SheetLayingSettings>(const SheetLayingSettings());
}
