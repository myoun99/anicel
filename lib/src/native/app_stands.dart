// The engine's Rust library carries the watch on the app's threads
// (rust/src/lib.rs), and its name is found in that code asset.
@DefaultAsset(gpuEngineAsset)
library;

import 'dart:convert';
import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'gpu_engine_asset.dart';

@Native<Int32 Function(Int32, Pointer<Uint8>, Int32)>(symbol: 'qa_stands_beat')
external int _beat(int more, Pointer<Uint8> out, int room);

/// Where the app's threads stood while one of them gave no turn
/// (native/stands).
abstract final class AppStands {
  /// Room for what is told at once: native/stands' `ROOM`.
  static const int _room = 64 * 1024;
  static final Pointer<Uint8> _out = malloc<Uint8>(_room);

  /// Test seam: what answers a beat in the engine's place.
  @visibleForTesting
  static String? Function({required bool more})? debugBeat;

  /// This thread has a turn, and — [more] — another beat follows within a
  /// few tens of milliseconds: one that does not is a stand. Answers what
  /// the stands over by now told, once; null where there was none.
  static String? beat({required bool more}) {
    final said = debugBeat;
    if (said != null) {
      return said(more: more);
    }
    final length = _beat(more ? 1 : 0, _out, _room);
    return length == 0
        ? null
        : utf8.decode(_out.asTypedList(length), allowMalformed: true);
  }
}
