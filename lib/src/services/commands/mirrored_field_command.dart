import '../../models/project.dart';
import '../command.dart';
import '../project_repository.dart';

/// Writes ONE value through every member of a link group in a single
/// command, and one undo step puts each member's own previous value back.
///
/// 🚨ONE walk for every shared field: a layer's through its link mirrors
/// ([LinkMirroredLayerFieldCommand] — every one but its eye) and a cut's
/// through its 겸용 siblings ([LinkedCutFieldCommand] — its drawing guides
/// and its colour label). Each family was its own copy of this execute/undo
/// walk until the audit's clone scan caught them — the layer's three on
/// 2026-09-03, the cut's two on 2026-09-26. [A] addresses one member; a
/// family names its members, reads their field and writes it.
///
/// The members are read and written ALL AT ONCE ([valuesOf], [writeAll]):
/// a family that can find and write every member in one walk of the
/// project does ([LinkMirroredLayerFieldCommand]), and one that reads and
/// writes them one by one says so ([MirroredOneByOne]).
///
/// 🔬a-shift-click-over-cuts-hangs-the-app-at-1500-cuts (2026-11-30): a
/// conte row's head is worn by its row in every cut of the track, and the
/// walk read and wrote them one by one — each a walk of the whole project,
/// and each write its settling: the cut count squared. Twirling the conte
/// row's lanes down took 18 s at 300 cuts (a test build).
abstract class MirroredFieldCommand<A, T> implements Command {
  MirroredFieldCommand({required this.repository, required this.value});

  final ProjectRepository repository;
  final T value;

  /// Every member the value lands on, each once.
  List<A> membersOf(Project project);

  /// What the value is AT [member] — [value] itself, but for a field that
  /// names something of its own cut: a track matte names a row, and each cut
  /// has its own (`UpdateLayerMatteCommand`).
  T valueAt(Project project, A member) => value;

  /// Each of [members]' value of the field in [project], in their order.
  List<T> valuesOf(Project project, List<A> members);

  /// Writes each value into its member's field.
  void writeAll(List<({A member, T value})> writes);

  List<({A member, T previous, T next})>? _targets;

  @override
  void execute() {
    _targets ??= _read(repository.requireProject());
    writeAll([
      for (final target in _targets!)
        (member: target.member, value: target.next),
    ]);
  }

  List<({A member, T previous, T next})> _read(Project project) {
    final members = membersOf(project);
    final values = valuesOf(project, members);
    return [
      for (final (index, member) in members.indexed)
        (
          member: member,
          previous: values[index],
          next: valueAt(project, member),
        ),
    ];
  }

  @override
  void undo() {
    final targets = _targets;
    if (targets == null) {
      throw StateError('Command has not been executed.');
    }
    writeAll([
      for (final target in targets)
        (member: target.member, value: target.previous),
    ]);
  }
}

/// A family whose members are read and written one by one: a cut's through
/// its 겸용 siblings — a few — and a layer's kind, whose write each cut
/// refuses on its own (`ProjectRepository.updateLayerKind`).
mixin MirroredOneByOne<A, T> on MirroredFieldCommand<A, T> {
  /// [member]'s value of the field in [project].
  T valueOf(Project project, A member);

  /// Writes [value] into [member]'s field.
  void writeTo(A member, T value);

  @override
  List<T> valuesOf(Project project, List<A> members) => [
    for (final member in members) valueOf(project, member),
  ];

  @override
  void writeAll(List<({A member, T value})> writes) {
    for (final (:member, :value) in writes) {
      writeTo(member, value);
    }
  }
}
