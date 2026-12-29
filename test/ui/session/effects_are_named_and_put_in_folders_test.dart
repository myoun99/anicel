import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/pill_subject.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_transform_lane_carrier.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/models/working_panel.dart'
    show WorkingPanel;
import 'package:anicel/src/ui/session/effects_and_fx.dart'
    show ActiveRowChain, TrackChain;
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart';
import 'package:anicel/src/ui/timeline/layer_name_commands.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️the-fx-system-grows-with-its-users-Q3 (유저 2026-12-29): 「이거는 레이어
/// 추가버튼의 폴더 그대로 사용하면 될거같은데. fx에서있으면 fx에서
/// 폴더만들어지고」 — the layers' own folder and rename, where the rows are
/// effects'.
void main() {
  late EditorSessionManager s;
  late LayerId row;

  setUp(() {
    s = EditorSessionManager(initialProject: createDefaultProject());
    row = s.requireActiveCut.layers
        .firstWhere((layer) => layer.kind == LayerKind.animation)
        .id;
    s.selectLayer(row);
    for (final kind in [
      EffectKind.blur,
      EffectKind.levels,
      EffectKind.invert,
    ]) {
      s.effectsAndFx.addEffectToActiveLayer(kind);
    }
  });
  tearDown(() => s.dispose());

  List<LayerEffect> chainOf(LayerId id) => s.laneVerbs.laneVerbLayerFor(id)!.effects;

  /// The chain as its rows read: what each is called, a step in for each
  /// folder it stands in.
  List<String> standing([LayerId? id]) => [
    for (final effect in chainOf(id ?? row))
      '${'  ' * chainOf(id ?? row).ancestryOf(effect.folderId).length}'
          '${effect.label}',
  ];

  LaneRowAddress headerOf(int index, [LayerId? id]) => LaneRowAddress(
    id ?? row,
    effectGroupLaneId(chainOf(id ?? row)[index].id),
  );

  void select(List<TimelineRowAddress> rows) {
    if (rows.isNotEmpty) {
      s.rowSelectionVerbs.beginRowSelection(rows.first);
    }
    s.rowSelection.value = rows;
  }

  void addFolder() => s.layerStack.addLayerOfKind(LayerKind.folder);

  group('the layers\' ＋ 폴더', () {
    test('🎯holds the effects selected, where the first of them stood, open — '
        'one undo', () {
      final layers = s.requireActiveCut.layers;
      final before = chainOf(row);
      select([headerOf(0), headerOf(2)]);
      expect(s.laneVerbs.folderIsOfEffects, isTrue);
      addFolder();
      expect(standing(), ['Folder 1', '  Gaussian Blur', '  Invert', 'Levels']);
      expect(
        s.layerById(row)!.expandedLaneGroups,
        contains(effectGroupLaneId(chainOf(row).first.id)),
        reason: 'what was put in it is still seen',
      );
      expect(
        [for (final layer in s.requireActiveCut.layers) layer.id],
        [for (final layer in layers) layer.id],
        reason: 'and no folder of layers is made',
      );
      s.undo();
      expect(chainOf(row), before);
    });

    test('with none selected, stood on an effect\'s row, is an empty one '
        'right before it', () {
      select(const []);
      s.standOnRow(
        LaneRowAddress(row, effectLaneId(chainOf(row)[1].id, 'levelsGamma')),
      );
      expect(s.laneVerbs.effectStoodOn?.effect, chainOf(row)[1].id);
      addFolder();
      expect(standing(), ['Gaussian Blur', 'Folder 1', 'Levels', 'Invert']);

      // The next is the next of its name, and stands in the folder with what
      // is stood on.
      select([headerOf(2)]);
      addFolder();
      expect(standing(), [
        'Gaussian Blur',
        'Folder 1',
        'Folder 2',
        '  Levels',
        'Invert',
      ]);
      select(const []);
      s.standOnRow(headerOf(3));
      addFolder();
      expect(standing(), [
        'Gaussian Blur',
        'Folder 1',
        'Folder 2',
        '  Folder 3',
        '  Levels',
        'Invert',
      ]);
    });

    test('⛔is the layers\' own where a layer is selected, or no effect is '
        'stood on', () {
      final chain = chainOf(row);
      int folders() => s.requireActiveCut.layers
          .where((layer) => layer.kind == LayerKind.folder)
          .length;
      final before = folders();
      select([LayerRowAddress(row), headerOf(0)]);
      expect(s.laneVerbs.folderIsOfEffects, isFalse);
      addFolder();
      expect(folders(), before + 1);
      select(const []);
      s.standOnRow(LayerRowAddress(row));
      expect(s.laneVerbs.folderIsOfEffects, isFalse);
      addFolder();
      expect(folders(), before + 2);
      select(const []);
      s.standOnRow(LaneRowAddress(row, 'position'));
      expect(s.laneVerbs.folderIsOfEffects, isFalse);
      expect(chainOf(row), chain);
    });

    test('the conte panel\'s ＋ makes one on the video row\'s effects, and '
        'no folder of layers', () {
      final track = s.activeTrack.id;
      final carrier = trackTransformLaneCarrierId(track);
      s.effectsAndFx.addEffectToTrack(track, EffectKind.blur);
      final panel = StoryboardToolbarPanelContext(s);
      select(const []);
      s.standOnRow(LayerRowAddress(row));
      expect(panel.canAddLayerOfKind(LayerKind.folder), isFalse);
      s.standOnRow(headerOf(0, carrier), panel: WorkingPanel.storyboard);
      expect(panel.canAddLayerOfKind(LayerKind.folder), isTrue);
      select([headerOf(0, carrier)]);
      panel.addLayerOfKind(LayerKind.folder);
      expect(standing(carrier), ['Folder 1', '  Gaussian Blur']);
    });
  });

  group('a folder\'s header row stands for all it holds', () {
    setUp(() {
      select([headerOf(0), headerOf(1)]);
      addFolder();
      expect(standing(), ['Folder 1', '  Gaussian Blur', '  Levels', 'Invert']);
      select([headerOf(0)]);
    });

    test('deleted', () {
      s.deleteSelectionSubject();
      expect(standing(), ['Invert']);
      s.undo();
      expect(standing(), hasLength(4));
    });

    test('duplicated, right below it, and copied to another row', () {
      s.effectClipboard.duplicate();
      expect(standing(), [
        'Folder 1',
        '  Gaussian Blur',
        '  Levels',
        'Folder 1',
        '  Gaussian Blur',
        '  Levels',
        'Invert',
      ]);
      expect(
        {for (final effect in chainOf(row)) effect.id},
        hasLength(7),
      );
      s.undo();

      select([headerOf(0)]);
      s.effectClipboard.copy();
      s.effectClipboard.pasteOnto(const ActiveRowChain());
      expect(standing().skip(4), ['Folder 1', '  Gaussian Blur', '  Levels']);
      final track = s.activeTrack.id;
      s.effectClipboard.pasteOnto(TrackChain(track));
      expect(standing(trackTransformLaneCarrierId(track)), [
        'Folder 1',
        '  Gaussian Blur',
        '  Levels',
      ]);
    });

    test('one of it duplicated stays beside itself, in it', () {
      select([headerOf(1)]);
      s.effectClipboard.duplicate();
      expect(standing(), [
        'Folder 1',
        '  Gaussian Blur',
        '  Gaussian Blur',
        '  Levels',
        'Invert',
      ]);
    });

    test('switched off and on by its own switch', () {
      final folder = chainOf(row).first.id;
      s.laneVerbs.toggleLaneEffectEnabled(row, folder, description: 'Off');
      expect(chainOf(row).isOn(chainOf(row)[1]), isFalse);
      expect(chainOf(row).isOn(chainOf(row).last), isTrue);
      expect(chainOf(row)[1].enabled, isTrue);
    });

    test('⛔a row that plays sound takes no folder of pictures\' effects', () {
      s.effectClipboard.copy();
      s.selectLayer(s.activeTrack.seLayers.first.id);
      expect(s.activeLayer!.kind.playsSound, isTrue, reason: '⛔premise');
      expect(s.effectClipboard.canPasteOnto(const ActiveRowChain()), isFalse);
      s.effectClipboard.pasteOnto(const ActiveRowChain());
      expect(chainOf(s.activeLayer!.id), isEmpty);
    });
  });

  group('a name', () {
    Future<void> rename(WidgetTester tester, String to, {String? shows}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => renameActiveLayerWithDialog(context, s),
              child: const Text('rename'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('rename'));
      await tester.pumpAndSettle();
      final field = find.byKey(
        const ValueKey<String>('rename-effect-text-field'),
      );
      expect(field, findsOneWidget);
      if (shows != null) {
        expect(
          tester.widget<TextField>(find.descendant(
            of: field,
            matching: find.byType(TextField),
            matchRoot: true,
          )).controller!.text,
          shows,
        );
      }
      await tester.enterText(field, to);
      await tester.tap(
        find.byKey(const ValueKey<String>('rename-effect-ok-button')),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('🎯is given to every effect selected, by the rows\' own '
        'rename — one undo; to none, its kind\'s again', (tester) async {
      select([headerOf(0), headerOf(2)]);
      expect(
        s.cellInstances.editInstanceSubjectFor(cutsAreThisPanels: false),
        PillSubject.layers,
      );
      await rename(tester, 'Haze', shows: '');
      expect(standing(), ['Haze', 'Levels', 'Haze']);
      s.undo();
      expect(standing(), ['Gaussian Blur', 'Levels', 'Invert']);
      s.redo();

      select([headerOf(0)]);
      await rename(tester, '', shows: 'Haze');
      expect(standing(), ['Gaussian Blur', 'Levels', 'Haze']);
      expect(chainOf(row).first.name, isNull);
    });

    testWidgets('left as its kind\'s own goes on being its kind\'s', (
      tester,
    ) async {
      select(const []);
      s.standOnRow(headerOf(1));
      await rename(tester, 'Levels', shows: 'Levels');
      expect(chainOf(row)[1].name, isNull);
      await rename(tester, 'Night');
      expect(chainOf(row)[1].name, 'Night');
      expect(s.layerById(row)!.name, isNot('Night'));
    });
  });

  test('a row wears its base\'s effects under no name of its own', () {
    // The layers' rename is untouched where no effect is named.
    select([LayerRowAddress(row)]);
    expect(s.laneVerbs.effectsHeadedBySelectedRows, isEmpty);
    s.standOnRow(LayerRowAddress(row));
    expect(s.laneVerbs.effectStoodOn, isNull);
  });
}
