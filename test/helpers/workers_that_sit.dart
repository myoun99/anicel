import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import 'poll_until.dart';

/// Jobs for workers that sit where they are till they are let go, and say
/// that they do — over memory every isolate reads, so neither side needs a
/// turn of the other's to hear it.
final class WorkersThatSit {
  WorkersThatSit(this.count) : _at = calloc<Int32>(count + 1);

  final int count;

  /// Whether they are let go, and after it one for each that sits.
  final Pointer<Int32> _at;

  /// How many sit, or have sat.
  int get sat => [
    for (var i = 1; i <= count; i += 1) _at[i],
  ].fold(0, (all, one) => all + one);

  void letGo() => _at[0] = 1;

  /// Once every job is over.
  void free() => calloc.free(_at);

  /// What the [index]-th worker runs: whether it was let go — not, where
  /// nobody had by [waitPatience].
  bool Function() job(int index) => _sitting(_at.address, 1 + index);
}

/// ⚠️Made HERE: the closure crosses with what it names alone.
bool Function() _sitting(int address, int mine) => () {
  final at = Pointer<Int32>.fromAddress(address);
  at[mine] = 1;
  final waited = Stopwatch()..start();
  while (at[0] == 0) {
    if (waited.elapsed > waitPatience) {
      return false;
    }
    sleep(const Duration(milliseconds: 1));
  }
  return true;
};
