import 'dart:async';
import 'dart:io' show File;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../controllers/default_project_helpers.dart'
    show newUntitledProject;
import '../../core/build_stamp.dart';
import '../../core/path_names.dart';
import '../../models/brush_frame_key.dart';
import '../../services/brush_frame_store.dart'
    show CelKeptIn, CelUnreadableNow;
import '../../services/persistence/anicel_file_service.dart' show CelLeftOut;
import '../../services/persistence/anicel_project_archive.dart';
import '../../services/persistence/app_documents.dart';
import '../../services/persistence/asked_of_the_disk.dart' show fileIsThere;
import '../../services/persistence/failed_save_copies.dart';
import '../../services/persistence/file_type_groups.dart';
import '../../services/persistence/folder_grant.dart';
import '../../services/persistence/provider_documents.dart';
import '../../services/persistence/save_failure.dart';
import '../../services/persistence/save_stretch.dart';
import '../../services/persistence/recent_projects.dart';
import '../../services/persistence/recent_projects_store.dart';
import '../dialogs/app_confirm_dialog.dart';
import '../dialogs/app_progress_dialog.dart';
import '../dialogs/behind_the_wait_window.dart' show askedBehindTheWaitWindow;
import '../../native/device_battery.dart';
import '../../native/window_full_screen.dart';
import '../brush/brush_bar.dart';
import '../brush/brush_bar_place.dart';
import '../brush/brush_tool_state.dart';
import '../brush/brush_value_group.dart';
import '../brush/tools_panel.dart' show RailButton;
import '../canvas/guide_overlay.dart' show guideColorOf;
import '../widgets/ellipsis_text.dart';
import '../widgets/field_slider.dart';
import '../widgets/kept_tail_row.dart';
import '../widgets/rail_glyph_button.dart';
import '../text/app_strings.dart';
import '../../models/media_asset.dart' show MediaAssetKind;
import '../../models/names_used.dart' show staffUsedIn;
import '../../models/timesheet_info.dart';
import '../text/place_lines.dart' show celPlaceLines;
import '../text/text_measure.dart';
import '../open_projects.dart';
import '../widgets/app_icon_button.dart';
import '../widgets/app_window.dart';
import '../widgets/panel_flyout.dart';
import 'menu_item.dart';
import 'open_from_rows.dart';
import '../widgets/strip_pill.dart';
import '../dialogs/folder_pick_flow.dart';
import '../dialogs/dialog_verb.dart';
import '../dialogs/feedback_window.dart';
import '../dialogs/unread_cel_window.dart'
    show askOfAnUnreadCel, unreadCelWhyWords, waysToSavePastAnUnreadCel;
import '../dialogs/preferences_dialog.dart';
import '../dialogs/work_settings_window.dart';
import '../debug/measurement_mode.dart';
import '../sliced_value_listenable_builder.dart';
import '../editor_session_manager.dart';
import '../../services/persistence/app_export_settings_store.dart';
import '../export/export_dialog.dart';
import '../workspace/workspace_door_commands.dart';
import '../export/export_plan.dart'
    show ExportFrameTask, sanitizeExportFileComponent, unnamedExportName;
import '../export/frame_image_file.dart';
import '../export/unread_cels_of_a_run.dart' show UnreadCelsOfARun;
import '../import/import_warnings_notice.dart' show showWhatTheFileLeftOut;
import '../../models/export_format_selection.dart';
import '../../models/import/import_warning.dart' show ImportWarning;
import '../panels/workspace_panels_menu.dart';
import 'project_open_door.dart';
import 'project_settings_menu.dart';
import 'strip_brush_group.dart';
import '../session/project_file_door.dart'
    show SaveAsked, StagedArchive;
import '../shortcuts/editor_action_icons.dart' show editorActionIcon;
import '../shortcuts/editor_action_registry.dart';
import '../shortcuts/editor_key_funnel.dart' show EditorKeyRoad;
import '../shortcuts/editor_shortcut_scope.dart';
import '../shortcuts/panel_actions.dart';
import '../shortcuts/shortcut_settings_dialog.dart';
import '../layout/strip_room.dart';
import '../layout/top_strip_bottom.dart'
    show projectTabMaxWidth, projectTabMinWidth;
import '../theme/app_theme.dart';
import '../theme/strip_ground.dart';

/// The editor's top strip: two icon buttons and the work's name, the way
/// Procreate and Callipeg do it.
///
/// This was a seven-menu bar in the CSP/Photoshop language. Every command
/// it carried now lives where its result shows up — layer and cut verbs in
/// the timeline's flyouts, undo/redo and onion at the head of the tool
/// rail, the frame verbs on the timeline command bar — so what is left is
/// the two things that belong to no surface in particular: the PROJECT
/// (open, save, hand off) and the SETTINGS of the app itself.
///
/// The strip deliberately keeps the old `menu-<id>` keys on its items.
/// They name commands, not menus, and a command that only moved house
/// should not cost every test that reaches for it.
class EditorTopStrip extends StatelessWidget {
  const EditorTopStrip({
    super.key,
    required this.projects,
    required this.onCloseProject,
    required this.panelsMenu,
    this.door,
    this.keyRoad,
    this.brushTool,
    this.battery,
  });

  /// The projects open in the window — the strip's tabs (I-7).
  final OpenProjects projects;

  /// A tab's ✕ — the shell's, because closing asks about unsaved work with
  /// the project on screen, and lets its session go.
  final ValueChanged<EditorSessionManager> onCloseProject;

  /// How wide the battery's pill stands at the strip's end.
  static double batteryWidthIn(BuildContext context) =>
      _BatteryGauge.widthIn(context);

  /// The project on screen: what every entry in the project popover acts on.
  EditorSessionManager get session => projects.active;

  final WorkspacePanelsMenuController panelsMenu;

  /// The one door the 「파일 열기」 and 「폴더 열기」 rows knock on
  /// (F-282) — the workspace's, which holds what it hands files to. Null
  /// leaves the two rows dim (focused tests).
  final WorkspaceDoorCommands? door;

  /// The road the shell's keys run down — handed to the export window,
  /// which edits the sheets' papers under the same keys (I-127). Null
  /// leaves the window deaf to them (focused tests).
  final EditorKeyRoad? keyRoad;

  /// The active tool's settings. The size and opacity bars ride the strip's
  /// right end (프로크리·카리페그 배치) because they are values you set
  /// mid-stroke, and an anchored popover closes the moment you touch the
  /// canvas — a value button could never be adjusted against a test mark.
  ///
  /// They stand here only where the brush's bar stands on the strip
  /// ([WorkspacePanelsMenuController.brushBar]); by default it stands on the
  /// canvas's left edge (I-34).
  ///
  /// Null leaves the right end empty (passive hosts and focused tests).
  final ValueNotifier<BrushToolState>? brushTool;

  /// The device's battery, at the strip's very end (I-103-Q1) — null on a
  /// device without one, which keeps no place for it ([DeviceBattery]).
  final ValueListenable<BatteryReading>? battery;

  /// 🪦Two picker seams stood here — `anicelOpenFilePicker` and
  /// `anicelSaveFilePicker`, both「injectable for tests」. **Nothing ever
  /// supplied either one**, in `lib/` or in `test/`, and each bought a
  /// branch that no run took. Faking a picker already has a home that the
  /// platform code shares: `FolderPicker.debugFilePicker` /
  /// `debugFileExporter` / `debugSaveDestinationPicker`, which
  /// `project_pickers_test` drives. A second way in would have been a
  /// copy — and the save one was worse than dead, because its `String?`
  /// could not say `placed`, so injecting it silently took the DESKTOP
  /// branch and skipped the very ordering F-57 fixed.

  /// Every row of the strip's two menus as they would open right now
  /// ([flyoutRowsOf]) — what a KEY presses one of (I-40).
  ///
  /// 🗣️유저 2026-09-18: 「버튼 전수감사해서 숏컷리스트에 등록 … 설정의 패널
  /// 열기 닫기같은거든 뭐든 모든 버튼」. ★A KEY AND ITS ROW ARE ONE PRESS: the
  /// rows are built the way the menu builds them — a second level too — and
  /// the one that names the action is pressed if the menu would let it be
  /// ([pressFlyoutRow], which the shell runs over these and the timeline
  /// bar's). So a row that is dim does nothing by key either, and a row
  /// added to a menu with its action's name is reachable by key with no more
  /// written. [context] is where a row's window opens: the shell's own.
  List<PanelFlyoutItem> menuRows(BuildContext context) => flyoutRowsOf([
    ..._projectEntries(context),
    ..._settingsEntries(context),
  ]).toList();

  // --- File -----------------------------------------------------------------

  /// PICK-4: the recent projects — ONE row that opens them, or nothing at
  /// all.
  ///
  /// 🗣️유저 2026-09-16 (F-146): 「프로젝트버튼의 최근 프로젝트는 **최근
  /// 프로젝트라는 버튼안에** 넣고 … 시계아이콘?도 필요없고. **그걸 그냥 최근
  /// 프로젝트라는 버튼에 아이콘으로서** 넣고」. So the clock that repeated
  /// down every row is the row's own mark now, and the list it opens has a
  /// clean leading slot — a glyph that never varies says nothing.
  ///
  /// ⛔It is [PanelFlyoutItem.submenuBuilder], not a popover of its own —
  /// the second axis I-4 built for the colour labels (유저: 「추가
  /// 앵커팝오버는 색라벨같은거에서 공용화했을테니 그거사용」).
  ///
  /// Absent rather than empty-and-disabled when there is no history: a row
  /// that only ever says "no" is a row that should not be drawn.
  ///
  /// These do NOT go through [menuItem]. That helper localizes by id, and a
  /// project's file name is not a phrase in five languages — routing it
  /// through the menu-label table would ask the app to translate the user's
  /// own filenames.
  List<PanelFlyoutEntry> _recentEntries(BuildContext context) {
    final recents = AppRecent.projects.value.entries;
    if (recents.isEmpty) {
      return const [];
    }
    final strings = AppText.strings;
    return [
      const PanelFlyoutDivider(),
      PanelFlyoutItem(
        keyValue: 'menu-recent-projects',
        label: strings.recentProjectsTitle,
        icon: Icons.history_outlined,
        submenuBuilder: () => [
          for (final entry in recents)
            PanelFlyoutItem(
              keyValue: 'menu-recent-${entry.path}',
              label: entry.needsReconnect
                  ? '${projectDisplayName(entry.name)} — '
                        '${strings.recentReconnect}'
                  : projectDisplayName(entry.name),
              // ⛔Only the ones that need something: a broken link is news,
              // "this is a recent project" is what the list already is.
              icon: entry.needsReconnect ? Icons.link_off_outlined : null,
              onSelected: () => unawaited(_openRecent(context, entry)),
            ),
        ],
      ),
    ];
  }

  /// Opens a remembered project, re-acquiring its folder first.
  ///
  /// On Apple platforms the stored path alone is refused — the security
  /// scope has to be taken again from the bookmark before anything may read
  /// it. When that fails the row is not deleted: the user still knows which
  /// project they mean, so they are handed the folder picker to point at it
  /// again, and a match by FILE NAME inside the newly granted folder is what
  /// re-links it. That also covers the ordinary case of a project the user
  /// moved themselves.
  Future<void> _openRecent(BuildContext context, RecentProject entry) async {
    var path = entry.path;
    // The FRESHEST token wins, and it is tracked rather than assumed. Both
    // Apple runners re-mint on every resolve, so an entry that keeps opening
    // keeps its bookmark young instead of decaying until it one day refuses
    // and drops the user into the reconnect flow for no visible reason.
    var bookmark = entry.folderBookmark;
    if (bookmark != null) {
      final grant = await FolderPicker.resolveBookmark(bookmark);
      if (grant.isGranted) {
        // The stored field carries TWO dialects: the reconnect flow mints
        // FOLDER bookmarks, but since PICK-6 both Open and Save As store
        // FILE bookmarks — whose resolved path IS the project. Joining the
        // name onto a file path built '/…/Foo.anicel/Foo.anicel', so every
        // file-bookmarked recent failed its exists-check, wore "Reconnect"
        // for ever, and on iPad dropped Drive projects into the one picker
        // mode Drive refuses. The resolved item's own name is the
        // discriminator.
        final resolved = grant.path!;
        path = fileNameOfPath(resolved) == entry.name
            ? resolved
            : '$resolved/${entry.name}';
        bookmark = grant.bookmark ?? bookmark;
      } else {
        if (!context.mounted) {
          return;
        }
        final relinked = await _reconnect(context, entry);
        if (relinked == null) {
          return;
        }
        path = relinked.path;
        bookmark = relinked.folderBookmark;
      }
    }
    if (ProviderDocuments.isDocumentUri(path)) {
      // PICK-7: a document is reopened through its URI — the grant kept
      // from the pick is what reads it — and the name comes from the row,
      // the one place a new run has it.
      ProviderDocuments.remember(ProviderDocument(uri: path, name: entry.name));
    } else {
      if (!context.mounted) {
        return;
      }
      final there = await _isThere(context, path);
      if (there == null || !context.mounted) {
        return;
      }
      if (!there) {
        // No bookmark, or a bookmark that resolved to a folder the project
        // has since left. Offer the picker here too: without this the row
        // wears a "Reconnect" label that nothing honours, and on Android —
        // where there are no bookmarks at all — every row after a revoked
        // storage grant became permanently dead with a "not found" that
        // blamed the wrong thing.
        final relinked = await _reconnect(context, entry);
        if (relinked == null || !context.mounted) {
          return;
        }
        path = relinked.path;
        bookmark = relinked.folderBookmark;
        final found = await _isThere(context, path);
        if (found == null || !context.mounted) {
          return;
        }
        if (!found) {
          showFileError(context, AppText.strings.imNotFound(path));
          return;
        }
      }
    }
    // The old row goes when the project moved, or the list keeps a dead
    // path beside the live one and both re-flag on the next launch.
    if (path != entry.path) {
      storeRecentProjects(AppRecent.projects.value.without(entry.path));
    }
    if (!context.mounted) {
      return;
    }
    await ProjectOpenDoor(projects).open(context, (
      path: path,
      folderBookmark: bookmark,
      placed: false,
    ));
  }

