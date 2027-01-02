import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/native/app_gpu_engine.dart'
    show
        AppKernels,
        debugAppGpuEngineAskedFor,
        debugAppGpuEngineDone,
        debugAppGpuEngineOpensWithin,
        debugAppShaderFolder,
        debugOpenAppGpuEngineHere,
        debugTakeAppGpuEngineNoted;
import 'package:anicel/src/native/gpu_adapter_choice.dart';
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/native/share_sheet.dart';
import 'package:anicel/src/services/import/cel_picture.dart'
    show debugPictureSideLimit;
import 'package:anicel/src/services/cut_frame_composite_plan.dart'
    show debugCheckFilmRowsKept;
import 'package:anicel/src/services/memory_allowance.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/persistence/open_project_file.dart';
import 'package:anicel/src/services/persistence/app_support_path.dart';
import 'package:anicel/src/services/persistence/scratch_file.dart';
import 'package:anicel/src/services/persistence/session_scratch.dart';
import 'package:anicel/src/services/persistence/app_documents.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/photo_picker.dart';
import 'package:anicel/src/services/persistence/provider_documents.dart';
import 'package:anicel/src/ui/brush/brush_stroke_preview_cache.dart'
    show BrushStrokePreviewCache;
import 'package:anicel/src/ui/dialogs/folder_pick_flow.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart';
import 'package:anicel/src/ui/panel_signatures.dart'
    show debugCheckPanelSignatures;
import 'package:anicel/src/ui/playback/frame_pictures.dart'
    show debugCheckFrameStanding;
import 'package:anicel/src/ui/playback/frame_wait_mark.dart';
import 'package:anicel/src/ui/text/word_bake.dart' show BakedWords;
import 'package:anicel/src/ui/timeline/timeline_grid_tile_store.dart';

