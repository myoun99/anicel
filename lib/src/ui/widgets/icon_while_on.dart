import 'package:flutter/material.dart';

import 'drawn_icons.dart';

/// [icon] as it is drawn while what it stands for is [on], or is not.
///
/// 🗣️유저 2027-01-01 (simple-icons-that-fill-when-on): 「우리 앱 버튼 컨셉은
/// 심플+채움」 — a button that turns something on and off wears the edge of its
/// picture while it is off, and the picture filled while it is on.
///
/// ★THE ONE PLACE that picks: whoever shows an icon that is on asks here. One
/// that has no picture to be on by comes back as it is, its colour alone to
/// say it (`every_switch_has_a_picture_for_on_test` has who may, and why).
IconData iconWhileOn(IconData icon, {required bool on}) =>
    on ? _whileOn[icon] ?? icon : icon;

/// Material's own filled one where the font has it, and where it has none —
/// a picture of lines has no inside — a filled square the picture is taken
/// out of, as the loop's was chosen.
final Map<IconData, IconData> _whileOn = {
  ...DrawnIcons.whileOn,
  DrawnIcons.trackMatte: Icons.contrast,
  Icons.brush_outlined: Icons.brush,
  Icons.build_outlined: Icons.build,
  Icons.draw_outlined: Icons.draw,
  Icons.interests_outlined: Icons.interests,
  Icons.label_outline: Icons.label,
  Icons.lock_outline: Icons.lock,
  Icons.looks_one_outlined: Icons.looks_one,
  Icons.music_note_outlined: Icons.music_note,
  Icons.push_pin_outlined: Icons.push_pin,
  Icons.receipt_long_outlined: Icons.receipt_long,
  Icons.style_outlined: Icons.style,
  Icons.videocam_outlined: Icons.videocam,
  Icons.visibility_outlined: Icons.visibility,
  Icons.blur_linear: DrawnIcons.blurLinearOn,
  Icons.call_split: DrawnIcons.callSplitOn,
  Icons.colorize_outlined: DrawnIcons.colorizeOn,
  Icons.crop_free: DrawnIcons.cropFreeOn,
  Icons.fullscreen: DrawnIcons.fullscreenOn,
  Icons.height: DrawnIcons.heightOn,
  Icons.link: DrawnIcons.linkOn,
  Icons.notes_outlined: DrawnIcons.notesOn,
  Icons.query_stats_outlined: DrawnIcons.queryStatsOn,
  Icons.repeat: DrawnIcons.repeatOn,
  Icons.show_chart: DrawnIcons.showChartOn,
  Icons.tonality: DrawnIcons.tonalityOn,
  Icons.translate: DrawnIcons.translateOn,
  Icons.vertical_align_bottom: DrawnIcons.verticalAlignBottomOn,
  Icons.vertical_align_center: DrawnIcons.verticalAlignCenterOn,
};
