import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../helpers/menu_rows_without_an_action.dart';
import '../../helpers/project_scratch_folder.dart';

/// 🗣️I-40 (유저 2026-09-18): 「버튼 전수감사해서 숏컷리스트에 등록 … 설정의
/// 패널 열기 닫기같은거든 뭐든 모든 버튼」. Asked how far (I-40-Q1), 유저
/// chose on 2026-10-08: 「편집 화면의 명령 버튼과 메뉴 항목」 — every row of
/// a menu on the editing screen, and every button that does one thing.
///
/// A MENU ROW NAMES ITS ACTION (`shortcuts:`), OR STANDS HERE WITH WHY NOT.
/// A row is an action by naming one — that is what puts its key beside it,
/// lets a key press it (`pressFlyoutRow`) and lists it in the shortcut
/// window. A row that names none is one of three things, and the ledger
/// says which:
///
///   · ↩️OWED — a row of the scope chosen above that was not an action
///     YET. The rounds of I-40 emptied it on 2026-10-09, the last two
///     declined (I-40-Q5 · Q6): a new menu row arrives as an action, or here
///     as one of the three below.
///   · A CHOICE — one value out of a list (a font, a colour label, an edge
///     mode). The answer leaves these out: 「도구 설정의 선택지 · 스위치 …
///     에는 키를 줄 수 없다」 was the cost 유저 took with it.
///   · THE DOOR TO A SECOND LEVEL — it opens a submenu and runs nothing.
///   · DECLINED — asked, and 유저 answered that it takes no key; the line
///     names the question.
///
/// ⚠️This reads the SOURCE: what a row does when pressed is the widget
/// tests' (`timeline_bar_rows_are_actions_test`, `menu_rows_are_actions_
/// test`). What it holds is the one thing those cannot — that no row was
/// left out because nobody listed it.
enum Why { aChoice, aSecondLevel, declined }

