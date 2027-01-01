import '../../tool/affected_tests.dart' show RunBatch, RunSide;

/// The side of a run in one checkout alone: it asks [take] for the suites of
/// each batch of the files left, and hands the batch to [run].
RunSide theOneSide({
  required Future<int> Function(List<String> left) take,
  required RunBatch run,
}) => (
  take: (left, {required half, required wanted}) => take(left),
  run: run,
  putDown: () {},
  stepOut: () {},
);
