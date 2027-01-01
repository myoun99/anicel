import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/app_frame_count_settings.dart';
import '../canvas/canvas_capsule.dart';
import '../cut_command_group.dart';
import '../editor_session_manager.dart';
import '../playback/playback_stillness.dart';
import '../sliced_value_listenable_builder.dart';
import '../widgets/app_icon_button.dart';
import 'axis_turn.dart' show extentAlong, sizeAlong;
import 'colour_edit_rows.dart';
import 'comma_button.dart';
import 'fx_command_pill.dart';
import 'instance_editor_commands.dart' show editOnPanel;
import 'layer_name_commands.dart' show deleteRowSelectionWithDialog;
import 'shared_pill_scope.dart';
import 'timeline_shift_buttons.dart';
import '../widgets/command_pill.dart';
import '../widgets/kept_tail_row.dart' show FoldFloor;
import '../widgets/panel_flyout.dart';
import 'timeline_section_policy.dart';
import 'pill_button.dart';
import 'timeline_bar_menus.dart';
import 'timeline_pill_buttons.dart';
import 'toolbar_panel_context.dart';
import '../theme/app_theme.dart';
import '../text/app_strings.dart';

/// The command bar above the timeline grid (CSP-style, R-toolbar round):
/// only the high-frequency commands stay as direct icons — everything else
/// lives in the shared flyouts.
///
/// Layout: four pills — `[컷 ＋] [레이어 ＋ 🗑] [프레임 ＋ ✕ ● ↑ ↓ 1 2 3 4 N]
/// [✦]` — each one a noun's name cell followed by that noun's verbs. There
/// are no `▾` carets: a name cell IS its menu, and a `＋` that can make more
/// than one thing wears a band along its top edge instead. Menu items reuse
/// the retired toolbar buttons' key strings so tests only gain a menu-open
/// tap. The exposure ± buttons are GONE — block edge grips replaced them
/// outright (session APIs kept for grips).
/// Builds its group ONCE and hands the same widget back until its [gates]
/// answer differently.
///
/// The toolbar's layer and cut groups render nothing that changes: literal
/// labels, fixed icons, unconditional enablement, and flyout entries built
/// lazily at OPEN time. They rebuilt anyway, because the enablement-sensitive
/// FRAME group next to them makes the whole toolbar rebuild — measured at 24
/// layers, that dragged 144 widgets through every notify that landed a cel.
///
/// 🚨It HEARS its gates itself ([toolbarGateNews]) — the bar around it is
/// not built again for them (a-gate-rebuilds-the-whole-toolbar, 2026-10-24).
/// ↩️Its key was read only when the bar was built again, so each host
/// cached the bar on a token of every gate on it and a flip in one group
/// built them all; the shared pill alone heard its own, through the slice
/// this is now for every group.
///
/// CONTRACT: the builder may only read values that cannot change while
/// [gates] holds still. Lazily-read state is free (a flyout opens with
/// fresh values through the stable session); anything RENDERED must be in
/// [gates], and its source in [toolbarGateNews]. Inherited widgets stay
/// live either way — dependencies are tracked per element, so a theme
/// change still rebuilds the cached subtree.
///
/// 🗣️F-587 (유저 2026-11-13): 「재생중에는 바꾸지않고 재생전 마지막 상태
/// 유지」 — while a run moves the playhead its [gates] are not asked: the
/// group is the one built before the run, through every frame of it and
/// through the bar built again around it as a film crosses into its next
/// cut ([PlaybackStillness]).
class _StaticCommandGroup extends StatelessWidget {
  const _StaticCommandGroup({
    required this.news,
    required this.gates,
    required this.builder,
    this.zoned = false,
  });

  final Listenable news;

  /// Every value the group shows — what it is built again for.
  final Object? Function() gates;
  final WidgetBuilder builder;

  /// Whether what [builder] makes lays its own zones
  /// ([CommandGroupZone]) — the frame pill's, round its groups, or a pill
  /// baked whole on its sheet ([CommandPill.bakedWhole]) — rather than
  /// baking whole here. ⚠️A pill always lays its own: a zone here round one
  /// stands round its sheet's live layers and never bakes.
  final bool zoned;

  @override
  Widget build(BuildContext context) => SlicedListenableBuilder<Object?>(
    listenable: news,
    slice: gates,
    stillWhile: PlaybackStillness.of(context),
    builder: (context, shown) => _BakedCommandGroup(
      shown: shown,
      builder: builder,
      zoned: zoned,
    ),
  );
}

/// A group's widgets as last built, and the zone they bake in.
class _BakedCommandGroup extends StatefulWidget {
  const _BakedCommandGroup({
    required this.shown,
    required this.builder,
    required this.zoned,
  });

  final Object? shown;
  final WidgetBuilder builder;
  final bool zoned;

  @override
  State<_BakedCommandGroup> createState() => _BakedCommandGroupState();
}

class _BakedCommandGroupState extends State<_BakedCommandGroup> {
  Widget? _cached;
  TextScaler? _builtAt;

