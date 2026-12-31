import 'package:flutter/foundation.dart';

import '../../models/app_language.dart';
import '../../models/exposure_instruction.dart' show InstructionStrength;
import '../../models/timesheet_info.dart'
    show TimesheetHeaderField, WorkPicture;
import '../../models/sheet_form_fitting.dart' show SheetFormNumber;
import '../../models/timesheet_sheet_kind.dart';
import '../../models/xdts_viewer_sheet.dart';
import '../../services/persistence/save_stretch.dart';
import '../../services/unread_parts.dart';
import '../audio/sound_cannot_play.dart' show SoundCannotPlay;

/// The LIVE program/notation languages, app-wide — the same shape
/// [AppColors.accentSettings] uses, and for the same reason: widgets deep
/// in the canvas have no session to ask, and a string that ignores the
/// language setting is a bug wherever it appears.
///
/// The session restores and persists this; it is never disposed, because
/// it outlives any one session (tests build several).
abstract final class AppText {
  static ValueNotifier<AppLanguageSettings> get settings =>
      AppLanguageSettings.settings;

  /// The PROGRAM-language table, read at call time.
  static AppStrings get strings =>
      AppStrings.of(settings.value.programLanguage);

  /// The NOTATION-language table, read at call time: every word a file an
  /// export writes carries — a Photoshop document's row names too (F-485,
  /// 유저 2026-10-27: 「출력물 언어, 표기용 언어에 맞춤」).
  static AppStrings get notation =>
      AppStrings.of(settings.value.notationLanguage);

  /// The PROGRAM language itself — for the vocabularies that localize
  /// through their own `labelFor` (blend modes, effect kinds) instead of
  /// through a string key.
  static AppLanguage get language => settings.value.programLanguage;

  /// The device's preferred languages, in its own order: what the running
  /// app speaks by where its user has saved no language
  /// ([AppLanguageSettings.ofDevice]) — asked by the launch before its
  /// first frame, and by the session's restore.
  ///
  /// ⛔MUTANT SURVIVES: every test injects the device — one that read the
  /// operating system would pass or fail by the machine it ran on — so
  /// emptying this list stays green. It is the one line only the real app
  /// exercises.
  static Iterable<String> deviceLanguageTags() => [
    for (final locale in PlatformDispatcher.instance.locales)
      locale.toLanguageTag(),
  ];
}

/// PROGRAM-language strings (UI-R10 #7): what the app chrome reads in.
/// Coverage rolls out incrementally — panels adopt entries as they get
/// touched; untabled strings simply stay English in the widgets.
enum AppStrings {
  _en._(_enValues),
  _ja._(_jaValues),
  _ko._(_koValues),
  _fr._(_frValues),
  _zhHans._(_zhHansValues),
  _zhHant._(_zhHantValues);

  const AppStrings._(this._values);

  /// This language's OWN entries. A key absent here falls back to English,
  /// which is what makes a PARTIAL translation legal: the previous table
  /// required every language to answer every string before the app would
  /// compile, so adding one string meant editing six places and coverage
  /// stalled at 77 entries while the app carried some four hundred.
  final Map<String, String> _values;

  String _s(String key) => _values[key] ?? _enValues[key]!;

  /// The shortcut registry's action label. The registry is `const`, so it
  /// cannot hold a translated string — it holds the id and its own English
  /// wording, and that wording IS the English row: no entry is tabled for
  /// `en`, which is why this falls back to [fallback] rather than to
  /// [_enValues]. Keeps the app's action names in exactly one place.
  String shortcutLabel(String actionId, String fallback) =>
      _values['shortcutAction.$actionId'] ?? fallback;

  /// Same contract for a shortcut window shelf's name (`ShortcutShelf`), by
  /// the enum value's `name`: the English is the shelf's own.
  String shortcutShelfName(String shelf, String fallback) =>
      _values['shortcutShelf.$shelf'] ?? fallback;

  /// And for a shortcut preset's name (I-63), by the enum value's `name`: the
  /// English is the preset's own. The app's own name is one word in every
  /// language, so the anicel preset has no row anywhere.
  String shortcutPresetName(String preset, String fallback) =>
      _values['shortcutPreset.$preset'] ?? fallback;

  /// A menu entry's wording, by the stable id the menu bar already keys its
  /// widgets with. Same fallback contract as [shortcutLabel]: English lives
  /// at the call site, the other languages here. An id left untabled — the
  /// play/pause entry, whose label flips with playback state — simply keeps
  /// the label it was given.
  String menuLabel(String id, String fallback) =>
      _values['menuAction.$id'] ?? fallback;

  /// The OS's clipboard, as the list that opens a picture off it names it —
  /// and as the row a pasted one comes in on is named.
  String get clipboardName => menuLabel('file-open-clipboard', 'Clipboard');

  /// 색 라벨의 공정·수정 이름과 축약어(I-4).
  ///
  /// 🚨★★★Same contract as [menuLabel]: the ENGLISH wording lives at the call
  /// site — here, the enum in `models/` — and the other languages live in
  /// these tables. It has to work that way round: `models` may not import
  /// `ui/` (the dependency-direction test enforces it), so the model holds
  /// the stable key and its own words, and translation is a lookup by key.
  ///
  /// 유저 2026-08-28: 「프로그램 언어에따라 **로컬라이즈 안되니까** 해주고」 —
  /// the names were hardcoded Korean, so a Japanese UI read 「ラベルなし」
  /// next to 「용지」.
  String layerProcessName(String key, String fallback) =>
      _values['layerProcess.$key'] ?? fallback;

  String layerProcessAbbrev(String key, String fallback) =>
      _values['layerProcessAbbrev.$key'] ?? fallback;

  String layerReviseName(String key, String fallback) =>
      _values['layerRevise.$key'] ?? fallback;

  String layerReviseAbbrev(String key, String fallback) =>
      _values['layerReviseAbbrev.$key'] ?? fallback;

  /// A blend mode's name, by the enum value's `name` — ONE family for the
  /// layer, brush and dual-tip blends, whose separable modes share names, so
  /// a row serves every list that offers it. Same contract as
  /// [layerProcessName]: the English is the model's, the rest are here.
  ///
  /// 🚨유저 2026-09-15 (blend-mode-names-language-Q1): 「블렌드 모드도 모든
  /// 언어로 번역」 — reversing the 07-22 rule (ja localized first, every other
  /// language the shared English) for every name a model carries. The ko, fr
  /// and zh words are each language's Photoshop blend list; ja keeps the Clip
  /// Studio words the models carried.
  String blendModeName(String name, String fallback) =>
      _values['blendMode.$name'] ?? fallback;

  /// An effect kind's name, by its `jsonValue` — the same reversal.
  String effectKindName(String key, String fallback) =>
      _values['effectKind.$key'] ?? fallback;

  /// An effect category's name, by its `name` — that language's After
  /// Effects', the English its enum keeps where a table has none.
  String effectCategoryName(String key, String fallback) =>
      _values['effectCategory.$key'] ?? fallback;

  /// An app's own preset's name, by its key (`AppFxPreset.jsonValue`) — the
  /// English its enum keeps where a table has none.
  String appFxPresetName(String key, String fallback) =>
      _values['fxPreset.$key'] ?? fallback;

  /// An effect parameter's lane name, by the id its spec carries — F-37
  /// (유저 2026-09-15, F-37-Q1: 「전부 번역 — 레인 이름도 한국어로」), on the
  /// contract [effectKindName] follows.
  String effectParameterName(String id, String fallback) =>
      _values['effectParameter.$id'] ?? fallback;

  /// What the values that stand together in an effect are called, by the
  /// part's id — the contract [effectKindName] follows.
  String effectPartName(String id, String fallback) =>
      _values['effectPart.$id'] ?? fallback;

  /// A word of a menu parameter, by its id (I-132-Q6) — the contract
  /// [effectKindName] follows.
  String effectChoiceName(String id, String fallback) =>
      _values['effectChoice.$id'] ?? fallback;

  /// A key side's kind, by the enum value's `name` (I-89 ②) — the contract
  /// [layerProcessName] keeps: the English is the model's, the rest are
  /// here. ↩️Rows of their own (`keyInterpolationLinear` · `…Hold`) while the
  /// key window offered two of them.
  String keySideKindName(String name, String fallback) =>
      _values['keySideKind.$name'] ?? fallback;

  String keyPathKindName(String name, String fallback) =>
      _values['keyPathKind.$name'] ?? fallback;

  /// What an fx reads its keys by (I-120-Q10), by the enum value's `name` —
  /// the contract [keySideKindName] keeps.
  String fxBasisName(String name, String fallback) =>
      _values['fxBasis.$name'] ?? fallback;

  /// A selection mode's name, by the enum value's `name` — the same reversal;
  /// the ko rows are the user's own words (R26 #16).
  String selectionModeName(String name, String fallback) =>
      _values['selectionMode.$name'] ?? fallback;

  /// What an import could not do, by the key the warning carries — the same
  /// contract as [blendModeName]: the English is the model's own wording and
  /// lives at the call site, the other languages are here, and a key no
  /// table answers falls back to that English (F-124, 2026-09-16).
  String importWarning(String key, String fallback) =>
      _values['importWarning.$key'] ?? fallback;

  /// Why a cut folder's parse dropped a file, by `ExclusionReason.name`.
  String exclusionReason(String key, String fallback) =>
      _values['exclusionReason.$key'] ?? fallback;

  /// A file type's name in the save window, by the extensions it writes —
  /// the contract of [importWarning]: the English is the group's own label
  /// (`file_type_groups.dart`), the other languages are here (F-273).
  String fileTypeLabel(String extensions, String fallback) =>
      _values['fileType.$extensions'] ?? fallback;

  String get programLanguageLabel => _s('programLanguageLabel');
  String get notationLanguageLabel => _s('notationLanguageLabel');
  String get programLanguageHelp => _s('programLanguageHelp');
  String get notationLanguageHelp => _s('notationLanguageHelp');

  /// The launch splash's stages, in the order they run (I-106, user
  /// 2026-10-21: 「투명하게 하고있는걸 보여주면되. 시간이 매우 짧더라도」).
  String get launchStageEngine => _s('launchStageEngine');
  String get launchStagePlugins => _s('launchStagePlugins');
  String get launchStageApp => _s('launchStageApp');
  String get launchStageFirstFrame => _s('launchStageFirstFrame');

  /// The line of the wait window a launch stands behind once its first
  /// screen is drawn, till all the app compiles ahead of the engine is
  /// compiled (`appEngineGetsReady`) —
  /// under [launchStageApp], the stage it is still in, as its title
  /// (🗣️유저 2026-11-11: 「그냥 여는중? 뭐 그런 로딩 안내창있잖아. 그거
  /// 공용창 띄워서 입력 막게하는게 베스트」).
  String get launchProgressRunning => _s('launchProgressRunning');

  /// The window the app opens at launch (유저 2026-10-28: 「앱 실행시 앱
  /// 설명 넣고싶어. 다음부터 표시안함버튼있고」) — its words are the bundled
  /// files' (`LaunchNoticeSection`); these are its frame.
  String get launchNoticeTitle => _s('launchNoticeTitle');
  String get launchNoticeDontShowAgain => _s('launchNoticeDontShowAgain');

  /// The button that opens the what's-new on the site, where its pictures
  /// are.
  String get launchNoticeSeePictures => _s('launchNoticeSeePictures');

  /// A page of ours no browser would open: where it is.
  String pageNotOpened(String address) =>
      _s('pageNotOpenedTemplate').replaceAll('{address}', address);

  /// The usage statistics' one switch (I-70), in Preferences ▸ System, and
  /// what it sends, as its tooltip.
  String get usageStatsSend => _s('usageStatsSend');
  String get usageStatsHelp => _s('usageStatsHelp');

  /// The usage statistics' question at launch (유저 2026-10-29: 「따로 묻는
  /// 작은 창」): the ask, then [usageStatsHelp], then where it changes.
  String get usageStatsTitle => _s('usageStatsTitle');
  String get usageStatsAsk => _s('usageStatsAsk');
  String get usageStatsChangeLater => _s('usageStatsChangeLater');
  String get usageStatsDontSend => _s('usageStatsDontSend');
  String get usageStatsDoSend => _s('usageStatsDoSend');

  /// The first launch's window (I-144, 유저 2026-10-29): the display
  /// settings picked before anything else, and where they change later.
  String get firstRunTitle => _s('firstRunTitle');
  String get firstRunChangeLater => _s('firstRunChangeLater');
  String get firstRunStart => _s('firstRunStart');
  String get firstRunPenHeading => _s('firstRunPenHeading');
  String get firstRunTabletStandard => _s('firstRunTabletStandard');
  String get firstRunPaperGoes => _s('firstRunPaperGoes');

  /// The timeline/timesheet gap empty state.
  String get noCutSelected => _s('noCutSelected');

  /// R26 #35/#13 — the shared CURSOR NOTICES: every refused action says
  /// why, right where the user is looking.
  String get noticeNoFrameHere => _s('noticeNoFrameHere');
  String get noticeNothingToCut => _s('noticeNothingToCut');

  /// The conte's pen on a cut with no conte row to draw into, while
  /// 「프레임 자동 생성」 is off (유저 2026-09-30, H51: 「콘티레이어없으면
  /// 프레임이 없다고뜨는데 … 콘티레이어가 없다고」).
  String get noticeNoConteLayer => _s('noticeNoConteLayer');

  /// A press on the conte paper's DIALOGUE where no row would keep a line.
  String get noticeNoSeLayer => _s('noticeNoSeLayer');

  /// R27 #16: the refusal is about the LAYER, not the section — the CAM
  /// section is no longer uniformly undrawable in the user's model.
  String get noticeLayerNotDrawable => _s('noticeLayerNotDrawable');

  /// F-242: a row that could be drawn on, with its eye (or a folder's above
  /// it) off — its cel is there, only hidden.
  String get noticeLayerHidden => _s('noticeLayerHidden');

  /// Synced attach rows look like blocks but own no timing — a grab
  /// redirects to the owner (the synced-block UI's cursor guidance).
  String get noticeEditAttachOwner => _s('noticeEditAttachOwner');

  /// A press on a free attach row's arrow that cannot turn it synced: its
  /// blocks are not its base's (I-229).
  String get noticeAttachNotSynced => _s('noticeAttachNotSynced');

  /// How many blocks, keys and transitions of a copy a paste had no row or
  /// no room for: the rest went down.
  String noticePasteLeftOut(int count) => _count('noticePasteLeftOut', count);

  /// Shared dialog verbs — tabled once, reused by every dialog that
  /// adopts localization.
  String get commonCancel => _s('commonCancel');
  String get commonApply => _s('commonApply');
  String get commonRefresh => _s('commonRefresh');
  String get commonClose => _s('commonClose');

  /// The disclosure heading over the files a notice is about (유저
  /// 2026-08-29: 「해당 파일들이라는 항목으로 접기 펼치기 가능하게」).
  String get commonAffectedFiles => _s('commonAffectedFiles');
  String get commonYes => _s('commonYes');
  String get commonNo => _s('commonNo');
  String get leftSaveTitle => _s('leftSaveTitle');
  String leftSaveAsk(String name) =>
      _s('leftSaveAskTemplate').replaceAll('{name}', name);

  /// F-10: the title of the shared notice window that replaced the
  /// bottom-of-screen message strip.
  String get commonNotice => _s('commonNotice');


  String get tlSharedColourEdit => _s('tlSharedColourEdit');

  /// The layer colour's last row: the row's two colours kept as the ones a
  /// row is first shown in.
  String get tlLayerColorKeepAsDefault => _s('tlLayerColorKeepAsDefault');

  /// The window the layer colour presets are kept in, its add, and what
  /// bringing one in says.
  String get layerColorPresetsTitle => _s('layerColorPresetsTitle');
  String get layerColorPresetAdd => _s('layerColorPresetAdd');
  String layerColorPresetBrought(String name) =>
      _s('layerColorPresetBroughtTemplate').replaceAll('{name}', name);

  /// R27 #31: the export window's empty state — the project has no cuts
  /// at all (standing in a GAP is not this; that anchors on the first cut).
  String get exportNoCuts => _s('exportNoCuts');
  /// The render queue and the presets with nothing in them — one short line
  /// each (유저 2026-09-15, empty-state-law-Q1).
  String get exportQueueEmpty => _s('exportQueueEmpty');
  String get exportPresetsEmpty => _s('exportPresetsEmpty');

  // --- The audio program's UI (Preferences ▸ Audio, 2D + AUDIO-PRO R4) ---
  String get audioOffsetTitle => _s('audioOffsetTitle');
  String get audioOffsetHelp => _s('audioOffsetHelp');
  String get audioOffsetLabel => _s('audioOffsetLabel');

  /// The A/V offset unit dropdown's frame entry ('ms' is universal).
  String get audioUnitFrames => _s('audioUnitFrames');
  String get audioDevicesTitle => _s('audioDevicesTitle');
  String get audioDevicesHelp => _s('audioDevicesHelp');
  String get audioOutputLabel => _s('audioOutputLabel');
  String get audioInputLabel => _s('audioInputLabel');
  String get audioSystemDefault => _s('audioSystemDefault');

  /// Appended to a device name: '{name}{suffix}'.
  String get audioDeviceDefaultSuffix => _s('audioDeviceDefaultSuffix');
  String get audioDeviceMissingSuffix => _s('audioDeviceMissingSuffix');
  String get audioSyncInspectorTitle => _s('audioSyncInspectorTitle');

  // --- Guide voice recording (AUDIO-PRO R5) ---
  String get recordVoiceTooltip => _s('recordVoiceTooltip');
  String get recordVoiceStopTooltip => _s('recordVoiceStopTooltip');
  String get recordMicOpenFailed => _s('recordMicOpenFailed');
  String get recordMicPermissionDenied => _s('recordMicPermissionDenied');
  String get recordMicNotAllowed => _s('recordMicNotAllowed');

  /// A take whose microphone went ([TakeMicrophone]): the default went on
  /// with it, or nothing did.
  String get recordMicStandIn => _s('recordMicStandIn');
  String get recordMicGone => _s('recordMicGone');

  // --- Capture chain (REC1-D) ---
  String get recordTakeClipped => _s('recordTakeClipped');
  String get recordClipMarkerTooltip => _s('recordClipMarkerTooltip');

  /// D26: the crossing-fade refusal warning (red corner marker's hover
  /// text) — the sanctioned exception to the no-explanatory-UI rule.
  String get tlTransitionCrossingWarning => _s('tlTransitionCrossingWarning');

  /// An O.L's name on the transition row — not the user's to set (F-229,
  /// 유저: 「이름부분은 그냥 컷O.L. 일본어론 カットO.L」). 🗣️F-339 (유저
  /// 2026-10-11): 「O.L 오르쪽에 . 이라는 의문의 점이 있음. 그리고 컷이랑
  /// O.L이랑 띄우도록. 관련된것도 규칙 마찬가지」 — the term the word ends
  /// in is the vocabulary's `O.L`; ↩️the dot was the sentence's.
  String get tlTransitionCutOl => _s('tlTransitionCutOl');
  String get audioMicGainLabel => _s('audioMicGainLabel');
  String get audioInputChannelLabel => _s('audioInputChannelLabel');
  String get audioInputChannelDevice => _s('audioInputChannelDevice');
  String get audioInputChannelMonoMix => _s('audioInputChannelMonoMix');
  String get audioInputChannelLeft => _s('audioInputChannelLeft');
  String get audioInputChannelRight => _s('audioInputChannelRight');
  String get audioClippingNoticeLabel => _s('audioClippingNoticeLabel');

  /// The RNNoise toggle (voice-only by design: dialogue ON, foley OFF).
  String get audioDenoiseLabel => _s('audioDenoiseLabel');
  String get audioInputMeterLabel => _s('audioInputMeterLabel');

  /// The app's consent to the microphone (I-133).
  String get audioMicrophoneAllowedLabel => _s('audioMicrophoneAllowedLabel');
  String get audioTestSoundLabel => _s('audioTestSoundLabel');

  // --- ADR cueing (REC1-E) ---
  String get audioCountInLabel => _s('audioCountInLabel');
  String get audioCueBeepsLabel => _s('audioCueBeepsLabel');
  String get audioStreamerLabel => _s('audioStreamerLabel');
  String get recordNothingRecording => _s('recordNothingRecording');
  String get recordTakeEmpty => _s('recordTakeEmpty');
  String get recordPlacementFailed => _s('recordPlacementFailed');
  String get recordKeptInPool => _s('recordKeptInPool');

  /// '{count}' is replaced with the dropped-frame count.
  String get recordDroppedFramesTemplate => _s('recordDroppedFramesTemplate');

  // --- Mix controls (AUDIO-PRO R1; the S row's speaker, F-577) ---
  String get audioGainLabel => _s('audioGainLabel');
  String get audioPanLabel => _s('audioPanLabel');
  String get audioMute => _s('audioMute');

  // --- The fps-change audio notice (EXPORT-AUDIO ④) ---
  /// '{from}'/'{to}' are replaced with the rate labels.
  String get fpsAudioTitleTemplate => _s('fpsAudioTitleTemplate');
  String get fpsAudioBody => _s('fpsAudioBody');
  String get fpsAudioKeep => _s('fpsAudioKeep');
  String get fpsAudioPull => _s('fpsAudioPull');

  // --- Send feedback (I-139): the two forms the window chooses between ---
  String get feedbackTextOnly => _s('feedbackTextOnly');
  String get feedbackWithFiles => _s('feedbackWithFiles');

  // --- The pending selection-move prompt (R17-①) ---

  /// Closes an open polygon outline. A tablet has no Enter key, so the
  /// confirm has to be reachable as a button too (the same reason the
  /// deselect button exists).
  String get selectionClosePolygon => _s('selectionClosePolygon');

  /// 선택 반전 (I-23) — the selection tool's settings button that selects
  /// what is not selected, out to the pasteboard wall.
  String get selectionInvert => _s('selectionInvert');
  String get selectionInvertInCanvas => _s('selectionInvertInCanvas');
  String get toolSelectionMode => _s('toolSelectionMode');

  // --- Shared window verbs (the AppWindow action row) ---
  String get commonSave => _s('commonSave');

  /// A block window's primary button (`InstanceEditDialogShell`, F-584);
  /// the windows that write settings keep [commonSave].
  String get commonOk => _s('commonOk');

  String get commonDelete => _s('commonDelete');
  String get commonAdd => _s('commonAdd');
  String get commonRename => _s('commonRename');
  String get commonLink => _s('commonLink');
  String get commonPreview => _s('commonPreview');

  // --- The rename family (AppPromptDialog) ---

  /// A timeline button's window names what it does and, in brackets,
  /// what it does it to — 🗣️I-24-open-entry (유저 2026-10-01): 「노출 길이
  /// 설정 (프레임), 노출 길이 설정 (컷) 이렇게 하자 … 컷이름같은거
  /// 안써도되 … 이 규칙은 다른 타임라인 버튼도 동일하게. 이름편집같은거.
  /// 이름 편집 (레이어) 이렇게」. The KIND of thing, never its own name.
  String windowTitleOn(String action, String target) =>
      _s('windowTitleTemplate')
          .replaceAll('{action}', action)
          .replaceAll('{target}', target);

  /// ↩️Each window wore its own title (「레이어 이름 변경」 …) and a cap
  /// over its field that said it again (「레이어 이름」) — 「텍스트편집위에
  /// 레이어 이름이나 프레임 이름이란 텍스트 필요없음」.
  String get editNameAction => _s('editNameAction');
  String get renameLayerEmpty => _s('renameLayerEmpty');
  String get renameCutEmpty => _s('renameCutEmpty');

  /// A drawing guide's name — the label the overlay paints over its axis,
  /// so an empty one has nothing to draw and is refused.
  String get renameGuideTitle => _s('renameGuideTitle');
  String get renameGuideField => _s('renameGuideField');
  String get renameGuideEmpty => _s('renameGuideEmpty');

  /// The cut's note — empty is allowed, it CLEARS the note.

  /// A conte panel's words — the sheet's content column (I-219).
  String get editConteWordsAction => _s('editConteWordsAction');

  // --- Confirmations ---
  String get deleteLayerTitle => _s('deleteLayerTitle');

  /// '{name}' is replaced with the layer name.
  String get deleteLayersMessage => _s('deleteLayersMessage');
  String get deleteLayersHeading => _s('deleteLayersHeading');
  String get deleteEffectsHeading => _s('deleteEffectsHeading');
  String get frameNameConflictTitle => _s('frameNameConflictTitle');

  /// Reads right for one frame or many (I-18: 「단일 변경만 대응하는게
  /// 아니라 복수 대응을 기본으로」) — the frames are the list under it.
  String get frameNameConflictBody => _s('frameNameConflictBody');

  /// The same notice said of a LINKED PASTE onto another row (I-71): the
  /// frames listed are the row's own, already holding the names — what
  /// is not brought is the copied drawing, not theirs.
  String get linkedPasteConflictBody => _s('linkedPasteConflictBody');

  /// The fold over the frames a name link would join.
  String get frameNameConflictListHeading =>
      _s('frameNameConflictListHeading');

  /// The same notice said of KEYS: what a shared name shares is a value,
  /// and what the link drops is the named keys' own.
  String get keyNameConflictTitle => _s('keyNameConflictTitle');
  String get keyNameConflictBody => _s('keyNameConflictBody');

  /// The fold over the rows the keys are on.
  String get keyNameConflictListHeading => _s('keyNameConflictListHeading');

  // --- The instance editors ---
  String get rulerMarkerNewTitle => _s('rulerMarkerNewTitle');
  String get rulerMarkerEditTitle => _s('rulerMarkerEditTitle');
  String get rulerMarkerTextLabel => _s('rulerMarkerTextLabel');
  String get rulerMarkerColorLabel => _s('rulerMarkerColorLabel');
  String get rulerMarkerLengthLabel => _s('rulerMarkerLengthLabel');
  String get rulerMarkerColorYellow => _s('rulerMarkerColorYellow');
  String get rulerMarkerColorOrange => _s('rulerMarkerColorOrange');
  String get rulerMarkerColorPink => _s('rulerMarkerColorPink');
  String get rulerMarkerColorSky => _s('rulerMarkerColorSky');
  String get rulerMarkerColorViolet => _s('rulerMarkerColorViolet');
  String get rulerMarkerColorWhite => _s('rulerMarkerColorWhite');
  String get seInstanceNewTitle => _s('seInstanceNewTitle');
  String get seInstanceEditTitle => _s('seInstanceEditTitle');
  String get seNameLabel => _s('seNameLabel');
  String get seTypeLabel => _s('seTypeLabel');
  String get seDialogueLabel => _s('seDialogueLabel');
  String get seReadingLabel => _s('seReadingLabel');
  String get seReadingOld => _s('seReadingOld');
  String get seReadingToDraft => _s('seReadingToDraft');
  String get seLinesReadInProject => _s('seLinesReadInProject');
  String get seLineStartLabel => _s('seLineStartLabel');
  String get seLineLengthLabel => _s('seLineLengthLabel');
  String get seDialogueOffsetLabel => _s('seDialogueOffsetLabel');
  String get seKomaPerGlyphLabel => _s('seKomaPerGlyphLabel');
  String get seLinkedAudioLabel => _s('seLinkedAudioLabel');
  String get seLinkedAudioNone => _s('seLinkedAudioNone');
  String get seAudioOffsetLabel => _s('seAudioOffsetLabel');
  String get seUnlinkAudio => _s('seUnlinkAudio');

  /// The key window's two sides (I-89 ②), a row each — the kinds a side can
  /// be are the model's words ([keySideKindName]).
  String get keySideIncoming => _s('keySideIncoming');
  String get keySideOutgoing => _s('keySideOutgoing');

  /// An eased side's influence, AE's — 33% is its Easy Ease.
  String get keyEaseInfluence => _s('keyEaseInfluence');

  /// The key window's path (I-89 ④): a position key's corner or curve.
  String get keyPath => _s('keyPath');

  /// The key window's roving (I-89 ④-Q5): After Effects' Rove Across Time,
  /// a position key's time left to its run.
  String get keyRoving => _s('keyRoving');

  /// What the key window's rows mean, each as its cap's tooltip (F-366,
  /// 유저 2026-10-16: 「이런거 설명은 항목 헤더에 툴팁 띄워줬으면. 도착 출발
  /// 경로 이런거에도」).
  String get keySideIncomingHelp => _s('keySideIncomingHelp');
  String get keySideOutgoingHelp => _s('keySideOutgoingHelp');
  String get keyPathHelp => _s('keyPathHelp');
  String get keyRovingHelp => _s('keyRovingHelp');

  /// The canvas's camera path settings (I-89 ④), words of the confirmed
  /// spec's mock: what it shows, how much of it, and its numbers.
  String get cameraPath => _s('cameraPath');
  String get cameraPathOff => _s('cameraPathOff');
  String get cameraPathSpace => _s('cameraPathSpace');
  String get cameraPathSpaceTime => _s('cameraPathSpaceTime');
  String get cameraPathAllKeys => _s('cameraPathAllKeys');
  String get cameraPathAroundPlayhead => _s('cameraPathAroundPlayhead');
  String get cameraPathTickEvery => _s('cameraPathTickEvery');
  String get cameraPathAround => _s('cameraPathAround');

  /// The Fx button's last row, and what its rows are of: how the canvas
  /// shows the paths the fx's keys walk — After Effects' own word.
  String get fxSettings => _s('fxSettings');
  String get motionPath => _s('motionPath');

  // --- Convert to linked cut ---
  String get convertLinkedCutTitle => _s('convertLinkedCutTitle');

  /// '{cut}' is replaced with the origin cut's name.
  String get convertLinkedCutBodyTemplate => _s('convertLinkedCutBodyTemplate');
  String get convertLinkedCutTargetLabel => _s('convertLinkedCutTargetLabel');

  /// The heading over the layers it links.
  String get convertLinkedCutLinksHeading =>
      _s('convertLinkedCutLinksHeading');

  /// '{cut}' the target cut. The origin's picture wins each same-name
  /// conflict (원본 승리) — announced up front, the drawings it replaces
  /// listed under it rather than counted in it (I-18 link-notice-Q1).
  String get convertLinkedCutReplacedTemplate =>
      _s('convertLinkedCutReplacedTemplate');

  /// The fold over those replaced drawings.
  String get convertLinkedCutReplacedHeading =>
      _s('convertLinkedCutReplacedHeading');

  /// The fold over the target's named keys that take the origin's value.
  String get convertLinkedCutSettingsHeading =>
      _s('convertLinkedCutSettingsHeading');
  String get convertLinkedCutKeysHeading => _s('convertLinkedCutKeysHeading');

  /// '{count}' is the joining drawing count.
  String get convertLinkedCutJoiningTemplate =>
      _s('convertLinkedCutJoiningTemplate');

  /// The heading over the layers '{cut}' gains.
  String get convertLinkedCutTargetGainsHeadingTemplate =>
      _s('convertLinkedCutTargetGainsHeadingTemplate');

  /// The heading over the layers THIS cut gains.
  String get convertLinkedCutOriginGainsHeading =>
      _s('convertLinkedCutOriginGainsHeading');
  String get convertLinkedCutNothing => _s('convertLinkedCutNothing');
  String get convertLinkedCutUndoNote => _s('convertLinkedCutUndoNote');
  String get convertLinkedCutResizeFirst => _s('convertLinkedCutResizeFirst');

  // Drawing guides (symmetry / perspective).
  String get guideKindSymmetry => _s('guideKindSymmetry');
  String get guideKindPerspective => _s('guideKindPerspective');
  String get guideDelete => _s('guideDelete');
  String get guideShow => _s('guideShow');
  String get guideActsOn => _s('guideActsOn');
  String get guideActsOff => _s('guideActsOff');
  String get guideLibraryEmpty => _s('guideLibraryEmpty');
  String get noGuideSelected => _s('noGuideSelected');
  String get guideLineCount => _s('guideLineCount');
  String get guideMirrorMode => _s('guideMirrorMode');
  String get guideMirrorModeOn => _s('guideMirrorModeOn');
  String get guideMirrorModeOff => _s('guideMirrorModeOff');
  String get guideEyeLevelShow => _s('guideEyeLevelShow');
  String get guideEyeLevel => _s('guideEyeLevel');
  String get guideVisibleLabel => _s('guideVisibleLabel');
  String get guideColor => _s('guideColor');
  String get guideConstrainToEyeLevel => _s('guideConstrainToEyeLevel');
  String get guideConstrainToEyeLevelNote => _s('guideConstrainToEyeLevelNote');
  String get guideVanishingPoint => _s('guideVanishingPoint');
  String get guideVanishingPointAtInfinity =>
      _s('guideVanishingPointAtInfinity');
  String get guideAddVanishingPoint => _s('guideAddVanishingPoint');
  String get guideDeleteVanishingPoint => _s('guideDeleteVanishingPoint');
  String get guideParallel => _s('guideParallel');
  String get guideParallelAngle => _s('guideParallelAngle');
  String get guideLineDensity => _s('guideLineDensity');
  String get guideRasterize => _s('guideRasterize');
  String get referenceStrokeRasterizeAsk =>
      _s('referenceStrokeRasterizeAsk');

  // --- Project lifecycle confirmations ---
  String get closeProjectTitle => _s('closeProjectTitle');

  /// A never-saved project's tab (I-7); `{n}` is its number this run.
  String get untitledProjectTab => _s('untitledProjectTab');

  /// Save As pointed at a file another tab has open (I-7).
  String get fileOpenInAnotherTab => _s('fileOpenInAnotherTab');

  /// A project the format numbers refuse, as the open door says it
  /// (`fileErrorWords`): one sentence, and the older one says the
  /// file's format (the save law, 유저 2026-10-06).
  String get openNewerFormat => _s('openNewerFormat');
  String openOlderFormat(int saved, int oldest) =>
      _s('openOlderFormatTemplate')
          .replaceAll('{saved}', '$saved')
          .replaceAll('{oldest}', '$oldest');

  /// A project a newer Anicel saved, opened with what this one knows — and
  /// with no place to save back to (card
  /// files-open-across-versions-from-the-public-release).
  String get openedNewerFormat => _s('openedNewerFormat');
  String get closeProjectBody => _s('closeProjectBody');
  String get closeProjectVanishedBody => _s('closeProjectVanishedBody');
  String get commonDontSave => _s('commonDontSave');
  String get commonSaveAs => _s('commonSaveAs');

  /// 「다른 이름으로 저장」 as the row that opens its formats wears it —
  /// the verb and nothing after it, since what it opens is a second
  /// level, not a window (backlog-21-Q1) — and as the formats' actions
  /// are named over it (「다른 이름으로 저장: PNG」).
  String get saveAsTitle => _s('saveAsTitle');

  /// The window a manual save puts in front of itself, running and finished.
  ///
  /// The finished line is the point of the pair. The running one only says
  /// what is happening; this one is the answer to "did it save?", which is
  /// a question the app never used to answer at all.
  String get saveProgressRunning => _s('saveProgressRunning');
  String get savePrepareRunning => _s('savePrepareRunning');

  /// The stretch of a save the wait window's line names while it runs
  /// (F-494, [SaveStretch]): the media taken out set aside, the changed cels
  /// pressed (F-680), the project's own entry, the cels, the
  /// carried files checked, the media, the sounds converted for playback,
  /// the fonts, the file's gaps closed, the file handed back to its document.
  String get saveStepKeepingLeftBehind => _s('saveStepKeepingLeftBehind');
  String get saveStepPressing => _s('saveStepPressing');
  String get saveStepProject => _s('saveStepProject');
  String get saveStepCels => _s('saveStepCels');
  String get saveStepChecking => _s('saveStepChecking');
  String get saveStepMedia => _s('saveStepMedia');
  String get saveStepConforms => _s('saveStepConforms');
  String get saveStepFonts => _s('saveStepFonts');
  String get saveStepCompacting => _s('saveStepCompacting');
  String get saveStepHandingBack => _s('saveStepHandingBack');

  /// What a save's window says while it is in [stretch].
  String saveStep(SaveStretch stretch) => switch (stretch) {
    SaveStretch.keepingLeftBehind => saveStepKeepingLeftBehind,
    SaveStretch.pressing => saveStepPressing,
    SaveStretch.project => saveStepProject,
    SaveStretch.cels => saveStepCels,
    SaveStretch.checking => saveStepChecking,
    SaveStretch.media => saveStepMedia,
    SaveStretch.conforms => saveStepConforms,
    SaveStretch.fonts => saveStepFonts,
    SaveStretch.compacting => saveStepCompacting,
    SaveStretch.handingBack => saveStepHandingBack,
  };
  String get openProgressRunning => _s('openProgressRunning');

  /// '{sec}' is whole seconds waited. Names the CLOUD as the one doing
  /// the work — the app is not slow, the file is not here yet.
  String get openWaitingCloudTemplate => _s('openWaitingCloudTemplate');

  /// '{sec}' is whole seconds waited. The file is here, as far as the
  /// device can tell, and the app is reading it in — said rather than the
  /// cloud, which would be a guess (F-621-Q2).
  String get openWaitingReadingTemplate => _s('openWaitingReadingTemplate');

  String get resizeProgressRunning => _s('resizeProgressRunning');

  /// The wait window over a bake — a movie's frames into cels, at placement
  /// or by the reference header's rasterize.
  String get bakeProgressRunning => _s('bakeProgressRunning');

  String get pasteProgressRunning => _s('pasteProgressRunning');

  /// F-549: the wait window a timeline's copy stands behind.
  String get duplicateProgressRunning => _s('duplicateProgressRunning');

  /// F-551: the wait window a heavy step with no words of its own stands
  /// behind, under the step's own name.
  String get workProgressRunning => _s('workProgressRunning');

  /// F-551: the wait window a block dragged onto another row's pictures
  /// lets go behind — the pictures traded (F-330).
  String get pictureTradeTitle => _s('pictureTradeTitle');
  /// The canvas's warning of a project the autosave has nowhere to write
  /// (`NeverSavedPill`), and the window it opens.
  String get neverSavedOnTheCanvas => _s('neverSavedOnTheCanvas');
  String get unsavedAutosaveTitle => _s('unsavedAutosaveTitle');
  String get unsavedAutosaveBody => _s('unsavedAutosaveBody');
  String get commonNotNow => _s('commonNotNow');

  // --- The menu bar's own headings and its one stateful entry ---
  /// The top strip's two buttons (the menu bar's successor).
  String get topStripProject => _s('topStripProject');
  String get topStripSettings => _s('topStripSettings');

  String get menuPlay => _s('menuPlay');
  String get menuPause => _s('menuPause');

  // --- Project files ---
  String get fileOpenTitle => _s('fileOpenTitle');
  String get fileStorageOffNotice => _s('fileStorageOffNotice');
  String get fileOpenSettings => _s('fileOpenSettings');
  String get folderNoPathMessage => _s('folderNoPathMessage');
  String get replaceFileTitle => _s('replaceFileTitle');

  /// '{name}' is the colliding file name.
  String get replaceFileMessageTemplate => _s('replaceFileMessageTemplate');

  /// The same asked of several at once, their names listed under it.
  String get replaceFilesTitle => _s('replaceFilesTitle');
  String replaceFilesMessage(int count) =>
      _s('replaceFilesMessage').replaceFirst('{n}', '$count');
  String get commonReplace => _s('commonReplace');

  // --- The native folder pickers (PICK-2) ---
  String get folderNoPathTitle => _s('folderNoPathTitle');
  String get folderStorageOffTitle => _s('folderStorageOffTitle');
  String get folderPickUnavailable => _s('folderPickUnavailable');
  String get placeRefused => _s('placeRefused');
  String get recentProjectsTitle => _s('recentProjectsTitle');
  String get recentReconnect => _s('recentReconnect');
  String get sortAscending => _s('sortAscending');

  // --- The photo windows (I-189) ---
  String get photoCameraOff => _s('photoCameraOff');
  String get photoNoCamera => _s('photoNoCamera');
  String get photoWindowUnavailable => _s('photoWindowUnavailable');

  // --- Canvas size ---
  String get canvasSizeTitle => _s('canvasSizeTitle');
  String get cameraSizeTitle => _s('cameraSizeTitle');
  String get canvasWidthLabel => _s('canvasWidthLabel');
  String get canvasHeightLabel => _s('canvasHeightLabel');

  /// '{min}'/'{max}' are the dimension bounds.
  String get canvasSizePresets => _s('canvasSizePresets');
  String get canvasAdjustOnCanvas => _s('canvasAdjustOnCanvas');
  String get cameraRatioFree => _s('cameraRatioFree');
  String get cameraRatioCurrent => _s('cameraRatioCurrent');
  String get commonResize => _s('commonResize');

  // --- Input settings ---
  String get inputPressureCurve => _s('inputPressureCurve');
  String get inputCurveFastStrokes => _s('inputCurveFastStrokes');
  String get inputPenByItsReports => _s('inputPenByItsReports');
  String get inputPenByItsReportsHelp => _s('inputPenByItsReportsHelp');
  String get inputCanvasHeading => _s('inputCanvasHeading');
  String get inputRightClick => _s('inputRightClick');
  String get inputWheelClick => _s('inputWheelClick');
  String get inputPenTail => _s('inputPenTail');
  String get inputCanvasTouchHeading => _s('inputCanvasTouchHeading');
  String get inputIgnoreTouch => _s('inputIgnoreTouch');
  String get inputDragOneFinger => _s('inputDragOneFinger');
  String get inputDragTwoFingers => _s('inputDragTwoFingers');
  String get inputDragThreeFingers => _s('inputDragThreeFingers');
  String get inputExtraFinger => _s('inputExtraFinger');
  String get inputExtraFingerHelp => _s('inputExtraFingerHelp');
  String get inputFingersDecideAfter => _s('inputFingersDecideAfter');
  String get inputFingersDecideAfterHelp => _s('inputFingersDecideAfterHelp');
  String get inputStrokeFinger => _s('inputStrokeFinger');
  String get inputStrokeFingerHelp => _s('inputStrokeFingerHelp');
  String get inputCurveFingerStarts => _s('inputCurveFingerStarts');
  String get inputCurveFingerStartsHelp => _s('inputCurveFingerStartsHelp');
  String get inputFlipHaptics => _s('inputFlipHaptics');
  String get inputFlipHapticsHelp => _s('inputFlipHapticsHelp');
  String get inputTwoFingerRotation => _s('inputTwoFingerRotation');
  String get inputTwoFingerRotationHelp => _s('inputTwoFingerRotationHelp');
  String get inputRotationLock => _s('inputRotationLock');
  String get inputRotationLockHelp => _s('inputRotationLockHelp');
  String get inputRotationSnap => _s('inputRotationSnap');
  String get inputZoomSnaps => _s('inputZoomSnaps');
  String get inputZoomCeiling => _s('inputZoomCeiling');
  String get inputTabletHeading => _s('inputTabletHeading');
  String get inputTabletStandard => _s('inputTabletStandard');
  String get inputTabletStandardHelp => _s('inputTabletStandardHelp');
  String get inputTabletWintab => _s('inputTabletWintab');
  String get inputTabletWintabHelp => _s('inputTabletWintabHelp');
  String get inputTabletAutoDemoted => _s('inputTabletAutoDemoted');
  String get dragActionFlip => _s('dragActionFlip');
  String get dragActionScreen => _s('dragActionScreen');
  String get dragActionBrushSize => _s('dragActionBrushSize');
  String get dragActionDraw => _s('dragActionDraw');
  String get commonNone => _s('commonNone');
  String get mapEyedropper => _s('mapEyedropper');
  String get mapEraser => _s('mapEraser');
  String get mapPan => _s('mapPan');
  String get mapUndo => _s('mapUndo');
  String get mapRedo => _s('mapRedo');
  String get holdReturnToTool => _s('holdReturnToTool');
  String get holdKeep => _s('holdKeep');

  // --- The Mac's menu bar (MacMenuBar) ---
  String get macMenuHide => _s('macMenuHide');
  String get macMenuQuit => _s('macMenuQuit');

  // --- Preferences ---
  String get prefsTitle => _s('prefsTitle');
  String get prefsInput => _s('prefsInput');
  String get prefsAutosave => _s('prefsAutosave');
  String get prefsAudio => _s('prefsAudio');
  String get prefsLanguage => _s('prefsLanguage');
  String get prefsAccent => _s('prefsAccent');
  String get prefsDisplay => _s('prefsDisplay');
  String get prefsSystem => _s('prefsSystem');
  String get prefsMemory => _s('prefsMemory');
  String get memoryProcessTotal => _s('memoryProcessTotal');
  String get memoryGpuTotal => _s('memoryGpuTotal');
  String get memoryTracked => _s('memoryTracked');
  String get memoryUntracked => _s('memoryUntracked');
  String get memoryAvailable => _s('memoryAvailable');
  String get memoryPinned => _s('memoryPinned');
  String get memoryDeviceTotal => _s('memoryDeviceTotal');
  String get memoryAllowance => _s('memoryAllowance');
  String get memoryAllowanceAutomatic => _s('memoryAllowanceAutomatic');
  String get memoryRam => _s('memoryRam');
  String get memoryVram => _s('memoryVram');
  String get memoryRamSharedWithGpu => _s('memoryRamSharedWithGpu');
  String get memoryDeviceVram => _s('memoryDeviceVram');
  String get memoryBudget => _s('memoryBudget');
  String get memoryVramUntracked => _s('memoryVramUntracked');
  String get memoryUnderAllowance => _s('memoryUnderAllowance');
  String get memoryOutsideAllowance => _s('memoryOutsideAllowance');
  String get memoryUndoStepsHelp => _s('memoryUndoStepsHelp');
  String get memoryAllowanceHelp => _s('memoryAllowanceHelp');
  String get memoryBudgetHelp => _s('memoryBudgetHelp');
  String get memoryDeviceTotalHelp => _s('memoryDeviceTotalHelp');
  String get memoryDeviceVramHelp => _s('memoryDeviceVramHelp');
  String get memoryProcessTotalHelp => _s('memoryProcessTotalHelp');
  String get memoryGpuTotalHelp => _s('memoryGpuTotalHelp');
  String get memoryTrackedHelp => _s('memoryTrackedHelp');
  String get memoryAvailableHelp => _s('memoryAvailableHelp');
  String get memoryVramAvailableHelp => _s('memoryVramAvailableHelp');
  String get memoryRamSharedWithGpuHelp => _s('memoryRamSharedWithGpuHelp');
  String get memoryUntrackedHelp => _s('memoryUntrackedHelp');
  String get memoryVramUntrackedHelp => _s('memoryVramUntrackedHelp');
  String get memoryUnderAllowanceHelp => _s('memoryUnderAllowanceHelp');
  String get memoryOutsideAllowanceHelp => _s('memoryOutsideAllowanceHelp');
  String get memoryItemDrawingsHelp => _s('memoryItemDrawingsHelp');
  String get memoryItemSheetInkHelp => _s('memoryItemSheetInkHelp');
  String get memoryItemUndoHelp => _s('memoryItemUndoHelp');
  String get memoryItemFramePicturesHelp => _s('memoryItemFramePicturesHelp');
  String get memoryItemBrushTipsHelp => _s('memoryItemBrushTipsHelp');
  String get memoryItemPanelRastersHelp => _s('memoryItemPanelRastersHelp');
  String get memoryItemViewerPagesHelp => _s('memoryItemViewerPagesHelp');
  String get memoryItemImageCacheHelp => _s('memoryItemImageCacheHelp');
  String get memoryItemStoryboardThumbnailsHelp =>
      _s('memoryItemStoryboardThumbnailsHelp');
  String get memoryItemSheetImagesHelp => _s('memoryItemSheetImagesHelp');
  String get memoryItemTextImagesHelp => _s('memoryItemTextImagesHelp');
  String get memoryItemStrokePreviewsHelp => _s('memoryItemStrokePreviewsHelp');
  String get memoryItemTimelineTilesHelp => _s('memoryItemTimelineTilesHelp');
  String get memoryItemMoviePicturesHelp => _s('memoryItemMoviePicturesHelp');
  String get memoryItemMovieDecodersHelp => _s('memoryItemMovieDecodersHelp');
  String get memoryItemTileImagesHelp => _s('memoryItemTileImagesHelp');
  String get memoryItemEngineScratchHelp => _s('memoryItemEngineScratchHelp');
  String get memoryItemGpuInSystemHelp => _s('memoryItemGpuInSystemHelp');
  String get memoryItemDrawings => _s('memoryItemDrawings');
  String get memoryItemSheetInk => _s('memoryItemSheetInk');
  String get memoryItemUndo => _s('memoryItemUndo');
  String get memoryUndoStepsTemplate => _s('memoryUndoStepsTemplate');
  String get memoryPlaybackCache => _s('memoryPlaybackCache');
  String get memoryPlaybackCacheHelp => _s('memoryPlaybackCacheHelp');
  String get memoryPlaybackCacheTemplate =>
      _s('memoryPlaybackCacheTemplate');
  String get memoryItemFramePictures => _s('memoryItemFramePictures');
  String get memoryItemBrushTips => _s('memoryItemBrushTips');
  String get memoryItemPanelRasters => _s('memoryItemPanelRasters');
  String get memoryItemViewerPages => _s('memoryItemViewerPages');
  String get memoryItemImageCache => _s('memoryItemImageCache');
  String get memoryItemStoryboardThumbnails =>
      _s('memoryItemStoryboardThumbnails');
  String get memoryItemSheetImages => _s('memoryItemSheetImages');
  String get memoryItemTextImages => _s('memoryItemTextImages');
  String get memoryItemStrokePreviews => _s('memoryItemStrokePreviews');
  String get memoryItemTimelineTiles => _s('memoryItemTimelineTiles');
  String get memoryItemMoviePictures => _s('memoryItemMoviePictures');
  String get memoryItemMovieDecoders => _s('memoryItemMovieDecoders');
  String get memoryItemTileImages => _s('memoryItemTileImages');
  String get memoryItemEngineScratch => _s('memoryItemEngineScratch');
  String get memoryItemGpuInSystem => _s('memoryItemGpuInSystem');
  String get containerAreaSettings => _s('containerAreaSettings');
  String get containerAreaDiagnostics => _s('containerAreaDiagnostics');
  String get containerAreaSessionScratch => _s('containerAreaSessionScratch');
  String get containerTotal => _s('containerTotal');
  String get saveCelsLostTemplate => _s('saveCelsLostTemplate');

  /// The fold over the drawings a save could not carry (C-save-percent) —
  /// drawings, not the files [commonAffectedFiles] heads.
  String get saveCelsLostHeading => _s('saveCelsLostHeading');

  /// A line of that fold for a picture the project holds no place for.
  String get saveCelsLostGone => _s('saveCelsLostGone');

  /// [saveCelsLostTemplate] for drawings whose only copy was the one the app
  /// set aside in its own room — the project file is not what went.
  String get saveCelsLostRoomTemplate => _s('saveCelsLostRoomTemplate');

  /// The fold over those drawings, beside [saveCelsLostHeading]'s.
  String get saveCelsLostRoomHeading => _s('saveCelsLostRoomHeading');

  /// What a save says of the drawings it was made without, their bytes
  /// refused; they are named under [saveCelsLostHeading].
  String get saveCelsUnreadTemplate => _s('saveCelsUnreadTemplate');
  String get projectFileVanished => _s('projectFileVanished');

  /// What the common window says of a job the graphics device refused
  /// (`EngineRefusals`, gpu-canonical-store-Q14).
  String get gpuRefusedNotice => _s('gpuRefusedNotice');

  /// … and what it says where what was refused is a job past what the
  /// graphics card takes at once (`RefusalTold.tooLarge`): no restart helps
  /// it. The window of a refused frame says it as its why.
  String get gpuTooLargeNotice => _s('gpuTooLargeNotice');

  /// The window of a frame the graphics card refused
  /// (`refused_frame_window.dart`): its title, what it lists — the words of
  /// the canvas's pill too —, why where nothing more is known, and its ways.
  String get refusedFrameTitle => _s('refusedFrameTitle');
  String get refusedFrameHeading => _s('refusedFrameHeading');
  String get refusedFrameWhy => _s('refusedFrameWhy');
  String get refusedFrameDrawAgain => _s('refusedFrameDrawAgain');
  String get refusedFrameDrawAgainTip => _s('refusedFrameDrawAgainTip');
  String get refusedFrameDrawAgainToExport =>
      _s('refusedFrameDrawAgainToExport');
  String get refusedFrameLeaveOutTip => _s('refusedFrameLeaveOutTip');

  /// The window a cel whose picture would not read opens
  /// (`unread_cel_window.dart`): its title, the fold over WHAT would not
  /// read, and WHY — the file it is kept in, gone or not reading.
  String get unreadCelTitle => _s('unreadCelTitle');
  String get unreadCelHeading => _s('unreadCelHeading');

  /// The window's title where a way pressed did not take — the picture as
  /// it was, the window still up (관제 12-18 20:0x: a read that failed
  /// says so).
  String get unreadCelStillUnread => _s('unreadCelStillUnread');
  String get unreadCelLastSavedUnread => _s('unreadCelLastSavedUnread');
  String get unreadCelFromHistoryFailed => _s('unreadCelFromHistoryFailed');
  /// The canvas's warning of [count] pictures of its frame that would not
  /// read (`UnreadCelsPill`) — the window's heading, counted.
  String get unreadCelsOnTheCanvasTemplate =>
      _s('unreadCelsOnTheCanvasTemplate');
  /// A picture that read and is not what was saved
  /// (`BrushFrameStore.isNotAsSaved`): the canvas's warning of [count] of
  /// them, the window it opens, and that window's ways.
  String get changedCelsOnTheCanvasTemplate =>
      _s('changedCelsOnTheCanvasTemplate');
  String get changedCelTitle => _s('changedCelTitle');
  String get changedCelHeading => _s('changedCelHeading');
  String get changedCelWhy => _s('changedCelWhy');
  String get changedCelAsItIs => _s('changedCelAsItIs');
  String get changedCelAsItIsTip => _s('changedCelAsItIsTip');
  String get changedCelResetTip => _s('changedCelResetTip');
  String get changedCelCancelTip => _s('changedCelCancelTip');

  String get unreadCelFileGone => _s('unreadCelFileGone');
  String get unreadCelFileBusy => _s('unreadCelFileBusy');
  String get unreadCelFileTorn => _s('unreadCelFileTorn');
  String get unreadCelRoomGone => _s('unreadCelRoomGone');
  String get unreadCelRoomBusy => _s('unreadCelRoomBusy');
  String get unreadCelMovieGone => _s('unreadCelMovieGone');
  String get unreadCelMovieUnread => _s('unreadCelMovieUnread');

  /// Its ways out, each with what pressing it leaves behind — what is lost,
  /// and whether Undo brings it back.
  String get unreadCelReadAgain => _s('unreadCelReadAgain');
  String get unreadCelReadAgainToDraw => _s('unreadCelReadAgainToDraw');
  String get unreadCelReadAgainToExport => _s('unreadCelReadAgainToExport');
  String get unreadCelReadAgainToCarryOn => _s('unreadCelReadAgainToCarryOn');
  String get unreadCelCancelTakeTip => _s('unreadCelCancelTakeTip');
  String get unreadCelLastSaved => _s('unreadCelLastSaved');
  String get unreadCelLastSavedTip => _s('unreadCelLastSavedTip');
  String get unreadCelNoLastSavedTip => _s('unreadCelNoLastSavedTip');
  String get unreadCelFromHistory => _s('unreadCelFromHistory');
  String get unreadCelFromHistoryTip => _s('unreadCelFromHistoryTip');
  String get unreadCelHistoryOnDiskTip => _s('unreadCelHistoryOnDiskTip');
  String get unreadCelNoHistoryTip => _s('unreadCelNoHistoryTip');
  String get unreadCelClearUndo => _s('unreadCelClearUndo');
  String get unreadCelClearUndoTip => _s('unreadCelClearUndoTip');
  String get unreadCelClearRedo => _s('unreadCelClearRedo');
  String get unreadCelClearRedoTip => _s('unreadCelClearRedoTip');
  String get unreadCelReset => _s('unreadCelReset');
  String get unreadCelResetTip => _s('unreadCelResetTip');
  String get unreadCelCancelTip => _s('unreadCelCancelTip');
  String get unreadCelLeaveOut => _s('unreadCelLeaveOut');
  String get unreadCelLeaveOutTip => _s('unreadCelLeaveOutTip');
  String get unreadCelSaveWithout => _s('unreadCelSaveWithout');
  String get unreadCelSaveWithoutTip => _s('unreadCelSaveWithoutTip');
  String get unreadCelReadAgainToSave => _s('unreadCelReadAgainToSave');
  String get unreadCelCancelSaveTip => _s('unreadCelCancelSaveTip');

  /// What the common window says once the app stands on another engine,
  /// its graphics device gone (`EngineRefusals.openedAnother`,
  /// a-lost-gpu-device-keeps-the-unsaved-tiles-Q1) …
  String get gpuStartedAgainNotice => _s('gpuStartedAgainNotice');

  /// … and why the device went, as far as anything says — one a cause
  /// (`GpuDeviceWent`, `gpuStartedAgainMessage`).
  String get gpuWentUnsaid => _s('gpuWentUnsaid');
  String get gpuWentByMemory => _s('gpuWentByMemory');
  String get gpuWentByThisApp => _s('gpuWentByThisApp');
  String get gpuWentByRemoval => _s('gpuWentByRemoval');
  String get gpuWentByReset => _s('gpuWentByReset');
  String get gpuWentByDriver => _s('gpuWentByDriver');

  /// What Windows' window says once the screen's own graphics device went
  /// (`LostScreen`, a-lost-gpu-leaves-the-window-unpainted-Q1: 「화면을 그리는
  /// 그래픽 장치가 멈췄습니다」 + [저장하고 다시 시작] [닫기]) — and what it says
  /// where the save or the restart did not go through.
  String get screenWentTitle => _s('screenWentTitle');
  String get screenWentMessage => _s('screenWentMessage');
  String get screenWentSaveAndRestart => _s('screenWentSaveAndRestart');
  String get screenWentQuitWithoutSaving =>
      _s('screenWentQuitWithoutSaving');
  String get screenWentNotSaved => _s('screenWentNotSaved');
  String get screenWentStrokesLost => _s('screenWentStrokesLost');
  String get screenWentNotStarted => _s('screenWentNotStarted');

  // --- A save its file refused: why, and the failed copy (실패본) the work
  // went to instead (whole-write-temp-beside-the-file, 2026-09-23) ---
  String get saveFailedTitle => _s('saveFailedTitle');
  String get saveFailedFileInUse => _s('saveFailedFileInUse');
  String get saveFailedReadOnly => _s('saveFailedReadOnly');
  String get saveFailedDiskFull => _s('saveFailedDiskFull');
  String get saveFailedLocationGone => _s('saveFailedLocationGone');
  String get saveFailedReplaceRefused => _s('saveFailedReplaceRefused');
  String get saveFailedEngineRead => _s('saveFailedEngineRead');
  String get saveFailedEngineReadNoCopy => _s('saveFailedEngineReadNoCopy');
  String get saveFailedUnknown => _s('saveFailedUnknown');
  String get saveFailedCopyKept => _s('saveFailedCopyKept');
  String get saveFailedNoCopy => _s('saveFailedNoCopy');
  String get saveFailedRetry => _s('saveFailedRetry');
  String get saveFailedDetailsHeading => _s('saveFailedDetailsHeading');

  /// A line of the notice's fold: where the failed copy is.
  String saveFailedCopyLine(String path) =>
      _s('saveFailedCopyLineTemplate').replaceAll('{path}', path);

  /// A line of the notice's fold: the platform's own words.
  String saveFailedErrorLine(String error) =>
      _s('saveFailedErrorLineTemplate').replaceAll('{error}', error);
  String get failedCopyPickTitle => _s('failedCopyPickTitle');
  String get failedCopyVanishOnClose => _s('failedCopyVanishOnClose');
  String get failedCopyBackingUp => _s('failedCopyBackingUp');
  String get closeProjectFailedCopyBody => _s('closeProjectFailedCopyBody');

  // --- Display (R11) ---
  String get uiScaleLabel => _s('uiScaleLabel');
  String get colorModeLabel => _s('colorModeLabel');
  String get colorModeDark => _s('colorModeDark');
  String get colorModeLight => _s('colorModeLight');

  /// Whether the strips have a ground under their pills (F-750-Q2).
  String get stripGroundLabel => _s('stripGroundLabel');
  String get blockFrameLinesLabel => _s('blockFrameLinesLabel');
  String get unnamedMarkLabel => _s('unnamedMarkLabel');
  String get drawingCursorLabel => _s('drawingCursorLabel');
  String get drawingCursorBrush => _s('drawingCursorBrush');
  String get drawingCursorPen => _s('drawingCursorPen');
  String get drawingCursorCrosshair => _s('drawingCursorCrosshair');
  String get cursorHandLabel => _s('cursorHandLabel');
  String get cursorHandRight => _s('cursorHandRight');
  String get cursorHandLeft => _s('cursorHandLeft');

  /// Preferences ▸ Display: how a picture shot through the camera lands
  /// (F-652-Q1 · Q2) — smooth, or on the pixels.
  ///
  /// 🗣️F-652-Q4 (유저 2026-12-05): 「이름은 프로 툴 용어로 하자는것」 —
  /// After Effects' layer Quality switch, in each language edition's
  /// words: Best calculates a pixel's location to the subpixel level,
  /// Draft to the nearest integer (helpx.adobe.com, "Managing layers" ·
  /// "Distort effects"): Best/Draft · 最高/ドラフト (画質) · 최고/초안
  /// (품질) · Optimale/Ébauche (Qualité) · 最佳/草图 (品质). The camera's
  /// name is the app's own in each table (摄影机, as `cameraPath`).
  String get cameraLookLabel => _s('cameraLookLabel');
  String get cameraLookSmooth => _s('cameraLookSmooth');

  /// The switch that lays the canvas's scroll bars or not — Clip Studio
  /// Paint's スクロールバー, said of the canvas: the timeline's stay.
  String get canvasScrollbarsLabel => _s('canvasScrollbarsLabel');
  String get cameraLookFitted => _s('cameraLookFitted');

  // --- Accent colours ---
  String get accent1Help => _s('accent1Help');

  // --- Sheet format ---
  String get sheetFormatTitle => _s('sheetFormatTitle');
  String get sheetFieldTitle => _s('sheetFieldTitle');
  String get sheetFieldEpisode => _s('sheetFieldEpisode');
  String get sheetFieldScene => _s('sheetFieldScene');
  String get sheetFieldCut => _s('sheetFieldCut');
  String get sheetFieldTime => _s('sheetFieldTime');
  String get sheetFieldName => _s('sheetFieldName');
  String get sheetFieldSheet => _s('sheetFieldSheet');
  String get sheetFieldNone => _s('sheetFieldNone');

  /// A header box's value by its name.
  String sheetField(TimesheetHeaderField field) => switch (field) {
    TimesheetHeaderField.title => sheetFieldTitle,
    TimesheetHeaderField.episode => sheetFieldEpisode,
    TimesheetHeaderField.scene => sheetFieldScene,
    TimesheetHeaderField.cut => sheetFieldCut,
    TimesheetHeaderField.time => sheetFieldTime,
    TimesheetHeaderField.name => sheetFieldName,
    TimesheetHeaderField.sheet => sheetFieldSheet,
  };
  String get workSettingsTitle => _s('workSettingsTitle');
  String get workSettingsStaff => _s('workSettingsStaff');
  String get workLogo => _s('workLogo');
  String get workCover => _s('workCover');

  /// What a picture of the work is called — in 작품 설정 and in the list of
  /// a pool file's uses alike.
  String workPictureName(WorkPicture picture) => switch (picture) {
    WorkPicture.logo => workLogo,
    WorkPicture.cover => workCover,
  };
  String get staffWorker => _s('staffWorker');

  /// The ▾ beside a name written again and again (`UsedNameField`).
  String get namesUsed => _s('namesUsed');
  String get sheetVisibleBoxes => _s('sheetVisibleBoxes');
  String get sheetStretchLineAction => _s('sheetStretchLineAction');
  String get sheetStretchLineCell => _s('sheetStretchLineCell');
  String get sheetBookNamesShortened => _s('sheetBookNamesShortened');
  String get sheetStretchLineHelp => _s('sheetStretchLineHelp');
  String get sheetStretchLineOn => _s('sheetStretchLineOn');
  String get sheetStretchLineOff => _s('sheetStretchLineOff');
  String get sheetPaper => _s('sheetPaper');

  /// The company papers this device keeps (I-197) — the library's name, as
  /// the settings file's row reads it.
  String get sheetFormsTitle => _s('sheetFormsTitle');

  /// The 타임시트 서식 window's list of papers: the heading over the papers
  /// this device keeps, the row that brings one in, a paper's row that
  /// sends it out, and what bringing one says (I-197-Q4).
  String get sheetFormsMine => _s('sheetFormsMine');
  String get sheetFormImport => _s('sheetFormImport');
  String get sheetFormExport => _s('sheetFormExport');
  String sheetFormBrought(String name) =>
      _s('sheetFormBroughtTemplate').replaceAll('{name}', name);

  /// 「서식 맞추기」 (I-197-Q4): its title, the list's row that opens it on a
  /// kept paper, its paper's format, how many bodies, the names of its
  /// groups of numbers and of each number.
  String get sheetFormFitTitle => _s('sheetFormFitTitle');
  String get sheetFormRefit => _s('sheetFormRefit');
  String get sheetFormPaperSize => _s('sheetFormPaperSize');
  String get sheetFormBodies => _s('sheetFormBodies');
  String get sheetFormBodyGroup => _s('sheetFormBodyGroup');
  String get sheetFormColumnsGroup => _s('sheetFormColumnsGroup');
  String get sheetFormRowsGroup => _s('sheetFormRowsGroup');
  String get sheetFormMemoGroup => _s('sheetFormMemoGroup');
  String get sheetFormHeaderGroup => _s('sheetFormHeaderGroup');
  String get sheetFormBoxWidth => _s('sheetFormBoxWidth');
  String get sheetFormBoxAdd => _s('sheetFormBoxAdd');
  String get sheetFormBoxRemove => _s('sheetFormBoxRemove');
  String get sheetFormLogoGroup => _s('sheetFormLogoGroup');
  String sheetFormNumber(SheetFormNumber number) =>
      _s('sheetFormNumber.${number.name}');

  /// What the sample cut over a paper being fitted writes (I-197-Q4): a
  /// speaker and a line in the SE column, and the page's memo — read in the
  /// NOTATION language's table, as all a sheet prints is.
  String get sheetFormSampleName => _s('sheetFormSampleName');
  String get sheetFormSampleDialogue => _s('sheetFormSampleDialogue');
  String get sheetFormSampleMemo => _s('sheetFormSampleMemo');
  String get sheetThreeSeconds => _s('sheetThreeSeconds');
  String get sheetSixSeconds => _s('sheetSixSeconds');

  /// What the paper a timesheet prints on is called — ours by the app's
  /// name (🗣️F-647 ②: 「우리앱은 Anicel 3초 Anicel 6초 이런식?」), the XDTS
  /// Viewer's sheets as the export names them ([xdtsViewerSheetName]), in
  /// one list ([sheetPaper]) — and a company's paper by the name it was
  /// given (I-197).
  String sheetKindName(TimesheetSheet kind) => switch (kind) {
    CompanySheet(:final form) => form.name,
    TimesheetSheetKind.threeSeconds => sheetThreeSeconds,
    TimesheetSheetKind.sixSeconds => sheetSixSeconds,
    TimesheetSheetKind.xdtsA3SixSeconds ||
    TimesheetSheetKind.xdtsB4ThreeSeconds ||
    TimesheetSheetKind.xdtsB4SixSeconds ||
    TimesheetSheetKind.xdtsPonocSixSeconds => xdtsViewerSheetName(
      kind.viewerSheet,
    ),
  };

  /// Why a cut carrying [celColumns] cel columns cannot print on a paper
  /// ([sheetKindRefusal]) — the tooltip a greyed paper wears (I-162-Q3,
  /// 유저 2026-11-05: 「회색일때 툴팁으로 이유 표시」).
  String sheetKindRefused(
    TimesheetSheetRefusal refusal, {
    required int celColumns,
  }) => switch (refusal) {
    TimesheetSheetRefusal.viewerRate => xdtsViewerRateRefused,
    TimesheetSheetRefusal.celColumns => _s('sheetSixSecondsFull')
        .replaceAll(
          '{most}',
          '${TimesheetSheetKind.sixSeconds.blockColumns}',
        )
        .replaceAll('{n}', '$celColumns'),
  };

  /// The cel rows a cut's paper has no column for (I-197-Q8).
  String sheetRowsLeftOff(int rows) =>
      _s('sheetRowsLeftOff').replaceAll('{n}', '$rows');

  /// Why the viewer's sheets and the ink laid on them are shut in a
  /// project the viewer does not read true ([xdtsViewerReads]).
  String get xdtsViewerRateRefused => _s('xdtsViewerRateRefused');
  String get sheetBrushAllow => _s('sheetBrushAllow');
  String get conteCoverPage => _s('conteCoverPage');
  String get conteBlankPage => _s('conteBlankPage');

  /// The conte paper's own: the ＋ at a cut's foot, and the window a panel's
  /// seconds open.
  String get conteAddPanel => _s('conteAddPanel');
  String get contePanelLength => _s('contePanelLength');
  String get conteFormatTitle => _s('conteFormatTitle');
  String get conteFrontIn => _s('conteFrontIn');
  String get conteFrontOut => _s('conteFrontOut');
  String get conteForm => _s('conteForm');
  String get conteFormAnalog => _s('conteFormAnalog');
  String get conteFormDigital => _s('conteFormDigital');
  String get conteOutline => _s('conteOutline');
  String get conteOutlineOn => _s('conteOutlineOn');
  String get conteOutlineOff => _s('conteOutlineOff');
  String get conteFixedText => _s('conteFixedText');
  String get conteCameraRoom => _s('conteCameraRoom');
  String get conteWordsSize => _s('conteWordsSize');
  String get conteFont => _s('conteFont');
  String get contePdfFontLeftOut => _s('contePdfFontLeftOut');
  String get conteCameraRoomGrows => _s('conteCameraRoomGrows');
  String get conteCameraRoomInCell => _s('conteCameraRoomInCell');
  String get conteCameraRoomAsSheet => _s('conteCameraRoomAsSheet');
  String get conteCameraRoomAll => _s('conteCameraRoomAll');
  String conteCameraRoomCurrentCut(String name) =>
      _s('conteCameraRoomCurrentCutTemplate').replaceAll('{name}', name);
  String conteCameraRoomSelectedCuts(int count) =>
      _s('conteCameraRoomSelectedCutsTemplate').replaceAll('{count}', '$count');
  String get envelopeFormatTitle => _s('envelopeFormatTitle');
  String get envelopeForm => _s('envelopeForm');
  String get sheetModeNotation => _s('sheetModeNotation');
  String get sheetModeData => _s('sheetModeData');

  // --- The instruction vocabulary and its events ---
  String get instructionsTitle => _s('instructionsTitle');
  String get instructionEditTooltip => _s('instructionEditTooltip');
  String get instructionDeleteTooltip => _s('instructionDeleteTooltip');
  String get instructionAddButton => _s('instructionAddButton');
  String get instructionDefTitle => _s('instructionDefTitle');
  String get instructionDefNameLabel => _s('instructionDefNameLabel');
  String get instructionDefNameEmpty => _s('instructionDefNameEmpty');
  String get instructionEventEditTitle => _s('instructionEventEditTitle');
  String get instructionEventAddTitle => _s('instructionEventAddTitle');
  String get instructionMarkLabel => _s('instructionMarkLabel');
  String get instructionStrengthLabel => _s('instructionStrengthLabel');
  String get instructionStrengthWeak => _s('instructionStrengthWeak');
  String get instructionStrengthMedium => _s('instructionStrengthMedium');
  String get instructionStrengthStrong => _s('instructionStrengthStrong');

  /// A strength's word — the window's pill in the program's table, and
  /// what a block and a sheet print after its name in the notation's
  /// (I-225-Q3).
  String instructionStrengthWord(InstructionStrength strength) =>
      switch (strength) {
        InstructionStrength.weak => instructionStrengthWeak,
        InstructionStrength.medium => instructionStrengthMedium,
        InstructionStrength.strong => instructionStrengthStrong,
      };
  String get instructionMarkNone => _s('instructionMarkNone');
  String get instructionNameLabel => _s('instructionNameLabel');
  String get instructionStartLabel => _s('instructionStartLabel');
  String get instructionEndLabel => _s('instructionEndLabel');
  String get instructionEditSetButton => _s('instructionEditSetButton');
  String get instructionEditorIcon => _s('instructionEditorIcon');
  String get instructionEditorColor => _s('instructionEditorColor');
  String get instructionEditorMark => _s('instructionEditorMark');
  String get systemStatusHelp => _s('systemStatusHelp');

  /// What the previous run was in the middle of when it ended.
  String systemLastRunStopped(String what) =>
      _s('systemLastRunStopped').replaceAll('{what}', what);

  /// A row of the runtime path report — its name, what it runs on now and
  /// what it is for — by the keys the report gives it: the contract
  /// [layerProcessName] keeps, the English being the report's.
  String runtimePathName(String key, String fallback) =>
      _values['runtimePath.$key'] ?? fallback;

  String runtimePathActive(String key, String active, String fallback) =>
      _values['runtimePathActive.$key.$active'] ?? fallback;

  String runtimePathDetail(String key, String fallback) =>
      _values['runtimePathDetail.$key'] ?? fallback;

  /// A word Flutter's own windows and menus show (`frameworkWordsIn`), in
  /// every language but English, whose words are Flutter's.
  String frameworkWord(String key) => _values['framework.$key']!;
  String get gpuPreferenceLabel => _s('gpuPreferenceLabel');
  String get gpuInUseLabel => _s('gpuInUseLabel');
  String get gpuPreferenceHelp => _s('gpuPreferenceHelp');
  String get gpuPreferenceAuto => _s('gpuPreferenceAuto');
  String get gpuPreferenceLowPower => _s('gpuPreferenceLowPower');
  String get gpuPreferenceHighPerformance =>
      _s('gpuPreferenceHighPerformance');
  String get gpuPreferenceNextLaunch => _s('gpuPreferenceNextLaunch');
  String get gpuPreferenceNotOnMacOS => _s('gpuPreferenceNotOnMacOS');
  String get gpuPreferenceDriverPicks => _s('gpuPreferenceDriverPicks');
  String get gpuPreferenceOneGpu => _s('gpuPreferenceOneGpu');
  String get fxPluginShareLabel => _s('fxPluginShareLabel');
  String get fxPluginShareHelp => _s('fxPluginShareHelp');
  String get fxPluginShareTenThousand => _s('fxPluginShareTenThousand');
  String get fxPluginShareHundredThousand => _s('fxPluginShareHundredThousand');
  String get fxPluginShareMillion => _s('fxPluginShareMillion');
  String get fxPluginShareTenMillion => _s('fxPluginShareTenMillion');
  String get fxPluginShareHundredMillion => _s('fxPluginShareHundredMillion');
  String get fxPluginShareUncut => _s('fxPluginShareUncut');

  // --- The timeline action toolbar and its flyouts ---
  String get tlNoLayers => _s('tlNoLayers');

  /// The notice over a rasterize that left rows the references they are —
  /// a file that would not open, a use changed while it was read
  /// (🗣️F-374-Q11 「막고 경고」).
  String get rasterizeLeftReferences => _s('rasterizeLeftReferences');
  String get tlLegendLayer => _s('tlLegendLayer');
  String get tlAllDisplayedOpacity => _s('tlAllDisplayedOpacity');
  String get tlLinkedWith => _s('tlLinkedWith');

  /// The reference row's file button — its tooltip, the button being an
  /// icon only — and its popover's first line when the press acts on
  /// several rows (미디어 배치 라운드 3).
  String get tlLayerReference => _s('tlLayerReference');
  String get tlSelectedLayers => _s('tlSelectedLayers');

  /// The reference popover's swap — its tooltip, and the title of the
  /// window it picks the file in (🗣️I-222, 유저 2026-12-13).
  String get tlReferenceSwap => _s('tlReferenceSwap');

  /// The reference popover's warning line: the row runs [frames] PROJECT
  /// frames past the end of the file it points at (유저 2026-09-12).
  ///
  /// ⚠️A METHOD, so the reader table above does not list it — that table is
  /// built by scanning this file for `String get`, and a key taking `{n}`
  /// has no getter to scan. `exCelCount` is the same shape for the same
  /// reason; ADDING a line for this one turns the table's own check red.
  String tlReferenceSourceShort(int frames) =>
      _s('tlReferenceSourceShort').replaceFirst('{n}', '$frames');

  String get tlAudioGroup => _s('tlAudioGroup');
  String get tlSoundVolume => _s('tlSoundVolume');
  String get tlNameTagGroup => _s('tlNameTagGroup');
  String get tlBurnInGroup => _s('tlBurnInGroup');
  String get tlReferenceGroup => _s('tlReferenceGroup');
  String get tlTransformGroup => _s('tlTransformGroup');
  String get tlLaneScale => _s('tlLaneScale');
  String get tlLaneRotation => _s('tlLaneRotation');
  String get tlLanePosition => _s('tlLanePosition');
  String get tlLanePositionX => _s('tlLanePositionX');
  String get tlLanePositionY => _s('tlLanePositionY');
  String get tlLaneTellApart => _s('tlLaneTellApart');
  String get tlLaneOpacity => _s('tlLaneOpacity');
  String get tlLaneAnchorPoint => _s('tlLaneAnchorPoint');
  String get tlBypassLaneTemplate => _s('tlBypassLaneTemplate');
  String get tlApplyLaneTemplate => _s('tlApplyLaneTemplate');
  String get tlRunEdgeNone => _s('tlRunEdgeNone');
  String get tlRunEdgeHold => _s('tlRunEdgeHold');
  String get tlSelectedFrameRange => _s('tlSelectedFrameRange');
  String get tlSelectedLaneRange => _s('tlSelectedLaneRange');
  String get tlSelectedCell => _s('tlSelectedCell');
  String get tlSelectedPanelRange => _s('tlSelectedPanelRange');
  String get semLayer => _s('semLayer');
  String get semSelectedLayer => _s('semSelectedLayer');
  String get semTrack => _s('semTrack');
  String get semSelectedTrack => _s('semSelectedTrack');
  String get sbVideoTrack => _s('sbVideoTrack');
  String get tlKindAnimation => _s('tlKindAnimation');
  String get tlKindStoryboard => _s('tlKindStoryboard');
  String get tlKindImage => _s('tlKindImage');
  String get tlKindAdjustment => _s('tlKindAdjustment');
  String get tlKindUnread => _s('tlKindUnread');
  String get unreadRowsMakeNoCopy => _s('unreadRowsMakeNoCopy');
  String get tlKindFolder => _s('tlKindFolder');

  /// What a hand does to the layers inside a cel.
  String get innerLayerAdd => _s('innerLayerAdd');
  String get innerLayerDelete => _s('innerLayerDelete');
  String get innerLayerMergeDown => _s('innerLayerMergeDown');
  String get innerLayerIntoFolder => _s('innerLayerIntoFolder');
  String get innerFolderDissolve => _s('innerFolderDissolve');

  /// A layer inside a cel nobody named, by its number in the cel.
  String innerLayerNumbered(int number) =>
      _s('innerLayerNumberedTemplate').replaceAll('{n}', '$number');
  String get tlKindSe => _s('tlKindSe');
  String get tlKindTransition => _s('tlKindTransition');
  String get tlKindCamera => _s('tlKindCamera');

  /// A row's kind said as a SCREEN-READER label: '{kind}' is the kind name.
  ///
  /// ⚠️A template rather than a suffix, because the suffix is not a suffix
  /// in every language — fr puts the noun first and ja/zh take no space.
  /// Building this by appending ' layer' was the reason the rail's labels
  /// could never be translated at all.
  String get tlKindSemanticTemplate => _s('tlKindSemanticTemplate');

  String get seNameTagShowLineLabel => _s('seNameTagShowLineLabel');
  String get seNameTagLineInkLabel => _s('seNameTagLineInkLabel');
  String get seNameTagTrackingLabel => _s('seNameTagTrackingLabel');
  String get seNameTagSizeLabel => _s('seNameTagSizeLabel');
  String get seNameTagNameInkLabel => _s('seNameTagNameInkLabel');
  String get burnInInkLabel => _s('burnInInkLabel');
  String get seNameTagBoxColorLabel => _s('seNameTagBoxColorLabel');
  String get seNameTagBoldLabel => _s('seNameTagBoldLabel');
  String get seNameTagItalicLabel => _s('seNameTagItalicLabel');
  String get seNameTagUnderlineLabel => _s('seNameTagUnderlineLabel');
  String get seNameTagStrikethroughLabel => _s('seNameTagStrikethroughLabel');

  /// The name-tag preview's FIXED samples (R5 #7) — it shows the look, not
  /// the block's own text, so these never change with the playhead.
  String get seNameTagPreviewName => _s('seNameTagPreviewName');
  String get seNameTagPreviewLine => _s('seNameTagPreviewLine');

  // --- The SE name tag editor (R5b) ---

  /// The cut-scoped camera row's DISPLAY name: "Direction layer". The code
  /// kind stays [LayerKind.instruction] (save compatibility) — only the word
  /// the user reads changed, so the camera section can name its three types
  /// apart: camera, direction layer, transition layer.
  String get tlKindInstruction => _s('tlKindInstruction');

  /// The WORD for the drawn-past-the-end margin, spelled across the handle in
  /// the ruler. The ruler prefixes it with the TERM that asked for the margin
  /// — "O.L のりしろ", "O.L 여백" — so the length says what caused it.
  ///
  /// Japanese keeps the trade word のりしろ; every other language says its own
  /// word for MARGIN, because のりしろ is not borrowed outside Japanese.
  String get tlNoriShiro => _s('tlNoriShiro');
  String get tlLayerCommands => _s('tlLayerCommands');
  String get tlFrameCommands => _s('tlFrameCommands');
  String get tlLayer => _s('tlLayer');
  String get tlFrame => _s('tlFrame');
  String get tlEdit => _s('tlEdit');
  String get tlEditCommands => _s('tlEditCommands');
  String get tlKey => _s('tlKey');
  /// I-25: the link window's button, and why it is off on a linked cut's row.
  String get linkWindowUnlink => _s('linkWindowUnlink');
  String get linkWindowUnlinkLinkedCut => _s('linkWindowUnlinkLinkedCut');

  /// I-150-Q3 · Q6: the sync window's title — the cut it is in the other
  /// timelines, as [tlLinkedWith] is the link window's (유저 2026-11-04:
  /// 「동기 대상 뭐 이런식?」) — and the button that makes it a cut of its own.
  String get syncedWith => _s('syncedWith');
  String get linkWindowUnsync => _s('linkWindowUnsync');
  String get tlResetGroup => _s('tlResetGroup');
  String get tlEffects => _s('tlEffects');
  String get tlEffectPresets => _s('tlEffectPresets');
  String get tlEffectsOfSound => _s('tlEffectsOfSound');
  String get tlEffectsOfPicture => _s('tlEffectsOfPicture');

  /// The fx presets this device keeps (I-224): the window's title — and
  /// the library's name, as the settings file's row reads it — its buttons,
  /// the name a preset is asked for under, and what bringing one says.
  String get motionPresetsTitle => _s('motionPresetsTitle');
  String get tlMotionPresetsOpen => _s('tlMotionPresetsOpen');
  String get motionPresetAdd => _s('motionPresetAdd');
  String motionPresetBrought(String name) =>
      _s('motionPresetBroughtTemplate').replaceAll('{name}', name);
  String get presetKindMotion => _s('presetKindMotion');
  String get fxPresetsTitle => _s('fxPresetsTitle');
  String get fxPresetAdd => _s('fxPresetAdd');

  /// A paste read the text on the clipboard, and it is no copy of the app's.
  String get clipboardHoldsNoCopy => _s('clipboardHoldsNoCopy');

  /// The project [name] was read for its effects, and has none.
  String projectHasNoEffects(String name) =>
      _s('projectHasNoEffectsTemplate').replaceAll('{name}', name);
  String get keptPresetNameEmpty => _s('keptPresetNameEmpty');
  String get keptPresetRename => _s('keptPresetRename');
  String get keptPresetExport => _s('keptPresetExport');
  String get keptPresetImport => _s('keptPresetImport');
  String get keptPresetDelete => _s('keptPresetDelete');
  String keptPresetDeleteBody(String name) =>
      _s('keptPresetDeleteTemplate').replaceAll('{name}', name);
  String fxPresetBrought(String name) =>
      _s('fxPresetBroughtTemplate').replaceAll('{name}', name);

  /// A preset file (`.anipreset`): the kind in its name — its extension says
  /// only that it holds presets — and what is said of one that holds what
  /// this build reads as no preset.
  String get presetKindPalette => _s('presetKindPalette');
  String get presetKindShortcuts => _s('presetKindShortcuts');
  String get presetKindSheetForm => _s('presetKindSheetForm');
  String get presetKindFx => _s('presetKindFx');
  String get labelWordsTitle => _s('labelWordsTitle');
  String get labelWordsLanguage => _s('labelWordsLanguage');
  String get labelWordsStages => _s('labelWordsStages');
  String get labelWordsCorrections => _s('labelWordsCorrections');
  String get labelWordsShortForm => _s('labelWordsShortForm');
  String get labelWordsResetAll => _s('labelWordsResetAll');
  String get labelWordsBrought => _s('labelWordsBrought');
  String get labelWordsSuffixLettersOnly => _s('labelWordsSuffixLettersOnly');
  String get labelWordsSuffixTaken => _s('labelWordsSuffixTaken');
  String presetsUnread(String name) =>
      _s('presetsUnreadTemplate').replaceAll('{name}', name);
  String get tlAddEffectTemplate => _s('tlAddEffectTemplate');
  String get tlDropIntoFolderTemplate => _s('tlDropIntoFolderTemplate');
  String get tlDropOutOfFolder => _s('tlDropOutOfFolder');
  String get tlDropAttachSyncedTemplate => _s('tlDropAttachSyncedTemplate');
  String get tlDropAttachFreeTemplate => _s('tlDropAttachFreeTemplate');

  /// The attach arrow's tip: which of the two the row is (I-229).
  String get tlAttachSynced => _s('tlAttachSynced');
  String get tlAttachFree => _s('tlAttachFree');

  /// An attach in words — the row it rides by [name], and whether it rides
  /// SYNCED or free (「A에 어태치 (싱크)」). The timeline's drag caret, the
  /// import window's place of a folder's correction, and the room that
  /// place keeps were three spellings of it.
  String tlDropAttach(String name, {required bool synced}) =>
      (synced ? tlDropAttachSyncedTemplate : tlDropAttachFreeTemplate)
          .replaceAll('{name}', name);

  String get tlDropDetachAttach => _s('tlDropDetachAttach');

  /// ⑦: the one landing a folder attach has no home for — an organizer
  /// folder is FLAT, so a folder carrying a folder cannot become one.


  /// 폴더가 어태치가 될 때 fx 를 잃는다는 확인창(유저 2026-08-29). ⚠️「fx」는
  /// **fx 를 펼쳐서 보이는 전부**다 — 네임태그·트랜스폼·추가 fx. 그래서 문장도
  /// 나눠 쓰지 않고 「fx」 하나로 말한다.
  String get tlAttachDropsFxTitle => _s('tlAttachDropsFxTitle');
  String get tlAttachDropsFxBody => _s('tlAttachDropsFxBody');
  String get tlAttachDropsFxRows => _s('tlAttachDropsFxRows');

  /// The merge's warning (I-78-Q1 「포토샵 · 클튜처럼 (+경고)」): the merged
  /// row can hold one blend, so what it looks like over the rows under it
  /// may change — each line one way it may.
  String get tlMergeChangesTitle => _s('tlMergeChangesTitle');
  String get tlMergeChangesBody => _s('tlMergeChangesBody');
  String get tlMergeChanges => _s('tlMergeChanges');
  String get tlMergeChangeBlend => _s('tlMergeChangeBlend');
  String get tlMergeChangeClip => _s('tlMergeChangeClip');
  String get tlMergeChangeReadBy => _s('tlMergeChangeReadBy');
  String get tlMergeChangeFolder => _s('tlMergeChangeFolder');
  String get tlMergeChangeRiderOver => _s('tlMergeChangeRiderOver');
  String get tlMergeChangeRiderUnder => _s('tlMergeChangeRiderUnder');
  String get tlMergeChangeWall => _s('tlMergeChangeWall');

  /// The notice after a rasterize that made rows synced on the conte free,
  /// on timings of their own — `{names}` theirs (🗣️I-120-Q18 · Q20 「행
  /// 구조가 바뀌는건 안내문」).
  String get tlFxBakeRowsFreedTemplate => _s('tlFxBakeRowsFreedTemplate');

  /// ⛔No trailing '…' on a BAR BUTTON's writing (B9, 유저 2026-08-17:
  /// 「심플하게 編集」) — this one and [tlSetCommasN] wore it and read as
  /// ellipsized labels on device. ↩️The '…' stayed on menu ENTRIES that
  /// open a dialog until F-437 (유저 2026-10-21: 「이 ... 점 세개 삭제. 그냥
  /// 글자만 … 앱에서 찾아서 전부」): no action's name wears one now, a
  /// button's, a menu row's or the shortcut list's. A line that says
  /// something is under way (「저장 중…」) is not a name, and keeps its own.

  /// Design D: the rigid shove as a verb. PUSH opens frames at the anchor
  /// and everything after travels with its spacing; PULL closes them and
  /// stops where the first affected row runs out of room.
  String get tlPush => _s('tlPush');
  String get tlPull => _s('tlPull');
  String get tlSetCommasN => _s('tlSetCommasN');

  /// The conte sheet panel.

  /// The conte panel's page readout on the two pages that carry no number.

  /// What the conte PRINTS — read from the NOTATION language's table, not
  /// the program's (`conteWordsIn`).
  String get cnHeadCut => _s('cnHeadCut');
  String get cnHeadPicture => _s('cnHeadPicture');
  String get cnHeadAction => _s('cnHeadAction');
  String get cnHeadDialogue => _s('cnHeadDialogue');
  String get cnHeadSeconds => _s('cnHeadSeconds');
  String get cnCoverCuts => _s('cnCoverCuts');
  String get cnCoverArtist => _s('cnCoverArtist');
  String get cnLinkedCuts => _s('cnLinkedCuts');
  String get cnCutHead => _s('cnCutHead');
  String get cnCutTail => _s('cnCutTail');
  String get cnWholeCut => _s('cnWholeCut');
  String get cnOlLength => _s('cnOlLength');

  /// What the timesheet PRINTS — read from the NOTATION language's table,
  /// not the program's (`timesheetWordsIn`): its header boxes' labels, and
  /// the words a repeat (UI-R10 #6) and a whole-cut hold (UI-R11 #15) print
  /// down their column. Not the info dialog's field names (`sheetField*`):
  /// those are the program's, and the paper keeps its forms' own shorthand.
  String get sheetPrintEpisode => _s('sheetPrintEpisode');
  String get sheetPrintTitle => _s('sheetPrintTitle');
  String get sheetPrintScene => _s('sheetPrintScene');
  String get sheetPrintCut => _s('sheetPrintCut');
  String get sheetPrintDuration => _s('sheetPrintDuration');
  String get sheetPrintName => _s('sheetPrintName');
  String get sheetPrintPage => _s('sheetPrintPage');
  String get sheetPrintRepeat => _s('sheetPrintRepeat');
  String get sheetPrintHold => _s('sheetPrintHold');

  /// '{n}' is the comma count.
  String get tlSetCommaTemplate => _s('tlSetCommaTemplate');
  String get tlProjectAudioRate => _s('tlProjectAudioRate');
  String get tlShowSeRows => _s('tlShowSeRows');
  String get tlShowCameraRows => _s('tlShowCameraRows');
  String get tlPinSeRows => _s('tlPinSeRows');

  /// The conte panel's words row's show (I-219) — the row named as the
  /// conte sheet heads its column ([cnHeadAction]).
  String get tlShowConteWordsRows => _s('tlShowConteWordsRows');
  String get tlPinCameraRows => _s('tlPinCameraRows');

  // --- The cut command group ---
  /// The cut PILL's name cell — the noun itself, beside [tlLayer] and
  /// [tlFrame]. The pill's first cell writes the noun out (유저 확정: 컷 ·
  /// 레이어 · 프레임은 아이콘 말고 텍스트), so all three need a short word.
  String get tlCut => _s('tlCut');
  String get cutCommands => _s('cutCommands');
  /// The cut button's row for the active cut's length, and the title of
  /// the window it opens: 🗣️call-the-cut-end-the-cut-length (유저
  /// 2026-12-02): 「엔드라인의 호칭 자체도 컷 길이로 하고 그 ui를 부르는
  /// 말만 엔드라인으로」 — the length is the cut length (カット尺), and only
  /// the line on the rulers is the end line. ↩️It read 「엔드라인」.
  String get cutEndLine => _s('cutEndLine');
  /// The cut's own answer beside the work's ([WorkAndCutSettingField]).
  String get cutOwnSetting => _s('cutOwnSetting');

  // --- The media pool ---
  String get mediaActions => _s('mediaActions');
  String get mediaPoolEmpty => _s('mediaPoolEmpty');
  String get mediaRename => _s('mediaRename');

  /// The pool row's way onto the timeline for a hand that would rather
  /// not drag — and the only way at all until the drop targets land.
  String get mediaPlace => _s('mediaPlace');

  String get mediaRelink => _s('mediaRelink');
  String get mediaReadAgain => _s('mediaReadAgain');

  /// RELINK-2: the loss banner. `{n}` is replaced with the count rather
  /// than concatenated at the call site, because the number sits in a
  /// different place in each language ("3 files not found" vs "못 찾은
  /// 파일 3개").
  String get mediaMissingCount => _s('mediaMissingCount');
  String get mediaFindInFolder => _s('mediaFindInFolder');

  /// The batch-relink preview. `{m}` of `{n}` — shown BEFORE anything is
  /// applied, because a folder that matches almost nothing is the signal
  /// that the wrong folder was picked.
  String get mediaRelinkFound => _s('mediaRelinkFound');

  /// While the candidate folder is being read — which on a cloud folder
  /// means every same-size candidate is being fetched.
  String get mediaRelinkScanning => _s('mediaRelinkScanning');
  String get mediaRemove => _s('mediaRemove');
  String get mediaNewFolder => _s('mediaNewFolder');
  String get mediaSortByName => _s('mediaSortByName');
  String get mediaRenameFolder => _s('mediaRenameFolder');
  String get mediaDeleteFolder => _s('mediaDeleteFolder');

  /// The icon view's way out of the folder it stands in, to the one
  /// holding it (I-221-Q1).
  String get mediaFolderUp => _s('mediaFolderUp');

  /// F-118: removing a pool file something still uses — the question, and
  /// the heading over the list of uses that it and the in-use mark's window
  /// both show.
  String get mediaRemoveInUse => _s('mediaRemoveInUse');
  String get mediaUsesHeading => _s('mediaUsesHeading');
  String get mediaRegisterInProject => _s('mediaRegisterInProject');
  String get mediaExportOriginal => _s('mediaExportOriginal');
  String get mediaExportWavNoAudio => _s('mediaExportWavNoAudio');
  String get mediaExportWavUnread => _s('mediaExportWavUnread');
  String get mediaCarriedState => _s('mediaCarriedState');
  String get mediaReferencedState => _s('mediaReferencedState');

  /// The media pool's two view buttons right of its ＋ — and the columns its
  /// list shows (🗣️asset-placement-presets Q4 · Q6, 유저 2026-11-17).
  String get mediaViewPresets => _s('mediaViewPresets');
  String get mediaViewIcons => _s('mediaViewIcons');
  String get mediaViewList => _s('mediaViewList');
  String get mediaLength => _s('mediaLength');
  String get mediaVideoFacts => _s('mediaVideoFacts');
  String get mediaAudioFacts => _s('mediaAudioFacts');
  String get mediaKindOfLayer => _s('mediaKindOfLayer');

  /// The sync window's field for a placed row's name — the pool's name the
  /// row took when it was placed (🗣️F-705-Q1, 유저 2026-12-13).
  String get mediaSyncLayerName => _s('mediaSyncLayerName');
  String get mediaStart => _s('mediaStart');
  String get mediaEnd => _s('mediaEnd');
  String mediaPages(int count) =>
      _s('mediaPagesTemplate').replaceAll('{n}', '$count');

  /// What the lane of what is drawn on the canvas reads: how many corners a
  /// mask's Path has, and how many handles of a mesh are carried.
  String drawnPoints(int count) =>
      _s('drawnPointsTemplate').replaceAll('{n}', '$count');
  String get mediaMono => _s('mediaMono');
  String get mediaStereo => _s('mediaStereo');
  String mediaChannels(int count) =>
      _s('mediaChannelsTemplate').replaceAll('{n}', '$count');
  String get mediaPresetMenu => _s('mediaPresetMenu');
  String get mediaPresetSpan => _s('mediaPresetSpan');
  String mediaPresetTitle(String name) =>
      _s('mediaPresetTitleTemplate').replaceAll('{name}', name);
  String get mediaSync => _s('mediaSync');
  String mediaSyncTitle(String name) =>
      _s('mediaSyncTitleTemplate').replaceAll('{name}', name);
  String get mediaSyncFields => _s('mediaSyncFields');
  String mediaSyncPlaces({required int total, required int parting}) =>
      _s('mediaSyncPlacesTemplate')
          .replaceAll('{total}', '$total')
          .replaceAll('{parting}', '$parting');
  String get mediaSyncSame => _s('mediaSyncSame');
  String mediaSyncApply(int count) => count == 0
      ? commonApply
      : _s('mediaSyncApplyTemplate').replaceAll('{n}', '$count');
  String get mediaSyncApplyAll => _s('mediaSyncApplyAll');
  String mediaSyncApplyAllOf(int count) => count == 0
      ? mediaSyncApplyAll
      : _s('mediaSyncApplyAllTemplate').replaceAll('{n}', '$count');

  /// Shown on opening a project written by a build that kept its media in
  /// a sibling folder. `{name}` is that folder.
  ///
  /// It says the folder is dead and what makes it collectable, and stops
  /// there: the app does not delete the user's files. It reappears on
  /// every open until they do, which is honest — the folder is still
  /// there, and the media inside it is still the only copy until a save
  /// takes it in.
  String get projectLegacyAssetsFolder => _s('projectLegacyAssetsFolder');
  String get mediaOpenInViewer => _s('mediaOpenInViewer');
  String get mediaOpenInSubViewer => _s('mediaOpenInSubViewer');

  // --- The media viewer (R4, §6-h) ---
  String get mediaViewerEmpty => _s('mediaViewerEmpty');
  String get mediaViewerOpenFile => _s('mediaViewerOpenFile');
  String get mediaViewerCloseFile => _s('mediaViewerCloseFile');
  String get mediaViewerLoadFailed => _s('mediaViewerLoadFailed');
  String get mediaViewerCutTooLarge => _s('mediaViewerCutTooLarge');
  String get mediaViewerCannotDisplay => _s('mediaViewerCannotDisplay');
  String get mediaViewerNoPdfRenderer => _s('mediaViewerNoPdfRenderer');
  String get mediaViewerNoVideoDecoder => _s('mediaViewerNoVideoDecoder');

  /// A movie whose [codec] nothing on this device decodes, and what opens it
  /// (`viewerCouldNotOpen`).
  String mediaViewerNoCodec(String codec) =>
      _s('mediaViewerNoCodecTemplate').replaceAll('{codec}', codec);

  /// Under [mediaViewerNoCodec], of an H.265 movie on Windows.
  String get mediaViewerHevcExtension => _s('mediaViewerHevcExtension');

  /// Sound the viewer cannot read. ⚠️Its own sentence rather than the
  /// generic 「이 종류는 표시할 수 없다」, for the reason the video one has
  /// its own: a missing decoder is a different BUILD, which is something
  /// the reader can act on.
  String get mediaViewerNoAudioDecoder => _s('mediaViewerNoAudioDecoder');

  /// 🚨★★★EVERY PICKER SHOWS EVERY FILE — 유저 2026-08-29: 「픽커는 어떤
  /// 플랫폼이든 어떤 확장자던 선택할수 있게하고, 대응만 지원안되는
  /// 확장자면 그 때 해당 파일 지원안된다고 안내창 띄우게」. This is that
  /// notice.
  String get unsupportedFileTitle => _s('unsupportedFileTitle');

  /// What that notice says, whatever was refused and however many: the
  /// formats this particular opening accepts, [extensions] lower-case and
  /// without dots.
  ///
  /// ⛔It names no file — the files go in the list beneath it (유저
  /// 2026-08-29: 「지원하지 않는 파일이 감지되었습니다. 라는 안내창으로
  /// 두번째줄에 해당 파일들이라는 항목으로 … 파일주소,이름들 표시」).
  /// ↩️It was born with a `{name}` beside the formats, and every caller
  /// filled the formats alone: the placeholder showed in every refusal, in
  /// every language (서피스 AI 실기 2026-10-23, card
  /// open-door-windows-open-with). So the sentence is filled here, where
  /// its placeholders are written.
  String unsupportedFileMessage(Iterable<String> extensions) =>
      _s('unsupportedFileMessageTemplate').replaceAll(
        '{kinds}',
        extensions.map((extension) => '.$extension').join(', '),
      );

  /// The gear on every canvas pill. Not "view settings" — the host puts its
  /// own verbs in the same list (유저 확정 2026-08-13: 등록·맞바꾸기는 ⚙ 안으로).
  String get panelSettings => _s('panelSettings');
  String get mediaViewerSwap => _s('mediaViewerSwap');
  String get mediaViewerRegisterAsset => _s('mediaViewerRegisterAsset');

  // --- Workspace panel names ---
  String get panelCanvas => _s('panelCanvas');
  String get panelColor => _s('panelColor');
  String get colorViewWheel => _s('colorViewWheel');
  String get colorViewSquare => _s('colorViewSquare');
  String get colorViewRgb => _s('colorViewRgb');
  String get colorViewHsv => _s('colorViewHsv');
  String get panelColorPalette => _s('panelColorPalette');
  String get transportIn => _s('transportIn');
  String get transportOut => _s('transportOut');
  String get transportToStart => _s('transportToStart');
  String get transportToEnd => _s('transportToEnd');
  String get transportLoop => _s('transportLoop');
  String get transportOnce => _s('transportOnce');
  String get transportPrevFrame => _s('transportPrevFrame');
  String get transportNextFrame => _s('transportNextFrame');
  String get colorRecent => _s('colorRecent');
  String get colorBackgroundSwap => _s('colorBackgroundSwap');
  String get paletteViewCompact => _s('paletteViewCompact');
  String get paletteViewCards => _s('paletteViewCards');
  String get paletteNew => _s('paletteNew');

  /// A new palette's name, 「팔레트 N」 (I-131-Q2), and back: the number a
  /// name of that pattern carries, null for any other name — both read off
  /// the one template, so the two cannot disagree.
  String paletteNumbered(int number) =>
      _s('paletteNumberedTemplate').replaceAll('{n}', '$number');
  int? paletteNumberOf(String name) {
    final template = RegExp.escape(_s('paletteNumberedTemplate'));
    final number = RegExp(
      '^${template.replaceAll(RegExp.escape('{n}'), r'(\d+)')}\$',
    ).firstMatch(name)?.group(1);
    return number == null ? null : int.parse(number);
  }

  String get paletteMakeDefault => _s('paletteMakeDefault');
  String get paletteDuplicate => _s('paletteDuplicate');
  String get paletteExport => _s('paletteExport');
  String paletteBrought(String name) =>
      _s('paletteBroughtTemplate').replaceAll('{name}', name);
  String get paletteDeleteTitle => _s('paletteDeleteTitle');
  String paletteDeleteBody(String name) =>
      _s('paletteDeleteTemplate').replaceAll('{name}', name);
  String get paletteRemoveCurrent => _s('paletteRemoveCurrent');
  String get paletteLock => _s('paletteLock');
  String get paletteMore => _s('paletteMore');
  String get penPressureTitle => _s('penPressureTitle');
  String get brushDynamicsTitle => _s('brushDynamicsTitle');
  String get curveSourcePressure => _s('curveSourcePressure');
  String get curveSourceTilt => _s('curveSourceTilt');
  String get curveSourceSpeed => _s('curveSourceSpeed');
  String get curveSourceRandom => _s('curveSourceRandom');
  String get curveMinimum => _s('curveMinimum');
  String get curveMaximum => _s('curveMaximum');
  String get curveTiltFlat => _s('curveTiltFlat');
  String get curveTiltUpright => _s('curveTiltUpright');
  String get onionCurrentDrawing => _s('onionCurrentDrawing');
  String get audioLevelMeter => _s('audioLevelMeter');
  String get panelMedia => _s('panelMedia');
  String get panelMediaViewer => _s('panelMediaViewer');
  String get panelMediaViewerSub => _s('panelMediaViewerSub');
  String get panelOnionSkin => _s('panelOnionSkin');
  String get panelStopwatch => _s('panelStopwatch');
  String get panelShiage => _s('panelShiage');
  String get shiageView => _s('shiageView');
  String get shiageOneColour => _s('shiageOneColour');
  String get shiageOneColourSwatch => _s('shiageOneColourSwatch');
  String get shiagePaper => _s('shiagePaper');
  String get shiagePaperSwatch => _s('shiagePaperSwatch');
  String get shiageCheck => _s('shiageCheck');
  String get shiageSemiTransparent => _s('shiageSemiTransparent');
  String get shiageTraceColours => _s('shiageTraceColours');
  String get shiageColours => _s('shiageColours');
  String get shiageGaps => _s('shiageGaps');
  String get shiageGapThickness => _s('shiageGapThickness');
  String shiageFaintColours(int colours) =>
      _s('shiageFaintColours').replaceAll('{n}', '$colours');
  String get panelEffects => _s('panelEffects');
  String get panelLayers => _s('panelLayers');
  String get layersViewAll => _s('layersViewAll');
  String get layersViewNow => _s('layersViewNow');
  String get layersOrderDown => _s('layersOrderDown');
  String get layersOrderUp => _s('layersOrderUp');
  String get layersPicturesNone => _s('layersPicturesNone');
  String get layersPicturesMedium => _s('layersPicturesMedium');
  String get layersPicturesLarge => _s('layersPicturesLarge');
  String get railCollapseCels => _s('railCollapseCels');
  String get railExpandCels => _s('railExpandCels');
  String get stopwatchStart => _s('stopwatchStart');
  String get stopwatchStop => _s('stopwatchStop');
  String get stopwatchLap => _s('stopwatchLap');
  String get stopwatchReset => _s('stopwatchReset');
  String get stopwatchApply => _s('stopwatchApply');
  String get stopwatchTimecode => _s('stopwatchTimecode');
  String get panelToolSize => _s('panelToolSize');

  /// What the tool size panel's ＋ is refused with (I-170, 유저 2026-11-13:
  /// 「입력한게 중복된거면 거부. 존재한다는 메시지창과함께」).
  String get toolSizeAlreadyThere => _s('toolSizeAlreadyThere');
  /// 🗣️F-76 (유저 2026-09-11): 「콘티패널은 지금의 스토리보드패널을
  /// 콘티패널로 명명하고, 기존 콘티패널은 알기쉽게 콘티 프리뷰 패널이나 콘티
  /// 용지 패널? 이거는 이름은 제안해주도록」 — F-76-Q1 (09-30): 「콘티 용지」.
  /// Until then the two panels shared one Korean name. The code names follow
  /// separately (storyboard → conte, conte → conteSheet).
  String get panelStoryboard => _s('panelStoryboard');
  String get panelTimeline => _s('panelTimeline');
  String get timelines => _s('timelines');

  /// The timeline panel's cut list (I-154): its heading and its button's
  /// tooltip.
  String get cuts => _s('cuts');
  String timelineNumbered(int number) =>
      _s('timelineNumberedTemplate').replaceAll('{n}', '$number');
  String get timelineNew => _s('timelineNew');
  String get timelineRename => _s('timelineRename');
  String get timelineDuplicate => _s('timelineDuplicate');
  String get timelineDelete => _s('timelineDelete');
  String get panelTimesheet => _s('panelTimesheet');
  String get panelConte => _s('panelConte');
  String get panelEnvelope => _s('panelEnvelope');
  String get commonRegister => _s('commonRegister');
  String get commonNameField => _s('commonNameField');

  /// What a copy is first called, in every list that copies — palettes,
  /// shortcut presets, timelines. I-150: the third made it one word; ko
  /// keeps 「복사본」, the first of the two to land (10-18, over 10-28).
  String copyNamed(String name) =>
      _s('copyNameTemplate').replaceAll('{name}', name);
  String get tipRegisterTitle => _s('tipRegisterTitle');
  String get panelToolLibrary => _s('panelToolLibrary');
  String get panelCollapseRegion => _s('panelCollapseRegion');
  String get panelNewGroup => _s('panelNewGroup');
  String get panelRegionWidth => _s('panelRegionWidth');
  String get panelExpandRegion => _s('panelExpandRegion');
  String get panelToolSettings => _s('panelToolSettings');
  String get panelTools => _s('panelTools');

  // --- The onion skin panel ---
  String get onionBeforeTint => _s('onionBeforeTint');
  String get onionAfterTint => _s('onionAfterTint');
  String get onionGhostColorHelp => _s('onionGhostColorHelp');
  String get onionPegCountHelp => _s('onionPegCountHelp');
  String get onionPlacementHelp => _s('onionPlacementHelp');
  String get onionStepBlocks => _s('onionStepBlocks');
  String get onionStepBlocksDrawings => _s('onionStepBlocksDrawings');
  String get onionStepFrames => _s('onionStepFrames');
  String get onionModeColors => _s('onionModeColors');
  String get onionModeImages => _s('onionModeImages');
  String get onionPlacementOnTop => _s('onionPlacementOnTop');
  String get onionPlacementInPlace => _s('onionPlacementInPlace');
  String onionPegBefore(int n) =>
      _s('onionPegBeforeTemplate').replaceAll('{n}', '$n');
  String onionPegAfter(int n) =>
      _s('onionPegAfterTemplate').replaceAll('{n}', '$n');

  // --- The shortcut editor ---
  String get shortcutTitle => _s('shortcutTitle');
  String get shortcutResetPreset => _s('shortcutResetPreset');
  String shortcutResetPresetBody(String name) =>
      _s('shortcutResetPresetTemplate').replaceAll('{name}', name);
  String get shortcutResetToDefault => _s('shortcutResetToDefault');
  String get shortcutUnassign => _s('shortcutUnassign');
  String get shortcutRecordNew => _s('shortcutRecordNew');
  String get shortcutRecordOver => _s('shortcutRecordOver');
  String get shortcutTouch => _s('shortcutTouch');
  String get shortcutSearch => _s('shortcutSearch');
  String get shortcutSearchByKey => _s('shortcutSearchByKey');
  String get shortcutSearchByKeyClear => _s('shortcutSearchByKeyClear');
  String get shortcutConflictBanner => _s('shortcutConflictBanner');

  /// The keyboard drawing's switch to the Korean board (US · JIS · ISO are
  /// written so in every language).
  String get shortcutBoardKorean => _s('shortcutBoardKorean');

  /// What lets go of the search by words and by key at once.
  String get shortcutFilterClear => _s('shortcutFilterClear');

  /// The found list's heading: [what] was searched for, [count] found.
  String shortcutFound(String what, int count) => _s('shortcutFoundTemplate')
      .replaceAll('{what}', what)
      .replaceAll('{n}', '$count');

  /// The key the list is searched by, in the found list's heading.
  String shortcutSoughtKey(String key) =>
      _s('shortcutSoughtKeyTemplate').replaceAll('{key}', key);

  /// What a clashing action's name does, pressed (I-158): [key] stays on
  /// [name] alone and leaves [others].
  String shortcutClashKeep(String key, String name, String others) =>
      _s('shortcutClashKeepTemplate')
          .replaceAll('{key}', key)
          .replaceAll('{name}', name)
          .replaceAll('{others}', others);
  String get shortcutRecordingHint => _s('shortcutRecordingHint');

  String get shortcutPresets => _s('shortcutPresets');
  String get shortcutPresetNew => _s('shortcutPresetNew');
  String get shortcutPresetNameEmpty => _s('shortcutPresetNameEmpty');
  String get shortcutPresetDelete => _s('shortcutPresetDelete');
  String shortcutPresetDeleteBody(String name) =>
      _s('shortcutPresetDeleteTemplate').replaceAll('{name}', name);
  String get shortcutPresetRename => _s('shortcutPresetRename');
  String get shortcutPresetDuplicate => _s('shortcutPresetDuplicate');

  /// A program's shortcut files made into the new [preset] (I-107): how many
  /// of their keys an action took, and how many none did.
  String shortcutFileImported(String preset, int taken, int skipped) =>
      _s('shortcutFileImportedTemplate')
          .replaceAll('{preset}', preset)
          .replaceAll('{taken}', '$taken')
          .replaceAll('{skipped}', '$skipped');
  String shortcutFileUnreadable(String name) =>
      _s('shortcutFileUnreadableTemplate').replaceAll('{name}', name);
  String get shortcutPresetExport => _s('shortcutPresetExport');
  String shortcutPresetBrought(String name) =>
      _s('shortcutPresetBroughtTemplate').replaceAll('{name}', name);

  // --- Playback transport and the sheet page rail ---
  String get playbackMode => _s('playbackMode');
  String get playbackModeSkipFrames => _s('playbackModeSkipFrames');
  String get playbackModeEveryPicture => _s('playbackModeEveryPicture');
  String get playbackModeRenderFirst => _s('playbackModeRenderFirst');
  String get playbackStop => _s('playbackStop');

  /// The frames a run did not show, in the slot left of its play button
  /// (T29) — said as the mode that skips them is named.
  String playbackDroppedCount(int count) =>
      _count('playbackDroppedCount', count);

  /// The sounds a run plays without, in the same slot as the drops
  /// (playback-says-the-sound-it-cannot-play, 유저 2026-10-17: 「재생 중 재생
  /// 버튼 줄 맨 앞에 빨간 경고 문구」).
  String playbackSilentCount(int count) =>
      _count('playbackSilentCount', count);

  /// The meter's seat, red, when the output would not open.
  String get playbackOutputRefused => _s('playbackOutputRefused');

  /// Why a sound cannot be played — the tooltip on its red cell.
  String soundCannotPlay(SoundCannotPlay why) =>
      _s('soundCannotPlay.${why.name}');
  String get sheetPreviousPage => _s('sheetPreviousPage');
  String get sheetNextPage => _s('sheetNextPage');
  String get sheetPageDrag => _s('sheetPageDrag');

  // --- Autosave settings ---
  String get autosaveTitle => _s('autosaveTitle');
  String get autosaveEvery => _s('autosaveEvery');
  String get autosaveSectionHelp => _s('autosaveSectionHelp');
  String get autosaveSwitchHelp => _s('autosaveSwitchHelp');
  String get appContainerTitle => _s('appContainerTitle');
  String get appContainerHelp => _s('appContainerHelp');
  String get commonMinutesShort => _s('commonMinutesShort');

  // --- The export window ---
  String get exExport => _s('exExport');
  String get exAddToQueue => _s('exAddToQueue');
  String get exImage => _s('exImage');
  String get exVideo => _s('exVideo');
  String get exCels => _s('exCels');
  String get exSimpleCels => _s('exSimpleCels');
  String get exAeScript => _s('exAeScript');
  String get exFormat => _s('exFormat');
  String get exOptions => _s('exOptions');
  String get exNaming => _s('exNaming');
  String get exScope => _s('exScope');
  String get exQuality => _s('exQuality');
  String get exCodec => _s('exCodec');
  String get exBitrate => _s('exBitrate');
  String get exChannels => _s('exChannels');
  String get exCompression => _s('exCompression');
  String get exAlpha => _s('exAlpha');
  String get exAlphaStraight => _s('exAlphaStraight');
  String get exAlphaPremultiplied => _s('exAlphaPremultiplied');
  String get exWebpLossless => _s('exWebpLossless');
  String get exWebpLossy => _s('exWebpLossy');
  String get exAudio => _s('exAudio');
  String get exHandOverDeclined => _s('exHandOverDeclined');
  String get exHandOverPending => _s('exHandOverPending');
  String get exHandOverPickAgain => _s('exHandOverPickAgain');
  String get exHandOverDiscard => _s('exHandOverDiscard');
  String get exSavePreset => _s('exSavePreset');
  String get exPresetNameEmpty => _s('exPresetNameEmpty');
  String get exBaseName => _s('exBaseName');
  String get exSuffix => _s('exSuffix');
  String get exSuffixLabel => _s('exSuffixLabel');
  String get exSuffixTip => _s('exSuffixTip');
  String get exPrefix => _s('exPrefix');

  /// The Cels list's band: what is laid over the drawing shown (F-289).
  String get exLayDirection => _s('exLayDirection');

  /// The pill that lays the cut's guides over it (I-105).
  String get exLayGuides => _s('exLayGuides');
  String get exCelFormat => _s('exCelFormat');
  String get exTimesheetFormat => _s('exTimesheetFormat');
  String get exEnvelopeFormat => _s('exEnvelopeFormat');
  String get exVideoFormat => _s('exVideoFormat');

  /// Why a drawing of the Cels list is no file as things stand — said at
  /// the pointer when its block is pressed (유저 2026-10-06: 「나갈 수 없는
  /// 그림은 작동하려하면 이유 띄우자」).
  String get noticeExportNoPicture => _s('noticeExportNoPicture');
  String get noticeExportNotPlaced => _s('noticeExportNotPlaced');
  String get noticeExportSameName => _s('noticeExportSameName');

  /// The export window's button that hands what the last run left to another
  /// app, on a phone and a tablet (`ShareSheet`).
  String get exShare => _s('exShare');
  String get noticeShareDidNotOpen => _s('noticeShareDidNotOpen');
  String get noticeShareTooMany => _s('noticeShareTooMany');
  String get exDigits => _s('exDigits');
  String get exApplyLayerFx => _s('exApplyLayerFx');
  String get exMuxSeMix => _s('exMuxSeMix');
  String get exXdtsInk => _s('exXdtsInk');
  String get exTdtsNewFile => _s('exTdtsNewFile');
  String get exTdtsAsTab => _s('exTdtsAsTab');
  String get exTabTakenTitle => _s('exTabTakenTitle');
  String exTabTakenBody(String tab) =>
      _s('exTabTakenBody').replaceAll('{tab}', tab);
  String get exTabAddAnother => _s('exTabAddAnother');

  /// A sheet of the XDTS Viewer's, as the export and the timesheet's paper
  /// name it — the viewer's name, its paper and the seconds a page holds
  /// (「XDTS Viewer A3 6초」).
  ///
  /// 🗣️I-201 (유저 2026-12-08): 「타임시트의 서식, B4 3초 이런거, XDTS 뷰어
  /// 기준이니까 XDTS Viewer B4 3초 이게 정확할듯. 길어지는거 문제없음」.
  /// ↩️「A3 6초」 alone (I-161-Q8), beside our own 「Anicel 6초」.
  String xdtsViewerSheetName(XdtsViewerSheet sheet) =>
      _s('xdtsViewerSheetTemplate')
          .replaceAll('{paper}', sheet.paper)
          .replaceAll('{seconds}', '${sheet.pageSeconds}');
  String get exLabel => _s('exLabel');
  String get exApply => _s('exApply');
  String get exKinds => _s('exKinds');
  String get exLayerFilter => _s('exLayerFilter');
  String get exSelBase => _s('exSelBase');
  String get exCelsLayersOut => _s('exCelsLayersOut');
  String get exSelAttach => _s('exSelAttach');
  String get exSelSheet => _s('exSelSheet');
  String get exSelDirection => _s('exSelDirection');
  String get exSelCustom => _s('exSelCustom');
  String get exPaperLabel => _s('exPaperLabel');
  String get exTakeLatest => _s('exTakeLatest');
  String get exFolders => _s('exFolders');
  String get exNameParts => _s('exNameParts');

  /// What 「폴더 생성」 and 「이름 지정」 do, on a hover of their names, and
  /// why the cut folder is held under a project-wide export (I-153).
  String get exFoldersTip => _s('exFoldersTip');
  String get exNamePartsTip => _s('exNamePartsTip');
  String get exCutFolderHeld => _s('exCutFolderHeld');
  String get exTarget => _s('exTarget');
  String get exLayer => _s('exLayer');
  String exCelCount(int count) => _count('exCelCount', count);

  /// The Cels list's warning of drawings that hold a picture and are no file
  /// for want of a name (I-153-Q5).
  String exUnnamedCels(int count) => _count('exUnnamedCels', count);

  String get exProject => _s('exProject');
  String get exCut => _s('exCut');
  String get exWhite => _s('exWhite');
  String get exBlack => _s('exBlack');
  String get exBackground => _s('exBackground');
  String get exOnScreen => _s('exOnScreen');
  String get exStratumPaper => _s('exStratumPaper');
  String get exStratumForm => _s('exStratumForm');
  String get exStratumContent => _s('exStratumContent');
  String get exStratumPicture => _s('exStratumPicture');
  String get exStratumInk => _s('exStratumInk');
  String get exLeftOutOfTheFile => _s('exLeftOutOfTheFile');
  String get exNoCels => _s('exNoCels');
  String get exNoCuts => _s('exNoCuts');
  String get exPresets => _s('exPresets');
  String get exQueue => _s('exQueue');
  String get exSize => _s('exSize');
  String get exCelSize => _s('exCelSize');

  /// The paper a cut envelope is written on: the cut's own pixels, or the
  /// real envelope's.
  String get exCutSize => _s('exCutSize');
  String get exRealSheet => _s('exRealSheet');

  /// A count said with its noun: `<key>One` at one, `<key>` otherwise — a
  /// language whose noun does not change simply says the same word twice.
  ///
  /// ⛔ONE RULE FOR EVERY COUNT (F-124, 2026-09-16). The export window glued
  /// an English `s` onto nine nouns through its own `_plural`, which no other
  /// language can use, while [exCelCount] had written the table's version out
  /// on its own.
  String _count(String key, int count) =>
      (count == 1 ? _s('${key}One') : _s(key)).replaceFirst('{n}', '$count');

  /// The export window's counts. The noun carries the export's kind where the
  /// finished sentence names one — 「3 sheet pages」, not 「3 pages」.
  String exFrameCount(int count) => _count('exFrameCount', count);
  String exPageCount(int count) => _count('exPageCount', count);
  String exFileCount(int count) => _count('exFileCount', count);

  /// How many files the Cels tab writes, said over its list: a cel, a page
  /// of a timesheet and a cut envelope are counted alike — in sheets, where
  /// the language counts them so (장 · 枚 · 张).
  String exWrittenCount(int count) => _count('exWrittenCount', count);
  String exJobCount(int count) => _count('exJobCount', count);
  String exContePageCount(int count) => _count('exContePageCount', count);

  /// How an export ends — the status line's sentences, each taking a count
  /// already said with its noun. ⚠️A name or a cut goes in LAST: it is the
  /// user's text, and a brace in it must not be read as a placeholder.
  String exCancelledAfter(String count) =>
      _s('exCancelledAfterTemplate').replaceAll('{count}', count);
  String exCancelledVideo(String count) =>
      _s('exCancelledVideoTemplate').replaceAll('{count}', count);
  String get exCancelled => _s('exCancelled');
  String exDone(String count) =>
      _s('exDoneTemplate').replaceAll('{count}', count);
  String exDoneSkipped(String count, int skipped) => _s(
    'exDoneSkippedTemplate',
  ).replaceAll('{skipped}', '$skipped').replaceAll('{count}', count);
  String exDoneFile(String name) =>
      _s('exDoneFileTemplate').replaceAll('{name}', name);
  String exDoneVideo(String count) =>
      _s('exDoneVideoTemplate').replaceAll('{count}', count);
  String exDoneConteDocument(String name, String count) => _s(
    'exDoneConteDocumentTemplate',
  ).replaceAll('{name}', name).replaceAll('{count}', count);
  String get exNothingInFrame => _s('exNothingInFrame');
  String exFailed(Object error) =>
      _s('exFailedTemplate').replaceAll('{error}', '$error');
  String exQueueRest(String count, {required int failed, required bool kept}) =>
      _s('exQueueRestTemplate')
          .replaceAll(
            '{failed}',
            failed > 0
                ? _s('exQueueFailedTemplate').replaceAll('{n}', '$failed')
                : '',
          )
          .replaceAll('{rest}', kept ? _s('exQueueRestKept') : '')
          .replaceAll('{count}', count);


  /// The file bar's words and the modules' one-line summaries.
  String get exFileLabel => _s('exFileLabel');
  /// The order an export takes on this machine, said beside its button —
  /// 🗣️F-221 (유저 2026-10-06): 「ios : 출력한 후 위치를 지정합니다 이런식으로
  /// os별로 어떻게 동작하는지 적어두고싶어. 그럼 알기쉬우니까」 · 「윈도우 :
  /// 위치를 지정하고 출력합니다 이런식으로 써주도록?」. ⚠️The one line of
  /// explanation this window carries: the user asked for it by name.
  String get exOrderAsksFirst => _s('exOrderAsksFirst');
  String get exOrderAsksAfter => _s('exOrderAsksAfter');

  /// [exOrderAsksFirst] where a folder is asked whose window cannot reach
  /// Google Drive — a warning, which the line may carry (H112-Q2, 유저
  /// 2026-11-30: 「…드라이브에 못내보냅니다 이런식으로? 메시지는 맡길게」).
  String get exOrderAsksFirstOffDrive => _s('exOrderAsksFirstOffDrive');
  String exSeMuxed(String codec) =>
      _s('exSeMuxedTemplate').replaceAll('{codec}', codec);
  String get exVectorPdf => _s('exVectorPdf');
  String get exFxOn => _s('exFxOn');
  String get exFxOff => _s('exFxOff');
  String get exFxBasic => _s('exFxBasic');
  String get exFxBasicOnly => _s('exFxBasicOnly');

  /// The rails: the tab names the presets say, the render queue and its jobs,
  /// the cut grid, and why a format cannot be picked here.
  String get exTabSequence => _s('exTabSequence');
  String get exSizeCamera => _s('exSizeCamera');
  String get exSizeCanvas => _s('exSizeCanvas');
  String get exPageImage => _s('exPageImage');
  String get exSaveCurrent => _s('exSaveCurrent');
  String get exRenderQueue => _s('exRenderQueue');
  String get exRenderAll => _s('exRenderAll');
  String get exJobQueued => _s('exJobQueued');
  String get exJobDone => _s('exJobDone');
  String get exJobFailed => _s('exJobFailed');
  String get exJobCancelled => _s('exJobCancelled');
  String exJob(int id, String tab) =>
      _s('exJobTemplate').replaceAll('{id}', '$id').replaceAll('{tab}', tab);
  String get exIncludeAll => _s('exIncludeAll');
  String exCutsIncluded(int included, int total) => _s(
    'exCutsIncludedTemplate',
  ).replaceAll('{n}', '$included').replaceAll('{total}', '$total');
  String get exNeedsFfmpeg => _s('exNeedsFfmpeg');
  String get exCheckingEncoders => _s('exCheckingEncoders');
  String get exNotInThisBuild => _s('exNotInThisBuild');
  String get exBitrateAuto => _s('exBitrateAuto');

  /// A GIF's own rows (I-152): how its palette is found and how large it
  /// is, how what it cannot say is spread, how many times it plays.
  String get exGifPalette => _s('exGifPalette');
  String get exGifColors => _s('exGifColors');
  String get exGifDither => _s('exGifDither');
  String get exGifLoop => _s('exGifLoop');
  String get exGifOctree => _s('exGifOctree');
  String get exGifNeural => _s('exGifNeural');
  String get exGifBlackWhite => _s('exGifBlackWhite');
  String get exGifForever => _s('exGifForever');
  String exGifPlays(int count) => _count('exGifPlays', count);

  /// The size pills' canvas row, filled at the call site the way
  /// [exCameraTemplate] beside it is.
  String get exCanvasTemplate => _s('exCanvasTemplate');
  String get exCanvasPerCut => _s('exCanvasPerCut');

  /// The import window's own words. ⚠️Cancel · Resize · Name · Timeline are
  /// NOT here — they are `commonCancel`, `commonResize`, `commonNameField`
  /// and `panelTimeline`, which already say them.
  String get imImport => _s('imImport');

  /// The import window's label list, of the pressed row's suffix: the
  /// switch that keeps it, on a row with none and on one with [letters], and
  /// whose those are already.
  String get imKeepSuffix => _s('imKeepSuffix');
  String imKeepSuffixOf(String letters) =>
      _s('imKeepSuffixOfTemplate').replaceAll('{letters}', letters);
  String imSuffixIs(String letters, String correction) =>
      _s('imSuffixIsTemplate')
          .replaceAll('{letters}', letters)
          .replaceAll('{correction}', correction);
  String get imSelectAll => _s('imSelectAll');
  String get imFile => _s('imFile');
  String get imInto => _s('imInto');
  String get imFit => _s('imFit');

  /// The file table's columns — 「size」 here is a file's BYTES, which is a
  /// different question from the export's pixel [exSize]; a file's pixels
  /// are its [imResolution] (F-375).
  String get imModified => _s('imModified');
  String get imSize => _s('imSize');
  String get imResolution => _s('imResolution');

  /// Where a settings row answered so goes: nowhere — its 넣을 곳 (I-142).
  String get imExcluded => _s('imExcluded');

  /// The placement strip and the window's title when it places one file, and
  /// the words for a pill that cannot be used from where the window opened.
  String imPlaceTitle(String name) =>
      _s('imPlaceTitleTemplate').replaceAll('{name}', name);

  /// The file table's answers. The file column is the POOL's question
  /// (carry or link) and bake is the LAYER's (user 2026-09-11, round 5).
  String get imModeKeep => _s('imModeKeep');
  String get imModeReference => _s('imModeReference');
  String get imBake => _s('imBake');
  String get imOptions => _s('imOptions');

  /// The import table's column a numbered run is set apart in (I-216).
  String get imBundle => _s('imBundle');

  /// The bundles of the import table (I-233): the one made empty, to drag
  /// rows into, how many there are and how many rows are in one, what its
  /// number is asked for as, and where its rows go.
  String get imEmptyBundle => _s('imEmptyBundle');
  String imBundleCount(int count) =>
      _s('imBundleCountTemplate').replaceAll('{n}', '$count');
  String imBundleRows(int count) => _count('imBundleRows', count);
  String get imBundleNumber => _s('imBundleNumber');
  String get imLetOutOfBundle => _s('imLetOutOfBundle');
  String imIntoThatCut(String name) =>
      _s('imIntoThatCutTemplate').replaceAll('{name}', name);
  /// Which one before its name: a name longer than its room is cut off.
  String imIntoOneOfThoseCuts(String name, int place, int count) =>
      _s('imIntoOneOfThoseCutsTemplate')
          .replaceAll('{name}', name)
          .replaceAll('{place}', '$place')
          .replaceAll('{count}', '$count');
  String imIntoNewCutOf(String name) =>
      _s('imIntoNewCutTemplate').replaceAll('{name}', name);
  String get imIntoCutsNewFolder => _s('imIntoCutsNewFolder');
  String get imIntoMediaNewFolder => _s('imIntoMediaNewFolder');
  String imFolderHasNoFile(String name) =>
      _s('imFolderHasNoFileTemplate').replaceAll('{name}', name);
  String get imPictureAndSound => _s('imPictureAndSound');
  String get imPictureOnly => _s('imPictureOnly');
  String get imSoundOnly => _s('imSoundOnly');
  String imRunSpan(String first, String last, int count) => _s(
    'imRunSpanTemplate',
  )
      .replaceAll('{first}', first)
      .replaceAll('{last}', last)
      .replaceAll('{n}', '$count');
  String imRateTitle({required String movie, required String project}) => _s(
    'imRateTitleTemplate',
  ).replaceAll('{movie}', movie).replaceAll('{project}', project);
  String get imRateBody => _s('imRateBody');
  String imRateKeep(String project) =>
      _s('imRateKeepTemplate').replaceAll('{project}', project);
  String imRateKeepTip(int seconds) =>
      _s('imRateKeepTipTemplate').replaceAll('{seconds}', '$seconds');
  String imRateFitMovie(String project) =>
      _s('imRateFitMovieTemplate').replaceAll('{project}', project);
  String imRateFitSound(String project) =>
      _s('imRateFitSoundTemplate').replaceAll('{project}', project);
  String get imRateFitTipPictureAndSound => _s('imRateFitTipPictureAndSound');
  String get imRateFitTipPicture => _s('imRateFitTipPicture');
  String get imRateFitTipSound => _s('imRateFitTipSound');
  String imRateTake(String movie) =>
      _s('imRateTakeTemplate').replaceAll('{movie}', movie);
  String imRateTakeTip(String movie) =>
      _s('imRateTakeTipTemplate').replaceAll('{movie}', movie);
  String get commonOn => _s('commonOn');
  String get commonOff => _s('commonOff');
  String get imFitOriginal => _s('imFitOriginal');
  String get imFitContain => _s('imFitContain');
  String get imFitStretch => _s('imFitStretch');
  String get imIntoNewLayer => _s('imIntoNewLayer');
  String get imIntoSeRow => _s('imIntoSeRow');
  String get imIntoBlankCels => _s('imIntoBlankCels');
  String imIntoBlankCelsOf(String row) => '$row · $imIntoBlankCels';
  String imIntoRowCell(String row, int frame) => _s('imIntoRowCellTemplate')
      .replaceAll('{row}', row)
      .replaceAll('{frame}', '$frame');
  String get imIntoNewCut => _s('imIntoNewCut');
  String get imIntoNewProject => _s('imIntoNewProject');
  String get imPsdMerge => _s('imPsdMerge');
  String get imPsdExpand => _s('imPsdExpand');

  /// What the file doors say themselves — the refusals an open can end in,
  /// the picture a cel could not read, and the two the .tvpp door adds to a
  /// converted project's notice.
  String get imNotTvpp => _s('imNotTvpp');
  String get imNotClip => _s('imNotClip');

  /// What an import's warnings notice opens with, over the lists of what
  /// did not come in as it was (F-370) — a converted project's on the Open
  /// door, the import window's run or pick alike (F-370-Q1).
  ///
  /// 🗣️F-503 (유저 2026-10-29: 「지금은 그림을 못읽었다는걸로 보이니까
  /// 잠금상태만 바꼇다고 투명하게하자」): ↩️it said something had not come
  /// in, over lists whose layers all had — only their lock had not.
  String get imLeftBehind => _s('imLeftBehind');
  String get imFileUnreadable => _s('imFileUnreadable');
  String imNotFound(String path) =>
      _s('imNotFoundTemplate').replaceAll('{path}', path);

  /// The import window's last line when a run or a pick left warnings: the
  /// button their notice opens from (F-370-Q1, 유저 2026-10-17: 「끝 줄을
  /// 「경고 N가지」 버튼으로」), counting every warning.
  String imWarningCount(int count) => _count('imWarningCount', count);

  /// What the window says about its source and its run.
  String get imNoSource => _s('imNoSource');

  /// The source line's yes/no (I-216-Q1): the files picked alone, or with
  /// the numbered runs they are part of.
  String get imOnlyPicked => _s('imOnlyPicked');
  String get imWithTheirRuns => _s('imWithTheirRuns');
  String get imAddFiles => _s('imAddFiles');
  String get imAddFolder => _s('imAddFolder');
  String imFileCount(int count) =>
      _s('imFileCountTemplate').replaceAll('{n}', '$count');
  String get imStatusImporting => _s('imStatusImporting');
  String get imStatusNothing => _s('imStatusNothing');

  /// The stretch of a run the wait window's line names while it reports
  /// (F-494): a trimmed movie's piece encoded again, another kind's span
  /// written out, a file's bytes carried in, its cels rasterized.
  String get imStepRecoding => _s('imStepRecoding');
  String get imStepWritingSpan => _s('imStepWritingSpan');
  String get imStepReading => _s('imStepReading');
  String get imStepCarrying => _s('imStepCarrying');
  String get imStepRasterizing => _s('imStepRasterizing');
  String imUnreadable(String name) =>
      _s('imUnreadableTemplate').replaceAll('{name}', name);

  /// A file let go on a reference row that reads, and holds no picture
  /// [number] — the one a cel of the row shows, counted from 1 (I-68 「가」).
  String imLacksPicture(String name, int number) =>
      _s('imLacksPictureTemplate')
          .replaceAll('{name}', name)
          .replaceAll('{number}', '$number');
  String imPagesFailed(String name, int count) => _s(
    'imPagesFailedTemplate',
  ).replaceAll('{name}', name).replaceAll('{n}', '$count');
  String imFramesFailed(String name, int count) => _s(
    'imFramesFailedTemplate',
  ).replaceAll('{name}', name).replaceAll('{n}', '$count');
  String imNoPdfRenderer(String name) =>
      _s('imNoPdfRendererTemplate').replaceAll('{name}', name);
  String imCouldNotImport(String name) =>
      _s('imCouldNotImportTemplate').replaceAll('{name}', name);
  String imPsdNoLayers(String name) =>
      _s('imPsdNoLayersTemplate').replaceAll('{name}', name);

  /// The cut-folder column's words.
  String get imKeepExplain => _s('imKeepExplain');
  String get imReferenceExplain => _s('imReferenceExplain');
  String get imLinkNeedsAPath => _s('imLinkNeedsAPath');

  /// The media pool's states and its rename prompt.
  String get mpFileMissing => _s('mpFileMissing');
  String get mpInUseOnTimeline => _s('mpInUseOnTimeline');
  String get mpNameEmpty => _s('mpNameEmpty');

  /// '{size}' is the camera frame's pixel size, as `pixelSizeLabel` spells
  /// every one.
  String get exCameraTemplate => _s('exCameraTemplate');

  /// '{name}' is the current layer-group label.

  // --- Tools, the brush library and its settings ---
  String get toolBrush => _s('toolBrush');
  String get toolEraser => _s('toolEraser');
  String get toolEyedropper => _s('toolEyedropper');
  String get toolFill => _s('toolFill');
  String get toolText => _s('toolText');
  String get toolShape => _s('toolShape');

  // The text tool's settings (R9-rest) — the rows of the layout 유저 took
  // on 2026-10-06.
  String get textToolSelectedText => _s('textToolSelectedText');
  String get textToolDeleteText => _s('textToolDeleteText');
  String get textToolLetters => _s('textToolLetters');
  String get textToolBox => _s('textToolBox');
  String get textToolFont => _s('textToolFont');
  String get textToolSize => _s('textToolSize');
  String get textToolTracking => _s('textToolTracking');
  String get textToolBold => _s('textToolBold');
  String get textToolItalic => _s('textToolItalic');
  String get textToolUnderline => _s('textToolUnderline');
  String get textToolStrikethrough => _s('textToolStrikethrough');
  String get textToolColor => _s('textToolColor');
  String get textToolOutline => _s('textToolOutline');
  String get textToolOutlineWidth => _s('textToolOutlineWidth');
  String get textToolAlign => _s('textToolAlign');
  String get textToolAlignLeft => _s('textToolAlignLeft');
  String get textToolAlignCenter => _s('textToolAlignCenter');
  String get textToolAlignRight => _s('textToolAlignRight');
  String get textToolCentreAcross => _s('textToolCentreAcross');
  String get textToolCentreDown => _s('textToolCentreDown');
  String get textToolBoxWidth => _s('textToolBoxWidth');
  String get textToolWidthAuto => _s('textToolWidthAuto');
  String get textToolWidthFixed => _s('textToolWidthFixed');
  String get textToolLineHeight => _s('textToolLineHeight');
  String get textToolLetterWidth => _s('textToolLetterWidth');
  String get textToolSkew => _s('textToolSkew');
  String get textToolBackground => _s('textToolBackground');
  String get textToolIntoDrawing => _s('textToolIntoDrawing');
  String get textToolWriting => _s('textToolWriting');
  String get textToolWritingLines => _s('textToolWritingLines');
  String get textToolWritingColumns => _s('textToolWritingColumns');
  String get textToolAlignTop => _s('textToolAlignTop');
  String get textToolAlignBottom => _s('textToolAlignBottom');

  /// The ＋ over the list of faces, and a brought face's own delete.
  String get textToolFontImport => _s('textToolFontImport');
  String get textToolFontDelete => _s('textToolFontDelete');

  /// The two groups of the list of faces beside the app's own — the fonts
  /// the project on screen carries, and the ones this device was brought —
  /// and the taking of a font out of the project.
  String get textToolFontsOfProject => _s('textToolFontsOfProject');
  String get textToolFontsOfDevice => _s('textToolFontsOfDevice');
  String get textToolFontTakeOut => _s('textToolFontTakeOut');

  /// ⚠️WARNINGS, written at the face they are about (유저 2026-10-06: 「이
  /// 글꼴은 편집하는 문서에 넣도록 허용되지않아서 다른 기기에서 열면 바뀐다
  /// 이런식으로 적어두자」): a face its maker does not let ride in a project,
  /// and a face a text is written in that this device does not hold.
  String get textToolFontStaysOnThisDevice =>
      _s('textToolFontStaysOnThisDevice');
  String get textToolFontNotOnThisDevice => _s('textToolFontNotOnThisDevice');

  /// A font file opened or dropped like any other file (F-282) went into
  /// this device's fonts — said, because nothing on screen shows it.
  String fontBrought(String family) =>
      _s('fontBroughtTemplate').replaceAll('{family}', family);

  /// I-132: an fx plugin's file opened like any other — the question what
  /// it says of itself is put with, and what it came to.
  String get fxPluginInstallTitle => _s('fxPluginInstallTitle');
  String get fxPluginInstall => _s('fxPluginInstall');
  String fxPluginInstallBody(String name, String vendor, String version) =>
      _s('fxPluginInstallBodyTemplate')
          .replaceAll('{name}', name)
          .replaceAll('{vendor}', vendor)
          .replaceAll('{version}', version);
  String fxPluginReplaces(String version) =>
      _s('fxPluginReplacesTemplate').replaceAll('{version}', version);

  /// What an fx plugin's description says that this Anicel leaves out.
  String fxPluginUnreadWords(String words) =>
      _s('fxPluginUnreadWordsTemplate').replaceAll('{words}', words);

  String fxPluginInstalled(String name) =>
      _s('fxPluginInstalledTemplate').replaceAll('{name}', name);
  String fxPluginUnreadable(String file) =>
      _s('fxPluginUnreadableTemplate').replaceAll('{file}', file);
  String fxPluginNeedsAnicel(String file, String version) =>
      _s('fxPluginNeedsAnicelTemplate')
          .replaceAll('{file}', file)
          .replaceAll('{version}', version);
  String fxPluginUnopened(String file, String why) =>
      _s('fxPluginUnopenedTemplate')
          .replaceAll('{file}', file)
          .replaceAll('{why}', why);
  String get fxPluginsOfDevice => _s('fxPluginsOfDevice');
  String get fxPluginDelete => _s('fxPluginDelete');

  /// What an opened project holds of kinds this build has no word for,
  /// kept where they stood as warnings (🗣️-Q3 12-10, card
  /// files-open-across-versions-from-the-public-release) — each by its
  /// family and its name ([UnreadPart]).
  String unreadParts(List<UnreadPart> parts) =>
      _s('unreadPartsTemplate').replaceAll(
        '{parts}',
        [
          for (final (:family, :name) in parts)
            switch (family) {
              UnreadFamily.track => _s('unreadTrackTemplate'),
              UnreadFamily.layer => _s('unreadLayerTemplate'),
              UnreadFamily.cells => _s('unreadCellsTemplate'),
              UnreadFamily.effect => _s('unreadEffectTemplate'),
              UnreadFamily.guide => _s('unreadGuideTemplate'),
            }.replaceAll('{name}', name),
        ].join(', '),
      );

  /// What an opened project's effects are of that this device has not
  /// (🗣️I-132-Q28 a, 「열 때 경고 한 줄(「없는 플러그인: 이름」)」).
  String fxPluginsNotOnDevice(List<String> names) =>
      _s(
        'fxPluginsNotOnDeviceTemplate',
      ).replaceAll('{names}', names.join(', '));

  /// Why a picked file was not taken as a font.
  String get textToolFontUnreadable => _s('textToolFontUnreadable');
  String get textToolFontIsTheApps => _s('textToolFontIsTheApps');
  String get textToolFontNotKept => _s('textToolFontNotKept');

  String get toolSelect => _s('toolSelect');
  String get toolTransform => _s('toolTransform');
  String get toolShapeFill => _s('toolShapeFill');
  String get toolCutNothingHeld => _s('toolCutNothingHeld');
  String get toolCutHoldingTemplate => _s('toolCutHoldingTemplate');
  String get toolLibraryEmpty => _s('toolLibraryEmpty');
  String get toolCutPasteAtOrigin => _s('toolCutPasteAtOrigin');
  String get toolCutRegisterTip => _s('toolCutRegisterTip');
  String get toolCutDeletesSource => _s('toolCutDeletesSource');
  String get toolCutRun => _s('toolCutRun');
  String get toolReadSource => _s('toolReadSource');
  String get toolReadsEveryVisibleLayer => _s('toolReadsEveryVisibleLayer');
  String get brushSettingsTitle => _s('brushSettingsTitle');
  String get toolShapeRect => _s('toolShapeRect');
  String get toolShapeEllipse => _s('toolShapeEllipse');
  String get toolShapeRegularPolygon => _s('toolShapeRegularPolygon');
  String get toolShapeLasso => _s('toolShapeLasso');
  String get toolShapePolygon => _s('toolShapePolygon');
  String get toolShapeLine => _s('toolShapeLine');
  String get toolShapeSelectTemplate => _s('toolShapeSelectTemplate');
  String get toolShapeCutTemplate => _s('toolShapeCutTemplate');
  String get toolShapeFillTemplate => _s('toolShapeFillTemplate');
  String get toolShapeDrawTemplate => _s('toolShapeDrawTemplate');
  String get shapeToolDraws => _s('shapeToolDraws');
  String get shapeToolStroke => _s('shapeToolStroke');
  String get shapeToolFill => _s('shapeToolFill');
  String get shapeToolStrokeAndFill => _s('shapeToolStrokeAndFill');
  String get shapeToolType => _s('shapeToolType');
  String get shapeToolTypePlain => _s('shapeToolTypePlain');
  String get shapeToolLineJoin => _s('shapeToolLineJoin');
  String get shapeToolCornersSharp => _s('shapeToolCornersSharp');
  String get shapeToolCornersRound => _s('shapeToolCornersRound');
  String get shapeToolRatioLock => _s('shapeToolRatioLock');
  String get shapeToolFromCenter => _s('shapeToolFromCenter');
  String get shapeToolTurnsAfter => _s('shapeToolTurnsAfter');
  String get shapeToolAngleSnap => _s('shapeToolAngleSnap');
  String get shapeToolSnapAngle => _s('shapeToolSnapAngle');
  String get shapeToolRoundness => _s('shapeToolRoundness');
  String get shapeToolRoundnessBy => _s('shapeToolRoundnessBy');
  String get shapeToolRoundnessRatio => _s('shapeToolRoundnessRatio');
  String get shapeToolRoundnessLength => _s('shapeToolRoundnessLength');
  String get shapeToolArrowheads => _s('shapeToolArrowheads');
  String get shapeToolArrowheadsNone => _s('shapeToolArrowheadsNone');
  String get shapeToolArrowheadsStart => _s('shapeToolArrowheadsStart');
  String get shapeToolArrowheadsEnd => _s('shapeToolArrowheadsEnd');
  String get shapeToolArrowheadsBoth => _s('shapeToolArrowheadsBoth');
  String get shapeToolArrowheadSize => _s('shapeToolArrowheadSize');
  String get toolShapePolygonCorners => _s('toolShapePolygonCorners');
  /// A built-in brush's or group's name, by its `builtin-*` id — written ONCE,
  /// when the library makes the built-ins. 유저 2026-09-15
  /// (brush-preset-names-language-Q1): 「만들 때 그 언어로 적는다」. From then
  /// on it is stored text like any renamed brush, so switching the language
  /// renames nothing. No `en` rows: the English is the defaults' own.
  ///
  /// ja takes Clip Studio's names where a brush is modelled on one (Gペン ·
  /// 丸ペン · カブラペン · ミリペン), and Photoshop's for the two rounds it
  /// ships (ハード円ブラシ · ソフト円ブラシ). Names with no settled art-supply
  /// term in a language (Grit Spray, Water Blend) are rendered
  /// from the English, and are the first a translator may refine.
  String builtinBrushName(String id, String fallback) =>
      _values['builtinBrush.$id'] ?? fallback;

  /// A built-in TIP's name, by its mask id — the same contract. The tips are
  /// generated and never stored, so theirs is made at every launch.
  String builtinTipName(String id, String fallback) =>
      _values['builtinTip.$id'] ?? fallback;

  String get brBrushesTitle => _s('brBrushesTitle');
  String get brGroupNameField => _s('brGroupNameField');
  String get commonCreate => _s('commonCreate');
  String get brRenameBrush => _s('brRenameBrush');
  String get brBrushNameField => _s('brBrushNameField');
  String get brGroupNameEmpty => _s('brGroupNameEmpty');
  String get brBrushNameEmpty => _s('brBrushNameEmpty');
  String get brResetLibraryBody => _s('brResetLibraryBody');
  String get brSize => _s('brSize');
  String get brOpacity => _s('brOpacity');
  String get brFlow => _s('brFlow');
  String get brMixing => _s('brMixing');
  String get brMixingMethod => _s('brMixingMethod');
  String get brMixingMix => _s('brMixingMix');
  String get brMixingBlur => _s('brMixingBlur');
  String get brPaintAmount => _s('brPaintAmount');
  String get brPaintDensity => _s('brPaintDensity');
  String get brColorStretch => _s('brColorStretch');
  String get brHardness => _s('brHardness');
  String get stepUp => _s('stepUp');
  String get stepDown => _s('stepDown');

  /// What the brush size's ± go by, under their own words (🗣️the-size-steps-
  /// say-what-they-follow, 유저 2026-12-20).
  String get stepsFollowToolSizes =>
      _s('stepsFollowToolSizesTemplate').replaceAll('{panel}', panelToolSize);
  String get brEdgeNone => _s('brEdgeNone');
  String get brSpacing => _s('brSpacing');
  String get brAngle => _s('brAngle');
  String get brRoundness => _s('brRoundness');
  String get brScale => _s('brScale');
  String get brScatter => _s('brScatter');
  String get brScatterCount => _s('brScatterCount');
  String get brScatterBothAxes => _s('brScatterBothAxes');
  String get brBrushTip => _s('brBrushTip');
  String get brTipNone => _s('brTipNone');
  String get brDualTip => _s('brDualTip');
  String get brTexture => _s('brTexture');
  String get brTextureDensity => _s('brTextureDensity');
  String get brTextureInvert => _s('brTextureInvert');
  String get brTextureBrightness => _s('brTextureBrightness');
  String get brTextureContrast => _s('brTextureContrast');
  String get brAddTipImage => _s('brAddTipImage');
  String get brRenameTip => _s('brRenameTip');
  String get brDeleteTip => _s('brDeleteTip');
  String brDeleteTipBody(String name) =>
      _s('brDeleteTipBodyTemplate').replaceAll('{name}', name);
  String get brTipRotation => _s('brTipRotation');
  String get brRotationFixed => _s('brRotationFixed');
  String get brRotationDirection => _s('brRotationDirection');
  String get brRotationPenTilt => _s('brRotationPenTilt');
  String get brRotationPenTwist => _s('brRotationPenTwist');
  String get brTipOrder => _s('brTipOrder');
  String get brTipOrderRepeat => _s('brTipOrderRepeat');
  String get brTipOrderPingPong => _s('brTipOrderPingPong');
  String get brTipOrderHoldLast => _s('brTipOrderHoldLast');
  String get brTipOrderRandom => _s('brTipOrderRandom');
  String get brTipOrderOneLap => _s('brTipOrderOneLap');
  String get brTipOrderShuffledLap => _s('brTipOrderShuffledLap');
  String get brTipOrderLean => _s('brTipOrderLean');
  String get brTipsPerTurn => _s('brTipsPerTurn');
  String get brStabilizer => _s('brStabilizer');
  String get brStabilizerOn => _s('brStabilizerOn');
  String get brStabilizerBySpeed => _s('brStabilizerBySpeed');
  String get brBySpeedSlow => _s('brBySpeedSlow');
  String get brBySpeedFast => _s('brBySpeedFast');
  String get brPostCorrection => _s('brPostCorrection');
  String get brPostBySpeed => _s('brPostBySpeed');
  String get brPostByViewScale => _s('brPostByViewScale');
  String get brPostBezier => _s('brPostBezier');
  String get brInLength => _s('brInLength');
  String get brOutLength => _s('brOutLength');
  String get brInOutSize => _s('brInOutSize');
  String get brInOutFlow => _s('brInOutFlow');
  String get brSharpenCorners => _s('brSharpenCorners');
  String get brGroupInk => _s('brGroupInk');
  String get brGroupTip => _s('brGroupTip');
  String get brGroupMixing => _s('brGroupMixing');
  String get brGroupScattering => _s('brGroupScattering');
  String get brGroupDual => _s('brGroupDual');
  String get brGroupTexture => _s('brGroupTexture');
  String get brGroupCorrection => _s('brGroupCorrection');
  String get brGroupInAndOut => _s('brGroupInAndOut');
  String get brDetailTitle => _s('brDetailTitle');
  String get brResetHeldBrush => _s('brResetHeldBrush');
  String get brShowInPanel => _s('brShowInPanel');
  String get brHideFromPanel => _s('brHideFromPanel');

  String get brBlend => _s('brBlend');
  String get brBlendMode => _s('brBlendMode');

  /// The row a tool's blend is chosen in, in its settings.
  String get toolBlend => _s('toolBlend');
  String get brDualBlend => _s('brDualBlend');
  String get brTextureMode => _s('brTextureMode');
  String get brTextureModeCompare => _s('brTextureModeCompare');
  String get brTextureModeOutline => _s('brTextureModeOutline');
  String get brTextureModeHeight => _s('brTextureModeHeight');
  String get brTextureModeGentleHeight => _s('brTextureModeGentleHeight');
  String get brTextureModeLinearHeight => _s('brTextureModeLinearHeight');

  /// A way of a paper that is Photoshop's, beside the one of the same
  /// [name] that is Clip Studio's.
  String brTextureModeOfPhotoshop(String name) =>
      _s('brTextureModeOfPhotoshopTemplate').replaceAll('{name}', name);
  String get brEditGroup => _s('brEditGroup');
  String get brFolderIcon => _s('brFolderIcon');
  String get brFolderName => _s('brFolderName');
  String get brFeather => _s('brFeather');
  String get brTolerance => _s('brTolerance');
  String get brGapClose => _s('brGapClose');
  String get brGrowShrink => _s('brGrowShrink');
  String get brAntiAlias => _s('brAntiAlias');
  String get selNudgeUp => _s('selNudgeUp');
  String get selNudgeDown => _s('selNudgeDown');
  String get selNudgeLeft => _s('selNudgeLeft');
  String get selNudgeRight => _s('selNudgeRight');
  String get brFillBeyondCanvas => _s('brFillBeyondCanvas');
  String get brFillContinuous => _s('brFillContinuous');
  String get brFillGradient => _s('brFillGradient');
  String get brGradientColors => _s('brGradientColors');
  String get brGradientToSub => _s('brGradientToSub');
  String get brGradientToClear => _s('brGradientToClear');
  String get brGradientReverse => _s('brGradientReverse');
  String get brGradientShape => _s('brGradientShape');
  String get brGradientLinear => _s('brGradientLinear');
  String get brGradientRadial => _s('brGradientRadial');
  String get brName => _s('brName');
  String get brDisplay => _s('brDisplay');
  String get brTipIcon => _s('brTipIcon');
  String get brStrokePreview => _s('brStrokePreview');
  String get brNewGroup => _s('brNewGroup');
  /// What a new group and a new brush are called when they are made — the
  /// built-ins' rule (brush-preset-names-language-Q1). `{n}` is the number
  /// that keeps a new brush's name free.
  String get brNewGroupName => _s('brNewGroupName');
  String get brNewPresetName => _s('brNewPresetName');
  String get brRenameGroup => _s('brRenameGroup');
  String get brDeleteGroup => _s('brDeleteGroup');

  /// The question 「delete this group」 asks: of an empty group, or of one
  /// with [brushes] inside it, which go with it.
  String brDeleteGroupBody(String name, int brushes) =>
      (brushes == 0
              ? _s('brDeleteEmptyGroupTemplate')
              : _count('brDeleteGroupTemplate', brushes))
          .replaceAll('{name}', name);
  String get brRenameSelected => _s('brRenameSelected');
  String get brDeleteSelected => _s('brDeleteSelected');
  String get brSaveAsPreset => _s('brSaveAsPreset');
  String get brImportBrushes => _s('brImportBrushes');
  String get brResetLibrary => _s('brResetLibrary');
  String get brExportSelected => _s('brExportSelected');
  String get brExportGroup => _s('brExportGroup');
  String get brExportNothing => _s('brExportNothing');
  String fileExportPlaceUnchosen(Object error) =>
      _s('fileExportPlaceUnchosenTemplate').replaceAll('{error}', '$error');

  /// A settings file (I-142) — one palette's, one shortcut preset's — and
  /// what came of writing it.
  String settingsExported(String name) =>
      _s('settingsExportedTemplate').replaceAll('{name}', name);
  String settingsExportNotWritten(Object error) =>
      _s('settingsExportNotWrittenTemplate').replaceAll('{error}', '$error');

  /// The preferences window's 「설정 전부 내보내기」 (I-142-Q1), and the name
  /// its file is offered under.
  String get settingsExportAll => _s('settingsExportAll');
  String get settingsAllFileName => _s('settingsAllFileName');

  /// A settings file's rows in the import window (I-142-Q6 · Q9): the two
  /// settings no window of their own names, the Into answer that puts a row
  /// in place, what that costs, and a row this build cannot read.
  String get settingsRowFrameCount => _s('settingsRowFrameCount');
  String get settingsRowWorkspaceLayout => _s('settingsRowWorkspaceLayout');
  String get imIntoSettings => _s('imIntoSettings');
  String get imSettingsGoInPlace => _s('imSettingsGoInPlace');
  String get imSettingsUnreadable => _s('imSettingsUnreadable');

  /// A digital timesheet's sheets in the import window (🗣️유저 2026-12-19:
  /// 「임포트시 같이있으면 반영 옵션항목 두고 기본값 반영」): the cuts a sheet
  /// may be laid on — the open one, and the one of its number — and what
  /// becomes of the rows it does not name, which a picture on one keeps from
  /// being deleted.
  String get settingsRowSheetLaying => _s('settingsRowSheetLaying');

  /// The window a CLIP STUDIO file is asked of in before it opens
  /// (`ClipOpenWindow`), and the row a settings file brings its answer by.
  String get clipOpenTitle => _s('clipOpenTitle');
  String get clipOpenCelLayers => _s('clipOpenCelLayers');
  String get clipOpenAsAttachRows => _s('clipOpenAsAttachRows');
  String get clipOpenAsInnerLayers => _s('clipOpenAsInnerLayers');
  String get commonOpen => _s('commonOpen');

  String get imOntoOpenCut => _s('imOntoOpenCut');
  String get imOntoNumberedCut => _s('imOntoNumberedCut');
  String imOntoCutNamed(String name) =>
      _s('imOntoCutNamedTemplate').replaceAll('{name}', name);
  String get imOntoLinkedCut => _s('imOntoLinkedCut');
  String imOntoLinkedTo(String name) =>
      _s('imOntoLinkedToTemplate').replaceAll('{name}', name);
  String get imRowsNotOnSheetLeave => _s('imRowsNotOnSheetLeave');
  String get imRowsNotOnSheetHide => _s('imRowsNotOnSheetHide');
  String get imRowsNotOnSheetDelete => _s('imRowsNotOnSheetDelete');
  String get imRowsNotOnSheetHoldPictures => _s('imRowsNotOnSheetHoldPictures');

  /// The pictures of [name] the row [row] had no cel for, by their numbers
  /// ([cels]): in the row, on no frame.
  String imCelsOnNoFrame(String name, String row, String cels) =>
      _s('imCelsOnNoFrameTemplate')
          .replaceAll('{name}', name)
          .replaceAll('{row}', row)
          .replaceAll('{cels}', cels);

  /// The sounds a laid sheet has no line for, by their files.
  String imSheetSoundsLost(String sheet, String sounds) => _s(
    'imSheetSoundsLostTemplate',
  ).replaceAll('{name}', sheet).replaceAll('{sounds}', sounds);

  /// The pictures a laid sheet has no cel for, by their rows: in the row
  /// still, on no frame.
  String imSheetPicturesOff(String sheet, String rows) => _s(
    'imSheetPicturesOffTemplate',
  ).replaceAll('{name}', sheet).replaceAll('{rows}', rows);

  /// A sheet whose camera has a frame of another size, its moves read as
  /// words alone.
  String brExportNotWritten(Object error) =>
      _s('brExportNotWrittenTemplate').replaceAll('{error}', '$error');
  String brExportedOne(String name) =>
      _s('brExportedOneTemplate').replaceAll('{name}', name);
  String brExportedMany(int count) =>
      _s('brExportedManyTemplate').replaceAll('{count}', '$count');

  /// The file's name when the brushes exported are no one group's.
  String get brExportFallbackName => _s('brExportFallbackName');
  String get brImportUnreadable => _s('brImportUnreadable');
  String brImportPickFailed(Object error) =>
      _s('brImportPickFailedTemplate').replaceAll('{error}', '$error');
  String brImported(int count, String file) =>
      _s(count == 1 ? 'brImportedOneTemplate' : 'brImportedManyTemplate')
          .replaceAll('{count}', '$count')
          .replaceAll('{file}', file);
  String brImportWarnings(String summary, int count) =>
      _s('brImportWarningsTemplate')
          .replaceAll('{summary}', summary)
          .replaceAll('{count}', '$count');
  String get brTipUnreadable => _s('brTipUnreadable');
  String get brTipNoShape => _s('brTipNoShape');
  String get brTipNotSaved => _s('brTipNotSaved');
  String get brExpand => _s('brExpand');
  String get trFlipHorizontal => _s('trFlipHorizontal');
  String get trFlipVertical => _s('trFlipVertical');
  String get trPosition => _s('trPosition');
  String get trScale => _s('trScale');
  String get trScaleLink => _s('trScaleLink');
  String get trRotation => _s('trRotation');
  String get trAnchorPoint => _s('trAnchorPoint');
  String get trMeshColumns => _s('trMeshColumns');
  String get trMeshRows => _s('trMeshRows');
  String get trMesh => _s('trMesh');
  String get trFinish => _s('trFinish');
  String get commonReset => _s('commonReset');

  // --- Canvas view controls ---
  String get viewFitToView => _s('viewFitToView');
  String get viewResetView => _s('viewResetView');
  String get viewRotateLeft => _s('viewRotateLeft');
  String get viewRotateRight => _s('viewRotateRight');
  String get viewFlipHorizontal => _s('viewFlipHorizontal');
  String get viewFlipVertical => _s('viewFlipVertical');
  String get viewStraighten => _s('viewStraighten');
  String get viewZoomDrag => _s('viewZoomDrag');
  String get viewAngleDrag => _s('viewAngleDrag');
  String get valueTypeIn => _s('valueTypeIn');
  String get viewCanvasColor => _s('viewCanvasColor');
  String get viewPasteboardColor => _s('viewPasteboardColor');
  String get pasteboardTitle => _s('pasteboardTitle');
  String get pasteboardInUse => _s('pasteboardInUse');
  String get pasteboardNotInUse => _s('pasteboardNotInUse');
  String get viewBackdropColor => _s('viewBackdropColor');
  String get colorUseCurrent => _s('colorUseCurrent');
  String get colorNone => _s('colorNone');
  String get colorPresent => _s('colorPresent');

  // --- The layer-controls header (column toggles, solo, section fold) ---
  String get tlSections => _s('tlSections');
  String get tlAllDisplayedLayers => _s('tlAllDisplayedLayers');
  String get tlShowAll => _s('tlShowAll');
  String get tlHideAll => _s('tlHideAll');
  String get tlSoloKind => _s('tlSoloKind');
  String get tlSoloColor => _s('tlSoloColor');
  String get tlSoloTake => _s('tlSoloTake');
  String get tlSoloClips => _s('tlSoloClips');
  String get tlSoloMattes => _s('tlSoloMattes');
  String get tlSoloFxOnRows => _s('tlSoloFxOnRows');
  String get tlSoloSheetOnRows => _s('tlSoloSheetOnRows');
  String get tlApplyAllFx => _s('tlApplyAllFx');
  String get tlBypassAllFx => _s('tlBypassAllFx');
  String get tlAllOnTimesheet => _s('tlAllOnTimesheet');
  String get tlAllOffTimesheet => _s('tlAllOffTimesheet');
  String get tlClearMarkFilter => _s('tlClearMarkFilter');
  String get tlClearTakeFilter => _s('tlClearTakeFilter');
  String get tlClearAllClips => _s('tlClearAllClips');
  String get tlClearAllMattes => _s('tlClearAllMattes');
  String get tlColVisibility => _s('tlColVisibility');
  String get tlColLayerKind => _s('tlColLayerKind');
  String get tlColOnionSkin => _s('tlColOnionSkin');
  String get tlColOpacity => _s('tlColOpacity');
  String get tlColBlendMode => _s('tlColBlendMode');
  String get tlColFx => _s('tlColFx');
  String get tlColMark => _s('tlColMark');
  String get tlColTake => _s('tlColTake');
  String get tlColClip => _s('tlColClip');
  String get tlColMatte => _s('tlColMatte');
  String get tlColTimesheet => _s('tlColTimesheet');
  String get tlShowXSheet => _s('tlShowXSheet');
  String get tlShowTimeline => _s('tlShowTimeline');
  String get cameraViewOn => _s('cameraViewOn');
  String get cameraViewOff => _s('cameraViewOff');
  String get tlOpenOnionPanel => _s('tlOpenOnionPanel');
  String get tlApplyOnionToDisplayed => _s('tlApplyOnionToDisplayed');
  String get tlClearOnionOnDisplayed => _s('tlClearOnionOnDisplayed');
  String get tlOnionOnDisplayedToggle => _s('tlOnionOnDisplayedToggle');
  String get tlCollapseAllLayers => _s('tlCollapseAllLayers');
  String get tlExpandAllLayers => _s('tlExpandAllLayers');

  // The rail row's controls (rail-subject-tooltips): one whole sentence per
  // control, state and row. ⛔Never a noun slotted into a template — French
  // contracts it into its article (« du calque », « de la piste ») and
  // Japanese hangs a particle on it, so no one template reads right in all
  // five languages.
  String get railLayerBlendMode => _s('railLayerBlendMode');
  String get railBlendModeUp => _s('railBlendModeUp');
  String get railBlendModeDown => _s('railBlendModeDown');
  String get railFolderBlendMode => _s('railFolderBlendMode');
  String get tlFxBasisTemplate => _s('tlFxBasisTemplate');
  String get tlRasterizeFxTemplate => _s('tlRasterizeFxTemplate');
  String get railHideLayer => _s('railHideLayer');
  String get railShowLayer => _s('railShowLayer');
  String get railBypassLayerFx => _s('railBypassLayerFx');
  String get railApplyLayerFx => _s('railApplyLayerFx');
  String get railBypassMixedLayerFx => _s('railBypassMixedLayerFx');
  String get railBypassTrackFx => _s('railBypassTrackFx');
  String get railApplyTrackFx => _s('railApplyTrackFx');
  String get railRemoveFromTimesheet => _s('railRemoveFromTimesheet');
  String get railAddToTimesheet => _s('railAddToTimesheet');
  String get railCollapseLanes => _s('railCollapseLanes');
  String get railExpandLanes => _s('railExpandLanes');
  String get railShowRowBig => _s('railShowRowBig');
  String get railShowRowSmall => _s('railShowRowSmall');
  String get railOnionSkinOn => _s('railOnionSkinOn');
  String get railOnionSkin => _s('railOnionSkin');
  String get railLaneGraphOn => _s('railLaneGraphOn');
  String get railLaneGraph => _s('railLaneGraph');
  String get railLanePinOn => _s('railLanePinOn');
  String get railLanePin => _s('railLanePin');
  String get laneGraphValue => _s('laneGraphValue');
  String get laneGraphSpeed => _s('laneGraphSpeed');
  String get laneGraphEnlarge => _s('laneGraphEnlarge');
  String get laneGraphEnlargeOn => _s('laneGraphEnlargeOn');
  String get laneGraphPen => _s('laneGraphPen');
  String get laneGraphPenOn => _s('laneGraphPenOn');
  String get laneGraphTransformBox => _s('laneGraphTransformBox');
  String get laneGraphTransformBoxOn => _s('laneGraphTransformBoxOn');
  String get laneGraphSnap => _s('laneGraphSnap');
  String get laneGraphSnapOn => _s('laneGraphSnapOn');
  String get railClipOn => _s('railClipOn');
  String get railClip => _s('railClip');
  String get railMatte => _s('railMatte');
  String get railMatteByLuminance => _s('railMatteByLuminance');
  String get railMatteByAlpha => _s('railMatteByAlpha');
  String get railMatteInverted => _s('railMatteInverted');
  String get tlLayerMark => _s('tlLayerMark');

  /// 색 라벨이 안 붙은 상태. ⚠️「수정 없음」이 아니라 라벨 자체가 없는 것 —
  /// 그 공정의 작업본은 「소재」다.
  String get tlLayerMarkNone => _s('tlLayerMarkNone');

  /// 上がり — 그 공정의 작업본. 유저 2026-08-27: 「제일 위에 수정없음말고
  /// 上がり 라고 하자 … 한국어로 **소재**로 가자. 영어도 그거 번역한걸로」.
  String get tlLayerMarkSource => _s('tlLayerMarkSource');

  /// 테이크 라벨(I-5) — 리테이크 몇 번째 판인가.
  String get tlLayerTake => _s('tlLayerTake');

  /// 팝오버에 풀어 쓰는 이름. 라벨에는 T1·T2 로 줄여 보인다.
  String tlLayerTakeNumber(int take) =>
      _s('tlLayerTakeNumber').replaceFirst('{n}', '$take');
  String get tlRepeat => _s('tlRepeat');
  String get tlNumberSpeed => _s('tlNumberSpeed');
  String get tlNumberStrength => _s('tlNumberStrength');
  String get tlNumberLayers => _s('tlNumberLayers');
  String get tlNumberShare => _s('tlNumberShare');
  String get tlNumberTime => _s('tlNumberTime');
  String get tlNumberKeys => _s('tlNumberKeys');
  String get tlNumberMore => _s('tlNumberMore');
  String get tlNumberPlain => _s('tlNumberPlain');
  String get tlNumberFrom => _s('tlNumberFrom');
  String get tlNumberTo => _s('tlNumberTo');
  String get tlNumberFirst => _s('tlNumberFirst');
  String get tlNumberLast => _s('tlNumberLast');
  String get tlNumberLeast => _s('tlNumberLeast');
  String get tlNumberMost => _s('tlNumberMost');
  String get tlMotionPingPong => _s('tlMotionPingPong');
  String get tlMotionContinue => _s('tlMotionContinue');
  String get tlMotionWiggle => _s('tlMotionWiggle');
  String get tlMotionFollow => _s('tlMotionFollow');
  String get tlMotionShowExpression => _s('tlMotionShowExpression');
  String get tlExpression => _s('tlExpression');
  String get tlFaultEmpty => _s('tlFaultEmpty');
  String get tlFaultTooLong => _s('tlFaultTooLong');
  String get tlFaultTooDeep => _s('tlFaultTooDeep');
  String tlFaultOutOfPlace(String said) =>
      _s('tlFaultOutOfPlaceTemplate').replaceAll('{said}', said);
  String get tlFaultEndsShort => _s('tlFaultEndsShort');
  String tlFaultNotClosed(String said) =>
      _s('tlFaultNotClosedTemplate').replaceAll('{said}', said);
  String tlFaultUnknownName(String said) =>
      _s('tlFaultUnknownNameTemplate').replaceAll('{said}', said);
  String tlFaultNameTaken(String said) =>
      _s('tlFaultNameTakenTemplate').replaceAll('{said}', said);
  String tlFaultWrongCount(String said) =>
      _s('tlFaultWrongCountTemplate').replaceAll('{said}', said);
  String tlFaultUnknownRow(String said) =>
      _s('tlFaultUnknownRowTemplate').replaceAll('{said}', said);
  String tlFaultCircle(String said) =>
      _s('tlFaultCircleTemplate').replaceAll('{said}', said);
  String get tlRepeatSelection => _s('tlRepeatSelection');


  // --- Timeline toolbar prompts ---
  String get setLengthAction => _s('setLengthAction');

  /// I-58: how many koma apart the ● goes down a block.
  String get markEveryField => _s('markEveryField');

  /// I-24: the two ways a count of frames is typed (`FrameCountField`).
  String get frameCountEntryFrames => _s('frameCountEntryFrames');
  String get frameCountEntrySecondsPlusFrames =>
      _s('frameCountEntrySecondsPlusFrames');
  String get frameRulerPages => _s('frameRulerPages');

  /// 자동 이름 지정's one field (I-18): the number the first block takes.
  String get autoNameStartField => _s('autoNameStartField');
  String get projectFpsTitle => _s('projectFpsTitle');
  String get projectFpsField => _s('projectFpsField');
  String get projectFpsRecommended => _s('projectFpsRecommended');

  static AppStrings of(AppLanguage language) => switch (language) {
    AppLanguage.en => _en,
    AppLanguage.ja => _ja,
    AppLanguage.ko => _ko,
    AppLanguage.fr => _fr,
    AppLanguage.zhHans => _zhHans,
    AppLanguage.zhHant => _zhHant,
  };

  static const _enValues = <String, String>{
    'launchStageEngine': 'Starting engine',
    'launchStagePlugins': 'Registering plugins',
    'launchStageApp': 'Preparing app',
    'launchStageFirstFrame': 'Drawing first screen',
    'launchProgressRunning': 'Preparing…',
    'launchNoticeTitle': 'About this build',
    'launchNoticeDontShowAgain': "Don't show again",
    'launchNoticeSeePictures': 'See it in pictures',
    'pageNotOpenedTemplate':
        'No browser could be opened. The page is here:\n{address}',
    'usageStatsSend': 'Send usage statistics',
    'usageStatsHelp':
        'When on, the app sends anonymously, when it opens, every 55 '
        'minutes while you use it and when you leave it, that it is in use '
        '— with the OS and its version, the device model, the app build and '
        'the app language. Once a day it also sends the device language, '
        'how many of the last 28 days it was used (new, 1–2, 3 or more), '
        'and four settings: the interface scale, the accent color, autosave '
        'and the cursor. Nothing that identifies you is sent: no drawings '
        'or projects, no file names, no names, not the name you gave the '
        'device. Turning it off also deletes the record kept on this '
        'device.',
    'usageStatsTitle': 'Usage statistics',
    'usageStatsAsk':
        'Send usage statistics? Turning them on helps the development of '
        'Anicel.',
    'usageStatsChangeLater':
        'You can change this any time in Preferences ▸ System.',
    'usageStatsDontSend': "Don't send",
    'usageStatsDoSend': 'Send',
    'firstRunTitle': 'Getting started',
    'firstRunChangeLater': 'You can change these any time in Preferences.',
    'firstRunStart': 'Start',
    'firstRunPenHeading': 'Pen',
    'firstRunTabletStandard': 'Standard',
    'firstRunPaperGoes': 'What you draw is gone when you close this window.',
    'programLanguageLabel': 'Program language',
    'notationLanguageLabel': 'Notation language',
    'programLanguageHelp': 'Menus, panels and labels.',
    'notationLanguageHelp': 'What prints on the timesheet and exports.',
    'noCutSelected': 'No cut selected',
    'noticeNoFrameHere': 'No frame here',
    'noticeNothingToCut': 'There is nothing to cut',
    'noticeNoConteLayer': 'This cut has no storyboard layer',
    'noticeNoSeLayer':
        'This track has no SE layer that prints on the sheet',
    'noticeLayerNotDrawable': 'This layer cannot be drawn on',
    'noticeLayerHidden': 'This layer is hidden',
    'noticeEditAttachOwner': 'Edit the owner layer',
    'noticeAttachNotSynced':
        'Cannot sync: its blocks differ from the base layer',
    'noticePasteLeftOutOne': '1 item had nowhere to go',
    'noticePasteLeftOut': '{n} items had nowhere to go',
    'commonCancel': 'Cancel',
    'commonApply': 'Apply',
    'commonRefresh': 'Refresh',
    'commonClose': 'Close',
    'commonAffectedFiles': 'Affected files',
    'commonYes': 'Yes',
    'commonNo': 'No',
    'leftSaveTitle': 'Project not saved',
    'leftSaveAskTemplate':
        'The app closed while {name} was being saved. Open it?',
    'commonNotice': 'Notice',
    'tlSharedColourEdit': 'Color Edit',
    'tlLayerColorKeepAsDefault': 'Save as default',
    'layerColorPresetsTitle': 'Layer color presets',
    'layerColorPresetAdd': 'Add a preset of these colors',
    'layerColorPresetBroughtTemplate':
        'Added the layer color preset "{name}".',
    'exportNoCuts': 'This project has no cuts to export yet.',
    'exportQueueEmpty': 'No jobs queued',
    'exportPresetsEmpty': 'No presets',
    'audioOffsetTitle': 'A/V offset',
    'audioOffsetHelp':
        'Fine-tunes when the picture is shown relative to the sound. The measurable part of the delay is corrected automatically; this removes what remains — wireless headphones commonly sit 150–300 ms behind and report nothing. Positive shows the picture LATER (sound arriving late is the common case).',
    'audioOffsetLabel': 'Offset',
    'audioUnitFrames': 'frames',
    'audioDevicesTitle': 'Devices',
    'audioDevicesHelp':
        'Which speaker playback uses and which microphone recording will use. Changes apply from the next playback run; a device that is no longer attached falls back to the system default.',
    'audioOutputLabel': 'Output',
    'audioInputLabel': 'Input',
    'audioSystemDefault': 'System default',
    'audioDeviceDefaultSuffix': ' (default)',
    'audioDeviceMissingSuffix': ' (missing)',
    'audioSyncInspectorTitle': 'Sync inspector',
    'recordVoiceTooltip': 'Record voice at the playhead',
    'recordVoiceStopTooltip': 'Stop recording (places the take)',
    'recordMicOpenFailed':
        'Could not open the microphone — check Preferences ▸ Audio and the OS microphone permission.',
    'recordMicPermissionDenied':
        'Microphone access is off — allow it for Anicel in Settings.',
    'recordMicNotAllowed':
        'The microphone is not allowed — turn on Preferences ▸ Audio ▸ Allow microphone.',
    'recordMicStandIn':
        'The chosen microphone is not connected — the take was recorded with the system default.',
    'recordMicGone': 'The microphone went away — the take stops where it did.',
    'recordTakeClipped': 'The take clipped — the red corner marks the block.',
    'recordClipMarkerTooltip': 'This take clipped (recorded too hot)',
    'tlTransitionCrossingWarning': 'Crosses the cut boundary — not applied',
    'tlTransitionCutOl': 'Cut O.L',
    'audioMicGainLabel': 'Mic gain (dB)',
    'audioInputChannelLabel': 'Input channels',
    'audioInputChannelDevice': 'As device',
    'audioInputChannelMonoMix': 'Mono mix',
    'audioInputChannelLeft': 'Left only',
    'audioInputChannelRight': 'Right only',
    'audioClippingNoticeLabel': 'Clipping warnings (toast + block marker)',
    'audioDenoiseLabel': 'Noise suppression (voice only — turn off for foley)',
    'audioInputMeterLabel': 'Input level',
    'audioMicrophoneAllowedLabel': 'Allow microphone',
    'audioTestSoundLabel': 'Test sound',
    'audioCountInLabel': 'Count-in (seconds)',
    'audioCueBeepsLabel': 'Cue beeps (ADR 3-beep)',
    'audioStreamerLabel': 'Streamer (punch-in wipe)',
    'recordNothingRecording': 'Nothing was recording.',
    'recordTakeEmpty': 'The take was empty — nothing to place.',
    'recordPlacementFailed': 'The recording could not be placed.',
    'recordKeptInPool': 'The recording could not be placed. It is kept in the Media panel.',
    'recordDroppedFramesTemplate':
        'Recorded, but {count} frames were dropped (the machine could not keep up) — check the take.',
    'audioGainLabel': 'Gain',
    'audioPanLabel': 'Pan',
    'audioMute': 'Mute',
    'fpsAudioTitleTemplate': '{from} → {to}: what happens to sound?',
    'fpsAudioBody':
        'These two rates differ by 0.1% in real speed, and audio exists in real seconds — it cannot stay both frame-exact and time-exact.\n\n• Keep audio timing: sounds keep their real seconds; their frame positions drift by 0.1% (about one frame every 42 seconds).\n\n• Pull audio 0.1%: sounds are resampled by the exact pulldown ratio (an inaudible pitch change — the standard telecine conform) so every sound keeps its exact frame span.',
    'fpsAudioKeep': 'Keep audio timing',
    'fpsAudioPull': 'Pull audio 0.1%',
    'feedbackTextOnly': 'Text only',
    'feedbackWithFiles': 'With screenshots / videos (Google sign-in)',
    'selectionClosePolygon': 'Close shape',
    'selectionInvert': 'Invert Selection Beyond Canvas',
    'selectionInvertInCanvas': 'Invert Selection in Canvas',
    'toolSelectionMode': 'Mode',
    'commonSave': 'Save',
    'commonOk': 'OK',
    'commonDelete': 'Delete',
    'commonAdd': 'Add',
    'commonRename': 'Rename',
    'commonLink': 'Link',
    'commonPreview': 'Preview',
    'windowTitleTemplate': '{action} ({target})',
    'editNameAction': 'Edit name',
    'editConteWordsAction': 'Edit action',
    'renameLayerEmpty': 'Layer name cannot be empty.',
    'renameCutEmpty': 'Cut name cannot be empty.',
    'renameGuideTitle': 'Rename guide',
    'renameGuideField': 'Guide name',
    'renameGuideEmpty': 'Guide name cannot be empty.',
    'deleteLayerTitle': 'Delete layer',
    'deleteLayersMessage': 'Delete the layers below?',
    'deleteLayersHeading': 'Layers to delete',
    'deleteEffectsHeading': 'Effects to delete',
    'frameNameConflictTitle': 'Frame name already exists',
    'frameNameConflictBody':
        'Each frame listed takes a name another frame on its layer already '
        'uses. Link them to the frames holding those names? The same name '
        "then shares the same material, and each listed frame's drawing is "
        'discarded.',
    'linkedPasteConflictBody':
        'Each frame listed already uses a name the pasted frames '
        'carry. Link the pasted blocks to them? The same name then '
        'shares the same material: the pasted blocks show the listed '
        'frames, and the copied drawings are not brought.',
    'frameNameConflictListHeading': 'Frames to link',
    'keyNameConflictTitle': 'Key name already exists',
    'keyNameConflictBody':
        'Another key of the same property already uses this name. Link to it? '
        'Keys of the same name share one value: these keys take on that value, '
        'and their own is discarded.',
    'keyNameConflictListHeading': 'Rows the keys are on',
    'rulerMarkerNewTitle': 'New Marker',
    'rulerMarkerEditTitle': 'Edit Marker',
    'rulerMarkerTextLabel': 'Text',
    'rulerMarkerColorLabel': 'Color',
    'rulerMarkerLengthLabel': 'Length',
    'rulerMarkerColorYellow': 'Yellow',
    'rulerMarkerColorOrange': 'Orange',
    'rulerMarkerColorPink': 'Pink',
    'rulerMarkerColorSky': 'Sky',
    'rulerMarkerColorViolet': 'Violet',
    'rulerMarkerColorWhite': 'White',
    'seInstanceNewTitle': 'New SE',
    'seInstanceEditTitle': 'Edit SE',
    'seNameLabel': 'Name (speaker — blank hides the box)',
    'seTypeLabel': 'Type',
    'seDialogueLabel': 'Dialogue (original)',
    'seReadingLabel': 'Dialogue (for the sheet)',
    'seReadingOld': 'The dialogue changed after this reading was written',
    'seReadingToDraft': 'Back to the draft',
    'seLinesReadInProject': 'SE blocks: dialogue for the sheet',
    'seLineStartLabel': 'Start (from the panel)',
    'seLineLengthLabel': 'Length',
    'seDialogueOffsetLabel': 'Dialogue offset',
    'seKomaPerGlyphLabel': 'Frames per character',
    'seLinkedAudioLabel': 'Linked audio',
    'seLinkedAudioNone': 'None',
    'seAudioOffsetLabel': 'Offset',
    'seUnlinkAudio': 'Unlink',
    'keySideIncoming': 'In',
    'keySideOutgoing': 'Out',
    'keyEaseInfluence': 'Influence',
    'keyPath': 'Path',
    'keyRoving': 'Roving',
    'keySideIncomingHelp':
        'How the value arrives at the key. Linear: at an even speed · Ease: slowing into it · Fast: speeding into it · Smooth: carrying the speed the keys either side set. Influence: how much of the way the change takes.',
    'keySideOutgoingHelp':
        'How the value leaves the key. Linear: at an even speed · Ease: setting off slowly · Fast: shooting off · Smooth: carrying the speed the keys either side set · Hold: staying put until the next key. Influence: how much of the way the change takes.',
    'keyPathHelp':
        'The shape of the path a position takes through the key. Linear: a corner at the key · Bezier: a handle on each side, each its own way · Continuous Bezier: the two handles in one line · Auto Bezier: a smooth bend, laid by the keys either side.',
    'keyRovingHelp':
        "The key keeps its place on the path and gives up its time: between the keys either side that keep theirs, it moves to the frame where the speed comes out even (After Effects' Rove Across Time). The first and last keys never rove.",
    'cameraPath': 'Camera path',
    'cameraPathOff': 'Off',
    'cameraPathSpace': 'Space',
    'cameraPathSpaceTime': 'Space + time',
    'cameraPathAllKeys': 'All keys',
    'cameraPathAroundPlayhead': 'Around playhead',
    'cameraPathTickEvery': 'Dots every',
    'cameraPathAround': 'Either side',
    'fxSettings': 'Fx settings',
    'motionPath': 'Motion path',
    'convertLinkedCutTitle': 'Convert to linked cut',
    'convertLinkedCutBodyTemplate':
        'Link "{cut}" (origin) with another cut. Layers with the SAME NAME '
        'become one shared picture.',
    'convertLinkedCutTargetLabel': 'Link with cut',
    'convertLinkedCutLinksHeading': 'Layers linked',
    'convertLinkedCutReplacedTemplate':
        'These drawings in "{cut}" will be replaced by the '
        "origin's.",
    'convertLinkedCutReplacedHeading': 'Drawings replaced',
    'convertLinkedCutSettingsHeading': 'Layer settings replaced',
    'convertLinkedCutKeysHeading': 'Keys replaced',
    'convertLinkedCutJoiningTemplate':
        '{count} drawing(s) join the shared set.',
    'convertLinkedCutTargetGainsHeadingTemplate': 'Added to "{cut}"',
    'convertLinkedCutOriginGainsHeading': 'Added to this cut',
    'convertLinkedCutNothing':
        'Nothing to link — the cuts are already fully linked or share no '
        'drawing layers.',
    'convertLinkedCutUndoNote':
        'Undo restores every cut the conversion touched.',
    'convertLinkedCutResizeFirst':
        'These cuts have different canvas sizes. Linked cuts share one '
        'canvas, so this cut will be resized to the origin\'s size. Undo '
        'restores it.',
    'guideKindSymmetry': 'Symmetry',
    'guideKindPerspective': 'Perspective',
    'guideDelete': 'Delete guide',
    'guideShow': 'Show on canvas',
    'guideActsOn': 'Acting on strokes',
    'guideActsOff': 'Not acting',
    'guideLibraryEmpty': 'No guides in this cut yet',
    'noGuideSelected': 'No guide selected',
    'guideLineCount': 'Copies',
    'guideMirrorMode': 'Line symmetry',
    'guideMirrorModeOn': 'Copies alternate handedness (a true mirror).',
    'guideMirrorModeOff': 'Copies are rotations — nothing is mirrored.',
    'guideEyeLevelShow': 'Show eye level',
    'guideEyeLevel': 'Eye level',
    'guideVisibleLabel': 'Show',
    'guideColor': 'Color',
    'guideConstrainToEyeLevel': 'Hold vanishing points on the eye level',
    'guideConstrainToEyeLevelNote':
        'Binds the next drag; it does not move what is already placed.',
    'guideVanishingPoint': 'Vanishing point',
    'guideVanishingPointAtInfinity': 'Parallel (at infinity)',
    'guideAddVanishingPoint': 'New vanishing point',
    'guideDeleteVanishingPoint': 'Delete vanishing point',
    'guideParallel': 'Parallel',
    'guideParallelAngle': 'Angle',
    'guideLineDensity': 'Line density',
    'guideRasterize': 'Rasterize',
    'referenceStrokeRasterizeAsk': 'This layer is a reference. Rasterize it?',
    'closeProjectTitle': 'Close project?',
    'untitledProjectTab': 'Untitled {n}',
    'fileOpenInAnotherTab': 'That file is already open in another tab.',
    'openNewerFormat': 'This project was saved by a newer Anicel.',
    'openOlderFormatTemplate':
        'This project is in format {saved}, older than this Anicel '
        'reads ({oldest}).',
    'openedNewerFormat':
        'This project was saved by a newer Anicel. What this version does '
        'not know may not be shown. To keep the file as it is, Save asks '
        'for a new place — what is not shown here is not saved there.',
    'closeProjectBody': 'Save your changes before closing?',
    'closeProjectVanishedBody':
        "This project's file is gone. Closing now takes the drawings that "
        'live only inside it. Save writes what is still open back to where '
        'the file was.',
    'commonDontSave': 'Don\'t save',
    'commonSaveAs': 'Save as',
    'saveAsTitle': 'Save as',
    'saveProgressRunning': 'Saving…',
    'savePrepareRunning': 'Preparing…',
    'saveStepKeepingLeftBehind': 'Setting aside the media taken out…',
    'saveStepPressing': 'Compressing changed cels…',
    'saveStepProject': 'Writing the project…',
    'saveStepCels': 'Writing cels…',
    'saveStepChecking': 'Checking the files to carry…',
    'saveStepMedia': 'Writing media…',
    'saveStepConforms': 'Writing the sound converted for playback…',
    'saveStepFonts': 'Writing fonts…',
    'saveStepCompacting': 'Closing up the gaps in the file…',
    'saveStepHandingBack': 'Handing the file back to its document…',
    'openProgressRunning': 'Opening…',
    'openWaitingCloudTemplate': 'Downloading from the cloud · {sec}s',
    'openWaitingReadingTemplate': 'Reading the file · {sec}s',
    'resizeProgressRunning': 'Resizing…',
    'bakeProgressRunning': 'Rasterizing…',
    'pasteProgressRunning': 'Pasting…',
    'duplicateProgressRunning': 'Duplicating…',
    'workProgressRunning': 'Working…',
    'pictureTradeTitle': 'Swap drawings',
    'neverSavedOnTheCanvas': 'Never saved',
    'unsavedAutosaveTitle': 'Save your project',
    'unsavedAutosaveBody':
        'This project has never been saved, so autosave has nowhere to '
        'write. Pick a file and autosave will guard it from then on.',
    'commonNotNow': 'Not now',
    'topStripProject': 'Project',
    'topStripSettings': 'Settings',
    'menuPlay': 'Play',
    'menuPause': 'Pause',
    'fileOpenTitle': 'Open project',
    'fileStorageOffNotice':
        'Storage access is off — files outside the app folder need the '
        'All-Files permission.',
    'fileOpenSettings': 'Open settings',
    'folderNoPathMessage':
        'A cloud document has no file path on this device, so it cannot be '
        'relinked.',
    'replaceFileTitle': 'Replace file?',
    'replaceFileMessageTemplate': '{name} already exists here.',
    'replaceFilesTitle': 'Replace files?',
    'replaceFilesMessage': '{n} files already exist here.',
    'commonReplace': 'Replace',
    'folderNoPathTitle': 'This location has no file path',
    'folderStorageOffTitle': 'Storage access is off',
    'folderPickUnavailable': 'The folder picker could not be opened.',
    'placeRefused': 'That location did not accept the file.',
    'photoCameraOff': 'The camera is turned off for this app.',
    'photoNoCamera': 'This device has no camera.',
    'photoWindowUnavailable': 'The photo window could not be opened.',
    'recentProjectsTitle': 'Recent projects',
    'recentReconnect': 'Reconnect',
    'sortAscending': 'Ascending',
    'canvasSizeTitle': 'Canvas size',
    'cameraSizeTitle': 'Camera size',
    'canvasWidthLabel': 'Width (px)',
    'canvasHeightLabel': 'Height (px)',
    'canvasSizePresets': 'Presets',
    'canvasAdjustOnCanvas': 'Adjust on canvas',
    'cameraRatioFree': 'Free',
    'cameraRatioCurrent': 'Current',
    'commonResize': 'Resize',
    'inputPressureCurve': 'Pen pressure response',
    'inputCurveFastStrokes': 'Curve fast strokes',
    'inputPenByItsReports': "Read the tablet's signals directly",
    'inputPenByItsReportsHelp':
        "Experimental. Reads the tablet's own signals before its driver "
        'evens them out, so the line follows the pen sooner. When first '
        'turned on, some fifteen strokes go as before while it works out how '
        'to read the tablet. Nothing changes where it cannot, or where the '
        'pen arrives as a mouse. Turn it off if the line strays or the '
        'pressure feels wrong.',
    'inputCanvasHeading': 'Canvas',
    'inputRightClick': 'Right click / pen side button',
    'inputWheelClick': 'Wheel click / pen upper button',
    'inputPenTail': 'Pen tail (turn the pen over)',
    'inputCanvasTouchHeading': 'Canvas touch',
    'inputIgnoreTouch': 'Ignore all touch',
    'inputDragOneFinger': '1-finger drag',
    'inputDragTwoFingers': '2-finger drag',
    'inputDragThreeFingers': '3-finger drag',
    'inputExtraFinger': 'Extra-finger modifier',
    'inputExtraFingerHelp':
        'A finger added DURING a gesture constrains it — snap '
        'zoom/rotation/size, fine frame steps.',
    'inputFingersDecideAfter': 'Finger rest time',
    'inputFingersDecideAfterHelp':
        'Fingers resting this long without moving settle on what that '
        'many fingers do; a finger added after is the modifier. Off: only a '
        'move settles it.',
    'inputStrokeFinger': 'Finger stroke modifier',
    'inputStrokeFingerHelp':
        'A finger resting on the screen while you draw holds the stroke to '
        'the nearest 45° — as Shift does.',
    'inputCurveFingerStarts': 'Curve the start of finger strokes',
    'inputCurveFingerStartsHelp':
        'The first stretch of a line shows a little later.',
    'inputFlipHaptics': 'Flip haptics',
    'inputFlipHapticsHelp':
        'A tick each time the flip lands on a different drawing. Silent '
        'over empty space, and on devices without a motor.',
    'inputTwoFingerRotation': 'Two-finger rotation',
    'inputTwoFingerRotationHelp':
        'OFF: the navigate gesture pans and zooms only (the rotate '
        'buttons/shortcut stay).',
    'inputRotationLock': 'Modifier locks rotation',
    'inputRotationLockHelp':
        'ON: the extra finger FREEZES the angle (pure pan + snapped zoom). '
        'OFF (default): it snaps the angle.',
    'inputRotationSnap': 'Rotation snap',
    'inputZoomSnaps': 'Zoom snaps (%)',
    'inputZoomCeiling': 'Max zoom lock (%)',
    'inputTabletHeading': 'Tablet service',
    'inputTabletStandard': 'Standard (default)',
    'inputTabletStandardHelp':
        'The OS pointer pipeline (Windows Ink) — right for up-to-date '
        'drivers and built-in pens.',
    'inputTabletWintab': 'Wintab',
    'inputTabletWintabHelp':
        'Reads pressure straight from the tablet driver — the escape hatch '
        'when the pen arrives without pressure or as touch/mouse.',
    'inputTabletAutoDemoted':
        'Switched back to Standard: on the Wintab path the pen stopped '
        'reaching the window at all.',
    'dragActionFlip': 'Flip (frames / layers)',
    'dragActionScreen': 'Screen (pan · zoom · rotate)',
    'dragActionBrushSize': 'Brush size',
    'dragActionDraw': 'Touch drawing',
    'commonNone': 'None',
    'mapEyedropper': 'Eyedropper',
    'mapEraser': 'Eraser',
    'mapPan': 'Pan',
    'mapUndo': 'Undo',
    'mapRedo': 'Redo',
    'holdReturnToTool': 'Return to tool',
    'holdKeep': 'Keep',
    'macMenuHide': 'Hide Anicel',
    'macMenuQuit': 'Quit Anicel',
    'prefsTitle': 'Preferences',
    'prefsInput': 'Input',
    'prefsAutosave': 'Autosave',
    'prefsAudio': 'Audio',
    'prefsLanguage': 'Language',
    'prefsAccent': 'Accent colors',
    'prefsDisplay': 'Display',
    'prefsSystem': 'System',
    'prefsMemory': 'Memory',
    'memoryProcessTotal': 'This app, in RAM',
    'memoryGpuTotal': 'This app, in VRAM',
    'memoryTracked': 'Accounted for',
    'memoryUntracked': 'Other (engine, Dart, fonts)',
    'memoryAvailable': 'Still available',
    'memoryPinned': 'shown on screen',
    'memoryDeviceTotal': 'Device memory',
    'memoryAllowance': 'App allowance',
    'memoryAllowanceAutomatic': 'Back to the automatic allowance',
    'memoryRam': 'RAM',
    'memoryVram': 'VRAM',
    'memoryRamSharedWithGpu': 'Shared with the GPU',
    'memoryDeviceVram': 'Device VRAM',
    'memoryBudget': 'OS budget',
    'memoryVramUntracked': 'Other (engine, driver)',
    'memoryUnderAllowance': 'Inside the app allowance',
    'memoryItemDrawings': 'Original drawings',
    'memoryItemSheetInk': 'Sheet handwriting',
    'memoryItemUndo': 'Undo history',
    'memoryUndoStepsTemplate': '{n} steps',
    'memoryPlaybackCache': 'Playback cache',
    'memoryPlaybackCacheTemplate': '{n} s',
    'memoryPlaybackCacheHelp':
        'How many seconds ahead of the playhead playback makes its pictures in advance. Nothing further ahead is made. Longer plays more smoothly but takes more memory and CPU.',
    'memoryItemFramePictures': 'Picture cache',
    'memoryItemBrushTips': 'Brush tips',
    'memoryItemPanelRasters': 'Panel rasters',
    'memoryItemViewerPages': 'Viewer pages',
    'memoryItemImageCache': 'Image cache',
    'memoryItemStoryboardThumbnails': 'Thumbnails',
    'memoryItemSheetImages': 'Sheet images',
    'memoryItemTextImages': 'Text images',
    'memoryItemStrokePreviews': 'Stroke previews',
    'memoryItemTimelineTiles': 'Timeline tile images',
    'memoryItemMoviePictures': 'Reference movie frames',
    'memoryItemMovieDecoders': 'Reference movie decoders',
    'memoryItemTileImages': 'Canvas tile images',
    'memoryItemEngineScratch': 'Drawing engine scratch',
    'memoryItemGpuInSystem': 'GPU memory in RAM',
    'memoryOutsideAllowance': 'Outside the app allowance',
    'memoryUndoStepsHelp':
        'How many edits the undo history keeps to take back. Once it is full, the oldest one goes.',
    'memoryAllowanceHelp':
        'The most the rows inside the app allowance may hold together: they share it between them.',
    'memoryBudgetHelp':
        "The budget the OS gives this app in the GPU's own memory. Past it, the OS moves this app's pictures out to RAM.",
    'memoryDeviceTotalHelp':
        'All the RAM this device has.',
    'memoryDeviceVramHelp':
        "All of the memory this device's GPU has of its own, apart from the RAM.",
    'memoryProcessTotalHelp':
        "The memory the OS counts as this app's own — the number Task Manager or Activity Monitor shows for it.",
    'memoryGpuTotalHelp':
        "What this app uses of the GPU's own memory, as the OS counts it.",
    'memoryTrackedHelp':
        "The part of this app's use the rows below name — their sum. It is the accent-coloured part of the bar.",
    'memoryAvailableHelp':
        'How much more memory this app can still take, as the OS says: on Windows, Linux and Android the RAM free on this device, on Apple devices what the OS still lets this app use.',
    'memoryVramAvailableHelp':
        "What is left of the OS budget in the GPU's own memory.",
    'memoryRamSharedWithGpuHelp':
        "This device's GPU has no memory of its own and shares the RAM: the pictures it holds are counted in this RAM.",
    'memoryUntrackedHelp':
        'What this app uses that no row names: the Flutter engine, the Dart heap, fonts and the like.',
    'memoryVramUntrackedHelp':
        "What this app uses of the GPU's own memory that no row names: the framework's, the driver's and the engine's own pictures and work buffers.",
    'memoryUnderAllowanceHelp':
        'The rows the app allowance puts a ceiling on. They share the allowance between them.',
    'memoryOutsideAllowanceHelp':
        'The rows the app allowance puts no ceiling on, and what no row names.',
    'memoryItemDrawingsHelp':
        "The drawn cels' pixels held in memory, with the pixels picked up to move or transform, the clipboard's pictures, and the records kept to draw them again.",
    'memoryItemSheetInkHelp':
        'The handwriting on the sheets — the conte sheet, the cut envelope, the timesheet and the viewer — held in memory.',
    'memoryItemUndoHelp':
        'What the undo history holds to take edits back, with the stroke held to be laid down again.',
    'memoryItemFramePicturesHelp':
        "The frames' pictures made for the screens and for playback, kept to be shown again without drawing them anew. The figure in brackets is the part shown on screen now, which is kept as long as it is shown.",
    'memoryItemBrushTipsHelp':
        "The brushes' tip pictures, and the piece the cut tool holds as its tip.",
    'memoryItemPanelRastersHelp':
        'Panels kept as one still picture while nothing in them changes, so they are not drawn again.',
    'memoryItemViewerPagesHelp':
        'The pages the viewers, the export preview and the import preview have drawn of what they show, kept to show again.',
    'memoryItemImageCacheHelp':
        "Flutter's own image cache: the image files that come with the app, once read.",
    'memoryItemStoryboardThumbnailsHelp':
        "The conte's thumbnails — each panel's picture, and the cel pictures a large row shows.",
    'memoryItemSheetImagesHelp':
        'The images placed on the sheets — logos, cover pictures, and photos on their handwriting.',
    'memoryItemTextImagesHelp':
        'Words drawn once as smooth pictures and drawn from after: text squeezed too small to draw cleanly each time, such as dialogue on a zoomed-out sheet.',
    'memoryItemStrokePreviewsHelp':
        'The sample strokes the brush list shows for each preset.',
    'memoryItemTimelineTilesHelp':
        "The timeline's pictures: its rows' tiles, the textures the frame grids show them through, and what the grids keep between frames.",
    'memoryItemMoviePicturesHelp':
        "The reference movies' frames, decoded to be shown.",
    'memoryItemMovieDecodersHelp':
        "The buffers of the reference movies' decoders, for the movies open for reading.",
    'memoryItemTileImagesHelp':
        "The canvas's pictures on the GPU: each drawn tile's, the engine's pages that hold them, and the pictures of selections, fills and strokes at work.",
    'memoryItemEngineScratchHelp':
        "The drawing engine's work buffer. It grows to its largest job so far and keeps that size.",
    'memoryItemGpuInSystemHelp':
        "The GPU's memory that lies in RAM: the buffers this app writes the GPU's work into and reads its results back from.",
    'containerAreaSettings': 'Settings',
    'containerAreaDiagnostics': 'Diagnostics log',
    'containerAreaSessionScratch': 'Session scratch',
    'containerTotal': 'Total',
    'saveCelsLostTemplate':
        'Saved, but {count} drawing(s) could not be included: the project '
        'file they were stored in was removed while the project was open.',
    'saveCelsLostHeading': 'Affected drawings',
    'saveCelsLostGone': 'A drawing the project no longer has',
    'saveCelsUnreadTemplate':
        'Saved, but {count} drawing(s) would not read and were left out. '
        'They stay unsaved and are tried again at the next save; what the '
        'file last held of them stays.',
    'saveCelsLostRoomTemplate':
        'Saved, but {count} drawing(s) could not be included: the copy the '
        'app had set aside in its own working folder while memory was full '
        'was removed while the project was open.',
    'saveCelsLostRoomHeading': 'Drawings the app had set aside',
    'saveFailedTitle': 'Could not save',
    'saveFailedFileInUse':
        'Another program is using this file — a sync client, a virus '
        'scanner, or an app that has it open — so it could not be replaced.',
    'saveFailedReadOnly':
        'This file or its folder is read-only, so it could not be written.',
    'saveFailedDiskFull':
        'There is not enough space where this file is saved.',
    'saveFailedLocationGone':
        'The place this file is saved in cannot be reached — the drive was '
        'removed, the network dropped, or the folder was deleted.',
    'saveFailedReplaceRefused':
        'This location (a cloud or Files provider) refused to replace the '
        'file.',
    'saveFailedEngineRead':
        'The graphics card did not give the drawing back, so the file was '
        'not changed.',
    'saveFailedEngineReadNoCopy':
        'A failed copy would need the same read, so none was made — save '
        'again before closing the program.',
    'saveFailedUnknown': 'An error occurred while writing the file.',
    'saveFailedCopyKept':
        'Your work so far is kept in a failed copy inside the app. The '
        'failed copy disappears when the program closes — to keep it, use '
        '“Back up failed copy…” and choose where.',
    'saveFailedNoCopy':
        'A failed copy could not be written either — use Save as to save '
        'somewhere else.',
    'saveFailedRetry':
        'Once the cause is gone, save again and it goes to the original '
        'file.',
    'saveFailedDetailsHeading': 'Details',
    'saveFailedCopyLineTemplate': 'Failed copy: {path}',
    'saveFailedErrorLineTemplate': 'Error: {error}',
    'failedCopyPickTitle': 'Which failed copy?',
    'failedCopyVanishOnClose':
        'Failed copies disappear when the program closes.',
    'failedCopyBackingUp': 'Backing up…',
    'closeProjectFailedCopyBody':
        'The work this project could not save is only in its failed copy '
        'inside the app, and the failed copy disappears when the program '
        'closes. Save tries the file again. To keep the work somewhere else, '
        'cancel, and use Save as or “Back up failed copy…” in the File menu.',
    'projectFileVanished':
        // 🚨The old wording ended 「…and saving would lose them」. That was a
        // PREDICTION, and it stopped being true on one of the two platforms
        // the moment the session started holding the file open: on POSIX an
        // `unlink` leaves our handle readable, a save reads every cel into
        // its temp file before it renames, so saving RESCUES those drawings.
        // On Windows the file can only vanish while nothing is held, and
        // there it does lose them. No sentence is true both ways — and the
        // app already reports the MEASURED answer after the save, by count,
        // in [saveCelsLostTemplate]. The prediction goes; the measurement
        // stays.
        "This project's file is no longer there — deleted or moved. Restore "
        'it now if it is still in a trash: the drawings already saved live '
        'only inside that file.',
    'unreadCelTitle': 'Could not read a drawing',
    'unreadCelHeading': 'Drawing not read',
    'unreadCelStillUnread': 'Still could not read it',
    'unreadCelLastSavedUnread': 'Could not read the last saved one either',
    'unreadCelFromHistoryFailed': 'Could not restore it from history',
    'unreadCelsOnTheCanvasTemplate': 'Drawing not read {count}',
    'changedCelsOnTheCanvasTemplate': 'Altered drawing {count}',
    'changedCelTitle': 'This drawing is not as it was saved',
    'changedCelHeading': 'Altered drawing',
    'changedCelWhy':
        'The data of this drawing inside the project file changed after it '
        'was saved — a failing disk, or a copy that went wrong. It is shown '
        'as it reads, so parts of it may differ from what was saved.',
    'changedCelAsItIs': 'Keep it as it is',
    'changedCelAsItIsTip':
        'Takes the drawing as it is shown. The next save writes it anew, and '
        'nothing more is said of it.',
    'changedCelResetTip':
        'Starts this drawing over, empty. The drawing shown now is lost, its '
        'undo history is cut, and Undo does not bring it back.',
    'changedCelCancelTip': 'Changes nothing. The notice stays.',
    'unreadCelFileGone':
        'The project file this drawing is kept in is no longer there — '
        'deleted or moved.',
    'unreadCelFileBusy':
        'The project file this drawing is kept in is there, but it does not '
        'read, even read again.',
    'unreadCelFileTorn':
        'The data of this drawing inside the project file is damaged — it '
        'does not read, even read again.',
    'unreadCelRoomGone':
        'The copy of this drawing the app had set aside in its own working '
        'folder while memory was full is no longer there.',
    'unreadCelRoomBusy':
        'The copy of this drawing the app had set aside in its own working '
        'folder while memory was full is there, but it does not read, even '
        'read again.',
    'unreadCelMovieGone':
        'This picture is a frame of a movie, and the movie file is gone — '
        'deleted or moved.',
    'unreadCelMovieUnread':
        'This picture is a frame of a movie this device cannot read. Opened '
        'in the media viewer, the movie says why.',
    'unreadCelReadAgain': 'Read again',
    'unreadCelReadAgainToDraw':
        'Nothing is lost. If it reads, this window closes and you draw on the '
        'drawing as it was; if not, the window stays.',
    'unreadCelReadAgainToExport':
        'Nothing is lost. If it reads, the export goes on with it; if not, '
        'the window stays.',
    'unreadCelReadAgainToCarryOn':
        'Nothing is lost. If it reads, this window closes and what you '
        'pressed carries on to the end; if not, the window stays.',
    'unreadCelCancelTakeTip':
        'Changes nothing: the clipboard, the drawings and the references '
        'stay as they are.',
    'unreadCelLastSaved': 'Load the last saved',
    'unreadCelLastSavedTip':
        'Puts this drawing as it was last saved in its place. What was done '
        'to it since that save is lost, and Undo does not bring it back.',
    'unreadCelNoLastSavedTip':
        'The project file holds no saved version of this drawing — it was '
        'never saved.',
    'unreadCelFromHistory': 'Restore from history',
    'unreadCelFromHistoryTip':
        'Puts this drawing back as the undo history last left it. The '
        'history stays as it is.',
    'unreadCelHistoryOnDiskTip':
        'The undo history keeps this drawing on disk, not in memory, so it '
        'cannot be restored from here.',
    'unreadCelNoHistoryTip':
        'The undo history holds no step of this drawing.',
    'unreadCelClearUndo': 'Clear undo history',
    'unreadCelClearUndoTip':
        'The drawing stays as it is now. Undo no longer goes back past here.',
    'unreadCelClearRedo': 'Clear redo history',
    'unreadCelClearRedoTip':
        'The drawing stays as it is now. What was undone cannot be redone.',
    'unreadCelReset': 'Reset',
    'unreadCelResetTip':
        'Starts this drawing over, empty. The drawing that does not read is '
        'lost, its undo history is cut, and Undo does not bring it back.',
    'unreadCelCancelTip':
        'Changes nothing. The drawing stays as it is and is read again the '
        'next time you draw on it.',
    'unreadCelLeaveOut': 'Export without it',
    'unreadCelLeaveOutTip':
        'The export goes on with this drawing left out of its files, and says '
        'what was left out when it ends. The project keeps the drawing.',
    'unreadCelSaveWithout': 'Save without it',
    'unreadCelSaveWithoutTip':
        'The rest is saved, and you are told what was left out. This '
        'drawing stays unsaved and is tried again at the next save; what '
        'the file last held of it stays.',
    'unreadCelReadAgainToSave':
        'Nothing is lost. If it reads, the save goes on with it; if not, '
        'the window stays.',
    'unreadCelCancelSaveTip':
        'Nothing is written. The file stays as it was, and the work stays '
        'unsaved.',
    'gpuRefusedNotice':
        'The graphics card could not complete an operation. What you just '
        'did may not have been applied. Save, then restart the program.',
    'gpuTooLargeNotice':
        'An effect or a drawing asks for more than this graphics card can '
        "draw at once, so it was not drawn. Lower the effect's value and it "
        'is drawn again.',
    'refusedFrameTitle': 'Could not draw a frame',
    'refusedFrameHeading': 'Frame not drawn',
    'refusedFrameWhy':
        'The graphics card could not draw this frame. It may be short of '
        'memory.',
    'refusedFrameDrawAgain': 'Draw again',
    'refusedFrameDrawAgainTip':
        'Nothing is lost. The frame is drawn again; if it cannot be, the '
        'warning stays.',
    'refusedFrameDrawAgainToExport':
        'Nothing is lost. If it can be drawn, the export goes on with it; if '
        'not, this window asks again.',
    'refusedFrameLeaveOutTip':
        'The export goes on without this frame, and says what was left out '
        'when it ends. In a film its place is an empty picture. The project '
        'stays as it is.',
    'gpuStartedAgainNotice':
        'The graphics card restarted. You can keep working. The stroke you '
        'were drawing may not have been applied.',
    'gpuWentUnsaid':
        'The cause could not be determined. Common causes are a graphics '
        'driver update, waking from sleep, or a driver error.',
    'gpuWentByMemory': 'Cause: the graphics memory ran out.',
    'gpuWentByThisApp':
        'Cause: most likely an operation this program sent that the '
        'graphics card could not complete.',
    'gpuWentByRemoval':
        'Cause: most likely a graphics driver update, or the graphics card '
        'being turned off or disconnected. This program did not cause it.',
    'gpuWentByReset':
        'Cause: the graphics card was reset after an invalid command. '
        'Whether it came from this program or another could not be '
        'determined.',
    'gpuWentByDriver': 'Cause: an error inside the graphics driver.',
    'screenWentTitle': 'The graphics device that draws the screen stopped.',
    'screenWentMessage':
        'The screen can no longer be drawn. Save and restart saves every '
        'open project, then starts the program again with the same '
        'projects.',
    'screenWentSaveAndRestart': 'Save and restart',
    'screenWentQuitWithoutSaving': 'Quit without saving',
    'screenWentNotSaved':
        'Some projects could not be saved, so the program was not '
        'restarted.',
    'screenWentStrokesLost':
        'Some of the last strokes could not be recovered. These projects '
        'were not saved to their files: they were kept aside, and the '
        'program will ask whether to open them when it starts again.',
    'screenWentNotStarted':
        'The program could not be restarted. Your projects are saved: close '
        'the program and start it again.',
    'uiScaleLabel': 'Interface scale',
    'colorModeLabel': 'Appearance',
    'colorModeDark': 'Dark',
    'colorModeLight': 'Light',
    'stripGroundLabel': 'Toolbar background',
    'blockFrameLinesLabel': 'Frame lines inside blocks',
    'unnamedMarkLabel': 'Mark of an unnamed block',
    'drawingCursorLabel': 'Cursor',
    'drawingCursorBrush': 'Brush',
    'drawingCursorPen': 'Pen',
    'drawingCursorCrosshair': 'Crosshair',
    'cursorHandLabel': 'Cursor hand',
    'cursorHandRight': 'Right-handed',
    'cursorHandLeft': 'Left-handed',
    'cameraLookLabel': 'Camera quality',
    'cameraLookSmooth': 'Best',
    'canvasScrollbarsLabel': 'Canvas scroll bars',
    'cameraLookFitted': 'Draft',
    'accent1Help': 'Selection, playhead, active toggles.',
    'sheetFormatTitle': 'Sheet format',
    'sheetFieldTitle': 'Title',
    'sheetFieldEpisode': 'Episode',
    'sheetFieldScene': 'Scene',
    'sheetFieldCut': 'Cut',
    'sheetFieldTime': 'Time',
    'sheetFieldName': 'Name',
    'sheetFieldSheet': 'Sheet',
    'workSettingsTitle': 'Work settings',
    'workSettingsStaff': 'Staff',
    'workLogo': 'Company logo',
    'workCover': 'Cover picture',
    'staffWorker': 'Artist',
    'namesUsed': 'Names in this project',
    'sheetVisibleBoxes': 'Visible boxes',
    'sheetStretchLineAction': 'Stretch line · ACTION',
    'sheetStretchLineCell': 'Stretch line · CELL',
    'sheetBookNamesShortened': 'Book names · repeats left out',
    'sheetStretchLineHelp':
        'Draw the line from the next comma down holds and × runs longer '
        'than N',
    'sheetStretchLineOn': 'On',
    'sheetStretchLineOff': 'Off',
    'sheetPaper': 'Sheet paper',
    'sheetFormsTitle': 'Company papers',
    'sheetFormsMine': 'My papers',
    'sheetFormImport': 'Load a paper…',
    'sheetFormExport': 'Export…',
    'sheetFormBroughtTemplate': 'Added the paper "{name}".',
    'sheetFormFitTitle': 'Fit the paper',
    'sheetFieldNone': 'None',
    'sheetFormHeaderGroup': 'Header',
    'sheetFormBoxWidth': 'Width',
    'sheetFormBoxAdd': 'Add a box',
    'sheetFormBoxRemove': 'Remove the box',
    'sheetFormNumber.infoLeft': 'Left',
    'sheetFormNumber.infoTop': 'Top',
    'sheetFormNumber.infoTitle': 'Title row',
    'sheetFormNumber.infoBody': 'Box height',
    'sheetFormMemoGroup': 'Memo',
    'sheetFormLogoGroup': 'Logo',
    'sheetFormNumber.memoLeft': 'Left',
    'sheetFormNumber.memoTop': 'Top',
    'sheetFormNumber.memoWidth': 'Width',
    'sheetFormNumber.memoHeight': 'Height',
    'sheetFormNumber.logoLeft': 'Left',
    'sheetFormNumber.logoTop': 'Top',
    'sheetFormNumber.logoWidth': 'Width',
    'sheetFormNumber.logoHeight': 'Height',
    'sheetFormSampleName': 'Name',
    'sheetFormSampleDialogue': 'Line',
    'sheetFormSampleMemo': 'Memo',
    'sheetFormRefit': 'Fit again…',
    'sheetFormPaperSize': 'Paper',
    'sheetFormBodies': 'Blocks',
    'sheetFormBodyGroup': 'Body block',
    'sheetFormColumnsGroup': 'Columns',
    'sheetFormRowsGroup': 'Rows',
    'sheetFormNumber.left': 'Left',
    'sheetFormNumber.top': 'Top',
    'sheetFormNumber.height': 'Height',
    'sheetFormNumber.gap': 'Between blocks',
    'sheetFormNumber.actions': 'ACTION columns',
    'sheetFormNumber.actionWidth': 'ACTION width',
    'sheetFormNumber.frameNumberWidth': 'Number width',
    'sheetFormNumber.dialogueWidth': 'Dialogue width',
    'sheetFormNumber.cells': 'CELL columns',
    'sheetFormNumber.cellWidth': 'CELL width',
    'sheetFormNumber.cameras': 'Camera columns',
    'sheetFormNumber.cameraWidth': 'Camera width',
    'sheetFormNumber.head': 'Head',
    'sheetFormNumber.row': 'Row height',
    'sheetFormNumber.second': '1 second',
    'xdtsViewerRateRefused':
        'The XDTS Viewer counts 24 frames a second — 24 fps projects only',
    'sheetRowsLeftOff': '{n} rows do not fit on the paper',
    'sheetSixSecondsFull': 'A 6 sec block holds {most} columns — this cut '
        'has {n}',
    'sheetThreeSeconds': 'Anicel 3 sec',
    'sheetSixSeconds': 'Anicel 6 sec',
    'sheetBrushAllow': 'Allow Brush',
    'conteCoverPage': 'Cover',
    'conteBlankPage': 'Blank page',
    'conteAddPanel': 'Add panel',
    'contePanelLength': 'Panel length',
    'conteFormatTitle': 'Conte sheet format',
    'conteFrontIn': 'Included',
    'conteFrontOut': 'Left out',
    'conteForm': 'Form',
    'conteFormAnalog': 'Analog',
    'conteFormDigital': 'Digital',
    'conteOutline': 'Black frame round pictures',
    'conteOutlineOn': 'On',
    'conteOutlineOff': 'Off',
    'conteFixedText': 'Fixed text',
    'conteCameraRoom': 'Camera moves',
    'conteWordsSize': 'Action and dialogue size',
    'conteFont': 'Font',
    'contePdfFontLeftOut':
        "Its maker keeps this font out of documents, so the PDF prints the app's font.",
    'conteCameraRoomGrows': 'Grow the cell',
    'conteCameraRoomInCell': 'Keep in the cell',
    'conteCameraRoomAsSheet': 'As the format',
    'conteCameraRoomAll': 'Overall settings',
    'conteCameraRoomCurrentCutTemplate': 'Current cut ({name})',
    'conteCameraRoomSelectedCutsTemplate': 'Selected cuts ({count})',
    'envelopeFormatTitle': 'Envelope format',
    'envelopeForm': 'Form',
    'sheetModeNotation': 'Notation Sheet (repeat/hold words)',
    'sheetModeData': 'Data Sheet (as exported)',
    'instructionsTitle': 'Instructions',
    'instructionEditTooltip': 'Edit instruction',
    'instructionDeleteTooltip': 'Delete instruction',
    'instructionAddButton': 'New instruction',
    'instructionDefTitle': 'Instruction',
    'instructionDefNameLabel': 'Name (FI, PAN, …)',
    'instructionDefNameEmpty': 'Instruction name cannot be empty.',
    'instructionEventEditTitle': 'Edit instruction',
    'instructionEventAddTitle': 'New instruction',
    'instructionMarkLabel': 'Instruction (mark)',
    'instructionStrengthLabel': 'Strength',
    'instructionStrengthWeak': 'Weak',
    'instructionStrengthMedium': 'Medium',
    'instructionStrengthStrong': 'Strong',
    'instructionMarkNone': '(None)',
    'instructionNameLabel': 'Name (blank = instruction name)',
    'instructionStartLabel': 'Start name (A)',
    'instructionEndLabel': 'End name (B)',
    'instructionEditSetButton': 'Edit instructions',
    'instructionEditorIcon': 'Icon',
    'instructionEditorColor': 'Color',
    'instructionEditorMark': 'Mark',
    'gpuPreferenceLabel': 'GPU',
    'gpuInUseLabel': 'GPU in use',
    'gpuPreferenceHelp':
        'Which kind of GPU Anicel asks Windows for when it starts, on a '
        'computer with more than one.',
    'gpuPreferenceAuto': 'Automatic',
    'gpuPreferenceLowPower': 'Power saving',
    'gpuPreferenceHighPerformance': 'High performance',
    'gpuPreferenceNextLaunch': 'Takes effect the next time Anicel starts.',
    'gpuPreferenceNotOnMacOS': 'On macOS, Anicel cannot pick its GPU.',
    'gpuPreferenceDriverPicks': 'On Linux, the graphics driver picks the GPU.',
    'gpuPreferenceOneGpu': 'This device has one GPU.',
    // 🗣️F-597 (유저 2026-11-16): 「정확히 뭐가 대상인지 … 확실하게 명명」 — the
    // name says what it limits, the FX plugins installed (GpuFxPlugin; the
    // built-in fx take none of it), and each step says its level before its
    // number. ↩️「Plugin limit per run」 over bare counts (b30554585).
    'fxPluginShareLabel': 'External FX plugin work limit',
    'fxPluginShareHelp':
        'How much work an installed FX plugin may do for one pixel. A drawing that reaches it is cut and shown as failed.',
    'fxPluginShareTenThousand': 'Very low (10K)',
    'fxPluginShareHundredThousand': 'Low (100K)',
    'fxPluginShareMillion': 'Normal (1M)',
    'fxPluginShareTenMillion': 'High (10M)',
    'fxPluginShareHundredMillion': 'Very high (100M)',
    'fxPluginShareUncut': 'Never cut',
    'systemStatusHelp':
        'Which implementation each subsystem is running right now. Fallback paths keep the app working but usually run slower — the names are searchable if you want the details.',
    'systemLastRunStopped': 'Last run stopped during: {what}',
    'cutCommands': 'Cut commands',
    'cutEndLine': 'Cut length',
    'cutOwnSetting': 'Cut settings',
    'mediaActions': 'Media actions',
    'mediaPoolEmpty': 'No media',
    'mediaRename': 'Rename media',
    'mediaPlace': 'Place',
    'mediaRelink': 'Relink',
    'mediaReadAgain': 'Refresh from file',
    'mediaMissingCount': '{n} media files not found',
    'mediaFindInFolder': 'Find in folder',
    'mediaRelinkFound': 'Found {m} of {n}. Relink them?',
    'mediaRelinkScanning': 'Reading that folder…',
    'mediaRemove': 'Delete media',
    'mediaNewFolder': 'New folder',
    'mediaSortByName': 'Sort by name',
    'mediaRenameFolder': 'Rename folder',
    'mediaDeleteFolder': 'Delete folder',
    'mediaFolderUp': 'Up one level',
    'mediaRegisterInProject': 'Keep inside the project file',
    'mediaExportOriginal': 'As it is',
    'mediaExportWavNoAudio': 'This asset has no audio to export.',
    'mediaExportWavUnread':
        'The sound could not be read, so no file was written.',
    'mediaCarriedState': 'In the project',
    'mediaReferencedState': 'Linked',
    'mediaViewPresets': 'Preset view',
    'mediaViewIcons': 'Icon view',
    'mediaViewList': 'List view',
    'mediaLength': 'Duration',
    'mediaVideoFacts': 'Video',
    'mediaAudioFacts': 'Audio',
    'mediaKindOfLayer': 'Kind',
    'mediaSyncLayerName': 'Layer name',
    'mediaStart': 'Start',
    'mediaEnd': 'End',
    'mediaPagesTemplate': '{n} pp.',
    'drawnPointsTemplate': '{n} points',
    'mediaPresetMenu': 'Placement preset',
    'mediaPresetSpan': 'Start · End',
    'mediaPresetTitleTemplate': 'Placement preset — {name}',
    'mediaSync': 'Sync to preset',
    'mediaSyncTitleTemplate': 'Sync — {name}',
    'mediaSyncFields': 'Fields to match — preset value',
    'mediaSyncPlacesTemplate': 'Places to match — {parting} of {total} in use differ',
    'mediaSyncSame': 'Same',
    'mediaSyncApplyTemplate': 'Apply ({n})',
    'mediaSyncApplyAll': 'Apply to all',
    'mediaSyncApplyAllTemplate': 'Apply to all ({n})',
    'mediaMono': 'Mono',
    'mediaStereo': 'Stereo',
    'mediaChannelsTemplate': '{n} ch',
    'projectLegacyAssetsFolder':
        'This project still has a {name} folder beside it. Nothing writes '
        'there any more — save once and its media moves inside the project '
        'file, and then the folder can go.',
    'mediaRemoveInUse':
        'It is in use. Delete it anyway? The layers and frames placed from '
        'it will be deleted.',
    'mediaUsesHeading': 'Where it is used',
    'mediaOpenInViewer': 'Open in Viewer',
    'mediaOpenInSubViewer': 'Open in Sub Viewer',
    'mediaViewerEmpty': 'Nothing to view yet',
    'mediaViewerOpenFile': 'Open File',
    'mediaViewerCloseFile': 'Close File',
    'mediaViewerLoadFailed': 'Could not read this file.',
    'mediaViewerCutTooLarge':
        'Too large to cut at full size within the memory allowance.',
    'mediaViewerCannotDisplay': 'This media kind has no viewer yet.',
    'mediaViewerNoPdfRenderer':
        'No PDF renderer in this build — PDF pages cannot be shown.',
    'mediaViewerNoVideoDecoder':
        'No video decoder in this build — movies cannot be shown.',
    'mediaViewerNoCodecTemplate':
        'This movie is {codec}, which nothing on this device can read. '
        'Converted to an H.264 MP4 (4:2:0, 8-bit), it opens.',
    'mediaViewerHevcExtension':
        'Installing “HEVC Video Extensions” from the Microsoft Store opens it '
        'too.',
    'mediaViewerNoAudioDecoder':
        'This sound could not be read — no waveform to show.',
    'unsupportedFileTitle': 'Unsupported file',
    'unsupportedFileMessageTemplate':
        'Unsupported files were detected. Usable formats: {kinds}.',
    'mediaViewerSwap': 'Swap with the other viewer',
    'mediaViewerRegisterAsset': 'Add to Media',
    'panelMediaViewer': 'Viewer',
    'panelMediaViewerSub': 'Sub Viewer',
    'panelCanvas': 'Canvas',
    'panelColor': 'Colour',
    'colorViewWheel': 'Wheel',
    'colorViewSquare': 'Square',
    'colorViewRgb': 'RGB bars',
    'colorViewHsv': 'HSV bars',
    'transportIn': 'In',
    'transportOut': 'Out',
    'transportToStart': 'To start',
    'transportToEnd': 'To end',
    'transportLoop': 'Loop',
    'transportOnce': 'Play once',
    'transportPrevFrame': 'Previous frame',
    'transportNextFrame': 'Next frame',
    'colorRecent': 'Recent',
    'colorBackgroundSwap': 'Background colour (tap to swap)',
    'paletteViewCompact': 'Compact view',
    'paletteViewCards': 'Card view',
    'paletteNew': 'New palette',
    'paletteNumberedTemplate': 'Palette {n}',
    'paletteMakeDefault': 'Make default',
    'paletteDuplicate': 'Duplicate',
    'paletteExport': 'Export',
    'paletteBroughtTemplate': 'Added the palette "{name}".',
    'paletteDeleteTitle': 'Delete palette',
    'paletteDeleteTemplate': 'Delete the palette "{name}"?',
    'paletteRemoveCurrent': 'Remove the current colour',
    'paletteLock': 'Lock the palette',
    'paletteMore': 'More',
    'penPressureTitle': 'Pen pressure',
    'brushDynamicsTitle': 'Response',
    'curveSourcePressure': 'Pressure',
    'curveSourceTilt': 'Tilt',
    'curveSourceSpeed': 'Speed',
    'curveSourceRandom': 'Random',
    'curveMinimum': 'Min',
    'curveMaximum': 'Max',
    'curveTiltFlat': 'Flat',
    'curveTiltUpright': 'Upright',
    'onionCurrentDrawing': 'Current drawing',
    'audioLevelMeter': 'audio level meter',
    'panelColorPalette': 'Palette',
    'panelMedia': 'Media',
    'panelOnionSkin': 'Onion skin',
    'panelStopwatch': 'Stopwatch',
    'panelShiage': 'Shiage',
    'shiageView': 'View',
    'shiageOneColour': 'Drawing in one colour',
    'shiageOneColourSwatch': 'Shown in',
    'shiagePaper': 'Paper colour',
    'shiagePaperSwatch': 'Paper in',
    'shiageCheck': 'Check',
    'shiageSemiTransparent': 'Semi-transparent pixels',
    'shiageTraceColours': 'Trace colours left',
    'shiageColours': 'Colours used',
    'shiageGaps': 'Mark gaps',
    'shiageGapThickness': 'Gap thickness',
    'shiageFaintColours': 'Semi-transparent colours: {n}',
    'panelEffects': 'Effects',
    'panelLayers': 'Layers',
    'layersViewAll': 'Show every cel',
    'layersViewNow': 'Show the current cel',
    'layersOrderDown': 'Top to bottom',
    'layersOrderUp': 'Bottom to top',
    'layersPicturesNone': 'No thumbnails',
    'layersPicturesMedium': 'Medium thumbnails',
    'layersPicturesLarge': 'Large thumbnails',
    'railCollapseCels': 'Fold cels',
    'railExpandCels': 'Unfold cels',
    'stopwatchStart': 'Start',
    'stopwatchStop': 'Stop',
    'stopwatchLap': 'Lap',
    'stopwatchReset': 'Reset',
    'stopwatchApply': 'Apply to the block',
    'stopwatchTimecode': 'Timecode',
    'panelToolSize': 'Tool size',
    'toolSizeAlreadyThere': 'That size is already there.',
    'panelStoryboard': 'Conte',
    'panelTimeline': 'Timeline',
    'timelines': 'Timelines',
    'cuts': 'Cuts',
    'timelineNumberedTemplate': 'Timeline {n}',
    'timelineNew': 'New timeline',
    'timelineRename': 'Rename timeline',
    'timelineDuplicate': 'Duplicate timeline',
    'timelineDelete': 'Delete timeline',
    'panelTimesheet': 'Timesheet',
    'panelConte': 'Conte Sheet',
    'panelEnvelope': 'Cut envelope',
    'commonRegister': 'Register',
    'commonNameField': 'Name',
    'copyNameTemplate': '{name} copy',
    'tipRegisterTitle': 'Register as Tip',
    'panelToolLibrary': 'Tool library',
    'panelCollapseRegion': 'Collapse',
    'panelNewGroup': 'New panel group',
    'panelRegionWidth': 'Region width',
    'panelExpandRegion': 'Expand',
    'panelToolSettings': 'Tool settings',
    'panelTools': 'Tools',
    'onionBeforeTint': 'Before tint',
    'onionAfterTint': 'After tint',
    'onionGhostColorHelp': 'How the ghosts are colored',
    'onionPegCountHelp': 'What one peg counts',
    'onionPlacementHelp': 'Where the ghosts lie',
    'onionStepBlocks': 'Blocks',
    'onionStepBlocksDrawings': 'Blocks (drawings)',
    'onionStepFrames': 'Frames',
    'onionModeColors': 'Colors',
    'onionModeImages': 'Images',
    'onionPlacementOnTop': 'On top',
    'onionPlacementInPlace': 'In place',
    'onionPegBeforeTemplate': '{n} back',
    'onionPegAfterTemplate': '{n} ahead',
    'shortcutTitle': 'Keyboard shortcuts',
    'shortcutResetPreset': 'Reset preset',
    'shortcutResetPresetTemplate':
        'Reset the keys of the preset "{name}"? What you changed in it '
        'will be lost.',
    'shortcutFileImportedTemplate':
        '{taken} shortcuts brought into the new preset "{preset}" '
        '({skipped} with nothing to go on here).',
    'shortcutPresets': 'Presets',
    'shortcutPresetNew': 'New preset',
    'shortcutPresetNameEmpty': 'Preset name cannot be empty.',
    'shortcutPresetDelete': 'Delete preset',
    'shortcutPresetRename': 'Rename preset',
    'shortcutPresetDuplicate': 'Duplicate preset',
    'shortcutPresetExport': 'Export preset',
    'shortcutPresetBroughtTemplate': 'Added the shortcut preset "{name}".',
    'shortcutPresetDeleteTemplate': 'Delete the preset "{name}"?',
    'shortcutFileUnreadableTemplate':
        '{name}: no shortcuts could be read out of this file.',
    'shortcutResetToDefault': 'Reset to default',
    'shortcutUnassign': 'Remove shortcut',
    'shortcutRecordNew': 'Record new shortcut',
    'shortcutRecordOver': 'Change this shortcut',
    'shortcutTouch': 'Touch shortcut',
    'shortcutSearch': 'Search actions',
    'shortcutSearchByKey': 'Search shortcuts',
    'shortcutSearchByKeyClear': 'Clear shortcut search',
    'shortcutBoardKorean': 'Korean',
    'shortcutFilterClear': 'Clear filter',
    'shortcutFoundTemplate': '{what} — {n} found',
    'shortcutSoughtKeyTemplate': 'Key {key}',
    'shortcutConflictBanner':
        'Some actions share the same key — the highlighted bindings collide.',
    'shortcutClashKeepTemplate': 'Keep {key} on {name} only — off {others}',
    'shortcutRecordingHint': 'Press keys… (Esc cancels)',
    'playbackMode': 'Playback mode',
    'playbackModeSkipFrames': 'Skip frames',
    'playbackModeEveryPicture': 'Every frame',
    'playbackModeRenderFirst': 'Render first',
    'playbackDroppedCount': '{n} dropped',
    'playbackDroppedCountOne': '{n} dropped',
    'playbackSilentCount': '{n} silent',
    'playbackSilentCountOne': '{n} silent',
    'playbackOutputRefused': 'No sound — the output would not open.',
    'soundCannotPlay.missing': 'Cannot play — the file is not there.',
    'soundCannotPlay.notReadYet':
        'Cannot play yet — the file could not be read (a cloud copy may still be coming down).',
    'soundCannotPlay.format': 'Cannot play — no decoder reads this format.',
    'soundCannotPlay.conform':
        'Cannot play — converting it for playback failed.',
    'soundCannotPlay.deviceRate':
        "Cannot play — it could not be brought to the output's sample rate.",
    'playbackStop': 'Stop',
    'sheetPreviousPage': 'Previous page',
    'sheetNextPage': 'Next page',
    'sheetPageDrag': 'Page (drag)',
    'autosaveTitle': 'Autosave',
    'autosaveEvery': 'Every',
    'autosaveSectionHelp':
        'Saves the project every so often, so a crash or a flat battery costs at most that much work.',
    'autosaveSwitchHelp':
        'Off means the project only changes when you save it, and a crash costs everything since.',
    'appContainerTitle': 'App container',
    'appContainerHelp':
        'What the app keeps outside your project files: settings and brush tips, media and audio an import brought in that no save has absorbed yet, and a diagnostics log.',
    'commonMinutesShort': ' min',
    'exExport': 'Export',
    'exAddToQueue': 'Add to queue',
    'exImage': 'Image',
    'exVideo': 'Video',
    'exCels': 'Cels',
    'exSimpleCels': 'Simple Cels',
    'exAeScript': 'AE Script',
    'exFormat': 'Format',
    'exOptions': 'Options',
    'exNaming': 'Naming',
    'exScope': 'Scope',
    'exQuality': 'Quality',
    'exCodec': 'Codec',
    'exBitrate': 'Bitrate',
    'exChannels': 'Channels',
    'exCompression': 'Compression',
    'exAlpha': 'Alpha',
    'exAlphaStraight': 'Straight',
    'exAlphaPremultiplied': 'Premultiplied',
    'exWebpLossless': 'Lossless',
    'exWebpLossy': 'Lossy',
    'exAudio': 'Audio',
    'exHandOverDeclined': 'Not handed over — the outputs were let go.',
    'exHandOverPending': 'The outputs have not been handed over yet.',
    'exHandOverPickAgain': 'Pick again',
    'exHandOverDiscard': 'Discard',
    'exSavePreset': 'Save preset',
    'exPresetNameEmpty': 'Preset name cannot be empty.',
    'exBaseName': 'Base name',
    'exSuffix': 'Suffix',
    'exSuffixLabel': 'Process label',
    'exSuffixTip':
        'What the file name ends in. By the process label, each correction has '
        'its own letters and a material none. e.g. A1e.png, A1.png',
    'exPrefix': 'Prefix',
    'exLayDirection': 'Lay direction on this drawing',
    'exLayGuides': 'Guides',
    'exCelFormat': 'Cel format',
    'exTimesheetFormat': 'Timesheet format',
    'exEnvelopeFormat': 'Cut envelope format',
    'exVideoFormat': 'Video format',
    'exWrittenCount': '{n} files',
    'exWrittenCountOne': '{n} file',
    'noticeExportNoPicture': 'No row that is on holds a picture for this cel',
    'noticeExportNotPlaced': 'This drawing is not on the timeline',
    'noticeExportSameName':
        'A row of the same name already exports this picture',
    'exShare': 'Share',
    'noticeShareDidNotOpen': 'The share window did not open',
    'noticeShareTooMany': 'Too many files for the share window to take at once',
    'exDigits': 'Digits',
    'exApplyLayerFx': 'Layer FX',
    'exMuxSeMix': 'Mux the SE mix into the video',
    'exXdtsInk': 'Ink output',
    'exTdtsNewFile': 'New file',
    'exTdtsAsTab': 'Tab in an existing file',
    'exTabTakenTitle': 'A tab of that name is there',
    'exTabTakenBody':
        'The file picked already has a tab called "{tab}". Replace it, or add another?',
    'exTabAddAnother': 'Add another',
    'xdtsViewerSheetTemplate': 'XDTS Viewer {paper} {seconds} sec',
    'exLabel': 'Label',
    'exApply': 'Apply',
    'exKinds': 'Kinds to export',
    'exLayerFilter': 'Layers',
    'exSelBase': 'Base',
    'exCelsLayersOut': 'Layers to export',
    'exSelAttach': 'Attach',
    'exSelSheet': 'Sheet only',
    'exSelDirection': 'Direction',
    'exSelCustom': 'Custom',
    'exPaperLabel': 'Paper',
    'exTakeLatest': 'Latest',
    'exFolders': 'Folders',
    'exNameParts': 'Name',
    'exFoldersTip':
        'Makes a folder for each chosen name and writes into it, nested '
        'project › cut › layer. e.g. Project/Cut/A/A1.png',
    'exNamePartsTip':
        'Puts the chosen names in the file name: project_cut_, then the '
        'layer name against the cel number. e.g. Project_Cut_A1.png',
    'exCutFolderHeld': 'A project-wide export makes a folder for every cut.',
    'exTarget': 'Target',
    'exLayer': 'Layer',
    'exCelCount': '{n} cels',
    'exCelCountOne': '{n} cel',
    'exUnnamedCels': '{n} cels have no name and are not exported',
    'exUnnamedCelsOne': '{n} cel has no name and is not exported',
    'exProject': 'Project',
    'exCut': 'Cut',
    'exWhite': 'White',
    'exBlack': 'Black',
    'exBackground': 'BG',
    'exOnScreen': 'On screen',
    'exStratumPaper': 'Paper',
    'exStratumForm': 'Form',
    'exStratumContent': 'Text',
    'exStratumPicture': 'Pictures',
    'exStratumInk': 'Ink',
    'exLeftOutOfTheFile': 'Not everything could be kept in the file.',
    'exNoCels': '(no cels)',
    'exNoCuts': '(no cuts)',
    'exPresets': 'Presets',
    'exQueue': 'Queue',
    'exSize': 'Size',
    'exCelSize': 'Cel size',
    'exCutSize': 'Cut size',
    'exRealSheet': 'Real sheet',
    'imNotTvpp': 'This file cannot be read as a TVPaint project.',
    'imNotClip': 'This file cannot be read as a CLIP STUDIO PAINT file.',
    'imLeftBehind': 'Not everything came in as it was.',
    'imWarningCount': '{n} warnings',
    'imWarningCountOne': '{n} warning',
    'imFileUnreadable':
        'The file could not be read — if it is in the cloud, try again in a '
        'moment.',
    'imNotFoundTemplate': 'Not found: {path}',

    'exFrameCount': '{n} frames',
    'exFrameCountOne': '{n} frame',
    'exPageCount': '{n} pages',
    'exPageCountOne': '{n} page',
    'exFileCount': '{n} files',
    'exFileCountOne': '{n} file',
    'exJobCount': '{n} jobs',
    'exJobCountOne': '{n} job',
    'exContePageCount': '{n} conte pages',
    'exContePageCountOne': '{n} conte page',
    'exCancelledAfterTemplate': 'Export cancelled after {count}.',
    'exCancelledVideoTemplate':
        'Export cancelled after {count} (partial video kept).',
    'exCancelled': 'Export cancelled.',
    'exDoneTemplate': 'Exported {count}.',
    'exDoneSkippedTemplate': 'Exported {count} ({skipped} empty skipped).',
    'exDoneFileTemplate': 'Exported {name}.',
    'exDoneVideoTemplate': 'Exported video ({count}).',
    'exDoneConteDocumentTemplate': 'Exported {name} ({count}).',
    'exNothingInFrame': 'Nothing to export (empty frame).',
    'exFailedTemplate': 'Export failed: {error}',
    'exQueueRestTemplate': 'Queue: {count} done{failed}{rest}.',
    'exQueueFailedTemplate': ', {n} failed',
    'exQueueRestKept': ', rest kept',
    'exFileLabel': 'File',
    'exOrderAsksFirst': 'Asks where first, then exports',
    'exOrderAsksAfter': 'Exports first, then asks where',
    'exOrderAsksFirstOffDrive':
        'Asks where first, then exports · Google Drive cannot be chosen',
    'exSeMuxedTemplate': 'SE muxed · {codec}',
    'exVectorPdf': 'Vector PDF',
    'exFxOn': 'FX on',
    'exFxOff': 'FX off',
    'exFxBasic': 'Basic FX only',
    'exFxBasicOnly': 'Basic only',
    'exTabSequence': 'Sequence',
    'exSizeCamera': 'Camera',
    'exSizeCanvas': 'Canvas',
    'exPageImage': 'Page image',
    'exSaveCurrent': '+ Save current',
    'exRenderQueue': 'Render queue',
    'exRenderAll': 'Render All',
    'exJobQueued': 'Queued',
    'exJobDone': 'Done',
    'exJobFailed': 'Failed',
    'exJobCancelled': 'Cancelled',
    'exJobTemplate': 'Job {id} · {tab}',
    'exIncludeAll': 'All',
    'exCutsIncludedTemplate': '{n} / {total} cuts',
    'exNeedsFfmpeg': 'Needs FFmpeg on PATH on this machine.',
    'exCheckingEncoders': 'Checking this machine’s encoders…',
    'exNotInThisBuild': 'Not available in this build yet.',
    'exBitrateAuto': 'Auto',
    'exGifPalette': 'Palette',
    'exGifColors': 'Colors',
    'exGifDither': 'Dither',
    'exGifLoop': 'Loop',
    'exGifOctree': 'Octree',
    'exGifNeural': 'Neural',
    'exGifBlackWhite': 'Black & white',
    'exGifForever': 'Forever',
    'exGifPlays': '{n}×',
    'exGifPlaysOne': '{n}×',
    'exCanvasTemplate': 'Canvas {size}',
    'exCanvasPerCut': 'Canvas (per cut)',
    'imImport': 'Import',
    'imKeepSuffix': 'Remember the suffix',
    'imKeepSuffixOfTemplate': 'Remember the suffix "{letters}"',
    'imSuffixIsTemplate': 'Suffix "{letters}" = {correction}',
    'imSelectAll': 'Select all',
    'imFile': 'File',
    'imInto': 'Into',
    'imFit': 'Fit',
    'imModified': 'Modified',
    'imSize': 'Size',
    'imResolution': 'Resolution',
    'imExcluded': 'Excluded',
    'imPlaceTitleTemplate': 'Place — {name}',
    'imModeKeep': 'Keep',
    'imModeReference': 'Link',
    'imBake': 'Rasterize',
    'imOptions': 'Options',
    'imBundle': 'Bundle',
    'imEmptyBundle': 'Empty bundle',
    'imBundleCountTemplate': '{n} bundles',
    'imBundleRows': '{n} rows',
    'imBundleRowsOne': '{n} row',
    'imBundleNumber': 'Number',
    'imLetOutOfBundle': 'Unbundle',
    'imIntoThatCutTemplate': 'Existing cut {name}',
    'imIntoOneOfThoseCutsTemplate': 'Existing {place} of {count}: cut {name}',
    'imIntoNewCutTemplate': 'New cut {name}',
    'imIntoCutsNewFolder': 'New folder in the current cut',
    'imIntoMediaNewFolder': 'New media folder',
    'imFolderHasNoFileTemplate': '{name}: no files directly in this folder.',
    'imPictureAndSound': 'Picture + sound',
    'imPictureOnly': 'Picture only',
    'imSoundOnly': 'Sound only',
    'imRunSpanTemplate': '{first}–{last} ({n})',
    'imRateTitleTemplate': 'Movie {movie} · project {project}',
    'imRateBody':
        'The movie and the project run at slightly different speeds. '
        'Which should match?',
    'imRateKeepTemplate': 'Keep {project}',
    'imRateKeepTipTemplate':
        'Picture and sound stay together, and drift from the movie\'s '
        'frames by one frame every {seconds} seconds or so.',
    'imRateFitMovieTemplate': 'Fit the movie to {project}',
    'imRateFitSoundTemplate': 'Fit the sound to {project}',
    'imRateFitTipPictureAndSound':
        'Carries the movie\'s picture and sound rewritten at the '
        'project\'s speed (0.1% apart) — frame for frame with the movie.',
    'imRateFitTipPicture':
        'Carries the movie\'s picture rewritten at the project\'s speed '
        '(0.1% apart) — frame for frame with the movie.',
    'imRateFitTipSound':
        'Carries the movie\'s sound rewritten at the project\'s speed '
        '(0.1% apart) — frame for frame with the movie.',
    'imRateTakeTemplate': 'Set the project to {movie}',
    'imRateTakeTipTemplate':
        'Changes the project to {movie}. The sound keeps its timing.',
    'commonOn': 'On',
    'commonOff': 'Off',
    'imFitOriginal': 'Original size',
    'imFitContain': 'Fit, keep ratio',
    'imFitStretch': 'Stretch, ignore ratio',
    'imIntoNewLayer': 'New layer',
    'imIntoSeRow': 'SE row',
    'imIntoBlankCels': 'Blank cels',
    'imIntoRowCellTemplate': '{row} · frame {frame}',
    'imIntoNewCut': 'New cut',
    'imIntoNewProject': 'New project',
    'imPsdMerge': 'Merge layers',
    'imPsdExpand': 'Keep layers',
    'imNoSource': 'No source selected',
    'imOnlyPicked': 'Picked files only',
    'imWithTheirRuns': 'With their runs',
    'imAddFiles': 'Add files',
    'imAddFolder': 'Add folder',
    'imFileCountTemplate': '{n} files',
    'imStatusImporting': 'Importing…',
    'imStatusNothing': 'Nothing imported.',
    'imStepRecoding': 'Re-encoding the trimmed movie…',
    'imStepWritingSpan': 'Writing the trimmed span to a file…',
    'imStepReading': 'Reading the file…',
    'imStepCarrying': 'Keeping the file inside the project…',
    'imStepRasterizing': 'Rasterizing into cels…',
    'imUnreadableTemplate': '{name}: could not read the file.',
    'imLacksPictureTemplate': '{name}: the file has no picture {number}.',
    'imPagesFailedTemplate':
        '{name}: {n} page(s) failed to render — their cels stay empty.',
    'imFramesFailedTemplate':
        '{name}: {n} frame(s) failed to decode — their cels stay empty.',
    'imNoPdfRendererTemplate': '{name}: no PDF renderer in this build.',
    'imCouldNotImportTemplate': '{name}: could not be imported.',
    'imPsdNoLayersTemplate':
        '{name}: no layers to expand — import it merged instead.',
    'imKeepExplain':
        'The project file holds these, compressed; the originals are left alone.',
    'imReferenceExplain':
        'The files stay where they are and the project points at them.',
    'imLinkNeedsAPath':
        'This file came in as a copy, with no folder path, so it cannot be linked — pick it from the device\'s storage.',
    'mpFileMissing': 'File missing — relink it',
    'mpInUseOnTimeline': 'In use on the timeline',
    'mpNameEmpty': 'Media name cannot be empty.',
    'exCameraTemplate': 'Camera {size}',
    'toolBrush': 'Brush',
    'toolEraser': 'Eraser',
    'toolEyedropper': 'Eyedropper',
    'toolFill': 'Fill',
    'toolText': 'Text',
    'toolShape': 'Shape',
    'textToolSelectedText': 'Selected text',
    'textToolDeleteText': 'Delete text',
    'textToolLetters': 'Letters',
    'textToolBox': 'Box',
    'textToolFont': 'Font',
    'textToolSize': 'Size',
    'textToolTracking': 'Tracking',
    'textToolBold': 'Bold',
    'textToolItalic': 'Italic',
    'textToolUnderline': 'Underline',
    'textToolStrikethrough': 'Strikethrough',
    'textToolColor': 'Color',
    'textToolOutline': 'Outline',
    'textToolOutlineWidth': 'Outline width',
    'textToolAlign': 'Align',
    'textToolAlignLeft': 'Left',
    'textToolAlignCenter': 'Center',
    'textToolAlignRight': 'Right',
    'textToolCentreAcross': 'Center horizontally',
    'textToolCentreDown': 'Center vertically',
    'textToolBoxWidth': 'Box width',
    'textToolWidthAuto': 'Auto',
    'textToolWidthFixed': 'Fixed',
    'textToolLineHeight': 'Line spacing',
    'textToolLetterWidth': 'Horizontal scale',
    'textToolSkew': 'Skew',
    'textToolBackground': 'Background',
    'textToolIntoDrawing': 'Rasterize',
    'textToolWriting': 'Direction',
    'textToolWritingLines': 'Horizontal',
    'textToolWritingColumns': 'Vertical',
    'textToolAlignTop': 'Top',
    'textToolAlignBottom': 'Bottom',
    'textToolFontImport': 'Import a font file',
    'textToolFontDelete': 'Delete font',
    'textToolFontsOfProject': 'Fonts in this project',
    'textToolFontsOfDevice': 'Fonts on this device',
    'textToolFontTakeOut': 'Take out of the project',
    'textToolFontStaysOnThisDevice':
        'This font may not be put inside a document that is edited, so it '
        'changes when opened on another device.',
    'textToolFontNotOnThisDevice':
        'This font is not on this device, so it shows in another.',
    'textToolFontUnreadable': 'That file could not be read as a font.',
    'textToolFontIsTheApps': "That font is already one of the app's own.",
    'textToolFontNotKept': 'That font could not be saved.',
    'toolSelect': 'Select',
    'toolTransform': 'Transform',
    'toolShapeFill': 'Shape Fill',
    'toolCutNothingHeld': 'Nothing held yet',
    'toolCutHoldingTemplate': 'Holding {size} px',
    'toolLibraryEmpty': 'Nothing to show',
    'toolCutPasteAtOrigin': 'Paste at original position',
    'toolCutRegisterTip': 'Register as Tip',
    'toolCutDeletesSource': 'Delete original',
    'toolCutRun': 'Run',
    'toolReadSource': 'Reference',
    'toolReadsEveryVisibleLayer': 'Every visible layer',
    'brushSettingsTitle': 'Brush Settings',
    'toolShapeRect': 'Rectangle',
    'toolShapeEllipse': 'Ellipse',
    'toolShapeRegularPolygon': 'Regular polygon',
    'toolShapeLasso': 'Lasso',
    'toolShapePolygon': 'Polygon',
    'toolShapeLine': 'Line',
    'toolShapeSelectTemplate': '{shape} Select',
    'toolShapeCutTemplate': '{shape} Cut',
    'toolShapeFillTemplate': '{shape} Fill',
    'toolShapeDrawTemplate': 'Draw {shape}',
    'shapeToolDraws': 'Draw',
    'shapeToolStroke': 'Stroke',
    'shapeToolFill': 'Fill',
    'shapeToolStrokeAndFill': 'Stroke and fill',
    'shapeToolType': 'Type',
    'shapeToolTypePlain': 'Plain',
    'shapeToolLineJoin': 'Line join',
    'shapeToolCornersSharp': 'Sharp',
    'shapeToolCornersRound': 'Round',
    'shapeToolRatioLock': 'Lock ratio',
    'shapeToolFromCenter': 'From center',
    'shapeToolTurnsAfter': 'Adjust angle after',
    'shapeToolAngleSnap': 'Angle snap',
    'shapeToolSnapAngle': 'Angle',
    'shapeToolRoundness': 'Roundness',
    'shapeToolRoundnessBy': 'Specify by',
    'shapeToolRoundnessRatio': 'Ratio',
    'shapeToolRoundnessLength': 'Length',
    'shapeToolArrowheads': 'Arrowheads',
    'shapeToolArrowheadsNone': 'None',
    'shapeToolArrowheadsStart': 'Start',
    'shapeToolArrowheadsEnd': 'End',
    'shapeToolArrowheadsBoth': 'Both',
    'shapeToolArrowheadSize': 'Head size',
    'toolShapePolygonCorners': 'Corners',
    'brBrushesTitle': 'Brushes',
    'brGroupNameField': 'Group name',
    'commonCreate': 'Create',
    'brRenameBrush': 'Rename brush',
    'brBrushNameField': 'Brush name',
    'brGroupNameEmpty': 'Group name cannot be empty.',
    'brBrushNameEmpty': 'Brush name cannot be empty.',
    'brResetLibraryBody':
        'Replace the whole library — every group, imported pack and saved brush — with the built-in brushes?',
    'brSize': 'Size',
    'brOpacity': 'Opacity',
    'brFlow': 'Flow',
    'brMixing': 'Colour mixing',
    'brMixingMethod': 'Method',
    'brMixingMix': 'Mix with ground',
    'brMixingBlur': 'Blur',
    'brPaintAmount': 'Paint amount',
    'brPaintDensity': 'Paint density',
    'brColorStretch': 'Colour stretch',
    'brHardness': 'Hardness',
    'stepUp': 'Step up',
    'stepDown': 'Step down',
    'stepsFollowToolSizesTemplate': 'Follows the sizes in the {panel} panel.',
    'brEdgeNone': 'None',
    'brSpacing': 'Spacing',
    'brAngle': 'Angle',
    'brRoundness': 'Roundness',
    'brScale': 'Scale',
    'brScatter': 'Scatter',
    'brScatterCount': 'Count',
    'brScatterBothAxes': 'Both Axes',
    'brTipRotation': 'Direction',
    'brRotationFixed': 'None',
    'brRotationDirection': 'Line Direction',
    'brRotationPenTilt': 'Pen Direction',
    'brRotationPenTwist': 'Barrel Rotation',
    'brTipOrder': 'Repeat Method',
    'brTipOrderRepeat': 'Repeat',
    'brTipOrderPingPong': 'Back and Forth',
    'brTipOrderHoldLast': 'No Repeat',
    'brTipOrderRandom': 'Random',
    'brTipOrderOneLap': 'Once Through',
    'brTipOrderShuffledLap': 'Random Once Through',
    'brTipOrderLean': 'Pen Lean',
    'brTipsPerTurn': 'Tips per Turn',
    'brBrushTip': 'Brush Tip',
    'brTipNone': 'None',
    'brDualTip': 'Dual Tip',
    'brTexture': 'Texture',
    'brTextureDensity': 'Density',
    'brTextureInvert': 'Invert',
    'brTextureBrightness': 'Brightness',
    'brTextureContrast': 'Contrast',
    'brAddTipImage': 'Add a tip from an image',
    'brRenameTip': 'Rename tip',
    'brDeleteTip': 'Delete tip',
    'brDeleteTipBodyTemplate': '“{name}” will be removed from the library.',
    'brStabilizer': 'Stabilizer',
    'brStabilizerOn': 'Apply stabilizer',
    'brStabilizerBySpeed': 'By speed',
    'brBySpeedSlow': 'Slow',
    'brBySpeedFast': 'Fast',
    'brPostCorrection': 'Post-correction',
    'brPostBySpeed': 'Adjust by speed',
    'brPostByViewScale': 'Adjust by zoom',
    'brPostBezier': 'Bezier curve',
    'brInLength': 'Start',
    'brOutLength': 'End',
    'brInOutSize': 'Size at the ends',
    'brInOutFlow': 'Flow at the ends',
    'brSharpenCorners': 'Sharpen corners',
    'brGroupInk': 'Ink',
    'brGroupTip': 'Brush tip',
    'brGroupMixing': 'Mixing',
    'brGroupScattering': 'Scattering',
    'brGroupDual': 'Dual brush',
    'brGroupTexture': 'Texture',
    'brGroupCorrection': 'Correction',
    'brGroupInAndOut': 'Start and end',
    'brDetailTitle': 'Brush Details',
    'brResetHeldBrush': 'Reset brush to its initial settings',
    'brShowInPanel': 'Show in the panel',
    'brHideFromPanel': 'Hide from the panel',
    'brBlend': 'Blend',
    'brBlendMode': 'Brush blend mode',
    'toolBlend': 'Blend mode',
    'brDualBlend': 'Dual blend',
    'brTextureMode': 'Texture mode',
    'brTextureModeCompare': 'Compare',
    'brTextureModeOutline': 'Outline',
    'brTextureModeHeight': 'Height',
    'brTextureModeGentleHeight': 'Height (Gentle)',
    'brTextureModeLinearHeight': 'Linear Height',
    'brTextureModeOfPhotoshopTemplate': '{name} (Photoshop)',
    'brEditGroup': 'Edit group',
    'brFolderIcon': 'Folder icon',
    'brFolderName': 'Folder name',
    'brFeather': 'Feather',
    'brTolerance': 'Tolerance',
    'brGapClose': 'Gap Close',
    'brGrowShrink': 'Grow/Shrink',
    'brAntiAlias': 'Anti-alias',
    'selNudgeUp': 'Nudge up',
    'selNudgeDown': 'Nudge down',
    'selNudgeLeft': 'Nudge left',
    'selNudgeRight': 'Nudge right',
    'brFillBeyondCanvas': 'Fill Beyond Canvas',
    'brFillContinuous': 'Continuous Fill',
    'brFillGradient': 'Gradient',
    'brGradientColors': 'Colors',
    'brGradientToSub': 'Main → Sub',
    'brGradientToClear': 'Main → Transparent',
    'brGradientReverse': 'Reverse',
    'brGradientShape': 'Shape',
    'brGradientLinear': 'Linear',
    'brGradientRadial': 'Radial',
    'brName': 'Name',
    'brDisplay': 'Display',
    'brTipIcon': 'Tip icon',
    'brStrokePreview': 'Stroke preview',
    'brNewGroup': 'New group',
    'brNewGroupName': 'New Group',
    'brNewPresetName': 'Preset {n}',
    'brRenameGroup': 'Rename group',
    'brDeleteGroup': 'Delete group',
    'brDeleteEmptyGroupTemplate': 'Delete the empty group "{name}"?',
    'brDeleteGroupTemplateOne': 'Delete "{name}" and the brush inside it?',
    'brDeleteGroupTemplate': 'Delete "{name}" and the {n} brushes inside it?',
    'brRenameSelected': 'Rename selected brush',
    'brDeleteSelected': 'Delete selected brush',
    'brSaveAsPreset': 'Save current settings as preset',
    'brImportBrushes': 'Import brushes (.abr, .sut, .sutg, .tvpx)',
    'brResetLibrary': 'Reset brush library',
    'brExportSelected': 'Export brush',
    'brExportGroup': 'Export brush group',
    'brExportNothing': 'There is nothing to export here.',
    'fileExportPlaceUnchosenTemplate': 'Could not choose where to save: {error}',
    'settingsExportedTemplate': 'Exported "{name}".',
    'settingsExportNotWrittenTemplate': 'Could not write the file: {error}',
    'settingsExportAll': 'Export all settings',
    'settingsAllFileName': 'Anicel settings',
    'settingsRowFrameCount': 'Frame count entry',
    'settingsRowWorkspaceLayout': 'Workspace layout',
    'imIntoSettings': 'Settings',
    'imSettingsGoInPlace':
        'What goes into Settings replaces what is there now — '
        'the current ones will be gone.',
    'imSettingsUnreadable': 'Unreadable',
    'settingsRowSheetLaying': 'Laying a timesheet',
    'clipOpenTitle': 'Open CLIP STUDIO file',
    'clipOpenCelLayers': 'Layers inside cels',
    'clipOpenAsAttachRows': 'Attach rows',
    'clipOpenAsInnerLayers': 'Inner layers',
    'commonOpen': 'Open',
    'imOntoOpenCut': 'Current cut',
    'imOntoNumberedCut': 'Cut of its number',
    'imOntoCutNamedTemplate': 'Cut {name}',
    'imOntoLinkedCut': 'Linked cut',
    'imOntoLinkedToTemplate': 'Linked to cut {name}',
    'imRowsNotOnSheetLeave': 'Leave other layers',
    'imRowsNotOnSheetHide': 'Hide other layers',
    'imRowsNotOnSheetDelete': 'Delete other layers',
    'imRowsNotOnSheetHoldPictures': 'Delete (has drawings)',
    'imCelsOnNoFrameTemplate':
        '{name}: no cel of {row} is called so — added to the layer, on no '
        'frame: {cels}',
    'imSheetSoundsLostTemplate':
        '{name}: no line on the sheet for these sounds, so they came off — '
        '{sounds}',
    'imSheetPicturesOffTemplate':
        '{name}: no cel on the sheet for some pictures — they are in their '
        'layers, on no frame: {rows}',
    'brExportNotWrittenTemplate': 'Could not write the brush file: {error}',
    'brExportedOneTemplate': 'Exported "{name}".',
    'brExportedManyTemplate': 'Exported {count} brushes.',
    'brExportFallbackName': 'Brushes',
    'brImportUnreadable': 'This file could not be read as a brush file.',
    'brImportPickFailedTemplate': 'Could not open the file: {error}',
    'fontBroughtTemplate': 'Added the font "{family}" to this device.',
    'fxPluginInstallTitle': 'Install FX plugin',
    'fxPluginInstall': 'Install',
    'fxPluginInstallBodyTemplate':
        'Install "{name}" {version} from {vendor}?',
    'fxPluginReplacesTemplate':
        'It replaces version {version} on this device.',
    'fxPluginUnreadWordsTemplate':
        'Anicel cannot read these in its description: {words}',
    'fxPluginInstalledTemplate': 'Installed the FX plugin "{name}".',
    'fxPluginUnreadableTemplate':
        '"{file}" is not an FX plugin this app can read.',
    'fxPluginNeedsAnicelTemplate':
        'The FX plugin "{file}" needs Anicel {version} or later.',
    'fxPluginUnopenedTemplate':
        '"{file}" could not be opened as an FX plugin on this device: {why}',
    'fxPluginsOfDevice': 'Plugins on this device',
    'fxPluginDelete': 'Delete plugin',
    'fxPluginsNotOnDeviceTemplate': 'Plugins not on this device: {names}',
    'unreadPartsTemplate':
        'Kept as warnings — this version cannot read them: {parts}',
    'unreadTrackTemplate': 'track “{name}”',
    'unreadLayerTemplate': 'layer “{name}”',
    'unreadCellsTemplate': 'cells of layer “{name}”',
    'unreadEffectTemplate': 'effect “{name}”',
    'unreadGuideTemplate': 'guide “{name}”',
    'brImportedOneTemplate': 'Imported 1 brush from "{file}".',
    'brImportedManyTemplate': 'Imported {count} brushes from "{file}".',
    'brImportWarningsTemplate': '{summary} ({count} entries with warnings)',
    'brTipUnreadable': 'That image could not be read as a brush tip.',
    'brTipNoShape': 'That image has no visible shape to use as a tip.',
    'brTipNotSaved': 'That tip could not be saved.',
    'brExpand': 'Expand',
    'trFlipHorizontal': 'Flip Horizontal',
    'trFlipVertical': 'Flip Vertical',
    'trPosition': 'Position',
    'trScale': 'Scale',
    'trScaleLink': 'Link scale',
    'trRotation': 'Rotation',
    'trAnchorPoint': 'Anchor',
    'trMeshColumns': 'Columns',
    'trMeshRows': 'Rows',
    'trMesh': 'Mesh',
    'trFinish': 'Finish',
    'commonReset': 'Reset',
    'viewFitToView': 'Fit to View',
    'viewResetView': 'Reset Zoom (100%)',
    'panelSettings': 'Settings',
    'viewRotateLeft': 'Rotate View Left',
    'viewRotateRight': 'Rotate View Right',
    'viewFlipHorizontal': 'Flip View Horizontal',
    'viewFlipVertical': 'Flip View Vertical',
    'viewStraighten': 'Straighten View (0°)',
    'viewZoomDrag': 'Zoom (drag)',
    'viewAngleDrag': 'View angle (drag)',
    'valueTypeIn': 'Type a value',
    'viewCanvasColor': 'Canvas color',
    'viewPasteboardColor': 'Pasteboard color',
    'pasteboardTitle': 'Pasteboard',
    'pasteboardInUse': 'In use',
    'pasteboardNotInUse': 'Not in use',
    'viewBackdropColor': 'Backdrop color',
    'colorUseCurrent': 'Use current color',
    'colorNone': 'None',
    'colorPresent': 'Present',
    'tlSections': 'Sections',
    'tlAllDisplayedLayers': 'All displayed layers',
    'tlShowAll': 'Show all',
    'tlHideAll': 'Hide all',
    'tlSoloKind': 'Solo kind',
    'tlSoloColor': 'Solo color',
    'tlSoloTake': 'Solo take',
    'tlSoloClips': 'Solo clipped layers',
    'tlSoloMattes': 'Solo layers with a track matte',
    'tlSoloFxOnRows': 'Solo fx-on rows',
    'tlSoloSheetOnRows': 'Solo sheet-on rows',
    'tlApplyAllFx': 'Apply all fx',
    'tlBypassAllFx': 'Bypass all fx',
    'tlAllOnTimesheet': 'All on timesheet',
    'tlAllOffTimesheet': 'All off timesheet',
    'tlClearMarkFilter': 'Clear mark filter',
    'tlClearTakeFilter': 'Clear take solo',
    'tlClearAllClips': 'Release all clipping',
    'tlClearAllMattes': 'Release all track mattes',
    'tlColVisibility': 'Visibility column',
    'tlColLayerKind': 'Layer kind column',
    'tlColOnionSkin': 'Onion skin column',
    'tlColOpacity': 'Opacity column',
    'tlColBlendMode': 'Blend mode column',
    'tlColFx': 'FX column',
    'tlColMark': 'Mark column',
    'tlColTake': 'Take column',
    'tlColClip': 'Clipping column',
    'tlColMatte': 'Track matte column',
    'tlColTimesheet': 'Timesheet column',
    'tlShowXSheet': 'Show X-sheet',
    'tlShowTimeline': 'Show timeline',
    'cameraViewOn': 'Camera view (on)',
    'cameraViewOff': 'Camera view',
    'tlOpenOnionPanel': 'Open onion skin panel',
    'tlApplyOnionToDisplayed': 'Apply onion skin to displayed layers',
    'tlClearOnionOnDisplayed': 'Clear onion skin on displayed layers',
    'tlOnionOnDisplayedToggle': 'Onion skin on displayed layers (on/off)',
    'tlCollapseAllLayers': 'Collapse all layers',
    'tlExpandAllLayers': 'Expand all layers',
    'railLayerBlendMode': 'Layer blend mode',
    'railBlendModeUp': 'Previous blend mode',
    'railBlendModeDown': 'Next blend mode',
    'railFolderBlendMode': 'Folder blend mode',
    'tlFxBasisTemplate': '{name} applies per',
    'tlRasterizeFxTemplate': 'Rasterize {name}',
    'railHideLayer': 'Hide layer',
    'railShowLayer': 'Show layer',
    'railBypassLayerFx': 'Bypass layer FX',
    'railApplyLayerFx': 'Apply layer FX',
    'railBypassMixedLayerFx': 'Bypass all layer FX (some are off)',
    'railBypassTrackFx': 'Bypass track FX',
    'railApplyTrackFx': 'Apply track FX',
    'railRemoveFromTimesheet': 'Remove from timesheet',
    'railAddToTimesheet': 'Add to timesheet',
    'railCollapseLanes': 'Collapse lanes',
    'railExpandLanes': 'Expand lanes',
    'railShowRowBig': 'Show the row big',
    'railShowRowSmall': 'Show the row small',
    'railOnionSkinOn': 'Onion skin (on)',
    'railOnionSkin': 'Onion skin',
    'railLaneGraphOn': 'Graph (on)',
    'railLaneGraph': 'Graph',
    'railLanePinOn': 'Pinned to every graph',
    'railLanePin': 'Pin to every graph',
    'laneGraphValue': 'Value',
    'laneGraphSpeed': 'Speed',
    'laneGraphEnlarge': 'Enlarge',
    'laneGraphEnlargeOn': 'Enlarge (on)',
    'laneGraphPen': 'Pen',
    'laneGraphPenOn': 'Pen (on)',
    'laneGraphTransformBox': 'Transform box',
    'laneGraphTransformBoxOn': 'Transform box (on)',
    'laneGraphSnap': 'Snap',
    'laneGraphSnapOn': 'Snap (on)',
    'railClipOn': 'Clip to layer below (on)',
    'railClip': 'Clip to layer below',
    'railMatte': 'Track matte',
    'railMatteByLuminance': 'Cut by luminance',
    'railMatteByAlpha': 'Cut by alpha',
    'railMatteInverted': 'Invert',
    'tlLayerMark': 'Layer mark',
    'tlLayerMarkNone': 'No label',
    'tlLayerMarkSource': 'Material',
    'tlLayerTake': 'Take',
    'tlLayerTakeNumber': 'Take {n}',
    'tlRepeat': 'Repeat',
    'tlNumberSpeed': 'Speed',
    'tlNumberStrength': 'Strength',
    'tlNumberLayers': 'Layers',
    'tlNumberShare': 'Share',
    'tlNumberTime': 'Time',
    'tlNumberKeys': 'Keys',
    'tlNumberMore': 'Offset',
    'tlNumberPlain': 'Number',
    'tlNumberFrom': 'Start',
    'tlNumberTo': 'End',
    'tlNumberFirst': 'First value',
    'tlNumberLast': 'Last value',
    'tlNumberLeast': 'Minimum',
    'tlNumberMost': 'Maximum',
    'tlMotionPingPong': 'Ping-pong',
    'tlMotionContinue': 'Continue',
    'tlMotionWiggle': 'Wiggle',
    'tlMotionFollow': 'Follow…',
    'tlMotionShowExpression': 'Show expression',
    'tlExpression': 'Expression',
    'tlFaultEmpty': 'Nothing is written.',
    'tlFaultTooLong': 'Too long.',
    'tlFaultTooDeep': 'Too many brackets inside brackets.',
    'tlFaultOutOfPlaceTemplate': '“{said}” cannot stand here.',
    'tlFaultEndsShort': 'Something is missing at the end.',
    'tlFaultNotClosedTemplate': '“{said}” is not closed.',
    'tlFaultUnknownNameTemplate': 'There is no “{said}”.',
    'tlFaultNameTakenTemplate': '“{said}” already means something.',
    'tlFaultWrongCountTemplate': '“{said}” takes a different number of values.',
    'tlFaultUnknownRowTemplate': 'There is no row “{said}”.',
    'tlFaultCircleTemplate': 'They follow each other: {said}',
    'tlRepeatSelection': 'Repeat selection',
    'tlNoLayers': 'No layers',
    'rasterizeLeftReferences': 'Some layers were left as references.',
    'tlLegendLayer': 'LAYER',
    'tlAllDisplayedOpacity': 'All displayed layers opacity',
    'tlLinkedWith': 'Linked with',
    'tlLayerReference': 'Reference',
    'tlReferenceSourceShort': 'Runs {n} frames past the source',
    'tlSelectedLayers': 'Selected layers',
    'tlReferenceSwap': 'Swap the reference',
    'tlAudioGroup': 'Audio',
    'tlSoundVolume': 'Volume',
    'tlNameTagGroup': 'Name Tag',
    'tlBurnInGroup': 'Burn-In',
    'tlReferenceGroup': 'Reference',
    'tlTransformGroup': 'Transform',
    'tlLaneScale': 'Scale',
    'tlLaneRotation': 'Rotation',
    'tlLanePosition': 'Position',
    'tlLanePositionX': 'X Position',
    'tlLanePositionY': 'Y Position',
    'tlLaneTellApart': 'Separate Dimensions',
    'tlLaneOpacity': 'Opacity',
    'tlLaneAnchorPoint': 'Anchor Point',
    'tlBypassLaneTemplate': 'Bypass {name}',
    'tlApplyLaneTemplate': 'Apply {name}',
    'tlRunEdgeNone': 'None',
    'tlRunEdgeHold': 'Hold',
    'tlSelectedFrameRange': 'selected frame range',
    'tlSelectedLaneRange': 'selected lane range',
    'tlSelectedCell': 'selected cell',
    'tlSelectedPanelRange': 'selected panel range',
    'semLayer': 'layer',
    'semSelectedLayer': 'selected layer',
    'semTrack': 'track',
    'semSelectedTrack': 'selected track',
    'sbVideoTrack': 'Video track',
    'tlKindAnimation': 'Animation',
    'tlKindStoryboard': 'Storyboard',
    'tlKindImage': 'Image',
    'tlKindAdjustment': 'Adjustment',
    'tlKindUnread': 'Unread kind',
    'unreadRowsMakeNoCopy':
        'A cut holding layers this version cannot read is linked, copied or '
        'duplicated only in a newer version.',
    'tlKindFolder': 'Folder',
    'innerLayerNumberedTemplate': 'Layer {n}',
    'innerLayerAdd': 'Add inner layer',
    'innerLayerDelete': 'Delete inner layer',
    'innerLayerMergeDown': 'Merge with the inner layer below',
    'innerLayerIntoFolder': 'Put in a folder',
    'innerFolderDissolve': 'Dissolve folder',
    'tlKindSe': 'SE',
    'tlKindTransition': 'Transition',
    'tlKindCamera': 'Camera',
    'tlKindSemanticTemplate': '{kind} layer',
    'tlKindInstruction': 'Direction',
    'tlNoriShiro': 'MARGIN',
    'seNameTagShowLineLabel': 'Show Dialogue',
    'seNameTagLineInkLabel': 'Dialogue Ink',
    'seNameTagTrackingLabel': 'Tracking',
    'seNameTagSizeLabel': 'Size',
    'seNameTagNameInkLabel': 'Name Ink',
    'burnInInkLabel': 'Text Colour',
    'seNameTagBoxColorLabel': 'Box Colour',
    'seNameTagBoldLabel': 'Bold',
    'seNameTagItalicLabel': 'Italic',
    'seNameTagUnderlineLabel': 'Underline',
    'seNameTagStrikethroughLabel': 'Strikethrough',
    'seNameTagPreviewName': 'Name',
    'seNameTagPreviewLine': 'Line',
    'tlLayerCommands': 'Layer commands',
    'tlFrameCommands': 'Frame commands',
    'tlCut': 'Cut',
    'tlLayer': 'Layer',
    'tlFrame': 'Frame',
    'tlEdit': 'Edit',
    'tlEditCommands': 'Edit commands',
    'tlKey': 'Key',
    'linkWindowUnlink': 'Unlink',
    'linkWindowUnlinkLinkedCut': "A linked cut's layers unlink with the cut",
    'syncedWith': 'Synced with',
    'linkWindowUnsync': 'Unsync',
    'tlResetGroup': 'Reset (keeps keys)',
    'tlEffects': 'Effects',
    'tlEffectPresets': 'Presets',
    'tlEffectsOfSound': 'Audio',
    'tlEffectsOfPicture': 'Video',
    'motionPresetsTitle': 'Motion presets',
    'tlMotionPresetsOpen': 'Motion presets…',
    'motionPresetAdd': 'Add a preset of this motion',
    'motionPresetBroughtTemplate': 'Added the motion preset "{name}".',
    'presetKindMotion': 'Motion',
    'fxPresetsTitle': 'Effect presets',
    'fxPresetAdd': 'Add a preset of the selected effects',
    'clipboardHoldsNoCopy':
        'The text on the clipboard holds nothing to paste. If it was copied '
        'from Anicel, copy all of it, down to the closing bracket.',
    'projectHasNoEffectsTemplate': '{name}: no layer has effects.',
    'keptPresetNameEmpty': 'Preset name cannot be empty.',
    'keptPresetRename': 'Rename preset',
    'keptPresetExport': 'Export…',
    'keptPresetImport': 'Import from a file…',
    'keptPresetDelete': 'Delete preset',
    'keptPresetDeleteTemplate': 'Delete the preset "{name}"?',
    'fxPresetBroughtTemplate': 'Added the effect preset "{name}".',
    'presetKindPalette': 'Palette',
    'presetKindShortcuts': 'Shortcuts',
    'presetKindSheetForm': 'Company paper',
    'presetKindFx': 'Effects',
    'labelWordsTitle': 'Colour label settings',
    'labelWordsLanguage': 'Language',
    'labelWordsStages': 'Stages',
    'labelWordsCorrections': 'Corrections',
    'labelWordsShortForm': 'Short form',
    'labelWordsResetAll': 'Reset all',
    'labelWordsBrought': 'Brought in the colour label settings.',
    'labelWordsSuffixLettersOnly': 'Suffixes are letters a–z, with a comma between two.',
    'labelWordsSuffixTaken': 'Another correction has this suffix.',
    'presetsUnreadTemplate':
        '{name}: holds a preset this version of Anicel cannot read.',
    'tlAddEffectTemplate': 'Add {name}',
    'tlDropIntoFolderTemplate': 'into {name}',
    'tlDropOutOfFolder': 'out of the folder',
    'tlDropAttachSyncedTemplate': 'attach to {name} (synced)',
    'tlDropAttachFreeTemplate': 'attach to {name} (free)',
    'tlAttachSynced': 'Attached (synced)',
    'tlAttachFree': 'Attached (free)',
    'tlDropDetachAttach': 'detach',
    'tlAttachDropsFxRows': 'Layers that lose their fx',
    'tlAttachDropsFxTitle': 'Attaching drops its fx',
    'tlMergeChangesTitle': 'Merging may change how it looks',
    'tlMergeChangesBody':
        'The merged layer may look different over the layers under it.',
    'tlMergeChanges': 'What changes',
    'tlMergeChangeBlend':
        'A layer blends in its own mode — the merged layer is Normal',
    'tlMergeChangeClip':
        'A selected layer and one not selected are joined by clipping',
    'tlMergeChangeReadBy':
        'A layer not selected uses a selected one as its matte or blur map',
    'tlMergeChangeFolder':
        "The merged layer's folder lays its look over layers from outside it",
    'tlMergeChangeRiderOver': 'An attached layer comes to cover other pictures',
    'tlMergeChangeRiderUnder': 'An attached layer goes under other pictures',
    'tlMergeChangeWall': 'What lies past the pasteboard is cut off',
    'tlFxBakeRowsFreedTemplate':
        'Rasterized, {names} came to show more than one picture in one panel of the conte, so it went from synced to free (its own timing).',
    'tlAttachDropsFxBody':
        'An attached layer keeps no fx of its own. Continuing discards the existing fx. Continue?',
    'tlPush': 'Push (open frames)',
    'tlPull': 'Pull (close frames)',
    'cnHeadCut': 'CUT',
    'cnHeadPicture': 'PICTURE',
    'cnHeadAction': 'ACTION',
    'cnHeadDialogue': 'DIALOGUE',
    'cnHeadSeconds': 'TIME',
    'cnCoverCuts': ' cuts',
    'cnCoverArtist': 'Storyboard',
    'cnLinkedCuts': 'Linked',
    'cnCutHead': 'Cut head',
    'cnCutTail': 'Cut tail',
    'cnWholeCut': 'Full cut',
    'cnOlLength': 'Incl. O.L',
    'sheetPrintEpisode': 'Ep.no',
    'sheetPrintTitle': 'Title',
    'sheetPrintScene': 'Scene',
    'sheetPrintCut': 'Cut.no',
    'sheetPrintDuration': 'Duration',
    'sheetPrintName': 'Name',
    'sheetPrintPage': 'Page',
    'sheetPrintRepeat': 'REPEAT',
    'sheetPrintHold': 'HOLD',
    'tlSetCommasN': 'Set N commas',
    'tlSetCommaTemplate': 'Set {n} comma exposure',
    'tlProjectAudioRate': 'Project audio sample rate',
    'tlShowSeRows': 'Show SE rows',
    'tlShowCameraRows': 'Show camera rows',
    'tlPinSeRows': 'Pin SE rows',
    'tlShowConteWordsRows': 'Show ACTION row',
    'tlPinCameraRows': 'Pin camera rows',
    'setLengthAction': 'Set exposure length',
    'markEveryField': 'Interval',
    'frameCountEntryFrames': 'Frames',
    'frameCountEntrySecondsPlusFrames': 'Seconds+frames',
    'frameRulerPages': 'Pages',
    'projectFpsTitle': 'Project frame rate',
    'projectFpsField': 'Frames per second',
    'projectFpsRecommended': 'Recommended',
    'autoNameStartField': 'Start number',
  };

  static const _jaValues = <String, String>{
    'launchStageEngine': 'エンジン起動',
    'launchStagePlugins': 'プラグイン登録',
    'launchStageApp': 'アプリ準備',
    'launchStageFirstFrame': '最初の画面を描画',
    'launchProgressRunning': '準備中…',
    'launchNoticeTitle': 'ご案内',
    'launchNoticeDontShowAgain': '次回から表示しない',
    'launchNoticeSeePictures': '画像で見る',
    'pageNotOpenedTemplate': 'ブラウザーを開けませんでした。ページのアドレス:\n{address}',
    'usageStatsSend': '利用統計を送信',
    'usageStatsHelp':
        'オンにすると、アプリを開いたとき・使っている間の55分ごと・離れたときに、使用中であることを'
        'OSとそのバージョン・端末の機種名・アプリのビルド・アプリの言語とともに'
        '匿名で送信します。'
        '1日1回、端末の言語と、直近28日間に使った日数の区分（初回 / 1〜2日 / 3日以上）、'
        '4つの設定（UIの大きさ・アクセントカラー・自動保存・カーソル）も送信します。'
        '絵・プロジェクト・ファイル名・名前・端末に付けた名前など、あなたを特定できる'
        'ものは送信しません。オフにすると、この端末に残した記録も削除します。',
    'usageStatsTitle': '利用統計',
    'usageStatsAsk': '利用統計を送信しますか？オンにしていただくと、Anicel の開発の助けになります。',
    'usageStatsChangeLater': '環境設定 ▸ システムでいつでも変更できます。',
    'usageStatsDontSend': '送信しない',
    'usageStatsDoSend': '送信する',
    'firstRunTitle': 'はじめの設定',
    'firstRunChangeLater': '環境設定でいつでも変更できます。',
    'firstRunStart': 'はじめる',
    'firstRunPenHeading': 'ペン',
    'firstRunTabletStandard': '標準',
    'firstRunPaperGoes': 'ウィンドウを閉じると、描いたものは消えます。',
    'programLanguageLabel': '表示言語',
    'notationLanguageLabel': '表記言語',
    'programLanguageHelp': 'メニュー・パネル・ラベルの言語。',
    'notationLanguageHelp': 'タイムシートなど提出物に印字される言語。',
    'noCutSelected': 'カット未選択',
    'noticeNoFrameHere': 'フレームがありません',
    'noticeNothingToCut': '切り取る対象がありません',
    'noticeNoConteLayer': 'このカットには絵コンテレイヤーがありません',
    'noticeNoSeLayer':
        'このトラックにはシートに出るSEレイヤーがありません',
    'noticeLayerNotDrawable': 'このレイヤーには描けません',
    'noticeLayerHidden': 'このレイヤーは非表示です',
    'noticeEditAttachOwner': '親レイヤーを編集してください',
    'noticeAttachNotSynced': 'コマが基準レイヤーと違うため、シンクにできません',
    'noticePasteLeftOutOne': '置く場所のない{n}個は貼り付けられませんでした',
    'noticePasteLeftOut': '置く場所のない{n}個は貼り付けられませんでした',
    'commonCancel': 'キャンセル',
    'commonApply': '適用',
    'commonRefresh': '更新',
    'commonClose': '閉じる',
    'commonAffectedFiles': '該当ファイル',
    'commonYes': 'はい',
    'commonNo': 'いいえ',
    'leftSaveTitle': '保存されていないプロジェクト',
    'leftSaveAskTemplate': '{name} の保存中にアプリが終了しました。開きますか？',
    'commonNotice': 'お知らせ',
    'tlSharedColourEdit': '色編集',
    'tlLayerColorKeepAsDefault': 'デフォルトに設定',
    'layerColorPresetsTitle': 'レイヤーカラープリセット',
    'layerColorPresetAdd': '今の色でプリセットを追加',
    'layerColorPresetBroughtTemplate': 'レイヤーカラープリセット「{name}」を追加しました。',
    'exportNoCuts': 'このプロジェクトには書き出せるカットがありません。',
    'exportQueueEmpty': 'キューにジョブがありません',
    'exportPresetsEmpty': 'プリセットがありません',
    'audioOffsetTitle': 'A/Vオフセット',
    'audioOffsetHelp':
        '音に対して絵をいつ表示するかを微調整します。測定できる遅延は自動補正され、これは残りを取り除くための設定です — ワイヤレスイヤホンは150〜300ms遅れているのに何も報告しないのが普通です。正の値で絵が遅く表示されます（音が遅れて届くのが一般的なケース）。',
    'audioOffsetLabel': 'オフセット',
    'audioUnitFrames': 'コマ',
    'audioDevicesTitle': 'デバイス',
    'audioDevicesHelp':
        '再生に使うスピーカーと録音に使うマイクの選択。変更は次の再生から適用されます。取り外されたデバイスはシステム既定にフォールバックします。',
    'audioOutputLabel': '出力',
    'audioInputLabel': '入力',
    'audioSystemDefault': 'システム既定',
    'audioDeviceDefaultSuffix': '（既定）',
    'audioDeviceMissingSuffix': '（未接続）',
    'audioSyncInspectorTitle': '同期インスペクタ',
    'recordVoiceTooltip': '再生ヘッド位置にボイスを録音',
    'recordVoiceStopTooltip': '録音を停止（テイクを配置）',
    'recordMicOpenFailed': 'マイクを開けませんでした — 環境設定▸オーディオとOSのマイク権限を確認してください。',
    'recordMicPermissionDenied': 'マイクへのアクセスがオフです — 設定でAnicelのマイクを許可してください。',
    'recordMicNotAllowed': 'マイクが許可されていません — 環境設定▸オーディオ▸「マイクを許可」をオンにしてください。',
    'recordMicStandIn': '選んだマイクが接続されていないため、システム既定のマイクで録音しました。',
    'recordMicGone': 'マイクの接続が切れました — テイクはそこまでです。',
    'recordTakeClipped': 'テイクがクリッピングしました — ブロックの赤い角が目印です。',
    'recordClipMarkerTooltip': 'このテイクはクリッピングしています（入力過大）',
    'tlTransitionCrossingWarning': 'カット境界を越えています — 適用されません',
    'tlTransitionCutOl': 'カット O.L',
    'audioMicGainLabel': 'マイクゲイン（dB）',
    'audioInputChannelLabel': '入力チャンネル',
    'audioInputChannelDevice': '装置のまま',
    'audioInputChannelMonoMix': 'モノラルミックス',
    'audioInputChannelLeft': '左のみ',
    'audioInputChannelRight': '右のみ',
    'audioClippingNoticeLabel': 'クリッピング警告（トースト＋ブロックマーカー）',
    'audioDenoiseLabel': 'ノイズ抑制（音声専用 — 効果音はオフに）',
    'audioInputMeterLabel': '入力レベル',
    'audioMicrophoneAllowedLabel': 'マイクを許可',
    'audioTestSoundLabel': 'テスト音を再生',
    'audioCountInLabel': 'カウントイン（秒）',
    'audioCueBeepsLabel': 'キュービープ（ADR式3ビープ）',
    'audioStreamerLabel': 'ストリーマー（パンチイン・ワイプ）',
    'recordNothingRecording': '録音中ではありません。',
    'recordTakeEmpty': 'テイクが空でした — 配置するものがありません。',
    'recordPlacementFailed': '録音を配置できませんでした。',
    'recordKeptInPool': '録音を配置できませんでした。メディアパネルに残してあります。',
    'recordDroppedFramesTemplate':
        '録音しましたが{count}フレームが欠落しました（処理が追いつきませんでした）— テイクを確認してください。',
    'audioGainLabel': 'ゲイン',
    'audioPanLabel': 'パン',
    'audioMute': 'ミュート',
    'fpsAudioTitleTemplate': '{from} → {to}：音はどうしますか？',
    'fpsAudioBody':
        'この2つのレートは実速度が0.1%異なり、音は実時間で存在します — コマ厳密と時間厳密を両立することはできません。\n\n• 音のタイミングを維持：音は実時間を保ち、コマ位置が0.1%ずれます（約42秒ごとに1コマ）。\n\n• 音を0.1%プル：正確なプルダウン比でリサンプルします（聴き取れないピッチ変化 — テレシネの標準コンフォーム）。全ての音がコマ範囲を維持します。',
    'fpsAudioKeep': '音のタイミングを維持',
    'fpsAudioPull': '音を0.1%プル',
    'feedbackTextOnly': 'テキストのみ',
    'feedbackWithFiles': 'スクリーンショット・動画つき（Google ログイン）',
    'selectionClosePolygon': '形を閉じる',
    'selectionInvert': 'カンバス外も選択範囲を反転',
    'selectionInvertInCanvas': 'カンバス内で選択範囲を反転',
    'toolSelectionMode': 'モード',
    'commonSave': '保存',
    'commonOk': 'OK',
    'commonDelete': '削除',
    'commonAdd': '追加',
    'commonRename': '名前を変更',
    'commonLink': 'リンク',
    'commonPreview': 'プレビュー',
    'windowTitleTemplate': '{action}（{target}）',
    'editNameAction': '名前の編集',
    'editConteWordsAction': '内容の編集',
    'renameLayerEmpty': 'レイヤー名を空にはできません。',
    'renameCutEmpty': 'カット名を空にはできません。',
    'renameGuideTitle': 'ガイド名の変更',
    'renameGuideField': 'ガイド名',
    'renameGuideEmpty': 'ガイド名を空にはできません。',
    'deleteLayerTitle': 'レイヤーの削除',
    'deleteLayersMessage': '下のレイヤーを削除しますか？',
    'deleteLayersHeading': '削除するレイヤー',
    'deleteEffectsHeading': '削除するエフェクト',
    'frameNameConflictTitle': '同じフレーム名が既にあります',
    'frameNameConflictBody':
        '一覧のフレームには、同じレイヤーの別のフレームが既に使っている名前が付きます。'
        'その名前のフレームにリンクしますか？リンクすると同じ名前が同じ素材を共有し、'
        '一覧のフレームの絵は破棄されます。',
    'linkedPasteConflictBody':
        '貼り付けるフレームの名前を、一覧のフレームが既に使っています。'
        '貼り付けるブロックをそのフレームにリンクしますか？リンクすると同じ名前が'
        '同じ素材を共有し、貼り付けたブロックは一覧のフレームを表示します。'
        'コピーした絵は取り込まれません。',
    'frameNameConflictListHeading': 'リンクするフレーム',
    'keyNameConflictTitle': '同じキー名が既にあります',
    'keyNameConflictBody':
        '同じ項目の別のキーが、この名前を既に使っています。そのキーにリンクしますか？'
        'リンクすると同じ名前のキーが同じ値を共有し、このキーの値は破棄されて'
        '相手の値になります。',
    'keyNameConflictListHeading': 'キーのある行',
    'rulerMarkerNewTitle': 'マーカーの新規作成',
    'rulerMarkerEditTitle': 'マーカーの編集',
    'rulerMarkerTextLabel': 'テキスト',
    'rulerMarkerColorLabel': '色',
    'rulerMarkerLengthLabel': '長さ',
    'rulerMarkerColorYellow': '黄',
    'rulerMarkerColorOrange': 'オレンジ',
    'rulerMarkerColorPink': 'ピンク',
    'rulerMarkerColorSky': '水色',
    'rulerMarkerColorViolet': '紫',
    'rulerMarkerColorWhite': '白',
    'seInstanceNewTitle': 'SEの新規作成',
    'seInstanceEditTitle': 'SEの編集',
    'seNameLabel': '名前（話者 — 空欄でボックス非表示）',
    'seTypeLabel': 'タイプ',
    'seDialogueLabel': 'セリフ（原文）',
    'seReadingLabel': 'セリフ（シート表示用）',
    'seReadingOld': '読みを書いた後でセリフが変わりました',
    'seReadingToDraft': '下書きに戻す',
    'seLinesReadInProject': 'SEブロック：セリフ（シート表示用）',
    'seLineStartLabel': '開始（パネルの頭から）',
    'seLineLengthLabel': '長さ',
    'seDialogueOffsetLabel': 'セリフのオフセット',
    'seKomaPerGlyphLabel': '1文字のコマ数',
    'seLinkedAudioLabel': 'リンクされた音声',
    'seLinkedAudioNone': 'なし',
    'seAudioOffsetLabel': 'オフセット',
    'seUnlinkAudio': 'リンクを解除',
    'keySideIncoming': 'イン',
    'keySideOutgoing': 'アウト',
    'keySideKind.linear': 'リニア',
    'keySideKind.ease': 'イーズ',
    'keySideKind.fast': 'クイック',
    'keySideKind.auto': 'スムーズ',
    'keySideKind.hold': 'ホールド',
    'keyEaseInfluence': '影響',
    'keyPath': 'パス',
    'keyPathKind.linear': 'リニア',
    'keyPathKind.bezier': 'ベジェ',
    'keyPathKind.continuousBezier': '連続ベジェ',
    'keyPathKind.autoBezier': '自動ベジェ',
    'fxBasis.frame': 'フレーム',
    'fxBasis.block': 'ブロック',
    'keyRoving': 'ロービング',
    'keySideIncomingHelp':
        '前のキーからこのキーに入る速さ。リニア：一定 · イーズ：減速して到着 · クイック：加速して到着 · スムーズ：前後のキーに合わせて速さをつなぐ。影響：その変化が区間のどれだけにかかるか。',
    'keySideOutgoingHelp':
        'このキーから次のキーへ出る速さ。リニア：一定 · イーズ：ゆっくり出発 · クイック：勢いよく出発 · スムーズ：前後のキーに合わせて速さをつなぐ · ホールド：次のキーまで値をそのまま。影響：その変化が区間のどれだけにかかるか。',
    'keyPathHelp':
        '位置がこのキーを通る道の形。リニア：キーで折れる · ベジェ：前後のハンドルがそれぞれの向き · 連続ベジェ：二つのハンドルが一直線につながる · 自動ベジェ：前後のキーに合わせてなめらかに曲がる。',
    'keyRovingHelp':
        'パス上の位置はそのままに、キーが時間を手放す。時間を持つ前後のキーの間で、速さが均一になるフレームへ自動で移る（After Effects の Rove Across Time）。最初と最後のキーはロービングしない。',
    'cameraPath': 'カメラパス',
    'cameraPathOff': 'オフ',
    'cameraPathSpace': '空間',
    'cameraPathSpaceTime': '空間＋時間',
    'cameraPathAllKeys': '全キー',
    'cameraPathAroundPlayhead': '再生ヘッド周辺',
    'cameraPathTickEvery': '点の間隔',
    'cameraPathAround': '前後',
    'fxSettings': 'Fx設定',
    'motionPath': 'モーションパス',
    'convertLinkedCutTitle': '兼用カットに変換',
    'convertLinkedCutBodyTemplate':
        '「{cut}」（原本）を別のカットとリンクします。同じ名前のレイヤーが'
        '1枚の共有画になります。',
    'convertLinkedCutTargetLabel': 'リンクするカット',
    'convertLinkedCutLinksHeading': 'リンクするレイヤー',
    'convertLinkedCutReplacedTemplate':
        '「{cut}」の次の作画が原本のもので置き換わります（原本優先）。',
    'convertLinkedCutReplacedHeading': '置き換わる作画',
    'convertLinkedCutSettingsHeading': '置き換わるレイヤー設定',
    'convertLinkedCutKeysHeading': '置き換わるキー',
    'convertLinkedCutJoiningTemplate': '作画 {count} 枚が共有セットに加わります。',
    'convertLinkedCutTargetGainsHeadingTemplate': '「{cut}」に追加されるレイヤー',
    'convertLinkedCutOriginGainsHeading': 'このカットに追加されるレイヤー',
    'convertLinkedCutNothing':
        'リンクするものがありません — 既に完全にリンク済みか、共有できる'
        '作画レイヤーがありません。',
    'convertLinkedCutUndoNote': '元に戻すと、変換で変わったカットがすべて復元されます。',
    'convertLinkedCutResizeFirst':
        'カンバスサイズが異なります。兼用カットはカンバスを共有するため'
        'このカットは元のカットのサイズに変更されます。元に戻すと復元されます。',
    'guideKindSymmetry': '対称',
    'guideKindPerspective': 'パース',
    'guideDelete': 'ガイドを削除',
    'guideShow': 'カンバスに表示',
    'guideActsOn': '線に効いている',
    'guideActsOff': '効いていない',
    'guideLibraryEmpty': 'このカットにはまだガイドがありません',
    'noGuideSelected': 'ガイド未選択',
    'guideLineCount': '線の数',
    'guideMirrorMode': '線対称',
    'guideMirrorModeOn': 'コピーが左右反転します（本当の鏡）。',
    'guideMirrorModeOff': 'コピーは回転のみ — 反転しません。',
    'guideEyeLevelShow': 'アイレベルを表示',
    'guideEyeLevel': 'アイレベル',
    'guideVisibleLabel': '表示',
    'guideColor': '色',
    'guideConstrainToEyeLevel': '消失点をアイレベル上に固定',
    'guideConstrainToEyeLevelNote': '次のドラッグに効きます。すでに置いたものは動きません。',
    'guideVanishingPoint': '消失点',
    'guideVanishingPointAtInfinity': '平行（無限遠）',
    'guideAddVanishingPoint': '新規消失点',
    'guideDeleteVanishingPoint': '消失点を削除',
    'guideParallel': '平行',
    'guideParallelAngle': '角度',
    'guideLineDensity': '線の密度',
    'guideRasterize': 'ラスタライズ',
    'referenceStrokeRasterizeAsk': '参照された状態です。ラスタライズしますか？',
    'closeProjectTitle': 'プロジェクトを閉じますか？',
    'shortcutAction.file-new': '新規プロジェクト',
    'untitledProjectTab': '無題 {n}',
    'fileOpenInAnotherTab': 'そのファイルは別のタブで開いています。',
    'openNewerFormat': '新しいバージョンの Anicel で保存されたプロジェクトのため開けません。',
    'openOlderFormatTemplate':
        '形式 {saved} のプロジェクトのため開けません（この Anicel が開けるのは形式 {oldest} からです）。',
    'openedNewerFormat':
        '新しいバージョンの Anicel で保存されたプロジェクトです。このバージョンが知らない部分は表示されないことがあります。元のファイルを守るため、保存先は新しく選びます（表示されない部分はそこに保存されません）。',
    'closeProjectBody': '閉じる前に変更を保存しますか？',
    'closeProjectVanishedBody':
        'このプロジェクトのファイルがなくなっています。このまま閉じると、その中にしか'
        'ない絵も一緒に失われます。「保存」すると、今開いているものを元の場所に'
        '書き直します。',
    'commonDontSave': '保存しない',
    'commonSaveAs': '名前を付けて保存',
    'saveAsTitle': '名前を付けて保存',
    'saveProgressRunning': '保存中…',
    'savePrepareRunning': '準備中…',
    'saveStepKeepingLeftBehind': '外したメディアを退避中…',
    'saveStepPressing': '変更したセルを圧縮中…',
    'saveStepProject': 'プロジェクトを書き込み中…',
    'saveStepCels': 'セルを書き込み中…',
    'saveStepChecking': '格納するファイルを確認中…',
    'saveStepMedia': 'メディアを書き込み中…',
    'saveStepConforms': '再生用に変換した音声を書き込み中…',
    'saveStepFonts': 'フォントを書き込み中…',
    'saveStepCompacting': 'ファイルの空きを詰めています…',
    'saveStepHandingBack': '元の書類にファイルを渡しています…',
    'openProgressRunning': '読み込み中…',
    'openWaitingCloudTemplate': 'クラウドから受信中 · {sec}秒',
    'openWaitingReadingTemplate': 'ファイルを読み込み中 · {sec}秒',
    'resizeProgressRunning': 'サイズ変更中…',
    'bakeProgressRunning': 'ラスタライズ中…',
    'pasteProgressRunning': 'ペースト中…',
    'duplicateProgressRunning': '複製中…',
    'workProgressRunning': '処理中…',
    'pictureTradeTitle': '作画の入れ替え',
    'neverSavedOnTheCanvas': 'まだ一度も保存していません',
    'unsavedAutosaveTitle': 'プロジェクトを保存',
    'unsavedAutosaveBody':
        'このプロジェクトはまだ一度も保存されていないため、自動保存の書き込み'
        '先がありません。ファイルを選べば、以降は自動保存が守ります。',
    'commonNotNow': '後で',
    'topStripProject': 'プロジェクト',
    'topStripSettings': '設定',
    'menuPlay': '再生',
    'menuPause': '一時停止',
    'shortcutAction.file-open': 'ファイルを開く',
    'shortcutAction.file-open-folder': 'フォルダを開く',
    'shortcutAction.file-open-photos': 'フォトライブラリから開く',
    'shortcutAction.file-open-camera': 'カメラで撮って開く',
    'shortcutAction.file-open-clipboard': 'クリップボードから開く',
    'shortcutAction.file-export': '書き出し',
    'shortcutAction.edit-keyboard-shortcuts': 'キーボードショートカット',
    'shortcutAction.edit-preferences': '環境設定',
    'shortcutAction.work-settings': '作品設定',
    'menuAction.file-save-as': 'プロジェクト(.anicel)',
    'menuAction.file-open': 'ファイル',
    'menuAction.file-open-photos': 'フォトライブラリ',
    'menuAction.file-open-camera': 'カメラ',
    'menuAction.file-open-clipboard': 'クリップボード',
    'menuAction.project-settings': 'プロジェクト設定',
    'shortcutAction.cut-create-linked': '兼用カットを作成',
    'shortcutAction.cut-convert-linked': '兼用カットに変換',
    'shortcutAction.cut-split-into-one-project':
        'カットを新規プロジェクトに分離（全カットで1プロジェクト）',
    'shortcutAction.cut-split-each-into-a-project':
        'カットを新規プロジェクトに分離（カットごとに1プロジェクト）',
    'shortcutAction.cut-canvas-size': 'カンバスサイズ',
    'menuAction.window-panels': 'パネル',
    'shortcutAction.window-tool-rail-right': 'ツールバーを右端に',
    'shortcutAction.window-region-on-top': 'タイムライン領域を上に',
    'shortcutAction.window-brush-bar': 'ブラシバー',
    'shortcutAction.window-rail-tools-only': 'ツールバーはツールだけ',
    'shortcutAction.window-full-screen': '全画面表示',
    'shortcutAction.window-region-fold': 'タイムライン領域を畳む / 開く',
    'shortcutAction.window-reset-layout': 'ワークスペース配置をリセット',
    'menuAction.edit-debug': 'デバッグ',
    'shortcutAction.edit-debug-window': 'デバッグウィンドウ',
    'shortcutAction.help-about': 'Anicel について',
    'shortcutAction.help-send-feedback': 'フィードバックを送る',
    'fileOpenTitle': 'プロジェクトを開く',
    'fileStorageOffNotice':
        'ストレージへのアクセスがオフです — アプリフォルダの外にある'
        'ファイルには「すべてのファイル」の権限が必要です。',
    'fileOpenSettings': '設定を開く',
    'folderNoPathMessage':
        'クラウド上のドキュメントにはこの端末のファイルパスがないため、'
        '再リンクできません。',
    'replaceFileTitle': 'ファイルを置き換えますか？',
    'replaceFileMessageTemplate': '{name} はここに既にあります。',
    'replaceFilesTitle': 'ファイルを置き換えますか？',
    'replaceFilesMessage': '{n}ファイルがここに既にあります。',
    'commonReplace': '置き換え',
    'folderNoPathTitle': 'この場所にはファイルパスがありません',
    'folderStorageOffTitle': 'ストレージへのアクセスがオフです',
    'folderPickUnavailable': 'フォルダー選択を開けませんでした。',
    'placeRefused': 'その場所がファイルを受け付けませんでした。',
    'photoCameraOff': 'このアプリではカメラがオフになっています。',
    'photoNoCamera': 'このデバイスにはカメラがありません。',
    'photoWindowUnavailable': '写真の画面を開けませんでした。',
    'recentProjectsTitle': '最近使ったプロジェクト',
    'recentReconnect': '再接続',
    'sortAscending': '昇順',
    'canvasSizeTitle': 'カンバスサイズ',
    'cameraSizeTitle': 'カメラサイズ',
    'canvasWidthLabel': '幅（px）',
    'canvasHeightLabel': '高さ（px）',
    'canvasSizePresets': 'プリセット',
    'canvasAdjustOnCanvas': 'カンバスで調整',
    'cameraRatioFree': '自由',
    'cameraRatioCurrent': '今の比率',
    'commonResize': 'サイズ変更',
    'inputPressureCurve': '筆圧カーブ',
    'inputCurveFastStrokes': '速い線を曲線でつなぐ',
    'inputPenByItsReports': 'タブレットの信号を直接読む',
    'inputPenByItsReportsHelp':
        '実験的な機能です。ドライバがならす前のタブレットの信号を直接読み、'
        '線がペンにより早くついてきます。初めてオンにしたときは、信号の読み方が'
        'わかるまで15ストロークほどは今までどおりです。読み方がわからない'
        'タブレットや、ペンがマウスとして届くときは、オンにしても変わりません。'
        '線がずれたり筆圧がおかしいときはオフにしてください。',
    'inputCanvasHeading': 'カンバス',
    'inputRightClick': '右クリック / ペンのサイドボタン',
    'inputWheelClick': 'ホイールクリック / ペンの上ボタン',
    'inputPenTail': 'ペンのお尻（ペンを裏返す）',
    'inputCanvasTouchHeading': 'カンバスのタッチ',
    'inputIgnoreTouch': 'タッチをすべて無視',
    'inputDragOneFinger': '1本指ドラッグ',
    'inputDragTwoFingers': '2本指ドラッグ',
    'inputDragThreeFingers': '3本指ドラッグ',
    'inputExtraFinger': '追加指モディファイア',
    'inputExtraFingerHelp':
        'ジェスチャーの途中で指を足すと動作が制限されます — ズーム・回転・'
        'サイズのスナップ、フレームの微送り。',
    'inputFingersDecideAfter': '指の確定時間',
    'inputFingersDecideAfterHelp':
        '指を動かさずにこの時間置いておくと、その本数の動作に決まります。'
        'そのあとに足した指はモディファイアです。オフ：動かしたときだけ'
        '決まります。',
    'inputStrokeFinger': '指ストロークモディファイア',
    'inputStrokeFingerHelp':
        '描いている間、別の指を画面に置いているとストロークが最も近い '
        '45° 方向に固定されます(Shift と同じ)。',
    'inputCurveFingerStarts': '指で描く線の描き始めを曲線でつなぐ',
    'inputCurveFingerStartsHelp': '線の最初の部分が少し遅れて表示されます。',
    'inputFlipHaptics': 'フリップの触覚フィードバック',
    'inputFlipHapticsHelp':
        'フリップが別の絵に着地するたびに小さく振動します。空白の上では'
        '鳴らず、振動子のない機器では何も起きません。',
    'inputTwoFingerRotation': '2本指の回転',
    'inputTwoFingerRotationHelp':
        'OFF：ナビゲートは移動とズームのみになります（回転ボタンと'
        'ショートカットは残ります）。',
    'inputRotationLock': 'モディファイアで回転をロック',
    'inputRotationLockHelp':
        'ON：追加指が角度を固定します（移動＋スナップズームのみ）。'
        'OFF（既定）：角度をスナップします。',
    'inputRotationSnap': '回転スナップ',
    'inputZoomSnaps': 'ズームスナップ（%）',
    'inputZoomCeiling': '最大ズームをロック（%）',
    'inputTabletHeading': 'タブレットサービス',
    'inputTabletStandard': '標準（既定）',
    'inputTabletStandardHelp': 'OSのポインタ経路（Windows Ink）— 最新ドライバや内蔵ペンに適します。',
    'inputTabletWintab': 'Wintab',
    'inputTabletWintabHelp':
        'タブレットドライバから直接筆圧を読みます — ペンが筆圧なし、または'
        'タッチ／マウスとして届くときの逃げ道です。',
    'inputTabletAutoDemoted':
        'Standard に戻しました：Wintab 経路ではペンがウィンドウに'
        '届かなくなっていました。',
    'dragActionFlip': 'めくり（フレーム / レイヤー）',
    'dragActionScreen': '画面（移動・ズーム・回転）',
    'dragActionBrushSize': 'ブラシサイズ',
    'dragActionDraw': 'タッチで描画',
    'commonNone': 'なし',
    'mapEyedropper': 'スポイト',
    'mapEraser': '消しゴム',
    'mapPan': '手のひら',
    'mapUndo': '元に戻す',
    'mapRedo': 'やり直す',
    'holdReturnToTool': 'ツールに戻る',
    'holdKeep': '保持',
    'macMenuHide': 'Anicel を隠す',
    'macMenuQuit': 'Anicel を終了',
    'prefsTitle': '環境設定',
    'prefsInput': '入力',
    'prefsAutosave': '自動保存',
    'prefsAudio': 'オーディオ',
    'prefsLanguage': '言語',
    'prefsAccent': 'アクセントカラー',
    'prefsDisplay': '表示',
    'prefsSystem': 'システム',
    'prefsMemory': 'メモリ',
    'memoryProcessTotal': 'このアプリのRAM使用量',
    'memoryGpuTotal': 'このアプリのVRAM使用量',
    'memoryTracked': '内訳がわかる分',
    'memoryUntracked': 'その他(エンジン・Dart・フォント)',
    'memoryAvailable': 'まだ使える分',
    'memoryPinned': '画面に表示中の絵',
    'memoryDeviceTotal': 'デバイスのメモリ',
    'memoryAllowance': 'アプリの割り当て',
    'memoryAllowanceAutomatic': '自動の割り当てに戻す',
    'memoryRam': 'RAM',
    'memoryVram': 'VRAM',
    'memoryRamSharedWithGpu': 'GPUと共用',
    'memoryDeviceVram': 'デバイスのVRAM',
    'memoryBudget': 'OSの予算',
    'memoryVramUntracked': 'その他(エンジン・ドライバ)',
    'memoryUnderAllowance': 'アプリの割り当ての内',
    'memoryItemDrawings': '作画の原本',
    'memoryItemSheetInk': '用紙の手書き',
    'memoryItemUndo': '取り消し履歴',
    'memoryUndoStepsTemplate': '{n}回',
    'memoryPlaybackCache': '再生キャッシュ',
    'memoryPlaybackCacheTemplate': '{n}秒',
    'memoryPlaybackCacheHelp':
        '再生ヘッドから何秒先までの絵を前もって作っておくかです。それより先は作りません。長いほど再生が途切れにくくなりますが、メモリとCPUを多く使います。',
    'memoryItemFramePictures': '描画キャッシュ',
    'memoryItemBrushTips': 'ブラシ先端',
    'memoryItemPanelRasters': 'パネルのラスター',
    'memoryItemViewerPages': 'ビューアのページ',
    'memoryItemImageCache': '画像キャッシュ',
    'memoryItemStoryboardThumbnails': 'サムネイル',
    'memoryItemSheetImages': '用紙の画像',
    'memoryItemTextImages': '文字の画像',
    'memoryItemStrokePreviews': 'ストロークのプレビュー',
    'memoryItemTimelineTiles': 'タイムラインのタイル画像',
    'memoryItemMoviePictures': '参照動画のフレーム',
    'memoryItemMovieDecoders': '参照動画のデコーダー',
    'memoryItemTileImages': 'カンバスのタイル画像',
    'memoryItemEngineScratch': '描画エンジンの作業バッファ',
    'memoryItemGpuInSystem': 'RAM上のGPUメモリ',
    'memoryOutsideAllowance': 'アプリの割り当ての外',
    'memoryUndoStepsHelp':
        '取り消せるように残しておく編集の数です。いっぱいになると一番古いものから消えます。',
    'memoryAllowanceHelp':
        'アプリの割り当ての内にある項目が合わせて使える上限です。それらの項目でこれを分け合います。',
    'memoryBudgetHelp':
        'OSがこのアプリにGPU専用メモリで割り当てる予算です。超えるとOSはこのアプリの画像をRAMへ移します。',
    'memoryDeviceTotalHelp':
        'この機器のRAMの総量です。',
    'memoryDeviceVramHelp':
        'この機器のGPUがRAMとは別に持つ専用メモリの総量です。',
    'memoryProcessTotalHelp':
        'OSがこのアプリ自身のものとして数えるメモリです。タスクマネージャーやアクティビティモニタがこのアプリに表示する数と同じです。',
    'memoryGpuTotalHelp':
        'このアプリが使っているGPU専用メモリの量で、OSが数えた値です。',
    'memoryTrackedHelp':
        'このアプリの使用量のうち、下の項目で内訳がわかる分、つまり項目の合計です。バーの強調色の部分です。',
    'memoryAvailableHelp':
        'このアプリがまだ使えるメモリで、OSが示す値です。Windows・Linux・Androidではこの機器の空きRAM、Apple製品ではOSがこのアプリにまだ許す量です。',
    'memoryVramAvailableHelp':
        'GPU専用メモリのOSの予算のうち、残っている量です。',
    'memoryRamSharedWithGpuHelp':
        'この機器のGPUは専用メモリを持たずRAMを共用します。GPUが持つ画像もこのRAMで数えます。',
    'memoryUntrackedHelp':
        'このアプリの使用量のうち、どの項目にも入らない分です。Flutterエンジン、Dartのヒープ、フォントなどです。',
    'memoryVramUntrackedHelp':
        'このアプリのGPU専用メモリの使用量のうち、どの項目にも入らない分です。フレームワーク・ドライバー・エンジンが持つ画像や作業バッファです。',
    'memoryUnderAllowanceHelp':
        'アプリの割り当てが上限をかける項目です。これらの項目で割り当てを分け合います。',
    'memoryOutsideAllowanceHelp':
        'アプリの割り当てが上限をかけない項目と、どの項目にも入らない分です。',
    'memoryItemDrawingsHelp':
        'メモリにある、描いたセルのピクセルです。移動や変形のために持ち上げたピクセル、クリップボードの絵、描き直せるよう残した記録もここで数えます。',
    'memoryItemSheetInkHelp':
        '用紙の手書き(コンテ用紙・カット袋・タイムシート・ビューア)のうち、メモリにある分です。',
    'memoryItemUndoHelp':
        '取り消しのために残した編集と、もう一度置くために持っている一画が使うメモリです。',
    'memoryItemFramePicturesHelp':
        '画面と再生のために作ったフレームの絵で、描き直さずにまた見せるために持っています。括弧の中は、そのうちいま画面に表示している分で、表示している間は手放しません。',
    'memoryItemBrushTipsHelp':
        'ブラシ先端の画像と、切り取りツールが先端として持っている切れ端です。',
    'memoryItemPanelRastersHelp':
        '中身が変わらない間、パネルを一枚の静止画として持っているものです。描き直さないためです。',
    'memoryItemViewerPagesHelp':
        'ビューア・書き出しのプレビュー・読み込みのプレビューが表示のために描いたページで、また見せるために持っています。',
    'memoryItemImageCacheHelp':
        'Flutter自身の画像キャッシュで、アプリに入っている画像ファイルを読み込んだものです。',
    'memoryItemStoryboardThumbnailsHelp':
        'コンテのサムネイルです。コマごとの絵と、大きい行が見せるセルの絵です。',
    'memoryItemSheetImagesHelp':
        '用紙に置いた画像です。ロゴ、表紙の絵、手書きの上の写真などです。',
    'memoryItemTextImagesHelp':
        '一度なめらかな絵として焼いて、その後はそこから描く文字です。縮小した用紙の台詞のように、毎回きれいに描けないほど小さく詰めた文字です。',
    'memoryItemStrokePreviewsHelp':
        'ブラシ一覧がプリセットごとに見せる見本のストロークです。',
    'memoryItemTimelineTilesHelp':
        'タイムラインの絵です。行のタイル、フレームのグリッドがそれを見せるテクスチャ、グリッドがフレームの間に持っているものです。',
    'memoryItemMoviePicturesHelp':
        '参照動画から、表示するためにデコードしたフレームの絵です。',
    'memoryItemMovieDecodersHelp':
        '読むために開いている参照動画の、デコーダーのバッファです。',
    'memoryItemTileImagesHelp':
        'GPU上のカンバスの絵です。描いたタイルごとの絵、それを収めるエンジンのページ、作業中の選択範囲・塗りつぶし・ストロークの絵です。',
    'memoryItemEngineScratchHelp':
        '描画エンジンの作業バッファです。これまでで一番大きい作業に合わせて大きくなり、その大きさを保ちます。',
    'memoryItemGpuInSystemHelp':
        'RAMに置かれたGPUのメモリです。このアプリがGPUへ仕事を書き込み、結果を読み戻すバッファです。',
    'containerAreaSettings': '設定',
    'containerAreaDiagnostics': '診断ログ',
    'containerAreaSessionScratch': 'セッション作業領域',
    'containerTotal': '合計',
    'saveCelsLostTemplate':
        '保存しましたが、{count} 枚の絵を含められませんでした。それらが入っていたプロジェクトファイルが、開いている間に削除されました。',
    'saveCelsLostHeading': '該当する絵',
    'saveCelsLostGone': 'プロジェクトにもう無い絵',
    'saveCelsUnreadTemplate':
        '保存しましたが、{count} 枚の絵を読めず、除きました。その絵は未保存のまま残り、次の保存でもう一度試します。ファイルに前に保存した絵はそのままです。',
    'saveCelsLostRoomTemplate':
        '保存しましたが、{count} 枚の絵を含められませんでした。メモリが足りないときにアプリが自分の作業フォルダーへ退避しておいたそれらのコピーが、開いている間に削除されました。',
    'saveCelsLostRoomHeading': 'アプリが退避していた絵',
    'saveFailedTitle': '保存できませんでした',
    'saveFailedFileInUse':
        '別のプログラム（同期・ウイルス対策、またはこのファイルを開いているアプリ）がこのファイルを使っているため、書き換えられませんでした。',
    'saveFailedReadOnly': 'このファイルまたはフォルダーが読み取り専用のため、書き込めませんでした。',
    'saveFailedDiskFull': '保存先の空き容量が足りません。',
    'saveFailedLocationGone':
        '保存先にアクセスできません — ドライブが外されたか、ネットワークが切れたか、フォルダーが削除されました。',
    'saveFailedReplaceRefused': 'この場所（クラウド・ファイルアプリ）がファイルの置き換えを拒否しました。',
    'saveFailedEngineRead': 'グラフィックカードから絵を読み戻せなかったため、ファイルは変更していません。',
    'saveFailedEngineReadNoCopy':
        '失敗版も同じ読み戻しが必要なので作っていません — プログラムを閉じる前にもう一度保存してください。',
    'saveFailedUnknown': 'ファイルの書き込み中にエラーが起きました。',
    'saveFailedCopyKept':
        'ここまでの作業はアプリ内の失敗版に保存してあります。失敗版はプログラムを閉じると消えます — 残すには「失敗版をバックアップ…」で好きな場所に保存してください。',
    'saveFailedNoCopy': '失敗版も作れませんでした — 「名前を付けて保存」で別の場所に保存してください。',
    'saveFailedRetry': '原因がなくなってからもう一度保存すると、元のファイルに保存されます。',
    'saveFailedDetailsHeading': '詳細',
    'saveFailedCopyLineTemplate': '失敗版: {path}',
    'saveFailedErrorLineTemplate': 'エラー: {error}',
    'shortcutAction.file-back-up-failed-copy': '失敗版をバックアップ',
    'failedCopyPickTitle': 'バックアップする失敗版',
    'failedCopyVanishOnClose': '失敗版はプログラムを閉じると消えます。',
    'failedCopyBackingUp': 'バックアップ中…',
    'closeProjectFailedCopyBody':
        'このプロジェクトが保存できなかった作業はアプリ内の失敗版にしかなく、失敗版はプログラムを閉じると消えます。「保存」すると同じファイルにもう一度書き込みます。別の場所に残すには「キャンセル」して、ファイルメニューの「名前を付けて保存」か「失敗版をバックアップ…」を使ってください。',
    'projectFileVanished':
        'このプロジェクトのファイルが見つかりません — 削除か移動された可能性があります。ゴミ箱に残っていれば今すぐ戻してください。保存済みの絵はそのファイルの中にしかありません。',
    'unreadCelTitle': '絵を読めませんでした',
    'unreadCelHeading': '読めなかった絵',
    'unreadCelStillUnread': 'まだ読めませんでした',
    'unreadCelLastSavedUnread': '最後の保存版も読めませんでした',
    'unreadCelFromHistoryFailed': '履歴から復元できませんでした',
    'unreadCelsOnTheCanvasTemplate': '読めなかった絵 {count}',
    'changedCelsOnTheCanvasTemplate': 'データが変わった絵 {count}',
    'changedCelTitle': '保存したときと違う絵です',
    'changedCelHeading': 'データが変わった絵',
    'changedCelWhy':
        'プロジェクトファイルの中にあるこの絵のデータが、保存した後に変わっています。ディスクの不良や、正しく写せなかったコピーで起こります。読めたまま表示しているので、一部が保存したものと違うことがあります。',
    'changedCelAsItIs': 'このまま使う',
    'changedCelAsItIsTip': '今見えている絵をこの絵として使います。次の保存で新しく書き、もう知らせません。',
    'changedCelResetTip': 'この絵を空の絵からやり直します。今見えている絵は失われ、この絵の取り消し履歴も切れ、元に戻すでは戻りません。',
    'changedCelCancelTip': '何も変えません。知らせは残ります。',
    'unreadCelFileGone': 'この絵が入っているプロジェクトファイルがありません — 削除されたか移動されました。',
    'unreadCelFileBusy': 'この絵が入っているプロジェクトファイルはありますが、読み直しても読めません。',
    'unreadCelFileTorn': 'プロジェクトファイルの中にあるこの絵のデータが壊れていて、読み直しても読めません。',
    'unreadCelRoomGone':
        'メモリが足りないときにアプリが自分の作業フォルダーへ退避しておいたこの絵のコピーがありません。',
    'unreadCelRoomBusy':
        'メモリが足りないときにアプリが自分の作業フォルダーへ退避しておいたこの絵のコピーはありますが、読み直しても読めません。',
    'unreadCelMovieGone': 'この絵は動画の1コマですが、その動画ファイルがありません — 削除されたか移動されました。',
    'unreadCelMovieUnread':
        'この絵は動画の1コマですが、この端末ではその動画を読めません。メディアビューアで開くと理由が表示されます。',
    'unreadCelReadAgain': '読み直す',
    'unreadCelReadAgainToDraw':
        '失うものはありません。読めればこの画面が閉じ、その絵にそのまま描けます。読めなければ画面は残ります。',
    'unreadCelReadAgainToExport':
        '失うものはありません。読めればその絵を入れて書き出しを続けます。読めなければ画面は残ります。',
    'unreadCelReadAgainToCarryOn':
        '失うものはありません。読めればこの画面が閉じ、押した操作を続けて終えます。読めなければ画面は残ります。',
    'unreadCelCancelTakeTip': '何も変えません。クリップボード・絵・参照はそのままです。',
    'unreadCelLastSaved': '最後の保存版を読み込む',
    'unreadCelLastSavedTip':
        'この絵を最後に保存したときの絵に置き換えます。その保存のあとにこの絵にした作業は失われ、元に戻すでは戻りません。',
    'unreadCelNoLastSavedTip': 'プロジェクトファイルにこの絵の保存版がありません — 一度も保存されていない絵です。',
    'unreadCelFromHistory': '履歴から復元',
    'unreadCelFromHistoryTip': '取り消し履歴が最後に残したこの絵に戻します。履歴はそのまま残ります。',
    'unreadCelHistoryOnDiskTip': '取り消し履歴がこの絵をメモリではなくディスクに置いているため、ここからは復元できません。',
    'unreadCelNoHistoryTip': '取り消し履歴にこの絵の操作がありません。',
    'unreadCelClearUndo': '取り消し履歴を消去',
    'unreadCelClearUndoTip': '絵は今のまま残ります。これより前には戻せなくなります。',
    'unreadCelClearRedo': 'やり直し履歴を消去',
    'unreadCelClearRedoTip': '絵は今のまま残ります。これより先はやり直せなくなります。',
    'unreadCelReset': '初期化',
    'unreadCelResetTip': 'この絵を空の絵からやり直します。読めなかった絵は失われ、この絵の取り消し履歴も切れ、元に戻すでは戻りません。',
    'unreadCelCancelTip': '何も変えません。絵はそのままにし、次に描くときにもう一度読みます。',
    'unreadCelLeaveOut': '除いて書き出す',
    'unreadCelLeaveOutTip':
        'この絵を除いたまま書き出しを続け、終わったら抜けたものを知らせます。プロジェクトの絵はそのままです。',
    'unreadCelSaveWithout': '除いて保存',
    'unreadCelSaveWithoutTip':
        'ほかはすべて保存し、抜けたものを知らせます。この絵は未保存のまま残り、次の保存でもう一度試します。ファイルに前に保存した絵はそのままです。',
    'unreadCelReadAgainToSave': '失うものはありません。読めればその絵を入れて保存を続けます。読めなければ画面は残ります。',
    'unreadCelCancelSaveTip': '何も書き込みません。ファイルは前のまま、作業は未保存のまま残ります。',
    'gpuRefusedNotice':
        'グラフィックカードが処理を完了できませんでした。直前の操作が反映されていない可能性があります。保存してからプログラムを再起動してください。',
    'gpuTooLargeNotice':
        'エフェクトか絵が、このグラフィックカードが一度に描ける大きさを超えているため、描けませんでした。エフェクトの値を下げればまた描かれます。',
    'refusedFrameTitle': 'フレームを描けませんでした',
    'refusedFrameHeading': '描けなかったフレーム',
    'refusedFrameWhy': 'グラフィックカードがこのフレームを描けませんでした。メモリが足りない可能性があります。',
    'refusedFrameDrawAgain': '描き直す',
    'refusedFrameDrawAgainTip': '失うものはありません。このフレームをもう一度描きます。描けなければ警告は残ります。',
    'refusedFrameDrawAgainToExport':
        '失うものはありません。描ければそのフレームを入れて書き出しを続けます。描けなければもう一度尋ねます。',
    'refusedFrameLeaveOutTip':
        'このフレームを除いたまま書き出しを続け、終わったら抜けたものを知らせます。動画ではその位置が何もない画面になります。プロジェクトはそのままです。',
    'gpuStartedAgainNotice':
        'グラフィックカードが再起動しました。そのまま作業を続けられます。'
        '描いていたストロークは反映されていない可能性があります。',
    'gpuWentUnsaid':
        '原因は特定できませんでした。よくある原因は、グラフィックドライバーの更新、'
        'スリープからの復帰、ドライバーのエラーです。',
    'gpuWentByMemory': '原因：グラフィックメモリが不足しました。',
    'gpuWentByThisApp':
        '原因：このプログラムが送った処理をグラフィックカードが完了できなかった'
        '可能性が高いです。',
    'gpuWentByRemoval':
        '原因：グラフィックドライバーが更新されたか、グラフィックカードが無効化または'
        '取り外された可能性が高いです。このプログラムが原因ではありません。',
    'gpuWentByReset':
        '原因：グラフィックカードが不正な命令を受けてリセットされました。'
        'このプログラムによるものか、他のプログラムによるものかは特定できませんでした。',
    'gpuWentByDriver': '原因：グラフィックドライバーの内部でエラーが発生しました。',
    'screenWentTitle': '画面を描くグラフィックデバイスが停止しました。',
    'screenWentMessage':
        '画面はこれ以上描画されません。「保存して再起動」を押すと、開いているプロジェクトをすべて保存してから、同じプロジェクトでプログラムを起動し直します。',
    'screenWentSaveAndRestart': '保存して再起動',
    'screenWentQuitWithoutSaving': '保存せずに終了',
    'screenWentNotSaved': '保存できなかったプロジェクトがあるため、再起動しませんでした。',
    'screenWentStrokesLost':
        '最後の描画の一部を復元できませんでした。次のプロジェクトはファイルに保存せず別に残しました。再起動後に開くかどうか確認します。',
    'screenWentNotStarted':
        'プログラムを再起動できませんでした。プロジェクトは保存されています。プログラムを閉じてから起動し直してください。',
    'uiScaleLabel': 'UIの大きさ',
    'colorModeLabel': 'カラーモード',
    'colorModeDark': 'ダーク',
    'colorModeLight': 'ライト',
    'stripGroundLabel': 'ツールバーの背景',
    'blockFrameLinesLabel': 'ブロック内のフレーム線',
    'unnamedMarkLabel': '名前のないブロックのマーク',
    'drawingCursorLabel': 'カーソル',
    'drawingCursorBrush': 'ブラシ',
    'drawingCursorPen': 'ペン',
    'drawingCursorCrosshair': '十字',
    'cursorHandLabel': 'カーソルの向き',
    'cursorHandRight': '右利き',
    'cursorHandLeft': '左利き',
    'cameraLookLabel': 'カメラ画質',
    'cameraLookSmooth': '最高',
    'canvasScrollbarsLabel': 'カンバスのスクロールバー',
    'cameraLookFitted': 'ドラフト',
    'accent1Help': '選択・再生ヘッド・オンの状態に使われます。',
    'sheetFormatTitle': 'シート書式',
    'sheetFieldTitle': 'タイトル',
    'sheetFieldEpisode': '話数',
    'sheetFieldScene': 'シーン',
    'sheetFieldCut': 'カット',
    'sheetFieldTime': 'タイム',
    'sheetFieldName': '作画者',
    'sheetFieldSheet': 'シート',
    'workSettingsTitle': '作品設定',
    'workSettingsStaff': 'スタッフ設定',
    'workLogo': '会社ロゴ',
    'workCover': '表紙の絵',
    'staffWorker': '作業者',
    'namesUsed': 'プロジェクトで使った名前',
    'sheetVisibleBoxes': '表示する枠',
    'sheetStretchLineAction': '引き伸ばし線・ACTION',
    'sheetStretchLineCell': '引き伸ばし線・CELL',
    'sheetBookNamesShortened': 'BOOK名の繰り返し省略',
    'sheetStretchLineHelp': 'N コマを超える止め・× で次のコマから線を引く',
    'sheetStretchLineOn': 'あり',
    'sheetStretchLineOff': 'なし',
    'sheetPaper': 'シート用紙',
    'sheetFormsTitle': '会社用紙',
    'sheetFormsMine': 'マイ用紙',
    'sheetFormImport': '用紙を読み込む…',
    'sheetFormExport': '書き出し…',
    'sheetFormBroughtTemplate': '用紙「{name}」を追加しました。',
    'sheetFormFitTitle': '用紙を合わせる',
    'sheetFieldNone': 'なし',
    'sheetFormHeaderGroup': 'ヘッダー',
    'sheetFormBoxWidth': '幅',
    'sheetFormBoxAdd': '欄を追加',
    'sheetFormBoxRemove': '欄を削除',
    'sheetFormNumber.infoLeft': '左',
    'sheetFormNumber.infoTop': '上',
    'sheetFormNumber.infoTitle': '見出しの高さ',
    'sheetFormNumber.infoBody': '欄の高さ',
    'sheetFormMemoGroup': 'メモ欄',
    'sheetFormLogoGroup': 'ロゴ',
    'sheetFormNumber.memoLeft': '左',
    'sheetFormNumber.memoTop': '上',
    'sheetFormNumber.memoWidth': '幅',
    'sheetFormNumber.memoHeight': '高さ',
    'sheetFormNumber.logoLeft': '左',
    'sheetFormNumber.logoTop': '上',
    'sheetFormNumber.logoWidth': '幅',
    'sheetFormNumber.logoHeight': '高さ',
    'sheetFormSampleName': '名前',
    'sheetFormSampleDialogue': 'セリフ',
    'sheetFormSampleMemo': 'メモ',
    'sheetFormRefit': '合わせ直す…',
    'sheetFormPaperSize': '用紙',
    'sheetFormBodies': 'ブロック数',
    'sheetFormBodyGroup': '本体ブロック',
    'sheetFormColumnsGroup': '列',
    'sheetFormRowsGroup': '行',
    'sheetFormNumber.left': '左',
    'sheetFormNumber.top': '上',
    'sheetFormNumber.height': '高さ',
    'sheetFormNumber.gap': 'ブロック間',
    'sheetFormNumber.actions': 'ACTION数',
    'sheetFormNumber.actionWidth': 'ACTION幅',
    'sheetFormNumber.frameNumberWidth': '番号幅',
    'sheetFormNumber.dialogueWidth': 'セリフ幅',
    'sheetFormNumber.cells': 'CELL数',
    'sheetFormNumber.cellWidth': 'CELL幅',
    'sheetFormNumber.cameras': 'カメラ数',
    'sheetFormNumber.cameraWidth': 'カメラ幅',
    'sheetFormNumber.head': '見出し',
    'sheetFormNumber.row': '行の高さ',
    'sheetFormNumber.second': '1秒',
    'xdtsViewerRateRefused': 'XDTS Viewer は1秒を24コマで数えます — 24fps のプロジェクトのみ',
    'sheetRowsLeftOff': '{n}行が用紙に入らない',
    'sheetSixSecondsFull': '6秒シートは1ブロック{most}列まで — このカットは{n}列',
    'sheetThreeSeconds': 'Anicel 3秒',
    'sheetSixSeconds': 'Anicel 6秒',
    'sheetBrushAllow': 'ブラシを許可',
    'conteCoverPage': '表紙',
    'conteBlankPage': '白紙',
    'conteAddPanel': 'パネルを追加',
    'contePanelLength': 'パネル尺',
    'conteFormatTitle': 'コンテ用紙書式',
    'conteFrontIn': '入れる',
    'conteFrontOut': '入れない',
    'conteForm': '様式',
    'conteFormAnalog': 'アナログ',
    'conteFormDigital': 'デジタル',
    'conteOutline': '画面の黒枠',
    'conteOutlineOn': 'あり',
    'conteOutlineOff': 'なし',
    'conteFixedText': '固定テキスト',
    'conteCameraRoom': 'カメラワーク',
    'conteWordsSize': '内容・セリフの文字サイズ',
    'conteFont': 'フォント',
    'contePdfFontLeftOut': 'メーカーが文書への埋め込みを禁じているフォントのため、PDF ではアプリのフォントで出力されます。',
    'conteCameraRoomGrows': 'コマを広げる',
    'conteCameraRoomInCell': 'コマ内に収める',
    'conteCameraRoomAsSheet': '様式どおり',
    'conteCameraRoomAll': '全体設定',
    'conteCameraRoomCurrentCutTemplate': '現在のカット({name})',
    'conteCameraRoomSelectedCutsTemplate': '選択中のカット({count})',
    'envelopeFormatTitle': 'カット袋書式',
    'envelopeForm': '様式',
    'sheetModeNotation': '表記シート（リピート・止めの文字）',
    'sheetModeData': 'データシート（書き出しのまま）',
    'instructionsTitle': '指示記号',
    'instructionEditTooltip': '指示記号を編集',
    'instructionDeleteTooltip': '指示記号を削除',
    'instructionAddButton': '新規指示記号',
    'instructionDefTitle': '指示記号',
    'instructionDefNameLabel': '名前（FI、PAN など）',
    'instructionDefNameEmpty': '指示記号の名前を空にはできません。',
    'instructionEventEditTitle': '指示の編集',
    'instructionEventAddTitle': '新規指示',
    'instructionMarkLabel': '指示（記号）',
    'instructionStrengthLabel': '強さ',
    'instructionStrengthWeak': '弱',
    'instructionStrengthMedium': '中',
    'instructionStrengthStrong': '強',
    'instructionMarkNone': '（なし）',
    'instructionNameLabel': '名前（空欄なら記号名）',
    'instructionStartLabel': '始点名（A）',
    'instructionEndLabel': '終点名（B）',
    'instructionEditSetButton': '指示記号を編集',
    'instructionEditorIcon': 'アイコン',
    'instructionEditorColor': '色',
    'instructionEditorMark': '記号',
    'gpuPreferenceLabel': 'GPU',
    'gpuInUseLabel': '使用中のGPU',
    'gpuPreferenceHelp': 'GPU が複数あるコンピューターで、Anicel の起動時に Windows に求める GPU の種類。',
    'gpuPreferenceAuto': '自動',
    'gpuPreferenceLowPower': '省電力',
    'gpuPreferenceHighPerformance': '高パフォーマンス',
    'gpuPreferenceNextLaunch': '次回の起動から反映されます。',
    'gpuPreferenceNotOnMacOS': 'macOS では Anicel は GPU を選べません。',
    'gpuPreferenceDriverPicks': 'Linux ではグラフィックドライバーが GPU を選びます。',
    'gpuPreferenceOneGpu': 'このデバイスの GPU は 1 つです。',
    'fxPluginShareLabel': '外部 FX プラグインの処理上限',
    'fxPluginShareHelp':
        'インストールした FX プラグインが 1 ピクセルに使える処理の量。上限に達した描画は打ち切り、失敗として表示します。',
    'fxPluginShareTenThousand': 'とても低い (1万)',
    'fxPluginShareHundredThousand': '低い (10万)',
    'fxPluginShareMillion': '標準 (100万)',
    'fxPluginShareTenMillion': '高い (1,000万)',
    'fxPluginShareHundredMillion': 'とても高い (1億)',
    'fxPluginShareUncut': '打ち切らない',
    'systemStatusHelp':
        '各サブシステムが今どの実装で動いているかです。フォールバック経路でもアプリは動きますが、たいていは遅くなります — 詳しく知りたいときは名前で検索できます。',
    'systemLastRunStopped': '前回の実行はこの途中で止まりました: {what}',
    'framework.viewLicenses': 'ライセンスを表示',
    'framework.licenses': 'ライセンス',
    'framework.licenseCount': 'ライセンス: {n} 件',
    'framework.back': '戻る',
    'framework.cut': '切り取り',
    'framework.copy': 'コピー',
    'framework.paste': '貼り付け',
    'framework.selectAll': 'すべてを選択',
    'framework.lookUp': '調べる',
    'framework.searchWeb': 'ウェブを検索',
    'framework.share': '共有',
    'framework.scanText': 'テキストをスキャン',
    'runtimePath.audioImport': '音声読み込みのデコーダー',
    'runtimePath.videoExport': '動画書き出しのエンコーダー',
    'runtimePath.pdf': 'PDFの描画',
    'runtimePath.tileUpload': 'タイル画像のアップロード',
    'runtimePath.penTablet': 'ペンタブレットのドライバー',
    'runtimePathActive.audioImport.native':
        '内蔵 (symphonia WAV/FLAC/MP3/OGG/AAC-LC/ALAC、ほかは {host})',
    'runtimePathActive.videoExport.os': '{host} (H.264/AAC MP4)',
    'runtimePathActive.videoExport.ffmpeg': 'ffmpeg で代替',
    'runtimePathActive.pdf.pdfium': 'PDFium (pdfrx、Chromium のビルド済み)',
    'runtimePathActive.pdf.none': '読み込めていません — PDFの読み込みと表示はできません',
    'runtimePathActive.tileUpload.upload':
        'その場でアップロード (Impeller, decodeImageFromPixelsSync)',
    'runtimePathActive.tileUpload.draw': 'その場で描画 (Skia)',
    'runtimePathActive.penTablet.wintab': 'Wintab + OSのポインターイベント',
    'runtimePathActive.penTablet.noWintab':
        'OSのポインターイベントのみ (Windows Ink) — Wintabドライバーが見つかりません',
    'runtimePathActive.penTablet.os': 'OSのポインターイベント (このOSの標準)',
    'runtimePathDetail.audioImport':
        '音声ファイルは読み込むときに一度だけデコードします。WAV/FLAC/MP3/OGG と動画の AAC-LC・ALAC は内蔵のデコーダーが、それ以外 (HE-AAC、WMA) はOSのコーデックが読みます。',
    'runtimePathDetail.videoExport':
        'MP4の書き出しはOSのエンコーダーを使い、使えるときはハードウェアで行います。ffmpeg は、それがない環境 (Linux など) での代わりです。',
    'runtimePathDetail.pdf':
        'PDFのページは、アプリに同梱した PDFium (Chromium のPDFエンジン) で描きます。代わりの経路はなく、ないときは読み込みとビューアがそのことを表示します。',
    'runtimePathDetail.tileUpload':
        '描くたびに新しいタイルのピクセルが生まれ、カンバスはそれを画像にして表示します。Impeller はそのままアップロードし、Skia は画像に描いて渡します。どちらも同じフレームの中で、同じピクセルです。',
    'runtimePathDetail.penTablet':
        'Windowsでは、Wacom などの Wintab ドライバーが、OSのポインターイベントでは届かない情報 (ペンを浮かせたときのボタン、より細かい筆圧) を伝えられます。使うかどうかは「環境設定」▸「入力」▸「タブレットサービス」で決まります。',
    'shortcutShelf.canvas': 'カンバス',
    'shortcutShelf.tools': 'ツール',
    'shortcutShelf.blendModes': '合成モード',
    'shortcutShelf.selection': '選択',
    'shortcutShelf.edit': '編集',
    'shortcutShelf.view': '表示',
    'shortcutShelf.timeline': 'タイムライン・コンテ',
    'shortcutShelf.moves': 'ナビゲーション',
    'shortcutShelf.playback': '再生',
    'shortcutShelf.cutPill': 'カット',
    'shortcutShelf.layerPill': 'レイヤー',
    'shortcutShelf.framePill': 'フレーム',
    'shortcutShelf.fxPill': 'エフェクト',
    'shortcutShelf.sharedPill': '共用の編集',
    'shortcutShelf.colourEdit': '色編集',
    'shortcutShelf.layerHeader': 'レイヤーヘッダー',
    'shortcutShelf.timelineBar': 'タイムラインのバー',
    'shortcutShelf.brushToolBrushes': 'ブラシツールのブラシ',
    'shortcutShelf.eraserToolBrushes': '消しゴムツールのブラシ',
    'shortcutShelf.guides': 'ガイド',
    'shortcutShelf.toolModifiers': 'ツールの修飾キー',
    'shortcutShelf.texts': 'テキスト',
    'shortcutShelf.topStrip': '上部のバー',
    'shortcutShelf.file': 'ファイル',
    'shortcutShelf.settings': '設定',
    'shortcutShelf.panels': 'パネル',
    'shortcutShelf.debug': 'デバッグ',
    'shortcutPreset.clipStudio': 'CLIP STUDIO ベース',
    'shortcutPreset.tvpaint': 'TVPaint ベース',
    'shortcutAction.frame-previous': '前のフレーム',
    'shortcutAction.frame-next': '次のフレーム',
    'shortcutAction.drawing-previous': '前のブロック',
    'shortcutAction.drawing-next': '次のブロック',
    'shortcutAction.playback-toggle': '再生 / 一時停止',
    'shortcutAction.playback-to-start': '先頭へ',
    'shortcutAction.playback-loop-toggle': 'ループ / 1回再生',
    'shortcutAction.canvas-pan-hold': '移動（押している間）',
    'shortcutAction.canvas-rotate-hold': '回転（押している間）',
    'shortcutAction.canvas-line-hold': '直前のストロークから直線（押している間）',
    'shortcutAction.voice-record-toggle': '音声収録（開始/停止）',
    'shortcutAction.edit-undo': '元に戻す',
    'shortcutAction.edit-redo': 'やり直す',
    'shortcutAction.tool-brush': 'ブラシツール',
    'shortcutAction.tool-eraser': '消しゴムツール',
    'shortcutAction.tool-eyedropper': 'スポイトツール',
    'shortcutAction.eyedropper-hold': 'スポイト（押している間）',
    'shortcutAction.tool-modifier-constrain': '制約（一方向 · 45° · 比率）',
    'shortcutAction.tool-modifier-add-to-selection': '選択範囲に追加',
    'shortcutAction.tool-modifier-subtract-from-selection': '選択範囲から削除',
    'shortcutAction.tool-modifier-far-corner': '対角を基準に拡大・縮小',
    'shortcutAction.tool-modifier-from-centre': '中心から描く',
    'shortcutAction.tool-modifier-grab-text-box': '入力中にテキストの枠をつかむ',
    'shortcutAction.tool-fill': '塗りつぶしツール',
    'shortcutAction.tool-fill-bucket': '塗りつぶし',
    'shortcutAction.tool-text': 'テキストツール',
    'shortcutAction.tool-shape': '図形ツール',
    'shortcutAction.tool-guide': 'ガイドツール',
    'shortcutAction.brush-size-up': 'ブラシサイズを上げる',
    'shortcutAction.brush-size-down': 'ブラシサイズを下げる',
    'shortcutAction.guide-add-symmetry': '新規対称ガイド',
    'shortcutAction.guide-add-perspective': '新規パースガイド',
    'shortcutAction.tool-select': '選択ツール',
    'shortcutAction.tool-transform': '変形ツール',
    'shortcutAction.tool-transform-normal': '通常変形',
    'shortcutAction.tool-transform-free': '自由変形',
    'shortcutAction.tool-transform-mesh': 'メッシュワープ',
    'shortcutAction.tool-cut': '切り抜きツール',
    'shortcutAction.tool-cut-whole': '全体カット',
    'shortcutAction.tool-cut-whole-run': '全体カットを実行',
    'shortcutAction.tool-cut-stamp': 'スタンプ',
    'shortcutAction.selection-deselect': '選択解除',
    'shortcutAction.layer-up': 'レイヤーを上へ',
    'shortcutAction.layer-down': 'レイヤーを下へ',
    'shortcutAction.edit-confirm': '確定',
    'shortcutAction.selection-transform-cancel': '変形をキャンセル',
    'shortcutAction.transform-flip-horizontal': '変形を左右反転',
    'shortcutAction.transform-flip-vertical': '変形を上下反転',
    'shortcutAction.transform-reset': '変形をリセット',
    'shortcutAction.cut-stamp-reset': 'スタンプをリセット',
    'shortcutAction.onion-skin-toggle': 'オニオンスキンの切り替え',
    'shortcutAction.camera-view-toggle': 'カメラビューの切り替え',
    'shortcutAction.canvas-rotate-ccw': 'カンバス表示を左に回転',
    'shortcutAction.canvas-rotate-cw': 'カンバス表示を右に回転',
    'shortcutAction.canvas-flip-horizontal': 'カンバス表示を左右反転',
    'shortcutAction.canvas-flip-vertical': 'カンバス表示を上下反転',
    'shortcutAction.canvas-straighten': 'カンバス表示の傾きをリセット',
    'shortcutAction.canvas-fit': 'カンバス表示を画面に合わせる',
    'shortcutAction.canvas-reset-view': 'カンバスのズームをリセット（100%）',
    'shortcutAction.timeline-comma-1': '1コマに設定',
    'shortcutAction.timeline-comma-2': '2コマに設定',
    'shortcutAction.timeline-comma-3': '3コマに設定',
    'shortcutAction.timeline-comma-4': '4コマに設定',
    'shortcutAction.timeline-comma-n': 'Nコマに設定',
    'shortcutAction.frame-new-drawing': '新規フレーム',
    'shortcutAction.layer-add': '新規レイヤー',
    'shortcutAction.layer-color-toggle': 'レイヤーカラー',
    'shortcutAction.layer-color-presets-manage': 'レイヤーカラープリセットを管理',
    'shortcutAction.frame-blank-exposure': '空にする',
    'shortcutAction.frame-toggle-mark-one': '中割りマーク1',
    'shortcutAction.frame-toggle-mark': '中割りマーク2',
    'shortcutAction.frame-mark-every': '中割りマークを自動追加',
    'shortcutAction.frame-block-marker': 'ブロックマーカー',
    'shortcutAction.frame-strip-leading-zeros': '名前の先頭の0を削除',
    'shortcutAction.timeline-push-blocks': '押し出し（コマを開ける）',
    'shortcutAction.timeline-pull-blocks': '詰め（コマを詰める）',
    'shortcutAction.timeline-zoom-in': 'タイムラインを拡大',
    'shortcutAction.timeline-zoom-out': 'タイムラインを縮小',
    'shortcutAction.timeline-zoom-fit': 'タイムラインを全体表示',
    'shortcutAction.ruler-marker-edit': 'マーカーを追加／編集',
    'shortcutAction.timeline-orientation-toggle': 'タイムライン / Xシート',
    'shortcutAction.edit-cut': '切り取り',
    'shortcutAction.edit-copy': 'コピー',
    'shortcutAction.edit-paste-linked': 'リンクして貼り付け',
    'shortcutAction.edit-paste-independent': '独立して貼り付け',
    'shortcutAction.edit-unlink': 'リンクから独立',
    'shortcutAction.edit-delete': '削除',
    'shortcutAction.edit-duplicate': '複製',
    'shortcutAction.edit-merge': '結合',
    'shortcutAction.edit-replace-target-colour': '対象色変換',
    'shortcutAction.edit-replace-colour': '全体色変換',
    'shortcutAction.edit-clear-pixels': 'ピクセル消去',
    'shortcutAction.edit-binarize': '2値化',
    'shortcutAction.edit-delete-colour': '色削除',
    'shortcutAction.edit-keep-colour': '色残し',
    'shortcutAction.edit-cut-pixels': 'ピクセル切り取り',
    'shortcutAction.edit-copy-pixels': 'ピクセルコピー',
    'shortcutAction.edit-paste-pixels-above': 'ピクセルを上に貼り付け',
    'shortcutAction.edit-paste-pixels-below': 'ピクセルを下に貼り付け',
    'shortcutAction.edit-instance': '編集',
    'shortcutAction.edit-auto-name': '自動命名',
    'blendMode.passThrough': '通過',
    'blendMode.normal': '通常',
    'blendMode.color': '通常',
    'blendMode.behind': '背面',
    'blendMode.erase': '消去',
    'blendMode.darken': '比較（暗）',
    'blendMode.multiply': '乗算',
    'blendMode.colorBurn': '焼き込みカラー',
    'blendMode.lighten': '比較（明）',
    'blendMode.screen': 'スクリーン',
    'blendMode.colorDodge': '覆い焼きカラー',
    'blendMode.glowDodge': '覆い焼き(発光)',
    'blendMode.add': '加算',
    'blendMode.glowAdd': '加算(発光)',
    'blendMode.overlay': 'オーバーレイ',
    'blendMode.softLight': 'ソフトライト',
    'blendMode.hardLight': 'ハードライト',
    'blendMode.difference': '差の絶対値',
    'blendMode.exclusion': '除外',
    'blendMode.linearBurn': '焼き込み（リニア）',
    'blendMode.subtract': '減算',
    'blendMode.vividLight': 'ビビッドライト',
    'blendMode.linearLight': 'リニアライト',
    'blendMode.pinLight': 'ピンライト',
    'blendMode.hardMix': 'ハードミックス',
    'blendMode.darkerColor': 'カラー比較（暗）',
    'blendMode.lighterColor': 'カラー比較（明）',
    'blendMode.divide': '除算',
    'blendMode.hue': '色相',
    'blendMode.saturation': '彩度',
    'blendMode.chroma': 'カラー',
    'blendMode.luminosity': '輝度',
    'effectKind.brightnessContrast': '輝度＆コントラスト',
    'effectKind.blackAndWhite': '白黒',
    'effectKind.photoFilter': 'レンズフィルター',
    'effectKind.selectiveColor': '特定色域の選択',
    'effectKind.vibrance': '自然な彩度',
    'effectKind.gradientMap': 'グラデーションマップ',
    'effectKind.tritone': 'トライトーン',
    'effectKind.bulge': 'バルジ',
    'effectKind.cornerPin': 'コーナーピン',
    'effectKind.displacementMap': 'ディスプレイスメントマップ',
    'effectKind.magnify': 'ズーム',
    'effectKind.meshWarp': 'メッシュワープ',
    'effectKind.mirror': 'ミラー',
    'effectKind.offset': 'オフセット',
    'effectKind.spherize': '球面',
    'effectKind.turbulentDisplace': 'タービュレントディスプレイス',
    'effectKind.twirl': '回転',
    'effectKind.transform': 'トランスフォーム',
    'effectKind.opticsCompensation': 'レンズ補正',
    'effectKind.polarCoordinates': '極座標',
    'effectKind.ripple': '波紋',
    'effectKind.warp': 'ワープ',
    'effectKind.waveWarp': '波形ワープ',
    'effectKind.changeColor': '色を変更',
    'effectKind.changeToColor': '他のカラーへ変更',
    'effectKind.arithmetic': 'アリスマチック',
    'effectKind.channelMixer': 'チャンネルミキサー',
    'effectKind.colorBalance': 'カラーバランス',
    'effectKind.colorBalanceHls': 'カラーバランス (HLS)',
    'effectKind.exposure': '露光量',
    'effectKind.gammaPedestalGain': 'ガンマ/ペデスタル/ゲイン',
    'effectKind.hueSaturation': '色相/彩度',
    'effectKind.invert': '反転',
    'effectKind.shiftChannels': 'チャンネルシフト',
    'effectKind.solidComposite': '単色合成',
    'effectKind.minimax': '最大/最小',
    'effectKind.setMatte': 'マット設定',
    'effectKind.leaveColor': '色抜き',
    'effectKind.levels': 'レベル補正',
    'effectKind.curves': 'トーンカーブ',
    'effectKind.tint': '色かぶり補正',
    'effectKind.fill': '塗り',
    'effectKind.focusLines': '集中線',
    'effectKind.gradientRamp': 'グラデーション',
    'effectKind.cellPattern': 'セルパターン',
    'effectKind.checkerboard': 'チェッカーボード',
    'effectKind.grid': 'グリッド',
    'effectKind.speedLines': '流線',
    'effectKind.circle': '円',
    'effectKind.fourColorGradient': '4色グラデーション',
    'effectKind.beam': 'レーザー',
    'effectKind.ellipse': '楕円',
    'effectKind.blur': 'ブラー（ガウス）',
    'effectKind.directionalBlur': 'ブラー（方向）',
    'effectKind.radialBlur': 'ブラー（放射状）',
    'effectKind.cameraLensBlur': 'ブラー（カメラレンズ）',
    'effectKind.fastBoxBlur': '高速ボックスブラー',
    'effectKind.channelBlur': 'ブラー（チャンネル）',
    'effectKind.compoundBlur': 'ブラー（合成）',
    'effectKind.unsharpMask': 'アンシャープマスク',
    'effectKind.median': 'ミディアン',
    'effectKind.sharpen': 'シャープ',
    'effectKind.fractalNoise': 'フラクタルノイズ',
    'effectKind.noise': 'ノイズ',
    'effectKind.simpleChoker': 'チョーク',
    'effectKind.matteChoker': 'マットチョーク',
    'effectKind.bevelAlpha': 'ベベルアルファ',
    'effectKind.bevelEdges': 'ベベルエッジ',
    'effectKind.dropShadow': 'ドロップシャドウ',
    'effectKind.radialShadow': '放射状シャドウ',
    'effectKind.colorEmboss': 'カラーエンボス',
    'effectKind.emboss': 'エンボス',
    'effectKind.findEdges': '輪郭検出',
    'effectKind.halftone': 'ハーフトーン',
    'effectKind.mosaic': 'モザイク',
    'effectKind.motionTile': 'モーションタイル',
    'effectKind.glow': 'グロー',
    'effectKind.posterize': 'ポスタリゼーション',
    'effectKind.roughenEdges': 'ラフエッジ',
    'effectKind.texturize': 'テクスチャ',
    'effectKind.threshold': 'しきい値',
    'effectKind.vignette': 'ビネット',
    'effectKind.gradientWipe': 'グラデーションワイプ',
    'effectKind.irisWipe': 'アイリスワイプ',
    'effectKind.linearWipe': 'リニアワイプ',
    'effectKind.radialWipe': '放射状ワイプ',
    'effectKind.venetianBlinds': 'ブラインド',
    'effectKind.linearColorKey': 'リニアカラーキー',
    'effectKind.lumaKey': 'ルミナンスキー',
    'effectKind.unmult': 'Unmult',
    'effectKind.mask': 'マスク',
    'effectKind.folder': 'フォルダー',
    'effectKind.layerColor': 'レイヤーカラー',
    'effectKind.celNumber': 'セル番号',
    'effectKind.equalizer': 'イコライザー',
    'effectKind.compressor': 'コンプレッサー',
    'effectKind.noiseRemoval': 'ノイズ除去',
    'effectCategory.blurAndSharpen': 'ブラー＆シャープ',
    'effectCategory.channel': 'チャンネル',
    'effectCategory.colorCorrection': 'カラー補正',
    'effectCategory.distort': 'ディストーション',
    'effectCategory.generate': '描画',
    'effectCategory.keying': 'キーイング',
    'effectCategory.matte': 'マット',
    'effectCategory.noiseAndGrain': 'ノイズ＆グレイン',
    'effectCategory.perspective': '遠近',
    'effectCategory.stylize': 'スタイライズ',
    'effectCategory.text': 'テキスト',
    'effectCategory.transition': 'トランジション',
    'fxPreset.dialogue': 'セリフ',
    'fxPreset.music': '音楽',
    'fxPreset.soundEffects': '効果音',
    'fxPreset.ambience': '環境音',
    'fxPreset.transmittedLight': '透過光',
    'fxPreset.diffusion': 'ディフュージョン',
    'fxPreset.bokeh': '玉ボケ',
    'fxPreset.evening': '夕方',
    'fxPreset.night': '夜',
    'fxPreset.underwater': '水中',
    'fxPreset.flashback': '回想',
    'fxPreset.film': 'フィルム',
    'fxPreset.comic': '漫画',
    'fxPreset.focusLines': '集中線',
    'fxPreset.withoutWhite': '白を透明に',
    'effectKind.plugin': 'プラグイン',
    'effectPart.evolutionOptions': '展開のオプション',
    'effectPart.noiseTransform': 'トランスフォーム',
    'effectPart.subSettings': 'サブ設定',
    'effectPart.exposureMaster': 'マスター',
    'effectPart.exposureRed': '赤',
    'effectPart.exposureGreen': '緑',
    'effectPart.exposureBlue': '青',
    'effectPart.inkReds': 'レッド系',
    'effectPart.inkYellows': 'イエロー系',
    'effectPart.inkGreens': 'グリーン系',
    'effectPart.inkCyans': 'シアン系',
    'effectPart.inkBlues': 'ブルー系',
    'effectPart.inkMagentas': 'マゼンタ系',
    'effectPart.inkWhites': '白色系',
    'effectPart.inkNeutrals': '中間色系',
    'effectPart.inkBlacks': 'ブラック系',
    'effectPart.irisProperties': '絞りのプロパティ',
    'effectPart.blurMap': 'ブラーマップ',
    'effectPart.highlight': 'ハイライト',
    'effectPart.circleFeather': 'ぼかし',
    'effectPart.changeTolerance': '許容量',
    'effectPart.positionsAndColors': '位置とカラー',
    'effectParameter.brightness': '輝度',
    'effectParameter.contrast': 'コントラスト',
    'effectParameter.hue': 'マスターの色相',
    'effectParameter.saturation': 'マスターの彩度',
    'effectParameter.lightness': 'マスターの明度',
    'effectParameter.blurriness': 'ブラー',
    'effectParameter.blurDimensions': 'ブラーの方向',
    // Resolve's own (I-226-Q4 A): Studio 19's Japanese, as a table of its
    // ResolveFX blurs gives them (ytktfeelfree.com, read 2026-12-16).
    'effectParameter.repeatEdgePixels': '境界の種類',
    'effectParameter.direction': '方向',
    'effectParameter.blurLength': 'ブラーの長さ',
    'effectParameter.keyColor': 'キー色',
    'effectParameter.ink': '色',
    'effectParameter.layerColorMain': 'レイヤーカラー',
    'effectParameter.layerColorSub': 'サブカラー',
    'effectParameter.tolerance': '許容値',
    'effectParameter.amount': '適用量',
    'effectParameter.keyOperation': 'キー操作',
    'effectParameter.center': '中心',
    'effectParameter.type': '種類',
    'effectParameter.antialiasing': 'アンチエイリアス',
    'effectParameter.blurRadius': 'ブラーの半径',
    'effectParameter.iterations': '繰り返し',
    'effectParameter.redBlurriness': '赤ブラー',
    'effectParameter.greenBlurriness': '緑ブラー',
    'effectParameter.blueBlurriness': '青ブラー',
    'effectParameter.alphaBlurriness': 'アルファブラー',
    'effectParameter.unsharpAmount': '量',
    'effectParameter.unsharpRadius': '半径',
    'effectParameter.unsharpThreshold': 'しきい値',
    'effectParameter.medianRadius': '半径',
    'effectParameter.operateOnAlpha': 'アルファチャンネルに実行',
    'effectParameter.sharpenAmount': 'シャープ量',
    'effectParameter.embossDirection': '方向',
    'effectParameter.relief': 'レリーフ',
    'effectParameter.embossContrast': 'コントラスト',
    'effectParameter.embossBlend': '元の画像とブレンド',
    'effectParameter.invertEdges': '反転',
    'effectParameter.edgesBlend': '元の画像とブレンド',
    'effectParameter.horizontalBlocks': '水平ブロック',
    'effectParameter.verticalBlocks': '垂直ブロック',
    'effectParameter.sharpColors': 'シャープカラー',
    'effectParameter.tileCenter': 'タイルの中心',
    'effectParameter.tileWidth': 'タイルの幅',
    'effectParameter.tileHeight': 'タイルの高さ',
    'effectParameter.tileOutputWidth': '出力幅',
    'effectParameter.tileOutputHeight': '出力高さ',
    'effectParameter.tileMirrors': 'ミラーエッジ',
    'effectParameter.tilePhase': 'フェーズ',
    'effectParameter.tilePhaseAcross': '水平フェーズシフト',
    'effectParameter.irisShape': 'シェイプ',
    'effectParameter.irisRoundness': '真円率',
    'effectParameter.irisAspectRatio': '縦横比',
    'effectParameter.irisRotation': '回転',
    'effectParameter.irisDiffractionFringe': '回折フリンジ',
    'effectParameter.irisSoftness': 'エッジの柔らかさ',
    'effectParameter.irisAberration': '色収差',
    'effectParameter.irisEdgeColor': 'エッジカラー',
    'effectParameter.blurMapLayer': 'ブラーマップのレイヤー',
    'effectParameter.blurMapChannel': 'ブラーマップのチャンネル',
    'effectParameter.blurFocalDistance': 'ブラーの焦点距離',
    'effectParameter.invertBlurMap': 'ブラーマップを反転',
    'effectParameter.highlightGain': 'ハイライトのゲイン',
    'effectParameter.highlightThreshold': 'ハイライトのしきい値',
    'effectParameter.highlightSaturation': 'ハイライトの彩度',
    'effectParameter.highlightPreserve': 'ハイライトのカラーを保持',
    'effectParameter.useLinearWorkingSpace': 'リニア化された作業スペースを使用',
    'effectParameter.lowCut': 'ローカット',
    'effectParameter.highCut': 'ハイカット',
    'effectParameter.lowGain': '低域',
    'effectParameter.highGain': '高域',
    'effectParameter.threshold': 'しきい値',
    'effectParameter.ratio': 'レシオ',
    'effectParameter.attack': 'アタック',
    'effectParameter.release': 'リリース',
    'effectParameter.makeup': 'メイクアップ',
    'effectParameter.rgbInputBlack': '黒入力レベル',
    'effectParameter.rgbInputWhite': '白入力レベル',
    'effectParameter.rgbGamma': 'ガンマ',
    'effectParameter.rgbOutputBlack': '黒出力レベル',
    'effectParameter.rgbOutputWhite': '白出力レベル',
    'effectParameter.redInputBlack': '赤の黒入力レベル',
    'effectParameter.redInputWhite': '赤の白入力レベル',
    'effectParameter.redGamma': '赤のガンマ',
    'effectParameter.redOutputBlack': '赤の黒出力レベル',
    'effectParameter.redOutputWhite': '赤の白出力レベル',
    'effectParameter.greenInputBlack': '緑の黒入力レベル',
    'effectParameter.greenInputWhite': '緑の白入力レベル',
    'effectParameter.greenGamma': '緑のガンマ',
    'effectParameter.greenOutputBlack': '緑の黒出力レベル',
    'effectParameter.greenOutputWhite': '緑の白出力レベル',
    'effectParameter.blueInputBlack': '青の黒入力レベル',
    'effectParameter.blueInputWhite': '青の白入力レベル',
    'effectParameter.blueGamma': '青のガンマ',
    'effectParameter.blueOutputBlack': '青の黒出力レベル',
    'effectParameter.blueOutputWhite': '青の白出力レベル',
    'effectParameter.alphaInputBlack': 'アルファ黒入力レベル',
    'effectParameter.alphaInputWhite': 'アルファ白入力レベル',
    'effectParameter.alphaGamma': 'アルファのガンマ',
    'effectParameter.alphaOutputBlack': 'アルファ黒出力レベル',
    'effectParameter.alphaOutputWhite': 'アルファ白出力レベル',
    'effectParameter.rgbCurve': 'RGB',
    'effectParameter.redCurve': '赤',
    'effectParameter.greenCurve': '緑',
    'effectParameter.blueCurve': '青',
    'effectParameter.alphaCurve': 'アルファ',
    'effectParameter.changeColorView': '表示',
    'effectParameter.hueTransform': '色相の変更',
    'effectParameter.lightnessTransform': '明度の変更',
    'effectParameter.saturationTransform': '彩度の変更',
    'effectParameter.invertChannel': 'チャンネル',
    'effectParameter.invertBlend': '元の画像とブレンド',
    'effectParameter.greyReds': 'レッド系',
    'effectParameter.greyYellows': 'イエロー系',
    'effectParameter.greyGreens': 'グリーン系',
    'effectParameter.greyCyans': 'シアン系',
    'effectParameter.greyBlues': 'ブルー系',
    'effectParameter.greyMagentas': 'マゼンタ系',
    'effectParameter.greyIsTinted': '着色',
    'effectParameter.greyTintColor': '色合いのカラー',
    'effectParameter.photoFilterGlass': 'フィルター',
    'effectParameter.photoFilterColor': 'カラー',
    'effectParameter.photoFilterDensity': '濃度',
    'effectParameter.vibranceAmount': '自然な彩度',
    'effectParameter.vibranceSaturation': '彩度',
    'effectParameter.inkMethod': '選択方式',
    'effectParameter.redsCyan': 'レッド系のシアン',
    'effectParameter.redsMagenta': 'レッド系のマゼンタ',
    'effectParameter.redsYellow': 'レッド系のイエロー',
    'effectParameter.redsBlack': 'レッド系のブラック',
    'effectParameter.yellowsCyan': 'イエロー系のシアン',
    'effectParameter.yellowsMagenta': 'イエロー系のマゼンタ',
    'effectParameter.yellowsYellow': 'イエロー系のイエロー',
    'effectParameter.yellowsBlack': 'イエロー系のブラック',
    'effectParameter.greensCyan': 'グリーン系のシアン',
    'effectParameter.greensMagenta': 'グリーン系のマゼンタ',
    'effectParameter.greensYellow': 'グリーン系のイエロー',
    'effectParameter.greensBlack': 'グリーン系のブラック',
    'effectParameter.cyansCyan': 'シアン系のシアン',
    'effectParameter.cyansMagenta': 'シアン系のマゼンタ',
    'effectParameter.cyansYellow': 'シアン系のイエロー',
    'effectParameter.cyansBlack': 'シアン系のブラック',
    'effectParameter.bluesCyan': 'ブルー系のシアン',
    'effectParameter.bluesMagenta': 'ブルー系のマゼンタ',
    'effectParameter.bluesYellow': 'ブルー系のイエロー',
    'effectParameter.bluesBlack': 'ブルー系のブラック',
    'effectParameter.magentasCyan': 'マゼンタ系のシアン',
    'effectParameter.magentasMagenta': 'マゼンタ系のマゼンタ',
    'effectParameter.magentasYellow': 'マゼンタ系のイエロー',
    'effectParameter.magentasBlack': 'マゼンタ系のブラック',
    'effectParameter.whitesCyan': '白色系のシアン',
    'effectParameter.whitesMagenta': '白色系のマゼンタ',
    'effectParameter.whitesYellow': '白色系のイエロー',
    'effectParameter.whitesBlack': '白色系のブラック',
    'effectParameter.neutralsCyan': '中間色系のシアン',
    'effectParameter.neutralsMagenta': '中間色系のマゼンタ',
    'effectParameter.neutralsYellow': '中間色系のイエロー',
    'effectParameter.neutralsBlack': '中間色系のブラック',
    'effectParameter.blacksCyan': 'ブラック系のシアン',
    'effectParameter.blacksMagenta': 'ブラック系のマゼンタ',
    'effectParameter.blacksYellow': 'ブラック系のイエロー',
    'effectParameter.blacksBlack': 'ブラック系のブラック',
    'effectParameter.takenMatte': 'レイヤーからマットを取り込む',
    'effectParameter.mattedBy': 'マットに使用',
    'effectParameter.invertMatte': '反転マット',
    'effectParameter.matteCutsTheOriginal': '元のマットを合成',
    'effectParameter.premultiplyMatte': 'マットレイヤーをプリマルチプライ',
    'effectParameter.takeAlphaFrom': 'アルファを取り込む',
    'effectParameter.takeRedFrom': '赤を取り込む',
    'effectParameter.takeGreenFrom': '緑を取り込む',
    'effectParameter.takeBlueFrom': '青を取り込む',
    'effectParameter.minimaxOperation': '操作',
    'effectParameter.minimaxRadius': '半径',
    'effectParameter.bulgeWidth': '水平半径',
    'effectParameter.bulgeDown': '垂直半径',
    'effectParameter.bulgeCenter': 'バルジの中心',
    'effectParameter.bulgeHeight': 'バルジの高さ',
    'effectParameter.taperRadius': 'テイパー半径',
    'effectParameter.sphereRadius': '半径',
    'effectParameter.sphereCenter': '球の中心',
    'effectParameter.twirlAngle': '角度',
    'effectParameter.twirlRadius': '回転半径',
    'effectParameter.twirlCenter': '回転の中心点',
    'effectParameter.transformAnchor': 'アンカーポイント',
    'effectParameter.transformPosition': '位置',
    'effectParameter.uniformScale': '縦横比を固定',
    'effectParameter.scaleHeight': 'スケールの高さ',
    'effectParameter.scaleWidth': 'スケールの幅',
    'effectParameter.skew': '歪曲',
    'effectParameter.skewAxis': '歪曲軸',
    'effectParameter.transformRotation': '回転',
    'effectParameter.transformOpacity': '不透明度',
    'effectParameter.pinAllEdges': 'すべてのエッジを固定',
    'effectParameter.pinUpperLeft': '左上',
    'effectParameter.pinUpperRight': '右上',
    'effectParameter.pinLowerLeft': '左下',
    'effectParameter.pinLowerRight': '右下',
    'effectParameter.displacementLayer': 'マップレイヤー',
    'effectParameter.displacedAcrossBy': '水平置き換えに使用',
    'effectParameter.mostAcross': '最大水平置き換え',
    'effectParameter.displacedDownBy': '垂直置き換えに使用',
    'effectParameter.mostDown': '最大垂直置き換え',
    'effectParameter.wrapPixelsAround': 'ピクセルをラップする',
    'effectParameter.magnifyShape': 'シェイプ',
    'effectParameter.magnifyCenter': '中心',
    'effectParameter.magnification': '拡大率',
    'effectParameter.magnifyLink': 'リンク',
    'effectParameter.magnifySize': 'サイズ',
    'effectParameter.magnifyFeather': 'ぼかし',
    'effectParameter.magnifyOpacity': '不透明度',
    'effectParameter.magnifyBlend': '描画モード',
    'effectParameter.meshRows': '行',
    'effectParameter.meshColumns': '列',
    'effectParameter.mesh': 'ディストーションメッシュ',
    'effectParameter.mirrorCenter': '反射の中心',
    'effectParameter.mirrorAngle': '反射角度',
    'effectParameter.shiftCenterTo': '中央をシフト',
    'effectParameter.offsetBlend': '元の画像とブレンド',
    'effectParameter.fieldOfView': '視界',
    'effectParameter.reverseLensDistortion': 'レンズディストーションを反転',
    'effectParameter.fovOrientation': '視界の方向',
    'effectParameter.viewCenter': '視界の中心',
    'effectParameter.polarInterpolation': '補間',
    'effectParameter.polarConversion': '変換の種類',
    'effectParameter.rippleRadius': '半径',
    'effectParameter.rippleCenter': '波紋の中心',
    'effectParameter.rippleConversion': '変換の種類',
    'effectParameter.rippleSpeed': '波紋の速度',
    'effectParameter.rippleWidth': '波紋の幅',
    'effectParameter.rippleHeight': '波紋の高さ',
    'effectParameter.ripplePhase': '波紋のフェーズ',
    'effectParameter.warpStyle': 'ワープスタイル',
    'effectParameter.warpAxis': 'ワープ軸',
    'effectParameter.warpBend': 'ベンド',
    'effectParameter.horizontalDistortion': '水平ディストーション',
    'effectParameter.verticalDistortion': '垂直ディストーション',
    'effectParameter.waveType': '波形の種類',
    'effectParameter.waveHeight': '波形の高さ',
    'effectParameter.waveWidth': '波形の幅',
    'effectParameter.waveDirection': '方向',
    'effectParameter.waveSpeed': '波形の速度',
    'effectParameter.displacement': '変形',
    'effectParameter.displaceAmount': '量',
    'effectParameter.displaceSize': 'サイズ',
    'effectParameter.displacePinning': '固定',
    'effectParameter.wavePinning': '固定',
    'effectParameter.wavePhase': 'フェーズ',
    'effectParameter.minimaxChannel': 'チャンネル',
    'effectParameter.minimaxDirection': '方向',
    'effectParameter.dontShrinkEdges': 'エッジを縮小しない',
    'effectParameter.colorToChange': '変更するカラー',
    'effectParameter.matchingTolerance': 'マッチングの許容度',
    'effectParameter.matchingSoftness': 'マッチングの柔軟度',
    'effectParameter.matchColors': 'マッチングの適用',
    'effectParameter.invertColorCorrectionMask': 'カラー補正マスク反転',
    'effectParameter.changeFrom': '変更するカラー',
    'effectParameter.changeTo': '変更後のカラー',
    'effectParameter.changeWhat': '変更するチャンネル',
    'effectParameter.changeBy': '変更オプション',
    'effectParameter.hueTolerance': '色相の許容量',
    'effectParameter.lightnessTolerance': '明度の許容量',
    'effectParameter.saturationTolerance': '彩度の許容量',
    'effectParameter.changeSoftness': '柔らかさ',
    'effectParameter.viewCorrectionMatte': '補正マットを表示',
    'effectParameter.arithmeticOperator': '演算子',
    'effectParameter.redValue': '赤の値',
    'effectParameter.greenValue': '緑の値',
    'effectParameter.blueValue': '青の値',
    'effectParameter.clipResultValues': 'クリップ結果値',
    'effectParameter.mixRedRed': '赤-赤',
    'effectParameter.mixRedGreen': '赤-緑',
    'effectParameter.mixRedBlue': '赤-青',
    'effectParameter.mixRedConstant': '赤-定数',
    'effectParameter.mixGreenRed': '緑-赤',
    'effectParameter.mixGreenGreen': '緑-緑',
    'effectParameter.mixGreenBlue': '緑-青',
    'effectParameter.mixGreenConstant': '緑-定数',
    'effectParameter.mixBlueRed': '青-赤',
    'effectParameter.mixBlueGreen': '青-緑',
    'effectParameter.mixBlueBlue': '青-青',
    'effectParameter.mixBlueConstant': '青-定数',
    'effectParameter.monochrome': 'モノクロ',
    'effectParameter.amountToDecolor': '色抜き量',
    'effectParameter.colorToLeave': '保持するカラー',
    'effectParameter.leaveTolerance': '許容量',
    'effectParameter.edgeSoftness': 'エッジの柔らかさ',
    'effectParameter.toneHighlights': 'ハイライト',
    'effectParameter.toneMidtones': 'ミッドトーン',
    'effectParameter.toneShadows': 'シャドウ',
    'effectParameter.toneBlend': '元の画像とブレンド',
    'effectParameter.mapGradient': 'グラデーション',
    'effectParameter.mapGradientBlend': '元の画像とブレンド',
    'effectParameter.lumaKeyType': 'キーの種類',
    'effectParameter.lumaThreshold': 'しきい値',
    'effectParameter.lumaTolerance': '許容量',
    'effectParameter.lumaThin': 'エッジを細く',
    'effectParameter.lumaFeather': 'エッジのぼかし',
    'effectParameter.unmultLifts': 'カラーマット削除',
    'effectParameter.patternAnchor': 'アンカー',
    'effectParameter.patternSizeFrom': 'グリッドサイズ',
    'effectParameter.patternCorner': 'コーナー',
    'effectParameter.patternWidth': '幅',
    'effectParameter.patternHeight': '高さ',
    'effectParameter.patternFeatherWidth': 'ぼかしの幅',
    'effectParameter.patternFeatherHeight': 'ぼかしの高さ',
    'effectParameter.patternColor': 'カラー',
    'effectParameter.patternOpacity': '不透明度',
    'effectParameter.patternBlend': '描画モード',
    'effectParameter.gridBorder': 'ボーダー',
    'effectParameter.gridInverted': 'グリッドを反転',
    'effectParameter.circleCenter': '中心',
    'effectParameter.circleRadius': '半径',
    'effectParameter.circleEdge': 'エッジ',
    'effectParameter.circleEdgeRadius': 'エッジの半径',
    'effectParameter.circleThickness': '太さ',
    'effectParameter.circleFeatherOuter': 'エッジの外側のぼかし',
    'effectParameter.circleFeatherInner': 'エッジの内側のぼかし',
    'effectParameter.circleInverted': '円を反転',
    'effectParameter.vignetteCenter': '中心',
    'effectParameter.vignetteWidth': '幅',
    'effectParameter.vignetteHeight': '高さ',
    'effectParameter.vignetteFeather': 'ぼかし',
    'effectParameter.fourPoint1': 'ポイント1',
    'effectParameter.fourColor1': 'カラー1',
    'effectParameter.fourPoint2': 'ポイント2',
    'effectParameter.fourColor2': 'カラー2',
    'effectParameter.fourPoint3': 'ポイント3',
    'effectParameter.fourColor3': 'カラー3',
    'effectParameter.fourPoint4': 'ポイント4',
    'effectParameter.fourColor4': 'カラー4',
    'effectParameter.fourBlend': 'ブレンド',
    'effectParameter.fourJitter': '変位',
    'effectParameter.beamStart': '開始点',
    'effectParameter.beamEnd': '終了点',
    'effectParameter.beamLength': '長さ',
    'effectParameter.beamTime': '時間設定',
    'effectParameter.beamStartThickness': '開始点の太さ',
    'effectParameter.beamEndThickness': '終了点の太さ',
    'effectParameter.beamSoftness': '柔らかさ',
    'effectParameter.insideColor': '内側のカラー',
    'effectParameter.outsideColor': '外側のカラー',
    'effectParameter.beamInDepth': '3D遠近法',
    'effectParameter.overOriginal': '元を合成',
    'effectParameter.ellipseCenter': '中心',
    'effectParameter.ellipseWidth': '幅',
    'effectParameter.ellipseHeight': '高さ',
    'effectParameter.ellipseThickness': '太さ',
    'effectParameter.sourceOpacity': 'ソースの不透明度',
    'effectParameter.solidColor': 'カラー',
    'effectParameter.solidOpacity': '不透明度',
    'effectParameter.solidBlend': '描画モード',
    'effectParameter.unmultSoftness': '柔らかさ',
    'effectParameter.unmultWhite': '白レベル',
    'effectParameter.unmultBlack': '黒レベル',
    'effectParameter.unmultGround': '背景色',
    'effectParameter.mapBlackTo': 'ブラックをマップ',
    'effectParameter.mapWhiteTo': 'ホワイトをマップ',
    'effectParameter.amountToTint': '色合いの量',
    'effectParameter.fillColor': 'カラー',
    'effectParameter.fillOpacity': '不透明度',
    'effectParameter.rampStart': 'グラデーションの開始',
    'effectParameter.rampStartColor': '開始色',
    'effectParameter.rampEnd': 'グラデーションの終了',
    'effectParameter.rampEndColor': '終了色',
    'effectParameter.rampShape': 'グラデーションのシェイプ',
    'effectParameter.rampScatter': 'グラデーションの拡散',
    'effectParameter.rampBlend': '元の画像とブレンド',
    'effectParameter.effectOpacity': 'エフェクトの不透明度',
    'effectParameter.maskShape': '作成タイプ',
    'effectParameter.maskDraw': '作成',
    'effectParameter.maskMode': 'モード',
    'effectParameter.maskInverted': '反転',
    'effectParameter.maskCenter': '中心',
    'effectParameter.maskWidth': '幅',
    'effectParameter.maskHeight': '高さ',
    'effectParameter.maskRotation': '回転',
    'effectParameter.maskPath': 'パス',
    'effectParameter.maskFeather': 'マスクの境界のぼかし',
    'effectParameter.maskOpacity': 'マスクの不透明度',
    'effectParameter.maskExpansion': 'マスクの拡張',
    'effectParameter.cellKind': 'セルパターン',
    'effectParameter.cellInverted': '反転',
    'effectParameter.cellContrast': 'コントラスト',
    'effectParameter.cellOverflow': 'オーバーフロー',
    'effectParameter.cellDisperse': '分散',
    'effectParameter.cellSize': 'サイズ',
    'effectParameter.cellOffset': 'オフセット',
    'effectParameter.linesCenter': '中心',
    'effectParameter.linesWidth': '幅',
    'effectParameter.linesHeight': '高さ',
    'effectParameter.linesCount': '本数',
    'effectParameter.lineThickness': '太さ',
    'effectParameter.lineRandomness': '乱れ',
    'effectParameter.lineTaper': '入り抜き',
    'effectParameter.linesAngle': '角度',
    'effectParameter.linesLength': '長さ',
    'effectParameter.linesSpacing': '間隔',
    'effectParameter.linesOffset': 'オフセット',
    'effectParameter.halftoneShape': '形状',
    'effectParameter.halftoneSize': 'サイズ',
    'effectParameter.halftoneAngle': '角度',
    'effectParameter.halftoneOffset': 'オフセット',
    'effectParameter.halftoneInk': 'インク',
    'effectParameter.dotColor': 'カラー',
    'effectParameter.groundColor': '背景色',
    'effectParameter.groundOpacity': '背景の不透明度',
    'effectParameter.fractalType': 'フラクタルの種類',
    'effectParameter.noiseInverted': '反転',
    'effectParameter.noiseContrast': 'コントラスト',
    'effectParameter.noiseBrightness': '明るさ',
    'effectParameter.noiseOverflow': 'オーバーフロー',
    'effectParameter.noiseRotation': '回転',
    'effectParameter.noiseUniformScaling': '縦横比を固定',
    'effectParameter.noiseScale': 'スケール',
    'effectParameter.noiseScaleWidth': 'スケールの幅',
    'effectParameter.noiseScaleHeight': 'スケールの高さ',
    'effectParameter.turbulenceOffset': '乱気流のオフセット',
    'effectParameter.perspectiveOffset': '遠近オフセット',
    'effectParameter.complexity': '複雑度',
    'effectParameter.subInfluence': 'サブ影響 (%)',
    'effectParameter.subScaling': 'サブスケール',
    'effectParameter.subRotation': 'サブ回転',
    'effectParameter.subOffset': 'サブのオフセット',
    'effectParameter.evolution': '展開',
    'effectParameter.cycleEvolution': 'サイクル展開',
    'effectParameter.cycle': 'サイクル (周期)',
    'effectParameter.randomSeed': 'ランダムシード',
    'effectParameter.noiseAmount': 'ノイズ量',
    'effectParameter.useColorNoise': 'カラーノイズを使用',
    'effectParameter.chokeMatte': 'チョークマット',
    'effectParameter.edgeThickness': 'エッジの太さ',
    'effectParameter.lightAngle': 'ライトの角度',
    'effectParameter.lightColor': 'ライトのカラー',
    'effectParameter.lightIntensity': 'ライトの強さ',
    'effectParameter.geometricSoftness1': 'ジオメトリックソフト1',
    'effectParameter.choke1': 'チョーク1',
    'effectParameter.greyLevelSoftness1': 'グレーレベルソフト1',
    'effectParameter.geometricSoftness2': 'ジオメトリックソフト2',
    'effectParameter.choke2': 'チョーク2',
    'effectParameter.greyLevelSoftness2': 'グレーレベルソフト2',
    'effectParameter.shadowColor': 'シャドウのカラー',
    'effectParameter.shadowOpacity': '不透明度',
    'effectParameter.shadowDirection': '方向',
    'effectParameter.shadowDistance': '距離',
    'effectParameter.shadowSoftness': '柔らかさ',
    'effectParameter.lightSource': '光源',
    'effectParameter.projectionDistance': '投影距離',
    'effectParameter.shadowRender': 'レンダリング',
    'effectParameter.colorInfluence': 'カラーの影響',
    'effectParameter.shadowOnly': 'シャドウのみ',
    'effectParameter.glowBasedOn': 'グロー基準',
    'effectParameter.glowThreshold': 'グローしきい値',
    'effectParameter.glowRadius': 'グロー半径',
    'effectParameter.glowIntensity': 'グロー強度',
    'effectParameter.compositeOriginal': '元を合成',
    'effectParameter.glowOperation': 'グロー操作',
    'effectParameter.glowColors': 'グローカラー',
    'effectParameter.colorLooping': 'カラールーピング',
    'effectParameter.colorLoops': 'カラーループ',
    'effectParameter.colorPhase': 'カラーフェーズ',
    'effectParameter.glowMidpoint': 'A ＆ B 中間点',
    'effectParameter.glowColorA': 'カラーA',
    'effectParameter.glowColorB': 'カラーB',
    'effectParameter.glowDimensions': 'グローの方向',
    'effectParameter.posterizeLevel': 'レベル',
    'effectParameter.blurLayer': 'ブラーレイヤー',
    'effectParameter.maximumBlur': '最大ブラー',
    'effectParameter.invertBlur': 'ブラーを反転',
    'effectParameter.textureLayer': 'テクスチャレイヤー',
    'effectParameter.lightDirection': 'ライトの方向',
    'effectParameter.edgeType': 'エッジの種類',
    'effectParameter.edgeColor': 'エッジカラー',
    'effectParameter.edgeBorder': '縁',
    'effectParameter.edgeSharpness': 'エッジのシャープネス',
    'effectParameter.fractalInfluence': 'フラクタルの影響',
    'effectParameter.edgeScale': 'スケール',
    'effectParameter.edgeStretch': '幅または高さを伸縮',
    'effectParameter.textureContrast': 'テクスチャ対比',
    'effectParameter.thresholdLevel': 'レベル',
    'effectParameter.irisCenter': 'アイリス中心',
    'effectParameter.irisPoints': 'アイリスポイント',
    'effectParameter.irisOuter': '外半径',
    'effectParameter.irisUsesInner': '内半径を使用',
    'effectParameter.irisInner': '内半径',
    'effectParameter.irisTurn': '回転',
    'effectParameter.irisFeather': 'ぼかし',
    'effectParameter.wipeCompletion': '変換終了',
    'effectParameter.wipeSoftness': '変換の柔らかさ',
    'effectParameter.gradientLayer': 'グラデーションレイヤー',
    'effectParameter.invertGradient': 'グラデーションを反転',
    'effectParameter.wipeAngle': 'ワイプ角度',
    'effectParameter.wipeFeather': '境界のぼかし',
    'effectParameter.wipeStart': '開始角度',
    'effectParameter.wipeCenter': 'ワイプの中心',
    'effectParameter.wipeWay': 'ワイプ',
    'effectParameter.blindsDirection': '方向',
    'effectParameter.blindsWidth': '幅',
    'effectParameter.shadowRedBalance': 'シャドウ赤バランス',
    'effectParameter.shadowGreenBalance': 'シャドウ緑バランス',
    'effectParameter.shadowBlueBalance': 'シャドウ青バランス',
    'effectParameter.midtoneRedBalance': 'ミッドトーン赤バランス',
    'effectParameter.midtoneGreenBalance': 'ミッドトーン緑バランス',
    'effectParameter.midtoneBlueBalance': 'ミッドトーン青バランス',
    'effectParameter.highlightRedBalance': 'ハイライト赤バランス',
    'effectParameter.highlightGreenBalance': 'ハイライト緑バランス',
    'effectParameter.highlightBlueBalance': 'ハイライト青バランス',
    'effectParameter.preserveLuminosity': '輝度を保持',
    'effectParameter.hlsHue': '色相',
    'effectParameter.hlsLightness': '明度',
    'effectParameter.hlsSaturation': '彩度',
    'effectParameter.exposureChannels': 'チャンネル',
    'effectParameter.masterExposure': '露出',
    'effectParameter.masterOffset': 'オフセット',
    'effectParameter.masterGammaCorrection': 'ガンマ補正',
    'effectParameter.redExposure': '赤の露出',
    'effectParameter.redOffset': '赤のオフセット',
    'effectParameter.redGammaCorrection': '赤のガンマ補正',
    'effectParameter.greenExposure': '緑の露出',
    'effectParameter.greenOffset': '緑のオフセット',
    'effectParameter.greenGammaCorrection': '緑のガンマ補正',
    'effectParameter.blueExposure': '青の露出',
    'effectParameter.blueOffset': '青のオフセット',
    'effectParameter.blueGammaCorrection': '青のガンマ補正',
    'effectParameter.bypassLinearLight': 'リニアライトの変換を回避',
    'effectParameter.blackStretch': '黒のストレッチ',
    'effectParameter.redPedestal': '赤のペデスタル',
    'effectParameter.redGain': '赤のゲイン',
    'effectParameter.greenPedestal': '緑のペデスタル',
    'effectParameter.greenGain': '緑のゲイン',
    'effectParameter.bluePedestal': '青のペデスタル',
    'effectParameter.blueGain': '青のゲイン',
    'effectChoice.basic': '基本',
    'effectChoice.clip': 'クリップ',
    'effectChoice.softClamp': 'ソフトクランプ',
    'effectChoice.wrapBack': 'ラップバック',
    'effectChoice.bulge': 'バルジ',
    'effectChoice.twist': 'ツイスト',
    'effectChoice.verticalDisplacement': '垂直方向の変形',
    'effectChoice.horizontalDisplacement': '水平方向の変形',
    'effectChoice.roughen': 'ラフ',
    'effectChoice.roughenColor': 'ラフ (カラー)',
    'effectChoice.cut': 'カット',
    'effectChoice.spiky': 'スパイキー',
    'effectChoice.rusty': 'ラスティ',
    'effectChoice.rustyColor': 'ラスティ (カラー)',
    'effectChoice.photocopy': 'フォトコピー',
    'effectChoice.photocopyColor': 'フォトコピー (カラー)',
    'effectChoice.turbulent': 'タービュレント',
    'effectChoice.bubbles': 'バブル',
    'effectChoice.crystals': 'クリスタル',
    'effectChoice.plates': 'プレート',
    'effectChoice.pillow': 'ピロー',
    'effectChoice.tubular': 'チューブ',
    'effectChoice.dots': 'ドット',
    'effectChoice.diamonds': 'ダイヤモンド',
    'effectChoice.lines': 'ライン',
    'effectChoice.oneColor': '1色',
    'effectChoice.pictureColors': '画像のカラー',
    'effectChoice.cyanMagentaYellow': 'CMY',
    'effectChoice.ridged': '尾根',
    'effectChoice.correctedLayer': 'レイヤー補正',
    'effectChoice.colorCorrectionMask': 'カラー補正マスク',
    'effectChoice.usingRgb': 'RGB 使用',
    'effectChoice.usingHue': '色相使用',
    'effectChoice.usingChroma': 'クロマ使用',
    'effectChoice.changeHue': '色相',
    'effectChoice.changeHueLightness': '色相＆明度',
    'effectChoice.changeHueSaturation': '色相＆彩度',
    'effectChoice.changeHueLightnessSaturation': '色相、明度＆彩度',
    'effectChoice.rgb': 'RGB',
    'effectChoice.hls': 'HLS',
    'effectChoice.hue': '色相',
    'effectChoice.lightness': '明度',
    'effectChoice.saturation': '彩度',
    'effectChoice.yiq': 'YIQ',
    'effectChoice.inPhaseChrominance': 'I信号クロミナンス',
    'effectChoice.quadratureChrominance': 'Q信号クロミナンス',
    'effectChoice.fullOn': 'フルオン',
    'effectChoice.fullOff': 'フルオフ',
    'effectChoice.full': 'フル',
    'effectChoice.half': '半分',
    'effectChoice.off': 'オフ',
    'effectChoice.regularShadow': 'レギュラー',
    'effectChoice.glassEdge': 'ガラスエッジ',
    'effectChoice.warming85': 'フィルター暖色系 (85)',
    'effectChoice.warmingLba': 'フィルター暖色系 (LBA)',
    'effectChoice.warming81': 'フィルター暖色系 (81)',
    'effectChoice.cooling80': 'フィルター寒色系 (80)',
    'effectChoice.coolingLbb': 'フィルター寒色系 (LBB)',
    'effectChoice.cooling82': 'フィルター寒色系 (82)',
    'effectChoice.redGlass': 'レッド',
    'effectChoice.orangeGlass': 'オレンジ',
    'effectChoice.yellowGlass': 'イエロー',
    'effectChoice.greenGlass': 'グリーン',
    'effectChoice.cyanGlass': 'シアン',
    'effectChoice.blueGlass': 'ブルー',
    'effectChoice.violetGlass': 'バイオレット',
    'effectChoice.magentaGlass': 'マゼンタ',
    'effectChoice.sepiaGlass': 'セピア',
    'effectChoice.deepRedGlass': 'ダークレッド',
    'effectChoice.deepBlueGlass': 'ネイビーブルー',
    'effectChoice.deepEmeraldGlass': 'エメラルドグリーン',
    'effectChoice.deepYellowGlass': 'ヤマブキ',
    'effectChoice.underwaterGlass': 'マリンブルー',
    'effectChoice.customGlass': 'カスタム',
    'effectChoice.settingToColor': 'カラーに設定',
    'effectChoice.transformingToColor': 'カラーに変換',
    'effectChoice.keyColors': 'キーカラー',
    'effectChoice.keepColors': 'カラー維持',
    'effectChoice.horizontalAndVertical': '水平および垂直',
    'effectChoice.horizontal': '水平',
    'effectChoice.vertical': '垂直',
    'effectChoice.minimum': '最小',
    'effectChoice.maximum': '最大',
    'effectChoice.bitsAnd': 'And',
    'effectChoice.bitsOr': 'Or',
    'effectChoice.bitsXor': 'Xor',
    'effectChoice.blockAbove': '上のブロック',
    'effectChoice.blockBelow': '下のブロック',
    'effectChoice.slice': 'スライス',
    'effectChoice.minimumThenMaximum': '最小, 次に最大',
    'effectChoice.diagonal': '対角',
    'effectChoice.asymmetric': '非対称',
    'effectChoice.symmetric': '対称',
    'effectChoice.warpArc': '円弧',
    'effectChoice.warpArcLower': '下弦',
    'effectChoice.warpArcUpper': '上弦',
    'effectChoice.warpArch': 'アーチ',
    'effectChoice.warpBulge': 'バルジ',
    'effectChoice.warpShellLower': '貝殻（下向き）',
    'effectChoice.warpShellUpper': '貝殻（上向き）',
    'effectChoice.warpFlag': '旗',
    'effectChoice.warpWave': '波形',
    'effectChoice.warpFish': '魚形',
    'effectChoice.warpRise': '上昇',
    'effectChoice.warpFisheye': '魚眼レンズ',
    'effectChoice.warpInflate': '膨張',
    'effectChoice.warpTwist': '旋回',
    'effectChoice.warpSqueeze': '絞り込み',
    'effectChoice.sine': 'サイン',
    'effectChoice.squareWave': '矩形',
    'effectChoice.sawtooth': 'のこぎり波',
    'effectChoice.circle': '円形',
    'effectChoice.semicircle': '半円形',
    'effectChoice.uncircle': '非円形',
    'effectChoice.noise': 'ノイズ',
    'effectChoice.smoothNoise': 'ノイズ（滑らか）',
    'effectChoice.clockwise': '時計廻り',
    'effectChoice.keyOutBrighter': '明るさをキーアウト',
    'effectChoice.keyOutDarker': '暗さをキーアウト',
    'effectChoice.keyOutSimilar': '近似色をキーアウト',
    'effectChoice.keyOutDissimilar': '異色をキーアウト',
    'effectChoice.offWhite': '白',
    'effectChoice.cornerPoint': 'コーナーポイント',
    'effectChoice.widthSlider': '幅スライダー',
    'effectChoice.widthAndHeightSliders': '幅＆高さスライダー',
    'effectChoice.edgeRadius': 'エッジの半径',
    'effectChoice.edgeThickness': '太さ',
    'effectChoice.edgeThicknessByRadius': '太さ*半径',
    'effectChoice.edgeFeatherByRadius': '太さ＆ぼかし*半径',
    'effectChoice.magnifyCircle': '円',
    'effectChoice.magnifySquare': '正方形',
    'effectChoice.linkSize': 'サイズを拡大率に比例',
    'effectChoice.linkSizeAndFeather': 'サイズとぼかしを拡大率に比例',
    'effectChoice.rectToPolar': '長方形から極線へ',
    'effectChoice.polarToRect': '極線から長方形へ',
    'effectChoice.offBlack': '黒',
    'effectChoice.counterclockwise': '反時計廻り',
    'effectChoice.both': '両方',
    'effectChoice.allEdges': 'すべてのエッジ',
    'effectChoice.center': '中央',
    'effectChoice.leftEdge': '左エッジ',
    'effectChoice.topEdge': '上エッジ',
    'effectChoice.rightEdge': '右エッジ',
    'effectChoice.bottomEdge': '下エッジ',
    'effectChoice.horizontalEdges': '水平エッジ',
    'effectChoice.verticalEdges': '垂直エッジ',
    'effectChoice.maximumThenMinimum': '最大, 次に最小',
    'effectChoice.color': 'カラー',
    'effectChoice.alphaAndColor': 'アルファとカラー',
    'effectChoice.black': 'ブラック',
    'effectChoice.replicate': '複製',
    'effectChoice.reflect': '反射',
    'effectChoice.wrapAround': 'ラップアラウンド',
    'effectChoice.spin': '回転',
    'effectChoice.zoom': 'ズーム',
    'effectChoice.linearRamp': '直線状',
    'effectChoice.radialRamp': '放射状',
    'effectChoice.best': '最高',
    'effectChoice.draft': 'ドラフト',
    'effectChoice.triangle': '三角形',
    'effectChoice.square': '正方形',
    'effectChoice.pentagon': '五角形',
    'effectChoice.hexagon': '六角形',
    'effectChoice.heptagon': '七角形',
    'effectChoice.octagon': '八角形',
    'effectChoice.nonagon': '九角形',
    'effectChoice.rect': '長方形',
    'effectChoice.ellipse': '楕円形',
    'effectChoice.regularPolygon': '正多角形',
    'effectChoice.polygon': '多角形',
    'effectChoice.lasso': '投げ縄',
    'effectChoice.add': '加算',
    'effectChoice.subtract': '減算',
    'effectChoice.intersect': '交差',
    'effectChoice.decagon': '十角形',
    'effectChoice.luminance': '輝度',
    'effectChoice.red': '赤',
    'effectChoice.green': '緑',
    'effectChoice.blue': '青',
    'effectChoice.alpha': 'アルファ',
    'effectChoice.alphaChannel': 'アルファチャンネル',
    'effectChoice.colorChannels': 'カラーチャンネル',
    'effectChoice.masterChannel': 'マスター',
    'effectChoice.individualChannels': '個別のチャンネル',
    'effectChoice.onTop': '上',
    'effectChoice.behind': '後ろ',
    'effectChoice.none': 'なし',
    'effectChoice.operationNormal': '通常',
    'effectChoice.inkRelative': '相対値',
    'effectChoice.inkAbsolute': '絶対値',
    'effectChoice.operationAdd': '加算',
    'effectChoice.operationMultiply': '乗算',
    'effectChoice.operationScreen': 'スクリーン',
    'effectChoice.operationOverlay': 'オーバーレイ',
    'effectChoice.operationSoftLight': 'ソフトライト',
    'effectChoice.operationHardLight': 'ハードライト',
    'effectChoice.operationDarken': '比較(暗)',
    'effectChoice.operationLighten': '比較(明)',
    'effectChoice.operationDifference': '差',
    'effectChoice.operationHue': '色相',
    'effectChoice.operationSaturation': '彩度',
    'effectChoice.operationColor': 'カラー',
    'effectChoice.operationLuminosity': '輝度',
    'effectChoice.operationColorDodge': '覆い焼きカラー',
    'effectChoice.operationColorBurn': '焼きこみカラー',
    'effectChoice.operationExclusion': '除外',
    'effectChoice.originalColors': '元のカラー',
    'effectChoice.abColors': 'A ＆ B カラー',
    'effectChoice.sawtoothAB': 'のこぎり波A>B',
    'effectChoice.sawtoothBA': 'のこぎり波B>A',
    'effectChoice.triangleABA': '三角形 A>B>A',
    'effectChoice.triangleBAB': '三角形 B>A>B',
    'selectionMode.replace': '新規選択',
    'selectionMode.add': '追加選択',
    'selectionMode.subtract': '部分解除',
    'selectionMode.intersect': '選択中',
    'shortcutAction.file-save': '保存',
    'shortcutAction.file-save-as': '名前を付けて保存',
    'shortcutAction.layer-visibility-solo': 'アクティブレイヤーをソロ',
    'shortcutAction.canvas-zoom-in': 'ズームイン',
    'shortcutAction.canvas-zoom-out': 'ズームアウト',
    'cutCommands': 'カット操作',
    'cutEndLine': 'カット尺',
    'shortcutAction.cut-new': '新規カット',
    'shortcutAction.cut-rename': 'カット名を変更',
    'shortcutAction.cut-settings': 'カットスタッフ',
    'shortcutAction.effect-presets-manage': 'プリセットを管理',
    'shortcutAction.effects-from-project': 'ほかのプロジェクトから読み込み',
    'shortcutAction.cut-end-line': 'カット尺',
    'cutOwnSetting': 'カット設定',
    'mediaActions': 'メディア操作',
    'mediaPoolEmpty': 'メディアがありません',
    'mediaRename': 'メディア名を変更',
    'mediaPlace': '配置',
    'mediaRelink': '再リンク',
    'mediaReadAgain': 'ファイルから更新',
    'mediaMissingCount': '見つからないファイル {n} 個',
    'mediaFindInFolder': 'フォルダーから探す',
    'mediaRelinkFound': '{n} 件中 {m} 件が見つかりました。再リンクしますか？',
    'mediaRelinkScanning': 'フォルダーを読み込み中…',
    'mediaRemove': 'メディアを削除',
    'mediaNewFolder': '新規フォルダー',
    'mediaSortByName': '名前順に並べ替え',
    'mediaRenameFolder': 'フォルダー名を変更',
    'mediaDeleteFolder': 'フォルダーを削除',
    'mediaFolderUp': '1 つ上へ',
    'mediaRegisterInProject': 'プロジェクトファイルに取り込む',
    'mediaExportOriginal': '元のまま',
    'mediaExportWavNoAudio': 'この素材には書き出せる音声がありません。',
    'mediaExportWavUnread': '音声を読めなかったため、ファイルは書き出されていません。',
    'mediaCarriedState': 'プロジェクト内',
    'mediaReferencedState': 'リンク',
    'mediaViewPresets': 'プリセット表示',
    'mediaViewIcons': 'アイコン表示',
    'mediaViewList': 'リスト表示',
    'mediaLength': 'デュレーション',
    'mediaVideoFacts': 'ビデオ情報',
    'mediaAudioFacts': 'オーディオ情報',
    'mediaKindOfLayer': '種類',
    'mediaSyncLayerName': 'レイヤー名',
    'mediaStart': '開始',
    'mediaEnd': '終了',
    'mediaPagesTemplate': '{n}ページ',
    'drawnPointsTemplate': '{n}点',
    'mediaPresetMenu': '配置プリセット',
    'mediaPresetSpan': '開始 · 終了',
    'mediaPresetTitleTemplate': '配置プリセット — {name}',
    'mediaSync': 'プリセットに同期',
    'mediaSyncTitleTemplate': '同期 — {name}',
    'mediaSyncFields': '合わせる項目 — プリセットの値',
    'mediaSyncPlacesTemplate': '合わせる場所 — 使用中 {total} のうち違う {parting}',
    'mediaSyncSame': '同じ',
    'mediaSyncApplyTemplate': '適用（{n}）',
    'mediaSyncApplyAll': 'すべて適用',
    'mediaSyncApplyAllTemplate': 'すべて適用（{n}）',
    'mediaMono': 'モノラル',
    'mediaStereo': 'ステレオ',
    'mediaChannelsTemplate': '{n}ch',
    'projectLegacyAssetsFolder':
        'このプロジェクトの隣にまだ {name} フォルダーがあります。'
        'もう使われません — 一度保存すると中のメディアはプロジェクト'
        'ファイルに入り、そのあとフォルダーは削除できます。',
    'mediaRemoveInUse': '使用中です。削除しますか？配置したレイヤー/フレームが削除されます。',
    'mediaUsesHeading': '使用箇所',
    'mediaOpenInViewer': 'ビューアで開く',
    'mediaOpenInSubViewer': 'サブビューアで開く',
    'mediaViewerEmpty': '表示するものがありません',
    'mediaViewerOpenFile': 'ファイルを開く',
    'mediaViewerCloseFile': 'ファイルを閉じる',
    'mediaViewerLoadFailed': 'このファイルを読み込めませんでした。',
    'mediaViewerCutTooLarge': 'メモリ許容量に収まらないため、原寸で切り取れません。',
    'mediaViewerCannotDisplay': 'この種類のメディアはまだ表示できません。',
    'mediaViewerNoPdfRenderer': 'このビルドにはPDFレンダラーがありません — PDFページを表示できません。',
    'mediaViewerNoVideoDecoder': 'このビルドには動画デコーダーがありません — 動画を表示できません。',
    'mediaViewerNoCodecTemplate':
        'この動画は {codec} のため、この端末では読み込めません。H.264（4:2:0・8ビット）のMP4に変換すると開けます。',
    'mediaViewerHevcExtension': 'Microsoft Storeの「HEVC ビデオ拡張機能」を入れても開けます。',
    'mediaViewerNoAudioDecoder': 'この音声を読み込めませんでした — 波形を表示できません。',
    'mediaViewerSwap': 'もう一方のビューアと入れ替え',
    'unsupportedFileTitle': 'サポートされていないファイル',
    'unsupportedFileMessageTemplate':
        'サポートされていないファイルが検出されました。使用できる形式: {kinds}。',
    'mediaViewerRegisterAsset': 'メディアに登録',
    'panelMediaViewer': 'ビューア',
    'panelMediaViewerSub': 'サブビューア',
    'panelCanvas': 'カンバス',
    'panelColor': 'カラー',
    'colorViewWheel': 'ホイール',
    'colorViewSquare': 'スクエア',
    'colorViewRgb': 'RGBスライダー',
    'colorViewHsv': 'HSVスライダー',
    'transportIn': 'イン',
    'transportOut': 'アウト',
    'transportToStart': '先頭へ',
    'transportToEnd': '末尾へ',
    'transportLoop': 'ループ',
    'transportOnce': '1回再生',
    'transportPrevFrame': '前のフレーム',
    'transportNextFrame': '次のフレーム',
    'colorRecent': '最近',
    'colorBackgroundSwap': '背景色（タップで入れ替え）',
    'paletteViewCompact': 'コンパクト表示',
    'paletteViewCards': 'カード表示',
    'paletteNew': '新しいパレット',
    'paletteNumberedTemplate': 'パレット {n}',
    'paletteMakeDefault': 'デフォルトにする',
    'paletteDuplicate': '複製',
    'paletteExport': '書き出し',
    'paletteBroughtTemplate': 'パレット「{name}」を追加しました。',
    'paletteDeleteTitle': 'パレットを削除',
    'paletteDeleteTemplate': 'パレット「{name}」を削除しますか？',
    'paletteRemoveCurrent': '今の色を外す',
    'paletteLock': 'パレットをロック',
    'paletteMore': 'その他',
    'penPressureTitle': '筆圧',
    'brushDynamicsTitle': '影響元設定',
    'curveSourcePressure': '筆圧',
    'curveSourceTilt': '傾き',
    'curveSourceSpeed': '速度',
    'curveSourceRandom': 'ランダム',
    'curveMinimum': '最小値',
    'curveMaximum': '最大値',
    'curveTiltFlat': '水平',
    'curveTiltUpright': '垂直',
    'onionCurrentDrawing': '現在の絵',
    'audioLevelMeter': '音声レベルメーター',
    'panelColorPalette': 'パレット',
    'panelMedia': 'メディア',
    'panelOnionSkin': 'オニオンスキン',
    'panelStopwatch': 'ストップウォッチ',
    'panelShiage': '仕上げ',
    'shiageView': '表示',
    'shiageOneColour': '絵を一色で',
    'shiageOneColourSwatch': '表示色',
    'shiagePaper': '用紙色を替える',
    'shiagePaperSwatch': '替える用紙色',
    'shiageCheck': 'チェック',
    'shiageSemiTransparent': '半透明ピクセル',
    'shiageTraceColours': '色トレス原色',
    'shiageColours': '使用色',
    'shiageGaps': '隙間表示',
    'shiageGapThickness': '隙間の太さ',
    'shiageFaintColours': '半透明色 {n}色',
    'panelEffects': 'エフェクト',
    'panelLayers': 'レイヤー',
    'layersViewAll': 'すべてのセルを表示',
    'layersViewNow': '今のセルを表示',
    'layersOrderDown': '上から下へ',
    'layersOrderUp': '下から上へ',
    'layersPicturesNone': 'サムネイルなし',
    'layersPicturesMedium': 'サムネイル中',
    'layersPicturesLarge': 'サムネイル大',
    'railCollapseCels': 'セルを畳む',
    'railExpandCels': 'セルを展開',
    'stopwatchStart': 'スタート',
    'stopwatchStop': 'ストップ',
    'stopwatchLap': 'ラップ',
    'stopwatchReset': 'リセット',
    'stopwatchApply': 'ブロックに適用',
    'stopwatchTimecode': 'タイムコード',
    'panelToolSize': 'ツールサイズ',
    'toolSizeAlreadyThere': '同じサイズが既にあります。',
    'panelStoryboard': 'コンテ',
    'panelTimeline': 'タイムライン',
    'timelines': 'タイムライン',
    'cuts': 'カット',
    'timelineNumberedTemplate': 'タイムライン {n}',
    'timelineNew': '新しいタイムライン',
    'timelineRename': 'タイムライン名を変更',
    'timelineDuplicate': 'タイムラインを複製',
    'timelineDelete': 'タイムラインを削除',
    'panelTimesheet': 'タイムシート',
    'panelConte': 'コンテ用紙',
    'panelEnvelope': 'カット袋',
    'commonRegister': '登録',
    'commonNameField': '名前',
    'copyNameTemplate': '{name} のコピー',
    'tipRegisterTitle': '先端として登録',
    'panelToolLibrary': 'ツールライブラリ',
    'panelCollapseRegion': '折りたたむ',
    'panelNewGroup': '新しいパネルグループ',
    'panelRegionWidth': '領域の幅',
    'panelExpandRegion': '広げる',
    'panelToolSettings': 'ツール設定',
    'panelTools': 'ツール',
    'onionBeforeTint': '前の色',
    'onionAfterTint': '後の色',
    'onionGhostColorHelp': 'ゴーストの色付け方',
    'onionPegCountHelp': '1段が数えるもの',
    'onionPlacementHelp': 'ゴーストの置き場所',
    'onionStepBlocks': 'ブロック',
    'onionStepBlocksDrawings': 'ブロック（絵）',
    'onionStepFrames': 'フレーム',
    'onionModeColors': '色',
    'onionModeImages': '絵',
    'onionPlacementOnTop': '最前面',
    'onionPlacementInPlace': 'その場',
    'onionPegBeforeTemplate': '前 {n}',
    'onionPegAfterTemplate': '後 {n}',
    'shortcutTitle': 'キーボードショートカット',
    'shortcutResetPreset': 'プリセットをリセット',
    'shortcutResetPresetTemplate': 'プリセット「{name}」のキーをリセットしますか？変更した内容は失われます。',
    'shortcutFileImportedTemplate':
        'ショートカット {taken} 件を新しいプリセット「{preset}」に'
        '取り込みました（対応なし {skipped} 件）。',
    'shortcutPresets': 'プリセット',
    'shortcutPresetNew': '新しいプリセット',
    'shortcutPresetNameEmpty': 'プリセット名を空にはできません。',
    'shortcutPresetDelete': 'プリセットを削除',
    'shortcutPresetRename': 'プリセット名を変更',
    'shortcutPresetDuplicate': 'プリセットを複製',
    'shortcutPresetExport': 'プリセットを書き出し',
    'shortcutPresetBroughtTemplate': 'ショートカットプリセット「{name}」を追加しました。',
    'shortcutPresetDeleteTemplate': 'プリセット「{name}」を削除しますか？',
    'shortcutFileUnreadableTemplate':
        '{name}: このファイルから読めるショートカットがありません。',
    'shortcutResetToDefault': '既定に戻す',
    'shortcutUnassign': 'ショートカットを解除',
    'shortcutRecordNew': '新しいショートカットを記録',
    'shortcutRecordOver': 'このショートカットを変更',
    'shortcutTouch': 'タッチショートカット',
    'shortcutSearch': 'アクションを検索',
    'shortcutSearchByKey': 'ショートカットを検索',
    'shortcutSearchByKeyClear': 'ショートカット検索を解除',
    'shortcutBoardKorean': '韓国',
    'shortcutFilterClear': 'フィルターをクリア',
    'shortcutFoundTemplate': '{what} — {n}件',
    'shortcutSoughtKeyTemplate': 'キー {key}',
    'shortcutConflictBanner':
        '同じキーを共有しているアクションがあります — 強調された割り当てが'
        '衝突しています。',
    'shortcutClashKeepTemplate': '{key}を{name}だけに割り当て — {others}から解除',
    'shortcutRecordingHint': 'キーを押してください…（Escで中止）',
    'playbackMode': '再生方式',
    'playbackModeSkipFrames': 'フレームを飛ばす',
    'playbackModeEveryPicture': 'すべてのフレーム',
    'playbackModeRenderFirst': '再生前にレンダリング',
    'playbackDroppedCount': '{n}コマ落ち',
    'playbackDroppedCountOne': '{n}コマ落ち',
    'playbackSilentCount': '音声{n}件 再生不可',
    'playbackSilentCountOne': '音声{n}件 再生不可',
    'playbackOutputRefused': '音が出ません — 出力デバイスを開けませんでした。',
    'soundCannotPlay.missing': '再生できません — ファイルがありません。',
    'soundCannotPlay.notReadYet':
        'まだ再生できません — ファイルを読めませんでした（クラウドのファイルがまだダウンロード中かもしれません）。',
    'soundCannotPlay.format': '再生できません — この形式を読めるデコーダーがありません。',
    'soundCannotPlay.conform': '再生できません — 再生用の変換に失敗しました。',
    'soundCannotPlay.deviceRate':
        '再生できません — 出力のサンプルレートに変換できませんでした。',
    'playbackStop': '停止',
    'sheetPreviousPage': '前のページ',
    'sheetNextPage': '次のページ',
    'sheetPageDrag': 'ページ（ドラッグ）',
    'autosaveTitle': '自動保存',
    'autosaveEvery': '間隔',
    'autosaveSectionHelp':
        '一定間隔でプロジェクトを保存するので、クラッシュや電池切れで失う作業は最大でもその間隔ぶんです。',
    'autosaveSwitchHelp': 'オフにすると、プロジェクトは保存したときだけ変わり、クラッシュすればそれ以降の作業はすべて失われます。',
    'appContainerTitle': 'アプリコンテナ',
    'appContainerHelp':
        'プロジェクトファイルの外にアプリが持つもの — 設定とブラシ先端、読み込みが取り込んだまままだどの保存にも吸収されていないメディアと音声、そして診断ログです。',
    'commonMinutesShort': ' 分',
    'exExport': '書き出し',
    'exAddToQueue': 'キューに追加',
    'exImage': '画像',
    'exVideo': '動画',
    'exCels': 'セル',
    'exSimpleCels': 'シンプルセル',
    'exAeScript': 'AEスクリプト',
    'exFormat': '形式',
    'exOptions': 'オプション',
    'exNaming': '命名',
    'exScope': '範囲',
    'exQuality': '画質',
    'exCodec': 'コーデック',
    'exBitrate': 'ビットレート',
    'exChannels': 'チャンネル',
    'exCompression': '圧縮',
    'exAlpha': 'アルファ',
    'exAlphaStraight': 'ストレート',
    'exAlphaPremultiplied': 'プリマルチプライ',
    'exWebpLossless': '可逆',
    'exWebpLossy': '非可逆',
    'exAudio': '音声',
    'exHandOverDeclined': '渡さなかったため、書き出した結果は破棄しました。',
    'exHandOverPending': '書き出した結果をまだ渡していません。',
    'exHandOverPickAgain': '選び直す',
    'exHandOverDiscard': '破棄',
    'exSavePreset': 'プリセットを保存',
    'exPresetNameEmpty': 'プリセット名を空にはできません。',
    'exBaseName': 'ベース名',
    'exSuffix': '接尾辞',
    'exSuffixLabel': '工程ラベル',
    'exSuffixTip':
        'ファイル名の最後に付く文字です。工程ラベルにすると修正ごとの文字が付き、'
        '素材には付きません。例: A1e.png、A1.png',
    'exPrefix': '接頭辞',
    'exLayDirection': 'この絵にディレクションを適用',
    'exLayGuides': 'ガイド',
    'exCelFormat': 'セル形式',
    'exTimesheetFormat': 'タイムシート形式',
    'exEnvelopeFormat': 'カット袋形式',
    'exVideoFormat': '動画形式',
    'exWrittenCount': '{n}枚',
    'exWrittenCountOne': '{n}枚',
    'noticeExportNoPicture': 'このセルにはオンの行の絵がありません',
    'noticeExportNotPlaced': 'タイムラインに置かれていない絵です',
    'noticeExportSameName': '同じ名前の行がこの絵を書き出します',
    'exShare': '共有',
    'noticeShareDidNotOpen': '共有ウィンドウを開けませんでした',
    'noticeShareTooMany': 'ファイルが多すぎて、共有ウィンドウに一度に渡せません',
    'exDigits': '桁数',
    'exApplyLayerFx': 'レイヤーFX',
    'exMuxSeMix': 'SEミックスを動画に多重化',
    'exXdtsInk': 'インク出力',
    'exTdtsNewFile': '新規ファイル',
    'exTdtsAsTab': '既存ファイルのタブ',
    'exTabTakenTitle': '同じ名前のタブがあります',
    'exTabTakenBody':
        '選んだファイルには「{tab}」タブがすでにあります。置き換えますか、新しく追加しますか？',
    'exTabAddAnother': '新しく追加',
    'xdtsViewerSheetTemplate': 'XDTS Viewer {paper} {seconds}秒',
    'exLabel': 'ラベル',
    'exApply': '適用',
    'exKinds': '書き出す種類',
    'exLayerFilter': 'レイヤー',
    'exSelBase': '基準',
    'exCelsLayersOut': '出力するレイヤー',
    'exSelAttach': 'アタッチ',
    'exSelSheet': 'シートのみ',
    'exSelDirection': 'ディレクション',
    'exSelCustom': 'カスタム',
    'exPaperLabel': '用紙',
    'exTakeLatest': '最新',
    'exFolders': 'フォルダ作成',
    'exNameParts': '名前指定',
    'exFoldersTip':
        '選んだ名前ごとにフォルダを作って書き出します。プロジェクト › カット › '
        'レイヤーの順に入れ子になります。例: プロジェクト/カット/A/A1.png',
    'exNamePartsTip':
        '選んだ名前をファイル名に入れます。プロジェクト_カット_ の後に'
        'レイヤー名とセル番号が続きます。例: プロジェクト_カット_A1.png',
    'exCutFolderHeld': '範囲がプロジェクトのときはカットごとにフォルダを作ります。',
    'exTarget': '対象',
    'exLayer': 'レイヤー',
    'exCelCount': '{n}枚',
    'exCelCountOne': '{n}枚',
    'exUnnamedCels': '名前のないセルが{n}枚あり、書き出されません',
    'exUnnamedCelsOne': '名前のないセルが{n}枚あり、書き出されません',
    'exProject': 'プロジェクト',
    'exCut': 'カット',
    'exWhite': '白',
    'exBlack': '黒',
    'exBackground': '背景',
    'exOnScreen': '画面表示',
    'exStratumPaper': '用紙',
    'exStratumForm': '書式',
    'exStratumContent': 'テキスト',
    'exStratumPicture': '絵',
    'exStratumInk': 'インク',
    'exLeftOutOfTheFile': 'ファイルに収められなかったものがあります。',
    'exNoCels': '（セルなし）',
    'exNoCuts': '（カットなし）',
    'exPresets': 'プリセット',
    'exQueue': 'キュー',
    'exSize': 'サイズ',
    'exCelSize': 'セルサイズ',
    'exCutSize': 'カットサイズ',
    'exRealSheet': '実寸用紙',
    'imNotTvpp': 'このファイルはTVPaintプロジェクトとして読めません。',
    'imNotClip': 'このファイルはCLIP STUDIO PAINTのファイルとして読めません。',
    'imLeftBehind': '一部をそのままの形では取り込めませんでした。',
    'imWarningCount': '警告 {n} 件',
    'imWarningCountOne': '警告 {n} 件',
    'imFileUnreadable': 'ファイルを読めませんでした — クラウド上のファイルなら、少し後にもう一度お試しください。',
    'imNotFoundTemplate': '見つかりません: {path}',
    'importWarning.stagedCopy': 'その場で読めなかったため一時コピーから開きました — この文言が出たら知らせてください。',
    'importWarning.soundMissing': 'この場所に音声ファイルがありません: {path}',
    'importWarning.celUnreadable': '{file}: 絵を読めませんでした — {detail}',
    'importWarning.fileUnreadable': '{file}: ファイルを読めませんでした — {detail}',
    'importWarning.celLeftOutUnread': '{place}: 読めなかったため除きました',
    'importWarning.soundLeftOutUnread': '{name}: 音声を読めなかったため除きました',
    'importWarning.frameLeftOutRefused': '{place}: グラフィックカードが描けなかったため除きました',
    'importWarning.psdBitDepth': '{depth}ビットのドキュメントを8ビットに落としました。',
    'importWarning.psdVectorMask': '{name}: ベクターマスクを無視しました。',
    'importWarning.psdExtraChannels': 'ドキュメントの余分なチャンネルを無視しました。',
    'importWarning.psd32Bit': '32ビットの予測チャンネルデータには対応していません。',
    'importWarning.psdDuotone': 'ダブルトーンをグレースケールとして読みました。',
    'importWarning.psdMultichannel': 'マルチチャンネルを最初のチャンネルのグレースケールとして読みました。',
    'importWarning.psdIndexedNoPalette': 'パレットのないインデックスカラーをグレースケールとして読みました。',
    'importWarning.psdCmyk': 'CMYKをプロファイルなしでRGBに変換しました — 色が変わります。',
    'importWarning.psdLab': 'LabをプロファイルなしでRGBに変換しました — 色が変わります。',
    'importWarning.clippingNotApplied': '{name}: クリッピングマスクは適用しませんでした。',
    'importWarning.layerEffectsNotApplied': '{name}: レイヤー効果は適用しませんでした。',
    'importWarning.layerMaskNotApplied': '{name}: レイヤーマスクは適用しませんでした。',
    'importWarning.trackMatteNotApplied': '{name}: トラックマットは適用しませんでした。',
    'importWarning.passThroughNotApplied': '{name}: 「通過」は適用しませんでした。',
    'importWarning.lockNotImported': '{name}: ロックを外して読み込みました。',
    'importWarning.borderTypeAsRepeatEdgePixels':
        '{name}: 境界の種類の反射・ラップアラウンドは After Effects にないため、「エッジピクセルを繰り返す」で書き出しました。',
    'importWarning.borderTypeAsBlack':
        '{name}: After Effects のブラー（方向）・ブラー（放射状）には境界の種類がないため、ブラックで書き出しました。',
    'importWarning.maskModeAsItOpens':
        '{name}: After Effects ではマスクのモードと反転にキーを打てないため、最初のフレームの値で書き出しました。',
    'importWarning.gradientMapAsTritone':
        '{name}: After Effects の「トライトーン」は 3 色のため、グラデーションマップを両端と中央の色で書き出しました。',
    'importWarning.lensBlurAsHardAndWhite':
        '{name}: After Effects の「ブラー（カメラレンズ）」には「エッジの柔らかさ」「色収差」「ハイライトのカラーを保持」がないため、これらを除いて書き出しました。',
    'importWarning.vignetteAsCircle':
        '{name}: After Effects の「円」は半径が一つのため、ビネットの楕円を円として書き出しました。',
    'importWarning.tdtsHasNoSuchTerm': '{name}: 指示「{term}」は TDTS に番号がないため、書き出していません。',
    'importWarning.tdtsHasTermByStrength':
        '{name}: 「{term}」は TDTS では強さ（弱・中・強）ごとの指示のため、強さを選んでいないものは書き出していません。',
    'importWarning.tdtsHasNoWritingBeside':
        '{name}: 指示に添えた文字と A→B は TDTS に書く欄がないため、書き出していません。',
    'importWarning.tdtsHandedOverLacks':
        '{name}: 選んだファイルにこのカットのシートがないため、新規ファイルとして書き出しました。',
    'importWarning.xdtsTermToeiLacks':
        '{name}: 指示「{term}」は東映デジタルタイムシートの一覧にないため、そのアプリでは名前のないフェードのように表示されます。',
    'importWarning.xdtsTermToeiHasByStrength':
        '{name}: 「{term}」は東映デジタルタイムシートでは強さ（弱・中・強）ごとの指示のため、強さを選んでいないものは、そのアプリでは名前のないフェードのように表示されます。',
    'importWarning.psdBlend': '{name}: 描画モード「{mode}」に相当するものがありません — 通常にしました。',
    'importWarning.folderNoCutNumber': 'フォルダー名にカット番号が見つかりません。',
    'importWarning.tvpMuted': '{file}: トラックはミュートでした — 音はそのまま繋いでいます。',
    'importWarning.tvpBlend': '{name}: 描画モード「{mode}」に相当するものがAnicelにありません — 通常として取り込みました。',
    'importWarning.tvppHoldNoDrawing': '{name}: フレーム{frame}のホールドが受け継ぐ絵がありません。',
    'importWarning.tvppChunkBroken': 'クリップ{n}: @{at} でチャンクの連なりが切れました — 以降のデータは捨てます。',
    'importWarning.clipRead': 'ファイルの一部をたどれませんでした: {detail}',
    'importWarning.clipLightTable': 'ライトテーブルの参照画像{count}枚は取り込みませんでした。',
    'importWarning.clipFps': 'タイムラインごとにフレームレートが違います — プロジェクトは最初のタイムラインの {fps} fps にしました。',
    'importWarning.clipUnplaced': '{name}: どのタイムラインにも置かれていないセルが{count}枚あります — 取り込みませんでした。',
    'importWarning.clipNoSuchCel': '{name}: フォルダーにないセルを指すキーが{count}個あります。',
    'importWarning.clipCelLayers': '{name}: セルの中のレイヤーは、ほかのセルと同じ名前なら名前で、それ以外は上から何番目かで行に分けました — それぞれの名前とフォルダーは残りません。',
    'importWarning.clipSpread': '{name}: {count}枚のセルで、フォルダーの不透明度や合成モードを中の各レイヤーに分けて付けました — レイヤーが重なる所は見え方が変わることがあります。',
    'importWarning.clipLineOrder': '{name}: {count}枚のセルで、2枚のレイヤーの重なり順がCLIP STUDIOと逆になりました — レイヤーが重なる所は見え方が変わることがあります。',
    'importWarning.clipVector':
        '{name}: ベクターレイヤー — 丸ペンで描画しました。ブラシの形と質感は再現していません。',
    'importWarning.clipVectorUnread':
        '{name}: 読めない種類のベクター線 {count} 本 — 描画していません。',
    'importWarning.clipSound': '{name}: 音声レイヤーは取り込みませんでした。',
    'importWarning.clipSoundMissing':
        '{name}: その音声がファイルに入っていません — 再生しません。',
    'importWarning.clipSoundSpeed':
        '{name}: CLIP STUDIO では別の速度で再生しています — ここでは元の速度で再生します。',
    'importWarning.clipSoundVolume':
        '{name}: クリップの途中で音量が変わります — クリップの始まりの音量にしました。',
    'importWarning.clipCurve':
        '{name}: 読み込めない補間のキーがあります — その間はまっすぐ動きます。',
    'importWarning.unsupportedLayerKind':
        '{name}: このレイヤーの種類には対応していません。',
    'importWarning.clipBlend': '{name}: 合成モード {mode} に相当するものがありません — 通常にしました。',
    'importWarning.clipNotColour': '{name}: グレー・モノクロのレイヤー — 描画していません。',
    'importWarning.clipTransform': '{name}: 画像の拡大縮小・回転は適用していません。',
    'importWarning.clipTextUnread': '{name}: 設定を読めないテキスト — 取り込みませんでした。',
    'importWarning.clipTextAlign':
        '{name}: このアプリでは組めない揃え方の行 — CLIP STUDIO が描いたまま表示し、編集すると一つの揃え方で組み直します。',
    'importWarning.clipTextSpacing':
        '{name}: 不揃いな行間 — CLIP STUDIO が描いたまま表示し、編集すると均等な行間で組み直します。',
    'importWarning.clipTextDistorted':
        '{name}: 歪んだテキスト — CLIP STUDIO が描いたまま表示し、編集すると歪みなしで組み直します。',
    'importWarning.clipTextSetHere':
        '{name}: このアプリで組んだテキスト — CLIP STUDIO が描いた画像がファイルにないか、読めませんでした。',
    'importWarning.brushPackUnreadable':
        'このファイルは Anicel のブラシファイルとして読み込めません。',
    'importWarning.brushPackNotOurs': 'このファイルは Anicel のブラシファイルではありません。',
    'importWarning.brushPackNewer':
        'このブラシファイルは新しいバージョンの Anicel で書かれています（形式 {version}）。'
        'このビルドが読めるのは {readable} までです。',
    'importWarning.brushPackEmpty': 'このブラシファイルにはブラシが入っていません。',
    'importWarning.brushPackDamaged': 'このブラシファイルは壊れていて読み込めませんでした。',
    'importWarning.abrTooShort': 'ABR ファイルとしては短すぎます。',
    'importWarning.abrOldVersion':
        'ABR バージョン {version}（Photoshop 6 の頃）にはまだ対応していません。'
        '新しい Photoshop でブラシを保存し直してください。',
    'importWarning.abrUnknownVersion': '対応していない ABR ファイルです（バージョン {version}）。',
    'importWarning.abrCorruptSection': 'ABR のセクションの長さが壊れています。',
    'importWarning.abrNoBrushes': 'ABR ファイルにブラシが見つかりません。',
    'importWarning.sutUnreadable':
        'このファイルは読み込める CLIP STUDIO のブラシではありません（{error}）。',
    'importWarning.sutNoBrushData': 'このファイルに CLIP STUDIO のブラシデータが見つかりません。',
    'importWarning.brushNothingImportable': 'ファイルに読み込めるブラシがありませんでした。',
    'importWarning.tvpxNoPanel': 'このファイルに TVPaint のカスタムパネルが見つかりません。',
    'fileType.anicel': 'Anicel プロジェクト',
    'fileType.wav': 'WAV 音声',
    'fileType.anibrush': 'Anicel ブラシ',
    'fileType.anipreset': 'Anicel プリセット',
    'fileType.anisettings': 'Anicel 設定',
    'exclusionReason.processSubfolder': '工程サブフォルダー（アーカイブ）',
    'exclusionReason.unrecognized': '認識できない名前',
    'exclusionReason.excludedName': '除外する名前',
    'exclusionReason.memoText': 'メモのテキスト',
    'exclusionReason.insertionLettersOff': '中割り記号はオフ',
    'exFrameCount': '{n}フレーム',
    'exFrameCountOne': '{n}フレーム',
    'exPageCount': '{n}ページ',
    'exPageCountOne': '{n}ページ',
    'exFileCount': '{n}ファイル',
    'exFileCountOne': '{n}ファイル',
    'exJobCount': 'ジョブ{n}件',
    'exJobCountOne': 'ジョブ{n}件',
    'exContePageCount': 'コンテ{n}ページ',
    'exContePageCountOne': 'コンテ{n}ページ',
    'exCancelledAfterTemplate': '{count}を書き出したところで中止しました。',
    'exCancelledVideoTemplate': '{count}を書き出したところで中止しました（途中までの動画は残しています）。',
    'exCancelled': '書き出しを中止しました。',
    'exDoneTemplate': '{count}を書き出しました。',
    'exDoneSkippedTemplate': '{count}を書き出しました（空の{skipped}件は飛ばしました）。',
    'exDoneFileTemplate': '{name}を書き出しました。',
    'exDoneVideoTemplate': '動画を書き出しました（{count}）。',
    'exDoneConteDocumentTemplate': '{name}を書き出しました（{count}）。',
    'exNothingInFrame': '書き出すものがありません（空のフレーム）。',
    'exFailedTemplate': '書き出しに失敗しました: {error}',
    'exQueueRestTemplate': 'キュー: {count}完了{failed}{rest}。',
    'exQueueFailedTemplate': '、{n}件失敗',
    'exQueueRestKept': '、残りは保持',
    'exFileLabel': 'ファイル',
    'exOrderAsksFirst': '場所を指定してから書き出します',
    'exOrderAsksAfter': '書き出したあとに場所を指定します',
    'exOrderAsksFirstOffDrive': '場所を指定してから書き出します・Google ドライブには書き出せません',
    'exSeMuxedTemplate': 'SE多重化 · {codec}',
    'exVectorPdf': 'ベクターPDF',
    'exFxOn': 'FXオン',
    'exFxOff': 'FXオフ',
    'exFxBasic': 'FX基本のみ',
    'exFxBasicOnly': '基本のみ',
    'exTabSequence': '連番',
    'exSizeCamera': 'カメラ',
    'exSizeCanvas': 'カンバス',
    'exPageImage': 'ページ画像',
    'exSaveCurrent': '+ 現在の設定を保存',
    'exRenderQueue': 'レンダーキュー',
    'exRenderAll': 'すべてレンダー',
    'exJobQueued': '待機中',
    'exJobDone': '完了',
    'exJobFailed': '失敗',
    'exJobCancelled': '中止',
    'exJobTemplate': 'ジョブ{id} · {tab}',
    'exIncludeAll': 'すべて',
    'exCutsIncludedTemplate': '{n} / {total} カット',
    'exNeedsFfmpeg': 'このマシンのPATHにFFmpegが必要です。',
    'exCheckingEncoders': 'このマシンのエンコーダーを確認中…',
    'exNotInThisBuild': 'このビルドではまだ使えません。',
    'exBitrateAuto': '自動',
    'exGifPalette': '減色',
    'exGifColors': '色数',
    'exGifDither': 'ディザ',
    'exGifLoop': 'ループ',
    'exGifOctree': 'オクトリー',
    'exGifNeural': 'ニューラル',
    'exGifBlackWhite': '白黒',
    'exGifForever': '無限',
    'exGifPlays': '{n}回',
    'exGifPlaysOne': '{n}回',
    'exCanvasTemplate': 'カンバス {size}',
    'exCanvasPerCut': 'カンバス（カットごと）',
    'imImport': 'インポート',
    'imKeepSuffix': '接尾辞を記憶',
    'imKeepSuffixOfTemplate': '接尾辞「{letters}」を記憶',
    'imSuffixIsTemplate': '接尾辞「{letters}」＝{correction}',
    'imSelectAll': 'すべて選択',
    'imFile': 'ファイル',
    'imInto': '配置先',
    'imFit': 'フィット',
    'imModified': '更新日時',
    'imSize': 'サイズ',
    'imResolution': '解像度',
    'imExcluded': '除外',
    'imPlaceTitleTemplate': '配置 — {name}',
    'imModeKeep': '埋め込み',
    'imModeReference': 'リンク',
    'imBake': 'ラスタライズ',
    'imOptions': 'オプション',
    'imBundle': 'まとめ',
    'imEmptyBundle': '空のまとめ',
    'imBundleCountTemplate': 'まとめ{n}個',
    'imBundleRows': '{n}行',
    'imBundleRowsOne': '{n}行',
    'imBundleNumber': '番号',
    'imLetOutOfBundle': 'まとめを解除',
    'imIntoThatCutTemplate': '既存のカット {name}',
    'imIntoOneOfThoseCutsTemplate': '{count}つ中{place}番目のカット {name}',
    'imIntoNewCutTemplate': '新規カット {name}',
    'imIntoCutsNewFolder': '現在のカットの新規フォルダー',
    'imIntoMediaNewFolder': 'メディアの新規フォルダー',
    'imFolderHasNoFileTemplate': '{name}: このフォルダーの直下にファイルがありません。',
    'imPictureAndSound': '絵 + 音',
    'imPictureOnly': '絵のみ',
    'imSoundOnly': '音のみ',
    'imRunSpanTemplate': '{first}–{last}（{n}枚）',
    'imRateTitleTemplate': '動画 {movie}・プロジェクト {project}',
    'imRateBody': '動画とプロジェクトの速度がわずかに違います。どちらに合わせますか？',
    'imRateKeepTemplate': '{project} のまま',
    'imRateKeepTipTemplate':
        '絵と音は合ったまま、動画のフレームとは約{seconds}秒ごとに1フレームずつずれます。',
    'imRateFitMovieTemplate': '動画を {project} に合わせる',
    'imRateFitSoundTemplate': '音を {project} に合わせる',
    'imRateFitTipPictureAndSound':
        '動画の絵と音をプロジェクトの速度（0.1%差）で書き直して取り込みます。動画のフレームと1つずつ合います。',
    'imRateFitTipPicture':
        '動画の絵をプロジェクトの速度（0.1%差）で書き直して取り込みます。動画のフレームと1つずつ合います。',
    'imRateFitTipSound':
        '動画の音をプロジェクトの速度（0.1%差）で書き直して取り込みます。動画のフレームと1つずつ合います。',
    'imRateTakeTemplate': 'プロジェクトを {movie} に合わせる',
    'imRateTakeTipTemplate': 'プロジェクトを {movie} に変えます。音のタイミングは維持されます。',
    'commonOn': 'オン',
    'commonOff': 'オフ',
    'imFitOriginal': '原寸',
    'imFitContain': '比率を保って伸ばす',
    'imFitStretch': '比率を無視して伸ばす',
    'imIntoNewLayer': '新規レイヤー',
    'imIntoSeRow': 'SE行',
    'imIntoBlankCels': '空セル',
    'imIntoRowCellTemplate': '{row} · {frame}コマ目',
    'imIntoNewCut': '新規カット',
    'imIntoNewProject': '新規プロジェクト',
    'imPsdMerge': 'レイヤーを統合',
    'imPsdExpand': 'レイヤーを保持',
    'imNoSource': 'ソースが選ばれていません',
    'imOnlyPicked': '選んだファイルのみ',
    'imWithTheirRuns': '連番も一緒に',
    'imAddFiles': 'ファイルを追加',
    'imAddFolder': 'フォルダを追加',
    'imFileCountTemplate': '{n}個のファイル',
    'imStatusImporting': 'インポート中…',
    'imStatusNothing': '何もインポートされませんでした。',
    'imStepRecoding': 'トリミングした動画を再エンコード中…',
    'imStepWritingSpan': '切り出した範囲をファイルに書き出し中…',
    'imStepReading': 'ファイルを読み込み中…',
    'imStepCarrying': 'ファイルをプロジェクトに埋め込み中…',
    'imStepRasterizing': 'セルにラスタライズ中…',
    'imUnreadableTemplate': '{name}: ファイルを読めませんでした。',
    'imLacksPictureTemplate': '{name}: このファイルには{number}番目の画像がありません。',
    'imPagesFailedTemplate':
        '{name}: {n}ページを描画できませんでした — そのセルは空のままです。',
    'imFramesFailedTemplate':
        '{name}: {n}フレームをデコードできませんでした — そのセルは空のままです。',
    'imNoPdfRendererTemplate': '{name}: このビルドには PDF レンダラーがありません。',
    'imCouldNotImportTemplate': '{name}: インポートできませんでした。',
    'imPsdNoLayersTemplate':
        '{name}: 展開するレイヤーがありません — 統合で読み込んでください。',
    'imKeepExplain': 'プロジェクトファイルが圧縮して持ちます。元のファイルはそのままです。',
    'imReferenceExplain': 'ファイルはその場所に残り、プロジェクトはそれを指します。',
    'imLinkNeedsAPath': 'フォルダのパスがなくコピーとして読み込んだファイルなので、リンクできません — 端末のストレージから選んでください。',
    'mpFileMissing': 'ファイルが見つかりません — リンクし直してください',
    'mpInUseOnTimeline': 'タイムラインで使用中',
    'mpNameEmpty': 'メディア名を入力してください。',
    'exCameraTemplate': 'カメラ {size}',
    'toolBrush': 'ブラシ',
    'toolEraser': '消しゴム',
    'toolEyedropper': 'スポイト',
    'toolFill': '塗りつぶし',
    'toolText': 'テキスト',
    'toolShape': '図形',
    'textToolSelectedText': '選択中のテキスト',
    'textToolDeleteText': 'テキストを削除',
    'textToolLetters': '文字',
    'textToolBox': 'ボックス',
    'textToolFont': 'フォント',
    'textToolSize': 'サイズ',
    'textToolTracking': '字間',
    'textToolBold': '太字',
    'textToolItalic': '斜体',
    'textToolUnderline': '下線',
    'textToolStrikethrough': '取り消し線',
    'textToolColor': '色',
    'textToolOutline': 'フチ',
    'textToolOutlineWidth': 'フチの太さ',
    'textToolAlign': '揃え',
    'textToolAlignLeft': '左',
    'textToolAlignCenter': '中央',
    'textToolAlignRight': '右',
    'textToolCentreAcross': '左右中央',
    'textToolCentreDown': '上下中央',
    'textToolBoxWidth': 'ボックス幅',
    'textToolWidthAuto': '自動',
    'textToolWidthFixed': '固定',
    'textToolLineHeight': '行間',
    'textToolLetterWidth': '水平比率',
    'textToolSkew': '傾き',
    'textToolBackground': '背景',
    'textToolIntoDrawing': 'ラスタライズ',
    'textToolWriting': '文字方向',
    'textToolWritingLines': '横書き',
    'textToolWritingColumns': '縦書き',
    'textToolAlignTop': '上',
    'textToolAlignBottom': '下',
    'textToolFontImport': 'フォントファイルを読み込み',
    'textToolFontDelete': 'フォントを削除',
    'textToolFontsOfProject': 'このプロジェクトのフォント',
    'textToolFontsOfDevice': 'このデバイスのフォント',
    'textToolFontTakeOut': 'プロジェクトから外す',
    'textToolFontStaysOnThisDevice':
        'このフォントは編集する文書への埋め込みが許可されていないため、'
        '別の端末で開くと別のフォントになります。',
    'textToolFontNotOnThisDevice': 'この端末にないフォントのため、別のフォントで表示されます。',
    'textToolFontUnreadable': 'フォントファイルとして読み込めませんでした。',
    'textToolFontIsTheApps': 'アプリにすでに入っているフォントです。',
    'textToolFontNotKept': 'フォントを保存できませんでした。',
    'toolSelect': '選択',
    'toolTransform': '変形',
    // TVPaint's own term for this verb in Japanese studios.
    'toolShapeFill': '図形の塗り',
    'toolCutNothingHeld': 'まだ何も持っていません',
    'toolCutHoldingTemplate': '{size} px を持っています',
    'toolLibraryEmpty': '表示するものがありません',
    'toolCutPasteAtOrigin': '元の位置に貼り付け',
    'toolCutRegisterTip': '先端として登録',
    'toolCutDeletesSource': '元画像を削除',
    'toolCutRun': '実行',
    'toolReadSource': '参照',
    'toolReadsEveryVisibleLayer': '表示中のすべてのレイヤー',
    'brushSettingsTitle': 'ブラシ設定',
    'toolShapeRect': '矩形',
    'toolShapeEllipse': '楕円',
    'toolShapeRegularPolygon': '正多角形',
    'toolShapeLasso': '投げ縄',
    'toolShapePolygon': '多角形',
    'toolShapeLine': '直線',
    'toolShapeSelectTemplate': '{shape}選択',
    'toolShapeCutTemplate': '{shape}カット',
    'toolShapeFillTemplate': '{shape}塗り',
    'toolShapeDrawTemplate': '{shape}描画',
    'shapeToolDraws': '描画',
    'shapeToolStroke': '線',
    'shapeToolFill': '塗り',
    'shapeToolStrokeAndFill': '線と塗り',
    'shapeToolType': '種類',
    'shapeToolTypePlain': '通常',
    'shapeToolLineJoin': '線のつなぎ',
    'shapeToolCornersSharp': 'シャープ',
    'shapeToolCornersRound': '丸',
    'shapeToolRatioLock': '比率を固定',
    'shapeToolFromCenter': '中心から',
    'shapeToolTurnsAfter': '確定後に角度調整',
    'shapeToolAngleSnap': '角度スナップ',
    'shapeToolSnapAngle': '角度',
    'shapeToolRoundness': '角の丸み',
    'shapeToolRoundnessBy': '指定方法',
    'shapeToolRoundnessRatio': '比率',
    'shapeToolRoundnessLength': '長さ',
    'shapeToolArrowheads': '矢印',
    'shapeToolArrowheadsNone': 'なし',
    'shapeToolArrowheadsStart': '始点',
    'shapeToolArrowheadsEnd': '終点',
    'shapeToolArrowheadsBoth': '両方',
    'shapeToolArrowheadSize': '矢印のサイズ',
    'toolShapePolygonCorners': '角の数',
    'brBrushesTitle': 'ブラシ',
    'brGroupNameField': 'グループ名',
    'commonCreate': '作成',
    'brRenameBrush': 'ブラシ名を変更',
    'brBrushNameField': 'ブラシ名',
    'brGroupNameEmpty': 'グループ名は空にできません。',
    'brBrushNameEmpty': 'ブラシ名は空にできません。',
    'brResetLibraryBody':
        'ライブラリ全体 — すべてのグループ、読み込んだパック、保存したブラシ — を組み込みのブラシで置き換えますか？',
    'brSize': 'サイズ',
    'brOpacity': '不透明度',
    'brFlow': '流量',
    'brMixing': '混色',
    'brMixingMethod': '方式',
    'brMixingMix': '下地混色',
    'brMixingBlur': 'ぼかし',
    'brPaintAmount': '絵の具量',
    'brPaintDensity': '絵の具濃度',
    'brColorStretch': '色延び',
    'brHardness': '硬さ',
    'stepUp': '1目盛り上げる',
    'stepDown': '1目盛り下げる',
    'stepsFollowToolSizesTemplate': '{panel}パネルにあるサイズの順に変わります。',
    'brEdgeNone': 'なし',
    'brSpacing': '間隔',
    'brAngle': '角度',
    'brRoundness': '真円率',
    'brScale': '拡大率',
    'brScatter': '散布',
    'brScatterCount': '個数',
    'brScatterBothAxes': '両軸',
    'brTipRotation': '向き',
    'brRotationFixed': 'なし',
    'brRotationDirection': '線の方向',
    'brRotationPenTilt': 'ペンの方向',
    'brRotationPenTwist': 'ペン軸の回転',
    'brTipOrder': '繰り返し方法',
    'brTipOrderRepeat': '繰り返し',
    'brTipOrderPingPong': '折り返し',
    'brTipOrderHoldLast': '繰り返さない',
    'brTipOrderRandom': 'ランダム',
    'brTipOrderOneLap': '一巡のみ',
    'brTipOrderShuffledLap': 'ランダムに一巡',
    'brTipOrderLean': 'ペンの傾き',
    'brTipsPerTurn': '1回の先端数',
    'brBrushTip': 'ブラシ先端',
    'brTipNone': 'なし',
    'brDualTip': 'デュアル先端',
    'brTexture': '質感',
    'brTextureDensity': '濃度',
    'brTextureInvert': '濃度反転',
    'brTextureBrightness': '明るさ',
    'brTextureContrast': 'コントラスト',
    'brAddTipImage': '画像から先端を追加',
    'brRenameTip': '先端の名前を変更',
    'brDeleteTip': '先端を削除',
    'brDeleteTipBodyTemplate': '「{name}」をライブラリから削除します。',
    'brStabilizer': '手ブレ補正',
    'brStabilizerOn': '手ブレ補正を適用',
    'brStabilizerBySpeed': '速度で補正',
    'brBySpeedSlow': 'ゆっくり',
    'brBySpeedFast': 'すばやく',
    'brPostCorrection': '描いた後に補正',
    'brPostBySpeed': '速度で調整',
    'brPostByViewScale': '表示倍率で調整',
    'brPostBezier': 'ベジェ曲線',
    'brInLength': '入り',
    'brOutLength': '抜き',
    'brInOutSize': 'サイズ最小値',
    'brInOutFlow': '流量最小値',
    'brSharpenCorners': '角をとがらせる',
    'brGroupInk': 'インク',
    'brGroupTip': 'ブラシ先端',
    'brGroupMixing': '混色',
    'brGroupScattering': '散布',
    'brGroupDual': 'デュアルブラシ',
    'brGroupTexture': '質感',
    'brGroupCorrection': '補正',
    'brGroupInAndOut': '入り抜き',
    'brDetailTitle': 'ブラシ詳細',
    'brResetHeldBrush': 'ブラシを初期設定に戻す',
    'brShowInPanel': 'パネルに表示',
    'brHideFromPanel': 'パネルに表示しない',
    'shortcutAction.frame-auto-create': 'フレーム自動生成',
    'brBlend': '合成',
    'brBlendMode': 'ブラシの合成モード',
    'toolBlend': '合成モード',
    'brDualBlend': 'デュアルの合成',
    'brTextureMode': 'テクスチャ合成',
    'brTextureModeCompare': '比較',
    'brTextureModeOutline': '輪郭',
    'brTextureModeHeight': '高さ',
    'brTextureModeGentleHeight': '高さ（ゆるやか）',
    'brTextureModeLinearHeight': '高さ（リニア）',
    'brTextureModeOfPhotoshopTemplate': '{name}（Photoshop）',
    'brEditGroup': 'グループを編集',
    'brFolderIcon': 'フォルダーのアイコン',
    'brFolderName': 'フォルダー名',
    'brFeather': 'ぼかし',
    'brTolerance': '許容値',
    'brGapClose': '隙間閉じ',
    'brGrowShrink': '拡張 / 収縮',
    'brAntiAlias': 'アンチエイリアス',
    'selNudgeUp': '上へずらす',
    'selNudgeDown': '下へずらす',
    'selNudgeLeft': '左へずらす',
    'selNudgeRight': '右へずらす',
    'brFillBeyondCanvas': 'カンバス外も塗る',
    'brFillContinuous': '連続塗り',
    'brFillGradient': 'グラデーション',
    'brGradientColors': '色',
    'brGradientToSub': 'メイン → サブ',
    'brGradientToClear': 'メイン → 透明',
    'brGradientReverse': '反転',
    'brGradientShape': '形状',
    'brGradientLinear': '直線',
    'brGradientRadial': '円形',
    'brName': '名前',
    'brDisplay': '表示',
    'brTipIcon': '先端アイコン',
    'brStrokePreview': 'ストロークのプレビュー',
    'brNewGroup': 'グループを新規作成',
    'brNewGroupName': '新規グループ',
    'brNewPresetName': 'プリセット {n}',
    'builtinBrush.builtin-basic-group': '基本',
    'builtinBrush.builtin-pencil-group': '鉛筆',
    'builtinBrush.builtin-ink-group': 'ペン',
    'builtinBrush.builtin-dry-media-group': '乾式画材',
    'builtinBrush.builtin-watercolor-group': '水彩',
    'builtinBrush.builtin-paint-group': '油彩',
    'builtinBrush.builtin-airbrush-group': 'エアブラシ',
    'builtinBrush.builtin-blend-group': '色混ぜ',
    'builtinBrush.builtin-texture-group': 'テクスチャ',
    'builtinBrush.builtin-decoration-group': 'デコレーション',
    'builtinBrush.builtin-pencil': '鉛筆 HB',
    'builtinBrush.builtin-soft-pencil': '鉛筆 2B',
    'builtinBrush.builtin-mechanical-pencil': 'シャープペンシル',
    'builtinBrush.builtin-hard-pencil': '鉛筆 2H',
    'builtinBrush.builtin-dark-pencil': '鉛筆 4B',
    'builtinBrush.builtin-colored-pencil': '色鉛筆',
    'builtinBrush.builtin-colored-mechanical-pencil': '色鉛筆シャープ',
    'builtinBrush.builtin-hard-hb': '硬いHB',
    'builtinBrush.builtin-shading-pencil': '寝かせ鉛筆',
    'builtinBrush.builtin-rough-edge': 'ラフ鉛筆',
    'builtinBrush.builtin-ink-pen': 'ハード円ブラシ',
    'builtinBrush.builtin-g-pen': 'Gペン',
    'builtinBrush.builtin-maru-pen': '丸ペン',
    'builtinBrush.builtin-brush-pen': '筆ペン',
    'builtinBrush.builtin-calligraphy': 'カリグラフィ',
    'builtinBrush.builtin-marker': 'マーカー',
    'builtinBrush.builtin-kabura-pen': 'カブラペン',
    'builtinBrush.builtin-technical-pen': 'ミリペン',
    'builtinBrush.builtin-dry-ink': 'かすれインク',
    'builtinBrush.builtin-mechanical-pen': 'シャーペン',
    'builtinBrush.builtin-chalk-preset': 'チョーク',
    'builtinBrush.builtin-charcoal': '木炭',
    'builtinBrush.builtin-pastel': 'パステル',
    'builtinBrush.builtin-crayon': 'クレヨン',
    'builtinBrush.builtin-graphite-stick': 'グラファイトスティック',
    'builtinBrush.builtin-watercolor': '水彩',
    'builtinBrush.builtin-analog-watercolor': 'アナログ水彩',
    'builtinBrush.builtin-wet-watercolor': 'にじみ水彩',
    'builtinBrush.builtin-dense-watercolor': '濃い水彩',
    'builtinBrush.builtin-flat-wash': '平塗り',
    'builtinBrush.builtin-flat-bristle': '平筆',
    'builtinBrush.builtin-gouache': 'ガッシュ',
    'builtinBrush.builtin-oil-brush': '油彩ブラシ',
    'builtinBrush.builtin-palette-knife': 'パレットナイフ',
    'builtinBrush.builtin-dry-brush': 'ドライブラシ',
    'builtinBrush.builtin-airbrush': 'エアブラシ',
    'builtinBrush.builtin-soft-brush': 'ソフト円ブラシ',
    'builtinBrush.builtin-grit-spray': '粗いスプレー',
    'builtinBrush.builtin-blender': '色混ぜ',
    'builtinBrush.builtin-water-blend': '水ぼかし',
    'builtinBrush.builtin-blending-stump': '擦筆',
    'builtinBrush.builtin-blur': 'ぼかし',
    'builtinBrush.builtin-splatter-preset': 'スパッタリング',
    'builtinBrush.builtin-stipple': '点描',
    'builtinBrush.builtin-sponge': 'スポンジ',
    'builtinBrush.builtin-cloud': '雲',
    'builtinBrush.builtin-concrete': 'コンクリート',
    'builtinBrush.builtin-grass': '草',
    'builtinBrush.builtin-sparkle': 'キラキラ',
    'builtinBrush.builtin-snow': '雪',
    'builtinBrush.builtin-bubble': '泡',
    'builtinBrush.builtin-leaves': '葉っぱ',
    'builtinTip.builtin-chalk': 'チョーク',
    'builtinTip.builtin-splatter': 'スパッタリング',
    'builtinTip.builtin-grain': '粒子',
    'builtinTip.builtin-bristle': '筆の毛',
    'builtinTip.builtin-sponge': 'スポンジ',
    'builtinTip.builtin-wet-blot': 'にじみ',
    'builtinTip.builtin-star': '星',
    'builtinTip.builtin-flake': '雪の結晶',
    'builtinTip.builtin-ring': 'リング',
    'builtinTip.builtin-leaf': '葉',
    'builtinTip.builtin-grass-clump': '草むら',
    'builtinTip.builtin-paper-grain': '紙目',
    'builtinTip.builtin-canvas-weave': 'キャンバス目',
    'builtinTip.builtin-cold-press': 'コールドプレス紙',
    'builtinTip.builtin-pencil-side': '鉛筆の芯の腹',
    'builtinTip.builtin-graphite-tooth': '鉛筆の紙目',
    'builtinTip.builtin-colored-pencil-grain': '色鉛筆のかすれ',
    'builtinTip.builtin-pencil-face-0-0': '鉛筆の芯 1-1',
    'builtinTip.builtin-pencil-face-0-1': '鉛筆の芯 1-2',
    'builtinTip.builtin-pencil-face-0-2': '鉛筆の芯 1-3',
    'builtinTip.builtin-pencil-face-1-0': '鉛筆の芯 2-1',
    'builtinTip.builtin-pencil-face-1-1': '鉛筆の芯 2-2',
    'builtinTip.builtin-pencil-face-1-2': '鉛筆の芯 2-3',
    'builtinTip.builtin-pencil-face-2-0': '鉛筆の芯 3-1',
    'builtinTip.builtin-pencil-face-2-1': '鉛筆の芯 3-2',
    'builtinTip.builtin-pencil-face-2-2': '鉛筆の芯 3-3',
    'builtinTip.builtin-pencil-face-3-0': '鉛筆の芯 4-1',
    'builtinTip.builtin-pencil-face-3-1': '鉛筆の芯 4-2',
    'builtinTip.builtin-pencil-face-3-2': '鉛筆の芯 4-3',
    'builtinTip.builtin-pencil-face-4-0': '鉛筆の芯 5-1',
    'builtinTip.builtin-pencil-face-4-1': '鉛筆の芯 5-2',
    'builtinTip.builtin-pencil-face-4-2': '鉛筆の芯 5-3',
    'builtinTip.builtin-pencil-face-5-0': '鉛筆の芯 6-1',
    'builtinTip.builtin-pencil-face-5-1': '鉛筆の芯 6-2',
    'builtinTip.builtin-pencil-face-5-2': '鉛筆の芯 6-3',
    'builtinTip.builtin-pencil-crumb-0': '鉛筆の粒 1',
    'builtinTip.builtin-pencil-crumb-1': '鉛筆の粒 2',
    'builtinTip.builtin-pencil-crumb-2': '鉛筆の粒 3',
    'builtinTip.builtin-hard-lead-0': '硬い芯 1',
    'builtinTip.builtin-hard-lead-1': '硬い芯 2',
    'builtinTip.builtin-hard-lead-2': '硬い芯 3',
    'builtinTip.builtin-hard-lead-3': '硬い芯 4',
    'builtinTip.builtin-hard-lead-4': '硬い芯 5',
    'builtinTip.builtin-hard-lead-5': '硬い芯 6',
    'builtinTip.builtin-hard-lead-6': '硬い芯 7',
    'builtinTip.builtin-hard-lead-7': '硬い芯 8',
    'builtinTip.builtin-hard-lead-8': '硬い芯 9',
    'builtinTip.builtin-hard-lead-9': '硬い芯 10',
    'builtinTip.builtin-hard-lead-10': '硬い芯 11',
    'builtinTip.builtin-hard-lead-11': '硬い芯 12',
    'builtinTip.builtin-hard-lead-12': '硬い芯 13',
    'builtinTip.builtin-hard-lead-13': '硬い芯 14',
    'builtinTip.builtin-hard-lead-14': '硬い芯 15',
    'brRenameGroup': 'グループ名を変更',
    'brDeleteGroup': 'グループを削除',
    'brDeleteEmptyGroupTemplate': '空のグループ「{name}」を削除しますか？',
    'brDeleteGroupTemplateOne': 'グループ「{name}」と中のブラシ1個を削除しますか？',
    'brDeleteGroupTemplate': 'グループ「{name}」と中のブラシ{n}個を削除しますか？',
    'brRenameSelected': '選択中のブラシ名を変更',
    'brDeleteSelected': '選択中のブラシを削除',
    'brSaveAsPreset': '現在の設定をプリセットとして保存',
    'brImportBrushes': 'ブラシを読み込み（.abr、.sut、.sutg、.tvpx）',
    'brResetLibrary': 'ブラシライブラリをリセット',
    'brExportSelected': 'ブラシを書き出し',
    'brExportGroup': 'ブラシグループを書き出し',
    'brExportNothing': '書き出すブラシがありません。',
    'fileExportPlaceUnchosenTemplate': '保存先を選べませんでした: {error}',
    'settingsExportedTemplate': '「{name}」を書き出しました。',
    'settingsExportNotWrittenTemplate': 'ファイルを書き込めませんでした: {error}',
    'settingsExportAll': '設定をすべて書き出す',
    'settingsAllFileName': 'Anicel 設定',
    'settingsRowFrameCount': 'コマ数の入力方式',
    'settingsRowWorkspaceLayout': 'ワークスペース配置',
    'imIntoSettings': '設定',
    'imSettingsGoInPlace': '「設定」に入れる項目は、今の設定が消えます。',
    'imSettingsUnreadable': '読めません',
    'settingsRowSheetLaying': 'タイムシートの反映',
    'clipOpenTitle': 'CLIP STUDIO のファイルを開く',
    'clipOpenCelLayers': 'セルの中のレイヤー',
    'clipOpenAsAttachRows': 'アタッチ行',
    'clipOpenAsInnerLayers': 'インナーレイヤー',
    'commonOpen': '開く',
    'imOntoOpenCut': '現在のカット',
    'imOntoNumberedCut': '番号のカット',
    'imOntoCutNamedTemplate': 'カット {name}',
    'imOntoLinkedCut': '兼用カット',
    'imOntoLinkedToTemplate': 'カット {name} と兼用',
    'imRowsNotOnSheetLeave': '他のレイヤーはそのまま',
    'imRowsNotOnSheetHide': '他のレイヤーを非表示',
    'imRowsNotOnSheetDelete': '他のレイヤーを削除',
    'imRowsNotOnSheetHoldPictures': '削除(絵があります)',
    'imCelsOnNoFrameTemplate':
        '{name}: {row} に同じ番号のセルがないため、タイムラインには置かずレイヤーに追加しました — {cels}',
    'imSheetSoundsLostTemplate':
        '{name}: シートに対応するセリフがないため、音声が外れました — {sounds}',
    'imSheetPicturesOffTemplate':
        '{name}: シートに対応するセルがない絵は、タイムラインには置かずレイヤーに入っています — {rows}',
    'brExportNotWrittenTemplate': 'ブラシファイルを書き込めませんでした: {error}',
    'brExportedOneTemplate': '「{name}」を書き出しました。',
    'brExportedManyTemplate': 'ブラシを{count}個書き出しました。',
    'brExportFallbackName': 'ブラシ',
    'brImportUnreadable': 'このファイルはブラシファイルとして読み込めませんでした。',
    'brImportPickFailedTemplate': 'ファイルを開けませんでした: {error}',
    'fontBroughtTemplate': 'フォント「{family}」をこの端末に読み込みました。',
    'fxPluginInstallTitle': 'FXプラグインをインストール',
    'fxPluginInstall': 'インストール',
    'fxPluginInstallBodyTemplate':
        '{vendor} の「{name}」{version} をインストールしますか？',
    'fxPluginReplacesTemplate': 'この端末のバージョン {version} と置き換わります。',
    'fxPluginUnreadWordsTemplate': '説明の次の指定は読み込めません: {words}',
    'fxPluginInstalledTemplate': 'FXプラグイン「{name}」をインストールしました。',
    'fxPluginUnreadableTemplate': '「{file}」は読み込めるFXプラグインではありません。',
    'fxPluginNeedsAnicelTemplate':
        'FXプラグイン「{file}」にはAnicel {version}以降が必要です。',
    'fxPluginUnopenedTemplate':
        '「{file}」をこの端末でFXプラグインとして開けませんでした: {why}',
    'fxPluginsOfDevice': 'このデバイスのプラグイン',
    'fxPluginDelete': 'プラグインを削除',
    'fxPluginsNotOnDeviceTemplate': 'このデバイスにないプラグイン: {names}',
    'unreadPartsTemplate': 'このバージョンでは読めないため、警告として残したもの: {parts}',
    'unreadTrackTemplate': 'トラック「{name}」',
    'unreadLayerTemplate': 'レイヤー「{name}」',
    'unreadCellsTemplate': 'レイヤー「{name}」のコマ',
    'unreadEffectTemplate': 'エフェクト「{name}」',
    'unreadGuideTemplate': 'ガイド「{name}」',
    'brImportedOneTemplate': '「{file}」からブラシを1個読み込みました。',
    'brImportedManyTemplate': '「{file}」からブラシを{count}個読み込みました。',
    'brImportWarningsTemplate': '{summary}（警告のある項目 {count}件）',
    'brTipUnreadable': 'その画像はブラシ先端として読み込めませんでした。',
    'brTipNoShape': 'その画像には先端に使える見える形がありません。',
    'brTipNotSaved': 'その先端を保存できませんでした。',
    'brExpand': '展開',
    'trFlipHorizontal': '左右反転',
    'trFlipVertical': '上下反転',
    'trPosition': '位置',
    'trScale': '拡大率',
    'trScaleLink': '拡大率を連動',
    'trRotation': '回転',
    'trAnchorPoint': '基準点',
    'trMeshColumns': '横のマス',
    'trMeshRows': '縦のマス',
    'trMesh': 'メッシュ',
    'trFinish': '仕上げ',
    'commonReset': 'リセット',
    'viewFitToView': '画面に合わせる',
    'viewResetView': 'ズームをリセット（100%）',
    'panelSettings': '設定',
    'viewRotateLeft': '表示を左に回転',
    'viewRotateRight': '表示を右に回転',
    'viewFlipHorizontal': '表示を左右反転',
    'viewFlipVertical': '表示を上下反転',
    'viewStraighten': '傾きをリセット（0°）',
    'viewZoomDrag': 'ズーム（ドラッグ）',
    'viewAngleDrag': '表示角度（ドラッグ）',
    'valueTypeIn': '数値を入力',
    'viewCanvasColor': 'カンバスの色',
    'viewPasteboardColor': 'ペーストボードの色',
    'pasteboardTitle': 'ペーストボード',
    'pasteboardInUse': '使用',
    'pasteboardNotInUse': '使用しない',
    'viewBackdropColor': '背景の色',
    'colorUseCurrent': '現在の色を適用',
    'colorNone': 'なし',
    'colorPresent': 'あり',
    'tlSections': 'セクション',
    'tlAllDisplayedLayers': '表示中の全レイヤー',
    'tlShowAll': 'すべて表示',
    'tlHideAll': 'すべて隠す',
    'tlSoloKind': '種類をソロ',
    'tlSoloColor': '色をソロ',
    'tlSoloTake': 'テイクをソロ',
    'tlSoloClips': 'クリッピングをソロ',
    'tlSoloMattes': 'トラックマットをソロ',
    'tlSoloFxOnRows': 'FXオンの行をソロ',
    'tlSoloSheetOnRows': 'シートオンの行をソロ',
    'tlApplyAllFx': 'FXをすべて適用',
    'tlBypassAllFx': 'FXをすべてバイパス',
    'tlAllOnTimesheet': 'すべてシートに載せる',
    'tlAllOffTimesheet': 'すべてシートから外す',
    'tlClearMarkFilter': 'マークフィルターを解除',
    'tlClearTakeFilter': 'テイクソロを解除',
    'tlClearAllClips': 'クリッピングをすべて解除',
    'tlClearAllMattes': 'トラックマットをすべて解除',
    'tlColVisibility': '表示列',
    'tlColLayerKind': 'レイヤー種類列',
    'tlColOnionSkin': 'オニオンスキン列',
    'tlColOpacity': '不透明度列',
    'tlColBlendMode': '合成モード列',
    'tlColFx': 'FX列',
    'tlColMark': 'マーク列',
    'tlColTake': 'テイク列',
    'tlColClip': 'クリッピング列',
    'tlColMatte': 'トラックマット列',
    'tlColTimesheet': 'タイムシート列',
    'tlShowXSheet': 'Xシートで表示',
    'tlShowTimeline': 'タイムラインで表示',
    'cameraViewOn': 'カメラビュー（オン）',
    'cameraViewOff': 'カメラビュー',
    'tlOpenOnionPanel': 'オニオンスキンパネルを開く',
    'tlApplyOnionToDisplayed': '表示中のレイヤーにオニオンスキンを適用',
    'tlClearOnionOnDisplayed': '表示中のレイヤーのオニオンスキンを解除',
    'tlOnionOnDisplayedToggle': '表示中のレイヤーのオニオンスキン(オン/オフ)',
    'tlCollapseAllLayers': 'すべてのレイヤーを折りたたむ',
    'tlExpandAllLayers': 'すべてのレイヤーを展開',
    'railLayerBlendMode': 'レイヤーの合成モード',
    'railBlendModeUp': '前の合成モード',
    'railBlendModeDown': '次の合成モード',
    'railFolderBlendMode': 'フォルダーの合成モード',
    'tlFxBasisTemplate': '{name}の適用対象',
    'tlRasterizeFxTemplate': '{name}をラスタライズ',
    'railHideLayer': 'レイヤーを隠す',
    'railShowLayer': 'レイヤーを表示',
    'railBypassLayerFx': 'レイヤーFXをバイパス',
    'railApplyLayerFx': 'レイヤーFXを適用',
    'railBypassMixedLayerFx': 'レイヤーFXをすべてバイパス（一部オフ）',
    'railBypassTrackFx': 'トラックFXをバイパス',
    'railApplyTrackFx': 'トラックFXを適用',
    'railRemoveFromTimesheet': 'シートから外す',
    'railAddToTimesheet': 'シートに載せる',
    'railCollapseLanes': 'レーンを畳む',
    'railExpandLanes': 'レーンを展開',
    'railShowRowBig': '行を大きく表示',
    'railShowRowSmall': '行を元の大きさに戻す',
    'railOnionSkinOn': 'オニオンスキン（オン）',
    'railOnionSkin': 'オニオンスキン',
    'railLaneGraphOn': 'グラフ（オン）',
    'railLaneGraph': 'グラフ',
    'railLanePinOn': 'すべてのグラフに表示中',
    'railLanePin': 'すべてのグラフに表示',
    'laneGraphValue': '値',
    'laneGraphSpeed': '速度',
    'laneGraphEnlarge': '拡大表示',
    'laneGraphEnlargeOn': '拡大表示（オン）',
    'laneGraphPen': 'ペン',
    'laneGraphPenOn': 'ペン（オン）',
    'laneGraphTransformBox': '変形ボックス',
    'laneGraphTransformBoxOn': '変形ボックス（オン）',
    'laneGraphSnap': 'スナップ',
    'laneGraphSnapOn': 'スナップ（オン）',
    'railClipOn': '下のレイヤーでクリッピング（オン）',
    'railClip': '下のレイヤーでクリッピング',
    'railMatte': 'トラックマット',
    'railMatteByLuminance': 'ルミナンスで抜く',
    'railMatteByAlpha': 'アルファで抜く',
    'railMatteInverted': '反転',
    'tlLayerMark': 'レイヤーマーク',
    'tlLayerMarkNone': 'ラベルなし',
    'tlLayerMarkSource': '上がり',
    'tlLayerTake': 'テイク',
    'layerProcess.paper': '用紙',
    'layerProcess.conte': 'コンテ',
    'layerProcess.art': '美術',
    'layerProcess.layout': 'レイアウト',
    'layerProcess.rough-key': 'ラフ原',
    'layerProcess.key': '原画',
    'layerProcess.inbetween': '動画',
    'layerProcess.finish': '仕上げ',
    'layerProcessAbbrev.paper': '用紙',
    'layerProcessAbbrev.conte': 'コンテ',
    'layerProcessAbbrev.art': '美術',
    'layerProcessAbbrev.layout': 'LO',
    'layerProcessAbbrev.rough-key': 'ラフ原',
    'layerProcessAbbrev.key': '原画',
    'layerProcessAbbrev.inbetween': '動画',
    'layerProcessAbbrev.finish': '仕上',
    'layerRevise.direction': '演出',
    'layerRevise.animation-director': '作画監督',
    'layerRevise.chief-animation-director': '総作画監督',
    'layerRevise.director': '監督',
    'layerRevise.chief-director': '総監督',
    'layerRevise.action-animation-director': 'アクション作画監督',
    'layerRevise.inbetween-check': '動画検査',
    'layerRevise.cell-check': 'セル検査',
    'layerReviseAbbrev.direction': '演出',
    'layerReviseAbbrev.animation-director': '作監',
    'layerReviseAbbrev.chief-animation-director': '総作監',
    'layerReviseAbbrev.director': '監督',
    'layerReviseAbbrev.chief-director': '総監督',
    'layerReviseAbbrev.action-animation-director': 'アク作',
    'layerReviseAbbrev.inbetween-check': '動検',
    'layerReviseAbbrev.cell-check': 'セル検',
    'tlLayerTakeNumber': 'テイク{n}',
    'tlRepeat': 'リピート',
    'tlNumberSpeed': '速さ',
    'tlNumberStrength': '強さ',
    'tlNumberLayers': '重ね',
    'tlNumberShare': '割合',
    'tlNumberTime': '時刻',
    'tlNumberKeys': 'キー数',
    'tlNumberMore': '足す値',
    'tlNumberPlain': '数',
    'tlNumberFrom': '始まり',
    'tlNumberTo': '終わり',
    'tlNumberFirst': '始めの値',
    'tlNumberLast': '終わりの値',
    'tlNumberLeast': '最小',
    'tlNumberMost': '最大',
    'tlMotionPingPong': '往復',
    'tlMotionContinue': '続ける',
    'tlMotionWiggle': 'ゆらす',
    'tlMotionFollow': 'ついていく…',
    'tlMotionShowExpression': '式を表示',
    'tlExpression': '式',
    'tlFaultEmpty': '何も書かれていません。',
    'tlFaultTooLong': '長すぎます。',
    'tlFaultTooDeep': 'かっこの入れ子が深すぎます。',
    'tlFaultOutOfPlaceTemplate': '「{said}」はここに置けません。',
    'tlFaultEndsShort': '最後に値が足りません。',
    'tlFaultNotClosedTemplate': '「{said}」が閉じていません。',
    'tlFaultUnknownNameTemplate': '「{said}」というものはありません。',
    'tlFaultNameTakenTemplate': '「{said}」はすでにある名前です。',
    'tlFaultWrongCountTemplate': '「{said}」に渡す値の数が違います。',
    'tlFaultUnknownRowTemplate': '「{said}」という行はありません。',
    'tlFaultCircleTemplate': '互いについていきます: {said}',
    'tlRepeatSelection': '選択範囲をリピート',
    'tlNoLayers': 'レイヤーがありません',
    'rasterizeLeftReferences': '参照のまま残したレイヤーがあります。',
    'tlLegendLayer': 'レイヤー',
    'tlAllDisplayedOpacity': '表示中レイヤー全体の不透明度',
    'tlLinkedWith': '兼用先',
    'tlLayerReference': '参照',
    'tlReferenceSourceShort': '素材より{n}フレーム長い',
    'tlSelectedLayers': '選択したレイヤー',
    'tlReferenceSwap': '参照先を差し替え',
    'tlAudioGroup': '音声',
    'tlSoundVolume': '音量',
    'tlNameTagGroup': 'ネームタグ',
    'tlBurnInGroup': 'バーンイン',
    'tlReferenceGroup': '参照',
    'tlTransformGroup': 'トランスフォーム',
    'tlLaneScale': 'スケール',
    'tlLaneRotation': '回転',
    'tlLanePosition': '位置',
    'tlLanePositionX': 'X 位置',
    'tlLanePositionY': 'Y 位置',
    'tlLaneTellApart': '次元に分割',
    'tlLaneOpacity': '不透明度',
    'tlLaneAnchorPoint': 'アンカーポイント',
    'tlBypassLaneTemplate': '{name}をバイパス',
    'tlApplyLaneTemplate': '{name}を適用',
    'tlRunEdgeNone': 'なし',
    'tlRunEdgeHold': 'ホールド',
    'tlSelectedFrameRange': '選択中のフレーム範囲',
    'tlSelectedLaneRange': '選択中のレーン範囲',
    'tlSelectedCell': '選択中のセル',
    'tlSelectedPanelRange': '選択中のコマ範囲',
    'semLayer': 'レイヤー',
    'semSelectedLayer': '選択中のレイヤー',
    'semTrack': 'トラック',
    'semSelectedTrack': '選択中のトラック',
    'sbVideoTrack': '映像トラック',
    // 🗣️The row KIND's name is the user's (2026-10-02: 「애니메이션 레이어로
    // 이름바꾸자. 일본어도 アニメーション」). ⛔Not 動画 — that word is the
    // in-between PROCESS (`layerProcess.inbetween`), another axis.
    'tlKindAnimation': 'アニメーション',
    'tlKindStoryboard': '絵コンテ',
    'tlKindImage': '画像',
    'tlKindAdjustment': '調整レイヤー',
    'tlKindUnread': '読めない種類',
    'unreadRowsMakeNoCopy':
        'このバージョンで読めないレイヤーがあるカットの兼用・コピー・複製は、'
        '新しいバージョンでのみできます。',
    'tlKindFolder': 'フォルダー',
    'innerLayerNumberedTemplate': 'レイヤー {n}',
    'innerLayerAdd': 'インナーレイヤーを追加',
    'innerLayerDelete': 'インナーレイヤーを削除',
    'innerLayerMergeDown': '下のインナーレイヤーと結合',
    'innerLayerIntoFolder': 'フォルダーに入れる',
    'innerFolderDissolve': 'フォルダーを解除',
    'tlKindSe': 'SE',
    'tlKindTransition': 'トランジション',
    'tlKindCamera': 'カメラ',
    'tlKindSemanticTemplate': '{kind}レイヤー',
    'seNameTagShowLineLabel': 'セリフを表示',
    'seNameTagLineInkLabel': 'セリフの色',
    'seNameTagTrackingLabel': '字間',
    'seNameTagSizeLabel': 'サイズ',
    'seNameTagNameInkLabel': '名前の色',
    'burnInInkLabel': '文字の色',
    'seNameTagBoxColorLabel': 'ボックスの色',
    'seNameTagBoldLabel': '太字',
    'seNameTagItalicLabel': '斜体',
    'seNameTagUnderlineLabel': '下線',
    'seNameTagStrikethroughLabel': '取り消し線',
    'seNameTagPreviewName': '名前',
    'seNameTagPreviewLine': 'セリフ',
    'tlKindInstruction': 'ディレクション',
    'tlNoriShiro': 'のりしろ',
    'shortcutAction.layer-attach-free-above': '上にフリーのアタッチレイヤー',
    'shortcutAction.layer-attach-free-below': '下にフリーのアタッチレイヤー',
    'shortcutAction.layer-attach-synced-above': '上にシンクのアタッチレイヤー',
    'shortcutAction.layer-attach-synced-below': '下にシンクのアタッチレイヤー',
    'tlLayerCommands': 'レイヤー操作',
    'tlFrameCommands': 'フレーム操作',
    'tlCut': 'カット',
    'tlLayer': 'レイヤー',
    'tlFrame': 'フレーム',
    'tlEdit': '編集',
    'tlEditCommands': '編集操作',
    'tlKey': 'キー',
    'shortcutAction.frame-select-row-span': '行全体を選択',
    'linkWindowUnlink': '兼用を解除',
    'linkWindowUnlinkLinkedCut': '兼用カットのレイヤーはカットごと解除します',
    'syncedWith': '同期先',
    'linkWindowUnsync': '同期を解除',
    'tlResetGroup': 'リセット（キーは残す）',
    'tlEffects': 'エフェクト',
    'tlEffectPresets': 'プリセット',
    'tlEffectsOfSound': '音声',
    'tlEffectsOfPicture': '映像',
    'motionPresetsTitle': '動きプリセット',
    'tlMotionPresetsOpen': '動きプリセット…',
    'motionPresetAdd': 'この動きでプリセットを追加',
    'motionPresetBroughtTemplate': '動きプリセット「{name}」を追加しました。',
    'presetKindMotion': '動き',
    'fxPresetsTitle': 'エフェクトプリセット',
    'fxPresetAdd': '選んだエフェクトでプリセットを追加',
    'clipboardHoldsNoCopy':
        'クリップボードの文字には貼り付けられるものがありません。'
        'Anicelでコピーした文字なら、最後のカッコまで全部コピーしてください。',
    'projectHasNoEffectsTemplate': '{name}: エフェクトのあるレイヤーがありません。',
    'keptPresetNameEmpty': 'プリセット名を空にはできません。',
    'keptPresetRename': 'プリセット名を変更',
    'keptPresetExport': '書き出し…',
    'keptPresetImport': 'ファイルから読み込み…',
    'keptPresetDelete': 'プリセットを削除',
    'keptPresetDeleteTemplate': 'プリセット「{name}」を削除しますか？',
    'fxPresetBroughtTemplate': 'エフェクトプリセット「{name}」を追加しました。',
    'presetKindPalette': 'パレット',
    'presetKindShortcuts': 'ショートカット',
    'presetKindSheetForm': '会社用紙',
    'presetKindFx': 'エフェクト',
    'labelWordsTitle': 'カラーラベル設定',
    'labelWordsLanguage': '言語',
    'labelWordsStages': '工程',
    'labelWordsCorrections': '修正',
    'labelWordsShortForm': '略称',
    'labelWordsResetAll': 'すべてリセット',
    'labelWordsBrought': 'カラーラベル設定を読み込みました。',
    'labelWordsSuffixLettersOnly': '接尾辞は英字 a–z で、複数はカンマで区切ります。',
    'labelWordsSuffixTaken': 'ほかの修正と同じ接尾辞です。',
    'presetsUnreadTemplate':
        '{name}: このバージョンの Anicel では読めないプリセットが入っています。',
    'tlAddEffectTemplate': '{name}を追加',
    'tlDropIntoFolderTemplate': '{name} の中へ',
    'tlDropOutOfFolder': 'フォルダの外へ',
    'tlDropAttachSyncedTemplate': '{name} にアタッチ（シンク）',
    'tlDropAttachFreeTemplate': '{name} にアタッチ（フリー）',
    'tlAttachSynced': 'シンクアタッチ',
    'tlAttachFree': 'フリーアタッチ',
    'tlDropDetachAttach': 'アタッチを解除',
    'shortcutAction.layer-rename': 'レイヤー名を変更',
    'shortcutAction.layer-detach': 'アタッチを解除',
    'tlAttachDropsFxRows': 'fx を失うレイヤー',
    'tlAttachDropsFxTitle': 'アタッチすると fx が失われます',
    'tlMergeChangesTitle': '結合すると見た目が変わることがあります',
    'tlMergeChangesBody': '結合したレイヤーは、下のレイヤーの上で違って見えることがあります。',
    'tlMergeChanges': '変わるもの',
    'tlMergeChangeBlend': '通常以外の合成モードが含まれています — 結合したレイヤーは通常になります',
    'tlMergeChangeClip': '選んだレイヤーと選んでいないレイヤーがクリッピングでつながっています',
    'tlMergeChangeReadBy': '選んだレイヤーを、選んでいないレイヤーがマットやブラーマップに使っています',
    'tlMergeChangeFolder': '結合したレイヤーが入るフォルダーの効果が、フォルダーの外から来たレイヤーにもかかります',
    'tlMergeChangeRiderOver': 'アタッチレイヤーがほかの絵を覆うようになります',
    'tlMergeChangeRiderUnder': 'アタッチレイヤーがほかの絵の下に入ります',
    'tlMergeChangeWall': 'ペーストボードの外の部分が切り取られます',
    'tlFxBakeRowsFreedTemplate':
        'ラスタライズで {names} がコンテのコマ1つに2枚以上の絵を見せるようになったため、シンクからフリー（自分のタイミング）に切り替えました。',
    'tlAttachDropsFxBody': 'アタッチレイヤーは自分の fx を持ちません。続けると既存の fx は失われます。実行しますか？',
    'tlPush': '押し出し（コマを開ける）',
    'tlPull': '詰め（コマを詰める）',
    'cnHeadCut': 'カット',
    'cnHeadPicture': '画面',
    'cnHeadAction': '内容',
    'cnHeadDialogue': 'セリフ',
    'cnHeadSeconds': '秒',
    'cnCoverCuts': 'cut',
    'cnCoverArtist': 'コンテ',
    'cnLinkedCuts': '兼用',
    'cnCutHead': 'カット頭',
    'cnCutTail': 'カット尻',
    'cnWholeCut': '全尺',
    'cnOlLength': 'O.L 含む尺',
    'sheetPrintEpisode': '話数',
    'sheetPrintTitle': 'タイトル',
    'sheetPrintScene': 'シーン',
    'sheetPrintCut': 'カット',
    'sheetPrintDuration': 'タイム',
    'sheetPrintName': '原画',
    'sheetPrintPage': 'シート',
    'sheetPrintRepeat': 'リピート',
    'sheetPrintHold': '止め',
    'tlSetCommasN': 'Nコマに設定',
    'tlSetCommaTemplate': '{n}コマに設定',
    'tlProjectAudioRate': 'プロジェクトの音声サンプルレート',
    'tlShowSeRows': 'SE行を表示',
    'tlShowCameraRows': 'カメラ行を表示',
    'tlPinSeRows': 'SE行を固定',
    'tlShowConteWordsRows': '内容行を表示',
    'tlPinCameraRows': 'カメラ行を固定',
    'setLengthAction': '露光の長さの設定',
    'markEveryField': '間隔',
    'frameCountEntryFrames': 'コマ数',
    'frameCountEntrySecondsPlusFrames': '秒+コマ',
    'frameRulerPages': 'ページ',
    'projectFpsTitle': 'プロジェクトのフレームレート',
    'projectFpsField': '1秒あたりのフレーム数',
    'projectFpsRecommended': 'おすすめ',
    'autoNameStartField': '開始番号',
  };

  static const _koValues = <String, String>{
    'launchStageEngine': '엔진 시작',
    'launchStagePlugins': '플러그인 등록',
    'launchStageApp': '앱 준비',
    'launchStageFirstFrame': '첫 화면 그리기',
    'launchProgressRunning': '준비 중…',
    'launchNoticeTitle': '안내',
    'launchNoticeDontShowAgain': '다음부터 표시 안 함',
    'launchNoticeSeePictures': '그림으로 보기',
    'pageNotOpenedTemplate': '브라우저를 열지 못했습니다. 페이지 주소:\n{address}',
    'usageStatsSend': '사용 통계 보내기',
    'usageStatsHelp':
        '켜 두면 앱을 열 때 · 쓰는 동안 55분마다 · 앱을 떠날 때, 쓰고 있다는 것을 '
        'OS와 그 버전 · 기기 모델명 · 앱 빌드 · 앱 언어와 함께 '
        '익명으로 보냅니다. 하루 한 번은 기기 언어와 최근 28일 중 쓴 날의 구간'
        '(처음 / 1–2일 / 3일 이상), 설정 네 가지'
        '(UI 크기 · 강조 색상 · 자동 저장 · 커서)도 보냅니다. '
        '그림 · 프로젝트 · 파일 이름 · 이름 · 기기에 붙인 이름 등 '
        '사용자를 알아볼 수 있는 것은 보내지 않습니다. '
        '끄면 이 기기에 남긴 기록도 지웁니다.',
    'usageStatsTitle': '사용 통계',
    'usageStatsAsk': '사용 통계를 보내시겠습니까? 켜 주시면 Anicel 개발에 도움이 됩니다.',
    'usageStatsChangeLater': '환경설정 ▸ 시스템에서 언제든 바꿀 수 있습니다.',
    'usageStatsDontSend': '보내지 않기',
    'usageStatsDoSend': '보내기',
    'firstRunTitle': '처음 설정',
    'firstRunChangeLater': '환경설정에서 언제든 바꿀 수 있습니다.',
    'firstRunStart': '시작',
    'firstRunPenHeading': '펜',
    'firstRunTabletStandard': '표준',
    'firstRunPaperGoes': '창을 닫으면 그린 것은 사라집니다.',
    'programLanguageLabel': '프로그램 언어',
    'notationLanguageLabel': '표기용 언어',
    'programLanguageHelp': '메뉴·패널·라벨의 언어.',
    'notationLanguageHelp': '타임시트 등 제출물에 인쇄되는 언어.',
    'noCutSelected': '선택된 컷 없음',
    'noticeNoFrameHere': '프레임이 존재하지 않습니다',
    'noticeNothingToCut': '잘라낼 대상이 존재하지 않습니다',
    'noticeNoConteLayer': '콘티 레이어가 존재하지 않습니다',
    'noticeNoSeLayer':
        '시트에 나오는 SE 레이어가 존재하지 않습니다',
    'noticeLayerNotDrawable': '드로잉이 허용되지 않은 레이어입니다',
    'noticeLayerHidden': '숨김 상태인 레이어입니다',
    'noticeEditAttachOwner': '주인 레이어를 편집하세요',
    'noticeAttachNotSynced': '블록이 기준 레이어와 달라 싱크로 바꿀 수 없습니다',
    'noticePasteLeftOutOne': '놓을 자리가 없는 {n}개는 붙이지 못했습니다',
    'noticePasteLeftOut': '놓을 자리가 없는 {n}개는 붙이지 못했습니다',
    'commonCancel': '취소',
    'commonApply': '적용',
    'commonRefresh': '새로고침',
    'commonClose': '닫기',
    'commonAffectedFiles': '해당 파일들',
    'commonYes': '예',
    'commonNo': '아니오',
    'leftSaveTitle': '저장되지 않은 프로젝트',
    'leftSaveAskTemplate': '{name}을(를) 저장하던 중 앱이 종료되었습니다. 열겠습니까?',
    'commonNotice': '알림',
    'tlSharedColourEdit': '색 편집',
    'tlLayerColorKeepAsDefault': '기본색으로 저장',
    'layerColorPresetsTitle': '레이어 컬러 프리셋',
    'layerColorPresetAdd': '지금 색으로 프리셋 추가',
    'layerColorPresetBroughtTemplate': '「{name}」 레이어 컬러 프리셋을 추가했습니다.',
    'exportNoCuts': '이 프로젝트에는 출력할 컷이 없습니다.',
    'exportQueueEmpty': '큐에 작업이 없습니다',
    'exportPresetsEmpty': '프리셋이 없습니다',
    'audioOffsetTitle': 'A/V 오프셋',
    'audioOffsetHelp':
        '소리에 대해 그림을 언제 표시할지 미세 조정합니다. 측정 가능한 지연은 자동 보정되며, 이 설정은 그 잔차를 제거합니다 — 무선 이어폰은 150~300ms 늦으면서 아무것도 보고하지 않는 게 보통입니다. 양수면 그림이 더 늦게 표시됩니다(소리가 늦게 도착하는 경우가 일반적).',
    'audioOffsetLabel': '오프셋',
    'audioUnitFrames': '프레임',
    'audioDevicesTitle': '장치',
    'audioDevicesHelp':
        '재생에 쓸 스피커와 녹음에 쓸 마이크. 변경은 다음 재생부터 적용되며, 분리된 장치는 시스템 기본값으로 대체됩니다.',
    'audioOutputLabel': '출력',
    'audioInputLabel': '입력',
    'audioSystemDefault': '시스템 기본값',
    'audioDeviceDefaultSuffix': ' (기본)',
    'audioDeviceMissingSuffix': ' (미연결)',
    'audioSyncInspectorTitle': '싱크 인스펙터',
    'recordVoiceTooltip': '플레이헤드 위치에 보이스 녹음',
    'recordVoiceStopTooltip': '녹음 정지(테이크 배치)',
    'recordMicOpenFailed': '마이크를 열 수 없습니다 — 환경설정▸오디오와 OS 마이크 권한을 확인하세요.',
    'recordMicPermissionDenied': '마이크 접근이 꺼져 있습니다 — 설정에서 Anicel의 마이크를 허용하세요.',
    'recordMicNotAllowed': '마이크가 허용되어 있지 않습니다 — 환경설정▸오디오▸「마이크 허용」을 켜세요.',
    'recordMicStandIn': '선택한 마이크가 연결되어 있지 않아 시스템 기본 마이크로 녹음했습니다.',
    'recordMicGone': '마이크 연결이 끊겼습니다 — 테이크는 거기까지입니다.',
    'recordTakeClipped': '테이크에 클리핑이 감지되었습니다 — 블록의 빨간 모서리가 표시입니다.',
    'recordClipMarkerTooltip': '이 테이크는 클리핑되었습니다(입력 과대)',
    'tlTransitionCrossingWarning': '컷 경계를 넘어 적용되지 않습니다',
    'tlTransitionCutOl': '컷 O.L',
    'audioMicGainLabel': '마이크 게인(dB)',
    'audioInputChannelLabel': '입력 채널',
    'audioInputChannelDevice': '장치 그대로',
    'audioInputChannelMonoMix': '모노 믹스',
    'audioInputChannelLeft': '왼쪽만',
    'audioInputChannelRight': '오른쪽만',
    'audioClippingNoticeLabel': '클리핑 주의 안내(토스트+블록 마커)',
    'audioDenoiseLabel': '잡음 제거(음성 전용 — 효과음 녹음 시 끄기)',
    'audioInputMeterLabel': '입력 레벨',
    'audioMicrophoneAllowedLabel': '마이크 허용',
    'audioTestSoundLabel': '테스트 사운드',
    'audioCountInLabel': '카운트인(초)',
    'audioCueBeepsLabel': '큐 비프(ADR식 3비프)',
    'audioStreamerLabel': '스트리머(펀치인 와이프)',
    'recordNothingRecording': '녹음 중이 아닙니다.',
    'recordTakeEmpty': '테이크가 비어 있어 배치할 것이 없습니다.',
    'recordPlacementFailed': '녹음을 배치하지 못했습니다.',
    'recordKeptInPool': '녹음을 배치하지 못했습니다. 미디어 패널에 남겨 두었습니다.',
    'recordDroppedFramesTemplate':
        '녹음됐지만 {count}프레임이 유실됐습니다(처리가 따라가지 못함) — 테이크를 확인하세요.',
    'audioGainLabel': '게인',
    'audioPanLabel': '팬',
    'audioMute': '음소거',
    'fpsAudioTitleTemplate': '{from} → {to}: 소리는 어떻게 할까요?',
    'fpsAudioBody':
        '두 레이트는 실제 속도가 0.1% 다르고, 소리는 실시간으로 존재합니다 — 프레임 정확과 시간 정확을 동시에 지킬 수 없습니다.\n\n• 오디오 타이밍 유지: 소리는 실시간을 지키고, 프레임 위치가 0.1% 어긋납니다(약 42초마다 1프레임).\n\n• 오디오 0.1% 당김: 정확한 풀다운 비율로 리샘플합니다(들리지 않는 피치 변화 — 텔레시네 표준 컨폼). 모든 소리가 프레임 범위를 유지합니다.',
    'fpsAudioKeep': '오디오 타이밍 유지',
    'fpsAudioPull': '오디오 0.1% 당김',
    'feedbackTextOnly': '글만 보내기',
    'feedbackWithFiles': '사진·동영상 포함 (Google 로그인)',
    'selectionClosePolygon': '도형 닫기',
    'selectionInvert': '캔버스 밖도 선택 반전',
    'selectionInvertInCanvas': '캔버스 안 선택 반전',
    'toolSelectionMode': '모드',
    'commonSave': '저장',
    'commonOk': '확인',
    'commonDelete': '삭제',
    'commonAdd': '추가',
    'commonRename': '이름 변경',
    'commonLink': '링크',
    'commonPreview': '미리보기',
    'windowTitleTemplate': '{action} ({target})',
    'editNameAction': '이름 편집',
    'editConteWordsAction': '내용 편집',
    'renameLayerEmpty': '레이어 이름은 비울 수 없습니다.',
    'renameCutEmpty': '컷 이름은 비울 수 없습니다.',
    'renameGuideTitle': '가이드 이름 변경',
    'renameGuideField': '가이드 이름',
    'renameGuideEmpty': '가이드 이름은 비울 수 없습니다.',
    'deleteLayerTitle': '레이어 삭제',
    'deleteLayersMessage': '아래 레이어를 삭제할까요?',
    'deleteLayersHeading': '삭제할 레이어',
    'deleteEffectsHeading': '삭제할 이펙트',
    'frameNameConflictTitle': '같은 프레임 이름이 이미 있습니다',
    'frameNameConflictBody':
        '목록의 프레임에 붙을 이름을 같은 레이어의 다른 프레임이 이미 쓰고 '
        '있습니다. 그 이름의 프레임에 링크할까요? 링크하면 같은 이름이 같은 '
        '원화를 공유하고, 목록의 프레임 그림은 버려집니다.',
    'linkedPasteConflictBody':
        '붙여넣는 프레임의 이름을 목록의 프레임이 이미 쓰고 있습니다. '
        '붙여넣는 블록을 그 프레임에 링크할까요? 링크하면 같은 이름이 '
        '같은 원화를 공유해서, 붙여넣은 블록은 목록의 프레임을 보여 '
        '주고 복사해 온 그림은 들어오지 않습니다.',
    'frameNameConflictListHeading': '링크할 프레임',
    'keyNameConflictTitle': '같은 키 이름이 이미 있습니다',
    'keyNameConflictBody':
        '같은 항목의 다른 키가 이 이름을 이미 쓰고 있습니다. 그 키에 링크할까요? '
        '링크하면 같은 이름의 키가 같은 값을 공유하고, 이 키의 값은 버려지고 '
        '그쪽 값이 됩니다.',
    'keyNameConflictListHeading': '키가 있는 행',
    'rulerMarkerNewTitle': '새 마커',
    'rulerMarkerEditTitle': '마커 편집',
    'rulerMarkerTextLabel': '텍스트',
    'rulerMarkerColorLabel': '색',
    'rulerMarkerLengthLabel': '길이',
    'rulerMarkerColorYellow': '노랑',
    'rulerMarkerColorOrange': '주황',
    'rulerMarkerColorPink': '분홍',
    'rulerMarkerColorSky': '하늘',
    'rulerMarkerColorViolet': '보라',
    'rulerMarkerColorWhite': '흰색',
    'seInstanceNewTitle': '새 SE',
    'seInstanceEditTitle': 'SE 편집',
    'seNameLabel': '이름 (화자 — 비우면 박스 숨김)',
    'seTypeLabel': '타입',
    'seDialogueLabel': '대사(원본)',
    'seReadingLabel': '대사(시트 표시용)',
    'seReadingOld': '이 읽기를 쓴 뒤에 대사가 바뀌었습니다',
    'seReadingToDraft': '초안으로 되돌리기',
    'seLinesReadInProject': 'SE 블록: 대사(시트 표시용)',
    'seLineStartLabel': '시작 (패널 처음에서)',
    'seLineLengthLabel': '길이',
    'seDialogueOffsetLabel': '대사 오프셋',
    'seKomaPerGlyphLabel': '글자별 코마',
    'seLinkedAudioLabel': '링크된 오디오',
    'seLinkedAudioNone': '없음',
    'seAudioOffsetLabel': '오프셋',
    'seUnlinkAudio': '링크 해제',
    'keySideIncoming': '도착',
    'keySideOutgoing': '출발',
    'keySideKind.linear': '리니어',
    'keySideKind.ease': '천천히',
    'keySideKind.fast': '급하게',
    'keySideKind.auto': '부드럽게',
    'keySideKind.hold': '홀드',
    'keyEaseInfluence': '세기',
    'keyPath': '경로',
    'keyPathKind.linear': '선형',
    'keyPathKind.bezier': '베지어',
    'keyPathKind.continuousBezier': '연속 베지어',
    'keyPathKind.autoBezier': '자동 베지어',
    'fxBasis.frame': '프레임',
    'fxBasis.block': '블록',
    'keyRoving': '로빙',
    'keySideIncomingHelp':
        '앞 키에서 이 키로 들어오는 빠르기. 리니어: 고르게 · 천천히: 느려지며 도착 · 급하게: 빨라지며 도착 · 부드럽게: 앞뒤 키에 맞춰 빠르기를 이어 지나감. 세기: 그 변화가 구간의 얼마만큼에 걸치는지.',
    'keySideOutgoingHelp':
        '이 키에서 다음 키로 나가는 빠르기. 리니어: 고르게 · 천천히: 천천히 출발 · 급하게: 빠르게 튀어 나감 · 부드럽게: 앞뒤 키에 맞춰 빠르기를 이어 지나감 · 홀드: 다음 키까지 값을 그대로. 세기: 그 변화가 구간의 얼마만큼에 걸치는지.',
    'keyPathHelp':
        '위치가 이 키를 지나는 길의 모양. 선형: 키에서 꺾임 · 베지어: 앞뒤 손잡이가 각자의 방향 · 연속 베지어: 두 손잡이가 한 줄로 이어짐 · 자동 베지어: 앞뒤 키에 맞춰 매끄럽게 휘어 지나감.',
    'keyRovingHelp':
        '경로 위의 자리는 그대로 두고 키가 시간을 내놓는다. 시간을 가진 앞뒤 키 사이에서 빠르기가 고르게 되는 프레임으로 저절로 옮겨진다(After Effects 의 Rove Across Time). 처음 · 마지막 키는 로빙하지 않는다.',
    'cameraPath': '카메라 경로',
    'cameraPathOff': '끄기',
    'cameraPathSpace': '공간',
    'cameraPathSpaceTime': '공간+시간',
    'cameraPathAllKeys': '키 전체',
    'cameraPathAroundPlayhead': '재생헤드 주변',
    'cameraPathTickEvery': '점 간격',
    'cameraPathAround': '앞뒤',
    'fxSettings': 'Fx 설정',
    'motionPath': '이동 경로',
    'convertLinkedCutTitle': '겸용컷으로 변환',
    'convertLinkedCutBodyTemplate':
        '"{cut}"(원본)을 다른 컷과 링크합니다. 이름이 같은 레이어끼리 '
        '한 장의 공유 그림이 됩니다.',
    'convertLinkedCutTargetLabel': '링크할 컷',
    'convertLinkedCutLinksHeading': '링크할 레이어',
    'convertLinkedCutReplacedTemplate':
        '"{cut}"의 아래 원화가 원본 것으로 대체됩니다(원본 승리).',
    'convertLinkedCutReplacedHeading': '대체되는 원화',
    'convertLinkedCutSettingsHeading': '대체되는 레이어 설정',
    'convertLinkedCutKeysHeading': '대체되는 키',
    'convertLinkedCutJoiningTemplate': '원화 {count}장이 공유 세트에 합류합니다.',
    'convertLinkedCutTargetGainsHeadingTemplate': '"{cut}"에 추가되는 레이어',
    'convertLinkedCutOriginGainsHeading': '이 컷에 추가되는 레이어',
    'convertLinkedCutNothing':
        '링크할 것이 없습니다 — 이미 완전히 링크됐거나 공유할 그리기 '
        '레이어가 없습니다.',
    'convertLinkedCutUndoNote': '실행 취소하면 변환이 건드린 컷이 모두 복원됩니다.',
    'convertLinkedCutResizeFirst':
        '두 컷의 캔버스 크기가 다릅니다. 겸용컷은 캔버스를 함께 쓰므로 '
        '이 컷이 원본 컷의 크기로 바뀝니다. 실행 취소하면 되돌아갑니다.',
    'guideKindSymmetry': '대칭',
    'guideKindPerspective': '퍼스',
    'guideDelete': '가이드 삭제',
    'guideShow': '캔버스에 표시',
    'guideActsOn': '획에 작용 중',
    'guideActsOff': '작용 안 함',
    'guideLibraryEmpty': '이 컷에는 아직 가이드가 없습니다',
    'noGuideSelected': '선택된 가이드 없음',
    'guideLineCount': '선 수',
    'guideMirrorModeOn': '사본이 좌우로 뒤집힙니다(진짜 거울).',
    'guideMirrorMode': '선대칭',
    'guideMirrorModeOff': '사본은 회전일 뿐 — 뒤집히지 않습니다.',
    'guideEyeLevelShow': '아이레벨 표시',
    'guideEyeLevel': '아이레벨',
    'guideVisibleLabel': '표시',
    'guideColor': '색',
    'guideConstrainToEyeLevel': '소실점을 아이레벨에 고정',
    'guideConstrainToEyeLevelNote': '다음 드래그부터 적용됩니다. 이미 놓인 것은 움직이지 않습니다.',
    'guideVanishingPoint': '소실점',
    'guideVanishingPointAtInfinity': '평행(무한대)',
    'guideAddVanishingPoint': '새 소실점',
    'guideDeleteVanishingPoint': '소실점 삭제',
    'guideParallel': '평행',
    'guideParallelAngle': '각도',
    'guideLineDensity': '선 밀도',
    'guideRasterize': '래스터라이즈',
    'referenceStrokeRasterizeAsk': '참조된 상태입니다. 래스터라이즈하겠습니까?',
    'closeProjectTitle': '프로젝트를 닫을까요?',
    'shortcutAction.file-new': '새 프로젝트',
    'untitledProjectTab': '제목 없음 {n}',
    'fileOpenInAnotherTab': '그 파일은 다른 탭에서 열려 있습니다.',
    'openNewerFormat': '더 새 버전의 Anicel 로 저장된 프로젝트라서 열 수 없습니다.',
    'openOlderFormatTemplate':
        '형식 {saved}의 프로젝트라서 열 수 없습니다(이 Anicel 은 형식 {oldest}부터 엽니다).',
    'openedNewerFormat':
        '더 새 버전의 Anicel 로 저장된 프로젝트입니다. 이 버전이 모르는 부분은 보이지 않을 수 있습니다. 원래 파일을 지키려고 저장할 곳을 새로 묻습니다(보이지 않는 부분은 거기 저장되지 않습니다).',
    'closeProjectBody': '닫기 전에 변경 사항을 저장할까요?',
    'closeProjectVanishedBody':
        '이 프로젝트의 파일이 사라졌습니다. 지금 닫으면 그 안에만 있던 그림도 함께 '
        '사라집니다. 「저장」하면 지금 열려 있는 것을 원래 자리에 다시 씁니다.',
    'commonDontSave': '저장 안 함',
    'commonSaveAs': '다른 이름으로 저장',
    'saveAsTitle': '다른 이름으로 저장',
    'saveProgressRunning': '저장 중…',
    'savePrepareRunning': '준비 중…',
    'saveStepKeepingLeftBehind': '빠진 미디어를 옮겨 두는 중…',
    'saveStepPressing': '바뀐 셀을 압축하는 중…',
    'saveStepProject': '프로젝트를 쓰는 중…',
    'saveStepCels': '셀을 쓰는 중…',
    'saveStepChecking': '품을 파일을 확인하는 중…',
    'saveStepMedia': '미디어를 쓰는 중…',
    'saveStepConforms': '재생용으로 변환한 소리를 쓰는 중…',
    'saveStepFonts': '글꼴을 쓰는 중…',
    'saveStepCompacting': '파일의 빈 자리를 메우는 중…',
    'saveStepHandingBack': '원래 문서로 파일을 넘기는 중…',
    'openProgressRunning': '여는 중…',
    'openWaitingCloudTemplate': '클라우드에서 내려받는 중 · {sec}초',
    'openWaitingReadingTemplate': '파일을 읽는 중 · {sec}초',
    'resizeProgressRunning': '크기 변경 중…',
    'bakeProgressRunning': '래스터라이즈 중…',
    'pasteProgressRunning': '붙여넣는 중…',
    'duplicateProgressRunning': '복제하는 중…',
    'workProgressRunning': '처리 중…',
    'pictureTradeTitle': '원화 맞바꾸기',
    'neverSavedOnTheCanvas': '아직 저장한 적 없음',
    'unsavedAutosaveTitle': '프로젝트 저장',
    'unsavedAutosaveBody':
        '이 프로젝트는 한 번도 저장된 적이 없어서 자동 저장이 쓸 곳이 '
        '없습니다. 파일을 지정하면 그때부터 자동 저장이 지켜줍니다.',
    'commonNotNow': '나중에',
    'topStripProject': '프로젝트',
    'topStripSettings': '설정',
    'menuPlay': '재생',
    'menuPause': '일시정지',
    'shortcutAction.file-open': '파일 열기',
    'shortcutAction.file-open-folder': '폴더 열기',
    'shortcutAction.file-open-photos': '사진 보관함에서 열기',
    'shortcutAction.file-open-camera': '카메라로 찍어 열기',
    'shortcutAction.file-open-clipboard': '클립보드에서 열기',
    'shortcutAction.file-export': '내보내기',
    'shortcutAction.edit-keyboard-shortcuts': '키보드 단축키',
    'shortcutAction.edit-preferences': '환경설정',
    'shortcutAction.work-settings': '작품 설정',
    'menuAction.file-save-as': '프로젝트(.anicel)',
    'menuAction.file-open': '파일',
    'menuAction.file-open-photos': '사진 보관함',
    'menuAction.file-open-camera': '카메라',
    'menuAction.file-open-clipboard': '클립보드',
    'menuAction.project-settings': '프로젝트 설정',
    'shortcutAction.cut-create-linked': '겸용컷 만들기',
    'shortcutAction.cut-convert-linked': '겸용컷으로 변환',
    'shortcutAction.cut-split-into-one-project':
        '컷을 새 프로젝트로 분리 (컷 전부 한 프로젝트)',
    'shortcutAction.cut-split-each-into-a-project':
        '컷을 새 프로젝트로 분리 (컷마다 한 프로젝트)',
    'shortcutAction.cut-canvas-size': '캔버스 크기',
    'menuAction.window-panels': '패널',
    'shortcutAction.window-tool-rail-right': '툴 바를 오른쪽에',
    'shortcutAction.window-region-on-top': '타임라인 영역을 위로',
    'shortcutAction.window-brush-bar': '브러시 막대',
    'shortcutAction.window-rail-tools-only': '툴 바에 도구만',
    'shortcutAction.window-full-screen': '전체 창 모드',
    'shortcutAction.window-region-fold': '타임라인 영역 접기 / 펼치기',
    'shortcutAction.window-reset-layout': '작업공간 배치 초기화',
    'menuAction.edit-debug': '디버그',
    'shortcutAction.edit-debug-window': '디버그 창',
    'shortcutAction.help-about': 'Anicel 정보',
    'shortcutAction.help-send-feedback': '의견 보내기',
    'fileOpenTitle': '프로젝트 열기',
    'fileStorageOffNotice':
        '저장소 접근이 꺼져 있습니다 — 앱 폴더 바깥의 파일에는 '
        '모든 파일 권한이 필요합니다.',
    'fileOpenSettings': '설정 열기',
    'folderNoPathMessage': '클라우드 문서에는 이 기기의 파일 경로가 없어 다시 연결할 수 없습니다.',
    'replaceFileTitle': '파일을 바꿀까요?',
    'replaceFileMessageTemplate': '{name}이(가) 여기 이미 있습니다.',
    'replaceFilesTitle': '파일을 바꿀까요?',
    'replaceFilesMessage': '파일 {n}개가 여기 이미 있습니다.',
    'commonReplace': '바꾸기',
    'folderNoPathTitle': '이 위치에는 파일 경로가 없습니다',
    'folderStorageOffTitle': '저장소 접근이 꺼져 있습니다',
    'folderPickUnavailable': '폴더 선택 창을 열지 못했습니다.',
    'placeRefused': '그 위치가 파일을 받지 않았습니다.',
    'photoCameraOff': '이 앱에서 카메라가 꺼져 있습니다.',
    'photoNoCamera': '이 기기에는 카메라가 없습니다.',
    'photoWindowUnavailable': '사진 창을 열지 못했습니다.',
    'recentProjectsTitle': '최근 프로젝트',
    'recentReconnect': '다시 연결',
    'sortAscending': '오름차순',
    'canvasSizeTitle': '캔버스 크기',
    'cameraSizeTitle': '카메라 크기',
    'canvasWidthLabel': '너비 (px)',
    'canvasHeightLabel': '높이 (px)',
    'canvasSizePresets': '프리셋',
    'canvasAdjustOnCanvas': '캔버스에서 조정',
    'cameraRatioFree': '자유',
    'cameraRatioCurrent': '지금 비율',
    'commonResize': '크기 변경',
    'inputPressureCurve': '필압 곡선',
    'inputCurveFastStrokes': '빠른 획을 곡선으로 잇기',
    'inputPenByItsReports': '태블릿 신호 직접 읽기',
    'inputPenByItsReportsHelp':
        '실험적 기능입니다. 드라이버가 고르게 다듬기 전의 태블릿 신호를 직접 '
        '읽어, 선이 펜을 더 빨리 따라옵니다. 처음 켜면 신호를 읽는 법을 '
        '알아낼 때까지 열다섯 획쯤은 전과 같습니다. 읽는 법을 알아내지 못하는 '
        '태블릿이거나 펜이 마우스로 들어올 때는 켜도 달라지지 않습니다. 선이 '
        '어긋나거나 필압이 이상하면 꺼 주세요.',
    'inputCanvasHeading': '캔버스',
    'inputRightClick': '우클릭 / 펜 사이드 버튼',
    'inputWheelClick': '휠 클릭 / 펜 위쪽 버튼',
    'inputPenTail': '펜 엉덩이(펜을 뒤집기)',
    'inputCanvasTouchHeading': '캔버스 터치',
    'inputIgnoreTouch': '모든 터치 무시',
    'inputDragOneFinger': '한 손가락 드래그',
    'inputDragTwoFingers': '두 손가락 드래그',
    'inputDragThreeFingers': '세 손가락 드래그',
    'inputExtraFinger': '손가락 추가 모디파이어',
    'inputExtraFingerHelp':
        '제스처 도중에 손가락을 더하면 동작이 제한됩니다 — 줌·회전·크기 '
        '스냅, 프레임 미세 이동.',
    'inputFingersDecideAfter': '손가락 확정 시간',
    'inputFingersDecideAfterHelp':
        '손가락을 움직이지 않고 이만큼 대고 있으면 그 손가락 수의 동작으로 '
        '정해집니다. 그 뒤에 더한 손가락은 모디파이어입니다. 끔: 움직일 때만 '
        '정해집니다.',
    'inputStrokeFinger': '손가락 스트로크 모디파이어',
    'inputStrokeFingerHelp':
        '그리는 동안 다른 손가락을 화면에 대고 있으면 획이 가장 가까운 45° '
        '방향으로 잠깁니다(Shift 와 같음).',
    'inputCurveFingerStarts': '손가락 획의 시작을 곡선으로 잇기',
    'inputCurveFingerStartsHelp': '선의 첫 부분이 조금 늦게 나옵니다.',
    'inputFlipHaptics': '플립 진동',
    'inputFlipHapticsHelp':
        '플립이 다른 그림에 착지할 때마다 짧게 울립니다. 빈 공간에서는 '
        '울리지 않고, 진동자가 없는 기기에서는 아무 일도 없습니다.',
    'inputTwoFingerRotation': '두 손가락 회전',
    'inputTwoFingerRotationHelp': 'OFF: 내비게이트가 이동과 줌만 합니다(회전 버튼과 단축키는 유지).',
    'inputRotationLock': '모디파이어가 회전을 잠금',
    'inputRotationLockHelp':
        'ON: 추가 손가락이 각도를 고정합니다(순수 이동 + 스냅 줌). '
        'OFF(기본): 각도를 스냅합니다.',
    'inputRotationSnap': '회전 스냅',
    'inputZoomSnaps': '줌 스냅 (%)',
    'inputZoomCeiling': '최대 줌 잠금 (%)',
    'inputTabletHeading': '태블릿 서비스',
    'inputTabletStandard': '표준 (기본)',
    'inputTabletStandardHelp': 'OS 포인터 경로(Windows Ink) — 최신 드라이버와 내장 펜에 적합합니다.',
    'inputTabletWintab': 'Wintab',
    'inputTabletWintabHelp':
        '태블릿 드라이버에서 필압을 직접 읽습니다 — 펜이 필압 없이, 또는 '
        '터치/마우스로 들어올 때의 탈출구입니다.',
    'inputTabletAutoDemoted':
        'Standard로 되돌렸습니다: Wintab 경로에서는 펜이 창에 '
        '아예 도달하지 못했습니다.',
    'dragActionFlip': '넘기기 (프레임 / 레이어)',
    'dragActionScreen': '화면 (이동·줌·회전)',
    'dragActionBrushSize': '브러시 크기',
    'dragActionDraw': '터치로 그리기',
    'commonNone': '없음',
    'mapEyedropper': '스포이트',
    'mapEraser': '지우개',
    'mapPan': '손바닥',
    'mapUndo': '실행 취소',
    'mapRedo': '다시 실행',
    'holdReturnToTool': '도구로 복귀',
    'holdKeep': '유지',
    'macMenuHide': 'Anicel 가리기',
    'macMenuQuit': 'Anicel 종료',
    'prefsTitle': '환경설정',
    'prefsInput': '입력',
    'prefsAutosave': '자동 저장',
    'prefsAudio': '오디오',
    'prefsLanguage': '언어',
    'prefsAccent': '강조 색상',
    'prefsDisplay': '화면',
    'prefsSystem': '시스템',
    'prefsMemory': '메모리',
    'memoryProcessTotal': '이 앱이 쓰는 RAM',
    'memoryGpuTotal': '이 앱이 쓰는 VRAM',
    'memoryTracked': '내역을 아는 만큼',
    'memoryUntracked': '그 밖(엔진·Dart·글꼴)',
    'memoryAvailable': '아직 쓸 수 있는 양',
    'memoryPinned': '화면에 띄운 그림',
    'memoryDeviceTotal': '기기 메모리',
    'memoryAllowance': '앱 허용치',
    'memoryAllowanceAutomatic': '자동 허용치로 되돌리기',
    'memoryRam': 'RAM',
    'memoryVram': 'VRAM',
    'memoryRamSharedWithGpu': 'GPU와 같이 씀',
    'memoryDeviceVram': '기기 VRAM',
    'memoryBudget': 'OS 예산',
    'memoryVramUntracked': '그 밖(엔진·드라이버)',
    'memoryUnderAllowance': '앱 허용치 안',
    'memoryItemDrawings': '그림 원본',
    'memoryItemSheetInk': '용지 손글씨',
    'memoryItemUndo': '실행취소 기록',
    'memoryUndoStepsTemplate': '{n}단계',
    'memoryPlaybackCache': '재생 캐시',
    'memoryPlaybackCacheTemplate': '{n}초',
    'memoryPlaybackCacheHelp':
        '재생 헤드에서 몇 초 앞까지의 그림을 미리 만들어 둘지입니다. 그보다 앞은 만들지 않습니다. 길수록 재생이 덜 끊기지만 메모리와 CPU 를 더 씁니다.',
    'memoryItemFramePictures': '그림 캐시',
    'memoryItemBrushTips': '브러시 팁',
    'memoryItemPanelRasters': '패널 래스터',
    'memoryItemViewerPages': '뷰어 페이지',
    'memoryItemImageCache': '이미지 캐시',
    'memoryItemStoryboardThumbnails': '썸네일',
    'memoryItemSheetImages': '용지 이미지',
    'memoryItemTextImages': '글자 이미지',
    'memoryItemStrokePreviews': '스트로크 미리보기',
    'memoryItemTimelineTiles': '타임라인 타일 이미지',
    'memoryItemMoviePictures': '참조 동영상 프레임',
    'memoryItemMovieDecoders': '참조 동영상 디코더',
    'memoryItemTileImages': '캔버스 타일 이미지',
    'memoryItemEngineScratch': '그리기 엔진 작업 버퍼',
    'memoryItemGpuInSystem': 'RAM에 있는 GPU 메모리',
    'memoryOutsideAllowance': '앱 허용치 밖',
    'memoryUndoStepsHelp':
        '실행취소로 되돌릴 수 있게 남겨 두는 편집의 수입니다. 다 차면 가장 오래된 것부터 지웁니다.',
    'memoryAllowanceHelp':
        '앱 허용치 안의 항목들이 합쳐서 쓸 수 있는 최대치입니다. 그 항목들이 이것을 나눠 씁니다.',
    'memoryBudgetHelp':
        'OS가 이 앱에 GPU 전용 메모리에서 내주는 예산입니다. 넘으면 OS가 이 앱의 그림을 RAM으로 옮깁니다.',
    'memoryDeviceTotalHelp':
        '이 기기에 달린 RAM 전체입니다.',
    'memoryDeviceVramHelp':
        '이 기기의 GPU가 RAM과 따로 가진 전용 메모리 전체입니다.',
    'memoryProcessTotalHelp':
        'OS가 이 앱의 몫으로 세는 메모리입니다. 작업 관리자나 활성 상태 보기가 이 앱에 보여 주는 수와 같습니다.',
    'memoryGpuTotalHelp':
        '이 앱이 GPU 전용 메모리에서 쓰는 양으로, OS가 센 수입니다.',
    'memoryTrackedHelp':
        '이 앱이 쓰는 것 중 아래 항목들로 내역을 댈 수 있는 만큼, 곧 항목들의 합입니다. 막대의 강조색 부분입니다.',
    'memoryAvailableHelp':
        '이 앱이 아직 더 쓸 수 있는 메모리로, OS가 알려 주는 값입니다. 윈도·리눅스·안드로이드에서는 이 기기의 빈 RAM, 애플 기기에서는 OS가 이 앱에 더 허락하는 양입니다.',
    'memoryVramAvailableHelp':
        'GPU 전용 메모리의 OS 예산 중 남은 양입니다.',
    'memoryRamSharedWithGpuHelp':
        '이 기기의 GPU는 따로 메모리가 없어 RAM을 같이 씁니다. GPU가 든 그림도 이 RAM에서 셉니다.',
    'memoryUntrackedHelp':
        '이 앱이 쓰는 것 중 어느 항목에도 없는 것입니다. Flutter 엔진, Dart 힙, 글꼴 같은 것들입니다.',
    'memoryVramUntrackedHelp':
        '이 앱이 GPU 전용 메모리에서 쓰는 것 중 어느 항목에도 없는 것입니다. 프레임워크·드라이버·엔진이 따로 든 그림과 작업 버퍼들입니다.',
    'memoryUnderAllowanceHelp':
        '앱 허용치가 천장을 거는 항목들입니다. 이 항목들이 허용치를 나눠 씁니다.',
    'memoryOutsideAllowanceHelp':
        '앱 허용치가 천장을 걸지 않는 항목들과, 어느 항목에도 없는 것입니다.',
    'memoryItemDrawingsHelp':
        '메모리에 올라 있는 그린 셀의 픽셀입니다. 옮기거나 변형하려고 집어 든 픽셀, 클립보드의 그림, 다시 그릴 수 있게 남긴 기록도 여기서 셉니다.',
    'memoryItemSheetInkHelp':
        '용지(콘티 용지·컷 봉투·타임시트·뷰어)에 쓴 손글씨 중 메모리에 올라 있는 것입니다.',
    'memoryItemUndoHelp':
        '실행취소로 되돌릴 수 있게 남긴 편집들과, 다시 놓으려고 들고 있는 획이 쓰는 메모리입니다.',
    'memoryItemFramePicturesHelp':
        '화면과 재생에 보여 주려고 만들어 둔 프레임 그림으로, 다시 그리지 않고 또 보여 주려고 들고 있습니다. 괄호 안은 그중 지금 화면에 띄운 그림이고, 띄워져 있는 동안은 내려놓지 않습니다.',
    'memoryItemBrushTipsHelp':
        '브러시 팁 그림들과, 잘라내기 도구가 팁으로 들고 있는 조각입니다.',
    'memoryItemPanelRastersHelp':
        '안에서 바뀌는 것이 없는 동안 패널을 그림 한 장으로 굳혀 둔 것입니다. 다시 그리지 않으려고 듭니다.',
    'memoryItemViewerPagesHelp':
        '뷰어·내보내기 미리보기·가져오기 미리보기가 보여 주려고 그린 페이지로, 다시 보여 주려고 들고 있습니다.',
    'memoryItemImageCacheHelp':
        'Flutter가 따로 두는 이미지 캐시로, 앱에 들어 있는 이미지 파일을 읽어 둔 것입니다.',
    'memoryItemStoryboardThumbnailsHelp':
        '콘티의 썸네일입니다. 칸마다의 그림과, 큰 행이 보여 주는 셀 그림입니다.',
    'memoryItemSheetImagesHelp':
        '용지에 놓은 이미지입니다. 로고, 표지 그림, 손글씨 위의 사진 같은 것들입니다.',
    'memoryItemTextImagesHelp':
        '한 번 매끈한 그림으로 구워 두고 그 뒤로는 거기서 그리는 글자입니다. 축소한 용지의 대사처럼, 매번 깨끗하게 그리기엔 너무 작게 줄인 글자가 여기 들어갑니다.',
    'memoryItemStrokePreviewsHelp':
        '브러시 목록이 프리셋마다 보여 주는 견본 획입니다.',
    'memoryItemTimelineTilesHelp':
        '타임라인의 그림입니다. 행의 타일, 프레임 그리드가 그것을 보여 주는 텍스처, 그리드가 프레임 사이에 들고 있는 것들입니다.',
    'memoryItemMoviePicturesHelp':
        '참조 동영상에서 보여 주려고 풀어 둔 프레임 그림입니다.',
    'memoryItemMovieDecodersHelp':
        '읽으려고 열어 둔 참조 동영상들의 디코더 버퍼입니다.',
    'memoryItemTileImagesHelp':
        'GPU에 있는 캔버스의 그림입니다. 그린 타일마다의 그림, 그것을 담는 엔진의 페이지, 작업 중인 선택 영역·채우기·획의 그림입니다.',
    'memoryItemEngineScratchHelp':
        '그리기 엔진의 작업 버퍼입니다. 지금까지 가장 큰 작업만큼 커지고 그 크기를 유지합니다.',
    'memoryItemGpuInSystemHelp':
        'RAM에 놓인 GPU 메모리입니다. 이 앱이 GPU에 일을 써 넣고 결과를 읽어 오는 버퍼들입니다.',
    'containerAreaSettings': '설정',
    'containerAreaDiagnostics': '진단 로그',
    'containerAreaSessionScratch': '세션 작업 공간',
    'containerTotal': '합계',
    'saveCelsLostTemplate':
        '저장했지만 그림 {count}장을 담지 못했습니다. 그 그림들이 들어 있던 프로젝트 파일이 열려 있는 동안 삭제되었습니다.',
    'saveCelsLostHeading': '해당 그림들',
    'saveCelsLostGone': '프로젝트에 더는 없는 그림',
    'saveCelsUnreadTemplate':
        '저장했지만 그림 {count}장을 읽지 못해 뺐습니다. 그 그림은 저장 안 된 채로 남아 다음 저장 때 다시 시도합니다. 파일에 전에 저장된 그림은 그대로입니다.',
    'saveCelsLostRoomTemplate':
        '저장했지만 그림 {count}장을 담지 못했습니다. 메모리가 찼을 때 앱이 자기 작업 폴더에 옮겨 둔 그 그림들의 사본이 열려 있는 동안 삭제되었습니다.',
    'saveCelsLostRoomHeading': '앱이 옮겨 두었던 그림들',
    'saveFailedTitle': '저장하지 못했습니다',
    'saveFailedFileInUse':
        '다른 프로그램(동기화·백신 또는 이 파일을 연 앱)이 이 파일을 사용하고 있어서 바꿔 쓸 수 없었습니다.',
    'saveFailedReadOnly': '이 파일이나 폴더가 읽기 전용이라 쓸 수 없었습니다.',
    'saveFailedDiskFull': '저장할 곳의 공간이 부족합니다.',
    'saveFailedLocationGone':
        '저장할 곳에 닿을 수 없습니다 — 드라이브가 빠졌거나, 네트워크가 끊겼거나, 폴더가 지워졌습니다.',
    'saveFailedReplaceRefused': '이 위치(클라우드·파일 앱)가 파일을 바꿔 쓰는 것을 거부했습니다.',
    'saveFailedEngineRead': '그래픽 카드에서 그림을 읽어 오지 못해 파일을 바꾸지 않았습니다.',
    'saveFailedEngineReadNoCopy':
        '실패본도 같은 읽기가 필요해 만들지 않았습니다 — 프로그램을 닫기 전에 다시 저장해 보세요.',
    'saveFailedUnknown': '파일을 쓰는 중에 오류가 났습니다.',
    'saveFailedCopyKept':
        '지금까지의 작업은 앱 안의 실패본에 저장해 두었습니다. 실패본은 프로그램을 닫으면 사라집니다 — 남기려면 「실패본 백업…」으로 원하는 곳에 저장하세요.',
    'saveFailedNoCopy': '실패본도 만들지 못했습니다 — 「다른 이름으로 저장」으로 다른 곳에 저장하세요.',
    'saveFailedRetry': '원인이 없어진 뒤 다시 저장하면 원래 파일에 저장됩니다.',
    'saveFailedDetailsHeading': '자세히',
    'saveFailedCopyLineTemplate': '실패본: {path}',
    'saveFailedErrorLineTemplate': '오류: {error}',
    'shortcutAction.file-back-up-failed-copy': '실패본 백업',
    'failedCopyPickTitle': '백업할 실패본',
    'failedCopyVanishOnClose': '실패본은 프로그램을 닫으면 사라집니다.',
    'failedCopyBackingUp': '백업 중…',
    'closeProjectFailedCopyBody':
        '이 프로젝트가 저장하지 못한 작업은 앱 안의 실패본에만 있고, 실패본은 프로그램을 닫으면 사라집니다. 「저장」하면 같은 파일에 다시 써 봅니다. 다른 곳에 남기려면 「취소」하고 파일 메뉴의 「다른 이름으로 저장」이나 「실패본 백업…」을 쓰세요.',
    'projectFileVanished':
        '이 프로젝트의 파일이 사라졌습니다 — 지워졌거나 옮겨졌습니다. 휴지통에 아직 있다면 지금 되살리세요. 이미 저장했던 그림들은 그 파일 안에만 있습니다.',
    // 🗣️유저 2026-11-11 (gpu-canonical-store-Q14) chose this sentence as
    // it stands: the other languages say it after this one.
    'unreadCelTitle': '그림을 읽지 못했습니다',
    'unreadCelHeading': '읽지 못한 그림',
    'unreadCelStillUnread': '아직 읽지 못했습니다',
    'unreadCelLastSavedUnread': '마지막 저장 판도 읽지 못했습니다',
    'unreadCelFromHistoryFailed': '기록에서 되살리지 못했습니다',
    'unreadCelsOnTheCanvasTemplate': '읽지 못한 그림 {count}',
    'changedCelsOnTheCanvasTemplate': '데이터가 바뀐 그림 {count}',
    'changedCelTitle': '저장한 것과 다른 그림입니다',
    'changedCelHeading': '데이터가 바뀐 그림',
    'changedCelWhy':
        '프로젝트 파일 안에 있는 이 그림의 데이터가 저장한 뒤에 바뀌었습니다. 디스크 불량이나 잘못 옮겨진 사본에서 생깁니다. 읽힌 그대로 보여 주고 있어, 일부가 저장한 것과 다를 수 있습니다.',
    'changedCelAsItIs': '그대로 쓰기',
    'changedCelAsItIsTip': '지금 보이는 그림을 이 그림으로 씁니다. 다음 저장 때 새로 적고, 더 알리지 않습니다.',
    'changedCelResetTip':
        '이 그림을 빈 그림에서 다시 시작합니다. 지금 보이는 그림은 사라지고, 이 그림의 실행 취소 기록도 끊겨 실행 취소로 돌아오지 않습니다.',
    'changedCelCancelTip': '아무것도 바꾸지 않습니다. 알림은 남습니다.',
    'unreadCelFileGone': '이 그림이 들어 있는 프로젝트 파일이 없습니다 — 지워지거나 옮겨졌습니다.',
    'unreadCelFileBusy': '이 그림이 들어 있는 프로젝트 파일은 있지만, 다시 읽어도 읽히지 않습니다.',
    'unreadCelFileTorn': '프로젝트 파일 안에 있는 이 그림의 데이터가 깨져서, 다시 읽어도 읽히지 않습니다.',
    'unreadCelRoomGone': '메모리가 찼을 때 앱이 자기 작업 폴더에 옮겨 둔 이 그림의 사본이 없습니다.',
    'unreadCelRoomBusy':
        '메모리가 찼을 때 앱이 자기 작업 폴더에 옮겨 둔 이 그림의 사본은 있지만, 다시 읽어도 읽히지 않습니다.',
    'unreadCelMovieGone': '이 그림은 동영상의 한 장인데, 그 동영상 파일이 없습니다 — 지워지거나 옮겨졌습니다.',
    'unreadCelMovieUnread':
        '이 그림은 동영상의 한 장인데, 이 기기에서 그 동영상을 읽지 못합니다. 미디어 뷰어에서 열면 이유가 나옵니다.',
    'unreadCelReadAgain': '다시 읽기',
    'unreadCelReadAgainToDraw':
        '잃는 것은 없습니다. 읽히면 창이 닫히고 그 그림에 그대로 그립니다. 안 읽히면 창이 남습니다.',
    'unreadCelReadAgainToExport':
        '잃는 것은 없습니다. 읽히면 그 그림을 넣어 내보내기를 이어 갑니다. 안 읽히면 창이 남습니다.',
    'unreadCelReadAgainToCarryOn':
        '잃는 것은 없습니다. 읽히면 창이 닫히고 누른 동작을 이어서 끝냅니다. 안 읽히면 창이 남습니다.',
    'unreadCelCancelTakeTip': '아무것도 바꾸지 않습니다. 클립보드 · 그림 · 참조가 그대로 남습니다.',
    'unreadCelLastSaved': '마지막 저장 판 불러오기',
    'unreadCelLastSavedTip':
        '이 그림을 마지막으로 저장했을 때의 그림으로 바꿉니다. 그 저장 뒤 이 그림에 한 작업은 사라지고, 실행 취소로 돌아오지 않습니다.',
    'unreadCelNoLastSavedTip': '프로젝트 파일에 이 그림의 저장 판이 없습니다 — 저장한 적이 없는 그림입니다.',
    'unreadCelFromHistory': '기록에서 되살리기',
    'unreadCelFromHistoryTip': '실행 취소 기록이 마지막으로 남긴 이 그림으로 되돌립니다. 기록은 그대로 남습니다.',
    'unreadCelHistoryOnDiskTip': '실행 취소 기록이 이 그림을 메모리가 아니라 디스크에 두고 있어 여기서 되살릴 수 없습니다.',
    'unreadCelNoHistoryTip': '실행 취소 기록에 이 그림의 작업이 없습니다.',
    'unreadCelClearUndo': '실행 취소 기록 지우기',
    'unreadCelClearUndoTip': '그림은 지금 그대로 둡니다. 그 앞으로는 되돌릴 수 없게 됩니다.',
    'unreadCelClearRedo': '다시 실행 기록 지우기',
    'unreadCelClearRedoTip': '그림은 지금 그대로 둡니다. 그 뒤로는 다시 실행할 수 없게 됩니다.',
    'unreadCelReset': '초기화',
    'unreadCelResetTip': '이 그림을 빈 그림에서 다시 시작합니다. 읽지 못한 그림은 사라지고, 이 그림의 실행 취소 기록도 끊겨 실행 취소로 돌아오지 않습니다.',
    'unreadCelCancelTip': '아무것도 바꾸지 않습니다. 그림은 그대로 두고, 다음에 그릴 때 다시 읽습니다.',
    'unreadCelLeaveOut': '뺀 채로 내보내기',
    'unreadCelLeaveOutTip': '이 그림을 뺀 채로 내보내기를 이어 가고, 끝나면 빠진 것을 알립니다. 프로젝트의 그림은 그대로입니다.',
    'unreadCelSaveWithout': '뺀 채로 저장',
    'unreadCelSaveWithoutTip':
        '나머지를 모두 저장하고 빠진 것을 알립니다. 이 그림은 저장 안 된 채로 남아 다음 저장 때 다시 시도합니다. 파일에 전에 저장된 그림은 그대로 둡니다.',
    'unreadCelReadAgainToSave':
        '잃는 것은 없습니다. 읽히면 그 그림을 넣어 저장을 이어 갑니다. 안 읽히면 창이 남습니다.',
    'unreadCelCancelSaveTip': '아무것도 쓰지 않습니다. 파일은 전 그대로이고, 작업은 저장 안 된 채로 남습니다.',
    'gpuRefusedNotice':
        '그래픽 장치가 작업을 처리하지 못했습니다. 방금 한 작업이 반영되지 않았을 수 있습니다. 저장한 뒤 앱을 다시 시작해 주세요.',
    'gpuTooLargeNotice':
        '이펙트나 그림이 이 그래픽 장치가 한 번에 그릴 수 있는 크기를 넘어서 그리지 못했습니다. 이펙트의 값을 줄이면 다시 그려집니다.',
    'refusedFrameTitle': '프레임을 그리지 못했습니다',
    'refusedFrameHeading': '그리지 못한 프레임',
    'refusedFrameWhy': '그래픽 장치가 이 프레임을 그리지 못했습니다. 메모리가 모자랄 수 있습니다.',
    'refusedFrameDrawAgain': '다시 그리기',
    'refusedFrameDrawAgainTip':
        '잃는 것은 없습니다. 이 프레임을 다시 그려 봅니다. 안 그려지면 경고가 남습니다.',
    'refusedFrameDrawAgainToExport':
        '잃는 것은 없습니다. 그려지면 그 프레임을 넣어 내보내기를 이어 갑니다. 안 그려지면 다시 묻습니다.',
    'refusedFrameLeaveOutTip':
        '이 프레임을 뺀 채로 내보내기를 이어 가고, 끝나면 빠진 것을 알립니다. 영상에서는 그 자리가 빈 화면입니다. 프로젝트는 그대로입니다.',
    // 🗣️유저 2026-11-11 (a-lost-gpu-device-keeps-the-unsaved-tiles-Q1):
    // 「그래픽 장치가 다시 시작되었다고 알린다」 · 「그래픽장치가 왜
    // 다시시작되었는지는 알수있게. 사용자는 앱 원인인지 다른건지 모르니까
    // 어느정도는 투명하게. 물론 확실하게 모를 가능성 높으니 그 경우
    // 가능성높은 원인을 알려주도록」. ⚠️The sentences are 브러시/렌더링's
    // (2026-11-13), the user's to mend: the other languages say them after
    // these.
    'gpuStartedAgainNotice':
        '그래픽 장치가 다시 시작되었습니다. 앱은 계속 쓸 수 있습니다. '
        '그리던 획은 반영되지 않았을 수 있습니다.',
    'gpuWentUnsaid':
        '원인은 확인되지 않았습니다. 흔한 원인은 그래픽 드라이버 갱신, '
        '절전에서 깨어남, 드라이버 오류입니다.',
    'gpuWentByMemory': '원인: 그래픽 메모리가 부족했습니다.',
    'gpuWentByThisApp':
        '원인: 이 앱이 보낸 그래픽 작업을 장치가 처리하지 못한 것으로 보입니다.',
    'gpuWentByRemoval':
        '원인: 그래픽 드라이버가 갱신되었거나 그래픽 장치가 꺼지거나 분리된 것으로 '
        '보입니다. 앱이 일으킨 것은 아닙니다.',
    'gpuWentByReset':
        '원인: 그래픽 장치가 잘못된 명령을 받아 초기화되었습니다. 이 앱 때문인지 '
        '다른 프로그램 때문인지는 확인되지 않았습니다.',
    'gpuWentByDriver': '원인: 그래픽 드라이버 안에서 오류가 났습니다.',
    // 🗣️유저 2026-11-16 (a-lost-gpu-leaves-the-window-unpainted-Q1): 「윈도
    // 창으로 알리고 저장하고 다시 시작할지 묻는다」 — 「화면을 그리는 그래픽
    // 장치가 멈췄습니다」 + [저장하고 다시 시작] [닫기].
    'screenWentTitle': '화면을 그리는 그래픽 장치가 멈췄습니다.',
    'screenWentMessage':
        '화면은 더 그려지지 않습니다. 「저장하고 다시 시작」을 누르면 열린 프로젝트를 모두 저장한 뒤 같은 프로젝트로 앱을 다시 시작합니다.',
    'screenWentSaveAndRestart': '저장하고 다시 시작',
    'screenWentQuitWithoutSaving': '저장하지 않고 종료',
    'screenWentNotSaved': '저장하지 못한 프로젝트가 있어 다시 시작하지 않았습니다.',
    'screenWentStrokesLost':
        '마지막 획 일부를 살리지 못했습니다. 아래 프로젝트는 파일에 저장하지 않고 따로 남겼습니다. 다시 시작하면 열지 묻습니다.',
    'screenWentNotStarted':
        '앱을 다시 시작하지 못했습니다. 프로젝트는 저장되었습니다. 앱을 닫고 다시 시작해 주세요.',
    'uiScaleLabel': 'UI 크기',
    'colorModeLabel': '화면 모드',
    'colorModeDark': '다크',
    'colorModeLight': '라이트',
    'stripGroundLabel': '툴 바 배경',
    'blockFrameLinesLabel': '블록 안 프레임선',
    'unnamedMarkLabel': '이름 없는 블록의 마크',
    'drawingCursorLabel': '커서',
    'drawingCursorBrush': '브러시',
    'drawingCursorPen': '펜',
    'drawingCursorCrosshair': '십자',
    'cursorHandLabel': '커서 방향',
    'cursorHandRight': '오른손잡이',
    'cursorHandLeft': '왼손잡이',
    'cameraLookLabel': '카메라 품질',
    'cameraLookSmooth': '최고',
    'canvasScrollbarsLabel': '캔버스 스크롤바',
    'cameraLookFitted': '초안',
    'accent1Help': '선택·플레이헤드·켜진 토글에 쓰입니다.',
    'sheetFormatTitle': '타임시트 서식',
    'sheetFieldTitle': '제목',
    'sheetFieldEpisode': '화수',
    'sheetFieldScene': '씬',
    'sheetFieldCut': '컷',
    'sheetFieldTime': '타임',
    'sheetFieldName': '작화자',
    'sheetFieldSheet': '시트',
    'workSettingsTitle': '작품 설정',
    'workSettingsStaff': '스태프 설정',
    'workLogo': '회사 로고',
    'workCover': '표지 그림',
    'staffWorker': '작업자',
    'namesUsed': '프로젝트에 쓴 이름',
    'sheetVisibleBoxes': '표시할 칸',
    'sheetStretchLineAction': '늘림 선 · 액션란',
    'sheetStretchLineCell': '늘림 선 · 셀란',
    'sheetBookNamesShortened': '북 이름 반복 생략',
    'sheetStretchLineHelp': 'N코마를 넘는 止め · ×에서 바로 다음 칸부터 선을 긋기',
    'sheetStretchLineOn': '있음',
    'sheetStretchLineOff': '없음',
    'sheetPaper': '시트 용지',
    'sheetFormsTitle': '회사 용지',
    'sheetFormsMine': '내 서식',
    'sheetFormImport': '서식 불러오기…',
    'sheetFormExport': '내보내기…',
    'sheetFormBroughtTemplate': '「{name}」 서식을 추가했습니다.',
    'sheetFormFitTitle': '서식 맞추기',
    'sheetFieldNone': '없음',
    'sheetFormHeaderGroup': '머리칸',
    'sheetFormBoxWidth': '폭',
    'sheetFormBoxAdd': '칸 더하기',
    'sheetFormBoxRemove': '칸 빼기',
    'sheetFormNumber.infoLeft': '왼쪽',
    'sheetFormNumber.infoTop': '위',
    'sheetFormNumber.infoTitle': '제목줄 높이',
    'sheetFormNumber.infoBody': '칸 높이',
    'sheetFormMemoGroup': '메모란',
    'sheetFormLogoGroup': '로고',
    'sheetFormNumber.memoLeft': '왼쪽',
    'sheetFormNumber.memoTop': '위',
    'sheetFormNumber.memoWidth': '폭',
    'sheetFormNumber.memoHeight': '높이',
    'sheetFormNumber.logoLeft': '왼쪽',
    'sheetFormNumber.logoTop': '위',
    'sheetFormNumber.logoWidth': '폭',
    'sheetFormNumber.logoHeight': '높이',
    'sheetFormSampleName': '이름',
    'sheetFormSampleDialogue': '대사',
    'sheetFormSampleMemo': '메모',
    'sheetFormRefit': '다시 맞추기…',
    'sheetFormPaperSize': '용지',
    'sheetFormBodies': '블록 수',
    'sheetFormBodyGroup': '본문 블록',
    'sheetFormColumnsGroup': '열',
    'sheetFormRowsGroup': '행',
    'sheetFormNumber.left': '왼쪽',
    'sheetFormNumber.top': '위',
    'sheetFormNumber.height': '높이',
    'sheetFormNumber.gap': '블록 사이',
    'sheetFormNumber.actions': '액션 수',
    'sheetFormNumber.actionWidth': '액션 폭',
    'sheetFormNumber.frameNumberWidth': '번호 폭',
    'sheetFormNumber.dialogueWidth': '대사 폭',
    'sheetFormNumber.cells': '셀 수',
    'sheetFormNumber.cellWidth': '셀 폭',
    'sheetFormNumber.cameras': '카메라 수',
    'sheetFormNumber.cameraWidth': '카메라 폭',
    'sheetFormNumber.head': '머리칸',
    'sheetFormNumber.row': '행 높이',
    'sheetFormNumber.second': '1초',
    'xdtsViewerRateRefused': 'XDTS 뷰어는 1초를 24코마로 셉니다 — 24fps 프로젝트에서만',
    'sheetRowsLeftOff': '{n}행이 용지에 안 들어감',
    'sheetSixSecondsFull': '6초 시트는 한 블록에 {most}열까지 — 이 컷은 {n}열',
    'sheetThreeSeconds': 'Anicel 3초',
    'sheetSixSeconds': 'Anicel 6초',
    'sheetBrushAllow': '브러시 허용',
    'conteCoverPage': '표지',
    'conteBlankPage': '빈 용지',
    'conteAddPanel': '패널 추가',
    'contePanelLength': '패널 길이',
    'conteFormatTitle': '콘티 용지 서식',
    'conteFrontIn': '넣음',
    'conteFrontOut': '뺌',
    'conteForm': '양식',
    'conteFormAnalog': '아날로그',
    'conteFormDigital': '디지털',
    'conteOutline': '화면 검은 외곽선',
    'conteOutlineOn': '적용',
    'conteOutlineOff': '미적용',
    'conteFixedText': '고정 텍스트',
    'conteCameraRoom': '카메라 움직임',
    'conteWordsSize': '내용 · 대사 글자 크기',
    'conteFont': '글꼴',
    'contePdfFontLeftOut': '제작사가 문서에 넣지 못하게 한 글꼴이라 PDF 에는 앱 글꼴로 나갑니다.',
    'conteCameraRoomGrows': '칸을 키운다',
    'conteCameraRoomInCell': '칸 안에',
    'conteCameraRoomAsSheet': '서식 따름',
    'conteCameraRoomAll': '전체 설정',
    'conteCameraRoomCurrentCutTemplate': '현재 컷({name})',
    'conteCameraRoomSelectedCutsTemplate': '선택한 컷({count}개)',
    'envelopeFormatTitle': '컷 봉투 서식',
    'envelopeForm': '양식',
    'sheetModeNotation': '표기 시트(반복·止め 글자)',
    'sheetModeData': '데이터 시트(내보내는 그대로)',
    'instructionsTitle': '지시 기호',
    'instructionEditTooltip': '지시 기호 편집',
    'instructionDeleteTooltip': '지시 기호 삭제',
    'instructionAddButton': '새 지시 기호',
    'instructionDefTitle': '지시 기호',
    'instructionDefNameLabel': '이름 (FI, PAN 등)',
    'instructionDefNameEmpty': '지시 기호 이름은 비울 수 없습니다.',
    'instructionEventEditTitle': '지시 편집',
    'instructionEventAddTitle': '새 지시',
    'instructionMarkLabel': '지시 (기호)',
    'instructionStrengthLabel': '세기',
    'instructionStrengthWeak': '약',
    'instructionStrengthMedium': '중',
    'instructionStrengthStrong': '강',
    'instructionMarkNone': '(없음)',
    'instructionNameLabel': '이름 (비우면 기호 이름)',
    'instructionStartLabel': '시작 이름 (A)',
    'instructionEndLabel': '끝 이름 (B)',
    'instructionEditSetButton': '지시 기호 편집',
    'instructionEditorIcon': '아이콘',
    'instructionEditorColor': '색',
    'instructionEditorMark': '기호',
    'gpuPreferenceLabel': 'GPU',
    'gpuInUseLabel': '사용 중인 GPU',
    'gpuPreferenceHelp': 'GPU 가 여럿인 컴퓨터에서 애니셀이 시작할 때 Windows 에 청할 GPU 의 종류.',
    'gpuPreferenceAuto': '자동',
    'gpuPreferenceLowPower': '절전',
    'gpuPreferenceHighPerformance': '고성능',
    'gpuPreferenceNextLaunch': '다음 실행부터 적용됩니다.',
    'gpuPreferenceNotOnMacOS': 'macOS 에서는 애니셀이 GPU 를 고를 수 없습니다.',
    'gpuPreferenceDriverPicks': '리눅스에서는 그래픽 드라이버가 GPU 를 고릅니다.',
    'gpuPreferenceOneGpu': '이 기기는 GPU 가 하나입니다.',
    'fxPluginShareLabel': '외부 FX 플러그인 작업 한도',
    'fxPluginShareHelp':
        '설치한 FX 플러그인이 픽셀 하나에 쓸 수 있는 작업량. 한도에 닿은 그리기는 끊고 실패로 보여 줍니다.',
    'fxPluginShareTenThousand': '매우 낮음 (1만)',
    'fxPluginShareHundredThousand': '낮음 (10만)',
    'fxPluginShareMillion': '보통 (100만)',
    'fxPluginShareTenMillion': '높음 (1,000만)',
    'fxPluginShareHundredMillion': '매우 높음 (1억)',
    'fxPluginShareUncut': '끊지 않음',
    'systemStatusHelp':
        '각 서브시스템이 지금 어떤 구현으로 돌고 있는지입니다. 폴백 경로에서도 앱은 동작하지만 대개 더 느립니다 — 자세히 알고 싶으면 이름으로 검색할 수 있습니다.',
    'systemLastRunStopped': '지난 실행이 이 일을 하다 멈췄습니다: {what}',
    'framework.viewLicenses': '라이선스 보기',
    'framework.licenses': '라이선스',
    'framework.licenseCount': '라이선스 {n}개',
    'framework.back': '뒤로',
    'framework.cut': '잘라내기',
    'framework.copy': '복사',
    'framework.paste': '붙여넣기',
    'framework.selectAll': '전체 선택',
    'framework.lookUp': '찾아보기',
    'framework.searchWeb': '웹 검색',
    'framework.share': '공유',
    'framework.scanText': '텍스트 스캔',
    'runtimePath.audioImport': '소리 가져오기 디코더',
    'runtimePath.videoExport': '동영상 내보내기 인코더',
    'runtimePath.pdf': 'PDF 그리기',
    'runtimePath.tileUpload': '타일 그림 올리기',
    'runtimePath.penTablet': '펜 태블릿 드라이버',
    'runtimePathActive.audioImport.native':
        '내장 (symphonia WAV/FLAC/MP3/OGG/AAC-LC/ALAC, 나머지는 {host})',
    'runtimePathActive.videoExport.os': '{host} (H.264/AAC MP4)',
    'runtimePathActive.videoExport.ffmpeg': 'ffmpeg 으로 대신',
    'runtimePathActive.pdf.pdfium': 'PDFium (pdfrx, Chromium 빌드본)',
    'runtimePathActive.pdf.none': '불러오지 못함 — PDF 가져오기와 보기를 쓸 수 없습니다',
    'runtimePathActive.tileUpload.upload':
        '그 자리에서 올리기 (Impeller, decodeImageFromPixelsSync)',
    'runtimePathActive.tileUpload.draw': '그 자리에서 그리기 (Skia)',
    'runtimePathActive.penTablet.wintab': 'Wintab + OS 포인터 이벤트',
    'runtimePathActive.penTablet.noWintab':
        'OS 포인터 이벤트만 (Windows Ink) — Wintab 드라이버가 없습니다',
    'runtimePathActive.penTablet.os': 'OS 포인터 이벤트 (이 OS 의 표준)',
    'runtimePathDetail.audioImport':
        '소리 파일은 가져올 때 한 번만 디코딩합니다. WAV/FLAC/MP3/OGG 와 동영상의 AAC-LC · ALAC 는 내장 디코더가, 그 밖의 것(HE-AAC, WMA)은 OS 의 코덱이 읽습니다.',
    'runtimePathDetail.videoExport':
        'MP4 내보내기는 OS 의 인코더를 쓰고, 되는 곳에서는 하드웨어로 합니다. ffmpeg 은 그것이 없는 환경(Linux 등)에서 대신 씁니다.',
    'runtimePathDetail.pdf':
        'PDF 의 쪽은 앱에 들어 있는 PDFium(Chromium 의 PDF 엔진)으로 그립니다. 대신할 길은 없어서, 없으면 가져오기와 뷰어가 없다고 알립니다.',
    'runtimePathDetail.tileUpload':
        '그릴 때마다 새 타일 픽셀이 생기고, 캔버스는 그것을 그림으로 만들어 보여 줍니다. Impeller 는 그대로 올리고, Skia 는 그림으로 그려 넘깁니다. 어느 쪽이든 같은 프레임 안에서, 같은 픽셀입니다.',
    'runtimePathDetail.penTablet':
        'Windows 에서는 Wacom 같은 Wintab 드라이버가 OS 포인터 이벤트로는 오지 않는 것(펜을 띄웠을 때의 버튼, 더 고운 필압)을 알려 줄 수 있습니다. 쓸지는 환경설정 ▸ 입력 ▸ 태블릿 서비스에서 정합니다.',
    'shortcutShelf.canvas': '캔버스',
    'shortcutShelf.tools': '도구',
    'shortcutShelf.blendModes': '합성 모드',
    'shortcutShelf.selection': '선택',
    'shortcutShelf.edit': '편집',
    'shortcutShelf.view': '보기',
    'shortcutShelf.timeline': '타임라인 · 콘티',
    'shortcutShelf.moves': '이동',
    'shortcutShelf.playback': '재생',
    'shortcutShelf.cutPill': '컷',
    'shortcutShelf.layerPill': '레이어',
    'shortcutShelf.framePill': '프레임',
    'shortcutShelf.fxPill': '이펙트',
    'shortcutShelf.sharedPill': '공용 편집',
    'shortcutShelf.colourEdit': '색 편집',
    'shortcutShelf.layerHeader': '레이어 머리',
    'shortcutShelf.timelineBar': '타임라인 막대',
    'shortcutShelf.brushToolBrushes': '브러시 도구의 브러시',
    'shortcutShelf.eraserToolBrushes': '지우개 도구의 브러시',
    'shortcutShelf.guides': '가이드',
    'shortcutShelf.toolModifiers': '도구 수정자',
    'shortcutShelf.texts': '텍스트',
    'shortcutShelf.topStrip': '맨 위 띠',
    'shortcutShelf.file': '파일',
    'shortcutShelf.settings': '설정',
    'shortcutShelf.panels': '패널',
    'shortcutShelf.debug': '디버그',
    'shortcutPreset.clipStudio': '클립 스튜디오 기반',
    'shortcutPreset.tvpaint': 'TVPaint 기반',
    'shortcutAction.frame-previous': '이전 프레임',
    'shortcutAction.frame-next': '다음 프레임',
    'shortcutAction.drawing-previous': '이전 블록',
    'shortcutAction.drawing-next': '다음 블록',
    'shortcutAction.playback-toggle': '재생 / 일시정지',
    'shortcutAction.playback-to-start': '처음으로',
    'shortcutAction.playback-loop-toggle': '반복 / 한 번 재생',
    'shortcutAction.canvas-pan-hold': '이동(누르는 동안)',
    'shortcutAction.canvas-rotate-hold': '회전(누르는 동안)',
    'shortcutAction.canvas-line-hold': '직전 획에서 직선(누르는 동안)',
    'shortcutAction.voice-record-toggle': '음성 녹음 (시작/정지)',
    'shortcutAction.edit-undo': '실행 취소',
    'shortcutAction.edit-redo': '다시 실행',
    'shortcutAction.tool-brush': '브러시 도구',
    'shortcutAction.tool-eraser': '지우개 도구',
    'shortcutAction.tool-eyedropper': '스포이트 도구',
    'shortcutAction.eyedropper-hold': '스포이트(누르는 동안)',
    'shortcutAction.tool-modifier-constrain': '제약(한쪽으로 · 45° · 비율)',
    'shortcutAction.tool-modifier-add-to-selection': '선택에 더하기',
    'shortcutAction.tool-modifier-subtract-from-selection': '선택에서 빼기',
    'shortcutAction.tool-modifier-far-corner': '맞은편 꼭짓점 기준으로 크기 조절',
    'shortcutAction.tool-modifier-from-centre': '가운데에서 그리기',
    'shortcutAction.tool-modifier-grab-text-box': '입력 중 글상자 잡기',
    'shortcutAction.tool-fill': '채우기 도구',
    'shortcutAction.tool-fill-bucket': '채우기',
    'shortcutAction.tool-text': '텍스트 도구',
    'shortcutAction.tool-shape': '도형 도구',
    'shortcutAction.tool-guide': '가이드 도구',
    'shortcutAction.brush-size-up': '브러시 크기 올리기',
    'shortcutAction.brush-size-down': '브러시 크기 내리기',
    'shortcutAction.guide-add-symmetry': '새 대칭 가이드',
    'shortcutAction.guide-add-perspective': '새 퍼스 가이드',
    'shortcutAction.tool-select': '선택 도구',
    'shortcutAction.tool-transform': '변형 도구',
    'shortcutAction.tool-transform-normal': '일반 변형',
    'shortcutAction.tool-transform-free': '자유 변형',
    'shortcutAction.tool-transform-mesh': '메시 워프',
    'shortcutAction.tool-cut': '잘라내기 도구',
    'shortcutAction.tool-cut-whole': '전체 잘라내기',
    'shortcutAction.tool-cut-whole-run': '전체 잘라내기 실행',
    'shortcutAction.tool-cut-stamp': '스탬프',
    'shortcutAction.selection-deselect': '선택 해제',
    'shortcutAction.layer-up': '위 레이어',
    'shortcutAction.layer-down': '아래 레이어',
    'shortcutAction.edit-confirm': '확정',
    'shortcutAction.selection-transform-cancel': '변형 취소',
    'shortcutAction.transform-flip-horizontal': '변형 좌우 반전',
    'shortcutAction.transform-flip-vertical': '변형 상하 반전',
    'shortcutAction.transform-reset': '변형 초기화',
    'shortcutAction.cut-stamp-reset': '스탬프 초기화',
    'shortcutAction.onion-skin-toggle': '어니언 스킨 켜기/끄기',
    'shortcutAction.camera-view-toggle': '카메라 뷰 켜기/끄기',
    'shortcutAction.canvas-rotate-ccw': '캔버스 보기 왼쪽 회전',
    'shortcutAction.canvas-rotate-cw': '캔버스 보기 오른쪽 회전',
    'shortcutAction.canvas-flip-horizontal': '캔버스 보기 좌우 반전',
    'shortcutAction.canvas-flip-vertical': '캔버스 보기 상하 반전',
    'shortcutAction.canvas-straighten': '캔버스 보기 기울기 초기화',
    'shortcutAction.canvas-fit': '캔버스 보기 화면에 맞추기',
    'shortcutAction.canvas-reset-view': '캔버스 줌 초기화 (100%)',
    'shortcutAction.timeline-comma-1': '1코마로 설정',
    'shortcutAction.timeline-comma-2': '2코마로 설정',
    'shortcutAction.timeline-comma-3': '3코마로 설정',
    'shortcutAction.timeline-comma-4': '4코마로 설정',
    'shortcutAction.timeline-comma-n': 'N코마로 설정',
    'shortcutAction.frame-new-drawing': '새 프레임',
    'shortcutAction.layer-add': '새 레이어',
    'shortcutAction.layer-color-toggle': '레이어 컬러',
    'shortcutAction.layer-color-presets-manage': '레이어 컬러 프리셋 관리',
    'shortcutAction.frame-blank-exposure': '비우기',
    'shortcutAction.frame-toggle-mark-one': '중간나누기 마크1',
    'shortcutAction.frame-toggle-mark': '중간나누기 마크2',
    'shortcutAction.frame-mark-every': '중간나누기 마크 자동 추가',
    'shortcutAction.frame-block-marker': '블록 마커',
    'shortcutAction.frame-strip-leading-zeros': '이름 앞자리 0 제거',
    'shortcutAction.timeline-push-blocks': '밀기(칸 열기)',
    'shortcutAction.timeline-pull-blocks': '당기기(칸 닫기)',
    'shortcutAction.timeline-zoom-in': '타임라인 확대',
    'shortcutAction.timeline-zoom-out': '타임라인 축소',
    'shortcutAction.timeline-zoom-fit': '타임라인 줌 맞춤',
    'shortcutAction.ruler-marker-edit': '마커 추가/편집',
    'shortcutAction.timeline-orientation-toggle': '타임라인 / X시트',
    'shortcutAction.edit-cut': '잘라내기',
    'shortcutAction.edit-copy': '복사',
    'shortcutAction.edit-paste-linked': '링크 붙여넣기',
    'shortcutAction.edit-paste-independent': '독립 붙여넣기',
    'shortcutAction.edit-unlink': '링크 독립',
    'shortcutAction.edit-delete': '삭제',
    'shortcutAction.edit-duplicate': '복제',
    'shortcutAction.edit-merge': '병합',
    'shortcutAction.edit-replace-target-colour': '대상 색 변환',
    'shortcutAction.edit-replace-colour': '전체 색 변환',
    'shortcutAction.edit-clear-pixels': '픽셀 비우기',
    'shortcutAction.edit-binarize': '2치화',
    'shortcutAction.edit-delete-colour': '색 삭제',
    'shortcutAction.edit-keep-colour': '색 남기기',
    'shortcutAction.edit-cut-pixels': '픽셀 잘라내기',
    'shortcutAction.edit-copy-pixels': '픽셀 복사',
    'shortcutAction.edit-paste-pixels-above': '픽셀 위 붙여넣기',
    'shortcutAction.edit-paste-pixels-below': '픽셀 아래 붙여넣기',
    'shortcutAction.edit-instance': '편집',
    'shortcutAction.edit-auto-name': '자동 이름 지정',
    'blendMode.passThrough': '통과',
    'blendMode.normal': '표준',
    'blendMode.color': '표준',
    'blendMode.behind': '배경',
    'blendMode.erase': '지우기',
    'blendMode.darken': '어둡게 하기',
    'blendMode.multiply': '곱하기',
    'blendMode.colorBurn': '색상 번',
    'blendMode.lighten': '밝게 하기',
    'blendMode.screen': '스크린',
    'blendMode.colorDodge': '색상 닷지',
    'blendMode.glowDodge': '색상 닷지(발광)',
    'blendMode.add': '선형 닷지(추가)',
    'blendMode.glowAdd': '선형 닷지(발광)',
    'blendMode.overlay': '오버레이',
    'blendMode.softLight': '소프트 라이트',
    'blendMode.hardLight': '하드 라이트',
    'blendMode.difference': '차이',
    'blendMode.exclusion': '제외',
    'blendMode.linearBurn': '선형 번',
    'blendMode.subtract': '빼기',
    'blendMode.vividLight': '선명한 라이트',
    'blendMode.linearLight': '선형 라이트',
    'blendMode.pinLight': '핀 라이트',
    'blendMode.hardMix': '하드 혼합',
    'blendMode.darkerColor': '어두운 색상',
    'blendMode.lighterColor': '밝은 색상',
    'blendMode.divide': '나누기',
    'blendMode.hue': '색조',
    'blendMode.saturation': '채도',
    'blendMode.chroma': '색상',
    'blendMode.luminosity': '광도',
    'effectKind.brightnessContrast': '명도 및 대비',
    'effectKind.blackAndWhite': '흑백',
    'effectKind.photoFilter': '사진 필터',
    'effectKind.selectiveColor': '선택 색상',
    // ⛔AE's own Korean word is 「진동」, a shaking: its dictionary gives Vibrance
    // and Oscillate one word (유저 2026-12-24 「이름 제안대로 바꾸자」).
    'effectKind.vibrance': '자연스러운 채도',
    'effectKind.gradientMap': '그라디언트 맵',
    'effectKind.tritone': '삼중톤',
    'effectKind.bulge': '돌출',
    'effectKind.cornerPin': '모퉁이 고정',
    'effectKind.displacementMap': '변위 맵',
    'effectKind.magnify': '확대',
    'effectKind.meshWarp': '메시 워프',
    'effectKind.mirror': '거울',
    'effectKind.offset': '오프셋',
    'effectKind.spherize': '구형화',
    'effectKind.turbulentDisplace': '난기류 변위',
    'effectKind.twirl': '돌리기',
    'effectKind.transform': '변형',
    'effectKind.opticsCompensation': '광학 보정',
    'effectKind.polarCoordinates': '극좌표',
    'effectKind.ripple': '잔물결',
    'effectKind.warp': '워프',
    'effectKind.waveWarp': '파도 비틀기',
    'effectKind.changeColor': '색상 변경',
    'effectKind.changeToColor': '색상으로 변경',
    'effectKind.arithmetic': '산술 연산',
    'effectKind.channelMixer': '채널 혼합기',
    'effectKind.colorBalance': '색상 균형',
    'effectKind.colorBalanceHls': '색상 균형(HLS)',
    'effectKind.exposure': '노출',
    'effectKind.gammaPedestalGain': '감마/페데스탈/게인',
    'effectKind.hueSaturation': '색조/채도',
    'effectKind.invert': '반전',
    'effectKind.shiftChannels': '채널 이동',
    'effectKind.solidComposite': '단색 합성',
    'effectKind.minimax': '최소/최대',
    'effectKind.setMatte': '매트 설정',
    'effectKind.leaveColor': '색상 유지',
    'effectKind.levels': '레벨',
    'effectKind.curves': '곡선',
    'effectKind.tint': '색조',
    'effectKind.fill': '칠',
    'effectKind.focusLines': '집중선',
    'effectKind.gradientRamp': '그라디언트 경사',
    'effectKind.cellPattern': '세포 무늬',
    'effectKind.checkerboard': '바둑판',
    'effectKind.grid': '격자',
    'effectKind.speedLines': '유선',
    'effectKind.circle': '원',
    'effectKind.fourColorGradient': '4색 그라디언트',
    'effectKind.beam': '광선',
    'effectKind.ellipse': '타원',
    'effectKind.blur': '가우시안 흐림',
    'effectKind.directionalBlur': '방향 흐림',
    'effectKind.radialBlur': '방사형 흐림',
    'effectKind.cameraLensBlur': '카메라 렌즈 흐림',
    'effectKind.fastBoxBlur': '패스트 박스 블러',
    'effectKind.channelBlur': '채널 흐림',
    'effectKind.compoundBlur': '복합 흐림',
    'effectKind.unsharpMask': '언샵 마스크',
    'effectKind.median': '중간값',
    'effectKind.sharpen': '선명',
    'effectKind.fractalNoise': '프랙탈 노이즈',
    'effectKind.noise': '노이즈',
    'effectKind.simpleChoker': '단순 초커',
    'effectKind.matteChoker': '매트 초커',
    'effectKind.bevelAlpha': '알파 경사',
    'effectKind.bevelEdges': '가장자리 경사',
    'effectKind.dropShadow': '그림자 효과',
    'effectKind.radialShadow': '방사형 그림자',
    'effectKind.colorEmboss': '색상 엠보스',
    'effectKind.emboss': '엠보스',
    'effectKind.findEdges': '가장자리 찾기',
    'effectKind.halftone': '하프톤',
    'effectKind.mosaic': '모자이크',
    'effectKind.motionTile': '동작 타일',
    // ⛔AE's own Korean word is 「광선」, a ray, and its Beam is 「광선」 too; its
    // presets say 「글로우」, as Korean animators do (유저 2026-12-24, the same).
    'effectKind.glow': '글로우',
    'effectKind.posterize': '포스터화',
    'effectKind.roughenEdges': '가장자리 거칠게',
    'effectKind.texturize': '텍스처화',
    'effectKind.threshold': '임계값',
    'effectKind.vignette': '비네팅',
    'effectKind.gradientWipe': '그라디언트 지우기',
    'effectKind.irisWipe': '조리개 지우기',
    'effectKind.linearWipe': '선형 지우기',
    'effectKind.radialWipe': '방사형 지우기',
    'effectKind.venetianBlinds': '베니스식 차양',
    'effectKind.linearColorKey': '선형 색상 키',
    'effectKind.lumaKey': '루마 키',
    'effectKind.unmult': 'Unmult',
    'effectKind.mask': '마스크',
    'effectKind.folder': '폴더',
    'effectKind.layerColor': '레이어 컬러',
    'effectKind.celNumber': '셀 번호',
    'effectKind.equalizer': '이퀄라이저',
    'effectKind.compressor': '컴프레서',
    'effectKind.noiseRemoval': '노이즈 제거',
    'effectCategory.blurAndSharpen': '흐림/선명',
    'effectCategory.channel': '채널',
    'effectCategory.colorCorrection': '색상 교정',
    'effectCategory.distort': '왜곡',
    'effectCategory.generate': '생성',
    'effectCategory.keying': '키잉',
    'effectCategory.matte': '매트',
    'effectCategory.noiseAndGrain': '노이즈/그레인',
    'effectCategory.perspective': '원근',
    'effectCategory.stylize': '스타일화',
    'effectCategory.text': '텍스트',
    'effectCategory.transition': '전환',
    'fxPreset.dialogue': '대사',
    'fxPreset.music': '음악',
    'fxPreset.soundEffects': '효과음',
    'fxPreset.ambience': '환경음',
    'fxPreset.transmittedLight': '투과광',
    'fxPreset.diffusion': '디퓨전',
    'fxPreset.bokeh': '타마보케',
    'fxPreset.evening': '저녁',
    'fxPreset.night': '밤',
    'fxPreset.underwater': '물속',
    'fxPreset.flashback': '회상',
    'fxPreset.film': '필름',
    'fxPreset.comic': '만화',
    'fxPreset.focusLines': '집중선',
    'fxPreset.withoutWhite': '흰 바탕 빼기',
    'effectKind.plugin': '플러그인',
    'effectPart.evolutionOptions': '진행 옵션',
    'effectPart.noiseTransform': '변형',
    'effectPart.subSettings': '하위 설정',
    'effectPart.exposureMaster': '마스터',
    'effectPart.exposureRed': '빨강',
    'effectPart.exposureGreen': '녹색',
    'effectPart.exposureBlue': '파랑',
    'effectPart.inkReds': '빨강 계열',
    'effectPart.inkYellows': '노랑 계열',
    'effectPart.inkGreens': '녹색 계열',
    'effectPart.inkCyans': '청록 계열',
    'effectPart.inkBlues': '파랑 계열',
    'effectPart.inkMagentas': '자홍 계열',
    'effectPart.inkWhites': '흰색 계열',
    'effectPart.inkNeutrals': '중간색 계열',
    'effectPart.inkBlacks': '검정 계열',
    'effectPart.irisProperties': '조리개 속성',
    'effectPart.blurMap': '흐림 맵',
    'effectPart.highlight': '하이라이트',
    'effectPart.circleFeather': '페더',
    'effectPart.changeTolerance': '허용치',
    'effectPart.positionsAndColors': '위치 및 색상',
    'effectParameter.brightness': '명도',
    'effectParameter.contrast': '대비',
    'effectParameter.hue': '마스터 색조',
    'effectParameter.saturation': '마스터 채도',
    'effectParameter.lightness': '마스터 밝기',
    'effectParameter.blurriness': '흐림 정도',
    'effectParameter.blurDimensions': '흐림 방향',
    // ⏳Resolve's Border Type in its English till its own word in this
    // language is found (I-226-Q4 A), and so its four words below.
    'effectParameter.repeatEdgePixels': 'Border Type',
    'effectParameter.direction': '방향',
    'effectParameter.blurLength': '흐림 길이',
    'effectParameter.keyColor': '키 색',
    'effectParameter.ink': '잉크',
    'effectParameter.layerColorMain': '레이어 컬러',
    'effectParameter.layerColorSub': '서브 컬러',
    'effectParameter.tolerance': '허용차',
    'effectParameter.amount': '적용량',
    'effectParameter.keyOperation': '키 작업',
    'effectParameter.center': '중심',
    'effectParameter.type': '유형',
    'effectParameter.antialiasing': '안티앨리어스',
    'effectParameter.blurRadius': '흐림 반경',
    'effectParameter.iterations': '반복',
    'effectParameter.redBlurriness': '빨강 흐림',
    'effectParameter.greenBlurriness': '녹색 흐림',
    'effectParameter.blueBlurriness': '파랑 흐림',
    'effectParameter.alphaBlurriness': '알파 흐림',
    'effectParameter.unsharpAmount': '양',
    'effectParameter.unsharpRadius': '반경',
    'effectParameter.unsharpThreshold': '임계값',
    'effectParameter.medianRadius': '반경',
    'effectParameter.operateOnAlpha': '알파 채널에 작업',
    'effectParameter.sharpenAmount': '선명한 정도',
    'effectParameter.embossDirection': '방향',
    'effectParameter.relief': '부조',
    'effectParameter.embossContrast': '대비',
    'effectParameter.embossBlend': '원본과 혼합',
    'effectParameter.invertEdges': '반전',
    'effectParameter.edgesBlend': '원본과 혼합',
    'effectParameter.horizontalBlocks': '가로 블록',
    'effectParameter.verticalBlocks': '세로 블록',
    'effectParameter.sharpColors': '선명한 색상',
    'effectParameter.tileCenter': '타일 중심',
    'effectParameter.tileWidth': '타일 폭',
    'effectParameter.tileHeight': '타일 높이',
    'effectParameter.tileOutputWidth': '출력 폭',
    'effectParameter.tileOutputHeight': '출력 높이',
    'effectParameter.tileMirrors': '가장자리 반전',
    'effectParameter.tilePhase': '위상',
    'effectParameter.tilePhaseAcross': '가로 위상 전환',
    'effectParameter.irisShape': '모양',
    'effectParameter.irisRoundness': '원형률',
    'effectParameter.irisAspectRatio': '종횡비',
    'effectParameter.irisRotation': '회전',
    'effectParameter.irisDiffractionFringe': '에돌이 줄무늬',
    'effectParameter.irisSoftness': '가장자리 부드러움',
    'effectParameter.irisAberration': '색수차',
    'effectParameter.irisEdgeColor': '테두리 색',
    'effectParameter.blurMapLayer': '흐림 맵 레이어',
    'effectParameter.blurMapChannel': '흐림 맵 채널',
    'effectParameter.blurFocalDistance': '흐림 초점 거리',
    'effectParameter.invertBlurMap': '흐림 맵 반전',
    'effectParameter.highlightGain': '하이라이트 증폭',
    'effectParameter.highlightThreshold': '하이라이트 문턱',
    'effectParameter.highlightSaturation': '하이라이트 채도',
    'effectParameter.highlightPreserve': '하이라이트 색 유지',
    'effectParameter.useLinearWorkingSpace': '선형 작업 공간 사용',
    'effectParameter.lowCut': '로우컷',
    'effectParameter.highCut': '하이컷',
    'effectParameter.lowGain': '저역',
    'effectParameter.highGain': '고역',
    'effectParameter.threshold': '스레시홀드',
    'effectParameter.ratio': '레이쇼',
    'effectParameter.attack': '어택',
    'effectParameter.release': '릴리즈',
    'effectParameter.makeup': '메이크업',
    'effectParameter.rgbInputBlack': '입력 검정',
    'effectParameter.rgbInputWhite': '입력 흰색',
    'effectParameter.rgbGamma': '감마',
    'effectParameter.rgbOutputBlack': '출력 검정',
    'effectParameter.rgbOutputWhite': '출력 흰색',
    'effectParameter.redInputBlack': '빨강 입력 검정',
    'effectParameter.redInputWhite': '빨강 입력 흰색',
    'effectParameter.redGamma': '빨강 감마',
    'effectParameter.redOutputBlack': '빨강 출력 검정',
    'effectParameter.redOutputWhite': '빨강 출력 흰색',
    'effectParameter.greenInputBlack': '녹색 입력 검정',
    'effectParameter.greenInputWhite': '녹색 입력 흰색',
    'effectParameter.greenGamma': '녹색 감마',
    'effectParameter.greenOutputBlack': '녹색 출력 검정',
    'effectParameter.greenOutputWhite': '녹색 출력 흰색',
    'effectParameter.blueInputBlack': '파랑 입력 검정',
    'effectParameter.blueInputWhite': '파랑 입력 흰색',
    'effectParameter.blueGamma': '파랑 감마',
    'effectParameter.blueOutputBlack': '파랑 출력 검정',
    'effectParameter.blueOutputWhite': '파랑 출력 흰색',
    'effectParameter.alphaInputBlack': '알파 입력 검정',
    'effectParameter.alphaInputWhite': '알파 입력 흰색',
    'effectParameter.alphaGamma': '알파 감마',
    'effectParameter.alphaOutputBlack': '알파 출력 검정',
    'effectParameter.alphaOutputWhite': '알파 출력 흰색',
    'effectParameter.rgbCurve': 'RGB',
    'effectParameter.redCurve': '빨강',
    'effectParameter.greenCurve': '녹색',
    'effectParameter.blueCurve': '파랑',
    'effectParameter.alphaCurve': '알파',
    'effectParameter.changeColorView': '보기',
    'effectParameter.hueTransform': '색조 변형',
    'effectParameter.lightnessTransform': '밝기 변형',
    'effectParameter.saturationTransform': '채도 변형',
    'effectParameter.invertChannel': '채널',
    'effectParameter.invertBlend': '원본과 혼합',
    'effectParameter.greyReds': '빨강',
    'effectParameter.greyYellows': '노랑',
    'effectParameter.greyGreens': '녹색',
    'effectParameter.greyCyans': '청록',
    'effectParameter.greyBlues': '파랑',
    'effectParameter.greyMagentas': '자홍',
    'effectParameter.greyIsTinted': '색조',
    'effectParameter.greyTintColor': '색조 색상',
    'effectParameter.photoFilterGlass': '필터',
    'effectParameter.photoFilterColor': '색상',
    'effectParameter.photoFilterDensity': '농도',
    'effectParameter.vibranceAmount': '자연스러운 채도',
    'effectParameter.vibranceSaturation': '채도',
    'effectParameter.inkMethod': '방법',
    'effectParameter.redsCyan': '빨강 계열의 청록',
    'effectParameter.redsMagenta': '빨강 계열의 자홍',
    'effectParameter.redsYellow': '빨강 계열의 노랑',
    'effectParameter.redsBlack': '빨강 계열의 검정',
    'effectParameter.yellowsCyan': '노랑 계열의 청록',
    'effectParameter.yellowsMagenta': '노랑 계열의 자홍',
    'effectParameter.yellowsYellow': '노랑 계열의 노랑',
    'effectParameter.yellowsBlack': '노랑 계열의 검정',
    'effectParameter.greensCyan': '녹색 계열의 청록',
    'effectParameter.greensMagenta': '녹색 계열의 자홍',
    'effectParameter.greensYellow': '녹색 계열의 노랑',
    'effectParameter.greensBlack': '녹색 계열의 검정',
    'effectParameter.cyansCyan': '청록 계열의 청록',
    'effectParameter.cyansMagenta': '청록 계열의 자홍',
    'effectParameter.cyansYellow': '청록 계열의 노랑',
    'effectParameter.cyansBlack': '청록 계열의 검정',
    'effectParameter.bluesCyan': '파랑 계열의 청록',
    'effectParameter.bluesMagenta': '파랑 계열의 자홍',
    'effectParameter.bluesYellow': '파랑 계열의 노랑',
    'effectParameter.bluesBlack': '파랑 계열의 검정',
    'effectParameter.magentasCyan': '자홍 계열의 청록',
    'effectParameter.magentasMagenta': '자홍 계열의 자홍',
    'effectParameter.magentasYellow': '자홍 계열의 노랑',
    'effectParameter.magentasBlack': '자홍 계열의 검정',
    'effectParameter.whitesCyan': '흰색 계열의 청록',
    'effectParameter.whitesMagenta': '흰색 계열의 자홍',
    'effectParameter.whitesYellow': '흰색 계열의 노랑',
    'effectParameter.whitesBlack': '흰색 계열의 검정',
    'effectParameter.neutralsCyan': '중간색 계열의 청록',
    'effectParameter.neutralsMagenta': '중간색 계열의 자홍',
    'effectParameter.neutralsYellow': '중간색 계열의 노랑',
    'effectParameter.neutralsBlack': '중간색 계열의 검정',
    'effectParameter.blacksCyan': '검정 계열의 청록',
    'effectParameter.blacksMagenta': '검정 계열의 자홍',
    'effectParameter.blacksYellow': '검정 계열의 노랑',
    'effectParameter.blacksBlack': '검정 계열의 검정',
    'effectParameter.takenMatte': '레이어 매트 가져오기',
    'effectParameter.mattedBy': '매트로 사용',
    'effectParameter.invertMatte': '매트 반전',
    'effectParameter.matteCutsTheOriginal': '매트와 원본 합성',
    'effectParameter.premultiplyMatte': '매트 레이어 미리 곱하기',
    'effectParameter.takeAlphaFrom': '알파 가져오기',
    'effectParameter.takeRedFrom': '빨강 가져오기',
    'effectParameter.takeGreenFrom': '녹색 가져오기',
    'effectParameter.takeBlueFrom': '파랑 가져오기',
    'effectParameter.minimaxOperation': '작업',
    'effectParameter.minimaxRadius': '반경',
    'effectParameter.bulgeWidth': '가로 반경',
    'effectParameter.bulgeDown': '세로 반경',
    'effectParameter.bulgeCenter': '돌출 중심',
    'effectParameter.bulgeHeight': '돌출 높이',
    'effectParameter.taperRadius': '점감 반경',
    'effectParameter.sphereRadius': '반경',
    'effectParameter.sphereCenter': '구 중심',
    'effectParameter.twirlAngle': '각도',
    'effectParameter.twirlRadius': '돌리기 반경',
    'effectParameter.twirlCenter': '돌리기 중심',
    'effectParameter.transformAnchor': '기준점',
    'effectParameter.transformPosition': '위치',
    'effectParameter.uniformScale': '균일 비율',
    'effectParameter.scaleHeight': '높이 비율 조정',
    'effectParameter.scaleWidth': '폭 비율 조정',
    'effectParameter.skew': '기울이기',
    'effectParameter.skewAxis': '축 기울이기',
    'effectParameter.transformRotation': '회전',
    'effectParameter.transformOpacity': '불투명도',
    'effectParameter.pinAllEdges': '모든 가장자리 고정',
    'effectParameter.pinUpperLeft': '왼쪽 위',
    'effectParameter.pinUpperRight': '오른쪽 위',
    'effectParameter.pinLowerLeft': '왼쪽 아래',
    'effectParameter.pinLowerRight': '오른쪽 아래',
    'effectParameter.displacementLayer': '변위 맵 레이어',
    'effectParameter.displacedAcrossBy': '가로 변위에 사용',
    'effectParameter.mostAcross': '최대 가로 변위',
    'effectParameter.displacedDownBy': '세로 변위에 사용',
    'effectParameter.mostDown': '최대 세로 변위',
    'effectParameter.wrapPixelsAround': '주위 픽셀 감싸기',
    'effectParameter.magnifyShape': '모양',
    'effectParameter.magnifyCenter': '가운데',
    'effectParameter.magnification': '확대',
    'effectParameter.magnifyLink': '링크',
    'effectParameter.magnifySize': '크기',
    'effectParameter.magnifyFeather': '페더',
    'effectParameter.magnifyOpacity': '불투명도',
    'effectParameter.magnifyBlend': '혼합 모드',
    'effectParameter.meshRows': '행',
    'effectParameter.meshColumns': '열',
    'effectParameter.mesh': '왜곡 메시',
    'effectParameter.mirrorCenter': '반사 중심',
    'effectParameter.mirrorAngle': '반사각',
    'effectParameter.shiftCenterTo': '중심 이동',
    'effectParameter.offsetBlend': '원본과 혼합',
    'effectParameter.fieldOfView': 'FOV(시야)',
    'effectParameter.reverseLensDistortion': '렌즈 왜곡 반전',
    'effectParameter.fovOrientation': '시야 방향',
    'effectParameter.viewCenter': '뷰 중심',
    'effectParameter.polarInterpolation': '보간',
    'effectParameter.polarConversion': '변환 유형',
    'effectParameter.rippleRadius': '반경',
    'effectParameter.rippleCenter': '잔물결 중심',
    'effectParameter.rippleConversion': '변환 유형',
    'effectParameter.rippleSpeed': '물결 속력',
    'effectParameter.rippleWidth': '물결 폭',
    'effectParameter.rippleHeight': '물결 높이',
    'effectParameter.ripplePhase': '잔물결 위상',
    'effectParameter.warpStyle': '워프 스타일',
    'effectParameter.warpAxis': '워프 축',
    'effectParameter.warpBend': '구부리기',
    'effectParameter.horizontalDistortion': '가로 왜곡',
    'effectParameter.verticalDistortion': '세로 왜곡',
    'effectParameter.waveType': '물결 유형',
    'effectParameter.waveHeight': '물결 높이',
    'effectParameter.waveWidth': '물결 폭',
    'effectParameter.waveDirection': '방향',
    'effectParameter.waveSpeed': '물결 속력',
    'effectParameter.displacement': '변위',
    'effectParameter.displaceAmount': '양',
    'effectParameter.displaceSize': '크기',
    'effectParameter.displacePinning': '고정',
    'effectParameter.wavePinning': '고정',
    'effectParameter.wavePhase': '위상',
    'effectParameter.minimaxChannel': '채널',
    'effectParameter.minimaxDirection': '방향',
    'effectParameter.dontShrinkEdges': '가장자리 축소 안 함',
    'effectParameter.colorToChange': '변경할 색상',
    'effectParameter.matchingTolerance': '일치 허용치',
    'effectParameter.matchingSoftness': '일치 부드러움',
    'effectParameter.matchColors': '색상 일치',
    'effectParameter.invertColorCorrectionMask': '색상 교정 마스크 반전',
    'effectParameter.changeFrom': '시작',
    'effectParameter.changeTo': '끝',
    'effectParameter.changeWhat': '변경',
    'effectParameter.changeBy': '변경 기준',
    'effectParameter.hueTolerance': '색조 허용치',
    'effectParameter.lightnessTolerance': '밝기 허용치',
    'effectParameter.saturationTolerance': '채도 허용치',
    'effectParameter.changeSoftness': '부드러움',
    'effectParameter.viewCorrectionMatte': '교정 매트 보기',
    'effectParameter.arithmeticOperator': '연산자',
    'effectParameter.redValue': '빨강 값',
    'effectParameter.greenValue': '녹색 값',
    'effectParameter.blueValue': '파랑 값',
    'effectParameter.clipResultValues': '결과 값 클리핑',
    'effectParameter.mixRedRed': '빨강-빨강',
    'effectParameter.mixRedGreen': '빨강-녹색',
    'effectParameter.mixRedBlue': '빨강-파랑',
    'effectParameter.mixRedConstant': '빨강-상수',
    'effectParameter.mixGreenRed': '녹색-빨강',
    'effectParameter.mixGreenGreen': '녹색-녹색',
    'effectParameter.mixGreenBlue': '녹색-파랑',
    'effectParameter.mixGreenConstant': '녹색-상수',
    'effectParameter.mixBlueRed': '파랑-빨강',
    'effectParameter.mixBlueGreen': '파랑-녹색',
    'effectParameter.mixBlueBlue': '파랑-파랑',
    'effectParameter.mixBlueConstant': '파랑-상수',
    'effectParameter.monochrome': '단색',
    'effectParameter.amountToDecolor': '탈색 양',
    'effectParameter.colorToLeave': '유지할 색상',
    'effectParameter.leaveTolerance': '허용치',
    'effectParameter.edgeSoftness': '가장자리 부드러움',
    'effectParameter.toneHighlights': '밝은 영역',
    'effectParameter.toneMidtones': '중간 영역',
    'effectParameter.toneShadows': '어두운 영역',
    'effectParameter.toneBlend': '원본과 혼합',
    'effectParameter.mapGradient': '그라디언트',
    'effectParameter.mapGradientBlend': '원본과 혼합',
    'effectParameter.lumaKeyType': '키 유형',
    'effectParameter.lumaThreshold': '임계값',
    'effectParameter.lumaTolerance': '허용치',
    'effectParameter.lumaThin': '가장자리 얇게',
    'effectParameter.lumaFeather': '가장자리 페더',
    'effectParameter.unmultLifts': '색상 매트 제거',
    'effectParameter.patternAnchor': '앵커',
    'effectParameter.patternSizeFrom': '원본 크기',
    'effectParameter.patternCorner': '모퉁이',
    'effectParameter.patternWidth': '폭',
    'effectParameter.patternHeight': '높이',
    'effectParameter.patternFeatherWidth': '페더 폭',
    'effectParameter.patternFeatherHeight': '페더 높이',
    'effectParameter.patternColor': '색상',
    'effectParameter.patternOpacity': '불투명도',
    'effectParameter.patternBlend': '혼합 모드',
    'effectParameter.gridBorder': '테두리',
    'effectParameter.gridInverted': '격자 반전',
    'effectParameter.circleCenter': '가운데',
    'effectParameter.circleRadius': '반경',
    'effectParameter.circleEdge': '가장자리',
    'effectParameter.circleEdgeRadius': '가장자리 반경',
    'effectParameter.circleThickness': '두께',
    'effectParameter.circleFeatherOuter': '페더 외부 가장자리',
    'effectParameter.circleFeatherInner': '페더 내부 가장자리',
    'effectParameter.circleInverted': '원 반전',
    'effectParameter.vignetteCenter': '가운데',
    'effectParameter.vignetteWidth': '폭',
    'effectParameter.vignetteHeight': '높이',
    'effectParameter.vignetteFeather': '페더',
    'effectParameter.fourPoint1': '점 1',
    'effectParameter.fourColor1': '색상 1',
    'effectParameter.fourPoint2': '점 2',
    'effectParameter.fourColor2': '색상 2',
    'effectParameter.fourPoint3': '점 3',
    'effectParameter.fourColor3': '색상 3',
    'effectParameter.fourPoint4': '점 4',
    'effectParameter.fourColor4': '색상 4',
    'effectParameter.fourBlend': '혼합',
    'effectParameter.fourJitter': '지터',
    'effectParameter.beamStart': '시작점',
    'effectParameter.beamEnd': '끝점',
    'effectParameter.beamLength': '길이',
    'effectParameter.beamTime': '시간',
    'effectParameter.beamStartThickness': '시작 두께',
    'effectParameter.beamEndThickness': '끝 두께',
    'effectParameter.beamSoftness': '부드러움',
    'effectParameter.insideColor': '내부 색상',
    'effectParameter.outsideColor': '외부 색상',
    'effectParameter.beamInDepth': '3D 원근',
    'effectParameter.overOriginal': '원본에 합성',
    'effectParameter.ellipseCenter': '가운데',
    'effectParameter.ellipseWidth': '폭',
    'effectParameter.ellipseHeight': '높이',
    'effectParameter.ellipseThickness': '두께',
    'effectParameter.sourceOpacity': '소스 불투명도',
    'effectParameter.solidColor': '색상',
    'effectParameter.solidOpacity': '불투명도',
    'effectParameter.solidBlend': '혼합 모드',
    'effectParameter.unmultSoftness': '부드러움',
    'effectParameter.unmultWhite': '흰색 레벨',
    'effectParameter.unmultBlack': '검정 레벨',
    'effectParameter.unmultGround': '배경색',
    'effectParameter.mapBlackTo': '검정으로 매핑',
    'effectParameter.mapWhiteTo': '흰색으로 매핑',
    'effectParameter.amountToTint': '색조 조절량',
    'effectParameter.fillColor': '색상',
    'effectParameter.fillOpacity': '불투명도',
    'effectParameter.rampStart': '경사 시작',
    'effectParameter.rampStartColor': '시작 색상',
    'effectParameter.rampEnd': '경사 끝',
    'effectParameter.rampEndColor': '끝 색상',
    'effectParameter.rampShape': '경사 모양',
    'effectParameter.rampScatter': '경사 분산',
    'effectParameter.rampBlend': '원본과 혼합',
    'effectParameter.effectOpacity': '효과 불투명도',
    'effectParameter.maskShape': '작성 타입',
    'effectParameter.maskDraw': '작성',
    'effectParameter.maskMode': '모드',
    'effectParameter.maskInverted': '반전',
    'effectParameter.maskCenter': '중심',
    'effectParameter.maskWidth': '너비',
    'effectParameter.maskHeight': '높이',
    'effectParameter.maskRotation': '회전',
    'effectParameter.maskPath': '패스',
    'effectParameter.maskFeather': '마스크 페더',
    'effectParameter.maskOpacity': '마스크 불투명도',
    'effectParameter.maskExpansion': '마스크 확장',
    'effectParameter.cellKind': '세포 무늬',
    'effectParameter.cellInverted': '반전',
    'effectParameter.cellContrast': '대비',
    'effectParameter.cellOverflow': '오버플로',
    'effectParameter.cellDisperse': '흩어짐',
    'effectParameter.cellSize': '크기',
    'effectParameter.cellOffset': '오프셋',
    'effectParameter.linesCenter': '가운데',
    'effectParameter.linesWidth': '폭',
    'effectParameter.linesHeight': '높이',
    'effectParameter.linesCount': '개수',
    'effectParameter.lineThickness': '두께',
    'effectParameter.lineRandomness': '흐트러짐',
    'effectParameter.lineTaper': '가늘어짐',
    'effectParameter.linesAngle': '각도',
    'effectParameter.linesLength': '길이',
    'effectParameter.linesSpacing': '간격',
    'effectParameter.linesOffset': '오프셋',
    'effectParameter.halftoneShape': '모양',
    'effectParameter.halftoneSize': '크기',
    'effectParameter.halftoneAngle': '각도',
    'effectParameter.halftoneOffset': '오프셋',
    'effectParameter.halftoneInk': '잉크',
    'effectParameter.dotColor': '색상',
    'effectParameter.groundColor': '배경색',
    'effectParameter.groundOpacity': '배경 불투명도',
    'effectParameter.fractalType': '프랙탈 유형',
    'effectParameter.noiseInverted': '반전',
    'effectParameter.noiseContrast': '대비',
    'effectParameter.noiseBrightness': '명도',
    'effectParameter.noiseOverflow': '오버플로',
    'effectParameter.noiseRotation': '회전',
    'effectParameter.noiseUniformScaling': '균일 비율',
    'effectParameter.noiseScale': '비율',
    'effectParameter.noiseScaleWidth': '폭 비율',
    'effectParameter.noiseScaleHeight': '높이 비율',
    'effectParameter.turbulenceOffset': '난기류 오프셋',
    'effectParameter.perspectiveOffset': '원근 오프셋',
    'effectParameter.complexity': '복잡도',
    'effectParameter.subInfluence': '하위 영향(%)',
    'effectParameter.subScaling': '하위 비율',
    'effectParameter.subRotation': '하위 회전',
    'effectParameter.subOffset': '하위 오프셋',
    'effectParameter.evolution': '진행',
    'effectParameter.cycleEvolution': '순환 진행',
    'effectParameter.cycle': '순환 (회전 수)',
    'effectParameter.randomSeed': '임의 시드',
    'effectParameter.noiseAmount': '노이즈 양',
    'effectParameter.useColorNoise': '색상 노이즈 사용',
    'effectParameter.chokeMatte': '경계 감소 매트',
    'effectParameter.edgeThickness': '가장자리 두께',
    'effectParameter.lightAngle': '조명 각도',
    'effectParameter.lightColor': '조명 색상',
    'effectParameter.lightIntensity': '조명 강도',
    'effectParameter.geometricSoftness1': '도형 부드러움 1',
    'effectParameter.choke1': '경계 감소 1',
    'effectParameter.greyLevelSoftness1': '회색조 부드러움 1',
    'effectParameter.geometricSoftness2': '도형 부드러움 2',
    'effectParameter.choke2': '경계 감소 2',
    'effectParameter.greyLevelSoftness2': '회색조 부드러움 2',
    'effectParameter.shadowColor': '그림자 색상',
    'effectParameter.shadowOpacity': '불투명도',
    'effectParameter.shadowDirection': '방향',
    'effectParameter.shadowDistance': '거리',
    'effectParameter.shadowSoftness': '부드러움',
    'effectParameter.lightSource': '광원',
    'effectParameter.projectionDistance': '투영 거리',
    'effectParameter.shadowRender': '렌더링',
    'effectParameter.colorInfluence': '색상 영향',
    'effectParameter.shadowOnly': '그림자만',
    'effectParameter.glowBasedOn': '글로우 기준',
    'effectParameter.glowThreshold': '글로우 임계값',
    'effectParameter.glowRadius': '글로우 반경',
    'effectParameter.glowIntensity': '글로우 강도',
    'effectParameter.compositeOriginal': '합성 원본',
    'effectParameter.glowOperation': '글로우 작업',
    'effectParameter.glowColors': '글로우 색상',
    'effectParameter.colorLooping': '색상 반복',
    'effectParameter.colorLoops': '색상 고리',
    'effectParameter.colorPhase': '색상 위상',
    'effectParameter.glowMidpoint': 'A 및 B 중간점',
    'effectParameter.glowColorA': '색상 A',
    'effectParameter.glowColorB': '색상 B',
    'effectParameter.glowDimensions': '글로우 차원',
    'effectParameter.posterizeLevel': '레벨',
    'effectParameter.blurLayer': '흐림 레이어',
    'effectParameter.maximumBlur': '최대 흐림',
    'effectParameter.invertBlur': '흐림 반전',
    'effectParameter.textureLayer': '텍스처 레이어',
    'effectParameter.lightDirection': '조명 방향',
    'effectParameter.edgeType': '가장자리 종류',
    'effectParameter.edgeColor': '가장자리 색',
    'effectParameter.edgeBorder': '테두리',
    'effectParameter.edgeSharpness': '가장자리 선명도',
    'effectParameter.fractalInfluence': '프랙탈 영향',
    'effectParameter.edgeScale': '비율',
    'effectParameter.edgeStretch': '폭 또는 높이 늘이기',
    'effectParameter.textureContrast': '텍스처 대비',
    'effectParameter.thresholdLevel': '레벨',
    'effectParameter.irisCenter': '조리개 중심',
    'effectParameter.irisPoints': '조리개 지점',
    'effectParameter.irisOuter': '외부 반경',
    'effectParameter.irisUsesInner': '내부 반경 사용',
    'effectParameter.irisInner': '내부 반경',
    'effectParameter.irisTurn': '회전',
    'effectParameter.irisFeather': '페더',
    'effectParameter.wipeCompletion': '전환 완료',
    'effectParameter.wipeSoftness': '전환 부드러움',
    'effectParameter.gradientLayer': '그라디언트 레이어',
    'effectParameter.invertGradient': '그라디언트 반전',
    'effectParameter.wipeAngle': '지우기 각도',
    'effectParameter.wipeFeather': '페더',
    'effectParameter.wipeStart': '시작 각도',
    'effectParameter.wipeCenter': '지우기 중심',
    'effectParameter.wipeWay': '지우기',
    'effectParameter.blindsDirection': '방향',
    'effectParameter.blindsWidth': '폭',
    'effectParameter.shadowRedBalance': '어두운 영역 빨강 균형',
    'effectParameter.shadowGreenBalance': '어두운 영역 녹색 균형',
    'effectParameter.shadowBlueBalance': '어두운 영역 파랑 균형',
    'effectParameter.midtoneRedBalance': '중간 영역 빨강 균형',
    'effectParameter.midtoneGreenBalance': '중간 영역 녹색 균형',
    'effectParameter.midtoneBlueBalance': '중간 영역 파랑 균형',
    'effectParameter.highlightRedBalance': '밝은 영역 빨강 균형',
    'effectParameter.highlightGreenBalance': '밝은 영역 녹색 균형',
    'effectParameter.highlightBlueBalance': '밝은 영역 파랑 균형',
    'effectParameter.preserveLuminosity': '광도 유지',
    'effectParameter.hlsHue': '색조',
    'effectParameter.hlsLightness': '밝기',
    'effectParameter.hlsSaturation': '채도',
    'effectParameter.exposureChannels': '채널',
    'effectParameter.masterExposure': '노출',
    'effectParameter.masterOffset': '오프셋',
    'effectParameter.masterGammaCorrection': '감마 교정',
    'effectParameter.redExposure': '빨강 노출',
    'effectParameter.redOffset': '빨강 오프셋',
    'effectParameter.redGammaCorrection': '빨강 감마 교정',
    'effectParameter.greenExposure': '녹색 노출',
    'effectParameter.greenOffset': '녹색 오프셋',
    'effectParameter.greenGammaCorrection': '녹색 감마 교정',
    'effectParameter.blueExposure': '파랑 노출',
    'effectParameter.blueOffset': '파랑 오프셋',
    'effectParameter.blueGammaCorrection': '파랑 감마 교정',
    'effectParameter.bypassLinearLight': '선형 조명 변환 무시',
    'effectParameter.blackStretch': '검정 스트레치',
    'effectParameter.redPedestal': '빨강 페데스탈',
    'effectParameter.redGain': '빨강 게인',
    'effectParameter.greenPedestal': '녹색 페데스탈',
    'effectParameter.greenGain': '녹색 게인',
    'effectParameter.bluePedestal': '파랑 페데스탈',
    'effectParameter.blueGain': '파랑 게인',
    'effectChoice.basic': '기본',
    'effectChoice.clip': '클립',
    'effectChoice.softClamp': '부드러운 클램프',
    'effectChoice.wrapBack': '뒤로 감싸기',
    'effectChoice.bulge': '돌출',
    'effectChoice.twist': '비틀기',
    'effectChoice.verticalDisplacement': '세로 변위',
    'effectChoice.horizontalDisplacement': '가로 변위',
    'effectChoice.roughen': '거칠게',
    'effectChoice.roughenColor': '거칠게(색)',
    'effectChoice.cut': '오려 낸 듯',
    'effectChoice.spiky': '뾰족하게',
    'effectChoice.rusty': '녹슨 듯',
    'effectChoice.rustyColor': '녹슨 듯(색)',
    'effectChoice.photocopy': '복사기처럼',
    'effectChoice.photocopyColor': '복사기처럼(색)',
    'effectChoice.turbulent': '난기류',
    'effectChoice.bubbles': '거품',
    'effectChoice.crystals': '결정',
    'effectChoice.plates': '판',
    'effectChoice.pillow': '베개',
    'effectChoice.tubular': '관',
    'effectChoice.dots': '점',
    'effectChoice.diamonds': '마름모',
    'effectChoice.lines': '선',
    'effectChoice.oneColor': '한 가지 색',
    'effectChoice.pictureColors': '그림의 색',
    'effectChoice.cyanMagentaYellow': 'CMY',
    'effectChoice.ridged': '능선',
    'effectChoice.correctedLayer': '교정된 레이어',
    'effectChoice.colorCorrectionMask': '색상 교정 마스크',
    'effectChoice.usingRgb': 'RGB 사용',
    'effectChoice.usingHue': '색조 사용',
    'effectChoice.usingChroma': '크로마 사용',
    'effectChoice.changeHue': '색조',
    'effectChoice.changeHueLightness': '색조 및 밝기',
    'effectChoice.changeHueSaturation': '색조 및 채도',
    'effectChoice.changeHueLightnessSaturation': '색조, 밝기 및 채도',
    'effectChoice.rgb': 'RGB',
    'effectChoice.hls': 'HLS',
    'effectChoice.hue': '색조',
    'effectChoice.lightness': '밝기',
    'effectChoice.saturation': '채도',
    'effectChoice.yiq': 'YIQ',
    'effectChoice.inPhaseChrominance': '위상 색차',
    'effectChoice.quadratureChrominance': '구적 색차',
    'effectChoice.fullOn': '전체 설정',
    'effectChoice.fullOff': '전체 해제',
    'effectChoice.full': '전체',
    'effectChoice.half': '절반',
    'effectChoice.off': '해제',
    'effectChoice.regularShadow': '보통',
    'effectChoice.glassEdge': '유리 가장자리',
    'effectChoice.warming85': '색 온도 증가 필터(85)',
    'effectChoice.warmingLba': '색 온도 증가 필터(LBA)',
    'effectChoice.warming81': '색 온도 증가 필터(81)',
    'effectChoice.cooling80': '색 온도 감소 필터(80)',
    'effectChoice.coolingLbb': '색 온도 감소 필터(LBB)',
    'effectChoice.cooling82': '색 온도 감소 필터(82)',
    'effectChoice.redGlass': '빨강',
    'effectChoice.orangeGlass': '주황',
    'effectChoice.yellowGlass': '노랑',
    'effectChoice.greenGlass': '녹색',
    'effectChoice.cyanGlass': '청록',
    'effectChoice.blueGlass': '파랑',
    'effectChoice.violetGlass': '보라',
    'effectChoice.magentaGlass': '자홍',
    'effectChoice.sepiaGlass': '암갈색',
    'effectChoice.deepRedGlass': '진한 빨강',
    'effectChoice.deepBlueGlass': '진한 파랑',
    'effectChoice.deepEmeraldGlass': '진한 에메랄드',
    'effectChoice.deepYellowGlass': '진한 노랑',
    'effectChoice.underwaterGlass': '암청색',
    'effectChoice.customGlass': '사용자 정의',
    'effectChoice.settingToColor': '색상 직접 변경',
    'effectChoice.transformingToColor': '색상 변환',
    'effectChoice.keyColors': '키 색상',
    'effectChoice.keepColors': '색상 유지',
    'effectChoice.horizontalAndVertical': '가로 및 세로',
    'effectChoice.horizontal': '가로',
    'effectChoice.vertical': '세로',
    'effectChoice.minimum': '최소',
    'effectChoice.maximum': '최대',
    'effectChoice.bitsAnd': 'And',
    'effectChoice.bitsOr': 'Or',
    'effectChoice.bitsXor': 'Xor',
    'effectChoice.blockAbove': '이상 값 차단',
    'effectChoice.blockBelow': '이하 값 차단',
    'effectChoice.slice': '슬라이스',
    'effectChoice.minimumThenMaximum': '최소 후 최대',
    'effectChoice.diagonal': '대각선',
    'effectChoice.asymmetric': '비대칭',
    'effectChoice.symmetric': '대칭',
    'effectChoice.warpArc': '부채꼴',
    'effectChoice.warpArcLower': '아래 부채꼴',
    'effectChoice.warpArcUpper': '위 부채꼴',
    'effectChoice.warpArch': '아치',
    'effectChoice.warpBulge': '돌출',
    'effectChoice.warpShellLower': '아래가 넓은 조개',
    'effectChoice.warpShellUpper': '위가 넓은 조개',
    'effectChoice.warpFlag': '깃발',
    'effectChoice.warpWave': '파도',
    'effectChoice.warpFish': '물고기',
    'effectChoice.warpRise': '상승',
    'effectChoice.warpFisheye': '어안',
    'effectChoice.warpInflate': '부풀리기',
    'effectChoice.warpTwist': '비틀기',
    'effectChoice.warpSqueeze': '양쪽 누르기',
    'effectChoice.sine': '사인',
    'effectChoice.squareWave': '사각형',
    'effectChoice.sawtooth': '톱니 모양',
    'effectChoice.circle': '원형',
    'effectChoice.semicircle': '반원',
    'effectChoice.uncircle': '언서클',
    'effectChoice.noise': '노이즈',
    'effectChoice.smoothNoise': '부드러운 노이즈',
    'effectChoice.clockwise': '시계 방향',
    'effectChoice.keyOutBrighter': '밝은 픽셀 제거',
    'effectChoice.keyOutDarker': '어두운 픽셀 제거',
    'effectChoice.keyOutSimilar': '유사 픽셀 제거',
    'effectChoice.keyOutDissimilar': '다른 픽셀 제거',
    'effectChoice.offWhite': '흰색',
    'effectChoice.cornerPoint': '모퉁이 점',
    'effectChoice.widthSlider': '폭 슬라이더',
    'effectChoice.widthAndHeightSliders': '폭 및 높이 슬라이더',
    'effectChoice.edgeRadius': '가장자리 반경',
    'effectChoice.edgeThickness': '두께',
    'effectChoice.edgeThicknessByRadius': '두께 * 반경',
    'effectChoice.edgeFeatherByRadius': '두께 및 페더 * 반경',
    'effectChoice.magnifyCircle': '원',
    'effectChoice.magnifySquare': '사각형',
    'effectChoice.linkSize': '크기 확대',
    'effectChoice.linkSizeAndFeather': '크기 및 페더 확대',
    'effectChoice.rectToPolar': '직교 좌표계를 극좌표계로',
    'effectChoice.polarToRect': '극좌표계를 직교 좌표계로',
    'effectChoice.offBlack': '검정',
    'effectChoice.counterclockwise': '반시계 방향',
    'effectChoice.both': '모두',
    'effectChoice.allEdges': '모든 가장자리',
    'effectChoice.center': '가운데',
    'effectChoice.leftEdge': '왼쪽 가장자리',
    'effectChoice.topEdge': '위쪽 가장자리',
    'effectChoice.rightEdge': '오른쪽 가장자리',
    'effectChoice.bottomEdge': '아래쪽 가장자리',
    'effectChoice.horizontalEdges': '가로 가장자리',
    'effectChoice.verticalEdges': '세로 가장자리',
    'effectChoice.maximumThenMinimum': '최대 후 최소',
    'effectChoice.color': '색상',
    'effectChoice.alphaAndColor': '알파 및 색상',
    'effectChoice.black': 'Black',
    'effectChoice.replicate': 'Replicate',
    'effectChoice.reflect': 'Reflect',
    'effectChoice.wrapAround': 'Wrap Around',
    'effectChoice.spin': '회전',
    'effectChoice.zoom': '확대/축소',
    'effectChoice.linearRamp': '선형 경사',
    'effectChoice.radialRamp': '방사형 경사',
    'effectChoice.best': '최고',
    'effectChoice.draft': '드래프트',
    'effectChoice.triangle': '삼각형',
    'effectChoice.square': '사각형',
    'effectChoice.pentagon': '오각형',
    'effectChoice.hexagon': '육각형',
    'effectChoice.heptagon': '칠각형',
    'effectChoice.octagon': '팔각형',
    'effectChoice.nonagon': '구각형',
    'effectChoice.rect': '사각형',
    'effectChoice.ellipse': '타원',
    'effectChoice.regularPolygon': '정다각형',
    'effectChoice.polygon': '다각형',
    'effectChoice.lasso': '올가미',
    'effectChoice.add': '더하기',
    'effectChoice.subtract': '빼기',
    'effectChoice.intersect': '교차',
    'effectChoice.decagon': '십각형',
    'effectChoice.luminance': '광도',
    'effectChoice.red': '빨강',
    'effectChoice.green': '녹색',
    'effectChoice.blue': '파랑',
    'effectChoice.alpha': '알파',
    'effectChoice.alphaChannel': '알파 채널',
    'effectChoice.colorChannels': '색상 채널',
    'effectChoice.masterChannel': '마스터',
    'effectChoice.individualChannels': '개별 채널',
    'effectChoice.onTop': '위쪽',
    'effectChoice.behind': '뒤쪽',
    'effectChoice.none': '없음',
    'effectChoice.operationNormal': '표준',
    'effectChoice.inkRelative': '상대',
    'effectChoice.inkAbsolute': '절대',
    'effectChoice.operationAdd': '더하기',
    'effectChoice.operationMultiply': '곱하기',
    'effectChoice.operationScreen': '스크린',
    'effectChoice.operationOverlay': '오버레이',
    'effectChoice.operationSoftLight': '소프트 라이트',
    'effectChoice.operationHardLight': '하드 라이트',
    'effectChoice.operationDarken': '어둡게',
    'effectChoice.operationLighten': '밝게',
    'effectChoice.operationDifference': '차이',
    'effectChoice.operationHue': '색조',
    'effectChoice.operationSaturation': '채도',
    'effectChoice.operationColor': '색상',
    'effectChoice.operationLuminosity': '광도',
    'effectChoice.operationColorDodge': '색상 닷지',
    'effectChoice.operationColorBurn': '색상 번',
    'effectChoice.operationExclusion': '제외',
    'effectChoice.originalColors': '원본 색상',
    'effectChoice.abColors': 'A 및 B 색상',
    'effectChoice.sawtoothAB': '톱니 모양 A>B',
    'effectChoice.sawtoothBA': '톱니 모양 B>A',
    'effectChoice.triangleABA': '삼각형 A>B>A',
    'effectChoice.triangleBAB': '삼각형 B>A>B',
    // R26 #16 — the user's own words for the four selection modes
    // (「갱신/추가/삭제/선택중」), moved here from the enum.
    'selectionMode.replace': '갱신',
    'selectionMode.add': '추가',
    'selectionMode.subtract': '삭제',
    'selectionMode.intersect': '선택중',
    'shortcutAction.file-save': '저장',
    'shortcutAction.file-save-as': '다른 이름으로 저장',
    'shortcutAction.layer-visibility-solo': '활성 레이어 솔로',
    'shortcutAction.canvas-zoom-in': '확대',
    'shortcutAction.canvas-zoom-out': '축소',
    'cutCommands': '컷 명령',
    'cutEndLine': '컷 길이',
    'shortcutAction.cut-new': '새 컷',
    'shortcutAction.cut-rename': '컷 이름 변경',
    'shortcutAction.cut-settings': '컷 스태프',
    'shortcutAction.effect-presets-manage': '프리셋 관리',
    'shortcutAction.effects-from-project': '다른 프로젝트에서 불러오기',
    'shortcutAction.cut-end-line': '컷 길이',
    'cutOwnSetting': '컷 설정',
    'mediaActions': '미디어 작업',
    'mediaPoolEmpty': '미디어가 없습니다',
    'mediaRename': '미디어 이름 변경',
    'mediaPlace': '배치',
    'mediaRelink': '다시 연결',
    'mediaReadAgain': '파일에서 갱신',
    'mediaMissingCount': '못 찾은 파일 {n}개',
    'mediaFindInFolder': '폴더에서 찾기',
    'mediaRelinkFound': '{n}개 중 {m}개를 찾았습니다. 다시 연결할까요?',
    'mediaRelinkScanning': '폴더를 읽는 중…',
    'mediaRemove': '미디어 삭제',
    'mediaNewFolder': '새 폴더',
    'mediaSortByName': '자동 정렬',
    'mediaRenameFolder': '폴더 이름 변경',
    'mediaDeleteFolder': '폴더 삭제',
    'mediaFolderUp': '위로',
    'mediaRegisterInProject': '프로젝트 파일에 품기',
    'mediaExportOriginal': '원본 그대로',
    'mediaExportWavNoAudio': '이 소재에는 내보낼 오디오가 없습니다.',
    'mediaExportWavUnread': '소리를 읽지 못해 파일을 내보내지 못했습니다.',
    'mediaCarriedState': '품음',
    'mediaReferencedState': '참조',
    'mediaViewPresets': '프리셋 보기',
    'mediaViewIcons': '아이콘 보기',
    'mediaViewList': '리스트 보기',
    'mediaLength': '길이',
    'mediaVideoFacts': '비디오 정보',
    'mediaAudioFacts': '오디오 정보',
    'mediaKindOfLayer': '종류',
    'mediaSyncLayerName': '레이어 이름',
    'mediaStart': '시작',
    'mediaEnd': '끝',
    'mediaPagesTemplate': '{n}쪽',
    'drawnPointsTemplate': '점 {n}개',
    'mediaPresetMenu': '배치 프리셋',
    'mediaPresetSpan': '시작 · 끝',
    'mediaPresetTitleTemplate': '배치 프리셋 — {name}',
    'mediaSync': '프리셋에 동기화',
    'mediaSyncTitleTemplate': '동기화 — {name}',
    'mediaSyncFields': '맞출 칸 — 프리셋 값',
    'mediaSyncPlacesTemplate': '맞출 곳 — 쓰는 곳 {total} 중 다른 곳 {parting}',
    'mediaSyncSame': '같음',
    'mediaSyncApplyTemplate': '적용 ({n}곳)',
    'mediaSyncApplyAll': '모두 적용',
    'mediaSyncApplyAllTemplate': '모두 적용 ({n}곳)',
    'mediaMono': '모노',
    'mediaStereo': '스테레오',
    'mediaChannelsTemplate': '{n}채널',
    'projectLegacyAssetsFolder':
        '이 프로젝트 옆에 아직 {name} 폴더가 있습니다. 이제 쓰지 않습니다 — '
        '한 번 저장하면 안의 미디어가 프로젝트 파일로 들어가고, 그 뒤엔 폴더를 지워도 됩니다.',
    'mediaRemoveInUse': '사용 중인데 삭제하겠습니까? 배치한 레이어/프레임이 삭제됩니다.',
    'mediaUsesHeading': '쓰는 곳',
    'mediaOpenInViewer': '뷰어에서 열기',
    'mediaOpenInSubViewer': '서브 뷰어에서 열기',
    'mediaViewerEmpty': '표시할 것이 없습니다',
    'mediaViewerOpenFile': '파일 열기',
    'mediaViewerCloseFile': '파일 닫기',
    'mediaViewerLoadFailed': '이 파일을 읽지 못했습니다.',
    'mediaViewerCutTooLarge': '메모리 허용치 안에 들어가지 않아 원본 크기로 잘라낼 수 없습니다.',
    'mediaViewerCannotDisplay': '이 종류의 미디어는 아직 표시할 수 없습니다.',
    'mediaViewerNoPdfRenderer': '이 빌드에는 PDF 렌더러가 없습니다 — PDF 페이지를 표시할 수 없습니다.',
    'mediaViewerNoVideoDecoder': '이 빌드에는 비디오 디코더가 없습니다 — 동영상을 표시할 수 없습니다.',
    'mediaViewerNoCodecTemplate':
        '이 동영상은 {codec} 형식이라 이 기기에서 읽지 못합니다. H.264(4:2:0 · 8비트) MP4로 바꾸면 열립니다.',
    'mediaViewerHevcExtension': 'Microsoft Store의 「HEVC 비디오 확장」을 설치해도 열립니다.',
    'mediaViewerNoAudioDecoder': '이 소리를 읽지 못했습니다 — 파형을 표시할 수 없습니다.',
    'mediaViewerSwap': '반대쪽 뷰어와 맞바꾸기',
    'unsupportedFileTitle': '지원하지 않는 파일',
    'unsupportedFileMessageTemplate':
        '지원하지 않는 파일이 감지되었습니다. 사용 가능한 형식: {kinds}.',
    'mediaViewerRegisterAsset': '미디어에 등록',
    'panelMediaViewer': '뷰어',
    'panelMediaViewerSub': '서브 뷰어',
    'panelCanvas': '캔버스',
    'panelColor': '컬러',
    'colorViewWheel': '휠',
    'colorViewSquare': '사각형',
    'colorViewRgb': 'RGB 막대',
    'colorViewHsv': 'HSV 막대',
    'transportIn': '인',
    'transportOut': '아웃',
    'transportToStart': '처음으로',
    'transportToEnd': '끝으로',
    'transportLoop': '루프',
    'transportOnce': '한 번 재생',
    'transportPrevFrame': '이전 프레임',
    'transportNextFrame': '다음 프레임',
    'colorRecent': '최근',
    'colorBackgroundSwap': '배경색 (눌러서 교체)',
    'paletteViewCompact': '작게 보기',
    'paletteViewCards': '카드 보기',
    'paletteNew': '새 팔레트',
    'paletteNumberedTemplate': '팔레트 {n}',
    'paletteMakeDefault': '기본 팔레트로',
    'paletteDuplicate': '복제',
    'paletteExport': '내보내기',
    'paletteBroughtTemplate': '「{name}」 팔레트를 추가했습니다.',
    'paletteDeleteTitle': '팔레트 삭제',
    'paletteDeleteTemplate': '「{name}」 팔레트를 삭제할까요?',
    'paletteRemoveCurrent': '지금 색 빼기',
    'paletteLock': '팔레트 잠금',
    'paletteMore': '더 보기',
    'penPressureTitle': '필압',
    'brushDynamicsTitle': '반응',
    'curveSourcePressure': '필압',
    'curveSourceTilt': '기울기',
    'curveSourceSpeed': '속도',
    'curveSourceRandom': '랜덤',
    'curveMinimum': '최소값',
    'curveMaximum': '최대값',
    'curveTiltFlat': '수평',
    'curveTiltUpright': '수직',
    'onionCurrentDrawing': '현재 그림',
    'audioLevelMeter': '오디오 레벨 미터',
    'panelColorPalette': '팔레트',
    'panelMedia': '미디어',
    'panelOnionSkin': '어니언 스킨',
    'panelStopwatch': '스톱워치',
    'panelShiage': '시아게',
    'shiageView': '보기',
    'shiageOneColour': '그림을 한 색으로',
    'shiageOneColourSwatch': '표시 색',
    'shiagePaper': '용지색 바꾸기',
    'shiagePaperSwatch': '바꿀 용지색',
    'shiageCheck': '검사',
    'shiageSemiTransparent': '반투명 픽셀 표시',
    'shiageTraceColours': '색트레스 원색 표시',
    'shiageColours': '쓰인 색',
    'shiageGaps': '틈 표시',
    'shiageGapThickness': '틈 두께',
    'shiageFaintColours': '반투명 색 {n}가지',
    'panelEffects': '이펙트',
    'panelLayers': '레이어',
    'layersViewAll': '모든 셀 보기',
    'layersViewNow': '지금 셀 보기',
    'layersOrderDown': '위에서 아래로',
    'layersOrderUp': '아래에서 위로',
    'layersPicturesNone': '썸네일 없음',
    'layersPicturesMedium': '썸네일 중간',
    'layersPicturesLarge': '썸네일 크게',
    'railCollapseCels': '셀 접기',
    'railExpandCels': '셀 펼치기',
    'stopwatchStart': '시작',
    'stopwatchStop': '정지',
    'stopwatchLap': '랩',
    'stopwatchReset': '리셋',
    'stopwatchApply': '블록에 적용',
    'stopwatchTimecode': '타임코드',
    'panelToolSize': '툴 사이즈',
    'toolSizeAlreadyThere': '같은 크기가 이미 있습니다.',
    'panelStoryboard': '콘티',
    'panelTimeline': '타임라인',
    'timelines': '타임라인',
    'cuts': '컷',
    'timelineNumberedTemplate': '타임라인 {n}',
    'timelineNew': '새 타임라인',
    'timelineRename': '타임라인 이름 바꾸기',
    'timelineDuplicate': '타임라인 복제',
    'timelineDelete': '타임라인 삭제',
    'panelTimesheet': '타임시트',
    'panelConte': '콘티 용지',
    'panelEnvelope': '컷 봉투',
    'commonRegister': '등록',
    'commonNameField': '이름',
    'copyNameTemplate': '{name} 복사본',
    'tipRegisterTitle': '팁으로 등록',
    'panelToolLibrary': '도구 라이브러리',
    'panelCollapseRegion': '접기',
    'panelNewGroup': '새 패널 그룹',
    'panelRegionWidth': '영역 너비',
    'panelExpandRegion': '펼치기',
    'panelToolSettings': '도구 설정',
    'panelTools': '도구',
    'onionBeforeTint': '이전 색',
    'onionAfterTint': '이후 색',
    'onionGhostColorHelp': '고스트에 색을 입히는 방식',
    'onionPegCountHelp': '한 칸이 세는 단위',
    'onionPlacementHelp': '고스트가 놓이는 자리',
    'onionStepBlocks': '블록',
    'onionStepBlocksDrawings': '블록(그림)',
    'onionStepFrames': '프레임',
    'onionModeColors': '색',
    'onionModeImages': '그림',
    'onionPlacementOnTop': '맨 위',
    'onionPlacementInPlace': '제자리',
    'onionPegBeforeTemplate': '이전 {n}',
    'onionPegAfterTemplate': '이후 {n}',
    'shortcutTitle': '키보드 단축키',
    'shortcutResetPreset': '프리셋 초기화',
    'shortcutResetPresetTemplate': '「{name}」 프리셋의 키를 초기화할까요? 바꾼 내용은 사라집니다.',
    'shortcutFileImportedTemplate':
        '단축키 {taken}개를 새 프리셋 「{preset}」에 가져왔습니다'
        '(대응 없음 {skipped}개).',
    'shortcutPresets': '프리셋',
    'shortcutPresetNew': '새 프리셋',
    'shortcutPresetNameEmpty': '프리셋 이름은 비울 수 없습니다.',
    'shortcutPresetDelete': '프리셋 삭제',
    'shortcutPresetRename': '프리셋 이름 바꾸기',
    'shortcutPresetDuplicate': '프리셋 복제',
    'shortcutPresetExport': '프리셋 내보내기',
    'shortcutPresetBroughtTemplate': '「{name}」 단축키 프리셋을 추가했습니다.',
    'shortcutPresetDeleteTemplate': '「{name}」 프리셋을 삭제할까요?',
    'shortcutFileUnreadableTemplate':
        '{name}: 이 파일에서 읽을 단축키가 없습니다.',
    'shortcutResetToDefault': '기본값으로',
    'shortcutUnassign': '단축키 해제',
    'shortcutRecordNew': '새 단축키 기록',
    'shortcutRecordOver': '이 단축키 바꾸기',
    'shortcutTouch': '터치 단축키',
    'shortcutSearch': '동작 검색',
    'shortcutSearchByKey': '단축키 검색',
    'shortcutSearchByKeyClear': '단축키 검색 지우기',
    'shortcutBoardKorean': '한국',
    'shortcutFilterClear': '필터 지우기',
    'shortcutFoundTemplate': '{what} — {n}개',
    'shortcutSoughtKeyTemplate': '키 {key}',
    'shortcutConflictBanner': '같은 키를 쓰는 동작이 있습니다 — 강조된 할당이 충돌합니다.',
    'shortcutClashKeepTemplate': '{name}에만 {key} 할당 — {others}에서 해제',
    'shortcutRecordingHint': '키를 누르세요… (Esc로 취소)',
    'playbackMode': '재생 방식',
    'playbackModeSkipFrames': '건너뛰기',
    'playbackModeEveryPicture': '모든 그림',
    'playbackModeRenderFirst': '재생 전 렌더링',
    'playbackDroppedCount': '{n} 건너뜀',
    'playbackDroppedCountOne': '{n} 건너뜀',
    'playbackSilentCount': '소리 {n}개 못 냄',
    'playbackSilentCountOne': '소리 {n}개 못 냄',
    'playbackOutputRefused': '소리가 안 납니다 — 출력 장치를 열지 못했습니다.',
    'soundCannotPlay.missing': '재생할 수 없음 — 파일이 없습니다.',
    'soundCannotPlay.notReadYet':
        '아직 재생할 수 없음 — 파일을 읽지 못했습니다(클라우드 파일을 아직 내려받는 중일 수 있습니다).',
    'soundCannotPlay.format': '재생할 수 없음 — 이 형식을 읽는 디코더가 없습니다.',
    'soundCannotPlay.conform': '재생할 수 없음 — 재생용 변환에 실패했습니다.',
    'soundCannotPlay.deviceRate':
        '재생할 수 없음 — 출력 장치의 샘플레이트로 바꾸지 못했습니다.',
    'playbackStop': '정지',
    'sheetPreviousPage': '이전 페이지',
    'sheetNextPage': '다음 페이지',
    'sheetPageDrag': '페이지 (드래그)',
    'autosaveTitle': '자동 저장',
    'autosaveEvery': '주기',
    'autosaveSectionHelp':
        '일정 주기로 프로젝트를 저장합니다. 크래시나 배터리 방전으로 잃는 작업이 최대 그 주기만큼으로 줄어듭니다.',
    'autosaveSwitchHelp': '끄면 프로젝트는 저장할 때만 바뀌고, 크래시가 나면 그 이후 작업이 전부 사라집니다.',
    'appContainerTitle': '앱 컨테이너',
    'appContainerHelp':
        '프로젝트 파일 바깥에 앱이 두는 것 — 설정과 브러시 팁, 가져오기가 들여왔지만 아직 어떤 저장에도 흡수되지 않은 미디어와 오디오, 그리고 진단 로그입니다.',
    'commonMinutesShort': '분',
    'exExport': '내보내기',
    'exAddToQueue': '큐에 추가',
    'exImage': '이미지',
    'exVideo': '동영상',
    'exCels': '셀',
    'exSimpleCels': '심플 셀',
    'exAeScript': 'AE 스크립트',
    'exFormat': '형식',
    'exOptions': '옵션',
    'exNaming': '이름 규칙',
    'exScope': '범위',
    'exQuality': '품질',
    'exCodec': '코덱',
    'exBitrate': '비트레이트',
    'exChannels': '채널',
    'exCompression': '압축',
    'exAlpha': '알파',
    'exAlphaStraight': '곧은',
    'exAlphaPremultiplied': '미리 곱한',
    'exWebpLossless': '무손실',
    'exWebpLossy': '손실',
    'exAudio': '오디오',
    'exHandOverDeclined': '넘기지 않아 내보낸 결과물을 버렸습니다.',
    'exHandOverPending': '결과물을 아직 넘기지 않았습니다.',
    'exHandOverPickAgain': '다시 고르기',
    'exHandOverDiscard': '버리기',
    'exSavePreset': '프리셋 저장',
    'exPresetNameEmpty': '프리셋 이름은 비울 수 없습니다.',
    'exBaseName': '기본 이름',
    'exSuffix': '접미사',
    'exSuffixLabel': '공정 라벨',
    'exSuffixTip':
        '파일 이름 끝에 붙는 글자입니다. 공정 라벨이면 수정마다 제 글자가 붙고 '
        '소재에는 붙지 않습니다. 예: A1e.png, A1.png',
    'exPrefix': '접두사',
    'exLayDirection': '이 그림에 디렉션 적용',
    'exLayGuides': '가이드',
    'exCelFormat': '셀 형식',
    'exTimesheetFormat': '타임시트 형식',
    'exEnvelopeFormat': '컷 봉투 형식',
    'exVideoFormat': '동영상 형식',
    'exWrittenCount': '{n}장',
    'exWrittenCountOne': '{n}장',
    'noticeExportNoPicture': '이 셀에 켜진 그림이 존재하지 않습니다',
    'noticeExportNotPlaced': '타임라인에 놓이지 않은 그림입니다',
    'noticeExportSameName': '같은 이름의 줄이 이 그림을 내보냅니다',
    'exShare': '공유',
    'noticeShareDidNotOpen': '공유 창을 열지 못했습니다',
    'noticeShareTooMany': '공유 창에 한 번에 넘기기에는 파일이 너무 많습니다',
    'exDigits': '자릿수',
    'exApplyLayerFx': '레이어 FX',
    'exMuxSeMix': 'SE 믹스를 영상에 먹싱',
    'exXdtsInk': '잉크 출력',
    'exTdtsNewFile': '새 파일',
    'exTdtsAsTab': '기존 파일에 탭으로',
    'exTabTakenTitle': '같은 이름의 탭이 있습니다',
    'exTabTakenBody':
        '고른 파일에 「{tab}」 탭이 이미 있습니다. 바꿀까요, 새로 더할까요?',
    'exTabAddAnother': '새로 더하기',
    'xdtsViewerSheetTemplate': 'XDTS Viewer {paper} {seconds}초',
    'exLabel': '라벨',
    'exApply': '적용',
    'exKinds': '내보낼 종류',
    'exLayerFilter': '레이어',
    'exSelBase': '기준',
    'exCelsLayersOut': '출력할 레이어',
    'exSelAttach': '어태치',
    'exSelSheet': '시트만',
    'exSelDirection': '디렉션',
    'exSelCustom': '커스텀',
    'exPaperLabel': '용지',
    'exTakeLatest': '최신',
    'exFolders': '폴더 생성',
    'exNameParts': '이름 지정',
    'exFoldersTip':
        '고른 이름마다 폴더를 만들어 그 안에 씁니다. 프로젝트 › 컷 › 레이어 '
        '순으로 겹칩니다. 예: 프로젝트/컷/A/A1.png',
    'exNamePartsTip':
        '고른 이름을 파일 이름에 넣습니다. 프로젝트_컷_ 뒤에 레이어 이름과 '
        '셀 번호가 붙습니다. 예: 프로젝트_컷_A1.png',
    'exCutFolderHeld': '범위가 프로젝트일 때는 컷마다 폴더를 만듭니다.',
    'exTarget': '대상',
    'exLayer': '레이어',
    'exCelCount': '{n}장',
    'exCelCountOne': '{n}장',
    'exUnnamedCels': '이름이 지정되지 않은 셀 {n}장 — 내보내지 않습니다',
    'exUnnamedCelsOne': '이름이 지정되지 않은 셀 {n}장 — 내보내지 않습니다',
    'exProject': '프로젝트',
    'exCut': '컷',
    'exWhite': '흰색',
    'exBlack': '검정',
    'exBackground': '배경',
    'exOnScreen': '화면 표시',
    'exStratumPaper': '용지',
    'exStratumForm': '서식',
    'exStratumContent': '텍스트',
    'exStratumPicture': '그림',
    'exStratumInk': '잉크',
    'exLeftOutOfTheFile': '파일에 담지 못한 것이 있습니다.',
    'exNoCels': '(셀 없음)',
    'exNoCuts': '(컷 없음)',
    'exPresets': '프리셋',
    'exQueue': '대기열',
    'exSize': '크기',
    'exCelSize': '셀 크기',
    'exCutSize': '컷 크기',
    'exRealSheet': '실측 용지',
    'imNotTvpp': 'TVPaint 프로젝트로 읽을 수 없는 파일입니다.',
    'imNotClip': 'CLIP STUDIO PAINT 파일로 읽을 수 없는 파일입니다.',
    'imLeftBehind': '그대로 가져오지 못한 것이 있습니다.',
    'imWarningCount': '경고 {n}가지',
    'imWarningCountOne': '경고 {n}가지',
    'imFileUnreadable': '파일을 읽지 못했습니다 — 클라우드의 파일이면 잠시 후 다시 시도해 주세요.',
    'imNotFoundTemplate': '찾을 수 없습니다: {path}',
    'importWarning.stagedCopy': '제자리에서 읽지 못해 임시 사본으로 열었습니다 — 이 문구가 보이면 알려주세요.',
    'importWarning.soundMissing': '사운드 파일이 이 자리에 없습니다: {path}',
    'importWarning.celUnreadable': '{file}: 그림을 읽지 못했습니다 — {detail}',
    'importWarning.fileUnreadable': '{file}: 파일을 읽지 못했습니다 — {detail}',
    'importWarning.celLeftOutUnread': '{place}: 읽지 못해 뺐습니다',
    'importWarning.soundLeftOutUnread': '{name}: 소리를 읽지 못해 뺐습니다',
    'importWarning.frameLeftOutRefused': '{place}: 그래픽 장치가 그리지 못해 뺐습니다',
    'importWarning.psdBitDepth': '{depth}비트 문서를 8비트로 낮췄습니다.',
    'importWarning.psdVectorMask': '{name}: 벡터 마스크를 무시했습니다.',
    'importWarning.psdExtraChannels': '문서의 여분 채널을 무시했습니다.',
    'importWarning.psd32Bit': '32비트 예측 채널 데이터는 지원하지 않습니다.',
    'importWarning.psdDuotone': '듀오톤을 그레이스케일로 읽었습니다.',
    'importWarning.psdMultichannel': '멀티채널을 첫 채널의 그레이스케일로 읽었습니다.',
    'importWarning.psdIndexedNoPalette': '팔레트가 없는 인덱스 컬러를 그레이스케일로 읽었습니다.',
    'importWarning.psdCmyk': 'CMYK를 프로파일 없이 RGB로 변환했습니다 — 색이 달라집니다.',
    'importWarning.psdLab': 'Lab를 프로파일 없이 RGB로 변환했습니다 — 색이 달라집니다.',
    'importWarning.clippingNotApplied': '{name}: 클리핑 마스크는 적용하지 않았습니다.',
    'importWarning.layerEffectsNotApplied': '{name}: 레이어 효과는 적용하지 않았습니다.',
    'importWarning.layerMaskNotApplied': '{name}: 레이어 마스크는 적용하지 않았습니다.',
    'importWarning.trackMatteNotApplied': '{name}: 트랙 매트는 적용하지 않았습니다.',
    'importWarning.passThroughNotApplied': '{name}: 「통과」는 적용하지 않았습니다.',
    'importWarning.lockNotImported': '{name}: 잠금을 푼 채로 가져왔습니다.',
    'importWarning.borderTypeAsRepeatEdgePixels':
        '{name}: Border Type 의 Reflect · Wrap Around 는 After Effects 에 없어 「가장자리 픽셀 반복」으로 내보냈습니다.',
    'importWarning.borderTypeAsBlack':
        '{name}: After Effects 의 방향 흐림 · 방사형 흐림에는 Border Type 이 없어 Black 으로 내보냈습니다.',
    'importWarning.maskModeAsItOpens':
        '{name}: After Effects 에서는 마스크의 모드와 반전에 키를 줄 수 없어, 첫 프레임의 값으로 내보냈습니다.',
    'importWarning.gradientMapAsTritone':
        '{name}: After Effects 의 삼중톤은 세 색이라, 그라디언트 맵을 양 끝과 가운데의 색으로 내보냈습니다.',
    'importWarning.lensBlurAsHardAndWhite':
        '{name}: After Effects 의 카메라 렌즈 흐림에는 가장자리 부드러움 · 색수차 · 하이라이트 색 유지가 없어, 빼고 내보냈습니다.',
    'importWarning.vignetteAsCircle':
        '{name}: After Effects 의 원은 반지름이 하나라, 비네팅의 타원을 원으로 내보냈습니다.',
    'importWarning.tdtsHasNoSuchTerm': '{name}: "{term}" 지시는 TDTS 에 번호가 없어 적지 않았습니다.',
    'importWarning.tdtsHasTermByStrength':
        '{name}: "{term}" 는 TDTS 에 세기(약 · 중 · 강)로만 있어, 세기를 고르지 않은 것은 적지 않았습니다.',
    'importWarning.tdtsHasNoWritingBeside':
        '{name}: 지시 옆의 글과 A→B 는 TDTS 에 적을 자리가 없어 적지 않았습니다.',
    'importWarning.tdtsHandedOverLacks':
        '{name}: 고른 파일에 이 컷의 시트가 없어 새 파일로 내보냈습니다.',
    'importWarning.xdtsTermToeiLacks':
        '{name}: "{term}" 지시는 도에이 디지털 타임시트의 목록에 없어, 그 앱에서는 이름 없이 페이드처럼 보입니다.',
    'importWarning.xdtsTermToeiHasByStrength':
        '{name}: "{term}" 는 도에이 디지털 타임시트에 세기(약 · 중 · 강)로만 있어, 세기를 고르지 않은 것은 그 앱에서 이름 없이 페이드처럼 보입니다.',
    'importWarning.psdBlend': '{name}: 블렌드 모드 "{mode}" 에 해당하는 것이 없습니다 — 보통으로 설정했습니다.',
    'importWarning.folderNoCutNumber': '폴더 이름에서 컷 번호를 찾지 못했습니다.',
    'importWarning.tvpMuted': '{file}: 트랙이 뮤트 상태였습니다 — 소리는 그대로 연결합니다.',
    'importWarning.tvpBlend': '{name}: 블렌딩 모드 "{mode}" 에 해당하는 것이 Anicel 에 없습니다 — 보통으로 가져왔습니다.',
    'importWarning.tvppHoldNoDrawing': '{name}: {frame}프레임의 홀드가 이어받을 그림이 없습니다.',
    'importWarning.tvppChunkBroken': '클립 {n}: @{at} 에서 청크 열이 끊겼습니다 — 이후 데이터는 버립니다.',
    'importWarning.clipRead': '파일의 일부를 따라가지 못했습니다: {detail}',
    'importWarning.clipLightTable': '라이트 테이블의 참조 그림 {count}장은 가져오지 않았습니다.',
    'importWarning.clipFps': '타임라인마다 프레임 레이트가 다릅니다 — 프로젝트는 첫 타임라인의 {fps} fps 로 했습니다.',
    'importWarning.clipUnplaced': '{name}: 어느 타임라인에도 놓이지 않은 셀 {count}장은 가져오지 않았습니다.',
    'importWarning.clipNoSuchCel': '{name}: 폴더에 없는 셀을 가리키는 키가 {count}개 있습니다.',
    'importWarning.clipCelLayers': '{name}: 셀 안의 레이어는 다른 셀과 이름이 같으면 이름으로, 아니면 위에서 몇 번째인가로 행에 나눴습니다 — 각자의 이름과 폴더는 남지 않습니다.',
    'importWarning.clipSpread': '{name}: 셀 {count}장에서 폴더의 불투명도나 합성 모드를 안의 레이어마다 나눠 줬습니다 — 레이어가 겹치는 자리는 다르게 보일 수 있습니다.',
    'importWarning.clipLineOrder': '{name}: 셀 {count}장에서 두 레이어의 순서가 CLIP STUDIO와 반대가 됐습니다 — 레이어가 겹치는 자리는 다르게 보일 수 있습니다.',
    'importWarning.clipVector':
        '{name}: 벡터 레이어 — 둥근 펜으로 그렸습니다. 브러시의 모양과 질감은 옮기지 못했습니다.',
    'importWarning.clipVectorUnread':
        '{name}: 읽지 못하는 종류의 벡터 선 {count}개 — 그리지 않았습니다.',
    'importWarning.clipSound': '{name}: 소리 레이어는 가져오지 않았습니다.',
    'importWarning.clipSoundMissing':
        '{name}: 그 소리가 파일에 들어 있지 않습니다 — 재생하지 않습니다.',
    'importWarning.clipSoundSpeed':
        '{name}: CLIP STUDIO 에서는 다른 속도로 재생됩니다 — 여기서는 제 속도로 재생합니다.',
    'importWarning.clipSoundVolume':
        '{name}: 클립 안에서 음량이 바뀝니다 — 클립이 시작할 때의 음량으로 맞췄습니다.',
    'importWarning.clipCurve':
        '{name}: 읽지 못하는 보간의 키가 있습니다 — 그 사이는 곧게 움직입니다.',
    'importWarning.unsupportedLayerKind':
        '{name}: 이 레이어 종류는 지원되지 않습니다.',
    'importWarning.clipBlend': '{name}: 합성 모드 {mode} 에 해당하는 것이 없습니다 — 보통으로 설정했습니다.',
    'importWarning.clipNotColour': '{name}: 그레이 · 모노크롬 레이어 — 그리지 않았습니다.',
    'importWarning.clipTransform': '{name}: 그림의 크기 · 회전은 적용하지 않았습니다.',
    'importWarning.clipTextUnread': '{name}: 설정을 읽지 못한 글 — 가져오지 않았습니다.',
    'importWarning.clipTextAlign':
        '{name}: 이 앱이 짤 수 없는 정렬의 줄 — CLIP STUDIO가 그린 그대로 보이고, 고치면 한 가지 정렬로 다시 짜입니다.',
    'importWarning.clipTextSpacing':
        '{name}: 고르지 않은 줄 간격 — CLIP STUDIO가 그린 그대로 보이고, 고치면 고른 줄 간격으로 다시 짜입니다.',
    'importWarning.clipTextDistorted':
        '{name}: 비스듬히 일그러진 글 — CLIP STUDIO가 그린 그대로 보이고, 고치면 반듯하게 다시 짜입니다.',
    'importWarning.clipTextSetHere':
        '{name}: 이 앱이 짠 글 — CLIP STUDIO가 그린 그림이 파일에 없거나 읽지 못했습니다.',
    'importWarning.brushPackUnreadable': '이 파일은 Anicel 브러시 파일로 읽을 수 없습니다.',
    'importWarning.brushPackNotOurs': '이 파일은 Anicel 브러시 파일이 아닙니다.',
    'importWarning.brushPackNewer':
        '이 브러시 파일은 더 새 버전의 Anicel 에서 썼습니다(형식 {version}). '
        '이 빌드는 {readable} 까지 읽습니다.',
    'importWarning.brushPackEmpty': '이 브러시 파일에는 브러시가 없습니다.',
    'importWarning.brushPackDamaged': '이 브러시 파일은 손상되어 읽지 못했습니다.',
    'importWarning.abrTooShort': 'ABR 파일이라기엔 너무 짧습니다.',
    'importWarning.abrOldVersion':
        'ABR 버전 {version}(Photoshop 6 시절)은 아직 지원하지 않습니다. '
        '새 Photoshop 으로 브러시를 다시 저장해 주세요.',
    'importWarning.abrUnknownVersion': '지원하지 않는 ABR 파일입니다(버전 {version}).',
    'importWarning.abrCorruptSection': 'ABR 구역의 길이가 손상되었습니다.',
    'importWarning.abrNoBrushes': 'ABR 파일에서 브러시를 찾지 못했습니다.',
    'importWarning.sutUnreadable':
        '이 파일은 읽을 수 있는 CLIP STUDIO 브러시가 아닙니다({error}).',
    'importWarning.sutNoBrushData': '이 파일에서 CLIP STUDIO 브러시 데이터를 찾지 못했습니다.',
    'importWarning.brushNothingImportable': '파일에 가져올 수 있는 브러시가 없습니다.',
    'importWarning.tvpxNoPanel': '이 파일에서 TVPaint 커스텀 패널을 찾지 못했습니다.',
    'fileType.anicel': 'Anicel 프로젝트',
    'fileType.wav': 'WAV 오디오',
    'fileType.anibrush': 'Anicel 브러시',
    'fileType.anipreset': 'Anicel 프리셋',
    'fileType.anisettings': 'Anicel 설정',
    'exclusionReason.processSubfolder': '공정 하위 폴더(보관)',
    'exclusionReason.unrecognized': '알 수 없는 이름',
    'exclusionReason.excludedName': '제외 이름',
    'exclusionReason.memoText': '메모 텍스트',
    'exclusionReason.insertionLettersOff': '중간 삽입 문자 꺼짐',
    'exFrameCount': '{n}프레임',
    'exFrameCountOne': '{n}프레임',
    'exPageCount': '{n}페이지',
    'exPageCountOne': '{n}페이지',
    'exFileCount': '파일 {n}개',
    'exFileCountOne': '파일 {n}개',
    'exJobCount': '작업 {n}개',
    'exJobCountOne': '작업 {n}개',
    'exContePageCount': '콘티 {n}페이지',
    'exContePageCountOne': '콘티 {n}페이지',
    'exCancelledAfterTemplate': '{count} 내보낸 뒤 취소했습니다.',
    'exCancelledVideoTemplate': '{count} 내보낸 뒤 취소했습니다(중간까지의 영상은 남겼습니다).',
    'exCancelled': '내보내기를 취소했습니다.',
    'exDoneTemplate': '{count} 내보냈습니다.',
    'exDoneSkippedTemplate': '{count} 내보냈습니다(빈 것 {skipped}개는 건너뜀).',
    'exDoneFileTemplate': '{name} 내보냈습니다.',
    'exDoneVideoTemplate': '영상을 내보냈습니다({count}).',
    'exDoneConteDocumentTemplate': '{name} 내보냈습니다({count}).',
    'exNothingInFrame': '내보낼 것이 없습니다(빈 프레임).',
    'exFailedTemplate': '내보내기 실패: {error}',
    'exQueueRestTemplate': '대기열: {count} 완료{failed}{rest}.',
    'exQueueFailedTemplate': ', {n}개 실패',
    'exQueueRestKept': ', 나머지는 남겨 둠',
    'exFileLabel': '파일',
    'exOrderAsksFirst': '위치를 지정하고 출력합니다',
    'exOrderAsksAfter': '출력한 후 위치를 지정합니다',
    'exOrderAsksFirstOffDrive': '위치를 지정하고 출력합니다 · 구글 드라이브로는 출력할 수 없습니다',
    'exSeMuxedTemplate': 'SE 먹싱 · {codec}',
    'exVectorPdf': '벡터 PDF',
    'exFxOn': 'FX 켬',
    'exFxOff': 'FX 끔',
    'exFxBasic': 'FX 기본만',
    'exFxBasicOnly': '기본만 켬',
    'exTabSequence': '시퀀스',
    'exSizeCamera': '카메라',
    'exSizeCanvas': '캔버스',
    'exPageImage': '페이지 이미지',
    'exSaveCurrent': '+ 현재 설정 저장',
    'exRenderQueue': '렌더 대기열',
    'exRenderAll': '모두 렌더',
    'exJobQueued': '대기 중',
    'exJobDone': '완료',
    'exJobFailed': '실패',
    'exJobCancelled': '취소됨',
    'exJobTemplate': '작업 {id} · {tab}',
    'exIncludeAll': '전부',
    'exCutsIncludedTemplate': '{n} / {total} 컷',
    'exNeedsFfmpeg': '이 컴퓨터의 PATH에 FFmpeg가 필요합니다.',
    'exCheckingEncoders': '이 컴퓨터의 인코더를 확인하는 중…',
    'exNotInThisBuild': '이 빌드에서는 아직 쓸 수 없습니다.',
    'exBitrateAuto': '자동',
    'exGifPalette': '색 감소',
    'exGifColors': '색 수',
    'exGifDither': '디더링',
    'exGifLoop': '반복',
    'exGifOctree': '옥트리',
    'exGifNeural': '뉴럴',
    'exGifBlackWhite': '흑백',
    'exGifForever': '무한',
    'exGifPlays': '{n}회',
    'exGifPlaysOne': '{n}회',
    'exCanvasTemplate': '캔버스 {size}',
    'exCanvasPerCut': '캔버스(컷마다)',
    'imImport': '임포트',
    'imKeepSuffix': '접미사 기억',
    'imKeepSuffixOfTemplate': '접미사 「{letters}」 기억',
    'imSuffixIsTemplate': '접미사 「{letters}」 = {correction}',
    'imSelectAll': '모두 선택',
    'imFile': '파일',
    'imInto': '넣을 곳',
    'imFit': '맞춤',
    'imModified': '수정일',
    'imSize': '크기',
    'imResolution': '해상도',
    'imExcluded': '제외',
    'imPlaceTitleTemplate': '배치 — {name}',
    'imModeKeep': '품기',
    'imModeReference': '참조',
    'imBake': '래스터라이즈',
    'imOptions': '옵션',
    'imBundle': '묶음',
    'imEmptyBundle': '빈 묶음',
    'imBundleCountTemplate': '묶음 {n}',
    'imBundleRows': '{n}줄',
    'imBundleRowsOne': '{n}줄',
    'imBundleNumber': '번호',
    'imLetOutOfBundle': '묶음 풀기',
    'imIntoThatCutTemplate': '있는 컷 {name}에',
    'imIntoOneOfThoseCutsTemplate': '{count}개 중 {place}번째 컷 {name}에',
    'imIntoNewCutTemplate': '새 컷 {name}',
    'imIntoCutsNewFolder': '현재 컷의 새 폴더',
    'imIntoMediaNewFolder': '미디어의 새 폴더',
    'imFolderHasNoFileTemplate': '{name}: 이 폴더 바로 안에 파일이 없습니다.',
    'imPictureAndSound': '그림 + 소리',
    'imPictureOnly': '그림만',
    'imSoundOnly': '소리만',
    'imRunSpanTemplate': '{first}–{last} ({n}장)',
    'imRateTitleTemplate': '동영상 {movie} · 프로젝트 {project}',
    'imRateBody': '동영상과 프로젝트의 속도가 조금 다릅니다. 무엇에 맞출까요?',
    'imRateKeepTemplate': '{project} 그대로',
    'imRateKeepTipTemplate':
        '그림과 소리는 서로 맞고, 영상의 프레임과는 약 {seconds}초마다 1프레임씩 어긋납니다.',
    'imRateFitMovieTemplate': '영상을 {project} 에 맞춤',
    'imRateFitSoundTemplate': '소리를 {project} 에 맞춤',
    'imRateFitTipPictureAndSound':
        '영상의 그림과 소리를 프로젝트의 속도(0.1% 차이)로 다시 써서 품습니다. 영상의 프레임과 하나씩 맞습니다.',
    'imRateFitTipPicture':
        '영상의 그림을 프로젝트의 속도(0.1% 차이)로 다시 써서 품습니다. 영상의 프레임과 하나씩 맞습니다.',
    'imRateFitTipSound':
        '영상의 소리를 프로젝트의 속도(0.1% 차이)로 다시 써서 품습니다. 영상의 프레임과 하나씩 맞습니다.',
    'imRateTakeTemplate': '프로젝트를 {movie} 로 맞춤',
    'imRateTakeTipTemplate': '프로젝트를 {movie} 로 바꿉니다. 소리는 타이밍을 유지합니다.',
    'commonOn': '켬',
    'commonOff': '끔',
    'imFitOriginal': '원본 크기',
    'imFitContain': '비율 유지 늘림',
    'imFitStretch': '비율 무시 늘림',
    'imIntoNewLayer': '새 레이어',
    'imIntoSeRow': 'SE 행',
    'imIntoBlankCels': '빈 셀',
    'imIntoRowCellTemplate': '{row} · {frame}번 칸',
    'imIntoNewCut': '새 컷',
    'imIntoNewProject': '새 프로젝트',
    'imPsdMerge': '레이어 합치기',
    'imPsdExpand': '레이어 보존',
    'imNoSource': '고른 소스가 없습니다',
    'imOnlyPicked': '선택한 파일만',
    'imWithTheirRuns': '연번도 함께',
    'imAddFiles': '파일 추가',
    'imAddFolder': '폴더 추가',
    'imFileCountTemplate': '파일 {n}개',
    'imStatusImporting': '임포트하는 중…',
    'imStatusNothing': '임포트된 것이 없습니다.',
    'imStepRecoding': '잘라 낸 동영상을 다시 인코딩하는 중…',
    'imStepWritingSpan': '잘라 낸 구간을 파일로 쓰는 중…',
    'imStepReading': '파일을 읽는 중…',
    'imStepCarrying': '파일을 프로젝트에 품는 중…',
    'imStepRasterizing': '셀로 래스터라이즈하는 중…',
    'imUnreadableTemplate': '{name}: 파일을 읽지 못했습니다.',
    'imLacksPictureTemplate': '{name}: 이 파일에는 {number}번째 그림이 없습니다.',
    'imPagesFailedTemplate': '{name}: {n}쪽을 그리지 못했습니다 — 그 셀은 비어 있습니다.',
    'imFramesFailedTemplate':
        '{name}: {n}프레임을 디코드하지 못했습니다 — 그 셀은 비어 있습니다.',
    'imNoPdfRendererTemplate': '{name}: 이 빌드에는 PDF 렌더러가 없습니다.',
    'imCouldNotImportTemplate': '{name}: 임포트하지 못했습니다.',
    'imPsdNoLayersTemplate': '{name}: 펼칠 레이어가 없습니다 — 합치기로 가져오세요.',
    'imKeepExplain': '프로젝트 파일이 압축해서 품습니다. 원본은 그대로 둡니다.',
    'imReferenceExplain': '파일은 그 자리에 두고 프로젝트가 가리킵니다.',
    'imLinkNeedsAPath': '폴더 경로 없이 사본으로 들어온 파일이라 참조할 수 없습니다 — 기기 저장소에서 고르세요.',
    'mpFileMissing': '파일이 없습니다 — 다시 연결하세요',
    'mpInUseOnTimeline': '타임라인에서 쓰는 중',
    'mpNameEmpty': '미디어 이름을 비울 수 없습니다.',
    'exCameraTemplate': '카메라 {size}',
    'toolBrush': '브러시',
    'toolEraser': '지우개',
    'toolEyedropper': '스포이트',
    'toolFill': '채우기',
    'toolText': '텍스트',
    'toolShape': '도형',
    'textToolSelectedText': '선택된 텍스트',
    'textToolDeleteText': '텍스트 삭제',
    'textToolLetters': '글자',
    'textToolBox': '상자',
    'textToolFont': '글꼴',
    'textToolSize': '크기',
    'textToolTracking': '자간',
    'textToolBold': '굵게',
    'textToolItalic': '기울임',
    'textToolUnderline': '밑줄',
    'textToolStrikethrough': '취소선',
    'textToolColor': '색',
    'textToolOutline': '윤곽선',
    'textToolOutlineWidth': '윤곽선 굵기',
    'textToolAlign': '정렬',
    'textToolAlignLeft': '왼쪽',
    'textToolAlignCenter': '가운데',
    'textToolAlignRight': '오른쪽',
    'textToolCentreAcross': '가로 가운데',
    'textToolCentreDown': '세로 가운데',
    'textToolBoxWidth': '상자 폭',
    'textToolWidthAuto': '자동',
    'textToolWidthFixed': '고정',
    'textToolLineHeight': '줄 간격',
    'textToolLetterWidth': '장평',
    'textToolSkew': '기울임',
    'textToolBackground': '배경',
    'textToolIntoDrawing': '래스터라이즈',
    'textToolWriting': '쓰기 방향',
    'textToolWritingLines': '가로',
    'textToolWritingColumns': '세로',
    'textToolAlignTop': '위',
    'textToolAlignBottom': '아래',
    'textToolFontImport': '글꼴 파일 가져오기',
    'textToolFontDelete': '글꼴 삭제',
    'textToolFontsOfProject': '이 프로젝트의 글꼴',
    'textToolFontsOfDevice': '이 기기의 글꼴',
    'textToolFontTakeOut': '프로젝트에서 빼기',
    'textToolFontStaysOnThisDevice':
        '이 글꼴은 편집하는 문서에 넣도록 허용되지 않아서 다른 기기에서 열면 바뀝니다.',
    'textToolFontNotOnThisDevice': '이 기기에 없는 글꼴이라 다른 글꼴로 보입니다.',
    'textToolFontUnreadable': '글꼴 파일로 읽을 수 없습니다.',
    'textToolFontIsTheApps': '앱에 이미 들어 있는 글꼴입니다.',
    'textToolFontNotKept': '글꼴을 저장하지 못했습니다.',
    'toolSelect': '선택',
    'toolTransform': '변형',
    'toolShapeFill': '도형 채우기',
    'toolCutNothingHeld': '아직 든 것이 없습니다',
    'toolCutHoldingTemplate': '{size} px 를 들고 있습니다',
    'toolLibraryEmpty': '표시할 것이 없습니다',
    'toolCutPasteAtOrigin': '원래 위치에 붙여넣기',
    'toolCutRegisterTip': '팁으로 등록',
    'toolCutDeletesSource': '원본 삭제',
    'toolCutRun': '실행',
    'toolReadSource': '참조',
    'toolReadsEveryVisibleLayer': '보이는 레이어 전부',
    'brushSettingsTitle': '브러시 설정',
    'toolShapeRect': '사각형',
    'toolShapeEllipse': '타원',
    'toolShapeRegularPolygon': '정다각형',
    'toolShapeLasso': '올가미',
    'toolShapePolygon': '다각형',
    'toolShapeLine': '직선',
    'toolShapeSelectTemplate': '{shape} 선택',
    'toolShapeCutTemplate': '{shape} 잘라내기',
    'toolShapeFillTemplate': '{shape} 채우기',
    'toolShapeDrawTemplate': '{shape} 그리기',
    'shapeToolDraws': '그리기',
    'shapeToolStroke': '선',
    'shapeToolFill': '채움',
    'shapeToolStrokeAndFill': '선과 채움',
    'shapeToolType': '타입',
    'shapeToolTypePlain': '일반',
    'shapeToolLineJoin': '선 이음',
    'shapeToolCornersSharp': '각지게',
    'shapeToolCornersRound': '둥글게',
    'shapeToolRatioLock': '비율 고정',
    'shapeToolFromCenter': '중심에서',
    'shapeToolTurnsAfter': '확정 후 각도 조정',
    'shapeToolAngleSnap': '각도 스냅',
    'shapeToolSnapAngle': '각도',
    'shapeToolRoundness': '둥글기',
    'shapeToolRoundnessBy': '지정 방식',
    'shapeToolRoundnessRatio': '비율',
    'shapeToolRoundnessLength': '길이',
    'shapeToolArrowheads': '화살촉',
    'shapeToolArrowheadsNone': '없음',
    'shapeToolArrowheadsStart': '시작',
    'shapeToolArrowheadsEnd': '끝',
    'shapeToolArrowheadsBoth': '양쪽',
    'shapeToolArrowheadSize': '촉 크기',
    'toolShapePolygonCorners': '꼭짓점 수',
    'brBrushesTitle': '브러시',
    'brGroupNameField': '그룹 이름',
    'commonCreate': '만들기',
    'brRenameBrush': '브러시 이름 변경',
    'brBrushNameField': '브러시 이름',
    'brGroupNameEmpty': '그룹 이름은 비워 둘 수 없습니다.',
    'brBrushNameEmpty': '브러시 이름은 비워 둘 수 없습니다.',
    'brResetLibraryBody': '라이브러리 전체 — 모든 그룹, 가져온 팩, 저장한 브러시 — 를 기본 브러시로 바꿀까요?',
    'brSize': '크기',
    'brOpacity': '불투명도',
    'brFlow': '흐름',
    'brMixing': '혼색',
    'brMixingMethod': '방식',
    'brMixingMix': '섞기',
    'brMixingBlur': '흐리기',
    'brPaintAmount': '물감량',
    'brPaintDensity': '물감 농도',
    'brColorStretch': '색 늘이기',
    'brHardness': '경도',
    'stepUp': '한 걸음 올리기',
    'stepDown': '한 걸음 내리기',
    'stepsFollowToolSizesTemplate': '{panel} 패널에 있는 크기 순서를 따릅니다.',
    'brEdgeNone': '없음',
    'brSpacing': '간격',
    'brAngle': '각도',
    'brRoundness': '원형률',
    'brScale': '배율',
    'brScatter': '살포',
    'brScatterCount': '개수',
    'brScatterBothAxes': '양축',
    'brTipRotation': '방향',
    'brRotationFixed': '없음',
    'brRotationDirection': '선 방향',
    'brRotationPenTilt': '펜 방향',
    'brRotationPenTwist': '펜 축 회전',
    'brTipOrder': '반복 방법',
    'brTipOrderRepeat': '반복',
    'brTipOrderPingPong': '왕복',
    'brTipOrderHoldLast': '반복 안 함',
    'brTipOrderRandom': '랜덤',
    'brTipOrderOneLap': '한 바퀴만',
    'brTipOrderShuffledLap': '랜덤 한 바퀴',
    'brTipOrderLean': '펜 기울기',
    'brTipsPerTurn': '차례당 팁 수',
    'brBrushTip': '브러시 끝',
    'brTipNone': '없음',
    'brDualTip': '듀얼 끝',
    'brTexture': '질감',
    'brTextureDensity': '농도',
    'brTextureInvert': '농도 반전',
    'brTextureBrightness': '밝기',
    'brTextureContrast': '대비',
    'brAddTipImage': '이미지에서 끝 추가',
    'brRenameTip': '끝 이름 변경',
    'brDeleteTip': '끝 삭제',
    'brDeleteTipBodyTemplate': '「{name}」 끝을 라이브러리에서 삭제합니다.',
    'brStabilizer': '손떨림 보정',
    'brStabilizerOn': '손떨림 보정 적용',
    'brStabilizerBySpeed': '속도에 따라',
    'brBySpeedSlow': '느릴 때',
    'brBySpeedFast': '빠를 때',
    'brPostCorrection': '후보정',
    'brPostBySpeed': '속도로 조정',
    'brPostByViewScale': '배율로 조정',
    'brPostBezier': '베지어 곡선',
    'brInLength': '시작',
    'brOutLength': '끝',
    'brInOutSize': '크기 최소',
    'brInOutFlow': '흐름 최소',
    'brSharpenCorners': '각 날카롭게',
    'brGroupInk': '잉크',
    'brGroupTip': '브러시 끝',
    'brGroupMixing': '혼색',
    'brGroupScattering': '살포',
    'brGroupDual': '듀얼 브러시',
    'brGroupTexture': '질감',
    'brGroupCorrection': '보정',
    'brGroupInAndOut': '시작과 끝',
    'brDetailTitle': '브러시 상세',
    'brResetHeldBrush': '브러시를 초기 설정으로 초기화',
    'brShowInPanel': '패널에 보이기',
    'brHideFromPanel': '패널에서 숨기기',
    'shortcutAction.frame-auto-create': '프레임 자동 생성',
    'brBlend': '합성',
    'brBlendMode': '브러시 합성 모드',
    'toolBlend': '합성 모드',
    'brDualBlend': '듀얼 합성',
    'brTextureMode': '텍스처 합성',
    'brTextureModeCompare': '비교',
    'brTextureModeOutline': '윤곽',
    'brTextureModeHeight': '높이',
    'brTextureModeGentleHeight': '높이 (완만)',
    'brTextureModeLinearHeight': '선형 높이',
    'brTextureModeOfPhotoshopTemplate': '{name} (포토샵)',
    'brEditGroup': '그룹 편집',
    'brFolderIcon': '폴더 아이콘',
    'brFolderName': '폴더 이름',
    'brFeather': '페더',
    'brTolerance': '허용치',
    'brGapClose': '틈 메우기',
    'brGrowShrink': '확장 / 축소',
    'brAntiAlias': '안티앨리어스',
    'selNudgeUp': '위로 밀기',
    'selNudgeDown': '아래로 밀기',
    'selNudgeLeft': '왼쪽으로 밀기',
    'selNudgeRight': '오른쪽으로 밀기',
    'brFillBeyondCanvas': '캔버스 밖도 채우기',
    'brFillContinuous': '연속 채우기',
    'brFillGradient': '그라데이션',
    'brGradientColors': '색',
    'brGradientToSub': '메인 → 서브',
    'brGradientToClear': '메인 → 투명',
    'brGradientReverse': '반전',
    'brGradientShape': '모양',
    'brGradientLinear': '직선',
    'brGradientRadial': '원형',
    'brName': '이름',
    'brDisplay': '표시',
    'brTipIcon': '팁 아이콘',
    'brStrokePreview': '스트로크 미리보기',
    'brNewGroup': '새 그룹',
    'brNewGroupName': '새 그룹',
    'brNewPresetName': '프리셋 {n}',
    'builtinBrush.builtin-basic-group': '기본',
    'builtinBrush.builtin-pencil-group': '연필',
    'builtinBrush.builtin-ink-group': '펜',
    'builtinBrush.builtin-dry-media-group': '건식 재료',
    'builtinBrush.builtin-watercolor-group': '수채',
    'builtinBrush.builtin-paint-group': '유화',
    'builtinBrush.builtin-airbrush-group': '에어브러시',
    'builtinBrush.builtin-blend-group': '색 혼합',
    'builtinBrush.builtin-texture-group': '텍스처',
    'builtinBrush.builtin-decoration-group': '데코레이션',
    'builtinBrush.builtin-pencil': 'HB 연필',
    'builtinBrush.builtin-soft-pencil': '2B 연필',
    'builtinBrush.builtin-mechanical-pencil': '샤프',
    'builtinBrush.builtin-hard-pencil': '2H 연필',
    'builtinBrush.builtin-dark-pencil': '4B 연필',
    'builtinBrush.builtin-colored-pencil': '색연필',
    'builtinBrush.builtin-colored-mechanical-pencil': '색연필 샤프',
    'builtinBrush.builtin-hard-hb': '딱딱한 HB',
    // 유저 F-433 (2026-10-21): 「눕혀쓰는연필은 이름 기니 눕힌 연필로」.
    'builtinBrush.builtin-shading-pencil': '눕힌 연필',
    'builtinBrush.builtin-rough-edge': '거친 연필',
    'builtinBrush.builtin-ink-pen': '하드 라운드',
    'builtinBrush.builtin-g-pen': 'G펜',
    'builtinBrush.builtin-maru-pen': '둥근 펜',
    'builtinBrush.builtin-brush-pen': '붓펜',
    'builtinBrush.builtin-calligraphy': '캘리그래피',
    'builtinBrush.builtin-marker': '마커',
    'builtinBrush.builtin-kabura-pen': '카부라 펜',
    'builtinBrush.builtin-technical-pen': '밀리 펜',
    'builtinBrush.builtin-dry-ink': '마른 잉크',
    'builtinBrush.builtin-mechanical-pen': '샤프펜',
    'builtinBrush.builtin-chalk-preset': '초크',
    'builtinBrush.builtin-charcoal': '목탄',
    'builtinBrush.builtin-pastel': '파스텔',
    'builtinBrush.builtin-crayon': '크레용',
    'builtinBrush.builtin-graphite-stick': '흑연 스틱',
    'builtinBrush.builtin-watercolor': '수채',
    'builtinBrush.builtin-analog-watercolor': '아날로그 수채',
    'builtinBrush.builtin-wet-watercolor': '번지는 수채',
    'builtinBrush.builtin-dense-watercolor': '진한 수채',
    'builtinBrush.builtin-flat-wash': '평칠',
    'builtinBrush.builtin-flat-bristle': '납작붓',
    'builtinBrush.builtin-gouache': '과슈',
    'builtinBrush.builtin-oil-brush': '유화 붓',
    'builtinBrush.builtin-palette-knife': '팔레트 나이프',
    'builtinBrush.builtin-dry-brush': '드라이 브러시',
    'builtinBrush.builtin-airbrush': '에어브러시',
    'builtinBrush.builtin-soft-brush': '소프트 라운드',
    'builtinBrush.builtin-grit-spray': '거친 스프레이',
    'builtinBrush.builtin-blender': '색 혼합',
    'builtinBrush.builtin-water-blend': '물 번짐',
    'builtinBrush.builtin-blending-stump': '찰필',
    'builtinBrush.builtin-blur': '흐리기',
    'builtinBrush.builtin-splatter-preset': '흩뿌리기',
    'builtinBrush.builtin-stipple': '점묘',
    'builtinBrush.builtin-sponge': '스펀지',
    'builtinBrush.builtin-cloud': '구름',
    'builtinBrush.builtin-concrete': '콘크리트',
    'builtinBrush.builtin-grass': '풀',
    'builtinBrush.builtin-sparkle': '반짝이',
    'builtinBrush.builtin-snow': '눈',
    'builtinBrush.builtin-bubble': '거품',
    'builtinBrush.builtin-leaves': '나뭇잎',
    'builtinTip.builtin-chalk': '초크',
    'builtinTip.builtin-splatter': '흩뿌리기',
    'builtinTip.builtin-grain': '입자',
    'builtinTip.builtin-bristle': '붓털',
    'builtinTip.builtin-sponge': '스펀지',
    'builtinTip.builtin-wet-blot': '번짐',
    'builtinTip.builtin-star': '별',
    'builtinTip.builtin-flake': '눈송이',
    'builtinTip.builtin-ring': '고리',
    'builtinTip.builtin-leaf': '잎',
    'builtinTip.builtin-grass-clump': '풀포기',
    'builtinTip.builtin-paper-grain': '종이 결',
    'builtinTip.builtin-canvas-weave': '캔버스 결',
    'builtinTip.builtin-cold-press': '콜드프레스 종이',
    'builtinTip.builtin-pencil-side': '연필심 옆면',
    'builtinTip.builtin-graphite-tooth': '연필 종이결',
    'builtinTip.builtin-colored-pencil-grain': '색연필 결',
    'builtinTip.builtin-pencil-face-0-0': '연필심 1-1',
    'builtinTip.builtin-pencil-face-0-1': '연필심 1-2',
    'builtinTip.builtin-pencil-face-0-2': '연필심 1-3',
    'builtinTip.builtin-pencil-face-1-0': '연필심 2-1',
    'builtinTip.builtin-pencil-face-1-1': '연필심 2-2',
    'builtinTip.builtin-pencil-face-1-2': '연필심 2-3',
    'builtinTip.builtin-pencil-face-2-0': '연필심 3-1',
    'builtinTip.builtin-pencil-face-2-1': '연필심 3-2',
    'builtinTip.builtin-pencil-face-2-2': '연필심 3-3',
    'builtinTip.builtin-pencil-face-3-0': '연필심 4-1',
    'builtinTip.builtin-pencil-face-3-1': '연필심 4-2',
    'builtinTip.builtin-pencil-face-3-2': '연필심 4-3',
    'builtinTip.builtin-pencil-face-4-0': '연필심 5-1',
    'builtinTip.builtin-pencil-face-4-1': '연필심 5-2',
    'builtinTip.builtin-pencil-face-4-2': '연필심 5-3',
    'builtinTip.builtin-pencil-face-5-0': '연필심 6-1',
    'builtinTip.builtin-pencil-face-5-1': '연필심 6-2',
    'builtinTip.builtin-pencil-face-5-2': '연필심 6-3',
    'builtinTip.builtin-pencil-crumb-0': '연필 알갱이 1',
    'builtinTip.builtin-pencil-crumb-1': '연필 알갱이 2',
    'builtinTip.builtin-pencil-crumb-2': '연필 알갱이 3',
    'builtinTip.builtin-hard-lead-0': '딱딱한 심 1',
    'builtinTip.builtin-hard-lead-1': '딱딱한 심 2',
    'builtinTip.builtin-hard-lead-2': '딱딱한 심 3',
    'builtinTip.builtin-hard-lead-3': '딱딱한 심 4',
    'builtinTip.builtin-hard-lead-4': '딱딱한 심 5',
    'builtinTip.builtin-hard-lead-5': '딱딱한 심 6',
    'builtinTip.builtin-hard-lead-6': '딱딱한 심 7',
    'builtinTip.builtin-hard-lead-7': '딱딱한 심 8',
    'builtinTip.builtin-hard-lead-8': '딱딱한 심 9',
    'builtinTip.builtin-hard-lead-9': '딱딱한 심 10',
    'builtinTip.builtin-hard-lead-10': '딱딱한 심 11',
    'builtinTip.builtin-hard-lead-11': '딱딱한 심 12',
    'builtinTip.builtin-hard-lead-12': '딱딱한 심 13',
    'builtinTip.builtin-hard-lead-13': '딱딱한 심 14',
    'builtinTip.builtin-hard-lead-14': '딱딱한 심 15',
    'brRenameGroup': '그룹 이름 변경',
    'brDeleteGroup': '그룹 삭제',
    'brDeleteEmptyGroupTemplate': '「{name}」 빈 그룹을 삭제할까요?',
    'brDeleteGroupTemplateOne': '「{name}」 그룹과 안의 브러시 1개를 삭제할까요?',
    'brDeleteGroupTemplate': '「{name}」 그룹과 안의 브러시 {n}개를 삭제할까요?',
    'brRenameSelected': '선택한 브러시 이름 변경',
    'brDeleteSelected': '선택한 브러시 삭제',
    'brSaveAsPreset': '현재 설정을 프리셋으로 저장',
    'brImportBrushes': '브러시 가져오기 (.abr, .sut, .sutg, .tvpx)',
    'brResetLibrary': '브러시 라이브러리 초기화',
    'brExportSelected': '브러시 내보내기',
    'brExportGroup': '브러시 그룹 내보내기',
    'brExportNothing': '내보낼 브러시가 없습니다.',
    'fileExportPlaceUnchosenTemplate': '저장할 곳을 고르지 못했습니다: {error}',
    'settingsExportedTemplate': '「{name}」 내보냈습니다.',
    'settingsExportNotWrittenTemplate': '파일을 쓰지 못했습니다: {error}',
    'settingsExportAll': '설정 전부 내보내기',
    'settingsAllFileName': 'Anicel 설정',
    'settingsRowFrameCount': '프레임 수 입력 방식',
    'settingsRowWorkspaceLayout': '작업공간 배치',
    'imIntoSettings': '설정',
    'imSettingsGoInPlace': '「설정」에 넣는 항목은 지금 것이 사라집니다.',
    'imSettingsUnreadable': '읽을 수 없음',
    'settingsRowSheetLaying': '타임시트 반영',
    'clipOpenTitle': 'CLIP STUDIO 파일 열기',
    'clipOpenCelLayers': '셀 안의 레이어',
    'clipOpenAsAttachRows': '어태치 행',
    'clipOpenAsInnerLayers': '이너 레이어',
    'commonOpen': '열기',
    'imOntoOpenCut': '현재 컷',
    'imOntoNumberedCut': '번호의 컷',
    'imOntoCutNamedTemplate': '컷 {name}',
    'imOntoLinkedCut': '겸용컷',
    'imOntoLinkedToTemplate': '컷 {name} 겸용',
    'imRowsNotOnSheetLeave': '나머지 레이어 그대로',
    'imRowsNotOnSheetHide': '나머지 레이어 숨기기',
    'imRowsNotOnSheetDelete': '나머지 레이어 지우기',
    'imRowsNotOnSheetHoldPictures': '지우기(그림이 있음)',
    'imCelsOnNoFrameTemplate':
        '{name}: {row}에 같은 번호의 셀이 없어, 타임라인에는 놓지 않고 레이어에만 넣었습니다 — {cels}',
    'imSheetSoundsLostTemplate':
        '{name}: 시트에 맞는 대사가 없어 소리가 빠졌습니다 — {sounds}',
    'imSheetPicturesOffTemplate':
        '{name}: 시트에 맞는 셀이 없는 그림은 타임라인에 놓이지 않고 레이어에만 있습니다 — {rows}',
    'brExportNotWrittenTemplate': '브러시 파일을 쓰지 못했습니다: {error}',
    'brExportedOneTemplate': '브러시 「{name}」 내보냈습니다.',
    'brExportedManyTemplate': '브러시 {count}개를 내보냈습니다.',
    'brExportFallbackName': '브러시',
    'brImportUnreadable': '이 파일은 브러시 파일로 읽을 수 없습니다.',
    'brImportPickFailedTemplate': '파일을 열지 못했습니다: {error}',
    'fontBroughtTemplate': '「{family}」 글꼴을 이 기기에 가져왔습니다.',
    'fxPluginInstallTitle': 'FX 플러그인 설치',
    'fxPluginInstall': '설치',
    'fxPluginInstallBodyTemplate': '{vendor}의 「{name}」 {version}을(를) 설치할까요?',
    'fxPluginReplacesTemplate': '이 기기의 {version} 버전을 대신합니다.',
    'fxPluginUnreadWordsTemplate': '설명의 다음 지정은 읽을 수 없습니다: {words}',
    'fxPluginInstalledTemplate': 'FX 플러그인 「{name}」을(를) 설치했습니다.',
    'fxPluginUnreadableTemplate': '「{file}」은(는) 읽을 수 있는 FX 플러그인이 아닙니다.',
    'fxPluginNeedsAnicelTemplate':
        'FX 플러그인 「{file}」은(는) Anicel {version} 이상이 필요합니다.',
    'fxPluginUnopenedTemplate':
        '「{file}」을(를) 이 기기에서 FX 플러그인으로 열 수 없습니다: {why}',
    'fxPluginsOfDevice': '이 기기의 플러그인',
    'fxPluginDelete': '플러그인 삭제',
    'fxPluginsNotOnDeviceTemplate': '없는 플러그인: {names}',
    'unreadPartsTemplate': '이 버전이 읽지 못해 경고로 남겨 둔 것: {parts}',
    'unreadTrackTemplate': '트랙 「{name}」',
    'unreadLayerTemplate': '레이어 「{name}」',
    'unreadCellsTemplate': '레이어 「{name}」의 칸',
    'unreadEffectTemplate': '이펙트 「{name}」',
    'unreadGuideTemplate': '가이드 「{name}」',
    'brImportedOneTemplate': '「{file}」에서 브러시 1개를 가져왔습니다.',
    'brImportedManyTemplate': '「{file}」에서 브러시 {count}개를 가져왔습니다.',
    'brImportWarningsTemplate': '{summary} (경고가 있는 항목 {count}개)',
    'brTipUnreadable': '그 이미지는 브러시 팁으로 읽을 수 없습니다.',
    'brTipNoShape': '그 이미지에는 팁으로 쓸 보이는 모양이 없습니다.',
    'brTipNotSaved': '그 팁을 저장하지 못했습니다.',
    'brExpand': '펼치기',
    'trFlipHorizontal': '좌우 반전',
    'trFlipVertical': '상하 반전',
    'trPosition': '위치',
    'trScale': '배율',
    'trScaleLink': '배율 연동',
    'trRotation': '회전',
    'trAnchorPoint': '기준점',
    'trMeshColumns': '가로 칸',
    'trMeshRows': '세로 칸',
    'trMesh': '메시',
    'trFinish': '마무리',
    'commonReset': '초기화',
    'viewFitToView': '화면에 맞추기',
    'viewResetView': '줌 초기화 (100%)',
    'panelSettings': '설정',
    'viewRotateLeft': '보기 왼쪽 회전',
    'viewRotateRight': '보기 오른쪽 회전',
    'viewFlipHorizontal': '보기 좌우 반전',
    'viewFlipVertical': '보기 상하 반전',
    'viewStraighten': '기울기 초기화 (0°)',
    'viewZoomDrag': '줌 (드래그)',
    'viewAngleDrag': '보기 각도 (드래그)',
    'valueTypeIn': '직접 입력',
    'viewCanvasColor': '캔버스 색',
    'viewPasteboardColor': '페이스트보드 색',
    'pasteboardTitle': '페이스트보드',
    'pasteboardInUse': '사용',
    'pasteboardNotInUse': '사용 안 함',
    'viewBackdropColor': '배경 색',
    'colorUseCurrent': '현재 색 반영',
    'colorNone': '없음',
    'colorPresent': '있음',
    'tlSections': '섹션',
    'tlAllDisplayedLayers': '표시 중인 모든 레이어',
    'tlShowAll': '모두 표시',
    'tlHideAll': '모두 숨기기',
    'tlSoloKind': '종류 솔로',
    'tlSoloColor': '색 솔로',
    'tlSoloTake': '테이크 솔로',
    'tlSoloClips': '클리핑 솔로',
    'tlSoloMattes': '트랙 매트 솔로',
    'tlSoloFxOnRows': 'FX 켜진 행 솔로',
    'tlSoloSheetOnRows': '시트 켜진 행 솔로',
    'tlApplyAllFx': 'FX 모두 적용',
    'tlBypassAllFx': 'FX 모두 우회',
    'tlAllOnTimesheet': '모두 시트에 올리기',
    'tlAllOffTimesheet': '모두 시트에서 내리기',
    'tlClearMarkFilter': '마크 필터 해제',
    'tlClearTakeFilter': '테이크 솔로 지우기',
    'tlClearAllClips': '클리핑 모두 해제',
    'tlClearAllMattes': '트랙 매트 모두 해제',
    'tlColVisibility': '표시 열',
    'tlColLayerKind': '레이어 종류 열',
    'tlColOnionSkin': '어니언 스킨 열',
    'tlColOpacity': '불투명도 열',
    'tlColBlendMode': '블렌드 모드 열',
    'tlColFx': 'FX 열',
    'tlColMark': '마크 열',
    'tlColTake': '테이크 열',
    'tlColClip': '클리핑 열',
    'tlColMatte': '트랙 매트 열',
    'tlColTimesheet': '타임시트 열',
    'tlShowXSheet': 'X시트로 보기',
    'tlShowTimeline': '타임라인으로 보기',
    'cameraViewOn': '카메라 뷰 (켜짐)',
    'cameraViewOff': '카메라 뷰',
    'tlOpenOnionPanel': '어니언 스킨 패널 열기',
    'tlApplyOnionToDisplayed': '표시 중인 레이어에 어니언 스킨 적용',
    'tlClearOnionOnDisplayed': '표시 중인 레이어의 어니언 스킨 해제',
    'tlOnionOnDisplayedToggle': '표시 중인 레이어의 어니언 스킨 켜기/끄기',
    'tlCollapseAllLayers': '모든 레이어 접기',
    'tlExpandAllLayers': '모든 레이어 펼치기',
    'railLayerBlendMode': '레이어 블렌드 모드',
    'railBlendModeUp': '이전 블렌드 모드',
    'railBlendModeDown': '다음 블렌드 모드',
    'railFolderBlendMode': '폴더 블렌드 모드',
    'tlFxBasisTemplate': '{name} 적용 대상',
    'tlRasterizeFxTemplate': '{name} 래스터라이즈',
    'railHideLayer': '레이어 숨기기',
    'railShowLayer': '레이어 표시',
    'railBypassLayerFx': '레이어 FX 우회',
    'railApplyLayerFx': '레이어 FX 적용',
    'railBypassMixedLayerFx': '레이어 FX 모두 우회 (일부 꺼짐)',
    'railBypassTrackFx': '트랙 FX 우회',
    'railApplyTrackFx': '트랙 FX 적용',
    'railRemoveFromTimesheet': '시트에서 내리기',
    'railAddToTimesheet': '시트에 올리기',
    'railCollapseLanes': '레인 접기',
    'railExpandLanes': '레인 펼치기',
    'railShowRowBig': '행 크게 보기',
    'railShowRowSmall': '행 원래 크기로',
    'railOnionSkinOn': '어니언 스킨 (켜짐)',
    'railOnionSkin': '어니언 스킨',
    'railLaneGraphOn': '그래프 (켜짐)',
    'railLaneGraph': '그래프',
    'railLanePinOn': '모든 그래프에 고정됨',
    'railLanePin': '모든 그래프에 고정',
    'laneGraphValue': '값',
    'laneGraphSpeed': '속도',
    'laneGraphEnlarge': '크게 보기',
    'laneGraphEnlargeOn': '크게 보기 (켜짐)',
    'laneGraphPen': '펜',
    'laneGraphPenOn': '펜 (켜짐)',
    'laneGraphTransformBox': '변형 상자',
    'laneGraphTransformBoxOn': '변형 상자 (켜짐)',
    'laneGraphSnap': '스냅',
    'laneGraphSnapOn': '스냅 (켜짐)',
    'railClipOn': '아래 레이어로 클리핑 (켜짐)',
    'railClip': '아래 레이어로 클리핑',
    'railMatte': '트랙 매트',
    'railMatteByLuminance': '루미넌스로 자르기',
    'railMatteByAlpha': '알파로 자르기',
    'railMatteInverted': '반전',
    'tlLayerMark': '레이어 마크',
    'tlLayerMarkNone': '라벨 없음',
    'tlLayerMarkSource': '소재',
    'tlLayerTake': '테이크',
    'layerProcess.paper': '용지',
    'layerProcess.conte': '콘티',
    'layerProcess.art': '미술',
    'layerProcess.layout': '레이아웃',
    'layerProcess.rough-key': '러프원화',
    'layerProcess.key': '원화',
    'layerProcess.inbetween': '동화',
    'layerProcess.finish': '시아게',
    'layerProcessAbbrev.paper': '용지',
    'layerProcessAbbrev.conte': '콘티',
    'layerProcessAbbrev.art': '미술',
    'layerProcessAbbrev.layout': 'LO',
    'layerProcessAbbrev.rough-key': '러프원',
    'layerProcessAbbrev.key': '원화',
    'layerProcessAbbrev.inbetween': '동화',
    'layerProcessAbbrev.finish': '시아게',
    'layerRevise.direction': '연출',
    'layerRevise.animation-director': '작화감독',
    'layerRevise.chief-animation-director': '총작화감독',
    'layerRevise.director': '감독',
    'layerRevise.chief-director': '총감독',
    'layerRevise.action-animation-director': '액션작화감독',
    'layerRevise.inbetween-check': '동화검사',
    'layerRevise.cell-check': '셀검사',
    'layerReviseAbbrev.direction': '연출',
    'layerReviseAbbrev.animation-director': '작감',
    'layerReviseAbbrev.chief-animation-director': '총작감',
    'layerReviseAbbrev.director': '감독',
    'layerReviseAbbrev.chief-director': '총감독',
    'layerReviseAbbrev.action-animation-director': '액션',
    'layerReviseAbbrev.inbetween-check': '동검',
    'layerReviseAbbrev.cell-check': '셀검',
    'tlLayerTakeNumber': '테이크 {n}',
    'tlRepeat': '반복',
    'tlNumberSpeed': '빠르기',
    'tlNumberStrength': '세기',
    'tlNumberLayers': '겹',
    'tlNumberShare': '몫',
    'tlNumberTime': '시각',
    'tlNumberKeys': '키 수',
    'tlNumberMore': '더하기',
    'tlNumberPlain': '수',
    'tlNumberFrom': '시작',
    'tlNumberTo': '끝',
    'tlNumberFirst': '처음 값',
    'tlNumberLast': '마지막 값',
    'tlNumberLeast': '최소',
    'tlNumberMost': '최대',
    'tlMotionPingPong': '왕복',
    'tlMotionContinue': '이어서',
    'tlMotionWiggle': '흔들기',
    'tlMotionFollow': '따라가기…',
    'tlMotionShowExpression': '식 보기',
    'tlExpression': '식',
    'tlFaultEmpty': '적힌 것이 없습니다.',
    'tlFaultTooLong': '너무 깁니다.',
    'tlFaultTooDeep': '괄호 안의 괄호가 너무 깊습니다.',
    'tlFaultOutOfPlaceTemplate': '「{said}」은(는) 여기에 올 수 없습니다.',
    'tlFaultEndsShort': '끝에 값이 될 것이 빠졌습니다.',
    'tlFaultNotClosedTemplate': '「{said}」이(가) 닫히지 않았습니다.',
    'tlFaultUnknownNameTemplate': '「{said}」이라는 말은 없습니다.',
    'tlFaultNameTakenTemplate': '「{said}」은(는) 이미 있는 이름입니다.',
    'tlFaultWrongCountTemplate': '「{said}」에 넣은 값의 개수가 맞지 않습니다.',
    'tlFaultUnknownRowTemplate': '「{said}」이라는 줄이 없습니다.',
    'tlFaultCircleTemplate': '서로 물립니다: {said}',
    'tlRepeatSelection': '선택 영역 반복',
    'tlNoLayers': '레이어 없음',
    'rasterizeLeftReferences': '참조로 남긴 레이어가 있습니다.',
    'tlLegendLayer': '레이어',
    'tlAllDisplayedOpacity': '표시 중인 레이어 전체 불투명도',
    'tlLinkedWith': '겸용 대상',
    'tlLayerReference': '참조',
    'tlReferenceSourceShort': '원본보다 {n}프레임 깁니다',
    'tlSelectedLayers': '선택한 레이어',
    'tlReferenceSwap': '참조 대상 바꾸기',
    'tlAudioGroup': '오디오',
    'tlSoundVolume': '볼륨',
    'tlNameTagGroup': '이름표',
    'tlBurnInGroup': '번인',
    'tlReferenceGroup': '참조',
    'tlTransformGroup': '변형',
    'tlLaneScale': '비율',
    'tlLaneRotation': '회전',
    'tlLanePosition': '위치',
    'tlLanePositionX': 'X 위치',
    'tlLanePositionY': 'Y 위치',
    'tlLaneTellApart': '차원 분리',
    'tlLaneOpacity': '불투명도',
    'tlLaneAnchorPoint': '기준점',
    'tlBypassLaneTemplate': '{name} 우회',
    'tlApplyLaneTemplate': '{name} 적용',
    'tlRunEdgeNone': '없음',
    'tlRunEdgeHold': '홀드',
    'tlSelectedFrameRange': '선택된 프레임 범위',
    'tlSelectedLaneRange': '선택된 레인 범위',
    'tlSelectedCell': '선택된 칸',
    'tlSelectedPanelRange': '선택된 컷 범위',
    'semLayer': '레이어',
    'semSelectedLayer': '선택된 레이어',
    'semTrack': '트랙',
    'semSelectedTrack': '선택된 트랙',
    'sbVideoTrack': '영상 트랙',
    // 🗣️The row KIND's name is the user's (2026-10-02: 「애니메이션 레이어로
    // 이름바꾸자」). ⛔Not 동화 — that word is the in-between PROCESS
    // (`layerProcess.inbetween`), another axis.
    'tlKindAnimation': '애니메이션',
    'tlKindStoryboard': '콘티',
    'tlKindImage': '이미지',
    'tlKindAdjustment': '조정 레이어',
    'tlKindUnread': '읽지 못한 종류',
    'unreadRowsMakeNoCopy':
        '이 버전이 읽지 못한 레이어가 있는 컷은 새 버전에서만 겸용 · 복사 · '
        '복제할 수 있습니다.',
    'tlKindFolder': '폴더',
    'innerLayerNumberedTemplate': '레이어 {n}',
    'innerLayerAdd': '이너 레이어 추가',
    'innerLayerDelete': '이너 레이어 삭제',
    'innerLayerMergeDown': '아래 이너 레이어와 병합',
    'innerLayerIntoFolder': '폴더에 넣기',
    'innerFolderDissolve': '폴더 풀기',
    'tlKindSe': 'SE',
    'tlKindTransition': '트랜지션',
    'tlKindCamera': '카메라',
    'tlKindSemanticTemplate': '{kind} 레이어',
    'seNameTagShowLineLabel': '대사 표시',
    'seNameTagLineInkLabel': '대사 잉크',
    'seNameTagTrackingLabel': '자간',
    'seNameTagSizeLabel': '크기',
    'seNameTagNameInkLabel': '이름 잉크',
    'burnInInkLabel': '글자 색',
    'seNameTagBoxColorLabel': '박스 색',
    'seNameTagBoldLabel': '굵게',
    'seNameTagItalicLabel': '기울임',
    'seNameTagUnderlineLabel': '밑줄',
    'seNameTagStrikethroughLabel': '취소선',
    'seNameTagPreviewName': '이름',
    'seNameTagPreviewLine': '대사',
    'tlKindInstruction': '디렉션',
    'tlNoriShiro': '여백',
    'shortcutAction.layer-attach-free-above': '위에 프리 어태치 레이어',
    'shortcutAction.layer-attach-free-below': '아래에 프리 어태치 레이어',
    'shortcutAction.layer-attach-synced-above': '위에 싱크 어태치 레이어',
    'shortcutAction.layer-attach-synced-below': '아래에 싱크 어태치 레이어',
    'tlLayerCommands': '레이어 명령',
    'tlFrameCommands': '프레임 명령',
    'tlCut': '컷',
    'tlLayer': '레이어',
    'tlFrame': '프레임',
    'tlEdit': '편집',
    'tlEditCommands': '편집 명령',
    'tlKey': '키',
    'shortcutAction.frame-select-row-span': '행 전체 선택',
    'linkWindowUnlink': '겸용 해제',
    'linkWindowUnlinkLinkedCut': '겸용컷이라 레이어만 해제할 수 없습니다',
    'syncedWith': '동기 대상',
    'linkWindowUnsync': '동기 해제',
    'tlResetGroup': '리셋 (키는 유지)',
    'tlEffects': '이펙트',
    'tlEffectPresets': '프리셋',
    'tlEffectsOfSound': '오디오',
    'tlEffectsOfPicture': '영상',
    'motionPresetsTitle': '움직임 프리셋',
    'tlMotionPresetsOpen': '움직임 프리셋…',
    'motionPresetAdd': '지금 움직임으로 프리셋 추가',
    'motionPresetBroughtTemplate': '「{name}」 움직임 프리셋을 추가했습니다.',
    'presetKindMotion': '움직임',
    'fxPresetsTitle': '이펙트 프리셋',
    'fxPresetAdd': '고른 이펙트로 프리셋 추가',
    'clipboardHoldsNoCopy':
        '클립보드의 글에는 붙여 넣을 것이 없습니다. '
        'Anicel에서 복사한 글이면 끝의 괄호까지 모두 복사해 주세요.',
    'projectHasNoEffectsTemplate': '{name}: 이펙트가 있는 레이어가 없습니다.',
    'keptPresetNameEmpty': '프리셋 이름은 비울 수 없습니다.',
    'keptPresetRename': '프리셋 이름 바꾸기',
    'keptPresetExport': '내보내기…',
    'keptPresetImport': '파일에서 불러오기…',
    'keptPresetDelete': '프리셋 삭제',
    'keptPresetDeleteTemplate': '「{name}」 프리셋을 삭제할까요?',
    'fxPresetBroughtTemplate': '「{name}」 이펙트 프리셋을 추가했습니다.',
    'presetKindPalette': '팔레트',
    'presetKindShortcuts': '단축키',
    'presetKindSheetForm': '회사 용지',
    'presetKindFx': '이펙트',
    'labelWordsTitle': '색 라벨 설정',
    'labelWordsLanguage': '언어',
    'labelWordsStages': '공정',
    'labelWordsCorrections': '수정',
    'labelWordsShortForm': '축약어',
    'labelWordsResetAll': '모두 초기화',
    'labelWordsBrought': '색 라벨 설정을 불러왔습니다.',
    'labelWordsSuffixLettersOnly': '접미사는 영문자 a–z 로 적고, 여럿이면 쉼표로 나눕니다.',
    'labelWordsSuffixTaken': '다른 수정과 같은 접미사입니다.',
    'presetsUnreadTemplate':
        '{name}: 이 버전의 Anicel 에서 읽지 못하는 프리셋이 들어 있습니다.',
    'tlAddEffectTemplate': '{name} 추가',
    'tlDropIntoFolderTemplate': '{name} 안으로',
    'tlDropOutOfFolder': '폴더 밖으로',
    'tlDropAttachSyncedTemplate': '{name}에 어태치 (싱크)',
    'tlDropAttachFreeTemplate': '{name}에 어태치 (프리)',
    'tlAttachSynced': '싱크 어태치',
    'tlAttachFree': '프리 어태치',
    'tlDropDetachAttach': '어태치 해제',
    'shortcutAction.layer-rename': '레이어 이름 변경',
    'shortcutAction.layer-detach': '어태치 해제',
    'tlAttachDropsFxRows': 'fx 가 사라지는 레이어',
    'tlAttachDropsFxTitle': '어태치하면 fx 가 사라집니다',
    'tlMergeChangesTitle': '병합하면 겉보기가 달라질 수 있습니다',
    'tlMergeChangesBody': '병합한 레이어는 그 아래 레이어 위에서 다르게 보일 수 있습니다.',
    'tlMergeChanges': '달라지는 것',
    'tlMergeChangeBlend': '표준이 아닌 합성 모드가 섞여 있습니다 — 병합한 레이어는 표준이 됩니다',
    'tlMergeChangeClip': '고른 레이어와 고르지 않은 레이어가 클리핑으로 이어져 있습니다',
    'tlMergeChangeReadBy': '고른 레이어를 고르지 않은 레이어가 매트나 흐림 맵으로 쓰고 있습니다',
    'tlMergeChangeFolder': '병합한 레이어가 놓일 폴더의 효과가 그 폴더 밖에서 온 레이어에도 걸립니다',
    'tlMergeChangeRiderOver': '어태치 레이어가 다른 그림을 덮게 됩니다',
    'tlMergeChangeRiderUnder': '어태치 레이어가 다른 그림 밑으로 들어갑니다',
    'tlMergeChangeWall': '페이스트보드 밖 부분이 잘립니다',
    'tlFxBakeRowsFreedTemplate':
        '래스터라이즈로 {names} 이(가) 콘티 칸 하나에 그림을 둘 이상 보이게 되어, 싱크에서 프리(자기 타이밍)로 바꿨습니다.',
    'tlAttachDropsFxBody':
        '어태치된 레이어는 자기 fx 를 갖지 않습니다. 계속하면 기존 fx 가 사라집니다. 실행하겠습니까?',
    'tlPush': '밀기(칸 열기)',
    'tlPull': '당기기(칸 닫기)',
    'cnHeadCut': '컷',
    'cnHeadPicture': '화면',
    'cnHeadAction': '내용',
    'cnHeadDialogue': '대사',
    'cnHeadSeconds': '초',
    'cnCoverCuts': '컷',
    'cnCoverArtist': '콘티',
    'cnLinkedCuts': '겸용',
    'cnCutHead': '컷 앞',
    'cnCutTail': '컷 뒤',
    'cnWholeCut': '컷 전체',
    'cnOlLength': 'O.L 포함 길이',
    'sheetPrintEpisode': '화수',
    'sheetPrintTitle': '제목',
    'sheetPrintScene': '씬',
    'sheetPrintCut': '컷',
    'sheetPrintDuration': '타임',
    'sheetPrintName': '원화',
    'sheetPrintPage': '시트',
    'sheetPrintRepeat': '리피트',
    'sheetPrintHold': '홀드',
    'tlSetCommasN': 'N코마로 설정',
    'tlSetCommaTemplate': '{n}코마로 설정',
    'tlProjectAudioRate': '프로젝트 오디오 샘플레이트',
    'tlShowSeRows': 'SE 행 표시',
    'tlShowCameraRows': '카메라 행 표시',
    'tlPinSeRows': 'SE 행 고정',
    'tlShowConteWordsRows': '내용 행 표시',
    'tlPinCameraRows': '카메라 행 고정',
    'setLengthAction': '노출 길이 설정',
    'markEveryField': '간격',
    'frameCountEntryFrames': '프레임',
    'frameCountEntrySecondsPlusFrames': '초+코마',
    'frameRulerPages': '페이지',
    'projectFpsTitle': '프로젝트 프레임레이트',
    'projectFpsField': '초당 프레임 수',
    'projectFpsRecommended': '추천',
    'autoNameStartField': '시작 번호',
  };

  static const _frValues = <String, String>{
    'launchStageEngine': 'Démarrage du moteur',
    'launchStagePlugins': 'Enregistrement des plugins',
    'launchStageApp': "Préparation de l'application",
    'launchStageFirstFrame': 'Affichage du premier écran',
    'launchProgressRunning': 'Préparation…',
    'launchNoticeTitle': 'À propos de cette version',
    'launchNoticeDontShowAgain': 'Ne plus afficher',
    'launchNoticeSeePictures': 'Voir en images',
    'pageNotOpenedTemplate':
        "Aucun navigateur n'a pu être ouvert. Adresse de la page :\n{address}",
    'usageStatsSend': "Envoyer des statistiques d'utilisation",
    'usageStatsHelp':
        "Activé, l'app envoie de façon anonyme, à son ouverture, toutes les "
        "55 minutes pendant que vous l'utilisez et quand vous la quittez, "
        "qu'elle est utilisée — avec le système et sa version, le modèle de "
        "l'appareil, la version de l'app et la langue de l'app. "
        "Une fois par jour, elle envoie aussi la langue de l'appareil, le "
        "nombre de jours d'utilisation sur les 28 derniers (nouveau, 1–2, "
        '3 ou plus) et '
        "quatre réglages : la taille de l'interface, la couleur d'accent, "
        'la sauvegarde auto et le curseur. '
        "Rien qui vous identifie n'est envoyé : ni dessins ni projets, "
        "ni noms de fichiers, ni noms, ni le nom donné à l'appareil. Le "
        "désactiver efface aussi l'historique gardé sur cet appareil.",
    'usageStatsTitle': "Statistiques d'utilisation",
    'usageStatsAsk':
        "Envoyer des statistiques d'utilisation ? Les activer aide au "
        "développement d'Anicel.",
    'usageStatsChangeLater':
        'Vous pouvez changer cela à tout moment dans Préférences ▸ Système.',
    'usageStatsDontSend': 'Ne pas envoyer',
    'usageStatsDoSend': 'Envoyer',
    'firstRunTitle': 'Premiers réglages',
    'firstRunChangeLater':
        'Vous pouvez les changer à tout moment dans les Préférences.',
    'firstRunStart': 'Commencer',
    'firstRunPenHeading': 'Stylet',
    'firstRunTabletStandard': 'Standard',
    'firstRunPaperGoes':
        'Ce que vous dessinez disparaît quand vous fermez cette fenêtre.',
    'programLanguageLabel': 'Langue du programme',
    'notationLanguageLabel': 'Langue de notation',
    'programLanguageHelp': 'Menus, panneaux et libellés.',
    'notationLanguageHelp': 'Ce qui s\'imprime sur la feuille d\'exposition.',
    'noCutSelected': 'Aucun plan sélectionné',
    'noticeNoFrameHere': 'Aucune image ici',
    'noticeNothingToCut': 'Rien à couper',
    'noticeNoConteLayer': 'Ce plan n\'a pas de calque storyboard',
    'noticeNoSeLayer':
        'Cette piste n\'a pas de calque SE sur la feuille',
    'noticeLayerNotDrawable': 'Ce calque n\'accepte pas le dessin',
    'noticeLayerHidden': 'Ce calque est masqué',
    'noticeEditAttachOwner': 'Modifiez le calque parent',
    'noticeAttachNotSynced':
        'Synchronisation impossible : ses blocs diffèrent du calque parent',
    'noticePasteLeftOutOne': '1 élément sans place n’a pas été collé',
    'noticePasteLeftOut': '{n} éléments sans place n’ont pas été collés',
    'commonCancel': 'Annuler',
    'commonApply': 'Appliquer',
    'commonRefresh': 'Actualiser',
    'commonClose': 'Fermer',
    'commonAffectedFiles': 'Fichiers concernés',
    'commonYes': 'Oui',
    'commonNo': 'Non',
    'leftSaveTitle': 'Projet non enregistré',
    'leftSaveAskTemplate':
        "L'application s'est fermée pendant l'enregistrement de {name}. "
        "L'ouvrir ?",
    'commonNotice': 'Avis',
    'tlSharedColourEdit': 'Édition couleur',
    'tlLayerColorKeepAsDefault': 'Enregistrer par défaut',
    'layerColorPresetsTitle': 'Préréglages de couleur du calque',
    'layerColorPresetAdd': 'Ajouter un préréglage de ces couleurs',
    'layerColorPresetBroughtTemplate':
        'Préréglage de couleur du calque « {name} » ajouté.',
    'exportNoCuts': 'Ce projet ne contient aucun plan à exporter.',
    'exportQueueEmpty': 'Aucune tâche dans la file',
    'exportPresetsEmpty': 'Aucun préréglage',
    'audioOffsetTitle': 'Décalage A/V',
    'audioOffsetHelp':
        'Ajuste finement le moment où l\'image s\'affiche par rapport au son. La part mesurable du retard est corrigée automatiquement ; ce réglage retire le reste — les écouteurs sans fil ont souvent 150 à 300 ms de retard sans rien signaler. Une valeur positive affiche l\'image PLUS TARD (le son en retard est le cas courant).',
    'audioOffsetLabel': 'Décalage',
    'audioUnitFrames': 'images',
    'audioDevicesTitle': 'Périphériques',
    'audioDevicesHelp':
        'Le haut-parleur utilisé en lecture et le micro utilisé en enregistrement. Les changements s\'appliquent à la prochaine lecture ; un périphérique débranché retombe sur le choix système.',
    'audioOutputLabel': 'Sortie',
    'audioInputLabel': 'Entrée',
    'audioSystemDefault': 'Défaut système',
    'audioDeviceDefaultSuffix': ' (défaut)',
    'audioDeviceMissingSuffix': ' (absent)',
    'audioSyncInspectorTitle': 'Inspecteur de synchro',
    'recordVoiceTooltip': 'Enregistrer la voix à la tête de lecture',
    'recordVoiceStopTooltip': 'Arrêter l\'enregistrement (place la prise)',
    'recordMicOpenFailed':
        'Impossible d\'ouvrir le micro — vérifiez Préférences ▸ Audio et l\'autorisation micro du système.',
    'recordMicPermissionDenied':
        'L\'accès au micro est désactivé — autorisez-le pour Anicel dans les Réglages.',
    'recordMicNotAllowed':
        'Le micro n\'est pas autorisé — activez Préférences ▸ Audio ▸ Autoriser le micro.',
    'recordMicStandIn':
        'Le micro choisi n\'est pas connecté — la prise a été enregistrée avec le micro par défaut du système.',
    'recordMicGone': 'Le micro a été déconnecté — la prise s\'arrête là.',
    'recordTakeClipped': 'La prise a saturé — le coin rouge marque le bloc.',
    'recordClipMarkerTooltip': 'Prise saturée (niveau trop fort)',
    'tlTransitionCrossingWarning': 'Dépasse la limite du plan — non appliqué',
    'tlTransitionCutOl': 'O.L de plan',
    'audioMicGainLabel': 'Gain micro (dB)',
    'audioInputChannelLabel': 'Canaux d\'entrée',
    'audioInputChannelDevice': 'Tel quel',
    'audioInputChannelMonoMix': 'Mixage mono',
    'audioInputChannelLeft': 'Gauche seul',
    'audioInputChannelRight': 'Droit seul',
    'audioClippingNoticeLabel': 'Alertes de saturation (toast + marqueur)',
    'audioDenoiseLabel':
        'Réduction de bruit (voix — désactiver pour le bruitage)',
    'audioInputMeterLabel': 'Niveau d\'entrée',
    'audioMicrophoneAllowedLabel': 'Autoriser le micro',
    'audioTestSoundLabel': 'Son de test',
    'audioCountInLabel': 'Décompte (secondes)',
    'audioCueBeepsLabel': 'Bips de repère (3 bips ADR)',
    'audioStreamerLabel': 'Streamer (balayage punch-in)',
    'recordNothingRecording': 'Aucun enregistrement en cours.',
    'recordTakeEmpty': 'La prise était vide — rien à placer.',
    'recordPlacementFailed': 'La prise n\'a pas pu être placée.',
    'recordKeptInPool': 'La prise n\'a pas pu être placée. Elle est conservée dans le panneau Médias.',
    'recordDroppedFramesTemplate':
        'Enregistré, mais {count} trames ont été perdues (la machine n\'a pas suivi) — vérifiez la prise.',
    'audioGainLabel': 'Gain',
    'audioPanLabel': 'Panoramique',
    'audioMute': 'Muet',
    'fpsAudioTitleTemplate': '{from} → {to} : que faire du son ?',
    'fpsAudioBody':
        'Ces deux cadences diffèrent de 0,1 % en vitesse réelle, et le son existe en secondes réelles — il ne peut pas rester à la fois exact à l\'image et exact au temps.\n\n• Garder le timing audio : les sons gardent leurs secondes réelles ; leurs positions d\'image dérivent de 0,1 % (environ une image toutes les 42 secondes).\n\n• Tirer l\'audio de 0,1 % : les sons sont rééchantillonnés au rapport de pulldown exact (variation de hauteur inaudible — la conformation télécinéma standard) et chaque son garde sa plage d\'images exacte.',
    'fpsAudioKeep': 'Garder le timing audio',
    'fpsAudioPull': 'Tirer l\'audio de 0,1 %',
    'feedbackTextOnly': 'Texte seul',
    'feedbackWithFiles': 'Avec captures / vidéos (connexion Google)',
    'selectionClosePolygon': 'Fermer la forme',
    'selectionInvert': 'Inverser la sélection au-delà du canevas',
    'selectionInvertInCanvas': 'Inverser la sélection dans le canevas',
    'toolSelectionMode': 'Mode',
    'commonSave': 'Enregistrer',
    'commonOk': 'OK',
    'commonDelete': 'Supprimer',
    'commonAdd': 'Ajouter',
    'commonRename': 'Renommer',
    'commonLink': 'Lier',
    'commonPreview': 'Aperçu',
    'windowTitleTemplate': '{action} ({target})',
    'editNameAction': 'Modifier le nom',
    'editConteWordsAction': "Modifier l'action",
    'renameLayerEmpty': 'Le nom du calque ne peut pas être vide.',
    'renameCutEmpty': 'Le nom du plan ne peut pas être vide.',
    'renameGuideTitle': 'Renommer le repère',
    'renameGuideField': 'Nom du repère',
    'renameGuideEmpty': 'Le nom du repère ne peut pas être vide.',
    'deleteLayerTitle': 'Supprimer le calque',
    'deleteLayersMessage': 'Supprimer les calques ci-dessous ?',
    'deleteLayersHeading': 'Calques à supprimer',
    'deleteEffectsHeading': 'Effets à supprimer',
    'frameNameConflictTitle': "Ce nom d'image existe déjà",
    'frameNameConflictBody':
        'Chaque image listée prend un nom déjà utilisé par une autre image de '
        'son calque. Les lier aux images qui portent ces noms ? Le même nom '
        'partagera alors le même dessin, et le dessin de chaque image listée '
        'sera supprimé.',
    'linkedPasteConflictBody':
        'Chaque image listée utilise déjà un nom porté par les images '
        'collées. Lier les blocs collés à ces images ? Le même nom '
        'partagera alors le même dessin : les blocs collés montreront '
        'les images listées, et les dessins copiés ne seront pas '
        'apportés.',
    'frameNameConflictListHeading': 'Images à lier',
    'keyNameConflictTitle': 'Ce nom de clé existe déjà',
    'keyNameConflictBody':
        'Une autre clé de la même propriété utilise déjà ce nom. Lier à cette '
        'clé ? Les clés de même nom partagent une seule valeur : ces clés '
        'prendront cette valeur, et la leur sera supprimée.',
    'keyNameConflictListHeading': 'Lignes de ces clés',
    'rulerMarkerNewTitle': 'Nouveau marqueur',
    'rulerMarkerEditTitle': 'Modifier le marqueur',
    'rulerMarkerTextLabel': 'Texte',
    'rulerMarkerColorLabel': 'Couleur',
    'rulerMarkerLengthLabel': 'Durée',
    'rulerMarkerColorYellow': 'Jaune',
    'rulerMarkerColorOrange': 'Orange',
    'rulerMarkerColorPink': 'Rose',
    'rulerMarkerColorSky': 'Ciel',
    'rulerMarkerColorViolet': 'Violet',
    'rulerMarkerColorWhite': 'Blanc',
    'seInstanceNewTitle': 'Nouveau SE',
    'seInstanceEditTitle': 'Modifier le SE',
    'seNameLabel': 'Nom (locuteur — vide masque le cadre)',
    'seTypeLabel': 'Type',
    'seDialogueLabel': 'Dialogue (original)',
    'seReadingLabel': 'Dialogue (pour la feuille)',
    'seReadingOld': 'Le dialogue a changé après l’écriture de cette lecture',
    'seReadingToDraft': 'Revenir au brouillon',
    'seLinesReadInProject': 'Blocs SE : dialogue pour la feuille',
    'seLineStartLabel': 'Début (depuis la vignette)',
    'seLineLengthLabel': 'Durée',
    'seDialogueOffsetLabel': 'Décalage du dialogue',
    'seKomaPerGlyphLabel': 'Images par caractère',
    'seLinkedAudioLabel': 'Audio lié',
    'seLinkedAudioNone': 'Aucun',
    'seAudioOffsetLabel': 'Décalage',
    'seUnlinkAudio': 'Dissocier',
    'keySideIncoming': 'Entrée',
    'keySideOutgoing': 'Sortie',
    'keySideKind.linear': 'Linéaire',
    'keySideKind.ease': 'Lissage',
    'keySideKind.fast': 'Vite',
    'keySideKind.auto': 'Fluide',
    'keySideKind.hold': 'Maintien',
    'keyEaseInfluence': 'Influence',
    'keyPath': 'Trajectoire',
    'keyPathKind.linear': 'Linéaire',
    'keyPathKind.bezier': 'Bézier',
    'keyPathKind.continuousBezier': 'Bézier continue',
    'keyPathKind.autoBezier': 'Bézier auto',
    'fxBasis.frame': 'Image',
    'fxBasis.block': 'Bloc',
    'keyRoving': 'Itinérance',
    'keySideIncomingHelp':
        'Comment la valeur arrive à la clé. Linéaire : vitesse constante · Lissage : en ralentissant · Vite : en accélérant · Fluide : à la vitesse que donnent les clés voisines. Influence : quelle part du trajet prend le changement.',
    'keySideOutgoingHelp':
        "Comment la valeur quitte la clé. Linéaire : vitesse constante · Lissage : en démarrant doucement · Vite : en partant d'un coup · Fluide : à la vitesse que donnent les clés voisines · Maintien : la valeur reste jusqu'à la clé suivante. Influence : quelle part du trajet prend le changement.",
    'keyPathHelp':
        "La forme du chemin d'une position à travers la clé. Linéaire : un angle à la clé · Bézier : une poignée de chaque côté, chacune dans sa direction · Bézier continue : les deux poignées alignées · Bézier auto : une courbe douce, tracée selon les clés voisines.",
    'keyRovingHelp':
        "La clé garde sa place sur la trajectoire et cède son temps : entre les clés voisines qui gardent le leur, elle se place à l'image où la vitesse devient régulière (Rove Across Time d'After Effects). La première et la dernière clé ne bougent jamais.",
    'cameraPath': 'Trajectoire de la caméra',
    'cameraPathOff': 'Désactivé',
    'cameraPathSpace': 'Espace',
    'cameraPathSpaceTime': 'Espace + temps',
    'cameraPathAllKeys': 'Toutes les clés',
    'cameraPathAroundPlayhead': 'Autour de la tête',
    'cameraPathTickEvery': 'Points tous les',
    'cameraPathAround': 'De chaque côté',
    'fxSettings': 'Réglages Fx',
    'motionPath': 'Trajectoire',
    'convertLinkedCutTitle': 'Convertir en plan lié',
    'convertLinkedCutBodyTemplate':
        'Lier « {cut} » (origine) à un autre plan. Les calques de MÊME NOM '
        'deviennent un seul dessin partagé.',
    'convertLinkedCutTargetLabel': 'Lier au plan',
    'convertLinkedCutLinksHeading': 'Calques liés',
    'convertLinkedCutReplacedTemplate':
        'Ces dessins de « {cut} » seront remplacés par '
        "ceux de l'origine.",
    'convertLinkedCutReplacedHeading': 'Dessins remplacés',
    'convertLinkedCutSettingsHeading': 'Réglages de calque remplacés',
    'convertLinkedCutKeysHeading': 'Clés remplacées',
    'convertLinkedCutJoiningTemplate':
        "{count} dessin(s) rejoignent l'ensemble partagé.",
    'convertLinkedCutTargetGainsHeadingTemplate': 'Ajoutés à « {cut} »',
    'convertLinkedCutOriginGainsHeading': 'Ajoutés à ce plan',
    'convertLinkedCutNothing':
        'Rien à lier — les plans sont déjà entièrement liés ou ne partagent '
        'aucun calque de dessin.',
    'convertLinkedCutUndoNote':
        'Annuler restaure tous les plans touchés par la conversion.',
    'convertLinkedCutResizeFirst':
        'Ces plans ont des tailles de canevas différentes. Les plans liés '
        'partagent une seule image, donc la taille du plan d\'origine '
        'l\'emporte — il est conseillé d\'harmoniser les tailles d\'abord.',
    'guideKindSymmetry': 'Symétrie',
    'guideKindPerspective': 'Perspective',
    'guideDelete': 'Supprimer le repère',
    'guideShow': 'Afficher sur le canevas',
    'guideActsOn': 'Agit sur les traits',
    'guideActsOff': 'N\'agit pas',
    'guideLibraryEmpty': 'Aucun repère dans ce plan',
    'noGuideSelected': 'Aucun repère sélectionné',
    'guideLineCount': 'Copies',
    'guideMirrorMode': 'Symétrie axiale',
    'guideMirrorModeOn': 'Les copies sont inversées (un vrai miroir).',
    'guideMirrorModeOff':
        'Les copies sont des rotations — rien n\'est inversé.',
    'guideEyeLevelShow': 'Afficher la ligne d\'horizon',
    'guideEyeLevel': 'Ligne d\'horizon',
    'guideVisibleLabel': 'Afficher',
    'guideColor': 'Couleur',
    'guideConstrainToEyeLevel': 'Garder les points de fuite sur l\'horizon',
    'guideConstrainToEyeLevelNote':
        'S\'applique au prochain déplacement ; ne bouge pas l\'existant.',
    'guideVanishingPoint': 'Point de fuite',
    'guideVanishingPointAtInfinity': 'Parallèle (à l\'infini)',
    'guideAddVanishingPoint': 'Nouveau point de fuite',
    'guideDeleteVanishingPoint': 'Supprimer le point de fuite',
    'guideParallel': 'Parallèle',
    'guideParallelAngle': 'Angle',
    'guideLineDensity': 'Densité',
    'guideRasterize': 'Pixelliser',
    'referenceStrokeRasterizeAsk': 'Ce calque est une référence. Le pixelliser ?',
    'closeProjectTitle': 'Fermer le projet ?',
    'shortcutAction.file-new': 'Nouveau projet',
    'untitledProjectTab': 'Sans titre {n}',
    'fileOpenInAnotherTab': 'Ce fichier est déjà ouvert dans un autre onglet.',
    'openNewerFormat':
        'Ce projet a été enregistré par une version plus récente d’Anicel et ne peut pas être ouvert.',
    'openOlderFormatTemplate':
        'Ce projet est au format {saved} et ne peut pas être ouvert (cet Anicel ouvre à partir du format {oldest}).',
    'openedNewerFormat':
        'Ce projet a été enregistré par une version plus récente d’Anicel. Ce que cette version ne connaît pas peut ne pas s’afficher. Pour préserver le fichier, Enregistrer demande un nouvel emplacement — ce qui n’est pas affiché ici n’y sera pas enregistré.',
    'closeProjectBody':
        'Enregistrer vos modifications avant de fermer ?',
    'closeProjectVanishedBody':
        'Le fichier de ce projet a disparu. Fermer maintenant emporte les '
        "dessins qui n'existent que dedans. « Enregistrer » réécrit ce qui "
        "est encore ouvert à l'emplacement du fichier.",
    'commonDontSave': 'Ne pas enregistrer',
    'commonSaveAs': 'Enregistrer sous',
    'saveAsTitle': 'Enregistrer sous',
    'saveProgressRunning': 'Enregistrement…',
    'savePrepareRunning': 'Préparation…',
    'saveStepKeepingLeftBehind': 'Mise de côté des médias retirés…',
    'saveStepPressing': 'Compression des cellulos modifiés…',
    'saveStepProject': 'Écriture du projet…',
    'saveStepCels': 'Écriture des cellulos…',
    'saveStepChecking': 'Vérification des fichiers à intégrer…',
    'saveStepMedia': 'Écriture des médias…',
    'saveStepConforms': 'Écriture du son converti pour la lecture…',
    'saveStepFonts': 'Écriture des polices…',
    'saveStepCompacting': 'Comblement des vides du fichier…',
    'saveStepHandingBack': 'Remise du fichier à son document…',
    'resizeProgressRunning': 'Redimensionnement…',
    'bakeProgressRunning': 'Pixellisation…',
    'pasteProgressRunning': 'Collage…',
    'duplicateProgressRunning': 'Duplication…',
    'workProgressRunning': 'Traitement…',
    'pictureTradeTitle': 'Échanger les dessins',
    'neverSavedOnTheCanvas': 'Jamais enregistré',
    'unsavedAutosaveTitle': 'Enregistrez votre projet',
    'unsavedAutosaveBody':
        "Ce projet n'a jamais été enregistré : la sauvegarde automatique "
        "n'a nulle part où écrire. Choisissez un fichier et elle le "
        'protégera ensuite.',
    'commonNotNow': 'Plus tard',
    'topStripProject': 'Projet',
    'topStripSettings': 'Paramètres',
    'menuPlay': 'Lire',
    'menuPause': 'Pause',
    'shortcutAction.file-open': 'Ouvrir un fichier',
    'shortcutAction.file-open-folder': 'Ouvrir un dossier',
    'shortcutAction.file-open-photos': 'Ouvrir depuis la photothèque',
    'shortcutAction.file-open-camera': "Ouvrir depuis l'appareil photo",
    'shortcutAction.file-open-clipboard': 'Ouvrir depuis le presse-papiers',
    'shortcutAction.file-export': 'Exporter',
    'shortcutAction.edit-keyboard-shortcuts': 'Raccourcis clavier',
    'shortcutAction.edit-preferences': 'Préférences',
    'shortcutAction.work-settings': 'Réglages de l’œuvre',
    'menuAction.file-save-as': 'Projet (.anicel)',
    'menuAction.file-open': 'Fichiers',
    'menuAction.file-open-photos': 'Photothèque',
    'menuAction.file-open-camera': 'Appareil photo',
    'menuAction.file-open-clipboard': 'Presse-papiers',
    'menuAction.project-settings': 'Réglages du projet',
    'shortcutAction.cut-create-linked': 'Créer un plan lié',
    'shortcutAction.cut-convert-linked': 'Convertir en plan lié',
    'shortcutAction.cut-split-into-one-project':
        'Séparer les plans dans un nouveau projet (tous en un)',
    'shortcutAction.cut-split-each-into-a-project':
        'Séparer les plans en nouveaux projets (un par plan)',
    'shortcutAction.cut-canvas-size': 'Taille du canevas',
    'menuAction.window-panels': 'Panneaux',
    'shortcutAction.window-tool-rail-right': "Barre d'outils à droite",
    'shortcutAction.window-region-on-top': 'Zone de timeline en haut',
    'shortcutAction.window-brush-bar': 'Barre du pinceau',
    'shortcutAction.window-rail-tools-only':
        "Seulement les outils dans la barre d'outils",
    'shortcutAction.window-full-screen': 'Plein écran',
    'shortcutAction.window-region-fold': 'Replier / déplier la zone de timeline',
    'shortcutAction.window-reset-layout': "Réinitialiser l'espace de travail",
    'menuAction.edit-debug': 'Débogage',
    'shortcutAction.edit-debug-window': 'Fenêtre de débogage',
    'shortcutAction.help-about': 'À propos de Anicel',
    'shortcutAction.help-send-feedback': 'Envoyer un avis',
    'fileOpenTitle': 'Ouvrir un projet',
    'fileStorageOffNotice':
        "L'accès au stockage est désactivé — les fichiers hors du dossier de "
        "l'application exigent l'autorisation Tous les fichiers.",
    'fileOpenSettings': 'Ouvrir les réglages',
    'folderNoPathMessage':
        "Un document cloud n'a pas de chemin de fichier sur cet appareil : "
        'il ne peut pas être relié.',
    'replaceFileTitle': 'Remplacer le fichier ?',
    'replaceFileMessageTemplate': '{name} existe déjà ici.',
    'replaceFilesTitle': 'Remplacer les fichiers ?',
    'replaceFilesMessage': '{n} fichiers existent déjà ici.',
    'commonReplace': 'Remplacer',
    'folderNoPathTitle': "Cet emplacement n'a pas de chemin de fichier",
    'folderStorageOffTitle': "L'accès au stockage est désactivé",
    'folderPickUnavailable': "Impossible d'ouvrir le sélecteur de dossier.",
    'placeRefused': "Cet emplacement n'a pas accepté le fichier.",
    'photoCameraOff': "L'appareil photo est désactivé pour cette app.",
    'photoNoCamera': "Cet appareil n'a pas d'appareil photo.",
    'photoWindowUnavailable': "Impossible d'ouvrir la fenêtre des photos.",
    'recentProjectsTitle': 'Projets récents',
    'recentReconnect': 'Reconnecter',
    'sortAscending': 'Croissant',
    'canvasSizeTitle': 'Taille du canevas',
    'cameraSizeTitle': 'Taille de la caméra',
    'canvasWidthLabel': 'Largeur (px)',
    'canvasHeightLabel': 'Hauteur (px)',
    'canvasSizePresets': 'Préréglages',
    'canvasAdjustOnCanvas': 'Ajuster sur la toile',
    'cameraRatioFree': 'Libre',
    'cameraRatioCurrent': 'Actuel',
    'commonResize': 'Redimensionner',
    'inputPressureCurve': 'Réponse à la pression',
    'inputCurveFastStrokes': 'Courber les traits rapides',
    'inputPenByItsReports': 'Lire directement les signaux de la tablette',
    'inputPenByItsReportsHelp':
        'Expérimental. Lit les signaux de la tablette avant que son pilote '
        'ne les lisse : le trait suit le stylet plus vite. À la première '
        'activation, une quinzaine de traits restent comme avant, le temps '
        'de trouver comment lire la tablette. Rien ne change si la tablette '
        'ne peut pas être lue, ou si le stylet arrive comme une souris. '
        'À désactiver si le trait dévie ou si la pression semble fausse.',
    'inputCanvasHeading': 'Canevas',
    'inputRightClick': 'Clic droit / bouton latéral du stylet',
    'inputWheelClick': 'Clic molette / bouton supérieur du stylet',
    'inputPenTail': 'Talon du stylet (retourner le stylet)',
    'inputCanvasTouchHeading': 'Toucher sur le canevas',
    'inputIgnoreTouch': 'Ignorer tout le tactile',
    'inputDragOneFinger': 'Glissement à 1 doigt',
    'inputDragTwoFingers': 'Glissement à 2 doigts',
    'inputDragThreeFingers': 'Glissement à 3 doigts',
    'inputExtraFinger': 'Modificateur au doigt supplémentaire',
    'inputExtraFingerHelp':
        'Un doigt ajouté PENDANT un geste le contraint — zoom, rotation et '
        'taille par crans, avance image par image fine.',
    'inputFingersDecideAfter': 'Temps de pose des doigts',
    'inputFingersDecideAfterHelp':
        'Des doigts posés sans bouger pendant ce temps fixent l’action de ce '
        'nombre de doigts ; un doigt ajouté ensuite est le modificateur. '
        'Non : seul un mouvement la fixe.',
    'inputStrokeFinger': 'Modificateur de trait au doigt',
    'inputStrokeFingerHelp':
        'Un doigt posé sur l’écran pendant le tracé bloque le trait sur le '
        '45° le plus proche — comme Maj.',
    'inputCurveFingerStarts': 'Courber le début des traits au doigt',
    'inputCurveFingerStartsHelp':
        'Le début de chaque trait apparaît un peu plus tard.',
    'inputFlipHaptics': 'Retour haptique du feuilletage',
    'inputFlipHapticsHelp':
        'Une pulsation à chaque fois que le feuilletage arrive sur un autre '
        'dessin. Silencieux sur le vide et sans moteur haptique.',
    'inputTwoFingerRotation': 'Rotation à deux doigts',
    'inputTwoFingerRotationHelp':
        'DÉSACTIVÉ : le geste de navigation ne fait que déplacer et zoomer '
        '(les boutons et le raccourci de rotation restent).',
    'inputRotationLock': 'Le modificateur verrouille la rotation',
    'inputRotationLockHelp':
        "ACTIVÉ : le doigt supplémentaire FIGE l'angle (déplacement pur + "
        "zoom par crans). DÉSACTIVÉ (par défaut) : il aligne l'angle.",
    'inputRotationSnap': 'Cran de rotation',
    'inputZoomSnaps': 'Crans de zoom (%)',
    'inputZoomCeiling': 'Verrou de zoom max (%)',
    'inputTabletHeading': 'Service tablette',
    'inputTabletStandard': 'Standard (par défaut)',
    'inputTabletStandardHelp':
        "Le pipeline de pointeur de l'OS (Windows Ink) — adapté aux pilotes "
        'à jour et aux stylets intégrés.',
    'inputTabletWintab': 'Wintab',
    'inputTabletWintabHelp':
        'Lit la pression directement depuis le pilote de la tablette — la '
        'solution de secours quand le stylet arrive sans pression ou comme '
        'toucher/souris.',
    'inputTabletAutoDemoted':
        'Retour à Standard : sur le chemin Wintab, le stylet n\'atteignait '
        'plus du tout la fenêtre.',
    'dragActionFlip': 'Feuilleter (images / calques)',
    'dragActionScreen': 'Écran (déplacer · zoomer · pivoter)',
    'dragActionBrushSize': 'Taille du pinceau',
    'dragActionDraw': 'Dessin au toucher',
    'commonNone': 'Aucun',
    'mapEyedropper': 'Pipette',
    'mapEraser': 'Gomme',
    'mapPan': 'Main',
    'mapUndo': 'Annuler',
    'mapRedo': 'Rétablir',
    'holdReturnToTool': "Revenir à l'outil",
    'holdKeep': 'Conserver',
    'macMenuHide': 'Masquer Anicel',
    'macMenuQuit': 'Quitter Anicel',
    'prefsTitle': 'Préférences',
    'prefsInput': 'Saisie',
    'prefsAutosave': 'Sauvegarde auto',
    'prefsAudio': 'Audio',
    'prefsLanguage': 'Langue',
    'prefsAccent': "Couleurs d'accent",
    'prefsSystem': 'Système',
    'prefsMemory': 'Mémoire',
    'memoryProcessTotal': 'Cette application, en RAM',
    'memoryGpuTotal': 'Cette application, en VRAM',
    'memoryTracked': 'Détail connu',
    'memoryUntracked': 'Autre (moteur, Dart, polices)',
    'memoryAvailable': 'Encore disponible',
    'memoryPinned': "affiché à l'écran",
    'memoryDeviceTotal': "Mémoire de l'appareil",
    'memoryAllowance': "Allocation de l'app",
    'memoryAllowanceAutomatic': "Revenir à l'allocation automatique",
    'memoryRam': 'RAM',
    'memoryVram': 'VRAM',
    'memoryRamSharedWithGpu': 'Partagée avec le GPU',
    'memoryDeviceVram': "VRAM de l'appareil",
    'memoryBudget': "Budget de l'OS",
    'memoryVramUntracked': 'Autre (moteur, pilote)',
    'memoryUnderAllowance': "Dans l'allocation de l'app",
    'memoryItemDrawings': 'Dessins originaux',
    'memoryItemSheetInk': 'Écriture sur feuille',
    'memoryItemUndo': "Historique d'annulation",
    'memoryUndoStepsTemplate': '{n} étapes',
    'memoryPlaybackCache': 'Cache de lecture',
    'memoryPlaybackCacheTemplate': '{n} s',
    'memoryPlaybackCacheHelp':
        'Combien de secondes en avance sur la tête de lecture la lecture prépare ses images. Rien n\'est préparé au-delà. Plus c\'est long, plus la lecture est fluide, mais plus elle consomme de mémoire et de processeur.',
    'memoryItemFramePictures': 'Cache de rendu',
    'memoryItemBrushTips': 'Pointes de pinceau',
    'memoryItemPanelRasters': 'Rasters de panneau',
    'memoryItemViewerPages': 'Pages de la visionneuse',
    'memoryItemImageCache': "Cache d'images",
    'memoryItemStoryboardThumbnails': 'Vignettes du storyboard',
    'memoryItemSheetImages': 'Images sur feuille',
    'memoryItemTextImages': 'Images de texte',
    'memoryItemStrokePreviews': 'Aperçus du tracé',
    'memoryItemTimelineTiles': 'Images des tuiles de la timeline',
    'memoryItemMoviePictures': 'Images des vidéos de référence',
    'memoryItemMovieDecoders': 'Décodeurs des vidéos de référence',
    'memoryItemTileImages': 'Images des tuiles du canevas',
    'memoryItemEngineScratch': 'Tampons de travail du moteur de dessin',
    'memoryItemGpuInSystem': 'Mémoire GPU en RAM',
    'memoryOutsideAllowance': "Hors de l'allocation de l'app",
    'memoryUndoStepsHelp':
        "Combien de modifications l'historique garde pour pouvoir les annuler. Une fois plein, la plus ancienne s'en va.",
    'memoryAllowanceHelp':
        "Le maximum que les lignes dans l'allocation de l'app peuvent occuper ensemble : elles se la partagent.",
    'memoryBudgetHelp':
        "Le budget que le système accorde à l'app dans la mémoire propre du GPU. Au-delà, le système déplace les images de l'app vers la RAM.",
    'memoryDeviceTotalHelp':
        'Toute la RAM de cet appareil.',
    'memoryDeviceVramHelp':
        'Toute la mémoire propre du GPU de cet appareil, distincte de la RAM.',
    'memoryProcessTotalHelp':
        "La mémoire que le système compte comme propre à l'app — le nombre qu'affiche pour elle le Gestionnaire des tâches ou le Moniteur d'activité.",
    'memoryGpuTotalHelp':
        "Ce que l'app utilise de la mémoire propre du GPU, tel que le système le compte.",
    'memoryTrackedHelp':
        "La part de l'usage de l'app que les lignes ci-dessous nomment — leur somme. C'est la partie de la barre en couleur d'accent.",
    'memoryAvailableHelp':
        "La mémoire que l'app peut encore prendre, selon le système : sous Windows, Linux et Android la RAM libre de l'appareil, sur les appareils Apple ce que le système permet encore à l'app.",
    'memoryVramAvailableHelp':
        'Ce qui reste du budget du système dans la mémoire propre du GPU.',
    'memoryRamSharedWithGpuHelp':
        "Le GPU de cet appareil n'a pas de mémoire propre et partage la RAM : les images qu'il tient sont comptées dans cette RAM.",
    'memoryUntrackedHelp':
        "Ce que l'app utilise sans qu'aucune ligne le nomme : le moteur Flutter, le tas Dart, les polices, etc.",
    'memoryVramUntrackedHelp':
        "Ce que l'app utilise de la mémoire propre du GPU sans qu'aucune ligne le nomme : les images et tampons de travail du framework, du pilote et du moteur.",
    'memoryUnderAllowanceHelp':
        "Les lignes que l'allocation de l'app plafonne. Elles se partagent l'allocation.",
    'memoryOutsideAllowanceHelp':
        "Les lignes que l'allocation de l'app ne plafonne pas, et ce qu'aucune ligne ne nomme.",
    'memoryItemDrawingsHelp':
        'Les pixels des cellulos dessinés présents en mémoire, avec ceux pris pour un déplacement ou une transformation, les images du presse-papiers et les enregistrements gardés pour les redessiner.',
    'memoryItemSheetInkHelp':
        "L'écriture à la main sur les feuilles — feuille de conte, enveloppe de plan, feuille de temps et visionneuse — présente en mémoire.",
    'memoryItemUndoHelp':
        "Ce que l'historique garde pour annuler les modifications, avec le tracé tenu pour être reposé.",
    'memoryItemFramePicturesHelp':
        "Les images faites pour les écrans et la lecture, gardées pour être remontrées sans être redessinées. Le chiffre entre parenthèses est la part affichée à l'écran en ce moment, gardée tant qu'elle est affichée.",
    'memoryItemBrushTipsHelp':
        "Les images des pointes de pinceau, et le morceau que l'outil de découpe tient comme pointe.",
    'memoryItemPanelRastersHelp':
        "Des panneaux gardés en une image fixe tant que rien n'y change, pour ne pas les redessiner.",
    'memoryItemViewerPagesHelp':
        "Les pages que les visionneuses, l'aperçu d'export et l'aperçu d'import ont dessinées de ce qu'ils montrent, gardées pour les remontrer.",
    'memoryItemImageCacheHelp':
        "Le cache d'images propre à Flutter : les fichiers d'image fournis avec l'app, une fois lus.",
    'memoryItemStoryboardThumbnailsHelp':
        'Les vignettes du conte — chaque case, et les images de cellulos que montre une grande rangée.',
    'memoryItemSheetImagesHelp':
        "Les images placées sur les feuilles — logos, images de couverture et photos posées sur l'écriture.",
    'memoryItemTextImagesHelp':
        "Des mots dessinés une fois en images lisses puis repris de là : du texte trop serré pour être dessiné net à chaque fois, comme les dialogues d'une feuille vue de loin.",
    'memoryItemStrokePreviewsHelp':
        "Les tracés d'exemple que la liste des pinceaux montre pour chaque préréglage.",
    'memoryItemTimelineTilesHelp':
        'Les images de la timeline : les tuiles de ses rangées, les textures par lesquelles les grilles les montrent, et ce que les grilles gardent entre deux images.',
    'memoryItemMoviePicturesHelp':
        'Les images des vidéos de référence, décodées pour être affichées.',
    'memoryItemMovieDecodersHelp':
        'Les tampons des décodeurs des vidéos de référence ouvertes pour la lecture.',
    'memoryItemTileImagesHelp':
        'Les images du canevas sur le GPU : celle de chaque tuile dessinée, les pages du moteur qui les tiennent, et celles des sélections, remplissages et tracés en cours.',
    'memoryItemEngineScratchHelp':
        "Le tampon de travail du moteur de dessin. Il grandit jusqu'à sa plus grande tâche jusqu'ici et garde cette taille.",
    'memoryItemGpuInSystemHelp':
        "La mémoire du GPU qui se trouve en RAM : les tampons où l'app écrit le travail du GPU et d'où elle relit ses résultats.",
    'containerAreaSettings': 'Réglages',
    'containerAreaDiagnostics': 'Journal de diagnostic',
    'containerAreaSessionScratch': 'Espace de session',
    'containerTotal': 'Total',
    'saveCelsLostTemplate':
        'Enregistré, mais {count} dessin(s) manquent : le fichier de projet '
        'qui les contenait a été supprimé pendant que le projet était '
        'ouvert.',
    'saveCelsLostHeading': 'Dessins concernés',
    'saveCelsLostGone': 'Dessin absent du projet',
    'saveCelsUnreadTemplate':
        "Enregistré, mais {count} dessin(s) n'ont pas pu être lus et "
        'manquent. Ils restent non enregistrés et seront retentés au '
        'prochain enregistrement ; leur version déjà dans le fichier est '
        'conservée.',
    'saveCelsLostRoomTemplate':
        'Enregistré, mais {count} dessin(s) manquent : la copie que '
        'l\'application avait mise de côté dans son propre dossier de travail '
        'quand la mémoire était pleine a été supprimée pendant que le projet '
        'était ouvert.',
    'saveCelsLostRoomHeading': 'Dessins mis de côté par l\'application',
    'saveFailedTitle': 'Enregistrement impossible',
    'saveFailedFileInUse':
        'Un autre programme utilise ce fichier (synchronisation, antivirus '
        "ou app qui l'a ouvert) : il n'a pas pu être remplacé.",
    'saveFailedReadOnly':
        "Ce fichier ou son dossier est en lecture seule : impossible d'y "
        'écrire.',
    'saveFailedDiskFull':
        "Il n'y a pas assez d'espace là où ce fichier est enregistré.",
    'saveFailedLocationGone':
        "L'emplacement de ce fichier est inaccessible : le lecteur a été "
        'retiré, le réseau coupé ou le dossier supprimé.',
    'saveFailedReplaceRefused':
        "Cet emplacement (un service cloud ou l'app Fichiers) a refusé de "
        'remplacer le fichier.',
    'saveFailedEngineRead':
        "La carte graphique n'a pas rendu le dessin : le fichier n'a pas été "
        'modifié.',
    'saveFailedEngineReadNoCopy':
        "Une copie d'échec demanderait la même lecture : aucune n'a été "
        'créée — enregistrez à nouveau avant de fermer le programme.',
    'saveFailedUnknown':
        "Une erreur s'est produite pendant l'écriture du fichier.",
    'saveFailedCopyKept':
        "Votre travail est conservé dans une copie d'échec à l'intérieur de "
        "l'app. Elle disparaît à la fermeture du programme — pour la garder, "
        "utilisez « Sauvegarder la copie d'échec… » et choisissez où.",
    'saveFailedNoCopy':
        "La copie d'échec n'a pas pu être écrite non plus — utilisez "
        '« Enregistrer sous » pour enregistrer ailleurs.',
    'saveFailedRetry':
        'Une fois la cause levée, enregistrez à nouveau : cela ira dans le '
        "fichier d'origine.",
    'saveFailedDetailsHeading': 'Détails',
    'saveFailedCopyLineTemplate': "Copie d'échec : {path}",
    'saveFailedErrorLineTemplate': 'Erreur : {error}',
    'shortcutAction.file-back-up-failed-copy': "Sauvegarder la copie d'échec",
    'failedCopyPickTitle': "Quelle copie d'échec ?",
    'failedCopyVanishOnClose':
        "Les copies d'échec disparaissent à la fermeture du programme.",
    'failedCopyBackingUp': 'Sauvegarde…',
    'closeProjectFailedCopyBody':
        "Le travail que ce projet n'a pas pu enregistrer n'existe que dans "
        "sa copie d'échec à l'intérieur de l'app, et elle disparaît à la "
        'fermeture du programme. « Enregistrer » réessaie le même fichier. '
        'Pour le garder ailleurs, annulez, puis utilisez « Enregistrer '
        "sous » ou « Sauvegarder la copie d'échec… » dans le menu Fichier.",
    'projectFileVanished':
        "Le fichier de ce projet n'est plus là — supprimé ou déplacé. "
        "Restaurez-le maintenant s'il est encore dans une corbeille : les "
        'dessins déjà enregistrés ne vivent que dans ce fichier.',
    'unreadCelTitle': 'Impossible de lire un dessin',
    'unreadCelHeading': 'Dessin non lu',
    'unreadCelStillUnread': 'Toujours illisible',
    'unreadCelLastSavedUnread': "L'enregistré n'a pas pu être lu non plus",
    'unreadCelFromHistoryFailed': "Impossible de le restaurer depuis l'historique",
    'unreadCelsOnTheCanvasTemplate': 'Dessin non lu {count}',
    'changedCelsOnTheCanvasTemplate': 'Dessin altéré {count}',
    'changedCelTitle': "Ce dessin n'est plus tel qu'il a été enregistré",
    'changedCelHeading': 'Dessin altéré',
    'changedCelWhy':
        'Les données de ce dessin dans le fichier de projet ont changé après '
        "l'enregistrement : disque défaillant ou copie mal faite. Il est "
        "affiché tel qu'il se lit ; certaines parties peuvent différer de ce "
        'qui a été enregistré.',
    'changedCelAsItIs': 'Garder tel quel',
    'changedCelAsItIsTip':
        "Garde le dessin tel qu'il est affiché. Le prochain enregistrement "
        "l'écrit à neuf, et il n'est plus signalé.",
    'changedCelResetTip':
        'Recommence ce dessin à vide. Le dessin affiché est perdu, son '
        "historique d'annulation est coupé, et Annuler ne le ramène pas.",
    'changedCelCancelTip': "Ne change rien. L'avis reste.",
    'unreadCelFileGone':
        "Le fichier de projet qui contient ce dessin n'est plus là — supprimé "
        'ou déplacé.',
    'unreadCelFileBusy':
        'Le fichier de projet qui contient ce dessin est là, mais il ne se '
        'lit pas, même relu.',
    'unreadCelFileTorn':
        'Les données de ce dessin dans le fichier de projet sont '
        'endommagées : il ne se lit pas, même relu.',
    'unreadCelRoomGone':
        "La copie de ce dessin que l'application avait mise de côté dans son "
        "propre dossier de travail quand la mémoire était pleine n'est plus "
        'là.',
    'unreadCelRoomBusy':
        "La copie de ce dessin que l'application avait mise de côté dans son "
        'propre dossier de travail quand la mémoire était pleine est là, mais '
        'elle ne se lit pas, même relue.',
    'unreadCelMovieGone':
        "Ce dessin est une image d'un film dont le fichier a disparu — "
        'supprimé ou déplacé.',
    'unreadCelMovieUnread':
        "Ce dessin est une image d'un film que cet appareil ne peut pas "
        'lire. Ouvert dans la visionneuse, le film dit pourquoi.',
    'unreadCelReadAgain': 'Relire',
    'unreadCelReadAgainToDraw':
        "Rien n'est perdu. S'il se lit, cette fenêtre se ferme et vous "
        "dessinez sur le dessin tel qu'il était ; sinon, la fenêtre reste.",
    'unreadCelReadAgainToExport':
        "Rien n'est perdu. S'il se lit, l'export continue avec lui ; sinon, "
        'la fenêtre reste.',
    'unreadCelReadAgainToCarryOn':
        "Rien n'est perdu. S'il se lit, cette fenêtre se ferme et l'action "
        "demandée va jusqu'au bout ; sinon, la fenêtre reste.",
    'unreadCelCancelTakeTip':
        'Ne change rien : le presse-papiers, les dessins et les références '
        'restent tels quels.',
    'unreadCelLastSaved': "Charger l'enregistré",
    'unreadCelLastSavedTip':
        'Remplace ce dessin par celui du dernier enregistrement. Ce qui y a '
        'été fait depuis est perdu, et Annuler ne le ramène pas.',
    'unreadCelNoLastSavedTip':
        'Le fichier de projet ne contient aucune version enregistrée de ce '
        "dessin — il n'a jamais été enregistré.",
    'unreadCelFromHistory': "Depuis l'historique",
    'unreadCelFromHistoryTip':
        "Remet ce dessin tel que l'historique d'annulation l'a laissé en "
        "dernier. L'historique reste tel quel.",
    'unreadCelHistoryOnDiskTip':
        "L'historique d'annulation garde ce dessin sur le disque, pas en "
        "mémoire : il ne peut pas être restauré d'ici.",
    'unreadCelNoHistoryTip':
        "L'historique d'annulation ne contient aucune étape de ce dessin.",
    'unreadCelClearUndo': "Effacer l'historique d'annulation",
    'unreadCelClearUndoTip':
        "Le dessin reste tel quel. Annuler n'ira plus au-delà d'ici.",
    'unreadCelClearRedo': "Effacer l'historique de rétablissement",
    'unreadCelClearRedoTip':
        'Le dessin reste tel quel. Ce qui a été annulé ne se rétablit plus.',
    'unreadCelReset': 'Réinitialiser',
    'unreadCelResetTip':
        'Recommence ce dessin à vide. Le dessin qui ne se lit pas est perdu, '
        "son historique d'annulation est coupé, et Annuler ne le ramène pas.",
    'unreadCelCancelTip':
        'Ne change rien. Le dessin reste tel quel et sera relu la prochaine '
        'fois que vous dessinerez dessus.',
    'unreadCelLeaveOut': 'Exporter sans lui',
    'unreadCelLeaveOutTip':
        "L'export continue sans ce dessin dans ses fichiers et dit, à la fin, "
        'ce qui manque. Le projet garde le dessin.',
    'unreadCelSaveWithout': 'Enregistrer sans lui',
    'unreadCelSaveWithoutTip':
        'Le reste est enregistré, et ce qui manque vous est dit. Ce dessin '
        'reste non enregistré et sera retenté au prochain enregistrement ; '
        'sa version déjà dans le fichier est conservée.',
    'unreadCelReadAgainToSave':
        "Rien n'est perdu. S'il se lit, l'enregistrement continue avec lui "
        '; sinon, la fenêtre reste.',
    'unreadCelCancelSaveTip':
        "Rien n'est écrit. Le fichier reste tel quel, et le travail reste "
        'non enregistré.',
    'gpuRefusedNotice':
        "La carte graphique n'a pas pu terminer une opération. Ce que vous "
        "venez de faire n'a peut-être pas été appliqué. Enregistrez, puis "
        'redémarrez le programme.',
    'gpuTooLargeNotice':
        'Un effet ou un dessin demande plus que cette carte graphique ne peut '
        "dessiner d'un coup : il n'a pas été dessiné. Baissez la valeur de "
        "l'effet et il se dessine à nouveau.",
    'refusedFrameTitle': "Une image n'a pas pu être dessinée",
    'refusedFrameHeading': 'Image non dessinée',
    'refusedFrameWhy':
        "La carte graphique n'a pas pu dessiner cette image. Elle manque "
        'peut-être de mémoire.',
    'refusedFrameDrawAgain': 'Redessiner',
    'refusedFrameDrawAgainTip':
        "Rien n'est perdu. L'image est redessinée ; si c'est impossible, "
        "l'avertissement reste.",
    'refusedFrameDrawAgainToExport':
        "Rien n'est perdu. Si elle peut être dessinée, l'export continue avec "
        'elle ; sinon, cette fenêtre redemande.',
    'refusedFrameLeaveOutTip':
        "L'export continue sans cette image et dit, à la fin, ce qui manque. "
        'Dans un film, sa place est une image vide. Le projet reste tel quel.',
    'gpuStartedAgainNotice':
        'La carte graphique a redémarré. Vous pouvez continuer à travailler. '
        "Le trait que vous étiez en train de dessiner n'a peut-être pas été "
        'appliqué.',
    'gpuWentUnsaid':
        "La cause n'a pas pu être déterminée. Les causes courantes sont une "
        'mise à jour du pilote graphique, une sortie de veille ou une erreur '
        'du pilote.',
    'gpuWentByMemory': 'Cause : la mémoire graphique était insuffisante.',
    'gpuWentByThisApp':
        'Cause : très probablement une opération envoyée par ce programme '
        "que la carte graphique n'a pas pu terminer.",
    'gpuWentByRemoval':
        'Cause : très probablement une mise à jour du pilote graphique, ou '
        'la carte graphique désactivée ou déconnectée. Ce programme '
        "n'en est pas la cause.",
    'gpuWentByReset':
        'Cause : la carte graphique a été réinitialisée après une commande '
        "invalide. Il n'a pas été possible de déterminer si elle venait de "
        "ce programme ou d'un autre.",
    'gpuWentByDriver': 'Cause : une erreur interne du pilote graphique.',
    'screenWentTitle':
        "Le périphérique graphique qui dessine l'écran s'est arrêté.",
    'screenWentMessage':
        "L'écran ne peut plus être affiché. « Enregistrer et redémarrer » "
        'enregistre tous les projets ouverts, puis relance le programme '
        'avec les mêmes projets.',
    'screenWentSaveAndRestart': 'Enregistrer et redémarrer',
    'screenWentQuitWithoutSaving': 'Quitter sans enregistrer',
    'screenWentNotSaved':
        "Certains projets n'ont pas pu être enregistrés : le programme n'a "
        'pas été redémarré.',
    'screenWentStrokesLost':
        "Une partie des derniers traits n'a pas pu être récupérée. Ces "
        "projets n'ont pas été enregistrés dans leur fichier : ils ont été "
        'gardés à part, et le programme proposera de les ouvrir au '
        'redémarrage.',
    'screenWentNotStarted':
        "Le programme n'a pas pu être redémarré. Vos projets sont "
        'enregistrés : fermez le programme puis relancez-le.',
    'accent1Help': 'Sélection, tête de lecture, bascules actives.',
    'sheetFormatTitle': 'Format de la feuille',
    'sheetFieldTitle': 'Titre',
    'sheetFieldEpisode': 'Épisode',
    'sheetFieldScene': 'Scène',
    'sheetFieldCut': 'Plan',
    'sheetFieldTime': 'Durée',
    'sheetFieldName': 'Animateur',
    'sheetFieldSheet': 'Feuille',
    'workSettingsTitle': 'Réglages de l’œuvre',
    'workSettingsStaff': 'Équipe',
    'workLogo': 'Logo du studio',
    'workCover': 'Image de couverture',
    'staffWorker': 'Artiste',
    'namesUsed': 'Noms utilisés dans le projet',
    'sheetVisibleBoxes': 'Cases visibles',
    'sheetStretchLineAction': "Trait d'extension · ACTION",
    'sheetStretchLineCell': "Trait d'extension · CELL",
    'sheetBookNamesShortened': 'Noms de BOOK · sans répétition',
    'sheetStretchLineHelp':
        'Tracer le trait dès le comma suivant dans les maintiens et les × '
        'de plus de N',
    'sheetStretchLineOn': 'Oui',
    'sheetStretchLineOff': 'Non',
    'sheetPaper': 'Papier de feuille',
    'sheetFormsTitle': 'Papiers de studio',
    'sheetFormsMine': 'Mes papiers',
    'sheetFormImport': 'Charger un papier…',
    'sheetFormExport': 'Exporter…',
    'sheetFormBroughtTemplate': 'Papier « {name} » ajouté.',
    'sheetFormFitTitle': 'Ajuster le papier',
    'sheetFieldNone': 'Aucune',
    'sheetFormHeaderGroup': 'En-tête',
    'sheetFormBoxWidth': 'Largeur',
    'sheetFormBoxAdd': 'Ajouter une case',
    'sheetFormBoxRemove': 'Retirer la case',
    'sheetFormNumber.infoLeft': 'Gauche',
    'sheetFormNumber.infoTop': 'Haut',
    'sheetFormNumber.infoTitle': 'Ligne de titre',
    'sheetFormNumber.infoBody': 'Hauteur de case',
    'sheetFormMemoGroup': 'Note',
    'sheetFormLogoGroup': 'Logo',
    'sheetFormNumber.memoLeft': 'Gauche',
    'sheetFormNumber.memoTop': 'Haut',
    'sheetFormNumber.memoWidth': 'Largeur',
    'sheetFormNumber.memoHeight': 'Hauteur',
    'sheetFormNumber.logoLeft': 'Gauche',
    'sheetFormNumber.logoTop': 'Haut',
    'sheetFormNumber.logoWidth': 'Largeur',
    'sheetFormNumber.logoHeight': 'Hauteur',
    'sheetFormSampleName': 'Nom',
    'sheetFormSampleDialogue': 'Réplique',
    'sheetFormSampleMemo': 'Note',
    'sheetFormRefit': 'Réajuster…',
    'sheetFormPaperSize': 'Papier',
    'sheetFormBodies': 'Blocs',
    'sheetFormBodyGroup': 'Bloc principal',
    'sheetFormColumnsGroup': 'Colonnes',
    'sheetFormRowsGroup': 'Lignes',
    'sheetFormNumber.left': 'Gauche',
    'sheetFormNumber.top': 'Haut',
    'sheetFormNumber.height': 'Hauteur',
    'sheetFormNumber.gap': 'Entre blocs',
    'sheetFormNumber.actions': 'Colonnes ACTION',
    'sheetFormNumber.actionWidth': 'Largeur ACTION',
    'sheetFormNumber.frameNumberWidth': 'Largeur numéros',
    'sheetFormNumber.dialogueWidth': 'Largeur dialogue',
    'sheetFormNumber.cells': 'Colonnes CELL',
    'sheetFormNumber.cellWidth': 'Largeur CELL',
    'sheetFormNumber.cameras': 'Colonnes caméra',
    'sheetFormNumber.cameraWidth': 'Largeur caméra',
    'sheetFormNumber.head': 'En-tête',
    'sheetFormNumber.row': 'Hauteur de ligne',
    'sheetFormNumber.second': '1 seconde',
    'xdtsViewerRateRefused':
        'Le XDTS Viewer compte 24 images par seconde — projets à 24 i/s '
        'seulement',
    'sheetRowsLeftOff': '{n} lignes ne tiennent pas sur le papier',
    'sheetSixSecondsFull': 'Un bloc de 6 s tient {most} colonnes — ce plan '
        'en a {n}',
    'sheetThreeSeconds': 'Anicel 3 s',
    'sheetSixSeconds': 'Anicel 6 s',
    'sheetBrushAllow': 'Autoriser le pinceau',
    'conteCoverPage': 'Couverture',
    'conteBlankPage': 'Page blanche',
    'conteAddPanel': 'Ajouter une case',
    'contePanelLength': 'Durée de la case',
    'conteFormatTitle': 'Format de la feuille de conte',
    'conteFrontIn': 'Incluse',
    'conteFrontOut': 'Retirée',
    'conteForm': 'Modèle',
    'conteFormAnalog': 'Analogique',
    'conteFormDigital': 'Numérique',
    'conteOutline': 'Cadre noir des images',
    'conteOutlineOn': 'Oui',
    'conteOutlineOff': 'Non',
    'conteFixedText': 'Texte fixe',
    'conteCameraRoom': 'Mouvements de caméra',
    'conteWordsSize': "Taille de l'action et du dialogue",
    'conteFont': 'Police',
    'contePdfFontLeftOut':
        "Son éditeur interdit de l'intégrer aux documents : le PDF imprime la police de l'application.",
    'conteCameraRoomGrows': 'Agrandir la case',
    'conteCameraRoomInCell': 'Dans la case',
    'conteCameraRoomAsSheet': 'Selon le modèle',
    'conteCameraRoomAll': 'Réglages généraux',
    'conteCameraRoomCurrentCutTemplate': 'Plan actuel ({name})',
    'conteCameraRoomSelectedCutsTemplate': 'Plans sélectionnés ({count})',
    'envelopeFormatTitle': 'Format de l\'enveloppe',
    'envelopeForm': 'Modèle',
    'sheetModeNotation': 'Feuille de notation (répétition / maintien)',
    'sheetModeData': "Feuille de données (telle qu'exportée)",
    'instructionsTitle': 'Indications',
    'instructionEditTooltip': "Modifier l'indication",
    'instructionDeleteTooltip': "Supprimer l'indication",
    'instructionAddButton': 'Nouvelle indication',
    'instructionDefTitle': 'Indication',
    'instructionDefNameLabel': 'Nom (FI, PAN, …)',
    'instructionDefNameEmpty': "Le nom de l'indication ne peut pas être vide.",
    'instructionEventEditTitle': "Modifier l'indication",
    'instructionEventAddTitle': 'Nouvelle indication',
    'instructionMarkLabel': 'Indication (repère)',
    'instructionStrengthLabel': 'Intensité',
    'instructionStrengthWeak': 'Faible',
    'instructionStrengthMedium': 'Moyenne',
    'instructionStrengthStrong': 'Forte',
    'instructionMarkNone': '(Aucune)',
    'instructionNameLabel': "Nom (vide = nom de l'indication)",
    'instructionStartLabel': 'Nom de début (A)',
    'instructionEndLabel': 'Nom de fin (B)',
    'instructionEditSetButton': 'Modifier les indications',
    'instructionEditorIcon': 'Icône',
    'instructionEditorColor': 'Couleur',
    'instructionEditorMark': 'Repère',
    'gpuPreferenceLabel': 'GPU',
    'gpuInUseLabel': 'GPU utilisé',
    'gpuPreferenceHelp':
        'Le type de GPU qu’Anicel demande à Windows au démarrage, sur un '
        'ordinateur qui en a plusieurs.',
    'gpuPreferenceAuto': 'Automatique',
    'gpuPreferenceLowPower': 'Économie d’énergie',
    'gpuPreferenceHighPerformance': 'Hautes performances',
    'gpuPreferenceNextLaunch': 'Prend effet au prochain démarrage d’Anicel.',
    'gpuPreferenceNotOnMacOS': 'Sur macOS, Anicel ne peut pas choisir son GPU.',
    'gpuPreferenceDriverPicks':
        'Sous Linux, c’est le pilote graphique qui choisit le GPU.',
    'gpuPreferenceOneGpu': 'Cet appareil n’a qu’un GPU.',
    'fxPluginShareLabel': 'Limite de travail des plug-ins FX externes',
    'fxPluginShareHelp':
        'Le travail qu’un plug-in FX installé peut faire pour un pixel. Un rendu qui l’atteint est interrompu et signalé comme échoué.',
    'fxPluginShareTenThousand': 'Très basse (10 k)',
    'fxPluginShareHundredThousand': 'Basse (100 k)',
    'fxPluginShareMillion': 'Normale (1 M)',
    'fxPluginShareTenMillion': 'Haute (10 M)',
    'fxPluginShareHundredMillion': 'Très haute (100 M)',
    'fxPluginShareUncut': 'Ne jamais interrompre',
    'systemStatusHelp':
        'Quelle implémentation chaque sous-système exécute en ce moment. Les chemins de repli gardent l\'application fonctionnelle mais tournent en général plus lentement — les noms sont cherchables si vous voulez les détails.',
    'systemLastRunStopped':
        'La dernière session s’est arrêtée pendant : {what}',
    'framework.viewLicenses': 'Afficher les licences',
    'framework.licenses': 'Licences',
    'framework.licenseCount': 'Licences : {n}',
    'framework.back': 'Retour',
    'framework.cut': 'Couper',
    'framework.copy': 'Copier',
    'framework.paste': 'Coller',
    'framework.selectAll': 'Tout sélectionner',
    'framework.lookUp': 'Rechercher',
    'framework.searchWeb': 'Rechercher sur le Web',
    'framework.share': 'Partager',
    'framework.scanText': 'Scanner du texte',
    'runtimePath.audioImport': 'Décodeur d’import audio',
    'runtimePath.videoExport': 'Encodeur d’export vidéo',
    'runtimePath.pdf': 'Rendu des PDF',
    'runtimePath.tileUpload': 'Envoi des images de tuiles',
    'runtimePath.penTablet': 'Pilote de tablette graphique',
    'runtimePathActive.audioImport.native':
        'Intégré (symphonia WAV/FLAC/MP3/OGG/AAC-LC/ALAC, {host} pour le reste)',
    'runtimePathActive.videoExport.os': '{host} (H.264/AAC MP4)',
    'runtimePathActive.videoExport.ffmpeg': 'Repli sur ffmpeg',
    'runtimePathActive.pdf.pdfium':
        'PDFium (pdfrx, version précompilée de Chromium)',
    'runtimePathActive.pdf.none':
        'Non chargé — l’import et l’affichage des PDF sont désactivés',
    'runtimePathActive.tileUpload.upload':
        'Envoi synchrone (Impeller, decodeImageFromPixelsSync)',
    'runtimePathActive.tileUpload.draw': 'Dessin synchrone (Skia)',
    'runtimePathActive.penTablet.wintab':
        'Wintab + événements de pointeur du système',
    'runtimePathActive.penTablet.noWintab':
        'Événements de pointeur du système seuls (Windows Ink) — aucun pilote Wintab détecté',
    'runtimePathActive.penTablet.os':
        'Événements de pointeur du système (standard ici)',
    'runtimePathDetail.audioImport':
        'Les fichiers audio sont décodés une seule fois, à l’import. Les décodeurs intégrés lisent WAV/FLAC/MP3/OGG ainsi que l’AAC-LC et l’ALAC des vidéos ; le reste (HE-AAC, WMA) passe par les codecs du système.',
    'runtimePathDetail.videoExport':
        'L’export MP4 passe par l’encodeur du système, matériel quand il existe ; ffmpeg prend le relais sur les plateformes qui n’en ont pas (Linux par exemple).',
    'runtimePathDetail.pdf':
        'Les pages PDF sont rendues par PDFium (le moteur PDF de Chromium), fourni avec l’application. Il n’a pas de remplaçant : sans lui, l’import et la visionneuse le signalent.',
    'runtimePathDetail.tileUpload':
        'Chaque modification produit de nouveaux pixels de tuile, que le canevas affiche sous forme d’image. Impeller les envoie tels quels ; Skia les dessine dans une image. Dans les deux cas, ce sont les mêmes pixels, dans la même image affichée.',
    'runtimePathDetail.penTablet':
        'Sous Windows, un pilote Wintab (Wacom et autres) peut transmettre ce que les événements du système ne donnent pas : boutons du stylet en survol, pression plus fine. Son utilisation se règle dans Préférences ▸ Saisie ▸ Service tablette.',
    'shortcutShelf.canvas': 'Canevas',
    'shortcutShelf.tools': 'Outils',
    'shortcutShelf.blendModes': 'Modes de fusion',
    'shortcutShelf.selection': 'Sélection',
    'shortcutShelf.edit': 'Édition',
    'shortcutShelf.view': 'Affichage',
    'shortcutShelf.timeline': 'Timeline · Conte',
    'shortcutShelf.moves': 'Navigation',
    'shortcutShelf.playback': 'Lecture',
    'shortcutShelf.cutPill': 'Plan',
    'shortcutShelf.layerPill': 'Calque',
    'shortcutShelf.framePill': 'Image',
    'shortcutShelf.fxPill': 'Effets',
    'shortcutShelf.sharedPill': 'Édition commune',
    'shortcutShelf.colourEdit': 'Édition couleur',
    'shortcutShelf.layerHeader': 'En-tête des calques',
    'shortcutShelf.timelineBar': 'Barre de la timeline',
    'shortcutShelf.brushToolBrushes': 'Pinceaux de l’outil pinceau',
    'shortcutShelf.eraserToolBrushes': 'Pinceaux de l’outil gomme',
    'shortcutShelf.guides': 'Guides',
    'shortcutShelf.toolModifiers': "Modificateurs d'outil",
    'shortcutShelf.texts': 'Textes',
    'shortcutShelf.topStrip': 'Bandeau du haut',
    'shortcutShelf.file': 'Fichier',
    'shortcutShelf.settings': 'Réglages',
    'shortcutShelf.panels': 'Panneaux',
    'shortcutShelf.debug': 'Débogage',
    'shortcutPreset.clipStudio': 'Base Clip Studio',
    'shortcutPreset.tvpaint': 'Base TVPaint',
    'shortcutAction.frame-previous': 'Image précédente',
    'shortcutAction.frame-next': 'Image suivante',
    'shortcutAction.drawing-previous': 'Bloc précédent',
    'shortcutAction.drawing-next': 'Bloc suivant',
    'shortcutAction.playback-toggle': 'Lecture / Pause',
    'shortcutAction.playback-to-start': 'Au début',
    'shortcutAction.playback-loop-toggle': 'Boucle / lecture unique',
    'shortcutAction.canvas-pan-hold': 'Déplacer (maintenir)',
    'shortcutAction.canvas-rotate-hold': 'Pivoter (maintenir)',
    'shortcutAction.canvas-line-hold':
        'Ligne depuis le dernier trait (maintenir)',
    'shortcutAction.voice-record-toggle':
        'Enregistrer la voix (démarrer/arrêter)',
    'shortcutAction.edit-undo': 'Annuler',
    'shortcutAction.edit-redo': 'Rétablir',
    'shortcutAction.tool-brush': 'Outil pinceau',
    'shortcutAction.tool-eraser': 'Outil gomme',
    'shortcutAction.tool-eyedropper': 'Outil pipette',
    'shortcutAction.eyedropper-hold': 'Pipette (maintenir)',
    'shortcutAction.tool-modifier-constrain':
        'Contraindre (un sens · 45° · proportions)',
    'shortcutAction.tool-modifier-add-to-selection': 'Ajouter à la sélection',
    'shortcutAction.tool-modifier-subtract-from-selection':
        'Soustraire de la sélection',
    'shortcutAction.tool-modifier-far-corner':
        'Redimensionner depuis le coin opposé',
    'shortcutAction.tool-modifier-from-centre': 'Dessiner depuis le centre',
    'shortcutAction.tool-modifier-grab-text-box':
        'Saisir le cadre du texte pendant la saisie',
    'shortcutAction.tool-fill': 'Outil remplissage',
    'shortcutAction.tool-fill-bucket': 'Pot de peinture',
    'shortcutAction.tool-text': 'Outil texte',
    'shortcutAction.tool-shape': 'Outil forme',
    'shortcutAction.tool-guide': 'Outil repère',
    'shortcutAction.brush-size-up': 'Augmenter la taille du pinceau',
    'shortcutAction.brush-size-down': 'Réduire la taille du pinceau',
    'shortcutAction.guide-add-symmetry': 'Nouveau repère de symétrie',
    'shortcutAction.guide-add-perspective': 'Nouveau repère de perspective',
    'shortcutAction.tool-select': 'Outil sélection',
    'shortcutAction.tool-transform': 'Outil transformation',
    'shortcutAction.tool-transform-normal': 'Transformation normale',
    'shortcutAction.tool-transform-free': 'Transformation libre',
    'shortcutAction.tool-transform-mesh': 'Déformation par grille',
    'shortcutAction.tool-cut': 'Outil découpe',
    'shortcutAction.tool-cut-whole': 'Découpe entière',
    'shortcutAction.tool-cut-whole-run': 'Exécuter la découpe entière',
    'shortcutAction.tool-cut-stamp': 'Tampon',
    'shortcutAction.selection-deselect': 'Désélectionner',
    'shortcutAction.layer-up': 'Calque vers le haut',
    'shortcutAction.layer-down': 'Calque vers le bas',
    'shortcutAction.edit-confirm': 'Valider',
    'shortcutAction.selection-transform-cancel': 'Annuler la transformation',
    'shortcutAction.transform-flip-horizontal':
        'Miroir horizontal de la transformation',
    'shortcutAction.transform-flip-vertical':
        'Miroir vertical de la transformation',
    'shortcutAction.transform-reset': 'Réinitialiser la transformation',
    'shortcutAction.cut-stamp-reset': 'Réinitialiser le tampon',
    'shortcutAction.onion-skin-toggle': "Activer/désactiver la pelure d'oignon",
    'shortcutAction.camera-view-toggle': 'Activer/désactiver la vue caméra',
    'shortcutAction.canvas-rotate-ccw': 'Pivoter la vue à gauche',
    'shortcutAction.canvas-rotate-cw': 'Pivoter la vue à droite',
    'shortcutAction.canvas-flip-horizontal': 'Miroir horizontal de la vue',
    'shortcutAction.canvas-flip-vertical': 'Miroir vertical de la vue',
    'shortcutAction.canvas-straighten': 'Redresser la vue',
    'shortcutAction.canvas-fit': 'Ajuster la vue à la fenêtre',
    'shortcutAction.canvas-reset-view': 'Réinitialiser le zoom (100 %)',
    'shortcutAction.timeline-comma-1': 'Régler sur 1 comma',
    'shortcutAction.timeline-comma-2': 'Régler sur 2 commas',
    'shortcutAction.timeline-comma-3': 'Régler sur 3 commas',
    'shortcutAction.timeline-comma-4': 'Régler sur 4 commas',
    'shortcutAction.timeline-comma-n': 'Régler sur N commas',
    'shortcutAction.frame-new-drawing': 'Nouvelle image',
    'shortcutAction.layer-add': 'Nouveau calque',
    'shortcutAction.layer-color-toggle': 'Couleur du calque',
    'shortcutAction.layer-color-presets-manage':
        'Gérer les préréglages de couleur du calque',
    'shortcutAction.frame-blank-exposure': 'Vider',
    'shortcutAction.frame-toggle-mark-one': "Repère d'intervalle 1",
    'shortcutAction.frame-toggle-mark': "Repère d'intervalle 2",
    'shortcutAction.frame-mark-every': "Ajout auto de repères d'intervalle",
    'shortcutAction.frame-block-marker': 'Marqueur de bloc',
    'shortcutAction.frame-strip-leading-zeros':
        'Supprimer les zéros initiaux des noms',
    'shortcutAction.timeline-push-blocks': 'Pousser (ouvrir des images)',
    'shortcutAction.timeline-pull-blocks': 'Tirer (fermer des images)',
    'shortcutAction.timeline-zoom-in': 'Zoom avant de la timeline',
    'shortcutAction.timeline-zoom-out': 'Zoom arrière de la timeline',
    'shortcutAction.timeline-zoom-fit': 'Ajuster la timeline à la vue',
    'shortcutAction.ruler-marker-edit': 'Ajouter / modifier un marqueur',
    'shortcutAction.timeline-orientation-toggle':
        "Timeline / feuille d'exposition",
    'shortcutAction.edit-cut': 'Couper',
    'shortcutAction.edit-copy': 'Copier',
    'shortcutAction.edit-paste-linked': 'Coller lié',
    'shortcutAction.edit-paste-independent': 'Coller indépendant',
    'shortcutAction.edit-unlink': 'Rendre indépendant',
    'shortcutAction.edit-delete': 'Supprimer',
    'shortcutAction.edit-duplicate': 'Dupliquer',
    'shortcutAction.edit-merge': 'Fusionner',
    'shortcutAction.edit-replace-target-colour': 'Remplacer la couleur cible',
    'shortcutAction.edit-replace-colour': 'Remplacer toutes les couleurs',
    'shortcutAction.edit-clear-pixels': 'Effacer les pixels',
    'shortcutAction.edit-binarize': 'Binariser',
    'shortcutAction.edit-delete-colour': 'Supprimer la couleur',
    'shortcutAction.edit-keep-colour': 'Conserver la couleur',
    'shortcutAction.edit-cut-pixels': 'Couper les pixels',
    'shortcutAction.edit-copy-pixels': 'Copier les pixels',
    'shortcutAction.edit-paste-pixels-above': 'Coller les pixels dessus',
    'shortcutAction.edit-paste-pixels-below': 'Coller les pixels dessous',
    'shortcutAction.edit-instance': 'Modifier',
    'shortcutAction.edit-auto-name': 'Nommer automatiquement',
    'blendMode.passThrough': 'Transfert',
    'blendMode.normal': 'Normal',
    'blendMode.color': 'Normal',
    'blendMode.behind': 'Arrière',
    'blendMode.erase': 'Effacer',
    'blendMode.darken': 'Obscurcir',
    'blendMode.multiply': 'Produit',
    'blendMode.colorBurn': 'Densité couleur +',
    'blendMode.lighten': 'Éclaircir',
    'blendMode.screen': 'Superposition',
    'blendMode.colorDodge': 'Densité couleur -',
    'blendMode.glowDodge': 'Densité couleur - (lueur)',
    'blendMode.add': 'Densité linéaire - (Ajout)',
    'blendMode.glowAdd': 'Densité linéaire - (lueur)',
    'blendMode.overlay': 'Incrustation',
    'blendMode.softLight': 'Lumière tamisée',
    'blendMode.hardLight': 'Lumière crue',
    'blendMode.difference': 'Différence',
    'blendMode.exclusion': 'Exclusion',
    'blendMode.linearBurn': 'Densité linéaire +',
    'blendMode.subtract': 'Soustraction',
    'blendMode.vividLight': 'Lumière vive',
    'blendMode.linearLight': 'Lumière linéaire',
    'blendMode.pinLight': 'Lumière ponctuelle',
    'blendMode.hardMix': 'Mélange maximal',
    'blendMode.darkerColor': 'Couleur plus foncée',
    'blendMode.lighterColor': 'Couleur plus claire',
    'blendMode.divide': 'Division',
    'blendMode.hue': 'Teinte',
    'blendMode.saturation': 'Saturation',
    'blendMode.chroma': 'Couleur',
    'blendMode.luminosity': 'Luminosité',
    'effectKind.brightnessContrast': 'Luminosité et contraste',
    'effectKind.blackAndWhite': 'Noir et blanc',
    'effectKind.photoFilter': 'Filtre photo',
    'effectKind.selectiveColor': 'Couleur de sélection',
    'effectKind.vibrance': 'Vibrance',
    'effectKind.gradientMap': 'Courbe de transfert de dégradé',
    'effectKind.tritone': 'Trichrome',
    'effectKind.bulge': 'Renflement',
    'effectKind.cornerPin': 'Quatre coins',
    'effectKind.displacementMap': 'Dispersion',
    'effectKind.magnify': 'Loupe',
    'effectKind.meshWarp': 'Déformation par maillage',
    'effectKind.mirror': 'Miroir',
    'effectKind.offset': 'Décalage',
    'effectKind.spherize': 'Sphérisation',
    'effectKind.turbulentDisplace': 'Déplacement turbulent',
    'effectKind.twirl': 'Tourbillon',
    'effectKind.transform': 'Géométrie',
    'effectKind.opticsCompensation': 'Compensation optique',
    'effectKind.polarCoordinates': 'Coordonnées polaires',
    'effectKind.ripple': 'Ondulation',
    'effectKind.warp': 'Déformation',
    'effectKind.waveWarp': 'Onde progressive',
    'effectKind.changeColor': 'Correction colorimétrique',
    'effectKind.changeToColor': 'Métamorphose de couleurs',
    'effectKind.arithmetic': 'Opérations',
    'effectKind.channelMixer': 'Mélangeur de couches',
    'effectKind.colorBalance': 'Balance des couleurs',
    'effectKind.colorBalanceHls': 'Balance des couleurs (TLS)',
    'effectKind.exposure': 'Exposition',
    'effectKind.gammaPedestalGain': 'Gamma/Plancher/Gain',
    'effectKind.hueSaturation': 'Teinte/Saturation',
    'effectKind.invert': 'Inversion',
    'effectKind.shiftChannels': 'Décalage des couches',
    'effectKind.solidComposite': 'Composite uni',
    'effectKind.minimax': 'Minimax',
    'effectKind.setMatte': 'Appliquer un cache',
    'effectKind.leaveColor': 'Filtre chromatique',
    'effectKind.levels': 'Niveaux',
    'effectKind.curves': 'Courbes',
    'effectKind.tint': 'Teinte',
    'effectKind.fill': 'Remplir',
    'effectKind.focusLines': 'Lignes de concentration',
    'effectKind.gradientRamp': 'Gamme des dégradés',
    'effectKind.cellPattern': 'Motif cellulaire',
    'effectKind.checkerboard': 'Damier',
    'effectKind.grid': 'Grille',
    'effectKind.speedLines': 'Lignes de vitesse',
    'effectKind.circle': 'Cercle',
    'effectKind.fourColorGradient': 'Dégradé 4 couleurs',
    'effectKind.beam': 'Faisceau',
    'effectKind.ellipse': 'Ellipse',
    'effectKind.blur': 'Flou gaussien',
    'effectKind.directionalBlur': 'Flou directionnel',
    'effectKind.radialBlur': 'Flou radial',
    'effectKind.cameraLensBlur': 'Flou objectif appareil photo',
    'effectKind.fastBoxBlur': 'Flou encadré accéléré',
    'effectKind.channelBlur': 'Flou par couches',
    'effectKind.compoundBlur': 'Flou composite',
    'effectKind.unsharpMask': 'Accentuation',
    'effectKind.median': 'Médiane',
    'effectKind.sharpen': 'Plus net',
    'effectKind.fractalNoise': 'Bruit fractal',
    'effectKind.noise': 'Bruit',
    'effectKind.simpleChoker': 'Dilaté-érodé simple',
    'effectKind.matteChoker': 'Dilaté-érodé répétitif',
    'effectKind.bevelAlpha': 'Biseau alpha',
    'effectKind.bevelEdges': 'Contours biseautés',
    'effectKind.dropShadow': 'Ombre portée',
    'effectKind.radialShadow': 'Ombre radiale',
    'effectKind.colorEmboss': 'Estampage couleur',
    'effectKind.emboss': 'Estampage',
    'effectKind.findEdges': 'Détection des contours',
    'effectKind.halftone': 'Demi-teintes',
    'effectKind.mosaic': 'Mosaïque',
    'effectKind.motionTile': 'Juxtaposition directionnelle',
    'effectKind.glow': 'Lueur diffuse',
    'effectKind.posterize': 'Postérisation',
    'effectKind.roughenEdges': 'Contours rugueux',
    'effectKind.texturize': 'Placage de texture',
    'effectKind.threshold': 'Seuil',
    'effectKind.vignette': 'Vignettage',
    'effectKind.gradientWipe': 'Volet graduel',
    'effectKind.irisWipe': 'Volet en diaphragme en x',
    'effectKind.linearWipe': 'Volet linéaire',
    'effectKind.radialWipe': 'Volet radial',
    'effectKind.venetianBlinds': 'Store vénitien',
    'effectKind.linearColorKey': 'Masquage linéaire par couleur',
    'effectKind.lumaKey': 'Incrustation Luminance',
    'effectKind.unmult': 'Unmult',
    'effectKind.mask': 'Masque',
    'effectKind.folder': 'Dossier',
    'effectKind.layerColor': 'Couleur du calque',
    'effectKind.celNumber': 'Numéro de cellulo',
    'effectKind.equalizer': 'Égaliseur',
    'effectKind.compressor': 'Compresseur',
    'effectKind.noiseRemoval': 'Réduction du bruit',
    'effectCategory.blurAndSharpen': 'Flou & Netteté',
    'effectCategory.channel': 'Couche',
    'effectCategory.colorCorrection': 'Correction colorimétrique',
    'effectCategory.distort': 'Déformation',
    'effectCategory.generate': 'Générer',
    'effectCategory.keying': 'Incrustations',
    'effectCategory.matte': 'Cache',
    'effectCategory.noiseAndGrain': 'Bruit et grain',
    'effectCategory.perspective': 'Perspective',
    'effectCategory.stylize': 'Esthétiques',
    'effectCategory.text': 'Texte',
    'effectCategory.transition': 'Transition',
    'fxPreset.dialogue': 'Dialogue',
    'fxPreset.music': 'Musique',
    'fxPreset.soundEffects': 'Effets sonores',
    'fxPreset.ambience': 'Ambiance',
    'fxPreset.transmittedLight': 'Lumière transmise',
    'fxPreset.diffusion': 'Diffusion',
    'fxPreset.bokeh': 'Bokeh',
    'fxPreset.evening': 'Soir',
    'fxPreset.night': 'Nuit',
    'fxPreset.underwater': 'Sous l’eau',
    'fxPreset.flashback': 'Flash-back',
    'fxPreset.film': 'Pellicule',
    'fxPreset.comic': 'Bande dessinée',
    'fxPreset.focusLines': 'Lignes de concentration',
    'fxPreset.withoutWhite': 'Retirer le blanc',
    'effectKind.plugin': 'Plug-in',
    'effectPart.evolutionOptions': "Options d'évolution",
    'effectPart.noiseTransform': 'Géométrie',
    'effectPart.subSettings': 'Sous-réglages',
    'effectPart.exposureMaster': 'Couche principale',
    'effectPart.exposureRed': 'Rouge',
    'effectPart.exposureGreen': 'Vert',
    'effectPart.exposureBlue': 'Bleu',
    'effectPart.inkReds': 'Rouges',
    'effectPart.inkYellows': 'Jaunes',
    'effectPart.inkGreens': 'Verts',
    'effectPart.inkCyans': 'Cyans',
    'effectPart.inkBlues': 'Bleus',
    'effectPart.inkMagentas': 'Magentas',
    'effectPart.inkWhites': 'Blancs',
    'effectPart.inkNeutrals': 'Neutres',
    'effectPart.inkBlacks': 'Noirs',
    'effectPart.irisProperties': "Propriétés de l'iris",
    'effectPart.blurMap': 'Carte de flou',
    'effectPart.highlight': 'Tons clairs',
    'effectPart.circleFeather': 'Contour progressif',
    'effectPart.changeTolerance': 'Tolérance',
    'effectPart.positionsAndColors': 'Positions et couleurs',
    'effectParameter.brightness': 'Luminosité',
    'effectParameter.contrast': 'Contraste',
    'effectParameter.hue': 'Teinte globale',
    'effectParameter.saturation': 'Saturation globale',
    'effectParameter.lightness': 'Luminosité globale',
    'effectParameter.blurriness': 'Flou',
    'effectParameter.blurDimensions': 'Dimensions du flou',
    // ⏳Resolve's Border Type in its English till its own word in this
    // language is found (I-226-Q4 A), and so its four words below.
    'effectParameter.repeatEdgePixels': 'Border Type',
    'effectParameter.direction': 'Direction',
    'effectParameter.blurLength': 'Longueur du flou',
    'effectParameter.keyColor': 'Couleur de la clé',
    'effectParameter.ink': 'Encre',
    'effectParameter.layerColorMain': 'Couleur du calque',
    'effectParameter.layerColorSub': 'Couleur secondaire',
    'effectParameter.tolerance': 'Tolérance',
    'effectParameter.amount': 'Quantité',
    'effectParameter.keyOperation': 'Opération',
    'effectParameter.center': 'Centre',
    'effectParameter.type': 'Type',
    'effectParameter.antialiasing': 'Anticrénelage',
    'effectParameter.blurRadius': 'Rayon du flou',
    'effectParameter.iterations': 'Itérations',
    'effectParameter.redBlurriness': 'Rouge',
    'effectParameter.greenBlurriness': 'Vert',
    'effectParameter.blueBlurriness': 'Bleu',
    'effectParameter.alphaBlurriness': 'Alpha',
    'effectParameter.unsharpAmount': 'Gain',
    'effectParameter.unsharpRadius': 'Rayon',
    'effectParameter.unsharpThreshold': 'Seuil',
    'effectParameter.medianRadius': 'Rayon',
    'effectParameter.operateOnAlpha': 'Couche alpha',
    'effectParameter.sharpenAmount': 'Intensité',
    'effectParameter.embossDirection': 'Angle',
    'effectParameter.relief': 'Hauteur',
    'effectParameter.embossContrast': 'Contraste',
    'effectParameter.embossBlend': "Part de l'original",
    'effectParameter.invertEdges': 'Inverser',
    'effectParameter.edgesBlend': "Part de l'original",
    'effectParameter.horizontalBlocks': 'Carreaux horizontaux',
    'effectParameter.verticalBlocks': 'Carreaux verticaux',
    'effectParameter.sharpColors': 'Couleur centrale',
    'effectParameter.tileCenter': 'Juxtaposition centrale',
    'effectParameter.tileWidth': 'Juxtaposition en largeur',
    'effectParameter.tileHeight': 'Juxtaposition en hauteur',
    'effectParameter.tileOutputWidth': 'Largeur en sortie',
    'effectParameter.tileOutputHeight': 'Hauteur en sortie',
    'effectParameter.tileMirrors': 'Contours du miroir',
    'effectParameter.tilePhase': 'Phase',
    'effectParameter.tilePhaseAcross': 'Changement de phase horizontale',
    'effectParameter.irisShape': 'Forme',
    'effectParameter.irisRoundness': 'Arrondi',
    'effectParameter.irisAspectRatio': 'Format',
    'effectParameter.irisRotation': 'Rotation',
    'effectParameter.irisDiffractionFringe': 'Frange de diffraction',
    'effectParameter.irisSoftness': 'Lissage',
    'effectParameter.irisAberration': 'Aberration chromatique',
    'effectParameter.irisEdgeColor': 'Couleur du contour',
    'effectParameter.blurMapLayer': 'Calque de la carte de flou',
    'effectParameter.blurMapChannel': 'Couche de la carte de flou',
    'effectParameter.blurFocalDistance': 'Distance focale du flou',
    'effectParameter.invertBlurMap': 'Inverser la carte de flou',
    'effectParameter.highlightGain': 'Gain des tons clairs',
    'effectParameter.highlightThreshold': 'Seuil des tons clairs',
    'effectParameter.highlightSaturation': 'Saturation des tons clairs',
    'effectParameter.highlightPreserve': 'Préserver la couleur des tons clairs',
    'effectParameter.useLinearWorkingSpace': "Utiliser l'espace de travail linéaire",
    'effectParameter.lowCut': 'Coupe-bas',
    'effectParameter.highCut': 'Coupe-haut',
    'effectParameter.lowGain': 'Graves',
    'effectParameter.highGain': 'Aigus',
    'effectParameter.threshold': 'Seuil',
    'effectParameter.ratio': 'Taux',
    'effectParameter.attack': 'Attaque',
    'effectParameter.release': 'Relâchement',
    'effectParameter.makeup': 'Gain de compensation',
    'effectParameter.rgbInputBlack': 'Noir en entrée',
    'effectParameter.rgbInputWhite': 'Blanc en entrée',
    'effectParameter.rgbGamma': 'Gamma',
    'effectParameter.rgbOutputBlack': 'Noir en sortie',
    'effectParameter.rgbOutputWhite': 'Blanc en sortie',
    'effectParameter.redInputBlack': 'Noir en entrée (rouge)',
    'effectParameter.redInputWhite': 'Blanc en entrée (rouge)',
    'effectParameter.redGamma': 'Gamma (rouge)',
    'effectParameter.redOutputBlack': 'Noir en sortie (rouge)',
    'effectParameter.redOutputWhite': 'Blanc en sortie (rouge)',
    'effectParameter.greenInputBlack': 'Noir en entrée (vert)',
    'effectParameter.greenInputWhite': 'Blanc en entrée (vert)',
    'effectParameter.greenGamma': 'Gamma (vert)',
    'effectParameter.greenOutputBlack': 'Noir en sortie (vert)',
    'effectParameter.greenOutputWhite': 'Blanc en sortie (vert)',
    'effectParameter.blueInputBlack': 'Noir en entrée (bleu)',
    'effectParameter.blueInputWhite': 'Blanc en entrée (bleu)',
    'effectParameter.blueGamma': 'Gamma (bleu)',
    'effectParameter.blueOutputBlack': 'Noir en sortie (bleu)',
    'effectParameter.blueOutputWhite': 'Blanc en sortie (bleu)',
    'effectParameter.alphaInputBlack': 'Noir en entrée (Alpha)',
    'effectParameter.alphaInputWhite': 'Blanc en entrée (Alpha)',
    'effectParameter.alphaGamma': 'Gamma (Alpha)',
    'effectParameter.alphaOutputBlack': 'Noir en sortie (Alpha)',
    'effectParameter.alphaOutputWhite': 'Blanc en sortie (Alpha)',
    'effectParameter.rgbCurve': 'RGB',
    'effectParameter.redCurve': 'Rouge',
    'effectParameter.greenCurve': 'Vert',
    'effectParameter.blueCurve': 'Bleu',
    'effectParameter.alphaCurve': 'Alpha',
    'effectParameter.changeColorView': 'Afficher',
    'effectParameter.hueTransform': 'Correction de teinte',
    'effectParameter.lightnessTransform': 'Correction de luminosité',
    'effectParameter.saturationTransform': 'Correction de saturation',
    'effectParameter.invertChannel': 'Couches',
    'effectParameter.invertBlend': "Part de l'original",
    'effectParameter.greyReds': 'Rouges',
    'effectParameter.greyYellows': 'Jaunes',
    'effectParameter.greyGreens': 'Verts',
    'effectParameter.greyCyans': 'Cyans',
    'effectParameter.greyBlues': 'Bleus',
    'effectParameter.greyMagentas': 'Magentas',
    'effectParameter.greyIsTinted': 'Teinte',
    'effectParameter.greyTintColor': 'Couleur de teinte',
    'effectParameter.photoFilterGlass': 'Filtre',
    'effectParameter.photoFilterColor': 'Couleur',
    'effectParameter.photoFilterDensity': 'Densité',
    'effectParameter.vibranceAmount': 'Vibrance',
    'effectParameter.vibranceSaturation': 'Saturation',
    'effectParameter.inkMethod': 'Méthode',
    'effectParameter.redsCyan': 'Cyan (rouges)',
    'effectParameter.redsMagenta': 'Magenta (rouges)',
    'effectParameter.redsYellow': 'Jaune (rouges)',
    'effectParameter.redsBlack': 'Noir (rouges)',
    'effectParameter.yellowsCyan': 'Cyan (jaunes)',
    'effectParameter.yellowsMagenta': 'Magenta (jaunes)',
    'effectParameter.yellowsYellow': 'Jaune (jaunes)',
    'effectParameter.yellowsBlack': 'Noir (jaunes)',
    'effectParameter.greensCyan': 'Cyan (verts)',
    'effectParameter.greensMagenta': 'Magenta (verts)',
    'effectParameter.greensYellow': 'Jaune (verts)',
    'effectParameter.greensBlack': 'Noir (verts)',
    'effectParameter.cyansCyan': 'Cyan (cyans)',
    'effectParameter.cyansMagenta': 'Magenta (cyans)',
    'effectParameter.cyansYellow': 'Jaune (cyans)',
    'effectParameter.cyansBlack': 'Noir (cyans)',
    'effectParameter.bluesCyan': 'Cyan (bleus)',
    'effectParameter.bluesMagenta': 'Magenta (bleus)',
    'effectParameter.bluesYellow': 'Jaune (bleus)',
    'effectParameter.bluesBlack': 'Noir (bleus)',
    'effectParameter.magentasCyan': 'Cyan (magentas)',
    'effectParameter.magentasMagenta': 'Magenta (magentas)',
    'effectParameter.magentasYellow': 'Jaune (magentas)',
    'effectParameter.magentasBlack': 'Noir (magentas)',
    'effectParameter.whitesCyan': 'Cyan (blancs)',
    'effectParameter.whitesMagenta': 'Magenta (blancs)',
    'effectParameter.whitesYellow': 'Jaune (blancs)',
    'effectParameter.whitesBlack': 'Noir (blancs)',
    'effectParameter.neutralsCyan': 'Cyan (neutres)',
    'effectParameter.neutralsMagenta': 'Magenta (neutres)',
    'effectParameter.neutralsYellow': 'Jaune (neutres)',
    'effectParameter.neutralsBlack': 'Noir (neutres)',
    'effectParameter.blacksCyan': 'Cyan (noirs)',
    'effectParameter.blacksMagenta': 'Magenta (noirs)',
    'effectParameter.blacksYellow': 'Jaune (noirs)',
    'effectParameter.blacksBlack': 'Noir (noirs)',
    'effectParameter.takenMatte': 'A partir du calque',
    'effectParameter.mattedBy': 'Utiliser comme cache',
    'effectParameter.invertMatte': 'Inverser le cache',
    'effectParameter.matteCutsTheOriginal': 'Combiner cache et original',
    'effectParameter.premultiplyMatte': 'Prémultiplier le calque cache',
    'effectParameter.takeAlphaFrom': 'Alpha =',
    'effectParameter.takeRedFrom': 'Rouge =',
    'effectParameter.takeGreenFrom': 'Vert =',
    'effectParameter.takeBlueFrom': 'Bleu =',
    'effectParameter.minimaxOperation': 'Opération',
    'effectParameter.minimaxRadius': 'Rayon',
    'effectParameter.bulgeWidth': 'Rayon horizontal',
    'effectParameter.bulgeDown': 'Rayon vertical',
    'effectParameter.bulgeCenter': 'Centre',
    'effectParameter.bulgeHeight': 'Hauteur',
    'effectParameter.taperRadius': 'Évasement',
    'effectParameter.sphereRadius': 'Rayon',
    'effectParameter.sphereCenter': 'Centre',
    'effectParameter.twirlAngle': 'Angle',
    'effectParameter.twirlRadius': 'Rayon',
    'effectParameter.twirlCenter': 'Centre',
    'effectParameter.transformAnchor': "Point d'ancrage",
    'effectParameter.transformPosition': 'Position',
    'effectParameter.uniformScale': 'Échelle uniforme',
    'effectParameter.scaleHeight': "Hauteur d'échelle",
    'effectParameter.scaleWidth': "Largeur d'échelle",
    'effectParameter.skew': 'Oblique',
    'effectParameter.skewAxis': 'Axe oblique',
    'effectParameter.transformRotation': 'Rotation',
    'effectParameter.transformOpacity': 'Opacité',
    'effectParameter.pinAllEdges': 'Exclure les contours',
    'effectParameter.pinUpperLeft': 'Supérieur gauche',
    'effectParameter.pinUpperRight': 'Supérieur droit',
    'effectParameter.pinLowerLeft': 'Inférieur gauche',
    'effectParameter.pinLowerRight': 'Inférieur droit',
    'effectParameter.displacementLayer': 'Calque de référence',
    'effectParameter.displacedAcrossBy': 'Couche horizontale',
    'effectParameter.mostAcross': 'Horizontale maxi',
    'effectParameter.displacedDownBy': 'Couche verticale',
    'effectParameter.mostDown': 'Verticale maxi',
    'effectParameter.wrapPixelsAround': 'Reboucler',
    'effectParameter.magnifyShape': 'Forme',
    'effectParameter.magnifyCenter': 'Centre',
    'effectParameter.magnification': 'Zoom',
    'effectParameter.magnifyLink': 'Interdépendance',
    'effectParameter.magnifySize': 'Taille',
    'effectParameter.magnifyFeather': 'Contour progressif',
    'effectParameter.magnifyOpacity': 'Opacité',
    'effectParameter.magnifyBlend': 'Mode de transfert',
    'effectParameter.meshRows': 'Lignes',
    'effectParameter.meshColumns': 'Colonnes',
    'effectParameter.mesh': 'Maillage de distorsion',
    'effectParameter.mirrorCenter': 'Centre',
    'effectParameter.mirrorAngle': 'Angle',
    'effectParameter.shiftCenterTo': 'Décaler vers',
    'effectParameter.offsetBlend': 'Part de l\'original',
    'effectParameter.fieldOfView': "Angle d'ouverture (FOV)",
    'effectParameter.reverseLensDistortion':
        'Inverser la déformation de la lentille',
    'effectParameter.fovOrientation': "Orientation de l'angle d'ouverture",
    'effectParameter.viewCenter': 'Centre',
    'effectParameter.polarInterpolation': 'Interpolation',
    'effectParameter.polarConversion': 'Type de conversion',
    'effectParameter.rippleRadius': 'Rayon',
    'effectParameter.rippleCenter': 'Centre',
    'effectParameter.rippleConversion': 'Type de conversion',
    'effectParameter.rippleSpeed': 'Vitesse',
    'effectParameter.rippleWidth': 'Période',
    'effectParameter.rippleHeight': 'Amplitude',
    'effectParameter.ripplePhase': 'Phase',
    'effectParameter.warpStyle': 'Style de déformation',
    'effectParameter.warpAxis': 'Axe de déformation',
    'effectParameter.warpBend': 'Courbure',
    'effectParameter.horizontalDistortion': 'Distorsion horizontale',
    'effectParameter.verticalDistortion': 'Distorsion verticale',
    'effectParameter.waveType': 'Forme',
    'effectParameter.waveHeight': 'Amplitude',
    'effectParameter.waveWidth': 'Période',
    'effectParameter.waveDirection': 'Axe',
    'effectParameter.waveSpeed': 'Vitesse',
    'effectParameter.displacement': 'Déplacement',
    'effectParameter.displaceAmount': 'Quantité',
    'effectParameter.displaceSize': 'Taille',
    'effectParameter.displacePinning': 'Exclure',
    'effectParameter.wavePinning': 'Exclure',
    'effectParameter.wavePhase': 'Phase',
    'effectParameter.minimaxChannel': 'Couches',
    'effectParameter.minimaxDirection': 'Sens',
    'effectParameter.dontShrinkEdges': 'Ne pas réduire les contours',
    'effectParameter.colorToChange': 'Couleur à corriger',
    'effectParameter.matchingTolerance': 'Tolérance',
    'effectParameter.matchingSoftness': 'Lissage',
    'effectParameter.matchColors': 'Comparaison sur',
    'effectParameter.invertColorCorrectionMask': 'Inverser le masque',
    'effectParameter.changeFrom': 'Source',
    'effectParameter.changeTo': 'Cible',
    'effectParameter.changeWhat': 'Modifier',
    'effectParameter.changeBy': 'Mode de modification',
    'effectParameter.hueTolerance': 'Tolérance de teinte',
    'effectParameter.lightnessTolerance': 'Tolérance de luminosité',
    'effectParameter.saturationTolerance': 'Tolérance de saturation',
    'effectParameter.changeSoftness': 'Lissage',
    'effectParameter.viewCorrectionMatte': 'Afficher le masque de correction',
    'effectParameter.arithmeticOperator': 'Opérateur',
    'effectParameter.redValue': 'Rouge',
    'effectParameter.greenValue': 'Vert',
    'effectParameter.blueValue': 'Bleu',
    'effectParameter.clipResultValues': 'Écrêter le résultat',
    'effectParameter.mixRedRed': 'Rouge-Rouge',
    'effectParameter.mixRedGreen': 'Rouge-Vert',
    'effectParameter.mixRedBlue': 'Rouge-Bleu',
    'effectParameter.mixRedConstant': 'Rouge-Const',
    'effectParameter.mixGreenRed': 'Vert-Rouge',
    'effectParameter.mixGreenGreen': 'Vert-Vert',
    'effectParameter.mixGreenBlue': 'Vert-Bleu',
    'effectParameter.mixGreenConstant': 'Vert-Const',
    'effectParameter.mixBlueRed': 'Bleu-Rouge',
    'effectParameter.mixBlueGreen': 'Bleu-Vert',
    'effectParameter.mixBlueBlue': 'Bleu-Bleu',
    'effectParameter.mixBlueConstant': 'Bleu-Const',
    'effectParameter.monochrome': 'Monochrome',
    'effectParameter.amountToDecolor': 'Décoloration',
    'effectParameter.colorToLeave': 'Couleur à conserver',
    'effectParameter.leaveTolerance': 'Tolérance',
    'effectParameter.edgeSoftness': 'Lissage',
    'effectParameter.toneHighlights': 'Tons clairs',
    'effectParameter.toneMidtones': 'Tons moyens',
    'effectParameter.toneShadows': 'Tons foncés',
    'effectParameter.toneBlend': 'Part de l\'original',
    'effectParameter.mapGradient': 'Dégradé',
    'effectParameter.mapGradientBlend': 'Part de l\'original',
    'effectParameter.lumaKeyType': 'Masquer',
    'effectParameter.lumaThreshold': 'Seuil',
    'effectParameter.lumaTolerance': 'Tolérance',
    'effectParameter.lumaThin': 'Contour',
    'effectParameter.lumaFeather': 'Lissage',
    'effectParameter.unmultLifts': 'Suppression de halo coloré',
    'effectParameter.patternAnchor': 'Ancrage',
    'effectParameter.patternSizeFrom': 'Taille des cases',
    'effectParameter.patternCorner': 'Coin',
    'effectParameter.patternWidth': 'Largeur',
    'effectParameter.patternHeight': 'Hauteur',
    'effectParameter.patternFeatherWidth': 'Largeur du contour progressif',
    'effectParameter.patternFeatherHeight': 'Hauteur du contour progressif',
    'effectParameter.patternColor': 'Couleur',
    'effectParameter.patternOpacity': 'Opacité',
    'effectParameter.patternBlend': 'Mode de transfert',
    'effectParameter.gridBorder': 'Bordure',
    'effectParameter.gridInverted': 'Inverser la grille',
    'effectParameter.circleCenter': 'Centre',
    'effectParameter.circleRadius': 'Rayon',
    'effectParameter.circleEdge': 'Contour',
    'effectParameter.circleEdgeRadius': 'Rayon contour',
    'effectParameter.circleThickness': 'Epaisseur',
    'effectParameter.circleFeatherOuter': 'Contour progressif extérieur',
    'effectParameter.circleFeatherInner': 'Contour progressif intérieur',
    'effectParameter.circleInverted': 'Inverser le cercle',
    'effectParameter.vignetteCenter': 'Centre',
    'effectParameter.vignetteWidth': 'Largeur',
    'effectParameter.vignetteHeight': 'Hauteur',
    'effectParameter.vignetteFeather': 'Contour progressif',
    'effectParameter.fourPoint1': 'Point 1',
    'effectParameter.fourColor1': 'Couleur 1',
    'effectParameter.fourPoint2': 'Point 2',
    'effectParameter.fourColor2': 'Couleur 2',
    'effectParameter.fourPoint3': 'Point 3',
    'effectParameter.fourColor3': 'Couleur 3',
    'effectParameter.fourPoint4': 'Point 4',
    'effectParameter.fourColor4': 'Couleur 4',
    'effectParameter.fourBlend': 'Fondu',
    'effectParameter.fourJitter': 'Bougé',
    'effectParameter.beamStart': 'Point de départ',
    'effectParameter.beamEnd': 'Point final',
    'effectParameter.beamLength': 'Longueur',
    'effectParameter.beamTime': 'Cadence',
    'effectParameter.beamStartThickness': 'Epaisseur de départ',
    'effectParameter.beamEndThickness': 'Epaisseur finale',
    'effectParameter.beamSoftness': 'Lissage',
    'effectParameter.insideColor': 'Couleur interne',
    'effectParameter.outsideColor': 'Couleur externe',
    'effectParameter.beamInDepth': 'Perspective 3D',
    'effectParameter.overOriginal': 'Composite sur original',
    'effectParameter.ellipseCenter': 'Centre',
    'effectParameter.ellipseWidth': 'Largeur',
    'effectParameter.ellipseHeight': 'Hauteur',
    'effectParameter.ellipseThickness': 'Epaisseur',
    'effectParameter.sourceOpacity': 'Opacité de la source',
    'effectParameter.solidColor': 'Couleur',
    'effectParameter.solidOpacity': 'Opacité',
    'effectParameter.solidBlend': 'Mode de transfert',
    'effectParameter.unmultSoftness': 'Lissage',
    'effectParameter.unmultWhite': 'Niveau de blanc',
    'effectParameter.unmultBlack': 'Niveau de noir',
    'effectParameter.unmultGround': 'Couleur d\'arrière-plan',
    'effectParameter.mapBlackTo': 'Foncée',
    'effectParameter.mapWhiteTo': 'Claire',
    'effectParameter.amountToTint': 'Facteur',
    'effectParameter.fillColor': 'Couleur',
    'effectParameter.fillOpacity': 'Opacité',
    'effectParameter.rampStart': 'Point de départ',
    'effectParameter.rampStartColor': 'Couleur de départ',
    'effectParameter.rampEnd': "Point d'arrivée",
    'effectParameter.rampEndColor': "Couleur d'arrivée",
    'effectParameter.rampShape': 'Type',
    'effectParameter.rampScatter': 'Dispersion',
    'effectParameter.rampBlend': "Part de l'original",
    'effectParameter.effectOpacity': "Opacité de l'effet",
    'effectParameter.maskShape': 'Type de forme',
    'effectParameter.maskDraw': 'Tracer',
    'effectParameter.maskMode': 'Mode',
    'effectParameter.maskInverted': 'Inversé',
    'effectParameter.maskCenter': 'Centre',
    'effectParameter.maskWidth': 'Largeur',
    'effectParameter.maskHeight': 'Hauteur',
    'effectParameter.maskRotation': 'Rotation',
    'effectParameter.maskPath': 'Tracé',
    'effectParameter.maskFeather': 'Contour progressif du masque',
    'effectParameter.maskOpacity': 'Opacité du masque',
    'effectParameter.maskExpansion': 'Extension du masque',
    'effectParameter.cellKind': 'Motif cellulaire',
    'effectParameter.cellInverted': 'Inversion',
    'effectParameter.cellContrast': 'Contraste',
    'effectParameter.cellOverflow': 'Débordement',
    'effectParameter.cellDisperse': 'Dispersion',
    'effectParameter.cellSize': 'Taille',
    'effectParameter.cellOffset': 'Décalage',
    'effectParameter.linesCenter': 'Centre',
    'effectParameter.linesWidth': 'Largeur',
    'effectParameter.linesHeight': 'Hauteur',
    'effectParameter.linesCount': 'Nombre',
    'effectParameter.lineThickness': 'Epaisseur',
    'effectParameter.lineRandomness': 'Irrégularité',
    'effectParameter.lineTaper': 'Effilement',
    'effectParameter.linesAngle': 'Angle',
    'effectParameter.linesLength': 'Longueur',
    'effectParameter.linesSpacing': 'Espacement',
    'effectParameter.linesOffset': 'Décalage',
    'effectParameter.halftoneShape': 'Forme',
    'effectParameter.halftoneSize': 'Taille',
    'effectParameter.halftoneAngle': 'Angle',
    'effectParameter.halftoneOffset': 'Décalage',
    'effectParameter.halftoneInk': 'Encre',
    'effectParameter.dotColor': 'Couleur',
    'effectParameter.groundColor': 'Couleur d’arrière-plan',
    'effectParameter.groundOpacity': 'Opacité d’arrière-plan',
    'effectParameter.fractalType': 'Type fractal',
    'effectParameter.noiseInverted': 'Inversion',
    'effectParameter.noiseContrast': 'Contraste',
    'effectParameter.noiseBrightness': 'Luminosité',
    'effectParameter.noiseOverflow': 'Débordement',
    'effectParameter.noiseRotation': 'Rotation',
    'effectParameter.noiseUniformScaling': 'Échelle uniforme',
    'effectParameter.noiseScale': 'Échelle',
    'effectParameter.noiseScaleWidth': 'Largeur d’échelle',
    'effectParameter.noiseScaleHeight': 'Hauteur d’échelle',
    'effectParameter.turbulenceOffset': 'Décalage de turbulence',
    'effectParameter.perspectiveOffset': 'Décalage de la perspective',
    'effectParameter.complexity': 'Complexité',
    'effectParameter.subInfluence': 'Sous-influence (%)',
    'effectParameter.subScaling': 'Sous-échelle',
    'effectParameter.subRotation': 'Sous-rotation',
    'effectParameter.subOffset': 'Sous-décalage',
    'effectParameter.evolution': 'Évolution',
    'effectParameter.cycleEvolution': 'Évolution du cycle',
    'effectParameter.cycle': 'Cycle (en révolutions)',
    'effectParameter.randomSeed': 'Générateur aléatoire',
    'effectParameter.noiseAmount': 'Quantité',
    'effectParameter.useColorNoise': 'Par couleur',
    'effectParameter.chokeMatte': 'Dilaté-érodé',
    'effectParameter.edgeThickness': 'Epaisseur',
    'effectParameter.lightAngle': 'Angle de la lumière',
    'effectParameter.lightColor': 'Couleur',
    'effectParameter.lightIntensity': 'Intensité',
    'effectParameter.geometricSoftness1': 'Lissage géom. 1',
    'effectParameter.choke1': 'Dilaté-érodé 1',
    'effectParameter.greyLevelSoftness1': 'Lissage gris 1',
    'effectParameter.geometricSoftness2': 'Lissage géom. 2',
    'effectParameter.choke2': 'Dilaté-érodé 2',
    'effectParameter.greyLevelSoftness2': 'Lissage gris 2',
    'effectParameter.shadowColor': 'Couleur',
    'effectParameter.shadowOpacity': 'Opacité',
    'effectParameter.shadowDirection': 'Direction',
    'effectParameter.shadowDistance': 'Distance',
    'effectParameter.shadowSoftness': 'Lissage',
    'effectParameter.lightSource': 'Source de lumière',
    'effectParameter.projectionDistance': 'Distance de projection',
    'effectParameter.shadowRender': 'Rendu',
    'effectParameter.colorInfluence': 'Influence couleurs',
    'effectParameter.shadowOnly': 'Ombre seulement',
    'effectParameter.glowBasedOn': 'Couches',
    'effectParameter.glowThreshold': 'Seuil',
    'effectParameter.glowRadius': 'Rayon',
    'effectParameter.glowIntensity': 'Intensité',
    'effectParameter.compositeOriginal': 'Composite original',
    'effectParameter.glowOperation': 'Mode de fusion',
    'effectParameter.glowColors': 'Couleurs',
    'effectParameter.colorLooping': 'Cycle des couleurs',
    'effectParameter.colorLoops': 'Nombre de cycles',
    'effectParameter.colorPhase': 'Phase',
    'effectParameter.glowMidpoint': 'Milieu A-B',
    'effectParameter.glowColorA': 'Couleur A',
    'effectParameter.glowColorB': 'Couleur B',
    'effectParameter.glowDimensions': 'Dimensions',
    'effectParameter.posterizeLevel': 'Niveau',
    'effectParameter.blurLayer': 'A partir du calque',
    'effectParameter.maximumBlur': 'Maximum',
    'effectParameter.invertBlur': 'Inverser le flou',
    'effectParameter.textureLayer': 'Calque de texture',
    'effectParameter.lightDirection': 'Lumière',
    'effectParameter.edgeType': 'Type de contour',
    'effectParameter.edgeColor': 'Couleur du contour',
    'effectParameter.edgeBorder': 'Bordure',
    'effectParameter.edgeSharpness': 'Netteté du contour',
    'effectParameter.fractalInfluence': 'Influence de la fractale',
    'effectParameter.edgeScale': 'Échelle',
    'effectParameter.edgeStretch': 'Étirement largeur ou hauteur',
    'effectParameter.textureContrast': 'Contraste',
    'effectParameter.thresholdLevel': 'Niveau',
    'effectParameter.irisCenter': 'Centre de l\'étoile',
    'effectParameter.irisPoints': 'Pointes',
    'effectParameter.irisOuter': 'Rayon externe',
    'effectParameter.irisUsesInner': 'Utiliser le rayon interne',
    'effectParameter.irisInner': 'Rayon interne',
    'effectParameter.irisTurn': 'Rotation',
    'effectParameter.irisFeather': 'Contour progressif',
    'effectParameter.wipeCompletion': 'Pourcentage',
    'effectParameter.wipeSoftness': 'Lissage',
    'effectParameter.gradientLayer': 'Calque de référence',
    'effectParameter.invertGradient': 'Inverser la gradation',
    'effectParameter.wipeAngle': 'Angle',
    'effectParameter.wipeFeather': 'Contour progressif',
    'effectParameter.wipeStart': 'Angle initial',
    'effectParameter.wipeCenter': 'Centre',
    'effectParameter.wipeWay': 'Sens',
    'effectParameter.blindsDirection': 'Direction',
    'effectParameter.blindsWidth': 'Epaisseur',
    'effectParameter.shadowRedBalance': 'Balance rouge foncé',
    'effectParameter.shadowGreenBalance': 'Balance vert foncé',
    'effectParameter.shadowBlueBalance': 'Balance bleu foncé',
    'effectParameter.midtoneRedBalance': 'Balance rouge moyen',
    'effectParameter.midtoneGreenBalance': 'Balance vert moyen',
    'effectParameter.midtoneBlueBalance': 'Balance bleu moyen',
    'effectParameter.highlightRedBalance': 'Balance des tons rouges',
    'effectParameter.highlightGreenBalance': 'Balance des tons verts',
    'effectParameter.highlightBlueBalance': 'Balance des tons bleus',
    'effectParameter.preserveLuminosity': 'Préserver luminosité',
    'effectParameter.hlsHue': 'Teinte',
    'effectParameter.hlsLightness': 'Luminosité',
    'effectParameter.hlsSaturation': 'Saturation',
    'effectParameter.exposureChannels': 'Couches',
    'effectParameter.masterExposure': 'Exposition',
    'effectParameter.masterOffset': 'Décalage',
    'effectParameter.masterGammaCorrection': 'Correction Gamma',
    'effectParameter.redExposure': 'Exposition du rouge',
    'effectParameter.redOffset': 'Décalage Rouge',
    'effectParameter.redGammaCorrection': 'Correction Gamma rouge',
    'effectParameter.greenExposure': 'Exposition du vert',
    'effectParameter.greenOffset': 'Décalage Vert',
    'effectParameter.greenGammaCorrection': 'Correction Gamma vert',
    'effectParameter.blueExposure': 'Exposition du bleu',
    'effectParameter.blueOffset': 'Décalage Bleu',
    'effectParameter.blueGammaCorrection': 'Correction Gamma bleu',
    'effectParameter.bypassLinearLight':
        'Ignorer la conversion de lumière linéaire',
    'effectParameter.blackStretch': 'Point noir',
    'effectParameter.redPedestal': 'Plancher (rouge)',
    'effectParameter.redGain': 'Gain (rouge)',
    'effectParameter.greenPedestal': 'Plancher (vert)',
    'effectParameter.greenGain': 'Gain (vert)',
    'effectParameter.bluePedestal': 'Plancher (bleu)',
    'effectParameter.blueGain': 'Gain (bleu)',
    'effectChoice.basic': 'Simple',
    'effectChoice.clip': 'Écrêter',
    'effectChoice.softClamp': 'Verrou doux',
    'effectChoice.wrapBack': 'Boucle arrière',
    'effectChoice.bulge': 'Renflement',
    'effectChoice.twist': 'Torsion',
    'effectChoice.verticalDisplacement': 'Déplacement vertical',
    'effectChoice.horizontalDisplacement': 'Déplacement horizontal',
    'effectChoice.roughen': 'Rugueux',
    'effectChoice.roughenColor': 'Rugueux en couleur',
    'effectChoice.cut': 'Découpé',
    'effectChoice.spiky': 'Pointu',
    'effectChoice.rusty': 'Rouillé',
    'effectChoice.rustyColor': 'Rouillé en couleur',
    'effectChoice.photocopy': 'Photocopie',
    'effectChoice.photocopyColor': 'Photocopie en couleur',
    'effectChoice.turbulent': 'Turbulent',
    'effectChoice.bubbles': 'Bulles',
    'effectChoice.crystals': 'Cristaux',
    'effectChoice.plates': 'Plaques',
    'effectChoice.pillow': 'Coussin',
    'effectChoice.tubular': 'Tubulaire',
    'effectChoice.dots': 'Points',
    'effectChoice.diamonds': 'Losanges',
    'effectChoice.lines': 'Lignes',
    'effectChoice.oneColor': 'Une couleur',
    'effectChoice.pictureColors': 'Couleurs de l’image',
    'effectChoice.cyanMagentaYellow': 'CMJ',
    'effectChoice.ridged': 'Crêtes',
    'effectChoice.correctedLayer': 'Calque corrigé',
    'effectChoice.colorCorrectionMask': 'Masque de correction',
    'effectChoice.usingRgb': 'RVB',
    'effectChoice.usingHue': 'Teinte',
    'effectChoice.usingChroma': 'Chrominance',
    'effectChoice.changeHue': 'Teinte',
    'effectChoice.changeHueLightness': 'Teinte et luminosité',
    'effectChoice.changeHueSaturation': 'Teinte et saturation',
    'effectChoice.changeHueLightnessSaturation':
        'Teinte, luminosité et saturation',
    'effectChoice.rgb': 'RVB',
    'effectChoice.hls': 'TLS',
    'effectChoice.hue': 'Teinte',
    'effectChoice.lightness': 'Luminosité',
    'effectChoice.saturation': 'Saturation',
    'effectChoice.yiq': 'YIQ',
    'effectChoice.inPhaseChrominance': 'Chrominance phase',
    'effectChoice.quadratureChrominance': 'Chrominance quadrature',
    'effectChoice.fullOn': 'Tout',
    'effectChoice.fullOff': 'Néant',
    'effectChoice.full': 'Tout',
    'effectChoice.half': 'Moitié',
    'effectChoice.off': 'Aucune',
    'effectChoice.regularShadow': 'Normal',
    'effectChoice.glassEdge': 'Verre',
    'effectChoice.warming85': 'Filtre réchauffant (85)',
    'effectChoice.warmingLba': 'Filtre réchauffant (LBA)',
    'effectChoice.warming81': 'Filtre réchauffant (81)',
    'effectChoice.cooling80': 'Filtre refroidissant (80)',
    'effectChoice.coolingLbb': 'Filtre refroidissant (LBB)',
    'effectChoice.cooling82': 'Filtre refroidissant (82)',
    'effectChoice.redGlass': 'Rouge',
    'effectChoice.orangeGlass': 'Orange',
    'effectChoice.yellowGlass': 'Jaune',
    'effectChoice.greenGlass': 'Vert',
    'effectChoice.cyanGlass': 'Cyan',
    'effectChoice.blueGlass': 'Bleu',
    'effectChoice.violetGlass': 'Violet',
    'effectChoice.magentaGlass': 'Magenta',
    'effectChoice.sepiaGlass': 'Sépia',
    'effectChoice.deepRedGlass': 'Rouge foncé',
    'effectChoice.deepBlueGlass': 'Bleu foncé',
    'effectChoice.deepEmeraldGlass': 'Vert émeraude foncé',
    'effectChoice.deepYellowGlass': 'Jaune foncé',
    'effectChoice.underwaterGlass': 'Subaquatique',
    'effectChoice.customGlass': 'Personnalisé',
    'effectChoice.settingToColor': 'Par remplacement',
    'effectChoice.transformingToColor': 'Par transformation',
    'effectChoice.keyColors': 'Masquer',
    'effectChoice.keepColors': 'Conserver',
    'effectChoice.horizontalAndVertical': 'Horizontale et verticale',
    'effectChoice.horizontal': 'Horizontale',
    'effectChoice.vertical': 'Verticale',
    'effectChoice.minimum': 'Minimum',
    'effectChoice.maximum': 'Maximum',
    'effectChoice.bitsAnd': 'ET',
    'effectChoice.bitsOr': 'OU',
    'effectChoice.bitsXor': 'OU exclusif',
    'effectChoice.blockAbove': 'Masque supérieur',
    'effectChoice.blockBelow': 'Masque inférieur',
    'effectChoice.slice': 'Découpage',
    'effectChoice.minimumThenMaximum': 'Minimum puis maximum',
    'effectChoice.diagonal': 'Diagonale',
    'effectChoice.asymmetric': 'Asymétrique',
    'effectChoice.symmetric': 'Symétrique',
    'effectChoice.warpArc': 'Arc',
    'effectChoice.warpArcLower': 'Arc inférieur',
    'effectChoice.warpArcUpper': 'Arc supérieur',
    'effectChoice.warpArch': 'Arche',
    'effectChoice.warpBulge': 'Renflement',
    'effectChoice.warpShellLower': 'Coquille vers le bas',
    'effectChoice.warpShellUpper': 'Coquille vers le haut',
    'effectChoice.warpFlag': 'Drapeau',
    'effectChoice.warpWave': 'Onde',
    'effectChoice.warpFish': 'Poisson',
    'effectChoice.warpRise': 'Montée',
    'effectChoice.warpFisheye': 'Objectif 180°',
    'effectChoice.warpInflate': 'Dilatation',
    'effectChoice.warpTwist': 'Torsion',
    'effectChoice.warpSqueeze': 'Compression',
    'effectChoice.sine': 'Sinusoïdale',
    'effectChoice.squareWave': 'Rectangulaire',
    'effectChoice.sawtooth': 'Dents de scie',
    'effectChoice.circle': 'Circulaire',
    'effectChoice.semicircle': 'Semi-circulaire',
    'effectChoice.uncircle': 'Anticirculaire',
    'effectChoice.noise': 'Bruit',
    'effectChoice.smoothNoise': 'Bruit lissé',
    'effectChoice.clockwise': 'Horaire',
    'effectChoice.keyOutBrighter': 'Pixels plus clairs',
    'effectChoice.keyOutDarker': 'Pixels plus foncés',
    'effectChoice.keyOutSimilar': 'Pixels similaires',
    'effectChoice.keyOutDissimilar': 'Pixels différents',
    'effectChoice.offWhite': 'Blanc',
    'effectChoice.cornerPoint': 'Coin',
    'effectChoice.widthSlider': 'Curseur de largeur',
    'effectChoice.widthAndHeightSliders': 'Curseurs de largeur et hauteur',
    'effectChoice.edgeRadius': 'Rayon contour',
    'effectChoice.edgeThickness': 'Epaisseur',
    'effectChoice.edgeThicknessByRadius': 'Epaisseur selon rayon',
    'effectChoice.edgeFeatherByRadius':
        'Epaisseur - contour progressif selon rayon',
    'effectChoice.magnifyCircle': 'Cercle',
    'effectChoice.magnifySquare': 'Carré',
    'effectChoice.linkSize': 'Taille - zoom',
    'effectChoice.linkSizeAndFeather': 'Taille/contour progressif - zoom',
    'effectChoice.rectToPolar': 'Rect. -> polaire',
    'effectChoice.polarToRect': 'Polaire -> rect.',
    'effectChoice.offBlack': 'Noir',
    'effectChoice.counterclockwise': 'Antihoraire',
    'effectChoice.both': 'Aller-retour',
    'effectChoice.allEdges': 'Pourtour',
    'effectChoice.center': 'Centre',
    'effectChoice.leftEdge': 'Bord gauche',
    'effectChoice.topEdge': 'Bord supérieur',
    'effectChoice.rightEdge': 'Bord droit',
    'effectChoice.bottomEdge': 'Bord inférieur',
    'effectChoice.horizontalEdges': 'Bords horizontaux',
    'effectChoice.verticalEdges': 'Bords verticaux',
    'effectChoice.maximumThenMinimum': 'Maximum puis minimum',
    'effectChoice.color': 'Couleurs',
    'effectChoice.alphaAndColor': 'Alpha + couleurs',
    'effectChoice.black': 'Black',
    'effectChoice.replicate': 'Replicate',
    'effectChoice.reflect': 'Reflect',
    'effectChoice.wrapAround': 'Wrap Around',
    'effectChoice.spin': 'Rotation',
    'effectChoice.zoom': 'Zoom',
    'effectChoice.linearRamp': 'Linéaire',
    'effectChoice.radialRamp': 'Radial',
    'effectChoice.best': 'Optimal',
    'effectChoice.draft': 'Brouillon',
    'effectChoice.triangle': 'Triangle',
    'effectChoice.square': 'Carré',
    'effectChoice.pentagon': 'Pentagone',
    'effectChoice.hexagon': 'Hexagone',
    'effectChoice.heptagon': 'Heptagone',
    'effectChoice.octagon': 'Octogone',
    'effectChoice.nonagon': 'Ennéagone',
    'effectChoice.rect': 'Rectangle',
    'effectChoice.ellipse': 'Ellipse',
    'effectChoice.regularPolygon': 'Polygone régulier',
    'effectChoice.polygon': 'Polygone',
    'effectChoice.lasso': 'Lasso',
    'effectChoice.add': 'Addition',
    'effectChoice.subtract': 'Soustraction',
    'effectChoice.intersect': 'Intersection',
    'effectChoice.decagon': 'Décagone',
    'effectChoice.luminance': 'Luminance',
    'effectChoice.red': 'Rouge',
    'effectChoice.green': 'Vert',
    'effectChoice.blue': 'Bleu',
    'effectChoice.alpha': 'Alpha',
    'effectChoice.alphaChannel': 'Alpha',
    'effectChoice.colorChannels': 'Couleurs',
    'effectChoice.masterChannel': 'Couche principale',
    'effectChoice.individualChannels': 'Individuelle',
    'effectChoice.onTop': 'Devant',
    'effectChoice.behind': 'Derrière',
    'effectChoice.none': 'Aucun',
    'effectChoice.operationNormal': 'Normal',
    'effectChoice.inkRelative': 'Relative',
    'effectChoice.inkAbsolute': 'Absolue',
    'effectChoice.operationAdd': 'Ajouter',
    'effectChoice.operationMultiply': 'Produit',
    'effectChoice.operationScreen': 'Ecran',
    'effectChoice.operationOverlay': 'Incrustation',
    'effectChoice.operationSoftLight': 'Lumière douce',
    'effectChoice.operationHardLight': 'Lumière crue',
    'effectChoice.operationDarken': 'Obscurcir',
    'effectChoice.operationLighten': 'Eclaircir',
    'effectChoice.operationDifference': 'Différence',
    'effectChoice.operationHue': 'Teinte',
    'effectChoice.operationSaturation': 'Saturation',
    'effectChoice.operationColor': 'Couleur',
    'effectChoice.operationLuminosity': 'Luminosité',
    'effectChoice.operationColorDodge': 'Densité couleur -',
    'effectChoice.operationColorBurn': 'Densité couleur +',
    'effectChoice.operationExclusion': 'Exclusion',
    'effectChoice.originalColors': 'Originales',
    'effectChoice.abColors': 'A et B',
    'effectChoice.sawtoothAB': 'Dents de scie A>B',
    'effectChoice.sawtoothBA': 'Dents de scie B>A',
    'effectChoice.triangleABA': 'Triangle A>B>A',
    'effectChoice.triangleBAB': 'Triangle B>A>B',
    'selectionMode.replace': 'Nouvelle sélection',
    'selectionMode.add': 'Ajouter à la sélection',
    'selectionMode.subtract': 'Soustraire de la sélection',
    'selectionMode.intersect': 'Intersection avec la sélection',
    'shortcutAction.file-save': 'Enregistrer',
    'shortcutAction.file-save-as': 'Enregistrer sous',
    'shortcutAction.layer-visibility-solo': 'Solo du calque actif',
    'shortcutAction.canvas-zoom-in': 'Zoom avant',
    'shortcutAction.canvas-zoom-out': 'Zoom arrière',
    'cutCommands': 'Commandes de plan',
    'cutEndLine': 'Durée du plan',
    'shortcutAction.cut-new': 'Nouveau plan',
    'shortcutAction.cut-rename': 'Renommer le plan',
    'shortcutAction.cut-settings': 'Équipe du plan',
    'shortcutAction.effect-presets-manage': 'Gérer les préréglages',
    'shortcutAction.effects-from-project': 'Importer d’un autre projet',
    'shortcutAction.cut-end-line': 'Durée du plan',
    'cutOwnSetting': 'Réglages du plan',
    'mediaActions': 'Actions média',
    'mediaPoolEmpty': 'Aucun média',
    'mediaRename': 'Renommer le média',
    'mediaPlace': 'Placer',
    'mediaRelink': 'Relier',
    'mediaReadAgain': 'Actualiser depuis le fichier',
    'mediaMissingCount': '{n} fichiers multimédias introuvables',
    'mediaFindInFolder': 'Chercher dans un dossier',
    'mediaRelinkFound': '{m} sur {n} trouvés. Les relier ?',
    'mediaRemove': 'Supprimer le média',
    'mediaNewFolder': 'Nouveau dossier',
    'mediaSortByName': 'Trier par nom',
    'mediaRenameFolder': 'Renommer le dossier',
    'mediaDeleteFolder': 'Supprimer le dossier',
    'mediaFolderUp': 'Niveau supérieur',
    'mediaRegisterInProject': 'Conserver dans le fichier de projet',
    'mediaExportOriginal': 'Tel quel',
    'mediaExportWavNoAudio': "Cet élément n'a pas d'audio à exporter.",
    'mediaExportWavUnread':
        "Le son ne se lisait pas : aucun fichier n'a été écrit.",
    'mediaCarriedState': 'Dans le projet',
    'mediaReferencedState': 'Lié',
    'mediaViewPresets': 'Vue des préréglages',
    'mediaViewIcons': 'Vue en icônes',
    'mediaViewList': 'Vue en liste',
    'mediaLength': 'Durée',
    'mediaVideoFacts': 'Vidéo',
    'mediaAudioFacts': 'Audio',
    'mediaKindOfLayer': 'Type',
    'mediaSyncLayerName': 'Nom du calque',
    'mediaStart': 'Début',
    'mediaEnd': 'Fin',
    'mediaPagesTemplate': '{n} p.',
    'drawnPointsTemplate': '{n} points',
    'mediaPresetMenu': 'Préréglage de placement',
    'mediaPresetSpan': 'Début · Fin',
    'mediaPresetTitleTemplate': 'Préréglage de placement — {name}',
    'mediaSync': 'Synchroniser au préréglage',
    'mediaSyncTitleTemplate': 'Synchroniser — {name}',
    'mediaSyncFields': 'Champs à aligner — valeur du préréglage',
    'mediaSyncPlacesTemplate': 'Emplacements à aligner — {parting} sur {total} diffèrent',
    'mediaSyncSame': 'Identique',
    'mediaSyncApplyTemplate': 'Appliquer ({n})',
    'mediaSyncApplyAll': 'Appliquer à tous',
    'mediaSyncApplyAllTemplate': 'Appliquer à tous ({n})',
    'mediaMono': 'Mono',
    'mediaStereo': 'Stéréo',
    'mediaChannelsTemplate': '{n} canaux',
    'projectLegacyAssetsFolder':
        "Ce projet a encore un dossier {name} à côté de lui. Plus rien n'y "
        'est écrit — enregistrez une fois et ses médias passent dans le '
        'fichier de projet, ensuite le dossier peut être supprimé.',
    'mediaOpenInViewer': 'Ouvrir dans la visionneuse',
    'mediaOpenInSubViewer': 'Ouvrir dans la visionneuse secondaire',
    'mediaViewerEmpty': 'Rien à afficher',
    'mediaViewerOpenFile': 'Ouvrir un fichier',
    'mediaViewerCloseFile': 'Fermer le fichier',
    'mediaViewerLoadFailed': 'Impossible de lire ce fichier.',
    'mediaViewerCutTooLarge':
        'Trop grand pour être découpé en taille réelle dans la mémoire autorisée.',
    'mediaViewerCannotDisplay':
        'Ce type de média ne peut pas encore être affiché.',
    'mediaViewerNoPdfRenderer':
        'Pas de moteur PDF dans cette version — les pages PDF ne peuvent '
        'pas être affichées.',
    'mediaViewerNoVideoDecoder':
        'Pas de décodeur vidéo dans cette version — les films ne peuvent '
        'pas être affichés.',
    'mediaViewerNoCodecTemplate':
        'Ce film est en {codec}, que rien sur cet appareil ne sait lire. '
        'Converti en MP4 H.264 (4:2:0, 8 bits), il s’ouvre.',
    'mediaViewerHevcExtension':
        'Installer « Extensions vidéo HEVC » depuis le Microsoft Store '
        'l’ouvre aussi.',
    'mediaViewerNoAudioDecoder':
        'Ce son n\'a pas pu être lu — aucune forme d\'onde à afficher.',
    'unsupportedFileTitle': 'Fichier non pris en charge',
    'unsupportedFileMessageTemplate':
        'Des fichiers non pris en charge ont été détectés. Formats '
        'acceptés : {kinds}.',
    'mediaViewerSwap': "Échanger avec l'autre visionneuse",
    'mediaViewerRegisterAsset': 'Ajouter aux médias',
    'panelMediaViewer': 'Visionneuse',
    'panelMediaViewerSub': 'Visionneuse secondaire',
    'mediaRemoveInUse':
        'Ce média est utilisé. Le supprimer quand même ? Les calques et '
        'images placés seront supprimés.',
    'mediaUsesHeading': 'Utilisations',
    'panelCanvas': 'Canevas',
    'panelColor': 'Couleur',
    'colorViewWheel': 'Roue',
    'colorViewSquare': 'Carré',
    'colorViewRgb': 'Barres RVB',
    'colorViewHsv': 'Barres TSV',
    'transportIn': 'Entrée',
    'transportOut': 'Sortie',
    'transportToStart': 'Au début',
    'transportToEnd': 'À la fin',
    'transportLoop': 'Boucle',
    'transportOnce': 'Lire une fois',
    'transportPrevFrame': 'Image précédente',
    'transportNextFrame': 'Image suivante',
    'colorRecent': 'Récentes',
    'colorBackgroundSwap': 'Couleur de fond (toucher pour échanger)',
    'paletteViewCompact': 'Vue compacte',
    'paletteViewCards': 'Vue en cartes',
    'paletteNew': 'Nouvelle palette',
    'paletteNumberedTemplate': 'Palette {n}',
    'paletteMakeDefault': 'Définir par défaut',
    'paletteDuplicate': 'Dupliquer',
    'paletteExport': 'Exporter',
    'paletteBroughtTemplate': 'Palette « {name} » ajoutée.',
    'paletteDeleteTitle': 'Supprimer la palette',
    'paletteDeleteTemplate': 'Supprimer la palette « {name} » ?',
    'paletteRemoveCurrent': 'Retirer la couleur actuelle',
    'paletteLock': 'Verrouiller la palette',
    'paletteMore': 'Plus',
    'penPressureTitle': 'Pression du stylet',
    'brushDynamicsTitle': 'Réponse',
    'curveSourcePressure': 'Pression',
    'curveSourceTilt': 'Inclinaison',
    'curveSourceSpeed': 'Vitesse',
    'curveSourceRandom': 'Aléatoire',
    'curveMinimum': 'Min',
    'curveMaximum': 'Max',
    'curveTiltFlat': 'À plat',
    'curveTiltUpright': 'Droit',
    'onionCurrentDrawing': 'Dessin actuel',
    'audioLevelMeter': 'vumètre audio',
    'panelColorPalette': 'Palette',
    'panelMedia': 'Médias',
    'panelOnionSkin': "Pelure d'oignon",
    'panelStopwatch': 'Chronomètre',
    'panelShiage': 'Finition',
    'shiageView': 'Affichage',
    'shiageOneColour': 'Dessin d’une seule couleur',
    'shiageOneColourSwatch': 'Affiché en',
    'shiagePaper': 'Couleur du papier',
    'shiagePaperSwatch': 'Papier en',
    'shiageCheck': 'Contrôle',
    'shiageSemiTransparent': 'Pixels semi-transparents',
    'shiageTraceColours': 'Couleurs de trait restées',
    'shiageColours': 'Couleurs utilisées',
    'shiageGaps': 'Marquer les trous',
    'shiageGapThickness': 'Épaisseur des trous',
    'shiageFaintColours': 'Couleurs semi-transparentes : {n}',
    'panelEffects': 'Effets',
    'panelLayers': 'Calques',
    'layersViewAll': 'Afficher tous les cellulos',
    'layersViewNow': 'Afficher le cellulo actuel',
    'layersOrderDown': 'De haut en bas',
    'layersOrderUp': 'De bas en haut',
    'layersPicturesNone': 'Sans vignettes',
    'layersPicturesMedium': 'Vignettes moyennes',
    'layersPicturesLarge': 'Grandes vignettes',
    'railCollapseCels': 'Replier les cellulos',
    'railExpandCels': 'Déplier les cellulos',
    'stopwatchStart': 'Démarrer',
    'stopwatchStop': 'Arrêter',
    'stopwatchLap': 'Tour',
    'stopwatchReset': 'Remettre à zéro',
    'stopwatchApply': 'Appliquer au bloc',
    'stopwatchTimecode': 'Timecode',
    'panelToolSize': 'Taille de l\'outil',
    'toolSizeAlreadyThere': 'Cette taille existe déjà.',
    'panelStoryboard': 'Conte',
    'panelTimeline': 'Timeline',
    'timelines': 'Timelines',
    'cuts': 'Plans',
    'timelineNumberedTemplate': 'Timeline {n}',
    'timelineNew': 'Nouvelle timeline',
    'timelineRename': 'Renommer la timeline',
    'timelineDuplicate': 'Dupliquer la timeline',
    'timelineDelete': 'Supprimer la timeline',
    'panelTimesheet': 'Feuille de temps',
    'panelConte': 'Feuille de conte',
    'panelEnvelope': 'Enveloppe de plan',
    'commonRegister': 'Enregistrer',
    'commonNameField': 'Nom',
    'copyNameTemplate': 'Copie de {name}',
    'tipRegisterTitle': 'Enregistrer comme pointe',
    'panelToolLibrary': "Bibliothèque d'outils",
    'panelCollapseRegion': 'Réduire',
    'panelNewGroup': 'Nouveau groupe de panneaux',
    'panelRegionWidth': 'Largeur de la zone',
    'panelExpandRegion': 'Développer',
    'panelToolSettings': "Réglages de l'outil",
    'panelTools': 'Outils',
    'onionBeforeTint': 'Teinte avant',
    'onionAfterTint': 'Teinte après',
    'onionGhostColorHelp': 'Comment les fantômes sont colorés',
    'onionPegCountHelp': 'Ce que compte un cran',
    'onionPlacementHelp': 'Où se placent les fantômes',
    'onionStepBlocks': 'Blocs',
    'onionStepBlocksDrawings': 'Blocs (dessins)',
    'onionStepFrames': 'Images',
    'onionModeColors': 'Couleurs',
    'onionModeImages': 'Dessins',
    'onionPlacementOnTop': 'Au-dessus',
    'onionPlacementInPlace': 'Sur place',
    'onionPegBeforeTemplate': '{n} avant',
    'onionPegAfterTemplate': '{n} après',
    'shortcutTitle': 'Raccourcis clavier',
    'shortcutResetPreset': 'Réinitialiser le préréglage',
    'shortcutResetPresetTemplate':
        'Réinitialiser les touches du préréglage « {name} » ? Vos '
        'modifications seront perdues.',
    'shortcutFileImportedTemplate':
        '{taken} raccourcis importés dans le nouveau préréglage '
        '« {preset} » ({skipped} sans équivalent ici).',
    'shortcutPresets': 'Préréglages',
    'shortcutPresetNew': 'Nouveau préréglage',
    'shortcutPresetNameEmpty': 'Le nom du préréglage ne peut pas être vide.',
    'shortcutPresetDelete': 'Supprimer le préréglage',
    'shortcutPresetRename': 'Renommer le préréglage',
    'shortcutPresetDuplicate': 'Dupliquer le préréglage',
    'shortcutPresetExport': 'Exporter le préréglage',
    'shortcutPresetBroughtTemplate':
        'Préréglage de raccourcis « {name} » ajouté.',
    'shortcutPresetDeleteTemplate': 'Supprimer le préréglage « {name} » ?',
    'shortcutFileUnreadableTemplate':
        '{name} : aucun raccourci lisible dans ce fichier.',
    'shortcutResetToDefault': 'Rétablir le défaut',
    'shortcutUnassign': 'Retirer le raccourci',
    'shortcutRecordNew': 'Enregistrer un nouveau raccourci',
    'shortcutRecordOver': 'Modifier ce raccourci',
    'shortcutTouch': 'Raccourci tactile',
    'shortcutSearch': 'Rechercher une action',
    'shortcutSearchByKey': 'Rechercher un raccourci',
    'shortcutSearchByKeyClear': 'Effacer la recherche de raccourci',
    'shortcutBoardKorean': 'Coréen',
    'shortcutFilterClear': 'Effacer le filtre',
    'shortcutFoundTemplate': '{what} — {n} trouvé(s)',
    'shortcutSoughtKeyTemplate': 'Touche {key}',
    'shortcutConflictBanner':
        'Certaines actions partagent la même touche — les assignations '
        'surlignées entrent en conflit.',
    'shortcutClashKeepTemplate':
        'Garder {key} pour {name} seul — retiré de {others}',
    'shortcutRecordingHint': 'Appuyez sur des touches… (Échap annule)',
    'playbackMode': 'Mode de lecture',
    'playbackModeSkipFrames': 'Sauter des images',
    'playbackModeEveryPicture': 'Toutes les images',
    'playbackModeRenderFirst': 'Rendu avant lecture',
    'playbackDroppedCount': '{n} sautées',
    'playbackDroppedCountOne': '{n} sautée',
    'playbackSilentCount': '{n} sons muets',
    'playbackSilentCountOne': '{n} son muet',
    'playbackOutputRefused': "Pas de son — la sortie ne s'est pas ouverte.",
    'soundCannotPlay.missing': 'Lecture impossible — le fichier est introuvable.',
    'soundCannotPlay.notReadYet':
        "Lecture impossible pour l'instant — le fichier n'a pas pu être lu (une copie cloud est peut-être encore en téléchargement).",
    'soundCannotPlay.format':
        'Lecture impossible — aucun décodeur ne lit ce format.',
    'soundCannotPlay.conform':
        'Lecture impossible — la conversion pour la lecture a échoué.',
    'soundCannotPlay.deviceRate':
        "Lecture impossible — impossible de l'amener à la fréquence d'échantillonnage de la sortie.",
    'playbackStop': 'Arrêter',
    'sheetPreviousPage': 'Page précédente',
    'sheetNextPage': 'Page suivante',
    'sheetPageDrag': 'Page (glisser)',
    'autosaveTitle': 'Sauvegarde automatique',
    'autosaveEvery': 'Toutes les',
    'autosaveSectionHelp':
        'Enregistre le projet à intervalle régulier : un plantage ou une batterie vide ne coûte au plus que cet intervalle de travail.',
    'autosaveSwitchHelp':
        'Désactivé, le projet ne change qu\'à l\'enregistrement, et un plantage coûte tout ce qui a suivi.',
    'appContainerTitle': 'Conteneur de l\'application',
    'appContainerHelp':
        'Ce que l\'application garde en dehors de vos fichiers de projet : réglages et pointes de pinceau, les médias et l\'audio qu\'un import a apportés et qu\'aucun enregistrement n\'a encore absorbés, et un journal de diagnostic.',
    'commonMinutesShort': ' min',
    'exExport': 'Exporter',
    'exAddToQueue': 'Ajouter à la file',
    'exImage': 'Image',
    'exVideo': 'Vidéo',
    'exCels': 'Cellulos',
    'exSimpleCels': 'Cellulos simples',
    'exAeScript': 'Script AE',
    'exFormat': 'Format',
    'exOptions': 'Options',
    'exNaming': 'Nommage',
    'exScope': 'Portée',
    'exQuality': 'Qualité',
    'exCodec': 'Codec',
    'exBitrate': 'Débit',
    'exChannels': 'Canaux',
    'exCompression': 'Compression',
    'exAlpha': 'Alpha',
    'exAlphaStraight': 'Directe',
    'exAlphaPremultiplied': 'Prémultipliée',
    'exWebpLossless': 'Sans perte',
    'exWebpLossy': 'Avec perte',
    'exAudio': 'Audio',
    'exHandOverDeclined': 'Non transmis — les fichiers exportés ont été abandonnés.',
    'exHandOverPending': 'Les fichiers exportés n’ont pas encore été transmis.',
    'exHandOverPickAgain': 'Choisir à nouveau',
    'exHandOverDiscard': 'Abandonner',
    'exSavePreset': 'Enregistrer le préréglage',
    'exPresetNameEmpty': 'Le nom du préréglage ne peut pas être vide.',
    'exBaseName': 'Nom de base',
    'exSuffix': 'Suffixe',
    'exSuffixLabel': 'Étiquette',
    'exSuffixTip':
        'Ce qui termine le nom du fichier. Par l\'étiquette, chaque correction '
        'a ses lettres et un original aucune. Ex. : A1e.png, A1.png',
    'exPrefix': 'Préfixe',
    'exLayDirection': 'Poser une direction sur ce dessin',
    'exLayGuides': 'Repères',
    'exCelFormat': 'Format des cellulos',
    'exTimesheetFormat': 'Format de la feuille de temps',
    'exEnvelopeFormat': 'Format de l\'enveloppe de plan',
    'exVideoFormat': 'Format vidéo',
    'exWrittenCount': '{n} fichiers',
    'exWrittenCountOne': '{n} fichier',
    'noticeExportNoPicture':
        'Aucune ligne active n\'a de dessin pour ce cellulo',
    'noticeExportNotPlaced': 'Ce dessin n\'est pas sur la timeline',
    'noticeExportSameName': 'Une ligne du même nom exporte déjà ce dessin',
    'exShare': 'Partager',
    'noticeShareDidNotOpen': 'La fenêtre de partage ne s\'est pas ouverte',
    'noticeShareTooMany': 'Trop de fichiers pour la fenêtre de partage',
    'exDigits': 'Chiffres',
    'exApplyLayerFx': 'FX de calque',
    'exMuxSeMix': 'Intégrer le mixage SE dans la vidéo',
    'exXdtsInk': "Sortie de l'encre",
    'exTdtsNewFile': 'Nouveau fichier',
    'exTdtsAsTab': 'Nouvel onglet',
    'exTabTakenTitle': 'Un onglet de ce nom existe',
    'exTabTakenBody':
        'Le fichier choisi a déjà un onglet « {tab} ». Le remplacer, ou en ajouter un autre ?',
    'exTabAddAnother': 'En ajouter un autre',
    'xdtsViewerSheetTemplate': 'XDTS Viewer {paper} {seconds} s',
    'exLabel': 'Étiquette',
    'exApply': 'Appliquer',
    'exKinds': 'Types à exporter',
    'exLayerFilter': 'Calques',
    'exSelBase': 'Base',
    'exCelsLayersOut': 'Calques à exporter',
    'exSelAttach': 'Attaches',
    'exSelSheet': 'Feuille seule',
    'exSelDirection': 'Direction',
    'exSelCustom': 'Personnalisé',
    'exPaperLabel': 'Papier',
    'exTakeLatest': 'Dernière',
    'exFolders': 'Dossiers',
    'exNameParts': 'Nom',
    'exFoldersTip':
        'Crée un dossier pour chaque nom choisi et y écrit, imbriqués '
        'projet › plan › calque. Ex. : Projet/Plan/A/A1.png',
    'exNamePartsTip':
        'Met les noms choisis dans le nom du fichier : projet_plan_, puis '
        'le nom du calque collé au numéro du cellulo. Ex. : Projet_Plan_A1.png',
    'exCutFolderHeld': 'Un export du projet entier crée un dossier par plan.',
    'exTarget': 'Cible',
    'exLayer': 'Calque',
    'exCelCount': '{n} cellulos',
    'exCelCountOne': '{n} cellulo',
    'exUnnamedCels': '{n} cellulos sans nom ne sont pas exportés',
    'exUnnamedCelsOne': '{n} cellulo sans nom n’est pas exporté',
    'exProject': 'Projet',
    'exCut': 'Plan',
    'exWhite': 'Blanc',
    'exBlack': 'Noir',
    'exBackground': 'Fond',
    'exOnScreen': 'À l\'écran',
    'exStratumPaper': 'Papier',
    'exStratumForm': 'Formulaire',
    'exStratumContent': 'Texte',
    'exStratumPicture': 'Images',
    'exStratumInk': 'Encre',
    'exLeftOutOfTheFile': 'Tout n’a pas pu être conservé dans le fichier.',
    'exNoCels': '(aucun cellulo)',
    'exNoCuts': '(aucun plan)',
    'exPresets': 'Préréglages',
    'exQueue': 'File d\'attente',
    'exSize': 'Taille',
    'exCelSize': 'Taille des cellulos',
    'exCutSize': 'Taille du plan',
    'exRealSheet': 'Feuille réelle',
    'imNotTvpp': 'Ce fichier ne peut pas être lu comme un projet TVPaint.',
    'imNotClip':
        'Ce fichier ne peut pas être lu comme un fichier CLIP STUDIO PAINT.',
    'imLeftBehind': 'Tout n’a pas pu être importé tel quel.',
    'imWarningCount': '{n} avertissements',
    'imWarningCountOne': '{n} avertissement',
    'imFileUnreadable':
        'Le fichier n\'a pas pu être lu — s\'il est dans le cloud, réessayez '
        'dans un instant.',
    'imNotFoundTemplate': 'Introuvable : {path}',
    'importWarning.stagedCopy':
        'Ouvert via une copie temporaire, le fichier n\'ayant pas pu être lu '
        'sur place — signalez-le si vous voyez ce message.',
    'importWarning.soundMissing':
        'Le fichier son n\'est pas à cet emplacement : {path}',
    'importWarning.celUnreadable':
        '{file} : impossible de lire l\'image — {detail}',
    'importWarning.fileUnreadable':
        '{file} : impossible de lire le fichier — {detail}',
    'importWarning.celLeftOutUnread':
        '{place} : laissé de côté — le dessin ne se lisait pas',
    'importWarning.soundLeftOutUnread':
        '{name} : laissé de côté — le son ne se lisait pas',
    'importWarning.frameLeftOutRefused':
        '{place} : laissé de côté — la carte graphique n\'a pas pu le dessiner',
    'importWarning.psdBitDepth': 'Document {depth} bits ramené à 8 bits.',
    'importWarning.psdVectorMask': '{name} : masque vectoriel ignoré.',
    'importWarning.psdExtraChannels':
        'Canaux supplémentaires du document ignorés.',
    'importWarning.psd32Bit':
        'Les données de canal prédites en 32 bits ne sont pas prises en '
        'charge.',
    'importWarning.psdDuotone': 'Bichromie lue en niveaux de gris.',
    'importWarning.psdMultichannel':
        'Multicanal lu en niveaux de gris de son premier canal.',
    'importWarning.psdIndexedNoPalette':
        'Couleurs indexées sans palette lues en niveaux de gris.',
    'importWarning.psdCmyk':
        'CMJN converti en RVB sans profil — les couleurs changent.',
    'importWarning.psdLab':
        'Lab converti en RVB sans profil — les couleurs changent.',
    'importWarning.clippingNotApplied': '{name} : masque d\'écrêtage non appliqué.',
    'importWarning.layerEffectsNotApplied': '{name} : effets de calque non appliqués.',
    'importWarning.layerMaskNotApplied': '{name} : masque de fusion non appliqué.',
    'importWarning.trackMatteNotApplied': '{name} : cache par piste non appliqué.',
    'importWarning.passThroughNotApplied': '{name} : mode « Transfert » non appliqué.',
    'importWarning.lockNotImported': '{name} : importé déverrouillé.',
    'importWarning.borderTypeAsRepeatEdgePixels':
        '{name} : Border Type Reflect et Wrap Around n\'existent pas dans After Effects — exportés en « Répéter les pixels du contour ».',
    'importWarning.borderTypeAsBlack':
        '{name} : Flou directionnel et Flou radial d\'After Effects n\'ont pas de Border Type — exportés en Black.',
    'importWarning.maskModeAsItOpens':
        '{name} : After Effects ne peut pas animer le Mode ni l\'option Inversé d\'un masque — exportés avec la valeur de la première image.',
    'importWarning.gradientMapAsTritone':
        '{name} : le Trichrome d\'After Effects n\'a que trois couleurs — la Courbe de transfert de dégradé a été exportée avec celles de ses extrémités et de son milieu.',
    'importWarning.lensBlurAsHardAndWhite':
        '{name} : le Flou objectif appareil photo d\'After Effects n\'a ni lissage, ni aberration chromatique, ni couleur préservée des tons clairs — exporté sans eux.',
    'importWarning.vignetteAsCircle':
        '{name} : le Cercle d\'After Effects n\'a qu\'un rayon — l\'ellipse du Vignettage a été exportée comme un cercle.',
    'importWarning.tdtsHasNoSuchTerm':
        '{name} : l\'instruction « {term} » n\'a pas de numéro dans le TDTS — non écrite.',
    'importWarning.tdtsHasTermByStrength':
        '{name} : le TDTS n\'a « {term} » que par intensité — non écrit là où aucune n\'est choisie.',
    'importWarning.tdtsHasNoWritingBeside':
        '{name} : le TDTS n\'a pas de place pour le texte et le A → B d\'une instruction — non écrits.',
    'importWarning.tdtsHandedOverLacks':
        '{name} : aucun des fichiers choisis n\'a de feuille de ce plan — exporté dans un nouveau fichier.',
    'importWarning.xdtsTermToeiLacks':
        '{name} : la feuille numérique de Toei n\'a pas l\'instruction « {term} » — elle y apparaît comme un fondu sans nom.',
    'importWarning.xdtsTermToeiHasByStrength':
        '{name} : la feuille numérique de Toei n\'a « {term} » que par intensité — sans intensité choisie, elle y apparaît comme un fondu sans nom.',
    'importWarning.psdBlend':
        '{name} : le mode de fusion « {mode} » n\'a pas d\'équivalent — réglé '
        'sur normal.',
    'importWarning.folderNoCutNumber':
        'Aucun numéro de plan dans le nom du dossier.',
    'importWarning.tvpMuted':
        '{file} : la piste était muette — son son est tout de même lié.',
    'importWarning.tvpBlend':
        '{name} : le mode de fusion « {mode} » n\'a pas d\'équivalent dans '
        'Anicel — importé en normal.',
    'importWarning.tvppHoldNoDrawing':
        '{name} : le maintien à l\'image {frame} n\'a aucun dessin à '
        'reprendre.',
    'importWarning.tvppChunkBroken':
        'Clip {n} : la chaîne de blocs s\'est rompue à @{at} — tout ce qui '
        'suit est abandonné.',
    'importWarning.clipRead':
        'Une partie du fichier n\'a pas pu être suivie : {detail}',
    'importWarning.clipLightTable':
        'Images de référence de la table lumineuse non importées ({count}).',
    'importWarning.clipFps':
        'Les timelines n\'ont pas la même cadence — le projet prend celle de '
        'la première, {fps} i/s.',
    'importWarning.clipUnplaced':
        '{name} : {count} cellulo(s) ne figurent sur aucune timeline — non '
        'importé(s).',
    'importWarning.clipNoSuchCel':
        '{name} : {count} clé(s) désignent un cellulo absent du dossier.',
    'importWarning.clipCelLayers':
        '{name} : les calques de ses cellulos sont devenus des rangées — par '
        'leur nom quand d\'autres cellulos le partagent, sinon selon leur '
        'place depuis le haut ; leurs noms et leurs dossiers ne sont pas '
        'conservés.',
    'importWarning.clipSpread':
        '{name} : dans {count} cellulo(s), l\'opacité ou le mode de fusion '
        'd\'un dossier a été donné à chacun de ses calques — là où ils se '
        'chevauchent, le rendu peut différer.',
    'importWarning.clipLineOrder':
        '{name} : dans {count} cellulo(s), deux calques se superposent dans '
        'l\'ordre inverse de CLIP STUDIO — là où ils se chevauchent, le '
        'rendu peut différer.',
    'importWarning.clipVector':
        '{name} : calque vectoriel — dessiné au stylo rond ; la forme et la '
        'texture du pinceau ne sont pas reprises.',
    'importWarning.clipVectorUnread':
        '{name} : {count} traits vectoriels d’un type illisible — non '
        'dessinés.',
    'importWarning.clipSound': '{name} : calque son non importé.',
    'importWarning.clipSoundMissing':
        "{name} : son son n'est pas dans le fichier — il n'est pas joué.",
    'importWarning.clipSoundSpeed':
        '{name} : CLIP STUDIO le joue à une autre vitesse — il est joué ici à '
        'la sienne.',
    'importWarning.clipSoundVolume':
        '{name} : son volume change au cours du clip — réglé sur celui du '
        'début du clip.',
    'importWarning.clipCurve':
        '{name} : des clés suivent une courbe que cette importation ne lit '
        'pas — le calque va en ligne droite entre elles.',
    'importWarning.unsupportedLayerKind':
        "{name} : ce type de calque n'est pas pris en charge.",
    'importWarning.clipBlend':
        '{name} : le mode de fusion {mode} n\'a pas d\'équivalent — réglé '
        'sur normal.',
    'importWarning.clipNotColour':
        '{name} : calque gris ou monochrome — non dessiné.',
    'importWarning.clipTransform':
        '{name} : l\'échelle ou la rotation de l\'image n\'est pas appliquée.',
    'importWarning.clipTextUnread':
        '{name} : un texte dont les réglages sont illisibles — non importé.',
    'importWarning.clipTextAlign':
        '{name} : lignes alignées d\'une façon que cette application ne sait '
        'pas composer — affichées telles que CLIP STUDIO les a dessinées, et '
        'alignées d\'une seule façon une fois modifiées.',
    'importWarning.clipTextSpacing':
        '{name} : interlignes inégaux — affichés tels que CLIP STUDIO les a '
        'dessinés, et égalisés une fois modifiés.',
    'importWarning.clipTextDistorted':
        '{name} : un texte déformé — affiché tel que CLIP STUDIO l\'a '
        'dessiné, et composé sans déformation une fois modifié.',
    'importWarning.clipTextSetHere':
        '{name} : un texte composé par cette application — l\'image qu\'en a '
        'faite CLIP STUDIO n\'est pas dans le fichier, ou n\'a pas pu être lue.',
    'importWarning.brushPackUnreadable':
        'Ce fichier ne peut pas être lu comme un fichier de pinceaux Anicel.',
    'importWarning.brushPackNotOurs':
        'Ce fichier n’est pas un fichier de pinceaux Anicel.',
    'importWarning.brushPackNewer':
        'Ce fichier de pinceaux a été écrit par une version plus récente '
        'd’Anicel (format {version}) ; cette version lit jusqu’au format '
        '{readable}.',
    'importWarning.brushPackEmpty':
        'Ce fichier de pinceaux ne contient aucun pinceau.',
    'importWarning.brushPackDamaged':
        'Ce fichier de pinceaux est endommagé et n’a pas pu être lu.',
    'importWarning.abrTooShort':
        'Fichier trop court pour être un fichier ABR.',
    'importWarning.abrOldVersion':
        'La version ABR {version} (époque de Photoshop 6) n’est pas encore '
        'prise en charge ; réenregistrez les pinceaux avec un Photoshop récent.',
    'importWarning.abrUnknownVersion':
        'Fichier ABR non pris en charge (version {version}).',
    'importWarning.abrCorruptSection': 'Longueur de section ABR corrompue.',
    'importWarning.abrNoBrushes': 'Aucun pinceau trouvé dans le fichier ABR.',
    'importWarning.sutUnreadable':
        'Ce fichier n’est pas un pinceau CLIP STUDIO lisible ({error}).',
    'importWarning.sutNoBrushData':
        'Aucune donnée de pinceau CLIP STUDIO trouvée dans ce fichier.',
    'importWarning.brushNothingImportable':
        'Le fichier ne contient aucun pinceau importable.',
    'importWarning.tvpxNoPanel':
        'Aucun panneau personnalisé TVPaint trouvé dans ce fichier.',
    'fileType.anicel': 'Projet Anicel',
    'fileType.wav': 'Audio WAV',
    'fileType.anibrush': 'Pinceau Anicel',
    'fileType.anipreset': 'Préréglage Anicel',
    'fileType.anisettings': 'Préférences Anicel',
    'exclusionReason.processSubfolder': 'sous-dossier de process (archive)',
    'exclusionReason.unrecognized': 'non reconnu',
    'exclusionReason.excludedName': 'nom exclu',
    'exclusionReason.memoText': 'texte de mémo',
    'exclusionReason.insertionLettersOff': 'lettres d\'intercalage désactivées',
    'exFrameCount': '{n} images',
    'exFrameCountOne': '{n} image',
    'exPageCount': '{n} pages',
    'exPageCountOne': '{n} page',
    'exFileCount': '{n} fichiers',
    'exFileCountOne': '{n} fichier',
    'exJobCount': '{n} tâches',
    'exJobCountOne': '{n} tâche',
    'exContePageCount': '{n} pages de conte',
    'exContePageCountOne': '{n} page de conte',
    'exCancelledAfterTemplate': 'Export annulé après {count}.',
    'exCancelledVideoTemplate': 'Export annulé après {count} (vidéo partielle conservée).',
    'exCancelled': 'Export annulé.',
    'exDoneTemplate': 'Exporté : {count}.',
    'exDoneSkippedTemplate': 'Exporté : {count} ({skipped} vides ignorés).',
    'exDoneFileTemplate': 'Exporté : {name}.',
    'exDoneVideoTemplate': 'Vidéo exportée ({count}).',
    'exDoneConteDocumentTemplate': 'Exporté : {name} ({count}).',
    'exNothingInFrame': 'Rien à exporter (image vide).',
    'exFailedTemplate': 'Échec de l\'export : {error}',
    'exQueueRestTemplate': 'File : {count} terminé{failed}{rest}.',
    'exQueueFailedTemplate': ', {n} en échec',
    'exQueueRestKept': ', le reste est conservé',
    'exFileLabel': 'Fichier',
    'exOrderAsksFirst': 'Choisit l’emplacement, puis exporte',
    'exOrderAsksAfter': 'Exporte, puis choisit l’emplacement',
    'exOrderAsksFirstOffDrive':
        'Choisit l’emplacement, puis exporte · Google Drive ne peut pas être choisi',
    'exSeMuxedTemplate': 'SE intégré · {codec}',
    'exVectorPdf': 'PDF vectoriel',
    'exFxOn': 'FX activés',
    'exFxOff': 'FX désactivés',
    'exFxBasic': 'FX de base seuls',
    'exFxBasicOnly': 'Base seule',
    'exTabSequence': 'Séquence',
    'exSizeCamera': 'Caméra',
    'exSizeCanvas': 'Canevas',
    'exPageImage': 'Image de page',
    'exSaveCurrent': '+ Enregistrer l\'actuel',
    'exRenderQueue': 'File de rendu',
    'exRenderAll': 'Tout rendre',
    'exJobQueued': 'En attente',
    'exJobDone': 'Terminé',
    'exJobFailed': 'Échec',
    'exJobCancelled': 'Annulé',
    'exJobTemplate': 'Tâche {id} · {tab}',
    'exIncludeAll': 'Tous',
    'exCutsIncludedTemplate': '{n} / {total} plans',
    'exNeedsFfmpeg': 'Nécessite FFmpeg dans le PATH de cette machine.',
    'exCheckingEncoders': 'Vérification des encodeurs de cette machine…',
    'exNotInThisBuild': 'Pas encore disponible dans cette version.',
    'exBitrateAuto': 'Auto',
    'exGifPalette': 'Palette',
    'exGifColors': 'Couleurs',
    'exGifDither': 'Tramage',
    'exGifLoop': 'Boucle',
    'exGifOctree': 'Octree',
    'exGifNeural': 'Neuronal',
    'exGifBlackWhite': 'Noir et blanc',
    'exGifForever': 'Toujours',
    'exGifPlays': '{n}×',
    'exGifPlaysOne': '{n}×',
    'exCanvasTemplate': 'Canevas {size}',
    'exCanvasPerCut': 'Canevas (par plan)',
    'imImport': 'Importer',
    'imKeepSuffix': 'Retenir le suffixe',
    'imKeepSuffixOfTemplate': 'Retenir le suffixe « {letters} »',
    'imSuffixIsTemplate': 'Suffixe « {letters} » = {correction}',
    'imSelectAll': 'Tout sélectionner',
    'imFile': 'Fichier',
    'imInto': 'Vers',
    'imFit': 'Ajuster',
    'imModified': 'Modifié',
    'imSize': 'Taille',
    'imResolution': 'Résolution',
    'imExcluded': 'Exclu',
    'imPlaceTitleTemplate': 'Placer — {name}',
    'imModeKeep': 'Intégrer',
    'imModeReference': 'Lier',
    'imBake': 'Pixelliser',
    'imOptions': 'Options',
    'imBundle': 'Groupe',
    'imEmptyBundle': 'Groupe vide',
    'imBundleCountTemplate': '{n} groupes',
    'imBundleRows': '{n} lignes',
    'imBundleRowsOne': '{n} ligne',
    'imBundleNumber': 'Numéro',
    'imLetOutOfBundle': 'Dégrouper',
    'imIntoThatCutTemplate': 'Plan existant {name}',
    'imIntoOneOfThoseCutsTemplate': 'N° {place} sur {count} : plan {name}',
    'imIntoNewCutTemplate': 'Nouveau plan {name}',
    'imIntoCutsNewFolder': 'Nouveau dossier du plan actuel',
    'imIntoMediaNewFolder': 'Nouveau dossier des médias',
    'imFolderHasNoFileTemplate':
        '{name} : aucun fichier directement dans ce dossier.',
    'imPictureAndSound': 'Image + son',
    'imPictureOnly': 'Image seule',
    'imSoundOnly': 'Son seul',
    'imRunSpanTemplate': '{first}–{last} ({n})',
    'imRateTitleTemplate': 'Vidéo {movie} · projet {project}',
    'imRateBody':
        'La vidéo et le projet ne tournent pas tout à fait à la même '
        'vitesse. Que faut-il accorder ?',
    'imRateKeepTemplate': 'Garder {project}',
    'imRateKeepTipTemplate':
        'L\'image et le son restent ensemble, et s\'écartent des images de '
        'la vidéo d\'une image toutes les {seconds} secondes environ.',
    'imRateFitMovieTemplate': 'Accorder la vidéo à {project}',
    'imRateFitSoundTemplate': 'Accorder le son à {project}',
    'imRateFitTipPictureAndSound':
        'Intègre l\'image et le son de la vidéo réécrits à la vitesse du '
        'projet (0,1 % d\'écart) — image pour image avec la vidéo.',
    'imRateFitTipPicture':
        'Intègre l\'image de la vidéo réécrite à la vitesse du projet '
        '(0,1 % d\'écart) — image pour image avec la vidéo.',
    'imRateFitTipSound':
        'Intègre le son de la vidéo réécrit à la vitesse du projet '
        '(0,1 % d\'écart) — image pour image avec la vidéo.',
    'imRateTakeTemplate': 'Régler le projet à {movie}',
    'imRateTakeTipTemplate':
        'Passe le projet à {movie}. Le son garde son timing.',
    'commonOn': 'Oui',
    'commonOff': 'Non',
    'imFitOriginal': 'Taille d’origine',
    'imFitContain': 'Ajuster, proportions gardées',
    'imFitStretch': 'Étirer, proportions ignorées',
    'imIntoNewLayer': 'Nouveau calque',
    'imIntoSeRow': 'Ligne SE',
    'imIntoBlankCels': 'Cellulos vides',
    'imIntoRowCellTemplate': '{row} · image {frame}',
    'imIntoNewCut': 'Nouveau plan',
    'imIntoNewProject': 'Nouveau projet',
    'imPsdMerge': 'Fusionner les calques',
    'imPsdExpand': 'Garder les calques',
    'imNoSource': 'Aucune source',
    'imOnlyPicked': 'Fichiers choisis seuls',
    'imWithTheirRuns': 'Avec leur suite',
    'imAddFiles': 'Ajouter des fichiers',
    'imAddFolder': 'Ajouter un dossier',
    'imFileCountTemplate': '{n} fichiers',
    'imStatusImporting': 'Importation…',
    'imStatusNothing': 'Rien n’a été importé.',
    'imStepRecoding': 'Réencodage de la vidéo découpée…',
    'imStepWritingSpan': 'Écriture de la plage découpée dans un fichier…',
    'imStepReading': 'Lecture du fichier…',
    'imStepCarrying': 'Intégration du fichier au projet…',
    'imStepRasterizing': 'Pixellisation en cellulos…',
    'imUnreadableTemplate': '{name} : impossible de lire le fichier.',
    'imLacksPictureTemplate': '{name} : le fichier n’a pas d’image n° {number}.',
    'imPagesFailedTemplate':
        '{name} : {n} page(s) non rendue(s) — elles restent vides.',
    'imFramesFailedTemplate':
        '{name} : {n} image(s) non décodée(s) — elles restent vides.',
    'imNoPdfRendererTemplate': '{name} : pas de moteur PDF dans cette version.',
    'imCouldNotImportTemplate': '{name} : impossible à importer.',
    'imPsdNoLayersTemplate':
        '{name} : aucun calque à développer — importez-le fusionné.',
    'imKeepExplain':
        'Le fichier du projet les contient, compressés ; les originaux restent intacts.',
    'imReferenceExplain':
        'Les fichiers restent où ils sont et le projet pointe vers eux.',
    'imLinkNeedsAPath':
        'Ce fichier est arrivé en copie, sans chemin de dossier : il ne peut pas être lié — choisissez-le dans le stockage de l\'appareil.',
    'mpFileMissing': 'Fichier introuvable — reliez-le',
    'mpInUseOnTimeline': 'Utilisé dans la timeline',
    'mpNameEmpty': 'Le nom du média ne peut pas être vide.',
    'exCameraTemplate': 'Caméra {size}',
    'toolBrush': 'Pinceau',
    'toolEraser': 'Gomme',
    'toolEyedropper': 'Pipette',
    'toolFill': 'Remplissage',
    'toolText': 'Texte',
    'toolShape': 'Forme',
    'textToolSelectedText': 'Texte sélectionné',
    'textToolDeleteText': 'Supprimer le texte',
    'textToolLetters': 'Caractères',
    'textToolBox': 'Bloc',
    'textToolFont': 'Police',
    'textToolSize': 'Taille',
    'textToolTracking': 'Interlettrage',
    'textToolBold': 'Gras',
    'textToolItalic': 'Italique',
    'textToolUnderline': 'Souligné',
    'textToolStrikethrough': 'Barré',
    'textToolColor': 'Couleur',
    'textToolOutline': 'Contour',
    'textToolOutlineWidth': 'Épaisseur du contour',
    'textToolAlign': 'Alignement',
    'textToolAlignLeft': 'Gauche',
    'textToolAlignCenter': 'Centre',
    'textToolAlignRight': 'Droite',
    'textToolCentreAcross': 'Centrer horizontalement',
    'textToolCentreDown': 'Centrer verticalement',
    'textToolBoxWidth': 'Largeur',
    'textToolWidthAuto': 'Auto',
    'textToolWidthFixed': 'Fixe',
    'textToolLineHeight': 'Interligne',
    'textToolLetterWidth': 'Échelle horizontale',
    'textToolSkew': 'Inclinaison',
    'textToolBackground': 'Fond',
    'textToolIntoDrawing': 'Pixelliser',
    'textToolWriting': 'Direction',
    'textToolWritingLines': 'Horizontale',
    'textToolWritingColumns': 'Verticale',
    'textToolAlignTop': 'Haut',
    'textToolAlignBottom': 'Bas',
    'textToolFontImport': 'Importer un fichier de police',
    'textToolFontDelete': 'Supprimer la police',
    'textToolFontsOfProject': 'Polices de ce projet',
    'textToolFontsOfDevice': 'Polices de cet appareil',
    'textToolFontTakeOut': 'Retirer du projet',
    'textToolFontStaysOnThisDevice':
        'Cette police ne peut pas être intégrée à un document modifiable : '
        "elle changera à l'ouverture sur un autre appareil.",
    'textToolFontNotOnThisDevice':
        "Cette police n'est pas sur cet appareil : le texte s'affiche avec "
        'une autre.',
    'textToolFontUnreadable': "Ce fichier n'a pas pu être lu comme une police.",
    'textToolFontIsTheApps': "Cette police fait déjà partie de l'application.",
    'textToolFontNotKept': "La police n'a pas pu être enregistrée.",
    'toolSelect': 'Sélection',
    'toolTransform': 'Transformation',
    'toolShapeFill': 'Remplissage de forme',
    'toolCutNothingHeld': 'Rien en main pour l\'instant',
    'toolCutHoldingTemplate': 'En main : {size} px',
    'toolLibraryEmpty': 'Rien à afficher',
    'toolCutPasteAtOrigin': 'Coller à la position d\'origine',
    'toolCutRegisterTip': 'Enregistrer comme pointe',
    'toolCutDeletesSource': "Supprimer l'original",
    'toolCutRun': 'Exécuter',
    'toolReadSource': 'Référence',
    'toolReadsEveryVisibleLayer': 'Calques visibles',
    'brushSettingsTitle': 'Réglages du pinceau',
    'toolShapeRect': 'Rectangle',
    'toolShapeEllipse': 'Ellipse',
    'toolShapeRegularPolygon': 'Polygone régulier',
    'toolShapeLasso': 'Lasso',
    'toolShapePolygon': 'Polygone',
    'toolShapeLine': 'Ligne',
    'toolShapeSelectTemplate': 'Sélection {shape}',
    'toolShapeCutTemplate': 'Découpe {shape}',
    'toolShapeFillTemplate': 'Remplissage {shape}',
    'toolShapeDrawTemplate': 'Tracé {shape}',
    'shapeToolDraws': 'Tracé',
    'shapeToolStroke': 'Contour',
    'shapeToolFill': 'Remplissage',
    'shapeToolStrokeAndFill': 'Contour et remplissage',
    'shapeToolType': 'Type',
    'shapeToolTypePlain': 'Simple',
    'shapeToolLineJoin': 'Jonction',
    'shapeToolCornersSharp': 'Vifs',
    'shapeToolCornersRound': 'Arrondis',
    'shapeToolRatioLock': 'Verrouiller les proportions',
    'shapeToolFromCenter': 'Depuis le centre',
    'shapeToolTurnsAfter': "Ajuster l'angle après",
    'shapeToolAngleSnap': 'Cran d’angle',
    'shapeToolSnapAngle': 'Angle',
    'shapeToolRoundness': 'Arrondi',
    'shapeToolRoundnessBy': 'Spécifier par',
    'shapeToolRoundnessRatio': 'Ratio',
    'shapeToolRoundnessLength': 'Longueur',
    'shapeToolArrowheads': 'Pointes de flèche',
    'shapeToolArrowheadsNone': 'Aucune',
    'shapeToolArrowheadsStart': 'Début',
    'shapeToolArrowheadsEnd': 'Fin',
    'shapeToolArrowheadsBoth': 'Les deux',
    'shapeToolArrowheadSize': 'Taille de la pointe',
    'toolShapePolygonCorners': 'Sommets',
    'brBrushesTitle': 'Pinceaux',
    'brGroupNameField': 'Nom du groupe',
    'commonCreate': 'Créer',
    'brRenameBrush': 'Renommer le pinceau',
    'brBrushNameField': 'Nom du pinceau',
    'brGroupNameEmpty': 'Le nom du groupe ne peut pas être vide.',
    'brBrushNameEmpty': 'Le nom du pinceau ne peut pas être vide.',
    'brResetLibraryBody':
        'Remplacer toute la bibliothèque — chaque groupe, pack importé et pinceau enregistré — par les pinceaux intégrés ?',
    'brSize': 'Taille',
    'brOpacity': 'Opacité',
    'brFlow': 'Débit',
    'brMixing': 'Mélange',
    'brMixingMethod': 'Méthode',
    'brMixingMix': 'Mélanger au fond',
    'brMixingBlur': 'Flouter',
    'brPaintAmount': 'Quantité de peinture',
    'brPaintDensity': 'Densité de peinture',
    'brColorStretch': 'Étirement de la couleur',
    'brHardness': 'Dureté',
    'stepUp': 'Monter d’un cran',
    'stepDown': 'Baisser d’un cran',
    'stepsFollowToolSizesTemplate': 'Suit les tailles du panneau {panel}.',
    'brEdgeNone': 'Aucun',
    'brSpacing': 'Espacement',
    'brAngle': 'Angle',
    'brRoundness': 'Rondeur',
    'brScale': 'Échelle',
    'brScatter': 'Dispersion',
    'brScatterCount': 'Nombre',
    'brScatterBothAxes': 'Deux axes',
    'brTipRotation': 'Orientation',
    'brRotationFixed': 'Aucune',
    'brRotationDirection': 'Sens du trait',
    'brRotationPenTilt': 'Sens du stylet',
    'brRotationPenTwist': 'Rotation du stylet',
    'brTipOrder': 'Méthode de répétition',
    'brTipOrderRepeat': 'Répéter',
    'brTipOrderPingPong': 'Aller-retour',
    'brTipOrderHoldLast': 'Sans répétition',
    'brTipOrderRandom': 'Aléatoire',
    'brTipOrderOneLap': 'Un seul tour',
    'brTipOrderShuffledLap': 'Un tour aléatoire',
    'brTipOrderLean': 'Inclinaison du stylet',
    'brTipsPerTurn': 'Pointes par tour',
    'brBrushTip': 'Pointe',
    'brTipNone': 'Aucune',
    'brDualTip': 'Pointe double',
    'brTexture': 'Texture',
    'brTextureDensity': 'Densité',
    'brTextureMode': 'Mode de texture',
    'brTextureModeCompare': 'Comparaison',
    'brTextureModeOutline': 'Contour',
    'brTextureModeHeight': 'Hauteur',
    'brTextureModeGentleHeight': 'Hauteur (douce)',
    'brTextureModeLinearHeight': 'Hauteur linéaire',
    'brTextureModeOfPhotoshopTemplate': '{name} (Photoshop)',
    'brAddTipImage': 'Ajouter une pointe depuis une image',
    'brRenameTip': 'Renommer la pointe',
    'brDeleteTip': 'Supprimer la pointe',
    'brDeleteTipBodyTemplate': '« {name} » sera retirée de la bibliothèque.',
    'brStabilizer': 'Stabilisateur',
    'brStabilizerOn': 'Appliquer le stabilisateur',
    'brStabilizerBySpeed': 'Selon la vitesse',
    'brBySpeedSlow': 'Lent',
    'brBySpeedFast': 'Rapide',
    'brPostCorrection': 'Lissage après tracé',
    'brPostBySpeed': 'Ajuster à la vitesse',
    'brPostByViewScale': 'Ajuster au zoom',
    'brPostBezier': 'Courbe de Bézier',
    'brInLength': 'Début',
    'brOutLength': 'Fin',
    'brInOutSize': 'Taille aux extrémités',
    'brInOutFlow': 'Débit aux extrémités',
    'brSharpenCorners': 'Angles vifs',
    'brGroupInk': 'Encre',
    'brGroupTip': 'Pointe',
    'brGroupMixing': 'Mélange',
    'brGroupScattering': 'Dispersion',
    'brGroupDual': 'Pinceau double',
    'brGroupTexture': 'Texture',
    'brGroupCorrection': 'Correction',
    'brGroupInAndOut': 'Début et fin',
    'brDetailTitle': 'Détails du pinceau',
    'brResetHeldBrush': 'Rétablir les réglages initiaux du pinceau',
    'brShowInPanel': 'Afficher dans le panneau',
    'brHideFromPanel': 'Masquer du panneau',
    'shortcutAction.frame-auto-create': "Création auto d'images",
    'brBlend': 'Fusion',
    'brBlendMode': 'Mode de fusion du pinceau',
    'toolBlend': 'Mode de fusion',
    'brEditGroup': 'Modifier le groupe',
    'brFolderIcon': 'Icône du dossier',
    'brFolderName': 'Nom du dossier',
    'brFeather': 'Adoucir',
    'brTolerance': 'Tolérance',
    'brGapClose': 'Colmatage',
    'brGrowShrink': 'Étendre / Réduire',
    'brAntiAlias': 'Anticrénelage',
    'selNudgeUp': 'Décaler vers le haut',
    'selNudgeDown': 'Décaler vers le bas',
    'selNudgeLeft': 'Décaler vers la gauche',
    'selNudgeRight': 'Décaler vers la droite',
    'trFlipHorizontal': 'Miroir horizontal',
    'trFlipVertical': 'Miroir vertical',
    'trPosition': 'Position',
    'trScale': 'Échelle',
    'trScaleLink': 'Échelles liées',
    'trRotation': 'Rotation',
    'trAnchorPoint': 'Ancre',
    'trMeshColumns': 'Colonnes',
    'trMeshRows': 'Lignes',
    'trMesh': 'Grille',
    'trFinish': 'Finition',
    'brFillBeyondCanvas': 'Remplir au-delà du canevas',
    'brFillContinuous': 'Remplissage continu',
    'brFillGradient': 'Dégradé',
    'brGradientColors': 'Couleurs',
    'brGradientToSub': 'Principale → secondaire',
    'brGradientToClear': 'Principale → transparent',
    'brGradientReverse': 'Inverser',
    'brGradientShape': 'Forme',
    'brGradientLinear': 'Linéaire',
    'brGradientRadial': 'Radial',
    'brName': 'Nom',
    'brDisplay': 'Affichage',
    'brTipIcon': 'Icône de pointe',
    'brStrokePreview': 'Aperçu du tracé',
    'brNewGroup': 'Nouveau groupe',
    'brNewGroupName': 'Nouveau groupe',
    'brNewPresetName': 'Préréglage {n}',
    'builtinBrush.builtin-basic-group': 'Base',
    'builtinBrush.builtin-pencil-group': 'Crayon',
    'builtinBrush.builtin-ink-group': 'Plume',
    'builtinBrush.builtin-dry-media-group': 'Techniques sèches',
    'builtinBrush.builtin-watercolor-group': 'Aquarelle',
    'builtinBrush.builtin-paint-group': 'Huile',
    'builtinBrush.builtin-airbrush-group': 'Aérographe',
    'builtinBrush.builtin-blend-group': 'Mélange',
    'builtinBrush.builtin-texture-group': 'Texture',
    'builtinBrush.builtin-decoration-group': 'Décoration',
    'builtinBrush.builtin-pencil': 'Crayon HB',
    'builtinBrush.builtin-soft-pencil': 'Crayon 2B',
    'builtinBrush.builtin-mechanical-pencil': 'Porte-mine',
    'builtinBrush.builtin-hard-pencil': 'Crayon 2H',
    'builtinBrush.builtin-dark-pencil': 'Crayon 4B',
    'builtinBrush.builtin-colored-pencil': 'Crayon de couleur',
    'builtinBrush.builtin-colored-mechanical-pencil': 'Porte-mine de couleur',
    'builtinBrush.builtin-hard-hb': 'HB dur',
    'builtinBrush.builtin-shading-pencil': 'Crayon couché',
    'builtinBrush.builtin-rough-edge': 'Crayon rugueux',
    'builtinBrush.builtin-ink-pen': 'Rond dur',
    'builtinBrush.builtin-g-pen': 'Plume G',
    'builtinBrush.builtin-maru-pen': 'Plume ronde',
    'builtinBrush.builtin-brush-pen': 'Feutre pinceau',
    'builtinBrush.builtin-calligraphy': 'Calligraphie',
    'builtinBrush.builtin-marker': 'Marqueur',
    'builtinBrush.builtin-kabura-pen': 'Plume Kabura',
    'builtinBrush.builtin-technical-pen': 'Stylo technique',
    'builtinBrush.builtin-dry-ink': 'Encre sèche',
    'builtinBrush.builtin-mechanical-pen': 'Stylo porte-mine',
    'builtinBrush.builtin-chalk-preset': 'Craie',
    'builtinBrush.builtin-charcoal': 'Fusain',
    'builtinBrush.builtin-pastel': 'Pastel',
    'builtinBrush.builtin-crayon': 'Crayon de cire',
    'builtinBrush.builtin-graphite-stick': 'Bâton de graphite',
    'builtinBrush.builtin-watercolor': 'Aquarelle',
    'builtinBrush.builtin-analog-watercolor': 'Aquarelle analogique',
    'builtinBrush.builtin-wet-watercolor': 'Aquarelle mouillée',
    'builtinBrush.builtin-dense-watercolor': 'Aquarelle dense',
    'builtinBrush.builtin-flat-wash': 'Lavis uni',
    'builtinBrush.builtin-flat-bristle': 'Pinceau plat',
    'builtinBrush.builtin-gouache': 'Gouache',
    'builtinBrush.builtin-oil-brush': 'Pinceau à l\'huile',
    'builtinBrush.builtin-palette-knife': 'Couteau à peindre',
    'builtinBrush.builtin-dry-brush': 'Pinceau sec',
    'builtinBrush.builtin-airbrush': 'Aérographe',
    'builtinBrush.builtin-soft-brush': 'Rond flou',
    'builtinBrush.builtin-grit-spray': 'Spray granuleux',
    'builtinBrush.builtin-blender': 'Mélangeur',
    'builtinBrush.builtin-water-blend': 'Fondu à l\'eau',
    'builtinBrush.builtin-blending-stump': 'Estompe',
    'builtinBrush.builtin-blur': 'Flou',
    'builtinBrush.builtin-splatter-preset': 'Éclaboussures',
    'builtinBrush.builtin-stipple': 'Pointillé',
    'builtinBrush.builtin-sponge': 'Éponge',
    'builtinBrush.builtin-cloud': 'Nuage',
    'builtinBrush.builtin-concrete': 'Béton',
    'builtinBrush.builtin-grass': 'Herbe',
    'builtinBrush.builtin-sparkle': 'Scintillement',
    'builtinBrush.builtin-snow': 'Neige',
    'builtinBrush.builtin-bubble': 'Bulles',
    'builtinBrush.builtin-leaves': 'Feuilles',
    'builtinTip.builtin-chalk': 'Craie',
    'builtinTip.builtin-splatter': 'Éclaboussures',
    'builtinTip.builtin-grain': 'Grain',
    'builtinTip.builtin-bristle': 'Poils',
    'builtinTip.builtin-sponge': 'Éponge',
    'builtinTip.builtin-wet-blot': 'Tache humide',
    'builtinTip.builtin-star': 'Étoile',
    'builtinTip.builtin-flake': 'Flocon',
    'builtinTip.builtin-ring': 'Anneau',
    'builtinTip.builtin-leaf': 'Feuille',
    'builtinTip.builtin-grass-clump': "Touffe d'herbe",
    'builtinTip.builtin-paper-grain': 'Grain du papier',
    'builtinTip.builtin-canvas-weave': 'Trame de toile',
    'builtinTip.builtin-cold-press': 'Papier grain fin',
    'builtinTip.builtin-pencil-side': 'Flanc de mine',
    'builtinTip.builtin-graphite-tooth': 'Grain du graphite',
    'builtinTip.builtin-colored-pencil-grain': 'Grain de crayon de couleur',
    'builtinTip.builtin-pencil-face-0-0': 'Mine 1-1',
    'builtinTip.builtin-pencil-face-0-1': 'Mine 1-2',
    'builtinTip.builtin-pencil-face-0-2': 'Mine 1-3',
    'builtinTip.builtin-pencil-face-1-0': 'Mine 2-1',
    'builtinTip.builtin-pencil-face-1-1': 'Mine 2-2',
    'builtinTip.builtin-pencil-face-1-2': 'Mine 2-3',
    'builtinTip.builtin-pencil-face-2-0': 'Mine 3-1',
    'builtinTip.builtin-pencil-face-2-1': 'Mine 3-2',
    'builtinTip.builtin-pencil-face-2-2': 'Mine 3-3',
    'builtinTip.builtin-pencil-face-3-0': 'Mine 4-1',
    'builtinTip.builtin-pencil-face-3-1': 'Mine 4-2',
    'builtinTip.builtin-pencil-face-3-2': 'Mine 4-3',
    'builtinTip.builtin-pencil-face-4-0': 'Mine 5-1',
    'builtinTip.builtin-pencil-face-4-1': 'Mine 5-2',
    'builtinTip.builtin-pencil-face-4-2': 'Mine 5-3',
    'builtinTip.builtin-pencil-face-5-0': 'Mine 6-1',
    'builtinTip.builtin-pencil-face-5-1': 'Mine 6-2',
    'builtinTip.builtin-pencil-face-5-2': 'Mine 6-3',
    'builtinTip.builtin-pencil-crumb-0': 'Grain de mine 1',
    'builtinTip.builtin-pencil-crumb-1': 'Grain de mine 2',
    'builtinTip.builtin-pencil-crumb-2': 'Grain de mine 3',
    'builtinTip.builtin-hard-lead-0': 'Mine dure 1',
    'builtinTip.builtin-hard-lead-1': 'Mine dure 2',
    'builtinTip.builtin-hard-lead-2': 'Mine dure 3',
    'builtinTip.builtin-hard-lead-3': 'Mine dure 4',
    'builtinTip.builtin-hard-lead-4': 'Mine dure 5',
    'builtinTip.builtin-hard-lead-5': 'Mine dure 6',
    'builtinTip.builtin-hard-lead-6': 'Mine dure 7',
    'builtinTip.builtin-hard-lead-7': 'Mine dure 8',
    'builtinTip.builtin-hard-lead-8': 'Mine dure 9',
    'builtinTip.builtin-hard-lead-9': 'Mine dure 10',
    'builtinTip.builtin-hard-lead-10': 'Mine dure 11',
    'builtinTip.builtin-hard-lead-11': 'Mine dure 12',
    'builtinTip.builtin-hard-lead-12': 'Mine dure 13',
    'builtinTip.builtin-hard-lead-13': 'Mine dure 14',
    'builtinTip.builtin-hard-lead-14': 'Mine dure 15',
    'brRenameGroup': 'Renommer le groupe',
    'brDeleteGroup': 'Supprimer le groupe',
    'brDeleteEmptyGroupTemplate': 'Supprimer le groupe vide « {name} » ?',
    'brDeleteGroupTemplateOne':
        'Supprimer « {name} » et le pinceau qu’il contient ?',
    'brDeleteGroupTemplate':
        'Supprimer « {name} » et les {n} pinceaux qu’il contient ?',
    'brRenameSelected': 'Renommer le pinceau sélectionné',
    'brDeleteSelected': 'Supprimer le pinceau sélectionné',
    'brSaveAsPreset': 'Enregistrer les réglages comme préréglage',
    'brImportBrushes': 'Importer des pinceaux (.abr, .sut, .sutg, .tvpx)',
    'brResetLibrary': 'Réinitialiser la bibliothèque',
    'brExportSelected': 'Exporter le pinceau',
    'brExportGroup': 'Exporter le groupe',
    'brExportNothing': 'Aucun pinceau à exporter ici.',
    'fileExportPlaceUnchosenTemplate':
        'Impossible de choisir où enregistrer : {error}',
    'settingsExportedTemplate': 'Exporté : « {name} ».',
    'settingsExportNotWrittenTemplate':
        'Impossible d’écrire le fichier : {error}',
    'settingsExportAll': 'Exporter toutes les préférences',
    'settingsAllFileName': 'Préférences Anicel',
    'settingsRowFrameCount': 'Saisie des durées',
    'settingsRowWorkspaceLayout': 'Disposition de l’espace de travail',
    'imIntoSettings': 'Préférences',
    'imSettingsGoInPlace':
        'Ce qui va dans Préférences remplace l’actuel — il sera perdu.',
    'imSettingsUnreadable': 'Illisible',
    'settingsRowSheetLaying': 'Application d\'une feuille de temps',
    'clipOpenTitle': 'Ouvrir un fichier CLIP STUDIO',
    'clipOpenCelLayers': 'Calques dans les cellulos',
    'clipOpenAsAttachRows': 'Rangées attachées',
    'clipOpenAsInnerLayers': 'Calques internes',
    'commonOpen': 'Ouvrir',
    'imOntoOpenCut': 'Plan actuel',
    'imOntoNumberedCut': 'Plan de ce numéro',
    'imOntoCutNamedTemplate': 'Plan {name}',
    'imOntoLinkedCut': 'Plan lié',
    'imOntoLinkedToTemplate': 'Lié au plan {name}',
    'imRowsNotOnSheetLeave': 'Laisser les autres calques',
    'imRowsNotOnSheetHide': 'Masquer les autres calques',
    'imRowsNotOnSheetDelete': 'Supprimer les autres calques',
    'imRowsNotOnSheetHoldPictures': 'Supprimer (avec dessins)',
    'imCelsOnNoFrameTemplate':
        '{name} : aucun cellulo de {row} ne porte ces numéros — ajoutés au '
        'calque, sur aucune image : {cels}',
    'imSheetSoundsLostTemplate':
        '{name} : aucune réplique de la feuille pour ces sons, ils ont été '
        'retirés — {sounds}',
    'imSheetPicturesOffTemplate':
        '{name} : aucun cellulo de la feuille pour certains dessins — dans '
        'leurs calques, sur aucune image : {rows}',
    'brExportNotWrittenTemplate':
        'Impossible d’écrire le fichier de pinceaux : {error}',
    'brExportedOneTemplate': 'Pinceau exporté : « {name} ».',
    'brExportedManyTemplate': '{count} pinceaux exportés.',
    'brExportFallbackName': 'Pinceaux',
    'brImportUnreadable':
        'Ce fichier n’a pas pu être lu comme un fichier de pinceaux.',
    'brImportPickFailedTemplate': 'Impossible d’ouvrir le fichier : {error}',
    'fontBroughtTemplate': 'Police « {family} » ajoutée à cet appareil.',
    'fxPluginInstallTitle': 'Installer le plug-in FX',
    'fxPluginInstall': 'Installer',
    'fxPluginInstallBodyTemplate':
        'Installer « {name} » {version} de {vendor} ?',
    'fxPluginReplacesTemplate':
        'Il remplace la version {version} de cet appareil.',
    'fxPluginUnreadWordsTemplate':
        'Anicel ne peut pas lire ceci dans sa description : {words}',
    'fxPluginInstalledTemplate': 'Plug-in FX « {name} » installé.',
    'fxPluginUnreadableTemplate':
        '« {file} » n’est pas un plug-in FX lisible par cette application.',
    'fxPluginNeedsAnicelTemplate':
        'Le plug-in FX « {file} » nécessite Anicel {version} ou une version '
        'ultérieure.',
    'fxPluginUnopenedTemplate':
        '« {file} » n’a pas pu être ouvert comme plug-in FX sur cet '
        'appareil : {why}',
    'fxPluginsOfDevice': 'Plug-ins de cet appareil',
    'fxPluginDelete': 'Supprimer le plug-in',
    'fxPluginsNotOnDeviceTemplate':
        'Plug-ins absents de cet appareil : {names}',
    'unreadPartsTemplate':
        'Conservés comme avertissements — cette version ne sait pas les lire : {parts}',
    'unreadTrackTemplate': 'piste « {name} »',
    'unreadLayerTemplate': 'calque « {name} »',
    'unreadCellsTemplate': 'cases du calque « {name} »',
    'unreadEffectTemplate': 'effet « {name} »',
    'unreadGuideTemplate': 'repère « {name} »',
    'brImportedOneTemplate': '1 pinceau importé depuis « {file} ».',
    'brImportedManyTemplate': '{count} pinceaux importés depuis « {file} ».',
    'brImportWarningsTemplate':
        '{summary} ({count} entrées avec des avertissements)',
    'brTipUnreadable': 'Cette image n’a pas pu être lue comme pointe de pinceau.',
    'brTipNoShape':
        'Cette image n’a aucune forme visible à utiliser comme pointe.',
    'brTipNotSaved': 'Cette pointe n’a pas pu être enregistrée.',
    'brExpand': 'Déplier',
    'commonReset': 'Réinitialiser',
    'viewFitToView': 'Ajuster à la fenêtre',
    'viewResetView': 'Réinitialiser le zoom (100 %)',
    'panelSettings': 'Paramètres',
    'viewRotateLeft': 'Pivoter la vue à gauche',
    'viewRotateRight': 'Pivoter la vue à droite',
    'viewFlipHorizontal': 'Miroir horizontal',
    'viewFlipVertical': 'Miroir vertical',
    'viewStraighten': 'Redresser la vue (0°)',
    'viewZoomDrag': 'Zoom (glisser)',
    'viewAngleDrag': 'Angle de vue (glisser)',
    'valueTypeIn': 'Saisir la valeur',
    'viewCanvasColor': 'Couleur du canevas',
    'viewPasteboardColor': 'Couleur du fond',
    'pasteboardTitle': 'Fond',
    'pasteboardInUse': 'Utilisé',
    'pasteboardNotInUse': 'Inutilisé',
    'viewBackdropColor': 'Couleur de l\'arrière-plan',
    'colorUseCurrent': 'Utiliser la couleur actuelle',
    'colorNone': 'Aucune',
    'colorPresent': 'Présente',
    'tlSections': 'Sections',
    'tlAllDisplayedLayers': 'Tous les calques affichés',
    'tlShowAll': 'Tout afficher',
    'tlHideAll': 'Tout masquer',
    'tlSoloKind': 'Solo par type',
    'tlSoloColor': 'Solo par couleur',
    'tlSoloTake': 'Solo par prise',
    'tlSoloClips': 'Solo des calques écrêtés',
    'tlSoloMattes': 'Solo des calques à cache par piste',
    'tlSoloFxOnRows': 'Solo des lignes avec FX',
    'tlSoloSheetOnRows': 'Solo des lignes sur la feuille',
    'tlApplyAllFx': 'Appliquer tous les FX',
    'tlBypassAllFx': 'Contourner tous les FX',
    'tlAllOnTimesheet': 'Tout mettre sur la feuille',
    'tlAllOffTimesheet': 'Tout retirer de la feuille',
    'tlClearMarkFilter': 'Effacer le filtre de repères',
    'tlClearTakeFilter': 'Effacer le solo de prise',
    'tlClearAllClips': 'Libérer tous les masques d’écrêtage',
    'tlClearAllMattes': 'Libérer tous les caches par piste',
    'tlColVisibility': 'Colonne visibilité',
    'tlColLayerKind': 'Colonne type de calque',
    'tlColOnionSkin': "Colonne pelure d'oignon",
    'tlColOpacity': 'Colonne opacité',
    'tlColBlendMode': 'Colonne mode de fusion',
    'tlColFx': 'Colonne FX',
    'tlColMark': 'Colonne repère',
    'tlColTake': 'Colonne prise',
    'tlColClip': 'Colonne masque d’écrêtage',
    'tlColMatte': 'Colonne cache par piste',
    'tlColTimesheet': 'Colonne feuille de temps',
    'tlShowXSheet': "Afficher en feuille d'exposition",
    'tlShowTimeline': 'Afficher en timeline',
    'cameraViewOn': 'Vue caméra (activée)',
    'cameraViewOff': 'Vue caméra',
    'tlOpenOnionPanel': "Ouvrir le panneau pelure d'oignon",
    'tlApplyOnionToDisplayed': "Appliquer la pelure d'oignon aux calques affichés",
    'tlClearOnionOnDisplayed': "Retirer la pelure d'oignon des calques affichés",
    'tlOnionOnDisplayedToggle': "Pelure d'oignon des calques affichés (activer/désactiver)",
    'tlCollapseAllLayers': 'Replier tous les calques',
    'tlExpandAllLayers': 'Déplier tous les calques',
    'railLayerBlendMode': 'Mode de fusion du calque',
    'railBlendModeUp': 'Mode de fusion précédent',
    'railBlendModeDown': 'Mode de fusion suivant',
    'railFolderBlendMode': 'Mode de fusion du dossier',
    'tlFxBasisTemplate': '{name} s’applique par',
    'tlRasterizeFxTemplate': 'Pixelliser {name}',
    'railHideLayer': 'Masquer le calque',
    'railShowLayer': 'Afficher le calque',
    'railBypassLayerFx': 'Contourner les FX du calque',
    'railApplyLayerFx': 'Appliquer les FX du calque',
    'railBypassMixedLayerFx':
        'Contourner tous les FX du calque (certains sont désactivés)',
    'railBypassTrackFx': 'Contourner les FX de la piste',
    'railApplyTrackFx': 'Appliquer les FX de la piste',
    'railRemoveFromTimesheet': 'Retirer de la feuille',
    'railAddToTimesheet': 'Mettre sur la feuille',
    'railCollapseLanes': 'Replier les pistes',
    'railExpandLanes': 'Déplier les pistes',
    'railShowRowBig': 'Agrandir la ligne',
    'railShowRowSmall': 'Rétablir la taille de la ligne',
    'railOnionSkinOn': "Pelure d'oignon (activée)",
    'railOnionSkin': "Pelure d'oignon",
    'railLaneGraphOn': 'Graphique (activé)',
    'railLaneGraph': 'Graphique',
    'railLanePinOn': 'Épinglé à tous les graphiques',
    'railLanePin': 'Épingler à tous les graphiques',
    'laneGraphValue': 'Valeur',
    'laneGraphSpeed': 'Vitesse',
    'laneGraphEnlarge': 'Agrandir',
    'laneGraphEnlargeOn': 'Agrandir (activé)',
    'laneGraphPen': 'Plume',
    'laneGraphPenOn': 'Plume (activée)',
    'laneGraphTransformBox': 'Boîte de transformation',
    'laneGraphTransformBoxOn': 'Boîte de transformation (activée)',
    'laneGraphSnap': 'Magnétisme',
    'laneGraphSnapOn': 'Magnétisme (activé)',
    'railClipOn': 'Masque d’écrêtage sur le calque inférieur (activé)',
    'railClip': 'Masque d’écrêtage sur le calque inférieur',
    'railMatte': 'Cache par piste',
    'railMatteByLuminance': 'Découper par luminance',
    'railMatteByAlpha': 'Découper par alpha',
    'railMatteInverted': 'Inverser',
    'tlLayerMark': 'Repère de calque',
    'tlLayerMarkNone': 'Aucune étiquette',
    'tlLayerMarkSource': 'Matériel',
    'tlLayerTake': 'Prise',
    'layerProcess.paper': 'Papier',
    'layerProcess.conte': 'Storyboard',
    'layerProcess.art': 'Décors',
    'layerProcess.layout': 'Layout',
    'layerProcess.rough-key': 'Clé brute',
    'layerProcess.key': 'Animation clé',
    'layerProcess.inbetween': 'Intervalles',
    'layerProcess.finish': 'Finition',
    'layerRevise.direction': 'Mise en scène',
    'layerRevise.animation-director': 'Directeur d\'animation',
    'layerRevise.chief-animation-director': 'Directeur d\'animation en chef',
    'layerRevise.director': 'Réalisateur',
    'layerRevise.chief-director': 'Réalisateur en chef',
    'layerRevise.action-animation-director': 'Directeur d\'animation action',
    'layerRevise.inbetween-check': 'Contrôle intervalles',
    'layerRevise.cell-check': 'Contrôle cellulos',
    'tlLayerTakeNumber': 'Prise {n}',
    'tlRepeat': 'Répéter',
    'tlNumberSpeed': 'Vitesse',
    'tlNumberStrength': 'Force',
    'tlNumberLayers': 'Couches',
    'tlNumberShare': 'Part',
    'tlNumberTime': 'Temps',
    'tlNumberKeys': 'Clés',
    'tlNumberMore': 'Décalage',
    'tlNumberPlain': 'Nombre',
    'tlNumberFrom': 'Début',
    'tlNumberTo': 'Fin',
    'tlNumberFirst': 'Première valeur',
    'tlNumberLast': 'Dernière valeur',
    'tlNumberLeast': 'Minimum',
    'tlNumberMost': 'Maximum',
    'tlMotionPingPong': 'Aller-retour',
    'tlMotionContinue': 'Continuer',
    'tlMotionWiggle': 'Tremblement',
    'tlMotionFollow': 'Suivre…',
    'tlMotionShowExpression': 'Afficher l’expression',
    'tlExpression': 'Expression',
    'tlFaultEmpty': 'Rien n’est écrit.',
    'tlFaultTooLong': 'Trop long.',
    'tlFaultTooDeep': 'Trop de parenthèses imbriquées.',
    'tlFaultOutOfPlaceTemplate': '« {said} » ne peut pas être ici.',
    'tlFaultEndsShort': 'Il manque quelque chose à la fin.',
    'tlFaultNotClosedTemplate': '« {said} » n’est pas fermé.',
    'tlFaultUnknownNameTemplate': '« {said} » n’existe pas.',
    'tlFaultNameTakenTemplate': '« {said} » est déjà pris.',
    'tlFaultWrongCountTemplate':
        '« {said} » attend un autre nombre de valeurs.',
    'tlFaultUnknownRowTemplate': 'Aucune ligne « {said} ».',
    'tlFaultCircleTemplate': 'Elles se suivent en boucle : {said}',
    'tlRepeatSelection': 'Répéter la sélection',
    'tlNoLayers': 'Aucun calque',
    'rasterizeLeftReferences': 'Certains calques restent des références.',
    'tlLegendLayer': 'CALQUE',
    'tlAllDisplayedOpacity': 'Opacité de tous les calques affichés',
    'tlLinkedWith': 'Lié à',
    'tlLayerReference': 'Référence',
    'tlReferenceSourceShort': 'Dépasse la source de {n} images',
    'tlSelectedLayers': 'Calques sélectionnés',
    'tlReferenceSwap': 'Remplacer la référence',
    'tlAudioGroup': 'Audio',
    'tlSoundVolume': 'Volume',
    'tlNameTagGroup': 'Étiquette',
    'tlBurnInGroup': 'Incrustation',
    'tlReferenceGroup': 'Référence',
    'tlTransformGroup': 'Transformation',
    'tlLaneScale': 'Échelle',
    'tlLaneRotation': 'Rotation',
    'tlLanePosition': 'Position',
    'tlLanePositionX': 'Position X',
    'tlLanePositionY': 'Position Y',
    'tlLaneTellApart': 'Séparer les dimensions',
    'tlLaneOpacity': 'Opacité',
    'tlLaneAnchorPoint': "Point d'ancrage",
    'tlBypassLaneTemplate': 'Contourner {name}',
    'tlApplyLaneTemplate': 'Appliquer {name}',
    'tlRunEdgeNone': 'Aucun',
    'tlRunEdgeHold': 'Maintien',
    'tlSelectedFrameRange': 'plage d\'images sélectionnée',
    'tlSelectedLaneRange': 'plage de piste sélectionnée',
    'tlSelectedCell': 'cellule sélectionnée',
    'tlSelectedPanelRange': 'plage de cases sélectionnée',
    'semLayer': 'calque',
    'semSelectedLayer': 'calque sélectionné',
    'semTrack': 'piste',
    'semSelectedTrack': 'piste sélectionnée',
    'sbVideoTrack': 'Piste vidéo',
    'tlKindAnimation': 'Animation',
    'tlKindStoryboard': 'Storyboard',
    'tlKindImage': 'Image',
    'tlKindAdjustment': 'Calque de réglage',
    'tlKindUnread': 'Type illisible',
    'unreadRowsMakeNoCopy':
        'Un plan contenant des calques que cette version ne sait pas lire ne '
        'peut être lié, copié ou dupliqué que dans une version plus récente.',
    'tlKindFolder': 'Dossier',
    'innerLayerNumberedTemplate': 'Calque {n}',
    'innerLayerAdd': 'Ajouter un calque interne',
    'innerLayerDelete': 'Supprimer le calque interne',
    'innerLayerMergeDown': 'Fusionner avec le calque interne inférieur',
    'innerLayerIntoFolder': 'Mettre dans un dossier',
    'innerFolderDissolve': 'Dissoudre le dossier',
    'tlKindSe': 'SE',
    'tlKindTransition': 'Transition',
    'tlKindCamera': 'Camera',
    'tlKindSemanticTemplate': 'Calque {kind}',
    'tlKindInstruction': 'Direction',
    'tlNoriShiro': 'MARGE',
    'seNameTagShowLineLabel': 'Afficher le dialogue',
    'seNameTagLineInkLabel': 'Encre du dialogue',
    'seNameTagTrackingLabel': 'Interlettrage',
    'seNameTagSizeLabel': 'Taille',
    'seNameTagNameInkLabel': 'Encre du nom',
    'burnInInkLabel': 'Couleur du texte',
    'seNameTagBoxColorLabel': 'Couleur de la boîte',
    'seNameTagBoldLabel': 'Gras',
    'seNameTagItalicLabel': 'Italique',
    'seNameTagUnderlineLabel': 'Souligné',
    'seNameTagStrikethroughLabel': 'Barré',
    'seNameTagPreviewName': 'Nom',
    'seNameTagPreviewLine': 'Réplique',
    'shortcutAction.layer-attach-free-above': 'Calque attaché libre au-dessus',
    'shortcutAction.layer-attach-free-below': 'Calque attaché libre en dessous',
    'shortcutAction.layer-attach-synced-above':
        'Calque attaché synchronisé au-dessus',
    'shortcutAction.layer-attach-synced-below':
        'Calque attaché synchronisé en dessous',
    'tlLayerCommands': 'Commandes de calque',
    'tlFrameCommands': "Commandes d'image",
    'tlCut': 'Plan',
    'tlLayer': 'Calque',
    'tlFrame': 'Image',
    'tlEdit': 'Édition',
    'tlEditCommands': "Commandes d'édition",
    'tlKey': 'Clé',
    'shortcutAction.frame-select-row-span': 'Sélectionner toute la ligne',
    'linkWindowUnlink': 'Délier',
    'linkWindowUnlinkLinkedCut': "Les calques d'un plan lié se délient avec le plan",
    'syncedWith': 'Synchronisé avec',
    'linkWindowUnsync': 'Désynchroniser',
    'tlResetGroup': 'Réinitialiser (garde les clés)',
    'tlEffects': 'Effets',
    'tlEffectPresets': 'Préréglages',
    'tlEffectsOfSound': 'Audio',
    'tlEffectsOfPicture': 'Vidéo',
    'motionPresetsTitle': 'Préréglages de mouvement',
    'tlMotionPresetsOpen': 'Préréglages de mouvement…',
    'motionPresetAdd': 'Ajouter un préréglage de ce mouvement',
    'motionPresetBroughtTemplate': 'Préréglage de mouvement « {name} » ajouté.',
    'presetKindMotion': 'Mouvement',
    'fxPresetsTitle': 'Préréglages d’effets',
    'fxPresetAdd': 'Ajouter un préréglage des effets choisis',
    'clipboardHoldsNoCopy':
        'Le texte du presse-papiers ne contient rien à coller. S’il vient '
        'd’Anicel, copiez-le en entier, jusqu’au crochet fermant.',
    'projectHasNoEffectsTemplate': '{name} : aucun calque n’a d’effets.',
    'keptPresetNameEmpty': 'Le nom du préréglage ne peut pas être vide.',
    'keptPresetRename': 'Renommer le préréglage',
    'keptPresetExport': 'Exporter…',
    'keptPresetImport': 'Importer un fichier…',
    'keptPresetDelete': 'Supprimer le préréglage',
    'keptPresetDeleteTemplate': 'Supprimer le préréglage « {name} » ?',
    'fxPresetBroughtTemplate': 'Préréglage d’effets « {name} » ajouté.',
    'presetKindPalette': 'Palette',
    'presetKindShortcuts': 'Raccourcis',
    'presetKindSheetForm': 'Papier de studio',
    'presetKindFx': 'Effets',
    'labelWordsTitle': 'Réglages des étiquettes de couleur',
    'labelWordsLanguage': 'Langue',
    'labelWordsStages': 'Étapes',
    'labelWordsCorrections': 'Corrections',
    'labelWordsShortForm': 'Abréviation',
    'labelWordsResetAll': 'Tout réinitialiser',
    'labelWordsBrought': 'Réglages des étiquettes de couleur importés.',
    'labelWordsSuffixLettersOnly': 'Les suffixes sont en lettres a–z, séparés par une virgule.',
    'labelWordsSuffixTaken': 'Une autre correction a ce suffixe.',
    'presetsUnreadTemplate':
        '{name} : contient un préréglage que cette version d’Anicel ne peut '
        'pas lire.',
    'tlAddEffectTemplate': 'Ajouter {name}',
    'tlDropIntoFolderTemplate': 'dans {name}',
    'tlDropOutOfFolder': 'hors du dossier',
    'tlDropAttachSyncedTemplate': 'attacher à {name} (synchronisé)',
    'tlDropAttachFreeTemplate': 'attacher à {name} (libre)',
    'tlAttachSynced': 'Attaché (synchronisé)',
    'tlAttachFree': 'Attaché (libre)',
    'tlDropDetachAttach': 'détacher',
    'shortcutAction.layer-rename': 'Renommer le calque',
    'shortcutAction.layer-detach': 'Détacher de la base',
    'tlAttachDropsFxRows': 'Calques qui perdent leur fx',
    'tlAttachDropsFxTitle': 'Le fx sera perdu',
    'tlMergeChangesTitle': 'La fusion peut changer le rendu',
    'tlMergeChangesBody':
        'Le calque fusionné peut changer sur les calques en dessous.',
    'tlMergeChanges': 'Ce qui change',
    'tlMergeChangeBlend':
        'Un calque a son propre mode de fusion — le résultat sera Normal',
    'tlMergeChangeClip':
        'Un écrêtage relie un calque choisi à un calque non choisi',
    'tlMergeChangeReadBy':
        'Un calque non choisi utilise un calque choisi comme cache ou carte',
    'tlMergeChangeFolder':
        "Le dossier du résultat s'applique à des calques venus d'ailleurs",
    'tlMergeChangeRiderOver':
        "Un calque attaché recouvrira d'autres dessins",
    'tlMergeChangeRiderUnder': "Un calque attaché passera sous d'autres dessins",
    'tlMergeChangeWall': 'Ce qui dépasse du fond est coupé',
    'tlFxBakeRowsFreedTemplate':
        'Pixellisé, {names} montrait plus d’une image dans une même vignette du storyboard : il passe de synchronisé à libre (son propre minutage).',
    'tlAttachDropsFxBody':
        'Une couche attachée ne garde pas son propre fx. Continuer supprimera le fx existant. Continuer ?',
    'tlPush': 'Pousser (ouvrir des images)',
    'tlPull': 'Tirer (fermer des images)',
    'blockFrameLinesLabel': "Lignes d'image dans les blocs",
    'brDualBlend': 'Fusion double',
    'brTextureBrightness': 'Luminosité',
    'brTextureContrast': 'Contraste',
    'brTextureInvert': 'Inverser',
    'drawingCursorLabel': 'Curseur',
    'drawingCursorBrush': 'Pinceau',
    'drawingCursorPen': 'Stylo',
    'drawingCursorCrosshair': 'Réticule',
    'cursorHandLabel': 'Sens du curseur',
    'cursorHandRight': 'Droitier',
    'cursorHandLeft': 'Gaucher',
    'cameraLookLabel': 'Qualité caméra',
    'cameraLookSmooth': 'Optimale',
    'canvasScrollbarsLabel': 'Barres de défilement du canevas',
    'cameraLookFitted': 'Ébauche',
    'mediaRelinkScanning': 'Lecture du dossier…',
    'openProgressRunning': 'Ouverture…',
    'openWaitingCloudTemplate': 'Téléchargement depuis le cloud · {sec} s',
    'openWaitingReadingTemplate': 'Lecture du fichier · {sec} s',
    'prefsDisplay': 'Affichage',
    'uiScaleLabel': "Taille de l'interface",
    'colorModeLabel': 'Apparence',
    'colorModeDark': 'Sombre',
    'colorModeLight': 'Clair',
    'stripGroundLabel': "Fond des barres d'outils",
    'unnamedMarkLabel': "Marque d'un bloc sans nom",
    // A label chip's short form: the English ones, which an animator reads
    // the same in any language (유저 2026-08-31 「업계 용어부분쪽 관련 말고는
    // 다 번역」) — written here so the table is whole; whether French takes
    // its own is fr-zh-strings-fall-back-to-english-Q1.
    'layerProcessAbbrev.paper': 'PAP',
    'layerProcessAbbrev.conte': 'SB',
    'layerProcessAbbrev.art': 'ART',
    'layerProcessAbbrev.layout': 'LO',
    'layerProcessAbbrev.rough-key': 'RK',
    'layerProcessAbbrev.key': 'KEY',
    'layerProcessAbbrev.inbetween': 'IB',
    'layerProcessAbbrev.finish': 'FIN',
    'layerReviseAbbrev.direction': 'DIR',
    'layerReviseAbbrev.animation-director': 'AD',
    'layerReviseAbbrev.chief-animation-director': 'CAD',
    'layerReviseAbbrev.director': 'DR',
    'layerReviseAbbrev.chief-director': 'CD',
    'layerReviseAbbrev.action-animation-director': 'AAD',
    'layerReviseAbbrev.inbetween-check': 'IBC',
    'layerReviseAbbrev.cell-check': 'CC',
    'cnHeadCut': 'PLAN',
    'cnHeadPicture': 'IMAGE',
    'cnHeadAction': 'ACTION',
    'cnHeadDialogue': 'DIALOGUE',
    'cnHeadSeconds': 'DURÉE',
    'cnCoverCuts': ' plans',
    'cnCoverArtist': 'Storyboard',
    'cnLinkedCuts': 'Lié',
    'cnCutHead': 'Début de plan',
    'cnCutTail': 'Fin de plan',
    'cnWholeCut': 'Plan entier',
    'cnOlLength': 'Avec O.L',
    'sheetPrintEpisode': 'Ép.',
    'sheetPrintTitle': 'Titre',
    'sheetPrintScene': 'Scène',
    'sheetPrintCut': 'Plan',
    'sheetPrintDuration': 'Durée',
    'sheetPrintName': 'Animateur',
    'sheetPrintPage': 'Feuille',
    'sheetPrintRepeat': 'RÉPÉT.',
    'sheetPrintHold': 'FIXE',
    'tlSetCommasN': 'Régler sur N commas',
    'tlSetCommaTemplate': 'Régler sur {n} comma',
    'tlProjectAudioRate': "Fréquence d'échantillonnage du projet",
    'tlShowSeRows': 'Afficher les lignes SE',
    'tlShowCameraRows': 'Afficher les lignes caméra',
    'tlPinSeRows': 'Figer les lignes SE',
    'tlShowConteWordsRows': 'Afficher la ligne ACTION',
    'tlPinCameraRows': 'Figer les lignes caméra',
    'setLengthAction': "Définir la durée d'exposition",
    'markEveryField': 'Intervalle',
    'frameCountEntryFrames': 'Images',
    'frameCountEntrySecondsPlusFrames': 'Secondes+images',
    'frameRulerPages': 'Pages',
    'projectFpsTitle': 'Fréquence du projet',
    'projectFpsField': 'Images par seconde',
    'projectFpsRecommended': 'Recommandé',
    'autoNameStartField': 'Numéro de départ',
  };

  static const _zhHansValues = <String, String>{
    'launchStageEngine': '启动引擎',
    'launchStagePlugins': '注册插件',
    'launchStageApp': '准备应用',
    'launchStageFirstFrame': '绘制首个画面',
    'launchProgressRunning': '正在准备…',
    'launchNoticeTitle': '本版本说明',
    'launchNoticeDontShowAgain': '不再显示',
    'launchNoticeSeePictures': '看图了解',
    'pageNotOpenedTemplate': '无法打开浏览器。网页地址：\n{address}',
    'usageStatsSend': '发送使用统计',
    'usageStatsHelp':
        '开启后，会在打开应用时、使用期间每 55 分钟一次以及离开应用时，匿名发送“正在使用”，'
        '并附带操作系统及其版本、设备型号、应用版本号和应用语言。每天一次还会'
        '发送设备语言、最近 28 天内使用天数的区间（首次 / 1–2 天 / 3 天以上）以及四项设置'
        '（界面大小、强调色、自动保存、光标）。不会发送画作、项目、'
        '文件名、名称、您给设备起的名字等任何能识别您的信息。关闭后也会删除本设备上'
        '保存的记录。',
    'usageStatsTitle': '使用统计',
    'usageStatsAsk': '要发送使用统计吗？开启后将有助于 Anicel 的开发。',
    'usageStatsChangeLater': '可随时在偏好设置 ▸ 系统中更改。',
    'usageStatsDontSend': '不发送',
    'usageStatsDoSend': '发送',
    'firstRunTitle': '初始设置',
    'firstRunChangeLater': '可随时在偏好设置中更改。',
    'firstRunStart': '开始',
    'firstRunPenHeading': '笔',
    'firstRunTabletStandard': '标准',
    'firstRunPaperGoes': '关闭窗口后，所画的内容会消失。',
    'programLanguageLabel': '界面语言',
    'notationLanguageLabel': '标注语言',
    'programLanguageHelp': '菜单、面板与标签的语言。',
    'notationLanguageHelp': '打印在摄影表等提交物上的语言。',
    'noCutSelected': '未选择镜头',
    'noticeNoFrameHere': '此处没有帧',
    'noticeNothingToCut': '没有可剪切的内容',
    'noticeNoConteLayer': '该镜头没有分镜图层',
    'noticeNoSeLayer':
        '该轨道没有显示在摄影表上的SE图层',
    'noticeLayerNotDrawable': '该图层不可绘制',
    'noticeLayerHidden': '该图层已隐藏',
    'noticeEditAttachOwner': '请编辑父图层',
    'noticeAttachNotSynced': '帧块与基准图层不同，无法改为同步',
    'noticePasteLeftOutOne': '{n} 项没有可放的位置，未粘贴',
    'noticePasteLeftOut': '{n} 项没有可放的位置，未粘贴',
    'commonCancel': '取消',
    'commonApply': '应用',
    'commonRefresh': '刷新',
    'commonClose': '关闭',
    'commonAffectedFiles': '相关文件',
    'commonYes': '是',
    'commonNo': '否',
    'leftSaveTitle': '未保存的项目',
    'leftSaveAskTemplate': '保存 {name} 时应用已关闭。要打开吗？',
    'commonNotice': '提示',
    'tlSharedColourEdit': '颜色编辑',
    'tlLayerColorKeepAsDefault': '存为默认颜色',
    'layerColorPresetsTitle': '图层颜色预设',
    'layerColorPresetAdd': '用当前颜色添加预设',
    'layerColorPresetBroughtTemplate': '已添加图层颜色预设“{name}”。',
    'exportNoCuts': '此项目暂无可导出的镜头。',
    'exportQueueEmpty': '队列中没有任务',
    'exportPresetsEmpty': '没有预设',
    'audioOffsetTitle': 'A/V 偏移',
    'audioOffsetHelp':
        '微调画面相对声音的显示时机。可测量的延迟会自动校正，此设置用于消除剩余部分 — 无线耳机通常落后 150~300 毫秒且不作任何报告。正值让画面更晚显示（声音迟到是常见情况）。',
    'audioOffsetLabel': '偏移',
    'audioUnitFrames': '帧',
    'audioDevicesTitle': '设备',
    'audioDevicesHelp': '播放使用的扬声器与录音使用的麦克风。更改自下次播放起生效；已拔出的设备将回退到系统默认。',
    'audioOutputLabel': '输出',
    'audioInputLabel': '输入',
    'audioSystemDefault': '系统默认',
    'audioDeviceDefaultSuffix': '（默认）',
    'audioDeviceMissingSuffix': '（未连接）',
    'audioSyncInspectorTitle': '同步检查器',
    'recordVoiceTooltip': '在播放头位置录制语音',
    'recordVoiceStopTooltip': '停止录音（放置素材）',
    'recordMicOpenFailed': '无法打开麦克风 — 请检查偏好设置▸音频以及系统麦克风权限。',
    'recordMicPermissionDenied': '麦克风访问已关闭 — 请在设置中允许 Anicel 使用麦克风。',
    'recordMicNotAllowed': '未允许使用麦克风 — 请在偏好设置▸音频中打开「允许麦克风」。',
    'recordMicStandIn': '所选麦克风未连接 — 已使用系统默认麦克风录制。',
    'recordMicGone': '麦克风已断开 — 录音到此为止。',
    'recordTakeClipped': '录音发生削波 — 块上的红角为标记。',
    'recordClipMarkerTooltip': '该录音已削波（电平过高）',
    'tlTransitionCrossingWarning': '超出镜头边界 — 未应用',
    'tlTransitionCutOl': '镜头 O.L',
    'audioMicGainLabel': '麦克风增益（dB）',
    'audioInputChannelLabel': '输入声道',
    'audioInputChannelDevice': '按设备',
    'audioInputChannelMonoMix': '单声道混合',
    'audioInputChannelLeft': '仅左声道',
    'audioInputChannelRight': '仅右声道',
    'audioClippingNoticeLabel': '削波警告（提示+块标记）',
    'audioDenoiseLabel': '降噪（仅人声 — 录拟音时请关闭）',
    'audioInputMeterLabel': '输入电平',
    'audioMicrophoneAllowedLabel': '允许麦克风',
    'audioTestSoundLabel': '测试声音',
    'audioCountInLabel': '倒数（秒）',
    'audioCueBeepsLabel': '提示音（ADR三响）',
    'audioStreamerLabel': '光带（切入扫过）',
    'recordNothingRecording': '当前没有在录音。',
    'recordTakeEmpty': '录音为空 — 没有可放置的内容。',
    'recordPlacementFailed': '录音未能放置。',
    'recordKeptInPool': '录音未能放置，已保留在媒体面板中。',
    'recordDroppedFramesTemplate': '已录音，但丢失了 {count} 帧（机器未能跟上）— 请检查这条录音。',
    'audioGainLabel': '增益',
    'audioPanLabel': '声像',
    'audioMute': '静音',
    'fpsAudioTitleTemplate': '{from} → {to}：声音怎么办？',
    'fpsAudioBody':
        '这两个帧率的实际速度相差 0.1%，而声音存在于真实时间中 — 无法同时保持帧精确与时间精确。\n\n• 保持音频时间：声音保持真实秒数；帧位置漂移 0.1%（约每 42 秒一帧）。\n\n• 拉伸音频 0.1%：按精确的 pulldown 比例重采样（听不出的音高变化 — 电视电影的标准做法），每个声音保持其精确的帧范围。',
    'fpsAudioKeep': '保持音频时间',
    'fpsAudioPull': '拉伸音频 0.1%',
    'feedbackTextOnly': '仅文字',
    'feedbackWithFiles': '附截图 / 视频（需登录 Google）',
    'selectionClosePolygon': '闭合形状',
    'selectionInvert': '反选到画布之外',
    'selectionInvertInCanvas': '在画布内反选',
    'toolSelectionMode': '模式',
    'commonSave': '保存',
    'commonOk': '确定',
    'commonDelete': '删除',
    'commonAdd': '添加',
    'commonRename': '重命名',
    'commonLink': '链接',
    'commonPreview': '预览',
    'windowTitleTemplate': '{action}（{target}）',
    'editNameAction': '编辑名称',
    'editConteWordsAction': '编辑内容',
    'renameLayerEmpty': '图层名称不能为空。',
    'renameCutEmpty': '镜头名称不能为空。',
    'renameGuideTitle': '重命名参考线',
    'renameGuideField': '参考线名称',
    'renameGuideEmpty': '参考线名称不能为空。',
    'deleteLayerTitle': '删除图层',
    'deleteLayersMessage': '要删除下列图层吗？',
    'deleteLayersHeading': '要删除的图层',
    'deleteEffectsHeading': '要删除的效果',
    'frameNameConflictTitle': '帧名称已存在',
    'frameNameConflictBody':
        '列表中的帧将使用同一图层中另一帧已在使用的名称。是否链接到使用该名称的帧？'
        '链接后相同名称共用同一张原画，列表中各帧的原画将被舍弃。',
    'linkedPasteConflictBody':
        '列表中的帧已在使用要粘贴的帧所带的名称。是否将粘贴的块链接到这些帧？'
        '链接后相同名称共用同一张原画：粘贴的块显示列表中的帧，复制来的原画不会带入。',
    'frameNameConflictListHeading': '要链接的帧',
    'keyNameConflictTitle': '关键帧名称已存在',
    'keyNameConflictBody':
        '同一项目的另一个关键帧已在使用此名称。是否链接到该关键帧？'
        '链接后同名的关键帧共用一个值：这些关键帧改用该值，原来的值将被舍弃。',
    'keyNameConflictListHeading': '关键帧所在的行',
    'rulerMarkerNewTitle': '新建标记',
    'rulerMarkerEditTitle': '编辑标记',
    'rulerMarkerTextLabel': '文本',
    'rulerMarkerColorLabel': '颜色',
    'rulerMarkerLengthLabel': '长度',
    'rulerMarkerColorYellow': '黄',
    'rulerMarkerColorOrange': '橙',
    'rulerMarkerColorPink': '粉',
    'rulerMarkerColorSky': '天蓝',
    'rulerMarkerColorViolet': '紫',
    'rulerMarkerColorWhite': '白',
    'seInstanceNewTitle': '新建 SE',
    'seInstanceEditTitle': '编辑 SE',
    'seNameLabel': '名称（说话者 — 留空则隐藏名条）',
    'seTypeLabel': '类型',
    'seDialogueLabel': '台词（原文）',
    'seReadingLabel': '台词（摄影表显示用）',
    'seReadingOld': '写下读音后台词已更改',
    'seReadingToDraft': '恢复为草稿',
    'seLinesReadInProject': 'SE块：台词（摄影表显示用）',
    'seLineStartLabel': '开始（从分镜格开头）',
    'seLineLengthLabel': '长度',
    'seDialogueOffsetLabel': '台词偏移',
    'seKomaPerGlyphLabel': '每字帧数',
    'seLinkedAudioLabel': '已链接音频',
    'seLinkedAudioNone': '无',
    'seAudioOffsetLabel': '偏移',
    'seUnlinkAudio': '解除链接',
    'keySideIncoming': '进入',
    'keySideOutgoing': '离开',
    'keySideKind.linear': '线性',
    'keySideKind.ease': '缓动',
    'keySideKind.fast': '快速',
    'keySideKind.auto': '平滑',
    'keySideKind.hold': '保持',
    'keyEaseInfluence': '影响',
    'keyPath': '路径',
    'keyPathKind.linear': '线性',
    'keyPathKind.bezier': '贝塞尔曲线',
    'keyPathKind.continuousBezier': '连续贝塞尔曲线',
    'keyPathKind.autoBezier': '自动贝塞尔曲线',
    'fxBasis.frame': '帧',
    'fxBasis.block': '块',
    'keyRoving': '漂浮',
    'keySideIncomingHelp':
        '值进入此关键帧的方式。线性：匀速 · 缓动：减速进入 · 快速：加速进入 · 平滑：按前后关键帧接续速度。影响：变化占区间的多少。',
    'keySideOutgoingHelp':
        '值离开此关键帧的方式。线性：匀速 · 缓动：缓慢出发 · 快速：迅速出发 · 平滑：按前后关键帧接续速度 · 保持：值保持到下一个关键帧。影响：变化占区间的多少。',
    'keyPathHelp':
        '位置经过此关键帧的路径形状。线性：在关键帧处转折 · 贝塞尔曲线：前后手柄各自的方向 · 连续贝塞尔曲线：两个手柄连成一条直线 · 自动贝塞尔曲线：按前后关键帧平滑弯曲。',
    'keyRovingHelp':
        '关键帧保留其在路径上的位置，交出时间：在前后保有时间的关键帧之间，自动移到速度均匀的帧（After Effects 的 Rove Across Time）。第一个和最后一个关键帧不会漂浮。',
    'cameraPath': '摄影机路径',
    'cameraPathOff': '关',
    'cameraPathSpace': '空间',
    'cameraPathSpaceTime': '空间＋时间',
    'cameraPathAllKeys': '全部关键帧',
    'cameraPathAroundPlayhead': '播放头附近',
    'cameraPathTickEvery': '点间隔',
    'cameraPathAround': '前后',
    'fxSettings': 'Fx 设置',
    'motionPath': '运动路径',
    'convertLinkedCutTitle': '转换为链接镜头',
    'convertLinkedCutBodyTemplate': '将“{cut}”（原本）与另一个镜头链接。同名图层会合并为一张共用画面。',
    'convertLinkedCutTargetLabel': '链接的镜头',
    'convertLinkedCutLinksHeading': '链接的图层',
    'convertLinkedCutReplacedTemplate': '“{cut}”中的以下原画将被原本的替换（以原本为准）。',
    'convertLinkedCutReplacedHeading': '被替换的原画',
    'convertLinkedCutSettingsHeading': '被替换的图层设置',
    'convertLinkedCutKeysHeading': '被替换的关键帧',
    'convertLinkedCutJoiningTemplate': '{count} 张原画加入共用集合。',
    'convertLinkedCutTargetGainsHeadingTemplate': '添加到“{cut}”的图层',
    'convertLinkedCutOriginGainsHeading': '添加到本镜头的图层',
    'convertLinkedCutNothing':
        '没有可链接的内容 — 两个镜头已完全链接，'
        '或没有可共用的绘制图层。',
    'convertLinkedCutUndoNote': '撤销会还原此次转换涉及的所有镜头。',
    'convertLinkedCutResizeFirst':
        '两个镜头的画布尺寸不同。共用镜头共享同一张画，因此以原镜头的尺寸为准 '
        '— 建议先统一尺寸再进行更改。',
    'guideKindSymmetry': '对称',
    'guideKindPerspective': '透视',
    'guideDelete': '删除参考线',
    'guideShow': '在画布上显示',
    'guideActsOn': '正在作用于笔画',
    'guideActsOff': '未作用',
    'guideLibraryEmpty': '此镜头还没有参考线',
    'noGuideSelected': '未选择参考线',
    'guideLineCount': '份数',
    'guideMirrorMode': '轴对称',
    'guideMirrorModeOn': '副本左右翻转（真正的镜像）。',
    'guideMirrorModeOff': '副本只是旋转 — 不会翻转。',
    'guideEyeLevelShow': '显示视平线',
    'guideEyeLevel': '视平线',
    'guideVisibleLabel': '显示',
    'guideColor': '颜色',
    'guideConstrainToEyeLevel': '将消失点固定在视平线上',
    'guideConstrainToEyeLevelNote': '对下一次拖动生效；不会移动已放置的。',
    'guideVanishingPoint': '消失点',
    'guideVanishingPointAtInfinity': '平行（无穷远）',
    'guideAddVanishingPoint': '新建消失点',
    'guideDeleteVanishingPoint': '删除消失点',
    'guideParallel': '平行',
    'guideParallelAngle': '角度',
    'guideLineDensity': '线条密度',
    'guideRasterize': '栅格化',
    'referenceStrokeRasterizeAsk': '该图层处于参照状态。要栅格化吗？',
    'closeProjectTitle': '关闭项目？',
    'shortcutAction.file-new': '新建项目',
    'untitledProjectTab': '未命名 {n}',
    'fileOpenInAnotherTab': '该文件已在另一个标签页中打开。',
    'openNewerFormat': '此项目由更新版本的 Anicel 保存，无法打开。',
    'openOlderFormatTemplate':
        '此项目为格式 {saved}，无法打开（此 Anicel 从格式 {oldest} 起才能打开）。',
    'openedNewerFormat':
        '此项目由更新版本的 Anicel 保存。此版本不认识的部分可能不会显示。为保护原文件，保存时会询问新的位置（此处未显示的部分不会保存到那里）。',
    'closeProjectBody': '关闭前要保存更改吗？',
    'closeProjectVanishedBody':
        '此项目的文件已不在。现在关闭会一并失去只存在于该文件中的画稿。'
        '选择「保存」会将当前仍打开的内容重新写回原位置。',
    'commonDontSave': '不保存',
    'commonSaveAs': '另存为',
    'saveAsTitle': '另存为',
    'saveProgressRunning': '正在保存…',
    'savePrepareRunning': '正在准备…',
    'saveStepKeepingLeftBehind': '正在暂存移除的媒体…',
    'saveStepPressing': '正在压缩更改的赛璐珞…',
    'saveStepProject': '正在写入项目…',
    'saveStepCels': '正在写入赛璐珞…',
    'saveStepChecking': '正在校验要内嵌的文件…',
    'saveStepMedia': '正在写入媒体…',
    'saveStepConforms': '正在写入为播放转换的音频…',
    'saveStepFonts': '正在写入字体…',
    'saveStepCompacting': '正在填补文件中的空隙…',
    'saveStepHandingBack': '正在将文件交还给原文档…',
    'resizeProgressRunning': '正在调整尺寸…',
    'bakeProgressRunning': '正在栅格化…',
    'pasteProgressRunning': '粘贴中…',
    'duplicateProgressRunning': '复制中…',
    'workProgressRunning': '正在处理…',
    'pictureTradeTitle': '交换画稿',
    'neverSavedOnTheCanvas': '尚未保存过',
    'unsavedAutosaveTitle': '保存你的项目',
    'unsavedAutosaveBody':
        '此项目从未保存过，自动保存没有可写入的位置。选择一个文件后，'
        '自动保存就会开始守护它。',
    'commonNotNow': '暂不',
    'topStripProject': '项目',
    'topStripSettings': '设置',
    'menuPlay': '播放',
    'menuPause': '暂停',
    'shortcutAction.file-open': '打开文件',
    'shortcutAction.file-open-folder': '打开文件夹',
    'shortcutAction.file-open-photos': '从照片图库打开',
    'shortcutAction.file-open-camera': '用相机拍摄并打开',
    'shortcutAction.file-open-clipboard': '从剪贴板打开',
    'shortcutAction.file-export': '导出',
    'shortcutAction.edit-keyboard-shortcuts': '键盘快捷键',
    'shortcutAction.edit-preferences': '偏好设置',
    'shortcutAction.work-settings': '作品设置',
    'menuAction.file-save-as': '项目(.anicel)',
    'menuAction.file-open': '文件',
    'menuAction.file-open-photos': '照片图库',
    'menuAction.file-open-camera': '相机',
    'menuAction.file-open-clipboard': '剪贴板',
    'menuAction.project-settings': '项目设置',
    'shortcutAction.cut-create-linked': '创建链接镜头',
    'shortcutAction.cut-convert-linked': '转换为链接镜头',
    'shortcutAction.cut-split-into-one-project': '将镜头分离为新项目（全部镜头一个项目）',
    'shortcutAction.cut-split-each-into-a-project': '将镜头分离为新项目（每个镜头一个项目）',
    'shortcutAction.cut-canvas-size': '画布尺寸',
    'menuAction.window-panels': '面板',
    'shortcutAction.window-tool-rail-right': '工具条在右侧',
    'shortcutAction.window-region-on-top': '时间轴区域置顶',
    'shortcutAction.window-brush-bar': '画笔栏',
    'shortcutAction.window-rail-tools-only': '工具条只放工具',
    'shortcutAction.window-full-screen': '全屏',
    'shortcutAction.window-region-fold': '折叠 / 展开时间轴区域',
    'shortcutAction.window-reset-layout': '重置工作区布局',
    'menuAction.edit-debug': '调试',
    'shortcutAction.edit-debug-window': '调试窗口',
    'shortcutAction.help-about': '关于 Anicel',
    'shortcutAction.help-send-feedback': '发送反馈',
    'fileOpenTitle': '打开项目',
    'fileStorageOffNotice': '存储访问已关闭 — 应用文件夹之外的文件需要"所有文件"权限。',
    'fileOpenSettings': '打开设置',
    'folderNoPathMessage': '云端文档在此设备上没有文件路径，无法重新链接。',
    'replaceFileTitle': '替换文件？',
    'replaceFileMessageTemplate': '{name} 已存在于此处。',
    'replaceFilesTitle': '替换文件？',
    'replaceFilesMessage': '{n}个文件已存在于此处。',
    'commonReplace': '替换',
    'folderNoPathTitle': '此位置没有文件路径',
    'folderStorageOffTitle': '存储访问已关闭',
    'folderPickUnavailable': '无法打开文件夹选择器。',
    'placeRefused': '该位置未接受此文件。',
    'photoCameraOff': '此应用的相机已关闭。',
    'photoNoCamera': '此设备没有相机。',
    'photoWindowUnavailable': '无法打开照片窗口。',
    'recentProjectsTitle': '最近的项目',
    'recentReconnect': '重新连接',
    'sortAscending': '升序',
    'canvasSizeTitle': '画布尺寸',
    'cameraSizeTitle': '摄影机尺寸',
    'canvasWidthLabel': '宽度（px）',
    'canvasHeightLabel': '高度（px）',
    'canvasSizePresets': '预设',
    'canvasAdjustOnCanvas': '在画布上调整',
    'cameraRatioFree': '自由',
    'cameraRatioCurrent': '当前比例',
    'commonResize': '调整尺寸',
    'inputPressureCurve': '压感曲线',
    'inputCurveFastStrokes': '快速笔画用曲线连接',
    'inputPenByItsReports': '直接读取数位板信号',
    'inputPenByItsReportsHelp':
        '实验性功能。直接读取驱动平滑之前的数位板信号，线条能更快跟上笔。'
        '首次开启时，在找出信号的读法之前，大约十五笔仍与以前相同。'
        '无法找出读法的数位板，或笔被识别为鼠标时，开启后也不会有变化。'
        '如果线条偏移或压感异常，请将其关闭。',
    'inputCanvasHeading': '画布',
    'inputRightClick': '右键 / 笔侧键',
    'inputWheelClick': '滚轮点击 / 笔上键',
    'inputPenTail': '笔尾（把笔倒过来）',
    'inputCanvasTouchHeading': '画布触摸',
    'inputIgnoreTouch': '忽略所有触摸',
    'inputDragOneFinger': '单指拖动',
    'inputDragTwoFingers': '双指拖动',
    'inputDragThreeFingers': '三指拖动',
    'inputExtraFinger': '加指修饰键',
    'inputExtraFingerHelp': '手势进行中再加一根手指会约束它 — 缩放/旋转/画笔大小吸附，逐帧微调。',
    'inputFingersDecideAfter': '手指确定时间',
    'inputFingersDecideAfterHelp':
        '手指不动停留这么久，就定为该手指数的操作；之后再加的手指是修饰键。关：只有移动才会确定。',
    'inputStrokeFinger': '手指笔画修饰键',
    'inputStrokeFingerHelp': '绘制时另一根手指按在屏幕上，笔画会锁定到最近的45°方向（与Shift相同）。',
    'inputCurveFingerStarts': '手指笔画的开头用曲线连接',
    'inputCurveFingerStartsHelp': '线条的开头会稍晚一点显示。',
    'inputFlipHaptics': '翻页震动',
    'inputFlipHapticsHelp': '每当翻页落到另一张画上时轻震一下。空白处不震动，没有马达的设备也不会。',
    'inputTwoFingerRotation': '双指旋转',
    'inputTwoFingerRotationHelp': '关闭：导航手势只做平移和缩放（旋转按钮与快捷键保留）。',
    'inputRotationLock': '修饰键锁定旋转',
    'inputRotationLockHelp': '开启：额外的手指会冻结角度（纯平移 + 吸附缩放）。关闭（默认）：吸附角度。',
    'inputRotationSnap': '旋转吸附',
    'inputZoomSnaps': '缩放吸附（%）',
    'inputZoomCeiling': '锁定最大缩放（%）',
    'inputTabletHeading': '数位板服务',
    'inputTabletStandard': '标准（默认）',
    'inputTabletStandardHelp': '系统指针通道（Windows Ink）— 适合新版驱动和内置笔。',
    'inputTabletWintab': 'Wintab',
    'inputTabletWintabHelp': '直接从数位板驱动读取压感 — 当笔没有压感或被识别为触摸/鼠标时的退路。',
    'inputTabletAutoDemoted': '已切回 Standard：在 Wintab 通道下，笔完全无法到达窗口。',
    'dragActionFlip': '翻页（帧 / 图层）',
    'dragActionScreen': '画面（平移·缩放·旋转）',
    'dragActionBrushSize': '画笔大小',
    'dragActionDraw': '触摸绘制',
    'commonNone': '无',
    'mapEyedropper': '吸管',
    'mapEraser': '橡皮',
    'mapPan': '抓手',
    'mapUndo': '撤销',
    'mapRedo': '重做',
    'holdReturnToTool': '返回原工具',
    'holdKeep': '保持',
    'macMenuHide': '隐藏 Anicel',
    'macMenuQuit': '退出 Anicel',
    'prefsTitle': '偏好设置',
    'prefsInput': '输入',
    'prefsAutosave': '自动保存',
    'prefsAudio': '音频',
    'prefsLanguage': '语言',
    'prefsAccent': '强调色',
    'prefsSystem': '系统',
    'prefsMemory': '内存',
    'memoryProcessTotal': '本应用占用的内存',
    'memoryGpuTotal': '本应用占用的显存',
    'memoryTracked': '已知明细',
    'memoryUntracked': '其他(引擎、Dart、字体)',
    'memoryAvailable': '尚可使用',
    'memoryPinned': '屏幕上显示的画面',
    'memoryDeviceTotal': '设备内存',
    'memoryAllowance': '应用配额',
    'memoryAllowanceAutomatic': '恢复自动配额',
    'memoryRam': '内存',
    'memoryVram': '显存',
    'memoryRamSharedWithGpu': '与 GPU 共用',
    'memoryDeviceVram': '设备显存',
    'memoryBudget': '系统预算',
    'memoryVramUntracked': '其他(引擎、驱动)',
    'memoryUnderAllowance': '应用配额之内',
    'memoryItemDrawings': '画稿原件',
    'memoryItemSheetInk': '纸面手写',
    'memoryItemUndo': '撤销记录',
    'memoryUndoStepsTemplate': '{n}步',
    'memoryPlaybackCache': '播放缓存',
    'memoryPlaybackCacheTemplate': '{n}秒',
    'memoryPlaybackCacheHelp':
        '决定提前准备播放头之后多少秒的画面。更远的部分不会准备。越长播放越流畅，但会占用更多内存和 CPU。',
    'memoryItemFramePictures': '画面缓存',
    'memoryItemBrushTips': '笔尖',
    'memoryItemPanelRasters': '面板栅格',
    'memoryItemViewerPages': '查看器页面',
    'memoryItemImageCache': '图像缓存',
    'memoryItemStoryboardThumbnails': '分镜缩略图',
    'memoryItemSheetImages': '纸面图像',
    'memoryItemTextImages': '文字图像',
    'memoryItemStrokePreviews': '笔画预览',
    'memoryItemTimelineTiles': '时间轴图块图像',
    'memoryItemMoviePictures': '引用视频帧',
    'memoryItemMovieDecoders': '引用视频解码器',
    'memoryItemTileImages': '画布图块图像',
    'memoryItemEngineScratch': '绘图引擎工作缓冲区',
    'memoryItemGpuInSystem': '位于内存的显存',
    'memoryOutsideAllowance': '应用配额之外',
    'memoryUndoStepsHelp':
        '为撤销而保留的编辑步数。满了以后从最早的一步开始丢弃。',
    'memoryAllowanceHelp':
        '应用配额之内各项合计可用的上限，由这些项分着用。',
    'memoryBudgetHelp':
        '操作系统在 GPU 专用显存中给本应用的预算。超出后，系统会把本应用的图像移到内存。',
    'memoryDeviceTotalHelp':
        '本设备的全部内存。',
    'memoryDeviceVramHelp':
        '本设备 GPU 独立于内存的全部专用显存。',
    'memoryProcessTotalHelp':
        '操作系统算作本应用自身的内存，与任务管理器或活动监视器为本应用显示的数字相同。',
    'memoryGpuTotalHelp':
        '本应用占用的 GPU 专用显存，按操作系统的统计。',
    'memoryTrackedHelp':
        '本应用用量中下方各项能说明的部分，即各项之和。是条上的强调色部分。',
    'memoryAvailableHelp':
        '本应用还能使用的内存，由操作系统给出：在 Windows、Linux 和 Android 上是本设备的空闲内存，在 Apple 设备上是系统还允许本应用使用的量。',
    'memoryVramAvailableHelp':
        'GPU 专用显存中系统预算的剩余量。',
    'memoryRamSharedWithGpuHelp':
        '本设备的 GPU 没有独立显存，与内存共用；GPU 持有的图像也计入这里的内存。',
    'memoryUntrackedHelp':
        '本应用用量中不属于任何一项的部分：Flutter 引擎、Dart 堆、字体等。',
    'memoryVramUntrackedHelp':
        '本应用 GPU 专用显存用量中不属于任何一项的部分：框架、驱动和引擎自身的图像与工作缓冲区。',
    'memoryUnderAllowanceHelp':
        '受应用配额限制的各项，由它们分着用配额。',
    'memoryOutsideAllowanceHelp':
        '不受应用配额限制的各项，以及不属于任何一项的部分。',
    'memoryItemDrawingsHelp':
        '内存中已画赛璐珞的像素，也包括为移动或变形而拿起的像素、剪贴板中的图像，以及为重画而保留的记录。',
    'memoryItemSheetInkHelp':
        '纸面(分镜用纸、卡袋、摄影表、查看器)上的手写中，位于内存的部分。',
    'memoryItemUndoHelp':
        '为撤销而保留的编辑，以及为再次放下而持有的笔画所占的内存。',
    'memoryItemFramePicturesHelp':
        '为屏幕和播放制作的帧画面，保留下来以便不重画就能再次显示。括号内是其中当前显示在屏幕上的部分，显示期间不会释放。',
    'memoryItemBrushTipsHelp':
        '笔尖图像，以及剪切工具作为笔尖持有的片段。',
    'memoryItemPanelRastersHelp':
        '面板内容不变期间，把面板保存成一张静止图像，以免重画。',
    'memoryItemViewerPagesHelp':
        '查看器、导出预览和导入预览为显示而画出的页面，保留下来以便再次显示。',
    'memoryItemImageCacheHelp':
        'Flutter 自己的图像缓存：应用自带的图像文件读入后的内容。',
    'memoryItemStoryboardThumbnailsHelp':
        '分镜的缩略图：每一格的画面，以及大行显示的赛璐珞画面。',
    'memoryItemSheetImagesHelp':
        '放在纸面上的图像：标志、封面图，以及手写上的照片等。',
    'memoryItemTextImagesHelp':
        '先烘焙成平滑图像、之后从中绘制的文字：缩得太小、每次都无法画清楚的文字，例如缩小后纸面上的台词。',
    'memoryItemStrokePreviewsHelp':
        '笔刷列表为每个预设显示的示例笔画。',
    'memoryItemTimelineTilesHelp':
        '时间轴的画面：各行的图块、帧网格用来显示它们的纹理，以及网格在帧之间保留的内容。',
    'memoryItemMoviePicturesHelp':
        '引用视频中为显示而解码的帧画面。',
    'memoryItemMovieDecodersHelp':
        '为读取而打开的引用视频的解码器缓冲区。',
    'memoryItemTileImagesHelp':
        'GPU 上的画布画面：每个已画图块的画面、容纳它们的引擎页面，以及进行中的选区、填充和笔画的画面。',
    'memoryItemEngineScratchHelp':
        '绘图引擎的工作缓冲区。它会长到迄今最大任务所需的大小并保持下去。',
    'memoryItemGpuInSystemHelp':
        '位于内存中的 GPU 存储：本应用写入 GPU 工作并读回结果的缓冲区。',
    'containerAreaSettings': '设置',
    'containerAreaDiagnostics': '诊断日志',
    'containerAreaSessionScratch': '会话暂存区',
    'containerTotal': '合计',
    'saveCelsLostTemplate': '已保存，但有 {count} 张画面未能包含：存放它们的项目文件在项目打开期间被删除了。',
    'saveCelsLostHeading': '相关画面',
    'saveCelsLostGone': '项目中已不存在的画面',
    'saveCelsUnreadTemplate':
        '已保存，但有 {count} 张画面无法读取，未包含在内。这些画面保持未保存，下次保存时再次尝试；文件中之前保存的画面保持不变。',
    'saveCelsLostRoomTemplate': '已保存，但有 {count} 张画面未能包含：内存不足时应用移到自己工作文件夹里的那些画面的副本，在项目打开期间被删除了。',
    'saveCelsLostRoomHeading': '应用暂存过的画面',
    'saveFailedTitle': '无法保存',
    'saveFailedFileInUse': '另一个程序（同步、杀毒软件或打开了此文件的应用）正在使用此文件，因此无法覆盖。',
    'saveFailedReadOnly': '此文件或其文件夹为只读，无法写入。',
    'saveFailedDiskFull': '保存位置的空间不足。',
    'saveFailedLocationGone': '无法访问保存位置——驱动器已移除、网络已断开，或文件夹已被删除。',
    'saveFailedReplaceRefused': '此位置（云端或“文件”应用）拒绝替换该文件。',
    'saveFailedEngineRead': '无法从显卡读回画面，文件未作更改。',
    'saveFailedEngineReadNoCopy': '失败副本同样需要读回，因此未创建——请在关闭程序前再次保存。',
    'saveFailedUnknown': '写入文件时出错。',
    'saveFailedCopyKept':
        '目前的工作已保存在应用内的失败副本中。程序关闭后失败副本会消失——如需保留，请用“备份失败副本…”保存到您选择的位置。',
    'saveFailedNoCopy': '也无法写入失败副本——请用“另存为”保存到其他位置。',
    'saveFailedRetry': '排除原因后再次保存，即会保存到原文件。',
    'saveFailedDetailsHeading': '详细信息',
    'saveFailedCopyLineTemplate': '失败副本：{path}',
    'saveFailedErrorLineTemplate': '错误：{error}',
    'shortcutAction.file-back-up-failed-copy': '备份失败副本',
    'failedCopyPickTitle': '要备份的失败副本',
    'failedCopyVanishOnClose': '程序关闭后失败副本会消失。',
    'failedCopyBackingUp': '正在备份…',
    'closeProjectFailedCopyBody':
        '此项目未能保存的工作只存在于应用内的失败副本中，程序关闭后失败副本会消失。选择“保存”会再次写入同一文件。如需保留到别处，请先取消，再使用文件菜单中的“另存为”或“备份失败副本…”。',
    'projectFileVanished':
        '此项目的文件已不在原处 — 可能被删除或移动了。若还能从回收站恢复，请现在恢复：已保存过的画面只存在于该文件中。',
    'unreadCelTitle': '无法读取画面',
    'unreadCelHeading': '未能读取的画面',
    'unreadCelStillUnread': '仍无法读取',
    'unreadCelLastSavedUnread': '上次保存的画面也无法读取',
    'unreadCelFromHistoryFailed': '无法从历史记录恢复',
    'unreadCelsOnTheCanvasTemplate': '未能读取的画面 {count}',
    'changedCelsOnTheCanvasTemplate': '数据已改变的画面 {count}',
    'changedCelTitle': '此画面与保存时不同',
    'changedCelHeading': '数据已改变的画面',
    'changedCelWhy': '项目文件中此画面的数据在保存后发生了改变，可能是磁盘故障或复制出错。现按读取到的内容显示，部分可能与保存时不同。',
    'changedCelAsItIs': '照此使用',
    'changedCelAsItIsTip': '将现在显示的画面作为此画面使用。下次保存时重新写入，不再提示。',
    'changedCelResetTip': '将此画面从空白重新开始。现在显示的画面将丢失，此画面的撤销历史也会被切断，且撤销无法恢复。',
    'changedCelCancelTip': '不做任何更改。提示会保留。',
    'unreadCelFileGone': '存放此画面的项目文件已不存在——已被删除或移动。',
    'unreadCelFileBusy': '存放此画面的项目文件仍在，但重新读取也无法读取。',
    'unreadCelFileTorn': '项目文件中此画面的数据已损坏，重新读取也无法读取。',
    'unreadCelRoomGone': '内存不足时应用移到自己工作文件夹里的此画面的副本已不存在。',
    'unreadCelRoomBusy': '内存不足时应用移到自己工作文件夹里的此画面的副本仍在，但重新读取也无法读取。',
    'unreadCelMovieGone': '此画面是影片中的一帧，但该影片文件已不存在——已被删除或移动。',
    'unreadCelMovieUnread': '此画面是影片中的一帧，但本设备无法读取该影片。在媒体查看器中打开可查看原因。',
    'unreadCelReadAgain': '重新读取',
    'unreadCelReadAgainToDraw': '不会丢失任何内容。读取成功则关闭此窗口，可在该画面上照常绘制；读取失败则窗口保留。',
    'unreadCelReadAgainToExport': '不会丢失任何内容。读取成功则带上该画面继续导出；读取失败则窗口保留。',
    'unreadCelReadAgainToCarryOn': '不会丢失任何内容。读取成功则关闭此窗口，并继续完成所按的操作；读取失败则窗口保留。',
    'unreadCelCancelTakeTip': '不做任何更改：剪贴板、画面和参照均保持原样。',
    'unreadCelLastSaved': '载入上次保存的画面',
    'unreadCelLastSavedTip': '将此画面换成上次保存时的画面。该次保存之后对此画面所做的工作将丢失，且撤销无法恢复。',
    'unreadCelNoLastSavedTip': '项目文件中没有此画面的保存版本——它从未被保存过。',
    'unreadCelFromHistory': '从历史记录恢复',
    'unreadCelFromHistoryTip': '将此画面恢复为撤销历史最后留下的样子。历史记录保持不变。',
    'unreadCelHistoryOnDiskTip': '撤销历史将此画面存放在磁盘而非内存中，因此无法在此恢复。',
    'unreadCelNoHistoryTip': '撤销历史中没有此画面的操作。',
    'unreadCelClearUndo': '清除撤销历史',
    'unreadCelClearUndoTip': '画面保持现状，之后无法再撤销到更早的状态。',
    'unreadCelClearRedo': '清除重做历史',
    'unreadCelClearRedoTip': '画面保持现状，之后无法再重做已撤销的操作。',
    'unreadCelReset': '重置',
    'unreadCelResetTip': '将此画面从空白重新开始。未能读取的画面将丢失，此画面的撤销历史也会被切断，且撤销无法恢复。',
    'unreadCelCancelTip': '不做任何更改。画面保持原样，下次绘制时会重新读取。',
    'unreadCelLeaveOut': '不含此画面导出',
    'unreadCelLeaveOutTip': '不含此画面继续导出，结束后告知缺少的内容。项目中的画面保持不变。',
    'unreadCelSaveWithout': '不含此画面保存',
    'unreadCelSaveWithoutTip':
        '其余内容全部保存，并告知缺少的画面。此画面保持未保存，下次保存时再次尝试；文件中之前保存的画面保持不变。',
    'unreadCelReadAgainToSave': '不会丢失任何内容。读取成功则带上该画面继续保存；读取失败则窗口保留。',
    'unreadCelCancelSaveTip': '不写入任何内容。文件保持原样，作品保持未保存。',
    'gpuRefusedNotice': '显卡未能完成操作。刚才的操作可能没有生效。请保存后重新启动程序。',
    'gpuTooLargeNotice': '效果或画面超出了此显卡一次能绘制的大小，因此未能绘制。调低效果的数值后会重新绘制。',
    'refusedFrameTitle': '未能绘制一帧',
    'refusedFrameHeading': '未能绘制的帧',
    'refusedFrameWhy': '显卡未能绘制此帧。可能是显存不足。',
    'refusedFrameDrawAgain': '重新绘制',
    'refusedFrameDrawAgainTip': '不会丢失任何内容。会再次绘制此帧；若仍无法绘制，警告会保留。',
    'refusedFrameDrawAgainToExport': '不会丢失任何内容。能绘制则带上此帧继续导出；若不能，会再次询问。',
    'refusedFrameLeaveOutTip': '不含此帧继续导出，结束后告知缺少的内容。在影片中，该位置为空白画面。项目保持不变。',
    'gpuStartedAgainNotice': '显卡已重新启动。您可以继续工作。正在绘制的笔画可能没有生效。',
    'gpuWentUnsaid': '无法确定原因。常见原因是显卡驱动更新、从睡眠中唤醒或驱动程序错误。',
    'gpuWentByMemory': '原因：显存不足。',
    'gpuWentByThisApp': '原因：很可能是本程序发送的操作显卡未能完成。',
    'gpuWentByRemoval': '原因：很可能是显卡驱动已更新，或显卡被禁用或断开。这不是本程序造成的。',
    'gpuWentByReset': '原因：显卡收到无效命令后被重置。无法确定该命令来自本程序还是其他程序。',
    'gpuWentByDriver': '原因：显卡驱动内部发生错误。',
    'screenWentTitle': '绘制画面的图形设备已停止。',
    'screenWentMessage':
        '画面已无法继续绘制。点击“保存并重新启动”会保存所有打开的项目，然后用相同的项目重新启动程序。',
    'screenWentSaveAndRestart': '保存并重新启动',
    'screenWentQuitWithoutSaving': '不保存并退出',
    'screenWentNotSaved': '有项目未能保存，因此没有重新启动程序。',
    'screenWentStrokesLost': '最后的部分笔画未能恢复。以下项目没有保存到其文件，而是另行保留，重新启动后会询问是否打开。',
    'screenWentNotStarted': '无法重新启动程序。项目已保存，请关闭程序后重新启动。',
    'accent1Help': '用于选区、播放头和已启用的开关。',
    'sheetFormatTitle': '摄影表格式',
    'sheetFieldTitle': '标题',
    'sheetFieldEpisode': '集数',
    'sheetFieldScene': '场',
    'sheetFieldCut': '镜头',
    'sheetFieldTime': '时长',
    'sheetFieldName': '作画',
    'sheetFieldSheet': '表号',
    'workSettingsTitle': '作品设置',
    'workSettingsStaff': '人员设置',
    'workLogo': '公司标志',
    'workCover': '封面图',
    'staffWorker': '作业者',
    'namesUsed': '项目中用过的名称',
    'sheetVisibleBoxes': '显示的栏位',
    'sheetStretchLineAction': '延长线 · ACTION',
    'sheetStretchLineCell': '延长线 · CELL',
    'sheetBookNamesShortened': 'BOOK名重复省略',
    'sheetStretchLineHelp': '在超过 N 格的保持或 × 中，从下一格开始画线',
    'sheetStretchLineOn': '有',
    'sheetStretchLineOff': '无',
    'sheetPaper': '摄影表用纸',
    'sheetFormsTitle': '公司用纸',
    'sheetFormsMine': '我的用纸',
    'sheetFormImport': '载入用纸…',
    'sheetFormExport': '导出…',
    'sheetFormBroughtTemplate': '已添加用纸“{name}”。',
    'sheetFormFitTitle': '对齐用纸',
    'sheetFieldNone': '无',
    'sheetFormHeaderGroup': '表头',
    'sheetFormBoxWidth': '宽度',
    'sheetFormBoxAdd': '添加栏',
    'sheetFormBoxRemove': '删除栏',
    'sheetFormNumber.infoLeft': '左',
    'sheetFormNumber.infoTop': '上',
    'sheetFormNumber.infoTitle': '标题行高',
    'sheetFormNumber.infoBody': '栏高',
    'sheetFormMemoGroup': '备注栏',
    'sheetFormLogoGroup': '标志',
    'sheetFormNumber.memoLeft': '左',
    'sheetFormNumber.memoTop': '上',
    'sheetFormNumber.memoWidth': '宽度',
    'sheetFormNumber.memoHeight': '高度',
    'sheetFormNumber.logoLeft': '左',
    'sheetFormNumber.logoTop': '上',
    'sheetFormNumber.logoWidth': '宽度',
    'sheetFormNumber.logoHeight': '高度',
    'sheetFormSampleName': '名字',
    'sheetFormSampleDialogue': '台词',
    'sheetFormSampleMemo': '备注',
    'sheetFormRefit': '重新对齐…',
    'sheetFormPaperSize': '用纸',
    'sheetFormBodies': '区块数',
    'sheetFormBodyGroup': '正文区块',
    'sheetFormColumnsGroup': '列',
    'sheetFormRowsGroup': '行',
    'sheetFormNumber.left': '左',
    'sheetFormNumber.top': '上',
    'sheetFormNumber.height': '高度',
    'sheetFormNumber.gap': '区块间距',
    'sheetFormNumber.actions': 'ACTION 数',
    'sheetFormNumber.actionWidth': 'ACTION 宽',
    'sheetFormNumber.frameNumberWidth': '编号宽',
    'sheetFormNumber.dialogueWidth': '台词宽',
    'sheetFormNumber.cells': 'CELL 数',
    'sheetFormNumber.cellWidth': 'CELL 宽',
    'sheetFormNumber.cameras': 'CAMERA 数',
    'sheetFormNumber.cameraWidth': 'CAMERA 宽',
    'sheetFormNumber.head': '表头',
    'sheetFormNumber.row': '行高',
    'sheetFormNumber.second': '1秒',
    'xdtsViewerRateRefused': 'XDTS Viewer 按每秒24格计数 — 仅限24fps项目',
    'sheetRowsLeftOff': '{n}行放不进用纸',
    'sheetSixSecondsFull': '6秒表每栏最多{most}列 — 本镜头有{n}列',
    'sheetThreeSeconds': 'Anicel 3秒',
    'sheetSixSeconds': 'Anicel 6秒',
    'sheetBrushAllow': '允许画笔',
    'conteCoverPage': '封面',
    'conteBlankPage': '空白页',
    'conteAddPanel': '添加画格',
    'contePanelLength': '画格时长',
    'conteFormatTitle': '分镜用纸格式',
    'conteFrontIn': '包含',
    'conteFrontOut': '不含',
    'conteForm': '样式',
    'conteFormAnalog': '传统',
    'conteFormDigital': '数字',
    'conteOutline': '画面黑框',
    'conteOutlineOn': '有',
    'conteOutlineOff': '无',
    'conteFixedText': '固定文本',
    'conteCameraRoom': '镜头运动',
    'conteWordsSize': '内容・台词字号',
    'conteFont': '字体',
    'contePdfFontLeftOut': '此字体的制作方禁止嵌入文档，PDF 中将以应用字体输出。',
    'conteCameraRoomGrows': '扩大格子',
    'conteCameraRoomInCell': '收在格内',
    'conteCameraRoomAsSheet': '按样式',
    'conteCameraRoomAll': '整体设置',
    'conteCameraRoomCurrentCutTemplate': '当前镜头({name})',
    'conteCameraRoomSelectedCutsTemplate': '已选镜头({count}个)',
    'envelopeFormatTitle': '卡袋版式',
    'envelopeForm': '样式',
    'sheetModeNotation': '标注表（重复·保持文字）',
    'sheetModeData': '数据表（与导出一致）',
    'instructionsTitle': '指示记号',
    'instructionEditTooltip': '编辑指示记号',
    'instructionDeleteTooltip': '删除指示记号',
    'instructionAddButton': '新建指示记号',
    'instructionDefTitle': '指示记号',
    'instructionDefNameLabel': '名称（FI、PAN 等）',
    'instructionDefNameEmpty': '指示记号名称不能为空。',
    'instructionEventEditTitle': '编辑指示',
    'instructionEventAddTitle': '新建指示',
    'instructionMarkLabel': '指示（记号）',
    'instructionStrengthLabel': '强度',
    'instructionStrengthWeak': '弱',
    'instructionStrengthMedium': '中',
    'instructionStrengthStrong': '强',
    'instructionMarkNone': '（无）',
    'instructionNameLabel': '名称（留空则用记号名）',
    'instructionStartLabel': '起点名称（A）',
    'instructionEndLabel': '终点名称（B）',
    'instructionEditSetButton': '编辑指示记号',
    'instructionEditorIcon': '图标',
    'instructionEditorColor': '颜色',
    'instructionEditorMark': '记号',
    'gpuPreferenceLabel': 'GPU',
    'gpuInUseLabel': '正在使用的 GPU',
    'gpuPreferenceHelp': '在有多个 GPU 的电脑上，Anicel 启动时向 Windows 请求的 GPU 类型。',
    'gpuPreferenceAuto': '自动',
    'gpuPreferenceLowPower': '节能',
    'gpuPreferenceHighPerformance': '高性能',
    'gpuPreferenceNextLaunch': '下次启动 Anicel 时生效。',
    'gpuPreferenceNotOnMacOS': '在 macOS 上，Anicel 无法选择 GPU。',
    'gpuPreferenceDriverPicks': '在 Linux 上，由显卡驱动选择 GPU。',
    'gpuPreferenceOneGpu': '此设备只有一个 GPU。',
    'fxPluginShareLabel': '外部 FX 插件工作上限',
    'fxPluginShareHelp': '已安装的 FX 插件处理一个像素时可用的工作量。达到上限的绘制会被中断并显示为失败。',
    'fxPluginShareTenThousand': '很低 (1万)',
    'fxPluginShareHundredThousand': '低 (10万)',
    'fxPluginShareMillion': '标准 (100万)',
    'fxPluginShareTenMillion': '高 (1000万)',
    'fxPluginShareHundredMillion': '很高 (1亿)',
    'fxPluginShareUncut': '不中断',
    'systemStatusHelp': '每个子系统当前运行的是哪一种实现。回退路径仍能让应用正常工作，但通常更慢 — 想了解细节可以按名称搜索。',
    'systemLastRunStopped': '上次运行在此过程中停止：{what}',
    'framework.viewLicenses': '查看许可',
    'framework.licenses': '许可',
    'framework.licenseCount': '{n} 份许可',
    'framework.back': '返回',
    'framework.cut': '剪切',
    'framework.copy': '复制',
    'framework.paste': '粘贴',
    'framework.selectAll': '全选',
    'framework.lookUp': '查询',
    'framework.searchWeb': '搜索网页',
    'framework.share': '分享',
    'framework.scanText': '扫描文字',
    'runtimePath.audioImport': '音频导入解码器',
    'runtimePath.videoExport': '视频导出编码器',
    'runtimePath.pdf': 'PDF 渲染',
    'runtimePath.tileUpload': '图块图像上传',
    'runtimePath.penTablet': '数位板驱动',
    'runtimePathActive.audioImport.native':
        '内置（symphonia WAV/FLAC/MP3/OGG/AAC-LC/ALAC，其余用 {host}）',
    'runtimePathActive.videoExport.os': '{host}（H.264/AAC MP4）',
    'runtimePathActive.videoExport.ffmpeg': '以 ffmpeg 代替',
    'runtimePathActive.pdf.pdfium': 'PDFium（pdfrx，Chromium 预编译版）',
    'runtimePathActive.pdf.none': '未加载 — 无法导入和查看 PDF',
    'runtimePathActive.tileUpload.upload':
        '同步上传（Impeller，decodeImageFromPixelsSync）',
    'runtimePathActive.tileUpload.draw': '同步绘制（Skia）',
    'runtimePathActive.penTablet.wintab': 'Wintab + 系统指针事件',
    'runtimePathActive.penTablet.noWintab':
        '仅系统指针事件（Windows Ink）— 未检测到 Wintab 驱动',
    'runtimePathActive.penTablet.os': '系统指针事件（本平台标准）',
    'runtimePathDetail.audioImport':
        '音频文件只在导入时解码一次。WAV/FLAC/MP3/OGG 以及视频中的 AAC-LC、ALAC 由内置解码器读取，其余（HE-AAC、WMA）由系统编解码器读取。',
    'runtimePathDetail.videoExport':
        'MP4 导出使用系统自带的编码器，可用时由硬件完成；没有该编码器的平台（如 Linux）改用 ffmpeg。',
    'runtimePathDetail.pdf':
        'PDF 页面由随应用附带的 PDFium（Chromium 的 PDF 引擎）渲染。没有替代途径：缺少它时，导入和查看器会直接说明。',
    'runtimePathDetail.tileUpload':
        '每次编辑都会产生新的图块像素，画布需要把它们变成图像才能显示。Impeller 直接上传，Skia 则先绘制成图像。两者都在同一帧内完成，像素也相同。',
    'runtimePathDetail.penTablet':
        '在 Windows 上，Wacom 等 Wintab 驱动可以提供系统指针事件没有的信息（悬停时的笔按钮、更细的压感）。是否使用由“偏好设置”▸“输入”▸“数位板服务”决定。',
    'shortcutShelf.canvas': '画布',
    'shortcutShelf.tools': '工具',
    'shortcutShelf.blendModes': '混合模式',
    'shortcutShelf.selection': '选区',
    'shortcutShelf.edit': '编辑',
    'shortcutShelf.view': '视图',
    'shortcutShelf.timeline': '时间轴 · 分镜',
    'shortcutShelf.moves': '导航',
    'shortcutShelf.playback': '播放',
    'shortcutShelf.cutPill': '镜头',
    'shortcutShelf.layerPill': '图层',
    'shortcutShelf.framePill': '帧',
    'shortcutShelf.fxPill': '效果',
    'shortcutShelf.sharedPill': '共用编辑',
    'shortcutShelf.colourEdit': '颜色编辑',
    'shortcutShelf.layerHeader': '图层表头',
    'shortcutShelf.timelineBar': '时间轴栏',
    'shortcutShelf.brushToolBrushes': '画笔工具的画笔',
    'shortcutShelf.eraserToolBrushes': '橡皮工具的画笔',
    'shortcutShelf.guides': '参考线',
    'shortcutShelf.toolModifiers': '工具修饰键',
    'shortcutShelf.texts': '文字',
    'shortcutShelf.topStrip': '顶部栏',
    'shortcutShelf.file': '文件',
    'shortcutShelf.settings': '设置',
    'shortcutShelf.panels': '面板',
    'shortcutShelf.debug': '调试',
    'shortcutPreset.clipStudio': '基于 CLIP STUDIO',
    'shortcutPreset.tvpaint': '基于 TVPaint',
    'shortcutAction.frame-previous': '上一帧',
    'shortcutAction.frame-next': '下一帧',
    'shortcutAction.drawing-previous': '上一个块',
    'shortcutAction.drawing-next': '下一个块',
    'shortcutAction.playback-toggle': '播放 / 暂停',
    'shortcutAction.playback-to-start': '回到开头',
    'shortcutAction.playback-loop-toggle': '循环 / 单次播放',
    'shortcutAction.canvas-pan-hold': '移动（按住）',
    'shortcutAction.canvas-rotate-hold': '旋转（按住）',
    'shortcutAction.canvas-line-hold': '从上一笔画直线（按住）',
    'shortcutAction.voice-record-toggle': '录音（开始/停止）',
    'shortcutAction.edit-undo': '撤销',
    'shortcutAction.edit-redo': '重做',
    'shortcutAction.tool-brush': '画笔工具',
    'shortcutAction.tool-eraser': '橡皮工具',
    'shortcutAction.tool-eyedropper': '吸管工具',
    'shortcutAction.eyedropper-hold': '吸管（按住）',
    'shortcutAction.tool-modifier-constrain': '约束（单向 · 45° · 比例）',
    'shortcutAction.tool-modifier-add-to-selection': '添加到选区',
    'shortcutAction.tool-modifier-subtract-from-selection': '从选区中减去',
    'shortcutAction.tool-modifier-far-corner': '以对角为基准缩放',
    'shortcutAction.tool-modifier-from-centre': '从中心绘制',
    'shortcutAction.tool-modifier-grab-text-box': '输入时抓取文本框',
    'shortcutAction.tool-fill': '填充工具',
    'shortcutAction.tool-fill-bucket': '油漆桶',
    'shortcutAction.tool-text': '文字工具',
    'shortcutAction.tool-shape': '形状工具',
    'shortcutAction.tool-guide': '参考线工具',
    'shortcutAction.brush-size-up': '增大画笔大小',
    'shortcutAction.brush-size-down': '减小画笔大小',
    'shortcutAction.guide-add-symmetry': '新建对称参考线',
    'shortcutAction.guide-add-perspective': '新建透视参考线',
    'shortcutAction.tool-select': '选择工具',
    'shortcutAction.tool-transform': '变换工具',
    'shortcutAction.tool-transform-normal': '普通变换',
    'shortcutAction.tool-transform-free': '自由变换',
    'shortcutAction.tool-transform-mesh': '网格变形',
    'shortcutAction.tool-cut': '裁剪工具',
    'shortcutAction.tool-cut-whole': '整体裁剪',
    'shortcutAction.tool-cut-whole-run': '执行整体裁剪',
    'shortcutAction.tool-cut-stamp': '图章',
    'shortcutAction.selection-deselect': '取消选择',
    'shortcutAction.layer-up': '图层上移',
    'shortcutAction.layer-down': '图层下移',
    'shortcutAction.edit-confirm': '确认',
    'shortcutAction.selection-transform-cancel': '取消变换',
    'shortcutAction.transform-flip-horizontal': '变换水平翻转',
    'shortcutAction.transform-flip-vertical': '变换垂直翻转',
    'shortcutAction.transform-reset': '重置变换',
    'shortcutAction.cut-stamp-reset': '重置图章',
    'shortcutAction.onion-skin-toggle': '切换洋葱皮',
    'shortcutAction.camera-view-toggle': '切换摄影机视图',
    'shortcutAction.canvas-rotate-ccw': '画布视图向左旋转',
    'shortcutAction.canvas-rotate-cw': '画布视图向右旋转',
    'shortcutAction.canvas-flip-horizontal': '画布视图水平翻转',
    'shortcutAction.canvas-flip-vertical': '画布视图垂直翻转',
    'shortcutAction.canvas-straighten': '摆正画布视图',
    'shortcutAction.canvas-fit': '画布视图适应窗口',
    'shortcutAction.canvas-reset-view': '重置画布缩放（100%）',
    'shortcutAction.timeline-comma-1': '设为 1 格',
    'shortcutAction.timeline-comma-2': '设为 2 格',
    'shortcutAction.timeline-comma-3': '设为 3 格',
    'shortcutAction.timeline-comma-4': '设为 4 格',
    'shortcutAction.timeline-comma-n': '设为 N 格',
    'shortcutAction.frame-new-drawing': '新建帧',
    'shortcutAction.layer-add': '新建图层',
    'shortcutAction.layer-color-toggle': '图层颜色',
    'shortcutAction.layer-color-presets-manage': '管理图层颜色预设',
    'shortcutAction.frame-blank-exposure': '清空',
    'shortcutAction.frame-toggle-mark-one': '中间画标记1',
    'shortcutAction.frame-toggle-mark': '中间画标记2',
    'shortcutAction.frame-mark-every': '自动添加中间画标记',
    'shortcutAction.frame-block-marker': '块标记',
    'shortcutAction.frame-strip-leading-zeros': '删除名称前导零',
    'shortcutAction.timeline-push-blocks': '推出（空出帧）',
    'shortcutAction.timeline-pull-blocks': '拉回（收拢帧）',
    'shortcutAction.timeline-zoom-in': '放大时间轴',
    'shortcutAction.timeline-zoom-out': '缩小时间轴',
    'shortcutAction.timeline-zoom-fit': '时间轴适合窗口',
    'shortcutAction.ruler-marker-edit': '添加/编辑标记',
    'shortcutAction.timeline-orientation-toggle': '时间轴 / 摄影表',
    'shortcutAction.edit-cut': '剪切',
    'shortcutAction.edit-copy': '复制',
    'shortcutAction.edit-paste-linked': '粘贴链接',
    'shortcutAction.edit-paste-independent': '粘贴独立',
    'shortcutAction.edit-unlink': '取消链接',
    'shortcutAction.edit-delete': '删除',
    'shortcutAction.edit-duplicate': '创建副本',
    'shortcutAction.edit-merge': '合并',
    'shortcutAction.edit-replace-target-colour': '替换目标颜色',
    'shortcutAction.edit-replace-colour': '全部替换颜色',
    'shortcutAction.edit-clear-pixels': '清空像素',
    'shortcutAction.edit-binarize': '二值化',
    'shortcutAction.edit-delete-colour': '删除颜色',
    'shortcutAction.edit-keep-colour': '保留颜色',
    'shortcutAction.edit-cut-pixels': '剪切像素',
    'shortcutAction.edit-copy-pixels': '复制像素',
    'shortcutAction.edit-paste-pixels-above': '粘贴像素到上方',
    'shortcutAction.edit-paste-pixels-below': '粘贴像素到下方',
    'shortcutAction.edit-instance': '编辑',
    'shortcutAction.edit-auto-name': '自动命名',
    'blendMode.passThrough': '穿透',
    'blendMode.normal': '正常',
    'blendMode.color': '正常',
    'blendMode.behind': '背后',
    'blendMode.erase': '擦除',
    'blendMode.darken': '变暗',
    'blendMode.multiply': '正片叠底',
    'blendMode.colorBurn': '颜色加深',
    'blendMode.lighten': '变亮',
    'blendMode.screen': '滤色',
    'blendMode.colorDodge': '颜色减淡',
    'blendMode.glowDodge': '颜色减淡（发光）',
    'blendMode.add': '线性减淡（添加）',
    'blendMode.glowAdd': '线性减淡（发光）',
    'blendMode.overlay': '叠加',
    'blendMode.softLight': '柔光',
    'blendMode.hardLight': '强光',
    'blendMode.difference': '差值',
    'blendMode.exclusion': '排除',
    'blendMode.linearBurn': '线性加深',
    'blendMode.subtract': '减去',
    'blendMode.vividLight': '亮光',
    'blendMode.linearLight': '线性光',
    'blendMode.pinLight': '点光',
    'blendMode.hardMix': '实色混合',
    'blendMode.darkerColor': '深色',
    'blendMode.lighterColor': '浅色',
    'blendMode.divide': '划分',
    'blendMode.hue': '色相',
    'blendMode.saturation': '饱和度',
    'blendMode.chroma': '颜色',
    'blendMode.luminosity': '明度',
    'effectKind.brightnessContrast': '亮度和对比度',
    'effectKind.blackAndWhite': '黑色和白色',
    'effectKind.photoFilter': '照片滤镜',
    'effectKind.selectiveColor': '可选颜色',
    'effectKind.vibrance': '自然饱和度',
    'effectKind.gradientMap': '渐变映射',
    'effectKind.tritone': '三色调',
    'effectKind.bulge': '凸出',
    'effectKind.cornerPin': '边角定位',
    'effectKind.displacementMap': '置换图',
    'effectKind.magnify': '放大',
    'effectKind.meshWarp': '网格变形',
    'effectKind.mirror': '镜像',
    'effectKind.offset': '偏移',
    'effectKind.spherize': '球面化',
    'effectKind.turbulentDisplace': '湍流置换',
    'effectKind.twirl': '旋转扭曲',
    'effectKind.transform': '变换',
    'effectKind.opticsCompensation': '光学补偿',
    'effectKind.polarCoordinates': '极坐标',
    'effectKind.ripple': '波纹',
    'effectKind.warp': '变形',
    'effectKind.waveWarp': '波形变形',
    'effectKind.changeColor': '更改颜色',
    'effectKind.changeToColor': '更改为颜色',
    'effectKind.arithmetic': '算术',
    'effectKind.channelMixer': '通道混合器',
    'effectKind.colorBalance': '颜色平衡',
    'effectKind.colorBalanceHls': '颜色平衡 (HLS)',
    'effectKind.exposure': '曝光度',
    'effectKind.gammaPedestalGain': '灰度系数/基值/增益',
    'effectKind.hueSaturation': '色相/饱和度',
    'effectKind.invert': '反转',
    'effectKind.shiftChannels': '转换通道',
    'effectKind.solidComposite': '纯色合成',
    'effectKind.minimax': '最小/最大',
    'effectKind.setMatte': '设置遮罩',
    'effectKind.leaveColor': '保留颜色',
    'effectKind.levels': '色阶',
    'effectKind.curves': '曲线',
    'effectKind.tint': '色调',
    'effectKind.fill': '填充',
    'effectKind.focusLines': '集中线',
    'effectKind.gradientRamp': '梯度渐变',
    'effectKind.cellPattern': '单元格图案',
    'effectKind.checkerboard': '棋盘',
    'effectKind.grid': '网格',
    'effectKind.speedLines': '流线',
    'effectKind.circle': '圆形',
    'effectKind.fourColorGradient': '四色渐变',
    'effectKind.beam': '光束',
    'effectKind.ellipse': '椭圆',
    'effectKind.blur': '高斯模糊',
    'effectKind.directionalBlur': '定向模糊',
    'effectKind.radialBlur': '径向模糊',
    'effectKind.cameraLensBlur': '摄像机镜头模糊',
    'effectKind.fastBoxBlur': '快速方框模糊',
    'effectKind.channelBlur': '通道模糊',
    'effectKind.compoundBlur': '复合模糊',
    'effectKind.unsharpMask': '钝化蒙版',
    'effectKind.median': '中间值',
    'effectKind.sharpen': '锐化',
    'effectKind.fractalNoise': '分形杂色',
    'effectKind.noise': '杂色',
    'effectKind.simpleChoker': '简单阻塞工具',
    'effectKind.matteChoker': '遮罩阻塞工具',
    'effectKind.bevelAlpha': '斜面 Alpha',
    'effectKind.bevelEdges': '边缘斜面',
    'effectKind.dropShadow': '投影',
    'effectKind.radialShadow': '径向阴影',
    'effectKind.colorEmboss': '彩色浮雕',
    'effectKind.emboss': '浮雕',
    'effectKind.findEdges': '查找边缘',
    'effectKind.halftone': '半调',
    'effectKind.mosaic': '马赛克',
    'effectKind.motionTile': '动态拼贴',
    'effectKind.glow': '发光',
    'effectKind.posterize': '色调分离',
    'effectKind.roughenEdges': '毛边',
    'effectKind.texturize': '纹理化',
    'effectKind.threshold': '阈值',
    'effectKind.vignette': '晕影',
    'effectKind.gradientWipe': '渐变擦除',
    'effectKind.irisWipe': '光圈擦除',
    'effectKind.linearWipe': '线性擦除',
    'effectKind.radialWipe': '径向擦除',
    'effectKind.venetianBlinds': '百叶窗',
    'effectKind.linearColorKey': '线性颜色键',
    'effectKind.lumaKey': '亮度键',
    'effectKind.unmult': 'Unmult',
    'effectKind.mask': '蒙版',
    'effectKind.folder': '文件夹',
    'effectKind.layerColor': '图层颜色',
    'effectKind.celNumber': '赛璐珞编号',
    'effectKind.equalizer': '均衡器',
    'effectKind.compressor': '压缩器',
    'effectKind.noiseRemoval': '降噪',
    'effectCategory.blurAndSharpen': '模糊和锐化',
    'effectCategory.channel': '通道',
    'effectCategory.colorCorrection': '颜色校正',
    'effectCategory.distort': '扭曲',
    'effectCategory.generate': '生成',
    'effectCategory.keying': '抠像',
    'effectCategory.matte': '遮罩',
    'effectCategory.noiseAndGrain': '噪音和颗粒',
    'effectCategory.perspective': '透视',
    'effectCategory.stylize': '风格化',
    'effectCategory.text': '文本',
    'effectCategory.transition': '过渡',
    'fxPreset.dialogue': '对白',
    'fxPreset.music': '音乐',
    'fxPreset.soundEffects': '音效',
    'fxPreset.ambience': '环境音',
    'fxPreset.transmittedLight': '透射光',
    'fxPreset.diffusion': '柔光',
    'fxPreset.bokeh': '焦外光斑',
    'fxPreset.evening': '傍晚',
    'fxPreset.night': '夜晚',
    'fxPreset.underwater': '水下',
    'fxPreset.flashback': '回忆',
    'fxPreset.film': '胶片',
    'fxPreset.comic': '漫画',
    'fxPreset.focusLines': '集中线',
    'fxPreset.withoutWhite': '去除白底',
    'effectKind.plugin': '插件',
    'effectPart.evolutionOptions': '演化选项',
    'effectPart.noiseTransform': '变换',
    'effectPart.subSettings': '子设置',
    'effectPart.exposureMaster': '主要通道',
    'effectPart.exposureRed': '红色',
    'effectPart.exposureGreen': '绿色',
    'effectPart.exposureBlue': '蓝色',
    'effectPart.inkReds': '红色',
    'effectPart.inkYellows': '黄色',
    'effectPart.inkGreens': '绿色',
    'effectPart.inkCyans': '青色',
    'effectPart.inkBlues': '蓝色',
    'effectPart.inkMagentas': '洋红',
    'effectPart.inkWhites': '白色',
    'effectPart.inkNeutrals': '中性色',
    'effectPart.inkBlacks': '黑色',
    'effectPart.irisProperties': '光圈属性',
    'effectPart.blurMap': '模糊图',
    'effectPart.highlight': '高光',
    'effectPart.circleFeather': '羽化',
    'effectPart.changeTolerance': '容差',
    'effectPart.positionsAndColors': '位置和颜色',
    'effectParameter.brightness': '亮度',
    'effectParameter.contrast': '对比度',
    'effectParameter.hue': '主色相',
    'effectParameter.saturation': '主饱和度',
    'effectParameter.lightness': '主亮度',
    'effectParameter.blurriness': '模糊度',
    'effectParameter.blurDimensions': '模糊方向',
    // ⏳Resolve's Border Type in its English till its own word in this
    // language is found (I-226-Q4 A), and so its four words below.
    'effectParameter.repeatEdgePixels': 'Border Type',
    'effectParameter.direction': '方向',
    'effectParameter.blurLength': '模糊长度',
    'effectParameter.keyColor': '键色',
    'effectParameter.ink': '颜色',
    'effectParameter.layerColorMain': '图层颜色',
    'effectParameter.layerColorSub': '辅助颜色',
    'effectParameter.tolerance': '容差',
    'effectParameter.amount': '数量',
    'effectParameter.keyOperation': '主要操作',
    'effectParameter.center': '中心',
    'effectParameter.type': '类型',
    'effectParameter.antialiasing': '抗锯齿',
    'effectParameter.blurRadius': '模糊半径',
    'effectParameter.iterations': '迭代',
    'effectParameter.redBlurriness': '红色模糊度',
    'effectParameter.greenBlurriness': '绿色模糊度',
    'effectParameter.blueBlurriness': '蓝色模糊度',
    'effectParameter.alphaBlurriness': 'Alpha 模糊度',
    'effectParameter.unsharpAmount': '数量',
    'effectParameter.unsharpRadius': '半径',
    'effectParameter.unsharpThreshold': '阈值',
    'effectParameter.medianRadius': '半径',
    'effectParameter.operateOnAlpha': '在 Alpha 通道上运算',
    'effectParameter.sharpenAmount': '锐化量',
    'effectParameter.embossDirection': '方向',
    'effectParameter.relief': '起伏',
    'effectParameter.embossContrast': '对比度',
    'effectParameter.embossBlend': '与原始图像混合',
    'effectParameter.invertEdges': '反转',
    'effectParameter.edgesBlend': '与原始图像混合',
    'effectParameter.horizontalBlocks': '水平块',
    'effectParameter.verticalBlocks': '垂直块',
    'effectParameter.sharpColors': '锐化颜色',
    'effectParameter.tileCenter': '拼贴中心',
    'effectParameter.tileWidth': '拼贴宽度',
    'effectParameter.tileHeight': '拼贴高度',
    'effectParameter.tileOutputWidth': '输出宽度',
    'effectParameter.tileOutputHeight': '输出高度',
    'effectParameter.tileMirrors': '镜像边缘',
    'effectParameter.tilePhase': '相位',
    'effectParameter.tilePhaseAcross': '水平位移',
    'effectParameter.irisShape': '形状',
    'effectParameter.irisRoundness': '圆度',
    'effectParameter.irisAspectRatio': '长宽比',
    'effectParameter.irisRotation': '旋转',
    'effectParameter.irisDiffractionFringe': '衍射条纹',
    'effectParameter.irisSoftness': '边缘柔和度',
    'effectParameter.irisAberration': '色差',
    'effectParameter.irisEdgeColor': '边缘颜色',
    'effectParameter.blurMapLayer': '模糊图图层',
    'effectParameter.blurMapChannel': '模糊图通道',
    'effectParameter.blurFocalDistance': '模糊焦距',
    'effectParameter.invertBlurMap': '反转模糊图',
    'effectParameter.highlightGain': '高光增益',
    'effectParameter.highlightThreshold': '高光阈值',
    'effectParameter.highlightSaturation': '高光饱和度',
    'effectParameter.highlightPreserve': '保持高光颜色',
    'effectParameter.useLinearWorkingSpace': '使用线性工作空间',
    'effectParameter.lowCut': '低切',
    'effectParameter.highCut': '高切',
    'effectParameter.lowGain': '低频',
    'effectParameter.highGain': '高频',
    'effectParameter.threshold': '阈值',
    'effectParameter.ratio': '比率',
    'effectParameter.attack': '启动时间',
    'effectParameter.release': '释放时间',
    'effectParameter.makeup': '补偿增益',
    'effectParameter.rgbInputBlack': '输入黑色',
    'effectParameter.rgbInputWhite': '输入白色',
    'effectParameter.rgbGamma': '灰度系数',
    'effectParameter.rgbOutputBlack': '输出黑色',
    'effectParameter.rgbOutputWhite': '输出白色',
    'effectParameter.redInputBlack': '红色输入黑色',
    'effectParameter.redInputWhite': '红色输入白色',
    'effectParameter.redGamma': '红色灰度系数',
    'effectParameter.redOutputBlack': '红色输出黑色',
    'effectParameter.redOutputWhite': '红色输出白色',
    'effectParameter.greenInputBlack': '绿色输入黑色',
    'effectParameter.greenInputWhite': '绿色输入白色',
    'effectParameter.greenGamma': '绿色灰度系数',
    'effectParameter.greenOutputBlack': '绿色输出黑色',
    'effectParameter.greenOutputWhite': '绿色输出白色',
    'effectParameter.blueInputBlack': '蓝色输入黑色',
    'effectParameter.blueInputWhite': '蓝色输入白色',
    'effectParameter.blueGamma': '蓝色灰度系数',
    'effectParameter.blueOutputBlack': '蓝色输出黑色',
    'effectParameter.blueOutputWhite': '蓝色输出白色',
    'effectParameter.alphaInputBlack': 'Alpha 输入黑色',
    'effectParameter.alphaInputWhite': 'Alpha 输入白色',
    'effectParameter.alphaGamma': 'Alpha 灰度系数',
    'effectParameter.alphaOutputBlack': 'Alpha 输出黑色',
    'effectParameter.alphaOutputWhite': 'Alpha 输出白色',
    'effectParameter.rgbCurve': 'RGB',
    'effectParameter.redCurve': '红色',
    'effectParameter.greenCurve': '绿色',
    'effectParameter.blueCurve': '蓝色',
    'effectParameter.alphaCurve': 'Alpha',
    'effectParameter.changeColorView': '视图',
    'effectParameter.hueTransform': '色相变换',
    'effectParameter.lightnessTransform': '亮度变换',
    'effectParameter.saturationTransform': '饱和度变换',
    'effectParameter.invertChannel': '通道',
    'effectParameter.invertBlend': '与原始图像混合',
    'effectParameter.greyReds': '红色',
    'effectParameter.greyYellows': '黄色',
    'effectParameter.greyGreens': '绿色',
    'effectParameter.greyCyans': '青色',
    'effectParameter.greyBlues': '蓝色',
    'effectParameter.greyMagentas': '洋红',
    'effectParameter.greyIsTinted': '淡色',
    'effectParameter.greyTintColor': '色调颜色',
    'effectParameter.photoFilterGlass': '滤镜',
    'effectParameter.photoFilterColor': '颜色',
    'effectParameter.photoFilterDensity': '密度',
    'effectParameter.vibranceAmount': '自然饱和度',
    'effectParameter.vibranceSaturation': '饱和度',
    'effectParameter.inkMethod': '方法',
    'effectParameter.redsCyan': '红色中的青色',
    'effectParameter.redsMagenta': '红色中的洋红色',
    'effectParameter.redsYellow': '红色中的黄色',
    'effectParameter.redsBlack': '红色中的黑色',
    'effectParameter.yellowsCyan': '黄色中的青色',
    'effectParameter.yellowsMagenta': '黄色中的洋红色',
    'effectParameter.yellowsYellow': '黄色中的黄色',
    'effectParameter.yellowsBlack': '黄色中的黑色',
    'effectParameter.greensCyan': '绿色中的青色',
    'effectParameter.greensMagenta': '绿色中的洋红色',
    'effectParameter.greensYellow': '绿色中的黄色',
    'effectParameter.greensBlack': '绿色中的黑色',
    'effectParameter.cyansCyan': '青色中的青色',
    'effectParameter.cyansMagenta': '青色中的洋红色',
    'effectParameter.cyansYellow': '青色中的黄色',
    'effectParameter.cyansBlack': '青色中的黑色',
    'effectParameter.bluesCyan': '蓝色中的青色',
    'effectParameter.bluesMagenta': '蓝色中的洋红色',
    'effectParameter.bluesYellow': '蓝色中的黄色',
    'effectParameter.bluesBlack': '蓝色中的黑色',
    'effectParameter.magentasCyan': '洋红中的青色',
    'effectParameter.magentasMagenta': '洋红中的洋红色',
    'effectParameter.magentasYellow': '洋红中的黄色',
    'effectParameter.magentasBlack': '洋红中的黑色',
    'effectParameter.whitesCyan': '白色中的青色',
    'effectParameter.whitesMagenta': '白色中的洋红色',
    'effectParameter.whitesYellow': '白色中的黄色',
    'effectParameter.whitesBlack': '白色中的黑色',
    'effectParameter.neutralsCyan': '中性色中的青色',
    'effectParameter.neutralsMagenta': '中性色中的洋红色',
    'effectParameter.neutralsYellow': '中性色中的黄色',
    'effectParameter.neutralsBlack': '中性色中的黑色',
    'effectParameter.blacksCyan': '黑色中的青色',
    'effectParameter.blacksMagenta': '黑色中的洋红色',
    'effectParameter.blacksYellow': '黑色中的黄色',
    'effectParameter.blacksBlack': '黑色中的黑色',
    'effectParameter.takenMatte': '从图层获取遮罩',
    'effectParameter.mattedBy': '用于遮罩',
    'effectParameter.invertMatte': '反转遮罩',
    'effectParameter.matteCutsTheOriginal': '将遮罩与原始图像合成',
    'effectParameter.premultiplyMatte': '预乘遮罩图层',
    'effectParameter.takeAlphaFrom': '获取 Alpha',
    'effectParameter.takeRedFrom': '获取红色',
    'effectParameter.takeGreenFrom': '获取绿色',
    'effectParameter.takeBlueFrom': '获取蓝色',
    'effectParameter.minimaxOperation': '操作',
    'effectParameter.minimaxRadius': '半径',
    'effectParameter.bulgeWidth': '水平半径',
    'effectParameter.bulgeDown': '垂直半径',
    'effectParameter.bulgeCenter': '凸出中心',
    'effectParameter.bulgeHeight': '凸出高度',
    'effectParameter.taperRadius': '锥形半径',
    'effectParameter.sphereRadius': '半径',
    'effectParameter.sphereCenter': '球面中心',
    'effectParameter.twirlAngle': '角度',
    'effectParameter.twirlRadius': '旋转扭曲半径',
    'effectParameter.twirlCenter': '旋转扭曲中心',
    'effectParameter.transformAnchor': '锚点',
    'effectParameter.transformPosition': '位置',
    'effectParameter.uniformScale': '统一缩放',
    'effectParameter.scaleHeight': '缩放高度',
    'effectParameter.scaleWidth': '缩放宽度',
    'effectParameter.skew': '倾斜',
    'effectParameter.skewAxis': '倾斜轴',
    'effectParameter.transformRotation': '旋转',
    'effectParameter.transformOpacity': '不透明度',
    'effectParameter.pinAllEdges': '固定所有边缘',
    'effectParameter.pinUpperLeft': '左上',
    'effectParameter.pinUpperRight': '右上',
    'effectParameter.pinLowerLeft': '左下',
    'effectParameter.pinLowerRight': '右下',
    'effectParameter.displacementLayer': '置换图层',
    'effectParameter.displacedAcrossBy': '用于水平置换',
    'effectParameter.mostAcross': '最大水平置换',
    'effectParameter.displacedDownBy': '用于垂直置换',
    'effectParameter.mostDown': '最大垂直置换',
    'effectParameter.wrapPixelsAround': '像素回绕',
    'effectParameter.magnifyShape': '形状',
    'effectParameter.magnifyCenter': '中心',
    'effectParameter.magnification': '放大率',
    'effectParameter.magnifyLink': '链接',
    'effectParameter.magnifySize': '大小',
    'effectParameter.magnifyFeather': '羽化',
    'effectParameter.magnifyOpacity': '不透明度',
    'effectParameter.magnifyBlend': '混合模式',
    'effectParameter.meshRows': '行数',
    'effectParameter.meshColumns': '列数',
    'effectParameter.mesh': '扭曲网格',
    'effectParameter.mirrorCenter': '反射中心',
    'effectParameter.mirrorAngle': '反射角度',
    'effectParameter.shiftCenterTo': '将中心转换为',
    'effectParameter.offsetBlend': '与原始图像混合',
    'effectParameter.fieldOfView': '视场 (FOV)',
    'effectParameter.reverseLensDistortion': '反转镜头扭曲',
    'effectParameter.fovOrientation': 'FOV 方向',
    'effectParameter.viewCenter': '视图中心',
    'effectParameter.polarInterpolation': '插值',
    'effectParameter.polarConversion': '转换类型',
    'effectParameter.rippleRadius': '半径',
    'effectParameter.rippleCenter': '波纹中心',
    'effectParameter.rippleConversion': '转换类型',
    'effectParameter.rippleSpeed': '波形速度',
    'effectParameter.rippleWidth': '波形宽度',
    'effectParameter.rippleHeight': '波形高度',
    'effectParameter.ripplePhase': '波纹相',
    'effectParameter.warpStyle': '变形样式',
    'effectParameter.warpAxis': '变形轴',
    'effectParameter.warpBend': '弯曲',
    'effectParameter.horizontalDistortion': '水平扭曲',
    'effectParameter.verticalDistortion': '垂直扭曲',
    'effectParameter.waveType': '波浪类型',
    'effectParameter.waveHeight': '波形高度',
    'effectParameter.waveWidth': '波形宽度',
    'effectParameter.waveDirection': '方向',
    'effectParameter.waveSpeed': '波形速度',
    'effectParameter.displacement': '置换',
    'effectParameter.displaceAmount': '数量',
    'effectParameter.displaceSize': '大小',
    'effectParameter.displacePinning': '固定',
    'effectParameter.wavePinning': '固定',
    'effectParameter.wavePhase': '相位',
    'effectParameter.minimaxChannel': '通道',
    'effectParameter.minimaxDirection': '方向',
    'effectParameter.dontShrinkEdges': '不要收缩边缘',
    'effectParameter.colorToChange': '要更改的颜色',
    'effectParameter.matchingTolerance': '匹配容差',
    'effectParameter.matchingSoftness': '匹配柔和度',
    'effectParameter.matchColors': '匹配颜色',
    'effectParameter.invertColorCorrectionMask': '反转颜色校正蒙版',
    'effectParameter.changeFrom': '自',
    'effectParameter.changeTo': '至',
    'effectParameter.changeWhat': '更改',
    'effectParameter.changeBy': '更改方式',
    'effectParameter.hueTolerance': '色相容差',
    'effectParameter.lightnessTolerance': '亮度容差',
    'effectParameter.saturationTolerance': '饱和度容差',
    'effectParameter.changeSoftness': '柔和度',
    'effectParameter.viewCorrectionMatte': '查看校正遮罩',
    'effectParameter.arithmeticOperator': '运算符',
    'effectParameter.redValue': '红色值',
    'effectParameter.greenValue': '绿色值',
    'effectParameter.blueValue': '蓝色值',
    'effectParameter.clipResultValues': '剪切结果值',
    'effectParameter.mixRedRed': '红色 - 红色',
    'effectParameter.mixRedGreen': '红色 - 绿色',
    'effectParameter.mixRedBlue': '红色 - 蓝色',
    'effectParameter.mixRedConstant': '红色 - 恒量',
    'effectParameter.mixGreenRed': '绿色 - 红色',
    'effectParameter.mixGreenGreen': '绿色 - 绿色',
    'effectParameter.mixGreenBlue': '绿色 - 蓝色',
    'effectParameter.mixGreenConstant': '绿色 - 恒量',
    'effectParameter.mixBlueRed': '蓝色 - 红色',
    'effectParameter.mixBlueGreen': '蓝色 - 绿色',
    'effectParameter.mixBlueBlue': '蓝色 - 蓝色',
    'effectParameter.mixBlueConstant': '蓝色 - 恒量',
    'effectParameter.monochrome': '单色',
    'effectParameter.amountToDecolor': '脱色量',
    'effectParameter.colorToLeave': '要保留的颜色',
    'effectParameter.leaveTolerance': '容差',
    'effectParameter.edgeSoftness': '边缘柔和度',
    'effectParameter.toneHighlights': '高光',
    'effectParameter.toneMidtones': '中间调',
    'effectParameter.toneShadows': '阴影',
    'effectParameter.toneBlend': '与原始图像混合',
    'effectParameter.mapGradient': '渐变',
    'effectParameter.mapGradientBlend': '与原始图像混合',
    'effectParameter.lumaKeyType': '键控类型',
    'effectParameter.lumaThreshold': '阈值',
    'effectParameter.lumaTolerance': '容差',
    'effectParameter.lumaThin': '薄化边缘',
    'effectParameter.lumaFeather': '羽化边缘',
    'effectParameter.unmultLifts': '移除颜色遮罩',
    'effectParameter.patternAnchor': '锚点',
    'effectParameter.patternSizeFrom': '大小依据',
    'effectParameter.patternCorner': '边角',
    'effectParameter.patternWidth': '宽度',
    'effectParameter.patternHeight': '高度',
    'effectParameter.patternFeatherWidth': '羽化宽度',
    'effectParameter.patternFeatherHeight': '羽化高度',
    'effectParameter.patternColor': '颜色',
    'effectParameter.patternOpacity': '不透明度',
    'effectParameter.patternBlend': '混合模式',
    'effectParameter.gridBorder': '边界',
    'effectParameter.gridInverted': '反转网格',
    'effectParameter.circleCenter': '中心',
    'effectParameter.circleRadius': '半径',
    'effectParameter.circleEdge': '边缘',
    'effectParameter.circleEdgeRadius': '边缘半径',
    'effectParameter.circleThickness': '厚度',
    'effectParameter.circleFeatherOuter': '羽化外侧边缘',
    'effectParameter.circleFeatherInner': '羽化内侧边缘',
    'effectParameter.circleInverted': '反转圆形',
    'effectParameter.vignetteCenter': '中心',
    'effectParameter.vignetteWidth': '宽度',
    'effectParameter.vignetteHeight': '高度',
    'effectParameter.vignetteFeather': '羽化',
    'effectParameter.fourPoint1': '点 1',
    'effectParameter.fourColor1': '颜色 1',
    'effectParameter.fourPoint2': '点 2',
    'effectParameter.fourColor2': '颜色 2',
    'effectParameter.fourPoint3': '点 3',
    'effectParameter.fourColor3': '颜色 3',
    'effectParameter.fourPoint4': '点 4',
    'effectParameter.fourColor4': '颜色 4',
    'effectParameter.fourBlend': '混合',
    'effectParameter.fourJitter': '抖动',
    'effectParameter.beamStart': '起始点',
    'effectParameter.beamEnd': '结束点',
    'effectParameter.beamLength': '长度',
    'effectParameter.beamTime': '时间',
    'effectParameter.beamStartThickness': '起始厚度',
    'effectParameter.beamEndThickness': '结束厚度',
    'effectParameter.beamSoftness': '柔和度',
    'effectParameter.insideColor': '内部颜色',
    'effectParameter.outsideColor': '外部颜色',
    'effectParameter.beamInDepth': '3D 透视',
    'effectParameter.overOriginal': '在原始图像上合成',
    'effectParameter.ellipseCenter': '中心',
    'effectParameter.ellipseWidth': '宽度',
    'effectParameter.ellipseHeight': '高度',
    'effectParameter.ellipseThickness': '厚度',
    'effectParameter.sourceOpacity': '源不透明度',
    'effectParameter.solidColor': '颜色',
    'effectParameter.solidOpacity': '不透明度',
    'effectParameter.solidBlend': '混合模式',
    'effectParameter.unmultSoftness': '柔和度',
    'effectParameter.unmultWhite': '白色阶',
    'effectParameter.unmultBlack': '黑色阶',
    'effectParameter.unmultGround': '背景颜色',
    'effectParameter.mapBlackTo': '将黑色映射到',
    'effectParameter.mapWhiteTo': '将白色映射到',
    'effectParameter.amountToTint': '着色数量',
    'effectParameter.fillColor': '颜色',
    'effectParameter.fillOpacity': '不透明度',
    'effectParameter.rampStart': '渐变起点',
    'effectParameter.rampStartColor': '起始颜色',
    'effectParameter.rampEnd': '渐变终点',
    'effectParameter.rampEndColor': '结束颜色',
    'effectParameter.rampShape': '渐变形状',
    'effectParameter.rampScatter': '渐变散射',
    'effectParameter.rampBlend': '与原始图像混合',
    'effectParameter.effectOpacity': '效果不透明度',
    'effectParameter.maskShape': '创建类型',
    'effectParameter.maskDraw': '创建',
    'effectParameter.maskMode': '模式',
    'effectParameter.maskInverted': '反转',
    'effectParameter.maskCenter': '中心',
    'effectParameter.maskWidth': '宽度',
    'effectParameter.maskHeight': '高度',
    'effectParameter.maskRotation': '旋转',
    'effectParameter.maskPath': '路径',
    'effectParameter.maskFeather': '蒙版羽化',
    'effectParameter.maskOpacity': '蒙版不透明度',
    'effectParameter.maskExpansion': '蒙版扩展',
    'effectParameter.cellKind': '单元格图案',
    'effectParameter.cellInverted': '反转',
    'effectParameter.cellContrast': '对比度',
    'effectParameter.cellOverflow': '溢出',
    'effectParameter.cellDisperse': '分散',
    'effectParameter.cellSize': '大小',
    'effectParameter.cellOffset': '偏移',
    'effectParameter.linesCenter': '中心',
    'effectParameter.linesWidth': '宽度',
    'effectParameter.linesHeight': '高度',
    'effectParameter.linesCount': '数量',
    'effectParameter.lineThickness': '厚度',
    'effectParameter.lineRandomness': '杂乱',
    'effectParameter.lineTaper': '渐细',
    'effectParameter.linesAngle': '角度',
    'effectParameter.linesLength': '长度',
    'effectParameter.linesSpacing': '间距',
    'effectParameter.linesOffset': '偏移',
    'effectParameter.halftoneShape': '形状',
    'effectParameter.halftoneSize': '大小',
    'effectParameter.halftoneAngle': '角度',
    'effectParameter.halftoneOffset': '偏移',
    'effectParameter.halftoneInk': '油墨',
    'effectParameter.dotColor': '颜色',
    'effectParameter.groundColor': '背景颜色',
    'effectParameter.groundOpacity': '背景不透明度',
    'effectParameter.fractalType': '分形类型',
    'effectParameter.noiseInverted': '反转',
    'effectParameter.noiseContrast': '对比度',
    'effectParameter.noiseBrightness': '亮度',
    'effectParameter.noiseOverflow': '溢出',
    'effectParameter.noiseRotation': '旋转',
    'effectParameter.noiseUniformScaling': '统一缩放',
    'effectParameter.noiseScale': '缩放',
    'effectParameter.noiseScaleWidth': '缩放宽度',
    'effectParameter.noiseScaleHeight': '缩放高度',
    'effectParameter.turbulenceOffset': '偏移（湍流）',
    'effectParameter.perspectiveOffset': '透视位移',
    'effectParameter.complexity': '复杂度',
    'effectParameter.subInfluence': '子影响 (%)',
    'effectParameter.subScaling': '子缩放',
    'effectParameter.subRotation': '子旋转',
    'effectParameter.subOffset': '子位移',
    'effectParameter.evolution': '演化',
    'effectParameter.cycleEvolution': '循环演化',
    'effectParameter.cycle': '循环（旋转次数）',
    'effectParameter.randomSeed': '随机植入',
    'effectParameter.noiseAmount': '杂色数量',
    'effectParameter.useColorNoise': '使用杂色',
    'effectParameter.chokeMatte': '阻塞遮罩',
    'effectParameter.edgeThickness': '边缘厚度',
    'effectParameter.lightAngle': '灯光角度',
    'effectParameter.lightColor': '灯光颜色',
    'effectParameter.lightIntensity': '灯光强度',
    'effectParameter.geometricSoftness1': '几何柔和度 1',
    'effectParameter.choke1': '阻塞 1',
    'effectParameter.greyLevelSoftness1': '灰色阶柔和度 1',
    'effectParameter.geometricSoftness2': '几何柔和度 2',
    'effectParameter.choke2': '阻塞 2',
    'effectParameter.greyLevelSoftness2': '灰色阶柔和度 2',
    'effectParameter.shadowColor': '阴影颜色',
    'effectParameter.shadowOpacity': '不透明度',
    'effectParameter.shadowDirection': '方向',
    'effectParameter.shadowDistance': '距离',
    'effectParameter.shadowSoftness': '柔和度',
    'effectParameter.lightSource': '光源',
    'effectParameter.projectionDistance': '投影距离',
    'effectParameter.shadowRender': '渲染',
    'effectParameter.colorInfluence': '颜色影响',
    'effectParameter.shadowOnly': '仅阴影',
    'effectParameter.glowBasedOn': '发光基于',
    'effectParameter.glowThreshold': '发光阈值',
    'effectParameter.glowRadius': '发光半径',
    'effectParameter.glowIntensity': '发光强度',
    'effectParameter.compositeOriginal': '合成原始项目',
    'effectParameter.glowOperation': '发光操作',
    'effectParameter.glowColors': '发光颜色',
    'effectParameter.colorLooping': '颜色循环',
    'effectParameter.colorLoops': '循环次数',
    'effectParameter.colorPhase': '色彩相位',
    'effectParameter.glowMidpoint': 'A 和 B 中点',
    'effectParameter.glowColorA': '颜色 A',
    'effectParameter.glowColorB': '颜色 B',
    'effectParameter.glowDimensions': '发光维度',
    'effectParameter.posterizeLevel': '级别',
    'effectParameter.blurLayer': '模糊图层',
    'effectParameter.maximumBlur': '最大模糊',
    'effectParameter.invertBlur': '反转模糊',
    'effectParameter.textureLayer': '纹理图层',
    'effectParameter.lightDirection': '灯光方向',
    'effectParameter.edgeType': '边缘类型',
    'effectParameter.edgeColor': '边缘颜色',
    'effectParameter.edgeBorder': '边界',
    'effectParameter.edgeSharpness': '边缘锐度',
    'effectParameter.fractalInfluence': '分形影响',
    'effectParameter.edgeScale': '比例',
    'effectParameter.edgeStretch': '伸缩宽度或高度',
    'effectParameter.textureContrast': '纹理对比度',
    'effectParameter.thresholdLevel': '级别',
    'effectParameter.irisCenter': '光圈中心',
    'effectParameter.irisPoints': '点光圈',
    'effectParameter.irisOuter': '外径',
    'effectParameter.irisUsesInner': '使用内径',
    'effectParameter.irisInner': '内径',
    'effectParameter.irisTurn': '旋转',
    'effectParameter.irisFeather': '羽化',
    'effectParameter.wipeCompletion': '过渡完成',
    'effectParameter.wipeSoftness': '过渡柔和度',
    'effectParameter.gradientLayer': '渐变图层',
    'effectParameter.invertGradient': '反转渐变',
    'effectParameter.wipeAngle': '擦除角度',
    'effectParameter.wipeFeather': '羽化',
    'effectParameter.wipeStart': '起始角度',
    'effectParameter.wipeCenter': '擦除中心',
    'effectParameter.wipeWay': '擦除',
    'effectParameter.blindsDirection': '方向',
    'effectParameter.blindsWidth': '宽度',
    'effectParameter.shadowRedBalance': '阴影红色平衡',
    'effectParameter.shadowGreenBalance': '阴影绿色平衡',
    'effectParameter.shadowBlueBalance': '阴影蓝色平衡',
    'effectParameter.midtoneRedBalance': '中间调红色平衡',
    'effectParameter.midtoneGreenBalance': '中间调绿色平衡',
    'effectParameter.midtoneBlueBalance': '中间调蓝色平衡',
    'effectParameter.highlightRedBalance': '高光红色平衡',
    'effectParameter.highlightGreenBalance': '高光绿色平衡',
    'effectParameter.highlightBlueBalance': '高光蓝色平衡',
    'effectParameter.preserveLuminosity': '保持发光度',
    'effectParameter.hlsHue': '色相',
    'effectParameter.hlsLightness': '亮度',
    'effectParameter.hlsSaturation': '饱和度',
    'effectParameter.exposureChannels': '通道',
    'effectParameter.masterExposure': '曝光度',
    'effectParameter.masterOffset': '偏移',
    'effectParameter.masterGammaCorrection': '灰度系数校正',
    'effectParameter.redExposure': '红色曝光度',
    'effectParameter.redOffset': '红色偏移',
    'effectParameter.redGammaCorrection': '红色灰度系数校正',
    'effectParameter.greenExposure': '绿色曝光度',
    'effectParameter.greenOffset': '绿色偏移',
    'effectParameter.greenGammaCorrection': '绿色灰度系数校正',
    'effectParameter.blueExposure': '蓝色曝光度',
    'effectParameter.blueOffset': '蓝色偏移',
    'effectParameter.blueGammaCorrection': '蓝色灰度系数校正',
    'effectParameter.bypassLinearLight': '不使用线性光转换',
    'effectParameter.blackStretch': '黑色伸缩',
    'effectParameter.redPedestal': '红色基值',
    'effectParameter.redGain': '红色增益',
    'effectParameter.greenPedestal': '绿色基值',
    'effectParameter.greenGain': '绿色增益',
    'effectParameter.bluePedestal': '蓝色基值',
    'effectParameter.blueGain': '蓝色增益',
    'effectChoice.basic': '基本',
    'effectChoice.clip': '剪切',
    'effectChoice.softClamp': '柔和固定',
    'effectChoice.wrapBack': '反绕',
    'effectChoice.bulge': '凸出',
    'effectChoice.twist': '扭转',
    'effectChoice.verticalDisplacement': '垂直置换',
    'effectChoice.horizontalDisplacement': '水平置换',
    'effectChoice.roughen': '粗糙化',
    'effectChoice.roughenColor': '颜色粗糙化',
    'effectChoice.cut': '剪切',
    'effectChoice.spiky': '尖刺',
    'effectChoice.rusty': '生锈',
    'effectChoice.rustyColor': '颜色生锈',
    'effectChoice.photocopy': '影印',
    'effectChoice.photocopyColor': '颜色影印',
    'effectChoice.turbulent': '湍流',
    'effectChoice.bubbles': '气泡',
    'effectChoice.crystals': '晶体',
    'effectChoice.plates': '印板',
    'effectChoice.pillow': '枕状',
    'effectChoice.tubular': '管状',
    'effectChoice.dots': '圆点',
    'effectChoice.diamonds': '菱形',
    'effectChoice.lines': '线条',
    'effectChoice.oneColor': '单色',
    'effectChoice.pictureColors': '图像颜色',
    'effectChoice.cyanMagentaYellow': 'CMY',
    'effectChoice.ridged': '山脊',
    'effectChoice.correctedLayer': '校正的图层',
    'effectChoice.colorCorrectionMask': '颜色校正蒙版',
    'effectChoice.usingRgb': '使用 RGB',
    'effectChoice.usingHue': '使用色相',
    'effectChoice.usingChroma': '使用色度',
    'effectChoice.changeHue': '色相',
    'effectChoice.changeHueLightness': '色相和亮度',
    'effectChoice.changeHueSaturation': '色相和饱和度',
    'effectChoice.changeHueLightnessSaturation': '色相、亮度和饱和度',
    'effectChoice.rgb': 'RGB',
    'effectChoice.hls': 'HLS',
    'effectChoice.hue': '色相',
    'effectChoice.lightness': '亮度',
    'effectChoice.saturation': '饱和度',
    'effectChoice.yiq': 'YIQ',
    'effectChoice.inPhaseChrominance': '相内彩色度',
    'effectChoice.quadratureChrominance': '求积彩色度',
    'effectChoice.fullOn': '完全打开',
    'effectChoice.fullOff': '完全关闭',
    'effectChoice.full': '完全',
    'effectChoice.half': '一半',
    'effectChoice.off': '关闭',
    'effectChoice.regularShadow': '常规',
    'effectChoice.glassEdge': '玻璃边缘',
    'effectChoice.warming85': '暖色滤镜 (85)',
    'effectChoice.warmingLba': '暖色滤镜 (LBA)',
    'effectChoice.warming81': '暖色滤镜 (81)',
    'effectChoice.cooling80': '冷色滤镜 (80)',
    'effectChoice.coolingLbb': '冷色滤镜 (LBB)',
    'effectChoice.cooling82': '冷色滤镜 (82)',
    'effectChoice.redGlass': '红',
    'effectChoice.orangeGlass': '橘红',
    'effectChoice.yellowGlass': '黄',
    'effectChoice.greenGlass': '绿',
    'effectChoice.cyanGlass': '青',
    'effectChoice.blueGlass': '蓝',
    'effectChoice.violetGlass': '紫',
    'effectChoice.magentaGlass': '品红',
    'effectChoice.sepiaGlass': '棕褐',
    'effectChoice.deepRedGlass': '深红',
    'effectChoice.deepBlueGlass': '深蓝',
    'effectChoice.deepEmeraldGlass': '翡翠绿',
    'effectChoice.deepYellowGlass': '深黄',
    'effectChoice.underwaterGlass': '水下',
    'effectChoice.customGlass': '自定义',
    'effectChoice.settingToColor': '设置为颜色',
    'effectChoice.transformingToColor': '变换为颜色',
    'effectChoice.keyColors': '主色',
    'effectChoice.keepColors': '保持颜色',
    'effectChoice.horizontalAndVertical': '水平和垂直',
    'effectChoice.horizontal': '水平',
    'effectChoice.vertical': '垂直',
    'effectChoice.minimum': '最小值',
    'effectChoice.maximum': '最大值',
    'effectChoice.bitsAnd': '与',
    'effectChoice.bitsOr': '或',
    'effectChoice.bitsXor': '异或',
    'effectChoice.blockAbove': '上界',
    'effectChoice.blockBelow': '下界',
    'effectChoice.slice': '限制',
    'effectChoice.minimumThenMaximum': '先最小值再最大值',
    'effectChoice.diagonal': '对角',
    'effectChoice.asymmetric': '不对称',
    'effectChoice.symmetric': '对称',
    'effectChoice.warpArc': '弧形',
    'effectChoice.warpArcLower': '下弧形',
    'effectChoice.warpArcUpper': '上弧形',
    'effectChoice.warpArch': '弓形',
    'effectChoice.warpBulge': '凸出',
    'effectChoice.warpShellLower': '下贝壳形',
    'effectChoice.warpShellUpper': '上贝壳形',
    'effectChoice.warpFlag': '旗帜',
    'effectChoice.warpWave': '波形',
    'effectChoice.warpFish': '鱼形',
    'effectChoice.warpRise': '上升',
    'effectChoice.warpFisheye': '鱼眼',
    'effectChoice.warpInflate': '膨胀',
    'effectChoice.warpTwist': '扭转',
    'effectChoice.warpSqueeze': '挤压',
    'effectChoice.sine': '正弦',
    'effectChoice.squareWave': '正方形',
    'effectChoice.sawtooth': '锯齿',
    'effectChoice.circle': '圆形',
    'effectChoice.semicircle': '半圆形',
    'effectChoice.uncircle': '非圆形',
    'effectChoice.noise': '杂色',
    'effectChoice.smoothNoise': '平滑杂色',
    'effectChoice.clockwise': '顺时针',
    'effectChoice.keyOutBrighter': '抠出较亮区域',
    'effectChoice.keyOutDarker': '抠出较暗区域',
    'effectChoice.keyOutSimilar': '抠出亮度相似的区域',
    'effectChoice.keyOutDissimilar': '抠出亮度不同的区域',
    'effectChoice.offWhite': '白色',
    'effectChoice.cornerPoint': '边角点',
    'effectChoice.widthSlider': '宽度滑块',
    'effectChoice.widthAndHeightSliders': '宽度和高度滑块',
    'effectChoice.edgeRadius': '边缘半径',
    'effectChoice.edgeThickness': '厚度',
    'effectChoice.edgeThicknessByRadius': '厚度 * 半径',
    'effectChoice.edgeFeatherByRadius': '厚度和羽化 * 半径',
    'effectChoice.magnifyCircle': '圆形',
    'effectChoice.magnifySquare': '正方形',
    'effectChoice.linkSize': '大小至放大率',
    'effectChoice.linkSizeAndFeather': '大小和羽化至放大率',
    'effectChoice.rectToPolar': '矩形到极线',
    'effectChoice.polarToRect': '极线到矩形',
    'effectChoice.offBlack': '黑色',
    'effectChoice.counterclockwise': '逆时针',
    'effectChoice.both': '两者兼有',
    'effectChoice.allEdges': '全部边缘',
    'effectChoice.center': '居中',
    'effectChoice.leftEdge': '左侧边缘',
    'effectChoice.topEdge': '顶部边缘',
    'effectChoice.rightEdge': '右侧边缘',
    'effectChoice.bottomEdge': '底部边缘',
    'effectChoice.horizontalEdges': '水平边缘',
    'effectChoice.verticalEdges': '垂直边缘',
    'effectChoice.maximumThenMinimum': '先最大值再最小值',
    'effectChoice.color': '颜色',
    'effectChoice.alphaAndColor': 'Alpha 和颜色',
    'effectChoice.black': 'Black',
    'effectChoice.replicate': 'Replicate',
    'effectChoice.reflect': 'Reflect',
    'effectChoice.wrapAround': 'Wrap Around',
    'effectChoice.spin': '旋转',
    'effectChoice.zoom': '缩放',
    'effectChoice.linearRamp': '线性渐变',
    'effectChoice.radialRamp': '径向渐变',
    'effectChoice.best': '最佳',
    'effectChoice.draft': '草稿',
    'effectChoice.triangle': '三角形',
    'effectChoice.square': '正方形',
    'effectChoice.pentagon': '五边形',
    'effectChoice.hexagon': '六边形',
    'effectChoice.heptagon': '七边形',
    'effectChoice.octagon': '八边形',
    'effectChoice.nonagon': '九边形',
    'effectChoice.rect': '矩形',
    'effectChoice.ellipse': '椭圆',
    'effectChoice.regularPolygon': '正多边形',
    'effectChoice.polygon': '多边形',
    'effectChoice.lasso': '套索',
    'effectChoice.add': '相加',
    'effectChoice.subtract': '相减',
    'effectChoice.intersect': '交集',
    'effectChoice.decagon': '十边形',
    'effectChoice.luminance': '明亮度',
    'effectChoice.red': '红色',
    'effectChoice.green': '绿色',
    'effectChoice.blue': '蓝色',
    'effectChoice.alpha': 'Alpha',
    'effectChoice.alphaChannel': 'Alpha 通道',
    'effectChoice.colorChannels': '颜色通道',
    'effectChoice.masterChannel': '主要通道',
    'effectChoice.individualChannels': '单个通道',
    'effectChoice.onTop': '顶端',
    'effectChoice.behind': '后面',
    'effectChoice.none': '无',
    'effectChoice.operationNormal': '正常',
    'effectChoice.inkRelative': '相对',
    'effectChoice.inkAbsolute': '绝对',
    'effectChoice.operationAdd': '相加',
    'effectChoice.operationMultiply': '相乘',
    'effectChoice.operationScreen': '滤色',
    'effectChoice.operationOverlay': '叠加',
    'effectChoice.operationSoftLight': '柔光',
    'effectChoice.operationHardLight': '强光',
    'effectChoice.operationDarken': '变暗',
    'effectChoice.operationLighten': '变亮',
    'effectChoice.operationDifference': '差值',
    'effectChoice.operationHue': '色相',
    'effectChoice.operationSaturation': '饱和度',
    'effectChoice.operationColor': '颜色',
    'effectChoice.operationLuminosity': '发光度',
    'effectChoice.operationColorDodge': '颜色减淡',
    'effectChoice.operationColorBurn': '颜色加深',
    'effectChoice.operationExclusion': '排除',
    'effectChoice.originalColors': '原始颜色',
    'effectChoice.abColors': 'A 和 B 颜色',
    'effectChoice.sawtoothAB': '锯齿 A>B',
    'effectChoice.sawtoothBA': '锯齿 B>A',
    'effectChoice.triangleABA': '三角形 A>B>A',
    'effectChoice.triangleBAB': '三角形 B>A>B',
    'selectionMode.replace': '新选区',
    'selectionMode.add': '添加到选区',
    'selectionMode.subtract': '从选区减去',
    'selectionMode.intersect': '与选区交叉',
    'shortcutAction.file-save': '保存',
    'shortcutAction.file-save-as': '另存为',
    'shortcutAction.layer-visibility-solo': '独奏当前图层',
    'shortcutAction.canvas-zoom-in': '放大',
    'shortcutAction.canvas-zoom-out': '缩小',
    'cutCommands': '镜头命令',
    'cutEndLine': '镜头时长',
    'shortcutAction.cut-new': '新建镜头',
    'shortcutAction.cut-rename': '重命名镜头',
    'shortcutAction.cut-settings': '镜头人员',
    'shortcutAction.effect-presets-manage': '管理预设',
    'shortcutAction.effects-from-project': '从其他项目导入',
    'shortcutAction.cut-end-line': '镜头时长',
    'cutOwnSetting': '镜头设置',
    'mediaActions': '媒体操作',
    'mediaPoolEmpty': '没有媒体',
    'mediaRename': '重命名媒体',
    'mediaPlace': '放置',
    'mediaRelink': '重新链接',
    'mediaReadAgain': '从文件刷新',
    'mediaMissingCount': '找不到 {n} 个媒体文件',
    'mediaFindInFolder': '在文件夹中查找',
    'mediaRelinkFound': '在 {n} 个中找到 {m} 个。要重新链接吗？',
    'mediaRemove': '删除媒体',
    'mediaNewFolder': '新建文件夹',
    'mediaSortByName': '按名称排序',
    'mediaRenameFolder': '重命名文件夹',
    'mediaDeleteFolder': '删除文件夹',
    'mediaFolderUp': '向上一级',
    'mediaRegisterInProject': '收入项目文件',
    'mediaExportOriginal': '原样',
    'mediaExportWavNoAudio': '此素材没有可导出的音频。',
    'mediaExportWavUnread': '音频未能读取，因此没有写出文件。',
    'mediaCarriedState': '在项目内',
    'mediaReferencedState': '链接',
    'mediaViewPresets': '预设视图',
    'mediaViewIcons': '图标视图',
    'mediaViewList': '列表视图',
    'mediaLength': '时长',
    'mediaVideoFacts': '视频信息',
    'mediaAudioFacts': '音频信息',
    'mediaKindOfLayer': '类型',
    'mediaSyncLayerName': '图层名称',
    'mediaStart': '开始',
    'mediaEnd': '结束',
    'mediaPagesTemplate': '{n}页',
    'drawnPointsTemplate': '{n} 个点',
    'mediaPresetMenu': '放置预设',
    'mediaPresetSpan': '开始 · 结束',
    'mediaPresetTitleTemplate': '放置预设 — {name}',
    'mediaSync': '同步到预设',
    'mediaSyncTitleTemplate': '同步 — {name}',
    'mediaSyncFields': '要对齐的项 — 预设值',
    'mediaSyncPlacesTemplate': '要对齐的位置 — 使用中 {total} 处中不同 {parting} 处',
    'mediaSyncSame': '相同',
    'mediaSyncApplyTemplate': '应用（{n}）',
    'mediaSyncApplyAll': '全部应用',
    'mediaSyncApplyAllTemplate': '全部应用（{n}）',
    'mediaMono': '单声道',
    'mediaStereo': '立体声',
    'mediaChannelsTemplate': '{n}声道',
    'projectLegacyAssetsFolder':
        '此项目旁边仍有 {name} 文件夹。它已不再被写入 — 保存一次后，'
        '其中的媒体会进入项目文件，之后即可删除该文件夹。',
    'mediaRemoveInUse': '正在使用中。仍要删除吗？放置的图层/帧将被删除。',
    'mediaUsesHeading': '使用位置',
    'mediaOpenInViewer': '在查看器中打开',
    'mediaOpenInSubViewer': '在副查看器中打开',
    'mediaViewerEmpty': '暂无可查看的内容',
    'mediaViewerOpenFile': '打开文件',
    'mediaViewerCloseFile': '关闭文件',
    'mediaViewerLoadFailed': '无法读取此文件。',
    'mediaViewerCutTooLarge': '超出内存允许量，无法按原尺寸裁切。',
    'mediaViewerCannotDisplay': '此类媒体暂时无法查看。',
    'mediaViewerNoPdfRenderer': '此版本没有 PDF 渲染器 — 无法显示 PDF 页面。',
    'mediaViewerNoVideoDecoder': '此版本没有视频解码器 — 无法显示影片。',
    'mediaViewerNoCodecTemplate':
        '此影片为 {codec} 格式，本设备无法读取。转换为 H.264（4:2:0、8 位）的 MP4 后即可打开。',
    'mediaViewerHevcExtension': '安装 Microsoft Store 中的“HEVC 视频扩展”后也可打开。',
    'mediaViewerNoAudioDecoder': '无法读取此声音 — 没有可显示的波形。',
    'mediaViewerSwap': '与另一个查看器互换',
    'unsupportedFileTitle': '不支持的文件',
    'unsupportedFileMessageTemplate': '检测到不支持的文件。可用格式：{kinds}。',
    'mediaViewerRegisterAsset': '添加到媒体',
    'panelMediaViewer': '查看器',
    'panelMediaViewerSub': '副查看器',
    'panelCanvas': '画布',
    'panelColor': '颜色',
    'colorViewWheel': '色轮',
    'colorViewSquare': '方形',
    'colorViewRgb': 'RGB 滑块',
    'colorViewHsv': 'HSV 滑块',
    'transportIn': '入点',
    'transportOut': '出点',
    'transportToStart': '回到开头',
    'transportToEnd': '跳到结尾',
    'transportLoop': '循环',
    'transportOnce': '播放一次',
    'transportPrevFrame': '上一帧',
    'transportNextFrame': '下一帧',
    'colorRecent': '最近',
    'colorBackgroundSwap': '背景色（点按交换）',
    'paletteViewCompact': '紧凑视图',
    'paletteViewCards': '卡片视图',
    'paletteNew': '新建调色板',
    'paletteNumberedTemplate': '调色板 {n}',
    'paletteMakeDefault': '设为默认',
    'paletteDuplicate': '复制',
    'paletteExport': '导出',
    'paletteBroughtTemplate': '已添加调色板“{name}”。',
    'paletteDeleteTitle': '删除调色板',
    'paletteDeleteTemplate': '要删除调色板“{name}”吗？',
    'paletteRemoveCurrent': '移除当前颜色',
    'paletteLock': '锁定调色板',
    'paletteMore': '更多',
    'penPressureTitle': '笔压',
    'brushDynamicsTitle': '响应',
    'curveSourcePressure': '笔压',
    'curveSourceTilt': '倾斜',
    'curveSourceSpeed': '速度',
    'curveSourceRandom': '随机',
    'curveMinimum': '最小值',
    'curveMaximum': '最大值',
    'curveTiltFlat': '水平',
    'curveTiltUpright': '垂直',
    'onionCurrentDrawing': '当前画面',
    'audioLevelMeter': '音频电平表',
    'panelColorPalette': '色板',
    'panelMedia': '媒体',
    'panelOnionSkin': '洋葱皮',
    'panelStopwatch': '秒表',
    'panelShiage': '上色收尾',
    'shiageView': '显示',
    'shiageOneColour': '画面单色显示',
    'shiageOneColourSwatch': '显示色',
    'shiagePaper': '替换纸张颜色',
    'shiagePaperSwatch': '替换的纸张颜色',
    'shiageCheck': '检查',
    'shiageSemiTransparent': '半透明像素',
    'shiageTraceColours': '残留的描线原色',
    'shiageColours': '使用的颜色',
    'shiageGaps': '标出缝隙',
    'shiageGapThickness': '缝隙粗细',
    'shiageFaintColours': '半透明颜色 {n} 种',
    'panelEffects': '效果',
    'panelLayers': '图层',
    'layersViewAll': '显示所有赛璐珞',
    'layersViewNow': '显示当前赛璐珞',
    'layersOrderDown': '从上到下',
    'layersOrderUp': '从下到上',
    'layersPicturesNone': '无缩略图',
    'layersPicturesMedium': '中缩略图',
    'layersPicturesLarge': '大缩略图',
    'railCollapseCels': '折叠赛璐珞',
    'railExpandCels': '展开赛璐珞',
    'stopwatchStart': '开始',
    'stopwatchStop': '停止',
    'stopwatchLap': '计次',
    'stopwatchReset': '重置',
    'stopwatchApply': '应用到块',
    'stopwatchTimecode': '时间码',
    'panelToolSize': '工具大小',
    'toolSizeAlreadyThere': '该大小已存在。',
    'panelStoryboard': '分镜',
    'panelTimeline': '时间轴',
    'timelines': '时间轴',
    'cuts': '镜头',
    'timelineNumberedTemplate': '时间轴 {n}',
    'timelineNew': '新建时间轴',
    'timelineRename': '重命名时间轴',
    'timelineDuplicate': '复制时间轴',
    'timelineDelete': '删除时间轴',
    'panelTimesheet': '摄影表',
    'panelConte': '分镜用纸',
    'panelEnvelope': '卡袋',
    'commonRegister': '注册',
    'commonNameField': '名称',
    'copyNameTemplate': '{name} 副本',
    'tipRegisterTitle': '注册为笔尖',
    'panelToolLibrary': '工具库',
    'panelCollapseRegion': '折叠',
    'panelNewGroup': '新建面板组',
    'panelRegionWidth': '区域宽度',
    'panelExpandRegion': '展开',
    'panelToolSettings': '工具设置',
    'panelTools': '工具',
    'onionBeforeTint': '之前色调',
    'onionAfterTint': '之后色调',
    'onionGhostColorHelp': '残影的着色方式',
    'onionPegCountHelp': '一格所计的单位',
    'onionPlacementHelp': '残影的位置',
    'onionStepBlocks': '块',
    'onionStepBlocksDrawings': '块（画面）',
    'onionStepFrames': '帧',
    'onionModeColors': '颜色',
    'onionModeImages': '画面',
    'onionPlacementOnTop': '最上层',
    'onionPlacementInPlace': '原位',
    'onionPegBeforeTemplate': '之前 {n}',
    'onionPegAfterTemplate': '之后 {n}',
    'shortcutTitle': '键盘快捷键',
    'shortcutResetPreset': '重置预设',
    'shortcutResetPresetTemplate': '要重置预设“{name}”的按键吗？所做的更改将会丢失。',
    'shortcutFileImportedTemplate':
        '已将 {taken} 个快捷键导入新预设“{preset}”（{skipped} 个无对应）。',
    'shortcutPresets': '预设',
    'shortcutPresetNew': '新建预设',
    'shortcutPresetNameEmpty': '预设名称不能为空。',
    'shortcutPresetDelete': '删除预设',
    'shortcutPresetRename': '重命名预设',
    'shortcutPresetDuplicate': '复制预设',
    'shortcutPresetExport': '导出预设',
    'shortcutPresetBroughtTemplate': '已添加快捷键预设“{name}”。',
    'shortcutPresetDeleteTemplate': '要删除预设“{name}”吗？',
    'shortcutFileUnreadableTemplate': '{name}：此文件中没有可读取的快捷键。',
    'shortcutResetToDefault': '恢复默认',
    'shortcutUnassign': '移除快捷键',
    'shortcutRecordNew': '录制新快捷键',
    'shortcutRecordOver': '更改此快捷键',
    'shortcutTouch': '触摸快捷方式',
    'shortcutSearch': '搜索动作',
    'shortcutSearchByKey': '搜索快捷键',
    'shortcutSearchByKeyClear': '清除快捷键搜索',
    'shortcutBoardKorean': '韩国',
    'shortcutFilterClear': '清除筛选',
    'shortcutFoundTemplate': '{what} — {n} 项',
    'shortcutSoughtKeyTemplate': '按键 {key}',
    'shortcutConflictBanner': '有动作共用同一按键 — 高亮的绑定发生冲突。',
    'shortcutClashKeepTemplate': '仅将{key}分配给{name} — 从{others}移除',
    'shortcutRecordingHint': '请按键…（Esc 取消）',
    'playbackMode': '播放方式',
    'playbackModeSkipFrames': '跳帧',
    'playbackModeEveryPicture': '所有帧',
    'playbackModeRenderFirst': '播放前渲染',
    'playbackDroppedCount': '跳过{n}帧',
    'playbackDroppedCountOne': '跳过{n}帧',
    'playbackSilentCount': '{n}个音频无法播放',
    'playbackSilentCountOne': '{n}个音频无法播放',
    'playbackOutputRefused': '没有声音 — 无法打开输出设备。',
    'soundCannotPlay.missing': '无法播放 — 文件不存在。',
    'soundCannotPlay.notReadYet': '暂时无法播放 — 无法读取文件（云端副本可能仍在下载）。',
    'soundCannotPlay.format': '无法播放 — 没有能读取此格式的解码器。',
    'soundCannotPlay.conform': '无法播放 — 播放用的转换失败。',
    'soundCannotPlay.deviceRate': '无法播放 — 无法转换为输出的采样率。',
    'playbackStop': '停止',
    'sheetPreviousPage': '上一页',
    'sheetNextPage': '下一页',
    'sheetPageDrag': '页面（拖动）',
    'autosaveTitle': '自动保存',
    'autosaveEvery': '间隔',
    'autosaveSectionHelp':
        '每隔一段时间保存项目，崩溃或电量耗尽最多只损失这段时间的工作。',
    'autosaveSwitchHelp': '关闭后，项目只在保存时才会改变；一旦崩溃，此后的工作将全部丢失。',
    'appContainerTitle': '应用容器',
    'appContainerHelp':
        '应用保存在项目文件之外的内容：设置与笔尖、导入时带进来且尚未被任何一次保存吸收的媒体与音频，以及一份诊断日志。',
    'commonMinutesShort': ' 分钟',
    'exExport': '导出',
    'exAddToQueue': '加入队列',
    'exImage': '图像',
    'exVideo': '视频',
    'exCels': '赛璐珞',
    'exSimpleCels': '简易赛璐珞',
    'exAeScript': 'AE 脚本',
    'exFormat': '格式',
    'exOptions': '选项',
    'exNaming': '命名',
    'exScope': '范围',
    'exQuality': '质量',
    'exCodec': '编解码器',
    'exBitrate': '码率',
    'exChannels': '通道',
    'exCompression': '压缩',
    'exAlpha': 'Alpha',
    'exAlphaStraight': '直接',
    'exAlphaPremultiplied': '预乘',
    'exWebpLossless': '无损',
    'exWebpLossy': '有损',
    'exAudio': '音频',
    'exHandOverDeclined': '未交出，导出的结果已丢弃。',
    'exHandOverPending': '导出的结果尚未交出。',
    'exHandOverPickAgain': '重新选择',
    'exHandOverDiscard': '丢弃',
    'exSavePreset': '保存预设',
    'exPresetNameEmpty': '预设名称不能为空。',
    'exBaseName': '基础名称',
    'exSuffix': '后缀',
    'exSuffixLabel': '工序标签',
    'exSuffixTip':
        '文件名末尾的字符。选工序标签时，每种修正加上各自的字母，'
        '原素材不加。例：A1e.png、A1.png',
    'exPrefix': '前缀',
    'exLayDirection': '在此画上应用指示',
    'exLayGuides': '参考线',
    'exCelFormat': '赛璐珞格式',
    'exTimesheetFormat': '摄影表格式',
    'exEnvelopeFormat': '卡袋格式',
    'exVideoFormat': '视频格式',
    'exWrittenCount': '{n}张',
    'exWrittenCountOne': '{n}张',
    'noticeExportNoPicture': '此赛璐珞没有已开启的画',
    'noticeExportNotPlaced': '此画未放在时间轴上',
    'noticeExportSameName': '同名的行已导出此画',
    'exShare': '分享',
    'noticeShareDidNotOpen': '未能打开分享窗口',
    'noticeShareTooMany': '文件过多，无法一次交给分享窗口',
    'exDigits': '位数',
    'exApplyLayerFx': '图层 FX',
    'exMuxSeMix': '将 SE 混音封装进视频',
    'exXdtsInk': '墨迹输出',
    'exTdtsNewFile': '新文件',
    'exTdtsAsTab': '现有文件的标签页',
    'exTabTakenTitle': '已有同名标签页',
    'exTabTakenBody':
        '所选文件中已有“{tab}”标签页。要替换它，还是另外添加？',
    'exTabAddAnother': '另外添加',
    'xdtsViewerSheetTemplate': 'XDTS Viewer {paper} {seconds}秒',
    'exLabel': '标签',
    'exApply': '应用',
    'exKinds': '导出种类',
    'exLayerFilter': '图层',
    'exSelBase': '基准',
    'exCelsLayersOut': '要导出的图层',
    'exSelAttach': '附属',
    'exSelSheet': '仅摄影表',
    'exSelDirection': '指示',
    'exSelCustom': '自定义',
    'exPaperLabel': '用纸',
    'exTakeLatest': '最新',
    'exFolders': '创建文件夹',
    'exNameParts': '命名',
    'exFoldersTip':
        '为每个所选名称建一个文件夹并写入其中，按 项目 › 镜头 › 图层 嵌套。'
        '例：项目/镜头/A/A1.png',
    'exNamePartsTip':
        '把所选名称写进文件名：项目_镜头_ 之后是图层名紧接赛璐珞编号。'
        '例：项目_镜头_A1.png',
    'exCutFolderHeld': '范围为项目时，每个镜头都建一个文件夹。',
    'exTarget': '对象',
    'exLayer': '图层',
    'exCelCount': '{n}张',
    'exCelCountOne': '{n}张',
    'exUnnamedCels': '有 {n} 张赛璐珞未命名，不会导出',
    'exUnnamedCelsOne': '有 {n} 张赛璐珞未命名，不会导出',
    'exProject': '项目',
    'exCut': '镜头',
    'exWhite': '白色',
    'exBlack': '黑色',
    'exBackground': '背景',
    'exOnScreen': '画面显示',
    'exStratumPaper': '用纸',
    'exStratumForm': '格式',
    'exStratumContent': '文字',
    'exStratumPicture': '画面',
    'exStratumInk': '墨水',
    'exLeftOutOfTheFile': '部分内容未能保存到文件中。',
    'exNoCels': '（无赛璐珞）',
    'exNoCuts': '（无镜头）',
    'exPresets': '预设',
    'exQueue': '队列',
    'exSize': '尺寸',
    'exCelSize': '赛璐珞尺寸',
    'exCutSize': '镜头尺寸',
    'exRealSheet': '实际纸张',
    'imNotTvpp': '该文件无法作为 TVPaint 项目读取。',
    'imNotClip': '该文件无法作为 CLIP STUDIO PAINT 文件读取。',
    'imLeftBehind': '部分内容未能按原样导入。',
    'imWarningCount': '{n} 条警告',
    'imWarningCountOne': '{n} 条警告',
    'imFileUnreadable': '无法读取该文件——如果文件在云端，请稍后重试。',
    'imNotFoundTemplate': '未找到：{path}',
    'importWarning.stagedCopy': '因无法就地读取，已通过临时副本打开——看到此提示请告知。',
    'importWarning.soundMissing': '此位置没有声音文件：{path}',
    'importWarning.celUnreadable': '{file}：无法读取该画面——{detail}',
    'importWarning.fileUnreadable': '{file}：无法读取文件——{detail}',
    'importWarning.celLeftOutUnread': '{place}：未能读取，已略去',
    'importWarning.soundLeftOutUnread': '{name}：音频未能读取，已略去',
    'importWarning.frameLeftOutRefused': '{place}：显卡未能绘制，已略去',
    'importWarning.psdBitDepth': '{depth} 位文档已降为 8 位。',
    'importWarning.psdVectorMask': '{name}：已忽略矢量蒙版。',
    'importWarning.psdExtraChannels': '已忽略文档的额外通道。',
    'importWarning.psd32Bit': '不支持 32 位预测通道数据。',
    'importWarning.psdDuotone': '双色调按灰度读取。',
    'importWarning.psdMultichannel': '多通道按其第一个通道的灰度读取。',
    'importWarning.psdIndexedNoPalette': '无调色板的索引颜色按灰度读取。',
    'importWarning.psdCmyk': 'CMYK 在无配置文件的情况下转为 RGB——颜色会偏移。',
    'importWarning.psdLab': 'Lab 在无配置文件的情况下转为 RGB——颜色会偏移。',
    'importWarning.clippingNotApplied': '{name}：未应用剪贴蒙版。',
    'importWarning.layerEffectsNotApplied': '{name}：未应用图层效果。',
    'importWarning.layerMaskNotApplied': '{name}：未应用图层蒙版。',
    'importWarning.trackMatteNotApplied': '{name}：未应用轨道遮罩。',
    'importWarning.passThroughNotApplied': '{name}：未应用“穿透”。',
    'importWarning.lockNotImported': '{name}：已解除锁定后导入。',
    'importWarning.borderTypeAsRepeatEdgePixels':
        '{name}：After Effects 中没有 Border Type 的 Reflect 与 Wrap Around，已按“重复边缘像素”导出。',
    'importWarning.borderTypeAsBlack':
        '{name}：After Effects 的定向模糊与径向模糊没有 Border Type，已按 Black 导出。',
    'importWarning.maskModeAsItOpens':
        '{name}：After Effects 无法为蒙版的模式与反转设置关键帧，已按第一帧的值导出。',
    'importWarning.gradientMapAsTritone':
        '{name}：After Effects 的“三色调”只有三种颜色，渐变映射已按两端和中间的颜色导出。',
    'importWarning.lensBlurAsHardAndWhite':
        '{name}：After Effects 的“摄像机镜头模糊”没有边缘柔和度、色差和保持高光颜色，已去掉这些导出。',
    'importWarning.vignetteAsCircle':
        '{name}：After Effects 的“圆形”只有一个半径，晕影的椭圆已导出为圆形。',
    'importWarning.tdtsHasNoSuchTerm': '{name}：TDTS 中没有指示“{term}”的编号，未写入。',
    'importWarning.tdtsHasTermByStrength':
        '{name}：TDTS 中的“{term}”只按强度（弱・中・强）区分，未选强度的没有写入。',
    'importWarning.tdtsHasNoWritingBeside':
        '{name}：TDTS 没有位置写指示旁的文字与 A→B，未写入。',
    'importWarning.tdtsHandedOverLacks':
        '{name}：所选文件中没有该镜头的摄影表，已导出为新文件。',
    'importWarning.xdtsTermToeiLacks':
        '{name}：东映数字摄影表的列表中没有指示“{term}”，在该软件中会显示为没有名称的淡入淡出。',
    'importWarning.xdtsTermToeiHasByStrength':
        '{name}：东映数字摄影表中的“{term}”只按强度（弱・中・强）区分，未选强度的在该软件中会显示为没有名称的淡入淡出。',
    'importWarning.psdBlend': '{name}：混合模式“{mode}”没有对应项——已设为正常。',
    'importWarning.folderNoCutNumber': '文件夹名中找不到镜头编号。',
    'importWarning.tvpMuted': '{file}：该轨道处于静音——声音仍然链接。',
    'importWarning.tvpBlend': '{name}：混合模式“{mode}”在 Anicel 中没有对应项——按正常导入。',
    'importWarning.tvppHoldNoDrawing': '{name}：第 {frame} 帧的保持没有可承接的画。',
    'importWarning.tvppChunkBroken': '片段 {n}：块链在 @{at} 处中断——其后的数据被丢弃。',
    'importWarning.clipRead': '文件的一部分无法读取：{detail}',
    'importWarning.clipLightTable': '透写台上的 {count} 张参考图未导入。',
    'importWarning.clipFps': '各时间轴的帧率不同——项目采用第一条时间轴的 {fps} fps。',
    'importWarning.clipUnplaced': '{name}：有 {count} 张赛璐珞不在任何时间轴上——未导入。',
    'importWarning.clipNoSuchCel': '{name}：有 {count} 个关键帧指向文件夹中不存在的赛璐珞。',
    'importWarning.clipCelLayers': '{name}：赛璐珞中的图层与其他赛璐珞同名的按名称、其余按从上往下的位置分成了行——各自的名称和文件夹不保留。',
    'importWarning.clipSpread': '{name}：在 {count} 张赛璐珞中，文件夹的不透明度或混合模式分给了其中的每个图层——图层重叠处看起来可能不同。',
    'importWarning.clipLineOrder': '{name}：在 {count} 张赛璐珞中，两个图层的叠放顺序与 CLIP STUDIO 相反——图层重叠处看起来可能不同。',
    'importWarning.clipVector': '{name}：矢量图层——已用圆头笔绘制；画笔的形状和质感未能保留。',
    'importWarning.clipVectorUnread': '{name}：{count} 条无法读取的矢量线——未绘制。',
    'importWarning.clipSound': '{name}：未导入声音图层。',
    'importWarning.clipSoundMissing': '{name}：文件中没有它的声音——不播放。',
    'importWarning.clipSoundSpeed':
        '{name}：CLIP STUDIO 以其他速度播放——这里按原速播放。',
    'importWarning.clipSoundVolume': '{name}：音量在片段中途变化——已设为片段开始时的音量。',
    'importWarning.clipCurve': '{name}：部分关键帧使用了无法读取的插值——其间按直线移动。',
    'importWarning.unsupportedLayerKind': '{name}：不支持此图层类型。',
    'importWarning.clipBlend': '{name}：混合模式 {mode} 没有对应项——已设为正常。',
    'importWarning.clipNotColour': '{name}：灰度或单色图层——未绘制。',
    'importWarning.clipTransform': '{name}：未应用图片的缩放或旋转。',
    'importWarning.clipTextUnread': '{name}：无法读取设置的文字——未导入。',
    'importWarning.clipTextAlign':
        '{name}：本应用无法排出的行对齐——按 CLIP STUDIO 绘制的样子显示，编辑后以统一的对齐重新排版。',
    'importWarning.clipTextSpacing':
        '{name}：行距不均——按 CLIP STUDIO 绘制的样子显示，编辑后以均匀行距重新排版。',
    'importWarning.clipTextDistorted':
        '{name}：变形的文字——按 CLIP STUDIO 绘制的样子显示，编辑后去掉变形重新排版。',
    'importWarning.clipTextSetHere':
        '{name}：由本应用排版的文字——文件中没有 CLIP STUDIO 绘制的图像，或无法读取。',
    'importWarning.brushPackUnreadable': '无法将此文件读取为 Anicel 画笔文件。',
    'importWarning.brushPackNotOurs': '此文件不是 Anicel 画笔文件。',
    'importWarning.brushPackNewer':
        '此画笔文件由更新版本的 Anicel 写入（格式 {version}）；此版本最多读取到 {readable}。',
    'importWarning.brushPackEmpty': '此画笔文件中没有画笔。',
    'importWarning.brushPackDamaged': '此画笔文件已损坏，无法读取。',
    'importWarning.abrTooShort': '文件太短，不是 ABR 文件。',
    'importWarning.abrOldVersion':
        '尚不支持 ABR 版本 {version}（Photoshop 6 时代）；请用新版 Photoshop 重新保存画笔。',
    'importWarning.abrUnknownVersion': '不支持的 ABR 文件（版本 {version}）。',
    'importWarning.abrCorruptSection': 'ABR 区段长度已损坏。',
    'importWarning.abrNoBrushes': '在 ABR 文件中未找到画笔。',
    'importWarning.sutUnreadable': '此文件不是可读取的 CLIP STUDIO 画笔（{error}）。',
    'importWarning.sutNoBrushData': '在此文件中未找到 CLIP STUDIO 画笔数据。',
    'importWarning.brushNothingImportable': '文件中没有可导入的画笔。',
    'importWarning.tvpxNoPanel': '在此文件中未找到 TVPaint 自定义面板。',
    'fileType.anicel': 'Anicel 项目',
    'fileType.wav': 'WAV 音频',
    'fileType.anibrush': 'Anicel 画笔',
    'fileType.anipreset': 'Anicel 预设',
    'fileType.anisettings': 'Anicel 设置',
    'exclusionReason.processSubfolder': '工序子文件夹（存档）',
    'exclusionReason.unrecognized': '无法识别',
    'exclusionReason.excludedName': '被排除的名称',
    'exclusionReason.memoText': '备注文本',
    'exclusionReason.insertionLettersOff': '插入字母已关闭',
    'exFrameCount': '{n}帧',
    'exFrameCountOne': '{n}帧',
    'exPageCount': '{n}页',
    'exPageCountOne': '{n}页',
    'exFileCount': '{n}个文件',
    'exFileCountOne': '{n}个文件',
    'exJobCount': '{n}个任务',
    'exJobCountOne': '{n}个任务',
    'exContePageCount': '分镜稿{n}页',
    'exContePageCountOne': '分镜稿{n}页',
    'exCancelledAfterTemplate': '导出{count}后已取消。',
    'exCancelledVideoTemplate': '导出{count}后已取消（已保留部分视频）。',
    'exCancelled': '导出已取消。',
    'exDoneTemplate': '已导出{count}。',
    'exDoneSkippedTemplate': '已导出{count}（跳过{skipped}个空白）。',
    'exDoneFileTemplate': '已导出 {name}。',
    'exDoneVideoTemplate': '已导出视频（{count}）。',
    'exDoneConteDocumentTemplate': '已导出 {name}（{count}）。',
    'exNothingInFrame': '没有可导出的内容（空帧）。',
    'exFailedTemplate': '导出失败：{error}',
    'exQueueRestTemplate': '队列：已完成{count}{failed}{rest}。',
    'exQueueFailedTemplate': '，{n}个失败',
    'exQueueRestKept': '，其余保留',
    'exFileLabel': '文件',
    'exOrderAsksFirst': '先指定位置，再导出',
    'exOrderAsksAfter': '导出后再指定位置',
    'exOrderAsksFirstOffDrive': '先指定位置，再导出 · 无法导出到 Google 云端硬盘',
    'exSeMuxedTemplate': 'SE 已封装 · {codec}',
    'exVectorPdf': '矢量 PDF',
    'exFxOn': 'FX 开',
    'exFxOff': 'FX 关',
    'exFxBasic': 'FX 仅基础',
    'exFxBasicOnly': '仅基础',
    'exTabSequence': '序列',
    'exSizeCamera': '摄影机',
    'exSizeCanvas': '画布',
    'exPageImage': '页面图像',
    'exSaveCurrent': '+ 保存当前设置',
    'exRenderQueue': '渲染队列',
    'exRenderAll': '全部渲染',
    'exJobQueued': '排队中',
    'exJobDone': '完成',
    'exJobFailed': '失败',
    'exJobCancelled': '已取消',
    'exJobTemplate': '任务 {id} · {tab}',
    'exIncludeAll': '全部',
    'exCutsIncludedTemplate': '{n} / {total} 个镜头',
    'exNeedsFfmpeg': '需要本机 PATH 中有 FFmpeg。',
    'exCheckingEncoders': '正在检查本机的编码器…',
    'exNotInThisBuild': '此版本尚不可用。',
    'exBitrateAuto': '自动',
    'exGifPalette': '减色',
    'exGifColors': '颜色数',
    'exGifDither': '仿色',
    'exGifLoop': '循环',
    'exGifOctree': '八叉树',
    'exGifNeural': '神经网络',
    'exGifBlackWhite': '黑白',
    'exGifForever': '无限',
    'exGifPlays': '{n}次',
    'exGifPlaysOne': '{n}次',
    'exCanvasTemplate': '画布 {size}',
    'exCanvasPerCut': '画布（按镜头）',
    'imImport': '导入',
    'imKeepSuffix': '记住后缀',
    'imKeepSuffixOfTemplate': '记住后缀“{letters}”',
    'imSuffixIsTemplate': '后缀“{letters}” = {correction}',
    'imSelectAll': '全选',
    'imFile': '文件',
    'imInto': '放入',
    'imFit': '适配',
    'imModified': '修改时间',
    'imSize': '大小',
    'imResolution': '分辨率',
    'imExcluded': '已排除',
    'imPlaceTitleTemplate': '放置 — {name}',
    'imModeKeep': '内嵌',
    'imModeReference': '链接',
    'imBake': '栅格化',
    'imOptions': '选项',
    'imBundle': '成组',
    'imEmptyBundle': '空分组',
    'imBundleCountTemplate': '{n} 个分组',
    'imBundleRows': '{n} 行',
    'imBundleRowsOne': '{n} 行',
    'imBundleNumber': '编号',
    'imLetOutOfBundle': '解散分组',
    'imIntoThatCutTemplate': '现有镜头 {name}',
    'imIntoOneOfThoseCutsTemplate': '{count} 个中第 {place} 个镜头 {name}',
    'imIntoNewCutTemplate': '新镜头 {name}',
    'imIntoCutsNewFolder': '当前镜头的新文件夹',
    'imIntoMediaNewFolder': '媒体的新文件夹',
    'imFolderHasNoFileTemplate': '{name}：该文件夹下没有直接存放的文件。',
    'imPictureAndSound': '画面 + 声音',
    'imPictureOnly': '仅画面',
    'imSoundOnly': '仅声音',
    'imRunSpanTemplate': '{first}–{last}（{n}张）',
    'imRateTitleTemplate': '视频 {movie} · 项目 {project}',
    'imRateBody': '视频与项目的速度略有不同。要对齐哪一方？',
    'imRateKeepTemplate': '保持 {project}',
    'imRateKeepTipTemplate': '画面与声音保持一致，与视频的帧约每{seconds}秒错开1帧。',
    'imRateFitMovieTemplate': '将视频对齐到 {project}',
    'imRateFitSoundTemplate': '将声音对齐到 {project}',
    'imRateFitTipPictureAndSound': '按项目速度（相差0.1%）重写视频的画面和声音后导入。与视频的帧逐一对齐。',
    'imRateFitTipPicture': '按项目速度（相差0.1%）重写视频的画面后导入。与视频的帧逐一对齐。',
    'imRateFitTipSound': '按项目速度（相差0.1%）重写视频的声音后导入。与视频的帧逐一对齐。',
    'imRateTakeTemplate': '将项目设为 {movie}',
    'imRateTakeTipTemplate': '将项目改为 {movie}。声音保持其时间。',
    'commonOn': '开',
    'commonOff': '关',
    'imFitOriginal': '原始尺寸',
    'imFitContain': '保持比例拉伸',
    'imFitStretch': '忽略比例拉伸',
    'imIntoNewLayer': '新图层',
    'imIntoSeRow': 'SE 行',
    'imIntoBlankCels': '空赛璐珞',
    'imIntoRowCellTemplate': '{row} · 第{frame}格',
    'imIntoNewCut': '新镜头',
    'imIntoNewProject': '新建项目',
    'imPsdMerge': '合并图层',
    'imPsdExpand': '保留图层',
    'imNoSource': '未选择来源',
    'imOnlyPicked': '仅所选文件',
    'imWithTheirRuns': '连同序列',
    'imAddFiles': '添加文件',
    'imAddFolder': '添加文件夹',
    'imFileCountTemplate': '{n} 个文件',
    'imStatusImporting': '正在导入…',
    'imStatusNothing': '没有导入任何内容。',
    'imStepRecoding': '正在重新编码裁剪后的视频…',
    'imStepWritingSpan': '正在将裁剪的范围写入文件…',
    'imStepReading': '正在读取文件…',
    'imStepCarrying': '正在将文件内嵌到项目…',
    'imStepRasterizing': '正在栅格化为赛璐珞…',
    'imUnreadableTemplate': '{name}：无法读取文件。',
    'imLacksPictureTemplate': '{name}：该文件没有第 {number} 张图片。',
    'imPagesFailedTemplate': '{name}：{n} 页渲染失败 — 这些页保持空白。',
    'imFramesFailedTemplate': '{name}：{n} 帧解码失败 — 这些格保持空白。',
    'imNoPdfRendererTemplate': '{name}：此版本没有 PDF 渲染器。',
    'imCouldNotImportTemplate': '{name}：无法导入。',
    'imPsdNoLayersTemplate': '{name}：没有可展开的图层 — 请以合并方式导入。',
    'imKeepExplain': '项目文件以压缩方式保存这些文件；原文件保持不变。',
    'imReferenceExplain': '文件保留在原处，项目指向它们。',
    'imLinkNeedsAPath': '此文件没有文件夹路径，是以副本读入的，无法链接 — 请从设备存储中选择。',
    'mpFileMissing': '文件缺失 — 请重新链接',
    'mpInUseOnTimeline': '在时间线中使用',
    'mpNameEmpty': '媒体名称不能为空。',
    'exCameraTemplate': '摄影机 {size}',
    'toolBrush': '画笔',
    'toolEraser': '橡皮',
    'toolEyedropper': '吸管',
    'toolFill': '填充',
    'toolText': '文字',
    'toolShape': '形状',
    'textToolSelectedText': '所选文字',
    'textToolDeleteText': '删除文字',
    'textToolLetters': '字符',
    'textToolBox': '文本框',
    'textToolFont': '字体',
    'textToolSize': '大小',
    'textToolTracking': '字距',
    'textToolBold': '加粗',
    'textToolItalic': '倾斜',
    'textToolUnderline': '下划线',
    'textToolStrikethrough': '删除线',
    'textToolColor': '颜色',
    'textToolOutline': '描边',
    'textToolOutlineWidth': '描边粗细',
    'textToolAlign': '对齐',
    'textToolAlignLeft': '左',
    'textToolAlignCenter': '居中',
    'textToolAlignRight': '右',
    'textToolCentreAcross': '水平居中',
    'textToolCentreDown': '垂直居中',
    'textToolBoxWidth': '框宽度',
    'textToolWidthAuto': '自动',
    'textToolWidthFixed': '固定',
    'textToolLineHeight': '行距',
    'textToolLetterWidth': '水平缩放',
    'textToolSkew': '倾斜',
    'textToolBackground': '背景',
    'textToolIntoDrawing': '栅格化',
    'textToolWriting': '文字方向',
    'textToolWritingLines': '横排',
    'textToolWritingColumns': '竖排',
    'textToolAlignTop': '上',
    'textToolAlignBottom': '下',
    'textToolFontImport': '导入字体文件',
    'textToolFontDelete': '删除字体',
    'textToolFontsOfProject': '此项目的字体',
    'textToolFontsOfDevice': '此设备的字体',
    'textToolFontTakeOut': '从项目中移除',
    'textToolFontStaysOnThisDevice': '此字体不允许嵌入可编辑的文档，在其他设备上打开时会变成其他字体。',
    'textToolFontNotOnThisDevice': '此设备上没有该字体，因此以其他字体显示。',
    'textToolFontUnreadable': '无法将该文件读取为字体。',
    'textToolFontIsTheApps': '该字体已内置于应用中。',
    'textToolFontNotKept': '无法保存该字体。',
    'toolSelect': '选择',
    'toolTransform': '变换',
    'toolShapeFill': '形状填充',
    'toolCutNothingHeld': '尚未持有任何内容',
    'toolCutHoldingTemplate': '持有 {size} px',
    'toolLibraryEmpty': '没有可显示的内容',
    'toolCutPasteAtOrigin': '粘贴到原位置',
    'toolCutRegisterTip': '注册为笔尖',
    'toolCutDeletesSource': '删除原图',
    'toolCutRun': '执行',
    'toolReadSource': '参考',
    'toolReadsEveryVisibleLayer': '所有可见图层',
    'brushSettingsTitle': '画笔设置',
    'toolShapeRect': '矩形',
    'toolShapeEllipse': '椭圆',
    'toolShapeRegularPolygon': '正多边形',
    'toolShapeLasso': '套索',
    'toolShapePolygon': '多边形',
    'toolShapeLine': '直线',
    'toolShapeSelectTemplate': '{shape}选择',
    'toolShapeCutTemplate': '{shape}裁剪',
    'toolShapeFillTemplate': '{shape}填充',
    'toolShapeDrawTemplate': '{shape}绘制',
    'shapeToolDraws': '绘制',
    'shapeToolStroke': '描边',
    'shapeToolFill': '填充',
    'shapeToolStrokeAndFill': '描边和填充',
    'shapeToolType': '类型',
    'shapeToolTypePlain': '普通',
    'shapeToolLineJoin': '线条连接',
    'shapeToolCornersSharp': '尖角',
    'shapeToolCornersRound': '圆角',
    'shapeToolRatioLock': '锁定比例',
    'shapeToolFromCenter': '从中心',
    'shapeToolTurnsAfter': '确定后调整角度',
    'shapeToolAngleSnap': '角度吸附',
    'shapeToolSnapAngle': '角度',
    'shapeToolRoundness': '圆角程度',
    'shapeToolRoundnessBy': '指定方式',
    'shapeToolRoundnessRatio': '比例',
    'shapeToolRoundnessLength': '长度',
    'shapeToolArrowheads': '箭头',
    'shapeToolArrowheadsNone': '无',
    'shapeToolArrowheadsStart': '起点',
    'shapeToolArrowheadsEnd': '终点',
    'shapeToolArrowheadsBoth': '两端',
    'shapeToolArrowheadSize': '箭头大小',
    'toolShapePolygonCorners': '顶点数',
    'brBrushesTitle': '画笔',
    'brGroupNameField': '组名称',
    'commonCreate': '创建',
    'brRenameBrush': '重命名画笔',
    'brBrushNameField': '画笔名称',
    'brGroupNameEmpty': '组名称不能为空。',
    'brBrushNameEmpty': '画笔名称不能为空。',
    'brResetLibraryBody': '要用内置画笔替换整个库 — 包括每个组、导入的包和已保存的画笔吗？',
    'brSize': '大小',
    'brOpacity': '不透明度',
    'brFlow': '流量',
    'brMixing': '混色',
    'brMixingMethod': '方式',
    'brMixingMix': '与底色混合',
    'brMixingBlur': '模糊',
    'brPaintAmount': '颜料量',
    'brPaintDensity': '颜料浓度',
    'brColorStretch': '色彩延伸',
    'brHardness': '硬度',
    'stepUp': '增加一级',
    'stepDown': '减少一级',
    'stepsFollowToolSizesTemplate': '按“{panel}”面板中的大小依次变化。',
    'brEdgeNone': '无',
    'brSpacing': '间距',
    'brAngle': '角度',
    'brRoundness': '圆度',
    'brScale': '缩放',
    'brScatter': '散布',
    'brScatterCount': '数量',
    'brScatterBothAxes': '双轴',
    'brTipRotation': '方向',
    'brRotationFixed': '无',
    'brRotationDirection': '线条方向',
    'brRotationPenTilt': '笔的方向',
    'brRotationPenTwist': '笔杆旋转',
    'brTipOrder': '重复方法',
    'brTipOrderRepeat': '重复',
    'brTipOrderPingPong': '往返',
    'brTipOrderHoldLast': '不重复',
    'brTipOrderRandom': '随机',
    'brTipOrderOneLap': '仅一轮',
    'brTipOrderShuffledLap': '随机一轮',
    'brTipOrderLean': '笔的倾斜',
    'brTipsPerTurn': '每轮笔尖数',
    'brBrushTip': '笔尖',
    'brTipNone': '无',
    'brDualTip': '双重笔尖',
    'brTexture': '纹理',
    'brTextureDensity': '浓度',
    'brTextureMode': '纹理合成',
    'brTextureModeCompare': '比较',
    'brTextureModeOutline': '轮廓',
    'brTextureModeHeight': '高度',
    'brTextureModeGentleHeight': '高度（平缓）',
    'brTextureModeLinearHeight': '线性高度',
    'brTextureModeOfPhotoshopTemplate': '{name}（Photoshop）',
    'brAddTipImage': '从图像添加笔尖',
    'brRenameTip': '重命名笔尖',
    'brDeleteTip': '删除笔尖',
    'brDeleteTipBodyTemplate': '将从库中删除“{name}”。',
    'brStabilizer': '防抖',
    'brStabilizerOn': '应用防抖',
    'brStabilizerBySpeed': '按速度',
    'brBySpeedSlow': '慢',
    'brBySpeedFast': '快',
    'brPostCorrection': '后修正',
    'brPostBySpeed': '按速度调整',
    'brPostByViewScale': '按缩放调整',
    'brPostBezier': '贝塞尔曲线',
    'brInLength': '入笔',
    'brOutLength': '收笔',
    'brInOutSize': '大小最小值',
    'brInOutFlow': '流量最小值',
    'brSharpenCorners': '锐化拐角',
    'brGroupInk': '墨水',
    'brGroupTip': '笔尖',
    'brGroupMixing': '混色',
    'brGroupScattering': '散布',
    'brGroupDual': '双重画笔',
    'brGroupTexture': '纹理',
    'brGroupCorrection': '修正',
    'brGroupInAndOut': '入笔和收笔',
    'brDetailTitle': '画笔详细设置',
    'brResetHeldBrush': '将画笔恢复为初始设置',
    'brShowInPanel': '在面板中显示',
    'brHideFromPanel': '在面板中隐藏',
    'shortcutAction.frame-auto-create': '自动创建帧',
    'brBlend': '混合',
    'brBlendMode': '画笔混合模式',
    'toolBlend': '混合模式',
    'brEditGroup': '编辑分组',
    'brFolderIcon': '文件夹图标',
    'brFolderName': '文件夹名称',
    'brFeather': '羽化',
    'brTolerance': '容差',
    'brGapClose': '闭合缝隙',
    'brGrowShrink': '扩展 / 收缩',
    'brAntiAlias': '抗锯齿',
    'selNudgeUp': '向上微移',
    'selNudgeDown': '向下微移',
    'selNudgeLeft': '向左微移',
    'selNudgeRight': '向右微移',
    'brFillBeyondCanvas': '填充到画布之外',
    'brFillContinuous': '连续填充',
    'brFillGradient': '渐变',
    'brGradientColors': '颜色',
    'brGradientToSub': '主色 → 副色',
    'brGradientToClear': '主色 → 透明',
    'brGradientReverse': '反转',
    'brGradientShape': '形状',
    'brGradientLinear': '线性',
    'brGradientRadial': '径向',
    'brName': '名称',
    'brDisplay': '显示',
    'brTipIcon': '笔尖图标',
    'brStrokePreview': '笔画预览',
    'brNewGroup': '新建分组',
    'brNewGroupName': '新建分组',
    'brNewPresetName': '预设 {n}',
    'builtinBrush.builtin-basic-group': '基础',
    'builtinBrush.builtin-pencil-group': '铅笔',
    'builtinBrush.builtin-ink-group': '笔',
    'builtinBrush.builtin-dry-media-group': '干性画材',
    'builtinBrush.builtin-watercolor-group': '水彩',
    'builtinBrush.builtin-paint-group': '油画',
    'builtinBrush.builtin-airbrush-group': '喷枪',
    'builtinBrush.builtin-blend-group': '混色',
    'builtinBrush.builtin-texture-group': '纹理',
    'builtinBrush.builtin-decoration-group': '装饰',
    'builtinBrush.builtin-pencil': 'HB铅笔',
    'builtinBrush.builtin-soft-pencil': '2B铅笔',
    'builtinBrush.builtin-mechanical-pencil': '自动铅笔',
    'builtinBrush.builtin-hard-pencil': '2H铅笔',
    'builtinBrush.builtin-dark-pencil': '4B铅笔',
    'builtinBrush.builtin-colored-pencil': '彩色铅笔',
    'builtinBrush.builtin-colored-mechanical-pencil': '彩色自动铅笔',
    'builtinBrush.builtin-hard-hb': '硬HB',
    'builtinBrush.builtin-shading-pencil': '侧锋铅笔',
    'builtinBrush.builtin-rough-edge': '粗糙铅笔',
    'builtinBrush.builtin-ink-pen': '硬边圆',
    'builtinBrush.builtin-g-pen': 'G笔',
    'builtinBrush.builtin-maru-pen': '圆笔',
    'builtinBrush.builtin-brush-pen': '软笔',
    'builtinBrush.builtin-calligraphy': '书法',
    'builtinBrush.builtin-marker': '马克笔',
    'builtinBrush.builtin-kabura-pen': '镝笔',
    'builtinBrush.builtin-technical-pen': '针管笔',
    'builtinBrush.builtin-dry-ink': '枯墨',
    'builtinBrush.builtin-mechanical-pen': '自动笔',
    'builtinBrush.builtin-chalk-preset': '粉笔',
    'builtinBrush.builtin-charcoal': '炭笔',
    'builtinBrush.builtin-pastel': '色粉',
    'builtinBrush.builtin-crayon': '蜡笔',
    'builtinBrush.builtin-graphite-stick': '石墨条',
    'builtinBrush.builtin-watercolor': '水彩',
    'builtinBrush.builtin-analog-watercolor': '手绘水彩',
    'builtinBrush.builtin-wet-watercolor': '湿水彩',
    'builtinBrush.builtin-dense-watercolor': '浓水彩',
    'builtinBrush.builtin-flat-wash': '平涂',
    'builtinBrush.builtin-flat-bristle': '平头笔',
    'builtinBrush.builtin-gouache': '水粉',
    'builtinBrush.builtin-oil-brush': '油画笔',
    'builtinBrush.builtin-palette-knife': '调色刀',
    'builtinBrush.builtin-dry-brush': '干笔',
    'builtinBrush.builtin-airbrush': '喷枪',
    'builtinBrush.builtin-soft-brush': '柔边圆',
    'builtinBrush.builtin-grit-spray': '颗粒喷雾',
    'builtinBrush.builtin-blender': '混色笔',
    'builtinBrush.builtin-water-blend': '水晕',
    'builtinBrush.builtin-blending-stump': '纸笔',
    'builtinBrush.builtin-blur': '模糊',
    'builtinBrush.builtin-splatter-preset': '喷溅',
    'builtinBrush.builtin-stipple': '点画',
    'builtinBrush.builtin-sponge': '海绵',
    'builtinBrush.builtin-cloud': '云',
    'builtinBrush.builtin-concrete': '混凝土',
    'builtinBrush.builtin-grass': '草',
    'builtinBrush.builtin-sparkle': '闪光',
    'builtinBrush.builtin-snow': '雪',
    'builtinBrush.builtin-bubble': '泡泡',
    'builtinBrush.builtin-leaves': '树叶',
    'builtinTip.builtin-chalk': '粉笔',
    'builtinTip.builtin-splatter': '喷溅',
    'builtinTip.builtin-grain': '颗粒',
    'builtinTip.builtin-bristle': '鬃毛',
    'builtinTip.builtin-sponge': '海绵',
    'builtinTip.builtin-wet-blot': '湿晕',
    'builtinTip.builtin-star': '星形',
    'builtinTip.builtin-flake': '雪花',
    'builtinTip.builtin-ring': '圆环',
    'builtinTip.builtin-leaf': '叶子',
    'builtinTip.builtin-grass-clump': '草丛',
    'builtinTip.builtin-paper-grain': '纸纹',
    'builtinTip.builtin-canvas-weave': '画布纹',
    'builtinTip.builtin-cold-press': '冷压纸',
    'builtinTip.builtin-pencil-side': '铅芯侧面',
    'builtinTip.builtin-graphite-tooth': '铅笔纸纹',
    'builtinTip.builtin-colored-pencil-grain': '彩铅笔触',
    'builtinTip.builtin-pencil-face-0-0': '铅芯 1-1',
    'builtinTip.builtin-pencil-face-0-1': '铅芯 1-2',
    'builtinTip.builtin-pencil-face-0-2': '铅芯 1-3',
    'builtinTip.builtin-pencil-face-1-0': '铅芯 2-1',
    'builtinTip.builtin-pencil-face-1-1': '铅芯 2-2',
    'builtinTip.builtin-pencil-face-1-2': '铅芯 2-3',
    'builtinTip.builtin-pencil-face-2-0': '铅芯 3-1',
    'builtinTip.builtin-pencil-face-2-1': '铅芯 3-2',
    'builtinTip.builtin-pencil-face-2-2': '铅芯 3-3',
    'builtinTip.builtin-pencil-face-3-0': '铅芯 4-1',
    'builtinTip.builtin-pencil-face-3-1': '铅芯 4-2',
    'builtinTip.builtin-pencil-face-3-2': '铅芯 4-3',
    'builtinTip.builtin-pencil-face-4-0': '铅芯 5-1',
    'builtinTip.builtin-pencil-face-4-1': '铅芯 5-2',
    'builtinTip.builtin-pencil-face-4-2': '铅芯 5-3',
    'builtinTip.builtin-pencil-face-5-0': '铅芯 6-1',
    'builtinTip.builtin-pencil-face-5-1': '铅芯 6-2',
    'builtinTip.builtin-pencil-face-5-2': '铅芯 6-3',
    'builtinTip.builtin-pencil-crumb-0': '铅笔颗粒 1',
    'builtinTip.builtin-pencil-crumb-1': '铅笔颗粒 2',
    'builtinTip.builtin-pencil-crumb-2': '铅笔颗粒 3',
    'builtinTip.builtin-hard-lead-0': '硬铅芯 1',
    'builtinTip.builtin-hard-lead-1': '硬铅芯 2',
    'builtinTip.builtin-hard-lead-2': '硬铅芯 3',
    'builtinTip.builtin-hard-lead-3': '硬铅芯 4',
    'builtinTip.builtin-hard-lead-4': '硬铅芯 5',
    'builtinTip.builtin-hard-lead-5': '硬铅芯 6',
    'builtinTip.builtin-hard-lead-6': '硬铅芯 7',
    'builtinTip.builtin-hard-lead-7': '硬铅芯 8',
    'builtinTip.builtin-hard-lead-8': '硬铅芯 9',
    'builtinTip.builtin-hard-lead-9': '硬铅芯 10',
    'builtinTip.builtin-hard-lead-10': '硬铅芯 11',
    'builtinTip.builtin-hard-lead-11': '硬铅芯 12',
    'builtinTip.builtin-hard-lead-12': '硬铅芯 13',
    'builtinTip.builtin-hard-lead-13': '硬铅芯 14',
    'builtinTip.builtin-hard-lead-14': '硬铅芯 15',
    'brRenameGroup': '重命名分组',
    'brDeleteGroup': '删除分组',
    'brDeleteEmptyGroupTemplate': '要删除空分组“{name}”吗？',
    'brDeleteGroupTemplateOne': '要删除“{name}”及其中的 1 个画笔吗？',
    'brDeleteGroupTemplate': '要删除“{name}”及其中的 {n} 个画笔吗？',
    'brRenameSelected': '重命名所选画笔',
    'brDeleteSelected': '删除所选画笔',
    'brSaveAsPreset': '将当前设置保存为预设',
    'brImportBrushes': '导入画笔（.abr、.sut、.sutg、.tvpx）',
    'brResetLibrary': '重置画笔库',
    'brExportSelected': '导出画笔',
    'brExportGroup': '导出画笔组',
    'brExportNothing': '这里没有可导出的画笔。',
    'fileExportPlaceUnchosenTemplate': '无法选择保存位置：{error}',
    'settingsExportedTemplate': '已导出“{name}”。',
    'settingsExportNotWrittenTemplate': '无法写入文件：{error}',
    'settingsExportAll': '导出全部设置',
    'settingsAllFileName': 'Anicel 设置',
    'settingsRowFrameCount': '帧数输入方式',
    'settingsRowWorkspaceLayout': '工作区布局',
    'imIntoSettings': '设置',
    'imSettingsGoInPlace': '放入“设置”的项目会替换当前设置，当前设置将丢失。',
    'imSettingsUnreadable': '无法读取',
    'settingsRowSheetLaying': '摄影表的应用',
    'clipOpenTitle': '打开 CLIP STUDIO 文件',
    'clipOpenCelLayers': '赛璐珞中的图层',
    'clipOpenAsAttachRows': '附属行',
    'clipOpenAsInnerLayers': '内部图层',
    'commonOpen': '打开',
    'imOntoOpenCut': '当前镜头',
    'imOntoNumberedCut': '该编号的镜头',
    'imOntoCutNamedTemplate': '镜头 {name}',
    'imOntoLinkedCut': '链接镜头',
    'imOntoLinkedToTemplate': '与镜头 {name} 链接',
    'imRowsNotOnSheetLeave': '保留其他图层',
    'imRowsNotOnSheetHide': '隐藏其他图层',
    'imRowsNotOnSheetDelete': '删除其他图层',
    'imRowsNotOnSheetHoldPictures': '删除（有画面）',
    'imCelsOnNoFrameTemplate':
        '{name}：{row} 中没有相同编号的赛璐珞，未放到时间轴上，仅添加到图层 — {cels}',
    'imSheetSoundsLostTemplate':
        '{name}：摄影表中没有对应的台词，声音已移除 — {sounds}',
    'imSheetPicturesOffTemplate':
        '{name}：摄影表中没有对应赛璐珞的图画未放到时间轴上，仅保留在图层中 — {rows}',
    'brExportNotWrittenTemplate': '无法写入画笔文件：{error}',
    'brExportedOneTemplate': '已导出画笔“{name}”。',
    'brExportedManyTemplate': '已导出 {count} 个画笔。',
    'brExportFallbackName': '画笔',
    'brImportUnreadable': '无法将此文件读取为画笔文件。',
    'brImportPickFailedTemplate': '无法打开文件：{error}',
    'fontBroughtTemplate': '已将字体“{family}”导入此设备。',
    'fxPluginInstallTitle': '安装 FX 插件',
    'fxPluginInstall': '安装',
    'fxPluginInstallBodyTemplate': '要安装 {vendor} 的“{name}” {version} 吗？',
    'fxPluginReplacesTemplate': '它将替换此设备上的 {version} 版本。',
    'fxPluginUnreadWordsTemplate': '无法读取其说明中的以下指定：{words}',
    'fxPluginInstalledTemplate': '已安装 FX 插件“{name}”。',
    'fxPluginUnreadableTemplate': '“{file}”不是可读取的 FX 插件。',
    'fxPluginNeedsAnicelTemplate': 'FX 插件“{file}”需要 Anicel {version} 或更高版本。',
    'fxPluginUnopenedTemplate': '无法在此设备上将“{file}”作为 FX 插件打开：{why}',
    'fxPluginsOfDevice': '此设备的插件',
    'fxPluginDelete': '删除插件',
    'fxPluginsNotOnDeviceTemplate': '此设备上没有的插件：{names}',
    'unreadPartsTemplate': '此版本无法读取、以警告保留的内容：{parts}',
    'unreadTrackTemplate': '轨道“{name}”',
    'unreadLayerTemplate': '图层“{name}”',
    'unreadCellsTemplate': '图层“{name}”的格',
    'unreadEffectTemplate': '效果“{name}”',
    'unreadGuideTemplate': '参考线“{name}”',
    'brImportedOneTemplate': '已从“{file}”导入 1 个画笔。',
    'brImportedManyTemplate': '已从“{file}”导入 {count} 个画笔。',
    'brImportWarningsTemplate': '{summary}（{count} 项有警告）',
    'brTipUnreadable': '无法将该图像读取为笔尖。',
    'brTipNoShape': '该图像没有可用作笔尖的可见形状。',
    'brTipNotSaved': '无法保存该笔尖。',
    'brExpand': '展开',
    'trFlipHorizontal': '水平翻转',
    'trFlipVertical': '垂直翻转',
    'trPosition': '位置',
    'trScale': '缩放',
    'trScaleLink': '缩放联动',
    'trRotation': '旋转',
    'trAnchorPoint': '基准点',
    'trMeshColumns': '列数',
    'trMeshRows': '行数',
    'trMesh': '网格',
    'trFinish': '收尾',
    'commonReset': '重置',
    'viewFitToView': '适应窗口',
    'viewResetView': '重置缩放（100%）',
    'panelSettings': '设置',
    'viewRotateLeft': '视图向左旋转',
    'viewRotateRight': '视图向右旋转',
    'viewFlipHorizontal': '视图水平翻转',
    'viewFlipVertical': '视图垂直翻转',
    'viewStraighten': '摆正视图（0°）',
    'viewZoomDrag': '缩放（拖动）',
    'viewAngleDrag': '视图角度（拖动）',
    'valueTypeIn': '输入数值',
    'viewCanvasColor': '画布颜色',
    'viewPasteboardColor': '底板颜色',
    'pasteboardTitle': '底板',
    'pasteboardInUse': '使用',
    'pasteboardNotInUse': '不使用',
    'viewBackdropColor': '背景颜色',
    'colorUseCurrent': '使用当前颜色',
    'colorNone': '无',
    'colorPresent': '有',
    'tlSections': '区段',
    'tlAllDisplayedLayers': '所有显示的图层',
    'tlShowAll': '全部显示',
    'tlHideAll': '全部隐藏',
    'tlSoloKind': '按类型独奏',
    'tlSoloColor': '按颜色独奏',
    'tlSoloTake': '按镜次独奏',
    'tlSoloClips': '独奏剪贴图层',
    'tlSoloMattes': '独奏轨道遮罩图层',
    'tlSoloFxOnRows': '独奏已开 FX 的行',
    'tlSoloSheetOnRows': '独奏已上表的行',
    'tlApplyAllFx': '应用全部 FX',
    'tlBypassAllFx': '旁通全部 FX',
    'tlAllOnTimesheet': '全部放上摄影表',
    'tlAllOffTimesheet': '全部移出摄影表',
    'tlClearMarkFilter': '清除标记筛选',
    'tlClearTakeFilter': '清除镜次独奏',
    'tlClearAllClips': '释放所有剪贴',
    'tlClearAllMattes': '释放所有轨道遮罩',
    'tlColVisibility': '可见性列',
    'tlColLayerKind': '图层类型列',
    'tlColOnionSkin': '洋葱皮列',
    'tlColOpacity': '不透明度列',
    'tlColBlendMode': '混合模式列',
    'tlColFx': 'FX 列',
    'tlColMark': '标记列',
    'tlColTake': '镜次列',
    'tlColClip': '剪贴列',
    'tlColMatte': '轨道遮罩列',
    'tlColTimesheet': '摄影表列',
    'tlShowXSheet': '以摄影表显示',
    'tlShowTimeline': '以时间轴显示',
    'cameraViewOn': '摄影机视图（开）',
    'cameraViewOff': '摄影机视图',
    'tlOpenOnionPanel': '打开洋葱皮面板',
    'tlApplyOnionToDisplayed': '对显示的图层应用洋葱皮',
    'tlClearOnionOnDisplayed': '清除显示图层的洋葱皮',
    'tlOnionOnDisplayedToggle': '显示图层的洋葱皮(开/关)',
    'tlCollapseAllLayers': '折叠所有图层',
    'tlExpandAllLayers': '展开所有图层',
    'railLayerBlendMode': '图层混合模式',
    'railBlendModeUp': '上一个混合模式',
    'railBlendModeDown': '下一个混合模式',
    'railFolderBlendMode': '文件夹混合模式',
    'tlFxBasisTemplate': '{name}的应用对象',
    'tlRasterizeFxTemplate': '栅格化{name}',
    'railHideLayer': '隐藏图层',
    'railShowLayer': '显示图层',
    'railBypassLayerFx': '旁通图层 FX',
    'railApplyLayerFx': '应用图层 FX',
    'railBypassMixedLayerFx': '旁通全部图层 FX（部分已关闭）',
    'railBypassTrackFx': '旁通轨道 FX',
    'railApplyTrackFx': '应用轨道 FX',
    'railRemoveFromTimesheet': '移出摄影表',
    'railAddToTimesheet': '放上摄影表',
    'railCollapseLanes': '折叠轨道',
    'railExpandLanes': '展开轨道',
    'railShowRowBig': '放大显示该行',
    'railShowRowSmall': '恢复该行大小',
    'railOnionSkinOn': '洋葱皮（开）',
    'railOnionSkin': '洋葱皮',
    'railLaneGraphOn': '图表（开）',
    'railLaneGraph': '图表',
    'railLanePinOn': '已固定到所有图表',
    'railLanePin': '固定到所有图表',
    'laneGraphValue': '值',
    'laneGraphSpeed': '速度',
    'laneGraphEnlarge': '放大',
    'laneGraphEnlargeOn': '放大（开）',
    'laneGraphPen': '钢笔',
    'laneGraphPenOn': '钢笔（开）',
    'laneGraphTransformBox': '变换框',
    'laneGraphTransformBoxOn': '变换框（开）',
    'laneGraphSnap': '吸附',
    'laneGraphSnapOn': '吸附（开）',
    'railClipOn': '用下一图层剪贴（开）',
    'railClip': '用下一图层剪贴',
    'railMatte': '轨道遮罩',
    'railMatteByLuminance': '按亮度抠像',
    'railMatteByAlpha': '按 Alpha 抠像',
    'railMatteInverted': '反转',
    'tlLayerMark': '图层标记',
    'tlRepeat': '重复',
    'tlNumberSpeed': '速度',
    'tlNumberStrength': '强度',
    'tlNumberLayers': '层数',
    'tlNumberShare': '比例',
    'tlNumberTime': '时间',
    'tlNumberKeys': '关键帧数',
    'tlNumberMore': '偏移',
    'tlNumberPlain': '数值',
    'tlNumberFrom': '起点',
    'tlNumberTo': '终点',
    'tlNumberFirst': '起始值',
    'tlNumberLast': '结束值',
    'tlNumberLeast': '最小值',
    'tlNumberMost': '最大值',
    'tlMotionPingPong': '往返',
    'tlMotionContinue': '继续',
    'tlMotionWiggle': '抖动',
    'tlMotionFollow': '跟随…',
    'tlMotionShowExpression': '显示表达式',
    'tlExpression': '表达式',
    'tlFaultEmpty': '没有写任何内容。',
    'tlFaultTooLong': '太长。',
    'tlFaultTooDeep': '括号嵌套过深。',
    'tlFaultOutOfPlaceTemplate': '“{said}”不能放在这里。',
    'tlFaultEndsShort': '结尾缺少内容。',
    'tlFaultNotClosedTemplate': '“{said}”没有闭合。',
    'tlFaultUnknownNameTemplate': '没有“{said}”这个名称。',
    'tlFaultNameTakenTemplate': '“{said}”已被使用。',
    'tlFaultWrongCountTemplate': '“{said}”的参数个数不对。',
    'tlFaultUnknownRowTemplate': '没有“{said}”这一行。',
    'tlFaultCircleTemplate': '互相跟随：{said}',
    'tlRepeatSelection': '重复所选',
    'tlNoLayers': '没有图层',
    'rasterizeLeftReferences': '部分图层仍保留为参照。',
    'tlLegendLayer': '图层',
    'tlAllDisplayedOpacity': '所有显示图层的不透明度',
    'tlLinkedWith': '链接到',
    'tlLayerReference': '引用',
    'tlReferenceSourceShort': '超出素材{n}帧',
    'tlSelectedLayers': '所选图层',
    'tlReferenceSwap': '替换参照对象',
    'tlAudioGroup': '音频',
    'tlSoundVolume': '音量',
    'tlNameTagGroup': '名字条',
    'tlBurnInGroup': '时码烧录',
    'tlReferenceGroup': '参照',
    'tlTransformGroup': '变换',
    'tlLaneScale': '缩放',
    'tlLaneRotation': '旋转',
    'tlLanePosition': '位置',
    'tlLanePositionX': 'X 位置',
    'tlLanePositionY': 'Y 位置',
    'tlLaneTellApart': '单独尺寸',
    'tlLaneOpacity': '不透明度',
    'tlLaneAnchorPoint': '锚点',
    'tlBypassLaneTemplate': '旁通{name}',
    'tlApplyLaneTemplate': '应用{name}',
    'tlRunEdgeNone': '无',
    'tlRunEdgeHold': '保持',
    'tlSelectedFrameRange': '选中的帧范围',
    'tlSelectedLaneRange': '选中的轨道范围',
    'tlSelectedCell': '选中的单元格',
    'tlSelectedPanelRange': '选中的分镜范围',
    'semLayer': '图层',
    'semSelectedLayer': '选中的图层',
    'semTrack': '轨道',
    'semSelectedTrack': '选中的轨道',
    'sbVideoTrack': '视频轨道',
    'tlKindAnimation': '动画',
    'tlKindStoryboard': '分镜',
    'tlKindImage': '图像',
    'tlKindAdjustment': '调整图层',
    'tlKindUnread': '无法读取的类型',
    'unreadRowsMakeNoCopy': '含有此版本无法读取的图层的镜头，只能在新版本中链接、复制或创建副本。',
    'tlKindFolder': '文件夹',
    'innerLayerNumberedTemplate': '图层 {n}',
    'innerLayerAdd': '添加内部图层',
    'innerLayerDelete': '删除内部图层',
    'innerLayerMergeDown': '与下方内部图层合并',
    'innerLayerIntoFolder': '放入文件夹',
    'innerFolderDissolve': '解散文件夹',
    'tlKindSe': 'SE',
    'tlKindTransition': 'Transition',
    'tlKindCamera': 'Camera',
    'tlKindSemanticTemplate': '{kind}图层',
    'seNameTagShowLineLabel': '显示台词',
    'seNameTagLineInkLabel': '台词颜色',
    'seNameTagTrackingLabel': '字距',
    'seNameTagSizeLabel': '大小',
    'seNameTagNameInkLabel': '名字颜色',
    'burnInInkLabel': '文字颜色',
    'seNameTagBoxColorLabel': '底框颜色',
    'seNameTagBoldLabel': '加粗',
    'seNameTagItalicLabel': '倾斜',
    'seNameTagUnderlineLabel': '下划线',
    'seNameTagStrikethroughLabel': '删除线',
    'seNameTagPreviewName': '名字',
    'seNameTagPreviewLine': '台词',
    // 🚨A TRADE TERM, not a general word (user 2026-08-12: 「현장용어만
    // 원어/영어로 두기로 하자」). ja/ko already transliterate it rather than
    // translate it — ディレクション / 디렉션 — so zh standing alone with 指示
    // was the odd one out, not the rule.
    'tlKindInstruction': 'Direction',
    'tlNoriShiro': '留白',
    'shortcutAction.layer-attach-free-above': '在上方添加自由附属图层',
    'shortcutAction.layer-attach-free-below': '在下方添加自由附属图层',
    'shortcutAction.layer-attach-synced-above': '在上方添加同步附属图层',
    'shortcutAction.layer-attach-synced-below': '在下方添加同步附属图层',
    'tlLayerCommands': '图层命令',
    'tlFrameCommands': '帧命令',
    'tlCut': '镜头',
    'tlLayer': '图层',
    'tlFrame': '帧',
    'tlEdit': '编辑',
    'tlEditCommands': '编辑命令',
    'tlKey': '关键帧',
    'shortcutAction.frame-select-row-span': '选择整行',
    'linkWindowUnlink': '取消链接',
    'linkWindowUnlinkLinkedCut': '链接镜头的图层只能随镜头一起取消链接',
    'syncedWith': '同步到',
    'linkWindowUnsync': '取消同步',
    'tlResetGroup': '重置（保留关键帧）',
    'tlEffects': '效果',
    'tlEffectPresets': '预设',
    'tlEffectsOfSound': '音频',
    'tlEffectsOfPicture': '视频',
    'motionPresetsTitle': '动态预设',
    'tlMotionPresetsOpen': '动态预设…',
    'motionPresetAdd': '用当前动态添加预设',
    'motionPresetBroughtTemplate': '已添加动态预设“{name}”。',
    'presetKindMotion': '动态',
    'fxPresetsTitle': '效果预设',
    'fxPresetAdd': '用所选效果添加预设',
    'clipboardHoldsNoCopy':
        '剪贴板中的文字没有可粘贴的内容。'
        '如果是从 Anicel 复制的，请完整复制到最后的括号。',
    'projectHasNoEffectsTemplate': '{name}：没有带效果的图层。',
    'keptPresetNameEmpty': '预设名称不能为空。',
    'keptPresetRename': '重命名预设',
    'keptPresetExport': '导出…',
    'keptPresetImport': '从文件导入…',
    'keptPresetDelete': '删除预设',
    'keptPresetDeleteTemplate': '要删除预设“{name}”吗？',
    'fxPresetBroughtTemplate': '已添加效果预设“{name}”。',
    'presetKindPalette': '调色板',
    'presetKindShortcuts': '快捷键',
    'presetKindSheetForm': '公司用纸',
    'presetKindFx': '效果',
    'labelWordsTitle': '颜色标签设置',
    'labelWordsLanguage': '语言',
    'labelWordsStages': '工序',
    'labelWordsCorrections': '修改',
    'labelWordsShortForm': '缩写',
    'labelWordsResetAll': '全部重置',
    'labelWordsBrought': '已导入颜色标签设置。',
    'labelWordsSuffixLettersOnly': '后缀使用字母 a–z，多个之间用逗号分隔。',
    'labelWordsSuffixTaken': '另一个修改已使用此后缀。',
    'presetsUnreadTemplate':
        '{name}：其中有此版本的 Anicel 无法读取的预设。',
    'tlAddEffectTemplate': '添加{name}',
    'tlDropIntoFolderTemplate': '移入 {name}',
    'tlDropOutOfFolder': '移出文件夹',
    'tlDropAttachSyncedTemplate': '附属到 {name}（同步）',
    'tlDropAttachFreeTemplate': '附属到 {name}（自由）',
    'tlAttachSynced': '同步附属',
    'tlAttachFree': '自由附属',
    'tlDropDetachAttach': '解除附属',
    'shortcutAction.layer-rename': '重命名图层',
    'shortcutAction.layer-detach': '解除附属',
    'tlAttachDropsFxRows': '将失去 fx 的图层',
    'tlAttachDropsFxTitle': '附属后将失去 fx',
    'tlMergeChangesTitle': '合并后外观可能会改变',
    'tlMergeChangesBody': '合并后的图层叠在下方图层上时可能看起来不同。',
    'tlMergeChanges': '会改变的内容',
    'tlMergeChangeBlend': '含有非正常的混合模式 — 合并后的图层为正常',
    'tlMergeChangeClip': '选中的图层与未选中的图层之间有剪贴关系',
    'tlMergeChangeReadBy': '未选中的图层把选中的图层用作遮罩或模糊图',
    'tlMergeChangeFolder': '合并后图层所在文件夹的效果也会作用于来自文件夹外的图层',
    'tlMergeChangeRiderOver': '附属图层会盖住其他画面',
    'tlMergeChangeRiderUnder': '附属图层会被压到其他画面下面',
    'tlMergeChangeWall': '超出底板的部分会被裁掉',
    'tlFxBakeRowsFreedTemplate': '栅格化后，{names} 在分镜的一格中显示了不止一幅画面，已从同步改为自由（自身时间）。',
    'tlAttachDropsFxBody': '附属图层不保留自身的 fx。继续将丢弃现有的 fx。要继续吗？',
    'tlPush': '推出（空出帧）',
    'tlPull': '拉回（收拢帧）',
    'blockFrameLinesLabel': '块内帧线',
    'brDualBlend': '双重混合',
    'brTextureBrightness': '亮度',
    'brTextureContrast': '对比度',
    'brTextureInvert': '浓度反转',
    'drawingCursorLabel': '光标',
    'drawingCursorBrush': '画笔',
    'drawingCursorPen': '钢笔',
    'drawingCursorCrosshair': '十字',
    'cursorHandLabel': '光标方向',
    'cursorHandRight': '右手',
    'cursorHandLeft': '左手',
    'cameraLookLabel': '摄影机品质',
    'cameraLookSmooth': '最佳',
    'canvasScrollbarsLabel': '画布滚动条',
    'cameraLookFitted': '草图',
    'mediaRelinkScanning': '正在读取该文件夹…',
    'openProgressRunning': '正在打开…',
    'openWaitingCloudTemplate': '正在从云端下载 · {sec} 秒',
    'openWaitingReadingTemplate': '正在读取文件 · {sec} 秒',
    'prefsDisplay': '显示',
    'uiScaleLabel': '界面大小',
    'colorModeLabel': '外观',
    'colorModeDark': '深色',
    'colorModeLight': '浅色',
    'stripGroundLabel': '工具条背景',
    'unnamedMarkLabel': '无名块的标记',
    'tlLayerMarkNone': '无标记',
    'tlLayerMarkSource': '素材',
    'tlLayerTake': '镜次',
    'tlLayerTakeNumber': '镜次 {n}',
    'layerProcess.paper': '用纸',
    'layerProcess.conte': '分镜',
    'layerProcess.art': '美术',
    'layerProcess.layout': '设计稿',
    'layerProcess.rough-key': '粗原画',
    'layerProcess.key': '原画',
    'layerProcess.inbetween': '中割',
    'layerProcess.finish': '上色',
    'layerProcessAbbrev.paper': '用纸',
    'layerProcessAbbrev.conte': '分镜',
    'layerProcessAbbrev.art': '美术',
    'layerProcessAbbrev.layout': 'LO',
    'layerProcessAbbrev.rough-key': '粗原',
    'layerProcessAbbrev.key': '原画',
    'layerProcessAbbrev.inbetween': '中割',
    'layerProcessAbbrev.finish': '上色',
    'layerRevise.direction': '演出',
    'layerRevise.animation-director': '作画监督',
    'layerRevise.chief-animation-director': '总作画监督',
    'layerRevise.director': '导演',
    'layerRevise.chief-director': '总导演',
    'layerRevise.action-animation-director': '动作作画监督',
    'layerRevise.inbetween-check': '中割检查',
    'layerRevise.cell-check': '赛璐珞检查',
    'layerReviseAbbrev.direction': '演出',
    'layerReviseAbbrev.animation-director': '作监',
    'layerReviseAbbrev.chief-animation-director': '总作监',
    'layerReviseAbbrev.director': '导演',
    'layerReviseAbbrev.chief-director': '总导演',
    'layerReviseAbbrev.action-animation-director': '动作',
    'layerReviseAbbrev.inbetween-check': '中检',
    'layerReviseAbbrev.cell-check': '赛检',
    'cnHeadCut': '镜头',
    'cnHeadPicture': '画面',
    'cnHeadAction': '内容',
    'cnHeadDialogue': '台词',
    'cnHeadSeconds': '秒',
    'cnCoverCuts': '个镜头',
    'cnCoverArtist': '分镜',
    'cnLinkedCuts': '链接',
    'cnCutHead': '镜头开头',
    'cnCutTail': '镜头结尾',
    'cnWholeCut': '全长',
    'cnOlLength': '含 O.L 时长',
    'sheetPrintEpisode': '话数',
    'sheetPrintTitle': '标题',
    'sheetPrintScene': '场景',
    'sheetPrintCut': '镜头',
    'sheetPrintDuration': '时间',
    'sheetPrintName': '原画',
    'sheetPrintPage': '摄影表',
    'sheetPrintRepeat': '重复',
    'sheetPrintHold': '停格',
    'tlSetCommasN': '设为 N 格',
    'tlSetCommaTemplate': '设为 {n} 格',
    'tlProjectAudioRate': '项目音频采样率',
    'tlShowSeRows': '显示 SE 行',
    'tlShowCameraRows': '显示摄影机行',
    'tlPinSeRows': '固定 SE 行',
    'tlShowConteWordsRows': '显示内容行',
    'tlPinCameraRows': '固定摄影机行',
    'setLengthAction': '设置曝光长度',
    'markEveryField': '间隔',
    'frameCountEntryFrames': '帧数',
    'frameCountEntrySecondsPlusFrames': '秒+帧',
    'frameRulerPages': '页',
    'projectFpsTitle': '项目帧率',
    'projectFpsField': '每秒帧数',
    'projectFpsRecommended': '推荐',
    'autoNameStartField': '起始编号',
  };

  static const _zhHantValues = <String, String>{
    'launchStageEngine': '啟動引擎',
    'launchStagePlugins': '註冊外掛程式',
    'launchStageApp': '準備應用程式',
    'launchStageFirstFrame': '繪製首個畫面',
    'launchProgressRunning': '正在準備…',
    'launchNoticeTitle': '本版本說明',
    'launchNoticeDontShowAgain': '不再顯示',
    'launchNoticeSeePictures': '看圖了解',
    'pageNotOpenedTemplate': '無法開啟瀏覽器。網頁位址：\n{address}',
    'usageStatsSend': '傳送使用統計',
    'usageStatsHelp':
        '開啟後，會在開啟應用程式時、使用期間每 55 分鐘一次以及離開應用程式時，匿名傳送「正在使用」，並附帶作業系統及其版本、裝置型號、應用程式版本號和應用程式語言。每天一次還會傳送裝置語言、最近 28 天內使用天數的區間（首次 / 1–2 天 / 3 天以上）以及四項設定（介面大小、強調色、自動儲存、游標）。不會傳送畫作、專案、檔名、名稱、您給裝置起的名字等任何能識別您的資訊。關閉後也會刪除本裝置上儲存的記錄。',
    'usageStatsTitle': '使用統計',
    'usageStatsAsk': '要傳送使用統計嗎？開啟後將有助於 Anicel 的開發。',
    'usageStatsChangeLater': '可隨時在偏好設定 ▸ 系統中變更。',
    'usageStatsDontSend': '不傳送',
    'usageStatsDoSend': '傳送',
    'firstRunTitle': '初始設定',
    'firstRunChangeLater': '可隨時在偏好設定中變更。',
    'firstRunStart': '開始',
    'firstRunPenHeading': '筆',
    'firstRunTabletStandard': '標準',
    'firstRunPaperGoes': '關閉視窗後，所畫的內容會消失。',
    'programLanguageLabel': '介面語言',
    'notationLanguageLabel': '標註語言',
    'programLanguageHelp': '選單、面板與標籤的語言。',
    'notationLanguageHelp': '列印在攝影表等提交物上的語言。',
    'noCutSelected': '未選擇鏡頭',
    'noticeNoFrameHere': '此處沒有影格',
    'noticeNothingToCut': '沒有可剪下的內容',
    'noticeNoConteLayer': '該鏡頭沒有分鏡圖層',
    'noticeNoSeLayer':
        '該軌道沒有顯示在攝影表上的SE圖層',
    'noticeLayerNotDrawable': '該圖層不可繪製',
    'noticeLayerHidden': '該圖層已隱藏',
    'noticeEditAttachOwner': '請編輯父圖層',
    'noticeAttachNotSynced': '區塊與基準圖層不同，無法改為同步',
    'noticePasteLeftOutOne': '{n} 項沒有可放的位置，未貼上',
    'noticePasteLeftOut': '{n} 項沒有可放的位置，未貼上',
    'commonCancel': '取消',
    'commonApply': '套用',
    'commonRefresh': '重新整理',
    'commonClose': '關閉',
    'commonAffectedFiles': '相關檔案',
    'commonYes': '是',
    'commonNo': '否',
    'leftSaveTitle': '未儲存的專案',
    'leftSaveAskTemplate': '儲存 {name} 時應用程式已關閉。要開啟嗎？',
    'commonNotice': '提示',
    'tlSharedColourEdit': '顏色編輯',
    'tlLayerColorKeepAsDefault': '儲存為預設顏色',
    'layerColorPresetsTitle': '圖層顏色預設集',
    'layerColorPresetAdd': '以目前顏色新增預設集',
    'layerColorPresetBroughtTemplate': '已新增圖層顏色預設集「{name}」。',
    'exportNoCuts': '此專案暫無可匯出的鏡頭。',
    'exportQueueEmpty': '佇列中沒有工作',
    'exportPresetsEmpty': '沒有預設集',
    'audioOffsetTitle': 'A/V 偏移',
    'audioOffsetHelp':
        '微調畫面相對於聲音的顯示時機。可測量的延遲會自動校正，此設定用於消除剩餘的部分 — 無線耳機通常慢 150~300 毫秒，而且不會回報。正值讓畫面較晚顯示（常見的情況是聲音較晚到）。',
    'audioOffsetLabel': '偏移',
    'audioUnitFrames': '影格',
    'audioDevicesTitle': '裝置',
    'audioDevicesHelp': '播放使用的喇叭與錄音使用的麥克風。變更自下次播放起生效；已拔出的裝置將備用到系統預設。',
    'audioOutputLabel': '輸出',
    'audioInputLabel': '輸入',
    'audioSystemDefault': '系統預設',
    'audioDeviceDefaultSuffix': '（預設）',
    'audioDeviceMissingSuffix': '（未連接）',
    'audioSyncInspectorTitle': '同步檢查器',
    'recordVoiceTooltip': '在播放頭位置錄製語音',
    'recordVoiceStopTooltip': '停止錄音（放置素材）',
    'recordMicOpenFailed': '無法開啟麥克風 — 請檢查偏好設定▸音訊以及系統麥克風權限。',
    'recordMicPermissionDenied': '麥克風存取權限已關閉 — 請在設定中允許 Anicel 使用麥克風。',
    'recordMicNotAllowed': '未允許使用麥克風 — 請在偏好設定▸音訊中開啟「允許麥克風」。',
    'recordMicStandIn': '所選麥克風未連接 — 已使用系統預設麥克風錄製。',
    'recordMicGone': '麥克風已斷開 — 錄音到此為止。',
    'recordTakeClipped': '錄音發生削波 — 區塊上的紅角即為標記。',
    'recordClipMarkerTooltip': '該錄音已削波（位準過高）',
    'tlTransitionCrossingWarning': '超出鏡頭邊界 — 未套用',
    'tlTransitionCutOl': '鏡頭 O.L',
    'audioMicGainLabel': '麥克風增益（dB）',
    'audioInputChannelLabel': '輸入聲道',
    'audioInputChannelDevice': '依裝置',
    'audioInputChannelMonoMix': '單聲道混合',
    'audioInputChannelLeft': '僅左聲道',
    'audioInputChannelRight': '僅右聲道',
    'audioClippingNoticeLabel': '削波警告（提示＋區塊標記）',
    'audioDenoiseLabel': '降噪（僅人聲 — 錄擬音時請關閉）',
    'audioInputMeterLabel': '輸入位準',
    'audioMicrophoneAllowedLabel': '允許麥克風',
    'audioTestSoundLabel': '測試聲音',
    'audioCountInLabel': '倒數（秒）',
    'audioCueBeepsLabel': '提示音（ADR三響）',
    'audioStreamerLabel': '光帶（切入掃過）',
    'recordNothingRecording': '目前沒有在錄音。',
    'recordTakeEmpty': '錄音是空的 — 沒有可放置的內容。',
    'recordPlacementFailed': '錄音未能放置。',
    'recordKeptInPool': '錄音未能放置，已保留在媒體面板中。',
    'recordDroppedFramesTemplate': '已錄音，但遺失了 {count} 影格（機器未能跟上）— 請檢查這條錄音。',
    'audioGainLabel': '增益',
    'audioPanLabel': '左右平衡',
    'audioMute': '靜音',
    'fpsAudioTitleTemplate': '{from} → {to}：聲音怎麼辦？',
    'fpsAudioBody':
        '這兩個影格速率的實際速度相差 0.1%，而聲音存在於真實時間中 — 無法同時保持影格精確與時間精確。\n\n• 保持音訊時間：聲音保持真實秒數；影格位置會漂移 0.1%（約每 42 秒差一格）。\n\n• 拉伸音訊 0.1%：依精確的 pulldown 比例重新取樣（聽不出的音高變化 — 電視電影的標準做法），每個聲音保持其精確的影格範圍。',
    'fpsAudioKeep': '保持音訊時間',
    'fpsAudioPull': '拉伸音訊 0.1%',
    'feedbackTextOnly': '僅文字',
    'feedbackWithFiles': '附截圖 / 影片（需登入 Google）',
    'selectionClosePolygon': '閉合形狀',
    'selectionInvert': '反向選取到畫布之外',
    'selectionInvertInCanvas': '在畫布內反向選取',
    'toolSelectionMode': '模式',
    'commonSave': '儲存',
    'commonOk': '確定',
    'commonDelete': '刪除',
    'commonAdd': '新增',
    'commonRename': '重新命名',
    'commonLink': '連結',
    'commonPreview': '預覽',
    'windowTitleTemplate': '{action}（{target}）',
    'editNameAction': '編輯名稱',
    'editConteWordsAction': '編輯內容',
    'renameLayerEmpty': '圖層名稱不能為空。',
    'renameCutEmpty': '鏡頭名稱不能為空。',
    'renameGuideTitle': '重新命名參考線',
    'renameGuideField': '參考線名稱',
    'renameGuideEmpty': '參考線名稱不能為空。',
    'deleteLayerTitle': '刪除圖層',
    'deleteLayersMessage': '要刪除下列圖層嗎？',
    'deleteLayersHeading': '要刪除的圖層',
    'deleteEffectsHeading': '要刪除的效果',
    'frameNameConflictTitle': '影格名稱已存在',
    'frameNameConflictBody':
        '清單中的影格將使用同一圖層中另一影格已在使用的名稱。是否連結到使用該名稱的影格？連結後相同名稱共用同一張原畫，清單中各影格的原畫將被捨棄。',
    'linkedPasteConflictBody':
        '清單中的影格已在使用要貼上的影格所帶的名稱。是否將貼上的區塊連結到這些影格？連結後相同名稱共用同一張原畫：貼上的區塊顯示清單中的影格，複製來的原畫不會帶入。',
    'frameNameConflictListHeading': '要連結的影格',
    'keyNameConflictTitle': '關鍵影格名稱已存在',
    'keyNameConflictBody':
        '同一項目的另一個關鍵影格已在使用此名稱。是否連結到該關鍵影格？連結後同名的關鍵影格共用一個值：這些關鍵影格改用該值，原來的值將被捨棄。',
    'keyNameConflictListHeading': '關鍵影格所在的列',
    'rulerMarkerNewTitle': '新增標記',
    'rulerMarkerEditTitle': '編輯標記',
    'rulerMarkerTextLabel': '文字',
    'rulerMarkerColorLabel': '顏色',
    'rulerMarkerLengthLabel': '長度',
    'rulerMarkerColorYellow': '黃',
    'rulerMarkerColorOrange': '橙',
    'rulerMarkerColorPink': '粉',
    'rulerMarkerColorSky': '天藍',
    'rulerMarkerColorViolet': '紫',
    'rulerMarkerColorWhite': '白',
    'seInstanceNewTitle': '新增 SE',
    'seInstanceEditTitle': '編輯 SE',
    'seNameLabel': '名稱（說話者 — 留空則隱藏名條）',
    'seTypeLabel': '類型',
    'seDialogueLabel': '台詞（原文）',
    'seReadingLabel': '台詞（攝影表顯示用）',
    'seReadingOld': '寫下讀音後台詞已變更',
    'seReadingToDraft': '恢復為草稿',
    'seLinesReadInProject': 'SE區塊：台詞（攝影表顯示用）',
    'seLineStartLabel': '開始（從分鏡格開頭）',
    'seLineLengthLabel': '長度',
    'seDialogueOffsetLabel': '台詞偏移',
    'seKomaPerGlyphLabel': '每字影格數',
    'seLinkedAudioLabel': '已連結音訊',
    'seLinkedAudioNone': '無',
    'seAudioOffsetLabel': '偏移',
    'seUnlinkAudio': '解除連結',
    'keySideIncoming': '進入',
    'keySideOutgoing': '離開',
    'keySideKind.linear': '線性',
    'keySideKind.ease': '緩動',
    'keySideKind.fast': '快速',
    'keySideKind.auto': '平滑',
    'keySideKind.hold': '保持',
    'keyEaseInfluence': '影響',
    'keyPath': '路徑',
    'keyPathKind.linear': '線性',
    'keyPathKind.bezier': '貝茲曲線',
    'keyPathKind.continuousBezier': '連續貝茲曲線',
    'keyPathKind.autoBezier': '自動貝茲曲線',
    'fxBasis.frame': '影格',
    'fxBasis.block': '區塊',
    'keyRoving': '浮動',
    'keySideIncomingHelp':
        '值進入此關鍵影格的方式。線性：勻速 · 緩動：減速進入 · 快速：加速進入 · 平滑：依前後關鍵影格接續速度。影響：變化佔區間的多少。',
    'keySideOutgoingHelp':
        '值離開此關鍵影格的方式。線性：勻速 · 緩動：緩慢出發 · 快速：迅速出發 · 平滑：依前後關鍵影格接續速度 · 保持：值保持到下一個關鍵影格。影響：變化佔區間的多少。',
    'keyPathHelp':
        '位置經過此關鍵影格的路徑形狀。線性：在關鍵影格處轉折 · 貝茲曲線：前後控制桿各自的方向 · 連續貝茲曲線：兩個控制桿連成一條直線 · 自動貝茲曲線：依前後關鍵影格平滑彎曲。',
    'keyRovingHelp':
        '關鍵影格保留其在路徑上的位置，交出時間：在前後保有時間的關鍵影格之間，自動移到速度均勻的影格（After Effects 的 Rove Across Time）。第一個和最後一個關鍵影格不會浮動。',
    'cameraPath': '攝影機路徑',
    'cameraPathOff': '關',
    'cameraPathSpace': '空間',
    'cameraPathSpaceTime': '空間＋時間',
    'cameraPathAllKeys': '全部關鍵影格',
    'cameraPathAroundPlayhead': '播放頭附近',
    'cameraPathTickEvery': '點間隔',
    'cameraPathAround': '前後',
    'fxSettings': 'Fx 設定',
    'motionPath': '移動路徑',
    'convertLinkedCutTitle': '轉換為連結鏡頭',
    'convertLinkedCutBodyTemplate': '將「{cut}」（原本）與另一個鏡頭連結。同名圖層會合併為一張共用畫面。',
    'convertLinkedCutTargetLabel': '連結的鏡頭',
    'convertLinkedCutLinksHeading': '連結的圖層',
    'convertLinkedCutReplacedTemplate': '「{cut}」中的以下原畫將被原本的取代（以原本為準）。',
    'convertLinkedCutReplacedHeading': '被取代的原畫',
    'convertLinkedCutSettingsHeading': '被取代的圖層設定',
    'convertLinkedCutKeysHeading': '被取代的關鍵影格',
    'convertLinkedCutJoiningTemplate': '{count} 張原畫加入共用集合。',
    'convertLinkedCutTargetGainsHeadingTemplate': '新增到「{cut}」的圖層',
    'convertLinkedCutOriginGainsHeading': '新增到本鏡頭的圖層',
    'convertLinkedCutNothing': '沒有可連結的內容 — 兩個鏡頭已完全連結，或沒有可共用的繪製圖層。',
    'convertLinkedCutUndoNote': '復原會還原這次轉換涉及的所有鏡頭。',
    'convertLinkedCutResizeFirst':
        '兩個鏡頭的畫布尺寸不同。共用鏡頭共享同一張畫，因此以原鏡頭的尺寸為準 — 建議先統一尺寸再進行變更。',
    'guideKindSymmetry': '對稱',
    'guideKindPerspective': '透視',
    'guideDelete': '刪除參考線',
    'guideShow': '在畫布上顯示',
    'guideActsOn': '正在作用於筆畫',
    'guideActsOff': '未作用',
    'guideLibraryEmpty': '此鏡頭還沒有參考線',
    'noGuideSelected': '未選擇參考線',
    'guideLineCount': '份數',
    'guideMirrorMode': '軸對稱',
    'guideMirrorModeOn': '副本左右翻轉（真正的鏡像）。',
    'guideMirrorModeOff': '副本只是旋轉 — 不會翻轉。',
    'guideEyeLevelShow': '顯示視平線',
    'guideEyeLevel': '視平線',
    'guideVisibleLabel': '顯示',
    'guideColor': '顏色',
    'guideConstrainToEyeLevel': '將消失點固定在視平線上',
    'guideConstrainToEyeLevelNote': '對下一次拖曳生效；不會移動已放置的。',
    'guideVanishingPoint': '消失點',
    'guideVanishingPointAtInfinity': '平行（無窮遠）',
    'guideAddVanishingPoint': '新增消失點',
    'guideDeleteVanishingPoint': '刪除消失點',
    'guideParallel': '平行',
    'guideParallelAngle': '角度',
    'guideLineDensity': '線條密度',
    'guideRasterize': '點陣化',
    'referenceStrokeRasterizeAsk': '該圖層處於參照狀態。要點陣化嗎？',
    'closeProjectTitle': '關閉專案？',
    'shortcutAction.file-new': '新增專案',
    'untitledProjectTab': '未命名 {n}',
    'fileOpenInAnotherTab': '該檔案已在另一個分頁中開啟。',
    'openNewerFormat': '此專案由更新版本的 Anicel 儲存，無法開啟。',
    'openOlderFormatTemplate':
        '此專案為格式 {saved}，無法開啟（此 Anicel 從格式 {oldest} 起才能開啟）。',
    'openedNewerFormat':
        '此專案由較新版本的 Anicel 儲存。此版本不認得的部分可能不會顯示。為保護原檔案，儲存時會詢問新的位置（此處未顯示的部分不會儲存到那裡）。',
    'closeProjectBody': '關閉前要儲存變更嗎？',
    'closeProjectVanishedBody':
        '此專案的檔案已經不在。現在關閉會一併失去只存在於該檔案中的畫稿。選擇「儲存」會將目前仍開啟的內容重新寫回原位置。',
    'commonDontSave': '不儲存',
    'commonSaveAs': '另存新檔',
    'saveAsTitle': '另存新檔',
    'saveProgressRunning': '正在儲存…',
    'savePrepareRunning': '正在準備…',
    'saveStepKeepingLeftBehind': '正在暫存移除的媒體…',
    'saveStepPressing': '正在壓縮變更的賽璐珞…',
    'saveStepProject': '正在寫入專案…',
    'saveStepCels': '正在寫入賽璐珞…',
    'saveStepChecking': '正在驗證要內嵌的檔案…',
    'saveStepMedia': '正在寫入媒體…',
    'saveStepConforms': '正在寫入為播放轉換的音訊…',
    'saveStepFonts': '正在寫入字型…',
    'saveStepCompacting': '正在填補檔案中的空隙…',
    'saveStepHandingBack': '正在將檔案交還給原本的文件…',
    'resizeProgressRunning': '正在調整尺寸…',
    'bakeProgressRunning': '正在點陣化…',
    'pasteProgressRunning': '貼上中…',
    'duplicateProgressRunning': '複製中…',
    'workProgressRunning': '正在處理…',
    'pictureTradeTitle': '交換畫稿',
    'neverSavedOnTheCanvas': '尚未儲存過',
    'unsavedAutosaveTitle': '儲存您的專案',
    'unsavedAutosaveBody': '此專案從未儲存過，自動儲存沒有可寫入的位置。選擇檔案後，自動儲存就會開始守護它。',
    'commonNotNow': '暫不',
    'topStripProject': '專案',
    'topStripSettings': '設定',
    'menuPlay': '播放',
    'menuPause': '暫停',
    'shortcutAction.file-open': '開啟檔案',
    'shortcutAction.file-open-folder': '開啟資料夾',
    'shortcutAction.file-open-photos': '從照片圖庫開啟',
    'shortcutAction.file-open-camera': '用相機拍攝並開啟',
    'shortcutAction.file-open-clipboard': '從剪貼簿開啟',
    'shortcutAction.file-export': '匯出',
    'shortcutAction.edit-keyboard-shortcuts': '鍵盤快速鍵',
    'shortcutAction.edit-preferences': '偏好設定',
    'shortcutAction.work-settings': '作品設定',
    'menuAction.file-save-as': '專案(.anicel)',
    'menuAction.file-open': '檔案',
    'menuAction.file-open-photos': '照片圖庫',
    'menuAction.file-open-camera': '相機',
    'menuAction.file-open-clipboard': '剪貼簿',
    'menuAction.project-settings': '專案設定',
    'shortcutAction.cut-create-linked': '建立連結鏡頭',
    'shortcutAction.cut-convert-linked': '轉換為連結鏡頭',
    'shortcutAction.cut-split-into-one-project': '將鏡頭分離為新專案（全部鏡頭一個專案）',
    'shortcutAction.cut-split-each-into-a-project': '將鏡頭分離為新專案（每個鏡頭一個專案）',
    'shortcutAction.cut-canvas-size': '畫布尺寸',
    'menuAction.window-panels': '面板',
    'shortcutAction.window-tool-rail-right': '工具列在右側',
    'shortcutAction.window-region-on-top': '時間軸區域置頂',
    'shortcutAction.window-brush-bar': '筆刷列',
    'shortcutAction.window-rail-tools-only': '工具列只放工具',
    'shortcutAction.window-full-screen': '全螢幕',
    'shortcutAction.window-region-fold': '折疊 / 展開時間軸區域',
    'shortcutAction.window-reset-layout': '重設工作區配置',
    'menuAction.edit-debug': '偵錯',
    'shortcutAction.edit-debug-window': '偵錯視窗',
    'shortcutAction.help-about': '關於 Anicel',
    'shortcutAction.help-send-feedback': '傳送意見回饋',
    'fileOpenTitle': '開啟專案',
    'fileStorageOffNotice': '儲存空間存取權限已關閉 — 應用程式資料夾之外的檔案需要「所有檔案」權限。',
    'fileOpenSettings': '開啟設定',
    'folderNoPathMessage': '雲端文件在此裝置上沒有檔案路徑，無法重新連結。',
    'replaceFileTitle': '取代檔案？',
    'replaceFileMessageTemplate': '{name} 已存在於此處。',
    'replaceFilesTitle': '取代檔案？',
    'replaceFilesMessage': '{n}個檔案已存在於此處。',
    'commonReplace': '取代',
    'folderNoPathTitle': '此位置沒有檔案路徑',
    'folderStorageOffTitle': '儲存空間存取權限已關閉',
    'folderPickUnavailable': '無法開啟資料夾選擇器。',
    'placeRefused': '該位置未接受此檔案。',
    'photoCameraOff': '此應用程式的相機已關閉。',
    'photoNoCamera': '此裝置沒有相機。',
    'photoWindowUnavailable': '無法開啟照片視窗。',
    'recentProjectsTitle': '最近的專案',
    'recentReconnect': '重新連線',
    'sortAscending': '遞增',
    'canvasSizeTitle': '畫布尺寸',
    'cameraSizeTitle': '攝影機尺寸',
    'canvasWidthLabel': '寬度（px）',
    'canvasHeightLabel': '高度（px）',
    'canvasSizePresets': '預設集',
    'canvasAdjustOnCanvas': '在畫布上調整',
    'cameraRatioFree': '自由',
    'cameraRatioCurrent': '目前比例',
    'commonResize': '調整尺寸',
    'inputPressureCurve': '筆壓曲線',
    'inputCurveFastStrokes': '快速筆畫用曲線連接',
    'inputPenByItsReports': '直接讀取數位板訊號',
    'inputPenByItsReportsHelp':
        '實驗性功能。直接讀取驅動程式平滑之前的數位板訊號，線條能更快跟上筆。'
        '首次開啟時，在找出訊號的讀法之前，大約十五筆仍與以前相同。'
        '無法找出讀法的數位板，或筆被辨識為滑鼠時，開啟後也不會有變化。'
        '如果線條偏移或筆壓異常，請將其關閉。',
    'inputCanvasHeading': '畫布',
    'inputRightClick': '右鍵 / 筆側鍵',
    'inputWheelClick': '滾輪點按 / 筆上鍵',
    'inputPenTail': '筆尾（把筆倒過來）',
    'inputCanvasTouchHeading': '畫布觸控',
    'inputIgnoreTouch': '忽略所有觸控',
    'inputDragOneFinger': '單指拖曳',
    'inputDragTwoFingers': '雙指拖曳',
    'inputDragThreeFingers': '三指拖曳',
    'inputExtraFinger': '加指輔助鍵',
    'inputExtraFingerHelp': '手勢進行中再加一根手指會限制它 — 縮放／旋轉／筆刷大小貼齊，逐格微調。',
    'inputFingersDecideAfter': '手指確定時間',
    'inputFingersDecideAfterHelp':
        '手指不動停留這麼久，就定為該手指數的操作；之後再加的手指是輔助鍵。關：只有移動才會確定。',
    'inputStrokeFinger': '手指筆畫輔助鍵',
    'inputStrokeFingerHelp': '繪製時另一根手指按在螢幕上，筆畫會鎖定到最近的45°方向（與Shift相同）。',
    'inputCurveFingerStarts': '手指筆畫的開頭用曲線連接',
    'inputCurveFingerStartsHelp': '線條的開頭會稍晚一點顯示。',
    'inputFlipHaptics': '翻頁震動',
    'inputFlipHapticsHelp': '每當翻頁落到另一張畫上時輕震一下。空白處不震動，沒有馬達的裝置也不會。',
    'inputTwoFingerRotation': '雙指旋轉',
    'inputTwoFingerRotationHelp': '關閉：導覽手勢只做平移和縮放（旋轉按鈕與快速鍵保留）。',
    'inputRotationLock': '輔助鍵鎖定旋轉',
    'inputRotationLockHelp': '開啟：額外的手指會凍結角度（純平移＋貼齊縮放）。關閉（預設）：貼齊角度。',
    'inputRotationSnap': '旋轉貼齊',
    'inputZoomSnaps': '縮放貼齊（%）',
    'inputZoomCeiling': '鎖定最大縮放（%）',
    'inputTabletHeading': '數位板服務',
    'inputTabletStandard': '標準（預設）',
    'inputTabletStandardHelp': '系統指標通道（Windows Ink）— 適合新版驅動程式和內建筆。',
    'inputTabletWintab': 'Wintab',
    'inputTabletWintabHelp': '直接從數位板驅動程式讀取筆壓 — 當筆沒有筆壓或被辨識為觸控／滑鼠時的備用方式。',
    'inputTabletAutoDemoted': '已切回 Standard：在 Wintab 通道下，筆完全無法到達視窗。',
    'dragActionFlip': '翻頁（影格 / 圖層）',
    'dragActionScreen': '畫面（平移·縮放·旋轉）',
    'dragActionBrushSize': '筆刷大小',
    'dragActionDraw': '觸控繪製',
    'commonNone': '無',
    'mapEyedropper': '滴管',
    'mapEraser': '橡皮擦',
    'mapPan': '手形',
    'mapUndo': '復原',
    'mapRedo': '重做',
    'holdReturnToTool': '返回原工具',
    'holdKeep': '保持',
    'macMenuHide': '隱藏 Anicel',
    'macMenuQuit': '結束 Anicel',
    'prefsTitle': '偏好設定',
    'prefsInput': '輸入',
    'prefsAutosave': '自動儲存',
    'prefsAudio': '音訊',
    'prefsLanguage': '語言',
    'prefsAccent': '強調色',
    'prefsSystem': '系統',
    'prefsMemory': '記憶體',
    'memoryProcessTotal': '本程式佔用的記憶體',
    'memoryGpuTotal': '本程式佔用的顯示記憶體',
    'memoryTracked': '已知明細',
    'memoryUntracked': '其他(引擎、Dart、字型)',
    'memoryAvailable': '尚可使用',
    'memoryPinned': '螢幕上顯示的畫面',
    'memoryDeviceTotal': '裝置記憶體',
    'memoryAllowance': '應用程式配額',
    'memoryAllowanceAutomatic': '恢復自動配額',
    'memoryRam': '記憶體',
    'memoryVram': '顯示記憶體',
    'memoryRamSharedWithGpu': '與 GPU 共用',
    'memoryDeviceVram': '裝置顯示記憶體',
    'memoryBudget': '系統預算',
    'memoryVramUntracked': '其他(引擎、驅動程式)',
    'memoryUnderAllowance': '應用程式配額之內',
    'memoryItemDrawings': '畫稿原件',
    'memoryItemSheetInk': '紙面手寫',
    'memoryItemUndo': '復原記錄',
    'memoryUndoStepsTemplate': '{n}步',
    'memoryPlaybackCache': '播放快取',
    'memoryPlaybackCacheTemplate': '{n}秒',
    'memoryPlaybackCacheHelp':
        '決定提前準備播放頭之後多少秒的畫面。更遠的部分不會準備。越長播放越流暢，但會佔用更多記憶體和 CPU。',
    'memoryItemFramePictures': '畫面快取',
    'memoryItemBrushTips': '筆尖',
    'memoryItemPanelRasters': '面板點陣影像',
    'memoryItemViewerPages': '檢視器頁面',
    'memoryItemImageCache': '影像快取',
    'memoryItemStoryboardThumbnails': '分鏡縮圖',
    'memoryItemSheetImages': '紙面影像',
    'memoryItemTextImages': '文字影像',
    'memoryItemStrokePreviews': '筆畫預覽',
    'memoryItemTimelineTiles': '時間軸圖磚影像',
    'memoryItemMoviePictures': '引用影片影格',
    'memoryItemMovieDecoders': '引用影片解碼器',
    'memoryItemTileImages': '畫布圖磚影像',
    'memoryItemEngineScratch': '繪圖引擎工作緩衝區',
    'memoryItemGpuInSystem': '位於記憶體的顯示記憶體',
    'memoryOutsideAllowance': '應用程式配額之外',
    'memoryUndoStepsHelp': '為復原而保留的編輯步數。滿了以後從最早的一步開始捨棄。',
    'memoryAllowanceHelp': '應用程式配額之內各項合計可用的上限，由這些項分著用。',
    'memoryBudgetHelp': '作業系統在 GPU 專用顯示記憶體中給本應用程式的預算。超出後，系統會把本應用程式的影像移到記憶體。',
    'memoryDeviceTotalHelp': '本裝置的全部記憶體。',
    'memoryDeviceVramHelp': '本裝置 GPU 獨立於記憶體的全部專用顯示記憶體。',
    'memoryProcessTotalHelp': '作業系統算作本應用程式自身的記憶體，與工作管理員或活動監視器為本應用程式顯示的數字相同。',
    'memoryGpuTotalHelp': '本應用程式佔用的 GPU 專用顯示記憶體，依作業系統的統計。',
    'memoryTrackedHelp': '本應用程式用量中下方各項能說明的部分，即各項之和。是條上的強調色部分。',
    'memoryAvailableHelp':
        '本應用程式還能使用的記憶體，由作業系統提供：在 Windows、Linux 和 Android 上是本裝置的可用記憶體，在 Apple 裝置上是系統還允許本應用程式使用的量。',
    'memoryVramAvailableHelp': 'GPU 專用顯示記憶體中系統預算的剩餘量。',
    'memoryRamSharedWithGpuHelp':
        '本裝置的 GPU 沒有獨立顯示記憶體，與記憶體共用；GPU 持有的影像也計入這裡的記憶體。',
    'memoryUntrackedHelp': '本應用程式用量中不屬於任何一項的部分：Flutter 引擎、Dart 堆積、字型等。',
    'memoryVramUntrackedHelp':
        '本應用程式 GPU 專用顯示記憶體用量中不屬於任何一項的部分：框架、驅動程式和引擎自身的影像與工作緩衝區。',
    'memoryUnderAllowanceHelp': '受應用程式配額限制的各項，由它們分著用配額。',
    'memoryOutsideAllowanceHelp': '不受應用程式配額限制的各項，以及不屬於任何一項的部分。',
    'memoryItemDrawingsHelp':
        '記憶體中已畫賽璐珞的像素，也包括為移動或變形而拿起的像素、剪貼簿中的影像，以及為重畫而保留的記錄。',
    'memoryItemSheetInkHelp': '紙面(分鏡用紙、卡袋、攝影表、檢視器)上的手寫中，位於記憶體的部分。',
    'memoryItemUndoHelp': '為復原而保留的編輯，以及為再次放下而持有的筆畫所佔的記憶體。',
    'memoryItemFramePicturesHelp':
        '為螢幕和播放製作的影格畫面，保留下來以便不重畫就能再次顯示。括號內是其中目前顯示在螢幕上的部分，顯示期間不會釋放。',
    'memoryItemBrushTipsHelp': '筆尖影像，以及剪下工具作為筆尖持有的片段。',
    'memoryItemPanelRastersHelp': '面板內容不變期間，把面板儲存成一張靜止影像，以免重畫。',
    'memoryItemViewerPagesHelp': '檢視器、匯出預覽和匯入預覽為顯示而畫出的頁面，保留下來以便再次顯示。',
    'memoryItemImageCacheHelp': 'Flutter 自己的影像快取：應用程式自帶的影像檔案讀入後的內容。',
    'memoryItemStoryboardThumbnailsHelp': '分鏡的縮圖：每一格的畫面，以及大列顯示的賽璐珞畫面。',
    'memoryItemSheetImagesHelp': '放在紙面上的影像：標誌、封面圖，以及手寫上的照片等。',
    'memoryItemTextImagesHelp':
        '先烘焙成平滑影像、之後從中繪製的文字：縮得太小、每次都無法畫清楚的文字，例如縮小後紙面上的台詞。',
    'memoryItemStrokePreviewsHelp': '筆刷清單為每個預設集顯示的範例筆畫。',
    'memoryItemTimelineTilesHelp': '時間軸的畫面：各列的圖磚、影格格線用來顯示它們的紋理，以及格線在影格之間保留的內容。',
    'memoryItemMoviePicturesHelp': '引用影片中為顯示而解碼的影格畫面。',
    'memoryItemMovieDecodersHelp': '為讀取而開啟的引用影片的解碼器緩衝區。',
    'memoryItemTileImagesHelp':
        'GPU 上的畫布畫面：每個已畫圖磚的畫面、容納它們的引擎頁面，以及進行中的選取範圍、填充和筆畫的畫面。',
    'memoryItemEngineScratchHelp': '繪圖引擎的工作緩衝區。它會長到至今最大工作所需的大小並保持下去。',
    'memoryItemGpuInSystemHelp': '位於記憶體中的 GPU 儲存：本應用程式寫入 GPU 工作並讀回結果的緩衝區。',
    'containerAreaSettings': '設定',
    'containerAreaDiagnostics': '診斷記錄',
    'containerAreaSessionScratch': '工作階段暫存區',
    'containerTotal': '合計',
    'saveCelsLostTemplate': '已儲存，但有 {count} 張畫面未能包含：存放它們的專案檔案在專案開啟期間被刪除了。',
    'saveCelsLostHeading': '相關畫面',
    'saveCelsLostGone': '專案中已不存在的畫面',
    'saveCelsUnreadTemplate':
        '已儲存，但有 {count} 張畫面無法讀取，未包含在內。這些畫面保持未儲存，下次儲存時再次嘗試；檔案中之前儲存的畫面保持不變。',
    'saveCelsLostRoomTemplate':
        '已儲存，但有 {count} 張畫面未能包含：記憶體不足時應用程式移到自己工作資料夾裡的那些畫面的副本，在專案開啟期間被刪除了。',
    'saveCelsLostRoomHeading': '應用程式暫存過的畫面',
    'saveFailedTitle': '無法儲存',
    'saveFailedFileInUse': '另一個程式（同步、防毒軟體或開啟了此檔案的應用程式）正在使用此檔案，因此無法覆寫。',
    'saveFailedReadOnly': '此檔案或其資料夾為唯讀，無法寫入。',
    'saveFailedDiskFull': '儲存位置的空間不足。',
    'saveFailedLocationGone': '無法存取儲存位置——磁碟機已移除、網路已中斷，或資料夾已被刪除。',
    'saveFailedReplaceRefused': '此位置（雲端或「檔案」應用程式）拒絕取代該檔案。',
    'saveFailedEngineRead': '無法從顯示卡讀回畫面，檔案未作變更。',
    'saveFailedEngineReadNoCopy': '失敗副本同樣需要讀回，因此未建立——請在關閉程式前再次儲存。',
    'saveFailedUnknown': '寫入檔案時出錯。',
    'saveFailedCopyKept':
        '目前的工作已儲存在應用程式內的失敗副本中。程式關閉後失敗副本會消失——如需保留，請用「備份失敗副本…」儲存到您選擇的位置。',
    'saveFailedNoCopy': '也無法寫入失敗副本——請用「另存新檔」儲存到其他位置。',
    'saveFailedRetry': '排除原因後再次儲存，即會儲存到原檔案。',
    'saveFailedDetailsHeading': '詳細資訊',
    'saveFailedCopyLineTemplate': '失敗副本：{path}',
    'saveFailedErrorLineTemplate': '錯誤：{error}',
    'shortcutAction.file-back-up-failed-copy': '備份失敗副本',
    'failedCopyPickTitle': '要備份的失敗副本',
    'failedCopyVanishOnClose': '程式關閉後失敗副本會消失。',
    'failedCopyBackingUp': '正在備份…',
    'closeProjectFailedCopyBody':
        '此專案未能儲存的工作只存在於應用程式內的失敗副本中，程式關閉後失敗副本會消失。選擇「儲存」會再次寫入同一檔案。如需保留到別處，請先取消，再使用檔案選單中的「另存新檔」或「備份失敗副本…」。',
    'projectFileVanished':
        '此專案的檔案已不在原處 — 可能被刪除或移動了。若還能從資源回收筒還原，請現在還原：已儲存過的畫面只存在於該檔案中。',
    'unreadCelTitle': '無法讀取畫面',
    'unreadCelHeading': '未能讀取的畫面',
    'unreadCelStillUnread': '仍無法讀取',
    'unreadCelLastSavedUnread': '上次儲存的畫面也無法讀取',
    'unreadCelFromHistoryFailed': '無法從歷史記錄恢復',
    'unreadCelsOnTheCanvasTemplate': '未能讀取的畫面 {count}',
    'changedCelsOnTheCanvasTemplate': '資料已改變的畫面 {count}',
    'changedCelTitle': '此畫面與儲存時不同',
    'changedCelHeading': '資料已改變的畫面',
    'changedCelWhy': '專案檔案中此畫面的資料在儲存後發生了改變，可能是磁碟故障或複製出錯。現按讀取到的內容顯示，部分可能與儲存時不同。',
    'changedCelAsItIs': '照此使用',
    'changedCelAsItIsTip': '將現在顯示的畫面作為此畫面使用。下次儲存時重新寫入，不再提示。',
    'changedCelResetTip': '將此畫面從空白重新開始。現在顯示的畫面將遺失，此畫面的復原歷史也會被切斷，且復原無法恢復。',
    'changedCelCancelTip': '不做任何變更。提示會保留。',
    'unreadCelFileGone': '存放此畫面的專案檔案已不存在——已被刪除或移動。',
    'unreadCelFileBusy': '存放此畫面的專案檔案仍在，但重新讀取也無法讀取。',
    'unreadCelFileTorn': '專案檔案中此畫面的資料已損毀，重新讀取也無法讀取。',
    'unreadCelRoomGone': '記憶體不足時應用程式移到自己工作資料夾裡的此畫面的副本已不存在。',
    'unreadCelRoomBusy': '記憶體不足時應用程式移到自己工作資料夾裡的此畫面的副本仍在，但重新讀取也無法讀取。',
    'unreadCelMovieGone': '此畫面是影片中的一格，但該影片檔案已不存在 — 已被刪除或移動。',
    'unreadCelMovieUnread': '此畫面是影片中的一格，但本裝置無法讀取該影片。在檢視器中開啟可查看原因。',
    'unreadCelReadAgain': '重新讀取',
    'unreadCelReadAgainToDraw': '不會遺失任何內容。讀取成功則關閉此視窗，可在該畫面上照常繪製；讀取失敗則視窗保留。',
    'unreadCelReadAgainToExport': '不會遺失任何內容。讀取成功則帶上該畫面繼續匯出；讀取失敗則視窗保留。',
    'unreadCelReadAgainToCarryOn': '不會遺失任何內容。讀取成功則關閉此視窗，並繼續完成所按的操作；讀取失敗則視窗保留。',
    'unreadCelCancelTakeTip': '不做任何變更：剪貼簿、畫面和參照均保持原樣。',
    'unreadCelLastSaved': '載入上次儲存的畫面',
    'unreadCelLastSavedTip': '將此畫面換成上次儲存時的畫面。該次儲存之後對此畫面所做的工作將遺失，且復原無法恢復。',
    'unreadCelNoLastSavedTip': '專案檔案中沒有此畫面的儲存版本——它從未被儲存過。',
    'unreadCelFromHistory': '從歷史記錄恢復',
    'unreadCelFromHistoryTip': '將此畫面恢復為復原歷史最後留下的樣子。歷史記錄保持不變。',
    'unreadCelHistoryOnDiskTip': '復原歷史將此畫面存放在磁碟而非記憶體中，因此無法在此恢復。',
    'unreadCelNoHistoryTip': '復原歷史中沒有此畫面的操作。',
    'unreadCelClearUndo': '清除復原歷史',
    'unreadCelClearUndoTip': '畫面保持現狀，之後無法再復原到更早的狀態。',
    'unreadCelClearRedo': '清除重做歷史',
    'unreadCelClearRedoTip': '畫面保持現狀，之後無法再重做已復原的操作。',
    'unreadCelReset': '重設',
    'unreadCelResetTip': '將此畫面從空白重新開始。未能讀取的畫面將遺失，此畫面的復原歷史也會被切斷，且復原無法恢復。',
    'unreadCelCancelTip': '不做任何變更。畫面保持原樣，下次繪製時會重新讀取。',
    'unreadCelLeaveOut': '不含此畫面匯出',
    'unreadCelLeaveOutTip': '不含此畫面繼續匯出，結束後告知缺少的內容。專案中的畫面保持不變。',
    'unreadCelSaveWithout': '不含此畫面儲存',
    'unreadCelSaveWithoutTip':
        '其餘內容全部儲存，並告知缺少的畫面。此畫面保持未儲存，下次儲存時再次嘗試；檔案中之前儲存的畫面保持不變。',
    'unreadCelReadAgainToSave': '不會遺失任何內容。讀取成功則帶上該畫面繼續儲存；讀取失敗則視窗保留。',
    'unreadCelCancelSaveTip': '不寫入任何內容。檔案保持原樣，作品保持未儲存。',
    'gpuRefusedNotice': '顯示卡未能完成操作。剛才的操作可能沒有生效。請儲存後重新啟動程式。',
    'gpuTooLargeNotice': '效果或畫面超出了此顯示卡一次能繪製的大小，因此未能繪製。調低效果的數值後會重新繪製。',
    'refusedFrameTitle': '未能繪製影格',
    'refusedFrameHeading': '未能繪製的影格',
    'refusedFrameWhy': '顯示卡未能繪製此影格。可能是顯示記憶體不足。',
    'refusedFrameDrawAgain': '重新繪製',
    'refusedFrameDrawAgainTip': '不會遺失任何內容。會再次繪製此影格；若仍無法繪製，警告會保留。',
    'refusedFrameDrawAgainToExport': '不會遺失任何內容。能繪製則帶上此影格繼續匯出；若不能，會再次詢問。',
    'refusedFrameLeaveOutTip': '不含此影格繼續匯出，結束後告知缺少的內容。在影片中，該位置為空白畫面。專案保持不變。',
    'gpuStartedAgainNotice': '顯示卡已重新啟動。您可以繼續工作。正在繪製的筆畫可能沒有生效。',
    'gpuWentUnsaid': '無法確定原因。常見原因是顯示卡驅動程式更新、從睡眠中喚醒或驅動程式錯誤。',
    'gpuWentByMemory': '原因：顯示記憶體不足。',
    'gpuWentByThisApp': '原因：很可能是本程式傳送的操作顯示卡未能完成。',
    'gpuWentByRemoval': '原因：很可能是顯示卡驅動程式已更新，或顯示卡被停用或中斷連線。這不是本程式造成的。',
    'gpuWentByReset': '原因：顯示卡收到無效指令後被重設。無法確定該指令來自本程式還是其他程式。',
    'gpuWentByDriver': '原因：顯示卡驅動程式內部發生錯誤。',
    'screenWentTitle': '繪製畫面的圖形裝置已停止。',
    'screenWentMessage': '畫面已無法繼續繪製。點按「儲存並重新啟動」會儲存所有開啟的專案，然後用相同的專案重新啟動程式。',
    'screenWentSaveAndRestart': '儲存並重新啟動',
    'screenWentQuitWithoutSaving': '不儲存並結束',
    'screenWentNotSaved': '有專案未能儲存，因此沒有重新啟動程式。',
    'screenWentStrokesLost': '最後的部分筆畫未能恢復。以下專案沒有儲存到其檔案，而是另行保留，重新啟動後會詢問是否開啟。',
    'screenWentNotStarted': '無法重新啟動程式。專案已儲存，請關閉程式後重新啟動。',
    'accent1Help': '用於選取範圍、播放頭和已啟用的開關。',
    'sheetFormatTitle': '攝影表格式',
    'sheetFieldTitle': '標題',
    'sheetFieldEpisode': '集數',
    'sheetFieldScene': '場',
    'sheetFieldCut': '鏡頭',
    'sheetFieldTime': '時長',
    'sheetFieldName': '作畫',
    'sheetFieldSheet': '表號',
    'workSettingsTitle': '作品設定',
    'workSettingsStaff': '人員設定',
    'workLogo': '公司標誌',
    'workCover': '封面圖',
    'staffWorker': '作業者',
    'namesUsed': '專案中用過的名稱',
    'sheetVisibleBoxes': '顯示的欄位',
    'sheetStretchLineAction': '延長線 · ACTION',
    'sheetStretchLineCell': '延長線 · CELL',
    'sheetBookNamesShortened': 'BOOK名重複省略',
    'sheetStretchLineHelp': '在超過 N 格的保持或 × 中，從下一格開始畫線',
    'sheetStretchLineOn': '有',
    'sheetStretchLineOff': '無',
    'sheetPaper': '攝影表用紙',
    'sheetFormsTitle': '公司用紙',
    'sheetFormsMine': '我的用紙',
    'sheetFormImport': '載入用紙…',
    'sheetFormExport': '匯出…',
    'sheetFormBroughtTemplate': '已新增用紙「{name}」。',
    'sheetFormFitTitle': '對齊用紙',
    'sheetFieldNone': '無',
    'sheetFormHeaderGroup': '表頭',
    'sheetFormBoxWidth': '寬度',
    'sheetFormBoxAdd': '新增欄',
    'sheetFormBoxRemove': '刪除欄',
    'sheetFormNumber.infoLeft': '左',
    'sheetFormNumber.infoTop': '上',
    'sheetFormNumber.infoTitle': '標題列高',
    'sheetFormNumber.infoBody': '欄位高',
    'sheetFormMemoGroup': '備註欄',
    'sheetFormLogoGroup': '標誌',
    'sheetFormNumber.memoLeft': '左',
    'sheetFormNumber.memoTop': '上',
    'sheetFormNumber.memoWidth': '寬度',
    'sheetFormNumber.memoHeight': '高度',
    'sheetFormNumber.logoLeft': '左',
    'sheetFormNumber.logoTop': '上',
    'sheetFormNumber.logoWidth': '寬度',
    'sheetFormNumber.logoHeight': '高度',
    'sheetFormSampleName': '名字',
    'sheetFormSampleDialogue': '台詞',
    'sheetFormSampleMemo': '備註',
    'sheetFormRefit': '重新對齊…',
    'sheetFormPaperSize': '用紙',
    'sheetFormBodies': '區塊數',
    'sheetFormBodyGroup': '正文區塊',
    'sheetFormColumnsGroup': '欄',
    'sheetFormRowsGroup': '列',
    'sheetFormNumber.left': '左',
    'sheetFormNumber.top': '上',
    'sheetFormNumber.height': '高度',
    'sheetFormNumber.gap': '區塊間距',
    'sheetFormNumber.actions': 'ACTION 數',
    'sheetFormNumber.actionWidth': 'ACTION 寬',
    'sheetFormNumber.frameNumberWidth': '編號寬',
    'sheetFormNumber.dialogueWidth': '台詞寬',
    'sheetFormNumber.cells': 'CELL 數',
    'sheetFormNumber.cellWidth': 'CELL 寬',
    'sheetFormNumber.cameras': 'CAMERA 數',
    'sheetFormNumber.cameraWidth': 'CAMERA 寬',
    'sheetFormNumber.head': '表頭',
    'sheetFormNumber.row': '列高',
    'sheetFormNumber.second': '1秒',
    'xdtsViewerRateRefused': 'XDTS Viewer 依每秒24格計數 — 僅限24fps專案',
    'sheetRowsLeftOff': '{n} 列放不進用紙',
    'sheetSixSecondsFull': '6 秒表每個區塊最多 {most} 欄 — 本鏡頭有 {n} 欄',
    'sheetThreeSeconds': 'Anicel 3秒',
    'sheetSixSeconds': 'Anicel 6秒',
    'sheetBrushAllow': '允許筆刷',
    'conteCoverPage': '封面',
    'conteBlankPage': '空白頁',
    'conteAddPanel': '新增畫格',
    'contePanelLength': '畫格時長',
    'conteFormatTitle': '分鏡用紙格式',
    'conteFrontIn': '包含',
    'conteFrontOut': '不含',
    'conteForm': '樣式',
    'conteFormAnalog': '傳統',
    'conteFormDigital': '數字',
    'conteOutline': '畫面黑框',
    'conteOutlineOn': '有',
    'conteOutlineOff': '無',
    'conteFixedText': '固定文字',
    'conteCameraRoom': '鏡頭運動',
    'conteWordsSize': '內容・台詞字號',
    'conteFont': '字型',
    'contePdfFontLeftOut': '此字型的製作方禁止嵌入文件，PDF 中將以應用程式字型輸出。',
    'conteCameraRoomGrows': '擴大格子',
    'conteCameraRoomInCell': '收在格內',
    'conteCameraRoomAsSheet': '依樣式',
    'conteCameraRoomAll': '整體設定',
    'conteCameraRoomCurrentCutTemplate': '目前鏡頭({name})',
    'conteCameraRoomSelectedCutsTemplate': '已選鏡頭({count}個)',
    'envelopeFormatTitle': '卡袋版式',
    'envelopeForm': '樣式',
    'sheetModeNotation': '標註表（重複·保持文字）',
    'sheetModeData': '資料表（與匯出一致）',
    'instructionsTitle': '指示記號',
    'instructionEditTooltip': '編輯指示記號',
    'instructionDeleteTooltip': '刪除指示記號',
    'instructionAddButton': '新增指示記號',
    'instructionDefTitle': '指示記號',
    'instructionDefNameLabel': '名稱（FI、PAN 等）',
    'instructionDefNameEmpty': '指示記號名稱不能為空。',
    'instructionEventEditTitle': '編輯指示',
    'instructionEventAddTitle': '新增指示',
    'instructionMarkLabel': '指示（記號）',
    'instructionStrengthLabel': '強度',
    'instructionStrengthWeak': '弱',
    'instructionStrengthMedium': '中',
    'instructionStrengthStrong': '強',
    'instructionMarkNone': '（無）',
    'instructionNameLabel': '名稱（留空則用記號名）',
    'instructionStartLabel': '起點名稱（A）',
    'instructionEndLabel': '終點名稱（B）',
    'instructionEditSetButton': '編輯指示記號',
    'instructionEditorIcon': '圖示',
    'instructionEditorColor': '顏色',
    'instructionEditorMark': '記號',
    'gpuPreferenceLabel': 'GPU',
    'gpuInUseLabel': '正在使用的 GPU',
    'gpuPreferenceHelp': '在有多個 GPU 的電腦上，Anicel 啟動時向 Windows 請求的 GPU 類型。',
    'gpuPreferenceAuto': '自動',
    'gpuPreferenceLowPower': '節能',
    'gpuPreferenceHighPerformance': '高效能',
    'gpuPreferenceNextLaunch': '下次啟動 Anicel 時生效。',
    'gpuPreferenceNotOnMacOS': '在 macOS 上，Anicel 無法選擇 GPU。',
    'gpuPreferenceDriverPicks': '在 Linux 上，由顯示卡驅動程式選擇 GPU。',
    'gpuPreferenceOneGpu': '此裝置只有一個 GPU。',
    'fxPluginShareLabel': '外部 FX 外掛程式工作上限',
    'fxPluginShareHelp': '已安裝的 FX 外掛程式處理一個像素時可用的工作量。達到上限的繪製會被中斷並顯示為失敗。',
    'fxPluginShareTenThousand': '很低 (1 萬)',
    'fxPluginShareHundredThousand': '低 (10 萬)',
    'fxPluginShareMillion': '標準 (100 萬)',
    'fxPluginShareTenMillion': '高 (1000 萬)',
    'fxPluginShareHundredMillion': '很高 (1 億)',
    'fxPluginShareUncut': '不中斷',
    'systemStatusHelp':
        '每個子系統目前執行的是哪一種實作。備用路徑仍能讓應用程式正常運作，但通常較慢 — 想了解細節可以依名稱搜尋。',
    'systemLastRunStopped': '上次執行在此過程中停止：{what}',
    'framework.viewLicenses': '查看授權',
    'framework.licenses': '授權',
    'framework.licenseCount': '{n} 個授權',
    'framework.back': '返回',
    'framework.cut': '剪下',
    'framework.copy': '複製',
    'framework.paste': '貼上',
    'framework.selectAll': '全選',
    'framework.lookUp': '查詢',
    'framework.searchWeb': '搜尋網路',
    'framework.share': '分享',
    'framework.scanText': '掃描文字',
    'runtimePath.audioImport': '音訊匯入解碼器',
    'runtimePath.videoExport': '影片匯出編碼器',
    'runtimePath.pdf': 'PDF 繪製',
    'runtimePath.tileUpload': '圖塊影像上傳',
    'runtimePath.penTablet': '數位板驅動程式',
    'runtimePathActive.audioImport.native':
        '內建（symphonia WAV/FLAC/MP3/OGG/AAC-LC/ALAC，其餘用 {host}）',
    'runtimePathActive.videoExport.os': '{host}（H.264/AAC MP4）',
    'runtimePathActive.videoExport.ffmpeg': '以 ffmpeg 代替',
    'runtimePathActive.pdf.pdfium': 'PDFium（pdfrx，Chromium 預先編譯版）',
    'runtimePathActive.pdf.none': '未載入 — 無法匯入和檢視 PDF',
    'runtimePathActive.tileUpload.upload':
        '同步上傳（Impeller，decodeImageFromPixelsSync）',
    'runtimePathActive.tileUpload.draw': '同步繪製（Skia）',
    'runtimePathActive.penTablet.wintab': 'Wintab + 系統指標事件',
    'runtimePathActive.penTablet.noWintab':
        '僅系統指標事件（Windows Ink）— 未偵測到 Wintab 驅動程式',
    'runtimePathActive.penTablet.os': '系統指標事件（本平台標準）',
    'runtimePathDetail.audioImport':
        '音訊檔只在匯入時解碼一次。WAV/FLAC/MP3/OGG 以及影片中的 AAC-LC、ALAC 由內建解碼器讀取，其餘（HE-AAC、WMA）由系統編解碼器讀取。',
    'runtimePathDetail.videoExport':
        'MP4 匯出使用系統內建的編碼器，可用時由硬體完成；沒有該編碼器的平台（如 Linux）改用 ffmpeg。',
    'runtimePathDetail.pdf':
        'PDF 頁面由隨程式附帶的 PDFium（Chromium 的 PDF 引擎）繪製。沒有替代途徑：缺少它時，匯入和檢視器會直接說明。',
    'runtimePathDetail.tileUpload':
        '每次編輯都會產生新的圖塊像素，畫布需要把它們變成影像才能顯示。Impeller 直接上傳，Skia 則先繪製成影像。兩者都在同一影格內完成，像素也相同。',
    'runtimePathDetail.penTablet':
        '在 Windows 上，Wacom 等 Wintab 驅動程式可以提供系統指標事件沒有的資訊（懸停時的筆按鈕、更細的筆壓）。是否使用由「偏好設定」▸「輸入」▸「數位板服務」決定。',
    'shortcutShelf.canvas': '畫布',
    'shortcutShelf.tools': '工具',
    'shortcutShelf.blendModes': '混合模式',
    'shortcutShelf.selection': '選取範圍',
    'shortcutShelf.edit': '編輯',
    'shortcutShelf.view': '檢視',
    'shortcutShelf.timeline': '時間軸 · 分鏡',
    'shortcutShelf.moves': '導覽',
    'shortcutShelf.playback': '播放',
    'shortcutShelf.cutPill': '鏡頭',
    'shortcutShelf.layerPill': '圖層',
    'shortcutShelf.framePill': '影格',
    'shortcutShelf.fxPill': '效果',
    'shortcutShelf.sharedPill': '共用編輯',
    'shortcutShelf.colourEdit': '顏色編輯',
    'shortcutShelf.layerHeader': '圖層表頭',
    'shortcutShelf.timelineBar': '時間軸列',
    'shortcutShelf.brushToolBrushes': '筆刷工具的筆刷',
    'shortcutShelf.eraserToolBrushes': '橡皮擦工具的筆刷',
    'shortcutShelf.guides': '參考線',
    'shortcutShelf.toolModifiers': '工具輔助鍵',
    'shortcutShelf.texts': '文字',
    'shortcutShelf.topStrip': '頂部欄',
    'shortcutShelf.file': '檔案',
    'shortcutShelf.settings': '設定',
    'shortcutShelf.panels': '面板',
    'shortcutShelf.debug': '偵錯',
    'shortcutPreset.clipStudio': '基於 CLIP STUDIO',
    'shortcutPreset.tvpaint': '基於 TVPaint',
    'shortcutAction.frame-previous': '上一影格',
    'shortcutAction.frame-next': '下一影格',
    'shortcutAction.drawing-previous': '上一個區塊',
    'shortcutAction.drawing-next': '下一個區塊',
    'shortcutAction.playback-toggle': '播放 / 暫停',
    'shortcutAction.playback-to-start': '回到開頭',
    'shortcutAction.playback-loop-toggle': '循環 / 單次播放',
    'shortcutAction.canvas-pan-hold': '移動（按住）',
    'shortcutAction.canvas-rotate-hold': '旋轉（按住）',
    'shortcutAction.canvas-line-hold': '從上一筆畫直線（按住）',
    'shortcutAction.voice-record-toggle': '錄音（開始/停止）',
    'shortcutAction.edit-undo': '復原',
    'shortcutAction.edit-redo': '重做',
    'shortcutAction.tool-brush': '筆刷工具',
    'shortcutAction.tool-eraser': '橡皮擦工具',
    'shortcutAction.tool-eyedropper': '滴管工具',
    'shortcutAction.eyedropper-hold': '滴管（按住）',
    'shortcutAction.tool-modifier-constrain': '限制（單向 · 45° · 比例）',
    'shortcutAction.tool-modifier-add-to-selection': '新增到選取範圍',
    'shortcutAction.tool-modifier-subtract-from-selection': '從選取範圍中減去',
    'shortcutAction.tool-modifier-far-corner': '以對角為基準縮放',
    'shortcutAction.tool-modifier-from-centre': '從中心繪製',
    'shortcutAction.tool-modifier-grab-text-box': '輸入時抓取文字框',
    'shortcutAction.tool-fill': '填充工具',
    'shortcutAction.tool-fill-bucket': '油漆桶',
    'shortcutAction.tool-text': '文字工具',
    'shortcutAction.tool-shape': '形狀工具',
    'shortcutAction.tool-guide': '參考線工具',
    'shortcutAction.brush-size-up': '增大筆刷大小',
    'shortcutAction.brush-size-down': '減小筆刷大小',
    'shortcutAction.guide-add-symmetry': '新增對稱參考線',
    'shortcutAction.guide-add-perspective': '新增透視參考線',
    'shortcutAction.tool-select': '選擇工具',
    'shortcutAction.tool-transform': '變形工具',
    'shortcutAction.tool-transform-normal': '普通變形',
    'shortcutAction.tool-transform-free': '自由變形',
    'shortcutAction.tool-transform-mesh': '格線變形',
    'shortcutAction.tool-cut': '裁切工具',
    'shortcutAction.tool-cut-whole': '整體裁切',
    'shortcutAction.tool-cut-whole-run': '執行整體裁切',
    'shortcutAction.tool-cut-stamp': '印章',
    'shortcutAction.selection-deselect': '取消選擇',
    'shortcutAction.layer-up': '圖層上移',
    'shortcutAction.layer-down': '圖層下移',
    'shortcutAction.edit-confirm': '確認',
    'shortcutAction.selection-transform-cancel': '取消變形',
    'shortcutAction.transform-flip-horizontal': '變形水平翻轉',
    'shortcutAction.transform-flip-vertical': '變形垂直翻轉',
    'shortcutAction.transform-reset': '重設變形',
    'shortcutAction.cut-stamp-reset': '重設印章',
    'shortcutAction.onion-skin-toggle': '切換洋蔥皮',
    'shortcutAction.camera-view-toggle': '切換攝影機檢視',
    'shortcutAction.canvas-rotate-ccw': '畫布檢視向左旋轉',
    'shortcutAction.canvas-rotate-cw': '畫布檢視向右旋轉',
    'shortcutAction.canvas-flip-horizontal': '畫布檢視水平翻轉',
    'shortcutAction.canvas-flip-vertical': '畫布檢視垂直翻轉',
    'shortcutAction.canvas-straighten': '轉正畫布檢視',
    'shortcutAction.canvas-fit': '畫布檢視符合視窗',
    'shortcutAction.canvas-reset-view': '重設畫布縮放（100%）',
    'shortcutAction.timeline-comma-1': '設為 1 格',
    'shortcutAction.timeline-comma-2': '設為 2 格',
    'shortcutAction.timeline-comma-3': '設為 3 格',
    'shortcutAction.timeline-comma-4': '設為 4 格',
    'shortcutAction.timeline-comma-n': '設為 N 格',
    'shortcutAction.frame-new-drawing': '新增影格',
    'shortcutAction.layer-add': '新增圖層',
    'shortcutAction.layer-color-toggle': '圖層顏色',
    'shortcutAction.layer-color-presets-manage': '管理圖層顏色預設集',
    'shortcutAction.frame-blank-exposure': '清空',
    'shortcutAction.frame-toggle-mark-one': '中間畫標記1',
    'shortcutAction.frame-toggle-mark': '中間畫標記2',
    'shortcutAction.frame-mark-every': '自動新增中間畫標記',
    'shortcutAction.frame-block-marker': '區塊標記',
    'shortcutAction.frame-strip-leading-zeros': '刪除名稱前導零',
    'shortcutAction.timeline-push-blocks': '推開（空出影格）',
    'shortcutAction.timeline-pull-blocks': '拉回（收攏影格）',
    'shortcutAction.timeline-zoom-in': '放大時間軸',
    'shortcutAction.timeline-zoom-out': '縮小時間軸',
    'shortcutAction.timeline-zoom-fit': '時間軸符合視窗',
    'shortcutAction.ruler-marker-edit': '新增/編輯標記',
    'shortcutAction.timeline-orientation-toggle': '時間軸 / 攝影表',
    'shortcutAction.edit-cut': '剪下',
    'shortcutAction.edit-copy': '複製',
    'shortcutAction.edit-paste-linked': '貼上連結',
    'shortcutAction.edit-paste-independent': '貼上為獨立',
    'shortcutAction.edit-unlink': '取消連結',
    'shortcutAction.edit-delete': '刪除',
    'shortcutAction.edit-duplicate': '建立副本',
    'shortcutAction.edit-merge': '合併',
    'shortcutAction.edit-replace-target-colour': '取代目標顏色',
    'shortcutAction.edit-replace-colour': '全部取代顏色',
    'shortcutAction.edit-clear-pixels': '清空像素',
    'shortcutAction.edit-binarize': '二值化',
    'shortcutAction.edit-delete-colour': '刪除顏色',
    'shortcutAction.edit-keep-colour': '保留顏色',
    'shortcutAction.edit-cut-pixels': '剪下像素',
    'shortcutAction.edit-copy-pixels': '複製像素',
    'shortcutAction.edit-paste-pixels-above': '貼上像素到上方',
    'shortcutAction.edit-paste-pixels-below': '貼上像素到下方',
    'shortcutAction.edit-instance': '編輯',
    'shortcutAction.edit-auto-name': '自動命名',
    'blendMode.passThrough': '穿透',
    'blendMode.normal': '正常',
    'blendMode.color': '正常',
    'blendMode.behind': '下置',
    'blendMode.erase': '清除',
    'blendMode.darken': '變暗',
    'blendMode.multiply': '色彩增值',
    'blendMode.colorBurn': '加深顏色',
    'blendMode.lighten': '變亮',
    'blendMode.screen': '濾色',
    'blendMode.colorDodge': '加亮顏色',
    'blendMode.glowDodge': '加亮顏色（發光）',
    'blendMode.add': '線性加亮（增加）',
    'blendMode.glowAdd': '線性加亮（發光）',
    'blendMode.overlay': '覆蓋',
    'blendMode.softLight': '柔光',
    'blendMode.hardLight': '實光',
    'blendMode.difference': '差異化',
    'blendMode.exclusion': '排除',
    'blendMode.linearBurn': '線性加深',
    'blendMode.subtract': '減去',
    'blendMode.vividLight': '強烈光源',
    'blendMode.linearLight': '線性光源',
    'blendMode.pinLight': '小光源',
    'blendMode.hardMix': '實線疊印混合',
    'blendMode.darkerColor': '顏色變暗',
    'blendMode.lighterColor': '顏色變亮',
    'blendMode.divide': '分割',
    'blendMode.hue': '色相',
    'blendMode.saturation': '飽和度',
    'blendMode.chroma': '顏色',
    'blendMode.luminosity': '明度',
    'effectKind.brightnessContrast': '亮度和對比',
    'effectKind.blackAndWhite': '黑白',
    'effectKind.photoFilter': '相片濾鏡',
    'effectKind.selectiveColor': '選取顏色',
    'effectKind.vibrance': '自然飽和度',
    'effectKind.gradientMap': '漸層對應',
    'effectKind.tritone': '三色調',
    'effectKind.bulge': '凸出',
    'effectKind.cornerPin': '邊角定位',
    'effectKind.displacementMap': '置換圖',
    'effectKind.magnify': '放大',
    'effectKind.meshWarp': '網格變形',
    'effectKind.mirror': '鏡像',
    'effectKind.offset': '位移',
    'effectKind.spherize': '球面化',
    'effectKind.turbulentDisplace': '湍流置換',
    'effectKind.twirl': '旋轉扭曲',
    'effectKind.transform': '變換',
    'effectKind.opticsCompensation': '光學補償',
    'effectKind.polarCoordinates': '極座標',
    'effectKind.ripple': '波紋',
    'effectKind.warp': '變形',
    'effectKind.waveWarp': '波形變形',
    'effectKind.changeColor': '變更顏色',
    'effectKind.changeToColor': '變更為顏色',
    'effectKind.arithmetic': '算術',
    'effectKind.channelMixer': '通道混合器',
    'effectKind.colorBalance': '色彩平衡',
    'effectKind.colorBalanceHls': '色彩平衡 (HLS)',
    'effectKind.exposure': '曝光度',
    'effectKind.gammaPedestalGain': 'Gamma/基底/增益',
    'effectKind.hueSaturation': '色相/飽和度',
    'effectKind.invert': '反轉',
    'effectKind.shiftChannels': '轉換通道',
    'effectKind.solidComposite': '純色合成',
    'effectKind.minimax': '最小/最大',
    'effectKind.setMatte': '設定遮罩',
    'effectKind.leaveColor': '保留顏色',
    'effectKind.levels': '色階',
    'effectKind.curves': '曲線',
    'effectKind.tint': '色調',
    'effectKind.fill': '填充',
    'effectKind.focusLines': '集中線',
    'effectKind.gradientRamp': '漸層',
    'effectKind.cellPattern': '細胞圖樣',
    'effectKind.checkerboard': '棋盤',
    'effectKind.grid': '格線',
    'effectKind.speedLines': '流線',
    'effectKind.circle': '圓形',
    'effectKind.fourColorGradient': '四色漸層',
    'effectKind.beam': '光束',
    'effectKind.ellipse': '橢圓',
    'effectKind.blur': '高斯模糊',
    'effectKind.directionalBlur': '方向性模糊',
    'effectKind.radialBlur': '放射狀模糊',
    'effectKind.cameraLensBlur': '相機鏡頭模糊',
    'effectKind.fastBoxBlur': '快速方框模糊',
    'effectKind.channelBlur': '通道模糊',
    'effectKind.compoundBlur': '複合模糊',
    'effectKind.unsharpMask': '遮色片銳利化調整',
    'effectKind.median': '中間值',
    'effectKind.sharpen': '銳利化',
    'effectKind.fractalNoise': '碎形雜訊',
    'effectKind.noise': '雜訊',
    'effectKind.simpleChoker': '簡易內縮',
    'effectKind.matteChoker': '遮罩內縮',
    'effectKind.bevelAlpha': '斜角 Alpha',
    'effectKind.bevelEdges': '邊緣斜角',
    'effectKind.dropShadow': '陰影',
    'effectKind.radialShadow': '放射狀陰影',
    'effectKind.colorEmboss': '彩色浮雕',
    'effectKind.emboss': '浮雕',
    'effectKind.findEdges': '尋找邊緣',
    'effectKind.halftone': '半色調',
    'effectKind.mosaic': '馬賽克',
    'effectKind.motionTile': '動態拼貼',
    'effectKind.glow': '光暈',
    'effectKind.posterize': '色調分離',
    'effectKind.roughenEdges': '邊緣粗糙化',
    'effectKind.texturize': '紋理化',
    'effectKind.threshold': '臨界值',
    'effectKind.vignette': '暈映',
    'effectKind.gradientWipe': '漸層擦除',
    'effectKind.irisWipe': '光圈擦除',
    'effectKind.linearWipe': '線性擦除',
    'effectKind.radialWipe': '放射狀擦除',
    'effectKind.venetianBlinds': '百葉窗',
    'effectKind.linearColorKey': '線性色鍵',
    'effectKind.lumaKey': '亮度鍵',
    'effectKind.unmult': 'Unmult',
    'effectKind.mask': '遮罩',
    'effectKind.folder': '資料夾',
    'effectKind.layerColor': '圖層顏色',
    'effectKind.celNumber': '賽璐珞編號',
    'effectKind.equalizer': '等化器',
    'effectKind.compressor': '壓縮器',
    'effectKind.noiseRemoval': '降噪',
    'effectCategory.blurAndSharpen': '模糊和銳利化',
    'effectCategory.channel': '通道',
    'effectCategory.colorCorrection': '顏色校正',
    'effectCategory.distort': '扭曲',
    'effectCategory.generate': '產生',
    'effectCategory.keying': '去背',
    'effectCategory.matte': '遮罩',
    'effectCategory.noiseAndGrain': '雜訊和顆粒',
    'effectCategory.perspective': '透視',
    'effectCategory.stylize': '風格化',
    'effectCategory.text': '文字',
    'effectCategory.transition': '轉場',
    'fxPreset.dialogue': '對白',
    'fxPreset.music': '音樂',
    'fxPreset.soundEffects': '音效',
    'fxPreset.ambience': '環境音',
    'fxPreset.transmittedLight': '透射光',
    'fxPreset.diffusion': '柔光',
    'fxPreset.bokeh': '散景光斑',
    'fxPreset.evening': '傍晚',
    'fxPreset.night': '夜晚',
    'fxPreset.underwater': '水下',
    'fxPreset.flashback': '回憶',
    'fxPreset.film': '底片',
    'fxPreset.comic': '漫畫',
    'fxPreset.focusLines': '集中線',
    'fxPreset.withoutWhite': '去除白底',
    'effectKind.plugin': '外掛程式',
    'effectPart.evolutionOptions': '演化選項',
    'effectPart.noiseTransform': '變換',
    'effectPart.subSettings': '子設定',
    'effectPart.exposureMaster': '主要',
    'effectPart.exposureRed': '紅色',
    'effectPart.exposureGreen': '綠色',
    'effectPart.exposureBlue': '藍色',
    'effectPart.inkReds': '紅色',
    'effectPart.inkYellows': '黃色',
    'effectPart.inkGreens': '綠色',
    'effectPart.inkCyans': '青色',
    'effectPart.inkBlues': '藍色',
    'effectPart.inkMagentas': '洋紅',
    'effectPart.inkWhites': '白色',
    'effectPart.inkNeutrals': '中間調',
    'effectPart.inkBlacks': '黑色',
    'effectPart.irisProperties': '光圈屬性',
    'effectPart.blurMap': '模糊圖',
    'effectPart.highlight': '亮部',
    'effectPart.circleFeather': '羽化',
    'effectPart.changeTolerance': '容許度',
    'effectPart.positionsAndColors': '位置和顏色',
    'effectParameter.brightness': '亮度',
    'effectParameter.contrast': '對比',
    'effectParameter.hue': '主色相',
    'effectParameter.saturation': '主飽和度',
    'effectParameter.lightness': '主亮度',
    'effectParameter.blurriness': '模糊度',
    'effectParameter.blurDimensions': '模糊方向',
    'effectParameter.repeatEdgePixels': 'Border Type',
    'effectParameter.direction': '方向',
    'effectParameter.blurLength': '模糊長度',
    'effectParameter.keyColor': '鍵色',
    'effectParameter.ink': '顏色',
    'effectParameter.layerColorMain': '圖層顏色',
    'effectParameter.layerColorSub': '輔助顏色',
    'effectParameter.tolerance': '容許度',
    'effectParameter.amount': '數量',
    'effectParameter.keyOperation': '主要操作',
    'effectParameter.center': '中心',
    'effectParameter.type': '類型',
    'effectParameter.antialiasing': '消除鋸齒',
    'effectParameter.blurRadius': '模糊半徑',
    'effectParameter.iterations': '疊代',
    'effectParameter.redBlurriness': '紅色模糊度',
    'effectParameter.greenBlurriness': '綠色模糊度',
    'effectParameter.blueBlurriness': '藍色模糊度',
    'effectParameter.alphaBlurriness': 'Alpha 模糊度',
    'effectParameter.unsharpAmount': '數量',
    'effectParameter.unsharpRadius': '半徑',
    'effectParameter.unsharpThreshold': '臨界值',
    'effectParameter.medianRadius': '半徑',
    'effectParameter.operateOnAlpha': '在 Alpha 通道上運算',
    'effectParameter.sharpenAmount': '銳利化量',
    'effectParameter.embossDirection': '方向',
    'effectParameter.relief': '起伏',
    'effectParameter.embossContrast': '對比度',
    'effectParameter.embossBlend': '與原始影像混合',
    'effectParameter.invertEdges': '反轉',
    'effectParameter.edgesBlend': '與原始影像混合',
    'effectParameter.horizontalBlocks': '水平區塊',
    'effectParameter.verticalBlocks': '垂直區塊',
    'effectParameter.sharpColors': '銳利化顏色',
    'effectParameter.tileCenter': '拼貼中心',
    'effectParameter.tileWidth': '拼貼寬度',
    'effectParameter.tileHeight': '拼貼高度',
    'effectParameter.tileOutputWidth': '輸出寬度',
    'effectParameter.tileOutputHeight': '輸出高度',
    'effectParameter.tileMirrors': '鏡像邊緣',
    'effectParameter.tilePhase': '相位',
    'effectParameter.tilePhaseAcross': '水平位移',
    'effectParameter.irisShape': '形狀',
    'effectParameter.irisRoundness': '圓度',
    'effectParameter.irisAspectRatio': '長寬比',
    'effectParameter.irisRotation': '旋轉',
    'effectParameter.irisDiffractionFringe': '繞射條紋',
    'effectParameter.irisSoftness': '邊緣柔和度',
    'effectParameter.irisAberration': '色差',
    'effectParameter.irisEdgeColor': '邊緣色彩',
    'effectParameter.blurMapLayer': '模糊圖圖層',
    'effectParameter.blurMapChannel': '模糊圖通道',
    'effectParameter.blurFocalDistance': '模糊焦距',
    'effectParameter.invertBlurMap': '反轉模糊圖',
    'effectParameter.highlightGain': '亮部增益',
    'effectParameter.highlightThreshold': '亮部臨界值',
    'effectParameter.highlightSaturation': '亮部飽和度',
    'effectParameter.highlightPreserve': '保留亮部色彩',
    'effectParameter.useLinearWorkingSpace': '使用線性工作空間',
    'effectParameter.lowCut': '低切',
    'effectParameter.highCut': '高切',
    'effectParameter.lowGain': '低頻',
    'effectParameter.highGain': '高頻',
    'effectParameter.threshold': '臨界值',
    'effectParameter.ratio': '比率',
    'effectParameter.attack': '起音時間',
    'effectParameter.release': '釋音時間',
    'effectParameter.makeup': '補償增益',
    'effectParameter.rgbInputBlack': '輸入黑色',
    'effectParameter.rgbInputWhite': '輸入白色',
    'effectParameter.rgbGamma': 'Gamma',
    'effectParameter.rgbOutputBlack': '輸出黑色',
    'effectParameter.rgbOutputWhite': '輸出白色',
    'effectParameter.redInputBlack': '紅色輸入黑色',
    'effectParameter.redInputWhite': '紅色輸入白色',
    'effectParameter.redGamma': '紅色 Gamma',
    'effectParameter.redOutputBlack': '紅色輸出黑色',
    'effectParameter.redOutputWhite': '紅色輸出白色',
    'effectParameter.greenInputBlack': '綠色輸入黑色',
    'effectParameter.greenInputWhite': '綠色輸入白色',
    'effectParameter.greenGamma': '綠色 Gamma',
    'effectParameter.greenOutputBlack': '綠色輸出黑色',
    'effectParameter.greenOutputWhite': '綠色輸出白色',
    'effectParameter.blueInputBlack': '藍色輸入黑色',
    'effectParameter.blueInputWhite': '藍色輸入白色',
    'effectParameter.blueGamma': '藍色 Gamma',
    'effectParameter.blueOutputBlack': '藍色輸出黑色',
    'effectParameter.blueOutputWhite': '藍色輸出白色',
    'effectParameter.alphaInputBlack': 'Alpha 輸入黑色',
    'effectParameter.alphaInputWhite': 'Alpha 輸入白色',
    'effectParameter.alphaGamma': 'Alpha Gamma',
    'effectParameter.alphaOutputBlack': 'Alpha 輸出黑色',
    'effectParameter.alphaOutputWhite': 'Alpha 輸出白色',
    'effectParameter.rgbCurve': 'RGB',
    'effectParameter.redCurve': '紅色',
    'effectParameter.greenCurve': '綠色',
    'effectParameter.blueCurve': '藍色',
    'effectParameter.alphaCurve': 'Alpha',
    'effectParameter.changeColorView': '檢視',
    'effectParameter.hueTransform': '色相變換',
    'effectParameter.lightnessTransform': '亮度變換',
    'effectParameter.saturationTransform': '飽和度變換',
    'effectParameter.invertChannel': '通道',
    'effectParameter.invertBlend': '與原始影像混合',
    'effectParameter.greyReds': '紅色',
    'effectParameter.greyYellows': '黃色',
    'effectParameter.greyGreens': '綠色',
    'effectParameter.greyCyans': '青色',
    'effectParameter.greyBlues': '藍色',
    'effectParameter.greyMagentas': '洋紅',
    'effectParameter.greyIsTinted': '色調',
    'effectParameter.greyTintColor': '色調顏色',
    'effectParameter.photoFilterGlass': '濾鏡',
    'effectParameter.photoFilterColor': '顏色',
    'effectParameter.photoFilterDensity': '密度',
    'effectParameter.vibranceAmount': '自然飽和度',
    'effectParameter.vibranceSaturation': '飽和度',
    'effectParameter.inkMethod': '方法',
    'effectParameter.redsCyan': '紅色中的青色',
    'effectParameter.redsMagenta': '紅色中的洋紅',
    'effectParameter.redsYellow': '紅色中的黃色',
    'effectParameter.redsBlack': '紅色中的黑色',
    'effectParameter.yellowsCyan': '黃色中的青色',
    'effectParameter.yellowsMagenta': '黃色中的洋紅',
    'effectParameter.yellowsYellow': '黃色中的黃色',
    'effectParameter.yellowsBlack': '黃色中的黑色',
    'effectParameter.greensCyan': '綠色中的青色',
    'effectParameter.greensMagenta': '綠色中的洋紅',
    'effectParameter.greensYellow': '綠色中的黃色',
    'effectParameter.greensBlack': '綠色中的黑色',
    'effectParameter.cyansCyan': '青色中的青色',
    'effectParameter.cyansMagenta': '青色中的洋紅',
    'effectParameter.cyansYellow': '青色中的黃色',
    'effectParameter.cyansBlack': '青色中的黑色',
    'effectParameter.bluesCyan': '藍色中的青色',
    'effectParameter.bluesMagenta': '藍色中的洋紅',
    'effectParameter.bluesYellow': '藍色中的黃色',
    'effectParameter.bluesBlack': '藍色中的黑色',
    'effectParameter.magentasCyan': '洋紅中的青色',
    'effectParameter.magentasMagenta': '洋紅中的洋紅',
    'effectParameter.magentasYellow': '洋紅中的黃色',
    'effectParameter.magentasBlack': '洋紅中的黑色',
    'effectParameter.whitesCyan': '白色中的青色',
    'effectParameter.whitesMagenta': '白色中的洋紅',
    'effectParameter.whitesYellow': '白色中的黃色',
    'effectParameter.whitesBlack': '白色中的黑色',
    'effectParameter.neutralsCyan': '中間調中的青色',
    'effectParameter.neutralsMagenta': '中間調中的洋紅',
    'effectParameter.neutralsYellow': '中間調中的黃色',
    'effectParameter.neutralsBlack': '中間調中的黑色',
    'effectParameter.blacksCyan': '黑色中的青色',
    'effectParameter.blacksMagenta': '黑色中的洋紅',
    'effectParameter.blacksYellow': '黑色中的黃色',
    'effectParameter.blacksBlack': '黑色中的黑色',
    'effectParameter.takenMatte': '從圖層取得遮罩',
    'effectParameter.mattedBy': '用於遮罩',
    'effectParameter.invertMatte': '反轉遮罩',
    'effectParameter.matteCutsTheOriginal': '將遮罩與原始影像合成',
    'effectParameter.premultiplyMatte': '預乘遮罩圖層',
    'effectParameter.takeAlphaFrom': '取得 Alpha',
    'effectParameter.takeRedFrom': '取得紅色',
    'effectParameter.takeGreenFrom': '取得綠色',
    'effectParameter.takeBlueFrom': '取得藍色',
    'effectParameter.minimaxOperation': '操作',
    'effectParameter.minimaxRadius': '半徑',
    'effectParameter.bulgeWidth': '水平半徑',
    'effectParameter.bulgeDown': '垂直半徑',
    'effectParameter.bulgeCenter': '凸出中心',
    'effectParameter.bulgeHeight': '凸出高度',
    'effectParameter.taperRadius': '錐形半徑',
    'effectParameter.sphereRadius': '半徑',
    'effectParameter.sphereCenter': '球面中心',
    'effectParameter.twirlAngle': '角度',
    'effectParameter.twirlRadius': '旋轉扭曲半徑',
    'effectParameter.twirlCenter': '旋轉扭曲中心',
    'effectParameter.transformAnchor': '錨點',
    'effectParameter.transformPosition': '位置',
    'effectParameter.uniformScale': '統一縮放',
    'effectParameter.scaleHeight': '縮放高度',
    'effectParameter.scaleWidth': '縮放寬度',
    'effectParameter.skew': '傾斜',
    'effectParameter.skewAxis': '傾斜軸',
    'effectParameter.transformRotation': '旋轉',
    'effectParameter.transformOpacity': '不透明度',
    'effectParameter.pinAllEdges': '固定所有邊緣',
    'effectParameter.pinUpperLeft': '左上',
    'effectParameter.pinUpperRight': '右上',
    'effectParameter.pinLowerLeft': '左下',
    'effectParameter.pinLowerRight': '右下',
    'effectParameter.displacementLayer': '置換圖層',
    'effectParameter.displacedAcrossBy': '用於水平置換',
    'effectParameter.mostAcross': '最大水平置換',
    'effectParameter.displacedDownBy': '用於垂直置換',
    'effectParameter.mostDown': '最大垂直置換',
    'effectParameter.wrapPixelsAround': '像素回繞',
    'effectParameter.magnifyShape': '形狀',
    'effectParameter.magnifyCenter': '中心',
    'effectParameter.magnification': '放大率',
    'effectParameter.magnifyLink': '連結',
    'effectParameter.magnifySize': '大小',
    'effectParameter.magnifyFeather': '羽化',
    'effectParameter.magnifyOpacity': '不透明度',
    'effectParameter.magnifyBlend': '混合模式',
    'effectParameter.meshRows': '列數',
    'effectParameter.meshColumns': '欄數',
    'effectParameter.mesh': '扭曲網格',
    'effectParameter.mirrorCenter': '反射中心',
    'effectParameter.mirrorAngle': '反射角度',
    'effectParameter.shiftCenterTo': '將中心轉換為',
    'effectParameter.offsetBlend': '與原始影像混合',
    'effectParameter.fieldOfView': '視野 (FOV)',
    'effectParameter.reverseLensDistortion': '反轉鏡頭扭曲',
    'effectParameter.fovOrientation': 'FOV 方向',
    'effectParameter.viewCenter': '檢視中心',
    'effectParameter.polarInterpolation': '內插',
    'effectParameter.polarConversion': '轉換類型',
    'effectParameter.rippleRadius': '半徑',
    'effectParameter.rippleCenter': '波紋中心',
    'effectParameter.rippleConversion': '轉換類型',
    'effectParameter.rippleSpeed': '波形速度',
    'effectParameter.rippleWidth': '波形寬度',
    'effectParameter.rippleHeight': '波形高度',
    'effectParameter.ripplePhase': '波紋相位',
    'effectParameter.warpStyle': '變形樣式',
    'effectParameter.warpAxis': '變形軸',
    'effectParameter.warpBend': '彎曲',
    'effectParameter.horizontalDistortion': '水平扭曲',
    'effectParameter.verticalDistortion': '垂直扭曲',
    'effectParameter.waveType': '波浪類型',
    'effectParameter.waveHeight': '波形高度',
    'effectParameter.waveWidth': '波形寬度',
    'effectParameter.waveDirection': '方向',
    'effectParameter.waveSpeed': '波形速度',
    'effectParameter.displacement': '置換',
    'effectParameter.displaceAmount': '總量',
    'effectParameter.displaceSize': '大小',
    'effectParameter.displacePinning': '固定',
    'effectParameter.wavePinning': '固定',
    'effectParameter.wavePhase': '相位',
    'effectParameter.minimaxChannel': '通道',
    'effectParameter.minimaxDirection': '方向',
    'effectParameter.dontShrinkEdges': '不要收縮邊緣',
    'effectParameter.colorToChange': '要變更的顏色',
    'effectParameter.matchingTolerance': '比對容許度',
    'effectParameter.matchingSoftness': '比對柔和度',
    'effectParameter.matchColors': '比對顏色',
    'effectParameter.invertColorCorrectionMask': '反轉顏色校正遮罩',
    'effectParameter.changeFrom': '自',
    'effectParameter.changeTo': '至',
    'effectParameter.changeWhat': '變更',
    'effectParameter.changeBy': '變更方式',
    'effectParameter.hueTolerance': '色相容許度',
    'effectParameter.lightnessTolerance': '亮度容許度',
    'effectParameter.saturationTolerance': '飽和度容許度',
    'effectParameter.changeSoftness': '柔和度',
    'effectParameter.viewCorrectionMatte': '檢視校正遮罩',
    'effectParameter.arithmeticOperator': '運算子',
    'effectParameter.redValue': '紅色值',
    'effectParameter.greenValue': '綠色值',
    'effectParameter.blueValue': '藍色值',
    'effectParameter.clipResultValues': '裁剪結果值',
    'effectParameter.mixRedRed': '紅色 - 紅色',
    'effectParameter.mixRedGreen': '紅色 - 綠色',
    'effectParameter.mixRedBlue': '紅色 - 藍色',
    'effectParameter.mixRedConstant': '紅色 - 常數',
    'effectParameter.mixGreenRed': '綠色 - 紅色',
    'effectParameter.mixGreenGreen': '綠色 - 綠色',
    'effectParameter.mixGreenBlue': '綠色 - 藍色',
    'effectParameter.mixGreenConstant': '綠色 - 常數',
    'effectParameter.mixBlueRed': '藍色 - 紅色',
    'effectParameter.mixBlueGreen': '藍色 - 綠色',
    'effectParameter.mixBlueBlue': '藍色 - 藍色',
    'effectParameter.mixBlueConstant': '藍色 - 常數',
    'effectParameter.monochrome': '單色',
    'effectParameter.amountToDecolor': '去色數量',
    'effectParameter.colorToLeave': '要保留的顏色',
    'effectParameter.leaveTolerance': '容許度',
    'effectParameter.edgeSoftness': '邊緣柔和度',
    'effectParameter.toneHighlights': '亮部',
    'effectParameter.toneMidtones': '中間調',
    'effectParameter.toneShadows': '陰影',
    'effectParameter.toneBlend': '與原始影像混合',
    'effectParameter.mapGradient': '漸層',
    'effectParameter.mapGradientBlend': '與原始影像混合',
    'effectParameter.lumaKeyType': '鍵控類型',
    'effectParameter.lumaThreshold': '臨界值',
    'effectParameter.lumaTolerance': '容許度',
    'effectParameter.lumaThin': '薄化邊緣',
    'effectParameter.lumaFeather': '羽化邊緣',
    'effectParameter.unmultLifts': '移除顏色遮罩',
    'effectParameter.patternAnchor': '錨點',
    'effectParameter.patternSizeFrom': '大小依據',
    'effectParameter.patternCorner': '邊角',
    'effectParameter.patternWidth': '寬度',
    'effectParameter.patternHeight': '高度',
    'effectParameter.patternFeatherWidth': '羽化寬度',
    'effectParameter.patternFeatherHeight': '羽化高度',
    'effectParameter.patternColor': '顏色',
    'effectParameter.patternOpacity': '不透明度',
    'effectParameter.patternBlend': '混合模式',
    'effectParameter.gridBorder': '邊界',
    'effectParameter.gridInverted': '反轉格線',
    'effectParameter.circleCenter': '中心',
    'effectParameter.circleRadius': '半徑',
    'effectParameter.circleEdge': '邊緣',
    'effectParameter.circleEdgeRadius': '邊緣半徑',
    'effectParameter.circleThickness': '厚度',
    'effectParameter.circleFeatherOuter': '羽化外側邊緣',
    'effectParameter.circleFeatherInner': '羽化內側邊緣',
    'effectParameter.circleInverted': '反轉圓形',
    'effectParameter.vignetteCenter': '中心',
    'effectParameter.vignetteWidth': '寬度',
    'effectParameter.vignetteHeight': '高度',
    'effectParameter.vignetteFeather': '羽化',
    'effectParameter.fourPoint1': '點 1',
    'effectParameter.fourColor1': '顏色 1',
    'effectParameter.fourPoint2': '點 2',
    'effectParameter.fourColor2': '顏色 2',
    'effectParameter.fourPoint3': '點 3',
    'effectParameter.fourColor3': '顏色 3',
    'effectParameter.fourPoint4': '點 4',
    'effectParameter.fourColor4': '顏色 4',
    'effectParameter.fourBlend': '混合',
    'effectParameter.fourJitter': '抖動',
    'effectParameter.beamStart': '起始點',
    'effectParameter.beamEnd': '結束點',
    'effectParameter.beamLength': '長度',
    'effectParameter.beamTime': '時間',
    'effectParameter.beamStartThickness': '起始厚度',
    'effectParameter.beamEndThickness': '結束厚度',
    'effectParameter.beamSoftness': '柔和度',
    'effectParameter.insideColor': '內部顏色',
    'effectParameter.outsideColor': '外部顏色',
    'effectParameter.beamInDepth': '3D 透視',
    'effectParameter.overOriginal': '在原始影像上合成',
    'effectParameter.ellipseCenter': '中心',
    'effectParameter.ellipseWidth': '寬度',
    'effectParameter.ellipseHeight': '高度',
    'effectParameter.ellipseThickness': '厚度',
    'effectParameter.sourceOpacity': '來源不透明度',
    'effectParameter.solidColor': '顏色',
    'effectParameter.solidOpacity': '不透明度',
    'effectParameter.solidBlend': '混合模式',
    'effectParameter.unmultSoftness': '柔和度',
    'effectParameter.unmultWhite': '白色階',
    'effectParameter.unmultBlack': '黑色階',
    'effectParameter.unmultGround': '背景顏色',
    'effectParameter.mapBlackTo': '將黑色對應至',
    'effectParameter.mapWhiteTo': '將白色對應至',
    'effectParameter.amountToTint': '著色數量',
    'effectParameter.fillColor': '顏色',
    'effectParameter.fillOpacity': '不透明度',
    'effectParameter.rampStart': '漸層起點',
    'effectParameter.rampStartColor': '起始顏色',
    'effectParameter.rampEnd': '漸層終點',
    'effectParameter.rampEndColor': '結束顏色',
    'effectParameter.rampShape': '漸層形狀',
    'effectParameter.rampScatter': '漸層散射',
    'effectParameter.rampBlend': '與原始影像混合',
    'effectParameter.effectOpacity': '效果不透明度',
    'effectParameter.maskShape': '建立類型',
    'effectParameter.maskDraw': '建立',
    'effectParameter.maskMode': '模式',
    'effectParameter.maskInverted': '反轉',
    'effectParameter.maskCenter': '中心',
    'effectParameter.maskWidth': '寬度',
    'effectParameter.maskHeight': '高度',
    'effectParameter.maskRotation': '旋轉',
    'effectParameter.maskPath': '路徑',
    'effectParameter.maskFeather': '遮罩羽化',
    'effectParameter.maskOpacity': '遮罩不透明度',
    'effectParameter.maskExpansion': '遮罩擴展',
    'effectParameter.cellKind': '細胞圖樣',
    'effectParameter.cellInverted': '反轉',
    'effectParameter.cellContrast': '對比',
    'effectParameter.cellOverflow': '溢位',
    'effectParameter.cellDisperse': '分散',
    'effectParameter.cellSize': '大小',
    'effectParameter.cellOffset': '偏移',
    'effectParameter.linesCenter': '中心',
    'effectParameter.linesWidth': '寬度',
    'effectParameter.linesHeight': '高度',
    'effectParameter.linesCount': '數量',
    'effectParameter.lineThickness': '厚度',
    'effectParameter.lineRandomness': '雜亂',
    'effectParameter.lineTaper': '漸細',
    'effectParameter.linesAngle': '角度',
    'effectParameter.linesLength': '長度',
    'effectParameter.linesSpacing': '間距',
    'effectParameter.linesOffset': '偏移',
    'effectParameter.halftoneShape': '形狀',
    'effectParameter.halftoneSize': '大小',
    'effectParameter.halftoneAngle': '角度',
    'effectParameter.halftoneOffset': '偏移',
    'effectParameter.halftoneInk': '油墨',
    'effectParameter.dotColor': '顏色',
    'effectParameter.groundColor': '背景顏色',
    'effectParameter.groundOpacity': '背景不透明度',
    'effectParameter.fractalType': '碎形類型',
    'effectParameter.noiseInverted': '反轉',
    'effectParameter.noiseContrast': '對比',
    'effectParameter.noiseBrightness': '亮度',
    'effectParameter.noiseOverflow': '溢位',
    'effectParameter.noiseRotation': '旋轉',
    'effectParameter.noiseUniformScaling': '等比縮放',
    'effectParameter.noiseScale': '縮放',
    'effectParameter.noiseScaleWidth': '縮放寬度',
    'effectParameter.noiseScaleHeight': '縮放高度',
    'effectParameter.turbulenceOffset': '位移（湍流）',
    'effectParameter.perspectiveOffset': '透視位移',
    'effectParameter.complexity': '複雜度',
    'effectParameter.subInfluence': '子影響 (%)',
    'effectParameter.subScaling': '子縮放',
    'effectParameter.subRotation': '子旋轉',
    'effectParameter.subOffset': '子位移',
    'effectParameter.evolution': '演化',
    'effectParameter.cycleEvolution': '循環演化',
    'effectParameter.cycle': '循環（旋轉次數）',
    'effectParameter.randomSeed': '隨機種子',
    'effectParameter.noiseAmount': '雜訊數量',
    'effectParameter.useColorNoise': '使用彩色雜訊',
    'effectParameter.chokeMatte': '內縮遮罩',
    'effectParameter.edgeThickness': '邊緣厚度',
    'effectParameter.lightAngle': '光源角度',
    'effectParameter.lightColor': '光源顏色',
    'effectParameter.lightIntensity': '光源強度',
    'effectParameter.geometricSoftness1': '幾何柔和度 1',
    'effectParameter.choke1': '內縮 1',
    'effectParameter.greyLevelSoftness1': '灰階柔和度 1',
    'effectParameter.geometricSoftness2': '幾何柔和度 2',
    'effectParameter.choke2': '內縮 2',
    'effectParameter.greyLevelSoftness2': '灰階柔和度 2',
    'effectParameter.shadowColor': '陰影顏色',
    'effectParameter.shadowOpacity': '不透明度',
    'effectParameter.shadowDirection': '方向',
    'effectParameter.shadowDistance': '距離',
    'effectParameter.shadowSoftness': '柔和度',
    'effectParameter.lightSource': '光源',
    'effectParameter.projectionDistance': '投影距離',
    'effectParameter.shadowRender': '算圖',
    'effectParameter.colorInfluence': '顏色影響',
    'effectParameter.shadowOnly': '僅陰影',
    'effectParameter.glowBasedOn': '光暈依據',
    'effectParameter.glowThreshold': '光暈臨界值',
    'effectParameter.glowRadius': '光暈半徑',
    'effectParameter.glowIntensity': '光暈強度',
    'effectParameter.compositeOriginal': '合成原始影像',
    'effectParameter.glowOperation': '光暈運算',
    'effectParameter.glowColors': '光暈顏色',
    'effectParameter.colorLooping': '顏色循環',
    'effectParameter.colorLoops': '循環次數',
    'effectParameter.colorPhase': '顏色相位',
    'effectParameter.glowMidpoint': 'A 和 B 中點',
    'effectParameter.glowColorA': '顏色 A',
    'effectParameter.glowColorB': '顏色 B',
    'effectParameter.glowDimensions': '光暈方向',
    'effectParameter.posterizeLevel': '色階',
    'effectParameter.blurLayer': '模糊圖層',
    'effectParameter.maximumBlur': '最大模糊',
    'effectParameter.invertBlur': '反轉模糊',
    'effectParameter.textureLayer': '紋理圖層',
    'effectParameter.lightDirection': '燈光方向',
    'effectParameter.edgeType': '邊緣類型',
    'effectParameter.edgeColor': '邊緣色彩',
    'effectParameter.edgeBorder': '邊框',
    'effectParameter.edgeSharpness': '邊緣銳利度',
    'effectParameter.fractalInfluence': '碎形影響',
    'effectParameter.edgeScale': '縮放',
    'effectParameter.edgeStretch': '延展寬度或高度',
    'effectParameter.textureContrast': '紋理對比度',
    'effectParameter.thresholdLevel': '色階',
    'effectParameter.irisCenter': '光圈中心',
    'effectParameter.irisPoints': '光圈點',
    'effectParameter.irisOuter': '外徑',
    'effectParameter.irisUsesInner': '使用內徑',
    'effectParameter.irisInner': '內徑',
    'effectParameter.irisTurn': '旋轉',
    'effectParameter.irisFeather': '羽化',
    'effectParameter.wipeCompletion': '轉場完成',
    'effectParameter.wipeSoftness': '轉場柔和度',
    'effectParameter.gradientLayer': '漸層圖層',
    'effectParameter.invertGradient': '反轉漸層',
    'effectParameter.wipeAngle': '擦除角度',
    'effectParameter.wipeFeather': '羽化',
    'effectParameter.wipeStart': '起始角度',
    'effectParameter.wipeCenter': '擦除中心',
    'effectParameter.wipeWay': '擦除',
    'effectParameter.blindsDirection': '方向',
    'effectParameter.blindsWidth': '寬度',
    'effectParameter.shadowRedBalance': '陰影紅色平衡',
    'effectParameter.shadowGreenBalance': '陰影綠色平衡',
    'effectParameter.shadowBlueBalance': '陰影藍色平衡',
    'effectParameter.midtoneRedBalance': '中間調紅色平衡',
    'effectParameter.midtoneGreenBalance': '中間調綠色平衡',
    'effectParameter.midtoneBlueBalance': '中間調藍色平衡',
    'effectParameter.highlightRedBalance': '亮部紅色平衡',
    'effectParameter.highlightGreenBalance': '亮部綠色平衡',
    'effectParameter.highlightBlueBalance': '亮部藍色平衡',
    'effectParameter.preserveLuminosity': '保留明度',
    'effectParameter.hlsHue': '色相',
    'effectParameter.hlsLightness': '亮度',
    'effectParameter.hlsSaturation': '飽和度',
    'effectParameter.exposureChannels': '通道',
    'effectParameter.masterExposure': '曝光度',
    'effectParameter.masterOffset': '偏移量',
    'effectParameter.masterGammaCorrection': 'Gamma 校正',
    'effectParameter.redExposure': '紅色曝光度',
    'effectParameter.redOffset': '紅色偏移量',
    'effectParameter.redGammaCorrection': '紅色 Gamma 校正',
    'effectParameter.greenExposure': '綠色曝光度',
    'effectParameter.greenOffset': '綠色偏移量',
    'effectParameter.greenGammaCorrection': '綠色 Gamma 校正',
    'effectParameter.blueExposure': '藍色曝光度',
    'effectParameter.blueOffset': '藍色偏移量',
    'effectParameter.blueGammaCorrection': '藍色 Gamma 校正',
    'effectParameter.bypassLinearLight': '略過線性光轉換',
    'effectParameter.blackStretch': '黑色延展',
    'effectParameter.redPedestal': '紅色基底',
    'effectParameter.redGain': '紅色增益',
    'effectParameter.greenPedestal': '綠色基底',
    'effectParameter.greenGain': '綠色增益',
    'effectParameter.bluePedestal': '藍色基底',
    'effectParameter.blueGain': '藍色增益',
    'effectChoice.basic': '基本',
    'effectChoice.clip': '裁切',
    'effectChoice.softClamp': '柔和固定',
    'effectChoice.wrapBack': '反繞',
    'effectChoice.bulge': '凸出',
    'effectChoice.twist': '扭轉',
    'effectChoice.verticalDisplacement': '垂直置換',
    'effectChoice.horizontalDisplacement': '水平置換',
    'effectChoice.roughen': '粗糙化',
    'effectChoice.roughenColor': '粗糙化色彩',
    'effectChoice.cut': '剪裁',
    'effectChoice.spiky': '尖刺',
    'effectChoice.rusty': '生鏽',
    'effectChoice.rustyColor': '生鏽色彩',
    'effectChoice.photocopy': '影印',
    'effectChoice.photocopyColor': '影印色彩',
    'effectChoice.turbulent': '湍流',
    'effectChoice.bubbles': '氣泡',
    'effectChoice.crystals': '晶體',
    'effectChoice.plates': '板狀',
    'effectChoice.pillow': '枕狀',
    'effectChoice.tubular': '管狀',
    'effectChoice.dots': '圓點',
    'effectChoice.diamonds': '菱形',
    'effectChoice.lines': '線條',
    'effectChoice.oneColor': '單色',
    'effectChoice.pictureColors': '影像顏色',
    'effectChoice.cyanMagentaYellow': 'CMY',
    'effectChoice.ridged': '山脊',
    'effectChoice.correctedLayer': '校正後的圖層',
    'effectChoice.colorCorrectionMask': '顏色校正遮罩',
    'effectChoice.usingRgb': '使用 RGB',
    'effectChoice.usingHue': '使用色相',
    'effectChoice.usingChroma': '使用色度',
    'effectChoice.changeHue': '色相',
    'effectChoice.changeHueLightness': '色相和亮度',
    'effectChoice.changeHueSaturation': '色相和飽和度',
    'effectChoice.changeHueLightnessSaturation': '色相、亮度和飽和度',
    'effectChoice.rgb': 'RGB',
    'effectChoice.hls': 'HLS',
    'effectChoice.hue': '色相',
    'effectChoice.lightness': '亮度',
    'effectChoice.saturation': '飽和度',
    'effectChoice.yiq': 'YIQ',
    'effectChoice.inPhaseChrominance': '同相色度',
    'effectChoice.quadratureChrominance': '正交色度',
    'effectChoice.fullOn': '全開',
    'effectChoice.fullOff': '全關',
    'effectChoice.full': '完全',
    'effectChoice.half': '一半',
    'effectChoice.off': '關閉',
    'effectChoice.regularShadow': '一般',
    'effectChoice.glassEdge': '玻璃邊緣',
    'effectChoice.warming85': '暖色濾鏡 (85)',
    'effectChoice.warmingLba': '暖色濾鏡 (LBA)',
    'effectChoice.warming81': '暖色濾鏡 (81)',
    'effectChoice.cooling80': '冷色濾鏡 (80)',
    'effectChoice.coolingLbb': '冷色濾鏡 (LBB)',
    'effectChoice.cooling82': '冷色濾鏡 (82)',
    'effectChoice.redGlass': '紅',
    'effectChoice.orangeGlass': '橘紅',
    'effectChoice.yellowGlass': '黃',
    'effectChoice.greenGlass': '綠',
    'effectChoice.cyanGlass': '青',
    'effectChoice.blueGlass': '藍',
    'effectChoice.violetGlass': '紫',
    'effectChoice.magentaGlass': '洋紅',
    'effectChoice.sepiaGlass': '深褐',
    'effectChoice.deepRedGlass': '深紅',
    'effectChoice.deepBlueGlass': '深藍',
    'effectChoice.deepEmeraldGlass': '翡翠綠',
    'effectChoice.deepYellowGlass': '深黃',
    'effectChoice.underwaterGlass': '水下',
    'effectChoice.customGlass': '自訂',
    'effectChoice.settingToColor': '設定為顏色',
    'effectChoice.transformingToColor': '變換為顏色',
    'effectChoice.keyColors': '主色',
    'effectChoice.keepColors': '保持顏色',
    'effectChoice.horizontalAndVertical': '水平和垂直',
    'effectChoice.horizontal': '水平',
    'effectChoice.vertical': '垂直',
    'effectChoice.minimum': '最小值',
    'effectChoice.maximum': '最大值',
    'effectChoice.bitsAnd': '與',
    'effectChoice.bitsOr': '或',
    'effectChoice.bitsXor': '互斥或',
    'effectChoice.blockAbove': '上界',
    'effectChoice.blockBelow': '下界',
    'effectChoice.slice': '限制',
    'effectChoice.minimumThenMaximum': '先最小值再最大值',
    'effectChoice.diagonal': '對角',
    'effectChoice.asymmetric': '不對稱',
    'effectChoice.symmetric': '對稱',
    'effectChoice.warpArc': '弧形',
    'effectChoice.warpArcLower': '下弧形',
    'effectChoice.warpArcUpper': '上弧形',
    'effectChoice.warpArch': '弓形',
    'effectChoice.warpBulge': '凸出',
    'effectChoice.warpShellLower': '下貝殼形',
    'effectChoice.warpShellUpper': '上貝殼形',
    'effectChoice.warpFlag': '旗幟',
    'effectChoice.warpWave': '波形',
    'effectChoice.warpFish': '魚形',
    'effectChoice.warpRise': '上升',
    'effectChoice.warpFisheye': '魚眼',
    'effectChoice.warpInflate': '膨脹',
    'effectChoice.warpTwist': '扭轉',
    'effectChoice.warpSqueeze': '擠壓',
    'effectChoice.sine': '正弦',
    'effectChoice.squareWave': '正方形',
    'effectChoice.sawtooth': '鋸齒',
    'effectChoice.circle': '圓形',
    'effectChoice.semicircle': '半圓形',
    'effectChoice.uncircle': '非圓形',
    'effectChoice.noise': '雜色',
    'effectChoice.smoothNoise': '平滑雜色',
    'effectChoice.clockwise': '順時針',
    'effectChoice.keyOutBrighter': '去除較亮的區域',
    'effectChoice.keyOutDarker': '去除較暗的區域',
    'effectChoice.keyOutSimilar': '去除亮度相似的區域',
    'effectChoice.keyOutDissimilar': '去除亮度不同的區域',
    'effectChoice.offWhite': '白色',
    'effectChoice.cornerPoint': '邊角點',
    'effectChoice.widthSlider': '寬度滑桿',
    'effectChoice.widthAndHeightSliders': '寬度和高度滑桿',
    'effectChoice.edgeRadius': '邊緣半徑',
    'effectChoice.edgeThickness': '厚度',
    'effectChoice.edgeThicknessByRadius': '厚度 * 半徑',
    'effectChoice.edgeFeatherByRadius': '厚度和羽化 * 半徑',
    'effectChoice.magnifyCircle': '圓形',
    'effectChoice.magnifySquare': '正方形',
    'effectChoice.linkSize': '大小至放大率',
    'effectChoice.linkSizeAndFeather': '大小和羽化至放大率',
    'effectChoice.rectToPolar': '矩形到極線',
    'effectChoice.polarToRect': '極線到矩形',
    'effectChoice.offBlack': '黑色',
    'effectChoice.counterclockwise': '逆時針',
    'effectChoice.both': '兩者',
    'effectChoice.allEdges': '全部邊緣',
    'effectChoice.center': '置中',
    'effectChoice.leftEdge': '左側邊緣',
    'effectChoice.topEdge': '頂部邊緣',
    'effectChoice.rightEdge': '右側邊緣',
    'effectChoice.bottomEdge': '底部邊緣',
    'effectChoice.horizontalEdges': '水平邊緣',
    'effectChoice.verticalEdges': '垂直邊緣',
    'effectChoice.maximumThenMinimum': '先最大值再最小值',
    'effectChoice.color': '顏色',
    'effectChoice.alphaAndColor': 'Alpha 和顏色',
    'effectChoice.black': 'Black',
    'effectChoice.replicate': 'Replicate',
    'effectChoice.reflect': 'Reflect',
    'effectChoice.wrapAround': 'Wrap Around',
    'effectChoice.spin': '旋轉',
    'effectChoice.zoom': '縮放',
    'effectChoice.linearRamp': '線性漸層',
    'effectChoice.radialRamp': '放射狀漸層',
    'effectChoice.best': '最佳',
    'effectChoice.draft': '草稿',
    'effectChoice.triangle': '三角形',
    'effectChoice.square': '正方形',
    'effectChoice.pentagon': '五邊形',
    'effectChoice.hexagon': '六邊形',
    'effectChoice.heptagon': '七邊形',
    'effectChoice.octagon': '八邊形',
    'effectChoice.nonagon': '九邊形',
    'effectChoice.rect': '矩形',
    'effectChoice.ellipse': '橢圓',
    'effectChoice.regularPolygon': '正多邊形',
    'effectChoice.polygon': '多邊形',
    'effectChoice.lasso': '套索',
    'effectChoice.add': '相加',
    'effectChoice.subtract': '相減',
    'effectChoice.intersect': '交集',
    'effectChoice.decagon': '十邊形',
    'effectChoice.luminance': '明亮度',
    'effectChoice.red': '紅色',
    'effectChoice.green': '綠色',
    'effectChoice.blue': '藍色',
    'effectChoice.alpha': 'Alpha',
    'effectChoice.alphaChannel': 'Alpha 通道',
    'effectChoice.colorChannels': '顏色通道',
    'effectChoice.masterChannel': '主要',
    'effectChoice.individualChannels': '個別通道',
    'effectChoice.onTop': '上方',
    'effectChoice.behind': '後方',
    'effectChoice.none': '無',
    'effectChoice.operationNormal': '正常',
    'effectChoice.inkRelative': '相對',
    'effectChoice.inkAbsolute': '絕對',
    'effectChoice.operationAdd': '相加',
    'effectChoice.operationMultiply': '色彩增值',
    'effectChoice.operationScreen': '濾色',
    'effectChoice.operationOverlay': '覆蓋',
    'effectChoice.operationSoftLight': '柔光',
    'effectChoice.operationHardLight': '實光',
    'effectChoice.operationDarken': '變暗',
    'effectChoice.operationLighten': '變亮',
    'effectChoice.operationDifference': '差異化',
    'effectChoice.operationHue': '色相',
    'effectChoice.operationSaturation': '飽和度',
    'effectChoice.operationColor': '顏色',
    'effectChoice.operationLuminosity': '明度',
    'effectChoice.operationColorDodge': '加亮顏色',
    'effectChoice.operationColorBurn': '加深顏色',
    'effectChoice.operationExclusion': '排除',
    'effectChoice.originalColors': '原始顏色',
    'effectChoice.abColors': 'A 和 B 顏色',
    'effectChoice.sawtoothAB': '鋸齒 A>B',
    'effectChoice.sawtoothBA': '鋸齒 B>A',
    'effectChoice.triangleABA': '三角形 A>B>A',
    'effectChoice.triangleBAB': '三角形 B>A>B',
    'selectionMode.replace': '新選取範圍',
    'selectionMode.add': '新增到選取範圍',
    'selectionMode.subtract': '從選取範圍減去',
    'selectionMode.intersect': '與選取範圍相交',
    'shortcutAction.file-save': '儲存',
    'shortcutAction.file-save-as': '另存新檔',
    'shortcutAction.layer-visibility-solo': '獨奏目前圖層',
    'shortcutAction.canvas-zoom-in': '放大',
    'shortcutAction.canvas-zoom-out': '縮小',
    'cutCommands': '鏡頭指令',
    'cutEndLine': '鏡頭時長',
    'shortcutAction.cut-new': '新增鏡頭',
    'shortcutAction.cut-rename': '重新命名鏡頭',
    'shortcutAction.cut-settings': '鏡頭人員',
    'shortcutAction.effect-presets-manage': '管理預設集',
    'shortcutAction.effects-from-project': '從其他專案匯入',
    'shortcutAction.cut-end-line': '鏡頭時長',
    'cutOwnSetting': '鏡頭設定',
    'mediaActions': '媒體操作',
    'mediaPoolEmpty': '沒有媒體',
    'mediaRename': '重新命名媒體',
    'mediaPlace': '放置',
    'mediaRelink': '重新連結',
    'mediaReadAgain': '從檔案重新整理',
    'mediaMissingCount': '找不到 {n} 個媒體檔案',
    'mediaFindInFolder': '在資料夾中尋找',
    'mediaRelinkFound': '在 {n} 個中找到 {m} 個。要重新連結嗎？',
    'mediaRemove': '刪除媒體',
    'mediaNewFolder': '新增資料夾',
    'mediaSortByName': '依名稱排序',
    'mediaRenameFolder': '重新命名資料夾',
    'mediaDeleteFolder': '刪除資料夾',
    'mediaFolderUp': '向上一級',
    'mediaRegisterInProject': '收入專案檔案',
    'mediaExportOriginal': '原樣',
    'mediaExportWavNoAudio': '此素材沒有可匯出的音訊。',
    'mediaExportWavUnread': '音訊未能讀取，因此沒有寫出檔案。',
    'mediaCarriedState': '在專案內',
    'mediaReferencedState': '連結',
    'mediaViewPresets': '預設集檢視',
    'mediaViewIcons': '圖示檢視',
    'mediaViewList': '清單檢視',
    'mediaLength': '時長',
    'mediaVideoFacts': '影片資訊',
    'mediaAudioFacts': '音訊資訊',
    'mediaKindOfLayer': '類型',
    'mediaSyncLayerName': '圖層名稱',
    'mediaStart': '開始',
    'mediaEnd': '結束',
    'mediaPagesTemplate': '{n}頁',
    'drawnPointsTemplate': '{n} 個點',
    'mediaPresetMenu': '放置預設集',
    'mediaPresetSpan': '開始 · 結束',
    'mediaPresetTitleTemplate': '放置預設集 — {name}',
    'mediaSync': '同步到預設集',
    'mediaSyncTitleTemplate': '同步 — {name}',
    'mediaSyncFields': '要對齊的項 — 預設集值',
    'mediaSyncPlacesTemplate': '要對齊的位置 — 使用中 {total} 處中不同 {parting} 處',
    'mediaSyncSame': '相同',
    'mediaSyncApplyTemplate': '套用（{n}）',
    'mediaSyncApplyAll': '全部套用',
    'mediaSyncApplyAllTemplate': '全部套用（{n}）',
    'mediaMono': '單聲道',
    'mediaStereo': '立體聲',
    'mediaChannelsTemplate': '{n}聲道',
    'projectLegacyAssetsFolder':
        '此專案旁邊仍有 {name} 資料夾。它已不再被寫入 — 儲存一次後，其中的媒體會進入專案檔案，之後即可刪除該資料夾。',
    'mediaRemoveInUse': '正在使用中。仍要刪除嗎？放置的圖層/影格將被刪除。',
    'mediaUsesHeading': '使用位置',
    'mediaOpenInViewer': '在檢視器中開啟',
    'mediaOpenInSubViewer': '在副檢視器中開啟',
    'mediaViewerEmpty': '暫無可檢視的內容',
    'mediaViewerOpenFile': '開啟檔案',
    'mediaViewerCloseFile': '關閉檔案',
    'mediaViewerLoadFailed': '無法讀取此檔案。',
    'mediaViewerCutTooLarge': '超出記憶體允許量，無法以原尺寸裁切。',
    'mediaViewerCannotDisplay': '此類媒體暫時無法檢視。',
    'mediaViewerNoPdfRenderer': '此版本沒有 PDF 轉譯器 — 無法顯示 PDF 頁面。',
    'mediaViewerNoVideoDecoder': '此版本沒有影片解碼器 — 無法顯示影片。',
    'mediaViewerNoCodecTemplate':
        '此影片為 {codec} 格式，本裝置無法讀取。轉換為 H.264（4:2:0、8 位元）的 MP4 後即可開啟。',
    'mediaViewerHevcExtension': '安裝 Microsoft Store 中的「HEVC 視訊延伸模組」後也可開啟。',
    'mediaViewerNoAudioDecoder': '無法讀取此聲音 — 沒有可顯示的波形。',
    'mediaViewerSwap': '與另一個檢視器互換',
    'unsupportedFileTitle': '不支援的檔案',
    'unsupportedFileMessageTemplate': '檢測到不支援的檔案。可用格式：{kinds}。',
    'mediaViewerRegisterAsset': '新增到媒體',
    'panelMediaViewer': '檢視器',
    'panelMediaViewerSub': '副檢視器',
    'panelCanvas': '畫布',
    'panelColor': '顏色',
    'colorViewWheel': '色輪',
    'colorViewSquare': '方形',
    'colorViewRgb': 'RGB 滑桿',
    'colorViewHsv': 'HSV 滑桿',
    'transportIn': '入點',
    'transportOut': '出點',
    'transportToStart': '回到開頭',
    'transportToEnd': '跳到結尾',
    'transportLoop': '循環',
    'transportOnce': '播放一次',
    'transportPrevFrame': '上一影格',
    'transportNextFrame': '下一影格',
    'colorRecent': '最近',
    'colorBackgroundSwap': '背景色（點按交換）',
    'paletteViewCompact': '緊湊檢視',
    'paletteViewCards': '卡片檢視',
    'paletteNew': '新增調色盤',
    'paletteNumberedTemplate': '調色盤 {n}',
    'paletteMakeDefault': '設為預設',
    'paletteDuplicate': '複製',
    'paletteExport': '匯出',
    'paletteBroughtTemplate': '已新增調色盤「{name}」。',
    'paletteDeleteTitle': '刪除調色盤',
    'paletteDeleteTemplate': '要刪除調色盤「{name}」嗎？',
    'paletteRemoveCurrent': '移除目前的顏色',
    'paletteLock': '鎖定調色盤',
    'paletteMore': '更多',
    'penPressureTitle': '筆壓',
    'brushDynamicsTitle': '影響來源',
    'curveSourcePressure': '筆壓',
    'curveSourceTilt': '傾斜',
    'curveSourceSpeed': '速度',
    'curveSourceRandom': '隨機',
    'curveMinimum': '最小值',
    'curveMaximum': '最大值',
    'curveTiltFlat': '水平',
    'curveTiltUpright': '垂直',
    'onionCurrentDrawing': '目前畫面',
    'audioLevelMeter': '音訊位準表',
    'panelColorPalette': '色票',
    'panelMedia': '媒體',
    'panelOnionSkin': '洋蔥皮',
    'panelStopwatch': '秒表',
    'panelShiage': '上色收尾',
    'shiageView': '顯示',
    'shiageOneColour': '畫面單色顯示',
    'shiageOneColourSwatch': '顯示色',
    'shiagePaper': '取代紙張顏色',
    'shiagePaperSwatch': '取代的紙張顏色',
    'shiageCheck': '檢查',
    'shiageSemiTransparent': '半透明像素',
    'shiageTraceColours': '殘留的描線原色',
    'shiageColours': '使用的顏色',
    'shiageGaps': '標出縫隙',
    'shiageGapThickness': '縫隙粗細',
    'shiageFaintColours': '半透明顏色 {n} 種',
    'panelEffects': '效果',
    'panelLayers': '圖層',
    'layersViewAll': '顯示所有賽璐珞',
    'layersViewNow': '顯示目前賽璐珞',
    'layersOrderDown': '從上到下',
    'layersOrderUp': '從下到上',
    'layersPicturesNone': '無縮圖',
    'layersPicturesMedium': '中縮圖',
    'layersPicturesLarge': '大縮圖',
    'railCollapseCels': '折疊賽璐珞',
    'railExpandCels': '展開賽璐珞',
    'stopwatchStart': '開始',
    'stopwatchStop': '停止',
    'stopwatchLap': '計次',
    'stopwatchReset': '重設',
    'stopwatchApply': '套用到區塊',
    'stopwatchTimecode': '時間碼',
    'panelToolSize': '工具大小',
    'toolSizeAlreadyThere': '該大小已存在。',
    'panelStoryboard': '分鏡',
    'panelTimeline': '時間軸',
    'timelines': '時間軸',
    'cuts': '鏡頭',
    'timelineNumberedTemplate': '時間軸 {n}',
    'timelineNew': '新增時間軸',
    'timelineRename': '重新命名時間軸',
    'timelineDuplicate': '複製時間軸',
    'timelineDelete': '刪除時間軸',
    'panelTimesheet': '攝影表',
    'panelConte': '分鏡用紙',
    'panelEnvelope': '卡袋',
    'commonRegister': '註冊',
    'commonNameField': '名稱',
    'copyNameTemplate': '{name} 副本',
    'tipRegisterTitle': '註冊為筆尖',
    'panelToolLibrary': '工具庫',
    'panelCollapseRegion': '摺疊',
    'panelNewGroup': '新增面板群組',
    'panelRegionWidth': '區域寬度',
    'panelExpandRegion': '展開',
    'panelToolSettings': '工具設定',
    'panelTools': '工具',
    'onionBeforeTint': '之前色調',
    'onionAfterTint': '之後色調',
    'onionGhostColorHelp': '殘影的著色方式',
    'onionPegCountHelp': '一格所計的單位',
    'onionPlacementHelp': '殘影的位置',
    'onionStepBlocks': '區塊',
    'onionStepBlocksDrawings': '區塊（畫面）',
    'onionStepFrames': '影格',
    'onionModeColors': '顏色',
    'onionModeImages': '畫面',
    'onionPlacementOnTop': '最上層',
    'onionPlacementInPlace': '原位',
    'onionPegBeforeTemplate': '之前 {n}',
    'onionPegAfterTemplate': '之後 {n}',
    'shortcutTitle': '鍵盤快速鍵',
    'shortcutResetPreset': '重設預設集',
    'shortcutResetPresetTemplate': '要重設預設集「{name}」的按鍵嗎？所做的變更將會遺失。',
    'shortcutFileImportedTemplate':
        '已將 {taken} 個快速鍵匯入新預設集「{preset}」（{skipped} 個無對應）。',
    'shortcutPresets': '預設集',
    'shortcutPresetNew': '新增預設集',
    'shortcutPresetNameEmpty': '預設集名稱不能為空。',
    'shortcutPresetDelete': '刪除預設集',
    'shortcutPresetRename': '重新命名預設集',
    'shortcutPresetDuplicate': '複製預設集',
    'shortcutPresetExport': '匯出預設集',
    'shortcutPresetBroughtTemplate': '已新增快速鍵預設集「{name}」。',
    'shortcutPresetDeleteTemplate': '要刪除預設集「{name}」嗎？',
    'shortcutFileUnreadableTemplate': '{name}：此檔案中沒有可讀取的快速鍵。',
    'shortcutResetToDefault': '恢復預設',
    'shortcutUnassign': '移除快速鍵',
    'shortcutRecordNew': '錄製新快速鍵',
    'shortcutRecordOver': '變更此快速鍵',
    'shortcutTouch': '觸控捷徑',
    'shortcutSearch': '搜尋動作',
    'shortcutSearchByKey': '搜尋快速鍵',
    'shortcutSearchByKeyClear': '清除快速鍵搜尋',
    'shortcutBoardKorean': '韓國',
    'shortcutFilterClear': '清除篩選',
    'shortcutFoundTemplate': '{what} — {n} 項',
    'shortcutSoughtKeyTemplate': '按鍵 {key}',
    'shortcutConflictBanner': '有動作共用同一按鍵 — 醒目標示的綁定發生衝突。',
    'shortcutClashKeepTemplate': '僅將{key}指派給{name} — 從{others}移除',
    'shortcutRecordingHint': '請按鍵…（Esc 取消）',
    'playbackMode': '播放方式',
    'playbackModeSkipFrames': '略過影格',
    'playbackModeEveryPicture': '所有影格',
    'playbackModeRenderFirst': '播放前算圖',
    'playbackDroppedCount': '略過 {n} 格',
    'playbackDroppedCountOne': '略過 {n} 格',
    'playbackSilentCount': '{n}個音訊無法播放',
    'playbackSilentCountOne': '{n}個音訊無法播放',
    'playbackOutputRefused': '沒有聲音 — 無法開啟輸出裝置。',
    'soundCannotPlay.missing': '無法播放 — 檔案不存在。',
    'soundCannotPlay.notReadYet': '暫時無法播放 — 無法讀取檔案（雲端副本可能仍在下載）。',
    'soundCannotPlay.format': '無法播放 — 沒有能讀取此格式的解碼器。',
    'soundCannotPlay.conform': '無法播放 — 播放用的轉換失敗。',
    'soundCannotPlay.deviceRate': '無法播放 — 無法轉換為輸出的取樣率。',
    'playbackStop': '停止',
    'sheetPreviousPage': '上一頁',
    'sheetNextPage': '下一頁',
    'sheetPageDrag': '頁面（拖曳）',
    'autosaveTitle': '自動儲存',
    'autosaveEvery': '間隔',
    'autosaveSectionHelp': '每隔一段時間儲存專案，當機或電量耗盡最多只損失這段時間的工作。',
    'autosaveSwitchHelp': '關閉後，專案只在儲存時才會改變；一旦當機，此後的工作將全部遺失。',
    'appContainerTitle': '應用程式容器',
    'appContainerHelp':
        '應用程式儲存在專案檔案之外的內容：設定與筆尖、匯入時帶進來且尚未被任何一次儲存吸收的媒體與音訊，以及一份診斷記錄。',
    'commonMinutesShort': ' 分鐘',
    'exExport': '匯出',
    'exAddToQueue': '加入佇列',
    'exImage': '影像',
    'exVideo': '影片',
    'exCels': '賽璐珞',
    'exSimpleCels': '簡易賽璐珞',
    'exAeScript': 'AE 腳本',
    'exFormat': '格式',
    'exOptions': '選項',
    'exNaming': '命名',
    'exScope': '範圍',
    'exQuality': '品質',
    'exCodec': '轉碼器',
    'exBitrate': '位元率',
    'exChannels': '通道',
    'exCompression': '壓縮',
    'exAlpha': 'Alpha',
    'exAlphaStraight': '直接',
    'exAlphaPremultiplied': '預乘',
    'exWebpLossless': '無損',
    'exWebpLossy': '有損',
    'exAudio': '音訊',
    'exHandOverDeclined': '未交出，匯出的結果已捨棄。',
    'exHandOverPending': '匯出的結果尚未交出。',
    'exHandOverPickAgain': '重新選擇',
    'exHandOverDiscard': '捨棄',
    'exSavePreset': '儲存預設集',
    'exPresetNameEmpty': '預設集名稱不能為空。',
    'exBaseName': '基礎名稱',
    'exSuffix': '字尾',
    'exSuffixLabel': '工序標籤',
    'exSuffixTip': '檔案名稱末尾的字元。選工序標籤時，每種修正加上各自的字母，原素材不加。例：A1e.png、A1.png',
    'exPrefix': '字首',
    'exLayDirection': '在此畫上套用指示',
    'exLayGuides': '參考線',
    'exCelFormat': '賽璐珞格式',
    'exTimesheetFormat': '攝影表格式',
    'exEnvelopeFormat': '卡袋格式',
    'exVideoFormat': '影片格式',
    'exWrittenCount': '{n}張',
    'exWrittenCountOne': '{n}張',
    'noticeExportNoPicture': '此賽璐珞沒有已開啟的畫',
    'noticeExportNotPlaced': '此畫未放在時間軸上',
    'noticeExportSameName': '同名的列已匯出此畫',
    'exShare': '分享',
    'noticeShareDidNotOpen': '未能開啟分享視窗',
    'noticeShareTooMany': '檔案過多，無法一次交給分享視窗',
    'exDigits': '位數',
    'exApplyLayerFx': '圖層 FX',
    'exMuxSeMix': '將 SE 混音封裝進影片',
    'exXdtsInk': '墨水輸出',
    'exTdtsNewFile': '新檔案',
    'exTdtsAsTab': '現有檔案的分頁',
    'exTabTakenTitle': '已有同名分頁',
    'exTabTakenBody': '所選檔案中已有「{tab}」分頁。要取代它，還是另外新增？',
    'exTabAddAnother': '另外新增',
    'xdtsViewerSheetTemplate': 'XDTS Viewer {paper} {seconds}秒',
    'exLabel': '標籤',
    'exApply': '套用',
    'exKinds': '匯出種類',
    'exLayerFilter': '圖層',
    'exSelBase': '基準',
    'exCelsLayersOut': '要匯出的圖層',
    'exSelAttach': '附屬',
    'exSelSheet': '僅攝影表',
    'exSelDirection': '指示',
    'exSelCustom': '自訂',
    'exPaperLabel': '用紙',
    'exTakeLatest': '最新',
    'exFolders': '建立資料夾',
    'exNameParts': '命名',
    'exFoldersTip': '為每個所選名稱建立一個資料夾並寫入其中，依 專案 › 鏡頭 › 圖層 形成巢狀。例：專案/鏡頭/A/A1.png',
    'exNamePartsTip': '把所選名稱寫進檔名：專案_鏡頭_ 之後是圖層名緊接賽璐珞編號。例：專案_鏡頭_A1.png',
    'exCutFolderHeld': '範圍為專案時，每個鏡頭都建一個資料夾。',
    'exTarget': '對象',
    'exLayer': '圖層',
    'exCelCount': '{n}張',
    'exCelCountOne': '{n}張',
    'exUnnamedCels': '有 {n} 張賽璐珞未命名，不會匯出',
    'exUnnamedCelsOne': '有 {n} 張賽璐珞未命名，不會匯出',
    'exProject': '專案',
    'exCut': '鏡頭',
    'exWhite': '白色',
    'exBlack': '黑色',
    'exBackground': '背景',
    'exOnScreen': '畫面顯示',
    'exStratumPaper': '用紙',
    'exStratumForm': '格式',
    'exStratumContent': '文字',
    'exStratumPicture': '畫面',
    'exStratumInk': '墨水',
    'exLeftOutOfTheFile': '部分內容未能儲存到檔案中。',
    'exNoCels': '（無賽璐珞）',
    'exNoCuts': '（無鏡頭）',
    'exPresets': '預設集',
    'exQueue': '佇列',
    'exSize': '尺寸',
    'exCelSize': '賽璐珞尺寸',
    'exCutSize': '鏡頭尺寸',
    'exRealSheet': '實際紙張',
    'imNotTvpp': '該檔案無法作為 TVPaint 專案讀取。',
    'imNotClip': '該檔案無法作為 CLIP STUDIO PAINT 檔案讀取。',
    'imLeftBehind': '部分內容未能依原樣匯入。',
    'imWarningCount': '{n} 條警告',
    'imWarningCountOne': '{n} 條警告',
    'imFileUnreadable': '無法讀取該檔案——如果檔案在雲端，請稍後重試。',
    'imNotFoundTemplate': '未找到：{path}',
    'importWarning.stagedCopy': '因無法就地讀取，已透過暫時副本開啟——看到此提示請告知。',
    'importWarning.soundMissing': '此位置沒有聲音檔案：{path}',
    'importWarning.celUnreadable': '{file}：無法讀取該畫面——{detail}',
    'importWarning.fileUnreadable': '{file}：無法讀取檔案——{detail}',
    'importWarning.celLeftOutUnread': '{place}：未能讀取，已略過',
    'importWarning.soundLeftOutUnread': '{name}：音訊未能讀取，已略過',
    'importWarning.frameLeftOutRefused': '{place}：顯示卡未能繪製，已略過',
    'importWarning.psdBitDepth': '{depth} 位元文件已降為 8 位元。',
    'importWarning.psdVectorMask': '{name}：已忽略向量遮罩。',
    'importWarning.psdExtraChannels': '已忽略文件的額外通道。',
    'importWarning.psd32Bit': '不支援 32 位元預測通道資料。',
    'importWarning.psdDuotone': '雙色調以灰階讀取。',
    'importWarning.psdMultichannel': '多通道依其第一個通道的灰階讀取。',
    'importWarning.psdIndexedNoPalette': '無調色盤的索引顏色以灰階讀取。',
    'importWarning.psdCmyk': 'CMYK 在無描述檔的情況下轉為 RGB——顏色會偏移。',
    'importWarning.psdLab': 'Lab 在無描述檔的情況下轉為 RGB——顏色會偏移。',
    'importWarning.clippingNotApplied': '{name}：未套用剪裁遮罩。',
    'importWarning.layerEffectsNotApplied': '{name}：未套用圖層效果。',
    'importWarning.layerMaskNotApplied': '{name}：未套用圖層遮罩。',
    'importWarning.trackMatteNotApplied': '{name}：未套用軌道遮罩。',
    'importWarning.passThroughNotApplied': '{name}：未套用「穿透」。',
    'importWarning.lockNotImported': '{name}：已解除鎖定後匯入。',
    'importWarning.borderTypeAsRepeatEdgePixels':
        '{name}：After Effects 中沒有 Border Type 的 Reflect 與 Wrap Around，已以「重複邊緣像素」匯出。',
    'importWarning.borderTypeAsBlack':
        '{name}：After Effects 的方向性模糊與放射狀模糊沒有 Border Type，已以 Black 匯出。',
    'importWarning.maskModeAsItOpens':
        '{name}：After Effects 無法為遮罩的模式與反轉設定關鍵影格，已以第一個影格的值匯出。',
    'importWarning.gradientMapAsTritone':
        '{name}：After Effects 的「三色調」只有三種顏色，漸層對應已按兩端和中間的顏色匯出。',
    'importWarning.lensBlurAsHardAndWhite':
        '{name}：After Effects 的「相機鏡頭模糊」沒有邊緣柔和度、色差和保留亮部色彩，已去除這些匯出。',
    'importWarning.vignetteAsCircle':
        '{name}：After Effects 的「圓形」只有一個半徑，暈映的橢圓已匯出為圓形。',
    'importWarning.tdtsHasNoSuchTerm': '{name}：TDTS 中沒有指示「{term}」的編號，未寫入。',
    'importWarning.tdtsHasTermByStrength':
        '{name}：TDTS 中的「{term}」只依強度（弱・中・強）區分，未選強度的沒有寫入。',
    'importWarning.tdtsHasNoWritingBeside': '{name}：TDTS 沒有位置寫指示旁的文字與 A→B，未寫入。',
    'importWarning.tdtsHandedOverLacks': '{name}：所選檔案中沒有該鏡頭的攝影表，已匯出為新檔案。',
    'importWarning.xdtsTermToeiLacks':
        '{name}：東映數位攝影表的清單中沒有指示「{term}」，在該軟體中會顯示為沒有名稱的淡入淡出。',
    'importWarning.xdtsTermToeiHasByStrength':
        '{name}：東映數位攝影表中的「{term}」只依強度（弱・中・強）區分，未選強度的在該軟體中會顯示為沒有名稱的淡入淡出。',
    'importWarning.psdBlend': '{name}：混合模式「{mode}」沒有對應項——已設為正常。',
    'importWarning.folderNoCutNumber': '資料夾名中找不到鏡頭編號。',
    'importWarning.tvpMuted': '{file}：該軌道處於靜音——聲音仍然連結。',
    'importWarning.tvpBlend': '{name}：混合模式「{mode}」在 Anicel 中沒有對應項——以正常匯入。',
    'importWarning.tvppHoldNoDrawing': '{name}：第 {frame} 影格的保持沒有可承接的畫。',
    'importWarning.tvppChunkBroken': '片段 {n}：區塊鏈在 @{at} 處中斷——其後的資料被捨棄。',
    'importWarning.clipRead': '檔案的一部分無法讀取：{detail}',
    'importWarning.clipLightTable': '透光桌上的 {count} 張參考圖未匯入。',
    'importWarning.clipFps': '各時間軸的影格速率不同——專案採用第一條時間軸的 {fps} fps。',
    'importWarning.clipUnplaced': '{name}：有 {count} 張賽璐珞不在任何時間軸上——未匯入。',
    'importWarning.clipNoSuchCel': '{name}：有 {count} 個關鍵影格指向資料夾中不存在的賽璐珞。',
    'importWarning.clipCelLayers':
        '{name}：賽璐珞中的圖層，與其他賽璐珞同名的依名稱、其餘依由上而下的位置分成各列——各自的名稱和資料夾不保留。',
    'importWarning.clipSpread':
        '{name}：在 {count} 張賽璐珞中，資料夾的不透明度或混合模式分給了其中的每個圖層——圖層重疊處看起來可能不同。',
    'importWarning.clipLineOrder':
        '{name}：在 {count} 張賽璐珞中，兩個圖層的疊放順序與 CLIP STUDIO 相反——圖層重疊處看起來可能不同。',
    'importWarning.clipVector': '{name}：向量圖層——已用圓頭筆繪製；筆刷的形狀和質感未能保留。',
    'importWarning.clipVectorUnread': '{name}：{count} 條無法讀取的向量線——未繪製。',
    'importWarning.clipSound': '{name}：未匯入聲音圖層。',
    'importWarning.clipSoundMissing': '{name}：檔案中沒有它的聲音——不播放。',
    'importWarning.clipSoundSpeed': '{name}：CLIP STUDIO 以其他速度播放——這裡以原速播放。',
    'importWarning.clipSoundVolume': '{name}：音量在片段中途變化——已設為片段開始時的音量。',
    'importWarning.clipCurve': '{name}：部分關鍵影格使用了無法讀取的內插——其間以直線移動。',
    'importWarning.unsupportedLayerKind': '{name}：不支援此圖層類型。',
    'importWarning.clipBlend': '{name}：混合模式 {mode} 沒有對應項——已設為正常。',
    'importWarning.clipNotColour': '{name}：灰階或單色圖層——未繪製。',
    'importWarning.clipTransform': '{name}：未套用圖片的縮放或旋轉。',
    'importWarning.clipTextUnread': '{name}：無法讀取設定的文字——未匯入。',
    'importWarning.clipTextAlign':
        '{name}：本應用程式無法排出的行對齊——依 CLIP STUDIO 繪製的樣子顯示，編輯後以統一的對齊重新排版。',
    'importWarning.clipTextSpacing':
        '{name}：行距不均——依 CLIP STUDIO 繪製的樣子顯示，編輯後以均勻行距重新排版。',
    'importWarning.clipTextDistorted':
        '{name}：變形的文字——依 CLIP STUDIO 繪製的樣子顯示，編輯後去掉變形重新排版。',
    'importWarning.clipTextSetHere':
        '{name}：由本應用程式排版的文字——檔案中沒有 CLIP STUDIO 繪製的影像，或無法讀取。',
    'importWarning.brushPackUnreadable': '無法將此檔案讀取為 Anicel 筆刷檔案。',
    'importWarning.brushPackNotOurs': '此檔案不是 Anicel 筆刷檔案。',
    'importWarning.brushPackNewer':
        '此筆刷檔案由更新版本的 Anicel 寫入（格式 {version}）；此版本最多讀取到 {readable}。',
    'importWarning.brushPackEmpty': '此筆刷檔案中沒有筆刷。',
    'importWarning.brushPackDamaged': '此筆刷檔案已損壞，無法讀取。',
    'importWarning.abrTooShort': '檔案太短，不是 ABR 檔案。',
    'importWarning.abrOldVersion':
        '尚不支援 ABR 版本 {version}（Photoshop 6 時代）；請用新版 Photoshop 重新儲存筆刷。',
    'importWarning.abrUnknownVersion': '不支援的 ABR 檔案（版本 {version}）。',
    'importWarning.abrCorruptSection': 'ABR 區段長度已損壞。',
    'importWarning.abrNoBrushes': '在 ABR 檔案中未找到筆刷。',
    'importWarning.sutUnreadable': '此檔案不是可讀取的 CLIP STUDIO 筆刷（{error}）。',
    'importWarning.sutNoBrushData': '在此檔案中未找到 CLIP STUDIO 筆刷資料。',
    'importWarning.brushNothingImportable': '檔案中沒有可匯入的筆刷。',
    'importWarning.tvpxNoPanel': '在此檔案中未找到 TVPaint 自訂面板。',
    'fileType.anicel': 'Anicel 專案',
    'fileType.wav': 'WAV 音訊',
    'fileType.anibrush': 'Anicel 筆刷',
    'fileType.anipreset': 'Anicel 預設集',
    'fileType.anisettings': 'Anicel 設定',
    'exclusionReason.processSubfolder': '工序子資料夾（封存）',
    'exclusionReason.unrecognized': '無法識別',
    'exclusionReason.excludedName': '被排除的名稱',
    'exclusionReason.memoText': '備註文字',
    'exclusionReason.insertionLettersOff': '插入字母已關閉',
    'exFrameCount': '{n}影格',
    'exFrameCountOne': '{n}影格',
    'exPageCount': '{n}頁',
    'exPageCountOne': '{n}頁',
    'exFileCount': '{n}個檔案',
    'exFileCountOne': '{n}個檔案',
    'exJobCount': '{n}個工作',
    'exJobCountOne': '{n}個工作',
    'exContePageCount': '分鏡稿{n}頁',
    'exContePageCountOne': '分鏡稿{n}頁',
    'exCancelledAfterTemplate': '匯出{count}後已取消。',
    'exCancelledVideoTemplate': '匯出{count}後已取消（已保留部分影片）。',
    'exCancelled': '匯出已取消。',
    'exDoneTemplate': '已匯出{count}。',
    'exDoneSkippedTemplate': '已匯出{count}（略過{skipped}個空白）。',
    'exDoneFileTemplate': '已匯出 {name}。',
    'exDoneVideoTemplate': '已匯出影片（{count}）。',
    'exDoneConteDocumentTemplate': '已匯出 {name}（{count}）。',
    'exNothingInFrame': '沒有可匯出的內容（空影格）。',
    'exFailedTemplate': '匯出失敗：{error}',
    'exQueueRestTemplate': '佇列：已完成{count}{failed}{rest}。',
    'exQueueFailedTemplate': '，{n}個失敗',
    'exQueueRestKept': '，其餘保留',
    'exFileLabel': '檔案',
    'exOrderAsksFirst': '先指定位置，再匯出',
    'exOrderAsksAfter': '匯出後再指定位置',
    'exOrderAsksFirstOffDrive': '先指定位置，再匯出 · 無法匯出到 Google 雲端硬碟',
    'exSeMuxedTemplate': 'SE 已封裝 · {codec}',
    'exVectorPdf': '向量 PDF',
    'exFxOn': 'FX 開',
    'exFxOff': 'FX 關',
    'exFxBasic': 'FX 僅基礎',
    'exFxBasicOnly': '僅基礎',
    'exTabSequence': '序列',
    'exSizeCamera': '攝影機',
    'exSizeCanvas': '畫布',
    'exPageImage': '頁面影像',
    'exSaveCurrent': '+ 儲存目前設定',
    'exRenderQueue': '算圖佇列',
    'exRenderAll': '全部算圖',
    'exJobQueued': '排隊中',
    'exJobDone': '完成',
    'exJobFailed': '失敗',
    'exJobCancelled': '已取消',
    'exJobTemplate': '工作 {id} · {tab}',
    'exIncludeAll': '全部',
    'exCutsIncludedTemplate': '{n} / {total} 個鏡頭',
    'exNeedsFfmpeg': '需要本機 PATH 中有 FFmpeg。',
    'exCheckingEncoders': '正在檢查本機的編碼器…',
    'exNotInThisBuild': '此版本尚不可用。',
    'exBitrateAuto': '自動',
    'exGifPalette': '減色',
    'exGifColors': '顏色數',
    'exGifDither': '遞色',
    'exGifLoop': '循環',
    'exGifOctree': '八叉樹',
    'exGifNeural': '神經網路',
    'exGifBlackWhite': '黑白',
    'exGifForever': '無限',
    'exGifPlays': '{n}次',
    'exGifPlaysOne': '{n}次',
    'exCanvasTemplate': '畫布 {size}',
    'exCanvasPerCut': '畫布（依鏡頭）',
    'imImport': '匯入',
    'imKeepSuffix': '記住字尾',
    'imKeepSuffixOfTemplate': '記住字尾「{letters}」',
    'imSuffixIsTemplate': '字尾「{letters}」= {correction}',
    'imSelectAll': '全選',
    'imFile': '檔案',
    'imInto': '放入',
    'imFit': '符合',
    'imModified': '修改時間',
    'imSize': '大小',
    'imResolution': '解析度',
    'imExcluded': '已排除',
    'imPlaceTitleTemplate': '放置 — {name}',
    'imModeKeep': '內嵌',
    'imModeReference': '連結',
    'imBake': '點陣化',
    'imOptions': '選項',
    'imBundle': '群組',
    'imEmptyBundle': '空群組',
    'imBundleCountTemplate': '{n} 個群組',
    'imBundleRows': '{n} 列',
    'imBundleRowsOne': '{n} 列',
    'imBundleNumber': '編號',
    'imLetOutOfBundle': '解散群組',
    'imIntoThatCutTemplate': '現有鏡頭 {name}',
    'imIntoOneOfThoseCutsTemplate': '{count} 個中第 {place} 個鏡頭 {name}',
    'imIntoNewCutTemplate': '新鏡頭 {name}',
    'imIntoCutsNewFolder': '目前鏡頭的新資料夾',
    'imIntoMediaNewFolder': '媒體的新資料夾',
    'imFolderHasNoFileTemplate': '{name}：這個資料夾底下沒有直接存放的檔案。',
    'imPictureAndSound': '畫面 + 聲音',
    'imPictureOnly': '僅畫面',
    'imSoundOnly': '僅聲音',
    'imRunSpanTemplate': '{first}–{last}（{n}張）',
    'imRateTitleTemplate': '影片 {movie} · 專案 {project}',
    'imRateBody': '影片與專案的速度略有不同。要對齊哪一方？',
    'imRateKeepTemplate': '保持 {project}',
    'imRateKeepTipTemplate': '畫面與聲音保持一致，與影片的影格約每 {seconds} 秒錯開 1 格。',
    'imRateFitMovieTemplate': '將影片對齊到 {project}',
    'imRateFitSoundTemplate': '將聲音對齊到 {project}',
    'imRateFitTipPictureAndSound': '依專案速度（相差0.1%）重寫影片的畫面和聲音後匯入。與影片的影格逐一對齊。',
    'imRateFitTipPicture': '依專案速度（相差0.1%）重寫影片的畫面後匯入。與影片的影格逐一對齊。',
    'imRateFitTipSound': '依專案速度（相差0.1%）重寫影片的聲音後匯入。與影片的影格逐一對齊。',
    'imRateTakeTemplate': '將專案設為 {movie}',
    'imRateTakeTipTemplate': '將專案改為 {movie}。聲音保持其時間。',
    'commonOn': '開',
    'commonOff': '關',
    'imFitOriginal': '原始尺寸',
    'imFitContain': '保持比例拉伸',
    'imFitStretch': '忽略比例拉伸',
    'imIntoNewLayer': '新圖層',
    'imIntoSeRow': 'SE 列',
    'imIntoBlankCels': '空白賽璐珞',
    'imIntoRowCellTemplate': '{row} · 第{frame}格',
    'imIntoNewCut': '新鏡頭',
    'imIntoNewProject': '新增專案',
    'imPsdMerge': '合併圖層',
    'imPsdExpand': '保留圖層',
    'imNoSource': '未選擇來源',
    'imOnlyPicked': '僅所選檔案',
    'imWithTheirRuns': '連同序列',
    'imAddFiles': '加入檔案',
    'imAddFolder': '加入資料夾',
    'imFileCountTemplate': '{n} 個檔案',
    'imStatusImporting': '正在匯入…',
    'imStatusNothing': '沒有匯入任何內容。',
    'imStepRecoding': '正在重新編碼裁切後的影片…',
    'imStepWritingSpan': '正在將裁切的範圍寫入檔案…',
    'imStepReading': '正在讀取檔案…',
    'imStepCarrying': '正在將檔案內嵌到專案…',
    'imStepRasterizing': '正在點陣化為賽璐珞…',
    'imUnreadableTemplate': '{name}：無法讀取檔案。',
    'imLacksPictureTemplate': '{name}：該檔案沒有第 {number} 張圖片。',
    'imPagesFailedTemplate': '{name}：{n} 頁轉譯失敗 — 這些頁保持空白。',
    'imFramesFailedTemplate': '{name}：{n} 格解碼失敗 — 這些格保持空白。',
    'imNoPdfRendererTemplate': '{name}：此版本沒有 PDF 轉譯器。',
    'imCouldNotImportTemplate': '{name}：無法匯入。',
    'imPsdNoLayersTemplate': '{name}：沒有可展開的圖層 — 請以合併方式匯入。',
    'imKeepExplain': '專案檔案以壓縮方式儲存這些檔案；原檔案保持不變。',
    'imReferenceExplain': '檔案保留在原處，專案指向它們。',
    'imLinkNeedsAPath': '此檔案沒有資料夾路徑，是以複本讀入的，無法連結 — 請從裝置儲存空間中選擇。',
    'mpFileMissing': '檔案缺失 — 請重新連結',
    'mpInUseOnTimeline': '在時間軸中使用',
    'mpNameEmpty': '媒體名稱不能為空。',
    'exCameraTemplate': '攝影機 {size}',
    'toolBrush': '筆刷',
    'toolEraser': '橡皮擦',
    'toolEyedropper': '滴管',
    'toolFill': '填充',
    'toolText': '文字',
    'toolShape': '形狀',
    'textToolSelectedText': '所選文字',
    'textToolDeleteText': '刪除文字',
    'textToolLetters': '字元',
    'textToolBox': '文字框',
    'textToolFont': '字型',
    'textToolSize': '大小',
    'textToolTracking': '字距',
    'textToolBold': '粗體',
    'textToolItalic': '斜體',
    'textToolUnderline': '底線',
    'textToolStrikethrough': '刪除線',
    'textToolColor': '顏色',
    'textToolOutline': '描邊',
    'textToolOutlineWidth': '描邊粗細',
    'textToolAlign': '對齊',
    'textToolAlignLeft': '左',
    'textToolAlignCenter': '置中',
    'textToolAlignRight': '右',
    'textToolCentreAcross': '水平置中',
    'textToolCentreDown': '垂直置中',
    'textToolBoxWidth': '框寬度',
    'textToolWidthAuto': '自動',
    'textToolWidthFixed': '固定',
    'textToolLineHeight': '行距',
    'textToolLetterWidth': '水平縮放',
    'textToolSkew': '傾斜',
    'textToolBackground': '背景',
    'textToolIntoDrawing': '點陣化',
    'textToolWriting': '文字方向',
    'textToolWritingLines': '橫排',
    'textToolWritingColumns': '直排',
    'textToolAlignTop': '上',
    'textToolAlignBottom': '下',
    'textToolFontImport': '匯入字型檔案',
    'textToolFontDelete': '刪除字型',
    'textToolFontsOfProject': '此專案的字型',
    'textToolFontsOfDevice': '此裝置的字型',
    'textToolFontTakeOut': '從專案中移除',
    'textToolFontStaysOnThisDevice': '此字型不允許嵌入可編輯的文件，在其他裝置上開啟時會變成其他字型。',
    'textToolFontNotOnThisDevice': '此裝置上沒有該字型，因此以其他字型顯示。',
    'textToolFontUnreadable': '無法將該檔案讀取為字型。',
    'textToolFontIsTheApps': '該字型已內建於應用程式中。',
    'textToolFontNotKept': '無法儲存該字型。',
    'toolSelect': '選擇',
    'toolTransform': '變形',
    'toolShapeFill': '形狀填充',
    'toolCutNothingHeld': '尚未持有任何內容',
    'toolCutHoldingTemplate': '持有 {size} px',
    'toolLibraryEmpty': '沒有可顯示的內容',
    'toolCutPasteAtOrigin': '貼上到原位置',
    'toolCutRegisterTip': '註冊為筆尖',
    'toolCutDeletesSource': '刪除原圖',
    'toolCutRun': '執行',
    'toolReadSource': '參考',
    'toolReadsEveryVisibleLayer': '所有可見圖層',
    'brushSettingsTitle': '筆刷設定',
    'toolShapeRect': '矩形',
    'toolShapeEllipse': '橢圓',
    'toolShapeRegularPolygon': '正多邊形',
    'toolShapeLasso': '套索',
    'toolShapePolygon': '多邊形',
    'toolShapeLine': '直線',
    'toolShapeSelectTemplate': '{shape}選擇',
    'toolShapeCutTemplate': '{shape}裁切',
    'toolShapeFillTemplate': '{shape}填充',
    'toolShapeDrawTemplate': '{shape}繪製',
    'shapeToolDraws': '繪製',
    'shapeToolStroke': '描邊',
    'shapeToolFill': '填充',
    'shapeToolStrokeAndFill': '描邊和填充',
    'shapeToolType': '類型',
    'shapeToolTypePlain': '普通',
    'shapeToolLineJoin': '線條連接',
    'shapeToolCornersSharp': '尖角',
    'shapeToolCornersRound': '圓角',
    'shapeToolRatioLock': '鎖定比例',
    'shapeToolFromCenter': '從中心',
    'shapeToolTurnsAfter': '確定後調整角度',
    'shapeToolAngleSnap': '角度貼齊',
    'shapeToolSnapAngle': '角度',
    'shapeToolRoundness': '圓角程度',
    'shapeToolRoundnessBy': '指定方式',
    'shapeToolRoundnessRatio': '比例',
    'shapeToolRoundnessLength': '長度',
    'shapeToolArrowheads': '箭頭',
    'shapeToolArrowheadsNone': '無',
    'shapeToolArrowheadsStart': '起點',
    'shapeToolArrowheadsEnd': '終點',
    'shapeToolArrowheadsBoth': '兩端',
    'shapeToolArrowheadSize': '箭頭大小',
    'toolShapePolygonCorners': '頂點數',
    'brBrushesTitle': '筆刷',
    'brGroupNameField': '群組名稱',
    'commonCreate': '建立',
    'brRenameBrush': '重新命名筆刷',
    'brBrushNameField': '筆刷名稱',
    'brGroupNameEmpty': '群組名稱不能為空。',
    'brBrushNameEmpty': '筆刷名稱不能為空。',
    'brResetLibraryBody': '要用內建筆刷取代整個庫 — 包括每個群組、匯入的包和已儲存的筆刷嗎？',
    'brSize': '大小',
    'brOpacity': '不透明度',
    'brFlow': '流量',
    'brMixing': '混色',
    'brMixingMethod': '方式',
    'brMixingMix': '與底色混合',
    'brMixingBlur': '模糊',
    'brPaintAmount': '顏料量',
    'brPaintDensity': '顏料濃度',
    'brColorStretch': '色彩延伸',
    'brHardness': '硬度',
    'stepUp': '增加一級',
    'stepDown': '減少一級',
    'stepsFollowToolSizesTemplate': '依「{panel}」面板中的大小依次變化。',
    'brEdgeNone': '無',
    'brSpacing': '間距',
    'brAngle': '角度',
    'brRoundness': '圓度',
    'brScale': '縮放',
    'brScatter': '散佈',
    'brScatterCount': '數量',
    'brScatterBothAxes': '雙軸',
    'brTipRotation': '方向',
    'brRotationFixed': '無',
    'brRotationDirection': '線條方向',
    'brRotationPenTilt': '筆的方向',
    'brRotationPenTwist': '筆桿旋轉',
    'brTipOrder': '重複方法',
    'brTipOrderRepeat': '重複',
    'brTipOrderPingPong': '往返',
    'brTipOrderHoldLast': '不重複',
    'brTipOrderRandom': '隨機',
    'brTipOrderOneLap': '僅一輪',
    'brTipOrderShuffledLap': '隨機一輪',
    'brTipOrderLean': '筆的傾斜',
    'brTipsPerTurn': '每輪筆尖數',
    'brBrushTip': '筆尖',
    'brTipNone': '無',
    'brDualTip': '雙重筆尖',
    'brTexture': '紋理',
    'brTextureDensity': '濃度',
    'brTextureMode': '紋理合成',
    'brTextureModeCompare': '比較',
    'brTextureModeOutline': '輪廓',
    'brTextureModeHeight': '高度',
    'brTextureModeGentleHeight': '高度（平緩）',
    'brTextureModeLinearHeight': '線性高度',
    'brTextureModeOfPhotoshopTemplate': '{name}（Photoshop）',
    'brAddTipImage': '從影像新增筆尖',
    'brRenameTip': '重新命名筆尖',
    'brDeleteTip': '刪除筆尖',
    'brDeleteTipBodyTemplate': '將從庫中刪除「{name}」。',
    'brStabilizer': '防手震',
    'brStabilizerOn': '套用防手震',
    'brStabilizerBySpeed': '依速度',
    'brBySpeedSlow': '慢',
    'brBySpeedFast': '快',
    'brPostCorrection': '繪製後修正',
    'brPostBySpeed': '依速度調整',
    'brPostByViewScale': '依縮放調整',
    'brPostBezier': '貝茲曲線',
    'brInLength': '起筆',
    'brOutLength': '收筆',
    'brInOutSize': '大小最小值',
    'brInOutFlow': '流量最小值',
    'brSharpenCorners': '銳利化轉角',
    'brGroupInk': '墨水',
    'brGroupTip': '筆尖',
    'brGroupMixing': '混色',
    'brGroupScattering': '散佈',
    'brGroupDual': '雙重筆刷',
    'brGroupTexture': '紋理',
    'brGroupCorrection': '修正',
    'brGroupInAndOut': '起筆和收筆',
    'brDetailTitle': '筆刷詳細設定',
    'brResetHeldBrush': '將筆刷恢復為初始設定',
    'brShowInPanel': '在面板中顯示',
    'brHideFromPanel': '在面板中隱藏',
    'shortcutAction.frame-auto-create': '自動建立影格',
    'brBlend': '混合',
    'brBlendMode': '筆刷混合模式',
    'toolBlend': '混合模式',
    'brEditGroup': '編輯群組',
    'brFolderIcon': '資料夾圖示',
    'brFolderName': '資料夾名稱',
    'brFeather': '羽化',
    'brTolerance': '容許度',
    'brGapClose': '閉合縫隙',
    'brGrowShrink': '擴展 / 收縮',
    'brAntiAlias': '消除鋸齒',
    'selNudgeUp': '向上微移',
    'selNudgeDown': '向下微移',
    'selNudgeLeft': '向左微移',
    'selNudgeRight': '向右微移',
    'brFillBeyondCanvas': '填充到畫布之外',
    'brFillContinuous': '連續填充',
    'brFillGradient': '漸層',
    'brGradientColors': '顏色',
    'brGradientToSub': '主色 → 副色',
    'brGradientToClear': '主色 → 透明',
    'brGradientReverse': '反轉',
    'brGradientShape': '形狀',
    'brGradientLinear': '線性',
    'brGradientRadial': '徑向',
    'brName': '名稱',
    'brDisplay': '顯示',
    'brTipIcon': '筆尖圖示',
    'brStrokePreview': '筆畫預覽',
    'brNewGroup': '新增群組',
    'brNewGroupName': '新增群組',
    'brNewPresetName': '預設集 {n}',
    'builtinBrush.builtin-basic-group': '基礎',
    'builtinBrush.builtin-pencil-group': '鉛筆',
    'builtinBrush.builtin-ink-group': '筆',
    'builtinBrush.builtin-dry-media-group': '乾性畫材',
    'builtinBrush.builtin-watercolor-group': '水彩',
    'builtinBrush.builtin-paint-group': '油畫',
    'builtinBrush.builtin-airbrush-group': '噴槍',
    'builtinBrush.builtin-blend-group': '混色',
    'builtinBrush.builtin-texture-group': '紋理',
    'builtinBrush.builtin-decoration-group': '裝飾',
    'builtinBrush.builtin-pencil': 'HB鉛筆',
    'builtinBrush.builtin-soft-pencil': '2B鉛筆',
    'builtinBrush.builtin-mechanical-pencil': '自動鉛筆',
    'builtinBrush.builtin-hard-pencil': '2H鉛筆',
    'builtinBrush.builtin-dark-pencil': '4B鉛筆',
    'builtinBrush.builtin-colored-pencil': '彩色鉛筆',
    'builtinBrush.builtin-colored-mechanical-pencil': '彩色自動鉛筆',
    'builtinBrush.builtin-hard-hb': '硬HB',
    'builtinBrush.builtin-shading-pencil': '側鋒鉛筆',
    'builtinBrush.builtin-rough-edge': '粗糙鉛筆',
    'builtinBrush.builtin-ink-pen': '硬邊圓形',
    'builtinBrush.builtin-g-pen': 'G筆',
    'builtinBrush.builtin-maru-pen': '圓筆',
    'builtinBrush.builtin-brush-pen': '軟筆',
    'builtinBrush.builtin-calligraphy': '書法',
    'builtinBrush.builtin-marker': '麥克筆',
    'builtinBrush.builtin-kabura-pen': '鏑筆（Kabura）',
    'builtinBrush.builtin-technical-pen': '針管筆',
    'builtinBrush.builtin-dry-ink': '枯墨',
    'builtinBrush.builtin-mechanical-pen': '自動筆',
    'builtinBrush.builtin-chalk-preset': '粉筆',
    'builtinBrush.builtin-charcoal': '炭筆',
    'builtinBrush.builtin-pastel': '粉彩',
    'builtinBrush.builtin-crayon': '蠟筆',
    'builtinBrush.builtin-graphite-stick': '石墨條',
    'builtinBrush.builtin-watercolor': '水彩',
    'builtinBrush.builtin-analog-watercolor': '手繪水彩',
    'builtinBrush.builtin-wet-watercolor': '濕水彩',
    'builtinBrush.builtin-dense-watercolor': '濃水彩',
    'builtinBrush.builtin-flat-wash': '平塗',
    'builtinBrush.builtin-flat-bristle': '平頭筆',
    'builtinBrush.builtin-gouache': '不透明水彩',
    'builtinBrush.builtin-oil-brush': '油畫筆刷',
    'builtinBrush.builtin-palette-knife': '調色刀',
    'builtinBrush.builtin-dry-brush': '乾筆',
    'builtinBrush.builtin-airbrush': '噴槍',
    'builtinBrush.builtin-soft-brush': '柔邊圓形',
    'builtinBrush.builtin-grit-spray': '顆粒噴霧',
    'builtinBrush.builtin-blender': '混色筆',
    'builtinBrush.builtin-water-blend': '水暈',
    'builtinBrush.builtin-blending-stump': '擦筆',
    'builtinBrush.builtin-blur': '模糊',
    'builtinBrush.builtin-splatter-preset': '噴濺',
    'builtinBrush.builtin-stipple': '點畫',
    'builtinBrush.builtin-sponge': '海綿',
    'builtinBrush.builtin-cloud': '雲',
    'builtinBrush.builtin-concrete': '混凝土',
    'builtinBrush.builtin-grass': '草',
    'builtinBrush.builtin-sparkle': '閃光',
    'builtinBrush.builtin-snow': '雪',
    'builtinBrush.builtin-bubble': '泡泡',
    'builtinBrush.builtin-leaves': '樹葉',
    'builtinTip.builtin-chalk': '粉筆',
    'builtinTip.builtin-splatter': '噴濺',
    'builtinTip.builtin-grain': '顆粒',
    'builtinTip.builtin-bristle': '鬃毛',
    'builtinTip.builtin-sponge': '海綿',
    'builtinTip.builtin-wet-blot': '濕暈',
    'builtinTip.builtin-star': '星形',
    'builtinTip.builtin-flake': '雪花',
    'builtinTip.builtin-ring': '圓環',
    'builtinTip.builtin-leaf': '葉子',
    'builtinTip.builtin-grass-clump': '草叢',
    'builtinTip.builtin-paper-grain': '紙紋',
    'builtinTip.builtin-canvas-weave': '畫布紋',
    'builtinTip.builtin-cold-press': '冷壓紙',
    'builtinTip.builtin-pencil-side': '鉛芯側面',
    'builtinTip.builtin-graphite-tooth': '鉛筆紙紋',
    'builtinTip.builtin-colored-pencil-grain': '彩鉛筆觸',
    'builtinTip.builtin-pencil-face-0-0': '鉛芯 1-1',
    'builtinTip.builtin-pencil-face-0-1': '鉛芯 1-2',
    'builtinTip.builtin-pencil-face-0-2': '鉛芯 1-3',
    'builtinTip.builtin-pencil-face-1-0': '鉛芯 2-1',
    'builtinTip.builtin-pencil-face-1-1': '鉛芯 2-2',
    'builtinTip.builtin-pencil-face-1-2': '鉛芯 2-3',
    'builtinTip.builtin-pencil-face-2-0': '鉛芯 3-1',
    'builtinTip.builtin-pencil-face-2-1': '鉛芯 3-2',
    'builtinTip.builtin-pencil-face-2-2': '鉛芯 3-3',
    'builtinTip.builtin-pencil-face-3-0': '鉛芯 4-1',
    'builtinTip.builtin-pencil-face-3-1': '鉛芯 4-2',
    'builtinTip.builtin-pencil-face-3-2': '鉛芯 4-3',
    'builtinTip.builtin-pencil-face-4-0': '鉛芯 5-1',
    'builtinTip.builtin-pencil-face-4-1': '鉛芯 5-2',
    'builtinTip.builtin-pencil-face-4-2': '鉛芯 5-3',
    'builtinTip.builtin-pencil-face-5-0': '鉛芯 6-1',
    'builtinTip.builtin-pencil-face-5-1': '鉛芯 6-2',
    'builtinTip.builtin-pencil-face-5-2': '鉛芯 6-3',
    'builtinTip.builtin-pencil-crumb-0': '鉛筆顆粒 1',
    'builtinTip.builtin-pencil-crumb-1': '鉛筆顆粒 2',
    'builtinTip.builtin-pencil-crumb-2': '鉛筆顆粒 3',
    'builtinTip.builtin-hard-lead-0': '硬鉛芯 1',
    'builtinTip.builtin-hard-lead-1': '硬鉛芯 2',
    'builtinTip.builtin-hard-lead-2': '硬鉛芯 3',
    'builtinTip.builtin-hard-lead-3': '硬鉛芯 4',
    'builtinTip.builtin-hard-lead-4': '硬鉛芯 5',
    'builtinTip.builtin-hard-lead-5': '硬鉛芯 6',
    'builtinTip.builtin-hard-lead-6': '硬鉛芯 7',
    'builtinTip.builtin-hard-lead-7': '硬鉛芯 8',
    'builtinTip.builtin-hard-lead-8': '硬鉛芯 9',
    'builtinTip.builtin-hard-lead-9': '硬鉛芯 10',
    'builtinTip.builtin-hard-lead-10': '硬鉛芯 11',
    'builtinTip.builtin-hard-lead-11': '硬鉛芯 12',
    'builtinTip.builtin-hard-lead-12': '硬鉛芯 13',
    'builtinTip.builtin-hard-lead-13': '硬鉛芯 14',
    'builtinTip.builtin-hard-lead-14': '硬鉛芯 15',
    'brRenameGroup': '重新命名群組',
    'brDeleteGroup': '刪除群組',
    'brDeleteEmptyGroupTemplate': '要刪除空群組「{name}」嗎？',
    'brDeleteGroupTemplateOne': '要刪除「{name}」及其中的 1 個筆刷嗎？',
    'brDeleteGroupTemplate': '要刪除「{name}」及其中的 {n} 個筆刷嗎？',
    'brRenameSelected': '重新命名所選筆刷',
    'brDeleteSelected': '刪除所選筆刷',
    'brSaveAsPreset': '將目前設定儲存為預設集',
    'brImportBrushes': '匯起筆刷（.abr、.sut、.sutg、.tvpx）',
    'brResetLibrary': '重設筆刷庫',
    'brExportSelected': '匯出筆刷',
    'brExportGroup': '匯出筆刷群組',
    'brExportNothing': '這裡沒有可匯出的筆刷。',
    'fileExportPlaceUnchosenTemplate': '無法選擇儲存位置：{error}',
    'settingsExportedTemplate': '已匯出「{name}」。',
    'settingsExportNotWrittenTemplate': '無法寫入檔案：{error}',
    'settingsExportAll': '匯出全部設定',
    'settingsAllFileName': 'Anicel 設定',
    'settingsRowFrameCount': '影格數輸入方式',
    'settingsRowWorkspaceLayout': '工作區配置',
    'imIntoSettings': '設定',
    'imSettingsGoInPlace': '放入「設定」的項目會取代目前設定，目前設定將遺失。',
    'imSettingsUnreadable': '無法讀取',
    'settingsRowSheetLaying': '套用攝影表',
    'clipOpenTitle': '開啟 CLIP STUDIO 檔案',
    'clipOpenCelLayers': '賽璐珞中的圖層',
    'clipOpenAsAttachRows': '附屬列',
    'clipOpenAsInnerLayers': '內部圖層',
    'commonOpen': '開啟',
    'imOntoOpenCut': '目前的鏡頭',
    'imOntoNumberedCut': '該編號的鏡頭',
    'imOntoCutNamedTemplate': '鏡頭 {name}',
    'imOntoLinkedCut': '連結鏡頭',
    'imOntoLinkedToTemplate': '與鏡頭 {name} 連結',
    'imRowsNotOnSheetLeave': '保留其他圖層',
    'imRowsNotOnSheetHide': '隱藏其他圖層',
    'imRowsNotOnSheetDelete': '刪除其他圖層',
    'imRowsNotOnSheetHoldPictures': '刪除（有畫面）',
    'imCelsOnNoFrameTemplate':
        '{name}：{row} 中沒有相同編號的賽璐珞，未放到時間軸上，僅新增到圖層 — {cels}',
    'imSheetSoundsLostTemplate': '{name}：攝影表中沒有對應的台詞，聲音已移除 — {sounds}',
    'imSheetPicturesOffTemplate':
        '{name}：攝影表中沒有對應賽璐珞的圖畫未放到時間軸上，僅保留在圖層中 — {rows}',
    'brExportNotWrittenTemplate': '無法寫起筆刷檔案：{error}',
    'brExportedOneTemplate': '已匯出筆刷「{name}」。',
    'brExportedManyTemplate': '已匯出 {count} 個筆刷。',
    'brExportFallbackName': '筆刷',
    'brImportUnreadable': '無法將此檔案讀取為筆刷檔案。',
    'brImportPickFailedTemplate': '無法開啟檔案：{error}',
    'fontBroughtTemplate': '已將字型「{family}」匯入此裝置。',
    'fxPluginInstallTitle': '安裝 FX 外掛程式',
    'fxPluginInstall': '安裝',
    'fxPluginInstallBodyTemplate': '要安裝 {vendor} 的「{name}」 {version} 嗎？',
    'fxPluginReplacesTemplate': '它將取代此裝置上的 {version} 版本。',
    'fxPluginUnreadWordsTemplate': '無法讀取其說明中的以下指定：{words}',
    'fxPluginInstalledTemplate': '已安裝 FX 外掛程式「{name}」。',
    'fxPluginUnreadableTemplate': '「{file}」不是可讀取的 FX 外掛程式。',
    'fxPluginNeedsAnicelTemplate': 'FX 外掛程式「{file}」需要 Anicel {version} 或更高版本。',
    'fxPluginUnopenedTemplate': '無法在此裝置上將「{file}」作為 FX 外掛程式開啟：{why}',
    'fxPluginsOfDevice': '此裝置的外掛程式',
    'fxPluginDelete': '刪除外掛程式',
    'fxPluginsNotOnDeviceTemplate': '此裝置上沒有的外掛程式：{names}',
    'unreadPartsTemplate': '此版本無法讀取、以警告保留的內容：{parts}',
    'unreadTrackTemplate': '軌道「{name}」',
    'unreadLayerTemplate': '圖層「{name}」',
    'unreadCellsTemplate': '圖層「{name}」的格',
    'unreadEffectTemplate': '效果「{name}」',
    'unreadGuideTemplate': '參考線「{name}」',
    'brImportedOneTemplate': '已從「{file}」匯入 1 個筆刷。',
    'brImportedManyTemplate': '已從「{file}」匯入 {count} 個筆刷。',
    'brImportWarningsTemplate': '{summary}（{count} 項有警告）',
    'brTipUnreadable': '無法將該影像讀取為筆尖。',
    'brTipNoShape': '該影像沒有可用作筆尖的可見形狀。',
    'brTipNotSaved': '無法儲存該筆尖。',
    'brExpand': '展開',
    'trFlipHorizontal': '水平翻轉',
    'trFlipVertical': '垂直翻轉',
    'trPosition': '位置',
    'trScale': '縮放',
    'trScaleLink': '縮放連動',
    'trRotation': '旋轉',
    'trAnchorPoint': '基準點',
    'trMeshColumns': '欄數',
    'trMeshRows': '列數',
    'trMesh': '格線',
    'trFinish': '收尾',
    'commonReset': '重設',
    'viewFitToView': '符合視窗',
    'viewResetView': '重設縮放（100%）',
    'panelSettings': '設定',
    'viewRotateLeft': '檢視向左旋轉',
    'viewRotateRight': '檢視向右旋轉',
    'viewFlipHorizontal': '檢視水平翻轉',
    'viewFlipVertical': '檢視垂直翻轉',
    'viewStraighten': '轉正檢視（0°）',
    'viewZoomDrag': '縮放（拖曳）',
    'viewAngleDrag': '檢視角度（拖曳）',
    'valueTypeIn': '輸入數值',
    'viewCanvasColor': '畫布顏色',
    'viewPasteboardColor': '底板顏色',
    'pasteboardTitle': '底板',
    'pasteboardInUse': '使用',
    'pasteboardNotInUse': '不使用',
    'viewBackdropColor': '背景顏色',
    'colorUseCurrent': '使用目前顏色',
    'colorNone': '無',
    'colorPresent': '有',
    'tlSections': '區段',
    'tlAllDisplayedLayers': '所有顯示的圖層',
    'tlShowAll': '全部顯示',
    'tlHideAll': '全部隱藏',
    'tlSoloKind': '依類型獨奏',
    'tlSoloColor': '依顏色獨奏',
    'tlSoloTake': '依鏡次獨奏',
    'tlSoloClips': '獨奏剪裁圖層',
    'tlSoloMattes': '獨奏軌道遮罩圖層',
    'tlSoloFxOnRows': '獨奏已開 FX 的列',
    'tlSoloSheetOnRows': '獨奏已放上攝影表的列',
    'tlApplyAllFx': '套用全部 FX',
    'tlBypassAllFx': '略過全部 FX',
    'tlAllOnTimesheet': '全部放上攝影表',
    'tlAllOffTimesheet': '全部移出攝影表',
    'tlClearMarkFilter': '清除標記篩選',
    'tlClearTakeFilter': '清除鏡次獨奏',
    'tlClearAllClips': '解除所有剪裁',
    'tlClearAllMattes': '解除所有軌道遮罩',
    'tlColVisibility': '可見性欄',
    'tlColLayerKind': '圖層類型欄',
    'tlColOnionSkin': '洋蔥皮欄',
    'tlColOpacity': '不透明度欄',
    'tlColBlendMode': '混合模式欄',
    'tlColFx': 'FX 欄',
    'tlColMark': '標記欄',
    'tlColTake': '鏡次欄',
    'tlColClip': '剪裁欄',
    'tlColMatte': '軌道遮罩欄',
    'tlColTimesheet': '攝影表欄',
    'tlShowXSheet': '以攝影表顯示',
    'tlShowTimeline': '以時間軸顯示',
    'cameraViewOn': '攝影機檢視（開）',
    'cameraViewOff': '攝影機檢視',
    'tlOpenOnionPanel': '開啟洋蔥皮面板',
    'tlApplyOnionToDisplayed': '對顯示的圖層套用洋蔥皮',
    'tlClearOnionOnDisplayed': '清除顯示圖層的洋蔥皮',
    'tlOnionOnDisplayedToggle': '顯示圖層的洋蔥皮(開/關)',
    'tlCollapseAllLayers': '折疊所有圖層',
    'tlExpandAllLayers': '展開所有圖層',
    'railLayerBlendMode': '圖層混合模式',
    'railBlendModeUp': '上一個混合模式',
    'railBlendModeDown': '下一個混合模式',
    'railFolderBlendMode': '資料夾混合模式',
    'tlFxBasisTemplate': '{name}的套用對象',
    'tlRasterizeFxTemplate': '點陣化{name}',
    'railHideLayer': '隱藏圖層',
    'railShowLayer': '顯示圖層',
    'railBypassLayerFx': '略過圖層 FX',
    'railApplyLayerFx': '套用圖層 FX',
    'railBypassMixedLayerFx': '略過全部圖層 FX（部分已關閉）',
    'railBypassTrackFx': '略過軌道 FX',
    'railApplyTrackFx': '套用軌道 FX',
    'railRemoveFromTimesheet': '移出攝影表',
    'railAddToTimesheet': '放上攝影表',
    'railCollapseLanes': '折疊軌道',
    'railExpandLanes': '展開軌道',
    'railShowRowBig': '放大顯示該列',
    'railShowRowSmall': '恢復該列大小',
    'railOnionSkinOn': '洋蔥皮（開）',
    'railOnionSkin': '洋蔥皮',
    'railLaneGraphOn': '圖表（開）',
    'railLaneGraph': '圖表',
    'railLanePinOn': '已固定到所有圖表',
    'railLanePin': '固定到所有圖表',
    'laneGraphValue': '值',
    'laneGraphSpeed': '速度',
    'laneGraphEnlarge': '放大',
    'laneGraphEnlargeOn': '放大（開）',
    'laneGraphPen': '鋼筆',
    'laneGraphPenOn': '鋼筆（開）',
    'laneGraphTransformBox': '變形框',
    'laneGraphTransformBoxOn': '變形框（開）',
    'laneGraphSnap': '貼齊',
    'laneGraphSnapOn': '貼齊（開）',
    'railClipOn': '用下一圖層剪裁（開）',
    'railClip': '用下一圖層剪裁',
    'railMatte': '軌道遮罩',
    'railMatteByLuminance': '依亮度裁切',
    'railMatteByAlpha': '依 Alpha 裁切',
    'railMatteInverted': '反轉',
    'tlLayerMark': '圖層標記',
    'tlRepeat': '重複',
    'tlNumberSpeed': '速度',
    'tlNumberStrength': '強度',
    'tlNumberLayers': '層數',
    'tlNumberShare': '比例',
    'tlNumberTime': '時間',
    'tlNumberKeys': '關鍵影格數',
    'tlNumberMore': '偏移',
    'tlNumberPlain': '數值',
    'tlNumberFrom': '起點',
    'tlNumberTo': '終點',
    'tlNumberFirst': '起始值',
    'tlNumberLast': '結束值',
    'tlNumberLeast': '最小值',
    'tlNumberMost': '最大值',
    'tlMotionPingPong': '往返',
    'tlMotionContinue': '繼續',
    'tlMotionWiggle': '抖動',
    'tlMotionFollow': '跟隨…',
    'tlMotionShowExpression': '顯示運算式',
    'tlExpression': '運算式',
    'tlFaultEmpty': '沒有寫任何內容。',
    'tlFaultTooLong': '太長。',
    'tlFaultTooDeep': '括號巢狀過深。',
    'tlFaultOutOfPlaceTemplate': '「{said}」不能放在這裡。',
    'tlFaultEndsShort': '結尾缺少內容。',
    'tlFaultNotClosedTemplate': '「{said}」沒有閉合。',
    'tlFaultUnknownNameTemplate': '沒有「{said}」這個名稱。',
    'tlFaultNameTakenTemplate': '「{said}」已被使用。',
    'tlFaultWrongCountTemplate': '「{said}」的參數個數不對。',
    'tlFaultUnknownRowTemplate': '沒有「{said}」這一行。',
    'tlFaultCircleTemplate': '互相跟隨：{said}',
    'tlRepeatSelection': '重複所選',
    'tlNoLayers': '沒有圖層',
    'rasterizeLeftReferences': '部分圖層仍保留為參照。',
    'tlLegendLayer': '圖層',
    'tlAllDisplayedOpacity': '所有顯示圖層的不透明度',
    'tlLinkedWith': '連結到',
    'tlLayerReference': '引用',
    'tlReferenceSourceShort': '超出素材 {n} 格',
    'tlSelectedLayers': '所選圖層',
    'tlReferenceSwap': '取代參照對象',
    'tlAudioGroup': '音訊',
    'tlSoundVolume': '音量',
    'tlNameTagGroup': '名字條',
    'tlBurnInGroup': '時間碼燒錄',
    'tlReferenceGroup': '參照',
    'tlTransformGroup': '變形',
    'tlLaneScale': '縮放',
    'tlLaneRotation': '旋轉',
    'tlLanePosition': '位置',
    'tlLanePositionX': 'X 位置',
    'tlLanePositionY': 'Y 位置',
    'tlLaneTellApart': '分離維度',
    'tlLaneOpacity': '不透明度',
    'tlLaneAnchorPoint': '錨點',
    'tlBypassLaneTemplate': '略過{name}',
    'tlApplyLaneTemplate': '套用{name}',
    'tlRunEdgeNone': '無',
    'tlRunEdgeHold': '保持',
    'tlSelectedFrameRange': '選取的影格範圍',
    'tlSelectedLaneRange': '選取的軌道範圍',
    'tlSelectedCell': '選取的賽璐珞',
    'tlSelectedPanelRange': '選取的分鏡範圍',
    'semLayer': '圖層',
    'semSelectedLayer': '選取的圖層',
    'semTrack': '軌道',
    'semSelectedTrack': '選取的軌道',
    'sbVideoTrack': '影片軌道',
    'tlKindAnimation': '動畫',
    'tlKindStoryboard': '分鏡',
    'tlKindImage': '影像',
    'tlKindAdjustment': '調整圖層',
    'tlKindUnread': '無法讀取的類型',
    'unreadRowsMakeNoCopy': '含有此版本無法讀取的圖層的鏡頭，只能在新版本中連結、複製或建立副本。',
    'tlKindFolder': '資料夾',
    'innerLayerNumberedTemplate': '圖層 {n}',
    'innerLayerAdd': '新增內部圖層',
    'innerLayerDelete': '刪除內部圖層',
    'innerLayerMergeDown': '與下方內部圖層合併',
    'innerLayerIntoFolder': '放入資料夾',
    'innerFolderDissolve': '解散資料夾',
    'tlKindSe': 'SE',
    'tlKindTransition': 'Transition',
    'tlKindCamera': 'Camera',
    'tlKindSemanticTemplate': '{kind}圖層',
    'seNameTagShowLineLabel': '顯示台詞',
    'seNameTagLineInkLabel': '台詞顏色',
    'seNameTagTrackingLabel': '字距',
    'seNameTagSizeLabel': '大小',
    'seNameTagNameInkLabel': '名字顏色',
    'burnInInkLabel': '文字顏色',
    'seNameTagBoxColorLabel': '底框顏色',
    'seNameTagBoldLabel': '粗體',
    'seNameTagItalicLabel': '斜體',
    'seNameTagUnderlineLabel': '底線',
    'seNameTagStrikethroughLabel': '刪除線',
    'seNameTagPreviewName': '名字',
    'seNameTagPreviewLine': '台詞',
    'tlKindInstruction': 'Direction',
    'tlNoriShiro': '留白',
    'shortcutAction.layer-attach-free-above': '在上方新增自由附屬圖層',
    'shortcutAction.layer-attach-free-below': '在下方新增自由附屬圖層',
    'shortcutAction.layer-attach-synced-above': '在上方新增同步附屬圖層',
    'shortcutAction.layer-attach-synced-below': '在下方新增同步附屬圖層',
    'tlLayerCommands': '圖層指令',
    'tlFrameCommands': '影格指令',
    'tlCut': '鏡頭',
    'tlLayer': '圖層',
    'tlFrame': '影格',
    'tlEdit': '編輯',
    'tlEditCommands': '編輯指令',
    'tlKey': '關鍵影格',
    'shortcutAction.frame-select-row-span': '選取整列',
    'linkWindowUnlink': '取消連結',
    'linkWindowUnlinkLinkedCut': '連結鏡頭的圖層只能隨鏡頭一起取消連結',
    'syncedWith': '同步到',
    'linkWindowUnsync': '取消同步',
    'tlResetGroup': '重設（保留關鍵影格）',
    'tlEffects': '效果',
    'tlEffectPresets': '預設集',
    'tlEffectsOfSound': '音訊',
    'tlEffectsOfPicture': '影片',
    'motionPresetsTitle': '動態預設集',
    'tlMotionPresetsOpen': '動態預設集…',
    'motionPresetAdd': '以目前動態新增預設集',
    'motionPresetBroughtTemplate': '已新增動態預設集「{name}」。',
    'presetKindMotion': '動態',
    'fxPresetsTitle': '效果預設集',
    'fxPresetAdd': '以所選效果新增預設集',
    'clipboardHoldsNoCopy':
        '剪貼簿中的文字沒有可貼上的內容。'
        '如果是從 Anicel 複製的，請完整複製到最後的括號。',
    'projectHasNoEffectsTemplate': '{name}：沒有帶效果的圖層。',
    'keptPresetNameEmpty': '預設集名稱不能為空。',
    'keptPresetRename': '重新命名預設集',
    'keptPresetExport': '匯出…',
    'keptPresetImport': '從檔案匯入…',
    'keptPresetDelete': '刪除預設集',
    'keptPresetDeleteTemplate': '要刪除預設集「{name}」嗎？',
    'fxPresetBroughtTemplate': '已新增效果預設集「{name}」。',
    'presetKindPalette': '調色盤',
    'presetKindShortcuts': '快速鍵',
    'presetKindSheetForm': '公司用紙',
    'presetKindFx': '效果',
    'labelWordsTitle': '顏色標籤設定',
    'labelWordsLanguage': '語言',
    'labelWordsStages': '工序',
    'labelWordsCorrections': '修正',
    'labelWordsShortForm': '縮寫',
    'labelWordsResetAll': '全部重設',
    'labelWordsBrought': '已匯入顏色標籤設定。',
    'labelWordsSuffixLettersOnly': '字尾使用字母 a–z，多個之間以逗號分隔。',
    'labelWordsSuffixTaken': '另一個修正已使用此字尾。',
    'presetsUnreadTemplate': '{name}：其中有此版本的 Anicel 無法讀取的預設集。',
    'tlAddEffectTemplate': '新增{name}',
    'tlDropIntoFolderTemplate': '移入 {name}',
    'tlDropOutOfFolder': '移出資料夾',
    'tlDropAttachSyncedTemplate': '附屬到 {name}（同步）',
    'tlDropAttachFreeTemplate': '附屬到 {name}（自由）',
    'tlAttachSynced': '同步附屬',
    'tlAttachFree': '自由附屬',
    'tlDropDetachAttach': '解除附屬',
    'shortcutAction.layer-rename': '重新命名圖層',
    'shortcutAction.layer-detach': '解除附屬',
    'tlAttachDropsFxRows': '將失去 fx 的圖層',
    'tlAttachDropsFxTitle': '附屬後將失去 fx',
    'tlMergeChangesTitle': '合併後外觀可能會改變',
    'tlMergeChangesBody': '合併後的圖層疊在下方圖層上時可能看起來不同。',
    'tlMergeChanges': '會改變的內容',
    'tlMergeChangeBlend': '含有非正常的混合模式 — 合併後的圖層為正常',
    'tlMergeChangeClip': '選取的圖層與未選取的圖層之間有剪裁關係',
    'tlMergeChangeReadBy': '未選取的圖層把選取的圖層用作遮罩或模糊圖',
    'tlMergeChangeFolder': '合併後圖層所在資料夾的效果也會作用於來自資料夾外的圖層',
    'tlMergeChangeRiderOver': '附屬圖層會蓋住其他畫面',
    'tlMergeChangeRiderUnder': '附屬圖層會被壓到其他畫面下面',
    'tlMergeChangeWall': '超出底板的部分會被裁掉',
    'tlFxBakeRowsFreedTemplate':
        '點陣化後，{names} 在分鏡的一格中顯示了不止一幅畫面，已從同步改為自由（自身時間）。',
    'tlAttachDropsFxBody': '附屬圖層不保留自身的 fx。繼續將捨棄現有的 fx。要繼續嗎？',
    'tlPush': '推開（空出影格）',
    'tlPull': '拉回（收攏影格）',
    'blockFrameLinesLabel': '區塊內影格線',
    'brDualBlend': '雙重混合',
    'brTextureBrightness': '亮度',
    'brTextureContrast': '對比',
    'brTextureInvert': '濃度反轉',
    'drawingCursorLabel': '游標',
    'drawingCursorBrush': '筆刷',
    'drawingCursorPen': '鋼筆',
    'drawingCursorCrosshair': '十字',
    'cursorHandLabel': '游標方向',
    'cursorHandRight': '右手',
    'cursorHandLeft': '左手',
    'cameraLookLabel': '攝影機品質',
    'cameraLookSmooth': '最佳',
    'canvasScrollbarsLabel': '畫布捲軸',
    'cameraLookFitted': '草圖',
    'mediaRelinkScanning': '正在讀取該資料夾…',
    'openProgressRunning': '正在開啟…',
    'openWaitingCloudTemplate': '正在從雲端下載 · {sec} 秒',
    'openWaitingReadingTemplate': '正在讀取檔案 · {sec} 秒',
    'prefsDisplay': '顯示',
    'uiScaleLabel': '介面大小',
    'colorModeLabel': '外觀',
    'colorModeDark': '深色',
    'colorModeLight': '淺色',
    'stripGroundLabel': '工具列背景',
    'unnamedMarkLabel': '無名區塊的標記',
    'tlLayerMarkNone': '無標記',
    'tlLayerMarkSource': '素材',
    'tlLayerTake': '鏡次',
    'tlLayerTakeNumber': '鏡次 {n}',
    'layerProcess.paper': '用紙',
    'layerProcess.conte': '分鏡',
    'layerProcess.art': '美術',
    'layerProcess.layout': '設計稿',
    'layerProcess.rough-key': '粗原畫',
    'layerProcess.key': '原畫',
    'layerProcess.inbetween': '中割',
    'layerProcess.finish': '上色',
    'layerProcessAbbrev.paper': '用紙',
    'layerProcessAbbrev.conte': '分鏡',
    'layerProcessAbbrev.art': '美術',
    'layerProcessAbbrev.layout': 'LO',
    'layerProcessAbbrev.rough-key': '粗原',
    'layerProcessAbbrev.key': '原畫',
    'layerProcessAbbrev.inbetween': '中割',
    'layerProcessAbbrev.finish': '上色',
    'layerRevise.direction': '演出',
    'layerRevise.animation-director': '作畫監督',
    'layerRevise.chief-animation-director': '總作畫監督',
    'layerRevise.director': '導演',
    'layerRevise.chief-director': '總導演',
    'layerRevise.action-animation-director': '動作作畫監督',
    'layerRevise.inbetween-check': '中割檢查',
    'layerRevise.cell-check': '賽璐珞檢查',
    'layerReviseAbbrev.direction': '演出',
    'layerReviseAbbrev.animation-director': '作監',
    'layerReviseAbbrev.chief-animation-director': '總作監',
    'layerReviseAbbrev.director': '導演',
    'layerReviseAbbrev.chief-director': '總導演',
    'layerReviseAbbrev.action-animation-director': '動作',
    'layerReviseAbbrev.inbetween-check': '中檢',
    'layerReviseAbbrev.cell-check': '賽檢',
    'cnHeadCut': '鏡頭',
    'cnHeadPicture': '畫面',
    'cnHeadAction': '內容',
    'cnHeadDialogue': '台詞',
    'cnHeadSeconds': '秒',
    'cnCoverCuts': '個鏡頭',
    'cnCoverArtist': '分鏡',
    'cnLinkedCuts': '連結',
    'cnCutHead': '鏡頭開頭',
    'cnCutTail': '鏡頭結尾',
    'cnWholeCut': '全長',
    'cnOlLength': '含 O.L 時長',
    'sheetPrintEpisode': '話數',
    'sheetPrintTitle': '標題',
    'sheetPrintScene': '場景',
    'sheetPrintCut': '鏡頭',
    'sheetPrintDuration': '時間',
    'sheetPrintName': '原畫',
    'sheetPrintPage': '攝影表',
    'sheetPrintRepeat': '重複',
    'sheetPrintHold': '停格',
    'tlSetCommasN': '設為 N 格',
    'tlSetCommaTemplate': '設為 {n} 格',
    'tlProjectAudioRate': '專案音訊取樣率',
    'tlShowSeRows': '顯示 SE 列',
    'tlShowCameraRows': '顯示攝影機列',
    'tlPinSeRows': '固定 SE 列',
    'tlShowConteWordsRows': '顯示內容列',
    'tlPinCameraRows': '固定攝影機列',
    'setLengthAction': '設定曝光長度',
    'markEveryField': '間隔',
    'frameCountEntryFrames': '影格數',
    'frameCountEntrySecondsPlusFrames': '秒+影格',
    'frameRulerPages': '頁',
    'projectFpsTitle': '專案影格速率',
    'projectFpsField': '每秒影格數',
    'projectFpsRecommended': '推薦',
    'autoNameStartField': '起始編號',
  };
}
