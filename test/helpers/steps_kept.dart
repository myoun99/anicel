import 'package:anicel/src/services/command.dart' show Command;
import 'package:anicel/src/services/commands/brush_lift_move_history_command.dart';
import 'package:anicel/src/services/history_manager.dart';

/// A history that keeps how many landings each move landing of a step had
/// made as the step came to it, and once it had landed.
class StepsKept extends HistoryManager {
  final derivesAtTheStep = <int>[];
  final derivesAfterIt = <int>[];

  @override
  void executeAsOneStep(String description, List<Command> commands) {
    final landings = commands.whereType<BrushLiftMoveHistoryCommand>();
    derivesAtTheStep.addAll([for (final one in landings) one.derivesHere]);
    super.executeAsOneStep(description, commands);
    derivesAfterIt.addAll([for (final one in landings) one.derivesHere]);
  }
}
