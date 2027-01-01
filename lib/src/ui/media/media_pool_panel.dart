import '../widgets/app_tooltip.dart';
import '../widgets/ellipsis_text.dart';
import '../widgets/empty_state_text.dart';
import '../widgets/app_icon_button.dart';
import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/media_asset.dart';
import '../../models/media_folder.dart';
import '../../models/movie_clock.dart' show ProjectClock;
import '../../models/project_frame_rate.dart';
import '../../services/audio/audio_peaks_extractor.dart' show AudioPeaks;
import '../../models/se_take_placement.dart' show placedSoundBlockOf;
import '../../services/media/media_facts.dart' show MediaPoolFacts;
import '../../services/persistence/file_type_groups.dart';
import '../../services/persistence/folder_grant.dart' show FolderGrant;
import '../dialogs/app_confirm_dialog.dart'
    show
        ConfirmChoice,
        ConfirmQuestion,
        NoticeDetails,
        askConfirm,
        confirmDialogKeys,
        showAppNotice;
import '../dialogs/app_prompt_dialog.dart';
import '../dialogs/dialog_verb.dart';
import '../dialogs/folder_pick_flow.dart';

import '../text/app_strings.dart';
import '../text/text_measure.dart';
import '../theme/app_theme.dart' show AppColors;
import '../theme/disabled_ink.dart';
import '../widgets/app_window.dart'
    show AppWindowAction, AppWindowActionEmphasis;
import '../widgets/answered_drag_chip.dart';
import '../widgets/drop_verdict.dart';
import '../widgets/overflow_scrollers.dart';
import '../widgets/owning_draggable.dart';
import '../widgets/panel_flyout.dart';
import '../widgets/press_menu_region.dart';
import '../widgets/static_raster.dart';
import 'media_asset_drag_data.dart';
import 'media_asset_kind_icon.dart';
import '../widgets/carry_edge_pan.dart';
import 'media_pool_drag_chip.dart';
import 'media_pool_folder_doors.dart';
import 'media_pool_keys.dart';
import 'media_pool_lines.dart';
import 'media_pool_list.dart';
import 'media_pool_icons.dart';
import 'media_pool_pictures.dart';
import 'media_pool_view.dart';
import 'media_pool_words.dart';
import '../timeline/layer_rail_columns.dart'
    show LayerFoldTwirl, layerRailNameIndent;
import '../timeline/se_name_tag_lane_preview.dart';
import '../timeline/layer_row_drag.dart'
    show KeyRowSubject, LayerRowDragTarget, TimelineRowDragHooks;
import '../timeline/timeline_cell_style.dart'
    show timelineRowSelectionBandDecoration;
import '../timeline/timeline_grid_metrics.dart' show timelineLayerRowHeightIn;
import '../input/control_press_claim.dart';
import '../input/held_press.dart';
import '../input/value_control_pointers.dart' show controlOwnsTap;
import '../widgets/held_row.dart';
import '../widgets/instant_tap_region.dart';
import 'media_pool_picks.dart';

/// The dockable MEDIA POOL: every file the project knows, importable
/// ahead of use, draggable onto SE blocks to link (footsteps reuse),
/// renamable, and relinkable when the file moved (missing files get a
/// badge instead of silently breaking).
///
/// 🚨★★★**IT WAS CALLED A BROWSER, AND THAT MEANT THE OPPOSITE THING.**
/// 유저 확정 2026-08-30: 「그럼 미디어풀패널로 가자」.
///
/// A browser is where you go looking through the DISK for something not
/// yet imported — that is exactly what Premiere's Media Browser is, and
/// it is the panel beside this one, not this one. This holds what the
/// project ALREADY has, and does things to it: import, rename, relink,
/// remove, promote to carried, place on the timeline. Premiere calls that
/// the Project panel and Resolve calls it the Media Pool; this file's own
/// doc had said「the Resolve Media Pool counterpart」while the class said
/// browser, and the session API has always called it the pool.
///
/// Pure widget: the workspace wires it to the session's pool API; pickers
/// and the file-existence probe are injectable for tests.
/// The pool's import, on its sill: it opens the import window on the pool.
///
/// 🗣️I-212 (유저 2026-12-10): 「미디어풀패널은 임포트,설정버튼(보기전환)」 ·
/// I-212-Q3: 「둘 다 파일 열기」 — the brush library's import wears the open
/// door too. ↩️An accent ＋ on a row over the files. Before that it opened
/// an OS picker and copied whatever came back — no window, no choice, and
/// a 3GB movie duplicated before anyone could say otherwise.
Widget mediaPoolImportButton({required VoidCallback onPressed}) =>
    AppIconButton(
      keyValue: 'media-import-button',
      // The window it opens, by that window's own title: the pool once held
      // sound only, and 「오디오 불러오기」 outlived it (유저 10-09).
      tooltip: AppText.strings.imImport,
      size: AppIconButtonSize.dense,
      icon: const Icon(Icons.file_open_outlined),
      onPressed: onPressed,
    );

/// The pool's ⋮ (I-212): how it shows its files ([MediaPoolView]) — as
/// its presets place them, and a line each or big pictures.
///
/// 🗣️asset-placement-presets Q6 (유저 2026-11-17) stood the two on the row
/// over the files; I-212-Q1 (유저 2026-12-10) moved them in here. A line
/// each or big pictures is one row since F-691 ([PanelFlyoutSwitch]).
///
/// And its 「자동 정렬」, [onSortByName] — 🗣️F-702 ⑤ (유저 2026-12-12):
/// 「자동정렬은 원하니까 문턱의 설정버튼에 자동정렬」.
List<PanelFlyoutEntry> mediaPoolSettingsEntries(
  ValueNotifier<MediaPoolView> view, {
  required VoidCallback onSortByName,
}) {
  final strings = AppText.strings;
  final now = view.value;
  return [
    PanelFlyoutItem(
      keyValue: 'media-view-presets',
      label: strings.mediaViewPresets,
      icon: Icons.style_outlined,
      checked: now.presets,
      onSelected: () =>
          view.value = view.value.copyWith(presets: !view.value.presets),
    ),
    const PanelFlyoutDivider(),
    (false, true).asFlyoutSwitch(
      keyValue: 'media-view',
      now: now.icons,
      faceOf: (icons) => icons
          ? (label: strings.mediaViewIcons, icon: Icons.grid_view_outlined)
          : (label: strings.mediaViewList, icon: Icons.view_list_outlined),
      onSwitched: (icons) => view.value = view.value.copyWith(icons: icons),
    ),
    const PanelFlyoutDivider(),
    PanelFlyoutItem(
      keyValue: 'media-sort-by-name',
      label: strings.mediaSortByName,
      icon: Icons.sort_by_alpha,
      onSelected: onSortByName,
    ),
  ];
}

class MediaPoolPanel extends StatelessWidget {
  const MediaPoolPanel({
    super.key,
    required this.assets,
    required this.picks,
    required this.usesOf,
    required this.onRenameAsset,
    required this.onRelinkAsset,
    required this.onRemove,
    required this.onPromoteAssets,
    required this.onExportAssets,
    this.onOpenAsset,
    this.onOpenAssetInSubViewer,
    this.onPlaceAssets,
    this.onEditPreset,
    this.onSync,
    this.onReadAgain,
    this.readsAgain = _all,
    this.mediaFilePicker,
    this.missingPaths = const <String>{},
    this.modifiedTimes = const <String, DateTime>{},
    this.storedBytes = const <String, int>{},
    this.conformBytes = const <String, int>{},
    this.onRelinkMissing,
    this.view = const MediaPoolView(),
    this.onView,
    this.factsOf = _nothingRead,
    this.soundOf = _nothingHeard,
    this.clock = (rate: ProjectFrameRate.fps24, speed: noPull),
    this.pictures,
    this.folders = const <MediaFolder>[],
    this.folderVerbs,
    this.takes,
    this.onChoose,
  });

  final List<MediaAsset> assets;

  /// What the pool has picked (F-702 ①) — and the group of the pool's
  /// presses: its sill's are the pool's too ([_pressedElsewhere]).
  final MediaPoolPicks picks;

  /// Where the project uses each asset, one line per use — empty when
  /// nothing does (F-118). The row's in-use mark is this list not being
  /// empty, the window the mark opens shows it, and a remove asks about it:
  /// ONE answer, so the three cannot disagree.
  final Iterable<String> Function(String path) usesOf;

  final void Function(String path, String name) onRenameAsset;

  /// The grants come along because relinking is a PICK: the token minted
  /// for the file the user just chose is the only thing that makes the new
  /// path outlive the session on Apple, and this is the flow a broken
  /// reference lands in.
  final void Function(String oldPath, String newPath, List<FolderGrant> grants)
  onRelinkAsset;

