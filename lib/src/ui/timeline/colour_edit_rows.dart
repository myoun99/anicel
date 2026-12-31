import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/pixel_clipboard_verb.dart';
import '../../models/pixel_verb_settings.dart';
import '../../services/cel_pixel_overwrite.dart' show CelPixelVerb;
import '../../services/command.dart' show PressedStep;
import '../brush/tool_glyph.dart'
    show HeldToolGlyph;
import '../dialogs/app_progress_dialog.dart' show AppWaitWindow;
import '../dialogs/behind_the_wait_window.dart';
import '../dialogs/unread_cel_window.dart' show takePastAnUnreadPicture;
import '../editor_session_manager.dart';
import '../paste_outside_picture.dart' show bringTheOutsidePicture;
import '../shortcuts/editor_action_icons.dart'
    show editorActionGlyph, editorActionIcon;
import '../shortcuts/editor_action_registry.dart';
import '../shortcuts/editor_shortcut_scope.dart';
import '../text/app_strings.dart';
import '../widgets/boolean_dot.dart' show BooleanDotButton;
import '../widgets/color_swatch_button.dart' show ColorSwatchButton;
import '../widgets/field_slider.dart';
import '../widgets/icon_button_box.dart' show AppIconButtonSize;
import '../widgets/panel_flyout.dart';
import 'toolbar_panel_context.dart' show toolbarGateNews;

/// The 색 편집 list's rows, on [session] — what the shared pill's 색 편집
/// button opens ([TimelineBarMenus.colourEdit]), and what the canvas's pill
/// under a finished selection lays out as buttons of its own.
///
/// 🗣️I-191 (유저 2026-12-03, through 관제): 「색 편집항목은 색편집버튼을
/// 누른거마냥 팝오버를 뜨게하는게아니고, 버튼 쭉 나열하되, 추가 조작이
/// 필요한항목만 눌러서 추가 팝오버 띄우도록」 — so the rows are built in ONE
/// place, and the pill reads each row's name, icon, key and gate, and
/// presses it, from the same item the menu shows. ↩️They were
/// [TimelineBarMenus]' own, which only the timeline's bar could ask.
class ColourEditRows {
  const ColourEditRows(this.session);

  final EditorSessionManager session;

