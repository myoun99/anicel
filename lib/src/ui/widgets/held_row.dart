import 'package:flutter/widgets.dart';

/// A row a lazy list keeps built while a drag holds it — the rail's A5 law
/// (`HeldRowPin`: the drag's recognizer lives in the row, and a row the
/// window slid past let the drag go), said in a list's own words: the
/// list's keep-alive. [builder] hands the drag the two ends of its hold.
///
/// The import window's file rows (H91) and the media pool's files and
/// folders (F-702) — rows swept by the rail's select drag
/// (`LayerRowDragTarget.selectOnly`). ↩️It was the import window's own.
class HeldRow extends StatefulWidget {
  const HeldRow({super.key, required this.builder});

  final Widget Function(VoidCallback taken, VoidCallback released) builder;

  @override
  State<HeldRow> createState() => _HeldRowState();
}

class _HeldRowState extends State<HeldRow> with AutomaticKeepAliveClientMixin {
  bool _held = false;

  @override
  bool get wantKeepAlive => _held;

  void _hold(bool held) {
    if (!mounted || _held == held) {
      return;
    }
    _held = held;
    updateKeepAlive();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.builder(() => _hold(true), () => _hold(false));
  }
}
