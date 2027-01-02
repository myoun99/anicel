import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show SingleActivator;

import 'package:anicel/src/models/brush_group.dart';
import 'package:anicel/src/models/brush_group_id.dart';
import 'package:anicel/src/models/brush_preset.dart';
import 'package:anicel/src/models/brush_preset_id.dart';
import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/services/brush_hand_overlay.dart';
import 'package:anicel/src/services/brush_preset_file_service.dart';
import 'package:anicel/src/services/color_palette_file_service.dart';
import 'package:anicel/src/ui/brush/brush_hand_settings_store.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart' show CanvasTool;
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show EditorActionIds;
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_activator_codec.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_presets.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_settings_store.dart';
import 'package:anicel/src/ui/shortcuts/touch_shortcuts.dart';

import 'public_settings_kind.dart';
import 'the_folders_a_public_release_saved.dart';
import 'the_presets_a_public_release_saved.dart';

/// Every kind a public release leaves a sample of: what of the settings
/// room a person made — brushes, colours, keys, presets, papers, what they
/// brought — which nothing but the file can give back. The rest of the room
/// is [settingsWithNoSample].
///
/// ↩️Four of them till 1.0.1, which gave people two more to make (the fx
/// presets, the layer colours') and left no sample of either; the tips, the
/// fonts, the papers, the plugins and the export presets had been in 1.0.0
/// with none.
final List<PublicSettingsKind> publicSettingsKinds = [
  publicFxPresets,
  publicLayerColorPresets,
  publicInnerLayerPresets,
  publicMotionPresets,
  publicExportPresets,
  publicBrushTips,
  publicFonts,
  publicSheetForms,
  publicFxPlugins,
  PublicSettingsKind(
    name: 'brush_presets',
    version: BrushPresetFileService.libraryVersion,
    write: (path) async {
      final library = _sampleBrushLibrary();
      await BrushPresetFileService(filePath: path).save(library);
      return _brushLibraryFactsOf(library);
    },
    read: (path) async => _brushLibraryFactsOf(
      await BrushPresetFileService(filePath: path).loadOrDefaults(),
    ),
  ),
  PublicSettingsKind(
    name: 'color_palette',
    version: ColorPaletteFileService.version,
    write: (path) async {
      final palettes = _samplePalettes();
      await ColorPaletteFileService(filePath: path).save(palettes);
      return _paletteFactsOf(palettes);
    },
    read: (path) async => _paletteFactsOf(
      await ColorPaletteFileService(filePath: path).loadOrDefaults(),
    ),
  ),
  PublicSettingsKind(
    name: 'shortcut_overrides',
    version: ShortcutSettingsStore.version,
    write: (path) async {
      final keys = _sampleShortcuts();
      await ShortcutSettingsStore(filePath: path).save(
        shortcutSettingsPayload(
          inUse: keys.inUse,
          recorded: keys.recorded,
          userPresets: keys.userPresets,
          touch: keys.touch,
        ),
      );
      return _shortcutFactsOf(
        inUse: keys.inUse,
        userPresets: keys.userPresets,
        recordedUnder: (layout) => keys.recorded[layout] ?? const {},
        touch: keys.touch,
      );
    },
    read: (path) async {
      // As `EditorShortcutBindings.restore` reads it: the same call, the
      // same idea of which actions are still there.
      final bindings = EditorShortcutBindings();
      try {
        final saved = shortcutSettingsFromPayload(
          await ShortcutSettingsStore(filePath: path).load(),
          keeps: bindings.keeps,
        );
        if (saved == null) {
          return const {'read': 'nothing'};
        }
        return _shortcutFactsOf(
          inUse: saved.inUse,
          userPresets: saved.userPresets,
          recordedUnder: (layout) => switch (layout) {
            final ShortcutPreset preset => saved.recorded[preset] ?? const {},
            final UserShortcutPreset mine => mine.recorded,
          },
          touch: saved.touch,
        );
      } finally {
        bindings.dispose();
      }
    },
  ),
  PublicSettingsKind(
    name: 'brush_hand_settings',
    version: BrushHandSettingsStore.version,
    write: (path) async {
      await BrushHandSettingsStore(filePath: path).save({
        for (final MapEntry(key: tool, value: hand) in _sampleHands.entries)
          brushHandKey(tool, _handBrush): brushHandOverlay(
            file: _handBrushFile,
            hand: hand,
            byName: (_) => true,
          ),
      });
      return {
        for (final MapEntry(key: tool, value: hand) in _sampleHands.entries)
          tool.name: brushFactsOf(hand),
      };
    },
    read: (path) async {
      final bank = await BrushHandSettingsStore(filePath: path).load();
      return {
        for (final tool in _sampleHands.keys)
          tool.name: switch (bank[brushHandKey(tool, _handBrush)]) {
            // As the workspace lays it back over the brush it picks.
            final overlay? => brushFactsOf(
              brushSettingsUnderHand(_handBrushFile, overlay),
            ),
            null => 'none',
          },
      };
    },
  ),
];

