import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/app_input_settings.dart' show AppInput;
import '../../models/attached_mode.dart';
import '../../models/attached_placement.dart';
import '../../models/layer_effect.dart';
import '../../models/layer_kind.dart';
import '../../models/pixel_clipboard_verb.dart';
import '../../models/pixel_verb_settings.dart';
import '../../models/sound_preset.dart';
import '../../services/cel_pixel_overwrite.dart' show CelPixelVerb;
import '../../services/command.dart' show PressedStep;
import '../brush/tool_glyph.dart' show FillGlyph, FillGlyphIcon;
import '../cut_command_group.dart';
import '../dialogs/app_progress_dialog.dart' show AppWaitWindow;
import '../dialogs/behind_the_wait_window.dart';
import '../editor_session_manager.dart';
import '../session/effects_and_fx.dart' show EffectChainHolder;
import '../shortcuts/editor_action_registry.dart';
import '../shortcuts/editor_shortcut_scope.dart';
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart' show SoundPresetWords;
import '../widgets/boolean_dot.dart' show BooleanDotButton;
import '../widgets/field_slider.dart';
import '../widgets/icon_button_box.dart' show AppIconButtonSize;
import '../widgets/panel_flyout.dart';
import 'layer_label_controls.dart' show layerKindDisplayName, layerKindIcon;
import 'layer_name_commands.dart' show renameActiveLayerWithDialog;
import 'toolbar_panel_context.dart';

/// The frame pill's standing switch, pressed — 「빈 칸에 그리면 프레임 자동
/// 생성」 on or off, through the setting's own door, which writes it down
/// (F-191). The button's press and its key's (I-40): one sentence, so the
/// two cannot come to flip different things.
void toggleAutoCreateFrameOnDraw(EditorSessionManager session) {
  final input = AppInput.settings.value;
  session.setInputSettings(
    input.copyWith(autoCreateFrameOnDraw: !input.autoCreateFrameOnDraw),
  );
}

/// The timeline bar's menus as they open, for ONE panel: the layer pill's
/// two, the frame pill's, the shared pill's colour edit list and the
/// effects' here, and with the cut pill's ([cutMenuEntries]) every row of
/// the bar ([rows]).
///
/// 🗣️I-40 (유저 2026-09-18): 「버튼 전수감사해서 숏컷리스트에 등록. 타임라인
/// 버튼같은거나 … 뭐든 모든 버튼」. ★A KEY AND ITS MENU ROW ARE ONE PRESS
/// ([pressFlyoutRow]): the pills show these lists and the shell presses a
/// row of them by its action, on the panel being worked in — the same
/// builder for both, so a key cannot act where its row is dim, and a row
/// given its action's name is reachable by key with nothing more written.
///
/// ↩️The builders were private methods of the toolbar widget, which only a
/// mounted bar could ask; they are the same lines, moved. The colour edit
/// list's rows were actions before any of the others (2026-09-13) and the
/// shell ran their verbs on a road of its own; they are pressed as rows now
/// like the rest — the third list on the one rule.
class TimelineBarMenus {
  const TimelineBarMenus({required this.session, required this.panel});

  final EditorSessionManager session;

  /// B8 — WHICH PANEL is asking: every row's gate and verb is that panel's.
  final ToolbarPanelContext panel;

  /// Every row of the bar's menus as they would open right now
  /// ([flyoutRowsOf]) — the cut pill's one, then the layer pill's two, the
  /// frame pill's, the shared pill's colour edit list and the effects'.
  /// [context] is where a row's window opens.
  List<PanelFlyoutItem> rows(BuildContext context) => flyoutRowsOf([
    ...cutMenuEntries(context, session),
    ...layer(context),
    ...addLayer(),
    ...frame(),
    ...colourEdit(context),
    ...effects(),
  ]).toList();

  /// The key suffix each kind's Add entry has always used — spelled out
  /// rather than derived from `kind.name`, so a rename of the enum cannot
  /// silently move a widget key the tests aim at.
  static String _addLayerKeySuffix(LayerKind kind) => switch (kind) {
    LayerKind.animation => 'animation',
    LayerKind.storyboard => 'storyboard',
    LayerKind.image => 'image',
    LayerKind.se => 'se',
    LayerKind.instruction => 'instruction',
    LayerKind.adjustment => 'adjustment',
    LayerKind.folder => 'folder',
    LayerKind.camera => 'camera',
    LayerKind.transition => 'transition',
  };