  /// Whether [path]'s file is there, asked behind the open's wait window —
  /// null where the person stopped waiting.
  static Future<bool?> _isThere(BuildContext context, String path) async =>
      (await askedBehindTheWaitWindow(context, fileIsThere(path)))?.value;

  /// Flags [entry] as needing a reconnect and asks for the project it has
  /// lost track of — with the FILE picker, the same door Open uses.
  ///
  /// It used to raise the FOLDER picker and rejoin by file name, a shape
  /// left over from the folder-as-permission-unit world. That mode is the
  /// one Google Drive refuses on iOS, so the reconnect flow for a Drive
  /// project was a dead end pointing at the very provider the file-mode
  /// round un-blocked. Picking the file itself needs no name join, works
  /// everywhere file mode works, and hands back the file bookmark the
  /// recents row wants anyway.
  ///
  /// The two ways a recent row goes stale — no bookmark to resolve, and a
  /// bookmark that resolved to a file that is gone — reach exactly this
  /// step, so the row is flagged HERE rather than at each of them.
  Future<ProjectPick?> _reconnect(BuildContext context, RecentProject entry) {
    storeRecentProjects(
      AppRecent.projects.value.withReconnectNeeded(entry.path),
    );
    return pickProjectFile(
      context,
      supportedExtensions: FileTypeGroups.anicelProject.extensions ?? const [],
    );
  }

  /// Whether the playhead stands in a cut — what the rows that write the
  /// film's pictures out ask. The export dialog is cut-anchored, and so is
  /// the picture Save As writes (its image tab's): off a cut, in the gap
  /// state, they are dim (UI-R9 #3).
  bool get _onACut => session.activeCutOrNull != null;

  /// The PROJECT popover: the file itself, and the two doors it has to the
  /// outside world. Export used to sit as its own icon in the strip; it is
  /// a once-a-session verb, so it belongs behind the same button as saving
  /// rather than costing a permanent slot.
  List<PanelFlyoutEntry> _projectEntries(BuildContext context) => [
    // 🗣️유저 2026-09-26 (I-7): 「새 프로젝트는 현재 프로젝트 냅두고 새로
    // 여는거야」 — a tab of its own beside the ones already open.
    menuItem(
      id: 'file-new',
      label: editorActionLabel(EditorActionIds.fileNew),
      shortcuts: const [EditorActionIds.fileNew],
      icon: editorActionIcon(EditorActionIds.fileNew),
      onPressed: () => projects.open(newUntitledProject()),
    ),
    // 🗣️F-282 (유저 2026-10-09): 「열기랑 임포트랑 되도록 하나로」 — one
    // door for every file, and Q1 (가): 「파일 열기…」 and 「폴더 열기…」
    // as two rows. ↩️「열기…」 took projects alone, and 「가져오기/배치…」
    // below opened the import window on nothing.
    // 🗣️I-189-Q1 (유저 2026-12-04): 「「파일 열기 ▸」 둘째 단」 — files, the
    // photo library and the camera, as 「다른 이름으로 저장 ▸」 opens its
    // formats. ↩️「파일 열기…」 opened the file window itself; the first
    // row is that open now, and a key recorded for it (Ctrl+O in the
    // presets that carry one) still presses it ([openFromRows]).
    menuItem(
      id: 'file-open-from',
      label: editorActionLabel(EditorActionIds.fileOpen),
      icon: editorActionIcon(EditorActionIds.fileOpen),
      submenuBuilder: () => openFromRows(
        files: door?.openFiles,
        photos: door?.openPhotos,
        camera: door?.openCamera,
        clipboard: door?.openClipboard,
      ),
    ),
    menuItem(
      id: 'file-open-folder',
      label: editorActionLabel(EditorActionIds.fileOpenFolder),
      shortcuts: const [EditorActionIds.fileOpenFolder],
      icon: editorActionIcon(EditorActionIds.fileOpenFolder),
      onPressed: door?.openFolder,
    ),
    // The registry's names: Ctrl+S and Ctrl+Shift+S press these (I-19), and
    // the shortcut list says the same two words.
    menuItem(
      id: 'file-save',
      label: editorActionLabel(EditorActionIds.fileSave),
      shortcuts: const [EditorActionIds.fileSave],
      icon: editorActionIcon(EditorActionIds.fileSave),
      onPressed: () => unawaited(saveProject(context, session)),
    ),
    // 🗣️backlog-21-Q1 (유저 2026-10-08): 「「다른 이름으로 저장」에 둘째 단 —
    // 프로젝트(.anicel) · PNG · JPG」, and after those the formats I-117-Q1
    // added ([saveAsImageFormats]). The format is chosen HERE, the same
    // on every platform: Android's and iOS's save windows take one type
    // before they open and offer no list. The first row is the Save As there
    // always was, and Ctrl+Shift+S still presses it.
    menuItem(
      id: 'file-save-as-format',
      label: AppText.strings.saveAsTitle,
      icon: Icons.save_as_outlined,
      submenuBuilder: () => [
        menuItem(
          id: 'file-save-as',
          label: 'Project (.anicel)',
          shortcuts: const [EditorActionIds.fileSaveAs],
          onPressed: () => unawaited(promptSaveProjectAs(context, session)),
        ),
        for (final format in saveAsImageFormats)
          menuItem(
            id: saveAsImageActionId(format),
            label: format.label,
            shortcuts: [saveAsImageActionId(format)],
            onPressed: _onACut
                ? () => unawaited(saveFrameAsImage(context, session, format))
                : null,
          ),
      ],
    ),
    // 🗣️유저 2026-09-23: 「나중에 실패본에서 백업하기 … 해당파일
    // 지정해서」. Always in the list, off while this run holds no failed
    // copy — a row that appeared only after a refusal would be the UI that
    // pops into existence this app does not make.
    menuItem(
      id: 'file-back-up-failed-copy',
      label: editorActionLabel(EditorActionIds.fileBackUpFailedCopy),
      shortcuts: const [EditorActionIds.fileBackUpFailedCopy],
      icon: editorActionIcon(EditorActionIds.fileBackUpFailedCopy),
      onPressed: session.failedSaveCopies.entries.isEmpty
          ? null
          : () => unawaited(backUpFailedCopy(context, session)),
    ),
    ..._recentEntries(context),
    const PanelFlyoutDivider(),
    menuItem(
      id: 'file-export',
      label: editorActionLabel(EditorActionIds.fileExport),
      shortcuts: const [EditorActionIds.fileExport],
      icon: editorActionIcon(EditorActionIds.fileExport),
      onPressed: !_onACut
          ? null
          : () {
              unawaited(
                showDialog<void>(
                  context: context,
                  builder: (context) => ExportDialog(
                    session: session,
                    settingsStore: AppExportSettingsStore(),
                    keys: keyRoad,
                    paperEditing: door?.paperEditing,
                    fonts: door?.fonts,
                  ),
                ),
              );
            },
    ),
  ];

  // --- Settings -------------------------------------------------------------

