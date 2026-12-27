import 'dart:async' show FutureOr;

import 'package:flutter/foundation.dart';

import '../../services/persistence/folder_grant.dart' show FolderGrant;
import '../sheet/paper_editing.dart';
import '../text/imported_fonts.dart' show ImportedFonts;

/// The workspace's door as the top strip's 「파일 열기」 and 「폴더 열기」
/// reach it (F-282): the WORKSPACE holds what the door hands files to —
/// the import window, the brush library, the fonts — and the strip only
/// knocks. The mounted `EditorWorkspace` binds the verbs; a row pressed by
/// hand or by key calls in. Unbound calls are no-ops.
///
/// And what the export window edits its papers with ([paperEditing],
/// I-127): the workspace holds the sheets' ink and switches too — and the
/// faces the conte's PDF prints in ([fonts], I-215).
class WorkspaceDoorCommands {
  VoidCallback? _openFiles;
  VoidCallback? _openPhotos;
  VoidCallback? _openCamera;
  VoidCallback? _openClipboard;
  VoidCallback? _openFolder;
  ValueSetter<FutureOr<List<FolderGrant>>>? _openHanded;
  ValueGetter<PaperEditing?>? _paperEditing;
  ValueGetter<ImportedFonts?>? _fonts;
  Object? _owner;

  /// ⚠️Owner-scoped — see `TimelineLayerNavCommands.bind` for the failure
  /// an unconditional `unbind()` produced (유저 #13, 2026-08-14).
  void bind(
    Object owner, {
    required VoidCallback openFiles,
    required VoidCallback openPhotos,
    required VoidCallback openCamera,
    required VoidCallback openClipboard,
    required VoidCallback openFolder,
    required ValueSetter<FutureOr<List<FolderGrant>>> openHanded,
    ValueGetter<PaperEditing?>? paperEditing,
    ValueGetter<ImportedFonts?>? fonts,
  }) {
    _owner = owner;
    _openFiles = openFiles;
    _openPhotos = openPhotos;
    _openCamera = openCamera;
    _openClipboard = openClipboard;
    _openFolder = openFolder;
    _openHanded = openHanded;
    _paperEditing = paperEditing;
    _fonts = fonts;
  }

  void unbind(Object owner) {
    if (!identical(_owner, owner)) {
      return;
    }
    _owner = null;
    _openFiles = null;
    _openPhotos = null;
    _openCamera = null;
    _openClipboard = null;
    _openFolder = null;
    _openHanded = null;
    _paperEditing = null;
    _fonts = null;
  }

  /// The papers' editing as the workspace on screen holds it, or null with
  /// none bound — a window then shows its papers without editing them.
  PaperEditing? get paperEditing => _paperEditing?.call();

  /// The faces brought and carried, as the workspace on screen holds them
  /// — null with none bound: a conte then prints in the app's own.
  ImportedFonts? get fonts => _fonts?.call();

  /// 「파일 열기 ▸ 파일」: pick files of any kind, and take each where it
  /// goes.
  void openFiles() => _openFiles?.call();

  /// 「파일 열기 ▸ 사진 보관함」 (I-189): pick photos from the device's
  /// photo library, and take them in as any file.
  void openPhotos() => _openPhotos?.call();

  /// 「파일 열기 ▸ 카메라」 (I-189): take a photo with the device's camera,
  /// and take it in as any file.
  void openCamera() => _openCamera?.call();

  /// 「파일 열기 ▸ 클립보드」: take in the picture on the OS's clipboard, as
  /// any file.
  void openClipboard() => _openClipboard?.call();

  /// 「폴더 열기」: pick a folder, and take in the files directly inside it
  /// (H93).
  void openFolder() => _openFolder?.call();

  /// Files the OS handed the app, each where it goes — as a drop on the
  /// window takes them (`open-door-windows-open-with`: a file opened with
  /// Anicel from the Explorer arrives as a launch argument;
  /// `open-door-android-share`: one another app shares arrives as a pick).
  void openHanded(FutureOr<List<FolderGrant>> handed) =>
      _openHanded?.call(handed);
}