  /// The band over the layer pill's ＋ — every kind it can add.
  List<PanelFlyoutEntry> addLayer() {
    return [
      PanelFlyoutHeader(editorActionLabel(EditorActionIds.layerAdd)),
      // Which kinds, and why no 「현재 선택한 레이어와 같은 종류」 entry: at
      // the list ([addLayerKinds]) — its rows and their actions are both
      // made from it.
      //
      // ★EVERY entry wears its kind's own icon, and they come from
      // [layerKindIcon] rather than being chosen here (유저: 「레이어 생성,
      // 아이콘이 있고없고 그러는데, 다 아이콘 앞에 붙임」). Three of these
      // used to carry a hand-picked glyph and the rest carried none — which
      // is how the list came to disagree with the rail it creates rows for.
      // One table, so the menu and the row can never show different pictures
      // of the same noun.
      for (final kind in addLayerKinds)
        PanelFlyoutItem(
          keyValue: 'add-layer-kind-${_addLayerKeySuffix(kind)}',
          // The kind's ONE name ([layerKindDisplayName]) — the rail's and
          // the kind flyout's. ↩️This menu kept a switch of its own over the
          // same table, which answered the same until a kind was added.
          // The row's ACTION is named over it: 「레이어 추가: 애니메이션」.
          label: layerKindDisplayName(kind),
          shortcuts: [addLayerKindActionId(kind)],
          icon: layerKindIcon(kind),
          // R9 #7: one storyboard row per cut — the entry greys out once the
          // cut has it, instead of accepting the tap and doing nothing.
          // B8: and the PANEL answers first — on the storyboard only the S
          // row is this rail's to add, so the cut-scoped kinds grey out.
          enabled: panel.canAddLayerOfKind(kind),
          onSelected: () => panel.addLayerOfKind(kind),
        ),
      // Attach layers (W5, UI-R20 #8 / UI-R21 #3): the same entrance the
      // Layer menu has — own cels riding the base's FX. FREE authors its
      // own timeline; SYNCED mirrors the base's exposures (ghost rows).
      const PanelFlyoutDivider(),
      // ① (유저 확정): the SAME glyph the rail draws on an attached row
      // ([LayerAttachArrowCell]), flipped the same way for the above
      // placement. These used to be `north_east`/`south_east` — a second
      // vocabulary for attachment, so the menu that MAKES the row and the
      // row it makes did not look like the same idea.
      PanelFlyoutItem(
        keyValue: 'add-layer-attach-free-above',
        label: editorActionLabel(EditorActionIds.layerAttachFreeAbove),
        shortcuts: const [EditorActionIds.layerAttachFreeAbove],
        icon: Icons.subdirectory_arrow_right,
        iconFlipY: true,
        enabled: panel.canAddAttachedLayer,
        onSelected: () => panel.addAttachedLayer(
          AttachedPlacement.above,
          mode: AttachedMode.free,
        ),
      ),
      PanelFlyoutItem(
        keyValue: 'add-layer-attach-free-below',
        label: editorActionLabel(EditorActionIds.layerAttachFreeBelow),
        shortcuts: const [EditorActionIds.layerAttachFreeBelow],
        icon: Icons.subdirectory_arrow_right,
        enabled: panel.canAddAttachedLayer,
        onSelected: () => panel.addAttachedLayer(
          AttachedPlacement.below,
          mode: AttachedMode.free,
        ),
      ),
      PanelFlyoutItem(
        keyValue: 'add-layer-attach-above',
        label: editorActionLabel(EditorActionIds.layerAttachSyncedAbove),
        shortcuts: const [EditorActionIds.layerAttachSyncedAbove],
        icon: Icons.subdirectory_arrow_right,
        iconFlipY: true,
        enabled: panel.canAddAttachedLayer,
        onSelected: () =>
            panel.addAttachedLayer(AttachedPlacement.above),
      ),
      PanelFlyoutItem(
        keyValue: 'add-layer-attach-below',
        label: editorActionLabel(EditorActionIds.layerAttachSyncedBelow),
        shortcuts: const [EditorActionIds.layerAttachSyncedBelow],
        icon: Icons.subdirectory_arrow_right,
        enabled: panel.canAddAttachedLayer,
        onSelected: () =>
            panel.addAttachedLayer(AttachedPlacement.below),
      ),
    ];
  }

