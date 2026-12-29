import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/mapped_or_same.dart';
import '../../models/brush_tip_entry.dart';
import '../../models/brush_tip_mask.dart';
import '../../services/brush_tip_defaults.dart';
import '../../services/brush_tip_image_codec.dart';
import '../../services/brush_tip_library_service.dart';
import '../../services/brush_tip_thumbnails.dart';
import 'picked_file.dart';
import '../text/app_strings.dart';

/// The shared brush tip library: every sampled tip the app can put on a
/// brush, whether it was generated, imported with a brush pack, or added by
/// the user from an image.
///
/// Tips are a resource in their own right, not preset payload. That is what
/// lets one tip serve many brushes without repeating its bytes, and what
/// lets a tip that arrived with an import outlive the brush it came with —
/// deleting a preset never deletes a tip.
class BrushTipLibrary extends ChangeNotifier {
  BrushTipLibrary({BrushTipLibraryService? service, FilePicker? picker})
    : _service = service ?? BrushTipLibraryService(),
      // Every file is offered ([pickAnyFile]); one that is not an image is
      // refused by the decode in [registerImageBytes], which says so.
      _picker = picker ?? pickAnyFile;

  final BrushTipLibraryService _service;
  final FilePicker _picker;

  List<BrushTipEntry> _tips = _builtIns();
  var _userSequence = 0;
  bool _disposed = false;

  /// The generated tips, named in the program language — at every launch,
  /// since they are never stored (brush-preset-names-language-Q1).
  static List<BrushTipEntry> _builtIns() => namedDefaultBrushTips(
    (id, english) => AppText.strings.builtinTipName(id, english),
  );

  /// Built-in tips first, then the user's, in index order.
  List<BrushTipEntry> get tips => _tips;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// The mask behind [id], or `null` when the library has no such tip (or
  /// has not finished decoding it). Callers treat null as "use the
  /// parametric round tip" — a tip that cannot be found must never take a
  /// brush down with it.
  BrushTipMask? maskFor(String id) {
    for (final tip in _tips) {
      if (tip.id == id) {
        return tip.mask;
      }
    }
    return null;
  }

  /// [mask] as an import may bring it in: under an id that is this picture's
  /// alone. An id [among] or the library holds with ANOTHER picture is
  /// numbered up to one that is free, or that holds this very picture — so a
  /// file imported twice adds its picture once.
  ///
  /// 🚨AN ID WAS TAKEN FOR ITS PICTURE. A tip's id is the brush file's own,
  /// and the app has read one file's picture differently between versions: a
  /// paper kept at 256 a side came in at 1024 under the same id, was not
  /// kept — the id was there — and the brush just imported went back to the
  /// old paper at the next launch (서피스 2026-12-28, card
  /// an-imported-paper-past-256-tiles-finer-than-its-own-size).
  ///
  /// ⛔NOT WRITTEN OVER THE OLD ONE: the brushes already here name it, and
  /// an import only adds (유저 F-433).
  ///
  /// ⚠️The FILE answers where the library has no mask: while it still loads,
  /// writing at an id it is about to read would be that very overwrite.
  Future<BrushTipMask> standIn(
    BrushTipMask mask, {
    required Map<String, BrushTipMask> among,
  }) async {
    for (var number = 1; ; number += 1) {
      final id = number == 1 ? mask.id : '${mask.id}-$number';
      final held = among[id] ?? maskFor(id) ?? await _service.loadMask(id);
      final named = mask.named(id);
      if (held == null || held == named) {
        return among[id] = held ?? named;
      }
    }
  }

