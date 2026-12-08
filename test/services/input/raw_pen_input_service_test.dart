import 'package:flutter/gestures.dart'
    show kPrimaryButton, kPrimaryStylusButton, kSecondaryStylusButton;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/native/qa_tablet_bridge.dart';
import 'package:anicel/src/services/input/pen_sidecars.dart';
import 'package:anicel/src/services/input/raw_pen_input_service.dart';
import 'package:anicel/src/services/input/wintab_pen_service.dart';

/// Path E: the Raw Input HID observer — the pen's DECLARED switches.
void main() {
  tearDown(() {
    RawPenInputService.instance.debugReset();
    WintabPenService.instance.debugReset();
    PenSidecars.debugReset();
  });

  /// Just past the window a report speaks for the pen in.
  const pastFresh = Duration(milliseconds: 151);

  test('declared HID switches become Flutter buttons and a tail flag', () {
    final service = RawPenInputService.instance;
    QaPenRawState? next;
    service.debugPollOverride = () => next;
    service.start();

    expect(service.freshButtons(), isNull, reason: 'nothing reported yet');
    expect(service.freshInverted(), isNull);

    // Barrel switch down with nothing touching: a BUTTON, which is
    // precisely what Windows Ink turns into a phantom drawing contact.
    next = const QaPenRawState(flags: 0x02, sequence: 1);
    expect(service.freshButtons(), kPrimaryStylusButton);
    expect(service.freshInverted(), isFalse);

    // The tail merely HOVERING — Invert with no contact. This is the
    // report the flip-scoped tail mapping engages on.
    next = const QaPenRawState(flags: 0x08, sequence: 2);
    expect(service.freshButtons(), 0, reason: 'hovering is not a contact');
    expect(service.freshInverted(), isTrue);

    // The tail TOUCHING: a primary (drawing) contact that is still the
    // tail — it draws, it just draws as the eraser.
    next = const QaPenRawState(flags: 0x04 | 0x08, sequence: 3);
    expect(service.freshButtons(), kPrimaryButton);
    expect(service.freshInverted(), isTrue);

    // Upper side switch.
    next = const QaPenRawState(flags: 0x10, sequence: 4);
    expect(service.freshButtons(), kSecondaryStylusButton);

    // Past the freshness window nothing speaks for the pen any more.
    next = const QaPenRawState(flags: 0x10, sequence: 4, heardAgo: pastFresh);
    expect(service.freshButtons(), isNull);
    expect(service.freshInverted(), isNull);

    service.stop();
    expect(service.freshButtons(), isNull, reason: 'idle observer is silent');
  });

  // the-pen-poll-ticks-while-the-app-idles: the native side says how long
  // ago it heard the report it hands over — so a pen resting in proximity,
  // its last report repeated forever, ages out with no tick of the app's.
  test('a repeated report ages out by when it was heard', () {
    final service = RawPenInputService.instance;
    var heardAgo = Duration.zero;
    service.debugPollOverride = () =>
        QaPenRawState(flags: 0x02, sequence: 7, heardAgo: heardAgo);
    service.start();
    expect(service.freshButtons(), kPrimaryStylusButton);

    heardAgo = RawPenInputService.freshWindow;
    expect(service.freshButtons(), kPrimaryStylusButton, reason: 'the edge');

    heardAgo = pastFresh;
    expect(
      service.freshButtons(),
      isNull,
      reason: 'the counter never moved, so the report aged out',
    );

    service.stop();
  });

  test('a report the observer heard none of since it started speaks for '
      'nothing', () {
    final service = RawPenInputService.instance;
    service.debugPollOverride = () =>
        const QaPenRawState(flags: 0x02, sequence: 0, heardAgo: null);
    service.start();
    expect(service.freshButtons(), isNull);
    expect(service.freshInverted(), isNull);
  });

  test('the report is read as it is asked for, and the inspector shows '
      'what was read', () {
    final service = RawPenInputService.instance;
    var asked = 0;
    service.debugPollOverride = () {
      asked += 1;
      return const QaPenRawState(flags: 0x01, sequence: 1);
    };
    service.start();
    expect(asked, 0, reason: 'nothing is read till it is asked for');
    expect(service.latest.value, isNull);

    service.freshButtons();
    expect(asked, 1);
    expect(service.latest.value?.tip, isTrue);
  });

  test('the facade prefers the HID observer over Wintab', () {
    final raw = RawPenInputService.instance;
    final wintab = WintabPenService.instance;
    WintabPenService.debugClockOverride = () => DateTime(2024);

    // Wintab says the LOWER barrel; HID says the UPPER one. HID wins:
    // it names the switch, where Wintab's word is positional.
    wintab.debugPollOverride = () => const [];
    wintab.start();
    wintab.debugInjectPacket(
      const QaTabletPacket(
        pressure: 0,
        timeMs: 1,
        buttons: 0x02,
      ),
    );
    expect(PenSidecars.freshButtons(), kPrimaryStylusButton);

    raw.debugPollOverride = () => const QaPenRawState(flags: 0x10, sequence: 1);
    raw.start();
    expect(PenSidecars.freshButtons(), kSecondaryStylusButton);

    // And the tail flag only ever comes from HID.
    expect(PenSidecars.freshInverted(), isFalse);
    // The native side takes the next report; no tick runs before the ask,
    // so only reading at the ask can see it (H43: the timer's copy of a
    // pen's down was the pen still hovering).
    raw.debugPollOverride = () => const QaPenRawState(flags: 0x08, sequence: 2);
    expect(PenSidecars.freshInverted(), isTrue);

    raw.stop();
    wintab.stop();
  });

  test('the report\'s tilt speaks while it is fresh — and only a report '
      'that carries one (desktop-pen-tilt)', () {
    final service = RawPenInputService.instance;
    QaPenRawState? next;
    service.debugPollOverride = () => next;
    service.start();

    expect(service.freshTilt(), isNull, reason: 'nothing reported yet');

    // A HOVERING pen leans too: no switch is down.
    next = const QaPenRawState(flags: 0, sequence: 1, tilt: (x: 12.5, y: -30));
    expect(service.freshTilt(), (x: 12.5, y: -30.0));

    next = const QaPenRawState(flags: 0x01, sequence: 2);
    expect(service.freshTilt(), isNull, reason: 'a report with no tilt');

    next = const QaPenRawState(
      flags: 0x01,
      sequence: 3,
      tilt: (x: 5, y: 5),
      heardAgo: pastFresh,
    );
    expect(service.freshTilt(), isNull);
  });

  test('the report\'s twist speaks while it is fresh — and only a report '
      'that carries one (F-176-Q9)', () {
    final service = RawPenInputService.instance;
    QaPenRawState? next;
    service.debugPollOverride = () => next;
    service.start();

    expect(service.freshTwist(), isNull, reason: 'nothing reported yet');

    next = const QaPenRawState(flags: 0, sequence: 1, twistDegrees: 90);
    expect(service.freshTwist(), 90);

    next = const QaPenRawState(flags: 0x01, sequence: 2);
    expect(service.freshTwist(), isNull, reason: 'a report with no twist');

    next = const QaPenRawState(
      flags: 0x01,
      sequence: 3,
      twistDegrees: 45,
      heardAgo: pastFresh,
    );
    expect(service.freshTwist(), isNull);
  });
}
