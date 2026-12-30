import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart' show XTypeGroup;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/services/brush_preset_file_service.dart';
import 'package:anicel/src/services/persistence/file_type_groups.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/brush/brush_preset_library.dart';
import 'package:anicel/src/ui/dialogs/app_confirm_dialog.dart';
import 'package:anicel/src/ui/dialogs/folder_pick_flow.dart';
import 'package:anicel/src/ui/dialogs/preset_file_doors.dart';
import 'package:anicel/src/ui/dialogs/settings_file_export.dart';

import '../../helpers/not_to_be_written.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/temp_dir.dart';

/// 🚨A file that stood where an export was to go stands there still when the
/// export could not be written (관제 2026-12-31, card a-pool-file-is-taken-
/// out-as-it-is): ↩️the door every finished file leaves by
/// ([handWrittenFileToUser]) swept the place after a write that failed, and
/// a write that never began had made nothing there but found the user's own.
///
/// Every entrance to that door whose write answers a failure: the settings,
/// the presets, the brushes. The pool's is in its own test
/// (a_pool_file_is_written_out_test), and a picture's, which throws, in its
/// (save_as_writes_a_picture_test).
void main() {
  late Directory folder;
  late File there;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('anicel-export-fails');
    FolderPicker.debugOperatingSystem = 'windows';
  });
  tearDown(() {
    FolderPicker.debugOperatingSystem = null;
    FolderPicker.debugSaveDestinationPicker = null;
    deleteTempQuietly(folder);
  });

  /// The user's own file, picked as the place of what [type] says is
  /// written.
  void picked(XTypeGroup type) {
    there = File('${folder.path}/mine.${type.extensions!.single}')
      ..writeAsStringSync('mine');
    FolderPicker.debugSaveDestinationPicker =
        ({required String suggestedName, String? initialDirectory}) async =>
            FolderGrant.granted(path: there.path, kind: GrantKind.file);
  }

  Future<BuildContext> mounted(WidgetTester tester) async {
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
    return context;
  }

  Future<void> settings(
    BuildContext context,
    FutureOr<String> Function() contents,
  ) => handSettingsFileToUser(
    context,
    name: 'every',
    type: FileTypeGroups.anicelSettings,
    contents: contents,
  );

  Future<void> preset(
    BuildContext context,
    FutureOr<String> Function() contents,
  ) => handPresetFileToUser(
    context,
    name: 'one',
    kind: 'kind',
    contents: contents,
  );

  final notice = find.byType(AppConfirmDialog);

  for (final (what, type, hand) in [
    ('the settings', FileTypeGroups.anicelSettings, settings),
    ('a preset', FileTypeGroups.anicelPreset, preset),
  ]) {
    testWidgets('$what: its place takes no write', (tester) async {
      picked(type);
      final letGo = notToBeWritten(there.path);
      addTearDown(letGo);
      unawaited(hand(await mounted(tester), () => 'new'));
      await settleAsync(tester, () => notice.evaluate().isNotEmpty);

      expect(notice, findsOneWidget, reason: 'and it is said');
      expect(there.readAsStringSync(), 'mine');
    });

    testWidgets('$what: what it was to hold could not be made', (
      tester,
    ) async {
      picked(type);
      unawaited(
        hand(await mounted(tester), () => throw const FormatException('no')),
      );
      await settleAsync(tester, () => notice.evaluate().isNotEmpty);

      expect(notice, findsOneWidget, reason: 'and it is said');
      expect(there.readAsStringSync(), 'mine');
    });
  }

  testWidgets('the brushes: their place takes no write', (tester) async {
    picked(FileTypeGroups.anicelBrush);
    final library = BrushPresetLibrary(
      fileService: BrushPresetFileService(
        filePath: '${folder.path}/library.json',
      ),
      filePicker: () async => null,
      handSettingsToCarry: () => const {},
    )..saveCurrent(BrushSettings(size: 7));
    addTearDown(library.dispose);
    final letGo = notToBeWritten(there.path);
    addTearDown(letGo);
    final context = await mounted(tester);
    String? said;
    unawaited(
      library
          .exportPresets(
            library.presets,
            hand: (suggestedName, write) => handWrittenFileToUser(
              context,
              suggestedName: suggestedName,
              acceptedTypeGroups: const [FileTypeGroups.anicelBrush],
              write: write,
            ),
          )
          .then((message) => said = message),
    );
    await settleAsync(tester, () => said != null);

    expect(said, startsWith('Could not write the brush file: '));
    expect(there.readAsStringSync(), 'mine');
  });
}
