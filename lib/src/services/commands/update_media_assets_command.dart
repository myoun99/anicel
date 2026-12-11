import '../../models/media_asset.dart';
import '../../models/media_folder.dart';
import '../command.dart';
import '../project_repository.dart';

/// Replaces the project's media pool in one undo step (import, rename,
/// remove — the pool list is the unit, like the instruction vocabulary).
/// Clip references stay untouched: pool edits never rewrite links, only
/// [RelinkMediaAssetCommand] does.
///
/// The pool is its files AND its folders (I-221): [mediaFolders] replaces
/// the folders in the same step — a folder made holding a file is one
/// undo — and null leaves them as they are.
class UpdateMediaAssetsCommand implements Command {
  UpdateMediaAssetsCommand({
    required this.repository,
    required this.mediaAssets,
    this.mediaFolders,
    this.description = 'Edit media pool',
  });

  final ProjectRepository repository;
  final List<MediaAsset> mediaAssets;
  final List<MediaFolder>? mediaFolders;

  @override
  final String description;

  List<MediaAsset>? _previousAssets;
  List<MediaFolder>? _previousFolders;
  bool _hasExecuted = false;

  @override
  void execute() {
    final project = repository.requireProject();
    _previousAssets ??= project.mediaAssets;
    _previousFolders ??= project.mediaFolders;
    repository.updateMediaPool(mediaAssets, folders: mediaFolders);
    _hasExecuted = true;
  }

  @override
  void undo() {
    final previousAssets = _previousAssets;
    if (!_hasExecuted || previousAssets == null) {
      throw StateError('Command has not been executed.');
    }
    repository.updateMediaPool(
      previousAssets,
      folders: mediaFolders == null ? null : _previousFolders,
    );
  }
}
