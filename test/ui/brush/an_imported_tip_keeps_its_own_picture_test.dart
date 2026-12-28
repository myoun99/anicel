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

import '../../helpers/poll_until.dart';
import '../../helpers/temp_dir.dart';

typedef _App = ({BrushTipLibrary tips, BrushPresetLibrary brushes});

/// A tip's id is the brush file's own, so a file read anew by an app that
/// reads its picture otherwise comes in under the id the old picture has:
/// each brush keeps the picture it came with, over a launch (card
/// an-imported-paper-past-256-tiles-finer-than-its-own-size).
void main() {
  late Directory room;

  setUp(() async {
    room = await Directory.systemTemp.createTemp('imported_tip');
  });

  tearDown(() => deleteTempQuietly(room));

  BrushTipLibraryService tipFiles() =>
      BrushTipLibraryService(directoryPath: '${room.path}/tips');

  /// The app as it opens: the tips read first, then the brushes by them.
  Future<_App> launch() async {
    final tips = BrushTipLibrary(service: tipFiles());
    addTearDown(tips.dispose);
    final brushes = BrushPresetLibrary(
      fileService: BrushPresetFileService(filePath: '${room.path}/brushes'),
      tipLibrary: tips,
    );
    addTearDown(brushes.dispose);
    await tips.load();
    await brushes.load();
    return (tips: tips, brushes: brushes);
  }

  /// Its tips and the two files, written behind the import's message.
  Future<void> landed(_App app) async {
    final came = await pollUntil(
      () => brushTipMasksIn(
        app.brushes.presets,
      ).every((carried) => app.tips.maskFor(carried.mask.id) != null),
    );
    expect(came, isTrue, reason: 'every tip a brush holds is in the library');
    await settingsFilesLanded();
  }

  Future<void> bringIn(_App app, List<BrushPreset> presets) async {
    await app.brushes.importFile((
      name: 'pack.$anicelBrushExtension',
      bytes: utf8.encode(encodeBrushPack(BrushPack(presets: presets))),
    ));
    await landed(app);
  }

  List<String> tipPictures() => [
    for (final file in Directory('${room.path}/tips').listSync())
      if (file.path.endsWith('.png')) file.uri.pathSegments.last,
  ]..sort();

  BrushTipMask picture(int value, {int side = 4, String id = 'abr-paper'}) =>
      BrushTipMask(
        id: id,
        size: side,
        alpha: Uint8List(side * side)..fillRange(0, side * side, value),
      );

  BrushPreset brush(String name, BrushSettings settings) =>
      BrushPreset(id: BrushPresetId(name), name: name, settings: settings);

  BrushPreset papered(String name, BrushTipMask paper) =>
      brush(name, BrushSettings(size: 5, textureMaskSource: paper));

  List<BrushTipMask?> papersNamed(BrushPresetLibrary brushes, String name) => [
    for (final preset in brushes.presets)
      if (preset.name == name) preset.settings.textureMaskSource,
  ];

  for (final key in brushSettingsMaskKeys) {
    test('🚨a picture read anew at $key is the imported brush\'s over a '
        'launch, and the brush already here keeps its own', () async {
      BrushPreset holding(BrushTipMask mask) => brush(
        'b',
        brushSettingsWithMasks(
          BrushSettings(
            size: 5,
            tips: [
              if (key == brushSettingsMoreTipsKey) picture(9, id: 'first'),
            ],
          ),
          key,
          [mask],
        ),
      );
      final first = await launch();
      await bringIn(first, [holding(picture(40))]);

      final second = await launch();
      await bringIn(second, [holding(picture(200, side: 6))]);

      final third = await launch();
      expect(
        [
          for (final preset in third.brushes.presets)
            if (preset.name == 'b')
              for (final mask in brushSettingsMasksAt(preset.settings, key))
                (mask.size, mask.alpha.first),
        ],
        [(4, 40), (6, 200)],
      );
    });
  }

  test('a file imported again adds its picture once', () async {
    final first = await launch();
    await bringIn(first, [papered('b', picture(40))]);
    expect(tipPictures(), ['abr-paper.png']);
    await bringIn(first, [papered('b', picture(40))]);
    expect(tipPictures(), ['abr-paper.png'], reason: 'the picture it holds');

    await bringIn(first, [papered('b', picture(200))]);
    await bringIn(first, [papered('b', picture(200))]);
    final second = await launch();
    await bringIn(second, [papered('b', picture(200))]);

    expect(tipPictures(), ['abr-paper-2.png', 'abr-paper.png']);
    expect(
      [for (final paper in papersNamed(second.brushes, 'b')) paper!.id],
      ['abr-paper', 'abr-paper', 'abr-paper-2', 'abr-paper-2', 'abr-paper-2'],
    );
  });

  test('its group deleted, and the file imported again', () async {
    final first = await launch();
    await bringIn(first, [papered('b', picture(40))]);

    final second = await launch();
    second.brushes.deleteGroup(
      second.brushes.presets
          .firstWhere((preset) => preset.name == 'b')
          .groupId!,
    );
    await bringIn(second, [papered('b', picture(200))]);

    final third = await launch();
    expect(
      [for (final paper in papersNamed(third.brushes, 'b')) paper!.alpha.first],
      [200],
    );
  });

  test('two pictures of one id in one file are each their brush\'s', () async {
    final first = await launch();
    await bringIn(first, [
      papered('a', picture(40)),
      papered('b', picture(200)),
      papered('c', picture(40)),
    ]);

    final second = await launch();
    expect(
      [
        for (final name in ['a', 'b', 'c'])
          papersNamed(second.brushes, name).single!.alpha.first,
      ],
      [40, 200, 40],
    );
    expect(tipPictures(), ['abr-paper-2.png', 'abr-paper.png']);
  });

  test('a file imported while the last one\'s tips are still written', () async {
    final first = await launch();
    Future<String?> hand(BrushTipMask paper) => first.brushes.importFile((
      name: 'pack.$anicelBrushExtension',
      bytes: utf8.encode(
        encodeBrushPack(BrushPack(presets: [papered('b', paper)])),
      ),
    ));

    await hand(picture(40));
    expect(first.tips.maskFor('abr-paper'), isNull, reason: 'still on its way');
    await hand(picture(200));

    expect(
      [for (final paper in papersNamed(first.brushes, 'b')) paper!.id],
      ['abr-paper', 'abr-paper-2'],
    );
    await landed(first);
  });

  test('a built-in tip\'s id with another picture, and with its own', () async {
    final first = await launch();
    final builtIn = first.tips.tips.first.mask!;

    await bringIn(first, [
      papered('other', picture(200, id: builtIn.id)),
      papered('own', builtIn),
    ]);

    expect(papersNamed(first.brushes, 'other').single!.id, '${builtIn.id}-2');
    expect(papersNamed(first.brushes, 'own').single, same(builtIn));
    expect(first.tips.maskFor(builtIn.id), same(builtIn));

    // And where no brush here holds it: a built-in has no file to answer.
    final came = await first.tips.standIn(
      picture(120, id: builtIn.id),
      among: {},
    );
    expect(came.id, '${builtIn.id}-3');
  });

  test('a tip the library has not read yet is not written over', () async {
    final first = await launch();
    await bringIn(first, [papered('b', picture(40))]);

    // The library as it stands before its load has read a thing.
    final tips = BrushTipLibrary(service: tipFiles());
    addTearDown(tips.dispose);
    final came = await tips.standIn(picture(200), among: {});

    expect(came.id, 'abr-paper-2');
    expect(came.alpha.first, 200);
    expect((await tips.standIn(picture(40), among: {})).id, 'abr-paper');
  });

  // A tip called by letters no stored name has is kept under a name made of
  // its id, and an earlier release kept it under the id itself
  // (`BrushTipLibraryService`).
  group('a brush an earlier release brought in, its tip called in Korean', () {
    const id = 'sut-내 붓 (1)-3-tip';

    /// The app closed, its one tip as that release left it.
    Future<void> leftByAnEarlierRelease() async {
      await bringIn(await launch(), [papered('b', picture(40, id: id))]);
      File(
        tipFiles().imagePathFor(id),
      ).renameSync('${room.path}/tips/$id.png');
    }

    test('🚨read anew by this one: each brush keeps its picture over a '
        'launch', () async {
      await leftByAnEarlierRelease();

      final second = await launch();
      await bringIn(second, [papered('b', picture(200, id: id))]);

      final third = await launch();
      expect(
        [
          for (final paper in papersNamed(third.brushes, 'b'))
            (paper?.id, paper?.alpha.first),
        ],
        [(id, 40), ('$id-2', 200)],
      );
      expect(tipPictures(), hasLength(2));
    });

    test('🚨and read before the library has read a thing', () async {
      await leftByAnEarlierRelease();

      final tips = BrushTipLibrary(service: tipFiles());
      addTearDown(tips.dispose);
      final came = await tips.standIn(picture(200, id: id), among: {});

      expect((came.id, came.alpha.first), ('$id-2', 200));
    });
  });

  test('a mask under another name is the same picture', () {
    final mask = BrushTipMask(
      id: 'a',
      size: 6,
      width: 4,
      height: 2,
      alpha: Uint8List.fromList([for (var at = 0; at < 36; at += 1) at]),
      lesser: picture(7, side: 3, id: 'a'),
    );

    final named = mask.named('b');

    expect((named.id, named.size, named.width, named.height), ('b', 6, 4, 2));
    expect(named.alpha, mask.alpha);
    expect(named.lesser, picture(7, side: 3, id: 'b'));
    expect(mask.named('a'), same(mask));
  });
}
