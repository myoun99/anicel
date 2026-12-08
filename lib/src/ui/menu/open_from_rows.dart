import 'package:flutter/widgets.dart';

import '../../services/persistence/photo_picker.dart';
import '../shortcuts/editor_action_registry.dart';
import '../widgets/panel_flyout.dart';
import 'menu_item.dart';

/// 「파일 열기 ▸」's second level — files, the photo library, the camera —
/// and the list the import window's 「파일 추가」 opens over it (I-189-Q1,
/// 유저 2026-12-04: 「「파일 열기 ▸」 둘째 단」). ONE list, so the window's
/// is the menu's.
///
/// The photo library and the camera are dim where the device has none to
/// open (-Q2 「흐리게(누를 수 없음)」 · -Q4 「지금은 흐리게 — 모바일 먼저」):
/// on a desktop, whose photos are files ([PhotoPicker.opensHere]). Each
/// row names its action, so a key presses it as the row would — the file
/// row keeps 「파일 열기」's own ([EditorActionIds.fileOpen]), so a key
/// recorded for that still goes straight to the file window.
List<PanelFlyoutItem> openFromRows({
  required VoidCallback? files,
  required VoidCallback? photos,
  required VoidCallback? camera,
}) {
  final hasPhotos = PhotoPicker.opensHere;
  // The ids spelled out, as Save As's project row's is: each row's words
  // are its own, not its action's, and are tabled by the id this source
  // names (`every_menu_entry_speaks_every_language_test`).
  return [
    menuItem(
      id: 'file-open',
      label: 'Files',
      shortcuts: const [EditorActionIds.fileOpen],
      onPressed: files,
    ),
    menuItem(
      id: 'file-open-photos',
      label: 'Photo library',
      shortcuts: const [EditorActionIds.fileOpenPhotos],
      onPressed: hasPhotos ? photos : null,
    ),
    menuItem(
      id: 'file-open-camera',
      label: 'Camera',
      shortcuts: const [EditorActionIds.fileOpenCamera],
      onPressed: hasPhotos ? camera : null,
    ),
  ];
}