  /// The SETTINGS popover: the app's own knobs, then two drawers — the
  /// WORKSPACE (`window-panels`) and the measurement switches
  /// (`edit-debug`).
  ///
  /// Undo, redo and the six frame verbs used to head this list. They were
  /// never settings — they are things you do to the work — and they now
  /// live on the tool rail and the timeline's command bar respectively.
  ///
  /// ↩️The panel switchboard and the three layout choices were siblings of
  /// Preferences and About until F-146, which made a list of what the
  /// WORKSPACE is read as a list of what the APP is. They are one drawer
  /// now (유저: 「도구 버튼부터 작업공간 배치 초기화까지 싹 다 패널설정
  /// 버튼안으로」). ⛔Behaviour unchanged where it is load-bearing: a closed
  /// panel still has no other way back than that list, one level in.
  List<PanelFlyoutEntry> _settingsEntries(BuildContext context) => [
    // 🗣️유저 09-25 (project-settings-window): 「작품명/화수는 이제
    // 타임시트패널같은곳에서 편집안하게 … 해당 설정은 프로젝트 설정쪽에
    // 버튼둬서. 상단띠의 설정버튼이 낫겟지」 — the work's words, above the
    // app's own settings.
    menuItem(
      id: 'work-settings',
      label: editorActionLabel(EditorActionIds.workSettings),
      shortcuts: const [EditorActionIds.workSettings],
      icon: editorActionIcon(EditorActionIds.workSettings),
      onPressed: () => unawaited(
        askThenCommit<TimesheetInfo>(
          context,
          dialog: (_) => WorkSettingsWindow(
            initialInfo: session.timesheetInfo,
            projectName: session.repository.requireProject().name,
            pictures: [
              for (final asset in session.mediaPool.mediaAssets)
                if (asset.kind == MediaAssetKind.image) asset,
            ],
            usedStaff: staffUsedIn(session.repository.requireProject()),
          ),
          commit: session.updateTimesheetInfo,
        ),
      ),
    ),
    // 유저 답 playback-quality-home-Q1 「프로젝트 설정으로 같이」 — 「다만
    // 프로젝트 설정이랑 작품설정이랑 나누는게 깔끔할지도?」: the project's own
    // values beside the work's, one level in — the sill's ⚙ rows, moved.
    menuItem(
      id: 'project-settings',
      label: 'Project settings',
      icon: Icons.video_settings_outlined,
      submenuBuilder: () => ProjectSettingsMenu(session).entries(context),
    ),
    const PanelFlyoutDivider(),
    menuItem(
      id: 'edit-keyboard-shortcuts',
      label: editorActionLabel(EditorActionIds.keyboardShortcuts),
      shortcuts: const [EditorActionIds.keyboardShortcuts],
      icon: editorActionIcon(EditorActionIds.keyboardShortcuts),
      // The bindings arrive down the ONE scope every key label reads — a
      // second pipe for the same object is how a menu and its tooltips
      // would come to disagree. No scope (a bare host) has nothing to edit.
      onPressed: switch (EditorShortcutScope.peek(context)) {
        null => null,
        final bindings => () {
          unawaited(
            showDialog<void>(
              context: context,
              builder: (context) => ShortcutSettingsDialog(bindings: bindings),
            ),
          );
        },
      },
    ),
    // SAVE-1: Input/Autosave/Language/Accent collapsed into ONE
    // Preferences window (the per-domain dialogs live on as thin
    // wrappers around the same section widgets).
    menuItem(
      id: 'edit-preferences',
      label: editorActionLabel(EditorActionIds.preferences),
      shortcuts: const [EditorActionIds.preferences],
      icon: editorActionIcon(EditorActionIds.preferences),
      onPressed: () {
        unawaited(
          showPreferencesDialog(
            context,
            session: session,
            openSessions: projects.sessions,
          ),
        );
      },
    ),
    const PanelFlyoutDivider(),
    // 🗣️유저 2026-09-16 (F-146 ①): 「지금 툴/서브뷰어 이런게 흩뿌려져있는데,
    // **패널 이라는 곳에** 추가앵커팝오버로 해당 패널관련 설정들 넣고」, and
    // on being asked WHICH (`F-146-Q1`): 「그냥 **패널 관련 싹 다**야. **도구
    // 버튼부터 작업공간 배치 초기화까지 싹 다 패널설정 버튼안으로**」.
    //
    // So the switchboard and the three layout choices are one drawer. They
    // were siblings of Preferences and About, which made a list of what the
    // WORKSPACE is read as a list of what the APP is.
    //
    // ⛔The second level is [PanelFlyoutItem.submenuBuilder] — the axis I-4
    // built for the colour labels (유저: 「추가 앵커팝오버는 색라벨같은거에서
    // 공용화했을테니 그거사용」) — and the panel rows keep their keys, so a
    // closed panel's one path back is where it always was, one level in.
    menuItem(
      id: 'window-panels',
      label: 'Panels',
      icon: Icons.space_dashboard_outlined,
      submenuBuilder: () => [
        // The old Window menu. Every panel with its visibility — a closed
        // (X-ed) panel reopens ONLY from here, so this list is the one path
        // back and cannot be dropped with the rest of the menus.
        //
        // ↩️No glyph till 2026-12-14: it was `space_dashboard_outlined` on
        // every row, which is now the mark of the row they all live behind —
        // a glyph that never varies says only what the list already says.
        // 🗣️the-shortcut-window-shows-each-actions-icon-Q2 a (유저
        // 2026-12-14): 「탭 아이콘을 메뉴 줄과 단축키 창에」 — each row wears
        // its own panel's tab icon, which varies, and the shortcut window
        // its action's the same ([EditorActionDefinition.icon]).
        for (final entry in panelsMenu.entries)
          PanelFlyoutItem(
            keyValue: 'panels-menu-item-${entry.tabId}',
            label: entry.label,
            icon: entry.icon,
            shortcuts: [panelActionId(entry.tabId)],
            checked: entry.visible,
            onSelected: () => panelsMenu.toggle(entry.tabId),
          ),
        const PanelFlyoutDivider(),
        // The left-handed choice. It was a tab drag until 고정 도킹 took the
        // grip away, and a strip you cannot move is the wrong answer for
        // half the people holding the stylus.
        menuItem(
          id: 'window-tool-rail-right',
          label: editorActionLabel(EditorActionIds.toolRailOnRight),
          shortcuts: const [EditorActionIds.toolRailOnRight],
          icon: editorActionIcon(EditorActionIds.toolRailOnRight),
          checked: panelsMenu.toolRailOnRight,
          onPressed: panelsMenu.canMoveToolRail
              ? () => panelsMenu.setToolRailOnRight(!panelsMenu.toolRailOnRight)
              : null,
        ),
        // 아래 도킹 영역은 위/아래 설정 가능 (유저 확정). What flips with it —
        // the resize handle to the other edge, the 문턱 with it, the square
        // corners to whichever side is against the frame — needed no new
        // rule: 「기하는 캔버스 향한 변에, 정체성은 창틀 향한 변에」 decides
        // all of it.
        menuItem(
          id: 'window-region-on-top',
          label: editorActionLabel(EditorActionIds.regionOnTop),
          shortcuts: const [EditorActionIds.regionOnTop],
          icon: editorActionIcon(EditorActionIds.regionOnTop),
          checked: panelsMenu.regionOnTop,
          onPressed: panelsMenu.canMoveRegion
              ? () => panelsMenu.setRegionOnTop(!panelsMenu.regionOnTop)
              : null,
        ),
        // 🗣️the-brush-values-pill-stands-anywhere-Q1 (유저 2026-12-24):
        // 「패널설정에서 브러시를 상단띠로버튼 없앰. 드래그로 옮기면되니까 …
        // 스크롤도 없앨수있게하듯이, 브러시바도 패널설정에서 없애게
        // 가능하도록」.
        menuItem(
          id: 'window-brush-bar',
          label: editorActionLabel(EditorActionIds.brushBar),
          shortcuts: const [EditorActionIds.brushBar],
          icon: editorActionIcon(EditorActionIds.brushBar),
          checked: panelsMenu.brushBar.shown,
          onPressed: panelsMenu.isAttached
              ? () => panelsMenu.brushBar.stand(
                  shown: !panelsMenu.brushBar.shown,
                )
              : null,
        ),
        // 🗣️I-128 (유저 2026-10-25): the shortcut buttons off the tool strip,
        // and the rule under them with them.
        menuItem(
          id: 'window-rail-tools-only',
          label: editorActionLabel(EditorActionIds.railToolsOnly),
          shortcuts: const [EditorActionIds.railToolsOnly],
          icon: editorActionIcon(EditorActionIds.railToolsOnly),
          checked: panelsMenu.railToolsOnly,
          onPressed: panelsMenu.canSetRailToolsOnly
              ? () => panelsMenu.setRailToolsOnly(!panelsMenu.railToolsOnly)
              : null,
        ),
        // 🗣️I-103-Q2 (유저 2026-10-16): 「데스크톱만 켜고 끄기, 모바일은
        // 지금처럼 늘 전체 화면」 — a row on the three desktops and none on
        // the iPad and Android, where there is nothing to switch. Its mark
        // is the window's, as its runner last said ([WindowFullScreen.on]).
        if (WindowFullScreen.offered)
          menuItem(
            id: 'window-full-screen',
            label: editorActionLabel(EditorActionIds.fullScreen),
            shortcuts: const [EditorActionIds.fullScreen],
            icon: editorActionIcon(EditorActionIds.fullScreen),
            checked: WindowFullScreen.on.value,
            onPressed: () => unawaited(
              WindowFullScreen.set(!WindowFullScreen.on.value),
            ),
          ),
        menuItem(
          id: 'window-reset-layout',
          label: editorActionLabel(EditorActionIds.resetLayout),
          shortcuts: const [EditorActionIds.resetLayout],
          icon: editorActionIcon(EditorActionIds.resetLayout),
          onPressed: panelsMenu.canResetLayout ? panelsMenu.resetLayout : null,
          resets: true,
        ),
      ],
    ),
    const PanelFlyoutDivider(),
    // 🗣️유저 2026-09-16 (F-146): 「입력 인스펙터같은건 **디버그라는? 거기다**
    // 넣기」. Five measurement switches sat in the settings list beside the
    // panel switchboard, which made a list of things you use every day and a
    // list of things you use while hunting a jank read as one list.
    //
    // ⛔The second level is [PanelFlyoutItem.submenuBuilder] — the axis I-4
    // built for the colour labels — not a popover of its own (유저: 「추가
    // 앵커팝오버는 색라벨같은거에서 공용화했을테니 그거사용」).
    menuItem(
      id: 'edit-debug',
      label: 'Debug',
      icon: Icons.bug_report_outlined,
      submenuBuilder: () => [
        // 🗣️유저 2026-11-24 (one-debug-window-shows-everything Q2): ONE
        // switch — the input inspector, the frame-timing graphs, the frame
        // statistics and the engine's stages were four rows here, and the
        // repaint tint a fifth; it rides the window's head now. A toggle
        // rather than a build flag because flipping a --dart-define on a
        // tablet costs a rebuild and an install.
        menuItem(
          id: 'edit-debug-window',
          label: editorActionLabel(EditorActionIds.debugWindow),
          shortcuts: const [EditorActionIds.debugWindow],
          // ⛔Not the bug glyph: that one is the DEBUG row above, and a
          // child repeating its parent's mark says nothing.
          icon: editorActionIcon(EditorActionIds.debugWindow),
          checked: MeasurementMode.debugWindow.value,
          onPressed: () {
            MeasurementMode.debugWindow.value =
                !MeasurementMode.debugWindow.value;
          },
        ),
        // ↩️「Bake Static Panels」, the bakes' A/B switch, stood here from
        // 2026-08-09 until the user had it taken out: off is only ever a loss
        // (유저 2026-10-23, F-448 「없애고 on인채로 두는게 맞지않을까」). Why
        // there is no global switch any more: `StaticRaster.enabled`.
      ],
    ),
    const PanelFlyoutDivider(),
    menuItem(
      id: 'help-about',
      label: editorActionLabel(EditorActionIds.about),
      shortcuts: const [EditorActionIds.about],
      icon: editorActionIcon(EditorActionIds.about),
      // 🗣️app-version-shown (유저 2026-10-29): 「위치는 환경설정
      // 애니셀정보버튼 창 안에도 적음」 — this row's window says the build,
      // the line the launch notice's title carries.
      onPressed: () => showAboutDialog(
        context: context,
        applicationName: 'Anicel',
        applicationVersion: buildStamp,
      ),
    ),
    menuItem(
      id: 'help-send-feedback',
      label: editorActionLabel(EditorActionIds.sendFeedback),
      shortcuts: const [EditorActionIds.sendFeedback],
      icon: editorActionIcon(EditorActionIds.sendFeedback),
      onPressed: () => showFeedbackWindow(context),
    ),
  ];

  /// What the app and the project on screen are set by, in one pill.
  Widget _appPill(BuildContext context) => StripPill(
    debugLabel: 'strip:app',
    child: StripPillButtons(
      children: [
        _StripPopoverButton(
          keyValue: 'top-strip-project-button',
          tooltip: AppText.strings.topStripProject,
          icon: Icons.folder_outlined,
          entriesBuilder: () => _projectEntries(context),
        ),
        _StripPopoverButton(
          keyValue: 'top-strip-settings-button',
          tooltip: AppText.strings.topStripSettings,
          icon: Icons.settings_outlined,
          entriesBuilder: () => _settingsEntries(context),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final ground = StripGround.worn;
    final room = StripRoom.of(context);
    double cornerWith(double? barAlong) =>
        panelsMenu.cornerKept(room, barAlong);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        ground.margin,
        ground.margin,
        ground.margin,
        ground.inner,
      ),
      child: Row(
        children: [
          _appPill(context),
          _FloorSwitch(panelsMenu: panelsMenu),
          ListenableBuilder(
            listenable: panelsMenu,
            builder: (context, _) => panelsMenu.historyPill(context),
          ),
          SizedBox(width: StripPill.gap),
          Expanded(
            child: _TabsAndBrushGroup(
              tabs: (key) => _ProjectTabRow(
                rowKey: key,
                projects: projects,
                onClose: onCloseProject,
              ),
              brushTool: brushTool,
              bar: panelsMenu.brushBar,
              battery: battery,
              corner: cornerWith,
            ),
          ),
          ListenableBuilder(
            listenable: panelsMenu,
            builder: (context, _) =>
                SizedBox(width: cornerWith(panelsMenu.brushBar.alongStrip)),
          ),
        ],
      ),
    );
  }
}

/// The strip's flexible stretch: the project tabs, then the brush's group
/// where its bar stands here ([BrushBar.onStrip]) — at the strip's end, or
/// anywhere in what the tabs leave empty (유저 2026-12-24: 「그리고 상단띠에도
/// 빈공간에 둘수있음. 상단띠는 젤 지금의 젤 오른쪽이 스냅영역」) — and the
/// ORDER THEY GIVE WAY IN when the window narrows.
///
/// 🗣️top-strip-narrow-overflow-Q1 (유저 2026-10-01): 「줄이지 않고 바로 ⋯
/// 목록으로」, corrected a minute later — 「답변 정정. 막대 먼저 줄어들고 다음
/// 목록으로」. The answer's own words: 「크기 · 불투명도 막대가 140px에서 이름과
/// 숫자가 막대 안에 들어가는 최소 폭까지 줄어든다. 그래도 안 들어가면 오른쪽
/// 브러시 묶음(혼합 모드 · 막대 · 필압 버튼)이 띠 끝의 ⋯ 버튼 하나로 들어가고,
/// 누르면 그 묶음이 팝오버로 뜬다. 탭 목록 버튼 자리는 끝까지 남는다. 탭
/// 줄이 이미 따르는 「줄이고 → 넘긴다」를 띠 전체에 같은 법으로」.
///
/// ⛔The group stood in the strip's row at its full width whatever the
/// window was, so under 770px — an iPad mini held upright is 744 — the tabs'
/// place fell below what one tab asks and the strip ran off its end
/// (measured 2026-10-01: 10px over at 760, 70 at 700, 46 + 34 at 640).
///
/// So the tabs give way first, as they always have (their own law: names
/// shorten, then tabs leave for the list button, which keeps its place);
/// with the tabs down to that place the two bars narrow, each as far as its
/// own writing allows ([FieldSlider.narrowestIn]); and past that the group
/// is one button.
///
/// And past THAT — a window too narrow for the button beside the list's
/// place, 320 (an iPad's third) — the group is all of it, smaller
/// ([KeptTailRow]): the list button's place is the one kept to the end, in
/// the answer's own words — narrower there, down to a button's own width
/// (the-brush-bar-on-the-top-strip-shrinks-to-nothing-on-a-narrow-window-Q1,
/// 유저 2027-01-01 「a로하고」; ↩️it kept a whole tab's, and under 300 the
/// brush's button was left no width at all), and past that the two smaller
/// together. ↩️The tabs were left less than that place, and
/// their row ran 15px over (measured 2026-10-15).
///
/// 🔬Measured 2026-10-07 in the app's faces at 1×, one project open: the
/// bars stand at 140 down to a 770 window and narrow from there; the group
/// is the button under 740 in English and in Japanese, under 727 in Korean,
/// under 750 in French. An iPad mini held upright (744) leaves the two bars
/// 254 between them, so it keeps its bars in the first three. ⚠️Measured
/// before each bar took its pencil (tool-settings-panel-tidy, 유저
/// 2026-10-10: 막대에도 연필을 「달도록」): each stands 21 wider since, so
/// these windows lie that much further out — not measured again.
///
/// Each bar goes to its OWN narrowest for that reason, not only because the
/// answer's words are each bar's: held to one width — the wider writing's,
/// English 「Size … 2000.0 px」 at 127.6 — the pair would ask for 255.2 of
/// those 254.
class _TabsAndBrushGroup extends StatefulWidget {
  const _TabsAndBrushGroup({
    required this.tabs,
    required this.brushTool,
    required this.bar,
    required this.battery,
    required this.corner,
  });

