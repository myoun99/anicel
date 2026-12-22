import '../../models/camera_instruction.dart';
import '../../models/camera_moves.dart' show CameraMove, cameraTurnTerm;
import '../../models/exposure_instruction.dart';
import '../../models/import/import_warning.dart' show ImportWarning;
import '../../models/layer.dart' show Layer;

/// The camerawork the Toei digital timesheet knows, in the program's own
/// order: an XDTS names a term by its word here, a TDTS by its place —
/// counted from 0.
///
/// 🚨A WORD THAT IS NOT IN HERE IS NO TERM TO IT, spelled however close:
/// 「PAN (A→B)」 — and 「DF(強)」 — came out there as a fade-in's wedge with no
/// name on it (관제 2026-12-20, the program itself, v3.8.0, card our-xdts-
/// reads-wrong-in-the-toei-timesheet-app).
///
/// 🔎Read off the program's menu 2026-12-19 (card a-digital-timesheet-comes-
/// in-and-goes-out-whole), four of them by saving a sheet as well: PAN 12 ·
/// BL K 29 · Rack Focus 34 · DF1 39. The nine samples bear out 4 · 12 where
/// their handwriting says the term, and remaping's `lib_TDTS.js`
/// (kiyo-nekomataya/remaping) counts the same.
const List<String> digitalSheetTerms = [
  'FI', 'FO', 'WI', 'WO', 'OL', //
  'CAM SHAKE S', 'CAM SHAKE M', 'CAM SHAKE L', //
  'TU', 'TB', 'ZI', 'ZO', //
  'PAN', 'PAN UP', 'PAN DOWN', 'TILT', 'FOLLOW', //
  'CU', 'CD', 'DOLLY', 'MULTI', 'Fairing', 'SL', 'Strobo1', //
  'Rotate TU', 'Rotate TB', 'Handy S', 'Handy M', 'Handy L', //
  'BL K', 'W K', 'SUBLINA', 'TFlash', 'HI CON', 'Rack Focus', //
  'OverEX', 'UnderEX', 'ParsSL', 'JumpSL', //
  'DF1', 'DF2', 'DF3', 'Fog1', 'Fog2', 'Fog3', //
  'BOKEH S', 'BOKEH M', 'BOKEH L', //
  'FIX', 'PAN TU', 'PAN TB', 'FollowPan', 'Rolling', 'Q TU', 'Q TB', //
  'Focus IN', 'Focus Out', 'WaveGlass S', 'WaveGlass M', 'WaveGlass L', //
  'Wipe', 'IrisIN', 'IrisOut', 'Insert', 'CutIN', //
  'Blur1', 'Blur2', 'Blur3', 'WipeIN', 'Bar', 'D TU', 'D TB', 'Tuke Pan', //
];

/// The word of [digitalSheetTerms] each standard term is
/// ([CameraInstructionSet.standard], by its id — never renamed).
const Map<String, String> _termById = {
  'fi': 'FI',
  'fo': 'FO',
  'wi': 'WI',
  'wo': 'WO',
  'ol': 'OL',
  'tu': 'TU',
  'tb': 'TB',
  'pan': 'PAN',
  'follow': 'FOLLOW',
  'sl': 'SL',
  'fix': 'FIX',
  'qtu': 'Q TU',
  'qtb': 'Q TB',
  'wipe': 'Wipe',
};

/// The effects it names by how strongly they are laid: 1 · 2 · 3 is its 弱 ·
/// 中 · 強 (its own words, 2026-12-19), which is a block's own strength. S.I
/// has no word in it.
///
/// 🗣️a-timesheet-exports-as-tdts-Q2 (유저 2026-12-18 → c): 「tdts는 to_ai
/// 폴더에 넣어놧는데 그거로 단계 유추하고, 기본 c방식으로」 — the terms the
/// list names as they are, and the levels where they can be told. ↩️No level
/// was written till the program was read: none of the nine samples has one.
const Map<String, String> _leveledTermById = {
  'df': 'DF',
  'fog': 'Fog',
  'blur': 'Blur',
};

/// The words of [digitalSheetTerms] our vocabulary has one term for: a PAN
/// keeps the sheet's own word as its text.
///
/// 🗣️I-225 (유저 2026-12-14): 「PAN만 남기고 PAN up이랑 down 삭제」.
const Set<String> _pansOfTheirOwnWord = {'PAN UP', 'PAN DOWN'};

/// The word of [digitalSheetTerms] [event] is: what it says ([label]) where
/// that is spelled as one of them, else its mark's. None where it has none:
/// an effect no strength was picked for is neither its 1 nor its 2.
String? digitalSheetTermOf(InstructionEvent event, String label) =>
    digitalSheetTerms.contains(label)
    ? label
    : switch ((_leveledTermById[event.instructionId], event.strength)) {
        (final effect?, final strength?) => '$effect${strength.index + 1}',
        _ => _termById[event.instructionId],
      };

