import 'dart:io';

import 'package:flutter/widgets.dart';

import '../models/import/import_destination.dart';
import '../models/media_asset.dart' show MediaAssetKind;
import '../native/os_clipboard.dart';
import '../services/brush_frame_store.dart' show CelUnreadableNow;
import '../services/import/import_layer_spot.dart';
import '../services/persistence/session_scratch.dart';
import 'dialogs/app_confirm_dialog.dart' show showFileError;
import 'dialogs/app_progress_dialog.dart' show AppWaitWindow;
import 'editor_session_manager.dart';
import 'import/import_file_settings.dart';
import 'text/app_strings.dart';

/// The picture on the OS's clipboard as a FILE, for the doors a picture's
/// file comes in by: an opened copy of its own, as a photo the phone's
/// library hands over is (`PhotoPicker`), under the clipboard's name.
Future<String> bringInTheOutsidePicture() async {
  final png = await OsClipboard.here.takePicture();
  final copy = SessionScratch.freshOpenedCopy(
    '${AppText.strings.clipboardName}.png',
  );
  await File(copy).writeAsBytes(png);
  return copy;
}

/// What [bring] brings of the picture copied elsewhere — or null where it
/// could not, which is said: the OS's clipboard gave none after all, or what
/// it gave is no picture the app reads.
///
/// ⚠️A cel of the app's own that would not read this moment is no failure of
/// the picture's: it is asked of by whoever pressed
/// (`takePastAnUnreadPicture`).
Future<T?> bringTheOutsidePicture<T>(
  BuildContext context,
  Future<T> Function() bring,
) async {
  try {
    return await bring();
  } on CelUnreadableNow {
    rethrow;
  } on Object catch (error) {
    if (context.mounted) {
      showFileError(context, error);
    }
    return null;
  }
}

/// Whether [pasteOutsidePicture] has somewhere to put it: the cut on screen,
/// or a new one's place.
bool canPasteOutsidePicture(EditorSessionManager session) =>
    _answersOf(session).into == ImportDestination.activeCutLayer ||
    session.importLanding.newCutLanding(_spot) != null;

/// Pastes the picture copied elsewhere — 독립 붙여넣기 with that in hand —
/// as a new image row over the active one (🗣️a-picture-copied-elsewhere-
/// pastes-into-the-canvas-Q1, 유저 2026-12-20: 「새 이미지 레이어로」), as one
/// undo.
///
/// ★It comes in through the door a picture dropped on the canvas does, with
/// the answers the import window starts from ([resolvedImportSettings]): at
/// its own size, kept inside — a paste asks nothing, so it is that window's
/// Import pressed as it opened.
///
/// [window] stands over it: the program that copied may be asked for the
/// picture only now, and a screen's takes a moment to make.
Future<void> pasteOutsidePicture(
  BuildContext context,
  EditorSessionManager session, {
  required AppWaitWindow window,
}) async {
  final answers = _answersOf(session);
  await bringTheOutsidePicture(
    context,
    () => window.standBehind<void>(context, (report) async {
      final copy = await bringInTheOutsidePicture();
      try {
        await session.importDoors.importImageFile(
          path: copy,
          destination: answers.into,
          copyIntoProject: answers.mode == ImportFileMode.keepInside,
          rasterize: answers.bake,
          fit: answers.fit,
          pictureKind: answers.pictureKind,
          mark: answers.mark,
          spot: _spot,
          onCarrying: report,
        );
      } finally {
        SessionScratch.letOpenedCopyGo(copy);
      }
    }),
  );
}

/// Over the active row — where a picture let go on the canvas goes.
const _spot = AboveActiveLayerSpot();

ImportFileSettings _answersOf(EditorSessionManager session) =>
    resolvedImportSettings(
      seedImportSettings(kind: MediaAssetKind.image, spot: _spot),
      kind: MediaAssetKind.image,
      isPsd: false,
      placing: true,
      hasActiveCut: session.activeCutOrNull != null,
      lasting: false,
      spot: _spot,
    );
