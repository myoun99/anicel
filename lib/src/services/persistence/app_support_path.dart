import 'dart:io';
import '../flutter_test_run.dart';

/// The app-support path for [fileName]:
/// `<base>/anicel/<fileName>`, where base is the app's own folder where the
/// platform hands one ([platformAppSupportBase] — Android, iOS), else
/// `%APPDATA%` on Windows, `$HOME` or `%USERPROFILE%` elsewhere, and the
/// temp directory as a last resort.
///
/// Every settings store and file service resolves its default location
/// through here so "where app state lives" is one fact, not a dozen copies
/// of the same path assembly.
///
/// 🚨**IT IS NOT ONLY SETTINGS, and this doc used to claim「never project
/// data」.** What actually lives here today:
///
/// • `<version>/Settings/` — the settings files, `brush_tips/`, the user's
///   own tip images, `fonts/`, the font files they brought, and
///   `sheet_forms/`, the company papers they fitted (I-197). See
///   [appSettingsFilePath].
/// • `Sessions/<run>/` — **one room per RUN of the app**, holding staged
///   media and conforms on their way into the next save, and volatile
///   payloads that die with the run. See [SessionScratch].
/// • `memory-log.txt` — the black box's one page, written by a run and
///   read by the next. See `MemoryBlackBox.logPath`.
/// • `gpu-loss-log.txt`, `stand-log.txt`, `long-job-log.txt` — what the app
///   was doing where a graphics device went, where it stood under a hand,
///   and where a job of the engine's took as long: the newest of each, kept
///   across runs. See `KeptLog`.
/// • `pen-forms.txt` — how the pens' tablets say them in reports of their
///   own, found by one run for the next to begin with; a run without it
///   finds it again. See `penFormsFile`.
/// • `launch-labels.txt` — the launch splash's stage names in the app's
///   language, written by a run and read by the next one's runner, which
///   speaks before Dart does. See `LaunchSplash.labelsFileName`.
/// • `gpu_settings.json` — the GPU choice, the one setting outside every
///   version's room: the runner reads it before Dart runs, so a raised
///   version's empty room would lose it at its first launch (-Q8 12-10).
///   See `AppGpuSettingsStore.defaultFilePath`.
/// • `ShaderCache/` — what the GPU engine's shader compiler made, for the
///   next launch to hand its driver instead of compiling it again
///   (🗣️유저 2026-11-13, the-wait-window-stands-seven-seconds-on-the-surface-Q1
///   「디스크 캐시」: 「캐시 파일이 앱 데이터 옆에 생긴다」). It lives till
///   the engine lets it go, the oldest first past what the folder may hold;
///   nothing in it is the user's, and a launch without it compiles again.
///   See `appShaderFolder`.
///
/// 🪦**TWO ROOMS FULL OF PROJECT DATA ARE GONE.** `Recovery/` held autosave
/// sidecars until the tick started saving the project file itself, and
/// `Conformed/` held audio decoded from project media until a conform
/// started waiting in the run's room for the save that absorbs it. Both
/// were places the app kept the user's work OUTSIDE their file; the
/// answer in each case was to stop keeping it, not to keep it better.
///
/// ⚠️So a proposal to stage something project-shaped here is not asking
/// for a new category — the run's room already is one. What it IS asking
/// for is a lifetime: settings live for ever, `Sessions/` lives one run,
/// and the log lives until the next launch reads it. Anything new has to
/// say which it is.
///
/// 🚨유저 2026-09-07 named the tenants this container should have: **이사
/// 대기**(waiting to move into the project file), **휘발성**(gone when the
/// session closes) and **유저설정**. The first two are `Sessions/`; the
/// third is `Settings/`. Everything the user's work lived in outside those
/// three has since been moved into the project file itself.
String appSupportFilePath(String fileName) {
  final environment = Platform.environment;
  final base =
      platformAppSupportBase ??
      environment['APPDATA'] ??
      environment['HOME'] ??
      environment['USERPROFILE'] ??
      Directory.systemTemp.path;
  final normalizedBase = base.replaceAll('\\', '/');
  return '$normalizedBase/anicel/$fileName';
}

