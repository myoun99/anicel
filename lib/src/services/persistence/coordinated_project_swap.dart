import 'dart:io';

import '../brush_frame_store.dart';
import 'anicel_file_service.dart';
import 'conforms_in_the_file.dart';
import 'folder_grant.dart' show FolderPicker;
import 'open_project_file.dart';
import 'save_failure.dart' show SaveNotSwappedIn;

/// Swaps [from] — a complete archive the stores' refs already point into —
/// onto [to] through the platform's file coordinator, then repoints the
/// refs: the copy is byte-identical, so the same offsets hold.
///
/// The one swap every coordinated save ends in, whether the archive was
/// written beside the file (the ordinary whole write) or in this run's
/// staging room (a location that refused the temp beside it). A
/// persistence concern, not a door's: the door decides WHEN to save, this
/// is HOW a finished archive becomes the project file where a provider
/// has to be told.
///
/// 🚨THE HELD HANDLE GOES FIRST. The session holds the project file open
/// ([OpenProjectFile]); a replace under a held descriptor leaves it on the
/// OLD inode, and every cel read after the repoint would read the old
/// bytes at the new offsets. Released before, held again after — the shape
/// the direct road's rename uses for the same reason.
///
/// ⚠️EVERY ref into [from], a cel's moved or copied while the save ran too,
/// and only the refs ([BrushFrameStore.repointFileRefs]): what the save
/// wrote went clean as it was adopted, and what was drawn since is as
/// unsaved as it was. ↩️Till 2026-12-25 those of a cel changed meanwhile
/// stayed on [from], 「it holds those cels until the next save writes them
/// again」 — where the platform MOVES [from] in, it is there no more; and
/// the rest went through `adoptSavedFile`, which took the dirt of
/// everything drawn meanwhile for this save's.
Future<void> replaceProjectFileCoordinated({
  required String from,
  required String to,
  required List<BrushFrameStore> stores,
  ConformsInTheFile? conformsInUse,
}) async {
  // [from] is held through the swap, which moves it from under its name: a
  // cel drawn on while the platform is asked reads its bytes through that
  // ([OpenProjectFile.again]).
  await OpenProjectFile.instance.holdApart(from);
  // What is on its way out of either is out first
  // ([BrushFrameStore.comingOutOf]) — asked last, so nothing waits between
  // its answer and the swap.
  Future<void>? comingOut() =>
      BrushFrameStore.comingOutOf(from) ?? BrushFrameStore.comingOutOf(to);
  for (var out = comingOut(); out != null; out = comingOut()) {
    await out;
  }
  OpenProjectFile.instance.releaseFor(to);
  final replaced = await FolderPicker.replaceFileCoordinated(
    sourcePath: from,
    destinationPath: to,
  );
  if (!replaced) {
    // Where the archive is, so the session can keep the work in its
    // failed copy before [from] goes (whole-write-temp-beside-the-file).
    throw SaveNotSwappedIn(
      archive: from,
      error: FileSystemException(
        'the coordinated replace onto this location failed — it cannot be '
        'saved to in place',
        to,
      ),
      refusedByProvider: true,
    );
  }
  for (final store in stores) {
    store.repointFileRefs(from, to);
  }
  conformsInUse?.repoint(from, to);
  OpenProjectFile.instance.releaseFor(from);
  // The refs read from [to] now — held, as after every adopting save
  // ([OpenProjectFile.holdApart]).
  await OpenProjectFile.instance.holdApart(to);
  // The direct road sweeps its strays after every whole write; so does
  // this one, [from] among them where the platform copied it.
  await AnicelFileService.sweepStaleSaveTemps(to);
}
