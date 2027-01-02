import 'package:flutter/widgets.dart';

import '../editor_session_manager.dart';
import '../shortcuts/editor_action_registry.dart' show EditorActionIds;
import 'media_pool_picks.dart';

/// The keys of the shared pill that act on what is SELECTED. ⛔Not its two
/// pastes: what they act on is where you stand.
const _actOnTheSelection = {
  EditorActionIds.editInstance,
  EditorActionIds.editAutoName,
  EditorActionIds.editCut,
  EditorActionIds.editCopy,
  EditorActionIds.editUnlink,
  EditorActionIds.editDuplicate,
  EditorActionIds.editMerge,
  EditorActionIds.editDelete,
};

/// Whether [actionId] is the POOL's to answer, and its answer: a key that
/// acts on what is selected, while the pool on the screen is what picked
/// something ([MediaPoolPicks.holdsKeys]). It has an answer to Delete; the
/// others do nothing there.
///
/// ↩️Every such key spoke to the timeline or the storyboard, whichever was
/// touched last, and a pick in the pool lets go of what those had selected:
/// with files picked, Delete took the block under the playhead out of the
/// timeline and 잘라내기 lifted it (관제 2027-01-01).
bool poolTakesKey(MediaPoolPicks picks, String actionId) {
  if (!picks.holdsKeys || !_actOnTheSelection.contains(actionId)) {
    return false;
  }
  if (actionId == EditorActionIds.editDelete) {
    picks.deletePicked();
  }
  return true;
}

/// A key's [act], which the pool did not take, done — and where it moved
/// what you stand on or wrote the project, the pool lets go of its picks, as
/// it does of a press anywhere else: the keys are the panel's LAST touched
/// (유저 2026-09-24 「마지막으로 만진 패널」), and a key that acts on the
/// sheet touches it. ↩️A file picked, a step to another block and Delete
/// took the file.
///
/// An undo is no touch: the pool's own delete taken back leaves its picks,
/// and the keys, where they were.
void actPastThePool(
  EditorSessionManager session,
  String actionId,
  VoidCallback act,
) {
  final picks = session.mediaPoolPicks;
  if (picks.items.value.isEmpty ||
      actionId == EditorActionIds.undo ||
      actionId == EditorActionIds.redo) {
    act();
    return;
  }
  final project = session.repository.currentProject;
  final stood = _standsOf(session);
  act();
  // In its turn: a step may wait for the picture it goes to.
  session.standsWithItsPicture.inTurn(
    () {
      if (!identical(session.repository.currentProject, project) ||
          _standsOf(session) != stood) {
        picks.clear();
      }
    },
    repeated: false,
    stays: true,
  );
}

Object _standsOf(EditorSessionManager session) => (
  session.workingPanel,
  session.activeCutId,
  session.currentRow,
  session.currentFrameIndex,
  session.playbackRig.playback.isPlaying,
);

/// The pool where it stands on the screen: while it is mounted — a panel is
/// built only while it shows (`WorkingPanelSurface`) — [picks] has the keys,
/// and [onDelete] is what Delete does.
class MediaPoolKeySeat extends StatefulWidget {
  const MediaPoolKeySeat({
    super.key,
    required this.picks,
    required this.onDelete,
    required this.child,
  });

  final MediaPoolPicks picks;
  final VoidCallback onDelete;
  final Widget child;

  @override
  State<MediaPoolKeySeat> createState() => _MediaPoolKeySeatState();
}

class _MediaPoolKeySeatState extends State<MediaPoolKeySeat> {
  @override
  void initState() {
    super.initState();
    _sit();
  }

  @override
  void didUpdateWidget(MediaPoolKeySeat oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.picks, widget.picks)) {
      oldWidget.picks.leave(this);
      _sit();
    }
  }

  void _sit() => widget.picks.sit(this, () => widget.onDelete());

  @override
  void dispose() {
    widget.picks.leave(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
