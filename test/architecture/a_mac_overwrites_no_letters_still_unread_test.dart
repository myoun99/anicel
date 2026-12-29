import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_body.dart';

/// The Mac runner holds Flutter's frames to what the four buffers Impeller
/// writes them into bear (card letters-break-in-a-virtual-old-mac, 검증/맥
/// 2026-12-29), and does it by names that are Flutter's own to change.
///
/// NO TEST HERE RUNS A MAC, and a runner that finds no such name only says so
/// in the system's log. So the names are read in the source of the Flutter
/// this is built with — and what Flutter does there itself: the day it waits
/// for the GPU on its own, this is red, and the runner's part can go.
void main() {
  final runner = File('macos/Runner/FramesOnTheGPU.swift').readAsStringSync();
  final window = File(
    'macos/Runner/MainFlutterWindow.swift',
  ).readAsStringSync();
  final project = File(
    'macos/Runner.xcodeproj/project.pbxproj',
  ).readAsStringSync();

  String flutters(String path) => File(
    '${Platform.environment['FLUTTER_ROOT']}/engine/src/flutter/$path',
  ).readAsStringSync().replaceAll('\r\n', '\n');

  const manager =
      'shell/platform/darwin/macos/framework/Source/FlutterSurfaceManager.mm';

  test('🎯the runner holds them by the names Flutter has', () {
    final source = flutters(manager);
    expect(source, contains('@implementation FlutterSurfaceManager\n'));
    expect(source, contains('  id<MTLCommandQueue> _commandQueue;\n'));
    expect(
      source,
      contains(
        RegExp(
          r'- \(void\)presentSurfaces:\(NSArray<FlutterSurfacePresentInfo\*>\*\)'
          r'surfaces\s+atTime:\(CFTimeInterval\)presentationTime\s+'
          r'notify:\(dispatch_block_t\)notify \{',
        ),
      ),
    );
    final hold = sourceBodyOf(runner, 'static func hold()');
    expect(hold, contains('NSClassFromString("FlutterSurfaceManager")'));
    expect(hold, contains('class_getInstanceVariable(manager, "_commandQueue")'));
    expect(
      hold,
      contains('NSSelectorFromString("presentSurfaces:atTime:notify:")'),
    );
  });

  test('🎯Flutter waits there for a frame to be scheduled and no more, and '
      'comes round to a buffer after as many as the runner reckons with', () {
    final source = flutters(manager);
    final present = source.substring(source.indexOf('- (void)presentSurfaces:'));
    expect(present, contains('[commandBuffer waitUntilScheduled];'));
    expect(source, isNot(contains('waitUntilCompleted')));
    expect(source, isNot(contains('addCompletedHandler')));

    final buffers = RegExp(r'kHostBufferArenaSize = (\d+)u;').firstMatch(
      flutters('impeller/core/host_buffer.h'),
    )!.group(1)!;
    final atMost = RegExp(
      r'static let atMost = (\d+)',
    ).firstMatch(runner)!.group(1)!;
    expect(int.parse(atMost), int.parse(buffers) - 1);
  });

  test('a GPU that answers no more does not stop the app', () {
    final marked = sourceBodyOf(runner, 'static func marked(');
    expect(marked, contains('.wait(timeout: .now() + patience)'));
    expect(runner, isNot(contains('waitUntilCompleted')));
  });

  test('they are held before Flutter\'s view is made, by a file the app is '
      'built of', () {
    final made = sourceBodyOf(window, 'override func awakeFromNib()');
    final held = made.indexOf('FramesOnTheGPU.hold()');
    expect(held, isNonNegative);
    expect(held, lessThan(made.indexOf('FlutterViewController()')));
    expect(project, contains('/* FramesOnTheGPU.swift in Sources */,'));
  });
}