  /// The EFFECTS button's list (R5 #6): add one of each kind, and take away
  /// the ones this row already carries.
  ///
  /// Adding one changes nothing until a value moves — the work happens in
  /// the row's FX lanes, which is why this is a menu and not a control on
  /// an already crowded row.
  List<PanelFlyoutEntry> effects() {
    // B8: the chain shown and edited here is the CUT's active layer's — the
    // timeline panel's noun, and the storyboard's where a projection row
    // stands on it (I-99) — or the V row's, stood on there
    // ([ToolbarPanelContext.effectChainHolder]). Elsewhere on the storyboard
    // every entry greys out honestly: a lit entry would edit a row that
    // panel is not showing.
    final holder = panel.effectChainHolder;
    // ⛔NO REMOVE ENTRIES (F-87, 유저 2026-09-12: 「fx 헤더 선택범위로 선택한채로
    // 삭제누르면 해당 fx 삭제. 그리고 fx버튼에 있는 해당 fx 삭제버튼은
    // 필요없으니 삭제하고 관련로직 싹 제거」): an effect is removed by a range
    // over its header and the one Delete.
    return [
      // 🗣️audio-fx-grows-like-the-pros Q2 (유저 2026-11-17): 「시안 3 · 시안
      // 1 + 성격 프리셋」 — design 3's presets ([_soundPresetSection]), then
      // design 1's menu: the 音声 section, a rule, the 映像 one. A row takes
      // one section's alone (Q3: 「s행은 그냥 영상fx안붙게? 오디오fx만 기본으로」);
      // the other is dimmed by the gate, never hidden.
      ..._soundPresetSection(session, holder),
      PanelFlyoutHeader(AppText.strings.tlEffectsOfSound),
      for (final kind in effectKindsAddedAlone)
        if (kind.filtersSound) _addEffectItem(session, holder, kind),
      const PanelFlyoutDivider(),
      PanelFlyoutHeader(AppText.strings.tlEffectsOfPicture),
      // ⛔EVERY KIND IS LISTED, ALWAYS; the ones this row cannot take are
      // DIMMED. Same rule the two pixel verbs on the shared pill follow
      // ("Dimmed with nothing to act on, never hidden") — a menu that grew
      // and shrank under the pointer would make the artist look for an
      // entry that is simply not there today.
      for (final kind in effectKindsAddedAlone)
        if (!kind.filtersSound) _addEffectItem(session, holder, kind),
      ..._plugins(holder),
    ];
  }

  /// The plugins this device has installed (I-132), under their own
  /// heading — each added as an effect of it, and deleted off the device
  /// from its row, as the text tool's list keeps this device's fonts. None
  /// of either, heading included, on a device that has none.
  List<PanelFlyoutEntry> _plugins(EffectChainHolder? holder) {
    final installed = session.fxPlugins;
    if (installed.plugins.isEmpty) {
      return const [];
    }
    final canAdd =
        holder != null &&
        session.effectsAndFx.canAddEffect(holder, EffectKind.plugin);
    return [
      const PanelFlyoutDivider(),
      PanelFlyoutHeader(AppText.strings.fxPluginsOfDevice),
      for (final (:description, source: _) in installed.plugins)
        PanelFlyoutItem(
          keyValue: 'add-effect-plugin-${description.id}',
          label: addEffectLabel(description.name, AppText.language),
          icon: Icons.extension_outlined,
          enabled: canAdd,
          onSelected: holder == null
              ? null
              : () => session.effectsAndFx.addEffect(
                  holder,
                  EffectKind.plugin,
                  plugin: description,
                ),
          actions: [
            PanelFlyoutRowAction(
              keyValue: 'add-effect-plugin-${description.id}-delete',
              icon: Icons.delete_outline,
              tooltip: AppText.strings.fxPluginDelete,
              does: PanelFlyoutActionDoes.deletes,
              onPressed: () => unawaited(installed.uninstall(description.id)),
            ),
          ],
        ),
    ];
  }

  /// A track's fixture row takes no row verb from here
  /// ([LayerKind.isTrackFixture]) — selecting the transition row must not
  /// light up rename (↩️it said duplicate, which F-455 moved to the shared
  /// pill).
  ///
  /// The rename row's gate (I-154). ↩️A getter since ① moved rename onto
  /// the pill, whose button and this menu had to answer the same question.
  bool get canEditActiveLayer {
    final active = session.activeLayer;
    return active != null && !active.kind.isTrackFixture;
  }

