import 'package:flutter/foundation.dart' show visibleForTesting;

import '../models/dialogue_reading.dart';
import '../native/reading_draft.dart';

/// The words the timesheet writes for an SE block's [line] (I-217): the
/// reading a hand wrote ([hand]), and where none did, the line's draft in
/// kana ([DialogueReader.kanaDraftOf]) — the paper and the XDTS file alike.
///
/// The conte paper and the rows keep the dialogue as written
/// ([dialogueInKana]'s order).
String sheetDialogueOf(String line, SeReading? hand) =>
    hand?.kana ?? DialogueReader.kanaDraftOf(line);

/// The app's one reader of dialogue: a line's kana draft, kept by the
/// line's own words so a sheet that paints the same lines again asks the
/// engine nothing.
///
/// The engine's dictionary is 28 MB while held (I-217, measured): a
/// surface that reads line after line holds it ([hold]) while it shows —
/// the timesheet, the SE window — and it is let go when the last lets go.
/// A read outside every hold lets it go at once.
abstract final class DialogueReader {
  static final Map<String, String> _drafts = {};

  /// How many lines' drafts are kept — the first kept goes first.
  static const int _kept = 4096;

  static int _holders = 0;

  /// How many hold the dictionary now ([hold]).
  @visibleForTesting
  static int get debugHolders => _holders;

  /// How many times the dictionary was let go — what the engine does not
  /// say.
  @visibleForTesting
  static int debugLetGoes = 0;

  /// [line]'s draft in kana: each word with kanji in its reading, every
  /// other word as written.
  static String kanaDraftOf(String line) {
    if (line.isEmpty) {
      return line;
    }
    final kept = _drafts[line];
    if (kept != null) {
      return kept;
    }
    final kana = dialogueInKana(draftDialogueReading(line));
    if (_drafts.length >= _kept) {
      _drafts.remove(_drafts.keys.first);
    }
    _drafts[line] = kana;
    if (_holders == 0) {
      _letGo();
    }
    return kana;
  }

  /// Keeps the dictionary until the matching [letGo].
  static void hold() => _holders += 1;

  static void letGo() {
    _holders -= 1;
    if (_holders == 0) {
      _letGo();
    }
  }

  static void _letGo() {
    debugLetGoes += 1;
    releaseDialogueReader();
  }
}