  @override
  void didUpdateWidget(covariant _BakedCommandGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shown != widget.shown) {
      _cached = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    // The pills size themselves to their words (text-scale-fixed-height-bars,
    // 유저 2026-09-18: 「막대가 글자 크기를 따라 자란다」), so the OS text size
    // is a fact every group shows. Read here, it is also the dependency that
    // brings this build back when the size changes under a running app.
    final scaler = MediaQuery.textScalerOf(context);
    if (scaler != _builtAt) {
      _builtAt = scaler;
      _cached = null;
    }
    // Each group is its own ZONE. The bar used to be baked as one surface,
    // which meant a single button's state changing re-baked every button
    // on the row; now dirt from one group stops at that group's own
    // boundary.
    return _cached ??= switch (widget.zoned) {
      true => widget.builder(context),
      false => CommandGroupZone(child: widget.builder(context)),
    };
  }
}

/// The pills of ONE frame panel — its bar's, and the shared one over the
/// canvas: what their buttons read, and how each is drawn.
abstract class _PanelPills extends StatelessWidget {
  const _PanelPills({
    super.key,
    required this.session,
    required this.panelContext,
  });

  final EditorSessionManager session;

  /// B8 — WHICH PANEL is pressing. Every layer/frame/shared/fx verb and
  /// gate on these pills reads the host's context rather than the session's
  /// cut-local one, so the same pills act against the panel they are of.
  /// The cut group is the stated exception (already panel-correct).
  final ToolbarPanelContext panelContext;

  /// The bar's menus for this panel — the lists these pills open, and the
  /// ones a key presses a row of ([TimelineBarMenus]).
  TimelineBarMenus get _menus =>
      TimelineBarMenus(session: session, panel: panelContext);

  /// The buttons on these pills, as the rows a press menu lists too
  /// ([TimelinePillButtons]).
  TimelinePillButtons get _buttons =>
      TimelinePillButtons(session: session, panel: panelContext);

  /// What every group on this bar hears ([toolbarGateNews]).
  Listenable get _news => toolbarGateNews(session);

  /// R26 #42: the app's standard icon button (the canvas bottom bar's
  /// style, promoted) — this toolbar used to size its own.
  Widget _iconButton({
    required ValueKey<String> key,
    required String tooltip,
    required IconData icon,
    required VoidCallback? onPressed,
    bool accent = false,
    bool danger = false,
    Color? color,
    List<String> shortcuts = const [],
  }) {
    return AppIconButton(
      keyValue: key.value,
      tooltip: tooltip,
      shortcuts: shortcuts,
      onPressed: onPressed,
      // 유저 확정: accent는 ＋ 글리프에만, ＋가 있는 모든 곳에 — the law
      // itself is [AppColors.addGlyph], since 「모든 곳」 has to be one
      // decision rather than the same decision made at each button.
      //
      // 🆕And its twin (유저 2026-08-12): 「+버튼은 강조색이라는 공통규칙있는데,
      // 딜리트는 지금처럼 빨간색 공통규칙두자」 — same shape, same rule, the
      // GLYPH only, and it goes out with the button.
      icon: Icon(
        icon,
        // [color] is the caller's own answer — a toggle's ON state, which
        // is neither of the two GLYPH laws below and must not borrow either
        // of their colours.
        color:
            color ??
            (danger
                ? AppColors.deleteGlyph(enabled: onPressed != null)
                : (accent
                      ? AppColors.addGlyph(enabled: onPressed != null)
                      : null)),
      ),
    );
  }

  /// [tooltip] is what the tooltip says — its words and the action whose
  /// live key follows them (I-19), one answer to one question.
  Widget _commaButton({
    required ValueKey<String> key,
    required String label,
    required ({String text, String action}) tooltip,
    required VoidCallback? onPressed,
  }) {
    // 🚨F-45 (유저 2026-08-29: 「F45는 해당 버튼쪽만 보지말고 **다른거도
    // 봐줘 통일해서**」). These five were the app's only chrome buttons
    // that mounted no claim at all: the ledger that keeps hand-rolled
    // buttons honest scans `IconButton(`, so a TEXT button walked straight
    // past it and a drag begun on 1·2·3·4·N leaked into the bar's pan.
    // The BOX is still theirs (a pill promised it); the LAW never was — the
    // face IS its claim ([CommaButton]).
    //
    // 🚨유저 #8 (2026-08-14): 「1,2,3,4,n만 천천히 페이드인하면서
    // 나타나거나 페이드아웃하면서 사라짐. **누가 이런 차이 두라했지?
    // 다 똑같이해. 페이드같은거 넣지마**」. ⛔They were the only toolbar
    // buttons that faded, and it was never authored — Material animated a
    // TextButton's foreground between its enabled and disabled colours. A
    // face reads its colour at build, as the icon buttons beside it do, so
    // there is nothing left to interpolate.
    return CommaButton(
      key: key,
      label: label,
      tooltip: tooltip.text,
      shortcuts: [tooltip.action],
      onPressed: onPressed,
    );
  }