  /// The layer pill's menu. [context] is where a row's window opens
  /// from — the pill's, or the shell's when a key presses the row.
  List<PanelFlyoutEntry> layer(BuildContext context) {
    // B8: every verb below acts on the CUT's active layer — the timeline
    // panel's noun — so the storyboard's menu greys them all out honestly
    // instead of editing a row that panel is not showing.
    final serves = panel.servesActiveLayerVerbs;
    return [
      // ↩️🗣️I-154 (유저 2026-11-04): 「레이어버튼에도 이름변경 추가. 역시
      // 있는게 나을거같음」 — back at the head of the menu. ① (08-13) had
      // moved it onto the pill (「레이어 알약 밖으로: 레이어 이름변경」), and
      // the pill's button gave way to the shared pill's Edit Instance. The
      // selected rows, or the one stood on (⑨).
      PanelFlyoutItem(
        keyValue: 'timeline-rename-layer-button',
        label: editorActionLabel(EditorActionIds.layerRename),
        shortcuts: const [EditorActionIds.layerRename],
        icon: Icons.drive_file_rename_outline,
        enabled: serves && canEditActiveLayer,
        onSelected: () =>
            unawaited(renameActiveLayerWithDialog(context, session)),
      ),
      // ⛔DUPLICATE IS NOT HERE EITHER (F-455, 유저 2026-10-23: 「공용알약에
      // 복제 버튼 만들고 레이어랑 컷버튼의 레이어복제/컷복제 삭제」). The
      // shared pill's 복제 duplicates the selected rows, as its copy takes
      // them.
      // ⛔COPY AND PASTE ARE NOT HERE, AND NEITHER IS 「링크해서 복제」
      // (I-77, 유저 2026-10-06: 「복사/붙여넣기버튼 레이어도 연결 … 그러고
      // 레이어버튼의 레이어복사/붙여넣기는 필요없으니 삭제」 · 「링크해서
      // 복제도 필요없어지니 삭제」). The shared pill's copy takes the selected
      // rows and its two pastes put them down — independent, or linked.
      // R5 #5: the row-order STEP verbs are gone, session methods and all
      // (user: "단축키로도 남기지마 일단"). The drag is the whole answer
      // now; the one thing the step could reach that a drop cannot — the
      // inside of an EMPTY folder — is the drop mode this round adds
      // instead, where dropping ON a folder row puts the layer in it.
      // 분리 (P3). MAKING an attach is the drag's alone: dropping a row
      // strictly inside a group mounts it, and R5 #15 gave the one case a gap
      // cannot reach — the first rider on a base — its own door, dropping ON
      // the row. The two "위/아래 레이어에 장착" entries that used to stand
      // here were that door before it existed, so R5 deleted them rather than
      // keep a second way to say the same thing.
      //
      // The RELEASE stays: it must not be a one-way door (user 2026-08-07).
      PanelFlyoutItem(
        keyValue: 'timeline-detach-layer-button',
        label: editorActionLabel(EditorActionIds.layerDetach),
        shortcuts: const [EditorActionIds.layerDetach],
        icon: Icons.link_off,
        enabled: serves && session.folders.canDetachRows,
        onSelected: session.folders.detachRows,
      ),
      // R5 #5: IMPORT AUDIO left. The media pool is the one entrance —
      // it links an audio asset onto a frame block, which is the shape the
      // work actually has; this entry offered a second, thinner door.
      const PanelFlyoutDivider(),
      // R5 #6: the EFFECT chain moved out to a button of its own — the
      // effect list is going to be what that button shows, so it stopped
      // being a tail on the layer menu.
      //
      // R5 #14: and the two FOLDER-making commands went with it. "Group
      // into folder" wrapped the active layer; a folder is made from the
      // Add Layer menu now, and holds the rows selected as it is made
      // (🗣️F-563, 유저 2026-11-04: 「레이어 여러개 선택하고 폴더생성누르면
      // 선택한 레이어들 폴더안에 들어가는식으로」 — ↩️it was born EMPTY, to be
      // filled by dropping rows on it). "New attach folder" goes for the
      // same reason — the drag makes those too.
      //
      // ↩️RASTERIZE stood here. 🗣️I-120-Q11 (유저 2026-11-04: 「참조 버튼의
      // 래스터라이즈 버튼은 삭제. 레이어 버튼의 래스터라이즈도 삭제. 그래서
      // 하나만 남기도록」) — the group header's RASTERIZE on the rail is the
      // one entrance, a reference's and an fx's alike.
      // 'SE name tag…' opened a window. R5 #7 put every control it held on
      // the SE row's Name Tag lane group, so the entry would only lead
      // somewhere that changes the same thing a second way.
      // ↩️「링크 해제」 stood here. 🗣️I-25 (유저 2026-09-14): 「레이어 버튼의
      // 링크해제는 필요없어졌으니 삭제」 — the link badge on the row opens the
      // link window, and its button unlinks.
      // ↩️「콘티 레이어」 stood here, toggling the row stood on between
      // animation and storyboard. 🗣️F-613 (유저 2026-11-19): 「레이어버튼의
      // 콘티레이어로 변경은 입구 대체되니 삭제」 — the row's type button turns
      // it between image, animation and conte.
      // R5 #5: the SE and CAMERA section switches left. The legend's own
      // sections cell has shown and hidden both since UI-R7, so this pair
      // was a second door to one setting — and the one further from where
      // the rows are.
      // ⛔The layer DELETE left this menu (유저 2026-08-12: 「밖에 딜리트
      // 레이어있으니 버튼내부에있는 딜리트레이어 삭제」) — and then left the
      // bar entirely, because delete is ONE verb now that asks what is
      // selected. See the shared pill and [EditorSessionManager.deleteSubject].
    ];
  }

