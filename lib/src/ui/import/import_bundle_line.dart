part of 'import_file_table.dart';

/// What a bundle's line says for the rows in it (🗣️I-233-Q1 = 가, 유저
/// 2026-12-22: 「목록 안에 폴더처럼」).
class ImportBundleLine {
  const ImportBundleLine({
    required this.name,
    required this.hint,
    required this.note,
    required this.count,
    required this.into,
    required this.makesACut,
    required this.folded,
  });

  /// What it is called: its cut's number, or its folder's name.
  final String name;

  /// What a name is asked for as, where it has none.
  final String hint;

  /// The folder it was opened from, beside a cut's number.
  final String note;

  /// How many rows are in it.
  final String count;

  /// Where they go.
  final String into;

  /// Whether that is a cut that is not there yet.
  final bool makesACut;

  /// Whether its rows are out of sight.
  final bool folded;
}

/// What the bundles' lines ask and do, and where a drag of rows lands: in a
/// bundle, or in none.
class ImportBundleVerbs {
  const ImportBundleVerbs({
    required this.kind,
    required this.onFolded,
    required this.onRename,
    required this.onSize,
    required this.onLetOut,
    required this.takes,
    required this.onMoved,
    required this.chipOf,
  });

  /// What a bundle's rows come in as, asked on its line.
  final ImportColumn<Object?> kind;

  /// The bundles at the keys [folded], or opened.
  final void Function(Iterable<String> keys, bool folded) onFolded;

  /// The number, or the name, of the bundle at a key pressed.
  final void Function(String key) onRename;

  /// The size of the cuts the bundles at the keys make, pressed.
  final void Function(Iterable<String> keys) onSize;

  /// The bundles at the keys gone, the rows in them in none.
  final void Function(Iterable<String> keys) onLetOut;

  /// Whether a drag of [rows] changes anything let go in the bundle at
  /// [into] — null, in none.
  final bool Function(List<String> rows, String? into) takes;
  final void Function(List<String> rows, String? into) onMoved;

  /// What a row carried is called on the drag's chip.
  final DragChipItem Function(String key) chipOf;
}

/// The rows of the list a drag carries, by their keys.
final class ImportRowsDrag {
  const ImportRowsDrag(this.rows);

  final List<String> rows;
}

/// [child] — the list — taking the rows a drag of them lets go on it: into
/// the bundle whose line or row they are over, or out of any.
///
/// 🗣️I-233 (유저 2026-12-21): 「거기안에 타임라인처럼 드래그해서 항목들
/// 넣을수있음」. One target over the whole list, not one a row: a row that
/// turns them away stands on a list that would take them out.
class _BundleDropList extends StatelessWidget {
  const _BundleDropList({
    required this.verbs,
    required this.verdict,
    required this.over,
    required this.bundleAt,
    required this.child,
  });

  final ImportBundleVerbs verbs;

  /// The answer the drag's chip wears.
  final ValueNotifier<bool?> verdict;

  /// The bundle a drag would land in, by its key.
  final ValueNotifier<String?> over;

  /// The bundle whose line or row is at a place — null, none's.
  final String? Function(Offset globalPosition) bundleAt;

  final Widget child;

  @override
  Widget build(BuildContext context) => DragTarget<ImportRowsDrag>(
    onWillAcceptWithDetails: (details) => true,
    onMove: (details) {
      final into = bundleAt(details.offset);
      final takes = verbs.takes(details.data.rows, into);
      verdict.value = takes;
      over.value = takes ? into : null;
    },
    onLeave: (_) => _done(),
    onAcceptWithDetails: (details) {
      _done();
      final into = bundleAt(details.offset);
      if (verbs.takes(details.data.rows, into)) {
        verbs.onMoved(details.data.rows, into);
      }
    },
    builder: (context, _, _) => child,
  );

  void _done() {
    verdict.value = null;
    over.value = null;
  }
}

/// [child], a row, lifted on the first move with the rows [carried] — none
/// for one that is not picked: a drag from it sweeps, as the rail's does
/// ([LayerRowDragTarget.selectOnly]).
class _LiftedRow extends StatelessWidget {
  const _LiftedRow({
    required this.carried,
    required this.chipOf,
    required this.verdict,
    required this.child,
  });