  /// [button] as this bar draws it — the row a press menu lists (🗣️I-188):
  /// its glyph, or its word ([PillButton.face]); a toggle's ON state in
  /// colour alone ([PanelFlyoutItem.checked] — the standing rule for
  /// selection, and never `accent:`, which is the ＋'s).
  Widget _pillButton(PillButton button) {
    final row = button.row;
    if (button.face case final face?) {
      return _commaButton(
        key: ValueKey<String>(row.keyValue),
        label: face,
        tooltip: (text: row.label, action: row.shortcuts.single),
        onPressed: button.press,
      );
    }
    return _iconButton(
      key: ValueKey<String>(row.keyValue),
      tooltip: row.label,
      shortcuts: row.shortcuts,
      icon: row.icon!,
      accent: button.accent,
      danger: row.danger,
      color: (row.checked ?? false) ? AppColors.accent : null,
      onPressed: button.press,
    );
  }
}

class TimelineActionToolbar extends _PanelPills {
  const TimelineActionToolbar({
    super.key,
    required super.session,
    required super.panelContext,
    required this.onAddLayer,
    required this.onDeleteLayer,
    this.hiddenSections = const {},
    this.onToggleSection,
  });

  /// ⛔KEPT FOR ITS HOSTS, NO LONGER THE `＋`'s ACTION.
  ///
  /// ⑥ 유저 2026-08-12: 「레이어 +버튼, 선택된 레이어 기준이아니라 애니메이션
  /// 레이어 생성.」 The `＋` makes an ANIMATION layer now — a button that made
  /// a different kind depending on where you were standing could not be
  /// pressed without first looking, which is the opposite of what a bar
  /// button is for. The band above it still offers every kind explicitly.
  final VoidCallback onAddLayer;

  final VoidCallback onDeleteLayer;

  // ⛔`resolveCanEditInstance` is GONE (B8): it was a one-question side
  // channel for the storyboard's transition row, and the panel context now
  // carries that answer with every other panel-scoped gate — one interface
  // instead of a hook per question.

  // ⛔`currentRow` is GONE (a-gate-rebuilds-the-whole-toolbar, 2026-10-24).
  // It said which rail is asking, for the ONE case the shift pair needs it:
  // nothing selected, so the shove aims at the row this rail stands on. The
  // timeline left it null — its current row IS the active layer, the
  // session's own fallback; the storyboard could not, because its rail's
  // standing row is separate state from the drawing target (user
  // 2026-07-27), and that is the whole reason the pair used to be mounted a
  // second time beside this bar. It was the storyboard's
  // [ToolbarPanelContext.shiftCurrentRow] passed BY VALUE, so its host had
  // to build the bar again for every stand; the pair asks [panelContext]
  // now, the answer its keys read too.

  /// Sections hidden from the grids; the Layer menu's show/hide items and
  /// the rail's fold chevrons both flip this.
  final Set<TimelineSection> hiddenSections;
  final ValueChanged<TimelineSection>? onToggleSection;

  /// Whether the Add button has anywhere to go — THE PANEL's one sentence
  /// (B8). The host-answers-first side channel and the session read both
  /// live inside [ToolbarPanelContext.canCreateInstance] now: the timeline
  /// context is [EditorSessionManager.canCreateInstance] verbatim, the
  /// storyboard's asks its own standing row (transition span, S-row entry)
  /// after the shared selection rungs.
  bool get _canCreateInstance => panelContext.canCreateInstance;

  // ⛔The two PROJECT-axis dropdowns (fps, audio sample rate) LEFT this bar
  // (유저 확정, 2026-08-10). They print project values and nothing about the
  // playhead, they are touched about once per project, and they were sitting
  // in the middle of the frame verbs — so they are entries of the settings
  // pill then, and are the project settings of the top strip's ⚙ now
  // ([ProjectSettingsMenu]).

  // ⛔`_groupDivider` is gone. A group is a PILL now and its border says
  // where it ends — a rule drawn between two bordered things says nothing
  // the borders had not already said.

