import '../../models/bitmap_surface.dart';
import '../../models/brush_frame_key.dart';
import '../brush_frame_editing_coordinator.dart';
import '../brush_frame_store.dart' show CopiedPicture;
import '../cache_invalidation_executor.dart';
import '../command.dart';
import 'cel_snapshot_step.dart';

/// A cel's whole picture replaced as one undo step: [frameKey]'s cel takes
/// [picture], its pixels with their texts and photos, and keeps its id, its
/// name and its blocks — what a paste lays on a synced attach row
/// (`picturesHungInBlocks`, F-545).
///
/// Another picture is told of as it is itself
/// ([BrushFrameStore.isNotAsSaved]), and an undo puts back what was told
/// with the picture it was told of.
class CelPictureReplaceCommand
    with CelSnapshotStep, CelPictureEditStep
    implements Command {
  CelPictureReplaceCommand({
    required this.coordinator,
    required this.frameKey,
    required this.description,
    required CopiedPicture picture,
    this.cacheInvalidationSink,
  }) : _picture = picture.surface,
       _toldOfTheOther = picture.notAsSaved;

  @override
  final BrushFrameEditingCoordinator coordinator;
  @override
  final BrushFrameKey frameKey;
  @override
  final CacheInvalidationSink? cacheInvalidationSink;

  @override
  final String description;

  final BitmapSurface _picture;

  /// Whether the picture the cel does not show — [_picture] till the step
  /// lands, the one it had from then on — is not what was saved.
  bool _toldOfTheOther;

  @override
  BitmapSurface edited(BitmapSurface picture) => _picture;

  @override
  void execute() {
    super.execute();
    _tellOfTheOneShown();
  }

  @override
  void undo() {
    super.undo();
    _tellOfTheOneShown();
  }

  void _tellOfTheOneShown() {
    if (surfaces == null) {
      return;
    }
    final store = coordinator.frameStore;
    final now = _toldOfTheOther;
    _toldOfTheOther = store.isNotAsSaved(frameKey);
    now ? store.tellNotAsSaved(frameKey) : store.settleAsItIs(frameKey);
  }
}