  /// The frame pill's menu.
  List<PanelFlyoutEntry> frame() {
    return [
      // ⛔EDIT INSTANCE IS NOT HERE — ① moved it onto the frame pill (유저
      // 확정: 「프레임 알약 밖으로: 딜리트 · Edit Instance」). The delete half
      // of that sentence went further, to the shared pill, but ⑰ sent it
      // there — 「밖으로」 on its own means out of the menu.
      // ⛔COPY AND THE PASTES ARE NOT HERE — ㉕ put them on the SHARED pill
      // (확정 #11), beside the one delete. They belong to no noun: what they
      // act on is whatever is selected, which is exactly the sentence that
      // pill exists to say.
      // ⛔DELETE IS NOT HERE EITHER (T24, 유저 2026-08-13: 「프레임알약
      // 삭제버튼 … 일단 삭제. 공통버튼에 존재하니까」). It was the last
      // duplicate: the shared pill's one delete falls through to this exact
      // verb when nothing else is selected, so the menu item reached
      // `deleteCellAtCurrentFrame` by a second road under a second gate.
      //
      // ⚠️The ladder is the difference, and it is the confirmed law rather
      // than a loss: with rows selected the one delete deletes ROWS
      // (확정 D2, 컷 > 레이어 > 셀), so deleting just the cell now means
      // clearing the row selection first. That is what "하나의 딜리트"
      // means — the button asks what is selected instead of the reach
      // deciding for it.
      //
      // ⛔THE FRAME'S DUPLICATE PAIR IS GONE (유저 2026-09-01, F-62):
      // 「프레임 버튼 안에 있는 **복제/링크복제 버튼삭제. 쓸일없음.**
      // 잔재도제거」.
      //
      // ⚠️This REVERSES 유저 확정 2026-08-13 (「복제는 현재 액티브인 대상을
      // 상대로 적용하는 것 … 각각 독립복제 / 링크복제」, per noun) and T24's
      // 「남기고 나중에 기능추가할거야」 — kept here rather than deleted
      // silently, because the next reader would otherwise find the old
      // decision and put the pair back.
      //
      // ⚠️`duplicateActiveBlock` STAYS. It is not the button's leftover: the
      // splice tests drive it directly, and F-62's other half (「프레임
      // 복사후 독립붙여넣기시 그림이 복제되지 않는다」) is about the same
      // machinery. A verb with no button is not dead code here — it is the
      // verb the paste path needs.
      // D40: the whole-row select. ⛔NOT gated on servesActiveLayerVerbs —
      // the storyboard half is the point (컷블록도 동일 작동): each panel
      // context resolves its OWN standing row, cut row included.
      PanelFlyoutItem(
        keyValue: 'select-row-span-button',
        label: editorActionLabel(EditorActionIds.frameSelectRowSpan),
        shortcuts: const [EditorActionIds.frameSelectRowSpan],
        icon: Icons.select_all,
        enabled: panel.canSelectRowSpan,
        onSelected: panel.selectRowSpan,
      ),
    ];
  }

