import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../services/persistence/folder_grant.dart';
import '../services/persistence/provider_documents.dart';

/// 🗣️open-door-windows-open-with-Q1 (유저 2026-10-22: 「떠 있는 창의 새
/// 탭으로」): a file opened with Anicel while one runs opens in that one.
/// Windows starts another Anicel for it, which hands the paths to the running
/// window and ends (`windows/runner/main.cpp`); the window says them here
/// ([openMethod]), and they go where the files a launch was handed go.
///
/// `open-door-android-share` (F-282-Q5, 유저 2026-10-09: 「최대한
/// 통일하고싶음」): Android says here what another app opened Anicel with or
/// shared with it — the file that started the app as well as one that
/// reached it running (`MainActivity.hand`).
///
/// `open-door-files-app` (tapping-an-anicel-file-in-the-files-app-opens-an-
/// empty-project, 유저 2026-11-26: 「… 전플랫폼도 확인해서」): the iPad says
/// here what the Files app opened Anicel with, and the Mac what Finder did
/// (`HandedFilesDoor` in each runner) — held, as Android holds them, until
/// the first frame.
abstract final class HandedFiles {
  /// The platforms' channel and its method, spelled again in
  /// `flutter_window.cpp`, `MainActivity.kt`, the iPad's `AppDelegate.swift`
  /// and the Mac's `MainFlutterWindow.swift`;
  /// `a_file_opened_again_joins_the_running_window_test`,
  /// `a_file_another_app_hands_goes_through_the_door_test` and
  /// `a_file_the_files_app_hands_goes_through_the_door_test` read them.
  static const channel = MethodChannel('anicel/handed_files');
  static const openMethod = 'open';

  /// Hands [open] each batch of files the platform says, as it comes to be
  /// known what they are — and with null, hears nothing any more.
  static void listen(ValueSetter<Future<List<FolderGrant>>>? open) {
    if (open == null) {
      channel.setMethodCallHandler(null);
      return;
    }
    channel.setMethodCallHandler((call) async {
      final handed = call.arguments;
      if (call.method == openMethod && handed is List) {
        open(_grantsOf(handed));
      }
      return null;
    });
  }

  /// What the platform said, as the door takes it — one entry per file,
  /// said two ways: the Windows runner says a PATH, as a drop or a launch
  /// argument is one ([handedPaths]); Android and the Apple runners say an
  /// ITEM, as their pickers answer one ([FolderPicker.itemGrant]) — a path
  /// (on Apple with the bookmark that reopens it), or a document with no
  /// path behind it (PICK-7) — and a file, since nothing that opens Anicel
  /// with something or shares with it hands a folder. A document is
  /// remembered by its own name, as a pick's is: every step after has only
  /// its URI. What names neither is dropped.
  static Future<List<FolderGrant>> _grantsOf(List<Object?> handed) async {
    final paths = [...handed.whereType<String>()];
    final grants = [if (paths.isNotEmpty) ...await handedPaths(paths)];
    for (final file in handed) {
      final grant = file is String
          ? null
          : FolderPicker.itemGrant(file, GrantKind.file);
      if (grant == null) {
        continue;
      }
      if (grant.document case final document?) {
        ProviderDocuments.remember(document);
      }
      grants.add(grant);
    }
    return grants;
  }
}
