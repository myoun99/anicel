import 'dart:async';
import 'dart:io';

import 'package:anicel/src/native/windows_file_window.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_ledger.dart' show codeOfLines;

/// [WindowsFileWindow]: how the app's kinds of file are told to Windows'
/// window. The window itself is `native/file_window`'s own tests'.
void main() {
  test('on Windows it answers every file window once it is installed', () {
    final before = FileSelectorPlatform.instance;
    addTearDown(() => FileSelectorPlatform.instance = before);
    WindowsFileWindow.install();
    expect(
      FileSelectorPlatform.instance,
      Platform.isWindows ? isA<WindowsFileWindow>() : same(before),
    );
  });

  // No test runs a launch, so it is read from the source: with the line gone
  // the plugin's own window is put up, on the thread the app draws on, and
  // no test of behaviour says so.
  test('a launch installs it before it runs the app', () {
    final source = codeOfLines(File('lib/main.dart').readAsStringSync());
    final run = source.indexOf('runApp(');
    expect(run, greaterThan(0), reason: '⛔premise: the app is run');
    expect(
      source.indexOf('WindowsFileWindow.install();'),
      inExclusiveRange(0, run),
    );
  });

  test('each kind of file is told by its name and its patterns, one after '
      'the other — one that takes every file shows every file', () {
    expect(
      WindowsFileWindow.filterWords(const [
        XTypeGroup(label: '그림', extensions: ['png', 'jpg']),
        XTypeGroup(extensions: ['anicel']),
        XTypeGroup(label: 'All'),
      ]),
      ['그림', '*.png;*.jpg', '', '*.anicel', 'All', '*.*'],
    );
  });

  test('a kind named in no word Windows knows is refused: it would show every '
      'file, unasked', () {
    expect(
      () => WindowsFileWindow.filterWords(const [
        XTypeGroup(label: 'Pictures', mimeTypes: ['image/png']),
      ]),
      throwsArgumentError,
    );
  });

  test('🚨windows are down once the last of them is answered, and not '
      'before', () async {
    final asked = [Completer<int>(), Completer<int>()];
    final answers = [
      for (final one in asked) WindowsFileWindow.standing(() => one.future),
    ];
    var down = false;
    final putDown = WindowsFileWindow.putDown().then((_) => down = true);
    Future<void> aWhile() =>
        Future<void>.delayed(const Duration(milliseconds: 60));

    await aWhile();
    expect(down, isFalse);
    asked.first.complete(1);
    await aWhile();
    expect(down, isFalse, reason: 'the second stands');
    // One refused is one gone as well.
    asked.last.completeError(StateError('refused'));
    await expectLater(answers.last, throwsStateError);
    await putDown;
    expect(await answers.first, 1);
  });

  test('with none standing there is nothing to wait for', () async {
    var down = false;
    unawaited(WindowsFileWindow.putDown().then((_) => down = true));
    await pumpEventQueue(times: 1);
    expect(down, isTrue);
  });
}
