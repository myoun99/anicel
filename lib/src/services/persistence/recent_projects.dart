import 'package:flutter/foundation.dart';

import '../../core/path_names.dart';

/// PICK-4: the projects this user opened last.
///
/// Every native app has this menu, and going all-native makes it load-bearing
/// rather than a convenience. The picker is now the ONLY way to reach a
/// project the app does not already know about, and on iPad that means
/// walking into Files, into Drive, and down three folders — every single
/// time. A recent list is what keeps the common case to one tap.
///
/// On Apple platforms an entry carries more than a path. A path outside the
/// app container is refused after relaunch unless the app can produce the
/// security-scoped bookmark it was granted, so the bookmark IS the entry;
/// the path is only what it resolves to today.
@immutable
class RecentProject {
  RecentProject({
    required String path,
    this.folderBookmark,
    this.needsReconnect = false,
    this.displayName,
    // Normalized HERE rather than at the call sites, because the desktop
    // pickers hand back native separators: on Windows `getSaveLocation`
    // returns `C:\Users\…\Cut12.anicel`, and [name] — which splits on `/` —
    // would then label every menu row with its entire absolute path. The
    // reconnect join `'$folder/$name'` assumes the same spelling.
    //
    // ⚠️[name] answers through [fileNameOfPath] now, which normalises for
    // itself — the clause above is kept because the OTHER two readers still
    // need this: the reconnect join, and [path]'s "always forward slashes".
  }) : path = path.replaceAll('\\', '/');

  /// The project file. Always forward slashes.
  final String path;

  /// The security-scoped bookmark that reopens this project — and it
  /// carries TWO dialects. Since PICK-6 both Open and Save As store FILE
  /// bookmarks (the single-file format removed the `.assets/` sibling and
  /// the beside-the-file sidecar, so the file is the unit of permission);
  /// rows written before that, and rows minted by the reconnect flow's
  /// folder era, hold FOLDER bookmarks. The consumer tells them apart by
  /// the resolved item's own name — see `_openRecent`, which learned this
  /// the hard way: joining the file name onto a FILE bookmark's path built
  /// `/…/Foo.anicel/Foo.anicel` and flagged every Apple row "Reconnect"
  /// for ever. The field keeps its historical JSON name.
  ///
  /// Null on Windows, Linux and Android, where a path is durable by itself.
  final String? folderBookmark;

  /// The bookmark stopped resolving — the provider was reinstalled, the
  /// account changed, the folder moved.
  ///
  /// The row is KEPT and flagged rather than dropped. The user still knows
  /// which project they mean; only the app has lost its way to it, and
  /// deleting the row would hide a project they may well still have.
  final bool needsReconnect;

  /// What the project is called when [path] cannot say it — a provider
  /// document's URI (PICK-7, Drive on Android), whose last segment is an
  /// id. Null for a file, whose name is its path's.
  final String? displayName;

  String get name => displayName ?? fileNameOfPath(path);

  RecentProject copyWith({
    String? path,
    bool? needsReconnect,
    String? folderBookmark,
  }) => RecentProject(
    path: path ?? this.path,
    folderBookmark: folderBookmark ?? this.folderBookmark,
    needsReconnect: needsReconnect ?? this.needsReconnect,
    displayName: displayName,
  );

  Map<String, dynamic> toJson() => {
    'path': path,
    'folderBookmark': folderBookmark,
    'needsReconnect': needsReconnect,
    if (displayName != null) 'name': displayName,
  };

