/// PICK-7: files in a document provider with no filesystem path behind them
/// — Google Drive and its kind on Android. A project is worked on in a copy
/// and handed back; a medium the import window takes is read through a copy
/// and carried.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/path_names.dart';
import 'anicel_incremental_writer.dart' show AnicelWrittenSpans;
import 'app_documents.dart';
import 'move_into_folder.dart';
import 'session_scratch.dart';

/// A document the OS handed over with no filesystem path behind it: the
/// provider answers to [uri] and reads and writes it; [name] is what it is
/// called there, [length] its size when the provider says.
@immutable
class ProviderDocument {
  const ProviderDocument({required this.uri, required this.name, this.length});

  /// The document one item of a native answer names — `{uri, name, size}`,
  /// a provider's name and size when it said — or null for an item with no
  /// URI. Read in this one place for every answer that names documents: a
  /// pick's, a folder's files ([ProviderDocuments.filesIn]).
  static ProviderDocument? ofItem(Map<Object?, Object?> item) {
    final uri = item['uri'];
    if (uri is! String || uri.isEmpty) {
      return null;
    }
    final name = item['name'];
    final size = item['size'];
    return ProviderDocument(
      uri: uri,
      name: name is String && name.isNotEmpty ? name : fileNameOfPath(uri),
      length: size is int ? size : null,
    );
  }

  final String uri;
  final String name;
  final int? length;

  @override
  bool operator ==(Object other) =>
      other is ProviderDocument &&
      other.uri == uri &&
      other.name == name &&
      other.length == length;

  @override
  int get hashCode => Object.hash(uri, name, length);

  @override
  String toString() => 'ProviderDocument($name, $uri)';
}

/// A provider that did not take — or did not give — the bytes asked of it.
class ProviderDocumentRefused implements Exception {
  const ProviderDocumentRefused(this.document, this.reason);

  final ProviderDocument document;
  final String reason;

  @override
  String toString() => '${document.name}: $reason';
}

/// Handing [workingCopy] back to the [document] it was opened from, at the
/// end of a save ([ProviderDocuments.handBackOf]).
final class DocumentHandBack {
  const DocumentHandBack._(this.workingCopy, this.document, this._before);

  final String workingCopy;
  final ProviderDocument document;

  /// The copy's length and last bytes when the save began, while the
  /// document held what it held — null when it was not known to, and then
  /// only the whole file can go.
  final ({int length, Uint8List tail})? _before;

  /// Hands the copy back: the spans [wrote] says the save wrote, when it
  /// says, or the whole copy. Throws [ProviderDocumentRefused] when the
  /// provider does not take it.
  Future<void> publish({
    AnicelWrittenSpans? wrote,
    void Function(double)? onProgress,
  }) => ProviderDocuments._handBack(
    this,
    wrote: wrote,
    onProgress: onProgress,
  );
}

/// One document on its way into its working copy ([ProviderDocuments.copyIn]).
class ProviderCopy {
  ProviderCopy._(this.destination, this.refusal, this.length)
    : done = refusal.then((why) => why == null);

  /// Where the working copy stands once [done] answers true.
  final String destination;

  /// The document's size — what [moved] is a share of: the one the provider
  /// gave as it was picked ([ProviderDocument.length]), or else its answer
  /// when asked now; null when it says none.
  /// ↩️Only the pick's: a document a new run reopened from Recents was
  /// remembered by its name alone, and its copy had no percent (board
  /// recent-drive-document-opens-without-percent, F-608).
  final Future<int?> length;

  /// True once the whole document stands at [destination]; false when the
  /// provider refused it or the copy was stopped.
  final Future<bool> done;

  /// Why the document did not come: what the provider said (its error, or
  /// `cancelled`) — null once it stands at [destination]. H72: the native
  /// side always said why, and the copy kept only that it had failed.
  final Future<String?> refusal;

  /// How many bytes have come so far.
  Future<int> moved() => ProviderDocuments._moved(destination);