/// The rest of the settings room (`appSettingsEntries`), which leaves no
/// sample: a switch, a number or a place among those the app offers, or
/// what the app wrote down by itself. One a later build cannot read stands
/// at its default, and a person sets it again as they set it.
///
/// ⚠️Named one by one, so a store added to the room is on neither list and
/// the test that reads both asks which it is.
const settingsWithNoSample = {
  'accent_settings.json',
  'audio_sync_settings.json',
  'camera_look_settings.json',
  'camera_path_settings.json',
  'canvas_scrollbar_settings.json',
  'clip_import_settings.json',
  'frame_count_settings.json',
  'frame_grid_settings.json',
  'fx_path_settings.json',
  'input_settings.json',
  'language_settings.json',
  'launch_notice.json',
  'layer_color_settings.json',
  'memory_settings.json',
  'onion_skin_settings.json',
  'pixel_verb_settings.json',
  'recent_projects.json',
  'save_settings.json',
  'sheet_laying_settings.json',
  'ui_scale.json',
  'usage_stats.json',
  'window.json',
  'workspace_colors.json',
  'workspace_layout.json',
};

/// A brush library's groups' names in order, and for each brush its name,
/// the group it sits in and how it draws.
Map<String, Object?> _brushLibraryFactsOf(BrushPresetLibraryData library) => {
  'groups': [for (final group in library.groups) group.name],
  'brushes': [
    for (final preset in library.presets)
      {
        'name': preset.name,
        'group': [
          for (final group in library.groups)
            if (group.id == preset.groupId) group.name,
        ].firstOrNull,
        ...brushFactsOf(preset.settings),
      },
  ],
};

/// Brushes someone made: two in groups of their own, one folded, and one
/// in the root — none of them a built-in, so a library read as the
/// defaults holds none of them.
BrushPresetLibraryData _sampleBrushLibrary() {
  const inks = BrushGroupId('public-inks');
  const paint = BrushGroupId('public-paint');
  return (
    groups: const [
      BrushGroup(id: inks, name: 'Inks'),
      BrushGroup(id: paint, name: 'Paint', collapsed: true),
    ],
    presets: [
      BrushPreset(
        id: const BrushPresetId('public-g-pen'),
        name: 'My G-pen',
        groupId: inks,
        settings: BrushSettings(
          size: 7.5,
          opacity: 0.75,
          flow: 0.5,
          hardness: 0.25,
          spacing: 0.125,
        ),
      ),
      BrushPreset(
        id: const BrushPresetId('public-wash'),
        name: 'Wash',
        groupId: paint,
        settings: BrushSettings(
          size: 48,
          opacity: 0.5,
          flow: 0.25,
          hardness: 0,
          spacing: 0.25,
        ),
      ),
      BrushPreset(
        id: const BrushPresetId('public-sketch'),
        name: 'Rough pencil',
        settings: BrushSettings(
          size: 3,
          opacity: 0.875,
          hardness: 0.5,
          spacing: 0.0625,
        ),
      ),
    ],
  );
}

/// Each palette's name, the colours it holds by their places — with their
/// names — whether it is locked or folded, and the palette shown.
Map<String, Object?> _paletteFactsOf(ColorPaletteState state) => {
  'palettes': [
    for (final palette in state.palettes)
      {
        'name': palette.name,
        'places': {
          for (final (place, colour) in palette.slots.indexed)
            if (colour != null) '$place': [colour.color, colour.name],
        },
        'locked': palette.locked,
        'folded': palette.folded,
      },
  ],
  'shown': state.defaultPalette.name,
};

/// Palettes someone made: colours at places of their choosing, some named,
/// one palette locked and one folded, and the second one shown — none of it
/// the starter palette a machine with none begins on.
ColorPaletteState _samplePalettes() {
  List<PaletteColor?> placed(Map<int, PaletteColor> colours) => [
    for (var place = 0; place < NamedPalette.slotCount; place++)
      colours[place],
  ];
  return ColorPaletteState(
    palettes: [
      NamedPalette(
        id: 'public-skin',
        name: 'Skin',
        slots: placed({
          0: const PaletteColor(0xFFE8B89A, name: 'base'),
          1: const PaletteColor(0xFFC98B6E, name: 'shadow'),
          7: const PaletteColor(0xFFF6D8C4),
        }),
        locked: true,
      ),
      NamedPalette(
        id: 'public-night',
        name: 'Night',
        slots: placed({
          2: const PaletteColor(0xFF1B2A49),
          29: const PaletteColor(0x80FFFFFF, name: 'mist'),
        }),
        folded: true,
      ),
    ],
    defaultId: 'public-night',
  );
}

