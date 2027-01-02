import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/cel_layer_preset.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/services/cel_layer_preset_library.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/dialogs/app_confirm_dialog.dart';
import 'package:anicel/src/ui/dialogs/inner_layer_preset_window.dart';
import 'package:anicel/src/ui/dialogs/preset_file_doors.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/panels/inner_layer_hands.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_session_of_painted_rows.dart' show drawingRow;
import '../../helpers/reference_to.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/until_the_settings_land.dart';

/// 🗣️유저 2026-12-31 (card a-cel-holds-layers-of-its-own): 「애초에
/// 레이어패널에서만 보이는 기능임」 — the presets of inner layers are behind
/// the layer panel's ＋, and the window they are kept in behind that list.
void main() {
  late Directory room;
  late CelLayerPresetLibrary presets;
  late EditorSessionManager session;
  late LayerId row;

  setUp(() {
    room = Directory.systemTemp.createTempSync('anicel_inner_layer_window_');
    presets = CelLayerPresetLibrary(filePath: '${room.path}/presets.json');
    session = EditorSessionManager(
      initialProject: createDefaultProject(),
      celLayerPresets: presets,
    );
    row = drawingRow(session, const []);
  });
  tearDown(() {
    session.dispose();
    presets.dispose();
    deleteTempQuietly(room);
  });

  Frame cel() => session.layerById(row)!.frames.first;
  List<String?> names(CelLayers layers) => [
    for (final layer in layers.layers) layer.name,
  ];

  Finder keyed(String part) =>
      find.byKey(ValueKey<String>('inner-layer-preset-$part'));

  Future<void> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Material(
          child: PresetShelvesScope(
            shelves: () => [innerLayerPresetShelf(presets)],
            child: Center(child: innerLayerPill(session)),
          ),
        ),
      ),
    );
  }

  Future<void> press(WidgetTester tester, Finder at) async {
    await tester.tap(at);
    await tester.pumpAndSettle();
  }

  Future<void> openList(WidgetTester tester) =>
      press(
        tester,
        find.byKey(const ValueKey<String>('layers-inner-add-menu')),
      );

  testWidgets('🎯the cel\'s layers kept under a name are in the list behind '
      'the ＋, and pressed there they are in the cel stood on', (tester) async {
    session.celLayers.add(row, cel().id);
    await pump(tester);
    await openList(tester);
    expect(find.text('Kept'), findsNothing);
    await press(tester, keyed('manage'));
    await press(tester, keyed('add'));
    await tester.enterText(keyed('name-text-field'), 'Kept');
    await press(tester, keyed('name-ok-button'));
    await untilTheSettingsLand(tester);
    await tester.pumpAndSettle();

    final kept = presets.presets.single;
    expect(kept.name, 'Kept');
    expect(names(kept.layers), ['Layer 1', 'Layer 2']);
    expect(find.text('Layer 2 · Layer 1'), findsOneWidget);

    Navigator.of(tester.element(keyed('window'))).pop();
    await tester.pumpAndSettle();
    session.selectFrameIndex(3);
    expect(innerLayersStoodIn(session), isNull, reason: 'premise: no cel');
    await tester.pumpAndSettle();
    await openList(tester);
    await press(tester, find.text('Kept'));
    expect(names(session.layerById(row)!.frames.last.layers), [
      'Layer 1',
      'Layer 2',
    ]);
  });

  testWidgets('🎯a preset leaves under its name and its kind, and the file '
      'comes back as it was', (tester) async {
    FolderPicker.debugOperatingSystem = 'windows';
    addTearDown(() {
      FolderPicker.debugOperatingSystem = null;
      FolderPicker.debugSaveDestinationPicker = null;
      FolderPicker.debugFilePicker = null;
    });
    late CelLayerPreset kept;
    await tester.runAsync(() async {
      kept = await presets.save(
        'Mine',
        CelLayers(nodes: const [CelLayer(number: 1, name: 'lines')]),
      );
    });
    final path = '${room.path}/Out.anipreset';
    final asked = <String>[];
    FolderPicker.debugSaveDestinationPicker = ({
      required String suggestedName,
      String? initialDirectory,
    }) async {
      asked.add(suggestedName);
      return handedFile(path);
    };
    FolderPicker.debugFilePicker =
        ({required acceptedTypeGroups, required allowMultiple}) async => [
          handedFile(path),
        ];
    final notice = find.byType(AppConfirmDialog);
    Future<String> said() async {
      expect(
        await settleAsync(
          tester,
          () => notice.evaluate().isNotEmpty,
          everyFrame: tester.pump,
        ),
        isTrue,
      );
      final message = tester.widget<AppConfirmDialog>(notice).message;
      Navigator.of(tester.element(notice)).pop();
      await tester.pumpAndSettle();
      return message;
    }

    await pump(tester);
    await openList(tester);
    await press(tester, keyed('manage'));
    await tester.tap(keyed('${kept.id}-export'));
    await said();
    expect(asked, ['Mine (${AppText.strings.presetKindInnerLayer}).anipreset']);
    await tester.runAsync(() => presets.remove(kept.id));
    await tester.pumpAndSettle();
    await tester.tap(keyed('import'));
    expect(await said(), AppText.strings.innerLayerPresetBrought('Mine'));
    final back = presets.presets.single;
    expect((back.id, back.layers), (kept.id, kept.layers));
  });

  testWidgets('🎯on a row that shows a file it asks as the ＋ does: a no '
      'leaves the cel as it was, a yes rasterizes the row and puts it on',
      (tester) async {
    await tester.runAsync(
      () => presets.save(
        'Mine',
        CelLayers(nodes: const [CelLayer(number: 1, name: 'lines')]),
      ),
    );
    session.repository.updateLayer(
      layerId: row,
      update: (row) => row.copyWith(mediaReference: referenceTo('a.png')),
    );
    await pump(tester);
    Future<void> answer(String door) async {
      await openList(tester);
      await press(tester, find.text('Mine'));
      await press(tester, find.byKey(ValueKey<String>(door)));
    }

    await answer('reference-stroke-rasterize-no');
    expect(session.layerById(row)!.mediaReference, isNotNull);
    expect(cel().layers.isPlain, isTrue);
    await answer('reference-stroke-rasterize-yes');
    expect(session.layerById(row)!.mediaReference, isNull);
    // The file is not there: the cel comes out of it with nothing drawn,
    // and holds the preset's own.
    expect(names(cel().layers), ['lines']);
  });

  testWidgets('a row no brush draws on takes none: the list opens, its '
      'presets dead and nothing to keep', (tester) async {
    await tester.runAsync(
      () => presets.save('Mine', CelLayers(nodes: const [CelLayer.first])),
    );
    session.layerStack.addLayerOfKind(LayerKind.se);
    await pump(tester);
    await openList(tester);
    final before = session.historyManager.undoCount;
    await tester.tap(find.text('Mine'));
    await tester.pumpAndSettle();
    expect(session.historyManager.undoCount, before);
    await press(tester, keyed('manage'));
    expect(tester.widget<TextButton>(keyed('add')).onPressed, isNull);
  });
}
