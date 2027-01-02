import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_frame_renderer.dart';
import 'package:anicel/src/ui/session/cels_in_one.dart';
import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused;

import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/a_session_of_painted_rows.dart' show drawingRow;
import '../../helpers/the_apps_engine_let_go.dart';

/// 상담 2027-01-01 (card inner-layers-are-proven-from-every-side): a cel of
/// several layers, asked for as one picture by a plug-in's layer parameter,
/// was made again at each ask while the engine refused it — and each making
/// was another object, so a frame under it was another frame, asked for
/// again as soon as it ended.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('🚨one the engine refused is said once and stands refused, the same '
      'object, till a person begins an export or another engine stands', () async {
    final said = <Object>[];
    final before = FlutterError.onError;
    FlutterError.onError = (details) => said.add(details.exception);
    addTearDown(() => FlutterError.onError = before);
    await openAppGpuEngine();
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final row = drawingRow(s, const [0]);
    final cel = s.layerById(row)!.frames.first.id;
    s.celLayers.add(row, cel);
    for (final number in [1, 2]) {
      s.renderCaches.brushFrameStore.storeBakedSurface(
        s.brushFrameKeyForCut(
          s.requireActiveCut,
          row,
          PictureId.at(cel, number),
        ),
        aCelOfManyColours(s.requireActiveCut.canvasSize, number),
      );
    }
    var asked = 0;
    CelsInOne.debugMake = (_, _, _, _) async {
      asked += 1;
      throw GpuRefused('no room');
    };
    addTearDown(() => CelsInOne.debugMake = null);
    CelInOne one() =>
        s.celsInOne.of(s.requireActiveCut, row, cel)! as CelInOne;

    final refused = one();
    await refused.toCome;
    expect((refused.surface, refused.toCome), (null, null));
    expect(one(), same(refused));
    expect(asked, 1);
    expect(said, [isA<GpuRefused>()]);

    final film = ExportFrameRenderer(session: s);
    addTearDown(film.dispose);
    final asExported = one();
    expect(asExported, isNot(same(refused)));
    await asExported.toCome;
    expect(one(), same(asExported));
    expect(asked, 2);

    theAppsEngineLostAndLetGo();
    await openAppGpuEngine();
    final again = one();
    expect(again, isNot(same(asExported)));
    expect(asked, 3);
    await again.toCome;
  });
}