  final List<String> carried;
  final DragChipItem Function(String key) chipOf;
  final ValueNotifier<bool?> verdict;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final pan = CarryEdgePan.of(context);
    void carrying(bool now) => pan?.carrying = now;
    return OwningDraggable<ImportRowsDrag>(
      data: ImportRowsDrag(carried),
      onDragStarted: () => carrying(true),
      onDragCompleted: () => carrying(false),
      onDraggableCanceled: (_, _) => carrying(false),
      maxSimultaneousDrags: carried.isNotEmpty ? null : 0,
      // The chip hangs at the pointer: the place a target is given is it.
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: AnsweredDragChip(
        items: () => [for (final key in carried) chipOf(key)],
        verdict: verdict,
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: child),
      child: child,
    );
  }
}

/// [child], [row]'s line, as it stands among the bundles: under one, along
/// the line down its rows; a bundle's own, edged while a drag would land in
/// it.
class _AmongBundles extends StatelessWidget {
  const _AmongBundles({
    required this.row,
    required this.over,
    required this.child,
  });

  final ImportFileRow row;

  /// The bundle a drag would land in, by its key.
  final ValueListenable<String?> over;

  final Widget child;

  @override
  Widget build(BuildContext context) => row.bundle != null
      ? ValueListenableBuilder<String?>(
          valueListenable: over,
          child: child,
          builder: (context, over, child) => DecoratedBox(
            key: over == row.path
                ? ValueKey<String>('import-bundle-over-${row.path}')
                : null,
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border.all(
                color: over == row.path ? AppColors.accent : Colors.transparent,
              ),
            ),
            child: child,
          ),
        )
      : row.inBundle == null
      ? child
      : Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned(
              left:
                  ImportFileTable._sidePadding +
                  ImportFileTable.switchWidth +
                  ImportFileTable.labelWidth +
                  ImportFileTable._guideAt,
              top: 0,
              bottom: 0,
              width: 1,
              child: ColoredBox(color: AppColors.hairlineStrong),
            ),
            child,
          ],
        );
}

/// The cells of a bundle's own line: what it is where a row says its name,
/// how many rows it has where one says its pixels, where they go — and
/// letting them out, in the column that says what stands together.
class _BundleCells extends StatelessWidget {
  const _BundleCells(
    this.metrics, {
    required this.table,
    required this.path,
    required this.line,
    required this.toggle,
    required this.targets,
    required this.ink,
  });

  final ImportTableMetrics metrics;
  final ImportFileTable table;
  final String path;
  final ImportBundleLine line;
  final Widget Function(double width) toggle;

  /// The rows a press on one of its cells acts on.
  final Iterable<String> targets;

  /// A word's look, dim where the bundle is off.
  final TextStyle? Function(TextStyle? style) ink;

  @override
  Widget build(BuildContext context) {
    final verbs = table.bundles!;
    return _TableLine(
      metrics,
      columns: table.columns,
      toggle: toggle,
      label: Center(
        child: LayerFoldTwirl(
          key: ValueKey<String>('import-bundle-twirl-$path'),
          name: 'import-bundle-twirl-$path',
          expanded: !line.folded,
          across: metrics.lineHeight,
          onToggle: table.enabled
              ? () => verbs.onFolded(targets, !line.folded)
              : null,
        ),
      ),
      name: _BundleName(
        path: path,
        line: line,
        verbs: verbs,
        enabled: table.enabled,
        targets: targets,
        ink: ink,
      ),
      resolution: Text(
        line.count,
        key: ValueKey<String>('import-bundle-count-$path'),
        style: ink(_dimStyle(Theme.of(context))),
        maxLines: 1,
        textAlign: TextAlign.right,
      ),
      cell: (column, width) => SizedBox(
        width: width,
        child: switch (column.id) {
          importIntoColumnId => Center(child: _into(context, verbs)),
          importBundleColumnId => Center(child: _letOut(verbs)),
          _ => null,
        },
      ),
    );
  }

