import 'package:anicel/src/models/clip_import_settings.dart'
    show ClipCelLayersAs;
import 'package:anicel/src/models/import/import_warning.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/clip_import_door.dart'
    show readClipProject;
import 'package:anicel/src/ui/session/project_file_door.dart'
    show readProjectFile;
import 'package:anicel/src/ui/session/tvpp_import_door.dart'
    show readTvppProject;
import 'package:anicel/src/ui/text/place_lines.dart' show drawingPlaceLines;

EditorSessionManager _plainSession(Project project) =>
    EditorSessionManager(initialProject: project);

/// The session the .anicel at [path] opens as — read first, then born with
/// the file's project and settled: the one way a file becomes an open
/// project (I-7). The caller disposes it.
///
/// [make] builds the session for the project, for a test that hands it
/// something of its own (a store, the app's clipboard); [before] runs on it
/// between its birth and the settling — what the window installs before
/// the tab shows.
Future<EditorSessionManager> openedSession(
  String path, {
  String? bindTo,
  EditorSessionManager Function(Project project) make = _plainSession,
  void Function(EditorSessionManager session)? before,
}) async {
  final read = await readProjectFile(path, bindTo: bindTo);
  final session = make(read.project);
  before?.call(session);
  session.projectDoor.settle(read);
  return session;
}

/// The session the .tvpp at [path] opens as — read and converted, then
/// born with the project it became and every cel baked into it — with the
/// warnings the conversion raised; null when the file is not a TVPaint
/// project. The caller disposes it.
Future<({EditorSessionManager session, List<ImportWarning> warnings})?>
openedTvpp(
  String path, {
  EditorSessionManager Function(Project project) make = _plainSession,
}) async {
  final read = await readTvppProject(tvppPath: path);
  if (read == null) {
    return null;
  }
  final session = make(read.project);
  return (session: session, warnings: await session.tvppDoor.bake(read));
}

/// The one drawing of the row [layerName] in [session]'s first cut, as every
/// list that sends a person to a drawing names it ([drawingPlaceLines]) —
/// what an import says of it ([DrawingNotice]).
String drawingPlaceIn(EditorSessionManager session, String layerName) {
  final project = session.repository.requireProject();
  final layer = project.tracks.first.cuts.first.layers.singleWhere(
    (each) => each.name == layerName,
  );
  return drawingPlaceLines(
    project,
    layer.id,
    [layer.frames.single.id],
    framePlace: session.framePlaceLabel,
  ).single;
}

/// What [warning] names, as its reader sees it: its sentence up to the
/// colon every template puts after what it names — whichever of its values
/// that is.
String namedIn(ImportWarning warning) {
  final said = warning.english;
  return said.substring(0, said.indexOf(': '));
}

/// The session the CLIP STUDIO file at [path] opens as — read and planned,
/// then born with the project it became and every picture baked into it —
/// with the warnings the import raised; null when the file is not one. The
/// caller disposes it. [onProgress] hears the bake go, as the import's
/// window does; [celLayers] is where the layers inside its cels come in.
Future<({EditorSessionManager session, List<ImportWarning> warnings})?>
openedClip(
  String path, {
  ClipCelLayersAs celLayers = ClipCelLayersAs.attachRows,
  EditorSessionManager Function(Project project) make = _plainSession,
  void Function(double fraction)? onProgress,
}) async {
  final read = await readClipProject((path: path, celLayers: celLayers));
  if (read == null) {
    return null;
  }
  final session = make(read.project);
  return (
    session: session,
    warnings: await session.clipDoor.bake(read, onProgress: onProgress),
  );
}
