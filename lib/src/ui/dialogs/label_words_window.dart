import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/app_language.dart';
import '../../models/label_words.dart';
import '../../models/layer_process.dart';
import '../../models/revise_letters.dart';
import '../../services/label_words_file.dart';
import '../session/project_settings.dart';
import '../text/app_strings.dart';
import '../text/model_vocabulary.dart';
import '../timeline/layer_label_controls.dart' show layerStepLabel;
import '../widgets/app_icon_button.dart';
import '../widgets/app_window.dart';
import '../widgets/ellipsis_text.dart';
import '../widgets/settings_rows.dart';
import 'preset_file_doors.dart';

/// A work's label words as a preset file reaches them: brought into the
/// work on screen as one undo step ([ProjectSettings.setLabelWords]).
PresetShelf labelWordsShelf(ProjectSettings settings) => presetShelf(
  labelWordsDocument,
  read: (file) => [?labelWordsIn(file)],
  keep: (brought) {
    settings.setLabelWords(brought.last);
    return [AppText.strings.labelWordsBrought];
  },
);

/// 「색 라벨 설정」 over [context]: the short forms of the work's labels, a
/// language at a time, and its corrections' suffixes — saved into the work
/// as one undo step.
Future<void> showLabelWordsWindow(
  BuildContext context, {
  required ProjectSettings settings,
  required String workName,
  required List<PresetShelf> Function() shelves,
}) => showDialog<void>(
  context: context,
  builder: (context) => LabelWordsWindow(
    settings: settings,
    workName: workName,
    shelves: shelves,
  ),
);

/// 🗣️each-labels-short-form-and-suffix-are-set-from-its-list (유저
/// 2026-12-20): 「색라벨리스트팝오버에서 설정버튼 만들고, 거기서 라벨마다
/// 축약어,접미사 설정가능」 — drawn as -Q1 ⓐ (「언어를 하나씩 골라 고친다」):
/// the language picked at the top, the stages and the corrections side by
/// side under it.
///
/// A field left empty goes by the app's word, which it shows greyed — so a
/// row's reset empties it, and 「모두 초기화」 empties them all.
class LabelWordsWindow extends StatefulWidget {
  const LabelWordsWindow({
    super.key,
    required this.settings,
    required this.workName,
    required this.shelves,
  });

  final ProjectSettings settings;
  final String workName;
  final List<PresetShelf> Function() shelves;

  @override
  State<LabelWordsWindow> createState() => _LabelWordsWindowState();
}

class _LabelWordsWindowState extends State<LabelWordsWindow> {
  late LabelWords _words = widget.settings.labelWords;
  AppLanguage _language = AppText.language;

  final _shortForms = <(AppLanguage, LabelStep), TextEditingController>{};
  final _suffixes = <LayerRevise, TextEditingController>{};

  TextEditingController _shortFormField(LabelStep step) =>
      _shortForms.putIfAbsent(
        (_language, step),
        () => TextEditingController(
          text: _words.shortFormOf(step, _language) ?? '',
        ),
      );

  TextEditingController _suffixField(LayerRevise correction) =>
      _suffixes.putIfAbsent(
        correction,
        () => TextEditingController(text: _written(_words, correction)),
      );

  /// [correction]'s own suffixes in [words] as its field writes them.
  static String _written(LabelWords words, LayerRevise correction) =>
      (words.suffixes[correction] ?? const []).join(', ');

  /// Every field as [_words] has it — after a file was brought in, or all
  /// were reset.
  void _show(LabelWords words) {
    _words = words;
    for (final MapEntry(key: (language, step), value: field)
        in _shortForms.entries) {
      field.text = words.shortFormOf(step, language) ?? '';
    }
    for (final MapEntry(key: correction, value: field) in _suffixes.entries) {
      field.text = _written(words, correction);
    }
  }

  @override
  void dispose() {
    for (final field in [..._shortForms.values, ..._suffixes.values]) {
      field.dispose();
    }
    super.dispose();
  }

