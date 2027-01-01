import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_body.dart';

/// 🗣️유저 2026-12-03 (board a-swipe-from-the-bottom-edge-asks-twice-before-
/// leaving): 「폰 아래쪽 위로 스와이프했을때 앱 나가진다 … 게임들은 그거
/// 어느정도 대응해서」 — the first swipe from the bottom edge stays in the app.
///
/// ↩️iOS was asked to defer that edge and to hide its home indicator at
/// once, and the second took the first away: on the iPhone one swipe left
/// the app four times of four (검증/맥 2027-01-01).
///
/// ⚠️A SOURCE PIN: no machine this suite runs on has such an edge.
void main() {
  test('iOS defers the bottom edge, and is not asked to hide the home '
      'indicator with it', () {
    final ios = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    expect(
      sourceBodyOf(
        ios,
        'override var preferredScreenEdgesDeferringSystemGestures',
      ),
      contains('return .bottom'),
    );
    expect(
      sourceBodyOf(ios, 'override var prefersHomeIndicatorAutoHidden'),
      contains('return false'),
    );
  });
}
