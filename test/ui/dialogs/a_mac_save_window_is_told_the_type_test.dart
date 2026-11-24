import 'dart:io';

import 'package:anicel/src/services/persistence/file_type_groups.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/dialogs/folder_pick_flow.dart';
import 'package:file_selector_platform_interface/file_selector_platform_interface.dart'
    show FileSaveLocation, FileSelectorPlatform, SaveDialogOptions, XTypeGroup;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️H73 (유저 2026-11-24: 「전플랫폼 통일식으로 해결」) on macOS: a name
/// typed bare in the save window ends in the extension of what is written.
/// The app cannot append it there after the window answers — the sandbox
/// grants the one URL the panel answered (cf28c8677) — so the PANEL is told
/// the type, and appends it.
///
/// Both of macOS's save windows: the one file_selector opens for a file the
/// app writes where it is told ([pickSaveFileForUser]), and the runner's
/// own for a file made first and placed (`exportFile`, Save As). Nothing on
/// this workstation runs the second, so this reads what the runner sets.
void main() {
  group('the window file_selector opens', () {
    late FileSelectorPlatform real;
    late _RecordingSelector window;

    setUp(() {
      real = FileSelectorPlatform.instance;
      window = _RecordingSelector();
      FileSelectorPlatform.instance = window;
    });
    tearDown(() {
      FileSelectorPlatform.instance = real;
      FolderPicker.debugOperatingSystem = null;
    });

    Future<void> pickIn(
      WidgetTester tester,
      String operatingSystem, {
      String suggestedName = 'frame.png',
      List<XTypeGroup> acceptedTypeGroups = const [],
    }) async {
      FolderPicker.debugOperatingSystem = operatingSystem;
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (built) {
              context = built;
              return const SizedBox();
            },
          ),
        ),
      );
      await tester.runAsync(
        () => pickSaveFileForUser(
          context,
          suggestedName: suggestedName,
          acceptedTypeGroups: acceptedTypeGroups,
        ),
      );
    }

    testWidgets('🎯on macOS it is told the type of what is written, where '
        'the caller named none', (tester) async {
      await pickIn(tester, 'macos');

      expect(window.told, [
        ['png'],
      ]);
    });

    testWidgets('the type a caller names is the one it is told', (
      tester,
    ) async {
      await pickIn(
        tester,
        'macos',
        acceptedTypeGroups: const [FileTypeGroups.anicelProject],
      );

      expect(window.told, [
        ['anicel'],
      ]);
    });

    testWidgets('a name with no extension tells it no type', (tester) async {
      await pickIn(tester, 'macos', suggestedName: 'frame');

      expect(window.told, [<String>[]]);
    });

    testWidgets('Windows is told nothing it was not — there the app appends '
        'the extension itself', (tester) async {
      await pickIn(tester, 'windows');

      expect(window.told, [<String>[]]);
    });
  });

  test('the runner\'s own save panel is told the type of the name it is '
      'handed', () {
    final runner = File(
      'macos/Runner/MainFlutterWindow.swift',
    ).readAsStringSync();
    final start = runner.indexOf('func exportFile(');
    final end = runner.indexOf('let complete:', start);
    expect(start, isNot(-1), reason: 'the runner still has its exportFile');
    expect(end, greaterThan(start), reason: 'and its panel is set up first');
    final setUp = runner.substring(start, end);

    expect(setUp, contains('panel.nameFieldStringValue = name'));
    expect(
      setUp,
      contains('let suffix = URL(fileURLWithPath: name).pathExtension'),
    );
    expect(
      setUp,
      contains('let type = UTType(filenameExtension: suffix)'),
    );
    expect(setUp, contains('panel.allowedContentTypes = [type]'));
  });
}

/// The save window, writing down the extensions of each type it was told.
class _RecordingSelector extends FileSelectorPlatform {
  final List<List<String>> told = [];

  @override
  Future<FileSaveLocation?> getSaveLocation({
    List<XTypeGroup>? acceptedTypeGroups,
    SaveDialogOptions options = const SaveDialogOptions(),
  }) async {
    told.add([
      for (final group in acceptedTypeGroups ?? const <XTypeGroup>[])
        ...?group.extensions,
    ]);
    return const FileSaveLocation('/picked/frame.png');
  }
}