  /// Removes files and folders, and every use of every file that goes with
  /// them — the panel has asked first when [usesOf] names any.
  final void Function(MediaPoolItems items) onRemove;

  /// Marks referenced files as ones the project carries, so the next save
  /// writes their bytes inside the `.anicel`. Nothing on disk moves. False
  /// when there was nothing to promote.
  final Future<bool> Function(Set<String> paths) onPromoteAssets;

  /// Writes the files out where the user says — the format, the place and
  /// what did not come out are the flow's (`exportPoolFiles`).
  final void Function(List<MediaAsset> files) onExportAssets;

  /// Opens the asset in the MAIN viewer (double-click or the row menu);
  /// null hides both entrances.
  ///
  /// 유저 확정 ①: the double-click keeps meaning the main viewer, which
  /// is the one on the floor — so it still swaps the drawing away. That
  /// is the point of the second entry below.
  final void Function(MediaAsset asset)? onOpenAsset;

  /// Opens the asset in the SUB viewer — the row menu only, because it is
  /// the deliberate choice and the double-click is the reflex one.
  final void Function(MediaAsset asset)? onOpenAssetInSubViewer;

  /// Puts these files on the timeline, in the pool's order — the import
  /// window in its PLACE mode, so the answers are the same ones a fresh
  /// import gives.
  final void Function(List<String> paths)? onPlaceAssets;

  /// Opens the file's 배치 프리셋 window. Null leaves it off the menu.
  final void Function(MediaAsset asset)? onEditPreset;

  /// Opens the file's sync window — the 「동기화」 of the window the in-use
  /// mark opens ([_showUses]). Null leaves it off that window.
  final void Function(MediaAsset asset)? onSync;

  /// Reads the files again as they are now (`readMediaAgain`). Null leaves
  /// it off the menu.
  final void Function(Set<String> paths)? onReadAgain;

  /// Which of the files at [paths] are there to be read again — asked as a
  /// line's menu opens (`MediaPool.readsAgain`).
  final Set<String> Function(Set<String> paths) readsAgain;
  static Set<String> _all(Set<String> paths) => paths;

  /// Injectable file dialog for a relink; defaults to the platform picker
  /// over every kind the pool registers.
  final Future<String?> Function()? mediaFilePicker;

  /// Starts the batch relink: pick a folder, match, preview, apply. Null
  /// hides the banner's button (the banner itself still counts).
  final VoidCallback? onRelinkMissing;

  /// RELINK-2: pool paths the session found missing at its last refresh.
  ///
  /// Replaces the per-row `File.existsSync()` this panel used to call while
  /// BUILDING each row. The loss banner counts the whole pool, so keeping
  /// the probe here would have turned one repaint into one disk hit per
  /// asset — and a panel is repainted for reasons that have nothing to do
  /// with the file system.
  ///
  /// Counted against [assets] rather than trusted wholesale: an entry the
  /// user removed can linger here until the next refresh, and a banner that
  /// counts ghosts is worse than one that is a beat late.
  final Set<String> missingPaths;

  /// When each pool file the project points at was last written — the
  /// session's sweep fills it, so a row never stats the disk to draw
  /// itself. A carried row shows its carry's date instead ([_dateOf]).
  final Map<String, DateTime> modifiedTimes;

  /// What each carried asset ACTUALLY occupies — compressed, in the
  /// project file or in staging. Empty for assets the project only
  /// references, whose own file length is the honest answer.
  final Map<String, int> storedBytes;

  /// Pool path → what its CONFORM occupies, for the assets that have one.
  /// Empty for every non-audio asset, and for audio nobody has played yet.
  final Map<String, int> conformBytes;

  /// How the pool shows its files — a line each or big pictures, each as
  /// it is or as its preset places it ([MediaPoolView]).
  final MediaPoolView view;

  /// Shows the pool as [view] does, but standing in another folder — a
  /// double click on a folder's box, its place line's names and its way up
  /// (I-221-Q1), a double click on a folder's line (F-702). Null: the pool
  /// stays where it stands.
  final ValueChanged<MediaPoolView>? onView;

  /// What the session has read of a file beyond its entry — its picture's
  /// size, its sound's rate and channels — null while it has not.
  final MediaPoolFacts? Function(String path) factsOf;

  /// A sound's waveform where its conform is held — never asking for one:
  /// how long it lasts in the list, its picture in the icon view.
  final AudioPeaks? Function(String path) soundOf;

  /// The project's clock — its rate, which a length is told in, and the
  /// speed its sounds play at, which a movie's frames are counted on
  /// (`placedPicturesOf`).
  final ProjectClock clock;

  /// Where the icon view's pictures come from. Null draws each box by its
  /// file's kind alone.
  final MediaPoolPictures? pictures;

  /// The pool's folders (I-221), which the list lays its lines by
  /// ([mediaPoolLines]).
  final List<MediaFolder> folders;

  /// What the pool's folders can be asked to do — null leaves every door
  /// to them off the panel.
  final MediaPoolFolderVerbs? folderVerbs;

  /// Which files can be chosen where the pool is shown to choose one
  /// (🗣️I-222-Q1, 유저 2026-12-13: 「못 받는 파일은 흐리게」) — the others
  /// stand dim. Null: every file stands as it is.
  final bool Function(String path)? takes;

  /// Where the pool is shown to choose a file (I-222-Q1 「두 번 누르기도
  /// 됨」): a double click on one it [takes] chooses it, in place of
  /// opening it ([onOpenAsset]); on one it does not, nothing.
  final void Function(MediaAsset asset)? onChoose;

  static MediaPoolFacts? _nothingRead(String path) => null;
  static AudioPeaks? _nothingHeard(String path) => null;

  /// PICK-5: through the grant flow rather than `file_selector`, which
  /// copies the chosen file into a temporary directory on both mobile
  /// platforms — relinking to a copy that the next cache sweep deletes is
  /// worse than not relinking at all.
  Future<void> _relink(BuildContext context, String path) async {
    // 🚨 Relink is the answer this app gives when a reference stops
    // resolving, so it is exactly where a durable grant matters most —
    // and it used to throw the picker's bookmark away, which made the
    // relink work for one session and be refused at the next launch. The
    // injected picker (tests) still answers in paths and mints nothing.
    final injected = mediaFilePicker;
    if (injected != null) {
      final next = await injected();
      if (next != null) {
        onRelinkAsset(path, next, const []);
      }
      return;
    }
    final grants = await pickFileGrantsForUser(
      context,
      supportedExtensions: FileTypeGroups.poolMedia.extensions ?? const [],
    );
    final next = grants.isEmpty ? null : grants.first.path;
    if (next == null) {
      return;
    }
    onRelinkAsset(path, next, grants);
  }

  /// [name], with where the file lies on hover — on a line whose file lives
  /// outside the project.
  ///
  /// 🗣️F-589 (유저 11-13: 「품었는데 이거 필요한지?」): a carried file's
  /// bytes are the project's, and nothing the person does with it goes to
  /// its first place again — relink is never offered for it (its original
  /// leaving is not「missing」, `MediaPool.refreshMediaExistence`) and the
  /// pool has no verb that opens or refreshes from it. The path stays the
  /// asset's key, which nothing shows. ↩️The hover named the path on every
  /// row since 2c5176b0f (08-30), when size and date took its place on the
  /// line — nobody asked for it on a carried row.
  ///
  /// 🗣️The path is the real one whole, the user's home and all — card
  /// the-failed-copy-picker-and-file-errors-show-the-users-folder-Q1 = c
  /// (유저 2026-12-15: 「디버그창만 접음」): of the paths shown as
  /// information only the debug window's write the home `~`.
  Widget _placeOnHover(MediaAsset asset, Widget name) => asset.carried
      ? name
      : AppTooltip(message: asset.path, child: name);

