import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/stroke_by_the_span.dart';
import 'package:anicel/src/native/screen_turns.dart';

/// Card the-galaxy-tab-canvas-went-slow-on-build-1095, risk 1 (관제
/// 2026-11-24): a screen draws its next frame on no surface Flutter's GPU
/// may still read — and where Flutter tells nothing of its reads, it
/// waits no more than the two surfaces alternated did (관제 02:4x: 「신호
/// 없는 판에서 매 프레임 그려도 기다림 0」).
void main() {
  late int now;
  late ScreenWaits counted;
  late List<int> unread;

  ScreenTurns turns(int surfaces) {
    now = 0;
    counted = ScreenWaits();
    unread = List.filled(surfaces, 0);
    return ScreenTurns(
      surfaces,
      unread: (surface) => unread[surface],
      micros: () => now,
      counted: counted,
    )..shown(0, 0);
  }

  test('🎯where Flutter tells nothing, a frame drawn at every paint never '
      'waits, and never lands on a surface a tree may still show', () {
    // The GPU done one to three frames after the paint that drew it: what
    // is up goes up between frames, as an event of the engine's does.
    for (final finishes in [0, 1, 2, 3]) {
      final screen = turns(3);
      final letGoAt = <int, int>{};
      var shown = 0;
      var drawn = 0;
      int? drawing;
      var upAt = 0;
      for (var frame = 1; frame <= 600; frame += 1) {
        now = frame * 16667;
        // Between the frame before and this one: the frame finished is up.
        if (drawing != null && frame - 1 >= upAt) {
          letGoAt[shown] = frame - 1;
          screen.shown(drawing, frame - 1);
          shown = drawing;
          drawing = null;
        }
        // At this frame's paint.
        if (drawing == null) {
          final surface = screen.take(frame);
          expect(surface, isNotNull, reason: 'finishes $finishes, $frame');
          expect(surface, isNot(shown));
          if (letGoAt[surface!] case final at?) {
            expect(frame, greaterThanOrEqualTo(at + 2));
          }
          drawing = surface;
          upAt = frame + finishes;
          drawn += 1;
        }
      }
      expect(counted.waits, 0, reason: 'finishes $finishes');
      expect(counted.readsPastTheBound, 0);
      expect(drawn, greaterThan(600 ~/ (finishes + 1) - 2));
    }
  });

  test('🎯what is seen beneath the window is of no tree: let go of, it is '
      'drawn on at once — risen, it is Flutter\'s to read as any other', () {
    final screen = turns(3);
    expect(screen.take(5), 1);
    screen.shown(1, 5, byFlutter: false);
    // Steps, and no frame of the app's between them.
    expect(screen.take(5), 2);
    screen.shown(2, 5, byFlutter: false);
    expect(screen.take(5), 1);
    screen.shown(1, 5, byFlutter: false);
    expect(counted.waits, 0);

    screen.shown(1, 5);
    expect(screen.take(5), 2);
    screen.shown(2, 5, byFlutter: false);
    expect(screen.take(6), isNull, reason: 'a tree may show the one risen');
    expect(screen.take(7), 0);
    screen.shown(0, 7, byFlutter: false);
    expect(screen.take(7), 2, reason: 'of no tree');
  });

  // The compositor's frames, a pen saying where it is twice in each: it lets
  // go of what was put up and never seen as it has the one after it in a
  // frame, and of the one it showed till then a frame later, as that frame
  // is on the glass.
  test('🎯the compositor handed the surfaces themselves, a step waits for '
      'none of them on four, and on three it would', () {
    int waitedOn(ScreenTurns screen) {
      var seen = 0;
      int? leaving;
      for (var frame = 1; frame <= 60; frame += 1) {
        final put = <int>[];
        for (var step = 0; step < 2; step += 1) {
          now += 4000;
          if (screen.take(1) case final surface?) {
            expect(unread[surface], 0);
            screen.shown(surface, 1, byFlutter: false);
            unread[surface] += 1;
            put.add(surface);
          }
        }
        if (leaving != null) {
          unread[leaving] -= 1;
        }
        leaving = null;
        if (put.isNotEmpty) {
          for (final unseen in put.take(put.length - 1)) {
            unread[unseen] -= 1;
          }
          (leaving, seen) = (seen, put.last);
        }
      }
      return counted.waits;
    }

    ScreenTurns beneath(int surfaces) {
      final screen = turns(surfaces)..shown(0, 1, byFlutter: false);
      unread[0] = 1;
      return screen;
    }

    expect(waitedOn(beneath(3)), greaterThan(0));
    final three = beneath(3);
    unread = [1, 0, 0, 0];
    expect(waitedOn(three..grow(1)), 0);
    expect(three.surfaces, 4);
    expect(counted.readsPastTheBound, 0);
  });

  test('a surface let go of is drawn on once two frames of the app\'s have '
      'begun since — the tree that showed it submitted', () {
    final screen = turns(2);
    expect(screen.take(1), 1);
    screen.shown(1, 1);
    expect(screen.take(2), isNull, reason: 'its tree may be unsubmitted');
    expect(counted.waits, 1);
    expect(screen.wouldTake(2), isFalse);
    expect(screen.wouldTake(3), isTrue);
    now = 5000;
    expect(screen.take(3), 0);
    expect(counted.waitMicros, 5000);
    expect(screen.waiting, isFalse);
  });

  // 🔬Card the-first-stroke-on-a-cel-just-moved-to-stalls-a-fifth-of-a-
  // second (2026-12-01): a line that stood with the debug window shut,
  // read after by what each span of it did.
  test('each frame turned back for a surface is counted in the span of '
      'the newest stroke it fell in — one wait, however often', () {
    var wall = 1000000;
    StrokeByTheSpan.debugMicros = () => wall;
    addTearDown(() {
      StrokeByTheSpan.debugMicros = null;
      StrokeByTheSpan.forget();
    });
    StrokeByTheSpan.pressed();
    final screen = turns(2);
    expect(screen.take(1), 1);
    screen.shown(1, 1);
    expect(
      StrokeByTheSpan.counted(StrokeDid.waited),
      everyElement(0),
      reason: 'one taken is none turned back',
    );
    expect(screen.take(2), isNull);
    wall += StrokeByTheSpan.spanMicros;
    expect(screen.take(2), isNull);
    expect(screen.take(2), isNull);
    expect(StrokeByTheSpan.counted(StrokeDid.waited).take(3), [1, 2, 0]);
    expect(counted.waits, 1);
  });

  test('🎯a surface Flutter has still to read of is waited for till it is '
      'read — whatever frames went by that did not paint it', () {
    final screen = turns(3);
    expect(screen.take(1), 1);
    screen.shown(1, 1);
    expect(screen.take(2), 2);
    screen.shown(2, 2);
    // Surface 0, let go of at 1, was painted and not yet read; 1 was let go
    // of at 2. Ten frames that paint neither go by.
    unread[0] = 1;
    unread[1] = 1;
    for (var frame = 3; frame < 13; frame += 1) {
      now = frame * 1000;
      expect(screen.take(frame), isNull, reason: 'frame $frame');
    }
    expect(counted.waits, 1, reason: 'one wait, however often asked');
    unread[1] = 0;
    now = 13000;
    expect(screen.take(13), 1, reason: 'the one read');
    expect(counted.waitMicros, 10000);
    expect(counted.readsPastTheBound, 0);
  });

  test('a word that never comes is waited for no longer than the bound, '
      'and the frame past it is counted', () {
    final screen = turns(3);
    expect(screen.take(1), 1);
    screen.shown(1, 1);
    unread[0] = 2;
    unread[2] = 1;
    now = 1000;
    expect(screen.take(4), isNull);
    now = 1000 + ScreenTurns.readBoundMicros - 1;
    expect(screen.wouldTake(5), isFalse);
    expect(screen.take(5), isNull);
    now = 1000 + ScreenTurns.readBoundMicros;
    expect(screen.wouldTake(6), isTrue);
    // The one never up first: it was in no tree.
    expect(screen.take(6), 2);
    expect(counted.readsPastTheBound, 1);
    expect(counted.waits, 1);
    expect(counted.waitMicros, ScreenTurns.readBoundMicros);
  });

  /// Draws [frames] frames, one at each paint where a surface is to be had,
  /// each up by the next frame — every surface shown painted once more and
  /// told submitted, read only where [reads] says.
  ({int drawn, int shown}) drawEveryFrame(
    ScreenTurns screen, {
    required int from,
    required int frames,
    required bool reads,
    required int shownAtFirst,
  }) {
    var shown = shownAtFirst;
    var drawn = 0;
    int? drawing;
    for (var frame = from; frame < from + frames; frame += 1) {
      now = frame * 16667;
      if (drawing != null) {
        screen.shown(drawing, frame - 1);
        unread[drawing] += 1;
        shown = drawing;
        drawing = null;
      }
      if (reads) {
        for (var surface = 0; surface < unread.length; surface += 1) {
          if (surface != shown) {
            unread[surface] = 0;
          }
        }
      }
      drawing = screen.take(frame);
      if (drawing != null) {
        drawn += 1;
      }
    }
    return (drawn: drawn, shown: shown);
  }

  test('🎯㉠the word cut off — a patched engine whose reads are never told — '
      'costs three bounds, and then a frame drawn at every paint never '
      'waits', () {
    final screen = turns(3);
    final first = drawEveryFrame(
      screen,
      from: 1,
      frames: 60,
      reads: false,
      shownAtFirst: 0,
    );
    expect(screen.cut, isTrue);
    expect(counted.cuts, 1);
    expect(counted.screensCut, 1);
    expect(counted.readsPastTheBound, ScreenTurns.cutAfter);
    final waitsWhenCut = counted.waits;
    final then = drawEveryFrame(
      screen,
      from: 61,
      frames: 600,
      reads: false,
      shownAtFirst: first.shown,
    );
    expect(counted.waits, waitsWhenCut, reason: 'cut off, nothing waits');
    expect(then.drawn, 600);
    expect(counted.readsPastTheBound, ScreenTurns.cutAfter);
    expect(counted.heard, isFalse);
    screen.dispose();
    expect(counted.screensCut, 0, reason: 'a screen let go of is not cut');
  });

  test('🎯㉡cut off, a read heard of any surface has the screen wait for the '
      'word again — and ㉢it frees the surface it is of alone', () {
    final screen = turns(3);
    final first = drawEveryFrame(
      screen,
      from: 1,
      frames: 60,
      reads: false,
      shownAtFirst: 0,
    );
    expect(screen.cut, isTrue);
    final others = [
      for (var surface = 0; surface < 3; surface += 1)
        if (surface != first.shown) surface,
    ];
    expect(others.every((surface) => unread[surface] > 0), isTrue);
    // A late read, of one surface.
    unread[others.last] = 0;
    now += 16667;
    expect(screen.take(1000), others.last, reason: 'the one read, alone');
    expect(screen.cut, isFalse);
    expect(counted.screensCut, 0);
    expect(counted.heard, isTrue);
    screen.shown(others.last, 1000);
    unread[others.last] += 1;
    final waits = counted.waits;
    now += 16667;
    expect(
      screen.take(1003),
      isNull,
      reason: 'the other is still to be read: the word is waited for again',
    );
    expect(counted.waits, waits + 1);
  });

  test('a read heard between bounds keeps the word: three bounds cut it off '
      'only in a row', () {
    final screen = turns(3);
    expect(screen.take(1), 1);
    screen.shown(1, 1);
    unread[0] = 1;
    unread[1] = 1;
    unread[2] = 1;
    var frame = 10;
    for (var round = 0; round < 5; round += 1) {
      now += 1;
      expect(screen.take(frame), isNull, reason: 'round $round');
      now += ScreenTurns.readBoundMicros;
      final surface = screen.take(frame)!;
      screen.shown(surface, frame);
      frame += 10;
      // The word comes, late: the others are read, and heard.
      for (final other in [0, 1, 2]) {
        if (other != surface) {
          unread[other] = 0;
        }
      }
      screen.wouldTake(frame);
      for (final other in [0, 1, 2]) {
        unread[other] = 1;
      }
    }
    expect(counted.readsPastTheBound, 5);
    expect(screen.cut, isFalse);
    expect(counted.cuts, 0);
    expect(counted.heard, isTrue);
  });

  test('the surface the widget names before any frame is up is not drawn '
      'on first', () {
    final screen = turns(3);
    expect(screen.take(0), isNot(0));
  });

  // Card a-fast-scrub-shows-pictures-of-frames-ahead: submitted is not
  // read — on Windows a fence says so of the frame this names.
  test('🎯a surface names the frame by whose beginning the last tree that '
      'showed it was submitted, and one in no tree names none', () {
    final screen = turns(3);
    expect(screen.submittedBy(1), isNull, reason: 'never up');
    expect(screen.submittedBy(0), isNull, reason: 'up still');
    screen.shown(1, 5);
    expect(screen.submittedBy(0), 7);
    expect(screen.take(7), 2);
    screen.shown(2, 7);
    expect(screen.submittedBy(1), 9);
    expect(screen.submittedBy(0), 7, reason: 'let go of once');
    expect(
      screen.wouldTake(screen.submittedBy(0)!),
      isTrue,
      reason: 'the frame it is handed out from',
    );
  });

  test('a frame turned back lacks a read alone where the app\'s frames had '
      'freed a surface, and no other wait does', () {
    final screen = turns(3);
    expect(screen.take(1), 1);
    expect(screen.lacksARead, isFalse);
    screen.shown(1, 1);
    expect(screen.take(1), 2);
    screen.shown(2, 1);
    unread[0] = 1;
    unread[1] = 1;
    expect(screen.take(2), isNull);
    expect(screen.lacksARead, isFalse, reason: 'their trees may be to come');
    expect(screen.take(3), isNull);
    expect(screen.lacksARead, isTrue);
    unread[1] = 0;
    expect(screen.take(3), 1);
    expect(screen.lacksARead, isFalse);
  });

  test("🎯the frame of Flutter's asked for is the last drawn as the app's "
      'frame began, not one drawn since', () {
    final drawn = DrawnAsFramesBegan();
    for (var frame = 1; frame <= 100; frame += 1) {
      drawn.began(frame, 1000 + frame);
      for (var back = 0; back < DrawnAsFramesBegan.kept; back += 1) {
        if (frame - back >= 1) {
          expect(drawn.by(frame - back), 1000 + frame - back);
        }
      }
    }
  });

  test('a surface that rested longer than is looked back on asks the oldest '
      'kept: drawn after its own', () {
    final drawn = DrawnAsFramesBegan();
    for (var frame = 1; frame <= 50; frame += 1) {
      drawn.began(frame, 1000 + frame);
    }
    const oldest = 50 - DrawnAsFramesBegan.kept + 1;
    expect(drawn.by(3), 1000 + oldest);
    expect(drawn.by(oldest - 1), 1000 + oldest);
  });
}