  /// The 색 편집 popover: the verbs that work with the colour, then — past
  /// the divider — the ones that work with the pixels, 픽셀 비우기 first and
  /// the clipboard rows under it.
  ///
  /// 🗣️I-90 (유저 2026-10-10): 「픽셀비우기 버튼 위치가 색관련 버튼이랑
  /// 같이있는게 신경쓰임. 아래 픽셀쪽으로 이동. 위치는 해당항목 제일위」 — the
  /// groups are the verbs' own answer ([CelPixelVerb.usesTheColour]), not a
  /// list of rows kept here.
  ///
  /// ↩️NO TOLERANCE KNOB HERE — until I-13-Q4 (유저 2026-10-16: 「색 삭제 ·
  /// 색 유지의 허용차(지금 0 = 색이 똑같을 때만)」 as a knob in the row, the
  /// shape 2치화's cut has). It had been 유저 2026-08-27 (I-8-Q2): 「허용차
  /// 같은 고급설정은 fx의 색 제거 이펙트에서 하라하고 여기서는 간편하게만
  /// 하고싶음」 — the buttons matched the colour exactly, and the graded
  /// version was the Delete Color / Keep Color EFFECT. A knob's 0 is still
  /// that exact match.
  ///
  /// ↩️The four were live whenever the head was — one gate for all of them.
  /// I-55 put a second kind of verb in the list, so the head opens when any
  /// row can run (`canOpenColourEdit`) and each row dims on its own gate:
  /// the four on theirs, the clipboard rows on theirs.
  ///
  /// 🗣️I-55 (유저 2026-10-01): 「색편집버튼에 새 기능으로서 … 픽셀복사/픽셀
  /// 아래 붙여넣기/픽셀 위 붙여넣기」 — after the four, as their own group.
  /// ↩️I-90 opened that group with 픽셀 비우기, and put 픽셀 잘라내기 over
  /// 픽셀 복사 (「복사버튼 위」).
  ///
  /// 🗣️F-551 (유저 2026-11-04): 「색변환이나 색삭제나 그런거」 — every row
  /// runs behind the app's wait window, put up in [context], under the
  /// row's own name — where it lands on more than one block (F-566).
  List<PanelFlyoutEntry> colourEdit(BuildContext context) => [
    PanelFlyoutHeader(AppText.strings.tlSharedColourEdit),
    ...colourEditRows(context),
  ];

  /// [colourEdit] without its heading — the list as a press menu opens it
  /// one level down, beside the row that names it (🗣️I-188-Q2: 「애초에
  /// 항목이름 안띄우도록」 · Q5: 「셋 다 넣는다」).
  List<PanelFlyoutEntry> colourEditRows(BuildContext context) => [
    for (final verb in CelPixelVerb.values)
      if (verb.usesTheColour) _pixelVerbRow(context, verb),
    const PanelFlyoutDivider(),
    for (final verb in CelPixelVerb.values)
      if (!verb.usesTheColour) _pixelVerbRow(context, verb),
    for (final verb in PixelClipboardVerb.values)
      PanelFlyoutItem(
        keyValue: switch (verb) {
          PixelClipboardVerb.cut => 'shared-cut-pixels-button',
          PixelClipboardVerb.copy => 'shared-copy-pixels-button',
          PixelClipboardVerb.pasteAbove => 'shared-paste-pixels-above-button',
          PixelClipboardVerb.pasteBelow => 'shared-paste-pixels-below-button',
        },
        label: editorActionLabel(pixelClipboardActionIdFor(verb)),
        icon: switch (verb) {
          PixelClipboardVerb.cut => Icons.content_cut,
          PixelClipboardVerb.copy => Icons.content_copy,
          PixelClipboardVerb.pasteAbove => Icons.flip_to_front,
          PixelClipboardVerb.pasteBelow => Icons.flip_to_back,
        },
        shortcuts: [pixelClipboardActionIdFor(verb)],
        enabled: session.pixelVerbs.canRunPixelClipboardVerb(verb),
        onSelected: () => _behindTheWaitWindow(
          context,
          pixelClipboardActionIdFor(verb),
          session.pixelVerbs.pixelClipboardVerbStep(verb),
          blocks: session.pixelVerbs.pixelClipboardVerbCels(verb),
        ),
      ),
  ];

  /// [press], a row of the colour edit list, behind the wait window under
  /// [actionId]'s name when it lands on more than one of [blocks] (F-566).
  ///
  /// 🗣️I-164: the list's preview is over once a row is chosen — 「그 색 편집
  /// 앵커창 나가면 사라짐」 — and it goes where the row's step lands, so the
  /// canvas never shows the cels as they were between the two.
  void _behindTheWaitWindow(
    BuildContext context,
    String actionId,
    PressedStep press, {
    required Iterable<Object> blocks,
  }) {
    unawaited(
      takeBehindTheWaitWindow(
        context,
        (
          ahead: press.ahead,
          step: () {
            press.step();
            session.pixelVerbPreview.verb = null;
          },
        ),
        window: AppWaitWindow.working(editorActionLabel(actionId)),
        blocks: blocks,
      ),
    );
  }