  /// The LAYER pill.
  ///
  /// Cached (see [_StaticCommandGroup]) on the hidden-section mask — the
  /// menu's show/hide checkmarks read `hiddenSections` from THIS closure —
  /// on the program LANGUAGE, because the name cell prints a word now.
  /// ↩️And on the rename's gate while ① stood its button on this pill — its
  /// row is the menu's again, read as the menu opens (I-154).
  Widget _layerPill() => _StaticCommandGroup(
    news: _news,
    gates: () => Object.hash(
      hiddenSections.fold<int>(
        0,
        (mask, section) => mask | (1 << section.index),
      ),
      AppText.settings.value.programLanguage,
    ),
    zoned: true,
    builder: (context) => CommandPill.bakedWhole(
      key: const ValueKey<String>('timeline-toolbar-layer-group'),
      head: PillNameCell(
        keyValue: 'timeline-layer-menu-button',
        label: AppText.strings.tlLayer,
        tooltip: AppText.strings.tlLayerCommands,
        entriesBuilder: () => _menus.layer(context),
      ),
      children: [
        const PillDivider(),
        // The ＋, as the row a press menu lists too (I-188): it opens its
        // list.
        if (_buttons.addLayerButton() case final add)
          flyoutRowButton(add.row, accent: add.accent),
        // ⛔THE LAYER RENAME IS GONE FROM HERE TOO — T25 (유저 2026-08-14:
        // 「레이어 이름변경 버튼 필요없어지니 삭제」).
        //
        // ① had put it here, out of the menu and onto the pill. It leaves on
        // the SAME condition the layer delete left on, one rung later: the
        // shared verb has to already do this button's whole job.
        //
        // ✅It does, and it did before T25 started —
        // `renameActiveLayerWithDialog` reads `renameableSelectedLayerIds`
        // and commits `renameSelectedLayers`, which IS 확정 #20's batch
        // (「선택된 편집가능 레이어 전부를 같은 이름으로 일괄 변경」). The
        // shared Edit Instance routes to that exact function, so renaming a
        // layer is now: select the row, press the one Edit Instance.
        //
        // ⛔THE LAYER DELETE IS GONE FROM HERE — ⑰ is finished.
        //
        // It stood beside this `＋` on ONE stated condition: the shared
        // delete asks WHAT IS SELECTED, and `PillSubject.layers` was a rung
        // nothing could reach while rows had no selection. ⑨ (#952) built
        // that selection and F carried the confirmation across
        // (`onDeleteRowSelection`), so the successor does this button's whole
        // job — including asking first. Deleting the predecessor is
        // [[duplication-program]]'s last step, and it waited for the one
        // condition that makes it safe rather than for nobody to notice.
        //
        // Deleting a layer is now: select the row, press the one delete —
        // 「딜리트 = 버튼 하나 … 레이어를 선택했으면 레이어 삭제」 (⑰).
        //
        // ⛔The CUT delete keeps its own button for the reason this one no
        // longer needs one: cut SELECTION exists only on the storyboard's
        // axis, so from here the shared pill can never be handed a cut.
      ],
    ),
  );

  /// The FRAME pill — the verbs a rough pass wears out, none of them folded.
  ///
  /// 🚨Nothing on it outside its groups shows a value but its name: the
  /// pill holds zones of its own (the groups below), so it cannot bake
  /// whole as the layer pill does — a bake inside a bake freezes — and is
  /// built again only for its name, in a zone of its own. ↩️The cut pill
  /// was zoned too, round the cut's name (F-463 ④ to F-491).
  /// ↩️The name was a group of its own inside the pill, built where the
  /// pill could not see it, so the tail paid an icon's 5 after a word's 7
  /// (frame-pill-tail-breath-regressed — 유저 #7 again).
  Widget _framePill() => _StaticCommandGroup(
    news: _news,
    gates: () => AppText.settings.value.programLanguage,
    builder: _frameCommandPill,
    zoned: true,
  );

