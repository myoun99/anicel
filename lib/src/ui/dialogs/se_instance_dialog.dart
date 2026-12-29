import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/app_frame_count_settings.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/dialogue_reading.dart';
import '../../models/project_frame_rate.dart';
import '../../models/se_dialogue_spacing.dart';
import '../../models/se_line_type.dart';
import '../../services/dialogue_reader.dart';
import '../text/app_strings.dart';
import '../widgets/app_window.dart';
import '../widgets/ellipsis_text.dart';
import '../widgets/field_slider.dart';
import '../widgets/frame_count_field.dart';
import '../widgets/panel_flyout.dart';
import '../widgets/pill_strip.dart';
import '../widgets/used_name_field.dart';
import 'instance_edit_dialog.dart';
import '../input/control_press_claim.dart';

/// A sound the edited SE instance carries: what to show, and the opaque
/// token the host uses to find it again (R5 #19) — and, for its start
/// offset (09-27), where in the file it starts and how many frames the file
/// holds at the project's rate (null until its waveform is read) — and its
/// own gain (I-140).
typedef SeInstanceAudioLink = ({
  String label,
  int token,
  int offsetFrames,
  double gain,
  int? fileFrames,
});

/// [offset] kept inside a file [fileFrames] long: never before its start,
/// never past its last frame — and past nothing while its length is not
/// known yet.
int audioOffsetInFile(int offset, {required int? fileFrames}) => math.max(
  0,
  fileFrames == null ? offset : math.min(offset, fileFrames - 1),
);

/// Where a line stands and how long it is, in frames: [start] counted from
/// the head of the conte panel it starts in (`SeEntries.panelStartOf`).
typedef SeLinePlace = ({int start, int length});

/// What the SE instance dialog resolved to: the (possibly empty) speaker
/// name, the dialogue text, and the sounds the user took off.
class SeInstanceDialogResult {
  const SeInstanceDialogResult({
    required this.seName,
    required this.dialogue,
    this.seTypes = SeLineTypes.allOn,
    this.place = const (start: 0, length: 1),
    this.spacing = SeDialogueSpacing.standard,
    this.reading,
    this.unlinkedAudioTokens = const {},
    this.audioOffsets = const {},
    this.audioGains = const {},
  });

  final String seName;
  final String dialogue;

  /// The line's delivery in each cut it plays in (I-20, F-386) — ON / OFF /
  /// MONO, as the window showed them ([SeLineTypes.shownIn]).
  final SeLineTypes seTypes;

  /// Where the line stands and how long it is.
  final SeLinePlace place;

  /// Where the line's glyphs stand on the block (F-496 ③).
  final SeDialogueSpacing spacing;

  /// The reading a hand wrote for the line (I-217-Q2) — null where the
  /// window shows the draft.
  final SeReading? reading;

  /// The [SeInstanceAudioLink.token]s of the sounds unlinked in this
  /// sitting. Empty on every dialog that never showed one — unlinking is a
  /// decision made HERE and applied on OK, so Cancel keeps the sound.
  final Set<int> unlinkedAudioTokens;

  /// The start offsets moved in this sitting, by token — only the sounds
  /// that stay linked. Applied on OK like everything else here.
  final Map<int, int> audioOffsets;

  /// The gains moved in this sitting, by token — only the sounds that stay
  /// linked, applied on OK as the offsets are.
  final Map<int, double> audioGains;
}

/// The SE layer's instance editor — name (speaker/effect, accent box) +
/// dialogue, one line each (F-584).
/// New entries are created ONE frame long, like drawing cels — the comma
/// grips own the length afterwards (the R3 length input is retired). Pops
/// a [SeInstanceDialogResult], or nothing on cancel.
///
/// 🗣️F-704 (유저 2026-12-13): 「se블록 편집창의 미리보기항목, 낡았기도 한데
/// 필요없어보이니 삭제」 — the block shows itself on the timeline once OK
/// lands it. ↩️It showed a paper block of the line below its fields
/// (`InstanceEditPreview.se`), repainted on every keystroke.
class SeInstanceDialog extends StatefulWidget {
  const SeInstanceDialog({
    super.key,
    this.initialSeName = '',
    this.usedNames = const [],
    this.initialDialogue = '',
    this.initialSeTypes = SeLineTypes.allOn,
    this.cuts = const [],
    this.initialCutId,
    this.creating = false,
    this.linkedAudio = const [],
    this.initialPlace = const (start: 0, length: 1),
    this.initialSpacing = SeDialogueSpacing.standard,
    this.initialReading,
    this.frameRate = ProjectFrameRate.fps24,
    this.onCountEntryChanged,
    this.onOffsetsShown,
  });