/// The layout in use, each of the user's layouts — its name, the preset it
/// stands on, its own keys and what was recorded over them — what was
/// recorded over each shipped preset, and the touch gestures.
///
/// Each key as a PC presses it ([_asAPcPressesIt]): a sample a Mac saved
/// reads back with its ⌘ as Ctrl on a PC (I-142-Q8), and the facts are the
/// same either way.
Map<String, Object?> _shortcutFactsOf({
  required ShortcutLayout inUse,
  required List<UserShortcutPreset> userPresets,
  required Map<String, List<SingleActivator>> Function(ShortcutLayout)
  recordedUnder,
  required Map<String, TouchGesture?> touch,
}) => {
  'inUse': inUse.id,
  'presets': [
    for (final preset in userPresets)
      {
        'id': preset.id,
        'name': preset.name,
        'base': preset.base.name,
        'keys': _keysFacts(preset.ownKeys),
        'recorded': _keysFacts(recordedUnder(preset)),
      },
  ],
  'recorded': {
    for (final preset in ShortcutPreset.values)
      if (recordedUnder(preset) case final keys when keys.isNotEmpty)
        preset.name: _keysFacts(keys),
  },
  'touch': {
    for (final MapEntry(:key, :value) in touch.entries) key: value?.name,
  },
};

Map<String, Object?> _keysFacts(Map<String, List<SingleActivator>> keys) => {
  for (final MapEntry(:key, :value) in keys.entries)
    key: [for (final activator in value) _asAPcPressesIt(activator)],
};

Map<String, Object?> _asAPcPressesIt(SingleActivator activator) =>
    singleActivatorToJson(
      commandIsMeta() ? commandSwapped(activator) : activator,
    );

/// Keys someone set: a layout of their own on the TVPaint preset, made
/// with two keys and with one recorded over it later, and in use; a key
/// recorded over Clip Studio's; a gesture moved and one taken off. Each
/// command key as this machine presses it ([platformActivator]).
({
  ShortcutLayout inUse,
  Map<ShortcutLayout, Map<String, List<SingleActivator>>> recorded,
  List<UserShortcutPreset> userPresets,
  Map<String, TouchGesture?> touch,
})
_sampleShortcuts() {
  final mine = UserShortcutPreset(
    id: 'public-my-keys',
    name: 'My keys',
    base: ShortcutPreset.tvpaint,
    keys: {
      EditorActionIds.frameNext: [
        const SingleActivator(LogicalKeyboardKey.keyL),
      ],
      EditorActionIds.framePrevious: [
        const SingleActivator(LogicalKeyboardKey.keyJ),
        const SingleActivator(LogicalKeyboardKey.keyJ, shift: true),
      ],
    },
  );
  return (
    inUse: mine,
    recorded: {
      ShortcutPreset.clipStudio: {
        EditorActionIds.redo: [
          platformActivator(
            const SingleActivator(
              LogicalKeyboardKey.keyY,
              control: true,
              alt: true,
            ),
          ),
        ],
      },
      mine: {
        EditorActionIds.playbackToggle: [
          const SingleActivator(LogicalKeyboardKey.keyK),
        ],
      },
    },
    userPresets: [mine],
    touch: {
      EditorActionIds.redo: TouchGesture.fourFingerTap,
      EditorActionIds.undo: null,
    },
  );
}

/// The brush the hand set things on.
const BrushPresetId _handBrush = BrushPresetId('public-g-pen');

/// [_handBrush] as its file holds it.
final BrushSettings _handBrushFile = BrushSettings(
  size: 10,
  opacity: 1,
  flow: 1,
  hardness: 1,
  spacing: 0.1,
);

/// What the hand set on [_handBrush] with each tool — two memories of one
/// brush ([brushHandKey]).
final Map<CanvasTool, BrushSettings> _sampleHands = {
  CanvasTool.brush: _handBrushFile.copyWith(size: 24, opacity: 0.5),
  CanvasTool.eraser: _handBrushFile.copyWith(
    size: 60,
    hardness: 0.25,
    flow: 0.75,
  ),
};

/// How a brush draws — its gap where its stamps stand. ⚠️1.0.1's stood
/// nearer than the gap it wrote, and are read where they stood
/// (`withItsStampsWhereTheyStood`): what its files are told to hold is that.
Map<String, Object?> brushFactsOf(BrushSettings settings) => {
  'size': settings.shape.size,
  'opacity': settings.shape.opacity,
  'flow': settings.shape.flow,
  'hardness': settings.shape.hardness,
  'spacing': settings.shape.spacing,
};