  static RecentProject? fromJson(Map<String, dynamic> json) {
    final path = json['path'] as String?;
    if (path == null || path.isEmpty) {
      return null;
    }
    final bookmark = json['folderBookmark'] as String?;
    final name = json['name'] as String?;
    return RecentProject(
      path: path,
      folderBookmark: bookmark != null && bookmark.isNotEmpty ? bookmark : null,
      needsReconnect: json['needsReconnect'] as bool? ?? false,
      displayName: name != null && name.isNotEmpty ? name : null,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RecentProject &&
      other.path == path &&
      other.folderBookmark == folderBookmark &&
      other.needsReconnect == needsReconnect &&
      other.displayName == displayName;

  @override
  int get hashCode =>
      Object.hash(path, folderBookmark, needsReconnect, displayName);
}

/// What the chooser orders its rows by.
///
/// Lives in the persistence layer rather than beside the dialog because it is
/// a STORED value — the UI may not own the vocabulary of something written to
/// disk, or the file format follows whatever the widget happened to be called.
enum ProjectSortKey {
  name('name'),
  modified('modified'),
  size('size');

  const ProjectSortKey(this.jsonValue);

  final String jsonValue;

  static ProjectSortKey fromJson(Object? json) {
    for (final value in ProjectSortKey.values) {
      if (value.jsonValue == json) {
        return value;
      }
    }
    return ProjectSortKey.name;
  }
}

/// The project-file browsing state the File menu and the chooser share: the
/// recent list, and how the chooser is currently ordered.
///
/// The sort lives here rather than in an eleventh settings store because this
/// one already has the two properties a chooser needs and a settings store
/// does not: it reads SYNCHRONOUSLY (the dialog wants it during build, where
/// an async `File` future never completes under the widget-test clock) and it
/// redirects itself away from the user's real file under FLUTTER_TEST.
@immutable
class RecentProjects {
  const RecentProjects({
    this.entries = const [],
    this.sortKey = ProjectSortKey.name,
    this.sortAscending = true,
  });

  /// Ten, the same cap the recent-colours strip uses. Long enough to span a
  /// working week of cuts, short enough that the menu stays a menu.
  static const int maxEntries = 10;

  final List<RecentProject> entries;

  /// Name, ascending — the user's call, replacing an earlier newest-first
  /// default. A cut folder is read as a numbered SEQUENCE, and a sequence
  /// wants to be in its own order rather than in the order it was last
  /// touched.
  final ProjectSortKey sortKey;
  final bool sortAscending;

  RecentProjects copyWith({
    List<RecentProject>? entries,
    ProjectSortKey? sortKey,
    bool? sortAscending,
  }) => RecentProjects(
    entries: entries ?? this.entries,
    sortKey: sortKey ?? this.sortKey,
    sortAscending: sortAscending ?? this.sortAscending,
  );

  /// Records an open. Promotes to the front, de-duplicates by path, caps.
  ///
  /// Returns `this` unchanged when nothing moved — the caller writes to disk
  /// on every change, and re-saving the already-open project would otherwise
  /// rewrite the file on every Ctrl+S. That exact bug already happened once
  /// with the colour palette, which wrote its JSON on every stroke commit.
  ///
  /// ⛔SECOND (card near-miss-copies-with-no-single-owner, 2026-12-04):
  /// `ColorPaletteState.withRecentColor` walks the same promote · dedupe ·
  /// cap — the third such list is the one that makes them one walk.
  RecentProjects withOpened(RecentProject project) {
    if (entries.isNotEmpty && entries.first == project) {
      return this;
    }
    // copyWith, not a fresh RecentProjects: the sort preference rides in the
    // same object, and rebuilding it from scratch here would silently reset
    // the user's ordering on every open.
    return copyWith(
      entries: [
        project,
        ...entries.where((entry) => entry.path != project.path),
      ].take(maxEntries).toList(),
    );
  }

  /// Flags an entry whose bookmark stopped resolving. Unknown paths are
  /// ignored, and an entry already flagged returns `this`.
  RecentProjects withReconnectNeeded(String path) {
    var changed = false;
    final next = [
      for (final entry in entries)
        if (entry.path == path && !entry.needsReconnect)
          () {
            changed = true;
            return entry.copyWith(needsReconnect: true);
          }()
        else
          entry,
    ];
    return changed ? copyWith(entries: next) : this;
  }

  /// The list as it reads where the app's own folder was [was] when it was
  /// written and is [now]: a project that lay in it lies in it still, by
  /// another path. ⛔Told by the folder the list was written under, never by
  /// the look of a path: another app's folder is spelled the same way, and
  /// its film of one name is another film.
  RecentProjects withAppFolderMoved({
    required String was,
    required String now,
  }) => was == now
      ? this
      : copyWith(
          entries: [
            for (final entry in entries)
              // ⚠️Not where it begins: a picker says the same folder from
              // `/private` on.
              entry.copyWith(path: entry.path.replaceFirst('$was/', '$now/')),
          ],
        );

  RecentProjects without(String path) {
    if (!entries.any((entry) => entry.path == path)) {
      return this;
    }
    return copyWith(
      entries: [
        for (final entry in entries)
          if (entry.path != path) entry,
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'entries': [for (final entry in entries) entry.toJson()],
    'sortKey': sortKey.jsonValue,
    'sortAscending': sortAscending,
  };

  static RecentProjects fromJson(Map<String, dynamic> json) {
    final sortKey = ProjectSortKey.fromJson(json['sortKey']);
    final sortAscending = json['sortAscending'] as bool? ?? true;
    final raw = json['entries'];
    if (raw is! List) {
      // A file with no list can still carry a sort the user chose.
      return RecentProjects(sortKey: sortKey, sortAscending: sortAscending);
    }
    final parsed = <RecentProject>[];
    for (final item in raw) {
      if (item is! Map) {
        continue;
      }
      final entry = RecentProject.fromJson(
        item.map((key, value) => MapEntry('$key', value)),
      );
      if (entry != null) {
        parsed.add(entry);
      }
    }
    // Re-capped on read so a hand-edited file cannot grow the menu.
    return RecentProjects(
      entries: parsed.take(maxEntries).toList(),
      sortKey: sortKey,
      sortAscending: sortAscending,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RecentProjects &&
      listEquals(other.entries, entries) &&
      other.sortKey == sortKey &&
      other.sortAscending == sortAscending;

  @override
  int get hashCode => Object.hash(Object.hashAll(entries), sortKey, sortAscending);
}

/// The app-wide live list — the [AppSave] idiom.
abstract final class AppRecent {
  static final ValueNotifier<RecentProjects> projects =
      ValueNotifier<RecentProjects>(const RecentProjects());
}
