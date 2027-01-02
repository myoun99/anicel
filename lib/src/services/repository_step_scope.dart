import '../models/attached_layer_resolve.dart' show AttachedMirrorGiven;
import '../models/frame_id.dart';
import '../models/layer_id.dart';
import 'brush_frame_store.dart';
import 'editing/sheet_papers.dart' show sheetsHandedOn;
import 'history_step_scope.dart';
import 'project_repository.dart';

/// A history step as the repository's invariants take it — the
/// [HistoryStepScope] the session gives its history. ↩️`ConteStepScope`
/// until 2026-11-12, when ④ joined the conte's three.
///
/// ① A step is ONE write of the structures
/// ([ProjectRepository.asOneConteWrite]): a step that takes a row out of
/// every cut's conte, or puts it back, does it cut by cut (F-343).
///
/// ② The rows the structure GAVE the cuts in a step go with the step's
/// undo ([ProjectRepository.dropConteFills]). The step's own undo takes
/// back what it did in its cut — the row it mounted on the conte, the
/// folder it made, the conte it made of a row — and the empty rows the
/// other cuts were given for it would keep that row in the structure: the
/// undo would not be one. Nothing else can tell them from rows the user
/// drew on — a picture is not in the model — but the undo can: everything
/// done after its step is undone already.
///
/// ③ The heads the structure PUT ON rows that joined a conte in a step go
/// with the step's undo too ([ProjectRepository.takeOffConteHeads]): a row
/// made a cut's conte wears its track's head, and the step's own undo
/// gives back only what the step wrote — the kind — while no laying lays
/// a row that is in no conte (F-424).
///
/// ④ The links the always-mirror pass GAVE the synced attach rows in a
/// step, and the empty cels it minted for them, go with the step's undo
/// ([ProjectRepository.dropAttachedMirrors]) for ②'s reason: the step's
/// own undo takes back the base cel it made, and the pass only ever adds
/// (관제 2026-11-12, card
/// `undo-leaves-empty-mirror-cels-on-a-synced-attach-row`). And so do those
/// the pass gives in the undo itself: a step that carries panels and their
/// synced rows' pictures into another cut is taken back row by row, and a
/// row whose links are back before its base's panels are was given an empty
/// cel for each panel that had come (2026-12-31).
///
/// ⑤ A step is ONE edit of the cels too ([BrushFrameStore.asOneEdit]), and
/// so is its undo and its redo: a step that lands many cels — a paste over
/// a range, a colour verb, a 확정 over a folder — is heard once, naming
/// every cel it crossed, however many it lands. 🔬F-615 (S5_BA cut 352, a
/// pixel paste landing 127 cels): an announcement each, every one walking
/// every picture the frames keep, cost the step about 1.5 s of its 2.5 s,
/// and its undo and its redo as much again; as one edit, about 0.2 s.
///
/// ⑥ The rows the structure LET GO OF in a step come back into it with the
/// step's undo ([ProjectRepository.bringConteRowsBack]): the rows its own
/// undo puts in the cuts say what each wears there, and not how the next cut
/// is given one.
///
/// ⑦ The rows the structure MOVED in a step stand again as they stood with
/// the step's undo ([ProjectRepository.standRowsAsTheyStood]), in the cuts
/// its commands did not write as in those they did.
///
/// ⑧ The LINK TABLE is as it was before the step with the step's undo
/// ([ProjectRepository.linkRowsAsTheyWere]), the rows the structure gives
/// the cuts again linked as those it took were.
///
/// ⑨ THE SHEETS SHOW what they showed before the step, whichever cut's paper
/// each cut reads after it ([sheetsHandedOn]) — and with the step's undo lie
/// where they lay.
final class RepositoryStepScope implements HistoryStepScope {
  RepositoryStepScope(
    this._repository, {
    required BrushFrameStore cels,
    Iterable<BrushFrameStore> sheets = const [],
  }) : _cels = cels,
       _sheets = sheets;

  final ProjectRepository _repository;
  final BrushFrameStore _cels;

  /// The stores of the sheets' handwriting.
  final Iterable<BrushFrameStore> _sheets;

  @override
  Object? execute(void Function() write) => _made(write);

  @override
  void undo(void Function() write, List<Object> made) {
    for (final (rows: _, :sheets) in made.reversed.cast<_StepMade>()) {
      for (final laid in sheets.reversed) {
        laid.takeBack();
      }
    }
    final steps = [
      for (final (:rows, sheets: _) in made.cast<_StepMade>()) ?rows,
    ];
    final back = _repository.asOneConteWrite(() {
      _cels.asOneEdit(write);
      _repository.dropConteFills({for (final step in steps) ...step.fills});
      _repository.takeOffConteHeads([
        for (final step in steps) ...step.heads,
      ]);
      _repository.dropAttachedMirrors([
        for (final step in steps) ...step.mirrors,
      ]);
      // The last step first, as they are undone.
      _repository.bringConteRowsBack([
        for (final step in steps.reversed) ...step.forgotten,
      ]);
      _repository.standRowsAsTheyStood({
        for (final step in steps.reversed) ...step.stood,
      });
      // The first that changed it found it as it is to be.
      if (steps.map((step) => step.links).nonNulls.firstOrNull
          case final links?) {
        _repository.linkRowsAsTheyWere(links);
      }
    });
    final had = {
      for (final step in steps)
        for (final link in step.mirrorsTaken) _nameOf(link),
    };
    _repository.dropAttachedMirrors([
      for (final link in back.mirrors)
        if (!had.contains(_nameOf(link))) link,
    ]);
  }

  static (LayerId, FrameId, FrameId) _nameOf(AttachedMirrorGiven link) =>
      (link.rowId, link.baseCel, link.cel);

  @override
  Object? redo(void Function() write) => _made(write);

  _StepMade? _made(void Function() write) {
    final was = _repository.currentProject;
    final rows = _rowsMade(write);
    final sheets = switch ((was, _repository.currentProject)) {
      (final was?, final now?) => sheetsHandedOn(_sheets, was: was, now: now),
      _ => const <CelsLaid>[],
    };
    return rows == null && sheets.isEmpty ? null : (rows: rows, sheets: sheets);
  }

  ConteWriteMade? _rowsMade(void Function() write) {
    final made = _repository.asOneConteWrite(() => _cels.asOneEdit(write));
    return made.fills.isEmpty &&
            made.heads.isEmpty &&
            made.mirrors.isEmpty &&
            made.mirrorsTaken.isEmpty &&
            made.forgotten.isEmpty &&
            made.stood.isEmpty &&
            made.links == null
        ? null
        : made;
  }
}

/// What one step made that its own undo leaves: in the project, and on the
/// sheets.
typedef _StepMade = ({ConteWriteMade? rows, List<CelsLaid> sheets});
