import 'package:flutter/widgets.dart';

import '../../models/label_words.dart';

/// The work on screen's own words for its colour labels
/// (`Project.labelWords`), handed down to what writes a label: a chip that
/// reads them here ([of]) is written again when they move, and only then.
///
/// Read as the program's language is (`AppText.language`), and for the same
/// reason: what writes a label is deep in panels that have no work to ask.
/// A window over the editor stands outside this scope and is made as it
/// opens, so it reads the work on screen's as they are then ([onScreen]).
class LabelWordsScope extends StatefulWidget {
  const LabelWordsScope({
    super.key,
    required this.changes,
    required this.read,
    required this.openSettings,
    required this.child,
  });

  /// What tells of a change of the work — its words among the rest.
  final Listenable changes;

  /// The work's words now.
  final LabelWords Function() read;

  /// Opens the work on screen's 「색 라벨 설정」.
  final VoidCallback openSettings;

  final Widget child;

  /// The words of the work on screen, as the scope last read them — for
  /// what is made outside it.
  static LabelWords onScreen = LabelWords.none;

  /// Opens the work on screen's 「색 라벨 설정」 — the label list's gear,
  /// wherever the list is opened from; null with no editor up.
  static VoidCallback? settingsOnScreen;

  /// The words a label under [context] is written in.
  static LabelWords of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LabelWordsHanded>()?.words ??
      onScreen;

  @override
  State<LabelWordsScope> createState() => _LabelWordsScopeState();
}

class _LabelWordsScopeState extends State<LabelWordsScope> {
  late LabelWords _words = _read();

  LabelWords _read() => LabelWordsScope.onScreen = widget.read();

  @override
  void initState() {
    super.initState();
    widget.changes.addListener(_heard);
    LabelWordsScope.settingsOnScreen = widget.openSettings;
  }

  @override
  void didUpdateWidget(LabelWordsScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A merge is made anew on each build of the host: heard again.
    oldWidget.changes.removeListener(_heard);
    widget.changes.addListener(_heard);
    LabelWordsScope.settingsOnScreen = widget.openSettings;
    _words = _read();
  }

  @override
  void dispose() {
    widget.changes.removeListener(_heard);
    if (LabelWordsScope.settingsOnScreen == widget.openSettings) {
      LabelWordsScope.settingsOnScreen = null;
      LabelWordsScope.onScreen = LabelWords.none;
    }
    super.dispose();
  }

  void _heard() {
    final now = _read();
    if (now != _words) {
      setState(() => _words = now);
    }
  }

  @override
  Widget build(BuildContext context) =>
      _LabelWordsHanded(words: _words, child: widget.child);
}

class _LabelWordsHanded extends InheritedWidget {
  const _LabelWordsHanded({required this.words, required super.child});

  final LabelWords words;

  @override
  bool updateShouldNotify(_LabelWordsHanded oldWidget) =>
      oldWidget.words != words;
}