/// Whether [event] is an effect the list names by its strength alone, with
/// none picked for it.
bool _asksStrength(InstructionEvent event) =>
    _leveledTermById.containsKey(event.instructionId) && event.strength == null;

/// What [event] writes beside its [term] ([digitalSheetTermOf]): its own
/// text, where the term is not that text already, and its A → B. Empty
/// where it writes nothing more; with no term, its text is its name.
String digitalSheetWritingBeside(InstructionEvent event, String? term) {
  final InstructionEvent(:text, :valueA, :valueB) = event;
  return [
    if (term != null && text != null && text != term) text,
    if (valueA != null || valueB != null) '(${valueA ?? ''}→${valueB ?? ''})',
  ].join(' ');
}

/// What a format says of an instruction the one who opens its file does not
/// read as the sheet says it: a term the Toei has no word for
/// ([digitalSheetTerms]), one it has by a strength none was picked for, and
/// what is written beside a term — null where the format holds that.
typedef DigitalSheetMisses = ({
  ImportWarning Function(String term) unknown,
  ImportWarning Function(String term) byStrength,
  ImportWarning? beside,
});

/// What [says] has to say of [rows]' instructions on a sheet of [duration]
/// frames, each that starts on it — each thing once.
///
/// 🚨(관제 2026-12-20) 「조용히 빠지는 것은 안 된다」.
Set<ImportWarning> digitalSheetMissesOf(
  Iterable<Layer> rows, {
  required int duration,
  required CameraInstructionDef? Function(String instructionId)? defById,
  required DigitalSheetMisses says,
}) {
  ImportWarning? ofEvent(InstructionEvent event) {
    final label = event.displayLabel(event.defIn(defById));
    final term = digitalSheetTermOf(event, label);
    if (term == null && label.isNotEmpty) {
      return _asksStrength(event)
          ? says.byStrength(label)
          : says.unknown(label);
    }
    return digitalSheetWritingBeside(event, term).isEmpty ? null : says.beside;
  }

  return {
    for (final row in rows)
      for (final MapEntry(key: start, value: event)
          in row.instructions.entries)
        if (start < duration) ?ofEvent(event),
  };
}

/// The word of [digitalSheetTerms] the camera row's [move] is.
///
/// A zoom that turns as well has a word of its own there. A turn has none,
/// alone or with a pan, and is a PAN: the numbers written after the word
/// say how it turns. ⛔Never ローリング, which asks the one who shoots it to
/// sway the picture as a ship does (판단 = 관제, 2026-12-20) — nor our own
/// 回転: a word it does not know it draws as a fade's wedge.
String digitalSheetTermOfMove(CameraMove move) =>
    switch ((move.term, move.turning)) {
      ('tu', true) => 'Rotate TU',
      ('tb', true) => 'Rotate TB',
      (cameraTurnTerm, _) => 'PAN',
      (final term, _) => _termById[term]!,
    };

/// What a sheet's word for a camerawork is here — [digitalSheetTermOf] read
/// back, over a [vocabulary] that takes in the terms it lacked.
class DigitalSheetWords {
  DigitalSheetWords(this.vocabulary);

  /// The vocabulary the sheet was read with: the one given, and each of
  /// [digitalSheetTerms] it had no term for that the sheet says.
  CameraInstructionSet vocabulary;

  /// [word] as an instruction: the standard term it is, else the
  /// vocabulary's term of that name, else a term of that name added — where
  /// the Toei has it as one. Any other word is writing with no mark, as
  /// Clip Studio's track labels and a hand's notes are.
  ExposureInstruction read(String word) {
    if (_pansOfTheirOwnWord.contains(word) &&
        vocabulary.defById('pan') != null) {
      return ExposureInstruction(instructionId: 'pan', text: word);
    }
    for (final MapEntry(key: id, value: effect) in _leveledTermById.entries) {
      for (final strength in InstructionStrength.values) {
        if (word == '$effect${strength.index + 1}' &&
            vocabulary.defById(id) != null) {
          return ExposureInstruction(instructionId: id, strength: strength);
        }
      }
    }
    final standard = _termById.entries
        .where((term) => term.value == word)
        .map((term) => term.key)
        .where((id) => vocabulary.defById(id) != null)
        .firstOrNull;
    final known =
        standard ??
        vocabulary.defs.where((def) => def.name == word).firstOrNull?.id;
    if (known != null) {
      return ExposureInstruction(instructionId: known);
    }
    if (!digitalSheetTerms.contains(word)) {
      return ExposureInstruction(instructionId: null, text: word);
    }
    final added = CameraInstructionDef(
      id: vocabulary.freeCustomId(),
      name: word,
      iconKey: 'note',
    );
    vocabulary = CameraInstructionSet(defs: [...vocabulary.defs, added]);
    return ExposureInstruction(instructionId: added.id);
  }
}