/// The app's own folder as the platform hands it, asked once at launch
/// before any store reads (`AppStorage.ensureInitialized`); null where the
/// platform hands none, and the environment answers [appSupportFilePath].
///
/// 🚨Android starts an app with no `APPDATA`, `HOME` or `USERPROFILE`, so
/// the base fell to [Directory.systemTemp] — Flutter's `code_cache`, which
/// Android empties on every update of the app: each Play update reset the
/// whole of `Settings/`, and the next launch opened at the first-run window
/// (board android-settings-live-in-the-code-cache, 2026-11-16, measured
/// with `adb install -r` on the tablet). Android hands its `filesDir`.
/// ⛔Nothing reads the old `code_cache` address — there are no users' files
/// to carry over yet (no-production-data-yet).
///
/// iOS names none of them either, and the temporary folder it fell to is the
/// system's to empty while the app is shut (board ios-settings-live-in-the-
/// temporary-folder, 2027-01-02, seen on an iPad and an iPhone). It hands
/// Application Support, what 1.0.1 left in the temporary folder moved there
/// by the runner before it answers (AppDelegate.swift, `AppSupportFolder`).
String? platformAppSupportBase;

/// The folder iOS keeps this app and all its files in; null where the
/// platform is not one that moves it.
///
/// 🚨iOS may give an app another folder with each install, and carries the
/// files over: a path kept from before names a place that is no more, and
/// the same file is under the new one (card a-recent-project-is-listed-
/// again-after-each-update-on-ios, seen on an iPad 2027-01-02).
String? get movingAppFolder {
  const support = '/Library/Application Support';
  final base = platformAppSupportBase;
  return base != null && base.endsWith(support)
      ? base.substring(0, base.length - support.length)
      : null;
}

/// [appSupportFilePath], except that a test run gets its own sandbox inside
/// [testContainerFolder]: `<temp>/qa_test_container_<pid>/<sandbox>/<fileName>`.
///
/// Every store that resolves an app-support path goes through here rather
/// than writing the `FLUTTER_TEST` branch out again. Tests reach these
/// stores through the PRODUCTION wiring, so without the redirect a test run
/// would read and write the real user's files — and `pid` keeps two runs on
/// one machine out of each other's sandbox.
String testRedirectedAppSupportPath(
  String fileName, {
  required String sandbox,
}) {
  if (underFlutterTest) {
    return '${testContainerFolder()}/$sandbox/$fileName';
  }
  return appSupportFilePath(fileName);
}

/// The one folder every sandbox of [testRedirectedAppSupportPath] lives in:
/// a test run's stand-in for the container.
///
/// 🚨**ONE FOLDER, SO THE RUN CAN END BY REMOVING ONE FOLDER** (2026-10-08).
/// Each sandbox used to sit loose in the temp directory as
/// `qa_test_<sandbox>_<pid>`, and nothing ever removed one: one machine's
/// temp held 696 folders of test runs older than six hours, 309 of them
/// sessions sandboxes and 180 diagnostics ones. The run that made it ends
/// it — `test/flutter_test_config.dart` — and ⛔a list of sandbox names for
/// the harness to delete would be a second spelling of the names the stores
/// already pass here.
String testContainerFolder() {
  final temp = Directory.systemTemp.path.replaceAll('\\', '/');
  return '$temp/qa_test_container_$pid';
}

/// The container's **유저설정** folder:
/// `<container>/<version>/Settings/<fileName>` ([settingsRoom]).
///
/// 🚨★★★**THE THIRD TENANT GETS A ROOM TOO** (유저 2026-09-07, naming the
/// three: 이사대기 · 휘발성 · **유저설정**). Fifteen loose files and a
/// `brush_tips/` folder sat at the container root beside the folders that
/// hold project data, so 「what is mine and what is the app's working
/// space」 could only be answered by knowing each name.
///
/// ⛔It is a LOCATION, not a lifetime — these live forever, which is
/// exactly what the other two rooms do not. Putting them under a name says
/// so without a comment.
String appSettingsFilePath(String fileName) =>
    appSupportFilePath('$settingsRoom/$fileName');

/// The version of this build's settings: the major and minor of its store
/// version name (`pubspec.yaml`'s `version:`, which
/// `each_version_keeps_its_own_settings_room_test` holds it to).
///
/// 🗣️유저 12-10 (card files-open-across-versions-from-the-public-release
/// -Q7 「스토어 판 이름의 큰 · 작은 판(블렌더 방식)」): each version keeps
/// a settings room of its own, so a newer build's settings never reach an
/// older one that cannot read them, and a room is new only when this is
/// raised — its first launch copies the room of the version before it
/// ([copyThePreviousVersionsSettings]). 🗣️유저 12-11 (release-readiness-Q1
/// 「1.0.0」): the public release is `1.0`, whose first launch starts from
/// the `0.1` room the builds before it kept.
const String appSettingsVersion = '1.0';

/// Where this version's settings room is in the container
/// ([appSettingsFilePath]).
const String settingsRoom = '$appSettingsVersion/Settings';

