/// Reading and writing the app's own settings files — the small versioned
/// JSON documents beside the project data, not project data itself.
///
/// ⛔TWELVE STORES WROTE THIS OUT. The exists check, the decode, the
/// version gate and the catch-everything were copied per settings kind,
/// which is twelve places for one of them to start THROWING where its
/// neighbours return the defaults — and a settings file that cannot be
/// read must never stop the app from starting.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/one_pass_at_a_time.dart';
import '../../native/app_file.dart';

/// The document in [filePath] — the one saved last, landed or not — or null
/// when it is missing, unreadable, or stamped with a version this build does
/// not know.
///
/// ⚠️Null means "use the defaults", for every reason at once, ON PURPOSE:
/// a corrupt settings file and a missing one are the same situation to
/// every caller, and telling them apart would only invite one of them to
/// be handled and the other forgotten.
///
/// ⚠️The exists check is a FAST PATH, not the thing that answers null: a
/// missing file is the ordinary first-run case and reading one throws, so
/// the catch below would answer null without it. Measured 2026-09-05 — a
/// mutant that deletes the check survives, which is why this says so
/// rather than leaving the next reader to decide it is redundant.
Future<T?> loadVersionedSettings<T>({
  required String filePath,
  required int version,
  required T? Function(Map<String, dynamic> json) fromJson,
}) async {
  try {
    final owed = _SettingsFileWrites.owedTo(filePath);
    final file = File(filePath);
    if (owed == null ? !await file.exists() : owed.text == null) {
      return null;
    }
    return _liftVersionedSettings(
      owed?.text ?? await file.readAsString(),
      version: version,
      fromJson: fromJson,
    );
  } on Object {
    return null;
  }
}

/// The part of a load that is not IO: decode, version-gate, lift. Shared
/// by both readers the way the SDK's own `readAsString` and
/// `readAsStringSync` share their decode — only the IO half is per colour.
/// Throws on a corrupt document; each shell's catch turns that into null.
T? _liftVersionedSettings<T>(
  String text, {
  required int version,
  required T? Function(Map<String, dynamic> json) fromJson,
}) => liftVersionedSettingsDocument(
  jsonDecode(text) as Map<String, dynamic>,
  version: version,
  fromJson: fromJson,
);

/// What a settings [document] holds — one a store wrote, or one carried in
/// a settings file (I-142) — or null when it is stamped with a version this
/// build does not know. Throws on a corrupt one, as the readers' decode
/// does.
T? liftVersionedSettingsDocument<T>(
  Map<String, dynamic> document, {
  required int version,
  required T? Function(Map<String, dynamic> json) fromJson,
}) {
  if ((document['version'] as int? ?? 0) > version) {
    return null;
  }
  return fromJson(document);
}

/// [json] stamped with [version], as a store writes it.
Map<String, dynamic> versionedSettingsDocument(
  int version,
  Map<String, dynamic> json,
) => {'version': version, ...json};

/// Writes [json] to [filePath] under [version], creating the directory.
/// The future completes once the file holds this document or a newer one.
///
/// 🚨★★A SETTINGS FILE HOLDS WHAT WAS SAVED LAST. Two `writeAsString`s
/// into one file promise nothing about the order they finish in, and each
/// truncates before it writes, so two in flight at once interleave and the
/// longer one's tail outlives the shorter. So each file is written ONE AT A
/// TIME, in the order the saves were asked; while one write is on its way,
/// only the NEWEST document waits behind it — a file is written whole, so
/// the ones in between can only ever be overwritten by it.
///
/// ⛔FOUR STORES FOUND THIS ONE AT A TIME and each fixed only itself: the
/// shortcut overrides chained their writes (2026-07-11), the brush preset
/// library queued its own (2026-09-09: a rename landed after the delete
/// that followed it and brought the preset back), the workspace layout
/// chained its (2026-09-26: two writes interleaved into a file no restore
/// could read, and the whole arrangement was lost), and the brush hand
/// bank went synchronous (2026-09-27, F-181: a save of the old bank
/// finished after the reset's and put the forgotten values back). The
/// other settings files had nothing (board
/// `settings-writes-land-out-of-order`). The law lives here now, for every
/// settings file.
///
/// ⚠️Asynchronous ON PURPOSE — the caller does not wait on the disk.
/// Measured 2026-09-30 on this Windows machine under load: a synchronous
/// write of 1.2 KB held the calling isolate 1.5 ms at the median and 7 ms at
/// the 99th percentile, and the 30 KB brush preset library 14 ms at the
/// median — a frame, on the UI isolate, per save.
///
/// ↩️Three stores wrote synchronously till 2026-12-24, by a twin of this
/// that is gone: the brush hand bank, the recent list and the export
/// window's settings. Beside another program's reading, a small file of the
/// app's container took up to 378 ms to open and 186 ms to write (main PC)
/// — and the brush bank's write came 0.4 s after its size was set, which is
/// under the next stroke.
///
/// A write that fails leaves the file as it was and never reaches the
/// caller, whose live state stays valid — settings are best-effort. So does
/// a document JSON cannot hold (a NaN): it is not written at all.
Future<void> saveVersionedSettings({
  required String filePath,
  required int version,
  required Map<String, dynamic> json,
}) {
  final String text;
  try {
    text = _versionedText(version, json);
  } on Object {
    return Future<void>.value();
  }
  return _SettingsFileWrites.of(filePath).save(text);
}

String _versionedText(int version, Map<String, dynamic> json) =>
    jsonEncode(versionedSettingsDocument(version, json));

/// The disk half of an asynchronous save, in place of the real one — a test
/// holds a write open with it to see what waits behind. Null puts the real
/// write back.
@visibleForTesting
set debugSettingsFileWrite(
  Future<void> Function(String filePath, String text)? write,
) => _writeOverride = write;