const ledger = <String, Why>{
  "brush/text_tool_settings.dart | 'text-tool-text-\$index'": Why.aChoice,
  // The list of faces (I-215 — the text tool's, the conte paper's): a face
  // out of the list.
  "text/letter_face_list.dart | '\$keyPrefix-font-\${nameOf(family)}'":
      Why.aChoice,
  "text/letter_face_list.dart | '\$keyPrefix-font-\${inUse.value}'":
      Why.aChoice,
  'text/letter_face_list.dart | group.keyValue': Why.aChoice,
  "cut_command_group.dart | 'cut-mark-button'": Why.aSecondLevel,
  // A company's paper (I-197) in the format window's paper list: which
  // paper the cut prints on, one out of the list, as the app's own six are
  // (`asFlyoutValueChoices`), its row keyed by the paper's id.
  'dialogs/timesheet_format_window.dart | key': Why.aChoice,
  // ⚠️MY READING of F-580's answer: the device's papers are kept as its
  // brushes are (I-197, 「브러시 프리셋처럼 … 개별로 내보내기」), and the brush
  // library's rows — its ⋯'s and its ＋ — take no key. So a paper's ▸ —
  // fitted again too — and the row that brings one in.
  "dialogs/timesheet_format_window.dart | '\$key-delete'": Why.declined,
  "dialogs/timesheet_format_window.dart | '\$key-export'": Why.declined,
  "dialogs/timesheet_format_window.dart | '\$key-refit'": Why.declined,
  "dialogs/timesheet_format_window.dart | 'timesheet-format-paper-import'":
      Why.declined,
  // F-391: a stop of the zoom list — one value of a settings list; all its
  // row does is its own ⊖, which takes the stop out. F-480: the zoom lock's
  // list is the same rows (`_PercentListRow`), one value at most.
  'dialogs/input_settings_dialog.dart | '
          "'\$keyValue-\${_shownPercent(percent)}'":
      Why.aChoice,
  // I-72-block-without-instruction: 「(없음)」, the first value of the mark
  // list — the vocabulary's own rows go through `asFlyoutValueChoices`.
  "dialogs/instruction_event_dialog.dart | 'instruction-option-none'":
      Why.aChoice,
  // 🗣️I-40-Q2 (유저 2026-10-09, a file row's ⋮ — which file would a key
  // take?): 「그런건 단축키 안만들어도됨」.
  "media/media_pool_panel.dart | 'media-asset-menu-export'": Why.declined,
  "media/media_pool_panel.dart | 'media-asset-menu-open'": Why.declined,
  "media/media_pool_panel.dart | 'media-asset-menu-open-sub'": Why.declined,
  "media/media_pool_panel.dart | 'media-asset-menu-place'": Why.declined,
  "media/media_pool_panel.dart | 'media-asset-menu-preset'": Why.declined,
  "media/media_pool_panel.dart | 'media-asset-menu-promote'": Why.declined,
  "media/media_pool_panel.dart | 'media-asset-menu-read-again'": Why.declined,
  "media/media_pool_panel.dart | 'media-asset-menu-relink'": Why.declined,
  "media/media_pool_panel.dart | 'media-asset-menu-remove'": Why.declined,
  "media/media_pool_panel.dart | 'media-asset-menu-rename'": Why.declined,
  // I-221 (2026-12-12): a folder line's ⋮ is a row's menu as a file's is;
  // its 「새 폴더」 holds the line pressed, and on the pool's empty space it
  // is the sill's button again — 「패널 안 항목」 (F-580) as that one is.
  "media/media_pool_panel.dart | 'media-folder-menu-delete'": Why.declined,
  "media/media_pool_panel.dart | 'media-folder-menu-rename'": Why.declined,
  "media/media_pool_panel.dart | 'media-menu-new-folder'": Why.declined,
  // The line's 쓰는 곳 as its press menu's last row (the-shared-context-
  // menu-spreads-to-more-panels-Q1, 12-03) — a file's row, as the ⋮'s are.
  "media/media_pool_panel.dart | 'media-asset-in-use-\${asset.path}'":
      Why.declined,
  // ⚠️MY READING of I-40-Q2's answer, not a question of its own: a
  // palette's ⋯ is a row's menu as a file's ⋮ is — which palette would a
  // key take? (I-131)
  "color/color_palettes.dart | 'palette-delete'": Why.declined,
  "color/color_palettes.dart | 'palette-duplicate'": Why.declined,
  "color/color_palettes.dart | 'palette-export'": Why.declined,
  "color/color_palettes.dart | 'palette-make-default'": Why.declined,
  "color/color_palettes.dart | 'palette-rename'": Why.declined,
  // A panel's ⋮ on its sill (I-212, 유저 2026-12-10) took the buttons that
  // stood in the panel, and each row keeps the answer its button had in
  // the buttons' ledger: F-580's 「패널 안 항목」 declined (the palettes' ＋,
  // the size rack's delete — I-170 11-14) …
  "color/color_palettes.dart | 'palette-new'": Why.declined,
  'panels/tool_size_preset_panel.dart | deleteKey': Why.declined,
  // … the pool's presets (asset-placement-presets Q6) — a way of looking at
  // the panel, as the import is a way into it …
  "media/media_pool_panel.dart | 'media-view-presets'": Why.declined,
  // … its sort by name (F-702 ⑤ — ⚠️MY READING of F-580's 「패널 안 항목」,
  // not a question of its own: a row of the panel's own ⋮, as the presets
  // are).
  "media/media_pool_panel.dart | 'media-sort-by-name'": Why.declined,
  // A way of looking that is one of two, as one row (F-691,
  // `asFlyoutSwitch`): the palettes' compact and cards, a choice before it,
  // and the pool's list and icons, declined with its presets above — no
  // key either way.
  'widgets/panel_flyout.dart | keyValue': Why.aChoice,
  // ⚠️MY READING of I-40-Q5's answer, as the palettes' above is of Q2's: a
  // row per plugin this device has is a row per recent project — 「몇 번째
  // 줄」 or 「그 플러그인」? (I-132)
  'timeline/timeline_bar_menus.dart | '
          "'add-effect-plugin-\${description.id}'":
      Why.declined,
  // A row's matte (fx-masks-and-mattes-Q4): which row it is shown through,
  // one out of the list — none of them the first —, and which side of it
  // stays. Its ALPHA ↔ LUMINANCE is the one row above (`asFlyoutSwitch`).
  "timeline/layer_matte_button.dart | '\$key-inverted'": Why.aChoice,
  // 🗣️I-40-Q3 (유저 2026-10-09, two viewers — which one would a key take?):
  // 「안만들기로했음」.
  "media/media_viewer_tab_host.dart | _key('register-asset-button')":
      Why.declined,
  "media/media_viewer_tab_host.dart | _key('swap-button')": Why.declined,
  // 🗣️I-40-Q5 (유저 2026-10-09, a row per recent project — 「몇 번째 줄」
  // or 「그 파일」?): 「주지 않는다」. The row above it only opens that list.
  "menu/editor_top_strip.dart | 'menu-recent-\${entry.path}'": Why.declined,
  "menu/editor_top_strip.dart | 'menu-recent-projects'": Why.aSecondLevel,
  // The open projects that have no tab of their own on the strip: which of
  // them is on screen, one out of the list, as the conte's timelines are.
  // Its ✕ is the row's own command, as a tab's is.
  "menu/editor_top_strip.dart | 'project-tab-overflow-\$index'": Why.aChoice,
  // 🗣️F-580 (유저 2026-11-10): 「브러시 가져오기 버튼등이 있는 브러시
  // 라이브러리, 단축키로 있을 필요없어보이니 해당 항목 깔끔하게 삭제」 — every
  // row of the library — its ⋯'s, its press menus' and its ＋ — built by its
  // one `_row` (`keyValue`).
  'brush/brush_preset_panel.dart | keyValue': Why.declined,
  // 🗣️I-40-Q6 (유저 2026-10-09, a row per tab that did not fit the strip —
  // a panel's own action already shows it): 「주지 않는다」.
  "panels/editor_panel_tabs.dart | 'panel-tab-overflow-item-\${tab.id}'":
      Why.declined,
  // 🗣️유저 2026-12-31 (card a-cel-holds-layers-of-its-own): 「애초에
  // 레이어패널에서만 보이는 기능임」 — the layers inside a cel are pressed in
  // the layer panel alone, and a key would press them from anywhere: its
  // ＋ and ×, and a layer's own menu.
  "panels/inner_layer_hands.dart | 'layers-inner-add'": Why.declined,
  "panels/inner_layer_hands.dart | 'layers-inner-delete'": Why.declined,
  // What the ＋ opens (F-762), and a cel's own menu (F-765-Q11).
  'panels/inner_layer_hands.dart | keyValue': Why.declined,
  "panels/inner_layer_hands.dart | 'layers-cel-name'": Why.declined,
  "panels/inner_layer_hands.dart | 'layers-cel-copy'": Why.declined,
  "panels/inner_layer_hands.dart | 'layers-cel-delete'": Why.declined,
  "panels/inner_layer_hands.dart | 'inner-layer-rename'": Why.declined,
  "panels/inner_layer_hands.dart | 'inner-layer-duplicate'": Why.declined,
  "panels/inner_layer_hands.dart | 'inner-layer-merge-down'": Why.declined,
  "panels/inner_layer_hands.dart | 'inner-layer-into-folder'": Why.declined,
  "panels/inner_layer_hands.dart | 'inner-folder-dissolve'": Why.declined,
  "panels/inner_layer_hands.dart | 'inner-layer-delete'": Why.declined,
  // … and the ＋'s own list, its presets and the window they are kept in.
  "panels/inner_layer_hands.dart | 'inner-layer-preset-\${preset.id}'":
      Why.declined,
  "panels/inner_layer_hands.dart | 'inner-layer-preset-manage'": Why.declined,
  // The shortcut window's list of presets (I-107): which layout the keys
  // are, one out of the list — `key` is `'shortcut-preset-${preset.id}'`.
  'shortcuts/shortcut_settings_dialog.dart | key': Why.aChoice,
  // The conte legend's list of timelines (I-150): which timeline is open,
  // one out of the list, as the shortcut window's presets are.
  "storyboard/timeline_list.dart | 'timeline-\${timeline.id.value}'":
      Why.aChoice,
  // The timeline legend's list of cuts (I-154): which cut the playhead
  // stands in, one out of the list, as the conte's timelines are.
  "timeline/cut_list.dart | 'cut-list-\${cut.id.value}'": Why.aChoice,
  "timeline/layer_label_controls.dart | 'layer-mark-option-\${option.keySlug}'":
      Why.aChoice,
  "timeline/layer_label_controls.dart | 'layer-mark-option-none'": Why.aChoice,
  // The letter after a lane's last key (the-fx-system-grows-with-its-users)
  // lists how its value goes on: one way out of the list — the app's own and
  // the row it follows, of the cut's.
  "timeline/lane_motion_menu.dart | 'lane-motion-\${motion.name}'":
      Why.aChoice,
  "timeline/lane_motion_menu.dart | 'lane-motion-follow'": Why.aSecondLevel,
  "timeline/lane_motion_menu.dart | 'lane-motion-follow-\$name'": Why.aChoice,
  // ⚠️MY READING of I-40-Q5's answer for one a person kept, as the fx
  // presets' is above, and of Q2's for its other two — a thing's own menu:
  // which lane would a key take?
  "timeline/lane_motion_menu.dart | 'lane-motion-kept-\${preset.id}'":
      Why.declined,
  "timeline/lane_motion_menu.dart | 'lane-motion-text'": Why.declined,
  "timeline/lane_motion_menu.dart | 'lane-motion-presets'": Why.declined,
  // I-188: a frame's press menu lists the comma pill's five one level down —
  // each of them an action; the row over them only opens them.
  "timeline/press_menu.dart | 'press-menu-commas'": Why.aSecondLevel,
  // I-224-Q1 (「리스트안 리스트식으로 ae처럼」): the Fx list's three heads,
  // the picture level's AE categories and the device's plugins — each opens
  // the next level and runs nothing; the rows under them are the actions.
  "timeline/timeline_bar_menus.dart | 'fx-presets'": Why.aSecondLevel,
  "timeline/timeline_bar_menus.dart | 'fx-of-sound'": Why.aSecondLevel,
  "timeline/timeline_bar_menus.dart | 'fx-of-picture'": Why.aSecondLevel,
  "timeline/timeline_bar_menus.dart | 'fx-settings'": Why.aSecondLevel,
  "timeline/timeline_bar_menus.dart | 'fx-category-\${category.name}'":
      Why.aSecondLevel,
  "timeline/timeline_bar_menus.dart | 'fx-plugins-of-device'":
      Why.aSecondLevel,
  // ⚠️MY READING of I-40-Q5's answer, as the plugins' above: a row per
  // preset this device keeps (I-224) is a row per recent project — 「몇 번째
  // 줄」 or 「그 프리셋」?
  "timeline/timeline_bar_menus.dart | 'add-fx-preset-\${preset.id}'":
      Why.declined,
  // ⚠️MY READING of I-40-Q2's answer, as the palettes' above: a marker's
  // menu (I-202) is a thing's own menu as a file's ⋮ is — which marker
  // would a key take?
  "timeline/press_menu.dart | 'press-menu-marker-edit'": Why.declined,
  "timeline/press_menu.dart | 'press-menu-marker-delete'": Why.declined,
  // …and a ruler's (F-670), pressed where no marker stands: it makes one
  // there, as the marker's rows act on the one pressed. Its words are
  // `rulerMarkerEdit`'s, whose key opens the marker at the playhead.
  "timeline/press_menu.dart | 'press-menu-ruler-add-marker'": Why.declined,
  // I-188-Q5 (「셋 다 넣는다」): the shared pill's 색 편집 ▸ in a press menu
  // — it opens the colour edit list one level down and runs nothing (I-8-Q3
  // · Q4), as the bar's own head does.
  "timeline/timeline_pill_buttons.dart | 'shared-colour-edit-button'":
      Why.aSecondLevel,
  // 유저 2026-12-24 (I-228-Q1): the layer ＋ opens the kinds and adds none
  // itself — each kind under it is the action.
  'timeline/timeline_pill_buttons.dart | '
          "'timeline-toolbar-add-layer-button'":
      Why.aSecondLevel,
  // I-186: the colour the marker button puts down, under its caret — one of
  // the ruler markers' six; the button itself is the action.
  "timeline/timeline_pill_buttons.dart | 'block-marker-color-\${color.name}'":
      Why.aChoice,
  // a-row-shows-in-one-colour: the two colours at the layer colour row's ▸
  // end, each a value its window picks; the row itself is the action.
  // ⚠️MY READING of I-40-Q2's answer for the pair kept as the default, as a
  // palette's is above — and of Q5's for a row per preset this device keeps,
  // as the fx presets' is.
  "timeline/layer_color_rows.dart | 'layer-color-\${ofThePair.name}'":
      Why.aChoice,
  "timeline/layer_color_rows.dart | 'layer-color-keep-as-default'":
      Why.declined,
  "timeline/layer_color_rows.dart | 'layer-color-preset-\${preset.id}'":
      Why.declined,
  // Every stage opens its labels — 用紙 too since F-578.
  "timeline/layer_label_controls.dart | 'layer-mark-stage-\${process.jsonValue}'":
      Why.aSecondLevel,
  "timeline/timeline_row_edit_chrome.dart | 'run-edge-mode-hold'": Why.aChoice,
  "timeline/timeline_row_edit_chrome.dart | 'run-edge-mode-none'": Why.aChoice,
  "timeline/timeline_row_edit_chrome.dart | 'run-edge-mode-repeat'":
      Why.aChoice,
  "timeline/timeline_row_edit_chrome.dart | 'run-edge-mode-repeat-selection'":
      Why.aChoice,
  // 🗣️the-shortcut-window-reads-like-the-pros (유저 2026-12-13): 「색솔로
  // 테이크솔로 종류솔로 표시중 전레이어 이거 그냥 싹 다 삭제. 필요없음」 —
  // the layer header's colour, take and kind solos, and its blend column's
  // sweep over every displayed layer.
  "timeline/timeline_legend_menus.dart | 'legend-filter-mark-\${mark.keySlug}'":
      Why.declined,
  "timeline/timeline_legend_menus.dart | 'legend-filter-take-\$take'":
      Why.declined,
  "timeline/timeline_legend_menus.dart | 'legend-filter-kind-\${kind.name}'":
      Why.declined,
  "timeline/timeline_legend_menus.dart | 'legend-blend-\${mode.name}'":
      Why.declined,
};