/// Every entry [appSettingsFilePath] is asked for, so the migration below
/// knows what to look for at the old address.
///
/// ⚠️**One list, and a test keeps it honest.** A store that asks for a
/// name missing here would simply never be migrated — harmless for a NEW
/// setting (there is nothing at the old address) and silent for an old
/// one, which is the bad half. `settings_live_in_one_room_test` reads the
/// `appSettingsFilePath('…')` literals out of the source and compares.
const List<String> appSettingsEntries = <String>[
  'accent_settings.json',
  'audio_sync_settings.json',
  'brush_hand_settings.json',
  'brush_presets.json',
  'brush_tips',
  'camera_look_settings.json',
  'camera_path_settings.json',
  'canvas_scrollbar_settings.json',
  'clip_import_settings.json',
  'color_palette.json',
  'export_settings.json',
  'fonts',
  'frame_count_settings.json',
  'fx_path_settings.json',
  'fx_plugins',
  'fx_presets.json',
  'frame_grid_settings.json',
  'inner_layer_presets.json',
  'input_settings.json',
  'language_settings.json',
  'launch_notice.json',
  'layer_color_presets.json',
  'motion_presets.json',
  'layer_color_settings.json',
  'memory_settings.json',
  'onion_skin_settings.json',
  'pixel_verb_settings.json',
  'recent_projects.json',
  'save_settings.json',
  'sheet_forms',
  'sheet_laying_settings.json',
  'shortcut_overrides.json',
  'ui_scale.json',
  'usage_stats.json',
  'window.json',
  'workspace_colors.json',
  'workspace_layout.json',
];

/// Moves any settings entry still at the container root into `Settings/`,
/// the room builds kept before each version had its own — which
/// [copyThePreviousVersionsSettings] then copies into this version's.
///
/// 🚨★★★**MOVE ONLY INTO AN EMPTY SPOT, AND NEVER DELETE.** 유저
/// 2026-09-07 approved this on exactly that shape: these are not project
/// files, they are the shortcut overrides, brush presets, imported tips
/// and palettes on somebody's machine, and 「새로 만들 수는 있어도 되돌릴
/// 수는 없는」 things. So every step is a `rename` into a name that does
/// not exist yet — if the destination is already there the old one is left
/// alone, and if the rename fails nothing happened at all. There is no
/// delete anywhere in this function, by construction rather than by care.
///
/// ⚠️Called ONCE PER LAUNCH, before anything reads a setting. Answers how
/// many entries moved (diagnostics and the test).
///
/// 🚨★★★**[containerRoot] IS NOT A CONVENIENCE — IT IS WHY A TEST CAN
/// EXIST AT ALL.** [appSupportFilePath] deliberately does NOT redirect
/// under `FLUTTER_TEST` (only the stores that need a sandbox ask for
/// the redirected form), so a test that called this with the real root
/// would move the DEVELOPER'S OWN settings — the exact irreversible thing
/// the user weighed before approving this. ⛔Production passes nothing.
int migrateSettingsIntoTheirRoom({String? containerRoot}) {
  var moved = 0;
  String under(String name) =>
      containerRoot == null ? appSupportFilePath(name) : '$containerRoot/$name';
  for (final name in appSettingsEntries) {
    final from = under(name);
    final to = under('Settings/$name');
    final source = FileSystemEntity.typeSync(from, followLinks: false);
    if (source == FileSystemEntityType.notFound) {
      continue;
    }
    if (FileSystemEntity.typeSync(to, followLinks: false) !=
        FileSystemEntityType.notFound) {
      // Somebody is already there. ⛔The old one stays: choosing between
      // two copies of a person's settings is not a choice code gets to
      // make silently.
      continue;
    }
    try {
      Directory(under('Settings')).createSync(recursive: true);
      if (source == FileSystemEntityType.directory) {
        Directory(from).renameSync(to);
      } else {
        File(from).renameSync(to);
      }
      moved += 1;
    } on Object {
      // A locked file (a sync client mid-upload), a permission, a
      // read-only volume: the entry stays where it is and keeps working,
      // and the next launch tries again.
    }
  }
  return moved;
}