  /// Where they go, in the room a row's chip has for its word: a folder's
  /// name can be longer than that. Where that is a cut to be made, the word
  /// is a chip as a row's is, and a press on it asks the size it is made at.
  Widget _into(BuildContext context, ImportBundleVerbs verbs) {
    final theme = Theme.of(context);
    final said = EllipsisText(
      line.into,
      key: ValueKey<String>('import-bundle-into-$path'),
      maxLines: 1,
      style: ink(
        theme.textTheme.labelSmall?.copyWith(
          color: line.makesACut ? AppColors.accent : AppColors.text,
        ),
      ),
    );
    if (!line.makesACut) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: ImportTableMetrics.chipPadH,
        ),
        child: said,
      );
    }
    final press = table.enabled ? () => verbs.onSize(targets) : null;
    return ControlPressClaim(
      onPressed: press,
      child: InkWell(
        mouseCursor: AppCursors.press,
        key: ValueKey<String>('import-bundle-size-$path'),
        customBorder: AppShapes.container(AppShapes.wellRadius),
        onTap: silentPress(press),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: ImportTableMetrics.chipPadH,
            vertical: ImportTableMetrics.chipPadV,
          ),
          decoration: _chipDecoration(theme, locked: press == null),
          child: said,
        ),
      ),
    );
  }

  Widget _letOut(ImportBundleVerbs verbs) => AppIconButton(
    keyValue: 'import-bundle-let-out-$path',
    tooltip: AppText.strings.imLetOutOfBundle,
    icon: const Icon(Icons.upgrade),
    size: AppIconButtonBox(
      width: ImportFileTable.switchWidth,
      height: metrics.lineHeight,
      iconSize: 14,
    ),
    onPressed: table.enabled ? () => verbs.onLetOut(targets) : null,
  );
}

/// A bundle's kind and what it is called, where a row says its name.
class _BundleName extends StatelessWidget {
  /// The most room a cut's number takes of its folder's name.
  static const double _numberRoom = 56;

  const _BundleName({
    required this.path,
    required this.line,
    required this.verbs,
    required this.enabled,
    required this.targets,
    required this.ink,
  });

  final String path;
  final ImportBundleLine line;
  final ImportBundleVerbs verbs;
  final bool enabled;
  final Iterable<String> targets;

  /// A word's look, dim where the bundle is off.
  final TextStyle? Function(TextStyle? style) ink;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rename = enabled ? () => verbs.onRename(path) : null;
    return Row(
      children: [
        // Its menu opens at the chip, not at the name it stands in.
        Builder(builder: (context) => _kindChip(context, theme)),
        const SizedBox(width: 6),
        Flexible(
          child: ControlPressClaim(
            onPressed: rename,
            child: InkWell(
              mouseCursor: AppCursors.press,
              key: ValueKey<String>('import-bundle-name-$path'),
              customBorder: AppShapes.container(AppShapes.wellRadius),
              onTap: silentPress(rename),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: _said(theme.textTheme.labelSmall),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// What it is called, in [small] — and by a number the folder it is of,
  /// which has the rest of the room.
  Widget _said(TextStyle? small) {
    final dim = ink(small?.copyWith(color: AppColors.textDim));
    final name = EllipsisText(
      line.name.isEmpty ? line.hint : line.name,
      maxLines: 1,
      style: line.name.isEmpty
          ? dim
          : ink(
              small?.copyWith(
                color: AppColors.text,
                fontWeight: FontWeight.bold,
              ),
            ),
    );
    if (line.note.isEmpty) {
      return name;
    }
    return LayoutBuilder(
      builder: (context, room) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.min(_numberRoom, room.maxWidth),
            ),
            child: name,
          ),
          Flexible(
            child: Padding(
              padding: const EdgeInsets.only(left: 6),
              child: EllipsisText(line.note, maxLines: 1, style: dim),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kindChip(BuildContext context, ThemeData theme) {
    final kind = verbs.kind;
    final locked = kind.lockedFor(path);
    final press = !enabled || locked
        ? null
        : () => _openColumnPopup(
            context,
            column: kind,
            answers: kind.answersFor(path),
            targets: targets,
            enabledFor: (option) => kind.enabledFor(path, option),
            wordOf: (option) => kind.wordFor(path, option),
            gave: (option) => kind.hasGiven(path, option),
          );
    final color = locked ? theme.disabledColor : null;
    return ControlPressClaim(
      onPressed: press,
      child: InkWell(
        mouseCursor: AppCursors.press,
        key: ValueKey<String>('import-cell-${kind.id}-$path'),
        customBorder: AppShapes.container(AppShapes.wellRadius),
        onTap: silentPress(press),
        child: Container(
          padding: const EdgeInsets.only(
            left: ImportTableMetrics.chipPadH,
            top: ImportTableMetrics.chipPadV,
            bottom: ImportTableMetrics.chipPadV,
          ),
          decoration: _chipDecoration(theme, locked: locked),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                kind.cellWordOf(path),
                maxLines: 1,
                style: theme.textTheme.labelSmall?.copyWith(color: color),
              ),
              Icon(Icons.arrow_drop_down, size: 14, color: color),
            ],
          ),
        ),
      ),
    );
  }
}
