// The pool panel's sizes come from the project file, which is read off the
// screen's isolate (`ProjectFile.storedBytesRead`): a panel standing open as
// the file is saved draws them when they have been read.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/media_asset.dart' show normalizedMediaPath;
import 'package:anicel/src/services/persistence/media_blob_codec.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/media/media_pool_panel.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;

import '../../helpers/project_scratch_folder.dart';
import '../../helpers/rail_group_button.dart';
import '../../helpers/settle_async.dart';

void main() {
  testWidgets('what only the project file holds is drawn once it is '
      'read', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1500, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final directory = Directory.systemTemp.createTempSync('qa_pool_sizes_');
    deleteAfterSessionEnds(directory);
    final sound = normalizedMediaPath('${directory.path}/take.wav');
    File(sound).writeAsBytesSync(List<int>.filled(2048, 7));

    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    await tester.tap(
      railGroupButton(EditorWorkspace.railGroupId(right: true, slot: 3)),
    );
    await tester.pumpAndSettle();
    Map<String, int> drawn() => tester
        .widget<MediaPoolPanel>(find.byType(MediaPoolPanel))
        .conformBytes;

    final file = session.projectFile;
    await tester.runAsync(() async {
      await session.mediaPool.addMediaAssets([sound], carried: true);
      final conform = File(
        mediaFramedOrPlainPaths(file.conformPathFor(sound)!).last,
      );
      conform.parent.createSync(recursive: true);
      conform.writeAsBytesSync(List<int>.filled(4096, 3));
      await session.projectDoor.saveProjectToFile(
        '${directory.path}/project.anicel',
        asked: SaveAsked.byAPerson,
      );
      conform.deleteSync();
    });
    file.invalidateConformStoredBytes();

    expect(
      await settleAsync(tester, () => drawn()[sound] == 4096),
      isTrue,
      reason: 'the sizes of that save',
    );
    await tester.pumpAndSettle();

    // Nothing but the reading tells the panel now: another file, one that
    // is not there and holds nothing, asked for by no build of its own.
    file.bindToOpenedFile(
      '${directory.path}/another.anicel',
      mediaInFile: const {},
      fontsInFile: const {},
      unsaved: false,
    );
    file.conformStoredBytes;
    expect(
      await settleAsync(tester, () => drawn().isEmpty),
      isTrue,
      reason: 'the panel hears that the file has been read',
    );
  });
}
