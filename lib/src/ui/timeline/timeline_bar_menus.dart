import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/app_input_settings.dart' show AppInput;
import '../../models/attached_mode.dart';
import '../../models/attached_placement.dart';
import '../../models/fx_preset.dart';
import '../../models/layer_effect.dart';
import '../../models/layer_kind.dart';
import '../../models/app_fx_preset.dart';
import '../camera/camera_path_settings_rows.dart'
    show PathSettingsHand, pathSettingsRows;
import '../cut_command_group.dart';
import '../dialogs/effects_of_a_project_window.dart';
import '../dialogs/fx_preset_window.dart' show showFxPresetWindow;
import '../dialogs/kept_preset_window.dart' show KeptPresetWindow;
import '../editor_session_manager.dart';
import '../session/effects_and_fx.dart' show EffectChainHolder;
import '../shortcuts/editor_action_icons.dart'
    show editorActionGlyph, editorActionIcon;
import '../shortcuts/editor_action_registry.dart';
import '../shortcuts/editor_shortcut_scope.dart';
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart'
    show AppFxPresetWords, EffectCategoryWords;
import '../widgets/panel_flyout.dart';
import 'colour_edit_rows.dart';
import 'frame_pill_windows.dart' show showMarkEveryDialog;
import 'instance_editor_commands.dart' show stripLeadingZerosOn;
import 'layer_color_rows.dart';
import 'layer_label_controls.dart' show layerKindDisplayName, layerKindIcon;
import 'layer_name_commands.dart' show renameActiveLayerWithDialog;
import 'toolbar_panel_context.dart';