  final String initialSeName;

  /// Who has spoken in the project so far, for the name to be picked from
  /// (`speakersUsedIn`).
  final List<String> usedNames;

  final String initialDialogue;

  /// The reading a hand wrote for the line (I-217-Q2), or null for the
  /// draft.
  final SeReading? initialReading;

  final SeLinePlace initialPlace;

  /// The deliveries the block has (I-20, F-386) — ON for one that never
  /// chose.
  final SeLineTypes initialSeTypes;

  /// The cuts the block plays in, in the track's order — the ones its
  /// delivery is set for, picked one at a time (F-386: 「컷을 팝오버로
  /// 골라서 컷마다 타입 다르게」). Empty for a block between cuts, whose one
  /// delivery is its own.
  final List<Cut> cuts;

  /// The cut the window opens on — where it was opened from. One the block
  /// does not play in opens on its first.
  final CutId? initialCutId;

  /// The sounds this instance carries (R5 #19). Shown even when empty —
  /// "none" is the answer to "what is this block linked to?", and a field
  /// that appears only sometimes cannot be asked.
  final List<SeInstanceAudioLink> linkedAudio;

  /// Whether a new entry is being created (title wording only).
  final bool creating;

  /// Where the line's glyphs stand on the block (F-496 ③) — the standard
  /// for one that never set them.
  final SeDialogueSpacing initialSpacing;

  /// The project's rate — what the spacing's counts are typed against as
  /// seconds+frames ([FrameCountField]).
  final ProjectFrameRate frameRate;

  /// The way a count was just switched to be typed — what every count
  /// window opens on next (I-24-open-entry-Q1).
  final ValueChanged<FrameCountEntry>? onCountEntryChanged;

  /// Every offset moved so far in this sitting, by token, each time one
  /// moves — what the host shows on the block while the window is open
  /// (F-710: 「라이브로 타임라인쪽 블록에서 보이도록」). OK hands them back
  /// to be written ([SeInstanceDialogResult.audioOffsets]).
  final ValueChanged<Map<int, int>>? onOffsetsShown;

  @override
  State<SeInstanceDialog> createState() => _SeInstanceDialogState();
}

class _SeInstanceDialogState extends State<SeInstanceDialog> {
  late final TextEditingController _seNameController = TextEditingController(
    text: widget.initialSeName,
  );
  late final TextEditingController _dialogueController = TextEditingController(
    text: widget.initialDialogue,
  );

  /// The reading a hand wrote — the one the window opened with, or one
  /// written in this sitting — and none while the field shows the draft.
  late SeReading? _hand = widget.initialReading;

  late final TextEditingController _readingController = TextEditingController(
    text: _hand?.kana ?? DialogueReader.kanaDraftOf(widget.initialDialogue),
  );

  @override
  void initState() {
    super.initState();
    DialogueReader.hold();
    unawaited(DialogueReader.makeReady());
    _dialogueController.addListener(_onDialogueChanged);
    _readingController.addListener(_onReadingChanged);
  }

  /// 🗣️I-217-Q2 (유저 2026-12-12 → a): a line no hand read is read again as
  /// it is typed; a line a hand read keeps its reading, and the field says
  /// it is old ([seReadingIsOld]).
  void _onDialogueChanged() {
    if (_hand == null) {
      _showReading(DialogueReader.kanaDraftOf(_dialogue));
    }
    setState(() {});
  }

  /// A hand that changes the reading writes it for the line as it stands.
  void _onReadingChanged() {
    final kana = _readingController.text;
    if (kana == (_hand?.kana ?? DialogueReader.kanaDraftOf(_dialogue))) {
      return;
    }
    setState(() => _hand = (kana: kana, line: _dialogue.trim()));
  }

