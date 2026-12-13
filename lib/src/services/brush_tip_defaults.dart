import '../models/brush_tip_entry.dart';
import '../models/brush_tip_mask.dart';
import 'brush_tip_mask_defaults.dart';
import 'brush_tip_masks_the_user_drew.dart';
import 'brush_preset_defaults.dart' show BuiltinBrushName;

/// The tips that ship with the app, as library entries.
///
/// These are GENERATED (fixed-seed, see `brush_tip_mask_defaults.dart`) or
/// the bytes of a tip the user drew (`brush_tip_masks_the_user_drew.dart`),
/// so they never touch the disk: the library merges them in on every launch
/// and the index only records the tips a user brought. That also keeps
/// their bytes exactly what the fingerprint tests lock — a file could
/// drift, the code cannot.
final List<BrushTipEntry> defaultBrushTipEntries = List.unmodifiable([
  _entry(chalkBrushTipMask, 'Chalk'),
  _entry(splatterBrushTipMask, 'Splatter'),
  _entry(grainBrushTipMask, 'Grain'),
  _entry(bristleBrushTipMask, 'Bristle'),
  _entry(spongeBrushTipMask, 'Sponge'),
  _entry(wetBlotBrushTipMask, 'Wet Blot'),
  _entry(starBrushTipMask, 'Star'),
  _entry(flakeBrushTipMask, 'Snowflake'),
  _entry(ringBrushTipMask, 'Ring'),
  _entry(leafBrushTipMask, 'Leaf'),
  _entry(grassClumpBrushTipMask, 'Grass Tuft'),
  _entry(paperGrainTextureMask, 'Paper Grain'),
  _entry(canvasWeaveTextureMask, 'Canvas Weave'),
  _entry(coldPressTextureMask, 'Cold Press'),
  _entry(pencilSideBrushTipMask, 'Pencil Side'),
  _entry(graphiteToothTextureMask, 'Graphite Tooth'),
  _entry(coloredPencilGrainBrushTipMask, 'Colored Pencil Grain'),
  for (final (index, lead) in pencilLeadBrushTipMasks.indexed)
    _entry(
      lead,
      'Pencil Lead ${index ~/ pencilLeadFacesPerStep + 1}-'
      '${index % pencilLeadFacesPerStep + 1}',
    ),
  for (final (index, crumb) in pencilCrumbBrushTipMasks.indexed)
    _entry(crumb, 'Pencil Crumb ${index + 1}'),
  for (final (index, lead) in hardLeadBrushTipMasks.indexed)
    _entry(lead, 'Hard Lead ${index + 1}'),
]);

BrushTipEntry _entry(BrushTipMask mask, String name) => BrushTipEntry(
  id: mask.id,
  name: name,
  size: mask.size,
  mask: mask,
  builtIn: true,
);

/// [defaultBrushTipEntries], each named by [nameOf] — made at every launch,
/// since the tips are generated and never stored.
List<BrushTipEntry> namedDefaultBrushTips(BuiltinBrushName nameOf) => [
  for (final entry in defaultBrushTipEntries)
    entry.copyWith(name: nameOf(entry.id, entry.name)),
];
