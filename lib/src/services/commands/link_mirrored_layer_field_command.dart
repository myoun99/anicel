import '../../models/cut_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/project.dart';
import '../project_lookup.dart';
import '../project_repository.dart';
import 'link_mirror.dart';
import 'mirrored_field_command.dart';

/// Writes ONE shared layer field through every link mirror of the layer in
/// a single command (linked members are "the same layer" seen from
/// different cuts — its name, mark, kind, blend and static opacity are one,
/// while whether each use shows it is that use's own since T9), and one
/// undo step restores every member's own previous value.
///
/// 🚨ONE law for the name, mark and kind commands — three copies of the
/// same execute/undo walk (the audit's clone scan, 2026-09-03) — and the
/// blend's and the static opacity's since F-278. [write] is the field
/// written on a layer, [read] its getter. The walk itself is every shared
/// field's, a cut's too ([MirroredFieldCommand]).
///
/// Every member is read in ONE walk of the project and written in one
/// ([ProjectRepository.updateLayers]): a head is worn by a row in every cut
/// of its track ([headMirrorTargets]).
///
/// 🚨WHICH FIELDS ARE SHARED: all of a row's but its EYE — 🗣️F-278 (유저
/// 2026-10-04): 「보이기만 독립적으로 하고」, and F-743 (유저 2026-12-22):
/// 「겸용컷, 시트 올리기 내리기 버튼도 그냥 동기화. 링크되있도록.」 The
/// timesheet flag, the clip and the track matte were each cut's own till
/// then, on nobody's word: a row button added is a [LayerFieldCommand]
/// unless someone thinks of the twin cut
/// (`a_row_of_a_linked_cut_is_one_row_test` presses every one of them).
class LinkMirroredLayerFieldCommand<T>
    extends MirroredFieldCommand<LayerId, T> {
  LinkMirroredLayerFieldCommand({
    required super.repository,
    required this.cutId,
    required this.layerId,
    required super.value,
    required this.fieldName,
    required T Function(Layer layer) read,
    required LayerFieldWith<T> write,
    this.ofTheHead = true,
    this.ofTheCameraHead = false,
  }) : _read = read,
       _write = write;

  /// The cut the write is made from — null in a gap, where a track's own row
  /// is pressed still (B5③, 2026-08-17: the storyboard's rail).
  final CutId? cutId;
  final LayerId layerId;
  final String fieldName;
  final T Function(Layer layer) _read;
  final LayerFieldWith<T> _write;

  /// Whether the field is part of the row's HEAD — what a track's conte
  /// rows wear as one across its cuts ([headMirrorTargets], I-73): the name,
  /// the label, the blend, the static opacity, a folder's fold.
  ///
  /// ⛔The KIND is not — the head the proposal drew lists 「이름 · 라벨 ·
  /// 블렌드 · 불투명도 · 눈 · 어태치 구성 · fx 구성」 and no kind. It is what
  /// makes a row a cut's conte at all: the storyboard toggle turns ONE
  /// cut's conte back into a drawing row, and the others keep theirs. It
  /// reaches the link group alone, as it always did.
  final bool ofTheHead;

  /// Whether the field is part of the head a track's CAMERAS wear as one
  /// ([cameraHeadTargets], I-73 ④) as well — the name, the twirl and the
  /// static opacity (F-363), and not the label (🗣️I-73-camera-row-Q1:
  /// 「색라벨은 컷마다」).
  final bool ofTheCameraHead;

  @override
  String get description => 'Update layer $fieldName $layerId';

  // Anywhere lookup: track-owned SE rows are not in the cut's layer list but
  // carry marks like every row (unified layer controls). SE rows are never
  // linked and sit in no conte group, so their target set is just themselves.
  @override
  List<LayerId> membersOf(Project project) =>
      switch (cutWritingRow(project, layerId, standing: cutId)) {
        null => [layerId],
        final cutId when ofTheHead => headMirrorRows(
          project,
          cutId: cutId,
          layerId: layerId,
          cameraHead: ofTheCameraHead,
        ),
        final cutId => linkMirrorRows(project, cutId: cutId, layerId: layerId),
      };

  @override
  List<T> valuesOf(Project project, List<LayerId> members) => [
    for (final row in members) _read(requireLayerAnywhere(project, row)),
  ];

  @override
  void writeAll(List<({LayerId member, T value})> writes) =>
      repository.updateLayers({
        for (final (:member, :value) in writes)
          member: (layer) => _write(layer, value),
      });
}

/// One layer field written: [layer] with the field at [value].
typedef LayerFieldWith<T> = Layer Function(Layer layer, T value);