  void _showReading(String kana) {
    if (_readingController.text != kana) {
      _readingController.text = kana;
    }
  }

  void _backToTheDraft() {
    setState(() => _hand = null);
    _showReading(DialogueReader.kanaDraftOf(_dialogue));
  }

  /// The dialogue as typed, which OK keeps: every space is a glyph's place
  /// on the block, the ends' too. 🗣️F-484 (유저
  /// 2026-10-27): 「띄어쓰기 할때마다도 라이브로 보여지도록」. ↩️Both the
  /// window's preview and OK trimmed it (since 07-09, nobody's order), so a
  /// space typed at the end showed only once a letter followed it, and OK
  /// dropped it. The preview has left the window since (F-704).
  String get _dialogue => _dialogueController.text;

  @override
  void dispose() {
    _seNameController.dispose();
    _dialogueController.dispose();
    _readingController.dispose();
    DialogueReader.letGo();
    super.dispose();
  }

  /// The deliveries picked in this sitting, applied on OK.
  late SeLineTypes _seTypes = widget.initialSeTypes;

  /// The place given in this sitting, applied on OK.
  late SeLinePlace _place = widget.initialPlace;

  /// The glyphs' spacing given in this sitting, applied on OK — what its
  /// counts show, so a koma per glyph moved under one shows the one the
  /// spacing keeps ([SeDialogueSpacing]).
  late SeDialogueSpacing _spacing = widget.initialSpacing;

  /// The cut the type pills set — null only for a block in no cut.
  late CutId? _cutId =
      widget.cuts.any((cut) => cut.id == widget.initialCutId)
      ? widget.initialCutId
      : widget.cuts.firstOrNull?.id;

  /// Tokens struck through in this sitting, applied on OK.
  final Set<int> _unlinked = <int>{};

  /// Start offsets moved in this sitting, by token, applied on OK.
  final Map<int, int> _offsets = <int, int>{};

  /// Gains moved in this sitting, by token, applied on OK.
  final Map<int, double> _gains = <int, double>{};

  void _submit() {
    Navigator.of(context).pop(
      SeInstanceDialogResult(
        seName: _seNameController.text.trim(),
        dialogue: _dialogue,
        seTypes: _seTypes.shownIn([for (final cut in widget.cuts) cut.id]),
        place: _place,
        spacing: _spacing,
        reading: _hand,
        unlinkedAudioTokens: Set.unmodifiable(_unlinked),
        audioOffsets: Map.unmodifiable({
          for (final MapEntry(key: token, value: offset) in _offsets.entries)
            if (!_unlinked.contains(token)) token: offset,
        }),
        audioGains: Map.unmodifiable({
          for (final MapEntry(key: token, value: gain) in _gains.entries)
            if (!_unlinked.contains(token)) token: gain,
        }),
      ),
    );
  }

