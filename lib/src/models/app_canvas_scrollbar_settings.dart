import 'package:flutter/foundation.dart';

/// Whether the drawing canvas wears its scroll bars. A user preference of
/// this machine, not project data (Preferences ▸ Display).
///
/// 🗣️F-754 (유저 2026-12-26): 「캔버스 패널만 사라지도록. 바닥에 깔린
/// 뷰어같은 다른패널은 존재」 — the canvas's alone, wherever it stands. The
/// viewer, the timesheet, the conte's paper and the cut envelope keep theirs,
/// on the floor as docked. ↩️It was every one of them at once (12-24).
///
/// 🗣️the-canvas-scrollbars-can-be-hidden (유저 2026-12-24): a switch the user
/// throws, ON by default. Off, no bar is laid and its room is the picture's
/// (`CanvasPanbars.none`), as Clip Studio Paint's 表示 ▸ スクロールバー has it:
/// one switch for both bars of the canvas, its timeline's left alone.
/// ⛔Never a bar that hides itself: 「스크롤바 자동 숨김 금지」 stands, and the
/// timeline's and the conte's lanes are no part of this.
class AppCanvasScrollbarSettings {
  const AppCanvasScrollbarSettings({this.shown = true});

  final bool shown;

  AppCanvasScrollbarSettings copyWith({bool? shown}) =>
      AppCanvasScrollbarSettings(shown: shown ?? this.shown);

  Map<String, dynamic> toJson() => {'shown': shown};

  /// Nothing saved — or nothing this app can read — reads as the default,
  /// the constructor's, the one place it is written.
  factory AppCanvasScrollbarSettings.fromJson(Map<String, dynamic> json) =>
      switch (json['shown']) {
        final bool shown => AppCanvasScrollbarSettings(shown: shown),
        _ => const AppCanvasScrollbarSettings(),
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppCanvasScrollbarSettings && other.shown == shown;

  @override
  int get hashCode => shown.hashCode;

  /// The LIVE app-wide value (the workspace colours' idiom): the drawing
  /// canvas's host reads it, and the session restores and persists it.
  static final ValueNotifier<AppCanvasScrollbarSettings> settings =
      ValueNotifier<AppCanvasScrollbarSettings>(
        const AppCanvasScrollbarSettings(),
      );
}
