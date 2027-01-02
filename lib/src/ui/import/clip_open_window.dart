import 'package:flutter/material.dart';

import '../../models/clip_import_settings.dart';
import '../dialogs/dialog_verb.dart' show submitActions;
import '../text/app_strings.dart';
import '../widgets/app_window.dart';
import '../widgets/pill_strip.dart';

/// Asks, before a CLIP STUDIO file opens, where the layers inside its cels
/// come in — [last] picked until another is. Pops the answer on Open,
/// nothing on Cancel.
///
/// 🗣️a-clip-comes-in-as-rows-unless-asked-Q1 (유저 2026-12-31): 「클튜파일
/// 열때마다 묻는창이 확실해보이긴해. 그정도 변화는 감안할만하다고 생각」.
class ClipOpenWindow extends StatefulWidget {
  const ClipOpenWindow({super.key, required this.last});

  final ClipCelLayersAs last;

  @override
  State<ClipOpenWindow> createState() => _ClipOpenWindowState();
}

class _ClipOpenWindowState extends State<ClipOpenWindow> {
  late ClipCelLayersAs _celLayers = widget.last;

  @override
  Widget build(BuildContext context) {
    final strings = AppText.strings;
    return AppWindow(
      windowKey: const ValueKey<String>('clip-open-window'),
      title: strings.clipOpenTitle,
      titleIcon: Icons.file_open_outlined,
      onClose: () => Navigator.of(context).pop(),
      width: 320,
      body: AppWindowField(
        label: strings.clipOpenCelLayers,
        child: PillStrip(
          items: [
            for (final each in ClipCelLayersAs.values)
              PillItem(
                keyValue: 'clip-open-${each.name}',
                label: switch (each) {
                  ClipCelLayersAs.attachRows => strings.clipOpenAsAttachRows,
                  ClipCelLayersAs.innerLayers => strings.clipOpenAsInnerLayers,
                },
                selected: _celLayers == each,
                onTap: () => setState(() => _celLayers = each),
              ),
          ],
        ),
      ),
      actions: submitActions(
        context,
        label: strings.commonOpen,
        keys: (
          cancel: const ValueKey<String>('clip-open-cancel'),
          submit: const ValueKey<String>('clip-open-submit'),
        ),
        onSubmit: () => Navigator.of(context).pop(_celLayers),
      ),
    );
  }
}
