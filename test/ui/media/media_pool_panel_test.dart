import 'dart:io';

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kDoubleTapMinTime, kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/home_folded.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/ui/media/media_asset_drag_data.dart';
import 'package:anicel/src/ui/widgets/answered_drag_chip.dart';
import 'package:anicel/src/ui/media/media_pool_panel.dart';
import 'package:anicel/src/ui/media/media_pool_picks.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/app_tooltip.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart' show PanelFlyoutItem;

import '../../helpers/a_hand_held.dart';
import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/project_scratch_folder.dart' show deleteAfterSessionEnds;

class _Callbacks {
  final renamed = <(String, String)>[];
  final relinked = <(String, String)>[];

  /// What the relink handed on besides the path.
  ///
  /// Relink is the answer this app gives when a reference stops resolving,
  /// so it is where a durable grant matters most — and it used to throw
  /// the picker's token away, which made a relink work for one session and
  /// be refused at the next launch.
  final relinkGrants = <List<Object?>>[];
  final removed = <String>[];
  final promoted = <String>[];
  bool promoteResult = true;
  final opened = <MediaAsset>[];

  /// Where each path is used, one line per use (F-118).
  Map<String, List<String>> uses = {};
  Set<String> existingPaths = {};
}

Future<void> _pump(
  WidgetTester tester,
  _Callbacks callbacks, {
  List<MediaAsset> assets = const [],
  Future<String?> Function()? picker,
  Map<String, int> storedBytes = const {},
  Map<String, int> conformBytes = const {},
  Map<String, DateTime> modifiedTimes = const {},
  void Function(MediaAsset asset)? onSync,
  void Function(MediaAsset asset)? onReadAssetAgain,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 260,
          child: MediaPoolPanel(
            picks: MediaPoolPicks(claim: () {}),
            assets: assets,
            usesOf: (path) => callbacks.uses[path] ?? const [],
            onRenameAsset: (path, name) => callbacks.renamed.add((path, name)),
            onRelinkAsset: (oldPath, newPath, grants) {
              callbacks.relinked.add((oldPath, newPath));
              callbacks.relinkGrants.add(grants);
            },
            onRemoveAsset: callbacks.removed.add,
            onExportAssetWav: (_) async => true,
            onPromoteAsset: (path) async {
              callbacks.promoted.add(path);
              return callbacks.promoteResult;
            },
            onOpenAsset: callbacks.opened.add,
            mediaFilePicker: picker,
            storedBytes: storedBytes,
            conformBytes: conformBytes,
            modifiedTimes: modifiedTimes,
            onSync: onSync,
            onReadAssetAgain: onReadAssetAgain,
            readsAgain: callbacks.existingPaths.contains,
            // RELINK-2: the panel no longer probes the disk — the session
            // caches the answer and hands down the MISSING set. The suite
            // still declares which paths exist, so the inversion happens
            // here rather than in every test.
            missingPaths: {
              for (final asset in assets)
                if (!callbacks.existingPaths.contains(asset.path)) asset.path,
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  const foot = 'C:/snd/foot.wav';

  testWidgets('an empty pool says so', (tester) async {
    await _pump(tester, _Callbacks());
    expect(
      find.byKey(const ValueKey<String>('media-browser-empty')),
      findsOneWidget,
    );
  });

  testWidgets('rows show name/path with missing and linked badges', (
    tester,
  ) async {
    final callbacks = _Callbacks()
      ..uses = {
        foot: ['C1 · walk'],
      }
      // clap exists on disk; foot is the missing one.
      ..existingPaths = {'C:/snd/clap.wav'};
    await _pump(
      tester,
      callbacks,
      assets: [
        MediaAsset(path: foot, name: '발소리'),
        MediaAsset(path: 'C:/snd/clap.wav', name: 'clap.wav'),
      ],
    );

    expect(find.text('발소리'), findsOneWidget);
    // Its place is on hover — a linked file's line says what it is, its
    // size and its date in columns, and no longer the path in their stead
    // (asset-placement-presets Q4: the second line spread into columns).
    expect(
      find.byWidgetPredicate(
        (widget) => widget is AppTooltip && widget.message == foot,
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Linked'), findsWidgets);
    expect(
      find.byKey(const ValueKey<String>('media-asset-missing-$foot')),
      findsOneWidget,
    );
    // 🗣️F-693: where a file is used is a row of its ⋯, not a mark on its
    // line — lit where something uses the file, dark where nothing does.
    expect(find.byKey(const ValueKey<String>('media-asset-in-use-$foot')),
        findsNothing, reason: 'no mark on the line');
    Future<bool> usesLit(String path) async {
      await tester.tap(find.byKey(ValueKey<String>('media-asset-menu-$path')));
      await tester.pumpAndSettle();
      final lit = _menuItem(tester, 'media-asset-in-use-$path').enabled;
      await _closeTheMenu(tester);
      return lit;
    }
    expect(await usesLit(foot), isTrue);
    // The existing, unused asset carries no missing badge, and its 쓰는 곳
    // has nothing to open.
    expect(
      find.byKey(
        const ValueKey<String>('media-asset-missing-C:/snd/clap.wav'),
      ),
      findsNothing,
    );
    expect(await usesLit('C:/snd/clap.wav'), isFalse);
  });

  testWidgets('🚨F-589: a carried row says nothing of where its file lay — '
      'a linked row does, on hover', (tester) async {
    // 유저 2026-11-13: 「품었는데 이거 필요한지?」 — nothing reads a carried
    // file's first place again.
    const clap = 'C:/snd/clap.wav';
    await _pump(
      tester,
      _Callbacks()..existingPaths = {foot, clap},
      assets: [
        MediaAsset(
          path: foot,
          name: 'foot.wav',
          carriedAs: (token: mediaCarryNamed(foot, 'c1'), modified: null),
        ),
        MediaAsset(path: clap, name: 'clap.wav'),
      ],
    );
    Finder hoverOf(String path) => find.byWidgetPredicate(
      (widget) => widget is AppTooltip && widget.message == path,
    );

    expect(
      hoverOf(clap),
      findsOneWidget,
      reason: '⛔premise: a linked file still says where it lies',
    );
    expect(hoverOf(foot), findsNothing);
    expect(
      find.textContaining(foot),
      findsNothing,
      reason: 'nor on its line, where nothing else is known of it yet',
    );
  });

  testWidgets('🗣️a linked row\'s hover says the real path whole, the '
      'user\'s home and all', (tester) async {
    // Card the-failed-copy-picker-and-file-errors-show-the-users-folder-Q1
    // = c (유저 2026-12-15: 「디버그창만 접음」) — of the paths shown as
    // information only the debug window's maps rows write the home `~`.
    // The home is named, so the premise below holds on every machine — not
    // only where the machine's home is set (검증/메인PC 2026-12-16).
    debugHomesInstead = ['/home/someone'];
    addTearDown(() => debugHomesInstead = null);
    final clip = MediaAsset(
      path: '/home/someone/Videos/clip.mp4',
      name: 'clip.mp4',
    );
    expect(
      homeFolded(clip.path),
      isNot(clip.path),
      reason: '⛔premise: a fold would change it',
    );
    await _pump(
      tester,
      _Callbacks()..existingPaths = {clip.path},
      assets: [clip],
    );

    expect(
      find.byWidgetPredicate(
        (widget) => widget is AppTooltip && widget.message == clip.path,
      ),
      findsOneWidget,
    );
  });

  testWidgets('🎯F-589-Q1: a carried row shows the date its carry recorded, '
      'not its original\'s now — a linked row its file\'s', (tester) async {
    // 유저 2026-11-14: 「품을 때의 날짜를 적어 두고 그것을 띄운다」.
    const clap = 'C:/snd/clap.wav';
    const bell = 'C:/snd/bell.wav';
    await _pump(
      tester,
      _Callbacks()..existingPaths = {foot, clap, bell},
      assets: [
        MediaAsset(
          path: foot,
          name: 'foot.wav',
          carriedAs: (
            token: mediaCarryNamed(foot, 'c1'),
            modified: DateTime(2026, 9, 2, 8, 15),
          ),
        ),
        MediaAsset(path: clap, name: 'clap.wav'),
        MediaAsset(
          path: bell,
          name: 'bell.wav',
          carriedAs: (token: mediaCarryNamed(bell, 'c1'), modified: null),
        ),
      ],
      // What each original says now — edited after the carry, all three.
      modifiedTimes: {
        foot: DateTime(2026, 11, 13, 19, 41),
        clap: DateTime(2026, 11, 12, 7, 5),
        bell: DateTime(2026, 11, 11, 23, 59),
      },
    );

    expect(find.textContaining('09-02 08:15'), findsOneWidget);
    expect(find.textContaining('11-13 19:41'), findsNothing);
    expect(find.textContaining('11-12 07:05'), findsOneWidget);
    expect(
      find.textContaining('11-11 23:59'),
      findsNothing,
      reason: 'a carry that recorded no date shows none, not the original\'s',
    );
  });

  testWidgets('the row drags its chip from the POINTER', (tester) async {
    // 🚨Not a look: the drop targets are handed `details.offset`, which is
    // the pointer MINUS this anchor, and it is the only position they get.
    // Anchored to the child — the default — a drop on a timeline layer row
    // would name a frame up to this row's width off, silently, because the
    // grab happened somewhere inside a 260px row.
    await _pump(
      tester,
      _Callbacks()..existingPaths = {foot},
      assets: [MediaAsset(path: foot, name: 'foot.wav')],
    );

    final draggable = tester.widget<Draggable<MediaAssetDragData>>(
      find.byKey(const ValueKey<String>('media-asset-row-$foot')),
    );
    expect(draggable.dragAnchorStrategy, same(pointerDragAnchorStrategy));
  });

  testWidgets('F-126: a pen lifts a row on its FIRST move, even where the '
      'list scrolls', (tester) async {
    // 유저 2026-09-13 (F-126): a drag source starts for a pen the way it does
    // for a mouse. Thirty rows overflow the panel, so the list's scroller is
    // in the arena — a Draggable alone in it wins by default and would prove
    // nothing.
    await _pump(
      tester,
      _Callbacks(),
      assets: [
        for (var i = 0; i < 30; i += 1)
          MediaAsset(path: 'C:/snd/s$i.wav', name: 's$i.wav'),
      ],
    );

    // F-702-Q5: what is picked lifts — and a press picks it.
    await tester.tap(find.text('s0.wav'), kind: PointerDeviceKind.stylus);
    await tester.pump(const Duration(milliseconds: 500));
    final pen = await tester.startGesture(
      tester.getCenter(
        // On its name, which stays in view however wide the line runs.
        find.text('s0.wav'),
      ),
      kind: PointerDeviceKind.stylus,
    );
    await tester.pump();
    expect(
      find.byType(AnsweredDragChip),
      findsNothing,
      reason: 'fixture premise: a press alone lifts nothing',
    );
    await pen.moveBy(const Offset(2, 0));
    await tester.pump();
    expect(find.byType(AnsweredDragChip), findsOneWidget);

    await pen.up();
    await tester.pumpAndSettle();
  });

  // I-212 (유저 2026-12-10): on the pool's sill, in the open door's glyph
  // (I-212-Q3: 「둘 다 파일 열기」). ↩️An accent ＋ on a row over the files.
  testWidgets('the import button asks for the import WINDOW, not a picker '
      '— from the sill, in the open door', (tester) async {
    // It used to open an OS picker here and copy whatever came back. The
    // pool now asks its host to open the one import window, which is
    // where copy-or-reference and multi-select live.
    var asked = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: mediaPoolImportButton(onPressed: () => asked += 1),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey<String>('media-import-button')));
    await tester.pumpAndSettle();

    expect(asked, 1);
    expect(
      tester
          .appIconButton(
            find.byKey(const ValueKey<String>('media-import-button')),
          )
          .icon,
      Icons.file_open_outlined,
    );
    // Named as that window is — not 「오디오 불러오기」, from when the pool
    // held sound only (유저 10-09).
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('media-import-button')),
        matching: find.tooltipSaying(AppText.strings.imImport),
      ),
      findsOneWidget,
    );
  });

  testWidgets('rename flows through the dialog — the NAME only, with the '
      'extension beside the field (유저 2026-09-12)', (tester) async {
    final callbacks = _Callbacks()..existingPaths = {foot};
    await _pump(
      tester,
      callbacks,
      assets: [MediaAsset(path: foot, name: 'foot')],
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('media-asset-menu-$foot')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('media-asset-menu-rename')),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey<String>('media-rename-extension')),
          )
          .data,
      '.wav',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('media-rename-field')),
      '발소리',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('media-rename-save-button')),
    );
    await tester.pumpAndSettle();

    expect(callbacks.renamed, [(foot, '발소리')]);
  });

  testWidgets('pool-name: a row shows the NAME and the EXTENSION apart — the '
      'name is what gets cut short, the extension never is', (tester) async {
    const street = 'C:/bg/street.png';
    await _pump(
      tester,
      _Callbacks()..existingPaths = {street},
      assets: [MediaAsset(path: street, name: '거리')],
    );

    expect(find.text('거리'), findsOneWidget);
    expect(find.text('.png'), findsOneWidget);
  });

  testWidgets('relink picks the new file', (tester) async {
    const moved = 'C:/snd/moved/foot.wav';
    final callbacks = _Callbacks();
    await _pump(
      tester,
      callbacks,
      assets: [MediaAsset(path: foot, name: 'foot.wav')],
      picker: () async => moved,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('media-asset-menu-$foot')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('media-asset-menu-relink')),
    );
    await tester.pumpAndSettle();

    expect(callbacks.relinked, [(foot, moved)]);
  });

  testWidgets('open in viewer: the row menu item and a double-click both '
      'hand the asset out', (tester) async {
    final callbacks = _Callbacks()..existingPaths = {foot};
    await _pump(
      tester,
      callbacks,
      assets: [MediaAsset(path: foot, name: 'foot.wav')],
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('media-asset-menu-$foot')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('media-asset-menu-open')),
    );
    await tester.pumpAndSettle();
    expect(callbacks.opened.map((asset) => asset.path), [foot]);

    await tester.tap(find.text('foot.wav'));
    await tester.pump(kDoubleTapMinTime);
    await tester.tap(find.text('foot.wav'));
    await tester.pumpAndSettle();
    expect(callbacks.opened, hasLength(2));
  });

  Future<void> pickRemove(WidgetTester tester) async {
    await tester.tap(
      find.byKey(const ValueKey<String>('media-asset-menu-$foot')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('media-asset-menu-remove')),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('remove: a file nothing uses goes without a question', (
    tester,
  ) async {
    final callbacks = _Callbacks();
    await _pump(
      tester,
      callbacks,
      assets: [MediaAsset(path: foot, name: 'foot.wav')],
    );

    await pickRemove(tester);

    expect(callbacks.removed, [foot]);
    expect(
      find.byKey(const ValueKey<String>('media-remove-in-use-dialog')),
      findsNothing,
    );
  });

  testWidgets('🚨F-118: removing a file in use ASKS first, with the uses in '
      'its fold — cancel keeps the file, confirm removes it', (tester) async {
    final callbacks = _Callbacks()
      ..uses = {
        foot: ['C1 · walk', 'Video · S1 · foot.wav'],
      };
    await _pump(
      tester,
      callbacks,
      assets: [MediaAsset(path: foot, name: 'foot.wav')],
    );

    await pickRemove(tester);
    expect(
      find.byKey(const ValueKey<String>('media-remove-in-use-dialog')),
      findsOneWidget,
    );
    expect(find.text(AppText.strings.mediaRemoveInUse), findsOneWidget);
    expect(callbacks.removed, isEmpty, reason: 'nothing goes before a yes');
    expect(find.text('C1 · walk'), findsNothing, reason: 'the fold is shut');
    await tester.tap(
      find.byKey(const ValueKey<String>('app-notice-details-toggle')),
    );
    await tester.pumpAndSettle();
    expect(find.text('C1 · walk'), findsOneWidget);
    expect(find.text('Video · S1 · foot.wav'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey<String>('media-remove-in-use-cancel-button')),
    );
    await tester.pumpAndSettle();
    expect(callbacks.removed, isEmpty);

    await pickRemove(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('media-remove-in-use-confirm-button')),
    );
    await tester.pumpAndSettle();
    expect(callbacks.removed, [foot]);
  });

  testWidgets('🚨F-118: 쓰는 곳 opens WHERE the file is used — the list '
      'open, because the list is what was asked for', (tester) async {
    final callbacks = _Callbacks()
      ..uses = {
        foot: ['C1 · walk'],
      };
    await _pump(
      tester,
      callbacks,
      assets: [MediaAsset(path: foot, name: 'foot.wav')],
    );

    await _openUses(tester, foot);

    expect(
      find.byKey(const ValueKey<String>('media-asset-uses-notice')),
      findsOneWidget,
    );
    expect(find.text('C1 · walk'), findsOneWidget);
  });

  testWidgets('🗣️Q11: a file of every kind syncs from its uses window\'s '
      '「동기화」 — 쓰는 곳 is the way to where the file is used, '
      'never the sync itself', (tester) async {
    // 유저 2026-11-18 (card 「파일마다 배치 기본값」-Q11): 「쓰는곳이
    // 동기화버튼으로 바뀌던건 없애고 이 방식으로 통일」.
    const still = 'C:/img/bg.png';
    const movie = 'C:/mov/take.mp4';
    final callbacks = _Callbacks()
      ..uses = {
        foot: ['C1 · walk'],
        still: ['C2 · BG'],
        movie: ['C3 · take'],
      };
    final synced = <String>[];
    await _pump(
      tester,
      callbacks,
      assets: [
        MediaAsset(path: foot, name: 'foot.wav'),
        MediaAsset(path: still, name: 'bg.png'),
        MediaAsset(path: movie, name: 'take.mp4'),
      ],
      onSync: (asset) => synced.add(asset.path),
    );
    final uses = find.byKey(const ValueKey<String>('media-asset-uses-notice'));
    final sync = find.byKey(const ValueKey<String>('media-asset-uses-sync'));
    for (final path in [foot, still, movie]) {
      await tester.tap(find.byKey(ValueKey<String>('media-asset-menu-$path')));
      await tester.pumpAndSettle();
      expect(
        _menuItem(tester, 'media-asset-in-use-$path').icon,
        Icons.link,
        reason: path,
      );
      final before = [...synced];

      await tester.tap(
        find.byKey(ValueKey<String>('media-asset-in-use-$path')),
      );
      await tester.pumpAndSettle();
      expect(uses, findsOneWidget, reason: path);
      expect(synced, before, reason: 'the row opens where, not the sync');

      await tester.tap(sync);
      await tester.pumpAndSettle();
      expect(synced, [...before, path]);
      expect(uses, findsNothing, reason: 'the uses window goes first');
    }
  });

  testWidgets('a pool with no sync leaves 「동기화」 off its uses window', (
    tester,
  ) async {
    final callbacks = _Callbacks()
      ..uses = {
        foot: ['C1 · walk'],
      };
    await _pump(
      tester,
      callbacks,
      assets: [MediaAsset(path: foot, name: 'foot.wav')],
    );

    await _openUses(tester, foot);

    expect(
      find.byKey(const ValueKey<String>('media-asset-uses-notice')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('media-asset-uses-sync')),
      findsNothing,
    );
  });

  // 🗣️I-205 (유저 2026-12-09 「갱신버튼」 — the reference popover's, the
  // same code): a file's line reads it again, dark where it is not there.
  testWidgets('a line reads its file again — the host told which, and the '
      'row dark where the file is not there to be read', (tester) async {
    final dir = Directory.systemTemp.createTempSync('anicel-pool-again');
    deleteAfterSessionEnds(dir);
    final here = '${dir.path.replaceAll(r'\', '/')}/here.png';
    File(here).writeAsBytesSync(const [1]);
    const gone = 'C:/gone/missing.png';
    final asked = <String>[];
    await _pump(
      tester,
      _Callbacks()..existingPaths = {here},
      assets: [
        MediaAsset(path: here, name: 'here'),
        MediaAsset(path: gone, name: 'gone'),
      ],
      onReadAssetAgain: (asset) => asked.add(asset.path),
    );
    const row = ValueKey<String>('media-asset-menu-read-again');
    Future<void> pressOn(String path) async {
      await tester.tap(find.byKey(ValueKey<String>('media-asset-menu-$path')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byKey(row), matching: find.text('Refresh from file')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(row));
      await tester.pumpAndSettle();
    }

    await pressOn(gone);
    expect(asked, isEmpty, reason: 'dark: the file is not there');
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();

    await pressOn(here);
    expect(asked, [here]);
  });

  testWidgets('⛔without a host to read it again, no line offers it', (
    tester,
  ) async {
    await _pump(
      tester,
      _Callbacks(),
      assets: [MediaAsset(path: foot, name: 'foot.wav')],
    );
    await tester.tap(find.byKey(const ValueKey<String>('media-asset-menu-$foot')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('media-asset-menu-read-again')),
      findsNothing,
    );
  });

  // The other half of importing by reference: the row where a user who
  // referenced a file decides the project should own it after all.
  group('keep inside the project file', () {
    Future<void> tapPromote(WidgetTester tester) async {
      await tester.tap(
        find.byKey(const ValueKey<String>('media-asset-menu-$foot')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('media-asset-menu-promote')),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('hands the path to the host and says nothing on success', (
      tester,
    ) async {
      final callbacks = _Callbacks();
      await _pump(
        tester,
        callbacks,
        assets: [MediaAsset(path: foot, name: 'foot.wav')],
      );

      await tapPromote(tester);

      expect(callbacks.promoted, [foot]);
      expect(find.textContaining('Nothing to take in'), findsNothing);
    });

    /// 🪦**This used to assert a REFUSAL NOTICE, and both halves of that
    /// are gone.**
    ///
    /// The notice said「이미 파일 안에 있거나, 항상 참조로 남는 종류
    /// (동영상)」— false since 2026-08-14, when the per-kind ceiling died —
    /// and it existed only to explain a menu item offered on rows that had
    /// nothing to promote. 유저 2026-08-31 reported the wording as a 낡은
    /// 안내창 and asked for the item to go instead: 「그걸 텍스트로 적어두고
    /// 품어진 파일이면 프로젝트 파일에 품기 안뜨도록」.
    ///
    /// So the assertion moved with the design: a carried row does not
    /// OFFER the verb, which is a stronger property than explaining it.
    testWidgets('a carried row does not offer the verb at all', (tester) async {
      final callbacks = _Callbacks();
      await _pump(
        tester,
        callbacks,
        assets: [
          MediaAsset(
            path: foot,
            name: 'foot.wav',
            carriedAs: (token: mediaCarryNamed(foot, 'c1'), modified: null),
          ),
        ],
      );

      await tester.tap(find.byIcon(Icons.more_vert).first);
      await tester.pumpAndSettle();

      expect(
        find.text('Keep inside the project file'),
        findsNothing,
        reason:
            'the row already says「In the project」— an item whose only '
            'possible answer is「nothing to do」is not a verb',
      );
      expect(callbacks.promoted, isEmpty);
    });
  });

  group('what a row says a file costs', () {
    testWidgets('🚨the CONFORM is shown beside the sound', (tester) async {
      // 유저 2026-08-30, answering `conform-in-project`: 「가시화정책에 따라
      // 미디어풀 패널에서 해당파일의 컨폼파일 크기 표시할것」. A conform is
      // several times the sound itself, and until now it was a number only
      // the settings dialog knew — as one lump for the whole container.
      await _pump(
        tester,
        _Callbacks()..existingPaths = {foot},
        assets: [MediaAsset(path: foot, name: 'foot.wav')],
        storedBytes: const {foot: 55 * 1024 * 1024},
        conformBytes: const {foot: 660 * 1024 * 1024},
      );

      expect(find.textContaining('55 MB + 660 MB'), findsOneWidget);
    });

    testWidgets('and a file with no conform says only its own size', (
      tester,
    ) async {
      // ⛔Not a dash, not a zero. Most of the pool is images, and a column
      // that announced「+ 0 KB」on every one of them would be noise about
      // something that does not apply.
      await _pump(
        tester,
        _Callbacks()..existingPaths = {foot},
        assets: [MediaAsset(path: foot, name: 'foot.wav')],
        storedBytes: const {foot: 55 * 1024 * 1024},
      );

      expect(find.textContaining('55 MB'), findsOneWidget);
      expect(find.textContaining('+'), findsNothing);
    });
  });

  /// 🗣️the-shared-context-menu-spreads-to-more-panels (유저 2026-12-03:
  /// 「이 공용 우클릭시스템은 점진적으로 확대하고싶어 … 미디어풀패널에
  /// 도입한다던가」) — a line right-clicked or held opens I-188's press menu.
  group('a line\'s press menu', () {
    const bg = 'C:/pic/bg.png';
    const walk = 'C:/mov/walk.mp4';
    final assets = [
      MediaAsset(path: foot, name: 'foot.wav'),
      MediaAsset(path: bg, name: 'bg.png', kind: MediaAssetKind.image),
      MediaAsset(path: walk, name: 'walk.mp4', kind: MediaAssetKind.video),
    ];

    /// [path]'s ⋯ list as it stands, read by opening it and closing it.
    Future<List<String>> moreRows(WidgetTester tester, String path) async {
      await tester.tap(find.byKey(ValueKey<String>('media-asset-menu-$path')));
      await tester.pumpAndSettle();
      final rows = _menuLine(tester);
      await _closeTheMenu(tester);
      return rows;
    }

    testWidgets('🗣️Q1 · F-693: a right-click on a line opens what its ⋯ '
        'opens — the rows, a rule, then 쓰는 곳; every row the file '
        'pressed', (tester) async {
      await _pump(tester, _Callbacks(), assets: assets);
      final more = await moreRows(tester, foot);
      expect(more, contains('media-asset-menu-rename'), reason: '⛔premise');
      expect(more.sublist(more.length - 2), ['—', 'media-asset-in-use-$foot']);
      expect(_menuLine(tester), isEmpty, reason: '⛔premise: it closed');

      await _rightClick(tester, tester.getCenter(find.text('foot.wav')));

      expect(_menuLine(tester), more);
    });

    testWidgets('🗣️Q4: 「WAV로 내보내기」 stands on a sound and a movie alone '
        '— in the ⋯ and in the press menu, the one list', (tester) async {
      await _pump(tester, _Callbacks(), assets: assets);
      const wav = 'media-asset-menu-export-wav';
      for (final (path, name, sounds) in [
        (foot, 'foot.wav', true),
        (walk, 'walk.mp4', true),
        (bg, 'bg.png', false),
      ]) {
        expect(
          (await moreRows(tester, path)).contains(wav),
          sounds,
          reason: '$name, its ⋯',
        );
        await _rightClick(tester, tester.getCenter(find.text(name)));
        expect(
          _menuLine(tester).contains(wav),
          sounds,
          reason: '$name, its press menu',
        );
        await _closeTheMenu(tester);
      }
    });

    testWidgets('a touch held on a line opens it too, and its 쓰는 곳 is the '
        'mark\'s own row: dark where nothing uses the file, and where '
        'something does, the uses window', (tester) async {
      final callbacks = _Callbacks()
        ..uses = {
          foot: ['C1 · walk'],
        };
      await _pump(tester, callbacks, assets: assets);

      await _hold(tester, tester.getCenter(find.text('bg.png')));
      expect(_menuItem(tester, 'media-asset-in-use-$bg').enabled, isFalse);
      await _closeTheMenu(tester);

      await _hold(tester, tester.getCenter(find.text('foot.wav')));
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is PopupMenuItem<PanelFlyoutItem> &&
              widget.key == const ValueKey<String>('media-asset-in-use-$foot'),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('media-asset-uses-notice')),
        findsOneWidget,
      );
      expect(find.text('C1 · walk'), findsOneWidget);
    });
  });
}

/// The open list as it stands, top to bottom: each row's key, and `—` for a
/// rule.
List<String> _menuLine(WidgetTester tester) => [
  for (final widget in tester.widgetList(
    find.byWidgetPredicate(
      (widget) =>
          widget is PopupMenuItem<PanelFlyoutItem> ||
          widget is PopupMenuDivider,
    ),
  ))
    if (widget is PopupMenuItem<PanelFlyoutItem>)
      widget.value?.keyValue ?? 'heading'
    else
      '—',
];

/// The open list's row [key].
PanelFlyoutItem _menuItem(WidgetTester tester, String key) => tester
    .widgetList<PopupMenuItem<PanelFlyoutItem>>(
      find.byType(PopupMenuItem<PanelFlyoutItem>),
    )
    .map((item) => item.value)
    .nonNulls
    .singleWhere((item) => item.keyValue == key);

Future<void> _rightClick(WidgetTester tester, Offset at) async {
  final hand = await tester.startGesture(
    at,
    kind: PointerDeviceKind.mouse,
    buttons: kSecondaryMouseButton,
  );
  await tester.pump();
  await hand.up();
  await hand.removePointer();
  await tester.pumpAndSettle();
}

/// A finger held at [at] for the long-press time, then let go there.
Future<void> _hold(WidgetTester tester, Offset at) async {
  final hand = await tester.startGesture(at, kind: PointerDeviceKind.touch);
  await holdPastTheLongPress(tester);
  await tester.pump();
  await hand.up();
  await tester.pumpAndSettle();
}

Future<void> _closeTheMenu(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}

/// [path]'s 쓰는 곳, opened from its line's ⋯ — where it stands since F-693.
Future<void> _openUses(WidgetTester tester, String path) async {
  await tester.tap(find.byKey(ValueKey<String>('media-asset-menu-$path')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey<String>('media-asset-in-use-$path')));
  await tester.pumpAndSettle();
}