/// The frame pill's standing switch, pressed — 「빈 칸에 그리면 프레임 자동
/// 생성」 on or off, through the setting's own door, which writes it down
/// (F-191).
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
    ...frame(context),
    ...colourEdit(context),
    ...effects(context),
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
    LayerKind.unread => 'unread',
  };

  /// The layer pill's ＋, opened — every kind it can add.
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
          // And on the one kind the Add Layer key adds here, that key.
          shortcuts: [
            addLayerKindActionId(kind),
            if (kind == panel.keyAddedKind) EditorActionIds.layerAdd,
          ],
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
      // 🗣️simple-icons-that-fill-when-on (유저 2027-01-01, 「모두 안 1로」):
      // each its own picture — the base, the row it makes above or under it
      // and the elbow between, the row filled where it mirrors the base's
      // exposures. ↩️All four were the rail's arrow ([LayerAttachArrowCell]),
      // flipped for the ones above, and the two kinds looked the same.
      PanelFlyoutItem(
        keyValue: 'add-layer-attach-free-above',
        label: editorActionLabel(EditorActionIds.layerAttachFreeAbove),
        shortcuts: const [EditorActionIds.layerAttachFreeAbove],
        icon: editorActionIcon(EditorActionIds.layerAttachFreeAbove),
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
        icon: editorActionIcon(EditorActionIds.layerAttachFreeBelow),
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
        icon: editorActionIcon(EditorActionIds.layerAttachSyncedAbove),
        enabled: panel.canAddAttachedLayer,
        onSelected: () =>
            panel.addAttachedLayer(AttachedPlacement.above),
      ),
      PanelFlyoutItem(
        keyValue: 'add-layer-attach-below',
        label: editorActionLabel(EditorActionIds.layerAttachSyncedBelow),
        shortcuts: const [EditorActionIds.layerAttachSyncedBelow],
        icon: editorActionIcon(EditorActionIds.layerAttachSyncedBelow),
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
  ///
  /// [context] is where the preset window opens ([_presets]).
  List<PanelFlyoutEntry> effects(BuildContext context) {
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
    // 🗣️I-224-Q1 (유저 2026-12-16): 「리스트안 리스트식으로 ae처럼. fx버튼
    // 누르면 프리셋이란 버튼있고, 거기호버하면 프리셋 보여지는식. fx쪽도
    // 음성,영상항목있고, 영상항목에서 블러나 색 조정이나 이런식으로 ae
    // 기반/이름따라서 항목화」 — three rows, each opening its level: the
    // presets, the sound kinds as they are (AE's Audio lists its own so),
    // and the picture kinds by AE's categories ([EffectCategory]).
    // ↩️audio-fx-grows-like-the-pros Q2 (11-17) drew the three as sections
    // of one list, under headings and rules.
    //
    // A row takes one level's alone (Q3: 「s행은 그냥 영상fx안붙게? 오디오fx만
    // 기본으로」); the other's rows are dimmed by the gate, never hidden.
    return [
      PanelFlyoutItem(
        keyValue: 'fx-presets',
        label: AppText.strings.tlEffectPresets,
        submenuBuilder: () => _presets(context, holder),
      ),
      PanelFlyoutItem(
        keyValue: 'fx-of-sound',
        label: AppText.strings.tlEffectsOfSound,
        submenuBuilder: () => [
          for (final kind in effectKindsAddedAlone)
            if (kind.filtersSound) _addEffectItem(session, holder, kind),
        ],
      ),
      PanelFlyoutItem(
        keyValue: 'fx-of-picture',
        label: AppText.strings.tlEffectsOfPicture,
        submenuBuilder: () => _pictureKinds(holder),
      ),
      // 🗣️every-path-is-bent-where-its-key-stands-Q2 (유저 2026-12-20): 「fx
      // 버튼안에 fx설정버튼 넣는게 나으려나」 → 「그럼 추천대로」 — how the
      // canvas shows the fx's paths, the app's own, so no row is asked.
      const PanelFlyoutDivider(),
      PanelFlyoutItem(
        keyValue: 'fx-settings',
        label: AppText.strings.fxSettings,
        submenuBuilder: () => pathSettingsRows(
          PathSettingsHand.ofFx(session.appSettings.setFxPathSettings),
          rulerView: session.panelViews.rulerView,
          countingBase: session.projectSettings.projectFrameRate.countingBase,
        ),
      ),
    ];
  }

  /// The プリセット level: the app's own presets, a sound's and then a
  /// picture's, then those this device keeps (I-224) — each put on as a
  /// paste of its effects is — and the row
  /// that opens the one window they are kept in, at [context].
  ///
  /// 🗣️I-224-Q1 (유저 2026-12-16): 「메뉴엔 적용만, 관리는 창 하나」 — a row
  /// here applies; saving, naming, the order, the file and deleting are the
  /// window's ([KeptPresetWindow]).
  List<PanelFlyoutEntry> _presets(
    BuildContext context,
    EffectChainHolder? holder,
  ) {
    final kept = session.fxPresets.presets;
    return [
      for (final sounds in const [true, false]) ...[
        for (final preset in AppFxPreset.values)
          if (preset.filtersSound == sounds)
            _addAppFxPresetItem(session, holder, preset),
        const PanelFlyoutDivider(),
      ],
      for (final preset in kept) _addFxPresetItem(session, holder, preset),
      if (kept.isNotEmpty) const PanelFlyoutDivider(),
      PanelFlyoutItem(
        keyValue: 'fx-preset-manage',
        label: editorActionLabel(EditorActionIds.effectPresetsManage),
        shortcuts: const [EditorActionIds.effectPresetsManage],
        icon: editorActionIcon(EditorActionIds.effectPresetsManage),
        onSelected: () => unawaited(
          showFxPresetWindow(
            context,
            presets: session.fxPresets,
            selected: session.effectClipboard.copyHere,
          ),
        ),
      ),
      PanelFlyoutItem(
        keyValue: 'effects-from-project',
        label: editorActionLabel(EditorActionIds.effectsFromProject),
        shortcuts: const [EditorActionIds.effectsFromProject],
        icon: editorActionIcon(EditorActionIds.effectsFromProject),
        enabled: holder != null,
        onSelected: holder == null
            ? null
            : () => unawaited(_bringARowsEffects(context, holder)),
      ),
    ];
  }

  /// The effects of a row the person picks out of another project's file,
  /// put on [holder] as a paste of them is.
  Future<void> _bringARowsEffects(
    BuildContext context,
    EffectChainHolder holder,
  ) async {
    final effects = session.effectsAndFx;
    final row = await askForARowOfAnotherProject(
      context,
      takes: (copies) => effects.canAddEffectCopies(holder, copies),
    );
    if (row != null) {
      effects.addEffectCopies(holder, row.effects);
    }
  }

  /// The 映像 level: a row an AE category, opening its kinds, then the
  /// device's plugins ([_plugins]).
  List<PanelFlyoutEntry> _pictureKinds(EffectChainHolder? holder) => [
    for (final category in EffectCategory.values)
      PanelFlyoutItem(
        keyValue: 'fx-category-${category.name}',
        label: category.labelFor(AppText.language),
        // ⛔EVERY KIND IS LISTED, ALWAYS; the ones this row cannot take are
        // DIMMED. Same rule the two pixel verbs on the shared pill follow
        // ("Dimmed with nothing to act on, never hidden") — a menu that grew
        // and shrank under the pointer would make the artist look for an
        // entry that is simply not there today.
        submenuBuilder: () => [
          for (final kind in effectKindsAddedAlone)
            if (kind.category == category)
              _addEffectItem(session, holder, kind),
        ],
      ),
    ..._plugins(holder),
  ];

  /// The plugins this device has installed (I-132), a level of their own at
  /// the end of the picture kinds' — each added as an effect of it, and
  /// deleted off the device from its row, as the text tool's list keeps
  /// this device's fonts. No such level, nor the rule before it, on a
  /// device that has none.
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
      PanelFlyoutItem(
        keyValue: 'fx-plugins-of-device',
        label: AppText.strings.fxPluginsOfDevice,
        submenuBuilder: () => [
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
                  onPressed: () =>
                      unawaited(installed.uninstall(description.id)),
                ),
              ],
            ),
        ],
      ),
    ];
  }

  /// A track's fixture row takes no row verb from here
  /// ([LayerKind.takesANewName]), nor an unread row — selecting the
  /// transition row must not light up rename (↩️it said duplicate, which
  /// F-455 moved to the shared pill).
  ///
  /// The rename row's gate (I-154). ↩️A getter since ① moved rename onto
  /// the pill, whose button and this menu had to answer the same question.
  bool get canEditActiveLayer {
    final active = session.activeLayer;
    return active != null && active.kind.takesANewName;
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
        icon: editorActionIcon(EditorActionIds.layerRename),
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
        icon: editorActionIcon(EditorActionIds.layerDetach),
        enabled: serves && session.folders.canDetachRows,
        onSelected: session.folders.detachRows,
      ),
      LayerColorRows(session: session, panel: panel).row(context),
      // R5 #5: IMPORT AUDIO left. The media pool is the one entrance —
      // it links an audio asset onto a frame block, which is the shape the
      // work actually has; this entry offered a second, thinner door.
      // ↩️A rule ended the list, over nothing, once the last of what stood
      // under it had left (below).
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
  /// The frame pill's menu — the 「프레임」 button's list. [context] is where
  /// a window a row opens opens.
  List<PanelFlyoutEntry> frame(BuildContext context) {
    return [
      // D40: the whole-row select. ⛔NOT gated on servesActiveLayerVerbs —
      // the storyboard half is the point (컷블록도 동일 작동): each panel
      // context resolves its OWN standing row, cut row included.
      PanelFlyoutItem(
        keyValue: 'select-row-span-button',
        label: editorActionLabel(EditorActionIds.frameSelectRowSpan),
        shortcuts: const [EditorActionIds.frameSelectRowSpan],
        glyph: editorActionGlyph(EditorActionIds.frameSelectRowSpan),
        enabled: panel.canSelectRowSpan,
        onSelected: panel.selectRowSpan,
      ),
      // 🗣️I-206 (유저 2026-12-09): 「타임라인쪽 프레임 버튼에 들어가는 새
      // 버튼. 0 제거 버튼. 대상 선택같은건 다른거랑 똑같음」 — the frame
      // pill's verbs' targets: the selection's drawings, else the one under
      // the cursor. A join it would make asks first ([stripLeadingZerosOn]),
      // there at [context].
      // 🗣️(유저 2026-12-10): 「프레임 알약이 아니라 프레임이라는 이름의 버튼
      // 안에 리스트로 넣으란얘기임. 이름은 이름 앞자리 0 제거가 정확해보이고」
      // — a row of this list, named for what it changes. ↩️It stood at the
      // end of the pill's first group as 앞자리 0 제거 (12-09).
      PanelFlyoutItem(
        keyValue: 'strip-leading-zeros-button',
        label: editorActionLabel(EditorActionIds.frameStripLeadingZeros),
        shortcuts: const [EditorActionIds.frameStripLeadingZeros],
        icon: editorActionIcon(EditorActionIds.frameStripLeadingZeros),
        enabled: panel.canStripLeadingZeros,
        onSelected: () =>
            unawaited(stripLeadingZerosOn(context, session, panel: panel)),
      ),
      ..._frameRowsOffThePill(context),
    ];
  }

  /// 🗣️F-732 (유저 2026-12-20): 「타임라인 프레임 알약 버튼 최대한 간소화
  /// 전략. 자주 안쓰는 프레임 자동생성버튼, 중간나누기 마크 자동추가 버튼을
  /// 프레임 버튼 안으로」 — these two, in the order the user names them.
  /// ↩️Both were buttons of the pill: 프레임 자동 생성 since F-61 (「프레임
  /// 알약 안, 중간나누기 버튼 오른쪽」), the ● every n koma since I-58-Q1
  /// (「토글은 지금 자리, 새 버튼만 ● 오른쪽」).
  ///
  /// ⚠️A SETTING among commands: the standing answer to 「what does a press on
  /// an empty cell do」, so it belongs beside the verbs that make and unmake a
  /// block rather than beside brush size. F-191: its press goes through the
  /// setting's own door, which writes it down
  /// ([toggleAutoCreateFrameOnDraw]). ↩️It set the live notifier alone, so the
  /// toggle came back off (or on) with every restart.
  List<PanelFlyoutEntry> _frameRowsOffThePill(BuildContext context) => [
    PanelFlyoutItem(
      keyValue: 'auto-frame-toggle-button',
      label: editorActionLabel(EditorActionIds.frameAutoCreate),
      shortcuts: const [EditorActionIds.frameAutoCreate],
      icon: editorActionIcon(EditorActionIds.frameAutoCreate),
      checked: AppInput.settings.value.autoCreateFrameOnDraw,
      onSelected: () => toggleAutoCreateFrameOnDraw(session),
    ),
    PanelFlyoutItem(
      keyValue: 'mark-every-button',
      label: editorActionLabel(EditorActionIds.frameMarkEvery),
      shortcuts: const [EditorActionIds.frameMarkEvery],
      icon: editorActionIcon(EditorActionIds.frameMarkEvery),
      enabled: panel.canMarkEvery,
      onSelected: () =>
          unawaited(showMarkEveryDialog(context, session, panel: panel)),
    ),
  ];

  /// The 색 편집 popover: its rows ([ColourEditRows]) under its heading.
  List<PanelFlyoutEntry> colourEdit(BuildContext context) => [
    PanelFlyoutHeader(AppText.strings.tlSharedColourEdit),
    ...ColourEditRows(session).rows(context),
  ];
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
  icon: editorActionIcon(addEffectActionId(kind)),
  enabled: holder != null && session.effectsAndFx.canAddEffect(holder, kind),
  onSelected: holder == null
      ? null
      : () => session.effectsAndFx.addEffect(holder, kind),
);

