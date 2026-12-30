

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/media_asset.dart';

import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/media/media_viewer_tab_host.dart';
import 'package:anicel/src/ui/media/viewer_sound.dart';
import 'package:anicel/src/ui/playback/audio_windowed_upload.dart';
import 'package:anicel/src/ui/widgets/transport_bar.dart';



import 'package:anicel/src/services/media/video_decode_worker.dart';

import '../../helpers/fake_video_backend.dart';
import '../../helpers/recording_viewer_sound.dart';
import '../../helpers/settle_async.dart';

/// 🚨★★★**THE WHOLE TRANSPORT WAITS — SOUND INCLUDED.**
///
/// 유저 2026-08-31 gave this viewer its law: 「유지하지말고 **로드할때까지
/// 멈춰있어야지**」, because a held picture cannot be told apart from a hold
/// the animator DREW. Once a movie plays its soundtrack beside that
/// picture, the law has to reach the sound — the alternative proves it:
/// letting the sound run on while the picture parks means the picture must
/// later CATCH UP by dropping frames, and dropping frames is what the user
/// rejected for this surface in the first place.
///
/// ⚠️This file exists because the bench is BLIND to sound. A widget test
/// never gets an audio device (`audioDeviceUnlessTesting`), so every call
/// the panel makes into [ViewerSound] is a no-op and deleting any of them
/// leaves the rest of the suite green. The panel takes an injectable
/// [ViewerSound] for exactly this — the same seam its file picker has.
///
/// 🪦This file carried a paragraph headed 「WHAT IS STILL NOT MEASURED HERE」
/// for one round: the hold-and-resume needs a document that turns pages AND
/// carries sound, a fake PDF carries none, and a real movie could not be
/// opened on the bench. Half of that was wrong —
/// `debugVideoDecodeBackend` had been there all along. What actually
/// blocked it was `VideoViewerDocument` asking a DIFFERENT object whether a
/// reader existed, so the injected backend was never reached. The
/// capability moved onto the backend and the paragraph is now a test.
void main() {
  late EditorSessionManager session;
  late MediaViewerSlot slot;
  late RecordingViewerSound sound;
  var opens = 0;

  setUp(() {
    session = EditorSessionManager(initialProject: createDefaultProject());
    slot = MediaViewerSlot();
    sound = RecordingViewerSound(session.audioConformStore);
    opens = 0;
  });

  tearDown(() {
    debugVideoDecodeBackend = null;
    slot.dispose();
    session.dispose();
  });

  /// A REAL movie document of [pages] frames at 24fps, decoded by a fake
  /// backend.
  ///
  /// 🚨★★★It was a fake PDF until 2026-09-08, because a movie could not be
  /// opened on the bench at all — and a PDF carries no sound, so the half
  /// of the law about the SOUND could not be reached. See
  /// [FakeVideoBackend].
  /// ⚠️[holdFrom] is set BEFORE the open, not after: the viewer buffers
  /// ahead while the document lands, so a frame held afterwards is already
  /// in the cache and the buffer never runs dry (measured — the first
  /// version of the dry-buffer test below passed nothing because of it).
  Future<FakeVideoBackend> openMovie(
    WidgetTester tester, {
    int pages = 12,
    int? holdFrom,
  }) async {
    opens += 1;
    slot.request.value = null;
    slot.position.value = 0;
    final fake = FakeVideoBackend(frameCount: pages);
    if (holdFrom != null) {
      for (var frame = holdFrom; frame < pages; frame += 1) {
        fake.held.add(frame);
      }
    }
    debugVideoDecodeBackend = fake;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<int>(
            valueListenable: slot.position,
            builder: (context, position, _) => MediaViewerTabHost(
              viewerId: 'media-viewer',
              session: session,
              request: slot.request,
              position: slot.position,
              sound: sound,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    slot.request.value = MediaViewerRequest(
      // A movie, so `mediaKindCanCarrySound` says it can hold a soundtrack.
      path: 'C:/work/clip-$opens.mp4',
      kind: MediaAssetKind.video,
    );
    await settleLoadedPages(tester);
    return fake;
  }

  /// A run's tick at 24fps — the pumped time between real-time rounds, so
  /// the run moves on while the decoder works ([settleAsync]).
  const tick = Duration(milliseconds: 42);

  bool playing(WidgetTester tester) =>
      tester.widget<TransportBar>(find.byType(TransportBar)).playing;

  Future<void> pressPlay(WidgetTester tester) async {
    await tester.tap(
      find.byKey(const ValueKey<String>('media-viewer-transport-play')),
    );
    await tester.pump();
  }

  /// Opens a movie, presses play and lets every page land while no time
  /// passes, so what follows is the clock and never a wait for a page —
  /// the sound has not moved, and the run stands on its first page.
  Future<void> playEveryPageLanded(WidgetTester tester) async {
    final fake = await openMovie(tester);
    await pressPlay(tester);
    await settleAsync(tester, () => fake.asked.contains(11));
    await lendBothClocks(tester, rounds: 5);
    expect(slot.position.value, 0, reason: 'fixture: no sound played yet');
  }

  /// The door itself. ⛔Without this the tests below can pass for the wrong
  /// reason: the play button appears for anything that CARRIES sound, so a
  /// movie that never opened still gets one.
  testWidgets('a movie opens, and its frames are what the viewer pages '
      'through', (tester) async {
    final fake = await openMovie(tester);

    expect(find.text('1 / 12'), findsOneWidget);
    expect(
      fake.asked,
      isNotEmpty,
      reason: 'the viewer asked the backend for a frame — the arm is '
          'reachable on the bench at last',
    );
  });


  testWidgets('pressing play starts the soundtrack', (tester) async {
    await openMovie(tester);
    await pressPlay(tester);

    expect(
      sound.played,
      ['C:/work/clip-1.mp4'],
      reason: '🪦the viewer was completely silent until 2026-09-08 — a movie '
          'turned its pages and its soundtrack was never asked for',
    );
  });

  // playback-waits-for-its-sound (유저 2026-10-16: 「소리가 준비될 때까지
  // 기다린다」): the wait asks the sound as well as the pictures. Every page
  // landed, so only the sound can hold the run — where the pictures are not
  // there yet, they hold it, and a wait that never asked the sound passed
  // (a mutant that unwired it lived, 10-21).
  testWidgets('🚨a movie whose every page has landed still stands for its '
      'sound on its way, and goes on with it from where it stood', (
    tester,
  ) async {
    const look = Duration(microseconds: 16667);
    sound.answers = const OutputComing();
    final fake = await openMovie(tester);
    await pressPlay(tester);
    await settleAsync(tester, () => fake.asked.contains(11));
    await lendBothClocks(tester, rounds: 5);
    for (var i = 0; i < 15; i += 1) {
      await tester.pump(look);
    }

    expect(playing(tester), isTrue, reason: 'a run that waits plays');
    expect(sound.resumes, 0, reason: 'its sound has not come');
    expect(slot.position.value, 0, reason: 'it stands where it was put');

    sound.answers = RecordingViewerSound.armed;
    await tester.pump(look);
    expect(sound.resumedFrom, [0.0], reason: 'the sound started there');
    await pressPlay(tester);
  });

  testWidgets('🚨a buffer that runs dry HOLDS the sound, and refilling '
      'brings BOTH back', (tester) async {
    // Nothing past the first frame will decode: the cushion cannot fill.
    final fake = await openMovie(tester, holdFrom: 1);
    await pressPlay(tester);
    expect(sound.holds, 0, reason: 'fixture: nothing has run dry yet');

    // ⚠️[settleAsync] here too, and that is not a formality: it gives the
    // decodes REAL time to land, so the frames that never arrive are the
    // ones the backend is holding rather than ones a pumped clock could
    // never have delivered anyway. Pumping alone would park this viewer
    // whatever the backend did, and the assertion below would be measuring
    // the bench instead of the law.
    //
    // 🚨And the DEVICE plays on as that time passes ([playOn]): a movie's
    // pictures follow its sound, so a sound standing still would hold the
    // playhead short of the page it parks before — no park, and nothing to
    // measure.
    await settleAsync(
      tester,
      () => sound.holds > 0,
      step: tick,
      everyFrame: () => sound.playOn(tick),
    );

    expect(
      sound.holds,
      greaterThan(0),
      reason: 'the sound parks WITH the picture — 「로드할때까지 멈춰있어야지」 '
          'reaches the soundtrack, or the picture would owe it dropped '
          'frames later',
    );

    // 🚨AND IT STAYS PARKED WHILE THE FRAMES STAY HELD. ⛔The first tick of
    // ANY run parks — the cushion has not filled yet — so asserting a park
    // right after pressing play measures nothing about the buffer. What
    // separates 「waiting for these frames」 from 「waiting once, always」 is
    // that real time passes here and the playhead still does not move.
    //
    // ⛔A WINDOW, not a wait ([lendBothClocks] — its 60 rounds are the ones
    // this watch had before 10-16): a wait for the playhead to move asks for
    // what the law says never comes, and so ran its whole patience, 60
    // seconds, on every run (measured 66.2s for this test, 10-21).
    await lendBothClocks(
      tester,
      rounds: 60,
      step: tick,
      everyFrame: () => sound.playOn(tick),
    );
    expect(
      slot.position.value,
      0,
      reason: 'held frames, held playhead — it did not walk past a frame '
          'that is not there',
    );

    // 🚨★★★**AND IT COMES BACK — TOGETHER.** The cushion refills, the sound
    // resumes from where the picture stands, and the playhead moves again.
    //
    // ⚠️[settleAsync], not more pumping: the refill is an image decode, and
    // a pumped clock never performs one. See that helper for the round this
    // cost.
    fake.held.clear();
    await settleAsync(
      tester,
      () => sound.resumes > 0,
      step: tick,
      everyFrame: () => sound.playOn(tick),
    );

    expect(sound.resumes, greaterThan(0), reason: 'the sound picked back up');
    expect(
      slot.position.value,
      greaterThan(0),
      reason: 'and the picture moved WITH it — 「로드할때까지 멈춰있어야지」 is '
          'a WAIT, and a wait that never ends is not the law either',
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('media-viewer-transport-play')),
    );
    await tester.pump();
  });

  testWidgets('🚨a frame it cannot read is asked for again ONCE A FRAME, '
      'however often the clock looks — not as fast as the decoder can '
      'refuse it', (tester) async {
    // 🪦Measured before the fix, with this exact fixture: `asked` came back
    // `[0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]` — eleven asks for one frame
    // across three ticks. Nothing was throttling it. The failure arm cleared
    // its own marker inside a `setState`, the rebuild asked for the same
    // page again, and that failed again: a loop whose speed was set by how
    // quickly the decoder could say no. On a corrupt frame or a slow decoder
    // that is a pegged CPU under a picture standing still — worst exactly
    // where it can least be afforded ([[old-device-support-policy]]).
    final fake = await openMovie(tester, holdFrom: 1);
    await pressPlay(tester);

    // 🪦FIRST GET TO THE STATE BEING MEASURED, and only with REAL time. A
    // first attempt counted asks straight after the press and measured
    // `asked == [0]` — the read-ahead had not reached the held frame at all,
    // because frame 0's own decode cannot COMPLETE inside the fake-async
    // zone and its marker therefore still said 「asking」. That is the trap
    // [settleAsync]'s header is about, walked into one more time:
    // the number would have been the bench's, not the viewer's.
    await settleAsync(
      tester,
      () => fake.asked.contains(1),
      step: tick,
    );
    expect(
      fake.asked,
      contains(1),
      reason: 'fixture: the read-ahead has to actually reach the held frame '
          'before its retry rate can mean anything',
    );

    final before = fake.asked.length;
    // Ten frames of the movie's own time, looked at sixty times a second —
    // the clock looks at every vsync, two and a half times a frame at
    // 24fps. The fake clock only moves on `pump`, so this is EXACTLY ten
    // frames however long the real waits take.
    const frames = 10;
    const looks = 25;
    await lendBothClocks(
      tester,
      rounds: looks,
      step: const Duration(microseconds: 16667),
    );

    final asks = fake.asked.length - before;
    expect(
      asks,
      lessThanOrEqualTo(frames + 1),
      reason: 'a frame\'s time is the retry clock — a frame that is not '
          'there is asked for at the rate the movie needs it, not at the '
          'rate the clock looks (measured $asks asks over $looks looks: '
          '${fake.asked})',
    );
    // ⛔And not zero either: 「로드할때까지 멈춰있어야지」 is a WAIT, so it has
    // to keep asking. A viewer that gave up would sail through the bound
    // above — this is the half that keeps the resume below possible.
    expect(asks, greaterThan(0), reason: 'it is still trying');
  });

  // board a-start-is-heard-ahead-of-its-first-picture: the look that keeps
  // the sound streaming comes first in a tick, so it is the one that starts
  // a sound armed since — and a start not told when its frame is shown
  // hands no lead, and is heard ahead of its first picture.
  testWidgets('🚨the look that keeps the sound streaming is told when its '
      'frame is shown, as the clock\'s reading is', (tester) async {
    await playEveryPageLanded(tester);
    sound.keptAt.clear();
    for (var i = 0; i < 3; i += 1) {
      await tester.pump(tick);
    }

    expect(sound.keptAt, hasLength(3), reason: '⛔premise: a look a tick');
    expect(sound.keptAt, everyElement(isNotNull));
    expect(
      sound.keptAt,
      everyElement(isIn(sound.askedAt)),
      reason: 'the moment the clock is read at — one moment for a tick',
    );
  });

  testWidgets('🚨a movie\'s pictures keep its SOUND\'s time — and a sound '
      'that ends before them hands the film on to the clock, from where it '
      'ended', (tester) async {
    // The track is half the movie: the device ends six frames in.
    sound.length = 0.25;
    await playEveryPageLanded(tester);

    const look = Duration(microseconds: 16667);
    var looked = 0;
    Future<void> lookOnce() async {
      await tester.pump(look);
      looked += 1;
    }

    // A device that starts a quarter second late — a wireless headset.
    for (var i = 0; i < 15; i += 1) {
      await lookOnce();
    }
    expect(
      slot.position.value,
      0,
      reason: 'the sound has not started, so neither has the picture — a run '
          'on its own clock would be six frames on',
    );

    while (!sound.hasEnded && looked < 100) {
      await lookOnce();
      sound.playOn(look);
    }
    final endedAt = looked;
    while (playing(tester) && looked < endedAt + 100) {
      await lookOnce();
    }

    expect(
      slot.position.value,
      11,
      reason: '🚨it plays on to its last page — read from the sound alone, '
          'the picture stood at the sound\'s end, playing for good',
    );
    expect(
      looked - endedAt,
      greaterThanOrEqualTo(14),
      reason: 'and at its rate: the six frames after the sound ended are a '
          'quarter second, fifteen looks — a clock that kept the time the '
          'device was late would jump to the end',
    );
  });

  testWidgets('🚨a movie whose sound got ahead of its picture — a busy frame '
      '— shows the next page all the same, and its sound is put back to it '
      '(F-364-every-picture-even-when-late-Q1 a)', (tester) async {
    await playEveryPageLanded(tester);
    final resumes = sound.resumes;
    const look = Duration(microseconds: 16667);

    // The device played on through a look the app was half a second late.
    sound.playOn(const Duration(milliseconds: 500));
    await tester.pump(look);

    expect(
      slot.position.value,
      1,
      reason: '유저 2026-10-16: 「재생 전 굽기도 안 건너뛴다(뷰어도)」 — the page '
          'after 0, where the sound is heard at 12',
    );
    expect(sound.resumes, resumes + 1);
    expect(
      sound.resumedFrom.last,
      closeTo(1 / 24, 1e-12),
      reason: '「소리를 그림에 다시 맞춘다」 — the sound put back to the page it '
          'went on onto',
    );

    for (var i = 0; i < 3; i += 1) {
      sound.playOn(look);
      await tester.pump(look);
    }
    expect(slot.position.value, 2, reason: 'and the picture plays on with it');
    expect(sound.resumes, resumes + 1, reason: 'on time: nothing put back');
    await pressPlay(tester);
  });

  testWidgets('🚨a run put back to where its sound is on its way — a long '
      'sound\'s window around there still read — stands there for it, and '
      'goes on with it from there once it has come '
      '(long-sound-windows-are-read-on-the-ui-isolate)', (tester) async {
    await playEveryPageLanded(tester);
    const look = Duration(microseconds: 16667);

    // The device played on through a look the app was half a second late,
    // and the sound around the page the run goes on onto is not held.
    sound.playOn(const Duration(milliseconds: 500));
    sound.answers = const OutputComing();
    await tester.pump(look);
    expect(slot.position.value, 1, reason: 'fixture: put back to page 1');
    expect(
      sound.foundComingAt,
      [closeTo(1 / 24, 1e-12)],
      reason: 'fixture: its sound there is on its way',
    );
    final prepares = sound.prepares;
    final resumes = sound.resumes;

    // A quarter second of looks: six pages of a clock that ran on.
    for (var i = 0; i < 15; i += 1) {
      await tester.pump(look);
    }
    expect(
      slot.position.value,
      1,
      reason: 'it stands where it was put (유저 2026-10-16: 「소리가 준비될 '
          '때까지 기다린다」) — a run that did not wait walks on with no sound, '
          'and nothing asks for it again',
    );
    expect(playing(tester), isTrue, reason: 'a run that waits plays');
    expect(
      sound.prepares,
      greaterThan(prepares),
      reason: 'and asks for its sound again at its looks',
    );
    expect(sound.resumes, resumes, reason: 'nothing started meanwhile');

    sound.answers = RecordingViewerSound.armed;
    await tester.pump(look);
    expect(sound.resumes, resumes + 1, reason: 'it has come');
    expect(
      sound.resumedFrom.last,
      closeTo(1 / 24, 1e-12),
      reason: 'the sound starts where the run stood',
    );
    for (var i = 0; i < 3; i += 1) {
      sound.playOn(look);
      await tester.pump(look);
    }
    expect(slot.position.value, 2, reason: 'and the picture plays on with it');
    await pressPlay(tester);
  });

  testWidgets('🚨a movie whose output goes away under it stands where it is '
      'for another, and goes on with it from there', (tester) async {
    await playEveryPageLanded(tester);
    const look = Duration(microseconds: 16667);
    for (var i = 0; i < 9; i += 1) {
      sound.playOn(look);
      await tester.pump(look);
    }
    final page = slot.position.value;
    expect(page, greaterThan(0), reason: 'fixture: it has got somewhere');
    final resumes = sound.resumes;

    sound
      ..outputGone = true
      ..answers = const OutputComing();
    for (var i = 0; i < 15; i += 1) {
      await tester.pump(look);
    }
    expect(slot.position.value, page, reason: 'it stands');
    expect(playing(tester), isTrue);
    expect(sound.resumes, resumes);

    sound.answers = RecordingViewerSound.armed;
    await tester.pump(look);
    expect(sound.resumes, resumes + 1);
    expect(sound.resumedFrom.last, closeTo(page / 24, 1e-9));
    await pressPlay(tester);
  });

  testWidgets('🚨a movie whose sound is heard pages ahead of its picture at '
      'every start is not put back at every look: the first look after its '
      'clock starts — a press, a clock put back — is the start, not '
      'lateness', (tester) async {
    await playEveryPageLanded(tester);
    await pressPlay(tester);
    // Heard three pages on from wherever the device is put — a frame is
    // shown refreshes after its tick, and the user's correction is on top
    // (`BehindItsClock`).
    sound.lag = -3 / 24;
    final resumes = sound.resumes;
    const look = Duration(microseconds: 16667);

    await pressPlay(tester);
    expect(slot.position.value, 3, reason: 'its first heard page');
    expect(sound.resumes, resumes, reason: 'its start: nothing put back');

    // The app was long: the sound is two pages past the picture.
    sound.playOn(const Duration(microseconds: 83334));
    await tester.pump(look);
    expect(slot.position.value, 4);
    expect(sound.resumes, resumes + 1, reason: 'put back to the page after');

    await tester.pump(look);
    expect(
      sound.resumes,
      resumes + 1,
      reason: 'put back, it is heard pages ahead again at once — and would '
          'be put back at every look',
    );
    expect(slot.position.value, 7, reason: 'its first heard page from there');
    await pressPlay(tester);
  });

  testWidgets('🚨a parked run going on is its clock\'s start, not lateness: '
      'nothing is put back at it, however far the device was handed on', (
    tester,
  ) async {
    final fake = await openMovie(tester, holdFrom: 1);
    await pressPlay(tester);
    await settleAsync(tester, () => fake.asked.contains(1));

    // The device played on a quarter second at once, and the page after 0
    // is not there: the run parks.
    sound.playOn(const Duration(milliseconds: 250));
    await tester.pump(const Duration(microseconds: 16667));
    expect(sound.holds, greaterThan(0), reason: 'fixture: it parked');
    final resumes = sound.resumes;

    fake.held.clear();
    await settleAsync(
      tester,
      () => sound.resumes > resumes,
      step: tick,
    );

    expect(
      sound.resumes,
      resumes + 1,
      reason: 'it went on — and was not put back at the look it went on at',
    );
    await pressPlay(tester);
  });

  testWidgets('🚨a held sound picks up at the page the run goes on onto, as '
      'the canvas\'s does (F-364-every-picture-even-when-late-Q2 a) — '
      '↩️it picked up where the device had been handed to, a latency ahead '
      'of what was heard', (tester) async {
    final fake = await openMovie(tester, holdFrom: 1);
    // What is heard trails what the device was handed by a tenth of a
    // second, as a device's latency does.
    sound.lag = 0.1;
    await pressPlay(tester);
    await settleAsync(
      tester,
      () => sound.holds > 0,
      step: tick,
      everyFrame: () => sound.playOn(tick),
    );
    expect(sound.holds, greaterThan(0), reason: 'fixture: it parked');
    expect(slot.position.value, 0, reason: 'fixture: before page 1');
    expect(
      sound.at,
      greaterThan(1 / 24 + 0.05),
      reason: 'fixture: the device was handed well past page 1',
    );

    fake.held.clear();
    await settleAsync(
      tester,
      () => sound.resumes > 0,
      step: tick,
    );

    expect(
      sound.resumedFrom.last,
      closeTo(1 / 24, 1e-12),
      reason: '유저 2026-10-16: 「캔버스처럼 보이는 그림에서 다시 튼다」 — page 1, '
          'where the picture goes on: nothing heard is skipped',
    );
    await pressPlay(tester);
  });

  testWidgets('stopping the run stops the sound', (tester) async {
    await openMovie(tester);
    await pressPlay(tester);
    final before = sound.stops;

    await tester.tap(
      find.byKey(const ValueKey<String>('media-viewer-transport-play')),
    );
    await tester.pump();

    expect(
      sound.stops,
      greaterThan(before),
      reason: '🧪this is the line the previous round could only write a note '
          'beside: on the bench a sound left playing is invisible, and this '
          'seam is what makes it visible',
    );
  });
}