  static String? _typed(String text) =>
      text.trim().isEmpty ? null : text.trim();

  void _typeShortForm(LabelStep step, String text) => setState(
    () => _words = _words.withShortForm(_language, step, _typed(text)),
  );

  void _typeSuffixes(LayerRevise correction, String text) => setState(
    () => _words = _words.withSuffixes(correction, _typedSuffixes(text)),
  );

  /// The suffixes [text] writes, a comma between two — a Japanese or a
  /// Chinese keyboard's too — each once.
  static List<String> _typedSuffixes(String text) => {
    for (final each in text.split(RegExp('[,，、]')))
      ?_typed(each)?.toLowerCase(),
  }.toList();

  void _resetRow(LabelStep step) => setState(() {
    _shortFormField(step).clear();
    _words = _words.withShortForm(_language, step, null);
    if (step case final LayerRevise correction) {
      _suffixField(correction).clear();
      _words = _words.withSuffixes(correction, const []);
    }
  });

  /// What is wrong with [correction]'s own suffixes, if anything: a letter
  /// the names cannot be read by, or letters another correction is known
  /// by — a picture would come in wearing the wrong label.
  String? _suffixWarning(LayerRevise correction) {
    final own = _words.suffixes[correction];
    if (own == null) {
      return null;
    }
    if (!own.every(RegExp(r'^[a-z]+$').hasMatch)) {
      return AppText.strings.labelWordsSuffixLettersOnly;
    }
    final letters = _words.letters;
    final taken = LayerRevise.values.any(
      (other) => other != correction && letters.allOf(other).any(own.contains),
    );
    return taken ? AppText.strings.labelWordsSuffixTaken : null;
  }

  bool get _savable => LayerRevise.values.every(
    (correction) => _suffixWarning(correction) == null,
  );

  void _save() {
    widget.settings.setLabelWords(_words);
    Navigator.of(context).pop();
  }

  Future<void> _export() => handPresetFileToUser(
    context,
    name: widget.workName,
    kind: AppText.strings.labelWordsTitle,
    contents: () => labelWordsSettingsFile(_words),
  );