  /// Loads in two passes: the index first, so names and thumbnails are on
  /// screen immediately, then the images. Decoding a folder of PNGs is
  /// asynchronous, and a grid that fills in after the user has already
  /// reached for it is worse than one that starts complete and sharpens.
  Future<void> load() async {
    final indexed = await _service.loadIndex();
    if (_disposed) {
      return;
    }
    _tips = [..._builtIns(), ...indexed];
    // The pictures its grid draws, asked for as it is read — a built-in
    // has none of its own (tip-coverage-is-a-second-r1-Q1).
    BrushTipThumbnails.instance.want([
      for (final tip in _tips)
        if (tip.thumbnail == null) ?tip.mask,
    ]);
    _notify();

    if (indexed.isEmpty) {
      return;
    }
    final loaded = <String, BrushTipMask>{};
    for (final entry in indexed) {
      final mask = await _service.loadMask(entry.id);
      if (mask != null) {
        loaded[entry.id] = mask;
      }
    }
    if (_disposed || loaded.isEmpty) {
      return;
    }
    _tips = mappedOrSame(
      _tips,
      (tip) => loaded[tip.id] == null
          ? tip
          : tip.copyWith(mask: loaded[tip.id]),
    );
    _notify();
  }

  /// Adds [mask] to the library under [name], writing its image. Used by
  /// brush-pack import (for a tip whose id the library does not hold yet —
  /// one it holds is never written over, [standIn]) and by the user adding an
  /// image by hand.
  Future<BrushTipEntry> register(
    BrushTipMask mask, {
    required String name,
  }) async {
    final entry = await _service.writeImage(mask, name: name);
    if (_disposed) {
      return entry;
    }
    _tips = [
      for (final tip in _tips)
        if (tip.id != entry.id) tip,
      entry,
    ];
    _notify();
    unawaited(_persistIndex());
    return entry;
  }

  /// Reads an image the user picked and registers it as a tip. Returns a
  /// user-facing message when it could not be read OR could not be written;
  /// `null` on success.
  ///
  /// 🪦The second half of that sentence is new (2026-09-08) and so is the
  /// arm below it. `encodeBrushTipImage` used to wait on a decode callback
  /// the engine never invokes when it refuses, so a tip whose image the
  /// engine would not take made this function never return at all — the
  /// dialog simply stayed busy. Now the refusal arrives, and a function
  /// whose whole contract is 「a sentence or null」 is where it belongs.
  Future<String?> registerImageBytes(
    Uint8List bytes, {
    required String name,
  }) async {
    _userSequence += 1;
    final id = sanitizeBrushTipId(nextUserBrushTipId(sequence: _userSequence));
    final BrushTipMask mask;
    try {
      mask = await decodeBrushTipImage(bytes, id: id);
    } on Object catch (_) {
      return AppText.strings.brTipUnreadable;
    }
    if (!mask.alpha.any((value) => value > 0)) {
      // An all-transparent tip paints nothing at all; saying so beats
      // handing the user a brush that silently does not work.
      return AppText.strings.brTipNoShape;
    }
    try {
      await register(mask, name: name);
    } on Object {
      return AppText.strings.brTipNotSaved;
    }
    return null;
  }

  /// Picks an image and registers it as a tip, naming it after the file.
  /// Returns a user-facing message on failure, `null` on success, and
  /// `null` when the picker was simply cancelled. The image is read
  /// [behind] what the door stands it behind.
  Future<String?> importFromFile({required BringIn behind}) =>
      importPickedFile(
        pick: _picker,
        disposed: () => _disposed,
        import: (pick) => registerImageBytes(pick.bytes, name: pick.stem),
        behind: behind,
      );

  void rename(String id, String name) {
    _tips = mappedOrSame(
      _tips,
      (tip) => tip.id == id && !tip.builtIn ? tip.copyWith(name: name) : tip,
    );
    _notify();
    unawaited(_persistIndex());
  }

  /// Removes a user tip. Built-ins are generated on every launch, so there
  /// is nothing to remove; presets still pointing at a deleted tip fall back
  /// to the round tip rather than breaking.
  Future<void> delete(String id) async {
    final target = _tips.where((tip) => tip.id == id).firstOrNull;
    if (target == null || target.builtIn) {
      return;
    }
    _tips = [
      for (final tip in _tips)
        if (tip.id != id) tip,
    ];
    _notify();
    await _service.deleteImage(id);
    unawaited(_persistIndex());
  }

  /// The index as it stands — behind any write still on its way, and never
  /// reaching the editor when it fails ([saveVersionedSettings]).
  Future<void> _persistIndex() => _service.saveIndex(_tips);
}
