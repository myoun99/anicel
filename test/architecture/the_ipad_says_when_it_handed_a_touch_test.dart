import 'dart:io';

import 'package:anicel/src/native/os_input_trace.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_body.dart';

/// 🗣️F-748 (유저 2026-12-25, an iPad and its Pencil: the canvas's zoom
/// buttons answer late, a finger's at once): the runner says each touch and
/// each lift UIKit handed Flutter's view, when UIKit stamped it and when it
/// was handed — which the input inspector sets beside when the app heard it
/// (`PressTimes`). And each move, for a stroke's (`StrokeWaits`).
///
/// ⚠️A SOURCE PIN, because no machine this suite runs on is an iPad: it can
/// say the view controller says each before Flutter has it, and in the
/// units Dart reads; what the iPad says is the iPad's to show.
void main() {
  final runner = File('ios/Runner/AppDelegate.swift').readAsStringSync();

  for (final (callback, action) in const [
    ('touchesBegan', 'DOWN'),
    ('touchesMoved', 'MOVE'),
    ('touchesEnded', 'UP'),
    ('touchesCancelled', 'CANCEL'),
  ]) {
    test('the view says each $callback to the inspector, then hands it on',
        () {
      final body = sourceBodyOf(runner, 'override func $callback(');
      final said = 'sayToTheInspector(touches, "$action", event)';
      expect(body, contains(said));
      expect(
        body.indexOf(said),
        lessThan(body.indexOf('super.$callback(touches, with: event)')),
        reason: 'said as UIKit handed it, before Flutter has it',
      );
    });
  }

  test('the wire is up with the engine, and speaks as Dart hears', () {
    expect(
      sourceBodyOf(runner, 'func didInitializeImplicitFlutterEngine('),
      contains('osInput = OsInputWire('),
    );
    final wire = sourceBodyOf(runner, 'final class OsInputWire');
    expect(wire, contains('"${OsInputTrace.channel.name}"'));
    expect(wire, contains('call.method == "watch"'));
    expect(wire, contains('guard watched else { return }'));
    expect(wire, contains('invokeMethod("heard", arguments: said)'));
    // Both on the clock UIKit stamps a touch by, in the microseconds
    // Flutter's engine stamps its event with.
    expect(wire, contains('ProcessInfo.processInfo.systemUptime'));
    expect(wire, contains('"stamp": Int64(touch.timestamp * 1_000_000)'));
    expect(wire, contains('"handed": Int64(handed * 1_000_000)'));
  });

  // F-611: what the copy says of a finger's places (`TouchPlaces`).
  test('it says every place UIKit has for a touch, by the names Dart reads',
      () {
    final wire = sourceBodyOf(runner, 'final class OsInputWire');
    expect(wire, contains('said.merge(Self.places(of: touch, event, in: view))'));
    for (final (name, from) in const [
      ('contact', 'Int(bitPattern: ObjectIdentifier(touch))'),
      ('own', 'told(touch)'),
      ('window', '[Double(window.x), Double(window.y)]'),
      ('radius', 'Double(touch.majorRadius)'),
      ('merged', '(event?.coalescedTouches(for: touch) ?? []).map(told)'),
      ('guessed', '(event?.predictedTouches(for: touch) ?? []).map(told)'),
    ]) {
      expect(wire, contains('"$name": $from'), reason: name);
    }
    expect(wire, contains('sample.timestamp * 1_000_000,'));
    expect(
      wire.indexOf('Double(place.x), Double(place.y),'),
      lessThan(wire.indexOf('Double(finer.x), Double(finer.y),')),
      reason: 'the finer place comes last, as Dart reads it',
    );
  });
}