Future<void> Function(String filePath, String text)? _writeOverride;

Future<void> _writeSettingsFile(String filePath, String text) async {
  final file = File(filePath);
  await file.parent.create(recursive: true);
  await file.writeAsString(text);
}

/// The settings file at [filePath] gone — what its store reads as its
/// defaults — in its turn: after a save already on its way, and in place of
/// one still waiting ([saveVersionedSettings]'s law, for the one change that
/// is no document).
///
/// 🗣️I-142-Q3 (유저 2026-10-29): 「전부 갈아끼운다」 — 「통째로 바뀐다(백업
/// 복원처럼)」: a setting the settings file left at its defaults is put back
/// at them. Removed out of turn, a save still on its way would write the old
/// value back over the defaults.
Future<void> removeVersionedSettings(String filePath) =>
    _SettingsFileWrites.of(filePath).remove();

Future<void> _removeSettingsFile(String filePath) async {
  final file = File(filePath);
  if (await file.exists()) {
    await file.delete();
  }
}

/// A settings file saved once its changes have rested for [rest] — those a
/// slider or a splitter makes come a frame apart, and the last is the one
/// kept.
///
/// ↩️The brush hand bank and the workspace layout each held a timer of
/// their own till 2026-12-24, which a closing app did not know of: what was
/// set less than its rest before the window closed was not kept
/// ([settingsFilesLanded]). And the workspace, as it went, wrote the one and
/// dropped the other.
final class SettingsSavedAtRest {
  SettingsSavedAtRest(this.rest, this._save);

  final Duration rest;
  final Future<void> Function() _save;
  Timer? _due;

  /// Those with a change not saved yet.
  static final Set<SettingsSavedAtRest> _waiting = {};

  /// A change: saved [rest] from now, unless another comes first.
  void changed() {
    _due?.cancel();
    _due = Timer(rest, saveNow);
    _waiting.add(this);
  }

  /// Saved at once, where a change waits.
  void saveNow() {
    if (_waiting.remove(this)) {
      _due?.cancel();
      _due = null;
      unawaited(_save());
    }
  }
}

/// Every setting changed so far, in its file: what a closing app waits for,
/// since nothing after it writes one.
Future<void> settingsFilesLanded() async {
  for (final changed in [...SettingsSavedAtRest._waiting]) {
    changed.saveNow();
  }
  await Future.wait([
    for (final file in _SettingsFileWrites._byFile.values)
      file._writes.settled(),
  ]);
}

/// One settings file's writes: the one on its way, and the newest document
/// waiting behind it ([saveVersionedSettings]) — or the file's removal
/// ([removeVersionedSettings]), a `null` text. One per file, for the run —
/// the app has a handful of settings files.
final class _SettingsFileWrites {
  _SettingsFileWrites._(this._filePath);

  static final Map<String, _SettingsFileWrites> _byFile = {};

  static _SettingsFileWrites of(String filePath) =>
      _byFile.putIfAbsent(filePath, () => _SettingsFileWrites._(filePath));

  /// What [filePath] will hold once the writes asked of it have landed;
  /// null where none is on its way, and the file says it itself.
  ///
  /// ⚠️A READ SEES WHAT WAS SAVED BEFORE IT, landed or not: every reader
  /// asks this first. A window opened again on the heels of its last change
  /// would find the file as it was before it — or cut short, half written.
  static ({String? text})? owedTo(String filePath) {
    final writes = _byFile[filePath];
    return writes?._waiting ?? writes?._onItsWay;
  }

  final String _filePath;
  ({String? text})? _onItsWay;
  ({String? text})? _waiting;
  Completer<void>? _waitingLanded;
  late final _writes = OnePassAtATime(
    due: () => _waiting != null,
    pass: _writeTheWaiting,
  );

  Future<void> save(String text) => _wait((text: text));

  Future<void> remove() => _wait((text: null));

  Future<void> _wait(({String? text}) next) {
    _waiting = next;
    // The run's, not the asker's: made in no one's zone, so a save asked on
    // a test's faked clock does not hold every later one of its file — nor
    // who asks of the file while that save waits, and hears with it.
    final landed = _waitingLanded ??= Zone.root.run<Completer<void>>(
      Completer.new,
    );
    unawaited(Zone.root.run(_writes.ask));
    return landed.future;
  }

  Future<bool> _writeTheWaiting() async {
    final next = _waiting!;
    final landed = _waitingLanded!;
    _onItsWay = next;
    _waiting = null;
    _waitingLanded = null;
    try {
      if (next.text case final text?) {
        await (_writeOverride ?? _writeSettingsFile)(_filePath, text);
      } else {
        await _removeSettingsFile(_filePath);
      }
    } on Object {
      // Best-effort: the file keeps what it had, and the next save runs.
    }
    _onItsWay = null;
    landed.complete();
    return true;
  }
}

/// [loadVersionedSettings] without the await.
///
/// ⛔A SEPARATE FUNCTION, NOT A FLAG. Two stores read synchronously on
/// purpose — the export settings because widget tests drive the dialog
/// that reads them, the recent list because the launcher shows it before
/// anything is awaited — and a `sync: true` argument would make one
/// function answer "what does it read" and "when does it return" at once.
T? loadVersionedSettingsSync<T>({
  required String filePath,
  required int version,
  required T? Function(Map<String, dynamic> json) fromJson,
}) {
  try {
    final owed = _SettingsFileWrites.owedTo(filePath);
    final file = File(filePath);
    if (owed == null ? !file.existsSync() : owed.text == null) {
      return null;
    }
    return _liftVersionedSettings(
      owed?.text ?? AppFile.readAsStringSync(file.path),
      version: version,
      fromJson: fromJson,
    );
  } on Object {
    return null;
  }
}