/// Copies the settings room of the version before this one into this
/// version's ([settingsRoom]) when this version has none yet: the first
/// launch of a raised [appSettingsVersion] (🗣️유저 12-10, -Q7 「첫 실행에
/// 지금 Settings 를 앞 판으로 복사」). The version before is the highest
/// `<container>/<major>.<minor>/Settings/` below this one, else the room
/// builds kept before versions had their own, `<container>/Settings/`.
/// Answers whether a room was copied.
///
/// 🚨★★★**IT COPIES, AND IT NEVER DELETES.** The older build keeps opening
/// with its own room, as Blender's does, and the copy is laid in a room of
/// its own (`…/Settings.copying`) and renamed into place whole, so a launch
/// never reads half of one: a copy a failure stopped is copied over again
/// by the next launch, while this one starts on an empty room. ⛔A version
/// above this one is never read — its settings may say what this build
/// cannot.
///
/// ⚠️Called ONCE PER LAUNCH, after [migrateSettingsIntoTheirRoom] and before
/// anything reads a setting; [containerRoot] as there, and [version] the
/// one a test copies for — production passes neither.
bool copyThePreviousVersionsSettings({
  String? containerRoot,
  String version = appSettingsVersion,
}) {
  String under(String name) =>
      containerRoot == null ? appSupportFilePath(name) : '$containerRoot/$name';
  final room = Directory(under('$version/Settings'));
  if (room.existsSync()) {
    return false;
  }
  final before = _roomBefore(under, below: _versionOf(version)!);
  if (before == null) {
    return false;
  }
  try {
    final copying = Directory('${room.path}.copying');
    _copyInto(before, copying);
    copying.renameSync(room.path);
    return true;
  } on Object {
    // A locked file (a sync client mid-upload), a permission, a full disk:
    // nothing is renamed into place, and the next launch copies again.
    return false;
  }
}

/// The settings room of the highest version [below] in
/// the container [under] spells, else the room before versions; null when
/// there is none.
Directory? _roomBefore(
  String Function(String name) under, {
  required (int, int) below,
}) {
  (int, int)? best;
  try {
    for (final entry in Directory(under('')).listSync(followLinks: false)) {
      final version = _versionOf(_nameOf(entry));
      if (entry is Directory &&
          version != null &&
          _isBelow(version, below) &&
          (best == null || _isBelow(best, version)) &&
          Directory('${entry.path}/Settings').existsSync()) {
        best = version;
      }
    }
  } on FileSystemException {
    return null;
  }
  final room = Directory(
    under(best == null ? 'Settings' : '${best.$1}.${best.$2}/Settings'),
  );
  return room.existsSync() ? room : null;
}

/// The (major, minor) [name] spells as a version room's name — `0.1` — or
/// null when it spells none.
(int, int)? _versionOf(String name) {
  final match = RegExp(r'^(\d+)\.(\d+)$').firstMatch(name);
  return match == null
      ? null
      : (int.parse(match.group(1)!), int.parse(match.group(2)!));
}

/// Whether the version [a] is below [b].
bool _isBelow((int, int) a, (int, int) b) =>
    a.$1 < b.$1 || (a.$1 == b.$1 && a.$2 < b.$2);

/// [entry]'s own name, the last of its path.
String _nameOf(FileSystemEntity entry) =>
    entry.uri.pathSegments.lastWhere((segment) => segment.isNotEmpty);

/// Copies every file and folder in [from] into [to], over what [to]
/// holds already. A link is not followed.
void _copyInto(Directory from, Directory to) {
  to.createSync(recursive: true);
  for (final entry in from.listSync(followLinks: false)) {
    if (entry is Directory) {
      _copyInto(entry, Directory('${to.path}/${_nameOf(entry)}'));
    } else if (entry is File) {
      entry.copySync('${to.path}/${_nameOf(entry)}');
    }
  }
}

/// Whether the app has never run on this machine: its settings room holds
/// nothing yet.
///
/// 🗣️유저 2026-10-29 (I-144-Q4): 「첫 설정창은 진짜 기계에서 처음
/// 실행됬을때만 하는것임, 어차피 기계에 기록되고」 — the first launch's
/// window asks this, and not whether one setting was ever chosen: a machine
/// that has run the app has left something here, so an update is never a
/// first launch. A room that cannot be read answers no — a window shown
/// again is worse than one not shown.
///
/// ⚠️Read ONCE, at launch, after [migrateSettingsIntoTheirRoom] and before
/// the launch writes a setting of its own.
bool settingsRoomIsEmpty({String? containerRoot}) {
  final room = Directory(
    containerRoot == null
        ? appSettingsFilePath('')
        : '$containerRoot/$settingsRoom',
  );
  try {
    return !room.existsSync() || room.listSync().isEmpty;
  } on FileSystemException {
    return false;
  }
}

/// [appSettingsFilePath] with the test sandbox, for the stores a test
/// reaches through the production wiring — it must not read the developer's
/// own recents, export defaults or brush hand settings.
String testRedirectedAppSettingsPath(
  String fileName, {
  required String sandbox,
}) => testRedirectedAppSupportPath(
  '$settingsRoom/$fileName',
  sandbox: sandbox,
);