  // 🗣️I-20 (유저 2026-09-30): 「se 블록의 타입으로서 on off mono 타입
  // 추가」 — one of three, always; a grouped choice wears the pills. F-386
  // (유저 2026-10-17): 「타입 정하는곳에서 컷을 팝오버로 골라서 컷마다 타입
  // 다르게」 — the pills set the cut picked before them, in the list the
  // export's cut picker opens.
  Widget _typeField(AppStrings strings) {
    final picked = widget.cuts.where((cut) => cut.id == _cutId).firstOrNull;
    return AppWindowField(
      label: strings.seTypeLabel,
      child: Row(
        children: [
          PanelFlyoutButton(
            key: const ValueKey<String>('se-type-cut-picker'),
            label: picked?.name ?? '—',
            enabled: widget.cuts.isNotEmpty,
            entriesBuilder: () => widget.cuts.asFlyoutValueChoices(
              current: picked,
              choiceOf: (cut) => PanelFlyoutChoice(
                key: 'se-type-cut-${cut.id.value}',
                label: '${cut.name} · ${_seTypes.inCut(cut.id).label}',
              ),
              onPicked: (cut) => setState(() => _cutId = cut.id),
            ),
          ),
          const SizedBox(width: 8),
          PillStrip(
            items: [
              for (final type in SeLineType.values)
                PillItem(
                  keyValue: 'se-type-${type.name}',
                  label: type.label,
                  selected: _seTypes.inCut(_cutId) == type,
                  onTap: () => setState(
                    () => _seTypes = _seTypes.withCut(_cutId, type),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// The line in kana as the timesheet writes it (I-217-Q2): the draft, or
  /// what a hand made of it — and under it, always in its place, the word
  /// that a hand's reading is of an older line, and the draft offered back.
  Widget _readingField(AppStrings strings) {
    final theme = Theme.of(context);
    final old = seReadingIsOld(_hand, _dialogue);
    final toDraft = _hand == null ? null : _backToTheDraft;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppWindowTextField(
          label: strings.seReadingLabel,
          fieldKey: const ValueKey<String>('se-reading-field'),
          controller: _readingController,
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                old ? strings.seReadingOld : '',
                key: const ValueKey<String>('se-reading-old'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
            ControlPressClaim(
              onPressed: toDraft,
              child: TextButton(
                key: const ValueKey<String>('se-reading-to-draft'),
                onPressed: silentPress(toDraft),
                child: Text(strings.seReadingToDraft),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Two counts of frames beside each other, each given in the app's one
  /// count field (I-24: 「여러곳에서 쓰일테니 공용화」).
  Widget _counts(_SeCount first, _SeCount second) {
    Widget field(_SeCount count) => Expanded(
      child: FrameCountField(
        keyPrefix: count.keyPrefix,
        label: count.label,
        framesPerSecond: widget.frameRate.countingBase,
        initialEntry: AppFrameCountSettings.settings.value.lastEntry,
        count: count.shown,
        onEntryChanged: widget.onCountEntryChanged,
        onChanged: (to) => setState(() => count.give(to)),
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [field(first), const SizedBox(width: 12), field(second)],
    );
  }

  // 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper): 「현재
  // 편집창은 시간은 조절안하니까 추가로 se블록의 시간도 조절할수있는 항목
  // 넣고 … 패널 기준 시작위치항목도 넣자」 · 「끝은 끝 시간을 정하는게아니라
  // 길이이도록. 즉 시작 0+3이고 길이 2+0이면 패널기준 0+3위치에서 2+0의
  // 블록이 생기는거지」 — so the start moves the line whole.
  Widget _placeField(AppStrings strings) => _counts(
    (
      keyPrefix: 'se-line-start',
      label: strings.seLineStartLabel,
      shown: _place.start,
      give: (start) => _place = (start: start, length: _place.length),
    ),
    (
      keyPrefix: 'se-line-length',
      label: strings.seLineLengthLabel,
      shown: _place.length,
      give: (length) =>
          _place = (start: _place.start, length: math.max(1, length)),
    ),
  );

  // 🗣️F-496 ③ (유저 2026-10-28): 「대사 오프셋/글자별 코마 기능 … 글자별
  // 코마는 기본값 3코마, 오프셋은 기본값 0(1코마째부터 시작)」.
  Widget _spacingField(AppStrings strings) => _counts(
    (
      keyPrefix: 'se-dialogue-offset',
      label: strings.seDialogueOffsetLabel,
      shown: _spacing.offset,
      give: (offset) => _spacing = _spacing.copyWith(offset: offset),
    ),
    (
      keyPrefix: 'se-koma-per-glyph',
      label: strings.seKomaPerGlyphLabel,
      shown: _spacing.komaPerGlyph,
      give: (koma) => _spacing = _spacing.copyWith(komaPerGlyph: koma),
    ),
  );

  Widget _linkedAudioField(AppStrings strings) {
    final theme = Theme.of(context);
    final remaining = [
      for (final link in widget.linkedAudio)
        if (!_unlinked.contains(link.token)) link,
    ];
    return AppWindowField(
      label: strings.seLinkedAudioLabel,
      child: remaining.isEmpty
          ? Text(
              strings.seLinkedAudioNone,
              key: const ValueKey<String>('se-linked-audio-none'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final link in remaining) ...[
                  Row(
                    children: [
                      const Icon(Icons.graphic_eq, size: 16),
                      const SizedBox(width: 6),
                      Expanded(
                        child: EllipsisText(
                          link.label,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      ControlPressClaim(onPressed: () =>
                            setState(() => _unlinked.add(link.token)), child: TextButton(
                        key: ValueKey<String>(
                          'se-unlink-audio-${link.token}',
                        ),
                        onPressed: silentPress(() =>
                            setState(() => _unlinked.add(link.token))),
                        child: Text(strings.seUnlinkAudio),
                      )),
                    ],
                  ),
                  // Its start offset — the block's own (유저 2026-09-27), a
                  // count of frames given as every count of this window is.
                  // 🗣️F-710 (유저 2026-12-15): 「링크된 오디오 미리보기는
                  // 타이밍 조절에 큰 의미 없으니 삭제. 오프셋만 숫자 드래그
                  // 버튼 둠」 · 「제대로 오프셋이란 항목 만들어서 표시」.
                  // ↩️A strip of the sound's waveform slid under the block's
                  // window as it was dragged (09-27: 「드래그중 라이브로
                  // 파형움직이게」).
                  FrameCountField(
                    keyPrefix: 'se-offset-${link.token}',
                    label: strings.seAudioOffsetLabel,
                    framesPerSecond: widget.frameRate.countingBase,
                    initialEntry: AppFrameCountSettings.settings.value.lastEntry,
                    count: _offsets[link.token] ?? link.offsetFrames,
                    onEntryChanged: widget.onCountEntryChanged,
                    onChanged: (offset) {
                      setState(
                        () => _offsets[link.token] = audioOffsetInFile(
                          offset,
                          fileFrames: link.fileFrames,
                        ),
                      );
                      widget.onOffsetsShown?.call(Map.unmodifiable(_offsets));
                    },
                  ),
                  const SizedBox(height: 6),
                  // Its own gain — the level it was brought in at, a pro
                  // tool's clip gain; the row's volume over time is its
                  // 「오디오」 group's (유저 I-140: 「블록마다의 게인(한 값)은
                  // 남겨 블록 편집창에」).
                  FieldSlider(
                    key: ValueKey<String>('se-gain-${link.token}'),
                    min: 0,
                    max: 2,
                    value: _gains[link.token] ?? link.gain,
                    label: strings.audioGainLabel,
                    // A gain of 1 is 100%, as the row's volume reads — in
                    // whole per cents, which is what it holds (F-488).
                    unit: '%',
                    displayScale: 100,
                    divisions: 200,
                    onChanged: (gain) =>
                        setState(() => _gains[link.token] = gain),
                  ),
                  const SizedBox(height: 6),
                ],
              ],
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppText.strings;
    return InstanceEditDialogShell(
      title: widget.creating
          ? strings.seInstanceNewTitle
          : strings.seInstanceEditTitle,
      titleIcon: Icons.music_note_outlined,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 🗣️F-584 (유저 2026-11-12): 「se블록의 이름/대사는 1줄만 허용.
          // 엔터누르면 해당 편집창의 저장버튼 작동하도록」 — Enter in either is
          // the window's primary button, as in every one-line field of a
          // window (`AppPromptDialog`, the work settings). ↩️The dialogue
          // took line breaks (since 07-09, nobody's order) that a block,
          // laying its glyphs along one line, had no place for.
          UsedNameField(
            label: strings.seNameLabel,
            fieldKey: const ValueKey<String>('se-name-field'),
            controller: _seNameController,
            used: widget.usedNames,
          ),
          const SizedBox(height: 12),
          _typeField(strings),
          const SizedBox(height: 12),
          AppWindowTextField(
            label: strings.seDialogueLabel,
            emphasized: true,
            fieldKey: const ValueKey<String>('se-dialogue-field'),
            controller: _dialogueController,
            autofocus: true,
          ),
          const SizedBox(height: 12),
          _readingField(strings),
          const SizedBox(height: 12),
          _placeField(strings),
          const SizedBox(height: 12),
          _spacingField(strings),
          const SizedBox(height: 12),
          _linkedAudioField(strings),
        ],
      ),
      onSubmit: _submit,
    );
  }
}

/// One count of the window: what it shows, and what a hand's count does.
typedef _SeCount = ({
  String keyPrefix,
  String label,
  int shown,
  void Function(int count) give,
});