  /// Stops the copy; what came so far goes with it.
  void stop() => unawaited(
    ProviderDocuments._call('cancelDocumentCopy', {
      'destinationPath': destination,
    }),
  );
}

/// 🗣️유저 2026-09-27 ([[android-cloud-project-open-Q1]]): 「드라이브 파일을
/// 그대로 읽고, 저장은 통째로 다시 쓴다」 — then 「통째로 다시쓸수밖에
/// 없는건가? 증분저장못하고, 일단진행해줘」.
///
/// 🚨★★★**A WORKING COPY, BECAUSE THE ARCHIVE IS READ WHERE IT LIES.** A
/// saved cel is `{path, offset, length}` into the project file and is read
/// back on demand; carried media reach the native decoders as a path and a
/// span. None of that goes through a provider's stream: the descriptor a
/// provider hands out cannot be reopened by path when it is another app's
/// private cache, a provider that streams through a pipe cannot be read at
/// an offset at all, and a save has to read the old file while it writes
/// the new one, which a document being rewritten cannot give it. So the
/// project is copied into this run's room once, when it opens
/// ([SessionScratch.openedFolder]); saved THERE like any local file —
/// incrementally; and handed back after every save ([handBackOf]). The
/// answer carried this road as its own fallback (「안 되면 「작업본」으로
/// 가야 한다」).
///
/// The second half of the answer (PICK-7): the hand-back writes only the
/// spans the save wrote, where the provider lets a document be written in
/// place and the document still holds what the copy held before the save;
/// the whole file otherwise, as every save did until then. A cloud
/// provider may still upload the whole file; the device no longer writes
/// it whole.
///
/// ⚠️A file on the device's own storage is never one of these: the native
/// side finds its real path first, whichever tab of the picker it came
/// through, so it is read and saved in place with no copy at all.
abstract final class ProviderDocuments {
  /// Test seam for the native half — the channel is unreachable from a
  /// Dart test, as every picker's is.
  /// ⚠️Reset in `test/flutter_test_config.dart` ([debugReset]).
  @visibleForTesting
  static Future<Map<Object?, Object?>?> Function(
    String method,
    Map<String, Object?> arguments,
  )?
  debugChannel;

  /// Forgets every document and working copy, and the seam.
  @visibleForTesting
  static void debugReset() {
    debugChannel = null;
    _known.clear();
    _documentOfCopy.clear();
    _inStep.clear();
  }

  /// Every document this run has been handed, by URI.
  static final Map<String, ProviderDocument> _known = {};

  /// The document each working copy stands for, by the COPY's path, latest
  /// last. By the copy and not by the document: one document can be brought
  /// in more than once in a run — opened again after its tab closed, picked
  /// twice for an import — and each copy is let go of on its own ([letGo]).
  static final Map<String, String> _documentOfCopy = {};

  /// The working copies whose document holds what they hold, as far as
  /// this run knows: poured in ([copyIn], [adoptAsWorkingCopy]) or handed
  /// back since ([DocumentHandBack.publish]). A save takes its copy out
  /// before it writes ([handBackOf]); the hand-back that lands puts it back.
  static final Set<String> _inStep = {};

  /// Whether [path] names a provider document rather than a file.
  static bool isDocumentUri(String path) => path.startsWith('content://');

  /// Keeps [document]'s name for the steps after the pick that only have
  /// its URI.
  static void remember(ProviderDocument document) {
    _known[document.uri] = document;
  }

  /// The document [uri] names, when this run has been handed it.
  static ProviderDocument? known(String uri) => _known[uri];

  /// What [pathOrUri] is called: the provider's own name for a document,
  /// the file name for anything else.
  static String nameOf(String pathOrUri) =>
      _known[pathOrUri]?.name ?? fileNameOfPath(pathOrUri);

  /// The working copy [uri] is being worked on in this run, if any — the
  /// latest one.
  static String? workingCopyOf(String uri) {
    String? latest;
    for (final MapEntry(key: copy, value: document)
        in _documentOfCopy.entries) {
      if (document == uri) {
        latest = copy;
      }
    }
    return latest;
  }