  /// The tabs, their row under the key it is handed — its width is where the
  /// strip's empty part starts.
  final Widget Function(Key rowKey) tabs;
  final ValueNotifier<BrushToolState>? brushTool;
  final BrushBar bar;
  final ValueListenable<BatteryReading>? battery;

  /// What the right strip's pills keep of the strip's end past this, with
  /// the bar so far along it ([WorkspacePanelsMenuController.cornerKept]).
  final double Function(double? barAlong) corner;

  @override
  State<_TabsAndBrushGroup> createState() => _TabsAndBrushGroupState();
}

class _TabsAndBrushGroupState extends State<_TabsAndBrushGroup> {
  final GlobalKey _tabsRow = GlobalKey();

  @override
  void initState() {
    super.initState();
    widget.bar.overStrip = _placeAt;
  }

  @override
  void didUpdateWidget(_TabsAndBrushGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.bar, oldWidget.bar)) {
      _leave(oldWidget.bar);
      widget.bar.overStrip = _placeAt;
    }
  }

  @override
  void dispose() {
    _leave(widget.bar);
    super.dispose();
  }

  void _leave(BrushBar bar) {
    if (bar.overStrip == _placeAt) {
      bar.overStrip = null;
    }
  }

  RenderBox? get _box => switch (context.findRenderObject()) {
    final RenderBox box when box.hasSize => box,
    _ => null,
  };

  /// How much longer this is with the bar let go [along] the strip than it is
  /// now: a bar put at the strip's end sends the right strip's pills down out
  /// of the corner, and one taken from there lets them up into it.
  double _gainedWith(double along) =>
      widget.corner(widget.bar.alongStrip) - widget.corner(along);

  /// Where the strip's empty part starts, and how far a bar there may travel
  /// in it, off the strip's end — none, and the bar at the end over the tabs,
  /// where it is shorter than the bar.
  ({double from, double travel}) _blankIn(RenderBox strip) {
    final tabs = switch (_tabsRow.currentContext?.findRenderObject()) {
      final RenderBox row when row.hasSize => row.size.width,
      _ => 0.0,
    };
    final end =
        strip.size.width +
        _gainedWith(0) -
        (widget.battery == null
            ? 0
            : StripPill.gap + _BatteryGauge.widthIn(context)) -
        StripBrushGroup.fullWidth;
    return end > tabs
        ? (from: tabs, travel: end - tabs)
        : (from: math.max(0, end), travel: 0);
  }

  /// The place on the strip a hand at [global] means — null below the strip.
  BrushBarPlace? _placeAt(Offset global) {
    final strip = _box;
    if (strip == null || widget.brushTool == null) {
      return null;
    }
    final at = strip.globalToLocal(global);
    if (at.dy >= strip.size.height) {
      return null;
    }
    final blank = _blankIn(strip);
    return BrushBarPlace.strip(
      BrushBarPlace.alongAt(
        at.dx - StripBrushGroup.heldAt - blank.from,
        travel: blank.travel,
        snap: BrushBarPlace.stripEnd,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    // A bar about to stand at the strip's end is shown there, past this.
    clipBehavior: Clip.none,
    children: [
      SlicedListenableBuilder<(bool, double)>(
        listenable: widget.bar,
        slice: () => (widget.bar.onStrip, widget.bar.place.along),
        builder: (context, _) => _row(context),
      ),
      if (widget.brushTool case final tool?)
        SlicedListenableBuilder<BrushBarPlace?>(
          listenable: widget.bar,
          slice: () => widget.bar.carried,
          builder: (context, carried) => _landing(context, tool, carried),
        ),
    ],
  );

  /// The bar in hand where it lands on the strip ([BrushBar.carried]).
  Widget _landing(
    BuildContext context,
    ValueNotifier<BrushToolState> tool,
    BrushBarPlace? carried,
  ) {
    final strip = _box;
    if (carried == null || !carried.onStrip || strip == null) {
      return const SizedBox.shrink();
    }
    final blank = _blankIn(strip);
    return Positioned(
      left:
          blank.from +
          blank.travel * carried.along +
          (_gainedWith(carried.along) - _gainedWith(0)),
      top: 0,
      bottom: 0,
      child: Center(
        child: BrushBarLanding(
          child: StripBrushGroup(
            bar: widget.bar,
            brushTool: tool,
            bars: BrushValueBars.full,
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context) {
    final tabs = widget.tabs(_tabsRow);
    final bar = widget.bar;
    // 🗣️I-103-Q1 (유저 2026-10-16): the battery stands after the brush's
    // group, at the very end, and is KEPT with it as the list button's place
    // is — the group gives way to its button that much sooner (the cost the
    // answer named), and a strip too narrow for even that shows both,
    // smaller.
    final gauge = switch (widget.battery) {
      final battery? => _BatteryGauge(
        battery: battery,
        width: _BatteryGauge.widthIn(context),
      ),
      null => null,
    };
    final tool = bar.onStrip ? widget.brushTool : null;
    if (tool == null) {
      return gauge == null
          ? tabs
          : KeptTailRow(
              headKeeps: _ProjectTabRow.leastWidth,
              headFloor: _ProjectTabRow.listWidth,
              head: tabs,
              tail: gauge,
            );
    }
    final narrowest = BrushValueBars.narrowestIn(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        // What the group may take once the tabs hold only their list
        // button's place and the battery stands.
        final room =
            constraints.maxWidth -
            _ProjectTabRow.leastWidth -
            (gauge == null ? 0 : StripPill.gap + gauge.width);
        final bars = BrushValueBars.widthsIn(
          room - StripBrushGroup.fixedWidth,
          narrowest,
        );
        return _withTheGroup(
          tabs,
          StripBrushGroup(bar: bar, brushTool: tool, bars: bars),
          gauge,
          // Nothing is left empty to stand off the end in: the group and the
          // gauge give way as one.
          room < StripBrushGroup.buttonWidth
              ? BrushBarPlace.stripEnd
              : bar.place.along,
        );
      },
    );
  }

  /// Off the strip's end the group stands by itself between the tabs and the
  /// gauge; at the end the two are one, and give way as one.
  static Widget _withTheGroup(
    Widget tabs,
    Widget group,
    Widget? gauge,
    double along,
  ) {
    if (gauge == null) {
      return _held(tabs, group, along);
    }
    final gap = SizedBox(width: StripPill.gap);
    return along < BrushBarPlace.stripEnd
        ? Row(
            children: [
              Expanded(child: _held(tabs, group, along)),
              gap,
              gauge,
            ],
          )
        : _held(
            tabs,
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [group, gap, gauge],
            ),
            along,
          );
  }

  static Widget _held(Widget tabs, Widget tail, double along) => KeptTailRow(
    headKeeps: _ProjectTabRow.leastWidth,
    headFloor: _ProjectTabRow.listWidth,
    head: tabs,
    tail: tail,
    tailAlong: along,
  );
}

/// The device's battery at the strip's very end (I-103-Q1): an icon that
/// fills with the charge — the bolt while on power — and the percent.
///
/// In a pill, as all that stands on a strip is: with no ground under the
/// strips (`StripGround`) the canvas is what it would lie on. ↩️It alone
/// stood bare, and read at 1.6~2.9 to 1 on it.
///
/// ONE width whatever it says ([widthIn]), so a charge that loses a digit
/// moves nothing beside it.
class _BatteryGauge extends StatelessWidget {
  const _BatteryGauge({required this.battery, required this.width});

  final ValueListenable<BatteryReading> battery;
  final double width;

  static const double _iconSize = 16;
  static const double _iconGap = 2;

  /// The charge as the icons draw it: none to six bars, then full.
  static const List<IconData> _levels = [
    Icons.battery_0_bar,
    Icons.battery_1_bar,
    Icons.battery_2_bar,
    Icons.battery_3_bar,
    Icons.battery_4_bar,
    Icons.battery_5_bar,
    Icons.battery_6_bar,
    Icons.battery_full,
  ];

  /// The size the project tabs write their names in.
  static TextStyle _styleIn(BuildContext context) =>
      DefaultTextStyle.of(context).style.merge(const TextStyle(fontSize: 12));

  /// The pill round the icon and the widest percent the gauge can write —
  /// measured, as the bars' floors are, so another face or OS text size still
  /// fits.
  static double widthIn(BuildContext context) =>
      (StripPill.pad + StripPill.rowEnd) * 2 +
      _iconSize +
      _iconGap +
      TextMeasure(context, _styleIn(context)).widest([
        '100%',
        ...everyDigitIn((digit) => '$digit$digit%'),
      ]).ceilToDouble();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return SizedBox(
      key: const ValueKey<String>('top-strip-battery'),
      width: width,
      child: StripPill(
        debugLabel: 'strip:battery',
        child: ValueListenableBuilder<BatteryReading>(
          valueListenable: battery,
          builder: (context, reading, _) => SizedBox(
            height: AppShapes.controlLarge,
            child: Row(
              children: [
                const SizedBox(width: StripPill.rowEnd),
                Icon(
                  reading.charging
                      ? Icons.battery_charging_full
                      : _levels[(reading.percent * (_levels.length - 1) / 100)
                            .round()],
                  size: _iconSize,
                  color: color,
                ),
                const SizedBox(width: _iconGap),
                Text(
                  '${reading.percent}%',
                  maxLines: 1,
                  style: _styleIn(context).copyWith(color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What a project tab says: the saved file's name without its extension,
/// the name a project not saved yet came with from the file it was read
/// out of (a .tvpp, a .clip — 유저 10-09: 「애초에 프로젝트이름=파일이름
/// 아닌가? 애니셀이든 뭐든」), or 「Untitled n」 for a new one — the one
/// label the tab row and its overflow list both show.
///
/// ↩️The strip's middle used to be BLANK before the first save: 「a
/// standing "Untitled" would be a label that never becomes anything; the
/// empty middle is where the project switcher goes when more than one can
/// be open」 (472c99d0b — this code's own reasoning, not a ruling). The
/// switcher came (I-7), and a blank tab is one nobody can tell from the
/// next; 「Untitled n」 does become something — the file's name, at the
/// first save.
///
/// ⛔[projectDisplayName] is the sentence the recent list asks too (F-146).
String projectTabLabel(OpenProjects projects, EditorSessionManager session) {
  final path = session.projectFile.path;
  if (path != null) {
    return projectDisplayName(path);
  }
  final untitled = projects.untitledNumberOf(session);
  if (untitled == null) {
    return session.repository.requireProject().name;
  }
  return untitledProjectName(untitled);
}

/// The open projects, one tab each — the strip's middle (I-7).
///
/// 🗣️유저 2026-09-26: 「상단띠에 프로젝트 리스트있고 닫기버튼있고」, and
/// 「닫기버튼은 프로젝트 탭에 닫기버튼있으니 필요없을거같다」 — a tab is how a
/// project is both shown and closed. Its ✕ is always there, not on hover:
/// a control that appears under the pointer is UI this app does not make.
///
/// 🗣️F-750 ④ (유저 2026-12-24): 「프로젝트 탭은 탭처럼」 — the tabs lie in one
/// pill, and the shown one is a pill within it ([StripGround.pillShown]), its
/// name in the ink the other names stand back from.
/// ⛔Selection is COLOUR only: the drawing wrote the shown name bolder too,
/// and a name that bolds moves its tab's end. The tabs share the row and shrink with it, their names cut
/// short; what cannot fit at [_minTabWidth] waits in a list at the row's
/// end, in a tab's place — the panel strips' law for a row too full
/// (「넘치면 오버플로로 넘긴다」), and with it their other half: the tabs
/// shown never depend on which one is selected (tabs jumping under the
/// pointer when you pick one), so a selected tab in the list is spoken for
/// by the list's button instead.
class _ProjectTabRow extends StatelessWidget {
  const _ProjectTabRow({
    required this.rowKey,
    required this.projects,
    required this.onClose,
  });

  /// The row of tabs' own — as wide as they are.
  final Key rowKey;

  final OpenProjects projects;
  final ValueChanged<EditorSessionManager> onClose;

  static const double _minTabWidth = projectTabMinWidth;
  static const double _maxTabWidth = projectTabMaxWidth;

  /// The least the row keeps: one tab's place, in its pill.
  static const double leastWidth = _minTabWidth + StripPill.pad * 2;

  /// The row as its list's button alone, as wide as any button of the strip.
  static const double listWidth = StripPill.thickness;

  @override
  Widget build(BuildContext context) {
    final sessions = projects.sessions;
    final active = projects.active;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - StripPill.pad * 2;
        var room = sessions.length;
        if (room * _minTabWidth > width) {
          // The list's button takes one tab's place.
          room = (width / _minTabWidth).floor() - 1;
          room = room < 0 ? 0 : room;
        }
        final shown = sessions.take(room).toList();
        final hidden = sessions.skip(room).toList();
        final list = SizedBox(
          width: _minTabWidth,
          child: _ProjectTabOverflow(
            projects: projects,
            hidden: hidden,
            onClose: onClose,
          ),
        );
        return Align(
          alignment: Alignment.centerLeft,
          widthFactor: 1,
          child: StripPill(
            key: rowKey,
            debugLabel: 'strip:projects',
            child: SizedBox(
              height: AppShapes.controlLarge,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final session in shown)
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: _maxTabWidth,
                        ),
                        child: _ProjectTab(
                          index: sessions.indexOf(session),
                          label: projectTabLabel(projects, session),
                          selected: identical(session, active),
                          onSelected: () => projects.activate(session),
                          onClose: () => onClose(session),
                        ),
                      ),
                    ),
                  // By itself it is as narrow as the row is left.
                  if (hidden.isNotEmpty)
                    if (shown.isEmpty) Flexible(child: list) else list,
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// One project's tab: its name, and its ✕.
class _ProjectTab extends StatelessWidget {
  const _ProjectTab({
    required this.index,
    required this.label,
    required this.selected,
    required this.onSelected,
    required this.onClose,
  });

  final int index;
  final String label;
  final bool selected;
  final VoidCallback onSelected;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final shape = AppShapes.container(AppShapes.controlLarge / 2);
    // 🚨A PLATE ON THE STRIP'S SHEET: its hover is laid there, under it,
    // and the strip keeps its image (card an-ink-well-repaints-its-
    // material-for-a-hover-it-lays-no-ink-for, 2026-11-23). ↩️A `Material`
    // and an `InkWell`, whose highlight had the Material paint again — the
    // strip's image taken again at every tab the pointer crossed.
    //
    // The shown tab is the same plate FILLED, its fill laid on the sheet
    // and its ✕'s hover over it there (🗣️a-hover-in-a-capsule-or-a-dock-
    // takes-the-regions-image-again-Q3, 유저 2026-11-26: 「채움까지 불빛
    // 층에」) — and pressing it does nothing, so it takes no press at all.
    // ↩️Its fill was a ground of its own over the sheet, its ✕ lit in place
    // on it (`LiveSheet.inPlace`).
    return RailPlateButton(
      key: ValueKey<String>('project-tab-$index'),
      name: 'project-tab-$index',
      tooltip: label,
      onPressed: selected ? null : onSelected,
      shape: shape,
      fill: selected ? StripGround.worn.pillShown : null,
      child: Padding(
        padding: const EdgeInsets.only(left: 18, right: 12),
        child: _nameAndClose(colorScheme),
      ),
    );
  }

  /// The project's name, and the ✕ that closes it.
  Widget _nameAndClose(ColorScheme colorScheme) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Flexible(
        child: EllipsisText(
          label,
          // The key the strip's name has always worn, on the name of the
          // project on screen.
          key: selected
              ? const ValueKey<String>('top-strip-project-name')
              : null,
          maxLines: 1,
          style: TextStyle(
            fontSize: 12,
            color: selected
                ? colorScheme.onSurface
                : colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      const SizedBox(width: 2),
      // The window's own ✕ — the same button, the same size.
      AppIconButton(
        keyValue: 'project-tab-close-$index',
        tooltip: AppText.strings.commonClose,
        size: AppIconButtonSize.micro,
        icon: const Icon(Icons.close),
        onPressed: onClose,
      ),
    ],
  );
}

/// The tabs that did not fit, in a list — and, while the project on screen
/// is one of them, its name, since no tab is lit anywhere else.
///
/// Each row has its tab's ✕: on an upright phone two projects leave no tab
/// at all, and the ✕ is the one way a project closes. ↩️The rows were names
/// alone, and there neither closed.
class _ProjectTabOverflow extends StatelessWidget {
  const _ProjectTabOverflow({
    required this.projects,
    required this.hidden,
    required this.onClose,
  });

  final OpenProjects projects;
  final List<EditorSessionManager> hidden;
  final ValueChanged<EditorSessionManager> onClose;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final sessions = projects.sessions;
    final active = projects.active;
    final activeHidden = hidden.any((session) => identical(session, active));
    return PanelFlyoutTrigger(
      key: const ValueKey<String>('project-tab-overflow'),
      tooltip: '+${hidden.length}',
      padding: EdgeInsets.zero,
      // ⛔NOT a check: the open one accents, as a tab does.
      entriesBuilder: () => [
        for (final session in hidden)
          if (sessions.indexOf(session) case final index)
            PanelFlyoutItem(
              keyValue: 'project-tab-overflow-$index',
              label: projectTabLabel(projects, session),
              selected: identical(session, active),
              onSelected: () => projects.activate(session),
              actions: [
                PanelFlyoutRowAction(
                  keyValue: 'project-tab-close-$index',
                  icon: Icons.close,
                  tooltip: AppText.strings.commonClose,
                  onPressed: () => onClose(session),
                ),
              ],
            ),
      ],
      child: Center(
        child: EllipsisText(
          activeHidden
              ? projectTabLabel(projects, active)
              : '+${hidden.length}',
          key: activeHidden
              ? const ValueKey<String>('top-strip-project-name')
              : null,
          maxLines: 1,
          style: TextStyle(
            fontSize: 12,
            color: activeHidden
                ? colorScheme.primary
                : colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// A strip button that opens a popover — the same square the tool rail
/// wears, because the strip IS the rail turned sideways (유저 확정: 상단
/// 띠는 사이드 띠와 같은 디자인).
/// The FLOOR switch (유저 확정): which panel the whole app is lying on.
///
/// Not a panel-visibility toggle — the canvas and the media viewer are both
/// full-page surfaces you look AT, and only one of them can be the bottom
/// layer, so this reads as a two-position switch rather than as two things
/// you can open. Its label and icon come from each panel's own tab
/// definition, so there is no second place for them to drift.
class _FloorSwitch extends StatelessWidget {
  const _FloorSwitch({required this.panelsMenu});

  final WorkspacePanelsMenuController panelsMenu;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: panelsMenu,
      builder: (context, _) {
        final tabs = panelsMenu.floorTabs;
        if (tabs.isEmpty) {
          // The workspace has not attached yet (first frame, or a test that
          // mounts the strip alone).
          return const SizedBox.shrink();
        }
        final active = panelsMenu.floorTabId;
        return Padding(
          padding: EdgeInsets.only(left: StripPill.gap),
          child: StripPill(
            debugLabel: 'strip:floor',
            // 🗣️I-147 (유저 2026-10-30): 「상단띠에서 배경에 붙은
            // 고정패널이랑 변동이랑 구분하기위해 사이에 세로선추가」, and
            // F-775 — the floor's own two, which nothing moves, and past the
            // rule the buttons whose panels lie on it. ↩️They stood in a pill
            // of their own (F-750).
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                StripPillButtons(
                  children: [
                    for (final tab in tabs)
                      RailButton(
                        keyValue: 'top-strip-floor-${tab.tabId}',
                        tooltip: tab.label,
                        icon: Icon(tab.icon),
                        selected: tab.tabId == active,
                        onPressed: () => panelsMenu.selectFloorTab(tab.tabId),
                      ),
                  ],
                ),
                panelsMenu.floorGroups(context),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StripPopoverButton extends StatelessWidget {
  const _StripPopoverButton({
    required this.keyValue,
    required this.tooltip,
    required this.icon,
    required this.entriesBuilder,
  });

  final String keyValue;
  final String tooltip;
  final IconData icon;
  final List<PanelFlyoutEntry> Function() entriesBuilder;

  @override
  Widget build(BuildContext context) {
    return RailButton(
      keyValue: keyValue,
      tooltip: tooltip,
      icon: Icon(icon),
      selected: false,
      // This element wraps the button alone, so its box IS the anchor the
      // flyout measures.
      onPressed: () =>
          unawaited(showPanelFlyout(context, entries: entriesBuilder())),
    );
  }
}

/// PEN-12 #8: the shared Save As flow — the File menu and the
/// unsaved-autosave prompt land in the same picker + writer. SAVE-1: a
/// never-saved project's picker starts in the app's project home (앱
/// 문서 폴더); a saved one starts beside its current file.
// PICK-6: `useFolderPickerForProjects` and its platform tuple are GONE.
//
// They routed Apple and Android to a FOLDER grant because a grant covers
// exactly what was picked, and a project used to be a file PLUS a sibling
// `.assets/` folder PLUS an autosave sidecar — so granting the file alone
// granted the one item that could not be saved.
//
// The single-file save format removed both siblings, and with them the
// reason. Every platform now picks the project file itself, which also
// unblocks Google Drive: it declines folder mode outright but serves file
// mode fine.

/// Points the FILE picker at a project and answers what it grants: the
/// first file, its bookmark, and `placed: false` — nothing was written, so
/// whoever asked still has to write it.
///
/// The pick behind Reconnect — a recents row pointed at its project again.
/// What it answers for the file it is granted is what every project pick
/// answers ([projectPickOf]).
///
/// ↩️Open was its other caller until F-282 (2026-10-09): 「파일 열기」
/// takes every kind now, several at once, through the one door's pick
/// (`pickFilesToOpen`).
Future<ProjectPick?> pickProjectFile(
  BuildContext context, {
  required List<String> supportedExtensions,
  String? initialDirectory,
}) async {
  // A project opens from a document with no filesystem path through a
  // working copy (PICK-7, Drive on Android).
  final grant = await pickProjectGrantForUser(
    context,
    supportedExtensions: supportedExtensions,
    initialDirectory: initialDirectory,
  );
  return grant == null ? null : projectPickOf(grant);
}

/// Save As.
///
/// Windows and Linux (grants not scoped — [FolderPicker.grantsAreScoped]):
/// the system save dialog answers with a PATH — nothing is
/// created, nothing moves — and the save that follows writes it (temp
/// beside the destination + rename, atomic against whatever it replaces).
/// The dialog it used to share with the scoped platforms staged a 22-byte
/// placeholder in the system temp and moved it into place, which is how
/// Save As to any drive but C: failed outright (`File.rename` cannot cross
/// volumes) and how a Save As pointed at the LIVE project replaced it with
/// 22 bytes before the save could read its own cels.
///
/// Scoped platforms (iOS, macOS, Android): [stageArchive]
/// writes the whole live session into the system temp and the export
/// picker MOVES that file to wherever the user points it, reporting where
/// it landed. The picker moves its source over whatever it is pointed at,
/// so a decoy placeholder made "replace an existing project" destroy that
/// project the moment the picker confirmed, and a 22-byte placeholder
/// stranded an unopenable husk whenever the provider refused the in-place
/// save meant to fill it (실측 iPhone+Drive, 08-26). What the picker
/// places is a COMPLETE, CURRENT project — which is why the caller adopts
/// it rather than writing over it (`placed: true`).
///
/// macOS has a save window that answers with a path, and Save As still
/// does not ask through it: a project goes on being saved where it lands,
/// and that needs the bookmark its runner mints with the pick
/// ([FolderPicker.aSaveWindowAnswersAPath]).
///
/// On a scoped platform a destination with no filesystem path (PICK-7,
/// Drive on Android) is answered with its WORKING COPY — what the picker
/// poured in, kept for the saves that follow ([placeStagedFileForUser]).
/// A caller that does not go on saving there lets it go
/// ([ProviderDocuments.letGo]).
///
/// [stageArchive] answers whether it wrote: false where the person called
/// the save off, and no picker opens.
@visibleForTesting
Future<ProjectPick?> pickProjectSaveTarget(
  BuildContext context,
  String suggestedName,
  String initialDirectory, {
  required Future<bool> Function(String stagingPath) stageArchive,
}) async {
  var name = suggestedName;
  if (!name.toLowerCase().endsWith(anicelProjectSuffix)) {
    name = '$name$anicelProjectSuffix';
  }
  if (!FolderPicker.grantsAreScoped) {
    return _pickDesktopSaveTarget(context, name, initialDirectory);
  }
  return _pickScopedSaveTarget(context, name, stageArchive);
}

Future<ProjectPick?> _pickDesktopSaveTarget(
  BuildContext context,
  String name,
  String initialDirectory,
) async {
  // [name] carries the suffix, and the save window's door answers for it:
  // Windows shows the filter and never appends the extension, and the
  // suffixed name is asked the replace question the window asked of the
  // bare one (F-14 — [pickSaveFileForUser]).
  final grant = await pickSaveFileForUser(
    context,
    suggestedName: name,
    initialDirectory: initialDirectory,
    acceptedTypeGroups: const [FileTypeGroups.anicelProject],
  );
  final picked = grant?.path;
  return picked == null
      ? null
      : (path: picked, folderBookmark: grant!.bookmark, placed: false);
}

Future<ProjectPick?> _pickScopedSaveTarget(
  BuildContext context,
  String name,
  Future<bool> Function(String stagingPath) stageArchive,
) async {
  final grant = await placeStagedFileForUser(
    context,
    suggestedName: name,
    keepsSavingThere: true,
    write: (stagingPath) async {
      try {
        // WRITTEN, whole, from the live session — never copied from the
        // file being left behind. It used to be a 22-byte empty-zip
        // placeholder, on the theory that the save landing after the move
        // would fill it; a provider that refuses in-place writes (실측
        // iPhone+Drive, 08-26) turned that theory into an unopenable husk
        // sitting exactly where the user meant to put their work.
        //
        // 🚨And copying the LIVE ARCHIVE — the shape in between — was only
        // ever correct because that same second write followed it: the
        // archive on disk is the last SAVED state, so a Save As from a
        // dirty session staged a file that was already out of date. The
        // second write is gone now (the caller adopts what the picker
        // placed), so what is placed has to be the current state, and only
        // a fresh write is that.
        return await stageArchive(stagingPath);
      } on Object catch (error) {
        // A staging failure used to return null silently — the Save As
        // button read as dead, and on the exit path it silently cancelled
        // the close.
        if (context.mounted) {
          showFileError(context, error);
        }
        return false;
      }
    },
  );
  final placed = grant?.path;
  if (placed == null) {
    return null;
  }
  // The placed path is accepted AS-IS. The old flow chased a missing
  // `.anicel` suffix by deleting the placed file and claiming the suffixed
  // sibling — but the security scope and the bookmark cover exactly the
  // item the picker placed, so the "corrected" path was one the sandbox
  // refused and the bookmark named a file that no longer existed. A
  // bare-named project is reachable (recents, and the OS keeps the
  // extension in its own UI); an unsaveable one is not.
  // `placed: true` — the archive the picker MOVED is the one this session
  // just serialized, so the caller adopts it instead of writing it again.
  return (path: placed, folderBookmark: grant!.bookmark, placed: true);
}

/// What a dirty session's user chose at the gate.
enum UnsavedWorkChoice { save, discard, cancel }

/// The one question both doors ask before a dirty session is torn down.
///
/// The window's close button had this gate; Open and the Recents rows —
/// which close the current project just as surely — did not, so one tap
/// on a recent row silently discarded every live edit. One window, one
/// set of keys (the `system-exit-*` names the exit tests already pin),
/// so the matrix cell cannot re-open by one door forgetting.
///
/// Returns whether the tear-down may proceed: the save landed, or the
/// user discarded. False calls the whole thing off.
///
/// ⚠️**What「discard」can still throw away depends on the autosave
/// switch**, and this gate does not decide that. With autosave ON a tick
/// has been saving the project file, so discarding drops only the work
/// since the last tick; with it OFF, 「저장 안 하고 닫기 = 버리기」 is
/// literal. 유저 2026-09-07 chose that trade explicitly — 「그게 싫으면
/// 자동저장 off하면된다」 — see [AppSaveSettings.periodicSnapshotMinutes].
///
/// ⚠️It is no longer only a DIRTY session that gets asked — see the first
/// statement.
Future<bool> ensureUnsavedWorkSettled(
  BuildContext context,
  EditorSessionManager session,
) async {
  // 🚨★★★**THE QUESTION IS 「WILL THE WORK SURVIVE THIS TEAR-DOWN」, NOT
  // 「ARE THERE UNSAVED EDITS」.**
  //
  // After a save a clean cel keeps only `{path, offset, length}` — the
  // `.anicel` IS the cold tier. So a session with NOTHING unsaved still
  // loses drawings when its file is gone: [OpenProjectFile] holds the file
  // open, and on POSIX that is precisely why the session kept working
  // after an `unlink` — and precisely why **closing the app is the moment
  // those bytes really go**. Asking only about the dirty flag let that
  // session walk out the door in silence.
  //
  // The disappearance already had a NOTICE (`_warnIfProjectFileVanished`,
  // said once when the user comes back from their file manager) and no
  // gate. One fact, two doors: the notice opens the window to restore the
  // file, this closes the one where it is thrown away.
  if (!session.projectFile.wouldLoseWork()) {
    return true;
  }
  final vanished = session.projectFile.hasVanished();
  final strings = AppText.strings;
  final choice = await showDialog<UnsavedWorkChoice>(
    context: context,
    builder: (context) => AppConfirmDialog(
      windowKey: const ValueKey<String>('system-exit-dialog'),
      title: strings.closeProjectTitle,
      titleIcon: Icons.logout_outlined,
      // A vanished file wins the wording even when there are unsaved
      // edits too: 「save your changes?」 describes a loss the buttons can
      // undo, and this one they mostly cannot. A failed copy
      // comes next: the work is somewhere, but only until the program
      // closes (유저 2026-09-23: 「이 실패본은 프로그램 닫으면 사라진다고
      // 안내」).
      message: vanished
          ? strings.closeProjectVanishedBody
          : session.projectFile.failedCopy != null
          ? strings.closeProjectFailedCopyBody
          : strings.closeProjectBody,
      // 🗣️F-752 (유저 2026-12-26): 「다른프로툴처럼 저장/저장안함/취소 로
      // 하고싶은데 … 다른이름으로저장이 사라짐. 이거는 애초에 필요없어보임」 —
      // three answers, in that order. ⛔Not the app's own, its yes last
      // ([AppConfirmDialog.actions]): this one is asked for as the others'.
      actions: [
        // 🗣️F-479-Q2 (유저 2026-10-27): 「닫기 창은 「저장」을 강조 버튼으로 —
        // Enter = 저장하고 닫기」 — the accent is on the answer that keeps the
        // work, so the window opens on it: a stray Enter saves once more and
        // loses nothing.
        AppWindowAction(
          label: strings.commonSave,
          actionKey: const ValueKey<String>('system-exit-save'),
          emphasis: AppWindowActionEmphasis.primary,
          onPressed: () => Navigator.of(context).pop(UnsavedWorkChoice.save),
        ),
        // ⛔Danger, not the window's yes: it throws the work away, as every
        // answer that does wears danger (`ConfirmChoice.emphasis`). Kept as
        // the accent since the two-button gate of 07-19, it would have been
        // the button this window opens on (F-479-Q1) — a stray Enter from
        // losing what the window exists to keep.
        AppWindowAction(
          label: strings.commonDontSave,
          actionKey: const ValueKey<String>('system-exit-dont-save'),
          emphasis: AppWindowActionEmphasis.danger,
          onPressed: () => Navigator.of(context).pop(UnsavedWorkChoice.discard),
        ),
        AppWindowAction(
          label: strings.commonCancel,
          actionKey: const ValueKey<String>('system-exit-cancel'),
          onPressed: () => Navigator.of(context).pop(UnsavedWorkChoice.cancel),
        ),
      ],
    ),
  );
  switch (choice) {
    case null || UnsavedWorkChoice.cancel:
      return false;
    case UnsavedWorkChoice.discard:
      // Recorded on the session, because the tear-down that follows runs
      // the same lifecycle callbacks any close does — without this the
      // autosave clock could come due on the way down and save the very
      // work the user just chose to throw away.
      session.projectFile.discardUnsavedWork();
      return true;
    case UnsavedWorkChoice.save:
      if (!context.mounted) {
        return false;
      }
      // The File menu's own Save does the work (one writer, one picker) —
      // asking where, for a project with no place. A save that fails or a
      // cancelled picker leaves the work as it was, so the tear-down is
      // called off.
      //
      // ⛔Asked as the gate asks, and not of the edits alone: a project with
      // none and its file gone answered 「nothing unsaved」 to a save that
      // had failed, and closed on the only copy of its drawings (12-26).
      await saveProject(context, session);
      return !session.projectFile.wouldLoseWork();
  }
}

/// 🔑 THE Save: back to the file this session is bound to, or Save As when
/// it has none yet.
///
/// 🗣️I-19 (유저 2026-09-12): 「컨트롤s로 저장 로직 연결 … 법 나뉘어진거
/// 있으면 겸사겸사 통일」. It was split: the File menu's Save and the exit
/// prompt's Save each asked 「is there a file yet?」 on their own. One answer
/// now, and Ctrl+S asks it too.
Future<void> saveProject(
  BuildContext context,
  EditorSessionManager session,
) async {
  final path = session.projectFile.placeToSave;
  if (path == null) {
    await promptSaveProjectAs(context, session);
    return;
  }
  await saveProjectShowingProgress(context, session, path);
}

/// 🔑 THE ONE WAY a manual save runs: behind a window that shows it
/// happening and then says it landed.
///
/// Every button the user can press to save goes through here — Save, Save
/// As, and the save inside the exit prompt. Wrapping them one at a time is
/// how "the button I use does not show anything" comes back.
///
/// Returns whether the file was written. The exit flow needs that answer:
/// a save that failed must call the close off rather than take the project
/// down with it. Failure is reported the way every other file error in this
/// strip is, once the window is out of the way.
///
/// A picture that would not read stops the save, and the person is asked of
/// it ([savedPastUnreadPictures]): cancelled there, nothing is written and
/// nothing more is said.
Future<bool> saveProjectShowingProgress(
  BuildContext context,
  EditorSessionManager session,
  String path,
) async {
  // 🗣️F-304 (유저 2026-10-06): 「…그게아니라 저장준비중 이라는 창을 띄우는게
  // 좋을듯」. Until the save names its first stretch, it is gathering what
  // it writes — on this isolate — and the window's changing line says so;
  // from then on each stretch names itself (🗣️F-494, 유저 2026-10-28:
  // 「저장중 말고 … 하고있는 과정을 보여주는식으로」), the cels made ready
  // and the project's entry too (🗣️F-680, 유저 2026-12-09: 「준비중이
  // 오래걸리는데 이 항목 뭔지?」). ↩️The first count handed the line back to
  // the running label; every count comes inside a named stretch now.
  final line = _SaveLine(AppText.strings.savePrepareRunning);
  try {
    final saved = await savedPastUnreadPictures<void>(
      context,
      session,
      (onLeftOut) => runWithAppProgress<void>(
        context: context,
        title: AppText.strings.commonSave,
        titleIcon: Icons.save_outlined,
        runningLabel: AppText.strings.saveProgressRunning,
        windowKey: const ValueKey<String>('save-progress-dialog'),
        runningStatus: line,
        task: (report) =>
            session.projectDoor.saveProjectToFile(
              path,
              asked: SaveAsked.byAPerson,
              onLeftOut: onLeftOut,
              onProgress: report,
              onStretch: line.say,
            ),
      ),
    );
    if (saved == null) {
      return false;
    }
    if (context.mounted) {
      tellWhatTheSaveCouldNotCarry(context, session, leftOut: saved.leftOut);
    }
    return true;
  } on SaveFailure catch (failure) {
    if (context.mounted) {
      unawaited(showSaveFailure(context, session, failure));
    }
    return false;
  } on Object catch (error) {
    if (context.mounted) {
      showFileError(context, error);
    }
    return false;
  } finally {
    line.dispose();
  }
}

/// 🚨[save] — a person's, into the project's file or a copy of it — past
/// each picture of [session] that would not read, as the person answers of
/// it: read again, or left out with every other that would not
/// ([UnreadCelsOfARun], the export's own). [save] is made again each time —
/// handed the ear for what it goes without once the person said to.
///
/// Answers what [save] did with the pictures left out — or null where the
/// person cancelled: nothing was written.
///
/// 🗣️a-cel-pasted-into-another-project-loses-its-picture-once-its-source-
/// closes-Q1 a (유저 2026-12-23): 「창으로 묻는다(내보내기와 같은 창)」.
Future<({T saved, Set<BrushFrameKey> leftOut})?> savedPastUnreadPictures<T>(
  BuildContext context,
  EditorSessionManager session,
  Future<T> Function(CelLeftOut? onLeftOut) save,
) async {
  final unread = session.unreadPictures;
  final run = UnreadCelsOfARun(ways: waysToSavePastAnUnreadCel);
  try {
    final saved = await run.savePast(
      save,
      ask: (miss, ways) async {
        if (context.mounted) {
          await askOfAnUnreadCel(
            context,
            what: [...unread.namesOf([miss.cel]).values],
            why: unreadCelWhyWords([miss]),
            ways: ways,
          );
        }
      },
      readAgain: unread.readAgain,
    );
    return (saved: saved, leftOut: run.leftOut);
  } on CelUnreadableNow {
    return null;
  }
}

/// The running line of a save's window: [gathering] until the save names
/// a stretch, and the stretch under way from then on ([SaveStretch]).
class _SaveLine extends ValueNotifier<String> {
  _SaveLine(super.gathering);

  /// The save is in [stretch] now.
  void say(SaveStretch stretch) => value = AppText.strings.saveStep(stretch);
}

/// 🚨★★★**A SAVE ITS FILE REFUSED SAYS SO THEN — WHY, AND WHERE THE WORK
/// IS.**
///
/// 🗣️유저 2026-09-23 (whole-write-temp-beside-the-file): 「저장에 실패하여
/// 앱컨테이너에 있다는걸 그 상황에 알려주기 … 왜 실패했는지(파일을
/// 잡고있어서)같은것들 정확하게 알기쉽게 명시」, and 「이 실패본은 프로그램
/// 닫으면 사라진다고 안내」. The notice used to be the exception's own text.
///
/// From both ends a save can fail at: a person's ([saveProjectShowingProgress])
/// and the clock's (the shell hears the autosave's failure). The backup the
/// notice offers is there whenever there is a failed copy to back up —
/// and greyed out, not missing, when even that could not be written.
///
/// 🗣️The 詳細 write the real paths whole, the user's home and all — the
/// failed copy's path and any the error names; the user reads them to judge
/// (유저 2026-12-16, card
/// the-failed-copy-picker-and-file-errors-show-the-users-folder: 「사용자가
/// 보고 판단하는 그런 창들은 투명하게 경로 보여야되」). ↩️They wrote the
/// home `~` (the-save-failure-details-show-the-users-folder-Q1, 유저
/// 2026-12-15: 「~ 로 접기」) — the fold is the debug window's alone now
/// (`homeFolded`). The backup took, and takes, the real one.
Future<void> showSaveFailure(
  BuildContext context,
  EditorSessionManager session,
  SaveFailure failure,
) {
  final strings = AppText.strings;
  final copy = failure.failedCopy;
  return showDialog<void>(
    context: context,
    builder: (dialogContext) => AppConfirmDialog(
      windowKey: const ValueKey<String>('save-failure-notice'),
      title: strings.saveFailedTitle,
      titleIcon: Icons.error_outline,
      message: saveFailureMessage(failure),
      details: [
        NoticeDetails([
          if (copy != null) strings.saveFailedCopyLine(copy),
          strings.saveFailedErrorLine('${failure.error}'),
        ], heading: strings.saveFailedDetailsHeading),
      ],
      actions: [
        AppWindowAction(
          label: editorActionLabel(EditorActionIds.fileBackUpFailedCopy),
          actionKey: const ValueKey<String>('save-failure-back-up'),
          onPressed: copy == null
              ? null
              : () {
                  Navigator.of(dialogContext).pop();
                  unawaited(backUpFailedCopy(context, session, copy: copy));
                },
        ),
        AppWindowAction(
          label: strings.commonClose,
          actionKey: const ValueKey<String>('save-failure-close'),
          emphasis: AppWindowActionEmphasis.primary,
          onPressed: () => Navigator.of(dialogContext).pop(),
        ),
      ],
    ),
  );
}

/// What a person is told about [failure]: why the file refused, where the
/// work is now — and that it goes when the program does — and how the file
/// gets it after all.
String saveFailureMessage(SaveFailure failure) {
  final strings = AppText.strings;
  final why = switch (failure.cause) {
    SaveFailureCause.fileInUse => strings.saveFailedFileInUse,
    SaveFailureCause.readOnly => strings.saveFailedReadOnly,
    SaveFailureCause.diskFull => strings.saveFailedDiskFull,
    SaveFailureCause.locationGone => strings.saveFailedLocationGone,
    SaveFailureCause.replaceRefused => strings.saveFailedReplaceRefused,
    SaveFailureCause.engineRead => strings.saveFailedEngineRead,
    SaveFailureCause.unknown => strings.saveFailedUnknown,
  };
  final where = failure.failedCopy != null
      ? strings.saveFailedCopyKept
      : failure.cause == SaveFailureCause.engineRead
      ? strings.saveFailedEngineReadNoCopy
      : strings.saveFailedNoCopy;
  return '$why\n\n$where\n\n${strings.saveFailedRetry}';
}

/// 「실패본 백업」: a failed copy, saved where the person chooses.
///
/// 🗣️유저 2026-09-23: 「유저가 그 파일 따로 뭐 복사해서 저장해놔서 나중에
/// 실패본에서 백업하기 … 해당파일 지정해서 백업할수있게」. [copy] names the
/// one to back up (the notice's); without it the one there is is taken, or
/// the person picks among several — a run that met refusals in more than
/// one project keeps each one's until it ends.
///
/// The destination is asked the way Save As asks it, on every platform —
/// the save dialog on the desktop, the export picker that places a staged
/// file where there is none — and the session does not move there: a
/// backup is a copy to keep, not where this project saves from now on.
Future<void> backUpFailedCopy(
  BuildContext context,
  EditorSessionManager session, {
  String? copy,
}) async {
  final chosen = await _failedCopyToBackUp(context, session, copy);
  if (chosen == null || !context.mounted) {
    return;
  }
  final strings = AppText.strings;
  // ⚠️The order Save As keeps (유저 2026-08-31): where a picker PLACES a
  // staged file, the window before it says it is getting ready — nothing is
  // backed up until the picker has put it somewhere. 🗣️↩️No window says
  // 「Backed up」 after it any more: no wait window says its work is over
  // (유저 11-05, bundle-red-paste-behind-the-wait-window-Q1 · Q2).
  //
  // Brought up to date first, it is a save like any other: a picture that
  // would not read is asked of, and one left out said once the backup is
  // where it goes. ↩️It threw there, and no backup was made at all while
  // one picture would not read (저장 12-24).
  var leftOut = const <BrushFrameKey>{};
  Future<bool> backUpTo(String destination, {required String running}) async {
    final backedUp = await savedPastUnreadPictures<void>(
      context,
      session,
      (onLeftOut) => runWithAppProgress<void>(
        context: context,
        title: strings.commonSave,
        titleIcon: Icons.backup_outlined,
        runningLabel: running,
        windowKey: const ValueKey<String>('failed-copy-backup-progress'),
        task: (report) => session.projectDoor.backUpFailedCopy(
          chosen.copyPath,
          destination,
          onLeftOut: onLeftOut,
        ),
      ),
    );
    leftOut = backedUp?.leftOut ?? const {};
    return backedUp != null;
  }

  try {
    final beside = folderOfPath(chosen.projectPath);
    final pick = await pickProjectSaveTarget(
      context,
      _backupNameFor(chosen),
      beside.isEmpty ? ensuredAppDocumentsDirectorySync() : beside,
      stageArchive: (stagingPath) =>
          backUpTo(stagingPath, running: strings.savePrepareRunning),
    );
    if (pick == null || !context.mounted) {
      return;
    }
    if (pick.placed) {
      // A backup is a copy to keep, not where the project saves from now
      // on: a working copy kept for a document it went into goes (PICK-7).
      ProviderDocuments.letGo(pick.path);
    } else {
      await backUpTo(pick.path, running: strings.failedCopyBackingUp);
    }
    if (leftOut.isNotEmpty && context.mounted) {
      tellWhatTheSaveCouldNotCarry(context, session, leftOut: leftOut);
    }
  } on Object catch (error) {
    if (context.mounted) {
      showFileError(context, error);
    }
  }
}

/// Which failed copy a backup is of: [copy] when the notice named one, the
/// one there is, or the person's pick among several.
Future<FailedSaveCopy?> _failedCopyToBackUp(
  BuildContext context,
  EditorSessionManager session,
  String? copy,
) async {
  final standing = session.failedSaveCopies.entries;
  if (copy != null) {
    return standing.where((entry) => entry.copyPath == copy).firstOrNull;
  }
  if (standing.length <= 1) {
    return standing.firstOrNull;
  }
  return _pickFailedCopy(context, standing);
}

/// A name for [copy]'s backup beside its project that is not the project
/// file itself — the file that refused the save, which a backup offered
/// under its own name would be written over.
String _backupNameFor(FailedSaveCopy copy) {
  final name = fileNameOfPath(copy.projectPath);
  final dot = name.lastIndexOf('.');
  final stem = dot <= 0 ? name : name.substring(0, dot);
  final at = copy.savedAt;
  return '$stem-${at.year}${_twoDigits(at.month)}${_twoDigits(at.day)}-'
      '${_twoDigits(at.hour)}${_twoDigits(at.minute)}$anicelProjectSuffix';
}

String _twoDigits(int value) => value.toString().padLeft(2, '0');

/// Which of several failed copies to back up — each answer names its
/// project and when it was written; the full paths are in the fold, the
/// real ones whole, as the save-failure notice's 詳細 write them — the user
/// reads them to judge (유저 2026-12-16, card
/// the-failed-copy-picker-and-file-errors-show-the-users-folder).
/// ↩️They wrote the user's home `~` (2026-12-15) — the fold is the debug
/// window's alone now (`homeFolded`). The copy picked is the real one.
Future<FailedSaveCopy?> _pickFailedCopy(
  BuildContext context,
  List<FailedSaveCopy> copies,
) {
  final strings = AppText.strings;
  String clock(DateTime at) =>
      '${_twoDigits(at.hour)}:${_twoDigits(at.minute)}';
  return showDialog<FailedSaveCopy>(
    context: context,
    builder: (dialogContext) => AppConfirmDialog(
      windowKey: const ValueKey<String>('failed-copy-pick'),
      title: strings.failedCopyPickTitle,
      titleIcon: Icons.backup_outlined,
      message: strings.failedCopyVanishOnClose,
      details: [
        NoticeDetails([
          for (final copy in copies)
            '${copy.projectPath} — ${clock(copy.savedAt)}',
        ], heading: strings.saveFailedDetailsHeading),
      ],
      actions: [
        AppWindowAction(
          label: strings.commonCancel,
          actionKey: const ValueKey<String>('failed-copy-pick-cancel'),
          onPressed: () => Navigator.of(dialogContext).pop(),
        ),
        for (final (index, copy) in copies.indexed)
          AppWindowAction(
            label:
                '${fileNameOfPath(copy.projectPath)} · ${clock(copy.savedAt)}',
            actionKey: ValueKey<String>('failed-copy-pick-$index'),
            onPressed: () => Navigator.of(dialogContext).pop(copy),
          ),
      ],
    ),
  );
}

/// 🚨★★★**A SAVE THAT WROTE FEWER CELS THAN IT HOLDS MUST SAY SO.**
///
/// 유저 2026-08-30, on an iPad: delete the project file in the Files
/// app while the project is open, draw, press Save. A save turns every
/// cel into a ref into that file and drops its cold blob, so once the
/// file is gone those cels' bytes are nowhere — the save now writes
/// everything it can still reach rather than coming apart, and this is
/// where the person is told what it could not carry.
///
/// And the pictures the save was made without ([leftOut]), theirs refused
/// and the person — or the clock — going on: unsaved still, so what is said
/// of them is another sentence.
///
/// ⛔Through [showAppNotice] because F-10 says every refusal does, and from
/// BOTH ends a save can finish at: [saveProjectShowingProgress] — the menu,
/// the shortcut, the unsaved-work prompt — and a Save As the picker PLACED,
/// which returns without passing through it (F-72, 2026-09-11: that end
/// never asked, so a copy one cel short said nothing).
void tellWhatTheSaveCouldNotCarry(
  BuildContext context,
  EditorSessionManager session, {
  required Set<BrushFrameKey> leftOut,
}) {
  final lost = session.projectDoor.celsLostToAMissingFile;
  if (lost.isEmpty && leftOut.isEmpty) {
    return;
  }
  final strings = AppText.strings;
  // Each by the file it went with, said as it was (CelKeptIn).
  final told = [
    for (final (file, sentence, heading) in [
      (
        CelKeptIn.projectFile,
        strings.saveCelsLostTemplate,
        strings.saveCelsLostHeading,
      ),
      (
        CelKeptIn.runsRoom,
        strings.saveCelsLostRoomTemplate,
        strings.saveCelsLostRoomHeading,
      ),
    ])
      if ([
            for (final MapEntry(:key, :value) in lost.entries)
              if (value == file) key,
          ]
          case final cels when cels.isNotEmpty)
        (cels: cels, sentence: sentence, heading: heading),
    if (leftOut.isNotEmpty)
      (
        cels: [...leftOut],
        sentence: strings.saveCelsUnreadTemplate,
        heading: strings.saveCelsLostHeading,
      ),
  ];
  unawaited(
    showAppNotice(
      context,
      title: strings.commonNotice,
      message: [
        for (final (:cels, :sentence, heading: _) in told)
          sentence.replaceAll('{count}', '${cels.length}'),
      ].join('\n\n'),
      // WHICH pictures, not only how many (C-save-percent, 유저 2026-09-11:
      // 「사라진 그림이 뭔지 이름 리스트로 표시하는게 필요해보임」) — in the
      // fold every notice has for what its sentence is about.
      details: [
        for (final (:cels, sentence: _, :heading) in told)
          NoticeDetails([
            ...celPlaceLines(
              session.repository.requireProject(),
              cels,
              framePlace: session.framePlaceLabel,
            ).values,
          ], heading: heading),
      ],
      windowKey: const ValueKey<String>('save-cels-lost-notice'),
    ),
  );
}

/// Writes the whole live session to [stagingPath] and answers what it wrote
/// — [ProjectFileDoor.writeArchiveCopy] in production — telling `report`
/// how far it is and `say` which [SaveStretch] it is in.
///
/// 🚨★★★**A SEAM BECAUSE THE WRITER CANNOT RUN UNDER A FAKE CLOCK**, not
/// because anyone wanted a choice about who writes the archive.
/// `AnicelFileService.save` goes through `Isolate.run` four times, and
/// `testWidgets` runs in a fake-async zone where awaiting a real isolate is
/// a HANG rather than a wait. Without this the ordering below — 「Ready」
/// before the picker and 「Saved」only after it — had no test that could
/// even reach it, which is how F-57 shipped with the wrong word for a day.
///
/// ⛔The picker is NOT a seam here, and that is deliberate: faking one
/// already has a home the platform code shares
/// ([FolderPicker.debugFileExporter] and friends). See the gravestone on
/// [EditorTopStrip].
typedef ProjectArchiveWriter =
    Future<StagedArchive> Function(
      String stagingPath,
      void Function(double) report,
      void Function(SaveStretch stretch) say,
      CelLeftOut? onLeftOut,
    );

Future<void> promptSaveProjectAs(
  BuildContext context,
  EditorSessionManager session, {
  ProjectArchiveWriter? writeArchive,
}) async {
  final suggested =
      '${sanitizeExportFileComponent(session.repository.requireProject().name)}'
      '$anicelProjectSuffix';
  final beside = folderOfPath(session.projectFile.placeToSave ?? '');
  // 🚨THE SYNC TWIN, like the open door's pick (`pickFilesToOpen`) — one file
  // asking one question one way. The async spelling stood here and it is
  // documented as unusable from a widget test: 「sync dart:io works under
  // the widget-test clock; async never completes there」. So the FIRST LINE
  // of the flow whose ordering F-57 is about could never be reached by a
  // test, whatever seam it was given.
  final initialDirectory = beside.isEmpty
      ? ensuredAppDocumentsDirectorySync()
      : beside;
  // What the staged archive holds, kept from the staging call to the
  // adoption below — the two are one decision ("this file is the project
  // now") split across the picker that sits between them.
  StagedArchive? staged;
  var leftOut = const <BrushFrameKey>{};
  final write =
      writeArchive ??
      (
        String path,
        void Function(double) report,
        void Function(SaveStretch stretch) say,
        CelLeftOut? onLeftOut,
      ) => session.projectDoor.writeArchiveCopy(
        path,
        asked: SaveAsked.byAPerson,
        onLeftOut: onLeftOut,
        onProgress: report,
        onStretch: say,
      );
  // 🪦ONE CALL, not two. An injected picker used to get its own branch
  // here, and that branch re-answered the suffix question the pick already
  // answers (F-14) — a second spelling of one law, kept alive by a seam
  // nothing supplied.
  final pick = await pickProjectSaveTarget(
    context,
    suggested,
    initialDirectory,
    // What a scoped platform stages: the whole live session, written on
    // the spot — behind the same progress window a save wears, because
    // a long-drawn session serializing whole is a save-sized wait and a
    // frozen screen before a picker reads as a hang.
    // 🚨★★★**THIS WINDOW SAYS IT IS GETTING READY, NOT THAT IT SAVES.**
    //
    // 유저 2026-08-31, on an iPad: 「로딩창뜨고 저장이 완료됬습니다 뜨고
    // 픽커 뜨는데, 그게아니라 로딩창뜨고, **준비가 완료됐습니다** 띄우고
    // … 픽커 완료되고 나서 로딩/저장완료 안내창 띄우는게 직관적」.
    //
    // They are right, and it was a lie: nothing has been saved when this
    // finishes. iOS has no save panel, so the archive is written into
    // the app container FIRST and the picker then places it — and if the
    // person cancels there, the file this window just announced as
    // 「saved」is deleted. Announcing the end of the WRITE as the end of
    // the SAVE told them a thing that could still be undone.
    // 🗣️↩️Neither 「Ready」 nor, once placed, 「Saved」 is said any more:
    // no wait window says its work is over (유저 11-05,
    // bundle-red-paste-behind-the-wait-window-Q1 · Q2). What stays is the
    // running label — getting ready, not saving.
    // Its line names each stretch of the write, as a save's does (F-494).
    stageArchive: (stagingPath) async {
      final line = _SaveLine('');
      try {
        final written = await savedPastUnreadPictures(
          context,
          session,
          (onLeftOut) => runWithAppProgress(
            context: context,
            title: AppText.strings.commonSave,
            titleIcon: Icons.save_outlined,
            runningLabel: AppText.strings.savePrepareRunning,
            windowKey: const ValueKey<String>('save-progress-dialog'),
            runningStatus: line,
            task: (report) =>
                write(stagingPath, report, line.say, onLeftOut),
          ),
        );
        staged = written?.saved;
        leftOut = written?.leftOut ?? const {};
        return written != null;
      } finally {
        line.dispose();
      }
    },
  );
  if (pick == null || !context.mounted) {
    return;
  }
  // F-14: the suffix is the PICK's answer now — it is the only place that
  // can also answer for the placeholder it left at the un-suffixed name.
  final path = pick.path;
  // ONE FILE, ONE WRITER (I-7): another tab's file is refused here, in
  // words, before a byte is written to it — the door refuses the same path
  // on its own ([ProjectFile.isOpenElsewhere]). ⚠️A platform whose picker
  // PLACES the archive has written it by now; refusing still keeps this
  // session from binding there, which is the second writer.
  if (session.projectFile.isOpenElsewhere(path)) {
    await showAppNotice(
      context,
      windowKey: const ValueKey<String>('file-open-in-another-tab-notice'),
      title: AppText.strings.commonNotice,
      message: AppText.strings.fileOpenInAnotherTab,
    );
    return;
  }
  final written = staged;
  if (pick.placed && written != null) {
    // 🚨NO SECOND WRITE. The picker MOVED the archive this session just
    // serialized, so the bytes at [path] are already current — the picker
    // is modal, nothing could have edited them in between. Writing them
    // again was a second full serialization AND the thing that failed:
    // a destination the picker moved a file INTO is not one the app may
    // write to afterwards, and Save As died with 「the location refused
    // both a direct write and a coordinated replace」 on a path it had
    // just successfully filled (실기 08-27, iPhone).
    session.projectDoor.adoptPlacedArchive(path, staged: written);
    recordRecentProject(
      RecentProject(path: path, folderBookmark: pick.folderBookmark),
    );
    tellWhatTheSaveCouldNotCarry(context, session, leftOut: leftOut);
    return;
  }
  if (await saveProjectShowingProgress(context, session, path)) {
    recordRecentProject(
      RecentProject(path: path, folderBookmark: pick.folderBookmark),
    );
  }
}

/// 「다른 이름으로 저장」's picture: [_pictureSaveAsWrites] as ONE [format]
/// file, where the person says — and the project stays the file it was. A
/// copy, never where it saves from now on.
Future<void> saveFrameAsImage(
  BuildContext context,
  EditorSessionManager session,
  ExportStillFormat format,
) async {
  final frame = frameUnderThePlayhead(session);
  if (frame == null) {
    return;
  }
  final writePicture = _pictureSaveAsWrites(
    session,
    frame,
    format,
    guideColorOf(context),
  );
  var leftOut = const <ImportWarning>[];
  // The export window's image, and named as it is: after the cut it is a
  // frame of (F-404 — 「이미지는 기본적으로 현재컷이 대상인거니 … 컷이름」).
  final name = unnamedExportName(
    session.repository.requireProject(),
    cut: frame.cut,
  );
  final strings = AppText.strings;
  // ⚠️The order Save As keeps (유저 2026-08-31): where the file is written
  // into the app for a picker to place, the write is getting ready, not
  // saving — and no window says it is over (유저 11-05,
  // bundle-red-paste-behind-the-wait-window-Q1 · Q2).
  final staged = writtenFileIsStagedFirst;
  try {
    final placed = await handWrittenFileToUser(
      context,
      suggestedName: '$name.${format.fileExtension}',
      write: (path) => runWithAppProgress<bool>(
        context: context,
        title: strings.commonSave,
        titleIcon: Icons.save_outlined,
        runningLabel: staged
            ? strings.savePrepareRunning
            : strings.saveProgressRunning,
        windowKey: const ValueKey<String>('save-progress-dialog'),
        task: (report) async {
          // ⛔No file is a failure, not a write: the throw takes the window
          // down, and the notice below says why.
          leftOut = await writePicture(path) ?? (throw const _NothingWritten());
          return true;
        },
      ),
    );
    // What a PSD could not hold of the rows, said once the file is where
    // the person put it, as the export window says it — a picture handed
    // over by no one (the picker backed out of) told of nothing.
    if (placed != null && context.mounted) {
      await showWhatTheFileLeftOut(context, leftOut);
    }
  } on Object catch (error) {
    if (context.mounted) {
      showFileError(context, error);
    }
  }
}

/// What [saveFrameAsImage] writes as [format] — [task], the frame under the
/// playhead, at the canvas's size — as a writer of it to a path.
///
/// 🗣️backlog-21 (유저 08-13): 「다른이름으로 저장으로 csp처럼 현재
/// 보이는대로 png나 jpg 이런식으로 저장하게하고싶어. 물론 캔버스영역으로
/// 클립하는건 당연」. What it takes is the image tab's picture at size =
/// canvas ([writeFrameImage], Q7's answer, 09-30): what the canvas shows
/// (F-547), the view's rotation and flip ignored, the pasteboard cut off.
/// ↩️Q7 said 「내보내기 「이미지」와 같은 깨끗한 한 장」, none of the editing
/// marks, until F-547 (유저 2026-11-03): 「카메라 경로가 출력안되있음」 ·
/// 「다른이름저장은 진짜 보이는대로 출력이니까 가이드던 어니언스킨이던 뭐던 화면
/// 보이는 그대로 캔버스사이즈로 크롭해서 출력하도록」. Its settings are that
/// tab's defaults, not the ones last used there: this is Save As, not the
/// export window — all but its ground. Whatever the
/// format, the picture stands on the project's PAPER as the canvas shows
/// it, its colour and its alpha; where the paper is absent or thin, a file
/// that keeps alpha (PNG) keeps nothing there and one that cannot (JPG)
/// shows white.
///
/// 🗣️F-371 (유저 10-16): 「그냥 저번처럼 RGBA 고정으로. 다만 RGB로직
/// 만든건 좋고 출력에서도 쓰니 그건 건들지않음. 설정만 RGBA로 할뿐」 ·
/// 「바탕 앱에서 설정한 캔버스 색 따라감. 캔버스색이 없으면 투명인거고
/// 그런식」 — the 캔버스 색 is the paper's swatch (`viewCanvasColor`) — and
/// the JPG with it, as the rule for every picture Save As writes: 「jpg도
/// 바탕 흰색고정말고 용지색으로 가자. 없음같은 투명한상황에서만 흰색으로
/// 하고. 앞으로 다른이름저장은 기본적으로 anicel형식아닌 이미지형식은 그걸
/// 기본으로」.
/// ↩️F-335 (유저 10-10) had made the PNG RGB on white, as the JPG was:
/// 「다른이름저장의 png, 형식 기본값 RGB의 배경흰색으로」.
///
/// The writer answers what the file left out of the rows — none but a
/// PSD's (F-716) — or null when it made no file.
Future<List<ImportWarning>?> Function(String path) _pictureSaveAsWrites(
  EditorSessionManager session,
  ExportFrameTask task,
  ExportStillFormat format,
  Color guideInk,
) {
  final spec = saveAsPictureSpec(format);
  final paper = session.projectSettings.projectBackground;
  return (path) async {
    final leftOut = <ImportWarning>[];
    final written = await writeFrameImage(
      session,
      task,
      spec,
      (
        directory: File(path).parent.path,
        name: fileNameOfPath(path),
        isCancelled: null,
        onProgress: null,
        onLeftOut: leftOut.addAll,
      ),
      guideInk: guideInk,
      paper: paper,
    );
    return written ? leftOut : null;
  };
}

/// What a picture save that made no file says: the image tab's own sentence
/// for the same outcome ([AppStrings.exNothingInFrame]).
class _NothingWritten implements Exception {
  const _NothingWritten();

  @override
  String toString() => AppText.strings.exNothingInFrame;
}
