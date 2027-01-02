import 'package:flutter_test/flutter_test.dart';

/// 🚨★**THE LEDGER OF FILES WHOSE TESTS LEAVE SCREENS OF THE ENGINE** (card
/// the-prerender-scheduler-rests-a-tile-late-on-ci, 🗣️관제 2026-11-24: 「전
/// 파일에서 남기는 시험의 수 · 이름을 먼저 세어 카드에 적고, 많으면 장부(이유와
/// 함께, 총 개수 고정)로 시작해 줄여 간다. 한 번에 다 고치려 하지 말 것」).
///
/// Each test ends with every screen it made freed (test/flutter_test_config
/// .dart says why). 🔬The first count, 2026-11-24, every file: 163 files
/// leave some — 106 of a shot, 42 of a lay, 14 both — and one more, the
/// eraser's block file, of its view (red then for another reason, and
/// left out). Counted again once each test waited for the GPU to finish
/// before it was asked (the config says why), the same day: 42 of the 56
/// files that left a lay left none — 124 files, 14 of them leaving a lay.
/// ↩️Counted once more on master 7f1974785, the same day: the eraser's
/// file leaves none, and the brush switch's file leaves a live cel's — 125
/// files. ↩️That live cel's screen was a red test's (2026-11-25): the
/// envelope's switch was 954 pixels off on Impeller then, and a test that
/// fails keeps its widget tree up — flutter_test takes the tree down only
/// after a pass (its binding's `_runTestBody`) — so what its widgets free
/// as they go is asked unfreed. Green since fde9a96ef, the file leaves
/// none — 124 (forced red again, it lists that screen once more).
/// ↩️2027-01-02, three of the fourteen that left a lay leave none — 122: two
/// never ended the sessions they made. The wide check was red that morning in
/// four files of one bundle, each holding a picture laid for a session of the
/// file before them. The eleven others are widget tests, and leave one with
/// their sessions ended too.
/// ⚠️A file whose tests are red is not counted here: its red is the reason.
/// A file here declares which it leaves
/// ([itsTestsLeaveScreensOfTheEngine]); a screen of another kind is red
/// in it as anywhere. The total is pinned
/// (test/architecture/a_file_leaves_screens_only_by_the_ledger_test.dart):
/// a file taken out lowers it, and one is put in only with its kind's
/// reason and who takes it out.
enum ScreensLeft {
  /// A shot's picture — a storyboard cell's, a media raster's
  /// (frame_shots.dart, `frameOnTheEngine`'s one shot, `_oneShot`): it
  /// makes its screen and frees it after the compose's answer. A widget
  /// test ended first; its fake clock's zone runs no more, and the
  /// `finally` that frees it never runs. ✅What took one file out (the
  /// spilled sound's): wait for the panel's pictures before the test ends
  /// (test/helpers/until_the_panel_pictures_land.dart).
  ofAShot('_oneShot.showOn'),

  /// A picture the session's store laid (engine_frame_picture_store.dart,
  /// `_lay`): kept by a store whose session the test never ends. ↩️Or its
  /// lay was still on the GPU when the test was asked — till each test
  /// waited for the GPU first, which a lay hears in no one's zone.
  ofALay('EngineFramePictureStore._lay');

  const ScreensLeft(this.madeIn);

  /// The frame of where a screen of this kind was made.
  final String madeIn;
}

Set<ScreensLeft> _leftHere = const {};

/// What the file running now declared its tests leave.
Set<ScreensLeft> get screensThisFileLeaves => _leftHere;

/// Declares that the tests of the file this is called in leave screens of
/// [kinds]: the first line of its `main`.
void itsTestsLeaveScreensOfTheEngine(Set<ScreensLeft> kinds) {
  setUpAll(() => _leftHere = kinds);
  tearDownAll(() => _leftHere = const {});
}
