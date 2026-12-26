import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';

import '../services/persistence/folder_grant.dart' show FolderPicker;
import '../services/persistence/provider_documents.dart';

/// What came of asking for the share window ([ShareSheet.open]).
enum ShareAnswer {
  opened,

  /// More files than the device hands on at once: Android's window is sent
  /// them all in one message, which holds so many and no more.
  tooMany,

  /// It did not open: a file is gone, or the device would not.
  refused,
}

/// The device's own share window, where finished files go to another app.
///
/// 🗣️a-finished-film-is-handed-to-another-app-Q1 (유저 2026-12-24): 「폰과
/// 태블릿에만 둔다」 — a computer has no such button at all.
///
/// ⚖️BESIDE the place an export is asked, never instead of it: a share only
/// OFFERS files, and what takes them may read them later. It was the road
/// several finished files took on Android once, and went with F-221 for
/// that (`handOverRoadFor`).
abstract final class ShareSheet {
  /// The runners' channel and its one method, spelled again in
  /// `ShareSheetWire.kt` and `AppDelegate.swift`;
  /// `finished_files_are_shared_one_way_test.dart` reads all three.
  static const channel = MethodChannel('anicel/share_sheet');
  static const openMethod = 'open';

  /// Whether [operatingSystem] has the window — the two mobiles.
  static bool opensOn(String operatingSystem) =>
      operatingSystem == 'android' || operatingSystem == 'ios';

  /// [opensOn] the machine the app runs on.
  static bool get opensHere => opensOn(FolderPicker.operatingSystem);

  /// Test seam for the window: the files it was opened with, and what came
  /// of it.
  ///
  /// ⚠️Reset in `test/flutter_test_config.dart`, like the picker seams.
  @visibleForTesting
  static Future<ShareAnswer> Function(List<String> files, Rect from)?
  debugWindow;

  /// Opens the window with [files] — each a path, or the URI of a
  /// provider's document that has none — and says what came of it.
  ///
  /// [from] is the button it was pressed at, in the platform's own logical
  /// pixels: the iPad hangs the window on it, and will not open one hung on
  /// nothing.
  static Future<ShareAnswer> open(
    List<String> files, {
    required Rect from,
  }) async {
    final gone = files.any(
      (file) =>
          !ProviderDocuments.isDocumentUri(file) && !File(file).existsSync(),
    );
    if (gone) {
      return ShareAnswer.refused;
    }
    final window = debugWindow;
    if (window != null) {
      return window(files, from);
    }
    try {
      final answer = await channel.invokeMethod<String>(openMethod, {
        'files': files,
        'from': [from.left, from.top, from.width, from.height],
      });
      return ShareAnswer.values.asNameMap()[answer] ?? ShareAnswer.refused;
    } on PlatformException {
      return ShareAnswer.refused;
    } on MissingPluginException {
      return ShareAnswer.refused;
    }
  }

}