  /// The verbs that work with the colour, then — past the divider — the
  /// ones that work with the pixels, 픽셀 비우기 first and the clipboard
  /// rows under it. [context] is where a row's wait window goes up.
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
  List<PanelFlyoutEntry> rows(BuildContext context) => [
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
        icon: editorActionIcon(pixelClipboardActionIdFor(verb)),
        shortcuts: [pixelClipboardActionIdFor(verb)],
        enabled: session.pixelVerbs.canRunPixelClipboardVerb(verb),
        onSelected: () => _behindTheWaitWindow(
          context,
          pixelClipboardActionIdFor(verb),
          () => session.pixelVerbs.pixelClipboardVerbStep(verb),
          blocks: () => session.pixelVerbs.pixelClipboardVerbCels(verb),
          outside: session.pixelVerbs.laysTheOutsidePicture(verb),
        ),
      ),
  ];

  /// What the rows' gates move with — the bar's own channels, which every
  /// one of them reads ([toolbarGateNews]).
  Listenable get news => toolbarGateNews(session);

  /// Every value the rows show that can move — the language their names
  /// print in and each row's gate, in [rows]' order: what a holder that
  /// lays them out is built again for when [news] arrives. The clipboard
  /// rows' are joined into one string: a slice compares by value, and a
  /// list compares by identity.
  Object gates() => (
    AppText.settings.value.programLanguage,
    session.pixelVerbs.canRunPixelVerb,
    [
      for (final verb in PixelClipboardVerb.values)
        session.pixelVerbs.canRunPixelClipboardVerb(verb),
    ].join(),
  );

  /// The list's window gone with nothing chosen: its preview goes with it —
  /// 🗣️I-164: 「그 색 편집 앵커창 나가면 사라짐. 즉 체크해제됨」. A row
  /// chosen ends it where its step lands ([_behindTheWaitWindow]).
  ///
  /// The window is the bar's flyout, the level a press menu opens, or a
  /// row's own from the canvas's pill — told alike.
  void closed() => session.pixelVerbPreview.verb = null;

  /// The press [pressed] makes, a row of the colour edit list, behind the
  /// wait window under [actionId]'s name when it lands on more than one of
  /// [blocks] (F-566) — and past a picture it reads that would not read
  /// this moment ([takePastAnUnreadPicture]: 픽셀 복사 · 잘라내기's cel),
  /// made and pressed anew once it reads (the door takes it anew).
  ///
  /// 🗣️I-164: the list's preview is over once a row is chosen — 「그 색 편집
  /// 앵커창 나가면 사라짐」 — and it goes where the row's step lands, so the
  /// canvas never shows the cels as they were between the two.
  ///
  /// [outside]: the step lays the picture copied elsewhere — there is
  /// nothing to lay until that has been read, so it waits for all of what is
  /// ahead, behind the window on one cel too
  /// ([workAheadBehindTheWaitWindow]); and where it did not come, that is
  /// said ([bringTheOutsidePicture]).
  void _behindTheWaitWindow(
    BuildContext context,
    String actionId,
    PressedStep Function() pressed, {
    required Iterable<Object> Function() blocks,
    bool outside = false,
  }) => unawaited(
    takePastAnUnreadPicture(
      context,
      unread: session.unreadPictures,
      () {
        final made = pressed();
        void step() {
          made.step();
          closed();
        }

        final window = AppWaitWindow.working(editorActionLabel(actionId));
        if (made.ahead case final ahead? when outside) {
          return bringTheOutsidePicture(
            context,
            () => workAheadBehindTheWaitWindow(
              context,
              step,
              window: window,
              ahead: ahead,
            ),
          );
        }
        return takeBehindTheWaitWindow(
          context,
          (ahead: made.ahead, step: step),
          window: window,
          blocks: blocks(),
        );
      },
    ),
  );

  /// One of the overwrite verbs' rows, with the knob its verb runs by.
  PanelFlyoutItem _pixelVerbRow(
    BuildContext context,
    CelPixelVerb verb,
  ) => PanelFlyoutItem(
    keyValue: switch (verb) {
      // The retired buttons' own key strings, kept.
      CelPixelVerb.replaceTargetColour => 'shared-replace-target-colour-button',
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
    // I-192: the fill's bucket is held in the hand chosen, as the tool's own
    // button wears it.
    glyph: _heldFaces[verb],
    icon: switch (verb) {
      CelPixelVerb.replaceTargetColour || CelPixelVerb.replaceColour => null,
      CelPixelVerb.keepColour ||
      CelPixelVerb.clearPixels ||
      CelPixelVerb.binarize ||
      CelPixelVerb.deleteColour => editorActionIcon(pixelVerbActionIdFor(verb)),
    },
    shortcuts: [pixelVerbActionIdFor(verb)],
    enabled: session.pixelVerbs.canRunPixelVerb,
    onSelected: () => _behindTheWaitWindow(
      context,
      pixelVerbActionIdFor(verb),
      () => session.pixelVerbs.pixelVerbStep(verb),
      blocks: session.pixelVerbs.pixelVerbCellKeys,
    ),
    // 🗣️I-13: 2치화's cut (09-11) and the colour verbs' reach (Q4 = a), each
    // in its own row — the value the row's command runs with.
    knob: _previewed(verb, switch (verb) {
      CelPixelVerb.replaceTargetColour => _targetKnob(context),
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

  /// 대상 색 변환's knob: the colour it turns, a chip that opens the app's
  /// colour window, then its reach — 🗣️I-235-Q1 (유저 2026-12-22): 「줄에
  /// 대상 색 칩을 둔다」, kept in the app's settings as the reach is.
  PanelFlyoutKnob _targetKnob(BuildContext context) {
    final reach = _byteKnob(
      context,
      'shared-replace-target-colour-tolerance',
      lowest: 0,
      read: (settings) => settings.replaceTargetTolerance,
      write: (settings, byte) =>
          settings.copyWith(replaceTargetTolerance: byte),
    );
    PixelVerbSettings picked(int argb) =>
        PixelVerbSettings.settings.value.copyWith(targetColour: argb);
    return PanelFlyoutKnob(
      listenable: PixelVerbSettings.settings,
      width: ColorSwatchButton.diameter + 4 + reach.width,
      builder: (context) => Row(
        spacing: 4,
        children: [
          ColorSwatchButton(
            keyValue: 'shared-replace-target-colour',
            tooltip: editorActionLabel(
              pixelVerbActionIdFor(CelPixelVerb.replaceTargetColour),
            ),
            color: PixelVerbSettings.settings.value.targetColour,
            currentColorOf: () => session.pixelVerbs.currentArgb,
            defaultColor: PixelVerbSettings.defaultTargetColour,
            onChanged: (argb) =>
                PixelVerbSettings.settings.value = picked(argb),
            onSettled: () => session.appSettings.setPixelVerbSettings(
              PixelVerbSettings.settings.value,
            ),
          ),
          SizedBox(width: reach.width, child: reach.builder(context)),
        ],
      ),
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

/// The verbs whose row wears a drawn glyph: the fill's bucket, as the tool's
/// own button wears it, held in the hand chosen. Made once, as the const
/// glyphs they were: the canvas's pill wears the very glyph its list's row
/// names. ↩️색 유지 wore the eyedropper's dropper till 2026-12-31: a drop with
/// a tick is no tool in the hand.
final Map<CelPixelVerb, Widget> _heldFaces = {
  for (final verb in [
    CelPixelVerb.replaceTargetColour,
    CelPixelVerb.replaceColour,
  ])
    verb: HeldToolGlyph(editorActionGlyph(pixelVerbActionIdFor(verb))!),
};
