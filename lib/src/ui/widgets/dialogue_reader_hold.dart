import 'package:flutter/widgets.dart';

import '../../services/dialogue_reader.dart';

/// Holds the dialogue reader's dictionary while [child] shows
/// ([DialogueReader.hold]) — a surface that writes dialogue in kana, so a
/// cut it crosses to is not a dictionary loaded again.
class DialogueReaderHold extends StatefulWidget {
  const DialogueReaderHold({super.key, required this.child});

  final Widget child;

  @override
  State<DialogueReaderHold> createState() => _DialogueReaderHoldState();
}

class _DialogueReaderHoldState extends State<DialogueReaderHold> {
  @override
  void initState() {
    super.initState();
    DialogueReader.hold();
  }

  @override
  void dispose() {
    DialogueReader.letGo();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