/// The entry that adds [preset]'s effects to [holder]'s chain on [session],
/// as a paste of them does — dimmed where the chain takes none of them
/// (`EffectsAndFx.canAddEffectCopies`). Its row is the preset's name in the
/// プリセット level; its action is named with the column
/// ([appFxPresetActionLabel]).
PanelFlyoutItem _addAppFxPresetItem(
  EditorSessionManager session,
  EffectChainHolder? holder,
  AppFxPreset preset,
) {
  final (:enabled, :onSelected) = _putOn(
    session,
    holder,
    (name: preset.labelFor(AppText.language), effects: preset.effects),
    description: 'Add the ${preset.label} preset',
  );
  return PanelFlyoutItem(
    keyValue: 'add-app-preset-${preset.jsonValue}',
    label: preset.labelFor(AppText.language),
    shortcuts: [appFxPresetActionId(preset)],
    icon: editorActionIcon(appFxPresetActionId(preset)),
    enabled: enabled,
    onSelected: onSelected,
  );
}

/// The entry that adds the effects of [preset] — one this device keeps
/// (I-224) — to [holder]'s chain on [session], as an app's own preset's
/// entry does, under the name it was given. No action of its own: a row a
/// kept preset is a row a recent project is (I-40-Q5).
PanelFlyoutItem _addFxPresetItem(
  EditorSessionManager session,
  EffectChainHolder? holder,
  FxPreset preset,
) {
  final (:enabled, :onSelected) = _putOn(
    session,
    holder,
    (name: preset.name, effects: preset.effects),
    description: 'Add the ${preset.name} preset',
  );
  return PanelFlyoutItem(
    keyValue: 'add-fx-preset-${preset.id}',
    label: preset.name,
    enabled: enabled,
    onSelected: onSelected,
  );
}

/// [bundle] put at the end of [holder]'s chain on [session] as a paste of
/// its effects is (`EffectsAndFx.addEffectCopies`), in a folder of its name,
/// as one step [description] names — and whether the chain takes any of them.
/// ONE way a bundle goes on, the app's presets' and the person's alike.
({bool enabled, VoidCallback? onSelected}) _putOn(
  EditorSessionManager session,
  EffectChainHolder? holder,
  ({String name, List<LayerEffect> effects}) bundle, {
  required String description,
}) => (
  enabled:
      holder != null &&
      session.effectsAndFx.canAddEffectCopies(holder, bundle.effects),
  onSelected: holder == null
      ? null
      : () => session.effectsAndFx.addEffectCopies(
          holder,
          bundle.effects,
          description: description,
          inFolderNamed: bundle.name,
        ),
);
