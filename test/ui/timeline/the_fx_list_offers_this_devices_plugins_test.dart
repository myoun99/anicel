import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/camera_path_settings.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/fx_plugins/fx_plugin_library_service.dart';
import 'package:anicel/src/services/fx_plugins/installed_fx_plugins.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/effects_and_fx.dart' show TrackChain;
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show addEffectLabel;
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/model_vocabulary.dart'
    show EffectCategoryWords;
import 'package:anicel/src/ui/timeline/timeline_bar_menus.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:anicel/src/ui/widgets/pill_strip.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/temp_dir.dart';
import '../flyout_test_helpers.dart' show noScreen;

/// I-132: the Fx list offers the plugins this device has installed, a
/// level of their own after the app's picture kinds (I-224-Q1) — each
/// added as an effect of it, and deleted off the device from its row, as
/// the text tool's list keeps this device's fonts. A device that has none
/// shows no such level.
void main() {
  late Directory room;
  setUp(() => room = Directory.systemTemp.createTempSync('anicel_fx_list_'));
  tearDown(() => deleteTempQuietly(room));

  String describing(String id) => jsonEncode({
    'spec': 2,
    'id': id,
    'name': 'Plugin $id',
    'vendor': 'Example',
    'version': '1',
    'can': ['gpu'],
    'params': [
      {
        'id': 'amount',
        'kind': 'number',
        'label': 'Amount',
        'default': 5,
        'min': 0,
        'max': 10,
      },
    ],
  });

  // The device's plugins, each checked by no device: the stand-in's file
  // holds no WGSL.
  Future<InstalledFxPlugins> deviceWith(List<String> ids) async {
    final plugins = InstalledFxPlugins(
      service: FxPluginLibraryService(directoryPath: '${room.path}/fx'),
      check: (_) async => (opened: null, refusal: null),
    );
    addTearDown(plugins.dispose);
    for (final id in ids) {
      final archive = Archive()
        ..add(ArchiveFile.bytes('plugin.wgsl', const <int>[]))
        ..add(ArchiveFile.bytes('plugin.json', utf8.encode(describing(id))));
      await plugins.install(
        ZipEncoder().encodeBytes(archive),
        confirm: (_, {required replacing}) async => true,
      );
    }
    return plugins;
  }

  EditorSessionManager sessionOn(
    InstalledFxPlugins plugins, {
    List<Layer> also = const [],
  }) {
    final session = EditorSessionManager(
      fxPlugins: plugins,
      initialProject: Project(
        id: const ProjectId('fx-list'),
        name: 'Fx list',
        createdAt: DateTime.utc(2026, 10, 30),
        tracks: [
          Track(
            id: const TrackId('t1'),
            name: 'V1',
            cuts: [
              Cut(
                id: const CutId('a'),
                name: 'a',
                duration: 12,
                canvasSize: const CanvasSize(width: 640, height: 360),
                layers: [
                  Layer(
                    id: const LayerId('cel'),
                    name: 'cel',
                    kind: LayerKind.animation,
                    frames: [
                      Frame(
                        id: const FrameId('cel-0'),
                        duration: 1,
                      ),
                    ],
                    timeline: {
                      0: const TimelineExposure.drawing(
                        FrameId('cel-0'),
                        length: 12,
                      ),
                    },
                  ),
                  ...also,
                ],
              ),
            ],
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    return session
      ..selectCut(const CutId('a'))
      ..selectLayer(const LayerId('cel'));
  }

  List<PanelFlyoutEntry> listOf(EditorSessionManager session) =>
      TimelineBarMenus(
        session: session,
        panel: TimelineToolbarPanelContext(session),
      ).effects(noScreen);

  /// Every row of the list, every level down ([flyoutRowsOf]).
  List<PanelFlyoutItem> rowsOf(EditorSessionManager session) =>
      flyoutRowsOf(listOf(session)).toList();

  PanelFlyoutItem entryOf(EditorSessionManager session, String key) =>
      rowsOf(session).singleWhere((item) => item.keyValue == key);

  /// The level [key]'s row opens in [list].
  List<PanelFlyoutEntry> levelOf(List<PanelFlyoutEntry> list, String key) =>
      list
          .whereType<PanelFlyoutItem>()
          .singleWhere((item) => item.keyValue == key)
          .submenuBuilder!();

  PanelFlyoutItem rowOf(EditorSessionManager session, String id) =>
      entryOf(session, 'add-effect-plugin-$id');

  List<LayerEffect> chainOf(EditorSessionManager session) => session
      .repository
      .requireProject()
      .tracks
      .single
      .cuts
      .single
      .layers
      .single
      .effects;

  test('after the picture kinds\' categories and a rule, a level of their '
      'own, one row each — named as an add of it is', () async {
    final session = sessionOn(await deviceWith(['a.b', 'c.d']));
    final picture = levelOf(listOf(session), 'fx-of-picture');
    final categories = EffectCategory.values.length;

    expect(picture.length, categories + 2);
    expect(picture[categories], isA<PanelFlyoutDivider>());
    final head = picture.last as PanelFlyoutItem;
    expect(head.keyValue, 'fx-plugins-of-device');
    expect(head.label, AppText.strings.fxPluginsOfDevice);
    expect(
      [
        for (final row in levelOf(picture, head.keyValue))
          (row as PanelFlyoutItem).label,
      ],
      [
        addEffectLabel('Plugin a.b', AppText.language),
        addEffectLabel('Plugin c.d', AppText.language),
      ],
    );
    expect(rowOf(session, 'a.b').enabled, isTrue);
    expect(
      addEffectLabel('Plugin a.b', AppLanguage.ko),
      AppStrings.of(
        AppLanguage.ko,
      ).tlAddEffectTemplate.replaceAll('{name}', 'Plugin a.b'),
    );
  });

  test('a device with none shows none — no level, no rule of its own',
      () async {
    final session = sessionOn(await deviceWith([]));
    final picture = levelOf(listOf(session), 'fx-of-picture');
    expect(picture, hasLength(EffectCategory.values.length));
    expect(picture.whereType<PanelFlyoutDivider>(), isEmpty);
    expect(
      rowsOf(session).map((row) => row.label),
      isNot(contains(AppText.strings.fxPluginsOfDevice)),
    );
  });

  // 🗣️I-224-Q1 (유저 2026-12-16): 「리스트안 리스트식으로 ae처럼. fx버튼
  // 누르면 프리셋이란 버튼있고, 거기호버하면 프리셋 보여지는식. fx쪽도
  // 음성,영상항목있고, 영상항목에서 블러나 색 조정이나 이런식으로 ae
  // 기반/이름따라서 항목화」.
  test('🎯three heads, each opening its level: the presets, the sound kinds '
      'as they are, the picture kinds by AE\'s categories in AE\'s order; '
      'a picture row\'s sound rows are dimmed, never hidden — and after a '
      'rule, the fx\'s own settings', () async {
    final session = sessionOn(await deviceWith([]));
    final list = listOf(session);
    List<String> keysOf(List<PanelFlyoutEntry> level) => [
      for (final entry in level)
        if (entry is PanelFlyoutItem) entry.keyValue else '—',
    ];

    expect(keysOf(list), [
      'fx-presets',
      'fx-of-sound',
      'fx-of-picture',
      '—',
      'fx-settings',
    ]);
    expect(
      [for (final head in list.whereType<PanelFlyoutItem>()) head.label],
      [
        AppText.strings.tlEffectPresets,
        AppText.strings.tlEffectsOfSound,
        AppText.strings.tlEffectsOfPicture,
        AppText.strings.fxSettings,
      ],
    );
    // With no preset of the device's (I-224), its rule, the window's row and
    // another project's stand after the app's own.
    expect(keysOf(levelOf(list, 'fx-presets')), [
      'add-app-preset-dialogue',
      'add-app-preset-music',
      'add-app-preset-soundEffects',
      'add-app-preset-ambience',
      '—',
      'add-app-preset-transmittedLight',
      'add-app-preset-diffusion',
      'add-app-preset-bokeh',
      'add-app-preset-evening',
      'add-app-preset-night',
      'add-app-preset-underwater',
      'add-app-preset-flashback',
      'add-app-preset-film',
      'add-app-preset-comic',
      'add-app-preset-focusLines',
      'add-app-preset-withoutWhite',
      '—',
      'fx-preset-manage',
      'effects-from-project',
    ]);
    expect(keysOf(levelOf(list, 'fx-of-sound')), [
      'add-effect-equalizer',
      'add-effect-compressor',
      'add-effect-noiseRemoval',
    ]);
    final picture = levelOf(list, 'fx-of-picture');
    expect(keysOf(picture), [
      'fx-category-blurAndSharpen',
      'fx-category-channel',
      'fx-category-colorCorrection',
      'fx-category-distort',
      'fx-category-generate',
      'fx-category-keying',
      'fx-category-matte',
      'fx-category-noiseAndGrain',
      'fx-category-perspective',
      'fx-category-stylize',
      'fx-category-text',
      'fx-category-transition',
    ]);
    expect(
      [for (final row in picture) (row as PanelFlyoutItem).label],
      [
        for (final category in EffectCategory.values)
          category.labelFor(AppText.language),
      ],
    );
    // Where AE keeps each (Adobe's effect list, read 2026-12-16) — the
    // colour key is AE's Linear Color Key; the cel number stands in Text,
    // beside AE's Timecode (I-224-Q2's answer).
    expect(
      {
        for (final category in picture)
          (category as PanelFlyoutItem).keyValue: keysOf(
            levelOf(picture, category.keyValue),
          ),
      },
      {
        'fx-category-blurAndSharpen': [
          'add-effect-blur',
          'add-effect-directionalBlur',
          'add-effect-radialBlur',
          'add-effect-cameraLensBlur',
          'add-effect-fastBoxBlur',
          'add-effect-channelBlur',
          'add-effect-compoundBlur',
          'add-effect-unsharpMask',
          'add-effect-sharpen',
        ],
        'fx-category-channel': [
          'add-effect-arithmetic',
          'add-effect-invert',
          'add-effect-minimax',
          'add-effect-setMatte',
          'add-effect-shiftChannels',
          'add-effect-solidComposite',
        ],
        'fx-category-colorCorrection': [
          'add-effect-blackAndWhite',
          'add-effect-brightnessContrast',
          'add-effect-changeColor',
          'add-effect-changeToColor',
          'add-effect-channelMixer',
          'add-effect-colorBalance',
          'add-effect-colorBalanceHls',
          'add-effect-curves',
          'add-effect-exposure',
          'add-effect-gammaPedestalGain',
          'add-effect-gradientMap',
          'add-effect-hueSaturation',
          'add-effect-leaveColor',
          'add-effect-levels',
          'add-effect-photoFilter',
          'add-effect-selectiveColor',
          'add-effect-tint',
          'add-effect-tritone',
          'add-effect-vibrance',
        ],
        'fx-category-distort': [
          'add-effect-bulge',
          'add-effect-cornerPin',
          'add-effect-displacementMap',
          'add-effect-magnify',
          'add-effect-meshWarp',
          'add-effect-mirror',
          'add-effect-offset',
          'add-effect-opticsCompensation',
          'add-effect-polarCoordinates',
          'add-effect-ripple',
          'add-effect-spherize',
          'add-effect-transform',
          'add-effect-turbulentDisplace',
          'add-effect-twirl',
          'add-effect-warp',
          'add-effect-waveWarp',
        ],
        'fx-category-generate': [
          'add-effect-fourColorGradient',
          'add-effect-beam',
          'add-effect-cellPattern',
          'add-effect-checkerboard',
          'add-effect-circle',
          'add-effect-ellipse',
          'add-effect-fill',
          'add-effect-focusLines',
          'add-effect-gradientRamp',
          'add-effect-grid',
          'add-effect-speedLines',
        ],
        'fx-category-keying': [
          'add-effect-linearColorKey',
          'add-effect-lumaKey',
          'add-effect-unmult',
          'add-effect-mask',
        ],
        'fx-category-matte': [
          'add-effect-matteChoker',
          'add-effect-simpleChoker',
        ],
        'fx-category-noiseAndGrain': [
          'add-effect-fractalNoise',
          'add-effect-median',
          'add-effect-noise',
        ],
        'fx-category-perspective': [
          'add-effect-bevelAlpha',
          'add-effect-bevelEdges',
          'add-effect-dropShadow',
          'add-effect-radialShadow',
        ],
        'fx-category-stylize': [
          'add-effect-colorEmboss',
          'add-effect-emboss',
          'add-effect-findEdges',
          'add-effect-glow',
          'add-effect-halftone',
          'add-effect-mosaic',
          'add-effect-motionTile',
          'add-effect-posterize',
          'add-effect-roughenEdges',
          'add-effect-texturize',
          'add-effect-threshold',
          'add-effect-vignette',
        ],
        'fx-category-text': ['add-effect-celNumber'],
        'fx-category-transition': [
          'add-effect-gradientWipe',
          'add-effect-irisWipe',
          'add-effect-linearWipe',
          'add-effect-radialWipe',
          'add-effect-venetianBlinds',
        ],
      },
    );
    // ⛔EVERY KIND IS LISTED: each added alone, once, somewhere down.
    final adds = [
      for (final row in rowsOf(session))
        if (row.keyValue.startsWith('add-effect-')) row.keyValue,
    ];
    expect(
      adds,
      unorderedEquals([
        for (final kind in effectKindsAddedAlone)
          'add-effect-${kind.jsonValue}',
      ]),
    );
    expect(entryOf(session, 'add-app-preset-dialogue').enabled, isFalse);
    expect(entryOf(session, 'add-effect-equalizer').enabled, isFalse);
    expect(entryOf(session, 'add-effect-blur').enabled, isTrue);
  });

  test('the picture level speaks each language\'s AE — the Japanese as '
      'Adobe\'s effect list writes it', () {
    expect(
      [
        for (final category in EffectCategory.values)
          category.labelFor(AppLanguage.ja),
      ],
      [
        'ブラー＆シャープ',
        'チャンネル',
        'カラー補正',
        'ディストーション',
        '描画',
        'キーイング',
        'マット',
        'ノイズ＆グレイン',
        '遠近',
        'スタイライズ',
        'テキスト',
        'トランジション',
      ],
    );
  });

  test('its row adds an effect of it, at its own values', () async {
    final session = sessionOn(await deviceWith(['a.b']));

    rowOf(session, 'a.b').onSelected!();

    final added = chainOf(session).single;
    expect(added.kind, EffectKind.plugin);
    expect(added.plugin, session.fxPlugins.plugins.single.description);
    expect(added.parameterOf('amount').value, 5);
  });

  test('the V row takes one as it takes an app kind', () async {
    final session = sessionOn(await deviceWith(['a.b']));
    final plugin = session.fxPlugins.plugins.single.description;

    session.effectsAndFx.addEffect(
      const TrackChain(TrackId('t1')),
      EffectKind.plugin,
      plugin: plugin,
    );

    final added = session.repository.requireProject().tracks.single.effects;
    expect(added.single.plugin, plugin);
    expect(chainOf(session), isEmpty, reason: 'not the active row\'s');
  });

  test('on a row that takes no effect its rows are dimmed, as the app '
      'kinds\' are', () async {
    final session = sessionOn(
      await deviceWith(['a.b']),
      also: [
        Layer(
          id: const LayerId('camera'),
          name: 'Camera',
          kind: LayerKind.camera,
          frames: const [],
        ),
      ],
    )..selectLayer(const LayerId('camera'));

    expect(
      entryOf(session, 'add-effect-blur').enabled,
      isFalse,
      reason: '⛔전제',
    );
    expect(rowOf(session, 'a.b').enabled, isFalse);
  });

  test('a row asks its gate of a plugin\'s kind — one that numbers no '
      'drawing takes a plugin, and no cel number', () async {
    final session = sessionOn(
      await deviceWith(['a.b']),
      also: [
        Layer(
          id: const LayerId('adjust'),
          name: 'Adjust',
          kind: LayerKind.adjustment,
          frames: const [],
        ),
      ],
    )..selectLayer(const LayerId('adjust'));

    expect(
      entryOf(session, 'add-effect-celNumber').enabled,
      isFalse,
      reason: '⛔전제',
    );
    expect(rowOf(session, 'a.b').enabled, isTrue);
  });

  test('its row\'s delete takes it off the device, and an effect of it '
      'keeps its lanes', () async {
    final device = await deviceWith(['a.b', 'c.d']);
    final session = sessionOn(device);
    rowOf(session, 'a.b').onSelected!();
    final delete = rowOf(session, 'a.b').actions.single;
    expect(delete.does, PanelFlyoutActionDoes.deletes);
    expect(delete.tooltip, AppText.strings.fxPluginDelete);

    delete.onPressed();
    await pumpEventQueue();

    expect([for (final p in device.plugins) p.description.id], ['c.d']);
    expect(
      rowsOf(session).map((i) => i.keyValue),
      isNot(contains('add-effect-plugin-a.b')),
    );
    expect(chainOf(session).single.plugin!.id, 'a.b');
    expect(chainOf(session).single.lanes, ['amount']);
  });

  // 🗣️every-path-is-bent-where-its-key-stands-Q2 (유저 2026-12-20): 「fx
  // 버튼안에 fx설정버튼 넣는게 나으려나」 → 「그럼 추천대로」.
  test('the fx\'s settings are pressed with no row picked, and set the fx\'s '
      'paths alone', () async {
    addTearDown(() {
      CameraPathSettings.settings.value = const CameraPathSettings();
      CameraPathSettings.ofFx.value = const CameraPathSettings();
    });
    final session = sessionOn(await deviceWith([]));
    session.repository.updateCutLeadingGap(
      cutId: const CutId('a'),
      leadingGapFrames: 4,
    );
    session.selectGlobalFrame(1);
    expect(session.activeCutOrNull, isNull, reason: '⛔premise: a gap');
    expect(
      entryOf(session, 'add-effect-blur').enabled,
      isFalse,
      reason: '⛔premise: nothing to put an effect on',
    );
    expect(entryOf(session, 'fx-settings').enabled, isTrue);

    final rows = levelOf(listOf(session), 'fx-settings');
    expect([for (final row in rows.whereType<PanelFlyoutRow>()) row.keyValue], [
      'fx-path-show',
      'fx-path-range',
      'fx-path-tick-every-row',
      'fx-path-around-row',
    ]);
    final shows = rows.whereType<PanelFlyoutRow>().first.builder(noScreen);
    (shows as PillStrip).items
        .singleWhere((item) => item.keyValue == 'fx-path-show-off')
        .onTap!();
    expect(
      CameraPathSettings.ofFx.value,
      const CameraPathSettings(show: CameraPathShow.off),
    );
    expect(
      CameraPathSettings.settings.value,
      const CameraPathSettings(),
      reason: 'the camera\'s stay the camera\'s',
    );
  });
}