  /// One of the overwrite verbs' rows, with the knob its verb runs by.
  PanelFlyoutItem _pixelVerbRow(
    BuildContext context,
    CelPixelVerb verb,
  ) => PanelFlyoutItem(
    keyValue: switch (verb) {
      // The retired buttons' own key strings, kept.
      CelPixelVerb.replaceColour => 'shared-replace-colour-button',
      CelPixelVerb.clearPixels => 'shared-clear-pixels-button',
      CelPixelVerb.binarize => 'shared-binarize-button',
      CelPixelVerb.deleteColour => 'shared-delete-colour-button',
      CelPixelVerb.keepColour => 'shared-keep-colour-button',
    },
    // 🗣️유저 2026-09-13: 「색변환의 픽셀비우기를 백스페이스로 하란건, 그
    // 외 같이있는 버튼들도 다 숏컷 지정가능하게 등록하란거는 앞으로의
    // 규칙이야」 — every verb here is an action, so every row wears its
    // action's name and prints its key.
    label: editorActionLabel(pixelVerbActionIdFor(verb)),
    // 🗣️F-645: the colour convert wears the fill's bucket WITH its bar,
    // pouring left as the fill tool's does.
    glyph: verb == CelPixelVerb.replaceColour
        ? const FillGlyphIcon(FillGlyph.withBar)
        : null,
    icon: switch (verb) {
      CelPixelVerb.replaceColour => null,
      CelPixelVerb.clearPixels => Icons.cleaning_services_outlined,
      CelPixelVerb.binarize => Icons.contrast,
      CelPixelVerb.deleteColour => Icons.format_color_reset,
      CelPixelVerb.keepColour => Icons.colorize_outlined,
    },
    shortcuts: [pixelVerbActionIdFor(verb)],
    enabled: session.pixelVerbs.canRunPixelVerb,
    onSelected: () => _behindTheWaitWindow(
      context,
      pixelVerbActionIdFor(verb),
      session.pixelVerbs.pixelVerbStep(verb),
      blocks: session.pixelVerbs.pixelVerbCellKeys(),
    ),
    // 🗣️I-13: 2치화's cut (09-11) and the colour verbs' reach (Q4 = a), each
    // in its own row — the value the row's command runs with.
    knob: _previewed(verb, switch (verb) {
      CelPixelVerb.binarize => _byteKnob(
        context,
        'shared-binarize-cut',
        lowest: PixelVerbSettings.lowestBinarizeThreshold,
        read: (settings) => settings.binarizeThreshold,
        write: (settings, byte) => settings.copyWith(binarizeThreshold: byte),
      ),
      CelPixelVerb.deleteColour => _byteKnob(
        context,
        'shared-delete-colour-tolerance',
        lowest: 0,
        read: (settings) => settings.deleteColourTolerance,
        write: (settings, byte) =>
            settings.copyWith(deleteColourTolerance: byte),
      ),
      CelPixelVerb.keepColour => _byteKnob(
        context,
        'shared-keep-colour-tolerance',
        lowest: 0,
        read: (settings) => settings.keepColourTolerance,
        write: (settings, byte) => settings.copyWith(keepColourTolerance: byte),
      ),
      CelPixelVerb.replaceColour || CelPixelVerb.clearPixels => null,
    }),
  );

  /// A byte from [lowest] to 255 that a row's verb runs with: the live
  /// value follows the bar as it goes, and the app's settings keep it when
  /// it is let go — a drag is not a disk write per step.
  ///
  /// As short as a byte's bar reads (I-164: 「수치 막대는 최대한
  /// 컴팩트하게」).
  ///
  /// 🗣️F-643 (유저 2026-12-03): 「색삭제 남기기 2치화 이런것도 더블클릭시
  /// 넘버패드 공용창뜨게. 그러면 막대 좀 더 작아도 되니 더 작게」 — a double
  /// click in the bar types its number on the shared pad, so the bar is the
  /// least it is and still writes its number whole ([FieldSlider.narrowestIn]).
  /// ↩️56 until then.
  PanelFlyoutKnob _byteKnob(
    BuildContext context,
    String keyValue, {
    required int lowest,
    required int Function(PixelVerbSettings settings) read,
    required PixelVerbSettings Function(PixelVerbSettings settings, int byte)
    write,
  }) {
    PixelVerbSettings at(double value) =>
        write(PixelVerbSettings.settings.value, value.round());
    FieldSlider bar() => FieldSlider(
      key: ValueKey<String>(keyValue),
      value: read(PixelVerbSettings.settings.value).toDouble(),
      min: lowest.toDouble(),
      max: 255,
      divisions: 255 - lowest,
      typesOnDoubleClick: true,
      onChanged: (value) => PixelVerbSettings.settings.value = at(value),
      onChangeEnd: (value) =>
          session.appSettings.setPixelVerbSettings(at(value)),
    );
    return PanelFlyoutKnob(
      listenable: PixelVerbSettings.settings,
      width: bar().narrowestIn(context),
      builder: (_) => bar(),
    );
  }

