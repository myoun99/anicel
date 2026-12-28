import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/models/brush_preset.dart';
import 'package:anicel/src/models/brush_preset_id.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/services/brush_pack_file.dart';
import 'package:anicel/src/services/brush_preset_file_service.dart';
import 'package:anicel/src/services/brush_tip_library_service.dart';
import 'package:anicel/src/services/persistence/versioned_settings_file.dart';
import 'package:anicel/src/ui/brush/brush_preset_library.dart';
import 'package:anicel/src/ui/brush/brush_tip_library.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/brought_at_once.dart';
import '../../helpers/files_written_under.dart';
import '../../helpers/poll_until.dart';
import '../../helpers/temp_dir.dart';

/// A tip's id comes out of a brush file, and a brush file comes from
/// anywhere: its picture is kept in the tips' folder whatever the id says
/// (card `a-brush-files-tip-id-is-a-file-name-unchecked`).
void main() {
  late Directory room;
  late BrushTipLibraryService service;

  setUp(() async {
    room = await Directory.systemTemp.createTemp('tip_room');
    service = BrushTipLibraryService(
      directoryPath: '${room.path}/Settings/brush_tips',
    );
  });

  tearDown(() => deleteTempQuietly(room));

  BrushTipMask tip(String id, {int value = 200}) => BrushTipMask(
    id: id,
    size: 4,
    alpha: Uint8List.fromList(List.filled(16, value)),
  );

  /// Every picture under the room, by its path from there.
  List<String> pictures() => [
    for (final file in filesWrittenUnder(room))
      if (file.endsWith('.png')) file,
  ];

  Future<BrushTipLibrary> opened() async {
    final library = BrushTipLibrary(service: service);
    addTearDown(library.dispose);
    await library.load();
    return library;
  }

  for (final id in [
    '../outside',
    r'..\outside',
    '../../outside-tip',
    'below/tip-1',
  ]) {
    test('🚨a brush file whose tip is called 「$id」 leaves it inside, and the '
        'brush finds it at the next launch', () async {
      final tips = await opened();
      final brushes = BrushPresetLibrary(
        fileService: BrushPresetFileService(
          filePath: '${room.path}/Settings/brush_presets.json',
        ),
        tipLibrary: tips,
        filePicker: () async => (
          name: 'pack.anibrush',
          bytes: utf8.encode(
            encodeBrushPack(
              BrushPack(
                presets: [
                  BrushPreset(
                    id: const BrushPresetId('p-1'),
                    name: 'From elsewhere',
                    settings: BrushSettings(size: 9, tips: [tip(id)]),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      addTearDown(brushes.dispose);

      await brushes.importFromFile(behind: broughtAtOnce);
      expect(await pollUntil(() => tips.maskFor(id) != null), isTrue);
      await settingsFilesLanded();

      expect(
        pictures(),
        everyElement(matches(RegExp(r'^Settings/brush_tips/[^/]+$'))),
      );
      final next = await opened();
      expect(next.maskFor(id)?.alpha, tip(id).alpha);

      await next.delete(id);
      await settingsFilesLanded();
      expect(pictures(), isEmpty);
    });
  }

  test('a tip whose id is one name keeps its picture under it, as every '
      'release has', () {
    for (final id in [
      'tip-1798000000000-1',
      'abr-D1B2C3D4-5E6F-7A8B-9C0D-112233445566',
      'sut-0f1e2d3c-tip-2',
    ]) {
      expect(service.imagePathFor(id), '${service.directoryPath}/$id.png');
    }
  });

  test('two ids that end alike keep a picture each', () async {
    await service.writeImage(tip('../a/x', value: 40), name: 'a');
    await service.writeImage(tip('../b/x', value: 90), name: 'b');

    expect((await service.loadMask('../a/x'))?.alpha.first, 40);
    expect((await service.loadMask('../b/x'))?.alpha.first, 90);
  });

  test('🚨a picture an earlier release kept under an id with other letters '
      'is still its tip\'s, and goes when the tip does', () async {
    const id = 'sut-내 붓 (1)-3-tip';
    final entry = await service.writeImage(tip('tip-1'), name: 'x');
    await service.saveIndex([entry]);
    final index = File(service.indexPath);
    index.writeAsStringSync(
      index.readAsStringSync().replaceAll('"tip-1"', '"$id"'),
    );
    File(service.imagePathFor('tip-1')).renameSync(
      '${service.directoryPath}/$id.png',
    );

    expect((await opened()).maskFor(id)?.alpha, tip('tip-1').alpha);
    final tips = await opened();
    expect(tips.maskFor(id)?.alpha, tip('tip-1').alpha);

    await tips.delete(id);
    await settingsFilesLanded();
    expect(pictures(), isEmpty);
  });

  test('🚨a tip deleted takes no file outside the folder with it', () async {
    final mine = File('${room.path}/Settings/mine.png')
      ..createSync(recursive: true);
    await service.saveIndex([
      await service.writeImage(tip('tip-1'), name: 'x'),
    ]);
    final index = File(service.indexPath);
    index.writeAsStringSync(
      index.readAsStringSync().replaceAll('"tip-1"', '"../mine"'),
    );
    final tips = await opened();

    await tips.delete('../mine');
    await settingsFilesLanded();

    expect(mine.existsSync(), isTrue);
  });
}