import '../tool/machine_cache.dart';
import 'helpers/a_shown_surface.dart';
import 'helpers/screens_left_of_the_engine.dart';
import 'helpers/temp_dir.dart';
import 'helpers/the_coordinators_stand_ins.dart';
import 'helpers/the_apps_engine_let_go.dart' show theAppsEngineLostAndLetGo;

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // 🚨★★★**THE RUN'S TEMP IS ITS OWN, AND IT IS EMPTY WHEN THE RUN ENDS**
  // (2026-10-08). FIRST, before anything below asks for a temp path: from
  // here on `Directory.systemTemp` answers a folder of this file's own —
  // see `giveTheRunItsOwnTemp` — and the last `tearDownAll` at the bottom
  // asks what is still in it.
  final temp = giveTheRunItsOwnTemp();
  _documents = '${temp.path.replaceAll('\\', '/')}/qa_test_docs';
  // What a file starts from ([startATestFile]) — and a bundle's entry sets
  // it again as each of its files starts.
  startATestFile();
  // 🚨★★★**ONE PROCESS HOLDS ONE PROJECT FILE OPEN, AND A TEST CORPUS
  // MAKES A NEW PROJECT PER TEST.** A file-backed cel reads through
  // [OpenProjectFile], which keeps the `.anicel` open for the next read;
  // on Windows that also stops the folder holding it from being deleted.
  // In the app that IS the feature — the project cannot be pulled out
  // from under the session drawing into it — and the release point is the
  // whole-store swap that opening the next project performs. A test drops
  // its store on the floor instead, and Dart has no destructor.
  //
  // 🚨**REGISTERED AS AN `addTearDown` FROM A `setUp`, AND THE ORDERING IS
  // THE WHOLE POINT.** package:test runs every `addTearDown` callback
  // before any `tearDown`. Written as a plain `tearDown` here this is the
  // OUTERMOST one, so it ran dead last — after each suite's own
  // `tearDown(() => deleteTempQuietly(directory))`, which is the
  // exact line it exists to unblock (five suites failed that way with
  // errno 32). Registered from `setUp` it lands in the earlier phase and
  // gets there first.
  //
  // ⛔**What it still cannot reach**: a suite that registers its delete
  // with `addTearDown` INSIDE the test. Those run in reverse registration
  // order, so a later registration runs earlier, and ours — registered in
  // `setUp`, before the body — is last again. That shape needs the release
  // in the same callback: `deleteAfterSessionEnds` in
  // `test/helpers/project_scratch_folder.dart`.
  setUp(() => addTearDown(OpenProjectFile.instance.releaseAll));
  // Before the file's own setUps, so what one of them installs stands.
  setUp(standInForTheFileCoordinator);
  // 🚨**AN ERROR THE DEVICE RAISED THAT NO JOB WAS REFUSED BY IS THE
  // TEST'S** (🗣️관제 2026-11-11: 「기록된 오류가 남아 있으면 시험이 끝날 때
  // 빨개지는 장치를 같이 둬라」). ↩️Till the device-loss lane such an error
  // ended the process where it was raised — wgpu's own handler panics —
  // and that was the alarm. The engine notes it now and fails the next job
  // that waits (rust/src/device.rs, `Refusals`), so a test on a way that
  // never waits would end green with it noted. Asked as each test ends,
  // and TAKEN: the test that raised it is the red one, and the next test's
  // first wait is not failed by it.
  //
  // ⚠️The first `tearDown` here, so the last one run — package:test runs
  // them in reverse — and what the two below let go of is asked for too.
  tearDown(() {
    expect(
      debugTakeAppGpuEngineNoted(),
      isNull,
      reason:
          'the GPU device raised an error that no job of this test was '
          'refused by: the way that raised it never waits for the device, '
          'and the app would go on as if it had worked',
    );
  });
  // 🚨**THE THREAD A TEST'S FRAMES ARE BUILT ON TAKES NO GPU DEVICE IN
  // HAND** (🗣️유저 2026-11-13, H57-Q1: 「C · 합성 전체를 엔진 스레드로 — 이게
  // 가장 근본/구조적인 해결같은데 맞나?」 · 「근본/구조적 해결을 원해. 작업이
  // 크더라도」): a verb's body runs on the engine's thread, whatever
  // thread calls the verb (rust/src/device.rs, `EngineThread`, has what
  // the UI thread paid in the device: 🔬32–55 ms each time the allocator
  // made a block under a buffer it asked for, Surface Pro 11). Asked of
  // this thread as each test ends — every test's frames are built on it:
  // a verb whose body is left on its caller's is red in the first test
  // that calls it, and in no test after for that call.
  //
  // 🚨**AND A TEST ENDS WITH EVERY SCREEN IT MADE FREED** (card
  // the-prerender-scheduler-rests-a-tile-late-on-ci, 2026-11-24): the app's
  // engine is the process's, so a screen a test left kept its tiles for
  // every file after it in a bundle — counted by their picture stores'
  // budgets (`EnginePictures.unownedPictureBytes`), red 5 of 5 in the
  // bundle CI ran and green alone. Asked after the file's own tearDowns,
  // and after the widget tree a test pumped is taken down — a screen its
  // widgets free as they go is freed by then. Red is the test that left it:
  // the screens it MADE are asked, and where each was made is told. A file
  // of the ledger leaves the kinds it declares
  // (test/helpers/screens_left_of_the_engine.dart). Asked once the GPU has
  // finished what the test handed it: a picture a store laid on the
  // engine's clock lands by then, and is freed where its store was let go
  // of meanwhile. ↩️Asked at once till 2026-11-24's second count, a lay
  // still on its way was red or not by how soon its GPU answered — six
  // files of the first count left none in the second, and one never seen
  // before left one.
  //
  // ⛔Not of a test that failed of itself (card a-failed-test-is-also-told-
  // it-left-screens, 2027-01-01): flutter_test leaves its tree up ("we
  // leave everything alone so that we don't cause more spurious errors",
  // its binding's `_runTestBody`), and with it the screens the tree frees
  // as it goes. ↩️Asked all the same, what was told last was the screens —
  // and read as why it was red.
  var failedOfItself = false;
  final tellWhy = reportTestException;
  reportTestException = (details, description) {
    failedOfItself = true;
    tellWhy(details, description);
  };
  var enteredBefore = 0;
  var madeBefore = GpuScreen.debugMade;
  tearDown(() async {
    final keepsItsTree = failedOfItself;
    failedOfItself = false;
    await debugAppGpuEngineDone();
    final entered = debugDeviceEnteredHere - enteredBefore;
    enteredBefore += entered;
    final left = [
      for (final made in GpuScreen.debugUnfreedSince(madeBefore))
        if (!screensThisFileLeaves.any((kind) => '$made'.contains(kind.madeIn)))
          made,
    ];
    madeBefore = GpuScreen.debugMade;
    expect(
      entered,
      0,
      reason:
          'this thread took the GPU device in hand: a verb of the '
          'engine\'s ran its body here, not on the engine\'s thread',
    );
    if (keepsItsTree) {
      return;
    }
    expect(
      [for (final made in left) _whereMade(made)],
      isEmpty,
      reason:
          'this test left screens of the engine unfreed: their tiles stay '
          'for every test after it in the process',
    );
    expect(
      GpuSheets.debugLive,
      0,
      reason:
          'this test left a view\'s sheets unfreed: the tiles they were '
          'laid from stay for every test after it in the process',
    );
  });
  // 🚨**THE TIMELINE TILE STORE IS ONE PER PROCESS**, and a raster a test
  // queued drained inside the NEXT test — against the earlier test's
  // painter and resolvers, in the next test's zone (2026-09-26: a rows test
  // failed on a raster the test before it had queued). A test ends with
  // the store empty; the drain it scheduled then finds nothing.
  tearDown(TimelineGridTileStore.instance.clear);
  // So are the words its tiles are baked from: one a test baked stood
  // baked in every test after, where a span that was to wait for it was
  // baked in its ask ([TimelineGridTileStore.debugForgetEveryWord] has the
  // measurement).
  tearDown(TimelineGridTileStore.instance.debugForgetEveryWord);
  // So are the baked words, and a bake a test left in flight never lands
  // in the next: its word stood waited for in every test after
  // ([BakedWords.forgetEveryBake] has the measurement).
  tearDown(BakedWords.instance.forgetEveryBake);
  // So are the brush swatches, and their queue: a bake a test left in
  // flight held every later bake of the process behind it
  // ([BrushStrokePreviewCache.forgetEveryBake] has the measurement).
  tearDown(BrushStrokePreviewCache.instance.forgetEveryBake);
  // So is the allowance's factor, and a session sets it as it is made — to
  // what this machine's RAM gives the automatic allowance, not 1: a budget
  // a later test made on its own then held that many times its share and
  // let nothing go (🔬card bundled-files-find-stores-left-behind,
  // 2026-11-22: 4.24 on the main PC, the viewer's four pages read as
  // 1,138,111,174 bytes). A test ends with the allowance a process starts
  // with.
  tearDown(() => MemoryAllowance.factor.value = 1);
  // The surfaces the grids' screens opened on ([startATestFile]) go as
  // each test does.
  tearDown(_freeScreenSurfaces);
  // 🚨★★★**THE RUN ENDS THE WAY THE APP'S RUN ENDS, AND THEN IT IS ASKED
  // WHAT IT LEFT** (2026-10-08). Registered BEFORE the file declares a
  // single test, so it is the root group's LAST `tearDownAll` — package:test
  // runs them in reverse — and every cleanup a file wrote has run by then.
  //
  // First the run lets go the way the app does on a normal exit: the
  // project file, then this run's room in the container
  // (`SessionScratch.deleteThisRunsFolder` — its lock file is held open for
  // the whole run, and Windows will not delete a folder with an open file
  // in it). Then the two stand-ins this run made for the user's own folders
  // go: the Documents home above, and the container
  // (`testContainerFolder`). Whatever is still in the run's temp after that
  // was left behind by a test or by the code it drove, and the file is red
  // for it — after the folder is removed anyway, so a red run does not
  // leave it on the machine either.
  tearDownAll(() async {
    OpenProjectFile.instance.releaseAll();
    SessionScratch.deleteThisRunsFolder();
    deleteTempQuietly(Directory(_documents));
    deleteTempQuietly(Directory(testContainerFolder()));
    final left = await whatTheRunLeftIn(temp);
    deleteTempQuietly(temp);
    expect(
      left,
      isEmpty,
      reason:
          'whatever this file — or the code its tests drive — makes under '
          'Directory.systemTemp has to be gone when its tests are: delete '
          'it with deleteTempQuietly or deleteAfterSessionEnds, and let go '
          'of what still holds it first',
    );
  });
  await testMain();
}

