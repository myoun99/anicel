import 'brush_settings_group.dart';

/// One row of a brush's settings, in the order the tool settings panel
/// lists them, and the [group] the brush detail window files it under.
///
/// 🗣️I-141 (유저 2026-10-29): a brush shows in the panel only the rows it
/// SHOWS ([BrushSettings.shown]), chosen in the brush detail window — Clip
/// Studio's way (Q1 ⓐ 「클튜식 — 상세 창에서 고른다」) — in the panel's own
/// order (Q2 「패널 본래 순서 그대로」), with no group heads: 「클튜처럼
/// 보이도록 고정한 항목은 항목헤더같은거 표시안함. 멤버만 심플하게 하나씩
/// 보여주는느낌」.
///
/// ⚠️THE ORDER OF THE VALUES IS THE PANEL'S ORDER — both the panel and the
/// window walk [values], so moving a row here moves it on screen.
/// ⚠️THE NAMES ARE WRITTEN IN BRUSH FILES: renaming a value drops it from
/// every brush that showed it.
enum BrushSettingsRow {
  size(BrushSettingsGroup.ink),
  opacity(BrushSettingsGroup.ink),
  blend(BrushSettingsGroup.ink),
  flow(BrushSettingsGroup.ink),
  tip(BrushSettingsGroup.tip),
  tipOrder(BrushSettingsGroup.tip),
  tipsPerTurn(BrushSettingsGroup.tip),
  hardness(BrushSettingsGroup.tip),
  antiAlias(BrushSettingsGroup.tip),
  roundness(BrushSettingsGroup.tip),
  angle(BrushSettingsGroup.tip),
  spacing(BrushSettingsGroup.tip),
  mixing(BrushSettingsGroup.mixing),
  mixingMethod(BrushSettingsGroup.mixing),
  paintAmount(BrushSettingsGroup.mixing),
  paintDensity(BrushSettingsGroup.mixing),
  colorStretch(BrushSettingsGroup.mixing),
  scatter(BrushSettingsGroup.scattering),
  scatterCount(BrushSettingsGroup.scattering),
  scatterBothAxes(BrushSettingsGroup.scattering),
  dualTip(BrushSettingsGroup.dual),
  dualScale(BrushSettingsGroup.dual),
  dualDensity(BrushSettingsGroup.dual),
  dualBlend(BrushSettingsGroup.dual),
  dualRoundness(BrushSettingsGroup.dual),
  dualAngle(BrushSettingsGroup.dual),
  dualSpacing(BrushSettingsGroup.dual),
  dualScatter(BrushSettingsGroup.dual),
  dualScatterCount(BrushSettingsGroup.dual),
  dualScatterBothAxes(BrushSettingsGroup.dual),
  texture(BrushSettingsGroup.texture),
  textureScale(BrushSettingsGroup.texture),
  textureDensity(BrushSettingsGroup.texture),
  textureMode(BrushSettingsGroup.texture),
  textureInvert(BrushSettingsGroup.texture),
  textureBrightness(BrushSettingsGroup.texture),
  textureContrast(BrushSettingsGroup.texture),
  sharpenCorners(BrushSettingsGroup.correction),
  stabilizerOn(BrushSettingsGroup.correction),
  stabilizer(BrushSettingsGroup.correction),
  steadyingBySpeed(BrushSettingsGroup.correction),
  postCorrection(BrushSettingsGroup.correction),
  postBySpeed(BrushSettingsGroup.correction),
  postByViewScale(BrushSettingsGroup.correction),
  postBezier(BrushSettingsGroup.correction),
  inLength(BrushSettingsGroup.inAndOut),
  outLength(BrushSettingsGroup.inAndOut),
  inAndOutSize(BrushSettingsGroup.inAndOut),
  inAndOutFlow(BrushSettingsGroup.inAndOut);

  const BrushSettingsRow(this.group);

  final BrushSettingsGroup group;

  /// What a brush shows when nothing says otherwise — a brush another
  /// app's file brought, or one whose own file names none: the three the
  /// user named for every brush (I-141 — 손떨림 보정 적용 · 손떨림 보정 ·
  /// 안티앨리어스), the size and the opacity ([_joinedShown]).
  ///
  /// ⛔Not the blend (유저 2026-12-25, card
  /// a-brush-shows-its-blend-only-where-it-is-turned): a brush shows it as
  /// Clip Studio's own do from the start, where it is a setting that kind of
  /// brush is turned by (`_shownByGroup`), and any other once its eye is
  /// turned on. ↩️It showed for every brush for a day, in no build.
  static const Set<BrushSettingsRow> shownByDefault = {
    ..._joinedShown,
    antiAlias,
    stabilizerOn,
    stabilizer,
  };

  /// The rows that joined after a release had written what brushes show, and
  /// show from the start: the size and the opacity, with their curves (유저
  /// 2026-12-24). A choice written before them says nothing of them, so
  /// they show in it — and a brush that hides one says so ([namesOf]).
  static const Set<BrushSettingsRow> _joinedShown = {size, opacity};

  /// [shown] as a brush's file writes it: the names of the rows, in the
  /// panel's order, and with a minus the ones of [_joinedShown] that are
  /// hidden.
  static List<String> namesOf(Set<BrushSettingsRow> shown) => [
    for (final row in values)
      if (shown.contains(row))
        row.name
      else if (_joinedShown.contains(row))
        '-${row.name}',
  ];

  /// What [names] shows ([namesOf]). A name this build does not know is a
  /// row it does not have.
  static Set<BrushSettingsRow> named(List<dynamic> names) => {
    for (final row in values)
      if (names.contains(row.name) ||
          _joinedShown.contains(row) && !names.contains('-${row.name}'))
        row,
  };
}
