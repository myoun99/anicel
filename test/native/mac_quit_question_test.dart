import 'dart:async';
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/mac_quit_question.dart';

/// The runner hears that a quit's question is answered on the right side of
/// Flutter hearing the answer: a 「yes」 before it, a 「no」 after.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// What happened, in order: `told` as the runner is, `given` as whoever
  /// asked has the answer.
  Future<List<String>> orderOf(
    AppExitResponse answer, {
    TargetPlatform on = TargetPlatform.macOS,
  }) async {
    final order = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          ..setMockMethodCallHandler(MacQuitQuestion.channel, (call) async {
            expect(call.method, MacQuitQuestion.answeredMethod);
            order.add('told');
            return null;
          });
    addTearDown(
      () => messenger.setMockMethodCallHandler(MacQuitQuestion.channel, null),
    );
    debugDefaultTargetPlatformOverride = on;
    try {
      final asked = Completer<AppExitResponse>();
      final given = MacQuitQuestion.answering(() => asked.future);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      expect(order, isEmpty, reason: 'the question still stands');
      asked.complete(answer);
      expect(await given, answer);
      order.add('given');
      await Future<void>.delayed(const Duration(milliseconds: 1));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
    return order;
  }

  test('a yes is told, then given: the quit it brings finds no question '
      'standing', () async {
    expect(await orderOf(AppExitResponse.exit), ['told', 'given']);
  });

  test('🚨a no is given, then told: till Flutter has heard it, a second '
      'asking would end the app', () async {
    expect(await orderOf(AppExitResponse.cancel), ['given', 'told']);
  });

  test('no other platform is told', () async {
    for (final platform in [TargetPlatform.windows, TargetPlatform.linux]) {
      for (final answer in AppExitResponse.values) {
        expect(await orderOf(answer, on: platform), ['given']);
      }
    }
  });

  test('a runner that hears nothing leaves the answer as it was', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    try {
      for (final answer in AppExitResponse.values) {
        expect(await MacQuitQuestion.answering(() async => answer), answer);
      }
      await Future<void>.delayed(const Duration(milliseconds: 1));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
