import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../core/on_a_worker.dart';
import '../models/dialogue_reading.dart';
import '../models/project.dart';
import '../native/reading_draft.dart';

/// The words the timesheet writes for an SE block's [line] (I-217): the
/// reading a hand wrote ([hand]), and where none did, the line's draft in
/// kana ([DialogueReader.kanaDraftOf]) — the paper and the XDTS file alike.
///
/// The conte paper and the rows keep the dialogue as written
/// ([dialogueInKana]'s order).
String sheetDialogueOf(String line, SeReading? hand) =>
    hand?.kana ?? DialogueReader.kanaDraftOf(line);

/// The lines of [project]'s SE rows no hand read: what its sheets and its
/// rows ask a draft of as they are first shown ([sheetDialogueOf]).
Set<String> dialogueToDraft(Project project) => {
  for (final track in project.tracks)
    for (final layer in track.seLayers)
      for (final frame in layer.frames)
        if (frame.seReading == null) frame.name ?? '',
};

/// The app's one reader of dialogue: a line's kana draft, kept by the
/// line's own words so a sheet that paints the same lines again asks the
/// engine nothing.
///
/// The engine's dictionary is 28 MB while held (I-217, measured): a
/// surface that reads line after line holds it ([hold]) while it shows —
/// the timesheet, the SE window — and it is let go when the last lets go.
/// A read outside every hold lets it go at once.
///
/// 🚨UNPACKED AND LET GO ON A WORKER WHERE IT CAN BE: a project's lines are
/// drafted as it opens ([draftAhead]), and a window that is to be typed in
/// has the dictionary made ready ([makeReady]). ↩️Till 2026-12-27 the first
/// row built with a line unpacked it where it was built, and let it go
/// there — a row at a time: the user's app stood 0.50 s in the one and
/// 0.49 s in the other (12-26, card the-dialogue-dictionary-is-unpacked-
/// while-the-screen-is-built).
abstract final class DialogueReader {
  static final Map<String, String> _drafts = {};

  /// How many lines' drafts are kept — the first kept goes first.
  static const int _kept = 4096;

  static int _holders = 0;

  /// Whether the dictionary was unpacked and not let go since.
  static bool _unpacked = false;

  /// How many hold the dictionary now ([hold]).
  @visibleForTesting
  static int get debugHolders => _holders;

  /// How many times the dictionary was let go — what the engine does not
  /// say.
  @visibleForTesting
  static int debugLetGoes = 0;

  /// How many lines this isolate drafted itself — none a worker did.
  @visibleForTesting
  static int debugDraftedHere = 0;

  /// How often this isolate gave the dictionary back itself — never where a
  /// worker did.
  @visibleForTesting
  static int debugReleasedHere = 0;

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
    final kana = _drafted(line);
    _keep(line, kana);
    _wasUnpacked();
    return kana;
  }

  static void _keep(String line, String kana) {
    if (_drafts.length >= _kept) {
      _drafts.remove(_drafts.keys.first);
    }
    _drafts[line] = kana;
  }

  /// The drafts of [lines] made on a worker and kept: what shows them first
  /// asks the engine nothing ([kanaDraftOf]). No more of them than are kept.
  static Future<void> draftAhead(Iterable<String> lines) async {
    final asked = {
      for (final line in lines)
        if (line.isNotEmpty && !_drafts.containsKey(line)) line,
    }.take(_kept).toList();
    if (asked.isEmpty) {
      return;
    }
    final drafted = await onAWorker(_draftsJob(asked));
    for (final (at, kana) in drafted.indexed) {
      _keep(asked[at], kana);
    }
    _wasUnpacked();
  }

  /// Unpacks the dictionary on a worker, for a window whose lines are typed:
  /// the engine holds one for the whole app.
  static Future<void> makeReady() async {
    if (_unpacked) {
      return;
    }
    await onAWorker(_unpack);
    _wasUnpacked();
  }

  /// A draft was made, so the dictionary is unpacked — let go again where
  /// nothing holds it.
  static void _wasUnpacked() {
    _unpacked = true;
    if (_holders == 0) {
      _letGo();
    }
  }

  /// Keeps the dictionary until the matching [letGo].
  static void hold() => _holders += 1;

  static void letGo() {
    _holders -= 1;
    if (_holders == 0) {
      _letGo();
    }
  }

  /// 🚨On a worker: giving its memory back is the system's to do, and takes
  /// what it takes.
  static void _letGo() {
    if (!_unpacked) {
      return;
    }
    _unpacked = false;
    debugLetGoes += 1;
    unawaited(onAWorker(_release));
  }
}

String _drafted(String line) {
  DialogueReader.debugDraftedHere += 1;
  return dialogueInKana(draftDialogueReading(line));
}

/// [DialogueReader.draftAhead]'s job, in a function of its own so that what
/// crosses is [lines] alone ([onAWorkerReporting] has why).
List<String> Function() _draftsJob(List<String> lines) =>
    () => lines.map(_drafted).toList();

void _release() {
  DialogueReader.debugReleasedHere += 1;
  releaseDialogueReader();
}

/// Reads a word, which is what unpacks the dictionary.
void _unpack() => _drafted('読');
