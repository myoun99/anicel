import 'package:flutter/widgets.dart';

import '../../services/persistence/file_type_groups.dart';
import '../../services/audio/conform_wav_export.dart';
import '../../services/media/media_byte_source.dart';
import '../text/app_strings.dart';
import 'app_confirm_dialog.dart' show showFileError;
import 'folder_pick_flow.dart' show handWrittenFileToUser;

/// The sound [conformNow] answers the conform of, handed to the user as a
/// WAV named [name] ([writeConformAsWav]) — false, and nothing asked, where
/// it has none.
///
/// A file that did not come out is said here, whichever way it failed.
/// ↩️Nothing said it: the person picked a place, and no file was there.
Future<bool> handSoundToUser(
  BuildContext context, {
  required String name,
  required Future<MediaByteSource?> Function() conformNow,
}) async {
  if (await conformNow() == null) {
    return false;
  }
  if (!context.mounted) {
    return true;
  }
  Object? failed;
  try {
    await handWrittenFileToUser(
      context,
      suggestedName: '$name.wav',
      acceptedTypeGroups: const [FileTypeGroups.wav],
      write: (path) async {
        final written = await writeConformAsWav(
          conformNow: conformNow,
          destinationPath: path,
        );
        failed = written ? null : AppText.strings.mediaExportWavUnread;
        return written;
      },
    );
  } on Object catch (error) {
    failed = error;
  }
  if (failed case final error? when context.mounted) {
    showFileError(context, error);
  }
  return true;
}