  /// The document [path] is the working copy of — or null for every other
  /// file, which is to say nearly always.
  static ProviderDocument? documentBehind(String path) {
    final spelled = path.replaceAll(r'\', '/');
    final uri = _documentOfCopy[spelled];
    if (uri == null) {
      return null;
    }
    return _known[uri] ?? ProviderDocument(uri: uri, name: nameOf(spelled));
  }

  /// Starts bringing [uri] into a fresh working copy.
  static ProviderCopy copyIn(String uri) {
    final destination = _freshWorkingCopy(nameOf(uri));
    final refusal = _call('copyDocument', {
      'uri': uri,
      'destinationPath': destination,
    }).then((answer) {
      if (answer?['status'] != 'granted') {
        // What came so far is gone already (the native side drops its part
        // file); the folder made for it goes too.
        _discardFolderOf(destination);
        return '${answer?['error'] ?? answer?['status'] ?? 'unavailable'}';
      }
      _documentOfCopy[destination] = uri;
      _inStep.add(destination);
      return null;
    });
    final picked = _known[uri]?.length;
    return ProviderCopy._(
      destination,
      refusal,
      picked != null ? Future.value(picked) : _sizeOf(uri),
    );
  }

  /// What the provider says [uri]'s size is (the native `documentItem`, the
  /// question a pick asks); null when it says none.
  static Future<int?> _sizeOf(String uri) async {
    final size = (await _call('describeDocument', {'uri': uri}))?['size'];
    return size is int ? size : null;
  }

  /// [staged] — a whole project the picker has just poured into [document]
  /// — becomes that document's working copy: MOVED into the room, not
  /// copied, so the one file on this device is the one the saves carry on
  /// in. Answers where it stands now.
  static String adoptAsWorkingCopy(ProviderDocument document, String staged) {
    final destination = _freshWorkingCopy(document.name);
    // The room and the staging folder need not share a volume.
    moveFileOnto(staged, destination);
    remember(document);
    _documentOfCopy[destination] = document.uri;
    _inStep.add(destination);
    return destination;
  }

  /// [path] is not worked on any more: when it is a working copy, it goes —
  /// the file and the document's claim on it. Anything else is left alone:
  /// a real file a picker placed is the person's.
  static void letGo(String path) {
    final spelled = path.replaceAll(r'\', '/');
    _inStep.remove(spelled);
    if (_documentOfCopy.remove(spelled) != null) {
      _discardFolderOf(spelled);
    }
  }

  /// The folder of its own a working copy was made in ([_freshWorkingCopy]),
  /// and whatever it holds.
  static void _discardFolderOf(String copy) {
    try {
      File(copy).parent.deleteSync(recursive: true);
    } on FileSystemException {
      // The room is swept when the run ends.
    }
  }

  /// The hand-back a save of [workingCopy] ends in — null for a file no
  /// document stands behind, which is to say nearly always.
  ///
  /// 🚨TAKEN BEFORE THE SAVE WRITES: from here until the hand-back lands
  /// the document is not known to hold what the copy holds, so a save that
  /// fails half-way, or goes to a failed copy and hands nothing back, leaves
  /// the next one to hand back the whole file.
  static DocumentHandBack? handBackOf(String workingCopy) {
    final document = documentBehind(workingCopy);
    if (document == null) {
      return null;
    }
    final spelled = workingCopy.replaceAll(r'\', '/');
    return DocumentHandBack._(
      workingCopy,
      document,
      _inStep.remove(spelled) ? _standing(spelled) : null,
    );
  }

  /// [copy]'s length and its last bytes as it stands — what the document
  /// holds too, while the two are in step; null when it cannot be read.
  static ({int length, Uint8List tail})? _standing(String copy) {
    try {
      final file = File(copy).openSync();
      try {
        final length = file.lengthSync();
        final tail = length < _tailBytes ? length : _tailBytes;
        file.setPositionSync(length - tail);
        return (length: length, tail: file.readSync(tail));
      } finally {
        file.closeSync();
      }
    } on FileSystemException {
      return null;
    }
  }

  /// How much of the end of a copy is held up against its document before
  /// spans are written in: the directory a save writes last, and the end
  /// record a reader finds first.
  static const int _tailBytes = 4096;

  /// [handBack] landed: only the spans [wrote] says the save wrote, where
  /// the document held what the copy held before it and the provider lets
  /// it be written in place — whole otherwise. In step after either.
  static Future<void> _handBack(
    DocumentHandBack handBack, {
    required AnicelWrittenSpans? wrote,
    void Function(double)? onProgress,
  }) async {
    final before = handBack._before;
    if (wrote == null ||
        before == null ||
        !await _spliced(handBack, wrote, before, onProgress: onProgress)) {
      await _pourWhole(handBack, onProgress: onProgress);
    }
    onProgress?.call(1);
    _inStep.add(handBack.workingCopy.replaceAll(r'\', '/'));
  }

  /// Whether the provider took the spans [wrote] of the copy into the
  /// document in place. ⚠️False is never a refusal: the native side
  /// answers no when it cannot write in place at all, or finds the
  /// document is not the copy as it stood [before] — or when it began and
  /// could not finish, which leaves the document mid-way. The whole file
  /// goes in every case, as it always did.
  static Future<bool> _spliced(
    DocumentHandBack handBack,
    AnicelWrittenSpans wrote,
    ({int length, Uint8List tail}) before, {
    void Function(double)? onProgress,
  }) async {
    final workingCopy = handBack.workingCopy;
    final length = File(workingCopy).lengthSync();
    final spans = wrote.spansWithin(length);
    var going = 0;
    for (var at = 0; at < spans.length; at += 2) {
      going += spans[at + 1] - spans[at];
    }
    final answer = await _watched(
      _call('writeDocumentSpans', {
        'uri': handBack.document.uri,
        'sourcePath': workingCopy,
        'spans': spans,
        'length': length,
        'expectedLength': before.length,
        'expectedTail': before.tail,
      }),
      moving: going,
      under: workingCopy,
      onProgress: onProgress,
    );
    return answer?['status'] == 'granted';
  }

  /// The whole working copy into its document — how every save of such a
  /// project ended until a provider could be handed spans. Throws
  /// [ProviderDocumentRefused] when the provider does not take it.
  static Future<void> _pourWhole(
    DocumentHandBack handBack, {
    void Function(double)? onProgress,
  }) => _pour(handBack.workingCopy, handBack.document, onProgress: onProgress);

  /// The whole file at [path] into [document], over what it held. Throws
  /// [ProviderDocumentRefused] when the provider does not take it.
  static Future<void> _pour(
    String path,
    ProviderDocument document, {
    void Function(double)? onProgress,
  }) async {
    final answer = await _watched(
      _call('writeDocument', {'uri': document.uri, 'sourcePath': path}),
      moving: File(path).lengthSync(),
      under: path,
      onProgress: onProgress,
    );
    if (answer?['status'] != 'granted') {
      throw ProviderDocumentRefused(document, _refusal(answer));
    }
  }

  static String _refusal(Map<Object?, Object?>? answer) =>
      '${answer?['error'] ?? answer?['status'] ?? 'unavailable'}';

  /// Moves [source] — a file, or a folder and everything in it — into the
  /// folder [folder] stands for, under its own name, as [moveIntoFolder]
  /// moves one into a folder on a disk: a file of its name there is
  /// written over, a folder of its name takes what the moved one held. A
  /// folder with no filesystem path is worked through its documents —
  /// Google Drive's, which Android's folder window lists
  /// (handing-many-outputs-to-a-drive-folder-is-refused-on-android, 유저
  /// 2026-12-04: 「지금은 가능한걸 불가능하다고 닫아버리고있는거같아서」).
  ///
  /// What went in is gone from where it was, as a move leaves it. Throws
  /// [ProviderDocumentRefused] when the provider does not take something —
  /// what went in before it stays there, and the rest stays here.
  static Future<void> pourIntoFolder(
    String source,
    ProviderDocument folder,
  ) async {
    final isFolder = FileSystemEntity.isDirectorySync(source);
    final name = fileNameOfPath(source);
    final answer = await _call('documentIn', {
      'uri': folder.uri,
      'name': name,
      'folder': isFolder,
    });
    final placed = _documentsOf(answer)?.firstOrNull;
    if (placed == null) {
      throw ProviderDocumentRefused(
        ProviderDocument(uri: folder.uri, name: name),
        _refusal(answer),
      );
    }
    if (!isFolder) {
      await _pour(source, placed);
      File(source).deleteSync();
      return;
    }
    final children = Directory(source).listSync()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final child in children) {
      await pourIntoFolder(child.path, placed);
    }
    Directory(source).deleteSync();
  }

  /// The files directly in the folder [folder] stands for — a folder in it
  /// brings nothing, as one on a disk opens (H93-Q1) — each remembered by
  /// its name ([remember]); null when the provider will not list it.
  static Future<List<ProviderDocument>?> filesIn(
    ProviderDocument folder,
  ) async {
    final files = _documentsOf(
      await _call('documentsIn', {'uri': folder.uri}),
    );
    for (final file in files ?? const <ProviderDocument>[]) {
      remember(file);
    }
    return files;
  }

  /// The documents a native [answer] names, or null when it grants none.
  static List<ProviderDocument>? _documentsOf(Map<Object?, Object?>? answer) {
    final items = answer?['items'];
    if (answer?['status'] != 'granted' || items is! List) {
      return null;
    }
    return [
      for (final item in items.whereType<Map<Object?, Object?>>())
        ?ProviderDocument.ofItem(item),
    ];
  }

  /// [writing]'s answer, with the share of the [moving] bytes the native
  /// side has counted [under] that path told to [onProgress] as it goes.
  static Future<Map<Object?, Object?>?> _watched(
    Future<Map<Object?, Object?>?> writing, {
    required int moving,
    required String under,
    void Function(double)? onProgress,
  }) async {
    var finished = false;
    final answer = writing.whenComplete(() => finished = true);
    if (onProgress != null && moving > 0) {
      while (!finished) {
        await Future.any<void>([
          answer.then<void>((_) {}),
          Future<void>.delayed(_progressEvery),
        ]);
        if (!finished) {
          onProgress((await _moved(under) / moving).clamp(0.0, 1.0));
        }
      }
    }
    return answer;
  }

  static const Duration _progressEvery = Duration(milliseconds: 250);

  /// A folder of its own in this run's room, holding a file under the
  /// document's own name — the name the session, its tab and a backup show.
  static String _freshWorkingCopy(String name) {
    final folder =
        '${SessionScratch.openedFolder().replaceAll(r'\', '/')}/'
        '${DateTime.now().microsecondsSinceEpoch}';
    Directory(folder).createSync(recursive: true);
    return '$folder/${_fileNameFor(name)}';
  }

  /// [name] as a file name: a provider's name may hold what a path cannot.
  static String _fileNameFor(String name) {
    final safe = name.replaceAll(RegExp(r'[/\\:*?"<>|\x00-\x1f]'), '_').trim();
    return safe.isEmpty ? 'project' : safe;
  }

  static Future<int> _moved(String path) async {
    final answer = await _invokeValue('documentTransferred', {'path': path});
    return answer is int ? answer : 0;
  }

  /// A native answer, or null when the channel is missing or threw.
  static Future<Map<Object?, Object?>?> _call(
    String method,
    Map<String, Object?> arguments,
  ) async {
    final override = debugChannel;
    if (override != null) {
      return override(method, arguments);
    }
    try {
      return await AppStorage.channel.invokeMapMethod<Object?, Object?>(
        method,
        arguments,
      );
    } on Object {
      return null;
    }
  }

  static Future<Object?> _invokeValue(
    String method,
    Map<String, Object?> arguments,
  ) async {
    final override = debugChannel;
    if (override != null) {
      return (await override(method, arguments))?['value'];
    }
    try {
      return await AppStorage.channel.invokeMethod<Object?>(method, arguments);
    } on Object {
      return null;
    }
  }
}
