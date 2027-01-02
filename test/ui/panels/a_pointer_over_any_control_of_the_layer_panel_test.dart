import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/layer.dart' show celsFirstShownIn;
import 'package:anicel/src/ui/editor_workspace.dart';

import '../../helpers/a_session_of_painted_rows.dart' show drawingRow;
import '../../helpers/pointer_sweep.dart';
import '../../helpers/the_layer_panel.dart';

/// The layer panel, which stands in no arrangement till it is turned on
/// ([PointerSweep]): a drawing's two layers, one of them stood on.
void main() {
  PointerSweep.register();

  testWidgets('🎯a pointer going onto any control of the layer panel leaves '
      'every region drawn from its image, and lights it where it stands', (
    tester,
  ) async {
    final pointer = await PointerSweep.ofTheApp(tester);
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    final row = drawingRow(session, const [2]);
    session
      ..selectFrameIndex(0)
      ..celLayers.add(
        row,
        celsFirstShownIn(session.layerById(row)!).first.cel,
      );
    await tester.pumpAndSettle();
    pointer.leaveWhatStands();
    await openTheLayerPanel(tester);
    await pointer.over('the layer panel');
    pointer.expectClean(targets: 15, lit: 8);
  });
}