void main() {
  final rows = menuRowsUnder('lib/src/ui');

  // The instrument before what it measures: a scan that counted a comment
  // as a row would ask the ledger for a line nothing can give, and one that
  // missed a row would call the ledger whole.
  test('the scan: a row is a CALL — not the class saying what a row takes, '
      'a comment, a switch asking what a row has, or a longer-named '
      'widget', () {
    final folder = Directory.systemTemp.createTempSync('menu-rows');
    deleteAfterSessionEnds(folder);
    File('${folder.path}/menu.dart').writeAsStringSync('''
class PanelFlyoutItem {
  const PanelFlyoutItem({this.keyValue});
}
final a = PanelFlyoutItem(keyValue: 'named', shortcuts: const ['x']);
final b = PanelFlyoutItem(
  keyValue: 'silent-\${f(1, 2)}',
  label: g(3, 4),
);
// PanelFlyoutItem(keyValue: 'in a comment')
final c = switch (e) {
  PanelFlyoutItem(:final keyValue) => keyValue,
  _ => null,
};
final d = NotAPanelFlyoutItem(keyValue: 'another widget');
final first = PanelFlyoutItem(label: 'keyless');
final second = PanelFlyoutItem(label: 'keyless too');
''');

    final found = menuRowsUnder(folder.path);

    expect(found.named, {"menu.dart | 'named'"});
    expect(found.silent, {
      "menu.dart | 'silent-\${f(1, 2)}'",
      'menu.dart | keyless row 1',
      'menu.dart | keyless row 2',
    });
  });

  test('⛔premise: the scan reaches the menus — the rows that are actions '
      'and the ones that are not', () {
    expect(
      rows.named,
      contains("cut_command_group.dart | 'cut-staff-button'"),
    );
    expect(
      rows.named,
      contains(
        'timeline/timeline_bar_menus.dart | '
        "'add-layer-kind-\${_addLayerKeySuffix(kind)}'",
      ),
    );
    expect(rows.silent, contains("cut_command_group.dart | 'cut-mark-button'"));
    expect(rows.named.intersection(rows.silent), isEmpty);
  });

  test('🚨a row that names no action is in the ledger, with why', () {
    expect(
      rows.silent.difference(ledger.keys.toSet()),
      isEmpty,
      reason:
          'a new menu row: give it its action (`shortcuts:` — I-40), or '
          'write here why it is none',
    );
  });

  test('⛔and the ledger holds no row that is gone, or is an action by '
      'now', () {
    expect(
      ledger.keys.toSet().difference(rows.silent),
      isEmpty,
      reason: 'take the line out — the list of what is owed only shrinks',
    );
  });
}
