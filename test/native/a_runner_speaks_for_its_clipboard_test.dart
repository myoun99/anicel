import 'dart:io';

import 'package:anicel/src/native/os_clipboard.dart';
import 'package:anicel/src/services/media/package_picture.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️a-picture-copied-elsewhere-pastes-into-the-canvas (유저 2026-12-20) on
/// the Mac, the iPad, Android and Linux: their runners speak for the OS's
/// clipboard, and what they say is what the app's gates are answered from.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const codec = StandardMethodCodec();

  /// What the runner is asked, and with what.
  late List<MethodCall> asked;
  Object? state;
  Uint8List? picture;

  /// What the runner does as it is handed a picture, before it answers.
  Future<void> Function()? asItIsPut;

  setUp(() {
    asked = [];
    state = {'change': 3, 'picture': true, 'words': false};
    picture = Uint8List.fromList([1, 2, 3]);
    asItIsPut = null;
    messenger.setMockMethodCallHandler(RunnerOsClipboard.channel, (
      call,
    ) async {
      asked.add(call);
      if (call.method == 'put') {
        await asItIsPut?.call();
      }
      return call.method == 'read' ? picture : state;
    });
  });
  tearDown(
    () => messenger.setMockMethodCallHandler(RunnerOsClipboard.channel, null),
  );

  Future<void> runnerSays(Map<String, Object> state) =>
      messenger.handlePlatformMessage(
        osClipboardChannel,
        codec.encodeMethodCall(MethodCall('changed', state)),
        null,
      );

  /// The clipboard, once the runner has answered what it is asked first.
  Future<RunnerOsClipboard> clipboard() async {
    final clipboard = RunnerOsClipboard();
    await pumpEventQueue();
    return clipboard;
  }

  final pixels = Uint8List.fromList([255, 0, 0, 255, 0, 0, 255, 128]);

  test('what stands on it as the app starts is asked', () async {
    final here = await clipboard();
    expect([for (final call in asked) call.method], ['state']);
    expect((here.change, here.hasPicture), (3, true));
  });

  test('🚨what the runner says is heard, and told of where it is news', () async {
    final here = await clipboard();
    var told = 0;
    here.addListener(() => told += 1);

    await runnerSays({'change': 4, 'picture': false, 'words': false});
    expect((here.change, here.hasPicture, told), (4, false, 1));
    await runnerSays({'change': 4, 'picture': false, 'words': false});
    expect(told, 1, reason: 'said again, as the app comes to the front');
    await runnerSays({'change': 4, 'picture': true, 'words': false});
    expect((here.hasPicture, told), (true, 2));
    await runnerSays({'change': 4, 'picture': true, 'words': true});
    expect((here.hasWords, told), (true, 3));
  });

  test('🚨words of the app\'s own are known as its own, as a picture is', () async {
    final said = <MethodCall>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      said.add(call);
      state = {'change': 11, 'picture': false, 'words': true};
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final here = await clipboard();
    await here.putWords('Blur [anicel 1:x]');
    expect(said.single.method, 'Clipboard.setData');
    expect(said.single.arguments, {'text': 'Blur [anicel 1:x]'});
    expect((here.change, here.ownChange, here.hasWords), (11, 11, true));
  });

  test('⛔its picture is read only as it is taken — the iPad asks the person '
      'before an app may', () async {
    final here = await clipboard();
    await runnerSays({'change': 4, 'picture': true, 'words': false});
    expect([for (final call in asked) call.method], isNot(contains('read')));
    expect(await here.takePicture(), picture);
  });

  test('a runner that gives none after all — the person refused', () async {
    final here = await clipboard();
    picture = null;
    await expectLater(
      here.takePicture(),
      throwsA(isA<ClipboardGaveNoPicture>()),
    );
  });

  test('🚨the app\'s own picture goes as a PNG and is known as its own, '
      'though the runner told of it first', () async {
    final here = await clipboard();
    final seen = <(int, int?)>[];
    here.addListener(() => seen.add((here.change, here.ownChange)));
    state = {'change': 9, 'picture': true, 'words': false};
    asItIsPut = () => runnerSays({'change': 9, 'picture': true, 'words': false});

    await here.put((rgba: pixels, width: 2, height: 1));

    final png = asked.singleWhere((call) => call.method == 'put').arguments;
    expect(readFramesByPackage(png as Uint8List).single.rgba, pixels);
    expect(here.ownChange, 9);
    expect(seen.last, (9, 9), reason: 'and told of, once it is known');

    // And where the runner tells of nothing but in its answer.
    state = {'change': 10, 'picture': true, 'words': false};
    asItIsPut = null;
    await here.put((rgba: pixels, width: 2, height: 1));
    expect((here.change, here.ownChange), (10, 10));
  });

  test('a picture the OS would not take is not there', () async {
    final here = await clipboard();
    state = null;
    await here.put((rgba: pixels, width: 2, height: 1));
    expect((here.change, here.ownChange), (3, null));
  });

  test('a runner that says nothing has none', () async {
    messenger.setMockMethodCallHandler(RunnerOsClipboard.channel, null);
    final here = await clipboard();
    expect((here.change, here.hasPicture), (0, false));
  });

  test('every runner but Windows\' answers what is asked of it', () {
    for (final (path, said) in [
      ('macos/Runner/MainFlutterWindow.swift', 'case "%":'),
      ('ios/Runner/AppDelegate.swift', 'case "%":'),
      (
        'android/app/src/main/kotlin/com/myoun/anicel/OsClipboardWire.kt',
        '"%" ->',
      ),
      ('linux/runner/os_clipboard.cc', 'strcmp(method, "%") == 0'),
    ]) {
      final source = File(path).readAsStringSync();
      expect(source, contains('"$osClipboardChannel"'), reason: path);
      for (final asked in ['state', 'read', 'put']) {
        expect(source, contains(said.replaceAll('%', asked)), reason: path);
      }
      for (final word in [
        '"changed"',
        '"change"',
        '"picture"',
        '"words"',
      ]) {
        expect(source, contains(word), reason: path);
      }
    }
  });
}