/// The Documents home a test stands in for the user's: in the run's own
/// temp ([testExecutable]).
late final String _documents;

/// Where a screen a test left was made: the app's frames of [made].
String _whereMade(StackTrace? made) => [
  for (final frame in '$made'.split('\n'))
    if (frame.contains('package:anicel/')) frame.trim(),
].join(' ← ');

/// Corpus-wide input baseline (UI-R22F #1).
///
/// The PRODUCT default is touch-scrolls-ON (finger pans scroll the
/// timeline; the edit gestures release touch). The test corpus, though,
/// was written under the R17-⑥ touch-as-pen contract — `tester.drag`
/// and `startGesture` default to [PointerDeviceKind.touch] — so every
/// file starts from OFF here and suites that assert the ON behavior
/// (touch scrolling, touch released by edit gestures) opt in explicitly.
///
/// Tests that flip the value themselves must tearDown-reset to THIS
/// baseline (`AppInputSettings.testCorpusBaseline`), not to the
/// product default `AppInputSettings()`.
///
/// 🎯WHAT A TEST FILE STARTS FROM, IN ONE CODE (card
/// bundled-files-read-timeline-values-left-behind, 타임라인/콘티 →
/// 보드/인프라 2026-11-23): set before a file declares a test, and in a
/// bundle (tool/test_bundles.dart) again as each file's group starts —
/// [testExecutable] wraps an entry once, and each file after the first had
/// started from what the one before it left. 🔬A block warning's file was
/// red behind a row file that ends on the product's input default — a
/// touch drag scrolled — and green with the values set again.
/// ⛔A value a file starts from is set here, not in [testExecutable]:
/// there it is an entry's, once.
void startATestFile() {
  // The GPU engine opens on the first adapter: no Flutter names one here.
  // ⛔Nothing opens it now — a file that never asks for the engine opens no
  // device (app_gpu_engine.dart) — and nothing stands in for it: a test that
  // needs it and gets none fails. Named, not imported: it was to keep the
  // config from the engine, which it reaches all the same since Q24
  // (gpu_adapter_choice.dart says why, and why that is the law).
  debugGpuAdapterChoice = GpuAdapterChoice.first;
  // 🚨A FILE STARTS WITH NO APP ENGINE ASKED FOR, AS A FILE ALONE DOES (card
  // bundled-files-run-the-gpu-device-out, 공통 · 보드/인프라 2026-11-23,
  // carried here 11-24) — neither one whose device is gone nor one that
  // stands. A file alone starts in a new process, where this lets go of
  // nothing. In a bundle: 🔬a file that lost the app's engine on purpose and
  // ended with it lost (a_lay_the_gpu_did_not_lay_is_answered_with_why) —
  // 「a device that is gone is gone for its process」
  // (the_apps_engine_let_go.dart) — left the files behind it red with 「the
  // graphics device is gone: Destroyed」; and 🔬an engine a file left standing opened the
  // grids' screens of the next (they open only where the app has an engine
  // — engine_screen_texture.dart, `_toOpen`):
  // the_link_window_answers_for_cuts_and_rows asked one 26112 px wide behind
  // the_composite_and_the_landing_compile_off_this_isolate, past the
  // device's side, and was green alone. Lost before it is let go: an engine
  // is never closed (letTheGoneAppGpuEngineGo says why), and a lost one's
  // device is destroyed (`Device::destroy`, rust/src/device.rs) — one left
  // open would stand beside the next file's. ⛔Not theAppHasNoEngineYet: its
  // premise `expect` runs outside a test where [testExecutable] calls this.
  // ⛔Not at each test's end: a test may lean on the engine its file's test
  // before it opened or lost.
  if (debugAppGpuEngineAskedFor) {
    theAppsEngineLostAndLetGo();
  }
  // A file starts with no removal handed off before it, as a file alone
  // does (ScratchFile.debugForgetWhatIsLettingGo says why).
  ScratchFile.debugForgetWhatIsLettingGo();
  // Each screen notes where it was made, for what each test is asked of
  // the screens it made as it ends (testExecutable).
  GpuScreen.debugNoteWhereMade = true;
  // 🚨A TEST'S POOL KEEPS TO NO BUDGET BUT ITS OWN, not to the OS's — the
  // machine's VRAM as the other suites beside it leave it — till the test
  // sets one (GpuPool.debugBudgetTillOneIsSet has the law and the reds).
  GpuPool.debugBudgetTillOneIsSet = _noBudget;
  // 🚨EVERY TEST RUN OF A MACHINE KEEPS ITS SHADERS IN ONE FOLDER OF THE
  // MACHINE'S — `<machine cache>/test_shaders`, beside the line's own
  // (tool/machine_cache.dart) — so what one run's engine compiled, the
  // next run's is handed: a file there is used only where all that was
  // asked of the compiler is the same, and is written beside its name and
  // renamed to it, so runs side by side share the folder
  // (rust/vendor/wgpu-hal, compile_cache.rs).
  //
  // A run is a launch, and the container it stands in is new and its own
  // (`testContainerFolder`), so each run compiled every kernel it drew
  // with — on the test's thread, where a pumped clock has them compiled
  // (`AppKernels.debugCompileHere`). 🔬2026-11-13, main PC, eighteen suites
  // on the line (board two-tests-spend-the-wait-windows-minute-under-load):
  // the first drawing of a file stood 39–65 s in five kernels (a Drive
  // project opened in a tab) and 62–64 s in four (two rows merged) — 5–6 s
  // alone — behind a wait of sixty (`waitPatience`): red six times of ten,
  // and 38 and 24 red logs of lanes since 11-10, each the first test of
  // its file. With the folder, the same day and the line as full (nine
  // suites of the run beside nine of another's): the two windows stood
  // 5.9 s and 2.8 s where they had stood 60.8 s and 35.2 s with it empty,
  // and of 296 wait windows one stood past ten seconds, at 11.5, where
  // twenty had — a rasterize's apart, which waits for no kernel (board
  // the-attach-row-bake-test-waits-a-gpu-read-a-frame-under-load).
  // ⚠️What the folder does not change is Dart's own start in a new
  // process. 🔬By thread CPU (보드/인프라 and this lane, 2026-11-13, board
  // a-fresh-test-process-waits-long-for-its-first-frame-at-a-batch-start),
  // the brush library test alone, the folder the run's own and empty and
  // then the machine's and full: its first `pumpWidget` 6.6 s and 5.6 s,
  // 9.0 s and 8.2 s of CPU and none of it an engine thread's; its first
  // round 13.2 s and 1.7 s, 15.8 s and 0.2 s of CPU on the engine's
  // threads. Under eighteen suites the first frame stood 12–48 s, the
  // folder full as well.
  //
  // ⛔Not in the run's temp: the line empties it as each run ends
  // (tool/test_queue.dart, `RunTemp`). ⛔Never the app's own container
  // (`appSupportFilePath`): a test writes nothing among the user's files.
  // A machine that names no cache folder keeps each run's shaders in the
  // run's own container, as all did.
  final machine = machineCacheFolder(Platform.environment);
  debugAppShaderFolder = machine == null ? null : '$machine/test_shaders';
  // A driver's answer is the asking process's own work, and a run at Idle on
  // a full machine has had it past the app's thirty seconds (card
  // an-engine-test-waits-30-s-for-the-adapters-under-load). Within the
  // ninety a test has (dart_test.yaml), so a driver that never answers is
  // still told by name.
  debugAppGpuEngineOpensWithin = const Duration(seconds: 75);
  AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  // The program/notation languages live app-wide too (AppText), so a file
  // that flips them cannot leak into the next one. Tests that flip them
  // WITHIN a file reset per-test themselves.
  AppText.settings.value = const AppLanguageSettings();
  // The app documents home resolves through the channel override, pointed
  // at a sandbox in the run's temp so no test ever writes into the REAL
  // user Documents. 🪦It said 「and with it the Recordings take shelf」 until
  // the shelf was deleted (2026-09-08); what is left here is the PICKER's
  // starting hint, and a sandbox is still what keeps a test from creating
  // `Documents/Anicel` on the developer's machine.
  // Tests that override the path themselves must tearDown-restore the
  // previous value, never null (null falls back to the real home).
  //
  // ⚠️A PATH, made by whatever first asks the home to exist
  // (`ensuredAppDocumentsDirectory`). ↩️It was a folder made here and
  // deleted in a `finally` after `testMain` — which returns once the tests
  // are DECLARED, before one of them has run — so every file that went on
  // to ask for the home made it again, and left it (2026-10-08).
  AppStorage.channelDocumentsPath = _documents;
  // PICK-2: the folder-picker seam is a static, so a file that installs one
  // and forgets to remove it would hand its fake to every file after it.
  // Cleared here rather than trusted to each suite's tearDown.
  FolderPicker.debugFolderPicker = null;
  FolderPicker.debugFilePicker = null;
  // PICK-6: export is the one picker with a side effect on disk (it MOVES
  // the file), so a leaked seam here does more than return a wrong path.
  FolderPicker.debugFileExporter = null;
  FolderPicker.debugDocumentRenamer = null;
  FolderPicker.debugFilesExporter = null;
  FolderPicker.debugSaveDestinationPicker = null;
  FolderPicker.debugOperatingSystem = null;
  FolderPicker.debugBookmarkResolver = null;
  // Here for what a file does before its first test; each test stands them
  // again ([testExecutable]).
  standInForTheFileCoordinator();
  FolderPicker.debugCoordinatedReader = null;
  FolderPicker.debugDownloadRequester = null;
  FolderPicker.debugArrival = null;
  FolderPicker.debugWaitClock = null;
  FolderPicker.debugReadPiece = null;
  // PICK-7: the provider seam and the documents a run has been handed — a
  // working copy left registered would make another suite's file hand
  // itself back to a document that was never there.
  ProviderDocuments.debugReset();
  // I-189: the photo windows' seams, like the pickers' above.
  PhotoPicker.debugWindow = null;
  PhotoPicker.debugLost = null;
  ShareSheet.debugWindow = null;
  // Back to the PRODUCTION default, not to false — a reset that quietly
  // put every test on the other shape would hide the one that ships.
  anicelAlwaysZip64 = true;
  // A lowered limit forces the ZIP64 per-entry shape onto small fixtures;
  // leaked, it would sentinel every entry in every other suite's archives.
  anicelZip64FieldLimit = anicelZip64FieldLimitShipped;
  // A watcher left installed would hear — and hold on to — every later
  // suite's saves.
  anicelDebugWriteWatcher = null;
  // Same hazard, same fix: the flow's platform seam decides whether a pick
  // has to clear Android's storage grant first.
  debugOperatingSystemOverride = null;
  AppStorage.debugAllFilesAccessOverride = null;
  // 🚨SET rather than reset, as is the one after it. Carrying
  // a file secures its bytes in an isolate so a big movie stops freezing
  // the app — as a trimmed file's piece is cut, and a cel still in the file
  // is thawed ahead for playback; a `testWidgets` clock is fake, so awaiting
  // a real isolate is a hang and every voice-take and import widget test
  // stopped at「did not complete」. The same work runs either way and each
  // caller stays async either way, so the ORDER the entrances depend on is
  // unchanged.
  //
  // ⚠️Each worker's road therefore needs a test that turns this back OFF
  // (`debugWorkersRunHere = false` — the staging's, the cut's and the
  // thaw's each have theirs). Deleting one would leave the road production
  // takes there with no coverage at all.
  debugWorkersRunHere = true;
  // The fake clock once more: the side this device's engine hands a picture
  // back at is measured once, through the engine (`pictureSideLimit`), and
  // on a `testWidgets` clock the answer never comes back — not even one
  // already measured (🔬a throwaway probe, 2026-10-20: 16 ms with the real
  // clock lent, then fifty pumps and no answer). Every picture a widget
  // test imported waited behind it, its wait window up for good. So it is
  // named: what the test engine measures, 65536 — it cuts no picture a test
  // makes. A test that stands at another side puts this one back.
  debugPictureSideLimit = 1 << 16;
  // 🚨SET: a frame's key is read once while what its tree reads stays
  // (`FramePictures.treeStamp`) — so every one kept is stacked anew as
  // it is handed out here, and an input of the tree that moves past
  // the stamp throws in whichever test moves it.
  debugCheckFrameStanding = true;
  // 🚨SET: the film hands a row's own nodes on across an edit while it
  // reads all it read (`filmTreeOf`) — so every one handed on is resolved
  // anew as it is handed out here, and an input of a row the hand-on does
  // not name throws in whichever test moves it.
  debugCheckFilmRowsKept = true;
  // 🚨SET: and a cut's small pictures are told by a signature kept per cut —
  // read anew as each is handed out.
  debugCheckPanelSignatures = true;
  // `flutter test` registers no texture a frame grid's screen could be
  // shown by ([ScreenTexture.debugOnSurface]): where a file opens the GPU
  // engine, each grid's screen opens on a surface of its own, freed as the
  // test ends.
  debugOpenEngineScreen = _screenOnASurface;
  // Kernels compile on this isolate here, as they always did: a widget
  // test's pumped clock lends a compile on another isolate no real time to
  // finish in. The pins of the app's own route ask for it back.
  AppKernels.debugCompileHere = true;
  // And the engine they are compiled on (🗣️a-process-first-test-never-
  // sees-the-canvas-stand-Q1 = 「시험에서는 엔진을 그 자리에서 연다」, 유저
  // 2026-11-20): opened on another isolate, a file's first test asked for
  // it and never had it — 🔬269 of 393 first tests (서피스 11-20) showed no
  // canvas — and a later one had it once real time had passed.
  debugOpenAppGpuEngineHere = true;
  // The same clock once more: a canvas a test stands marks its place while
  // its frame waits for its tools or kernels, for as long as the test
  // settles (`pumpAndSettle`) — the mark turns. The pins of the mark stand
  // it.
  FrameWaitMark.debugStands = false;
  debugLayerOfScreen = screenDrawnAsAPicture;
}

/// The surfaces the grids' screens opened on in this test.

Future<ScreenTexture> _screenOnASurface(
  GpuEngine engine,
  int width,
  int height,
) async {
  final surface = shownSurfaceOf(width, height);
  final id = shownScreens.length + 1;
  shownScreens[id] = surface;
  return shownScreenTextures[id] = ScreenTexture.debugOnSurface(
    surface,
    id: id,
  );
}

void _freeScreenSurfaces() {
  for (final surface in shownScreens.values) {
    surface.free();
  }
  shownScreens.clear();
  shownScreenTextures.clear();
  forgetScreensReadBack();
}

/// The budget a test's pool keeps to in place of the OS's: past any
/// device.
const _noBudget = 0x7fffffffffffffff;
