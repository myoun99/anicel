import 'dart:async';

import 'versioned_settings_file.dart';

import 'app_support_path.dart';
import 'provider_documents.dart';
import 'recent_projects.dart';

/// PICK-4: the recent-projects list on disk.
///
/// Shaped after [AppExportSettingsStore] rather than the settings stores
/// beside it, for the two reasons that store gives:
///
/// - **Read with sync `dart:io`.** Async `File` futures stall under
///   `testWidgets`' fake-async zone, and this list is read while BUILDING
///   the app — widget code that widget tests drive directly.
/// - **Redirected under FLUTTER_TEST.** Tests reach this through the
///   production menu wiring, and a test that recorded an open would
///   otherwise write into the real user's recent list.
class RecentProjectsStore {
  RecentProjectsStore({String? filePath})
    : filePath = filePath ?? defaultFilePath();

  final String filePath;

  static String defaultFilePath() => testRedirectedAppSettingsPath(
    'recent_projects.json',
    sandbox: 'recent_projects',
  );

  static const int version = 1;

  /// ⛔A missing or corrupt list is an EMPTY list, never an error: losing
  /// the menu is a nuisance, refusing to open the app over it is not.
  RecentProjects load() =>
      loadVersionedSettingsSync(
        filePath: filePath,
        version: version,
        fromJson: _whereTheyLieNow,
      ) ??
      const RecentProjects();

  Future<void> save(RecentProjects projects) => saveVersionedSettings(
    filePath: filePath,
    version: version,
    json: {...projects.toJson(), _appFolder: ?movingAppFolder},
  );

  static const String _appFolder = 'appFolder';

  /// The list in [json], what lay in the app's own folder read from where
  /// that folder is today ([movingAppFolder]).
  static RecentProjects _whereTheyLieNow(Map<String, dynamic> json) {
    final projects = RecentProjects.fromJson(json);
    final was = json[_appFolder];
    final now = movingAppFolder;
    return was is String && now != null
        ? projects.withAppFolderMoved(was: was, now: now)
        : projects;
  }
}

/// Records an open, in memory and on disk.
///
/// Writes only when the list actually changed — re-opening the project that
/// is already at the front returns the same object, so a save-heavy session
/// does not rewrite this file on every Ctrl+S.
void recordRecentProject(RecentProject project, {RecentProjectsStore? store}) =>
    storeRecentProjects(
      AppRecent.projects.value.withOpened(_asRecorded(project)),
      store: store,
    );

/// [project] as the row the NEXT launch can open (PICK-7): a working copy
/// goes when its run does, so a project worked on in one is recorded as the
/// document behind it — by its URI, under the provider's name for it.
/// Everything else is recorded as it is.
RecentProject _asRecorded(RecentProject project) {
  final document =
      ProviderDocuments.documentBehind(project.path) ??
      ProviderDocuments.known(project.path);
  if (document == null) {
    return project;
  }
  return RecentProject(
    path: document.uri,
    needsReconnect: project.needsReconnect,
    displayName: document.name,
  );
}

/// Persists a mutation produced by one of [RecentProjects]' `with…` methods.
void storeRecentProjects(RecentProjects next, {RecentProjectsStore? store}) {
  if (identical(next, AppRecent.projects.value)) {
    return;
  }
  AppRecent.projects.value = next;
  unawaited((store ?? RecentProjectsStore()).save(next));
}
