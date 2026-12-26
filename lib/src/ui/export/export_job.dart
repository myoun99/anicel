import 'package:flutter/foundation.dart';

import '../../models/export_spec.dart';
import '../../services/persistence/app_export_settings.dart'
    show ExportDestination;
import 'tdts_handed_over.dart';

/// A queued export: the SPEC snapshot plus the output location. The job
/// renders against the project state AT RUN TIME (잡 클릭=복원 편집 —
/// the spec is the restorable part; the picture is whatever the film says
/// when the job runs). Session-only — the queue does not survive an app
/// restart.
enum ExportJobStatus {
  queued,
  running,
  succeeded,
  failed,
  cancelled;

  bool get isFinished => switch (this) {
    ExportJobStatus.queued || ExportJobStatus.running => false,
    _ => true,
  };
}

/// The frames IN/OUT keep of what the Sequence tab covers, inclusive and
/// from 0 on the scope's own axis: cut-local, or the whole track's. Null at
/// an end is that end of the axis.
typedef ExportTrim = ({int? inFrame, int? outFrame});

const ExportTrim untrimmedExport = (inFrame: null, outFrame: null);

/// What a job says of its FILM, beside how its files are written (the
/// spec): the name typed in the field they are named in — empty when
/// nothing was, and they are called what the export covers as it is in the
/// form (F-404); null when a rule names them (cels, sheets) — and what a
/// sequence's IN/OUT kept.
typedef ExportOfFilm = ({String? typedName, ExportTrim trim});

class ExportJob {
  const ExportJob({
    required this.id,
    required this.spec,
    required this.destination,
    required this.ofFilm,
    this.tdtsInto,
    this.status = ExportJobStatus.queued,
    this.completed = 0,
    this.total = 0,
    this.message,
  });

  final int id;
  final ExportTabSpec spec;

  /// Where the outputs go, frozen when the job was queued: a folder, or its
  /// lone file's own path (위치 선행 — asked before the job exists) — or
  /// handed over when the queue is done, where a place can only be asked
  /// of what is made (drive-folder-windows-Q1). A file's place the job has
  /// outgrown is asked again when the queue is run (F-221).
  final ExportDestination destination;

  /// What the window said of the film when the job was queued.
  final ExportOfFilm ofFilm;

  /// The TDTS files its timesheets go into as a tab each, asked when the job
  /// was queued as its place was — null where they are files of their own.
  final TdtsHandedOver? tdtsInto;

  final ExportJobStatus status;
  final int completed;
  final int total;

  /// Failure/summary text for the finished states.
  final String? message;

  ExportTab get tab => spec.tab;

  static const Object _unset = Object();

  ExportJob copyWith({
    ExportTabSpec? spec,
    ExportDestination? destination,
    ExportJobStatus? status,
    int? completed,
    int? total,
    Object? message = _unset,
  }) => ExportJob(
    id: id,
    spec: spec ?? this.spec,
    destination: destination ?? this.destination,
    ofFilm: ofFilm,
    tdtsInto: tdtsInto,
    status: status ?? this.status,
    completed: completed ?? this.completed,
    total: total ?? this.total,
    message: identical(message, _unset) ? this.message : message as String?,
  );
}

/// The render queue (세션 내 비영속): jobs in enqueue order, one runner at
/// a time. Pure state — the executor (EX7) drives it; the queue column
/// renders it.
class ExportQueueModel extends ChangeNotifier {
  final List<ExportJob> _jobs = [];
  int _nextId = 1;

  List<ExportJob> get jobs => List.unmodifiable(_jobs);

  bool get isEmpty => _jobs.isEmpty;

  bool get hasRunning =>
      _jobs.any((job) => job.status == ExportJobStatus.running);

  ExportJob? get nextQueued {
    for (final job in _jobs) {
      if (job.status == ExportJobStatus.queued) {
        return job;
      }
    }
    return null;
  }

  ExportJob enqueue({
    required ExportTabSpec spec,
    required ExportDestination destination,
    ExportOfFilm ofFilm = (typedName: null, trim: untrimmedExport),
    TdtsHandedOver? tdtsInto,
  }) {
    final job = ExportJob(
      id: _nextId,
      spec: spec,
      destination: destination,
      ofFilm: ofFilm,
      tdtsInto: tdtsInto,
    );
    _nextId += 1;
    _jobs.add(job);
    notifyListeners();
    return job;
  }

  ExportJob? jobById(int id) {
    for (final job in _jobs) {
      if (job.id == id) {
        return job;
      }
    }
    return null;
  }

  /// Applies [update] to the job; a missing id is a no-op (the job may
  /// have been removed while its runner was reporting).
  void update(int id, ExportJob Function(ExportJob job) update) {
    for (var i = 0; i < _jobs.length; i += 1) {
      if (_jobs[i].id == id) {
        _jobs[i] = update(_jobs[i]);
        notifyListeners();
        return;
      }
    }
  }

  /// Removes the job; a RUNNING job stays (cancel it first — the runner
  /// owns its lifecycle).
  bool remove(int id) {
    for (var i = 0; i < _jobs.length; i += 1) {
      if (_jobs[i].id == id) {
        if (_jobs[i].status == ExportJobStatus.running) {
          return false;
        }
        _jobs.removeAt(i);
        notifyListeners();
        return true;
      }
    }
    return false;
  }

  void clearFinished() {
    final before = _jobs.length;
    _jobs.removeWhere((job) => job.status.isFinished);
    if (_jobs.length != before) {
      notifyListeners();
    }
  }
}