  Future<void> _rename(BuildContext context, MediaAsset asset) async {
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _RenameMediaDialog(
        initialName: asset.name,
        extension: mediaFileNameParts(asset.path).extension,
      ),
    );
    if (name == null || name.isEmpty || name == asset.name) {
      return;
    }
    onRenameAsset(asset.path, name);
  }

  /// 🪦**The「already carried」notice is GONE, not reworded.**
  ///
  /// It said「이미 파일 안에 있거나, **항상 참조로 남는 종류(동영상)**
  /// 입니다」— and that second half had been false since 2026-08-14, when
  /// the per-kind ceiling died and every kind became carryable. 유저
  /// 2026-08-31 met it and reported it as a 낡은 안내창.
  ///
  /// Rewording it would have kept a notice whose only remaining job was to
  /// explain a menu item that should not have been there. The item is now
  /// hidden on a carried row, so the false branch below cannot be reached
  /// by pressing anything — and an answer nobody can ask for is not an
  /// answer worth translating into five languages.
  ///
  /// ⚠️Async because carrying secures the bytes in an isolate and the
  /// answer waits for that.
  Future<void> _promote(Set<String> paths) => onPromoteAssets(paths);

  /// What a row of [item]'s menu acts on: it alone, or — where it is picked
  /// — everything picked with it, as a drag of it carries them
  /// ([_carryOf]). 🗣️F-574 (유저 2026-11-08): 「이런 로직은 모두
  /// 복수선택이면 복수선택에 적용이 기본임」. A row that names one file —
  /// its name, its preset, its link, its uses — is that file's.
  List<MediaPoolItem> _actedOn(MediaPoolItem item) {
    final (:picked, :lifted) = _carryOf(item, _drawnNow);
    return picked ? [for (final line in lifted) line.item] : [item];
  }

  /// The files [items] are and hold — a folder's among them — in the
  /// pool's order.
  List<MediaAsset> _filesOf(Iterable<MediaPoolItem> items) {
    final (:paths, folders: held) = mediaPoolItemsApart(items);
    final out = {
      ...paths,
      for (final id in held)
        for (final asset
            in folderVerbs?.filesIn(id) ?? const <MediaAsset>[])
          asset.path,
    };
    return [for (final asset in assets) if (out.contains(asset.path)) asset];
  }

  /// What Delete does with the picks ([MediaPoolPicks.holdsKeys]): what the
  /// menu's delete does on one of them.
  void _deletePicked(BuildContext context) {
    final shown = [
      for (final line in _drawnNow)
        if (picks.contains(line.item)) line.item,
    ];
    if (shown.isNotEmpty) {
      unawaited(_remove(context, shown));
    }
  }

  /// Removes [items] — asking first when something uses a file that goes
  /// (F-118, 유저
  /// 2026-09-12: 「풀에서 그냥 제거버튼 누르면 사용중인데 제거하겠습니까?
  /// 배치한 레이어/프레임이 삭제됩니다. 라고 표시해서 강제삭제할수있게」).
  /// Every use of every such file rides in the one question's fold; a yes
  /// removes them with the files.
  ///
  /// 🗣️I-58 (유저 2026-10-18): 「ㅁㅁ 삭제」 — the button is 「미디어 삭제」:
  /// it takes the media and what was placed from it out of the project, as
  /// 「레이어 삭제」 takes a layer, and leaves the file on the disk. The
  /// question asks in the button's word. ↩️Both said 「제거」, F-118's word
  /// for the button as it was.
  Future<void> _remove(
    BuildContext context,
    List<MediaPoolItem> items,
  ) async {
    final strings = AppText.strings;
    final going = mediaPoolItemsApart(items);
    final uses = [
      for (final asset in _filesOf(items)) ...usesOf(asset.path),
    ];
    if (uses.isNotEmpty) {
      // Folders alone are asked of in their own button's word.
      final (:asked, :verb) = going.paths.isEmpty
          ? (
              asked: 'media-folder-delete-in-use',
              verb: strings.mediaDeleteFolder,
            )
          : (asked: 'media-remove-in-use', verb: strings.mediaRemove);
      final goes = await askConfirm(
        context,
        ConfirmQuestion(
          keys: confirmDialogKeys(asked),
          title: strings.mpInUseOnTimeline,
          message: strings.mediaRemoveInUse,
          details: [NoticeDetails(uses, heading: strings.mediaUsesHeading)],
        ),
        accept: ConfirmChoice(verb, emphasis: AppWindowActionEmphasis.danger),
      );
      if (goes != true) {
        return;
      }
    }
    onRemove(going);
  }

  /// The in-use mark's window: where [asset] is used, the list open, and
  /// the sync of those places to the file's preset ([onSync]).
  ///
  /// 🗣️ONE WAY INTO THE SYNC (card 「파일마다 배치 기본값」-Q11, 유저
  /// 2026-11-18: 「쓰는곳이 동기화버튼으로 바뀌던건 없애고 이 방식으로
  /// 통일」): its 「동기화」, for a file of every kind. ↩️A line whose place
  /// parted from its preset at its start or its length wore the sync on the
  /// in-use mark itself (시안 ③) — a still's, parting at a fit or a kind,
  /// never did.
  void _showUses(BuildContext context, MediaAsset asset) => unawaited(
    showAppNotice(
      context,
      title: AppText.strings.mpInUseOnTimeline,
      message: asset.name,
      details: [
        NoticeDetails(
          usesOf(asset.path).toList(),
          heading: AppText.strings.mediaUsesHeading,
          open: true,
        ),
      ],
      windowKey: const ValueKey<String>('media-asset-uses-notice'),
      also: [
        if (onSync case final sync?)
          AppWindowAction(
            label: AppText.strings.mediaSync,
            actionKey: const ValueKey<String>('media-asset-uses-sync'),
            emphasis: AppWindowActionEmphasis.second,
            onPressed: () => sync(asset),
          ),
      ],
    ),
  );

  /// Below this width the asset rows' FIXED parts (status icon, link
  /// badge, actions menu) no longer fit — the panel then scrolls
  /// horizontally at this width instead of overflowing (R10-①).
  ///
  /// ⚠️PLUS the widest extension the list shows ([_extensionRoom]). Since a
  /// row's name and its extension stand apart (pool-name-without-extension)
  /// the extension is a fixed part too — the name is what gets cut short,
  /// never the extension — and a word's width is measured, not guessed.
  static const double _minBodyWidth = 132;

  /// The toolbar row plus its rule, and the list's head plus its rule —
  /// below this the body has no room for its own fixed parts and would
  /// overflow, the same rule [_minBodyWidth] states for the other axis (R9
  /// #17 hit it: the tool rail's narrowing reflowed the docks and squeezed
  /// this panel).
  static const double _minBodyHeight = 37 + MediaPoolList.headHeight + 1;

  /// A row's name line — its name and its extension — and what
  /// [_extensionRoom] measures the extensions in.
  static const TextStyle _nameLine = TextStyle(fontSize: 12);

  /// The widest extension among [assets], set the way a row's name line
  /// sets it.
  double _extensionRoom(BuildContext context) => TextMeasure(
    context,
    DefaultTextStyle.of(context).style.merge(_nameLine),
  ).widest({
    for (final asset in assets) mediaFileNameParts(asset.path).extension,
  }).ceilToDouble();

  // ★The bake goes INSIDE the floor's scrollers. They are always mounted
  // (a narrowing past the floor keeps the list where it was), and a
  // viewport is a repaint boundary — so the dock's bake around this panel
  // yields to this one, the placement `EditorPanelBody` explains.
  // ↩️A key pressed the ＋ (I-40) until F-580 (유저 2026-11-10: 「패널 안의
  // 미디어-임포트 이런식으로 패널 안 항목도 깔끔하게 삭제」).
  @override
  Widget build(BuildContext context) => TapRegion(
    groupId: picks,
    onTapOutside: (_) => _pressedElsewhere(),
    child: MediaPoolKeySeat(
      picks: picks,
      onDelete: () => _deletePicked(context),
      child: OverflowScrollers(
        minWidth: math.max(
          _minBodyWidth + _extensionRoom(context),
          _bannerRoom(context),
        ),
        minHeight: _minBodyHeight + (_missingCount == 0 ? 0 : _bannerHeight),
        child: StaticRaster(debugLabel: 'body:media', child: _body(context)),
      ),
    ),
  );

  /// How many of [assets] the session found missing — what the loss banner
  /// counts, and whether it shows ([_missingBanner]).
  int get _missingCount =>
      assets.where((asset) => missingPaths.contains(asset.path)).length;

  /// The loss banner's FIXED parts, where it shows: its inset on both
  /// sides, its icon and the gap after it, and its relink button whole —
  /// the count's words are what get cut short, never the button
  /// ([_missingBanner]). 0 where no banner shows.
  ///
  /// 🔬the-i97-workspace-test-leaves-engine-screens-unfreed (2026-12-04):
  /// the floor held the rows' fixed parts alone, so wherever the panel was
  /// narrower than the banner its button was squeezed past the row's end —
  /// in the workspace test, once the lane a floor keeps (536c9ab85) took
  /// the 16 px that had hidden it there.
  double _bannerRoom(BuildContext context) {
    if (_missingCount == 0) {
      return 0;
    }
    final button = onRelinkMissing == null ? 0.0 : _relinkWidth(context);
    return _bannerInset * 2 + _bannerIcon + _bannerGap + button;
  }

  /// The relink button's width as a text button sets it: its words in its
  /// style, its padding, and no less than its least size — the theme's
  /// where it says one, Material's where it does not.
  double _relinkWidth(BuildContext context) {
    const states = <WidgetState>{};
    final style = (TextButtonTheme.of(context).style ?? const ButtonStyle())
        .merge(
          const TextButton(onPressed: null, child: SizedBox())
              .defaultStyleOf(context),
        );
    final words = TextMeasure(
      context,
      style.textStyle?.resolve(states) ?? DefaultTextStyle.of(context).style,
    ).widest({AppText.strings.mediaFindInFolder});
    final padding = style.padding?.resolve(states)?.horizontal ?? 0;
    final least = style.minimumSize?.resolve(states)?.width ?? 0;
    return math.max(least, padding + words).ceilToDouble();
  }

  /// The loss banner's inset on each side, its icon, the gap after the
  /// icon and its height — what it lays and what the floor counts where it
  /// shows ([_bannerRoom] across, and down a line of its own).
  static const double _bannerInset = 8;
  static const double _bannerIcon = 16;
  static const double _bannerGap = 6;
  static const double _bannerHeight = 32;

  /// RELINK-2: the loss banner — one line, above the list, INSIDE this
  /// panel. The user chose that over an app-wide strip: 「미디어 풀
  /// 관련된거니까 미디어 풀에」.
  ///
  /// ONE kind, not two. An earlier draft counted "the reference broke" and
  /// "the copy inside the project vanished" separately; the single-file
  /// save format removes the second, because a copy then lives inside the
  /// document and shares its fate.
  ///
  /// Counted against [assets] rather than against [missingPaths] wholesale
  /// — an entry the user just removed can linger in the session's cache
  /// until its next refresh, and a banner that counts ghosts is worse than
  /// one that is a beat late.
  Widget _missingBanner(ColorScheme colorScheme) {
    final count = _missingCount;
    if (count == 0) {
      return const SizedBox.shrink();
    }
    final strings = AppText.strings;
    return Container(
      key: const ValueKey<String>('media-missing-banner'),
      color: colorScheme.errorContainer,
      padding: const EdgeInsets.symmetric(horizontal: _bannerInset),
      height: _bannerHeight,
      child: Row(
        children: [
          Icon(
            Icons.error_outline,
            size: _bannerIcon,
            color: colorScheme.onErrorContainer,
          ),
          const SizedBox(width: _bannerGap),
          Expanded(
            child: EllipsisText(
              // The count's position differs by language, so the string
              // carries the slot rather than the call site carrying the
              // word order.
              strings.mediaMissingCount.replaceAll('{n}', '$count'),
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onErrorContainer,
              ),
            ),
          ),
          if (onRelinkMissing != null)
            ControlPressClaim(
              onPressed: onRelinkMissing,
              child: TextButton(
                key: const ValueKey<String>('media-relink-missing'),
                onPressed: silentPress(onRelinkMissing),
                child: Text(strings.mediaFindInFolder),
              ),
            ),
        ],
      ),
    );
  }

  Widget _body(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      key: const ValueKey<String>('media-browser-panel'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _missingBanner(colorScheme),
        Expanded(child: _content(colorScheme)),
      ],
    );
  }

  /// The ＋, and right of it the two view buttons.
  /// The files as the view shows them — or the line that says there are
  /// none, where the first would be.
  Widget _content(ColorScheme colorScheme) {
    final strings = AppText.strings;
    return assets.isEmpty && folders.isEmpty
        // 유저 2026-09-15: 「공용 위젯 하나 + 짧은 한 줄」 — the usage
        // sentence that followed went (「설명 문구 금지」), and the line
        // moved from the middle to where the first row would be
        // (「내용이 올 자리에」).
        ? _emptySpace(
            Padding(
              padding: const EdgeInsets.all(8),
              child: EmptyStateText(
                strings.mediaPoolEmpty,
                key: const ValueKey<String>('media-browser-empty'),
                place: EmptyStatePlace.list,
              ),
            ),
          )
        : _placed(colorScheme, folders.standing(view.where));
  }

  /// What the pool shows standing in [place] ([MediaPoolView.inside]), in
  /// either view, under the line that names the place (🗣️I-221-Q1, 유저
  /// 2026-12-12 B: 「폴더 타일 + 들어가기(프리미어처럼)」 · F-702: the list
  /// too).
  Widget _placed(ColorScheme colorScheme, MediaFolderId? place) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(height: MediaPoolList.headHeight, child: _placeLine(place)),
      const Divider(height: 1),
      Expanded(
        child: Listener(
          onPointerDown: _barePress,
          child: view.icons ? _icons(colorScheme, place) : _list(place),
        ),
      ),
    ],
  );

  /// The lines the pool draws where it stands now.
  List<MediaPoolLine> get _drawnNow =>
      _drawnIn(folders.standing(view.where));

  /// The lines the pool draws of what stands in [place], in either view.
  List<MediaPoolLine> _drawnIn(MediaFolderId? place) => view.icons
      ? mediaPoolTilesIn(assets, folders, place)
      : mediaPoolLines(assets, folders, place: place);

  /// The lines of what stands in [place].
  Widget _list(MediaFolderId? place) {
    final lines = _drawnIn(place);
    final drawn = [for (final line in lines) line.item];
    // The open folders whose own lines follow theirs: the gap past such a
    // line is the first in the folder, where the line under it stands.
    final opensOnto = {
      for (var index = 0; index + 1 < lines.length; index += 1)
        if (lines[index] case MediaPoolFolderLine(:final folder)
            when lines[index + 1].depth > lines[index].depth)
          folder.id,
    };
    return MediaPoolList(
      lines: lines,
      lit: _taken,
      columns: view.presets ? _words.presetColumns() : _words.fileColumns(),
      nameLabel: AppText.strings.commonNameField,
      // 🗣️F-702 (유저 2026-12-12): 「파일 그랩시 리스트보기에서 다른 파일 위에
      // 올릴때 이름쪽 행이 아니라 상세정보쪽 행이 강조색임. 이름쪽행을
      // 강조색」 — a drag is let go on the names, the grip side, as on the
      // rail's; the columns are words to read (F-693). ↩️The whole line took
      // it, lit under the names' own ground, so only the columns lit. The
      // sweep starts on the names too, where a drag lifts a pick: the
      // columns' drag is their sideways scroll.
      nameOf: (context, line) => _withPicks(
        () => _takenInto(
          line,
          Axis.vertical,
          opensOnto,
          _sweptFrom(
            line,
            drawn,
            (pitch: timelineLayerRowHeightIn(context), boxesTo: null),
            _nameOf(context, line, lines),
          ),
        ),
      ),
      lineOf: (line, shown) =>
          _withPicks(() => _pickedOn(line, drawn, _menusOf(line, shown))),
      emptySpace: _emptySpace(const SizedBox.expand(), into: place),
    );
  }

  /// [build] again whenever what the pool picks changes — the item alone,
  /// not the pool.
  Widget _withPicks(Widget Function() build) =>
      ValueListenableBuilder<List<MediaPoolItem>>(
        valueListenable: picks.items,
        builder: (_, _, _) => build(),
      );

  /// [child] as [line]'s item, picked as the rail's rows are
  /// ([MediaPoolPicks]): a press picks it, a Shift press ranges to it over
  /// the items the pool [drawn] — wearing the rail's band while it is
  /// picked (「선택 표시는 색상만」).
  Widget _pickedOn(
    MediaPoolLine line,
    List<MediaPoolItem> drawn,
    Widget child,
  ) {
    final item = line.item;
    return InstantTapRegion(
      onPressDown: (_) => picks.notePress(),
      onTap: (_) => picks.press(item),
      onSettledTap: (_) => picks.settle(item),
      onShiftTap: (_) => picks.rangeTapped(item, drawn),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: picks.contains(item)
            ? timelineRowSelectionBandDecoration
            : const BoxDecoration(),
        child: child,
      ),
    );
  }

  /// [child] sweeping the pool's picks from [line]'s item with the rail's
  /// own select drag ([LayerRowDragTarget.selectOnly] — 🗣️H91 「선택 로직을
  /// 그대로」) over the items the pool [drawn], as far as its view says it
  /// has [reach]ed, kept built while the drag holds it ([HeldRow]).
  Widget _sweptFrom(
    MediaPoolLine line,
    List<MediaPoolItem> drawn,
    MediaPoolReach reach,
    Widget child,
  ) => HeldRow(
    builder: (taken, released) => LayerRowDragTarget.selectOnly(
      subject: KeyRowSubject(line.item),
      rowExtent: reach.pitch,
      axis: Axis.horizontal,
      hooks: _sweepHooks(),
      onSelectCrossed: (rowDelta) => picks.over(drawn, rowDelta),
      selectRowDeltaAtPoint: reach.boxesTo,
      onGripTaken: taken,
      onGripReleased: released,
      // The drag lays what it holds loose over its own marks; the item
      // fills its place still — a list's name is the grip top to bottom.
      child: SizedBox.expand(child: child),
    ),
  );

  /// The select drag's hooks: every drag this pan starts sweeps from the
  /// item pressed. A press on a pick never starts it: the pick's drag lifts
  /// on its first move, deeper in the item, and takes the press first
  /// ([_dragOf]). The pick a press made on an item outside the picks is the
  /// sweep's own first item, as the rail's anchor is.
  TimelineRowDragHooks _sweepHooks() => TimelineRowDragHooks.selectOnly(
    isInRowSelection: (_) => false,
    onSelectBegin: (subject) {
      if (subject case KeyRowSubject(key: final MediaPoolItem item)) {
        picks.sweepFrom(item);
      }
    },
    // 🗣️I-182: Shift sweeps from where the pool stands, as the rail's from
    // the row you stand on.
    onShiftSelectBegin: (subject) {
      if (subject case KeyRowSubject(key: final MediaPoolItem item)) {
        picks.rangeTo(item);
      }
    },
    onSelectEnd: picks.end,
  );

  /// 🗣️F-702 ⑥ (유저 2026-12-12: 「다른패널이나 뭐 다른 빈공간? 아무튼
  /// 파일항목이 아닌 곳 클릭하면 풀리게」 · -Q2 「파일 항목이 아닌 곳 어디든」):
  /// a press in the view on no file and no folder — its empty space,
  /// between its boxes, over its columns — lets what is picked go. ⛔Not
  /// one on a control (a bar, a button): the press is the control's.
  void _barePress(PointerDownEvent event) {
    final onAnItem = picks.takeItemPress();
    if (onAnItem ||
        !InstantTapRegion.pressIsPrimary(event) ||
        controlOwnsTap(event.pointer)) {
      return;
    }
    picks.clear();
  }

  /// -Q2 (the same answer): a press outside the pool — its sill is the
  /// pool's ([picks] the group of both) — lets what it picked go. One in a
  /// window over it, its own press menu among them, is no press outside
  /// (a tap region hears none there): what a menu acts on stays picked as
  /// it closes (F-676 「우클릭 시 앱이 만든 선택범위만 지우도록」).
  void _pressedElsewhere() => picks.clear();

  /// The big pictures of what stands in [place].
  Widget _icons(ColorScheme colorScheme, MediaFolderId? place) {
    final tiles = _drawnIn(place);
    final drawn = [for (final tile in tiles) tile.item];
    return MediaPoolIcons(
      tiles: tiles,
      lit: _taken,
      pictures: pictures,
      markOf: (asset) => _markOf(asset, colorScheme),
      badgeOf: view.presets ? _words.spanWord : _words.lengthWord,
      captionOf: (context, tile) => Padding(
        padding: const EdgeInsets.only(left: 2),
        child: switch (tile) {
          MediaPoolFileLine(:final asset) => _captionOf(context, asset),
          MediaPoolFolderLine(:final folder) => _folderCaptionOf(
            context,
            folder,
          ),
        },
      ),
      openOn: (tile, box) => _opener(_openOf(tile), box),
      // All of a box the grip — it has no columns to scroll — and all of
      // it where a sweep starts.
      tileOf: (tile, shown, reach) => _withPicks(
        () => _takenInto(
          tile,
          Axis.horizontal,
          const {},
          _sweptFrom(
            tile,
            drawn,
            reach,
            _pickedOn(
              tile,
              drawn,
              _menusOf(tile, _gripOfLine(tile, shown, tiles)),
            ),
          ),
        ),
      ),
      soundOf: soundOf,
      frameRate: clock.rate,
      emptySpace: _emptySpace(const SizedBox.expand(), into: place),
    );
  }

  /// The line over the pool that names where it stands, in either view
  /// (F-702) — the pool's name, then each folder down to its place, each pressed to go back
  /// to it — after the way up (🗣️I-221-Q1 B: 「위에 위치 줄(풀 › 폴더) ·
  /// 위로 가기」). It stands at the top of the pool too, with no way up
  /// (「없다가 생기는 UI 금지」).
  Widget _placeLine(MediaFolderId? place) {
    final path = mediaPoolPathTo(folders, place);
    return Row(
      children: [
        AppIconButton(
          keyValue: 'media-folder-up',
          tooltip: AppText.strings.mediaFolderUp,
          size: AppIconButtonSize.dense,
          icon: const Icon(Icons.arrow_upward),
          onPressed: path.isEmpty
              ? null
              : _enter(path.length < 2 ? null : path[path.length - 2].id),
        ),
        Flexible(child: _placeName(null, AppText.strings.panelMedia, place)),
        for (final folder in path) ...[
          Icon(Icons.chevron_right, size: 14, color: AppColors.textDim),
          Flexible(child: _placeName(folder.id, folder.name, place)),
        ],
      ],
    );
  }

  /// One name of the place line: pressed, the pictures stand in [folder] —
  /// but for the one they stand in, [place]. What a drag lets go on it goes
  /// into [folder], as on its box ([MediaPoolDropInto]).
  Widget _placeName(MediaFolderId? folder, String name, MediaFolderId? place) {
    final key = ValueKey<String>('media-place-${folder?.value ?? 'top'}');
    final go = folder == place ? null : _enter(folder);
    final named = go == null
        ? Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: EllipsisText(name, key: key, maxLines: 1, style: _nameLine),
          )
        : ControlPressClaim(
            onPressed: go,
            child: TextButton(
              key: key,
              onPressed: silentPress(go),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textDim,
                textStyle: _nameLine,
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.compact,
              ),
              child: EllipsisText(name, maxLines: 1),
            ),
          );
    return _intoFolder(folder, named);
  }

  /// [child] as the pool's EMPTY SPACE (🗣️I-221, 유저 2026-12-12: 「빈공간
  /// 우클릭은 아직 뭐 없으니 폴더생성뿐이겟고」): its press menu is the new
  /// folder alone, and what a drag lets go on it goes [into] where the pool
  /// stands — the folder it shows the inside of, or the top of the pool
  /// ([MediaPoolDropInto]).
  Widget _emptySpace(Widget child, {MediaFolderId? into}) {
    final verbs = folderVerbs;
    if (verbs == null) {
      return child;
    }
    return MediaPoolDropInto(
      key: const ValueKey<String>('media-pool-empty-space'),
      into: into,
      verbs: verbs,
      child: PressMenuRegion(
        onMenu: (region, held) {
          unawaited(
            showPressMenu(
              region,
              entries: [_newFolderRow(verbs, into: into)],
              held: held,
            ),
          );
          return true;
        },
        child: child,
      ),
    );
  }

  /// 「새 폴더」, holding what was [pressed] and what was picked with it
  /// ([_actedOn]) — or, on the empty space and the sill, nothing, born
  /// [into] where the pool stands ([MediaPoolFolderVerbs.add]).
  PanelFlyoutItem _newFolderRow(
    MediaPoolFolderVerbs verbs, {
    MediaPoolItem? pressed,
    MediaFolderId? into,
  }) => PanelFlyoutItem(
    keyValue: 'media-menu-new-folder',
    label: AppText.strings.mediaNewFolder,
    icon: Icons.create_new_folder_outlined,
    onSelected: () {
      final (:paths, :folders) = mediaPoolItemsApart([
        if (pressed != null) ..._actedOn(pressed),
      ]);
      verbs.add(
        holdingFile: switch (pressed) {
          MediaPoolFileItem(:final path) => path,
          _ => null,
        },
        holdingFolder: switch (pressed) {
          MediaPoolFolderItem(:final id) => id,
          _ => null,
        },
        withFiles: paths,
        withFolders: folders,
        into: into,
      );
    },
  );

  /// What the lines say column by column, from what the session holds.
  MediaPoolWords get _words => MediaPoolWords(
    clock: clock,
    storedBytes: storedBytes,
    conformBytes: conformBytes,
    modifiedTimes: modifiedTimes,
    factsOf: factsOf,
    soundFramesOf: (path) => soundOf(path)?.durationFrames(clock.rate),
  );

  /// The pinned part of [asset]'s line: what it is, its name — or what its
  /// preset places, in the preset face — and the button on it; the grip
  /// that carries the file off ([MediaPoolList.nameOf]).
  Widget _nameOf(
    BuildContext context,
    MediaPoolLine line,
    List<MediaPoolLine> drawn,
  ) => switch (line) {
    MediaPoolFileLine(:final asset, :final depth) => _gripOf(
      asset,
      Row(
        children: [
          SizedBox(width: 8 + layerRailNameIndent(depth)),
          _markOf(asset, Theme.of(context).colorScheme),
          const SizedBox(width: 6),
          Expanded(child: _captionOf(context, asset)),
        ],
      ),
      drawn,
    ),
    MediaPoolFolderLine(:final folder, :final depth) => _folderNameOf(
      context,
      folder,
      depth,
      drawn,
    ),
  };

  /// A folder's line where the names stand: what it is, its name, its fold
  /// and its ⋯ — and the grip that carries it into another folder. Stood
  /// in as the rail's names are, a level a guide's width
  /// ([layerRailNameIndent]); the twirl at the name's far edge, as the
  /// rail's is (F-29: 「레이어 이름영역의 오른쪽정렬로 고정」).
  Widget _folderNameOf(
    BuildContext context,
    MediaFolder folder,
    int depth,
    List<MediaPoolLine> drawn,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final verbs = folderVerbs;
    final key = folder.id.value;
    final line = Row(
      children: [
        SizedBox(width: 8 + layerRailNameIndent(depth)),
        Icon(mediaFolderIcon, size: 16, color: colorScheme.onSurfaceVariant),
        const SizedBox(width: 6),
        // 🗣️F-702: a double click on it goes in, as on its box — the twirl
        // still folds it where it stands (「펼치는거 프리미어랑 동작 똑같아서
        // 괜찮고」).
        Expanded(
          child: _opener(
            _enter(folder.id),
            Align(
              alignment: Alignment.centerLeft,
              child: EllipsisText(
                folder.name,
                key: ValueKey<String>('media-folder-name-$key'),
                maxLines: 1,
                style: _nameLine,
              ),
            ),
          ),
        ),
        LayerFoldTwirl(
          key: ValueKey<String>('media-folder-twirl-$key'),
          name: 'media-folder-twirl-$key',
          expanded: !folder.collapsed,
          // As tall as the ⋯ beside it, which the line stands as tall as.
          across: 24,
          onToggle: verbs == null ? null : () => verbs.toggle(folder.id),
        ),
        if (verbs != null) _folderMenuOf(context, folder, verbs),
      ],
    );
    return _folderGripOf(folder, line, drawn);
  }

  /// [folder]'s ⋯ — on its line and under its box alike.
  Widget _folderMenuOf(
    BuildContext context,
    MediaFolder folder,
    MediaPoolFolderVerbs verbs,
  ) => PanelFlyoutTrigger(
    key: ValueKey<String>('media-folder-menu-${folder.id.value}'),
    tooltip: AppText.strings.mediaActions,
    padding: const EdgeInsets.all(4),
    entriesBuilder: () => _folderRows(context, folder, verbs),
    child: const Icon(Icons.more_vert, size: 16),
  );

  /// [child] as the grip that carries [folder] into another folder — and
  /// the picks of the lines the pool [drawn] with it, lifted from one
  /// ([_carryOf]).
  Widget _folderGripOf(
    MediaFolder folder,
    Widget child,
    List<MediaPoolLine> drawn,
  ) {
    final carry = _carryOf(MediaPoolFolderItem(folder.id), drawn);
    return _dragOf(
      'media-folder-row-${folder.id.value}',
      MediaFolderDragData(
        id: folder.id,
        name: folder.name,
        withIt: {
          for (final line in carry.lifted)
            if (line.item != MediaPoolFolderItem(folder.id)) line.item,
        },
      ),
      carry.lifted,
      child,
      picked: carry.picked,
    );
  }

  /// What can be done to [folder]: a new folder holding it, its name, and
  /// its delete — the ⋯'s rows and its press menu's alike.
  List<PanelFlyoutEntry> _folderRows(
    BuildContext context,
    MediaFolder folder,
    MediaPoolFolderVerbs verbs,
  ) => [
    _newFolderRow(verbs, pressed: MediaPoolFolderItem(folder.id)),
    PanelFlyoutItem(
      keyValue: 'media-folder-menu-rename',
      label: AppText.strings.commonRename,
      onSelected: () => unawaited(_renameFolder(context, folder, verbs)),
    ),
    PanelFlyoutItem(
      keyValue: 'media-folder-menu-delete',
      label: AppText.strings.mediaDeleteFolder,
      onSelected: () => unawaited(
        _remove(context, _actedOn(MediaPoolFolderItem(folder.id))),
      ),
    ),
  ];

  /// [folder] named as the window answers — asked as a brush preset's
  /// group is ([askThenCommit]).
  Future<void> _renameFolder(
    BuildContext context,
    MediaFolder folder,
    MediaPoolFolderVerbs verbs,
  ) => askThenCommit<String>(
    context,
    dialog: (_) => AppPromptDialog.keyed(
      keyPrefix: 'media-folder-rename',
      title: AppText.strings.mediaRenameFolder,
      titleIcon: Icons.drive_file_rename_outline,
      fieldLabel: AppText.strings.commonNameField,
      initialValue: folder.name,
      confirmLabel: AppText.strings.commonRename,
      emptyError: AppText.strings.mpNameEmpty,
    ),
    commit: (name) => verbs.rename(folder.id, name),
  );

  /// The line's name — or what its preset places — and the button on it:
  /// the list's name cell after its mark, and an icon box's caption.
  Widget _captionOf(BuildContext context, MediaAsset asset) {
    return Row(
      children: [
        Expanded(
          child: _opener(
            _openFile(asset),
            view.presets
                ? _presetFaceOf(context, asset)
                : _placeOnHover(asset, _fileNameOf(context, asset)),
          ),
        ),
        _menuOf(context, asset),
      ],
    );
  }

  /// A folder's name cell under its box in the icon view: its name, opened
  /// as a file's is ([_opener]), and its ⋯ — the rows its line's has.
  Widget _folderCaptionOf(BuildContext context, MediaFolder folder) {
    final verbs = folderVerbs;
    return Row(
      children: [
        Expanded(
          child: _opener(
            _enter(folder.id),
            Align(
              alignment: Alignment.centerLeft,
              child: EllipsisText(
                folder.name,
                key: ValueKey<String>('media-folder-name-${folder.id.value}'),
                maxLines: 1,
                style: _nameLine,
              ),
            ),
          ),
        ),
        if (verbs != null) _folderMenuOf(context, folder, verbs),
      ],
    );
  }

  /// [child] opening [open] on a double click — a line's name, a folder's
  /// line's too, and all of a box in the icon view.
  ///
  /// The double-click zone is never the ⋯: a double-tap recognizer over it
  /// would hold the menu button's taps in the gesture arena for the
  /// double-tap window.
  Widget _opener(VoidCallback? open, Widget child) => GestureDetector(
    onDoubleTap: open,
    behavior: HitTestBehavior.opaque,
    child: child,
  );

  /// What a double click on [line] opens: a file in the main viewer, a
  /// folder's inside in the pool.
  VoidCallback? _openOf(MediaPoolLine line) => switch (line) {
    MediaPoolFileLine(:final asset) => _openFile(asset),
    MediaPoolFolderLine(:final folder) => _enter(folder.id),
  };

  VoidCallback? _openFile(MediaAsset asset) =>
      switch ((onChoose, onOpenAsset)) {
        (final choose?, _) => _taken(asset) ? () => choose(asset) : null,
        (null, final open?) => () => open(asset),
        (null, null) => null,
      };

  /// Whether [takes] takes [asset] — every file where there is none. One
  /// it does not stands dim: its mark, its name, its columns and its box,
  /// each colour of it dimmed itself — 🚨never under a layer
  /// ([dimmedIfDisabled]: a layer in the pool's body costs the body its
  /// bake). ↩️A whole line under `Opacity`, then its name under a second.
  bool _taken(MediaAsset asset) => takes?.call(asset.path) ?? true;

  /// The letters' own colour of [asset]'s name dimmed where it is not
  /// [_taken] — null, the colour they inherit, where it is.
  Color? _nameInk(BuildContext context, MediaAsset asset) => _taken(asset)
      ? null
      : dimmedIfDisabled(
          DefaultTextStyle.of(context).style.color ?? AppColors.text,
          enabled: false,
        );

  /// The pool standing in [folder] — the top of the pool for none
  /// ([onView]).
  VoidCallback? _enter(MediaFolderId? folder) => switch (onView) {
    null => null,
    final go => () => go(view.copyWith(inside: folder)),
  };

  /// Where [asset] is used ([_showUses]): the last row of the line's menus,
  /// after a rule ([_assetRows]) — dark on a file nothing uses.
  ///
  /// 🗣️F-693 (유저 2026-12-10): 「미디어풀패널 쓰는곳 버튼 역시
  /// 설정버튼(해당 항목 점 3개)에 넣고」. ↩️It was a mark of its own beside
  /// the ⋯ — F-118's 「해당 버튼 누르면 공용창 띄워서 어디서 쓰는지
  /// 리스트로 표시하도록」, dimmed in its place where nothing used the file
  /// (「없다가 생기는 UI 금지」) — and the press menu listed it under the ⋯'s
  /// rows. The window it opens is F-118's still.
  PanelFlyoutItem _usesRow(BuildContext context, MediaAsset asset) =>
      PanelFlyoutItem(
        keyValue: 'media-asset-in-use-${asset.path}',
        label: AppText.strings.mediaUsesHeading,
        icon: Icons.link,
        enabled: usesOf(asset.path).isNotEmpty,
        onSelected: () => _showUses(context, asset),
      );

  /// The line's first mark: what the file is — by its type in the file
  /// face, by the layer its preset makes in the preset face — or that it is
  /// missing, in the same place in both.
  Widget _markOf(MediaAsset asset, ColorScheme colorScheme) {
    final lit = _taken(asset);
    if (missingPaths.contains(asset.path)) {
      return AppTooltip(
        message: AppText.strings.mpFileMissing,
        child: Icon(
          key: ValueKey<String>('media-asset-missing-${asset.path}'),
          Icons.error_outline,
          size: 16,
          color: dimmedIfDisabled(colorScheme.error, enabled: lit),
        ),
      );
    }
    return Icon(
      key: ValueKey<String>('media-asset-kind-${asset.path}'),
      view.presets
          ? _words.kindIconOf(asset)
          : mediaAssetKindIcon(asset.kind, path: asset.path),
      size: 16,
      color: dimmedIfDisabled(colorScheme.onSurfaceVariant, enabled: lit),
    );
  }

  /// The NAME and its EXTENSION apart, as the import window's table shows a
  /// file (유저 2026-09-12: 「풀에서 이름이랑 확장자 나누고」): the name is
  /// what gets cut short, the extension never is.
  Widget _fileNameOf(BuildContext context, MediaAsset asset) => Row(
    children: [
      Flexible(
        child: EllipsisText(
          asset.name,
          maxLines: 1,
          style: _nameLine.copyWith(color: _nameInk(context, asset)),
        ),
      ),
      Text(
        mediaFileNameParts(asset.path).extension,
        maxLines: 1,
        style: _nameLine.copyWith(
          color: dimmedIfDisabled(
            Theme.of(context).colorScheme.onSurfaceVariant,
            enabled: _taken(asset),
          ),
        ),
      ),
    ],
  );

  /// What [asset]'s preset places, in the preset face (시안 ①): a sound's
  /// block as the timeline draws it, in miniature — its name tag and its
  /// words — and a picture's layer by the name it is born with.
  Widget _presetFaceOf(BuildContext context, MediaAsset asset) {
    if (asset.kind == MediaAssetKind.audio) {
      final block = placedSoundBlockOf(asset, named: asset.name);
      return Align(
        alignment: Alignment.centerLeft,
        child: SeNameTagLanePreview(
          key: ValueKey<String>('media-asset-preset-block-${asset.path}'),
          lit: _taken(asset),
          name: block.seName,
          line: block.words,
        ),
      );
    }
    return EllipsisText(
      mediaAssetNameFor(asset, asset.path),
      maxLines: 1,
      style: _nameLine.copyWith(color: _nameInk(context, asset)),
    );
  }

  /// The line's actions — R6 #4: the shared flyout, at the line's height.
  Widget _menuOf(BuildContext context, MediaAsset asset) => PanelFlyoutTrigger(
    key: ValueKey<String>('media-asset-menu-${asset.path}'),
    tooltip: AppText.strings.mediaActions,
    padding: const EdgeInsets.all(4),
    entriesBuilder: () => _assetRows(context, asset),
    child: const Icon(Icons.more_vert, size: 16),
  );

  /// THE LINE'S PRESS MENU (🗣️the-shared-context-menu-spreads-to-more-
  /// panels, 유저 2026-12-03: 「이 공용 우클릭시스템은 점진적으로
  /// 확대하고싶어 … 미디어풀패널에 도입한다던가」): a line right-clicked or
  /// held opens I-188's press menu, the same code.
  ///
  /// 🗣️Q1 (유저 2026-12-03): 「⋯ 9줄 + 쓰는 곳」, with 「누른 파일과
  /// 상관없는것은 뺌」 — the ⋯'s rows, a rule, then where the file is used:
  /// every row acts on the file pressed, and the import, which does not,
  /// stays on the toolbar. Q3: 「메뉴가 열린 패널의 선택범위만 푼다」 — the
  /// pool has no selection, so its menu lets nothing go when it closes.
  /// Since F-693 the ⋯ lists the same rows ([_assetRows]).
  bool _openPressMenu(BuildContext region, HeldPress held, MediaAsset asset) {
    unawaited(
      showPressMenu(region, entries: _assetRows(region, asset), held: held),
    );
    return true;
  }

  /// What can be done to [asset], then where it is used ([_usesRow]): the
  /// line's ⋯ list and its press menu ([_openPressMenu]) alike. [context]
  /// is where a row's window opens.
  List<PanelFlyoutEntry> _assetRows(BuildContext context, MediaAsset asset) {
    final acted = _filesOf(_actedOn(MediaPoolFileItem(asset.path)));
    final paths = {for (final asset in acted) asset.path};
    final readable = onReadAgain == null
        ? const <String>{}
        : readsAgain(paths);
    return [
      if (onOpenAsset != null)
        PanelFlyoutItem(
          keyValue: 'media-asset-menu-open',
          label: AppText.strings.mediaOpenInViewer,
          onSelected: () => onOpenAsset?.call(asset),
        ),
      if (onOpenAssetInSubViewer != null)
        PanelFlyoutItem(
          keyValue: 'media-asset-menu-open-sub',
          label: AppText.strings.mediaOpenInSubViewer,
          onSelected: () => onOpenAssetInSubViewer?.call(asset),
        ),
      // The pool's way onto the timeline. A line can be DRAGGED there too,
      // but a menu entry is what a tablet hand and a long list want.
      if (onPlaceAssets != null)
        PanelFlyoutItem(
          keyValue: 'media-asset-menu-place',
          label: AppText.strings.mediaPlace,
          onSelected: () => onPlaceAssets?.call([
            for (final item in _actedOn(MediaPoolFileItem(asset.path)))
              if (item case MediaPoolFileItem(:final path)) path,
          ]),
        ),
      // 🗣️asset-placement-presets Q6 (유저 2026-11-17 「시안대로」): under
      // 배치, what every placement of the file starts from.
      if (onEditPreset != null)
        PanelFlyoutItem(
          keyValue: 'media-asset-menu-preset',
          label: AppText.strings.mediaPresetMenu,
          onSelected: () => onEditPreset?.call(asset),
        ),
      PanelFlyoutItem(
        keyValue: 'media-asset-menu-rename',
        label: AppText.strings.commonRename,
        onSelected: () => _rename(context, asset),
      ),
      // 🗣️I-221 (유저 2026-12-12): 「미디어풀 빈 공간이나 항목 클릭해도 폴더
      // 생성 존재하게」 — the folder born holding the file pressed.
      if (folderVerbs case final verbs?)
        _newFolderRow(verbs, pressed: MediaPoolFileItem(asset.path)),
      PanelFlyoutItem(
        keyValue: 'media-asset-menu-relink',
        label: AppText.strings.mediaRelink,
        onSelected: () => _relink(context, asset.path),
      ),
      // 🗣️I-205 (유저 2026-12-09 「참조버튼에 … 추가로 갱신버튼」, the pool's
      // the same code): the file read as it is now — carried anew where the
      // pool carries it (Q1 「원본에서 다시 품기」) — and every row showing it
      // drawn again. Dark where the file is not there to be read.
      if (onReadAgain != null)
        PanelFlyoutItem(
          keyValue: 'media-asset-menu-read-again',
          label: AppText.strings.mediaReadAgain,
          enabled: readable.isNotEmpty,
          onSelected: () => onReadAgain?.call(readable),
        ),
      // The other half of importing by reference: the moment the user
      // decides the project should own this file after all.
      //
      // 🪦It used to be offered on EVERY row, on the grounds that hiding it
      // would change the menu's shape「for a reason the user cannot see」.
      // 유저 2026-08-31 removed that ground and asked for both halves
      // together: 「그걸 텍스트로 적어두고 **품어진 파일이면 프로젝트 파일에
      // 품기 안뜨도록**」. The line now SAYS which one it is, so the reason is
      // on screen — and an item whose only possible answer is「nothing to
      // do」is not a verb.
      if (acted.any((asset) => !asset.carried))
        PanelFlyoutItem(
          keyValue: 'media-asset-menu-promote',
          label: AppText.strings.mediaRegisterInProject,
          // Dark where no file is there to be taken in, as the row above.
          enabled: acted.any(
            (asset) => !asset.carried && !missingPaths.contains(asset.path),
          ),
          onSelected: () => _promote(paths),
        ),
      // 🗣️유저 2026-12-29: 「미디어풀에 있는 파일 내보내기기능도 있으면
      // 좋겠는데 … 지금있는 wav로내보내기를 없애고 내보내기 형식에서
      // wav고르게」 ([PoolFileFormat]).
      PanelFlyoutItem(
        keyValue: 'media-asset-menu-export',
        label: AppText.strings.exExport,
        onSelected: () => onExportAssets(acted),
      ),
      PanelFlyoutItem(
        keyValue: 'media-asset-menu-remove',
        label: AppText.strings.mediaRemove,
        onSelected: () => unawaited(
          _remove(context, _actedOn(MediaPoolFileItem(asset.path))),
        ),
      ),
      const PanelFlyoutDivider(),
      _usesRow(context, asset),
    ];
  }

  /// [drawn] opening [line]'s press menu wherever it is pressed — an icon
  /// view's tile whole, a list's line whole.
  Widget _menusOf(MediaPoolLine line, Widget drawn) {
    final verbs = folderVerbs;
    return switch (line) {
      MediaPoolFileLine(:final asset) => _fileMenuOf(asset, drawn),
      MediaPoolFolderLine(:final folder) when verbs != null => PressMenuRegion(
        onMenu: (region, held) {
          unawaited(
            showPressMenu(
              region,
              entries: _folderRows(region, folder, verbs),
              held: held,
            ),
          );
          return true;
        },
        child: drawn,
      ),
      MediaPoolFolderLine() => drawn,
    };
  }

  /// [child] taking what a drag lets go on [line] as a layer row takes a
  /// row let go on it — into a folder's middle, the gap at either edge
  /// otherwise, its bands read along [axis] ([MediaPoolDropBeside],
  /// 🗣️F-702 ④). [opensOnto] are the open folders whose own lines follow
  /// theirs.
  Widget _takenInto(
    MediaPoolLine line,
    Axis axis,
    Set<MediaFolderId> opensOnto,
    Widget child,
  ) => switch (folderVerbs) {
    null => child,
    final verbs => MediaPoolDropBeside(
      item: line.item,
      level: folders.standing(switch (line) {
        MediaPoolFileLine(:final asset) => asset.folderId,
        MediaPoolFolderLine(:final folder) => folder.folderId,
      }),
      axis: axis,
      verbs: verbs,
      opensOnto: switch (line) {
        MediaPoolFolderLine(:final folder) => opensOnto.contains(folder.id),
        MediaPoolFileLine() => false,
      },
      child: child,
    ),
  };

  Widget _intoFolder(MediaFolderId? into, Widget child) =>
      switch (folderVerbs) {
        null => child,
        final verbs => MediaPoolDropInto(
          into: into,
          verbs: verbs,
          child: child,
        ),
      };

  /// [drawn] opening [asset]'s press menu ([_openPressMenu]) wherever it is
  /// pressed.
  Widget _fileMenuOf(MediaAsset asset, Widget drawn) => PressMenuRegion(
    onMenu: (region, held) => _openPressMenu(region, held, asset),
    child: drawn,
  );

  /// [child] as the grip that carries [line] off.
  Widget _gripOfLine(
    MediaPoolLine line,
    Widget child,
    List<MediaPoolLine> drawn,
  ) => switch (line) {
    MediaPoolFileLine(:final asset) => _gripOf(asset, child, drawn),
    MediaPoolFolderLine(:final folder) => _folderGripOf(folder, child, drawn),
  };

  /// [child] as a drag source: dropping it on an SE block links the sound to
  /// that block's frame, and on a row places the file there. It lifts on the
  /// first move for every device (F-126, [OwningDraggable]) — from a pick,
  /// with the picks of the lines the pool [drawn] ([_carryOf]).
  Widget _gripOf(MediaAsset asset, Widget child, List<MediaPoolLine> drawn) {
    final carry = _carryOf(MediaPoolFileItem(asset.path), drawn);
    return _dragOf(
      'media-asset-row-${asset.path}',
      MediaAssetDragData(
        path: asset.path,
        name: asset.name,
        lifted: [for (final line in carry.lifted) line.item],
      ),
      carry.lifted,
      child,
      picked: carry.picked,
    );
  }

  /// Whether [item] is picked, and the lines the pool [drawn] whose picks a
  /// drag lifting it lifts — in the pool's order, [item]'s among them.
  ///
  /// 🗣️F-702-Q5 (유저 2026-12-13, 「추천대로 레일처럼」): only a pick
  /// lifts — a drag from anything else sweeps the picks
  /// ([LayerRowDragTarget.selectOnly]). ⛔What the pool does not show is not
  /// carried — a folded folder's or another place's — as a rail's hidden
  /// rows are not.
  ({bool picked, List<MediaPoolLine> lifted}) _carryOf(
    MediaPoolItem item,
    List<MediaPoolLine> drawn,
  ) {
    final picked = picks.items.value.toSet();
    if (!picked.contains(item)) {
      return (picked: false, lifted: const []);
    }
    return (
      picked: true,
      lifted: [
        for (final line in drawn)
          if (picked.contains(line.item)) line,
      ],
    );
  }

  /// [child] lifted as [data] on the first move ([OwningDraggable]) when it
  /// is [picked], the pool's chips — one for each of the [lifted] lines,
  /// what it is and its name, and the answer of the place under them — at
  /// the pointer: a file's line and a folder's alike.
  Widget _dragOf<T extends Object>(
    String key,
    T data,
    List<MediaPoolLine> lifted,
    Widget child, {
    required bool picked,
  }) => Builder(
    builder: (context) {
      // The view pans while it carries (F-702 ⑦, [CarryEdgePan]); told
      // of the end by the two that are heard after the line is gone.
      final pan = CarryEdgePan.of(context);
      void carrying(bool now) => pan?.carrying = now;
      return OwningDraggable<T>(
        key: ValueKey<String>(key),
        data: data,
        onDragStarted: () => carrying(true),
        onDragCompleted: () => carrying(false),
        onDraggableCanceled: (_, _) => carrying(false),
        // F-702-Q5: what is not picked does not lift — its press is the
        // sweep's. Decided at the press: a press picks what it pressed, and
        // the drag it begins sweeps from there all the same.
        maxSimultaneousDrags: picked ? null : 0,
        // 🚨The chip hangs at the POINTER, and a drop target depends on it:
        // the only position a target is given is `details.offset`, which is
        // the pointer minus this anchor. Anchored to the child instead — the
        // default — that offset is short by however far into this line the
        // grab happened, and the timeline's layer row would name a frame up
        // to a line's width off. It also reads better: a small chip that
        // follows the finger rather than one hanging off to the left.
        dragAnchorStrategy: pointerDragAnchorStrategy,
        // The chip is built in the drag overlay, which the verdict's scope
        // does not reach — so the line hands it the channel from here.
        feedback: AnsweredDragChip(
          items: () => [for (final line in lifted) mediaPoolDragChipOf(line)],
          verdict: DropVerdictScope.maybeOf(context),
        ),
        childWhenDragging: Opacity(opacity: 0.4, child: child),
        child: child,
      );
    },
  );
}

class _RenameMediaDialog extends StatelessWidget {
  const _RenameMediaDialog({
    required this.initialName,
    required this.extension,
  });

  final String initialName;

  /// The file's extension, beside the field and out of it: a rename changes
  /// the NAME only (유저 2026-09-12: 「이름변경시 이름만 변경」).
  final String extension;

  @override
  Widget build(BuildContext context) {
    return AppPromptDialog(
      windowKey: const ValueKey<String>('media-rename-dialog'),
      title: AppText.strings.mediaRename,
      titleIcon: Icons.drive_file_rename_outline,
      fieldLabel: AppText.strings.commonNameField,
      fieldTrailing: Text(
        extension,
        key: const ValueKey<String>('media-rename-extension'),
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      initialValue: initialName,
      confirmLabel: AppText.strings.commonRename,
      emptyError: AppText.strings.mpNameEmpty,
      fieldKey: const ValueKey<String>('media-rename-field'),
      cancelKey: const ValueKey<String>('media-rename-cancel-button'),
      confirmKey: const ValueKey<String>('media-rename-save-button'),
    );
  }
}
