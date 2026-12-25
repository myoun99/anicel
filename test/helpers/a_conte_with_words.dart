import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/exposure_memo.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte_row.dart' show trackConteRowId;
import 'package:anicel/src/models/track_conte_words_row.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/project_lookup.dart' show requireCut;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart'
    show storyboardLayerForCut;

// One track whose conte has words on its panels, for the verbs of the words
// row (I-219): cut a [0, 8) has two panels, A over [0, 4) and B over [4, 8),
// and cut c [8, 16) one, C — each with words but B. Then cut d [16, 24),
// with no conte.

const wordsTrack = TrackId('t1');
final wordsRow = LayerRowAddress(trackConteWordsRowId(wordsTrack));
final conteRowOfWords = LayerRowAddress(trackConteRowId(wordsTrack));

/// A cut of [length] with a conte of [panels]: where each starts, its cel,
/// its length and its words — or no conte row, with none.
Cut cutWithWords(
  String id,
  Map<int, (String, int, String)> panels, {
  int length = 8,
}) => Cut(
  id: CutId(id),
  name: id,
  duration: length,
  canvasSize: const CanvasSize(width: 640, height: 360),
  layers: [
    if (panels.isNotEmpty)
      Layer(
        id: LayerId('$id-conte'),
        name: 'Conte',
        kind: LayerKind.storyboard,
        frames: [
          for (final (cel, _, _) in panels.values)
            Frame(id: FrameId(cel), duration: 1, name: cel),
        ],
        timeline: {
          for (final MapEntry(key: at, value: (cel, length, words))
              in panels.entries)
            at: TimelineExposure.drawing(
              FrameId(cel),
              length: length,
              memo: words.isEmpty ? null : ExposureMemo(actionMemo: words),
            ),
        },
      ),
  ],
);

Project aConteWithWords([List<Track> more = const []]) => Project(
  id: const ProjectId('conte-words'),
  name: 'Conte words',
  createdAt: DateTime.utc(2026, 12, 24),
  tracks: [
    Track(
      id: wordsTrack,
      name: 'V1',
      cuts: [
        cutWithWords('a', {0: ('A', 4, '走る'), 4: ('B', 4, '')}),
        cutWithWords('c', {0: ('C', 8, '振り向く')}),
        cutWithWords('d', const {}),
      ],
    ),
    ...more,
  ],
);

/// The conte's words as the project stands, panel by panel: where it starts
/// in its cut, how long it is and what is written on it.
List<(String, int, int?, String)> panelsOf(EditorSessionManager session) => [
  for (final id in ['a', 'c'])
    for (final MapEntry(key: at, value: panel)
        in storyboardLayerForCut(
          requireCut(session.repository.requireProject(), CutId(id)),
        )!.timeline.entries)
      (id, at, panel.length, panel.memo?.actionMemo ?? ''),
];

/// The words alone, in the panels' order.
List<String> wordsOf(EditorSessionManager session) => [
  for (final (_, _, _, words) in panelsOf(session)) words,
];
