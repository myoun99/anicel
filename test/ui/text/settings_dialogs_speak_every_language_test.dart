import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import '../../helpers/dart_sources.dart';

/// 🚨F-37 — the settings dialogs do not hardcode English.
///
/// 유저 2026-08-28: 「로컬라이즈 잔여 — **특히 환경설정 저장 쪽**」. The save
/// section had four: `Every`, `Default` twice, and `Empty now` — and
/// `autosaveDefault` was already sitting in the table, **translated into
/// all five languages and read by nobody**. A key nothing uses is the same
/// bug as a key that does not exist, and harder to see. (🪦It became that
/// again on 2026-09-08 when the recordings-folder row went, and was
/// deleted in five languages with the row.)
///
/// 🚨THE INSTRUMENT WAS THE HOLE (2026-08-31). This scanned `Text('…')` and
/// nothing else, so it went green while the autosave section's six section
/// headings shouted `label: 'Autosave'` at a Japanese user — and
/// `autosaveTitle` sat in the table, translated five ways, read by nobody,
/// **the exact bug the paragraph above was written about, surviving the
/// test written to stop it.** 유저 caught it by eye: 「Autosave가 아니라
/// 그부분도 자동저장이라고 번역」.
///
/// So the scan follows the STRING TO THE SCREEN, not one widget's name: a
/// `Text(…)` and every argument that a widget renders — `label`, `help`,
/// `title`, `tooltip`, `hintText`, `message`, `labelText`, `semanticLabel`,
/// `fieldLabel`, `confirmLabel`, `actionLabel`, `placeholder`, `emptyError`.
/// ⚠️It reads the file WHOLE rather than line by line, because `help:` and
/// its string sit on different lines and a per-line scan cannot see across
/// the break — which is how six of them hid.
///
/// ⛔SCOPED TO THE DIALOGS, and the number says why. A scan of the whole of
/// `lib/src/ui` on 2026-08-31 found **205** hardcoded strings — 39 in the
/// shortcut registry, 21 in the import dialog, 19 in the top strip. Those
/// are real and they are the rest of F-37; turning them all red today would
/// make this a wall rather than a ratchet, and the user's emphasis was the
/// settings.
void main() {
  /// Literals that are the SAME in every language, so a key would buy
  /// nothing but indirection.
  ///
  /// ⛔Each is a symbol or a unit, not a word. If a translator would ever
  /// change it, it does not belong here.
  const universal = <String>{
    'ms', // the unit, written 'ms' in every language this app ships
    // 유저 2026-08-31: 「즉 **업계 용어부분쪽 관련 말고는** 다 번역」. Each
    // of these is an abbreviation an animator reads the same in any
    // language, and a translator asked to render them would be guessing.
    'AA', // anti-aliasing, on the resample toggle
    'RGB',
    'SE',
    'Wintab',
    // 현장 용어, and the code already said so where it lives: the Fx button
    // carries 「Untranslated on purpose — 현장 용어 stays in the original」.
    'fx',
    'Fx',
    'N', // the comma count button, a number in every language
    'X',
    'Y', // the transform axes
    'V', // the storyboard's V column, a sheet letter
    // The HSV bars' channels (F-684), as RGB is: hue and saturation (and V
    // above) read the same in any language.
    'H',
    'S',
    // The export window's Cels list, in the user's own marks (2026-10-06):
    // 「거기에 CAM버튼도 넣자」 — the camera row, as a sheet writes it — and
    // 「블록에 디렉션적용시 빨간점말고 D라는 텍스트가 더 맞을듯」.
    'CAM',
    'D',
  };

  /// Every shape in which a literal reaches the screen from these files.
  ///
  /// ⚠️`[^'$]` keeps interpolations out: `'${size.width}×${size.height}'`
  /// is arithmetic wearing quotes, not a sentence anyone translates.
  final onScreen = <RegExp>[
    RegExp(r"""Text\(\s*(?:const\s+)?'([^'$]*)'"""),
    // ⚠️AND IT GREW AGAIN (tool-settings-panel-tidy, 2026-10-10): a tool
    // settings group is HANDED its words, unnamed, and the brush panel's
    // seven — 「Ink」, 「Brush tip」, … — read English in every language
    // under a scan that never matched them.
    RegExp(r"""ToolSettingsGroupHeader\(\s*'([^'$]*)'"""),
    RegExp(
      '''(?:label|help|title|tooltip|hintText|message|labelText'''
      '''|semanticLabel|fieldLabel|confirmLabel|actionLabel'''
      // ⚠️THE LIST GREW ONCE ALREADY, and the miss was silent. The brush
      // preset panel names its dialogs through `fieldLabel:` and
      // `confirmLabel:`, so eight strings sat outside a scan that had read
      // the file — 218 where the truth was 226. ★When a widget invents a
      // new way to be handed a word, this list is what has to learn it.
      r"""|placeholder|emptyError):\s*(?:const\s+)?'([^'$]*)'""",
    ),
  ];

  test('a settings dialog reads its words from AppStrings', () {
    final hasLetter = RegExp('[A-Za-z]');
    final offenders = <String>[];
    for (final file in dartFilesUnder('lib/src/ui/dialogs')) {
      final path = file.path.replaceAll(r'\', '/');
      final relative = path.substring(path.indexOf('lib/'));
      final source = file.readAsStringSync();
      for (final pattern in onScreen) {
        for (final match in pattern.allMatches(source)) {
          final text = match.group(1)!;
          // A '×' or a bare number is not English — it is punctuation, and
          // it reads the same to everyone.
          if (!hasLetter.hasMatch(text) || universal.contains(text)) {
            continue;
          }
          final line =
              '\n'.allMatches(source.substring(0, match.start)).length + 1;
          offenders.add('$relative:$line  "$text"');
        }
      }
    }
    // ⚠️A scan that finds nothing because its regex broke would pass this
    // test silently. The corpus is known to contain translated calls, so
    // prove the reader reached the files at all.
    expect(
      File(
        'lib/src/ui/dialogs/autosave_settings_section.dart',
      ).readAsStringSync(),
      contains('AppText.strings.autosaveTitle'),
      reason: 'the scanned corpus is not what this test thinks it is',
    );
    expect(
      offenders,
      isEmpty,
      reason:
          'add a key to AppStrings (all five languages) and read it here — '
          'a dialog that speaks English to a Japanese user is the one place '
          'the fallback table cannot help, because nothing is missing',
    );
  });

  /// 🚨THE REST OF F-37, COUNTED — and the number only goes down.
  ///
  /// The scan above is a WALL: `lib/src/ui/dialogs` is clean and must stay
  /// clean. Everywhere else is still 200-odd strings, and a wall there would
  /// be a wall rather than a ratchet — nobody could add a panel.
  ///
  /// ⛔A count is a weak instrument and it is chosen on purpose, because the
  /// alternative was worse: a hand-kept list of 「files that are clean now」
  /// goes stale the moment a file is split or renamed, and this repo has
  /// already retired one of those (`every_button_claims_its_press_test` says
  /// so in its own words). A number cannot be renamed.
  ///
  /// ⚠️IT ONLY CATCHES THE DIRECTION. Adding one English literal while
  /// translating another leaves the total unmoved and passes. What it does
  /// catch is the thing that actually happens: a new panel arriving with a
  /// dozen literals, months after anyone remembers F-37 exists.
  ///
  /// ⚠️AND IT COUNTS SOME CORRECT LINES AS DEBT. The shortcut registry and
  /// the menu bar are `const`, so their ENGLISH lives at the call site by
  /// contract and the other languages are keyed by id — 42 lines this scan
  /// reads as untranslated are the English row itself. The number is a
  /// CEILING, not a debt figure; the contract those files really owe is in
  /// `every_action_has_a_word_in_every_language_test`, which asks the
  /// question a count cannot: 「is every id answered」.
  ///
  /// 🚨AND THE NUMBER COMES FROM THIS TEST, NEVER FROM A SIBLING SCRIPT.
  /// I set it once from a scratch counter that scanned the same corpus with
  /// the same regexes — and was six too high, because its `ui/debug/`
  /// exclusion had a broken escape. Six English strings could have come back
  /// and this would have stayed green. ★Run it, read the count out of the
  /// failure, put THAT in.
  ///
  /// ★WHEN YOU TRANSLATE SOMETHING, LOWER THIS NUMBER. That is the ratchet.
  ///
  /// 86 (I-15, 2026-09-11): the English row of the held 「이동」 shortcut
  /// (`canvas-pan-hold`), the registry contract above; its other four
  /// languages are keyed by id.
  ///
  /// 94 (I-19, 2026-09-13): the English rows of eleven new registry actions
  /// (cut, copy, both pastes, delete, clear pixels, save, save as, solo, zoom
  /// in and out) — the same contract — less what the buttons and menu items
  /// that now read those names stopped hardcoding.
  ///
  /// 102 (I-19, 2026-09-13, the tools): every rail tool and tile became an
  /// action and the colour edit's other three verbs joined Clear Pixels —
  /// twelve English rows by the same contract, less the four retired with
  /// M, L, V and the old Ctrl+T. The shape tiles add none: their names are
  /// composed from words the tables already hold.
  /// 95 (F-124, 2026-09-16, the export window): the file bar's words, the
  /// render queue's header and job states, the cut grid's All and the format
  /// availability's two reasons went into the tables. ⚠️Most of that window's
  /// English never showed here at all — it lives in interpolations and
  /// ternaries this scan cannot see (「Exported 2 frames.」), which is why
  /// seven is all a 84-string round moves the number.
  /// 92 (F-37, 2026-09-15, the lanes — 유저 F-37-Q1: 「전부 번역 — 레인
  /// 이름도 한국어로」): the Transform, Name Tag and Audio lane headers
  /// stopped hardcoding their names and read the tables like every other
  /// lane. `tlTransformGroup` and `tlNameTagGroup` had been tabled in five
  /// languages and read by nobody, which is why a round that tables the
  /// lane vocabulary moves this number by three.
  ///
  /// 88 (empty-state-law, 2026-09-16 — 유저 empty-state-law-Q1: 「공용 위젯
  /// 하나 + 짧은 한 줄」): the render queue, the presets and the media pool
  /// stopped hardcoding the line they show when they are empty, and the
  /// prompt widget they each wrote one of went with them.
  ///
  /// 86 (F-124, 2026-09-17, the sheet's toggles and the shortcut window):
  /// the timesheet pill's three toggle pairs read the tables now, and the
  /// shortcut window's Close and None read `commonClose` and `commonNone`,
  /// which were already tabled in five languages and read by nobody here.
  /// ⚠️Only TWO of those eight strings ever showed in this count: the six
  /// on the sheet are the two arms of a ternary (`tooltip: on ? 'A' : 'B'`),
  /// and the scan reads the first literal after the colon or nothing at
  /// all. ★So the number is not the debt — it never was, and a round that
  /// moves it by two can still be the round that translated eight.
  /// 87 (F-146 ①, 2026-09-18): the panel switchboard and the three layout
  /// choices moved inside a new 「패널」 row, and that row's English label is
  /// the menu bar's call-site contract above — `menuAction.window-panels` is
  /// answered in the other four languages, and
  /// `every_menu_entry_speaks_every_language_test` is what asks whether it
  /// is. ⚠️Same shape as I-15's entry: the count went UP by a line that was
  /// translated the moment it was written.
  ///
  /// 88 (I-18 · I-55 · the arrows, 2026-10-01): the English rows of the
  /// registry actions those rounds added — Auto Name, Copy Pixels, Paste
  /// Pixels Above and Below, Whole Picture Cut, and the arrows' Previous and
  /// Next Block and Layer Up and Down — each answered in the other four
  /// languages by id, less the eight rows the arrows retired. I-15's shape
  /// again: one more line, translated the moment it was written.
  ///
  /// 90 (F-261, 2026-10-02): the English rows of two new registry actions,
  /// Edit and To Start — the shared pill's Edit and the sill's 「처음으로」,
  /// which wore table strings until they became actions with keys. Each is
  /// answered in the other four languages by id; the same shape again.
  ///
  /// 91 (R9-rest, 2026-10-06): the English row of the text tool's registry
  /// action, Text Tool — answered in the other four languages by id
  /// (`shortcutAction.tool-text`). The same shape once more.
  ///
  /// 92 (I-45's key, 2026-10-07): the English row of the shared pill's Make
  /// independent — the button wore a table string until it became an action
  /// a key can be put on, and is answered in the other four languages by id
  /// (`shortcutAction.edit-unlink`). The same shape.
  ///
  /// 93 (I-63 ③, 2026-10-07): the English row of the layer pill's Add Layer
  /// — its ＋ became an action beside Add Frame (which only changed its
  /// words, New Drawing before), answered in the other four languages by id
  /// (`shortcutAction.layer-add`). The same shape.
  ///
  /// 📒Ledger entry 2026-10-07, **95** (93 + 2 — I-40, the top strip's menu
  /// rows): seventeen rows of the project and settings menus became actions.
  /// Fifteen of them had their English at the call site, counted there, and
  /// carry it in the registry now — no change. The other two (새 프로젝트 ·
  /// 실패본 백업) were worded through getters with an English ROW, which is
  /// the registry's label now: the row left the table and the count sees a
  /// literal. All seventeen are answered in the other four languages by id,
  /// with the words their menu rows already had.
  ///
  /// 96 (I-69, 2026-10-08): the English row of the shape tool's registry
  /// action, Shape Tool — answered in the other four languages by id
  /// (`shortcutAction.tool-shape`). Its tiles add none: they are generated
  /// (`_shapeTileActions`) and their label is composed from the table. The
  /// text tool's shape (91).
  ///
  /// 📒Ledger entry 2026-10-08, **118** (96 + 22 — I-40, the timeline bar's
  /// menu rows): the cut pill's twelve rows, the layer pill's eight, the
  /// frame pill's one and its auto-frame switch became actions. None was a
  /// literal this scan reads: sixteen were worded through a getter with an
  /// English ROW in the table, five through `menuLabel(id, '…')` or the
  /// window's title, and the thumbnail switch as a ternary of two literals.
  /// The registry's label is each one's English now, so the count sees
  /// twenty-two literals it did not see. All are answered in the other four
  /// languages by id with the words they already had — but 「Pin thumbnail
  /// frame」, which was English in EVERY language and has its four
  /// translations as of this round. ★The debt went DOWN (that switch, and
  /// its 「Unpin」 twin) while the number went up by twenty-two: the number
  /// is where English is written, not how much is owed.
  ///
  /// 122 (117 + 5 — I-40, the view pill and the playback bar, 2026-10-09):
  /// the English rows of five new registry actions — the pill's vertical
  /// flip, straighten, fit and 1:1, and the bar's loop. Their buttons keep
  /// the words they wore; each action is answered in the other four
  /// languages by id. The ceiling had one line of slack (117) when it came.
  ///
  /// 126 (I-40, the timeline bar, 2026-10-09): the English rows of four new
  /// registry actions — the timeline zoom's − and +, the ⇄ X-sheet and the
  /// camera view — each answered in the other four languages by id. ★The
  /// bar's six English tooltips the round translated (「Zoom In」, 「Show
  /// X-sheet」, 「Camera view (on)」 and their twins) were never in this
  /// count: each was one arm of a ternary, which the scan does not read.
  ///
  /// 127 (I-40, the region's fold, 2026-10-09): the English row of one new
  /// registry action, the floating region's fold chevron — answered in the
  /// other four languages by id. The chevron keeps its own two words.
  ///
  /// 129 (126 + 3 — I-40, the panels' buttons, 2026-10-09): the English
  /// rows of three new registry actions — the guide list's two ＋ and the
  /// timesheet's notation ⇄ data switch — each answered in the other four
  /// languages by id. The round's other three (Delete text, Import…, Sheet
  /// format…) are composed from the table and add none. The ceiling stood
  /// one above the count (126) when it came.
  ///
  /// 130 (I-88, the turn key, 2026-10-10): the English row of one new
  /// registry action, 「Rotate (hold)」 — answered in the other four
  /// languages by id. The ceiling stood at the count (129) when it came.
  ///
  /// 131 (I-90, 2026-10-10): the English row of one new registry action,
  /// 「Cut Pixels」 — 색 편집's 픽셀 잘라내기, answered in the other four
  /// languages by id (`shortcutAction.edit-cut-pixels`). The cut tool's
  /// 「원본 삭제」 is worded through the table and adds none.
  ///
  /// 135 (I-40, the tool settings' buttons, 2026-10-11): the English rows
  /// of four new registry actions — the transform's two flips and its
  /// reset, and the stamp's reset — each answered in the other four
  /// languages by id (`shortcutAction.transform-reset` …). The round's
  /// other five (Invert Selection, Paste at original position, Register as
  /// Tip…, Add vanishing point, Rasterize) are composed from the table and
  /// add none. The ceiling stood at the count (131) when it came.
  ///
  /// 136 (I-103, the window's full screen, 2026-10-16): the English row of
  /// one new registry action, 「Full screen」 — answered in the other four
  /// languages by id (`shortcutAction.window-full-screen`). The ceiling
  /// stood at the count (135) when it came.
  ///
  /// 137 (I-58, the ● every n koma, 2026-10-19): the English row of one new
  /// registry action, 「Auto-add In-between Marks」 — answered in the other
  /// four languages by id (`shortcutAction.frame-mark-every`). The round's
  /// renamed verbs (New …, Clear, In-between Mark) are rows that stood and
  /// add none. The ceiling stood at the count (136) when it came.
  ///
  /// 138 (I-13, 2치화, 2026-10-22): the English row of one new registry
  /// action, 「Binarize」 — the colour edit list's row under 픽셀 비우기,
  /// answered in the other four languages by id
  /// (`shortcutAction.edit-binarize`). The ceiling stood at the count (137)
  /// when it came.
  ///
  /// 139 (I-34, the brush's values on the canvas, 2026-10-18): the English
  /// row of one new registry action, 「Brush values on the top strip」 —
  /// answered in the other four languages by id
  /// (`shortcutAction.window-brush-values-on-strip`). The ceiling stood at
  /// the count (138) when it came. ↩️The row is 「Brush bar」 since
  /// 2026-12-24 (`shortcutAction.window-brush-bar`), one for one.
  ///
  /// 140 (I-128, the tool strip's shortcut buttons off, 2026-10-30): the
  /// English row of one new registry action, 「Tools only on the tool
  /// strip」 — answered in the other four languages by id
  /// (`shortcutAction.window-rail-tools-only`). The ceiling stood at the
  /// count (139) when it came.
  ///
  /// 141 (I-149, the brush size's keys, 2026-11-02): the English rows of two
  /// new registry actions, 「Brush Size Up」 and 「Brush Size Down」 —
  /// answered in the other four languages by id
  /// (`shortcutAction.brush-size-up` · `-down`). The ceiling stood one under
  /// the count of them when they came.
  ///
  /// 143 (I-154, the cut and layer renames back on their menus, 2026-11-04):
  /// the English rows of two registry actions, 「Rename cut」 and 「Rename
  /// layer」 — answered in the other four languages by id
  /// (`shortcutAction.cut-rename` · `layer-rename`). The ceiling stood at
  /// the count (141) when they came.
  ///
  /// 145 (I-189, 「파일 열기 ▸」's second level, 2026-12-04): the English
  /// rows of two new registry actions, 「Open from Photo Library」 and
  /// 「Open from Camera」, and of the second level's three rows, 「Files」 ·
  /// 「Photo library」 · 「Camera」 — each answered in the other four
  /// languages by id (`shortcutAction.file-open-photos` · `-camera`,
  /// `menuAction.file-open` · `-photos` · `-camera`). The ceiling stood at
  /// 143 when they came.
  ///
  /// 146 (I-186, the block marker, 2026-12-05): the English row of one new
  /// registry action, 「Block Marker」 — answered in the other four
  /// languages by id (`shortcutAction.frame-block-marker`). The ceiling
  /// stood at the count (145) when it came.
  ///
  /// 147 (I-206, 앞자리 0 제거, 2026-12-09): the English row of one new
  /// registry action, 「Strip Leading Zeros」 — answered in the other four
  /// languages by id (`shortcutAction.frame-strip-leading-zeros`). The
  /// ceiling stood at the count (146) when it came. Renamed 「Strip Leading
  /// Zeros from Names」 (이름 앞자리 0 제거, 12-10), the same one row.
  ///
  /// 149 (I-227, 컷 프로젝트 분리, 2026-12-16): the English rows of two new
  /// registry actions, 「Split cuts into a new project (all in one)」 and
  /// 「… (one per cut)」 — answered in the other four languages by id
  /// (`shortcutAction.cut-split-into-one-project` ·
  /// `-each-into-a-project`). The ceiling stood at the count (147) when they
  /// came.
  ///
  /// 150 (I-224, 이펙트 프리셋, 2026-12-16): the English row of one new
  /// registry action, 「Manage presets」 — answered in the other four
  /// languages by id (`shortcutAction.effect-presets-manage`). The ceiling
  /// stood at the count (149) when it came.
  ///
  /// 156 (F-714-Q4 a, the tool modifiers as shortcut rows, 2026-12-17): the
  /// English rows of six new registry actions, one a meaning — 「Constrain
  /// (one way · 45° · ratio)」 · 「Add to the selection」 · 「Subtract from
  /// the selection」 · 「Scale from the far corner」 · 「Draw from the
  /// centre」 · 「Grab the text box while typing」 — each answered in the
  /// other four languages by id (`shortcutAction.tool-modifier-*`). The
  /// ceiling stood at the count (150) when they came.
  ///
  /// 158 (a-row-shows-in-one-colour, 2026-12-21): the English rows of two
  /// new registry actions — 「Layer Color」 · 「Manage layer color presets」
  /// — each answered in the other four languages by id
  /// (`shortcutAction.layer-color-*`). The ceiling stood at the count (156)
  /// when they came.
  ///
  /// 157 (「파일 열기 ▸ 클립보드」, 2026-12-20): the English row of one new
  /// registry action, 「Open from Clipboard」, and the second level's
  /// 「Clipboard」 — each answered in the other four languages by id
  /// (`shortcutAction.file-open-clipboard` · `menuAction.`). The ceiling
  /// stood one over the count (155) when they came; on top of the
  /// layer colours' two (158), 160.
  ///
  /// 161 (the-fx-system-grows-with-its-users-Q5, 2026-12-30): the English
  /// row of one new registry action, 「Import from another project」 —
  /// answered in the other languages by id
  /// (`shortcutAction.effects-from-project`). The ceiling stood at the
  /// count (160) when it came.
  ///
  /// 158 (F-761, 2027-01-02): the English rows of two new registry actions —
  /// 「Inner Layer Up」 · 「Inner Layer Down」 — each answered in the other
  /// languages by id (`shortcutAction.inner-layer-*`), and five fewer that
  /// were never words: the names popups are told apart by
  /// ([_aName] — 「brush-tip-picker-popup」), which no screen shows. ⚠️A
  /// screen reader says them, as the window's way out (`barrierLabel`): one
  /// word there is owed by `showAnchoredPopup`, and not one by each.
  const untranslatedElsewhere = 158;

  test('🚨F-37: the rest of lib/src/ui only ever gets more translated', () {
    final hasLetter = RegExp('[A-Za-z]');
    var found = 0;
    final worst = <String, int>{};
    for (final file in dartFilesUnder('lib/src/ui')) {
      final path = file.path.replaceAll(r'\', '/');
      // ⛔The dialogs are the wall above, not part of the count — a number
      // that included them could be paid down by translating elsewhere while
      // a dialog quietly went back to English.
      //
      // ⛔AND `ui/debug/` IS NOT UI: the Input Inspector is one of the
      // `edit-*` menu toggles nobody tabled, and translating a diagnostic
      // would make it read differently depending on who opened it.
      // ↩️The brush smoke screen stood here for the same reason — a
      // developer's harness no route wired — till it went on 2026-11-14
      // (board `the-off-engine-cpu-commit-lives-only-for-tests`).
      //
      // ↩️The TOGGLES are tabled now (유저 2026-09-15,
      // diagnostic-menu-language-Q1: 「메뉴 항목만 번역」): the seven `edit-*`
      // entries speak the program language like every menu entry, and what
      // they open — the overlays under `ui/debug/` — stays English, which is
      // what this exclusion still keeps.
      if (path.contains('/ui/dialogs/') || path.contains('/ui/debug/')) {
        continue;
      }
      final source = file.readAsStringSync();
      final relative = path.substring(path.indexOf('lib/'));
      for (final pattern in onScreen) {
        for (final match in pattern.allMatches(source)) {
          final text = match.group(1)!;
          if (!hasLetter.hasMatch(text) ||
              universal.contains(text) ||
              _aName.hasMatch(text)) {
            continue;
          }
          found += 1;
          worst[relative] = (worst[relative] ?? 0) + 1;
        }
      }
    }
    // ⛔A scan that broke and found nothing would look like a triumph.
    expect(found, greaterThan(0), reason: 'the scan reached no files');
    final top =
        (worst.keys.toList()..sort((a, b) => worst[b]!.compareTo(worst[a]!)))
            .take(5)
            .map((k) => '$k ${worst[k]}')
            .join(' · ');
    expect(
      found,
      lessThanOrEqualTo(untranslatedElsewhere),
      reason:
          'F-37: $found hardcoded strings outside the dialogs, was '
          '$untranslatedElsewhere. Worst: $top',
    );
    expect(
      found,
      greaterThanOrEqualTo(untranslatedElsewhere - 12),
      reason:
          'the count fell to $found — lower `untranslatedElsewhere` to $found '
          'so the ground you just took cannot be given back',
    );
  });
}

/// A name things are told apart by, as a key is, and no word on a screen: small
/// letters joined by hyphens, the whole of it.
final RegExp _aName = RegExp(r'^[a-z]+(?:-[a-z]+)+$');
