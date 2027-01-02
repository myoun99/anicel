import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/persistence/app_input_settings_store.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/models/pen_trials.dart';
import '../helpers/project_scratch_folder.dart';
import '../helpers/temp_dir.dart';

/// UI-R22 #6 / UI-R22F #1: ONE owner decides what a touch contact means
/// on the timeline — scroll (the PRODUCT default) or edit (the R17-⑥
/// pen-as-touch contract, the corpus baseline via flutter_test_config).
void main() {
  tearDown(() {
    // Back to the CORPUS baseline (OFF), not the product default.
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  });

  test('the edit device set releases touch exactly when the finger is NOT '
      'the pointer', () {
    // 🚨ONE SWITCH now (유저 2026-08-29): `touchTimelineScroll` is gone and
    // 1핑거 드로잉 answers for it. The corpus baseline draws with one
    // finger, so touch EDITS.
    expect(AppInput.touchDraws, isTrue);
    expect(AppInput.timelineEditPanDevices, contains(PointerDeviceKind.touch));

    // Drawing off: the edit gestures ignore touch — finger pans reach the
    // scroll viewports uncontested.
    AppInput.settings.value = const AppInputSettings(
      touchDragOneFinger: CanvasTouchDragAction.flip,
    );
    expect(
      AppInput.timelineEditPanDevices,
      isNot(contains(PointerDeviceKind.touch)),
    );
    // The pen never leaves the edit set either way.
    expect(AppInput.timelineEditPanDevices, contains(PointerDeviceKind.stylus));
  });

  // 🗣️I-54 (유저 2026-10-16): 「기본값은 십자가로 하잿나」 — and a file written
  // before the choice was there, or naming one this build has not got, reads
  // the crosshair too.
  test('the drawing tools wear the crosshair until the user picks another', () {
    expect(const AppInputSettings().drawingCursor, DrawingCursor.crosshair);
    final before = const AppInputSettings(
      drawingCursor: DrawingCursor.pen,
    ).toJson()..remove('drawingCursor');
    expect(
      AppInputSettings.fromJson(before).drawingCursor,
      DrawingCursor.crosshair,
    );
    expect(
      AppInputSettings.fromJson({
        ...before,
        'drawingCursor': 'laser',
      }).drawingCursor,
      DrawingCursor.crosshair,
    );
    // The corpus was written while the outline was the only cursor.
    expect(
      AppInputSettings.testCorpusBaseline.drawingCursor,
      DrawingCursor.brush,
    );
  });

  // 🗣️I-192 (유저 2026-12-03): 「커서설정쪽에 왼손잡이용 커서 방향 반전
  // 넣고싶음」 — the right hand as the tools have always been held, and a file
  // written before the choice was there, or naming a hand this build has not
  // got, reads it too.
  test('the tools are held in the right hand until the user names the left',
      () {
    expect(const AppInputSettings().cursorHand, CursorHand.right);
    expect(AppInputSettings.testCorpusBaseline.cursorHand, CursorHand.right);
    const left = AppInputSettings(cursorHand: CursorHand.left);
    expect(AppInputSettings.fromJson(left.toJson()), left);
    expect(left, isNot(const AppInputSettings()));
    final before = left.toJson()..remove('cursorHand');
    expect(AppInputSettings.fromJson(before).cursorHand, CursorHand.right);
    expect(
      AppInputSettings.fromJson({...before, 'cursorHand': 'both'}).cursorHand,
      CursorHand.right,
    );
    expect(CursorHand.left.mirrors, isTrue);
    expect(CursorHand.right.mirrors, isFalse);
  });

  // 🗣️F-749-Q2 (유저 2026-12-31): 「처음부터 켜두자」 — and in a file written
  // before the switch was there; one that says off stays off.
  test('a fast stroke is curved until somebody says no', () {
    expect(const AppInputSettings().curvesFastStrokes, isTrue);
    final kept = const AppInputSettings().toJson();
    expect(
      AppInputSettings.fromJson({...kept}..remove('curvesFastStrokes'))
          .curvesFastStrokes,
      isTrue,
    );
    expect(
      AppInputSettings.fromJson({...kept, 'curvesFastStrokes': false})
          .curvesFastStrokes,
      isFalse,
    );
  });

  // 🗣️유저 2026-12-31: 「지금 적용대상만 기본켬이고 그 외는 끔」.
  test("a finger's stroke starts curved on iOS and nowhere else, until "
      'somebody chooses — and a choice is theirs on any device', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    // As a file says nothing of it till then: another device's own answer
    // does not come along in one.
    final unsaid = AppInputSettings.fromJson(const AppInputSettings().toJson());
    final before = AppInputSettings.fromJson(
      const AppInputSettings().toJson()..remove('curvesFingerStarts'),
    );
    for (final platform in TargetPlatform.values) {
      debugDefaultTargetPlatformOverride = platform;
      final here = platform == TargetPlatform.iOS;
      expect(unsaid.fingerStartsAreCurved, here, reason: '$platform');
      expect(before.fingerStartsAreCurved, here, reason: '$platform');
      for (final chosen in [true, false]) {
        final said = const AppInputSettings().copyWith(
          curvesFingerStarts: chosen,
        );
        expect(
          AppInputSettings.fromJson(said.toJson()).fingerStartsAreCurved,
          chosen,
          reason: '$platform',
        );
        expect(
          said.copyWith(touchIgnored: true).fingerStartsAreCurved,
          chosen,
          reason: '$platform',
        );
      }
    }
  });

  // 🗣️I-61-Q3 (유저 2026-10-14): 「기본값은 off」 — and a file written before
  // the switch was there reads it off too.
  test('a finger resting is no stroke\'s Shift until the switch says so', () {
    expect(const AppInputSettings().strokeFingerModifier, isFalse);
    final before = const AppInputSettings().toJson()
      ..remove('strokeFingerModifier');
    expect(AppInputSettings.fromJson(before).strokeFingerModifier, isFalse);
  });

  // 🗣️I-124 (유저 2026-10-22): 「모든 터치입력 무시하는 옵션」 — an option, so
  // the fingers work until the user says otherwise, and a file written
  // before the switch was there reads them working too.
  test('the fingers are heard until the switch says otherwise', () {
    expect(const AppInputSettings().touchIgnored, isFalse);
    final before = const AppInputSettings().toJson()..remove('touchIgnored');
    expect(AppInputSettings.fromJson(before).touchIgnored, isFalse);
  });

  // 🗣️F-769-Q1 (유저 2027-01-01): 0.4 s — and a file written before the time
  // was there reads it so.
  test('fingers rest four tenths of a second till the settings say otherwise', () {
    expect(const AppInputSettings().fingersDecideAfter, 0.4);
    final before = const AppInputSettings().toJson()
      ..remove('fingersDecideAfter');
    expect(AppInputSettings.fromJson(before).fingersDecideAfter, 0.4);
  });

  // 관제 2026-12-26: off as it comes, and thrown in the builds made on this
  // machine alone, till 유저 has drawn with it: 「이 PC 에서 지은 빌드에만 보이고
  // 스토어 · 1117 에서는 켤 수 없음」. ⚖️Of a tablet there is no build but a
  // release's.
  test("🚨 what is tried of the pen on 유저's own screens is to be had in a "
      'build made on this machine and on Windows — in none a release stamped, '
      "nor elsewhere —, and a tablet's on it in any", () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final platform in TargetPlatform.values) {
      debugDefaultTargetPlatformOverride = platform;
      final windows = platform == TargetPlatform.windows;
      final android = platform == TargetPlatform.android;
      final iPad = platform == TargetPlatform.iOS;
      for (final (trial, unstamped, stamped) in [
        (PenTrial.cursorAlong, windows, false),
        (PenTrial.hoverAtOnce, android, android),
        (PenTrial.pencilWithinTheFrame, iPad, iPad),
        (PenTrial.pictureSooner, iPad, iPad),
      ]) {
        final reason = '$trial on $platform';
        expect(trial.here(build: ''), unstamped, reason: reason);
        expect(trial.here(build: '1117'), stamped, reason: reason);
        // The tests are of no release.
        expect(PenTrials({trial}).goes(trial), unstamped, reason: reason);
        expect(const PenTrials().goes(trial), isFalse, reason: reason);
      }
    }
  });

  // 🗣️유저 2026-12-28: 「일단은 설정에 두기로하자 … 기본off로하고」 — of every
  // build, a release's too.
  test("a pen goes by its driver's words until the switch says otherwise, "
      'and its tablet is read on Windows alone', () {
    expect(const AppInputSettings().penByItsReports, isFalse);
    final before = const AppInputSettings().toJson()..remove('penByItsReports');
    expect(AppInputSettings.fromJson(before).penByItsReports, isFalse);
    final on = const AppInputSettings().copyWith(penByItsReports: true);
    expect(AppInputSettings.fromJson(on.toJson()), on);
    expect(on.copyWith(touchIgnored: true).penByItsReports, isTrue);
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    for (final platform in TargetPlatform.values) {
      debugDefaultTargetPlatformOverride = platform;
      expect(
        AppInputSettings.penReportsAreRead,
        platform == TargetPlatform.windows,
        reason: '$platform',
      );
      expect(on.penGoesByItsReports, AppInputSettings.penReportsAreRead);
      expect(const AppInputSettings().penGoesByItsReports, isFalse);
    }
  });

  test('nothing is tried of the pen until its switch says so, and each is '
      'kept', () {
    const as = AppInputSettings();
    expect(as.penTrials, const PenTrials());
    final before = as.toJson()..remove('penTrials');
    expect(AppInputSettings.fromJson(before), as);
    for (final trial in PenTrial.values) {
      final trials = as.penTrials.turned(trial);
      expect(trials, PenTrials({trial}));
      expect(trials.hashCode, PenTrials({trial}).hashCode);
      final kept = as.copyWith(penTrials: trials);
      expect(kept, isNot(as));
      expect(AppInputSettings.fromJson(kept.toJson()), kept);
      expect(kept.copyWith(touchIgnored: true).penTrials, trials);
      expect(trials.turned(trial), const PenTrials());
      for (final other in PenTrial.values) {
        expect(
          trials.turned(other).thrown,
          {trial, other}..removeWhere((one) => one == trial && one == other),
        );
      }
    }
    // As 1117 kept them, edited by hand, and of a build that kept them
    // otherwise.
    expect(
      PenTrials.fromJson(const {'cursorAlong': true, 'hoverAtOnce': false}),
      const PenTrials({PenTrial.cursorAlong}),
    );
    expect(PenTrials.fromJson(true), const PenTrials());
    expect(
      PenTrials.fromJson(const {'cursorAlong': 'yes', 'hoverAtOnce': true}),
      const PenTrials({PenTrial.hoverAtOnce}),
    );
  });

  test('json + store round-trips', () async {
    const settings = AppInputSettings(
      touchDragOneFinger: CanvasTouchDragAction.flip,
    );
    expect(AppInputSettings.fromJson(settings.toJson()), settings);

    final dir = await Directory.systemTemp.createTemp('input');
    deleteAfterSessionEnds(dir);
    final store = AppInputSettingsStore(
      filePath: '${dir.path}/input_settings.json',
    );
    expect(await store.load(), isNull);
    await store.save(settings);
    expect(await store.load(), settings);
  });

  // 🗣️I-15 (유저 2026-09-11): 「휠클릭은 왜 남아있는거지? 잔재 삭제해주고」,
  // then I-183 (유저 2026-11-30): 「기본값 없음인데 손바닥으로 두자」 — a
  // wheel mapping that is the default its file was written under follows the
  // default; one somebody chose stays.
  group("the wheel click's default", () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('wheel-default');
    });
    tearDown(() => deleteTempQuietly(dir));

    AppInputSettingsStore store() =>
        AppInputSettingsStore(filePath: '${dir.path}/input_settings.json');

    Future<CanvasPointerAction> loadWritten(
      int version,
      CanvasPointerAction wheel,
    ) async {
      File(store().filePath).writeAsStringSync(
        jsonEncode({
          'version': version,
          ...AppInputSettings(
            canvasWheelClick: CanvasPointerMapping(action: wheel),
          ).toJson(),
        }),
      );
      return (await store().load())!.canvasWheelClick.action;
    }

    test('a version-2 file\'s none is the default sitting there — it pans',
        () async {
      expect(
        await loadWritten(2, CanvasPointerAction.none),
        CanvasPointerAction.pan,
      );
    });

    test('a version-1 file\'s none was chosen against the pan — it stays',
        () async {
      expect(
        await loadWritten(1, CanvasPointerAction.none),
        CanvasPointerAction.none,
      );
    });

    test('keeps any other wheel mapping an older file holds', () async {
      for (final version in [1, 2]) {
        expect(
          await loadWritten(version, CanvasPointerAction.undo),
          CanvasPointerAction.undo,
        );
      }
    });

    test('from version 3 a file keeps what is mapped, none too', () async {
      await store().save(
        const AppInputSettings(
          canvasWheelClick: CanvasPointerMapping(
            action: CanvasPointerAction.none,
          ),
        ),
      );
      final loaded = await store().load();
      expect(loaded!.canvasWheelClick.action, CanvasPointerAction.none);
    });
  });

  test('PEN-15: stored snap lists matching a LEGACY default upgrade to the '
      'current default; customized lists persist', () {
    final legacy = AppInputSettings.fromJson(const {
      'zoomSnapPercents': [50, 75, 100, 125, 150, 200, 300, 400],
    });
    expect(
      legacy.zoomSnapPercents,
      AppInputSettings.defaultZoomSnapPercents,
      reason: 'the expanded default (10/25 added) reaches old files',
    );
    final lastDefault = AppInputSettings.fromJson(const {
      'zoomSnapPercents': [10, 25, 50, 75, 100, 125, 150, 200, 300, 400],
    });
    expect(
      lastDefault.zoomSnapPercents,
      AppInputSettings.defaultZoomSnapPercents,
      reason: 'F-391: 800 · 1600 reach a file that kept the default',
    );

    final custom = AppInputSettings.fromJson(const {
      'zoomSnapPercents': [33, 66, 99],
    });
    expect(custom.zoomSnapPercents, [33, 66, 99]);
  });

  test('PEN-15 · F-391: the default zoom list reaches below 50% (the "snaps '
      'to 50" report) and up to the view\'s own end', () {
    expect(AppInputSettings.defaultZoomSnapPercents, contains(10));
    expect(AppInputSettings.defaultZoomSnapPercents, contains(25));
    // 🗣️F-391 (유저 2026-10-17): 「줌 스냅 저번 기본 캔버스 줌 되도록 800
    // 1600% 이런거 추가해주고」 — 1600% is where a view stops.
    expect(AppInputSettings.defaultZoomSnapPercents, containsAll([800, 1600]));
    expect(AppInputSettings.defaultZoomSnapPercents.last, 1600);
  });

  group('🗣️F-391: a rotation step lands on the snap\'s grid 「회전 스냅은 '
      '하나만」', () {
    double step(double value, {required bool up}) =>
        AppInput.stepOnTheGrid(value, 15, up: up);

    test('from a line it moves to the NEXT one, either way', () {
      expect(step(15, up: true), 30);
      expect(step(15, up: false), 0);
      expect(step(0, up: false), -15);
    });

    test('between lines it moves to the nearest one that way', () {
      expect(step(7, up: true), 15);
      expect(step(7, up: false), 0);
      expect(step(-7, up: true), 0);
      expect(step(-7, up: false), -15);
    });

    test('an angle that came back through the readout\'s grid is still ON '
        'its line', () {
      expect(step(14.9999999, up: true), 30);
      expect(step(15.0000001, up: false), 0);
    });

    test('the grid is the step it is given', () {
      expect(AppInput.stepOnTheGrid(10, 45, up: true), 45);
      expect(AppInput.stepOnTheGrid(90, 90, up: true), 180);
    });
  });

  group('🗣️I-19: the zoom step walks the snap list 「설정에 줌 스냅 설정한대로」',
      () {
    const list = AppInputSettings.defaultZoomSnapPercents;
    double? step(double value, {required bool up}) =>
        AppInput.stepThroughList(value, list, up: up);

    test('from an entry it moves to the NEXT one, either way', () {
      expect(step(100, up: true), 125);
      expect(step(100, up: false), 75);
    });

    test('between entries it moves to the nearest one that way', () {
      expect(step(110, up: true), 125);
      expect(step(110, up: false), 100);
      expect(step(37, up: true), 50);
      expect(step(37, up: false), 25);
    });

    test('a value that came back through the unit conversions is still ON '
        'its entry', () {
      expect(step(100.0000001, up: true), 125);
      expect(step(99.9999999, up: false), 75);
    });

    test('past either end there is no step', () {
      expect(step(1600, up: true), isNull);
      expect(step(10, up: false), isNull);
      expect(step(2000, up: false), 1600);
      expect(AppInput.stepThroughList(100, const [], up: true), isNull);
    });

    test('the list is read as a set of rungs, not in its stored order', () {
      expect(
        AppInput.stepThroughList(100, const [300, 50, 150, 75], up: true),
        150,
      );
    });
  });

  // 🗣️F-480 (유저 2026-10-26): 「필압곡선은 클튜처럼 그래프창으로」.
  group('the pen response', () {
    final bent = BrushPressureCurve(const [
      BrushCurvePoint(0, 0),
      BrushCurvePoint(0.4, 0.7),
      BrushCurvePoint(1, 1),
    ]);

    test('is the straight line until the user bends it', () {
      expect(const AppInputSettings().pressureCurve, BrushPressureCurve.linear);
    });

    test('is a setting of its own, kept through a copy and the file', () {
      final set = const AppInputSettings().copyWith(pressureCurve: bent);
      expect(set.pressureCurve, bent);
      expect(set, isNot(const AppInputSettings()));
      expect(
        set.copyWith(touchIgnored: true).pressureCurve,
        bent,
        reason: 'a copy that does not name it keeps it',
      );
      final file = jsonDecode(jsonEncode(set.toJson())) as Map<String, dynamic>;
      expect(AppInputSettings.fromJson(file).pressureCurve, bent);
    });
  });

  // 🗣️I-27 (유저 2026-09-13): 「최대 줌 제한기능 … 100%이면 100% 넘어서
  // 확대하지 못하게 락」 — one number or none (F-480: 「리스트 팝오버로
  // 없음이랑 항목하나 100」).
  group('the lock on zooming in', () {
    test('is none until the user sets it', () {
      expect(const AppInputSettings().zoomCeiling, isNull);
    });

    test('🚨is set, kept through the round trip, and let go again', () {
      final on = const AppInputSettings().copyWith(zoomCeiling: 150);
      expect(on.zoomCeiling, 150);
      expect(AppInputSettings.fromJson(on.toJson()).zoomCeiling, 150);
      expect(
        on.copyWith(touchIgnored: true).zoomCeiling,
        150,
        reason: 'a copy that does not name the lock keeps it',
      );

      final off = on.copyWith(zoomCeiling: null);
      expect(off.zoomCeiling, isNull);
      expect(AppInputSettings.fromJson(off.toJson()).zoomCeiling, isNull);
    });

    test('🚨a file saved while the lock was a switch and a kept number reads '
        'none — the 100 it kept while switched off is not a lock (F-490: '
        '「100%인상태인데 기본값 아무것도 없도록」)', () {
      final saved = const AppInputSettings().toJson()
        ..remove('zoomCeiling')
        ..['zoomCeilingOn'] = false
        ..['zoomCeilingPercent'] = 100;
      expect(AppInputSettings.fromJson(saved).zoomCeiling, isNull);
    });

    test('a file from before the lock reads none, and so does a number '
        'nobody could have typed', () {
      final before = const AppInputSettings().toJson()
        ..remove('zoomCeiling');
      expect(AppInputSettings.fromJson(before).zoomCeiling, isNull);

      for (final nonsense in <Object?>[
        0,
        -50,
        'big',
        double.nan,
        double.infinity,
      ]) {
        final edited = const AppInputSettings().toJson()
          ..['zoomCeiling'] = nonsense;
        expect(
          AppInputSettings.fromJson(edited).zoomCeiling,
          isNull,
          reason: '$nonsense',
        );
      }
    });
  });

  // 🗣️I-170 (유저 2026-11-13): 「도구 브러시크기 프리셋패널, 슬슬
  // 추가/삭제버튼 추가」 — the tool size panel's rack is a list the user
  // keeps.
  group('the tool size rack', () {
    test('is the one the app starts with until the user edits it, and so is '
        'a file that holds none', () {
      expect(
        const AppInputSettings().toolSizes,
        AppInputSettings.defaultToolSizes,
      );
      final before = const AppInputSettings().toJson()..remove('toolSizes');
      expect(
        AppInputSettings.fromJson(before).toolSizes,
        AppInputSettings.defaultToolSizes,
      );
    });

    test('🚨is kept as it was left — an empty one too, which is not the '
        'one the app starts with', () {
      const base = AppInputSettings();
      final kept = base.copyWith(toolSizes: const [0.5, 9, 33]);
      expect(AppInputSettings.fromJson(kept.toJson()).toolSizes, [0.5, 9, 33]);
      expect(
        kept.copyWith(touchIgnored: true).toolSizes,
        [0.5, 9, 33],
        reason: 'a copy that does not name the rack keeps it',
      );

      final emptied = base.copyWith(toolSizes: const []);
      expect(AppInputSettings.fromJson(emptied.toJson()).toolSizes, isEmpty);
    });

    test('a file somebody edited by hand keeps only the sizes a dot can be '
        'drawn at', () {
      final edited = const AppInputSettings().toJson()
        ..['toolSizes'] = <Object?>[
          4,
          0,
          -2,
          'big',
          double.nan,
          double.infinity,
          12.5,
        ];
      expect(AppInputSettings.fromJson(edited).toolSizes, [4, 12.5]);
    });
  });

  test('🚨every field is in == and in the round trip — a missing one is a '
      'setting that cannot be changed', () {
    // ⛔THIS IS NOT PEDANTRY, it is the bug I shipped and caught in a test
    // fixture (I-10, 2026-08-31). `autoCreateFrameOnDraw` went into the
    // class, `copyWith`, `toJson` and `fromJson` — and not into `==`.
    //
    // `ValueNotifier.value =` RETURNS EARLY when the new value equals the
    // old one, so `AppInput.settings.value = old.copyWith(flag: true)` did
    // nothing at all: the toggle would have looked wired and moved nothing.
    // ⚠️Nothing in the app would have failed, and no widget test would have
    // caught it either — the switch reads the notifier it just failed to
    // write.
    //
    // ★So every bool field is flipped one at a time and the pair must
    // disagree. Adding a field without adding it to `==` fails HERE.
    const base = AppInputSettings();
    final flipped = <String, AppInputSettings>{
      'curvesFastStrokes': base.copyWith(
        curvesFastStrokes: !base.curvesFastStrokes,
      ),
      for (final chosen in [true, false])
        'curvesFingerStarts:$chosen': base.copyWith(
          curvesFingerStarts: chosen,
        ),
      'penByItsReports': base.copyWith(
        penByItsReports: !base.penByItsReports,
      ),
      'extraFingerModifier': base.copyWith(
        extraFingerModifier: !base.extraFingerModifier,
      ),
      'fingersDecideAfter': base.copyWith(fingersDecideAfter: 0),
      'strokeFingerModifier': base.copyWith(
        strokeFingerModifier: !base.strokeFingerModifier,
      ),
      'flipHaptics': base.copyWith(flipHaptics: !base.flipHaptics),
      'autoCreateFrameOnDraw': base.copyWith(
        autoCreateFrameOnDraw: !base.autoCreateFrameOnDraw,
      ),
      'navigationRotationEnabled': base.copyWith(
        navigationRotationEnabled: !base.navigationRotationEnabled,
      ),
      'navigationModifierRotationLock': base.copyWith(
        navigationModifierRotationLock: !base.navigationModifierRotationLock,
      ),
      'touchIgnored': base.copyWith(touchIgnored: !base.touchIgnored),
      // Not a bool, and held to the same rule: a lock whose NUMBER was not
      // in `==` could be picked and never stored.
      'zoomCeiling': base.copyWith(zoomCeiling: 150),
      // I-170: a size put on the rack that `==` did not see would never
      // reach the panel, and one taken off would never leave it.
      'toolSizes:added': base.copyWith(
        toolSizes: [...AppInputSettings.defaultToolSizes, 3000],
      ),
      'toolSizes:removed': base.copyWith(
        toolSizes: AppInputSettings.defaultToolSizes.sublist(1),
      ),
      // I-54: every choice, each one a field value of its own.
      for (final cursor in DrawingCursor.values)
        if (cursor != base.drawingCursor)
          'drawingCursor:${cursor.name}': base.copyWith(drawingCursor: cursor),
    };
    flipped.forEach((field, other) {
      expect(
        other == base,
        isFalse,
        reason:
            '$field is missing from `==` — a settings write with only '
            'this field changed would be silently dropped',
      );
      expect(
        AppInputSettings.fromJson(other.toJson()) == other,
        isTrue,
        reason: '$field does not survive the round trip',
      );
    });
  });
}
