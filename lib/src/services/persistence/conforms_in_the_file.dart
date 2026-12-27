import '../media/media_byte_source.dart' show MediaArchiveBytes;
import 'anicel_incremental_writer.dart' show AnicelRelocation;

/// The conforms a session plays from where the project file holds them
/// (`AudioConformStore`) — told of every move of that file's bytes, in the
/// turn and by the save that tells the cels' refs of it.
///
/// 🚨★★★**A CONFORM IS READ BY WHERE IT LIES FOR AS LONG AS THE PROJECT IS
/// OPEN, AS A CEL IS** — and a save moves it: one that packs the file slides
/// it down, one that writes the file whole lays it out anew. ↩️Nobody told
/// the conforms (2026-12-27, card a-carried-sounds-conform-is-read-where-it-
/// lay-before-a-save-packed-the-file): after such a save a long sound the
/// project had been opened with was read from its old place, and played as
/// silence — in the timeline and in an exported film — till the project was
/// opened again.
///
/// ⛔Not held where they are, as a movie a viewer reads is
/// (`ProjectFile.holdMediaBytes`): a project's sounds are asked for as it
/// opens and kept till it closes, so the hole in front of a held one would
/// be there at every save of every session, and the file never shrink.
abstract interface class ConformsInTheFile {
  /// Every conform read from a file [inFile] accepts whose bytes were at a
  /// data offset in [moved] is read where they went from now on
  /// (`BrushFrameStore.relocateFileRefs`): the save writes over the old
  /// bytes once this has run.
  void relocate(
    bool Function(String path) inFile,
    Map<int, AnicelRelocation> moved,
  );

  /// The save has landed: [conforms] is every conform of the file it wrote,
  /// by its entry's name. One read from the project file is read from there
  /// now, and one that file does not hold is let go of
  /// (`BrushFrameStore.adoptSavedFile`).
  void adoptSavedFile(Map<String, MediaArchiveBytes> conforms);

  /// What was read from [from] is read from [to], which holds the same bytes
  /// at the same places (`BrushFrameStore.repointFileRefs`).
  void repoint(String from, String to);
}