  Future<void> _import() async {
    await pickPresetFiles(context, widget.shelves());
    if (mounted) {
      setState(() => _show(widget.settings.labelWords));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppText.strings;
    return AppWindow(
      windowKey: const ValueKey<String>('label-words-window'),
      title: strings.labelWordsTitle,
      titleIcon: Icons.settings_outlined,
      onClose: () => Navigator.of(context).pop(),
      width: 640,
      leadingActions: _fileActions(),
      actions: _closeActions(),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          settingsEnumPickerRow(
            keyValue: 'label-words-language',
            label: strings.labelWordsLanguage,
            value: _language,
            values: AppLanguage.values,
            labelOf: (language) => language.displayName,
            onPicked: (language) => setState(() => _language = language),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) =>
                _columns(sideBySide: constraints.maxWidth >= _bothColumns),
          ),
        ],
      ),
    );
  }

  /// All reset, and the words out to a file and in from one.
  List<AppWindowAction> _fileActions() {
    final strings = AppText.strings;
    return [
      AppWindowAction(
        actionKey: const ValueKey<String>('label-words-reset-all'),
        label: strings.labelWordsResetAll,
        resets: true,
        onPressed: _words.isNone
            ? null
            : () => setState(() => _show(LabelWords.none)),
      ),
      AppWindowAction(
        actionKey: const ValueKey<String>('label-words-export'),
        label: strings.keptPresetExport,
        onPressed: () => unawaited(_export()),
      ),
      AppWindowAction(
        actionKey: const ValueKey<String>('label-words-import'),
        label: strings.keptPresetImport,
        onPressed: () => unawaited(_import()),
      ),
    ];
  }

  List<AppWindowAction> _closeActions() {
    final strings = AppText.strings;
    return [
      AppWindowAction(
        actionKey: const ValueKey<String>('label-words-cancel'),
        label: strings.commonCancel,
        onPressed: () => Navigator.of(context).pop(),
      ),
      AppWindowAction(
        actionKey: const ValueKey<String>('label-words-save'),
        label: strings.commonSave,
        emphasis: AppWindowActionEmphasis.primary,
        enters: true,
        onPressed: _savable ? _save : null,
      ),
    ];
  }

  /// The processes' column and the corrections', side by side or — in a
  /// window as narrow as a phone's, which left a field no room for its
  /// letters — the one under the other. The corrections' is the wider by the
  /// field more a row of it has: a list of suffixes is read whole.
  Widget _columns({required bool sideBySide}) {
    final strings = AppText.strings;
    final stages = _column(strings.labelWordsStages, [
      for (final stage in LayerProcess.values) _row(stage),
    ], suffixes: false);
    final corrections = _column(strings.labelWordsCorrections, [
      for (final correction in LayerRevise.values) _row(correction),
    ], suffixes: true);
    return sideBySide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 24,
            children: [
              Expanded(flex: 2, child: stages),
              Expanded(flex: 3, child: corrections),
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [stages, corrections],
          );
  }

  /// A column under its caps: its kind of label, the short form, and — the
  /// corrections' — the suffix.
  Widget _column(String kind, List<Widget> rows, {required bool suffixes}) {
    final strings = AppText.strings;
    final cap = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SizedBox(width: _nameWidth, child: Text(kind, style: cap)),
            Expanded(child: Text(strings.labelWordsShortForm, style: cap)),
            if (suffixes) ...[
              const SizedBox(width: _gap),
              Expanded(child: Text(strings.exSuffix, style: cap)),
            ],
            const SizedBox(width: _gap + _resetWidth),
          ],
        ),
        const SizedBox(height: 4),
        ...rows,
      ],
    );
  }

  Widget _row(LabelStep step) {
    final slug = switch (step) {
      final LayerProcess stage => 'stage-${stage.jsonValue}',
      final LayerRevise correction => 'correction-${correction.jsonValue}',
    };
    final correction = step is LayerRevise ? step : null;
    final own =
        _words.shortFormOf(step, _language) != null ||
        (correction != null && _words.suffixes[correction] != null);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        // By the words, not the boxes: a field with its warning under it is
        // taller than its line.
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          SizedBox(
            width: _nameWidth,
            child: EllipsisText(layerStepLabel(step)),
          ),
          Expanded(
            child: AppWindowTextField(
              // A field a language's: the one picked shows its own.
              key: ValueKey<String>('label-words-$slug-${_language.name}'),
              fieldKey: ValueKey<String>('label-words-short-form-$slug'),
              label: null,
              controller: _shortFormField(step),
              hint: step.abbreviationFor(_language),
              onChanged: (text) => _typeShortForm(step, text),
            ),
          ),
          if (correction != null) ...[
            const SizedBox(width: _gap),
            Expanded(
              child: AppWindowTextField(
                fieldKey: ValueKey<String>('label-words-suffix-$slug'),
                label: null,
                controller: _suffixField(correction),
                hint: ReviseLetters.standard.allOf(correction).join(', '),
                errorText: _suffixWarning(correction),
                onChanged: (text) => _typeSuffixes(correction, text),
              ),
            ),
          ],
          const SizedBox(width: _gap),
          Baseline(
            baseline: AppIconButtonSize.bar.height / 2 + _overTheLine,
            baselineType: TextBaseline.alphabetic,
            child: AppIconButton(
              keyValue: 'label-words-reset-$slug',
              tooltip: AppText.strings.commonReset,
              icon: const Icon(Icons.restart_alt),
              resets: true,
              onPressed: own ? () => _resetRow(step) : null,
            ),
          ),
        ],
      ),
    );
  }
}

/// The least width both columns stand in side by side.
const double _bothColumns = 520;

const double _nameWidth = 96;
const double _gap = 8;
const double _resetWidth = 32;

/// How far over its baseline a field's words have their middle.
const double _overTheLine = 5;