  Widget _frameCommandPill(BuildContext context) => CommandPill(
    key: const ValueKey<String>('timeline-toolbar-frame-group'),
    head: CommandGroupZone(
      child: PillNameCell(
        keyValue: 'timeline-frame-menu-button',
        label: AppText.strings.tlFrame,
        tooltip: AppText.strings.tlFrameCommands,
        entriesBuilder: () => _menus.frame(context),
      ),
    ),
    children: [
      const PillDivider(),
      // Cached on the predicates THESE buttons read, for the reason
      // spelled out at the comma group below.
      _StaticCommandGroup(
        news: _news,
        gates: () => (
          _canCreateInstance,
          panelContext.canBlankExposure,
          panelContext.canToggleMark,
          panelContext.canToggleMarker,
          session.languageSettings.value,
        ),
        // ★The group HEARS THE FRAME COUNT SETTINGS, for the marker's glyph:
        // it wears the colour its caret picked (I-186), which no gate here
        // carries. This group is memoized on [_StaticCommandGroup.gates] and
        // baked into a [CommandGroupZone]; the toolbar does not rebuild when
        // the settings move, so a plain read here would show yesterday's
        // colour for ever. A listener inside the bake is safe — a rebuild
        // ends in `markNeedsPaint`, which is exactly what the raster captures
        // on. ⛔What must never go in is another repaint BOUNDARY; a
        // `ListenableBuilder` is not one.
        builder: (context) => ListenableBuilder(
          listenable: AppFrameCountSettings.settings,
          builder: (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // ＋ · × · ○ · ● · 블록 마커 — their decisions at their rows
              // ([TimelinePillButtons.frameMakeButtons]).
              for (final button in _buttons.frameMakeButtons())
                // The marker's caret (I-186) is the ＋'s strap.
                if (button.row.submenuBuilder == null)
                  _pillButton(button)
                else
                  button.strap(menuKey: '${button.row.keyValue}-menu'),
            ],
          ),
        ),
      ),
      // ① 유저 확정: 「프레임 알약 밖으로 … Edit Instance」.
      //
      // 🚨A SIBLING ZONE, not a fourth button in the group above and NOT
      // nested inside it. Two reasons, and the second one cost a suite run:
      //
      // ① Its gate flips on the crossing that group is built to sleep
      //    through (cel → empty paper), so folding it in re-baked ＋ and the
      //    mark button on every flip — the exact defect
      //    `toolbar_button_group_memo_test` exists for, and caught.
      // ② ⛔A BAKE INSIDE A BAKE FREEZES. This file already said so, at the
      //    build method: the round that made these groups took the outer
      //    wrapper OFF for this reason. Nesting the zone inside the icon
      //    group left this button showing whatever it was baked with — grey
      //    — and the rename dialog simply never opened.
      //
      // 🚨And it subscribes to the STANDING ROW, which a menu entry never had
      // to: a flyout builds its entries when it opens, so it always read this
      // gate fresh, while a baked button only re-reads when something wakes
      // it — and `currentRow` publishes WITHOUT a session notify (it moves
      // per press). Same shape ⑰'s shared delete hit with `rowSelection`.
      // ⛔EDIT INSTANCE HAS LEFT THIS PILL — it is on the SHARED one now
      // (T25, 유저 2026-08-14: 「인스턴스 편집 버튼도 공통버튼으로 이동.
      // 그래서 **선택범위 통해 동사통일화** 가능하게」).
      //
      // It belonged here while its subject was the frame under the playhead.
      // With a selection to ask, the subject is whatever IS selected — a
      // cut, some rows, or that frame — and "acts on whatever is selected"
      // is the shared pill's entire definition. It walks the same ladder the
      // shared delete already walks.
      const PillDivider(),
      // Design D: the rigid shove a drag used to do, aimed. Scope = the live
      // selection's rows, or the current row at the current cell. ONE pair
      // for both axes, and now ONE pair for both panels: it is a frame-axis
      // shove, so it belongs to the FRAME noun, and [panelContext] is how the
      // asking rail names itself.
      //
      // A zone with no gates of its own: the pair hears its own (it stands
      // alone too, [TimelineShiftButtons]), and the zone keeps it — and its
      // paint — while the bar is built again round it.
      _StaticCommandGroup(
        news: _news,
        gates: () => null,
        builder: (context) =>
            TimelineShiftButtons(session: session, panel: panelContext),
      ),
      const PillDivider(),
      // Comma set (UI-R17 #7, TVP-style): the current block — or the whole
      // selection, packed — takes the pressed exposure outright; N asks for
      // a count. Shortcuts 1-5.
      //
      // Cached on THEIR OWN predicate. Five buttons that all read one boolean
      // sat in the same rebuild as the icon buttons beside them, so a flip
      // step that changed only this one rebuilt every button in the row — and
      // one that changed only an icon button's rebuilt all five of these.
      // Measured: crossing "no cel ↔ cel" changed 5 of the toolbar's 10
      // buttons and rebuilt all 10.
      _StaticCommandGroup(
        news: _news,
        gates: () => (
          panelContext.canSetComma,
          session.languageSettings.value,
        ),
        builder: (context) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 1 · 2 · 3 · 4 · N — their decisions at their rows
            // ([TimelinePillButtons.commaButtons]).
            for (final button in _buttons.commaButtons(context))
              _pillButton(button),
          ],
        ),
      ),
    ],
  );

  /// The FX pill ([fxCommandPill]).
  ///
  /// Safe inside the cached group for the R13-2 reason: the builder closes
  /// over the stable session and reads the active layer's chain when the
  /// flyout OPENS, so a reused button widget cannot show a stale list.
  Widget _fxPill() => _StaticCommandGroup(
    news: _news,
    gates: () => AppText.settings.value.programLanguage,
    zoned: true,
    builder: (context) =>
        fxCommandPill(context, _menus, keyValue: 'timeline-effects-button'),
  );

  /// 「편집」: shows the [SharedCommandPill] over the canvas and puts it away
  /// again ([SharedPillScope]) — first on the bar, for it belongs to none of
  /// the nouns after it.
  ///
  /// ⚠️A TRIAL (I-228-Q3, 유저 2026-12-25: 「공용버튼을 편집버튼안에 넣는건
  /// 일단 시안만 보고싶은거였고 솔직히 아름답지는 않은거같은데 일단 직접
  /// 써보고 판단하게」): it came in one commit, and that commit taken back
  /// stands the pill beside the frame pill again (유저 2026-08-12: 「프레임알약
  /// 옆에 공용버튼 들어가는 알약만들고 거기」).
  ///
  /// Dark on a bar with no canvas beside it to show the pill on.
  Widget _sharedPillSwitch(BuildContext context) {
    final scope = SharedPillScope.maybeOf(context);
    final panel = panelContext.panel;
    bool shown() => scope?.showsOn(panel) ?? false;
    return _StaticCommandGroup(
      news: Listenable.merge([session.languageSettings, scope?.openOn]),
      gates: () => (
        AppText.settings.value.programLanguage,
        scope != null,
        shown(),
      ),
      zoned: true,
      builder: (context) => CommandPill.bakedWhole(
        key: const ValueKey<String>('timeline-toolbar-edit-group'),
        enabled: scope != null,
        on: shown(),
        head: PillNameCell.toggle(
          keyValue: 'timeline-shared-pill-button',
          label: AppText.strings.tlEdit,
          tooltip: AppText.strings.tlEditCommands,
          on: shown(),
          // The scope of the press: the group is kept while it shows the same.
          onPressed: scope == null
              ? null
              : () => SharedPillScope.maybeOf(context)?.turn(panel),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // ⛔The outer border and fill are gone. Every noun wears its own pill
    // border now, so a box around all four of them was a frame around
    // frames — and the command bar it sits in already has an edge.
    //
    // 🆕The INSET and the overflow scroller are the BAR's
    // ([TimelineCommandBar.leadingInset]) — ⑫. They used to be here, which
    // works only while this widget IS the whole left side: the storyboard
    // puts two more groups beside it, padded that row, and so paid the inset
    // twice and nested one horizontal scroller inside another.
    //
    // ⛔The bake is NOT here either. It used to wrap the whole bar, which
    // meant one button's state changing re-baked every button on the row.
    // Each [_StaticCommandGroup] bakes ITSELF now, so the groups are ZONES:
    // siblings, each with its own dirty bit, each re-baking only for its own
    // reason. The wrapper had to come off rather than stay as an outer
    // layer, because a bake inside a bake is the one thing that freezes.
    return Row(
      key: const ValueKey<String>('timeline-action-toolbar'),
      mainAxisSize: MainAxisSize.min,
      children: [
        _sharedPillSwitch(context),
        const SizedBox(width: 6),
        // 컷 · 레이어 · 프레임 · FX — the four nouns, in the order the data
        // nests (유저 확정). Keyed on the language for the same reason as
        // the others: every name cell prints a word.
        // …and on the ＋'s gate: a band over the cut that is there leaves
        // nowhere to make one, and a bake keyed on the language alone kept
        // the ＋ lit through it.
        // 🗣️F-463 ⑥: 「컷쪽은 컷알약까지 최소폭」 — the least of the pills
        // the bar shows ([FoldFloor]) — and the transport before them, where
        // the panel is folded to its bar, is kept with it (F-491).
        FoldFloor(
          child: _StaticCommandGroup(
            news: _news,
            gates: () => (
              AppText.settings.value.programLanguage,
              session.cutPlacement.canCreateCut,
            ),
            zoned: true,
            builder: (context) => CutCommandGroup(session: session),
          ),
        ),
        const SizedBox(width: 6),
        _layerPill(),
        const SizedBox(width: 6),
        _framePill(),
        const SizedBox(width: 6),
        _fxPill(),
      ],
    );
  }
}

/// 🚨★★★ THE SHARED PILL — verbs that belong to no noun (⑰㉕, 유저 2026-08-12:
/// 「프레임알약 옆에 공용버튼 들어가는 알약만들고 거기」), standing over the
/// canvas on the edge its panel lies on.
///
/// 🗣️I-228 (유저 2026-12-24): 「공용알약만 버튼으로 묶고, 열면 항상
/// 열려있도록. 해당버튼 다시눌러서 닫지않는이상」 — 「캔버스쪽으로 알약으로서
/// 펼쳐진다는거야」: the bar's 「편집」 opens and shuts it
/// ([SharedPillScope]), the workspace seats it. ↩️It stood on the bar,
/// beside the frame pill, where an iPad held upright showed four of the
/// bar's 29 buttons.
///
/// It has **no name cell**, and that is the point: its verbs act on whatever
/// is selected, and a selection is not a thing with a menu. Giving it one
/// would have been a border drawn around a gap.
///
/// ⛔Three delete buttons died for this one: `delete-cut-button` in the cut
/// menu, `delete-layer-button` in the layer menu, and the loose
/// `timeline-delete-layer-button` beside it. Each was hard-wired to one
/// noun, which is why the same word did different things depending on where
/// you reached for it — and why nothing on the bar could delete a CUT while
/// the cut menu was closed.
///
/// ↩️The four ⚠️ below and the cel's line were this pill's OWN listeners;
/// every group hears them now ([toolbarGateNews],
/// a-gate-rebuilds-the-whole-toolbar), and each still says why.
/// ⚠️Subscribed to the ROW SELECTION, and it has to be.
///
/// The subject this pill asks for is mostly session state that arrives with
/// a notify — but ⑨'s row selection is a [ValueNotifier] on purpose (it
/// grows per pointer move, and a notify per move would rebuild every panel).
/// Without this the pill's `deleteSubject` was only re-read when something
/// ELSE happened to notify, so selecting rows left the one delete greyed
/// out — the state was right and the button had not looked again (㉞'s
/// shape, one floor up).
/// ⚠️And to the CURRENT ROW, for the same reason one floor along.
///
/// T25 moved Edit Instance in here, and it brought its subscription with
/// it: `currentRow` publishes through its own notifier WITHOUT a session
/// notify (it moves per press), so a baked button that only re-reads on a
/// session notify shows the answer from whichever row you were standing on
/// last. Dropping this listener while moving the button is exactly how
/// ㉞'s shape comes back, and the storyboard's transition row caught it
/// immediately — its Edit Instance is enabled by the HOST's answer about
/// the standing row and nothing else.
/// ⚠️It listens to ALL FOUR selection channels, not two.
///
/// The row selection and the standing row were enough while every button
/// here read a row or the playhead. The copy, cut and paste gates read the
/// clipboard's band — the cell band or the cut band — and a gate that is
/// not listened to is a button that lights one notify late. (Found first
/// by the deselect button's test, a live cell band leaving it dark, while
/// that button was here; it left this pill on 08-26.)
/// 🚨And it hears them through its KEY — the gates it shows — not bare
/// (2026-10-24, card the-whole-block-drag-has-no-door). A block moves as
/// the selection it is (UI-R8), so every step of a move, and every pointer
/// move of a sweep, moves the band heard here. Built again on each, with
/// the same key, the pill still dirtied the panel's layout scope: the
/// panel's whole host was laid out and painted again at every step of the
/// drag (F-244: a drag step is a tick). Every group hears its gates this
/// way now.
/// 🚨★★★AND THE THING A SELECTION IS NOT: WHETHER THE CEL HAS A DRAWING.
///
/// 「지금 무엇이 선택됐나」 is what this pill is for, but the gates in its
/// key do not only ask which rows and ranges are marked — they ask whether
/// the cel you are standing on has anything in it, and that changes
/// without any selection moving. 픽셀 비우기 empties the cel you are
/// already standing on; nothing else fired, so the buttons stayed lit over
/// a block the user had just cleared (유저 2026-08-27: 「인덱스 이동해서 그림
/// 사라진거 확인하더라도 버튼 여전히 활성화되있고」).
///
/// ⛔The PLAYHEAD was deliberately not among this pill's listeners. It
/// looked like the same hole, and it was not: removing the cel's line
/// reddened its test, removing a playhead line did not — the pill re-read
/// on a scrub through the rebuild the session's own notify carried. An
/// addition whose necessity cannot be shown is the shape that put
/// 「갱신된다」 into #1269 with no guard at all.
///
/// ↩️F-75 (유저 2026-09-11): the playhead half WAS a hole — one that
/// listener could never close. A committed seek is not a session notify,
/// and the bar around this pill was cached on its host's token, so a seek
/// between two drawn cels, equal on every other gate, reused the bar whole
/// and this pill never looked again. The answer travelled in the hosts'
/// tokens until the groups heard the seek themselves.
///
/// 🚨A ZONE PER GROUP, as the frame pill is: the verbs between two
/// dividers are built again for their own gates alone (card
/// the-shared-pill-is-first-built-on-the-first-stroke-after-launch,
/// 2026-11-20). ↩️The pill was one group on one key of every gate it
/// showed, so the first stroke on an empty cel — the 색 편집 head lighting
/// at pen-down (pen-up-dock-tail-Q2) — built all eleven verbs again, 72 of
/// the pill's 96 elements in the test VM.
class SharedCommandPill extends _PanelPills {
  const SharedCommandPill({
    super.key,
    required super.session,
    required super.panelContext,
    this.axis = Axis.horizontal,
    this.previewAxis = Axis.horizontal,
  });

  /// The way its buttons run: along the edge it stands on.
  final Axis axis;

  /// The way the panel's frames run — the Edit window draws its pictures so.
  final Axis previewAxis;

  /// How many buttons each group holds, the 색 편집 head before the last.
  static const int _editButtons = 2;
  static const int _clipButtons = 8;
  static const int _nudgeButtons = 4;

  /// How large it stands along [axis], known before it is laid out: whoever
  /// seats it asks ([CanvasEdgePill.rect]).
  static Size sizeAlongEdge(Axis axis) {
    const button = AppIconButtonSize.bar;
    return sizeAlong(
      axis,
      along:
          CanvasCapsule.barPillEnd * 2 +
          PillDivider.extent * 2 +
          extentAlong(axis, Size(button.minWidth, button.height)) *
              (_editButtons + _clipButtons + 1 + _nudgeButtons),
      across: CanvasCapsule.barPillHeight,
    );
  }

  /// A group's [buttons], [count] of them as [sizeAlongEdge] reckons.
  Widget _run(int count, List<Widget> buttons) {
    assert(buttons.length == count, 'the pill is seated for $count here');
    return Flex(
      direction: axis,
      mainAxisSize: MainAxisSize.min,
      children: buttons,
    );
  }

  @override
  Widget build(BuildContext context) => CanvasBarPill(
    keyValue: 'timeline-toolbar-shared-group',
    // 🚨Another pill where it runs another way: its groups are kept for what
    // they SHOW. ↩️One left open while its panel moved from the bottom to a
    // rail stood up with its buttons still lying, and was cut off at its own
    // width (F-770, 유저 2027-01-01: 「연채로 패널 이동하면 버그나서
    // 잘리는거같은데」).
    key: ValueKey((axis, previewAxis)),
    axis: axis,
    children: [
      _StaticCommandGroup(
        news: _news,
        zoned: true,
        gates: () => (
          AppText.settings.value.programLanguage,
          // T25: the fifth resident reads its own subject, for the same
          // reason the delete reads `deleteSubject` — the button's
          // enablement and what the press DOES have to come from one
          // answer.
          panelContext.canEditInstance,
          // I-18: 자동 이름 지정, likewise.
          panelContext.canAutoName,
        ),
        builder: (context) => _run(
          _editButtons,
          [
            // ⛔THE DESELECT IS NOT HERE. It was, for one round, and that made
            // TWO buttons called 선택 해제 wearing the same `Icons.deselect` —
            // this one letting go of the timeline's selections, `rail-deselect-
            // button` letting go of the marquee, and nothing on screen saying
            // which was which (유저 2026-08-27: 「선택해제 타임라인에 중복으로
            // 존재하는거」).
            //
            // The rail's is the one that stayed, and it lets go of the marquee
            // alone (유저 2026-10-14, I-40) — a tap lets go of the timeline's
            // selections (T10). ⚠️The 취소 button, if it is built, goes beside
            // THAT one; the note about holding its neighbour slot moved with
            // the button it was about.
            // Edit, then 자동 이름 지정 — their decisions at their rows
            // ([TimelinePillButtons.sharedEditButtons]).
            for (final button in _buttons.sharedEditButtons(
              context,
              onEditInstance: () => unawaited(
                editOnPanel(
                  context,
                  session,
                  panel: panelContext,
                  previewAxis: previewAxis,
                ),
              ),
            ))
              _pillButton(button),
          ],
        ),
      ),
      PillDivider(run: axis),
      _StaticCommandGroup(
        news: _news,
        zoned: true,
        gates: () => (
          AppText.settings.value.programLanguage,
          panelContext.deleteSubject,
          // ㉕: the three that joined the delete read their own gates.
          // T3 made it four — 잘라내기 asks the same question copy does.
          // B8: every gate is the PANEL's now — the timeline context
          // answers with the session getters this key used to name, the
          // storyboard's with its standing row, host answer included (the
          // side channel this key used to carry as its last entry).
          panelContext.canCutRun,
          panelContext.canCopyFrame,
          panelContext.canPasteLinkedFrame,
          panelContext.canPasteIndependentFrame,
          // I-45: the link-independent button, from its own one answer.
          panelContext.canUnlink,
          // F-455: 복제, likewise.
          panelContext.canDuplicate,
          // I-78: 병합, likewise.
          panelContext.canMerge,
        ),
        builder: (context) => _run(
          _clipButtons,
          [
            // Cut to delete — their decisions at their rows
            // ([TimelinePillButtons.sharedClipButtons]).
            for (final button in _buttons.sharedClipButtons(
              context,
              onDeleteRowSelection: () =>
                  unawaited(deleteRowSelectionWithDialog(context, session)),
            ))
              _pillButton(button),
          ],
        ),
      ),
      PillDivider(run: axis),
      // 🚨THE TWO PIXEL VERBS, on THIS pill.
      //
      // 유저 2026-08-10 put ③ here in the first place — 「다만 이 버튼은
      // 타임라인에 두는게 나을듯」 — and the reason holds for both: the
      // selection that decides HOW MANY drawings change is the frame range,
      // and it is drawn here. A button belongs beside the thing that
      // decides how much it does. The marquee only decides how much of ONE
      // drawing.
      //
      // ⚠️They sit after the delete rather than beside the deselect, whose
      // neighbour slot is held for the 취소 button (see there).
      //
      // ⛔Dimmed with nothing to act on, never hidden.
      //
      // ✅ONE BUTTON, FOUR VERBS (유저 2026-08-27, I-8-Q3/Q4): 「그걸 하나의
      // 버튼으로 넣어서 앵커팝오버로 열리도록 한 버튼으로. 색 편집 버튼이란
      // 느낌? 그 안에 색관련 편집버튼 존재하는느낌」 — and 「기존에 있던
      // 색변환이랑 픽셀삭제 그 버튼 안에 들어가는거 잊지말고」.
      //
      // The head RUNS NOTHING. 색 편집 is a category, not a verb, so a
      // press that also did one of its verbs would be one button answering
      // two questions. The retired buttons' key strings live on as the
      // menu items', so tests only gain a menu-open tap.
      _StaticCommandGroup(
        news: _news,
        zoned: true,
        // The 색 편집 head reads the gate its rows open behind.
        gates: () => (
          AppText.settings.value.programLanguage,
          session.pixelVerbs.canOpenColourEdit,
        ),
        // The head as the row a press menu lists
        // ([TimelinePillButtons.colourEditButton]); a press opens its rows
        // under it, with the list's heading.
        builder: (context) {
          final row = _buttons.colourEditButton(context).row;
          return _iconButton(
            key: ValueKey<String>(row.keyValue),
            tooltip: row.label,
            icon: row.icon!,
            onPressed: row.enabled
                ? () => showPanelFlyout(
                    context,
                    entries: _menus.colourEdit(context),
                    onDismissed: ColourEditRows(session).closed,
                  )
                : null,
          );
        },
      ),
      _StaticCommandGroup(
        news: _news,
        zoned: true,
        gates: () => (
          AppText.settings.value.programLanguage,
          session.pixelVerbs.canNudge,
        ),
        builder: (context) => _run(
          _nudgeButtons,
          [
            for (final button in _buttons.nudgeButtons(context))
              flyoutRowButton(button.row),
          ],
        ),
      ),
    ],
  );
}