  /// [bar], and right of it the ring that shows the canvas as [verb]'s row
  /// would leave it (`PixelVerbPreview`) — null for a row with no number.
  ///
  /// 🗣️I-164 (유저 2026-11-05): 「색변환의 수치 지정해서 하는 버튼들. 삭제나
  /// 남기기나 2치화. 그런거는 프리뷰버튼 두도록 … 그 막대 오른쪽에 두도록.
  /// 누르면 프리뷰로 보임. 프리뷰는 한번에 하나만」 — so the ring rides the
  /// bar, and turning one on turns the other off: a pick-one group.
  PanelFlyoutKnob? _previewed(CelPixelVerb verb, PanelFlyoutKnob? bar) {
    if (bar == null) {
      return null;
    }
    final preview = session.pixelVerbPreview;
    return PanelFlyoutKnob(
      listenable: Listenable.merge([?bar.listenable, preview]),
      width: bar.width + 4 + AppIconButtonSize.bar.maxWidth,
      builder: (context) => Row(
        spacing: 4,
        children: [
          SizedBox(width: bar.width, child: bar.builder(context)),
          BooleanDotButton(
            keyValue: '${pixelVerbActionIdFor(verb)}-preview',
            value: preview.verb == verb,
            inPickOneGroup: true,
            tooltip: AppText.strings.commonPreview,
            onChanged: session.pixelVerbs.canRunPixelVerb
                ? (on) => preview.verb = on ? verb : null
                : null,
          ),
        ],
      ),
    );
  }
}

/// The entry that adds an effect of [kind] to [holder]'s chain on
/// [session] — dimmed where its gate refuses (`EffectsAndFx.canAddEffect`).
PanelFlyoutItem _addEffectItem(
  EditorSessionManager session,
  EffectChainHolder? holder,
  EffectKind kind,
) => PanelFlyoutItem(
  keyValue: 'add-effect-${kind.jsonValue}',
  label: editorActionLabel(addEffectActionId(kind)),
  shortcuts: [addEffectActionId(kind)],
  icon: Icons.auto_fix_high_outlined,
  enabled: holder != null && session.effectsAndFx.canAddEffect(holder, kind),
  onSelected: holder == null
      ? null
      : () => session.effectsAndFx.addEffect(holder, kind),
);

/// Design 3's プリセット, over the 音声 and 映像 sections, as approved
/// (board audio-fx-second-effect-and-presets ②): a sound's character,
/// whose bundle of effects comes onto the row as a paste of them does — a
/// heading, a row a preset, the rule under them.
List<PanelFlyoutEntry> _soundPresetSection(
  EditorSessionManager session,
  EffectChainHolder? holder,
) => [
  PanelFlyoutHeader(AppText.strings.tlEffectPresets),
  for (final preset in SoundPreset.values)
    _addSoundPresetItem(session, holder, preset),
  const PanelFlyoutDivider(),
];

/// The entry that adds [preset]'s effects to [holder]'s chain on [session],
/// as a paste of them does — dimmed where the chain takes none of them
/// (`EffectsAndFx.canAddEffectCopies`). Its row is the preset's name under
/// the プリセット header; its action is named with the column
/// ([soundPresetActionLabel]).
PanelFlyoutItem _addSoundPresetItem(
  EditorSessionManager session,
  EffectChainHolder? holder,
  SoundPreset preset,
) => PanelFlyoutItem(
  keyValue: 'add-sound-preset-${preset.jsonValue}',
  label: preset.labelFor(AppText.language),
  shortcuts: [soundPresetActionId(preset)],
  icon: Icons.auto_fix_high_outlined,
  enabled:
      holder != null &&
      session.effectsAndFx.canAddEffectCopies(holder, preset.effects),
  onSelected: holder == null
      ? null
      : () => session.effectsAndFx.addEffectCopies(
          holder,
          preset.effects,
          description: 'Add the ${preset.label} preset',
        ),
);
