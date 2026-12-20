import '../../models/import/picture_run.dart';
import '../../models/layer_mark.dart';
import '../../models/media_asset.dart';
import '../persistence/session_scratch.dart';

/// What a placement of the file at [path], called [name], names: the row it
/// makes, wearing [mark], and the frame it is there ([pictureNamesOf]).
///
/// 🚨ONE answer for the landing, for the row drawn while the file hovers,
/// and for the sync that sets a placed row's name again.
///
/// The number in a name is ONE picture's. A file of more — [pictures], null
/// for a count not read yet — is its row's whole name, as a file of no
/// picture is, and as a PDF is, whose pages are numbered by themselves.
PictureNames placedNamesOf(
  String path, {
  required String name,
  required int? pictures,
  required LayerMark mark,
}) =>
    mediaAssetKindForPath(path) == MediaAssetKind.image &&
        (pictures ?? 1) == 1
    ? pictureNamesOf(
        name,
        folderName: SessionScratch.personsFolderOf(path),
        mark: mark,
      )
    : (row: name, frame: null);
