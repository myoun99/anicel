import 'package:flutter/widgets.dart';

import '../text/app_strings.dart';
import '../widgets/command_pill.dart';
import 'timeline_bar_menus.dart';

/// The FX pill — a noun with no verbs outside its menu yet, which the
/// grammar allows: same shape, empty list. The timeline bar's, and the
/// effects panel's head (I-199), keyed [keyValue] where each stands.
///
/// Reads the held row's chain when the flyout OPENS ([menus]), so a reused
/// button widget cannot show a stale list. [context] is where a row's
/// window opens — the preset window's (I-224), as the layer pill's rename.
Widget fxCommandPill(
  BuildContext context,
  TimelineBarMenus menus, {
  required String keyValue,
}) => CommandPill.bakedWhole(
  head: PillNameCell(
    keyValue: keyValue,
    // T15 (유저 2026-08-13): 「fx버튼, 지금 아이콘인데 다른거랑 통일해서
    // fx라고 텍스트로 바꾸자. 레이어나 컷도 그렇잖아」 — a pill's head is
    // its NOUN and the other three print theirs; this was the only
    // wordless name on the bar.
    //
    // ⚠️NOT the rail's `fx` glyph: that italic accent lettering means
    // "these effects are ON", and a name that also reported a state would
    // be answering two questions with one word.
    //
    // Untranslated on purpose — 현장 용어 stays in the original, which is
    // the same reason it needs no AppStrings key.
    label: 'Fx',
    tooltip: AppText.strings.tlEffects,
    entriesBuilder: () => menus.effects(context),
  ),
);
