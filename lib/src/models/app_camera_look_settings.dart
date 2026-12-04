import 'package:flutter/foundation.dart';

import '../core/display_filter.dart' show PictureLanding;

/// How a picture shot through the camera lands — on the screen while a run
/// is seen through the camera view, and in a film made of it: a user
/// preference of this machine, not project data (Preferences ▸ Display).
///
/// 🗣️F-652-Q2 (유저 2026-12-05): 「환경설정 → 화면」 — 「프로젝트적인
/// 설정이 아니고 앱 전체에 걸친 설정이란 인식이라 여기로」: every work on
/// this machine, and its films, follow it; a file says nothing about it.
class AppCameraLookSettings {
  const AppCameraLookSettings({this.landing = PictureLanding.smooth});

  /// How what the camera shoots lands ([PictureLanding]).
  ///
  /// 🗣️F-652-Q1 (유저 2026-12-05): 「둘 다 — 설정으로 고른다」 · 「기본값은
  /// 프로방식」 — [PictureLanding.smooth] by default, the pixel fit the
  /// other choice (「느낌은 있어서 개인적으로 좋아하지만」).
  final PictureLanding landing;

  AppCameraLookSettings copyWith({PictureLanding? landing}) =>
      AppCameraLookSettings(landing: landing ?? this.landing);

  Map<String, dynamic> toJson() => {'landing': landing.name};

  /// Nothing saved — or nothing this app can read — reads as the default,
  /// the constructor's, the one place it is written.
  factory AppCameraLookSettings.fromJson(Map<String, dynamic> json) {
    const unsaid = AppCameraLookSettings();
    return AppCameraLookSettings(
      landing:
          PictureLanding.values.asNameMap()[json['landing']] ?? unsaid.landing,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppCameraLookSettings && other.landing == landing;

  @override
  int get hashCode => landing.hashCode;

  /// The LIVE app-wide value (the workspace colours' idiom): the camera
  /// reads it (`Camera.shotLanding`), and the session restores and
  /// persists it.
  static final ValueNotifier<AppCameraLookSettings> settings =
      ValueNotifier<AppCameraLookSettings>(const AppCameraLookSettings());
}
